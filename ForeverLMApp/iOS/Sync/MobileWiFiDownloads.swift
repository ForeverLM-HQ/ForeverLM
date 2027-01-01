import BackgroundTasks
import Foundation
import Network
import OSLog

// What the phone downloads that nobody is waiting for, and when it may (product owner, 2026-12-21: the app
// should not use so much 5G, and should bring things in over Wi-Fi in the background instead).
//
// The library's records sync on any connection: they are a few megabytes a day, and a library that is behind
// is wrong. Files are not: a paper is around ten megabytes, a narration tens. So a file the learner opens is
// fetched at once, on whatever connection there is, and every other file (the search index's texts, a space's
// "Download all files", what they are likely to open next) waits for Wi-Fi.

/// The connection the phone is on, as far as a download nobody asked for cares.
struct MobileConnection: Equatable, Sendable {
    var isConnected: Bool
    var usesCellular: Bool
    var isExpensive: Bool
    var isConstrained: Bool
    var isLowPower: Bool

    /// Cellular is asked for by name and not only through `isExpensive`: with "Allow More Data on 5G" on, iOS
    /// says a 5G connection is not expensive. A hotspot is Wi-Fi that is expensive, and Low Data Mode is
    /// `isConstrained`.
    var allowsUnaskedDownloads: Bool {
        isConnected && !usesCellular && !isExpensive && !isConstrained && !isLowPower
    }

    /// The connection now, then each change to it, until the caller stops listening.
    static func updates() -> AsyncStream<MobileConnection> {
        AsyncStream(bufferingPolicy: .bufferingNewest(1)) { continuation in
            let monitor = NWPathMonitor()
            monitor.pathUpdateHandler = { path in
                continuation.yield(MobileConnection(
                    isConnected: path.status == .satisfied, usesCellular: path.usesInterfaceType(.cellular),
                    isExpensive: path.isExpensive, isConstrained: path.isConstrained,
                    isLowPower: ProcessInfo.processInfo.isLowPowerModeEnabled
                ))
            }
            continuation.onTermination = { _ in monitor.cancel() }
            monitor.start(queue: DispatchQueue(label: "com.foreverlm.mobile.connection"))
        }
    }

    /// Whether a file nobody is waiting for may be fetched now. Asked before every file, from a fresh monitor, so
    /// a pass that began at home stops at the door. False for a cancelled caller.
    static func allowsUnaskedDownloads() async -> Bool {
        for await connection in updates() { return connection.allowsUnaskedDownloads }
        return false
    }
}

/// What the learner is likely to open next, read from the replica's index alone.
enum MobileFetchAheadPlan {
    static let plannedLimit = 12
    static let readLimit = 12
    static let pageLimit = 40
    static let readWindow: TimeInterval = 7 * 86_400
    static let pageWindow: TimeInterval = 30 * 86_400

    struct Wanted: Equatable, Sendable {
        var sourceIDs: [String]
        var pageIDs: [String]
    }

