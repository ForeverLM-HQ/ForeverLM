#if os(macOS)
import Foundation
import SwiftUI

enum TextToSpeechSettingsNavigation {
    static func open() {
        NotificationCenter.default.post(name: .requestOpenStudioSettings, object: SettingsPane.aiTextToSpeech)
    }
}

/// A source row's narration mark: a spinner while the narration is made, then
/// a grey speaker (a state mark: "Lists are monochrome", docs/ui-design.md)
/// and the trash that deletes it. The trash shows only while the pointer is
/// over the row, in a slot that keeps its size so the speaker never moves
/// (product owner, 2026-10-06, "kind of like the chatgpt app"); the row's
/// right-click menu and the Reader's ⋯ have Delete Cached Audio as well.
struct ArticleSpeechCacheDeleteButton: View {
    let sourceID: String
    var speech: ArticleSpeechService? = nil
    var showsSpeakerIcon = false
    /// The hosting row's hover, which reveals the trash. A host with no row
    /// hover leaves it drawn.
    var isRowHovered = true

    @State private var hasCached = false
    @State private var showConfirmation = false
    @ObservedObject private var audioQueue = SourceAudioGenerationQueue.shared

    var body: some View {
        Group {
            if audioQueue.isGenerating(sourceID) {
                // The same slot the speaker badge takes once the narration
                // lands, so a source shows where it is without opening a menu.
                ProgressView()
                    .controlSize(.mini)
                    .help(makingHelp)
                    .accessibilityLabel(SourceNarrationState.makingLine)
            } else if hasCached {
                HStack(spacing: 4) {
                    if showsSpeakerIcon {
                        Image(systemName: "speaker.wave.2.fill")
                            .zoomedSystemFont(size: 11)
                            .foregroundStyle(.secondary)
                            .help("Narration ready")
                    }

                    // Faded rather than removed, so the slot keeps its size
                    // and the dialog it presents outlives the pointer leaving.
                    Button {
                        showConfirmation = true
                    } label: {
                        Image(systemName: "trash")
                            .zoomedSystemFont(size: showsSpeakerIcon ? 11 : 13)
                    }
                    .buttonStyle(.hoverWash(inset: -3))
                    .help("Delete cached text-to-speech audio")
                    .accessibilityLabel("Delete Cached Audio")
                    .opacity(isRowHovered ? 1 : 0)
                    .confirmationDialog(
                        "Delete cached text-to-speech audio?",
                        isPresented: $showConfirmation,
                        titleVisibility: .visible
                    ) {
                        Button("Delete", role: .destructive) {
                            deleteCachedAudio()
                        }
                    }
                }
            }
        }
        .onAppear {
            refreshCacheStatus()
        }
        .onReceive(NotificationCenter.default.publisher(for: ArticleSpeechAudioCache.statusDidChangeNotification)) { notification in
            guard notification.object as? String == sourceID else { return }
            refreshCacheStatus()
        }
    }

    /// "Making narration, this takes a while", with the share done once there
    /// is one: the Reader's line for the same state.
    private var makingHelp: String {
        let state = SourceNarrationState(
            hasNarration: false,
            isMaking: true,
            progress: audioQueue.progressBySourceID[sourceID]
        )
        return state.statusLine(stage: ArticleSpeechService.shared.narrationStages[sourceID])
            ?? SourceNarrationState.makingLine
    }

    private func refreshCacheStatus() {
        Task {
            let cached = await Task.detached {
                ArticleSpeechAudioCache.hasCachedAudio(sourceID: sourceID)
            }.value
            await MainActor.run {
                hasCached = cached
            }
        }
    }

    private func deleteCachedAudio() {
        Task {
            await ArticleSpeechCacheDeletion.delete(sourceID: sourceID, speech: speech)
            hasCached = false
        }
    }
}

