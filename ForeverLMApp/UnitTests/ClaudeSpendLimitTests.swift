import Foundation
import Testing
@testable import ForeverLM

/// The learner's monthly limits on Claude: when a month of a limit starts, how
/// OpenRouter's count becomes what that month has cost, and that a call which
/// could pass a limit never leaves the device.
@Suite("Claude spend limits", .serialized)
struct ClaudeSpendLimitTests {
    private static func date(_ text: String) -> Date {
        ISO8601DateFormatter().date(from: text)!
    }

    @Test("A limit renews on its day, UTC, and on the last day of a shorter month")
    func periods() throws {
        let fifteenth = try #require(ClaudeSpendLimit(stored: "40@15"))
        #expect(fifteenth.period(containing: Self.date("2026-12-30T12:00:00Z"))
            == DateInterval(start: Self.date("2026-12-15T00:00:00Z"), end: Self.date("2027-01-15T00:00:00Z")))
        #expect(fifteenth.period(containing: Self.date("2027-01-14T23:59:59Z")).start == Self.date("2026-12-15T00:00:00Z"))
        #expect(fifteenth.period(containing: Self.date("2027-01-15T00:00:00Z")).start == Self.date("2027-01-15T00:00:00Z"))
        let last = try #require(ClaudeSpendLimit(stored: "12.5@31"))
        #expect(last.period(containing: Self.date("2027-03-01T00:00:00Z"))
            == DateInterval(start: Self.date("2027-02-28T00:00:00Z"), end: Self.date("2027-03-31T00:00:00Z")))
        #expect(last.stored == "12.5@31")
        for bad in ["40", "0@1", "-5@1", "40@0", "40@32", "x@1", "40@1@2"] {
            #expect(ClaudeSpendLimit(stored: bad) == nil, "\(bad)")
        }
    }

    @Test("A month's spend is never counted lower than it was")
    func spendSinceRenewal() {
        let start = Self.date("2026-12-15T00:00:00Z")
        let now = ClaudeSpendReading(keyTag: "a", at: Self.date("2026-12-30T12:00:00Z"), totalUSD: 30, monthUSD: 9)
        // Nothing seen before the 15th: December's figure covers it.
        #expect(now.spentUSD(since: start, earlier: []) == 9)
        // The last total before the 15th; one after it, or another key's, says nothing.
        let earlier = [
            ClaudeSpendReading(keyTag: "a", at: Self.date("2026-12-10T00:00:00Z"), totalUSD: 22),
            ClaudeSpendReading(keyTag: "a", at: Self.date("2026-12-14T09:00:00Z"), totalUSD: 25),
            ClaudeSpendReading(keyTag: "a", at: Self.date("2026-12-20T09:00:00Z"), totalUSD: 28),
            ClaudeSpendReading(keyTag: "b", at: Self.date("2026-12-14T09:00:00Z"), totalUSD: 29),
        ]
        #expect(now.spentUSD(since: start, earlier: earlier) == 5)
        // In January the calendar month no longer covers the 15th of December.
        let january = ClaudeSpendReading(keyTag: "a", at: Self.date("2027-01-03T00:00:00Z"), totalUSD: 31, monthUSD: 1)
        #expect(january.spentUSD(since: start, earlier: []) == 31)
        #expect(january.spentUSD(since: start, earlier: earlier) == 6)
    }

    @Test("One count is kept a day, and only when it says something new")
    func history() throws {
        let morning = ClaudeSpendReading(keyTag: "a", at: Self.date("2026-12-30T08:00:00Z"), totalUSD: 3)
        let kept = try #require(morning.added(to: []))
        #expect(kept.map(\.stored).compactMap(ClaudeSpendReading.init(stored:)) == [morning])
        #expect(ClaudeSpendReading(keyTag: "a", at: Self.date("2026-12-30T09:00:00Z"), totalUSD: 3.1).added(to: kept) == nil)
        let evening = ClaudeSpendReading(keyTag: "a", at: Self.date("2026-12-30T20:00:00Z"), totalUSD: 5)
        #expect(evening.added(to: kept) == [evening])
    }

    @Test("OpenRouter's key answer gives the count")
    func parsing() {
        let body = Data(#"{"data":{"label":"x","byok_usage":12.5,"byok_usage_monthly":4}}"#.utf8)
        let reading = ClaudeSpendReading.parse(keyInfo: body, keyTag: "a", at: .distantPast)
        #expect(reading?.totalUSD == 12.5 && reading?.monthUSD == 4)
        #expect(ClaudeSpendReading.parse(keyInfo: Data("{}".utf8), keyTag: "a", at: Date()) == nil)
    }

    @Test("The most a call can cost doubles in fast mode, and a picture isn't priced by its bytes")
    func mostACallCanCost() {
        var body: [String: Any] = ["model": "anthropic/claude-opus-5.5", "max_tokens": 1000, "messages": [["role": "user", "content": "Hello"]]]
        let normal = ClaudeSpendGuard.mostItCanCostUSD(body, model: "anthropic/claude-opus-5.5")
        #expect(normal > 0.02 && normal < 0.03)
        body["provider"] = ["order": ["anthropic/fast"]]
        let fast = ClaudeSpendGuard.mostItCanCostUSD(body, model: "anthropic/claude-opus-5.5")
        #expect(fast > normal * 1.9)
        body["messages"] = ["data:image/png;base64," + String(repeating: "A", count: 6_000_000)]
        #expect(ClaudeSpendGuard.mostItCanCostUSD(body, model: "anthropic/claude-opus-5.5") < 0.2)
    }

    @Test("A call that could pass a limit goes nowhere, and says so")
    func refusal() throws {
        ManagedAI.ownKeyOverrideForTesting = .some(ManagedAI.OwnKey(router: .openRouter, key: "sk-or-test-key"))
        defer { ManagedAI.ownKeyOverrideForTesting = nil }
        try Preferences.withStorage(UserDefaults(suiteName: "ClaudeSpendLimitTests-\(UUID().uuidString)")!) {
            func send(_ model: String) throws -> URLRequest {
                var request = URLRequest(url: OpenRouterAPI.chatCompletions)
                request.httpBody = try JSONSerialization.data(withJSONObject: [
                    "model": model, "max_tokens": 50_000, "messages": [["role": "user", "content": "Hello"]],
                ])
                ManagedAI.rewrite(&request)
                return request
            }
            let claude = "anthropic/claude-opus-5.5"
            // No limit: nothing is checked.
            #expect(try send(claude).url?.host == "openrouter.ai")

            Preferences.set(["40@1", "40@15"], for: Prefs.Spend.claudeLimits)
            let gate = ClaudeSpendGuard.shared
            let tag = String("sk-or-test-key".sha256Hex.prefix(10))
            gate.accept(ClaudeSpendReading(keyTag: "other", at: Date(), totalUSD: 0, monthUSD: 0))
            // No count for this key: Claude waits, other models don't.
            #expect(ManagedAI.blockedRouteError(for: try send(claude).url)?.code == ClaudeSpendGuard.errorCode)
            #expect(try send("x-ai/grok-4").url?.host == "openrouter.ai")

            // $1 a call at most (50,000 tokens at $20 a million): room for one, not two.
            gate.accept(ClaudeSpendReading(keyTag: tag, at: Date(), totalUSD: 38.5, monthUSD: 38.5))
            #expect(try send(claude).url?.host == "openrouter.ai")
            let second = try send(claude)
            let error = try #require(ManagedAI.blockedRouteError(for: second.url))
            #expect(error.code == ClaudeSpendGuard.errorCode)
            #expect(error.message.contains("$40"))
            #expect(second.value(forHTTPHeaderField: "Authorization") == nil)
            #expect(!AIBackupModels.shouldTryBackup(after: error))

            // The first cost less than it could have, so the next one fits.
            gate.finished(model: claude, costUSD: 0.1, paidByOwnKey: true)
            #expect(try send(claude).url?.host == "openrouter.ai")
            #expect(!gate.settings.isPaused)

            // OpenRouter's own credits paid: Claude stops until the learner says.
            gate.finished(model: claude, costUSD: 0.1, paidByOwnKey: false)
            #expect(gate.settings.isPaused)
            #expect(ManagedAI.blockedRouteError(for: try send(claude).url)?.message == ClaudeSpendGuard.pausedMessage)
        }
    }
}
