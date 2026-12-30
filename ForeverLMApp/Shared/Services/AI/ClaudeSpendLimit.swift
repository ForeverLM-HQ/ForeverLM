import Foundation
import os

// The learner's monthly limits on what Claude may cost on their own Anthropic
// keys (product owner, 2026-12-30: "do we have a limit of $40 max", "each
// month; and then also each 15th of the month", "to make sure we don't go
// over").
//
// The keys are stored at OpenRouter, which takes the first that works, offers no
// way for a request to choose one, and doesn't say which one paid. So every
// Claude call counts against every limit: whichever key paid, it stays under
// its own. Only Claude counts (product owner, 2026-12-30: "make sure that it
// tracks claude only for that $40"): OpenRouter's own total holds every maker's
// key, so what is added up is each Claude call's reported charge, fast mode
// included. Every device keeps the days of its own calls and shares them with
// the account. A call under way counts at the most it can cost. One that ended
// without saying its cost (stopped, connection lost) counts at what
// OpenRouter's total grew by since it began, and never at more than it could.
//
// When a limit has no room the call is refused here and nothing leaves the
// device: no other key, no OpenRouter credits, no backup model.

/// One limit: dollars a month, renewing on a day of the month.
struct ClaudeSpendLimit: Hashable, Sendable {
    var usd: Double
    /// 1 to 31. In a shorter month it renews on the last day.
    var renewalDay: Int

    static let maximumUSD: Double = 10_000

    init?(usd: Double, renewalDay: Int) {
        guard usd.isFinite, usd > 0, usd <= Self.maximumUSD, (1...31).contains(renewalDay) else { return nil }
        self.usd = usd
        self.renewalDay = renewalDay
    }

    /// The stored form: "40@15", 40 dollars from each 15th.
    init?(stored: String) {
        let parts = stored.split(separator: "@", omittingEmptySubsequences: false)
        guard parts.count == 2, let usd = Double(parts[0]), let day = Int(parts[1]) else { return nil }
        self.init(usd: usd, renewalDay: day)
    }

    var stored: String {
        let amount = usd == usd.rounded() ? String(Int(usd)) : String(usd)
        return "\(amount)@\(renewalDay)"
    }

    /// UTC, as Anthropic and OpenRouter count their months.
    static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()

    /// The month of this limit that `now` is in.
    func period(containing now: Date) -> DateInterval {
        let calendar = Self.calendar
        let month = calendar.dateInterval(of: .month, for: now)!.start
        let here = renewal(inMonthStarting: month)
        let start = here <= now ? here : renewal(inMonthStarting: calendar.date(byAdding: .month, value: -1, to: month)!)
        let next = here <= now ? renewal(inMonthStarting: calendar.date(byAdding: .month, value: 1, to: month)!) : here
        return DateInterval(start: start, end: next)
    }

    private func renewal(inMonthStarting month: Date) -> Date {
        let days = Self.calendar.range(of: .day, in: .month, for: month)!.count
        return Self.calendar.date(byAdding: .day, value: min(renewalDay, days) - 1, to: month)!
    }
}

/// What Claude cost in one day's calls from one device: a row of
/// `Prefs.Spend.claudeReadings`.
struct ClaudeSpendRow: Equatable, Sendable {
    let device: String
    /// UTC, "2026-12-30".
    let day: String
    let usd: Double

    init(device: String, day: String, usd: Double) {
        self.device = device
        self.day = day
        self.usd = usd
    }

    /// Nil also for the rows of 1.7.34 to 1.7.38, OpenRouter's totals.
    init?(stored: String) {
        let parts = stored.split(separator: "|")
        guard parts.count == 3, parts[1].count == 10, parts[1].contains("-"),
              let usd = Double(parts[2]), usd.isFinite, usd >= 0 else { return nil }
        self.init(device: String(parts[0]), day: String(parts[1]), usd: usd)
    }

