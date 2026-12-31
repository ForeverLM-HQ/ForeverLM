import Foundation
import Testing
@testable import ForeverLM

/// The learner's monthly limits on Claude: when a month of a limit starts, that
/// only Claude calls add up to what that month has cost, on every device, and
/// that no call leaves the device once a limit is reached.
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

    /// The guard with a storage of its own, two limits and the ledger read.
    private func withGuard(rows: [String] = [], _ body: (ClaudeSpendGuard) throws -> Void) rethrows {
        ManagedAI.ownKeyOverrideForTesting = .some(ManagedAI.OwnKey(router: .openRouter, key: "sk-or-test-key"))
        defer { ManagedAI.ownKeyOverrideForTesting = nil }
        try Preferences.withStorage(UserDefaults(suiteName: "ClaudeSpendLimitTests-\(UUID().uuidString)")!) {
            Preferences.set(["40@1", "40@15"], for: Prefs.Spend.claudeLimits)
            Preferences.set(rows, for: Prefs.Spend.claudeReadings)
            let gate = ClaudeSpendGuard.shared
            gate.reloadForTesting()
            defer { gate.reloadForTesting() }
            try body(gate)
        }
    }

    private func request(_ model: String) throws -> URLRequest {
        var request = URLRequest(url: OpenRouterAPI.chatCompletions)
        request.httpBody = try JSONSerialization.data(withJSONObject: [
            "model": model, "max_tokens": 50_000, "messages": [["role": "user", "content": "Hello"]],
        ])
        return request
    }

    @Test("Each limit adds up its own days, of every device")
    func daysOfEveryDevice() throws {
        let now = Self.date("2027-01-03T12:00:00Z")
        try withGuard(rows: [
            "phone|2026-12-14|9", "phone|2026-12-15|2", "phone|2027-01-01|3",
            // What 1.7.34 kept: OpenRouter's total for every maker's key.
            "0123456789|1798650000|39.36",
        ]) { gate in
            #expect(gate.status(now: now) == nil)
            gate.accept(ledger: [
                (Self.date("2026-12-14T23:59:59Z"), 5), (Self.date("2026-12-15T00:00:00Z"), 1),
                (Self.date("2027-01-02T08:00:00Z"), 0.5), (Self.date("2027-01-02T09:00:00Z"), 0.25),
            ])
            let status = try #require(gate.status(now: now))
            #expect(status.map(\.limit.renewalDay) == [1, 15])
            #expect(status.map(\.spentUSD) == [3.75, 6.75])
            // Reading the ledger again counts nothing twice.
            gate.accept(ledger: [(Self.date("2027-01-02T08:00:00Z"), 0.75)])
            #expect(gate.status(now: now)?.map(\.spentUSD) == [3.75, 6.75])

            // Shared with the account: the other device's days stay, the old rows go.
            let shared = try #require(gate.rowsToShare(over: gate.settings.rows, now: now))
            #expect(shared.count == 6)
            #expect(shared.filter { $0.device == "phone" }.count == 3)
            #expect(shared.compactMap { ClaudeSpendRow(stored: $0.stored) } == shared)
            #expect(gate.rowsToShare(over: shared, now: now) == nil)
            // A device that wrote over them gets them back.
            #expect(gate.rowsToShare(over: shared.filter { $0.device == "phone" }, now: now) == shared)
        }
    }

    @Test("Only Claude's calls are taken from the ledger, and none OpenRouter's credits paid")
    func ledgerCharges() throws {
        let store = try KnowledgeStore(inMemory: true)
        let byok = #"{"cost":0,"is_byok":true}"#
        let rows: [(String, String, String)] = [
            ("claude", "anthropic/claude-opus-5.6", byok),
            ("gpt", "openai/gpt-6.1-terra", byok),
            ("image", "openai/gpt-image-2.6-flare", byok),
            ("gemini", "google/gemini-4-neon", byok),
            ("credits", "anthropic/claude-opus-5.6", #"{"cost":0.5,"is_byok":false}"#),
        ]
        for (id, model, raw) in rows {
            try store.execForTesting("""
                INSERT INTO ai_usage_events (id, provider, model, operation, task, created_at, provider_reported_cost, raw_usage_json)
                VALUES ('\(id)', 'OpenRouter', '\(model)', 'chat_completion', 'chat', 100.0, 0.5, '\(raw)')
            """)
        }
        let charges = try store.loadClaudeCharges(since: Date(timeIntervalSinceReferenceDate: 50))
        #expect(charges.map(\.usd) == [0.5])
        #expect(try store.loadClaudeCharges(since: Date(timeIntervalSinceReferenceDate: 150)).isEmpty)
    }

    @Test("A call that never said its cost counts at what OpenRouter's total grew by")
    func interruptedCall() throws {
        let claude = "anthropic/claude-opus-5.5"
        let start = Self.date("2027-01-03T12:00:00Z")
        func total(_ usd: Double) -> ClaudeSpendGuard.Total { .init(keyTag: "a", usd: usd) }
        try withGuard { gate in
            gate.accept(ledger: [])
            gate.accept(total(100), now: start)
            #expect(try gate.refusal(for: request(claude), now: start) == nil)
            #expect(try gate.refusal(for: request("anthropic/claude-sonnet-5.6"), now: start + 1) == nil)
            // One is stopped; the other finishes and says its cost.
            gate.finished(model: "anthropic/claude-sonnet-5.6", costUSD: 0.2, paidByOwnKey: true, now: start + 30)
            // The app starts again: the stopped one isn't forgotten.
            gate.reloadForTesting()
            gate.accept(ledger: [])
            gate.accept(total(100.5), now: start + 60)
            #expect(gate.status(now: start + 60)?.first?.spentUSD == 0.2)
            gate.accept(total(100.5), now: start + 16 * 60)
            let settled = try #require(gate.status(now: start + 16 * 60)?.first?.spentUSD)
            #expect(abs(settled - 0.5) < 0.000_1)
            // However much the total grew, a call never counts for more than it could cost.
            #expect(try gate.refusal(for: request(claude), now: start + 1000) == nil)
            gate.accept(total(130), now: start + 2000)
            let capped = try #require(gate.status(now: start + 2000)?.first?.spentUSD)
            #expect(capped > 1.4 && capped < 1.7)
        }
    }

    @Test("OpenRouter's key answer gives its total, and an iPhone's answer its cost")
    func parsing() throws {
        let body = Data(#"{"data":{"label":"x","byok_usage":12.5,"byok_usage_monthly":4}}"#.utf8)
        #expect(ClaudeSpendGuard.total(keyInfo: body, keyTag: "a") == .init(keyTag: "a", usd: 12.5))
        #expect(ClaudeSpendGuard.total(keyInfo: Data("{}".utf8), keyTag: "a") == nil)
        withGuard { gate in
            gate.accept(ledger: [])
            let usage: [String: Any] = ["cost": 0, "is_byok": true, "cost_details": ["upstream_inference_cost": 0.3]]
            gate.finished(answer: ["model": "openai/gpt-6.1-terra", "usage": usage])
            gate.finished(answer: ["model": "anthropic/claude-opus-5.6"])
            #expect(gate.status()?.first?.spentUSD == 0)
            gate.finished(answer: ["model": "anthropic/claude-opus-5.6", "usage": usage])
            #expect(gate.status()?.first?.spentUSD == 0.3)
        }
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

    @Test("Once a limit is reached a call goes nowhere, and says so; until then it is sent")
    func refusal() throws {
        let claude = "anthropic/claude-opus-5.5"
        func send(_ model: String) throws -> URLRequest {
            var request = try request(model)
            ManagedAI.rewrite(&request)
            return request
        }
        try withGuard { gate in
            // Nothing counted yet: Claude waits, other models don't.
            #expect(ManagedAI.blockedRouteError(for: try send(claude).url)?.code == ClaudeSpendGuard.errorCode)
            #expect(try send("x-ai/grok-4").url?.host == "openrouter.ai")

            // Up to $1 a call (50,000 tokens at $20 a million), and calls under
            // way: neither counts until it is spent.
            gate.accept(ledger: [(Date(), 39.95)])
            #expect(try send(claude).url?.host == "openrouter.ai")
            #expect(try send(claude).url?.host == "openrouter.ai")

            // The answer that reaches the limit may end above it; the next is refused.
            gate.finished(model: claude, costUSD: 0.1, paidByOwnKey: true)
            let second = try send(claude)
            let error = try #require(ManagedAI.blockedRouteError(for: second.url))
            #expect(error.code == ClaudeSpendGuard.errorCode)
            #expect(error.message.contains("$40 Claude limit is reached"))
            #expect(second.value(forHTTPHeaderField: "Authorization") == nil)
            #expect(!AIBackupModels.shouldTryBackup(after: error))

            #expect(!gate.settings.isPaused)

            // OpenRouter's own credits paid: Claude stops until the learner says.
            gate.finished(model: claude, costUSD: 0.1, paidByOwnKey: false)
            #expect(gate.settings.isPaused)
            #expect(ManagedAI.blockedRouteError(for: try send(claude).url)?.message == ClaudeSpendGuard.pausedMessage)

            // No limit: nothing is checked.
            Preferences.set(nil, for: Prefs.Spend.claudeLimits)
            #expect(try send(claude).url?.host == "openrouter.ai")
        }
    }
}
