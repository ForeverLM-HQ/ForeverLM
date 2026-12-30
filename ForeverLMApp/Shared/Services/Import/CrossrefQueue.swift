import Foundation

/// Every background request to Crossref, one at a time. Slides and reference lists look papers
/// up at the same time, and two paces beside each other had 86 of 285 requests refused
/// (HTTP 429) on 2026-12-30. A refused request waits as long as Crossref says and is sent
/// again, with the others behind it.
actor CrossrefQueue {
    static let shared = CrossrefQueue()

    typealias Send = @Sendable (URLRequest) async throws -> (Data, URLResponse)

    /// From the start of one request to the next: under the rate Crossref gives an app that says
    /// who it is.
    private let interval: TimeInterval
    /// The waits after a refusal that names none. As many refusals are waited out, then the answer stands.
    private let waits: [TimeInterval]
    /// Someone may be waiting for an answer, so a longer Retry-After is not waited out here.
    private static let longestWait: TimeInterval = 30

    private let send: Send
    private var isBusy = false
    private var waiting: [CheckedContinuation<Void, Never>] = []
    private var next = Date.distantPast

    init(interval: TimeInterval = 0.35, waits: [TimeInterval] = [2, 10], send: @escaping Send = { try await URLSession.shared.data(for: $0) }) {
        self.interval = interval
        self.waits = waits
        self.send = send
    }

    static func serves(_ url: URL) -> Bool { url.host() == "api.crossref.org" }

    func data(for request: URLRequest) async throws -> (Data, URLResponse) {
        await enter()
        defer { leave() }
        var refusals = 0
        while true {
            let delay = next.timeIntervalSinceNow
            if delay > 0 { try await Task.sleep(for: .seconds(delay)) }
            try Task.checkCancellation()
            next = Date().addingTimeInterval(interval)
            let (data, response) = try await send(request)
            guard let http = response as? HTTPURLResponse, http.statusCode == 429 else { return (data, response) }
            let asked = http.value(forHTTPHeaderField: "Retry-After").flatMap(TimeInterval.init)
            guard refusals < waits.count, asked ?? 0 <= Self.longestWait else { return (data, response) }
            next = Date().addingTimeInterval(max(asked ?? waits[refusals], interval))
            refusals += 1
        }
    }

    private func enter() async {
        guard isBusy else {
            isBusy = true
            return
        }
        await withCheckedContinuation { waiting.append($0) }
    }

    /// Hands the turn to the one that waited longest.
    private func leave() {
        if waiting.isEmpty { isBusy = false } else { waiting.removeFirst().resume() }
    }
}

/// Whether a lookup made of several requests had one that got no answer. "No paper fits" is only
/// true when all of them were answered.
final class UnansweredRequests: @unchecked Sendable {
    @TaskLocal static var current: UnansweredRequests?

    private let lock = AppLock()
    private var count = 0

    func add() { lock.withLock { count += 1 } }
    var isEmpty: Bool { lock.withLock { count == 0 } }
}