    var stored: String { "\(device)|\(day)|\((usd * 10_000).rounded() / 10_000)" }

    static func day(_ date: Date) -> String {
        let parts = ClaudeSpendLimit.calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }
}

/// Decides whether a Claude call may go out (`ManagedAI.rewrite`).
final class ClaudeSpendGuard: @unchecked Sendable {
    static let shared = ClaudeSpendGuard()
    static let didChange = Notification.Name("foreverlmClaudeSpendLimitsDidChange")
    static let errorCode = "claude_limit"

    /// The learner's settings, as the account has them.
    struct Settings: Equatable, Sendable {
        var limits: [ClaudeSpendLimit] = []
        /// Every device's days.
        var rows: [ClaudeSpendRow] = []
        /// OpenRouter charged its own credits for a Claude call.
        var isPaused = false
    }

    /// OpenRouter's total for all of the learner's own provider keys, used only
    /// to bound a call that never said its cost.
    struct Total: Codable, Equatable, Sendable {
        /// Tells one OpenRouter key's total from another's. A hash, never the key.
        var keyTag: String
        var usd: Double
    }

    private struct Call: Codable {
        var model: String
        var startedAt: Date
        var mostUSD: Double
        var total: Total?
        /// What other Claude calls have cost since this one began.
        var othersUSD: Double = 0
    }

    /// This device's own calls, kept across launches.
    private struct Own: Codable {
        var device = String(UUID().uuidString.prefix(8))
        var days: [String: Double] = [:]
        var underWay: [Call] = []
    }

    private static let refreshAfter: TimeInterval = 20
    /// A call nobody reported the end of by now has ended, and OpenRouter's
    /// total holds it.
    private static let longestCall: TimeInterval = 15 * 60
    /// Longer than any limit's month.
    private static let daysKept: TimeInterval = 62 * 24 * 60 * 60

    private let lock = AppLock()
    private var own: Own?
    private var total: Total?
    private var refreshedAt = Date.distantPast
    /// The Mac's ledger was read, or an iPhone was given the account's rows.
    private var hasCount = false
    private var phoneSettings = Settings()

    // MARK: Settings

    var settings: Settings {
        #if os(macOS)
        return Settings(
            limits: (Preferences.value(Prefs.Spend.claudeLimits) ?? []).compactMap(ClaudeSpendLimit.init(stored:)),
            rows: (Preferences.value(Prefs.Spend.claudeReadings) ?? []).compactMap(ClaudeSpendRow.init(stored:)),
            isPaused: Preferences.value(Prefs.Spend.claudePaused) ?? false
        )
        #else
        return lock.withLock { phoneSettings }
        #endif
    }

    #if os(macOS)
    static func setLimits(_ limits: [ClaudeSpendLimit]) {
        Preferences.set(limits.isEmpty ? nil : limits.map(\.stored), for: Prefs.Spend.claudeLimits)
        NotificationCenter.default.post(name: didChange, object: nil)
    }

    static func setPaused(_ paused: Bool) {
        Preferences.set(paused ? true : nil, for: Prefs.Spend.claudePaused)
        NotificationCenter.default.post(name: didChange, object: nil)
    }
    #else
    /// The iPhone keeps no copy of the account's settings, so whoever resolves
    /// a route hands them over (`MobileModelPreferenceStore`).
    func use(_ settings: Settings) {
        lock.withLock {
            phoneSettings = settings
            hasCount = true
        }
    }
    #endif

    // MARK: This device's calls

    /// Changes this device's calls and keeps them.
    private func change<Result>(_ body: (inout Own) -> Result) -> Result {
        let result = lock.withLock { () -> Result in
            var now = own ?? Self.storedOwn()
            let result = body(&now)
            own = now
            return result
        }
        // Written outside the lock: whoever hears of the write may ask for the status.
        if let data = lock.withLock({ own }).flatMap({ try? JSONEncoder().encode($0) }) {
            Preferences.set(data, for: Prefs.Spend.claudeCalls)
        }
        return result
    }

