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

    private func takeNext() -> String? {
        current = waiting.isEmpty ? nil : waiting.removeFirst()
        if current == nil { worker = nil }
        return current
    }
}
