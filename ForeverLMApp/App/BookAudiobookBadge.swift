#if os(macOS)
import SwiftUI
import Combine

/// The trailing slot of a book's row: one fixed-width glyph, so the slot lines
/// up down the list and never pushes past the row's edge. At rest it shows a
/// quiet speaker once any chapter has text-to-speech audio, and nothing
/// otherwise: an index or a notes chapter nobody narrates must not hide it.
/// Under the pointer, or while this book is the one speaking, it is the Listen
/// to Book button.
struct BookAudiobookBadge: View {
    /// Chapters text-to-speech could narrate, in reading order.
    let chapterIDs: [String]
    /// Whether the pointer is over the book's row.
    var isRowHovered = false

    /// The slot's width: the play button's own box.
    static let slotWidth: CGFloat = 24

    @State private var readyCount: Int?
    @State private var transport: BookListeningButton.Transport = .idle
    private let speech = ArticleSpeechService.shared

    var body: some View {
        ZStack(alignment: .trailing) {
            if !chapterIDs.isEmpty {
                if isRowHovered || transport != .idle {
                    BookListeningButton(
                        chapterIDs: chapterIDs,
                        transport: transport,
                        readiness: readinessHelp
                    )
                } else if let readinessHelp {
                    Image(systemName: "speaker.wave.2.fill")
                        .zoomedSystemFont(size: 11)
                        .foregroundStyle(.tertiary)
                        .frame(width: Self.slotWidth, height: Self.slotWidth)
                        .help(readinessHelp)
                        .accessibilityLabel("Has audio")
                        .accessibilityValue(readinessHelp)
                }
            }
        }
        .frame(width: Self.slotWidth, alignment: .trailing)
        .task(id: chapterIDs) { await refresh() }
        .onReceive(NotificationCenter.default.publisher(for: ArticleSpeechAudioCache.statusDidChangeNotification)) { notification in
            guard let sourceID = notification.object as? String, chapterIDs.contains(sourceID) else { return }
            Task { await refresh() }
        }
        .onReceive(speech.$isPaused.combineLatest(speech.$isPlaying, speech.$activeArticleID, speech.$preparingArticleID)
            .map { [chapterIDs] paused, playing, active, preparing -> BookListeningButton.Transport in
                if let active, chapterIDs.contains(active), playing { return paused ? .paused : .playing }
                if let preparing, chapterIDs.contains(preparing) { return .preparing }
                return .idle
            }
            .removeDuplicates()
        ) { transport = $0 }
    }

    /// How much of the audiobook is narrated, for the speaker's and the
    /// button's help. Nil while no chapter has audio.
    private var readinessHelp: String? {
        guard let readyCount, readyCount > 0 else { return nil }
        if readyCount == chapterIDs.count { return "Every chapter has audio" }
        return "\(readyCount) of \(chapterIDs.count) chapters have audio"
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

struct BookListeningButton: View {
    enum Transport { case idle, preparing, playing, paused }

    let chapterIDs: [String]
    let transport: Transport
    let readiness: String?
    @Environment(StudioViewModel.self) private var vm
    @State private var starting = false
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
                    await Self.listen(to: chapterIDs, vm: vm)
                }
            }
        } label: {
            Group {
                if starting || transport == .preparing {
                    ProgressView().controlSize(.mini)
                } else {
                    Image(systemName: playing ? "pause.fill" : "play.fill")
                        .zoomedSystemFont(size: 12)
                        .foregroundStyle(transport == .idle ? AnyShapeStyle(.secondary) : AnyShapeStyle(Color.accentColor))
                }
            }
            .frame(width: BookAudiobookBadge.slotWidth, height: BookAudiobookBadge.slotWidth)
        }
        .buttonStyle(.hoverWash)
        .help(readiness.map { "\(label) — \($0)" } ?? label)
        .accessibilityLabel(label)
        .disabled(starting || transport == .preparing)
    }

    /// Plays the book from where the learner left it: the badge's button and
    /// the book menu's Listen to Book.
    static func listen(to chapterIDs: [String], vm: StudioViewModel) async {
        let speech = ArticleSpeechService.shared
        let finished = Set(chapterIDs.filter { vm.completedSourceActivityKinds[$0]?.contains(.listening) == true })
        if let id = await speech.bookPlaybackStart(chapters: chapterIDs, finished: finished),
           let chapter = vm.articlesById[id] {
            speech.startTextToSpeech(article: chapter)
        }
    }
}
#endif