    private func current() -> Own {
        lock.withLock {
            let now = own ?? Self.storedOwn()
            own = now
            return now
        }
    }

    private static func storedOwn() -> Own {
        Preferences.value(Prefs.Spend.claudeCalls).flatMap { try? JSONDecoder().decode(Own.self, from: $0) } ?? Own()
    }

    /// The account's rows with this device's own put right, or nil when they
    /// already are.
    func rowsToShare(over rows: [ClaudeSpendRow], now: Date = Date()) -> [ClaudeSpendRow]? {
        let own = current()
        let first = ClaudeSpendRow.day(now - Self.daysKept)
        let mine = own.days.filter { $0.key >= first && $0.value > 0 }
            .map { ClaudeSpendRow(device: own.device, day: $0.key, usd: $0.value) }
            .sorted { $0.day < $1.day }
        let theirs = rows.filter { $0.device != own.device && $0.day >= first }
        guard mine.map(\.stored) != rows.filter({ $0.device == own.device }).map(\.stored) else { return nil }
        return theirs + mine
    }

    private func share(paused: Bool = false) {
        #if os(macOS)
        if paused { Self.setPaused(true) }
        if let rows = rowsToShare(over: settings.rows) {
            Preferences.set(rows.map(\.stored), for: Prefs.Spend.claudeReadings)
        }
        #else
        Task { await MobileModelPreferenceStore.shared.shareClaudeSpend(paused: paused) }
        #endif
    }

    // MARK: Reading the count

    /// Brings this device's days up to date when a limit is set and they are
    /// not from just now.
    func refresh(session: URLSession = .shared) async {
        guard !settings.limits.isEmpty else { return }
        let now = Date()
        guard lock.withLock({ !hasCount || now.timeIntervalSince(refreshedAt) >= Self.refreshAfter }) else { return }
        #if os(macOS)
        if let charges = try? await StorageService().claudeCharges(since: now - Self.daysKept) {
            accept(ledger: charges)
        }
        #endif
        if let total = await Self.readTotal(session: session) { accept(total, now: now) }
        lock.withLock { refreshedAt = now }
        share()
    }

    private static func readTotal(session: URLSession) async -> Total? {
        guard let own = ManagedAI.ownKey, own.router == .openRouter else { return nil }
        var request = URLRequest(url: OpenRouterAPI.key)
        request.setValue("Bearer \(own.key)", forHTTPHeaderField: "Authorization")
        request.timeoutInterval = 10
        guard let (data, response) = try? await session.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return total(keyInfo: data, keyTag: String(own.key.sha256Hex.prefix(10)))
    }

    static func total(keyInfo body: Data, keyTag: String) -> Total? {
        guard let json = try? JSONSerialization.jsonObject(with: body) as? [String: Any],
              let usd = ((json["data"] as? [String: Any])?["byok_usage"] as? NSNumber)?.doubleValue else { return nil }
        return Total(keyTag: keyTag, usd: usd)
    }

    /// Takes the Mac's ledger: calls from before a limit was set are there too.
    func accept(ledger charges: [(at: Date, usd: Double)]) {
        var days: [String: Double] = [:]
        for charge in charges { days[ClaudeSpendRow.day(charge.at), default: 0] += charge.usd }
        change { own in own.days.merge(days) { max($0, $1) } }
        lock.withLock { hasCount = true }
    }

    /// Takes OpenRouter's total, and settles the calls that ended unheard.
    func accept(_ fresh: Total, now: Date = Date()) {
        lock.withLock { total = fresh }
        guard current().underWay.contains(where: { now.timeIntervalSince($0.startedAt) > Self.longestCall }) else { return }
        change { own in
            while let index = own.underWay.firstIndex(where: { now.timeIntervalSince($0.startedAt) > Self.longestCall }) {
                let call = own.underWay.remove(at: index)
                var usd = call.mostUSD
                if let before = call.total, before.keyTag == fresh.keyTag {
                    usd = min(usd, max(0, fresh.usd - before.usd - call.othersUSD))
                }
                Self.count(usd, at: call.startedAt, in: &own)
            }
        }
    }