/// Deleting a source's narration: the row's trash, the Reader's ⋯ and the
/// row's right-click menu.
@MainActor
enum ArticleSpeechCacheDeletion {
    /// Delete Cached Audio from a menu with no view to present a dialog from
    /// (a source row's right-click): the question is asked over the window in
    /// front, as `PageSpaceNamePrompt` asks for a name.
    static func confirm(sourceID: String, speech: ArticleSpeechService?) {
        let alert = NSAlert()
        alert.messageText = "Delete cached text-to-speech audio?"
        alert.addButton(withTitle: "Delete")
        alert.addButton(withTitle: "Cancel")
        alert.buttons.first?.hasDestructiveAction = true
        let finish: (NSApplication.ModalResponse) -> Void = { response in
            guard response == .alertFirstButtonReturn else { return }
            Task { await delete(sourceID: sourceID, speech: speech) }
        }
        if let window = NSApp.keyWindow ?? NSApp.mainWindow {
            alert.beginSheetModal(for: window, completionHandler: finish)
        } else {
            AppModal.show(alert, then: finish)
        }
    }

    /// Stops the narration if it is playing or being made, then removes it.
    static func delete(sourceID: String, speech: ArticleSpeechService?) async {
        if speech?.activeArticleID == sourceID {
            speech?.stop()
        }
        speech?.cancelBackgroundGeneration(sourceID: sourceID)
        await Task.detached {
            ArticleSpeechAudioCache.deleteCachedAudio(sourceID: sourceID)
        }.value
    }
}

/// What the strip's Listening icon says on hover and to VoiceOver: what the
/// audio is doing, then the source's title.
enum StudioListeningLine {
    static func text(title: String?, preparationStatus: String?, isPreparing: Bool, isPaused: Bool) -> String {
        let state = isPreparing
            ? (preparationStatus ?? "Preparing audio…")
            : (isPaused ? "Paused" : "Listening")
        guard let title, !title.isEmpty else { return state }
        return "\(state) · \(title)"
    }
}

/// The player belongs to the whole app. A new narration, however, can only
/// come from a saved source visible in the window where Listen was clicked.
struct StudioListeningOptions {
    struct Choice: Identifiable {
        enum State { case ready, making, waitingForText }
        let article: StudioArticle
        let state: State
        var id: String { article.id }
    }

    let playingID: String?
    let choices: [Choice]

    init(articles: [StudioArticle], playingID: String?, isMaking: (String) -> Bool) {
        self.playingID = playingID
        choices = articles.compactMap { article in
            guard article.id != playingID else { return nil }
            if ArticleSpeechContent.canAttemptRead(article) {
                return Choice(article: article, state: isMaking(article.id) ? .making : .ready)
            }
            guard article.sourceType == .paper, article.cachedHasUsablePDF else { return nil }
            return Choice(article: article, state: .waitingForText)
        }
    }

    @MainActor
    init(articles: [StudioArticle], speech: ArticleSpeechService, queue: SourceAudioGenerationQueue) {
        self.init(articles: articles, playingID: speech.narratingArticleID) { id in
            speech.isMakingNarration(id) || queue.item(for: id)?.status.isActive == true
        }
    }

    var isVisible: Bool { playingID != nil || !choices.isEmpty }

    /// A single click starts an unambiguous source. Never interrupt another
    /// session (including a paused one), or guess between two open readers.
    var startOnClick: StudioArticle? {
        guard playingID == nil, choices.count == 1, choices[0].state == .ready else { return nil }
        return choices[0].article
    }
}

/// The strip stays put when the sidebar folds. Use the readers' own record
/// of what is visible, including side readers but excluding tabs behind others.
struct StudioListeningButton: View {
    @Environment(StudioViewModel.self) private var vm
    @Environment(StudioWindowState.self) private var windowState

    var body: some View {
        let articles = windowState.readerSourceIDsOnScreen.compactMap { vm.articlesById[$0] }
            .sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
        ReaderListeningButton(speech: .shared, articles: articles)
    }
}

/// One speaker for both Listen and the player. Keeping the same button
/// mounted through preparation, playback and pause keeps the popover anchored.
struct ReaderListeningButton: View {
    @Environment(StudioViewModel.self) private var vm
    @ObservedObject var speech: ArticleSpeechService
    let articles: [StudioArticle]
    @ObservedObject private var audioQueue = SourceAudioGenerationQueue.shared
    @State private var isShowingPlayer = false

