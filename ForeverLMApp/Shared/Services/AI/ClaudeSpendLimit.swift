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
// its own. What was spent is OpenRouter's own count for the key ForeverLM uses
// (`byok_usage` of the key-info endpoint): it holds what was really charged,
// fast mode included, on every device. Calls made since that count was read are
// added at their cost, and calls under way at the most they can cost.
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

/// What OpenRouter says the learner's own provider keys have been charged
/// through the key ForeverLM uses, at one moment.
struct ClaudeSpendReading: Equatable, Sendable {
    /// Tells one OpenRouter key's count from another's. A hash, never the key.
    let keyTag: String
    let at: Date
    /// Since the OpenRouter key was made.
    let totalUSD: Double
    /// Since the first of the month, UTC. Nil in a stored reading.
    var monthUSD: Double?

    static func parse(keyInfo body: Data, keyTag: String, at: Date) -> ClaudeSpendReading? {
        guard let json = try? JSONSerialization.jsonObject(with: body) as? [String: Any],
              let info = json["data"] as? [String: Any],
              let total = (info["byok_usage"] as? NSNumber)?.doubleValue else { return nil }
        return ClaudeSpendReading(
            keyTag: keyTag, at: at, totalUSD: total,
            monthUSD: (info["byok_usage_monthly"] as? NSNumber)?.doubleValue
        )
    }

    init(keyTag: String, at: Date, totalUSD: Double, monthUSD: Double? = nil) {
        self.keyTag = keyTag
        self.at = at
        self.totalUSD = totalUSD
        self.monthUSD = monthUSD
    }

    init?(stored: String) {
        let parts = stored.split(separator: "|")
        guard parts.count == 3, let seconds = Double(parts[1]), let total = Double(parts[2]) else { return nil }
        self.init(keyTag: String(parts[0]), at: Date(timeIntervalSince1970: seconds), totalUSD: total)
    }

    var stored: String { "\(keyTag)|\(Int(at.timeIntervalSince1970))|\(totalUSD)" }

    /// What was spent since `start`, never less than the truth: OpenRouter
    /// gives no figure for a month from the 15th, so it is the total less the
    /// last total seen before `start`, or the calendar month's when that
    /// covers it, whichever is less.
    func spentUSD(since start: Date, earlier: [ClaudeSpendReading]) -> Double {
        var spent = totalUSD
        if let monthUSD, let month = ClaudeSpendLimit.calendar.dateInterval(of: .month, for: at),
           month.start <= start, start < month.end {
            spent = min(spent, monthUSD)
        }
        if let before = earlier.filter({ $0.keyTag == keyTag && $0.at <= start && $0.totalUSD <= totalUSD })
            .map(\.totalUSD).max() {
            spent = min(spent, totalUSD - before)
        }
        return max(0, spent)
    }

    /// `history` with this reading in it: the last one of each day, and only
    /// when it says something new. Nil when nothing is to be stored.
    func added(to history: [ClaudeSpendReading]) -> [ClaudeSpendReading]? {
        let day = ClaudeSpendLimit.calendar.startOfDay(for: at)
        let sameDay = { (row: ClaudeSpendReading) in
            row.keyTag == keyTag && ClaudeSpendLimit.calendar.startOfDay(for: row.at) == day
        }
        if let last = history.last(where: sameDay), totalUSD - last.totalUSD < 0.25 { return nil }
        let kept = history.filter { !sameDay($0) } + [self]
        return Array(kept.sorted { $0.at < $1.at }.suffix(45))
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
        var readings: [ClaudeSpendReading] = []
        /// OpenRouter charged its own credits for a Claude call.
        var isPaused = false
    }

    private struct Call {
        let id: UUID
        let model: String
        let startedAt: Date
        var costUSD: Double
        var endedAt: Date?
    }

    /// A count this old still holds, with this device's calls added to it.
    static let readingLifetime: TimeInterval = 60 * 60
    private static let refreshAfter: TimeInterval = 20
    /// How long OpenRouter may take to add a finished call to its count.
    private static let settling: TimeInterval = 90
    /// A call nobody reported the end of (it failed, or the iPhone made it).
    private static let longestCall: TimeInterval = 15 * 60

    private let lock = AppLock()
    private var reading: ClaudeSpendReading?
    private var calls: [Call] = []
    private var phoneSettings = Settings()

    // MARK: Settings