    /// The sources on the Schedule through tomorrow and not done, the latest day first; then those read in the
    /// last week, the latest first; and the Pages and concept cards changed in the last month, the newest first.
    static func wanted(now: Date, calendar: Calendar = .current, in connection: SQLiteConnection) throws -> Wanted {
        func milliseconds(_ date: Date) -> Int64 { Int64(date.timeIntervalSince1970 * 1_000) }
        var sources: [String] = []
        func add(_ id: String?) {
            if let id, !sources.contains(id) { sources.append(id) }
        }
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: now) ?? now
        try connection.query("""
            SELECT source_id FROM m_placements WHERE zone_key = ? AND state = 'active' AND completed_at IS NULL AND day <= ?
            ORDER BY day DESC, order_key, id LIMIT ?
        """, [.text(MobileProjection.libraryKey), .text(MobilePlacementDay.day(tomorrow, calendar: calendar)), .integer(Int64(plannedLimit))]) {
            add($0.text(0))
        }
        try connection.query("""
            SELECT target_id FROM m_reading_states WHERE zone_key = ? AND target_kind = 'source' AND last_read_at >= ?
            ORDER BY last_read_at DESC, target_id LIMIT ?
        """, [.text(MobileProjection.libraryKey), .integer(milliseconds(now.addingTimeInterval(-readWindow))), .integer(Int64(readLimit))]) {
            add($0.text(0))
        }
        var pages: [String] = []
        try connection.query("""
            SELECT DISTINCT id, edited_at FROM m_artifacts
            WHERE body_hash IS NOT NULL AND COALESCE(status, '') <> 'archived' AND COALESCE(is_draft, 0) = 0 AND edited_at >= ?
            ORDER BY edited_at DESC, id LIMIT ?
        """, [.integer(milliseconds(now.addingTimeInterval(-pageWindow))), .integer(Int64(pageLimit))]) {
            if let id = $0.text(0), !pages.contains(id) { pages.append(id) }
        }
        return Wanted(sourceIDs: sources, pageIDs: pages)
    }
}

/// Fetches what `MobileFetchAheadPlan` names into the satellites' cache, so opening it later, on the train or
/// between two sets, reads the disk. A cache like any other satellite's: iOS may take it back, and the next pass
/// brings it again.
actor MobileFetchAhead {
    private static let logger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "ForeverLM", category: "MobileFetchAhead")
    /// A larger file (a scanned book) waits until it is opened.
    static let fileLimit: Int64 = 80_000_000
    /// What one pass may bring in.
    static let passLimit: Int64 = 400_000_000

    /// How long a pass that found nothing to fetch stands: every write's round asks for a pass.
    static let quietInterval: TimeInterval = 15 * 60

    let satellites: MobileSatellites
    private var running = false
    private var quietUntil = Date.distantPast

    init(satellites: MobileSatellites) {
        self.satellites = satellites
    }

    /// Fetches the wanted files the phone does not hold, asking `allowsDownload` before each. Returns how many it
    /// fetched.
    @discardableResult
    func run(now: Date = Date(), allowsDownload: @Sendable () async -> Bool) async -> Int {
        guard !running, now >= quietUntil else { return 0 }
        running = true
        defer { running = false }
        // Nothing is looked up on a connection that may fetch none of it.
        guard await allowsDownload() else { return 0 }
        var fetched = 0
        var bytes: Int64 = 0
        do {
            let wanted = try await satellites.projection.replica.read { try MobileFetchAheadPlan.wanted(now: now, in: $0.connection) }
            for satellite in try await files(wanted) {
                let size = satellite.file.size ?? 0
                guard size <= Self.fileLimit, bytes + size <= Self.passLimit, await satellites.localURL(satellite) == nil else { continue }
                guard await allowsDownload() else { return fetched }
                do {
                    _ = try await satellites.url(satellite)
                    fetched += 1
                    bytes += size
                } catch {
                    Self.logger.error("A file was not fetched ahead: \(String(describing: error), privacy: .public)")
                }
            }
        } catch {
            Self.logger.error("What to fetch ahead could not be read: \(String(describing: error), privacy: .public)")
        }
        if fetched == 0 { quietUntil = now.addingTimeInterval(Self.quietInterval) }
        return fetched
    }

    /// The files the Reader opens of each source (its text, its document, its illustrated page), and each Page's body.
    private func files(_ wanted: MobileFetchAheadPlan.Wanted) async throws -> [MobileSatellite] {
        var found: [MobileSatellite] = []
        var seen = Set<String>()
        func add(_ satellite: MobileSatellite?) {
            // A file only one Mac holds (`sync.originals`) is not on the server.
            guard let satellite, satellite.file.heldBy == nil, seen.insert(satellite.file.hash).inserted else { return }
            found.append(satellite)
        }
        for id in wanted.sourceIDs {
            for role in ["text", "readerHTML", "pdf"] {
                add(try await satellites.source(id) { $0 == role })
            }
        }
        for id in wanted.pageIDs {
            add(try await satellites.locate(.artifact, id: id) { $0.fields["body"].flatMap(FileRef.init(json:)) })
        }
        return found
    }
}