    var body: some View {
        let options = StudioListeningOptions(articles: articles, speech: speech, queue: audioQueue)
        if options.isVisible {
            let line = label(for: options)
            Button {
                if !isShowingPlayer, let article = options.startOnClick {
                    speech.listen(to: article)
                }
                isShowingPlayer.toggle()
            } label: {
                RailGlyph(
                    systemImage: speech.isPaused ? "speaker" : "speaker.wave.2",
                    isSelected: options.playingID != nil || isShowingPlayer
                )
                .contentShape(Rectangle())
            }
            .buttonStyle(.hoverWash(cornerRadius: 7, inset: 0))
            // A quick click can beat the delayed tooltip. Keep it off the player.
            .railTooltip(isShowingPlayer ? "" : line)
            .accessibilityLabel(line)
            .accessibilityHint(options.startOnClick == nil ? "Shows the player" : "Starts listening and shows the player")
            .accessibilityIdentifier("rail.listening")
            .popover(isPresented: $isShowingPlayer, arrowEdge: .trailing) {
                VStack(spacing: 0) {
                    if let sourceID = options.playingID {
                        StudioAudiobookPlayer(
                            speech: speech,
                            sourceID: sourceID,
                            afterOpeningSource: { isShowingPlayer = false }
                        )
                    }
                    if !options.choices.isEmpty {
                        if options.playingID != nil { Divider() }
                        VStack(alignment: .leading, spacing: 4) {
                            ForEach(options.choices) { choice in
                                sourceRow(choice)
                            }
                        }
                        .padding(12)
                    }
                }
                .frame(width: 340)
                .environment(vm)
            }
            .onChange(of: options.playingID) { _, id in
                if id == nil { isShowingPlayer = false }
            }
            .onDisappear { isShowingPlayer = false }
            .transition(.opacity)
        }
    }

    private func label(for options: StudioListeningOptions) -> String {
        if options.playingID != nil {
            return StudioListeningLine.text(
                title: speech.nowPlayingTitle,
                preparationStatus: speech.preparationStatus,
                isPreparing: speech.preparingArticleID != nil || speech.isWaitingForFirstChunk,
                isPaused: speech.isPaused
            )
        }
        guard options.choices.count == 1, let choice = options.choices.first else {
            return "Choose a source to listen to"
        }
        switch choice.state {
        case .ready: return "Listen · \(vm.standaloneTitle(for: choice.article))"
        case .waitingForText: return "Listen (text not ready)"
        case .making: return narrationStatus(for: choice.id)
        }
    }

    private func narrationState(for sourceID: String) -> SourceNarrationState {
        SourceNarrationState(
            hasNarration: false,
            isMaking: true,
            progress: speech.backgroundGenerationProgress[sourceID]
        )
    }

    private func narrationStatus(for sourceID: String) -> String {
        narrationState(for: sourceID).statusLine(stage: speech.narrationStages[sourceID])
            ?? SourceNarrationState.makingLine
    }

    @ViewBuilder
    private func sourceRow(_ choice: StudioListeningOptions.Choice) -> some View {
        let title = vm.standaloneTitle(for: choice.article)
        if choice.state == .making {
            HStack {
                ProgressView(value: narrationState(for: choice.id).fraction)
                    .progressViewStyle(.circular)
                    .controlSize(.small)
                VStack(alignment: .leading, spacing: 3) {
                    Text(title)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(narrationStatus(for: choice.id))
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("reader.narrationMaking")
                }
                .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
                .help(SourceNarrationState.makingHelp)
                Button {
                    speech.stopMakingNarration(sourceID: choice.id)
                } label: {
                    Image(systemName: "xmark").frame(width: 24, height: 24).contentShape(Rectangle())
                }
                .buttonStyle(.hoverWash)
                .help("Stop making narration")
                .accessibilityLabel("Stop making narration")
                .accessibilityIdentifier("reader.narrationStop")
            }
        } else {
            Button {
                speech.listen(to: choice.article)
            } label: {
                HStack {
                    Image(systemName: "speaker.wave.2")
                    Text(choice.state == .ready ? "Listen · \(title)" : "Text not ready · \(title)")
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
                }
                .padding(6)
                .contentShape(Rectangle())
            }
            .buttonStyle(.hoverWash)
            .disabled(choice.state == .waitingForText)
        }
    }
}

/// The listening session's work that belongs to no view of it: chapter
/// auto-advance and the error alert. Every Studio window mounts one, drawing
/// nothing; the alert shows in the window used last alone, where it showed in
/// every window at once.
struct StudioListeningSessionHost: View {
    @Environment(StudioViewModel.self) private var vm
    @Environment(StudioWindowState.self) private var windowState
    @ObservedObject private var speech = ArticleSpeechService.shared