    var settings: Settings {
        #if os(macOS)
        return Settings(
            limits: (Preferences.value(Prefs.Spend.claudeLimits) ?? []).compactMap(ClaudeSpendLimit.init(stored:)),
            readings: (Preferences.value(Prefs.Spend.claudeReadings) ?? []).compactMap(ClaudeSpendReading.init(stored:)),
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
        lock.withLock { phoneSettings = settings }
    }
    #endif

    // MARK: OpenRouter's count

    var latestReading: ClaudeSpendReading? {
        // The key is read outside the lock: that can wait on the Keychain.
        let tag = Self.currentKeyTag
        return lock.withLock { reading?.keyTag == tag ? reading : nil }
    }

    private static var currentKeyTag: String? {
        ManagedAI.ownKey.map { String($0.key.sha256Hex.prefix(10)) }
    }

    /// Reads OpenRouter's count when a limit is set and the last one is not
    /// from just now. Returns the history to store when it grew. A count that
    /// can't be read leaves the last one, and `refusal` decides.
    @discardableResult
    func refresh(session: URLSession = .shared) async -> [ClaudeSpendReading]? {
        let settings = self.settings
        guard !settings.limits.isEmpty, let own = ManagedAI.ownKey, own.router == .openRouter,
              let tag = Self.currentKeyTag else { return nil }
        if let latest = latestReading, Date().timeIntervalSince(latest.at) < Self.refreshAfter { return nil }
        let asked = Date()
        var request = URLRequest(url: OpenRouterAPI.key)
        request.setValue("Bearer \(own.key)", forHTTPHeaderField: "Authorization")
        request.timeoutInterval = 10
        guard let (data, response) = try? await session.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let fresh = ClaudeSpendReading.parse(keyInfo: data, keyTag: tag, at: asked) else { return nil }
        accept(fresh)
        guard let history = fresh.added(to: settings.readings) else { return nil }
        #if os(macOS)
        Preferences.set(history.map(\.stored), for: Prefs.Spend.claudeReadings)
        #endif
        return history
    }

    /// Takes a count, and forgets the calls it already holds.
    func accept(_ fresh: ClaudeSpendReading) {
        lock.withLock {
            reading = fresh
            calls.removeAll { call in
                if let ended = call.endedAt { return fresh.at.timeIntervalSince(ended) > Self.settling }
                return fresh.at.timeIntervalSince(call.startedAt) > Self.longestCall
            }
        }
    }

    // MARK: Status

    struct Status: Equatable, Sendable {
        let limit: ClaudeSpendLimit
        let period: DateInterval
        let spentUSD: Double
    }

    /// Nil when OpenRouter's count could not be read.
    func status(now: Date = Date()) -> [Status]? {
        guard let reading = latestReading, now.timeIntervalSince(reading.at) < Self.readingLifetime else { return nil }
        let settings = self.settings
        let finished = lock.withLock { calls.filter { $0.endedAt != nil }.reduce(0) { $0 + $1.costUSD } }
        return settings.limits.map { limit in
            let period = limit.period(containing: now)
            // A count read before the renewal says nothing of the new month.
            let spent = reading.at < period.start ? 0 : reading.spentUSD(since: period.start, earlier: settings.readings)
            return Status(limit: limit, period: period, spentUSD: spent + finished)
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
        return lock.withLock {
            let underWay = calls.filter { $0.endedAt == nil }.reduce(0) { $0 + $1.costUSD }
            if let full = status.first(where: { $0.spentUSD + underWay + most > $0.limit.usd }) {
                return Self.message(for: full, mostUSD: underWay + most)
            }
            calls.append(Call(id: UUID(), model: model, startedAt: now, costUSD: most))
            return nil
        }
    }

    /// A Claude call finished and was recorded. `paidByOwnKey` is OpenRouter's
    /// `is_byok`, nil when the answer didn't say.
    func finished(model: String, costUSD: Double?, paidByOwnKey: Bool?, now: Date = Date()) {
        guard Self.isClaude(model), !settings.limits.isEmpty else { return }
        lock.withLock {
            // The same model's calls are told apart by nothing, so the oldest ends.
            guard let index = calls.firstIndex(where: { $0.endedAt == nil && $0.model == model }) else { return }
            calls[index].endedAt = now
            if let costUSD { calls[index].costUSD = costUSD }
        }
        #if os(macOS)
        if paidByOwnKey == false, (costUSD ?? 0) > 0 { Self.setPaused(true) }
        #endif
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
