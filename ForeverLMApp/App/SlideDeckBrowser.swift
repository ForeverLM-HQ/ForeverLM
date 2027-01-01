import AppKit
import SwiftUI

/// Which slide of a deck to open on, and what its moment is called.
enum SlideDeckPosition {
    /// The slide on screen at `seconds`: the one whose window holds the moment,
    /// else the last to have come up before it, else the first.
    static func index(at seconds: Double?, in slides: [YouTubeSlideFrameContext]) -> Int {
        guard let seconds, seconds.isFinite else { return 0 }
        if let current = slides.firstIndex(where: { slide in
            slide.windows.contains { window in
                guard let end = window.end else { return false }
                return seconds >= window.start && seconds < end
            }
        }) {
            return current
        }
        let earlier = slides.indices.filter { (slides[$0].timeSeconds ?? .infinity) <= seconds }
        return earlier.max { (slides[$0].timeSeconds ?? 0) < (slides[$1].timeSeconds ?? 0) } ?? 0
    }

    /// The slide asked for by its number from 1, else the one at `seconds`.
    static func index(number: Int?, at seconds: Double?, in slides: [YouTubeSlideFrameContext]) -> Int {
        number.map { moved($0 - 1, by: 0, count: slides.count) } ?? index(at: seconds, in: slides)
    }

    /// `index` moved by `step`, held inside the deck.
    static func moved(_ index: Int, by step: Int, count: Int) -> Int {
        min(max(index + step, 0), max(count - 1, 0))
    }
}

/// A talk's slides as a deck to page through: one slide large, the words spoken
/// while it was up, and every slide in a column beside it. It covers the
/// reader it opens from, whose video waits paused behind it.
struct SlideDeckBrowser: View {
    let article: StudioArticle
    let slides: [YouTubeSlideFrameContext]
    /// The transcript without the slide block, for the words under a slide.
    let transcript: String
    /// The talk as points, shown in place of the words where it has some.
    let points: [TalkPoint]
    /// The moment it was opened at.
    let startSeconds: Double?
    /// Opened by a quiz in a chat (`SlideQuiz`): the words under a slide wait for the learner.
    let isQuiz: Bool
    /// The slide's number from 1, where it was asked for by number.
    let startNumber: Int?
    /// Which request opened it: another one turns to its slide, the same slide's too.
    let askID: UUID?
    /// False while the learner types in the chat that opened it.
    let takesKeys: Bool
    /// Plays the talk from a moment; nil where the recording cannot be sought.
    let playFrom: ((Double) -> Void)?
    let close: () -> Void