    var body: some View {
        let isActiveWindow = StudioWindowRegistry.shared.activeState === windowState
        Color.clear
            .frame(width: 0, height: 0)
            .accessibilityHidden(true)
            .onChange(of: speech.finishedListeningArticleID) { _, sourceID in
                guard let sourceID else { return }
                // A visible book reader gets the first chance to follow its native
                // Contents order, which can differ from stored chapter order. If no
                // reader consumes the event this turn, continue from the library
                // order so background listening still flows into the next chapter.
                Task { @MainActor in
                    await Task.yield()
                    guard speech.finishedListeningArticleID == sourceID else { return }
                    continueBookAfterFinishedChapter(sourceID)
                }
            }
            .alert("Couldn\u{2019}t Read This Aloud", isPresented: Binding(
                get: { isActiveWindow && speech.errorMessage != nil },
                set: { if !$0 { speech.errorMessage = nil } }
            )) {
                Button(speech.errorSuggestsProviderSwitch ? "Switch Voice Provider" : "Text to Speech Settings") {
                    speech.errorMessage = nil
                    TextToSpeechSettingsNavigation.open()
                }
                Button("OK", role: .cancel) {
                    speech.errorMessage = nil
                }
            } message: {
                Text(speech.errorMessage ?? "")
            }
    }

    private func continueBookAfterFinishedChapter(_ sourceID: String) {
        guard let finished = vm.articlesById[sourceID],
              let group = finished.parentGroup else {
            _ = speech.consumeFinishedListening(articleID: sourceID)
            return
        }
        let chapters = vm.bookChapterArticlesInOrder(for: group)
        guard speech.consumeFinishedListening(articleID: sourceID),
              let index = chapters.firstIndex(where: { $0.id == sourceID }) else { return }
        // Into the audiobook's next chapter, never into the notes or the
        // index, which would be made and paid for.
        let audiobook = Set(ArticleSpeechContent.audiobookChapters(chapters).map(\.id))
        guard let next = chapters[(index + 1)...].first(where: { audiobook.contains($0.id) }) else { return }
        let followsVisibleReader = vm.selectedArticleId == sourceID
        Task {
            if followsVisibleReader {
                await vm.selectReaderSource(next.id)
            }
            speech.startTextToSpeech(article: next)
        }
    }
}

/// The player for the narrated source — title, chapter skip, transport,
/// options, stop and the scrubber — in the strip's Listening popover
/// (`StudioListeningButton`). Its title opens the source.
struct StudioAudiobookPlayer: View {
    @Environment(StudioViewModel.self) private var vm
    @ObservedObject var speech: ArticleSpeechService
    let sourceID: String
    /// Run as the title opens the source: the popover closes.
    var afterOpeningSource: () -> Void = {}

    @State private var previousChapterID: String?
    @State private var nextChapterID: String?

    var body: some View {
        ArticleSpeechMiniPlayer(
            speech: speech,
            sourceID: sourceID,
            previousChapterID: previousChapterID,
            nextChapterID: nextChapterID,
            openSource: { openSource(sourceID) },
            playPreviousChapter: { playChapter(previousChapterID, from: sourceID) },
            playNextChapter: { playChapter(nextChapterID, from: sourceID) }
        )
        .onChange(of: sourceID, initial: true) { _, sourceID in
            refreshChapterNeighbors(for: sourceID)
        }
    }

    private func refreshChapterNeighbors(for sourceID: String?) {
        previousChapterID = nil
        nextChapterID = nil
        guard let sourceID,
              let article = vm.articlesById[sourceID],
              let group = article.parentGroup else { return }
        let chapters = vm.bookChapterArticlesInOrder(for: group)
        guard let index = chapters.firstIndex(where: { $0.id == sourceID }) else { return }
        if index > chapters.startIndex {
            previousChapterID = chapters[index - 1].id
        }
        if index + 1 < chapters.endIndex {
            nextChapterID = chapters[index + 1].id
        }
    }

    private func openSource(_ sourceID: String) {
        afterOpeningSource()
        Task { await vm.revealSourceInReader(sourceID) }
    }

