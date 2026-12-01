#if os(macOS)
import SwiftUI
import Combine

/// The speaker badge on a book's row: filled when every readable chapter has
/// text-to-speech audio, dimmed with a count while some do, absent otherwise.
/// Chapter rows already wear the same speaker once their audio lands; this is
/// the book-level answer to "is the audiobook done", without expanding it.
struct BookAudiobookBadge: View {
    /// Chapters text-to-speech could narrate, in reading order.
    let chapterIDs: [String]

    @State private var readyCount: Int?

    var body: some View {
        HStack(spacing: 4) {
            if !chapterIDs.isEmpty {
                BookListeningButton(chapterIDs: chapterIDs)
            }
            if let readyCount, !chapterIDs.isEmpty {
                if readyCount == chapterIDs.count {
                    Image(systemName: "speaker.wave.2.fill")
                        .zoomedSystemFont(size: 11)
                        .foregroundStyle(Color.accentColor)
                        .help("Audiobook ready: every chapter has text-to-speech audio")
                        .accessibilityLabel("Audiobook ready")
                } else if readyCount > 0 {
                    Image(systemName: "speaker.wave.2")
                        .zoomedSystemFont(size: 11)
                        .foregroundStyle(.secondary)
                        .help("\(readyCount) of \(chapterIDs.count) chapters have text-to-speech audio")
                        .accessibilityLabel("\(readyCount) of \(chapterIDs.count) chapters have audio")
                }
            }
        }
        .task(id: chapterIDs) { await refresh() }
        .onReceive(NotificationCenter.default.publisher(for: ArticleSpeechAudioCache.statusDidChangeNotification)) { notification in
            guard let sourceID = notification.object as? String, chapterIDs.contains(sourceID) else { return }
            Task { await refresh() }
        }
    }

    /// Stats one marker file per chapter, so it runs off the main actor the
    /// way the chapter rows' own badge does.
    private func refresh() async {
        let ids = chapterIDs
        let count = await Task.detached(priority: .utility) {
            ids.filter { ArticleSpeechAudioCache.hasCachedAudio(sourceID: $0) }.count
        }.value
        readyCount = count
    }
}
private struct BookListeningButton: View {
    let chapterIDs: [String]
    @Environment(StudioViewModel.self) private var vm
    @State private var starting = false
    private enum Transport { case idle, preparing, playing, paused }
    @State private var transport: Transport = .idle
    private let speech = ArticleSpeechService.shared

    var body: some View {
        let playing = transport == .playing
        let label = playing ? "Pause Book" : "Listen to Book"
        Button {
            if transport != .idle {
                speech.pauseOrResume()
            } else {
                Task {
                    starting = true
                    defer { starting = false }
                    let finished = Set(chapterIDs.filter { vm.completedSourceActivityKinds[$0]?.contains(.listening) == true })
                    if let id = await speech.bookPlaybackStart(chapters: chapterIDs, finished: finished),
                       let chapter = vm.articlesById[id] {
                        speech.startTextToSpeech(article: chapter)
                    }
                }
            }
        } label: {
            Image(systemName: playing ? "pause.fill" : "play.fill")
                .frame(width: 24, height: 24)
        }
        .buttonStyle(.hoverWash)
        .help(label)
        .accessibilityLabel(label)
        .disabled(starting || transport == .preparing)
        .onReceive(speech.$isPaused.combineLatest(speech.$isPlaying, speech.$activeArticleID, speech.$preparingArticleID)
            .map { paused, playing, active, preparing -> Transport in
                if let active, chapterIDs.contains(active), playing { return paused ? .paused : .playing }
                if let preparing, chapterIDs.contains(preparing) { return .preparing }
                return .idle
            }
            .removeDuplicates()
        ) { transport = $0 }
    }
}
#endif