    @Environment(StudioViewModel.self) private var vm
    @Environment(StudioWindowState.self) private var windowState: StudioWindowState?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.studioPaneTabIsShown) private var paneTabIsShown
    @Environment(\.studioPaneGroupID) private var paneGroupID
    @State private var index: Int
    @State private var speech: SlideSpeech?
    /// The slide whose words the learner asked to see during a quiz.
    @State private var uncovered: Int?
    /// The papers printed on the slide shown, by its picture.
    @State private var papers: (path: String, areas: [SlidePaperArea]) = ("", [])
    /// Where the learner dragged the line under the slide, and how large they read the
    /// words below it (product owner, 2026-12-31: "i do need a way to make this text a bit
    /// larger", "or move it up and down").
    @PreferenceStorage(Prefs.Readers.talkSlideFraction) private var slideFraction
    @PreferenceStorage(Prefs.Readers.talkWordsScale) private var wordsScale
    @State private var draggedHeight: CGFloat?
    @State private var dragStart: CGFloat?
    @FocusState private var keysFocused: Bool
    @State private var viewID = UUID()
    /// The slide alone on the whole display.
    @State private var fullScreen = SlideFullScreen()

    /// The column beside the large slide is the one beside the playing video, at the same
    /// edge, so the small slides stay where they are from one to the other.
    private static let thumbWidth = VideoSlideRail.thumbWidth
    private static let thumbHeight = thumbWidth * 9 / 16
    private static let stripHeight = thumbHeight + 2 * StudioDesign.Spacing.small
    private static let minSlideWidth: CGFloat = 440
    private static let controlsHeight = StudioDesign.Metrics.chromeButtonHeight + 2 * StudioDesign.Spacing.small
    private static let wordsMaxWidth: CGFloat = 760

    /// The slide as wide as the pane, less where that would leave its words no
    /// room. The words take what is left, so in a narrow pane they follow the
    /// slide instead of standing apart from it.
    static func slideHeight(in pane: CGSize) -> CGFloat {
        height(in: pane, words: min(150, pane.height * 0.24))
    }

    /// The same as the learner dragged it: never so tall that no line of the words is
    /// left, nor so low that the slide is gone. The line goes on down past the slide's own
    /// foot when the slide is as wide as the pane, for fewer words in sight (product owner,
    /// 2027-01-01: "i want to be able to also drag it down").
    static func slideHeight(_ height: CGFloat, in pane: CGSize) -> CGFloat {
        min(max(height, minSlideHeight), max(0, room(in: pane, words: minWordsHeight)))
    }

    private static let minSlideHeight: CGFloat = 120
    private static let minWordsHeight: CGFloat = 60

    /// The slide's height where `words` stays free under it.
    private static func height(in pane: CGSize, words: CGFloat) -> CGFloat {
        let widest = (pane.width - (hasColumn(in: pane) ? VideoSlideRail.width : 0) - 2 * StudioDesign.Spacing.large) * 9 / 16
        return max(0, min(widest, room(in: pane, words: words)))
    }

    /// What the pane has over `words`, however wide it is.
    private static func room(in pane: CGSize, words: CGFloat) -> CGFloat {
        pane.height - controlsHeight - (hasColumn(in: pane) ? 0 : stripHeight) - words
    }

    private func shownSlideHeight(in pane: CGSize) -> CGFloat {
        if let draggedHeight { return Self.slideHeight(draggedHeight, in: pane) }
        return slideFraction > 0 ? Self.slideHeight(pane.height * CGFloat(slideFraction), in: pane) : Self.slideHeight(in: pane)
    }

    private var wordsZoom: CGFloat { ArticleReaderZoom.clamped(CGFloat(wordsScale)) }

    private func zoomWords(by amount: CGFloat) {
        wordsScale = Double(ArticleReaderZoom.clamped(wordsZoom + amount))
    }

    /// The small slides stand beside the large one (product owner, 2026-12-31: "aligned
    /// vertically here", "next to the big slide"). In a pane too narrow for both, such as
    /// one beside a chat, they are a strip along the bottom.
    static func hasColumn(in pane: CGSize) -> Bool {
        pane.width - VideoSlideRail.width >= minSlideWidth
    }

    init(
        article: StudioArticle,
        slides: [YouTubeSlideFrameContext],
        transcript: String,
        points: [TalkPoint] = [],
        startSeconds: Double?,
        isQuiz: Bool = false,
        startNumber: Int? = nil,
        askID: UUID? = nil,
        takesKeys: Bool = true,
        playFrom: ((Double) -> Void)?,
        close: @escaping () -> Void
    ) {
        self.article = article
        self.slides = slides
        self.transcript = transcript
        self.points = points
        self.startSeconds = startSeconds
        self.isQuiz = isQuiz
        self.startNumber = startNumber
        self.askID = askID
        self.takesKeys = takesKeys && !isQuiz
        self.playFrom = playFrom
        self.close = close
        _index = State(initialValue: SlideDeckPosition.index(number: startNumber, at: startSeconds, in: slides))
    }

    /// Tells the window which slide stands here, for an assistant to go on from.
    private func noteShown() {
        guard let windowState else { return }
        // The second is what holds: a slide's number moves as the deck is cut again.
        windowState.slidesOpen[viewID] = slide.map {
            SlideDeckRequest(sourceID: article.id, seconds: $0.timeSeconds, isQuiz: isQuiz && uncovered != $0.index, number: $0.timeSeconds == nil ? shownIndex + 1 : nil)
        }
        if paneTabIsShown, let slide {
            windowState.talkSlideShown = .init(
                sourceID: article.id, number: shownIndex + 1, count: slides.count, seconds: slide.timeSeconds, viewID: viewID
            )
        } else if windowState.talkSlideShown?.viewID == viewID {
            windowState.talkSlideShown = nil
        }
    }

    /// The deck can shrink while it is open: a paper scan hides camera shots.
    private var shownIndex: Int { SlideDeckPosition.moved(index, by: 0, count: slides.count) }
    private var slide: YouTubeSlideFrameContext? { slides[safe: shownIndex] }

    var body: some View {
        GeometryReader { geo in
            let hasColumn = Self.hasColumn(in: geo.size)
            let layout = hasColumn ? AnyLayout(HStackLayout(spacing: 0)) : AnyLayout(VStackLayout(spacing: 0))
            VStack(spacing: 0) {
                controls(showsTextSize: geo.size.width >= 600)
                layout {
                    VStack(spacing: 0) {
                        if let slide {
                            large(slide)
                                .frame(height: shownSlideHeight(in: geo.size))
                            resizeHandle(in: geo.size)
                            words(for: slide)
                                .frame(maxHeight: .infinity)
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    if !hasColumn { Divider() }
                    thumbs(inColumn: hasColumn)
                }
            }
        }
        .background(Color(nsColor: .textBackgroundColor), ignoresSafeAreaEdges: [])
        // ⌘+, ⌘− and ⌘0 size the words, not the transcript behind the slides.
        .background(ReaderShortcutTarget(
            zoomIn: { zoomWords(by: ArticleReaderZoom.step) },
            zoomOut: { zoomWords(by: -ArticleReaderZoom.step) },
            resetZoom: { wordsScale = 1 },
            isPrimaryCandidate: false
        ))
        .contentShape(Rectangle())
        .focusable()
        .focusEffectDisabled()
        .focused($keysFocused)
        .onKeyPress(keys: [.leftArrow, .upArrow, .pageUp]) { _ in step(-1) }
        .onKeyPress(keys: [.rightArrow, .downArrow, .pageDown, .space]) { _ in step(1) }
        .onKeyPress(.home) { step(-slides.count) }
        .onKeyPress(.end) { step(slides.count) }
        .onKeyPress(.escape) {
            close()
            return .handled
        }
        // The learner of a quiz is typing in the chat.
        .onAppear {
            if paneTabIsShown, takesKeys { keysFocused = true }
            noteShown()
        }
        .onChange(of: uncovered) { _, _ in noteShown() }
        .onDisappear {
            fullScreen.close()
            windowState?.slidesOpen[viewID] = nil
            if windowState?.talkSlideShown?.viewID == viewID { windowState?.talkSlideShown = nil }
        }
        .onChange(of: askID) { _, _ in
            index = SlideDeckPosition.index(number: startNumber, at: startSeconds, in: slides)
            if paneTabIsShown, takesKeys { keysFocused = true }
        }
        .onChange(of: [shownIndex, slides.count]) { _, _ in
            noteShown()
            fullScreen.update(slides: slides, index: shownIndex)
        }
        // Kept behind another tab (`StudioKeptPaneTabs`) it lets go of the keyboard.
        .onChange(of: paneTabIsShown) { _, isShown in
            keysFocused = isShown && takesKeys
            noteShown()
        }
        .task(id: slide?.imagePath) {
            guard let slide else { return }
            let areas = await SlidePaperLinker.shared.areas(onPictureAt: slide.imagePath)
            if !Task.isCancelled { papers = (slide.imagePath, areas) }
        }
        .task(id: [transcript.count, slides.count]) {
            let slides = slides
            let transcript = transcript
            speech = await Task.detached(priority: .userInitiated) {
                SlideSpeech(slides: slides, transcript: transcript)
            }.value
        }
        // A deck captured on the other Mac arrives as a listing only, and the
        // transcript that also restores it may be hidden.
        .task(id: "\(article.id):\(slides.count)") {
            await SlideFrameRestorer.shared.restore(slides, of: article, storage: vm.storage)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("studio.reader.slideDeck")
    }

    private func resizeHandle(in pane: CGSize) -> some View {
        VideoStackedResizeHandle(
            paneLength: pane.height,
            dragged: $draggedHeight,
            dragStart: $dragStart,
            current: { shownSlideHeight(in: pane) },
            clamp: { Self.slideHeight($0, in: pane) },
            onReset: { slideFraction = 0 },
            onCommit: { slideFraction = $0 }
        )
        .help("Drag to give the slide or the words more room. Double-click for the usual size.")
    }

    private func large(_ slide: YouTubeSlideFrameContext) -> some View {
        SlideDeckImage(slide: slide, maxPixel: 1_920, papers: papers.path == slide.imagePath ? papers.areas : [], openPaper: open)
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Slide \(shownIndex + 1) of \(slides.count)")
            .onTapGesture(count: 2, perform: showFullScreen)
            .contextMenu {
                Button("Full Screen", action: showFullScreen)
                Button("Copy Slide") { copy(slide) }
                canvasMenu(for: slide)
            }
            .padding(.horizontal, StudioDesign.Spacing.large)
            .frame(maxWidth: .infinity)
    }

    private func controls(showsTextSize: Bool) -> some View {
        HStack(spacing: StudioDesign.Spacing.medium) {
            HStack(spacing: StudioDesign.Spacing.xSmall) {
                StudioChromeIconButton(systemImage: "chevron.left", label: "Previous Slide") { step(-1) }
                    .disabled(shownIndex == 0)
                Text("\(shownIndex + 1) of \(slides.count)")
                    .font(.callout.monospacedDigit())
                    .frame(minWidth: 64)
                StudioChromeIconButton(systemImage: "chevron.right", label: "Next Slide") { step(1) }
                    .disabled(shownIndex >= slides.count - 1)
            }
            Spacer(minLength: 0)
            if let slide {
                SlideExplainMenu { story in
                    vm.inWindow(windowState) {
                        vm.explainTalk(article, slides: slides, said: speech?.words ?? [:], asStory: story, at: shownIndex) { index = $0 }
                    }
                } items: { EmptyView() } inChat: {
                    vm.inWindow(windowState) {
                        vm.requestSlideQuiz(.init(title: vm.displayTitle(for: article), ask: .init(sourceID: article.id, number: shownIndex + 1)))
                    }
                }
                .accessibilityIdentifier("studio.reader.slideDeck.explain")
                // The icon alone: a narrow pane has no room for the words.
                canvasMenu(for: slide)
                    .labelStyle(.iconOnly)
                    .menuStyle(.button)
                    .buttonStyle(.hoverWash)
                    .fixedSize()
                    .help("Put this slide on one of your canvases")
                    .accessibilityIdentifier("studio.reader.slideDeck.canvas")
            }
            if let playFrom, let seconds = slide?.timeSeconds {
                Button {
                    close()
                    playFrom(seconds)
                } label: {
                    Label("Play from \(YouTubeTranscriptTime.display(seconds))", systemImage: "play.fill")
                        .font(.callout.monospacedDigit())
                }
                .buttonStyle(.hoverWash)
                .help("Close the slides and play the talk from this one")
                .accessibilityIdentifier("studio.reader.slideDeck.play")
            }
            // A narrow pane has ⌘+ and ⌘− alone.
            if showsTextSize {
                HStack(spacing: 0) {
                    StudioChromeIconButton(systemImage: "textformat.size.smaller", label: "Smaller Text (⌘−)") {
                        zoomWords(by: -ArticleReaderZoom.step)
                    }
                    .disabled(wordsZoom <= ArticleReaderZoom.minScale + ArticleReaderZoom.tolerance)
                    StudioChromeIconButton(systemImage: "textformat.size.larger", label: "Larger Text (⌘+)") {
                        zoomWords(by: ArticleReaderZoom.step)
                    }
                    .disabled(wordsZoom >= ArticleReaderZoom.maxScale - ArticleReaderZoom.tolerance)
                }
            }
            StudioChromeIconButton(systemImage: "rectangle.inset.filled", label: "Full Screen", action: showFullScreen)
                .accessibilityIdentifier("studio.reader.slideDeck.fullScreen")
            StudioChromeIconButton(systemImage: "xmark", label: "Close Slides", action: close)
        }
        .padding(.horizontal, StudioDesign.Spacing.medium)
        .padding(.vertical, StudioDesign.Spacing.small)
        .frame(height: Self.controlsHeight)
    }

    /// What was said while the slide was up. Long words scroll, so the
    /// slide keeps its size from one to the next.
    @ViewBuilder
    private func words(for slide: YouTubeSlideFrameContext) -> some View {
        if isQuiz, uncovered != slide.index {
            Button("Show Transcript") { uncovered = slide.index }
                .buttonStyle(.hoverWash)
                .foregroundStyle(.secondary)
                .padding(.vertical, StudioDesign.Spacing.medium)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .accessibilityIdentifier("studio.reader.slideDeck.showWords")
        } else {
            spokenWords(for: slide)
        }
    }

    private func spokenWords(for slide: YouTubeSlideFrameContext) -> some View {
        ScrollView {
            SpokenWordsView(said: speech?.words[slide.index] ?? "", points: speech?.points(points)[slide.index] ?? [], scale: wordsZoom)
                .font(.body)
                .lineSpacing(3)
                .frame(maxWidth: Self.wordsMaxWidth * max(1, wordsZoom), alignment: .leading)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, StudioDesign.Spacing.large)
                .padding(.vertical, StudioDesign.Spacing.medium)
        }
        // Each slide's words start at their top.
        .id(slide.index)
        .passageOrigin(PassageOrigin(
            sourceID: article.id,
            place: "slide \(shownIndex + 1) of \(slides.count)"
                + (slide.timeSeconds.map { ", at \(YouTubeTranscriptTime.display($0))" } ?? ""),
            isReader: true
        ))
    }

    /// Every slide small: in a column beside the large one, or in a strip under it.
    private func thumbs(inColumn: Bool) -> some View {
        ScrollViewReader { proxy in
            ScrollView(inColumn ? .vertical : .horizontal) {
                Group {
                    if inColumn {
                        LazyVStack(spacing: StudioDesign.Spacing.small) { allThumbs }
                    } else {
                        LazyHStack(spacing: StudioDesign.Spacing.small) { allThumbs }
                    }
                }
                .padding(StudioDesign.Spacing.small)
            }
            .frame(width: inColumn ? VideoSlideRail.width : nil, height: inColumn ? nil : Self.stripHeight)
            // By the slide's own number, which is what the row is known by.
            .onAppear {
                if let slide { proxy.scrollTo(slide.id, anchor: .center) }
            }
            .onChange(of: slide?.id) { _, shown in
                guard let shown else { return }
                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) {
                    proxy.scrollTo(shown, anchor: .center)
                }
            }
        }
    }

    private var allThumbs: some View {
        ForEach(Array(slides.enumerated()), id: \.element.id) { offset, slide in
            thumb(slide, offset: offset)
        }
    }

    private func thumb(_ slide: YouTubeSlideFrameContext, offset: Int) -> some View {
        let isShown = offset == shownIndex
        return Button {
            index = offset
            keysFocused = true
        } label: {
            SlideDeckImage(slide: slide, maxPixel: 2 * Self.thumbWidth)
                .frame(width: Self.thumbWidth, height: Self.thumbHeight)
                .slideThumbMark(isCurrent: isShown)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Slide \(offset + 1)")
        .accessibilityAddTraits(isShown ? .isSelected : [])
    }

    @discardableResult
    private func step(_ by: Int) -> KeyPress.Result {
        index = SlideDeckPosition.moved(shownIndex, by: by, count: slides.count)
        return .handled
    }

    private func showFullScreen() {
        fullScreen.show(slides: slides, index: shownIndex, onStep: { index = $0 }, openPaper: open)
    }

    /// **Put Slide on Canvas ▸**: it becomes a slide of the library that leads
    /// back to this moment.
    private func canvasMenu(for frame: YouTubeSlideFrameContext) -> some View {
        CanvasChoiceMenu(title: "Put Slide on Canvas", suggestion: article.title) { canvasID in
            let deck = SlideDeck(
                sourceID: article.id, title: article.title,
                kind: article.sourceType == .meeting ? .recording : .video, added: article.dateAdded, slides: []
            )
            let slide = DeckSlide(sourceID: article.id, number: shownIndex + 1, place: .frame(frame), text: frame.recognizedText)
            vm.task(in: windowState) { await vm.putDeckSlides([slide], of: deck, onCanvas: canvasID, in: windowState) }
        }
    }

    /// In a new tab, so the slides stay as they are: a Reader's when the paper
    /// is in the library, else the Browser's.
    private func open(_ paper: SlidePaperLink) {
        guard let url = paper.url else { return }
        SlideLinkOpening.open(
            url, title: paper.title, beside: .library, inNewTab: true, paneID: paneGroupID,
            vm: vm, in: windowState ?? vm.activeWindowState
        )
    }

    private func copy(_ slide: YouTubeSlideFrameContext) {
        let path = slide.imagePath
        Task {
            guard let image = await Task.detached(priority: .userInitiated, operation: {
                SlideMarginThumb.loadThumbnail(path: path, maxPixel: 1_920)
            }).value else { return }
            NSPasteboard.general.clearContents()
            NSPasteboard.general.writeObjects([image])
        }
    }
}

/// A talk's slides on the whole display, with nothing around them: no window, menu bar or
/// strip (product owner, 2026-12-31: "you think these slides can be even more full screen?").
/// The arrow keys, Space and a click go on; Escape ends it. Moving the pointer shows where
/// it stands and a way out for a moment.
@MainActor @Observable
final class SlideFullScreen {
    fileprivate(set) var slides: [YouTubeSlideFrameContext] = []
    fileprivate(set) var index = 0
    fileprivate(set) var count = 0
    @ObservationIgnored private var window: SlideFullScreenWindow?
    @ObservationIgnored private var onStep: (Int) -> Void = { _ in }
    @ObservationIgnored private var leaving: NSObjectProtocol?

    var isShown: Bool { window != nil }

    func show(slides: [YouTubeSlideFrameContext], index: Int, onStep: @escaping (Int) -> Void, openPaper: @escaping (SlidePaperLink) -> Void) {
        guard window == nil else { return }
        self.slides = slides
        show(count: slides.count, index: index, onStep: onStep) { screen in
            SlideFullScreenView(
                show: self,
                maxPixel: max(screen.frame.width, screen.frame.height) * screen.backingScaleFactor,
                openPaper: { [weak self] paper in
                    self?.close()
                    openPaper(paper)
                }
            )
        }
    }

    /// The same for slides `content` draws, from `index` as it stands.
    func show<Content: View>(count: Int, index: Int, onStep: @escaping (Int) -> Void, content: (NSScreen) -> Content) {
        guard count > 0, window == nil, let screen = NSApp.keyWindow?.screen ?? NSScreen.main else { return }
        self.count = count
        self.index = SlideDeckPosition.moved(index, by: 0, count: count)
        self.onStep = onStep

        let window = SlideFullScreenWindow(contentRect: screen.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.backgroundColor = .black
        window.appearance = NSAppearance(named: .darkAqua)
        // Over the menu bar and the Dock, also where the app's own window is in full screen.
        window.level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 1)
        window.collectionBehavior = [.fullScreenAuxiliary, .ignoresCycle]
        window.animationBehavior = .none
        window.onKey = { [weak self] in self?.take($0) ?? false }
        window.contentView = NSHostingView(rootView: content(screen))
        window.setFrame(screen.frame, display: true)
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(nil)
        self.window = window
        NSCursor.setHiddenUntilMouseMoves(true)
        // Another app, or another window of this one, is what is wanted then.
        leaving = NotificationCenter.default.addObserver(forName: NSWindow.didResignKeyNotification, object: window, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.close() }
        }
    }

    func close() {
        guard let window else { return }
        self.window = nil
        if let leaving { NotificationCenter.default.removeObserver(leaving) }
        leaving = nil
        onStep = { _ in }
        window.orderOut(nil)
        window.contentView = nil
        window.close()
        NSCursor.setHiddenUntilMouseMoves(false)
    }

    /// The deck behind it turned to another slide, or has other slides now.
    func update(slides: [YouTubeSlideFrameContext], index: Int) {
        guard isShown else { return }
        guard !slides.isEmpty else { return close() }
        self.slides = slides
        count = slides.count
        self.index = SlideDeckPosition.moved(index, by: 0, count: count)
    }

    func step(_ by: Int) {
        let next = SlideDeckPosition.moved(index, by: by, count: count)
        guard next != index else { return }
        index = next
        onStep(next)
    }

    /// Whether the key was one of the show's.
    func take(_ event: NSEvent) -> Bool {
        if event.modifierFlags.contains(.command) {
            guard event.charactersIgnoringModifiers?.lowercased() == "w" else { return false }
            close()
            return true
        }
        switch event.specialKey {
        case .leftArrow?, .upArrow?, .pageUp?: step(-1)
        case .rightArrow?, .downArrow?, .pageDown?: step(1)
        case .home?: step(-count)
        case .end?: step(count)
        default:
            switch event.charactersIgnoringModifiers {
            case " ": step(1)
            case "\u{1B}": close()
            default: return false
            }
        }
        NSCursor.setHiddenUntilMouseMoves(true)
        return true
    }
}