    private func playChapter(_ chapterID: String?, from sourceID: String) {
        guard let chapterID, let chapter = vm.articlesById[chapterID] else { return }
        let followsVisibleReader = vm.selectedArticleId == sourceID
        Task {
            if followsVisibleReader {
                await vm.selectReaderSource(chapterID)
            }
            speech.startTextToSpeech(article: chapter)
        }
    }
}

/// The popover's player, laid out as a Now Playing card: the title (which
/// opens the source) with Settings and Stop beside it, a full-width scrubber,
/// then one row of plain buttons — speed, transport, sleep timer.
/// The title row also opens a paper's section index when available.
/// Each row is a grid: one button size a row (`headerSide`, `controlSide`),
/// the title row's centred on the title's first line, the other's spread
/// evenly with Play in the middle (product owner, 2027-01-01: "looks weird
/// right; this spacing").
private struct ArticleSpeechMiniPlayer: View {
    static let headerSide: CGFloat = 28
    private static let controlSide: CGFloat = 36

    @ObservedObject var speech: ArticleSpeechService
    let sourceID: String
    let previousChapterID: String?
    let nextChapterID: String?
    let openSource: () -> Void
    let playPreviousChapter: () -> Void
    let playNextChapter: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 0) {
                Button(action: openSource) {
                    nowPlayingTitle
                        .contentShape(Rectangle())
                }
                .buttonStyle(.hoverWash(cornerRadius: 6, inset: -4))
                .help("Open the source")
                // The first line's middle on the buttons' middle.
                .padding(.top, 6)
                .padding(.trailing, 8)

                if speech.canSeek && !speech.narrationSections.isEmpty {
                    ArticleSpeechSectionsMenu(speech: speech)
                }
                headerButton(systemImage: "gearshape", help: "Text to Speech Settings") {
                    TextToSpeechSettingsNavigation.open()
                }
                headerButton(systemImage: "xmark", help: "Stop listening") {
                    speech.stop()
                }
            }

            progress

            if speech.preparingArticleID == nil && !speech.isWaitingForFirstChunk {
                controls
            }

            if let notice = speech.languageNotice, notice.sourceID == sourceID {
                languageNotice(notice)
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 10)
        .padding(.bottom, 12)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("studio.audiobookPlayer")
    }

    @ViewBuilder
    private var progress: some View {
        if speech.canSeek && !speech.isGeneratingAudio {
            ArticleSpeechPopoverScrubber(speech: speech)
        } else if speech.isLoadingCachedPlayback || speech.isWaitingForFirstChunk || speech.isBufferingNextChunk {
            HStack(spacing: 6) {
                ProgressView()
                    .controlSize(.small)
                    .frame(width: 14, height: 14)
                Text(speech.isBufferingNextChunk ? "Buffering…" : (speech.preparationStatus ?? "Loading audio…"))
                    .accessibilityIdentifier("reader.listenPreparing")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, minHeight: 34)
        }
    }

    private var controls: some View {
        // As wide at one end as at the other, so Play stays in the middle
        // when the sleep timer shows the time left.
        let endWidth: CGFloat = speech.sleepTimerRemaining == nil ? 44 : 64
        return HStack(spacing: 0) {
            speedButton
                .frame(width: endWidth, alignment: .leading)
            Spacer(minLength: 0)

            // Chapter skips only where there are chapters: an article has
            // none, and two disabled buttons only crowd the row.
            if hasChapters {
                controlButton(systemImage: "backward.end.fill", size: 14, help: "Previous chapter", action: playPreviousChapter)
                    .disabled(previousChapterID == nil)
                Spacer(minLength: 0)
            }

            controlButton(systemImage: "gobackward.15", help: "Back 15 seconds") {
                speech.skipBackward()
            }
            .disabled(!speech.canSeek)
            Spacer(minLength: 0)

            controlButton(
                systemImage: speech.isPaused ? "play.fill" : "pause.fill",
                size: 20,
                help: speech.isPaused ? "Play" : "Pause"
            ) {
                speech.pauseOrResume()
            }
            .disabled(!speech.isPlaying)
            Spacer(minLength: 0)

            controlButton(systemImage: "goforward.15", help: "Forward 15 seconds") {
                speech.skipForward()
            }
            .disabled(!speech.canSeek)
            Spacer(minLength: 0)

            if hasChapters {
                controlButton(systemImage: "forward.end.fill", size: 14, help: "Next chapter", action: playNextChapter)
                    .disabled(nextChapterID == nil)
                Spacer(minLength: 0)
            }

            sleepTimerButton
                .frame(width: endWidth, alignment: .trailing)
        }
    }

    /// One click, the next speed (0.75× to 3×, then round again).
    private var speedButton: some View {
        Button {
            speech.cycleSpeed()
        } label: {
            Text(MacArticleSpeechSpeed.label(for: speech.speed))
                .font(.body.monospacedDigit().weight(.medium))
                .lineLimit(1)
                .frame(width: 44, height: Self.controlSide)
        }
        .buttonStyle(.hoverWash(in: Capsule(), inset: 0))
        .help("Playback speed")
        .accessibilityLabel("Playback speed \(MacArticleSpeechSpeed.label(for: speech.speed))")
    }

    /// One click, the next sleep timer: off, 5, 10, 15, 30, 45, 60 minutes,
    /// then off again. Running, it shows the time left.
    private var sleepTimerButton: some View {
        let remaining = speech.sleepTimerRemaining
        return Button {
            if let next = MacArticleSpeechSleepTimer.nextOption(afterRemaining: remaining) {
                speech.startSleepTimer(duration: next)
            } else {
                speech.cancelSleepTimer()
            }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: remaining == nil ? "moon.zzz" : "moon.zzz.fill")
                    .font(.system(size: 15))
                if let remaining {
                    Text(MacArticleSpeechSleepTimer.remainingLabel(for: remaining))
                        .font(.caption.monospacedDigit())
                }
            }
            .foregroundStyle(remaining == nil ? Color.primary : Color.accentColor)
            .lineLimit(1)
            .frame(width: remaining == nil ? 44 : 64, height: Self.controlSide)
        }
        .buttonStyle(.hoverWash(in: Capsule(), inset: 0))
        .help(remaining == nil
            ? "Sleep timer"
            : "Sleep timer: \(MacArticleSpeechSleepTimer.remainingLabel(for: remaining ?? 0)) left. Click for longer, or off.")
        .accessibilityLabel("Sleep timer")
    }

    private func headerButton(systemImage: String, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.secondary)
                .frame(width: Self.headerSide, height: Self.headerSide)
                .contentShape(Circle())
        }
        .buttonStyle(.hoverWash(in: Circle(), inset: 0))
        .help(help)
        .accessibilityLabel(help)
    }

    private func controlButton(
        systemImage: String,
        size: CGFloat = 17,
        help: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: size))
                .frame(width: Self.controlSide, height: Self.controlSide)
                .contentShape(Circle())
        }
        .buttonStyle(.hoverWash(in: Circle(), inset: 0))
        .help(help)
        .accessibilityLabel(help)
    }

    private var hasChapters: Bool {
        previousChapterID != nil || nextChapterID != nil
    }

    private var nowPlayingTitle: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(speech.nowPlayingTitle ?? "Preparing audio…")
                .font(.headline)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
            if let subtitle = speech.nowPlayingSubtitle {
                Text(subtitle)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
    }

    /// Why this source is not being read by the voice in Settings. It reports
    /// a decision that has already been made — playback is running — so it sits
    /// under the transport and dismisses rather than interrupting.
    private func languageNotice(_ notice: ArticleSpeechLanguageNotice) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Image(systemName: notice.kind == .unsupported
                ? "exclamationmark.triangle.fill"
                : "character.bubble")
                .foregroundStyle(notice.kind == .unsupported ? .orange : .secondary)
            Text(notice.message)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            Button {
                speech.languageNotice = nil
            } label: {
                Image(systemName: "xmark")
            }
            .buttonStyle(.hoverWash(inset: -3))
            .help("Dismiss")
            .accessibilityLabel("Dismiss language notice")
        }
        .font(.caption2)
        .frame(maxWidth: 520, alignment: .leading)
        // A group of its own: on a plain container the identifier landed on
        // the message and on the Dismiss button.
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("studio.audiobookPlayer.languageNotice")
    }
}

