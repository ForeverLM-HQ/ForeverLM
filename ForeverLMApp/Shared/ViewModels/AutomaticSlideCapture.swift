import Foundation

/// The videos whose slides are being taken without anyone asking, one at a time.
///
/// Only the order lives here; `StudioViewModel.captureSlidesAutomatically(for:)`
/// decides which videos get in and does the work. One at a time, because each
/// capture streams parts of a video, and a playlist can bring in sixty at once.
@MainActor
@Observable
final class AutomaticSlideCapture {
    /// The video being read right now, for the reader's status line.
    private(set) var current: String?
    /// Videos asked for while their transcript was still being fetched, and whether
    /// the learner had opened them. The end of that fetch brings them back
    /// (`StudioViewModel.transcriptFetchEnded(for:)`).
    @ObservationIgnored var awaitingTranscript: [String: Bool] = [:]
    /// Reads a talk's slides, or throws `videoShowsNoSlides`. A test puts its own here.
    @ObservationIgnored var readSlides: @MainActor (StudioArticle) async throws -> [SlideFrameExtraction.SlideFrame] = { video in
        try await YouTubeSlideExtractionService.shared.extractSlides(
            from: video.url,
            sourceID: video.id,
            videoTitle: video.title,
            onlyIfTalkHasSlides: true
        )
    }
    /// Takes the frames of a stored deck again, or throws. A test puts its own here.
    @ObservationIgnored var retakes: @MainActor (StudioArticle, [YouTubeSlideFrameContext]) async throws -> [SlideFrameExtraction.Retake] = { video, slides in
        try await YouTubeSlideExtractionService.shared.retakes(of: slides, videoURL: video.url)
    }
    /// How the last look at each video ended, until the library sweep has read it.
    @ObservationIgnored var outcomes: [String: Outcome] = [:]
    /// Whether the library is being gone through (`StudioViewModel.captureSlidesOfStoredTalks()`),
    /// and the earliest time to do so again.
    @ObservationIgnored var isSweeping = false
    @ObservationIgnored var nextSweep = Date.distantPast
    /// Whether the decks taken before slides were cut out are being gone through
    /// (`StudioViewModel.cutOutSlidesOfStoredTalks()`), the decks being cut now, and
    /// those that could not be this launch.
    @ObservationIgnored var isCuttingStoredTalks = false
    @ObservationIgnored var cutting: Set<String> = []
    @ObservationIgnored var uncut: Set<String> = []
    /// The same for slides that build up (`StudioViewModel.joinSlideStepsOfStoredTalks()`):
    /// the decks that could not be this launch, whether it may go on, which needs no
    /// network or room, and how long it rests after each deck. A test puts its own here.
    @ObservationIgnored var isJoiningSteps = false
    @ObservationIgnored var unjoined: Set<String> = []
    @ObservationIgnored var mayJoinSteps: @MainActor () -> Bool = {
        !ForeverLMRuntimeIdentity.isTestHost && ScheduledTaskWakeKeeper.isOnPower && !ProcessInfo.processInfo.isLowPowerModeEnabled
    }
    @ObservationIgnored var pauseBetweenDecks: Duration = .seconds(2)
    /// Tells what the slide is in each frame. A test puts its own here.
    @ObservationIgnored var judge = SlideDeckCutting.judge
    /// Between two videos of the library, so YouTube is asked at an easy pace.
    @ObservationIgnored var pause: Duration = .seconds(15)
    /// Before asking again whether it may go on.
    static let waitForRoom: Duration = .seconds(600)
    /// Whether this Mac has the network, power and room for it, and is plugged in. A test puts its own here.
    @ObservationIgnored var mayReadStoredTalks: @MainActor () async -> Bool = AutomaticSlideCapture.thisMacHasRoom
    @ObservationIgnored private var waiting: [String] = []
    @ObservationIgnored private var worker: Task<Void, Never>?

    /// Runs `work` for `sourceID` after the ones before it. A video already
    /// waiting is not added twice; one the learner just opened (`first`) goes ahead.
    func add(_ sourceID: String, first: Bool, work: @escaping @MainActor (String) async -> Void) {
        guard current != sourceID else { return }
        if let place = waiting.firstIndex(of: sourceID) {
            guard first else { return }
            waiting.remove(at: place)
        }
        waiting.insert(sourceID, at: first ? 0 : waiting.count)
        guard worker == nil else { return }
        worker = Task { [weak self] in
            while let self, let next = self.takeNext() {
                await work(next)
            }
        }
    }

    enum Outcome { case done, failed, offline }

    /// Returns once no video is being read or waiting.
    func finish() async {
        while let worker { await worker.value }
    }

    /// A talk's slides take 5 to 15 MB, so a library of them waits for room.
    static let roomNeeded: Int64 = 5_000_000_000

    private static func thisMacHasRoom() async -> Bool {
        guard !ForeverLMRuntimeIdentity.isTestHost, ScheduledTaskWakeKeeper.isOnPower,
              !ProcessInfo.processInfo.isLowPowerModeEnabled else { return false }
        let room = try? URL.homeDirectory.resourceValues(forKeys: [.volumeAvailableCapacityForOpportunisticUsageKey])
            .volumeAvailableCapacityForOpportunisticUsage
        guard let room, room >= roomNeeded else { return false }
        return await NetworkPathAvailability.shared.allowsBackgroundDownloads()
    }

    private func takeNext() -> String? {
        current = waiting.isEmpty ? nil : waiting.removeFirst()
        if current == nil { worker = nil }
        return current
    }
}