private final class SlideFullScreenWindow: NSWindow {
    var onKey: (NSEvent) -> Bool = { _ in false }

    override var canBecomeKey: Bool { true }
    /// The menus stay with the window behind it.
    override var canBecomeMain: Bool { false }
    /// The whole display, the strip beside a camera too.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, onKey(event) { return }
        super.sendEvent(event)
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        onKey(event) || super.performKeyEquivalent(with: event)
    }
}

private struct SlideFullScreenView: View {
    let show: SlideFullScreen
    let maxPixel: CGFloat
    let openPaper: (SlidePaperLink) -> Void

    @State private var papers: (path: String, areas: [SlidePaperArea]) = ("", [])

    var body: some View {
        let slide = show.slides[safe: show.index]
        SlideFullScreenChrome(show: show) {
            if let slide {
                SlideDeckImage(slide: slide, maxPixel: maxPixel, papers: papers.path == slide.imagePath ? papers.areas : [], openPaper: openPaper)
                    .accessibilityElement(children: .contain)
                    .accessibilityLabel("Slide \(show.index + 1) of \(show.slides.count)")
            }
        }
        .task(id: slide?.imagePath) {
            guard let slide else { return }
            let areas = await SlidePaperLinker.shared.areas(onPictureAt: slide.imagePath)
            if !Task.isCancelled { papers = (slide.imagePath, areas) }
        }
    }
}