/// The popover's scrubber: the whole width, with the time played under its
/// left end and the time left under its right.
private struct ArticleSpeechPopoverScrubber: View {
    @ObservedObject var speech: ArticleSpeechService
    @State private var isEditing = false
    @State private var value = 0.0

    var body: some View {
        let fraction = isEditing ? value : speech.playbackFraction
        let duration = speech.playbackDuration
        let current = isEditing && duration.isFinite ? value * duration : speech.playbackCurrentTime
        VStack(spacing: 2) {
            Slider(
                value: Binding(get: { fraction }, set: { value = $0 }),
                in: 0...1,
                onEditingChanged: { editing in
                    if editing {
                        value = speech.playbackFraction
                    } else {
                        speech.seek(toFraction: value)
                    }
                    isEditing = editing
                }
            )
            .controlSize(.small)
            .accessibilityLabel("Playback position")
            .accessibilityValue(ArticleSpeechToolbarText.playbackTimeLabel(
                current: current, duration: duration, durationIsEstimated: speech.isPlaybackDurationEstimated
            ))

            HStack {
                Text(ArticleSpeechToolbarText.time(current))
                Spacer()
                Text("-" + (speech.isPlaybackDurationEstimated ? "~" : "")
                    + ArticleSpeechToolbarText.time(max(0, duration - current)))
            }
            .font(.caption2.monospacedDigit())
            .foregroundStyle(.secondary)
        }
    }
}