/// The overnight pass: iOS wakes the app while the phone is charging and idle, and on Wi-Fi it syncs the library
/// and brings in what the day will ask for, so the day itself needs little of the cellular plan. iOS chooses the
/// moment and may choose none; the same passes run whenever the app is open on Wi-Fi.
enum MobileWiFiSyncTask {
    static let identifier = "com.foreverlm.mobile.wifi-sync"
    private static let logger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "ForeverLM", category: "MobileWiFiSync")
    /// How long after the app leaves the screen the pass may run, and how long after a pass the next may.
    static let delay: TimeInterval = 30 * 60
    static let interval: TimeInterval = 6 * 3_600

    /// Must run before the app finishes launching; the app's `init` calls it.
    static func register() {
        BGTaskScheduler.shared.register(forTaskWithIdentifier: identifier, using: nil) { task in
            let completion = Completion(task)
            let work = Task(priority: .utility) {
                let ran = await run()
                schedule(after: ran ? interval : delay)
                completion.finish(success: ran)
            }
            // The answer is given here rather than when the work notices: a file part under way does not stop
            // at once, and iOS ends an app that has not answered within seconds.
            task.expirationHandler = {
                work.cancel()
                schedule(after: delay)
                completion.finish(success: false)
            }
        }
    }

    /// Asks iOS for the next pass, replacing the one asked for before.
    static func schedule(after seconds: TimeInterval = delay) {
        guard MobileSyncSession.isEnabled else { return }
        Task.detached(priority: .utility) {
            let request = BGProcessingTaskRequest(identifier: identifier)
            request.requiresNetworkConnectivity = true
            request.requiresExternalPower = true
            request.earliestBeginDate = Date(timeIntervalSinceNow: seconds)
            do {
                try BGTaskScheduler.shared.submit(request)
            } catch {
                logger.error("The Wi-Fi sync could not be scheduled: \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    /// One pass; false when the phone was not on Wi-Fi or the library cannot sync, so it is asked for again soon.
    private static func run() async -> Bool {
        guard await MobileConnection.allowsUnaskedDownloads() else { return false }
        // The account gate every launch waits for: without an account CloudKit traps on the container.
        guard ManagedAI.hasAccountAccess, let session = await MobileSyncSession.startIfEnabled() else { return false }
        await session.catchUp(within: .seconds(180))
        while !Task.isCancelled, await session.downloadUnasked() > 0 {}
        guard !Task.isCancelled else { return false }
        await fetchTodaysCardPictures()
        await MobileAudioReviewViewModel.shared.prefetchNarrationsInBackground()
        await MobileAudioReviewViewModel.shared.continueAudiobooksOvernight()
        return !Task.isCancelled
    }

    /// The pictures of today's cards: a card on a paper's page is drawn from the paper's whole PDF.
    private static func fetchTodaysCardPictures() async {
        do {
            _ = try await MobileCloudSourceCatalog.shared.loadSources()
        } catch {
            logger.error("Today's cards could not be read: \(error.localizedDescription, privacy: .public)")
            return
        }
        let deal = await MobileCardReviewSession.Backend.live().deal(.today, .today, Date())
        for card in deal.cards {
            guard await MobileConnection.allowsUnaskedDownloads() else { return }
            await MobileMemoryCardImageRenderer.shared.fetchAhead([card])
        }
    }

    /// Answers iOS once, whichever of the work and the expiration comes first.
    private final class Completion: @unchecked Sendable {
        private let lock = AppLock()
        private var task: BGTask?

        init(_ task: BGTask) { self.task = task }

        func finish(success: Bool) {
            let waiting = lock.withLock { () -> BGTask? in
                defer { task = nil }
                return task
            }
            waiting?.setTaskCompleted(success: success)
        }
    }
}