/// What stands around a slide on the whole display: black, a click that goes on,
/// and the small bar that shows while the pointer moves.
struct SlideFullScreenChrome<Content: View>: View {
    let show: SlideFullScreen
    @ViewBuilder let content: () -> Content

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var showsControls = false
    @State private var isOverControls = false
    /// Counts the pointer's moves, so the controls go once it has rested.
    @State private var moves = 0

    var body: some View {
        ZStack {
            Color.black
            content()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(Rectangle())
        .onTapGesture { show.step(1) }
        .overlay(alignment: .bottom) {
            controls
                .opacity(showsControls ? 1 : 0)
                .allowsHitTesting(showsControls)
                .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: showsControls)
        }
        .ignoresSafeArea()
        .onContinuousHover { phase in
            guard case .active = phase else { return }
            showsControls = true
            moves += 1
        }
        .task(id: moves) {
            guard showsControls, (try? await Task.sleep(for: .seconds(2))) != nil, !isOverControls else { return }
            showsControls = false
            NSCursor.setHiddenUntilMouseMoves(true)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("studio.reader.slideFullScreen")
    }

    private var controls: some View {
        HStack(spacing: StudioDesign.Spacing.small) {
            StudioChromeIconButton(systemImage: "chevron.left", label: "Previous Slide") { show.step(-1) }
                .disabled(show.index == 0)
            Text("\(show.index + 1) of \(show.count)")
                .font(.callout.monospacedDigit())
                .frame(minWidth: 64)
            StudioChromeIconButton(systemImage: "chevron.right", label: "Next Slide") { show.step(1) }
                .disabled(show.index >= show.count - 1)
            StudioChromeIconButton(systemImage: "xmark", label: "Leave Full Screen") { show.close() }
        }
        .padding(StudioDesign.Spacing.small)
        .background(.regularMaterial, in: Capsule())
        .onHover { isOverControls = $0 }
        .padding(.bottom, 24)
    }
}

/// **Explain ▸** over the slides of a deck or a talk: what the one shown says, or the story they tell
/// together, written down from the slides alone and then held against the talk and the papers.
struct SlideExplainMenu<Items: View>: View {
    /// True for the whole story.
    let explain: (_ story: Bool) -> Void
    /// What stands between the two.
    @ViewBuilder let items: () -> Items
    /// Goes through the slides one by one in a chat, from the one shown.
    let inChat: () -> Void