private struct ArticleSpeechListeningOverflowItems: View {
    @ObservedObject var speech: ArticleSpeechService

    var body: some View {
        Menu {
            ForEach(MacArticleSpeechSleepTimer.options, id: \.self) { duration in
                Button {
                    speech.startSleepTimer(duration: duration)
                } label: {
                    Text(MacArticleSpeechSleepTimer.label(for: duration))
                }
            }

            if speech.sleepTimerRemaining != nil {
                Divider()
                Button("Cancel Timer") {
                    speech.cancelSleepTimer()
                }
            }
        } label: {
            if let remaining = speech.sleepTimerRemaining {
                Label(
                    "Sleep Timer (\(MacArticleSpeechSleepTimer.remainingLabel(for: remaining)))",
                    systemImage: "moon.zzz"
                )
            } else {
                Label("Sleep Timer", systemImage: "moon.zzz")
            }
        }
    }
}

struct ArticleSpeechCacheDeleteMenuItem: View {
    let sourceID: String
    var speech: ArticleSpeechService? = nil

    @State private var hasCached = false
    @State private var showConfirmation = false
    @Environment(\.hostedMenuConfirmation) private var hostedMenuConfirmation

    var body: some View {
        Group {
            if hasCached {
                Button(role: .destructive) {
                    // Inside an `NSHostingMenu` there is no view to present a
                    // dialog from; the host presents it instead.
                    if let hostedMenuConfirmation {
                        hostedMenuConfirmation(HostedMenuConfirmation(
                            title: "Delete cached text-to-speech audio?",
                            confirmTitle: "Delete",
                            role: .destructive,
                            action: deleteCachedAudio
                        ))
                    } else {
                        showConfirmation = true
                    }
                } label: {
                    Label("Delete Cached Audio", systemImage: "trash")
                }
                .confirmationDialog(
                    "Delete cached text-to-speech audio?",
                    isPresented: $showConfirmation,
                    titleVisibility: .visible
                ) {
                    Button("Delete", role: .destructive) {
                        deleteCachedAudio()
                    }
                }
            }
        }
        .onAppear {
            refreshCacheStatus()
        }
        .onReceive(NotificationCenter.default.publisher(for: ArticleSpeechAudioCache.statusDidChangeNotification)) { notification in
            guard notification.object as? String == sourceID else { return }
            refreshCacheStatus()
        }
    }

    private func refreshCacheStatus() {
        Task {
            let cached = await Task.detached {
                ArticleSpeechAudioCache.hasCachedAudio(sourceID: sourceID)
            }.value
            await MainActor.run {
                hasCached = cached
            }
        }
    }

    private func deleteCachedAudio() {
        Task {
            await ArticleSpeechCacheDeletion.delete(sourceID: sourceID, speech: speech)
            hasCached = false
        }
    }
}

/// Listen in a Reader's ⋯, for every source that can be read aloud, whether
/// or not the strip shows its speaker (product owner, 2027-01-01: "it doesn't
/// have listen when you click the 3 dots"). While the source is being read,
/// Pause and Stop take its place. The player behind the speaker has the voice
/// settings and the sleep timer, so those are here only when the speaker is hidden.
struct ArticleSpeechListenMenuItem: View {
    @ObservedObject var speech: ArticleSpeechService
    let article: StudioArticle
    @PreferenceStorage(Prefs.Rail.hiddenFooterItems) private var hiddenItems: String

