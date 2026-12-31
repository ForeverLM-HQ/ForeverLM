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
/// while it was up, and every slide in a strip along the bottom. It covers the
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
    @State private var spoken: [Int: String] = [:]
    /// The slide whose words the learner asked to see during a quiz.
    @State private var uncovered: Int?
    /// The papers printed on the slide shown, by its picture.
    @State private var papers: (path: String, areas: [SlidePaperArea]) = ("", [])
    @FocusState private var keysFocused: Bool
    @State private var viewID = UUID()

    private static let stripThumbWidth: CGFloat = 128
    private static let stripHeight = stripThumbWidth * 9 / 16 + 2 * StudioDesign.Spacing.medium
    private static let controlsHeight = StudioDesign.Metrics.chromeButtonHeight + 2 * StudioDesign.Spacing.small
    private static let wordsMaxWidth: CGFloat = 760

    /// The slide as wide as the pane, less where that would leave its words no
    /// room. The words take what is left, so in a narrow pane they follow the
    /// slide instead of standing apart from it.
    static func slideHeight(in pane: CGSize) -> CGFloat {
        let widest = (pane.width - 2 * StudioDesign.Spacing.large) * 9 / 16
        let words = min(150, pane.height * 0.24)
        return max(0, min(widest, pane.height - controlsHeight - stripHeight - words))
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
            VStack(spacing: 0) {
                controls
                if let slide {
                    SlideDeckImage(slide: slide, maxPixel: 1_920, papers: papers.path == slide.imagePath ? papers.areas : [], openPaper: open)
                        .accessibilityElement(children: .contain)
                        .accessibilityLabel("Slide \(shownIndex + 1) of \(slides.count)")
                        .contextMenu {
                            Button("Copy Slide") { copy(slide) }
                            canvasMenu(for: slide)
                        }
                        .padding(.horizontal, StudioDesign.Spacing.large)
                        .frame(maxWidth: .infinity)
                        .frame(height: Self.slideHeight(in: geo.size))
                    words(for: slide)
                        .frame(maxHeight: .infinity)
                }
                Divider()
                strip
            }
        }
        .background(Color(nsColor: .textBackgroundColor), ignoresSafeAreaEdges: [])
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
        .onDisappear {
            if windowState?.talkSlideShown?.viewID == viewID { windowState?.talkSlideShown = nil }
        }
        .onChange(of: askID) { _, _ in
            index = SlideDeckPosition.index(number: startNumber, at: startSeconds, in: slides)
            if paneTabIsShown, takesKeys { keysFocused = true }
        }
        .onChange(of: [shownIndex, slides.count]) { _, _ in noteShown() }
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
        .task(id: transcript.count) {
            let slides = slides
            let transcript = transcript
            spoken = await Task.detached(priority: .userInitiated) {
                SourceImageCatalog.spokenWords(during: slides, transcript: transcript)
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

    private var controls: some View {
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
                        vm.explainTalk(article, slides: slides, said: spoken, asStory: story, at: shownIndex) { index = $0 }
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
            Button("Show What Was Said") { uncovered = slide.index }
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
            SpokenWordsView(said: spoken[slide.index] ?? "", points: SourceImageCatalog.talkPoints(points, during: slides)[slide.index] ?? [])
                .font(.body)
                .lineSpacing(3)
                .frame(maxWidth: Self.wordsMaxWidth, alignment: .leading)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, StudioDesign.Spacing.large)
                .padding(.vertical, StudioDesign.Spacing.medium)
        }
        // Each slide's words start at their top.
        .id(slide.index)
    }

    private var strip: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal) {
                LazyHStack(spacing: StudioDesign.Spacing.small) {
                    ForEach(Array(slides.enumerated()), id: \.element.id) { offset, slide in
                        stripThumb(slide, offset: offset)
                    }
                }
                .padding(StudioDesign.Spacing.medium)
            }
            .frame(height: Self.stripHeight)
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

    private func stripThumb(_ slide: YouTubeSlideFrameContext, offset: Int) -> some View {
        let isShown = offset == shownIndex
        return Button {
            index = offset
            keysFocused = true
        } label: {
            SlideDeckImage(slide: slide, maxPixel: 2 * Self.stripThumbWidth)
                .frame(width: Self.stripThumbWidth, height: Self.stripThumbWidth * 9 / 16)
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .strokeBorder(Color.primary.opacity(isShown ? 0.85 : 0.15), lineWidth: isShown ? 2 : 1)
                }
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
            url, beside: .library, inNewTab: true, paneID: paneGroupID,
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