    var body: some View {
        Menu {
            Button("This Slide") { explain(false) }
            items()
            Button("The Whole Story") { explain(true) }
            Divider()
            Button("Slide by Slide in Chat", action: inChat)
        } label: {
            Label(SlideReview.title, systemImage: "person.bubble").labelStyle(.iconOnly)
        }
        .menuStyle(.button)
        .buttonStyle(.hoverWash)
        .fixedSize()
        .help("Say what the slides tell, then compare it with the talk and the papers")
        .accessibilityLabel(SlideReview.title)
    }
}

/// One slide's picture, read off the main actor. The slide before it stays up
/// until the next one is read, so paging never flashes an empty frame.
struct SlideDeckImage: View {
    let slide: YouTubeSlideFrameContext
    let maxPixel: CGFloat
    /// The papers printed on it, each a link in its place.
    var papers: [SlidePaperArea] = []
    var openPaper: (SlidePaperLink) -> Void = { _ in }

    @State private var image: NSImage?
    @State private var isMissing = false

    var body: some View {
        ZStack {
            if let image, !isMissing {
                Image(nsImage: image)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fit)
                    .overlay {
                        GeometryReader { geo in
                            ForEach(Array(papers.enumerated()), id: \.offset) { _, paper in
                                SlidePaperButton(paper: paper.link) { openPaper(paper.link) }
                                    .frame(width: paper.box.width * geo.size.width, height: paper.box.height * geo.size.height)
                                    .position(x: paper.box.midX * geo.size.width, y: paper.box.midY * geo.size.height)
                            }
                        }
                    }
            } else {
                Rectangle()
                    .fill(Color.secondary.opacity(0.08))
                    .aspectRatio(16.0 / 9.0, contentMode: .fit)
                    .overlay {
                        if isMissing {
                            Image(systemName: "photo")
                                .foregroundStyle(.tertiary)
                                .accessibilityLabel("This slide's picture is not on this Mac yet")
                        }
                    }
            }
        }
        .task(id: slide.imagePath) { await load() }
        // The frame was not on this Mac and has just been captured again.
        .onReceive(NotificationCenter.default.publisher(for: SlideFrameRestorer.framesRestored)) { _ in
            guard isMissing else { return }
            Task { await load() }
        }
        .onReceive(NotificationCenter.default.publisher(for: SlideDeckCutting.picturesChanged)) { _ in
            Task { await load() }
        }
    }

    private func load() async {
        let path = slide.imagePath
        let maxPixel = maxPixel
        let loaded = await Task.detached(priority: .userInitiated) {
            SlideMarginThumb.loadThumbnail(path: path, maxPixel: maxPixel)
        }.value
        guard !Task.isCancelled, path == slide.imagePath else { return }
        image = loaded
        isMissing = loaded == nil
    }
}

/// The link over a paper's line on a slide: a line under it, as on a slide of
/// the library (`SlidePaperBlock`), and a wash under the pointer.
private struct SlidePaperButton: View {
    let paper: SlidePaperLink
    let open: () -> Void

    @State private var isHovered = false
    private static let color = Color(red: 47 / 255, green: 142 / 255, blue: 244 / 255)

    var body: some View {
        Button(action: open) {
            Rectangle()
                .fill(Self.color.opacity(isHovered ? 0.16 : 0))
                .overlay(alignment: .bottom) { Self.color.frame(height: 1.5) }
                .padding(4)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(-4)
        .onHover { isHovered = $0 }
        .accessibilityLabel("Open paper: \(paper.title)")
    }
}