    private static func count(_ usd: Double, at date: Date, in own: inout Own) {
        own.days[ClaudeSpendRow.day(date), default: 0] += usd
        for index in own.underWay.indices { own.underWay[index].othersUSD += usd }
    }

    // MARK: Status

    struct Status: Equatable, Sendable {
        let limit: ClaudeSpendLimit
        let period: DateInterval
        let spentUSD: Double
    }

    /// Nil while what Claude has cost isn't known.
    func status(now: Date = Date()) -> [Status]? {
        guard lock.withLock({ hasCount }) else { return nil }
        let settings = self.settings
        let own = current()
        let rows = settings.rows.filter { $0.device != own.device }
            + own.days.map { ClaudeSpendRow(device: own.device, day: $0.key, usd: $0.value) }
        return settings.limits.map { limit in
            let period = limit.period(containing: now)
            // Months start and days turn at midnight UTC, so whole days add up.
            let days = ClaudeSpendRow.day(period.start)..<ClaudeSpendRow.day(period.end)
            return Status(limit: limit, period: period, spentUSD: rows.filter { days.contains($0.day) }.reduce(0) { $0 + $1.usd })
        }
    }

    // MARK: One call

    /// Why this OpenRouter request may not go out, or nil when it may. One
    /// that may is counted at the most it can cost until its cost is known.
    func refusal(for request: URLRequest, now: Date = Date()) -> String? {
        guard request.url == OpenRouterAPI.chatCompletions else { return nil }
        let settings = self.settings
        guard !settings.limits.isEmpty, let data = request.httpBody,
              let body = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let model = body["model"] as? String, Self.isClaude(model) else { return nil }
        if settings.isPaused { return Self.pausedMessage }
        guard let status = self.status(now: now) else {
            return "ForeverLM couldn't check what Claude has cost this month, so it didn't send this. Try again in a moment, or pick another model."
        }
        let most = Self.mostItCanCostUSD(body, model: model, now: now)
        let total = lock.withLock { self.total }
        return change { own in
            let underWay = own.underWay.reduce(0) { $0 + $1.mostUSD }
            if let full = status.first(where: { $0.spentUSD + underWay + most > $0.limit.usd }) {
                return Self.message(for: full, mostUSD: underWay + most)
            }
            own.underWay.append(Call(model: model, startedAt: now, mostUSD: most, total: total))
            return nil
        }
    }

    /// A Claude call finished. `paidByOwnKey` is OpenRouter's `is_byok`, nil
    /// when the answer didn't say. Without a cost the call stays under way
    /// until OpenRouter's total settles it.
    func finished(model: String, costUSD: Double?, paidByOwnKey: Bool?, now: Date = Date()) {
        guard Self.isClaude(model), !settings.limits.isEmpty else { return }
        let onCredits = paidByOwnKey == false
        guard let costUSD = onCredits ? costUSD ?? 0 : costUSD else { return }
        change { own in
            // Calls are told apart by nothing but their model, so the oldest
            // ends. An answer may name its model more fully than the request.
            if let index = own.underWay.firstIndex(where: { $0.model == model }) ?? own.underWay.indices.first {
                own.underWay.remove(at: index)
            }
            if !onCredits { Self.count(costUSD, at: now, in: &own) }
        }
        share(paused: onCredits && costUSD > 0)
    }