    var body: some View {
        if speech.isNarrating(article.id) {
            if speech.isPlaying && !speech.isWaitingForFirstChunk {
                Button {
                    speech.pauseOrResume()
                } label: {
                    Label(
                        speech.isPaused ? "Resume Listening" : "Pause Listening",
                        systemImage: speech.isPaused ? "play" : "pause"
                    )
                }
            }
            Button {
                speech.stop()
            } label: {
                Label("Stop Listening", systemImage: "stop")
            }
            if StudioStripFooterHiddenItems(storage: hiddenItems).contains(.listening) {
                Button {
                    TextToSpeechSettingsNavigation.open()
                } label: {
                    Label("Text to Speech Settings", systemImage: "gearshape")
                }
                ArticleSpeechListeningOverflowItems(speech: speech)
            }
        } else if let choice = StudioListeningOptions(
            articles: [article], speech: speech, queue: .shared
        ).choices.first {
            switch choice.state {
            case .ready:
                Button {
                    speech.listen(to: article)
                } label: {
                    Label("Listen", systemImage: "speaker.wave.2")
                }
            case .making:
                Button {
                    speech.stopMakingNarration(sourceID: article.id)
                } label: {
                    Label("Stop Making Narration", systemImage: "stop")
                }
            case .waitingForText:
                Button {} label: {
                    Label("Listen (Text Not Ready)", systemImage: "speaker.wave.2")
                }
                .disabled(true)
            }
        }
    }
}

extension ArticleSpeechService {
    /// A narration Listen made has landed while a Reader still shows its
    /// source: takes it, once, and plays it unless another source is playing.
    /// Returns whether it was taken here.
    @discardableResult
    func takeMadeNarration(_ article: StudioArticle) -> Bool {
        guard consumeMadeNarration(sourceID: article.id) else { return false }
        let otherActive = activeArticleID.map { $0 != article.id } ?? false
        if SourceNarration.startsPlayingWhenMade(otherSourceIsActive: otherActive) {
            startTextToSpeech(article: article)
        }
        return true
    }
}

/// A paper's sections, each a place in its narration: choosing one plays from
/// there. The one playing now is ticked.
struct ArticleSpeechSectionsMenu: View {
    @ObservedObject var speech: ArticleSpeechService

    var body: some View {
        let current = speech.currentNarrationSectionID
        Menu {
            ForEach(speech.narrationSections) { section in
                Button {
                    speech.play(section: section)
                } label: {
                    if section.id == current {
                        Label(title(for: section), systemImage: "checkmark")
                    } else {
                        Text(title(for: section))
                    }
                }
            }
        } label: {
            // A borderless menu drops its label's frame and colour, which left
            // this icon higher and brighter than the two beside it.
            Image(systemName: "list.bullet")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.secondary)
                .frame(width: ArticleSpeechMiniPlayer.headerSide, height: ArticleSpeechMiniPlayer.headerSide)
                .contentShape(Circle())
        }
        .menuStyle(.button)
        .buttonStyle(.hoverWash(in: Circle(), inset: 0))
        .menuIndicator(.hidden)
        .fixedSize()
        .help("Go to a section")
        .accessibilityLabel("Sections")
    }

    private func title(for section: NarrationSection) -> String {
        guard let time = speech.narrationTime(of: section.spot) else { return section.title }
        return "\(section.title)  \(YouTubeTranscriptTime.display(time))"
    }
}

enum ArticleSpeechToolbarText {
    static func playbackTimeLabel(
        current: TimeInterval,
        duration: TimeInterval,
        durationIsEstimated: Bool
    ) -> String {
        let estimateMarker = durationIsEstimated ? "~" : ""
        return "\(formatPlaybackTime(current)) / \(estimateMarker)\(formatPlaybackTime(duration))"
    }

    static func time(_ seconds: TimeInterval) -> String {
        formatPlaybackTime(seconds)
    }

    private static func formatPlaybackTime(_ seconds: TimeInterval) -> String {
        guard seconds.isFinite, seconds >= 0 else { return "0:00" }
        return YouTubeTranscriptTime.display(seconds)
    }
}

#endif