    /// The usage block of an answer an iPhone got. The Mac's ledger hands its
    /// own over (`AIUsageTracker`).
    func finished(answer: [String: Any]) {
        guard let model = answer["model"] as? String, let usage = answer["usage"] as? [String: Any] else { return }
        let report = AIUsageParser.report(fromUsageObject: usage)
        finished(model: model, costUSD: report.providerReportedCost, paidByOwnKey: usage["is_byok"] as? Bool)
    }

    /// Drops what is held in memory, so the stored calls are read again.
    func reloadForTesting() {
        lock.withLock {
            own = nil
            total = nil
            hasCount = false
            refreshedAt = .distantPast
        }
    }

    static func isClaude(_ slug: String) -> Bool { slug.lowercased().hasPrefix("anthropic/") }

    /// Every token of the request written to the cache, and every token it may
    /// write back. Three bytes to a token is more tokens than text has.
    static func mostItCanCostUSD(_ body: [String: Any], model: String, now: Date = Date()) -> Double {
        let rates = AIProviderPricing.tokenRates(provider: "openrouter", model: model.lowercased(), at: now)
        let input = max(rates?.input ?? 15, rates?.cacheWrite ?? 0, rates?.cacheWrite1h ?? 0)
        let read = min(Double(textBytes(body)) / 3, 1_000_000)
        let written = Double(body["max_tokens"] as? Int ?? body["max_completion_tokens"] as? Int ?? 64_000)
        let tags = (body["provider"] as? [String: Any])?["order"] as? [String] ?? []
        let speed = tags.contains { $0.contains("fast") } || body["speed"] as? String == "fast" ? 2.0 : 1.0
        return speed * (read * input + written * (rates?.output ?? 75)) / 1_000_000
    }

    private static func textBytes(_ value: Any) -> Int {
        switch value {
        // A picture costs by its size on screen, a few thousand tokens at most.
        case let text as String: return text.hasPrefix("data:image/") ? 18_000 : text.utf8.count
        case let list as [Any]: return list.reduce(0) { $0 + textBytes($1) }
        case let fields as [String: Any]: return fields.reduce(0) { $0 + $1.key.utf8.count + textBytes($1.value) }
        default: return 4
        }
    }

    // MARK: Words

    static let pausedMessage = "Claude is paused: OpenRouter charged its own credits for a Claude answer, not your Anthropic key. At OpenRouter, set the key's shared capacity fallback to never, then press Use Claude Again in AI Usage on your Mac."

    static func message(for status: Status, mostUSD: Double) -> String {
        let renews = day(status.period.end)
        if status.spentUSD >= status.limit.usd {
            return "Your \(dollars(status.limit.usd)) Claude limit is reached. It renews on \(renews). Until then, pick another model, or change the limit in AI Usage on your Mac."
        }
        return "Not sent: Claude has cost \(dollars(status.spentUSD)) of your \(dollars(status.limit.usd)) limit, and this could cost up to \(dollars(mostUSD)) more. The limit renews on \(renews). Pick another model, or change the limit in AI Usage on your Mac."
    }

    static func dollars(_ usd: Double) -> String {
        usd.formatted(.currency(code: "USD").precision(.fractionLength(usd == usd.rounded() ? 0 : 2)))
    }

    static func day(_ date: Date) -> String {
        var style = Date.FormatStyle.dateTime.day().month(.wide)
        style.timeZone = ClaudeSpendLimit.calendar.timeZone
        return date.formatted(style)
    }

    // MARK: Refused requests

    /// Where a refused request is pointed: a URL no session can load, which
    /// carries the reason to `ManagedAI.blockedRouteError`.
    static func blockedURL(_ reason: String) -> URL {
        var url = URLComponents()
        url.scheme = ManagedAI.noKeyURL.scheme
        url.host = "claude-limit"
        url.queryItems = [URLQueryItem(name: "reason", value: reason)]
        return url.url ?? ManagedAI.noKeyURL
    }

    static func reason(in url: URL?) -> String? {
        guard let url, url.host == "claude-limit" else { return nil }
        return URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "reason" }?.value
    }
}
