import SwiftUI
import WebKit

/// How a card looks wherever Memory draws one, on the Mac and on the phone
/// (docs/memory-design.md, "How a card looks"): an index card —
/// paper, a hairline, a soft shadow, lifted a touch in dark mode — with the
/// question in the review's serif. What is left of a deal shows as the edges
/// of the cards under the one in front, so the deck thins as it is answered.
/// The words on a card are monochrome; colour is kept for the one state that
/// asks for something, a forgotten card (Review Forgotten). SwiftUI only, so
/// both apps draw the same card; each draws its own buttons (the Mac's
/// `MemoryReviewButton`, the phone's `MobileMemoryPillStyle`).
enum MemoryCardMetrics {
    static let cornerRadius: CGFloat = 16
    /// The question's size in the review's serif; the phone scales it with
    /// the reader's text size.
    static let frontSize: CGFloat = 24
    /// The answer's size.
    static let backSize: CGFloat = 18
    /// The question, large, in the review's serif.
    static let frontFont = Font.system(size: frontSize, weight: .regular)
    static let backFont = Font.system(size: backSize)
    /// A card in the review is never shorter than this, so a short question
    /// sits in the middle of a card rather than on a strip of one.
    static let cardMinimumHeight: CGFloat = 260
    #if os(iOS)
    /// The small tracked words over a question (NEW, TO CHECK): on the phone
    /// they scale with the text size, and take the secondary ink, which holds
    /// its contrast at that size on a phone's paper.
    static let tagFont = Font.caption2.weight(.semibold)
    /// Why the answer holds, under the answer: a size down from it, in the
    /// phone's text sizes.
    static let whyFont = Font.callout
    static let smallWordsStyle = HierarchicalShapeStyle.secondary
    #else
    static let tagFont = Font.system(size: 10, weight: .semibold)
    /// Why the answer holds, under the answer: a size down from it, close
    /// enough that it reads as the answer's next sentence.
    static let whyFont = Font.system(size: 15)
    static let smallWordsStyle = HierarchicalShapeStyle.secondary
    #endif
}

extension Color {
    /// A card's paper: the Mac's control colour; the phone's grouped
    /// secondary background, white in light mode and a raised grey in dark.
    static var memoryCardPaper: Color {
        #if os(macOS)
        Color(nsColor: .controlBackgroundColor)
        #else
        Color(uiColor: .secondarySystemGroupedBackground)
        #endif
    }
}

extension View {
    /// A card's paper. `raised` is the card in front of the learner (the
    /// review's); a card in a list lies flatter.
    func memoryCardSurface(cornerRadius: CGFloat = MemoryCardMetrics.cornerRadius, raised: Bool = true) -> some View {
        modifier(MemoryCardSurface(cornerRadius: cornerRadius, raised: raised))
    }
}

private struct MemoryCardSurface: ViewModifier {
    let cornerRadius: CGFloat
    let raised: Bool
    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        content
            .background(
                shape
                    .fill(Color.memoryCardPaper)
                    // In dark mode a touch of white lifts the card off the
                    // surface it lies on.
                    .overlay(shape.fill(Color.white.opacity(colorScheme == .dark ? 0.045 : 0)))
                    .shadow(color: .black.opacity(0.05), radius: 1, y: 1)
                    .shadow(color: .black.opacity(raised ? 0.08 : 0.03), radius: raised ? 20 : 5, y: raised ? 10 : 2)
            )
            .overlay(shape.strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5))
    }
}

/// The cards under the one in front: an edge below it for each card still
/// to come, up to two. Drawn behind a card (`.background`), it reaches
/// `depth` points under the card's frame, which the caller leaves room for.
struct MemoryDeckEdges: View {
    /// How many cards wait under the one in front.
    let remaining: Int
    var cornerRadius: CGFloat = MemoryCardMetrics.cornerRadius

    @Environment(\.colorScheme) private var colorScheme

    /// How far the deepest edge shows under the card.
    static let depth: CGFloat = 14

    var body: some View {
        let layers = min(max(remaining, 0), 2)
        ZStack(alignment: .bottom) {
            // The deepest first, so the nearer edge is drawn over it.
            ForEach(Array((0..<layers).reversed()), id: \.self) { index in
                let step = CGFloat(index + 1)
                let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                shape
                    .fill(Color.memoryCardPaper)
                    .overlay(shape.fill(Color.white.opacity(colorScheme == .dark ? 0.03 : 0)))
                    .overlay(shape.fill(Color.primary.opacity(0.012 * step)))
                    .overlay(shape.strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5))
                    .shadow(color: .black.opacity(0.04), radius: 3, y: 1)
                    .padding(.horizontal, 12 * step)
                    .offset(y: Self.depth / 2 * step)
                    .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.25), value: layers)
        .accessibilityHidden(true)
    }
}

/// What kind of card this is, in a few small words above its question —
/// "NEW", "TO CHECK" — in the card's own ink, never a colour.
struct MemoryCardTagLine: View {
    let tags: [String]

    var body: some View {
        Text(tags.joined(separator: " · ").uppercased())
            .font(MemoryCardMetrics.tagFont)
            .tracking(1)
            .foregroundStyle(MemoryCardMetrics.smallWordsStyle)
            .lineLimit(1)
            .textSelection(.disabled)
    }
}

/// Why the answer holds, as one more plain sentence under the answer: no
/// label, no rule, the card's secondary ink a size under the answer's. It
/// belongs to the answer rather than naming itself like a form field
/// (product owner, 2026-10-15, of the tiny WHY label beside it: "this why
/// also looks kind of weird"). VoiceOver still says what it is.
struct MemoryCardWhyLine: View {
    let why: [String]

    var body: some View {
        let words = why.joined(separator: " ").foldingMathSpans()
        VStack(alignment: .leading) {
            Text(words)
                .font(MemoryCardMetrics.whyFont)
                .lineSpacing(2)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Why: " + words)
    }
}

/// What the model made of the learner's answer, on the card under the fold
/// (docs/memory-design.md, "The answer is checked"): a short wait while it
/// checks, then the verdict in a word and its one line, or why there is no
/// verdict and the learner grades themselves. The grade buttons under the
/// card carry the verdict's suggestion; this line only says it.
struct MemoryCardVerdictLine: View {
    let check: MemoryCardSitting.AnswerCheck
    let showsNote: Bool

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            switch check {
            case .checking:
                ProgressView()
                    .controlSize(.small)
                    .accessibilityHidden(true)
                Text("Checking your answer\u{2026}")
                    .foregroundStyle(.secondary)
            case .judged(let result):
                Image(systemName: Self.symbol(result.verdict))
                    .foregroundStyle(result.verdict == .right ? Color.primary : Color.orange)
                    .accessibilityHidden(true)
                let verdict = Text(Self.word(result.verdict)).fontWeight(.semibold)
                Group {
                    if showsNote {
                        Text("\(verdict) \(result.note)")
                    } else {
                        verdict
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
            case .failed(let line):
                Image(systemName: "exclamationmark.triangle")
                    .foregroundStyle(.orange)
                    .accessibilityHidden(true)
                Text(line)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .font(.callout)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("memory.cards.verdict")
    }

    static func word(_ verdict: MemoryCardAnswerCheck.Verdict) -> String {
        switch verdict {
        case .right: return "Right."
        case .partly: return "Partly."
        case .wrong: return "Not quite."
        }
    }

    private static func symbol(_ verdict: MemoryCardAnswerCheck.Verdict) -> String {
        switch verdict {
        case .right: return "checkmark.circle"
        case .partly: return "circle.lefthalf.filled"
        case .wrong: return "xmark.circle"
        }
    }
}

/// Where a card folds between its question and its answer: a dashed hairline.
struct MemoryCardFold: View {
    var body: some View {
        HorizontalHairline()
            .stroke(style: StrokeStyle(lineWidth: 1, dash: [3, 4]))
            .foregroundStyle(Color.primary.opacity(0.16))
            .frame(height: 1)
            .accessibilityHidden(true)
    }

    private struct HorizontalHairline: Shape {
        func path(in rect: CGRect) -> Path {
            var path = Path()
            path.move(to: CGPoint(x: rect.minX, y: rect.midY))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
            return path
        }
    }
}

/// A round a card at a time: a segment a card, filled as it is answered, a
/// forgotten card's in orange — the state Review Forgotten acts on — and the
/// card in front marked. A deal too long for segments is one bar.
struct MemoryRoundStrip: View {
    enum Mark: Equatable {
        case upcoming
        case current
        case remembered
        case forgot
        /// A card to check skipped in Practice: passed, never answered.
        case skipped
    }

    let marks: [Mark]
    var height: CGFloat = 4

    /// The most cards drawn as segments.
    private static let segmentLimit = 60

    var body: some View {
        Group {
            if marks.count > Self.segmentLimit {
                bar
            } else {
                HStack(spacing: marks.count > 30 ? 1.5 : 3) {
                    ForEach(Array(marks.enumerated()), id: \.offset) { _, mark in
                        Capsule()
                            .fill(Self.fill(mark))
                            .frame(maxWidth: .infinity)
                            .frame(height: height)
                    }
                }
            }
        }
        .animation(.easeOut(duration: 0.2), value: marks)
        .accessibilityHidden(true)
    }

    /// One bar: answered as far as the round has gone.
    private var bar: some View {
        let done = marks.filter { $0 != .upcoming && $0 != .current }.count
        let fraction = marks.isEmpty ? 1 : CGFloat(done) / CGFloat(marks.count)
        return GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Self.fill(.upcoming))
                Capsule()
                    .fill(Self.fill(.remembered))
                    .frame(width: max(0, geo.size.width * fraction))
            }
        }
        .frame(height: height)
    }

    static func fill(_ mark: Mark) -> Color {
        switch mark {
        case .upcoming: return Color.primary.opacity(0.09)
        case .current: return Color.primary.opacity(0.32)
        case .remembered: return Color.primary.opacity(0.72)
        case .forgot: return Color.orange.opacity(0.8)
        case .skipped: return Color.primary.opacity(0.2)
        }
    }

    /// A sitting's round as marks: answered cards by their answer, a card
    /// passed with no answer skipped, the card in front current.
    static func marks(of sitting: MemoryCardSitting) -> [Mark] {
        sitting.cards.enumerated().map { index, card in
            if let remembered = sitting.results[card.itemID] { return remembered ? .remembered : .forgot }
            if index < sitting.position { return .skipped }
            return index == sitting.position ? .current : .upcoming
        }
    }
}

/// The answered card leaving: tossed off toward the side its answer's key
/// points (← Forgot, → Remembered), tipping as it goes.
struct MemoryCardToss: ViewModifier {
    let offset: CGFloat
    let angle: Double
    let opacity: Double

    func body(content: Content) -> some View {
        content
            .rotationEffect(.degrees(angle), anchor: .bottom)
            .offset(x: offset)
            .opacity(opacity)
    }
}

extension AnyTransition {
    /// A card coming off the deck and going to one side once answered; with
    /// Reduce Motion, a fade.
    static func memoryCard(leavingTo edge: HorizontalEdge, reduceMotion: Bool) -> AnyTransition {
        guard !reduceMotion else { return .opacity }
        let sign: CGFloat = edge == .trailing ? 1 : -1
        return .asymmetric(
            insertion: .scale(scale: 0.97, anchor: .bottom).combined(with: .opacity),
            removal: .modifier(
                active: MemoryCardToss(offset: sign * 360, angle: Double(sign) * 7, opacity: 0),
                identity: MemoryCardToss(offset: 0, angle: 0, opacity: 1)
            )
        )
    }
}

// MARK: - A face's interactive visualization

/// A card face's visualization (`CardVisualization`), run under its words:
/// the chart a chat drew, on the card, as live as it was in the chat — a bar
/// to click for the genes behind it, a slider to move. It runs in a frame
/// sandboxed without `allow-same-origin` under a policy that lets no request
/// out, as a chat reply's does, and takes the height the frame asks for,
/// between 80 and 720 points.
/// A card's face as the review draws it: prose through `cardFaceText`
/// (links, bold, math) and each Markdown table as a grid, its header in
/// semibold over a hairline, its columns aligned as the `|---:|` rule says,
/// so a back that is a table reads as one rather than as pipes. Takes the
/// font, colour and line spacing the call site sets.
struct CardFaceText: View {
    let text: String

    init(_ text: String) {
        self.text = text
    }

    var body: some View {
        let blocks = CardFaceMarkdown.blocks(text)
        if blocks.count == 1, case .text(let words) = blocks[0] {
            Text(words.cardFaceText())
        } else {
            VStack(alignment: .leading, spacing: 12) {
                ForEach(Array(blocks.enumerated()), id: \.offset) { _, block in
                    switch block {
                    case .text(let words):
                        Text(words.cardFaceText())
                            .fixedSize(horizontal: false, vertical: true)
                    case .table(let table):
                        CardFaceTable(table: table)
                    }
                }
            }
            .accessibilityElement(children: .contain)
        }
    }
}

private struct CardFaceTable: View {
    let table: CardFaceMarkdown.Table

    var body: some View {
        Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 6) {
            GridRow {
                ForEach(table.header.indices, id: \.self) { column in
                    cell(table.header[column], column: column)
                        .fontWeight(.semibold)
                        .gridColumnAlignment(alignment(column))
                }
            }
            Divider()
                .gridCellUnsizedAxes(.horizontal)
            ForEach(table.rows.indices, id: \.self) { row in
                GridRow {
                    ForEach(table.rows[row].indices, id: \.self) { column in
                        cell(table.rows[row][column], column: column)
                    }
                }
            }
        }
    }

    private func cell(_ words: String, column: Int) -> some View {
        Text(words.cardFaceText())
            .multilineTextAlignment(textAlignment(column))
            .fixedSize(horizontal: false, vertical: true)
    }

    private func alignment(_ column: Int) -> HorizontalAlignment {
        switch table.alignments[column] {
        case .leading: return .leading
        case .center: return .center
        case .trailing: return .trailing
        }
    }

    private func textAlignment(_ column: Int) -> TextAlignment {
        switch table.alignments[column] {
        case .leading: return .leading
        case .center: return .center
        case .trailing: return .trailing
        }
    }
}

struct MemoryCardVisualizationView: View {
    let html: String
    @State private var height = CGFloat(CardVisualization.minimumHeight)

    var body: some View {
        MemoryCardVisualizationWebView(html: html, height: $height)
            .frame(maxWidth: .infinity)
            .frame(height: height)
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Interactive visualization")
            .accessibilityIdentifier("memory.card.visualization")
    }
}

@MainActor
final class MemoryCardVisualizationCoordinator: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
    var height: Binding<CGFloat>
    var loadedHTML: String?

    init(height: Binding<CGFloat>) {
        self.height = height
    }

    static let handlerName = "cardVisualizationHeight"

    static func configuration(coordinator: MemoryCardVisualizationCoordinator) -> WKWebViewConfiguration {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        configuration.userContentController.add(WeakVisualizationHandler(coordinator), name: handlerName)
        return configuration
    }

    func load(_ html: String, into webView: WKWebView) {
        guard loadedHTML != html else { return }
        loadedHTML = html
        webView.loadHTMLString(CardVisualization.hostPage(html), baseURL: nil)
    }

    /// Only the empty host page and its `srcdoc` frame load: a link, a form
    /// or a script that tries to go anywhere is refused.
    func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationAction: WKNavigationAction,
        decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void
    ) {
        let scheme = navigationAction.request.url?.scheme?.lowercased()
        decisionHandler(scheme == "about" && navigationAction.navigationType == .other ? .allow : .cancel)
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        // The host page's own script, never the visualization's frame.
        guard message.frameInfo.isMainFrame, let value = (message.body as? NSNumber)?.doubleValue else { return }
        let clamped = CGFloat(min(CardVisualization.maximumHeight, max(CardVisualization.minimumHeight, value)))
        if abs(height.wrappedValue - clamped) >= 1 { height.wrappedValue = clamped }
    }
}

/// The content controller holds its handlers strongly; this keeps it from
/// holding the coordinator, and with it the web view, past the card.
@MainActor
private final class WeakVisualizationHandler: NSObject, WKScriptMessageHandler {
    weak var target: (any WKScriptMessageHandler)?
    init(_ target: any WKScriptMessageHandler) { self.target = target }
    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        target?.userContentController(userContentController, didReceive: message)
    }
}

#if os(macOS)
struct MemoryCardVisualizationWebView: NSViewRepresentable {
    let html: String
    @Binding var height: CGFloat

    func makeCoordinator() -> MemoryCardVisualizationCoordinator {
        MemoryCardVisualizationCoordinator(height: $height)
    }

    func makeNSView(context: Context) -> WKWebView {
        let webView = PassThroughScrollWebView(frame: .zero, configuration: MemoryCardVisualizationCoordinator.configuration(coordinator: context.coordinator))
        webView.navigationDelegate = context.coordinator
        webView.setValue(false, forKey: "drawsBackground")
        webView.allowsMagnification = false
        context.coordinator.load(html, into: webView)
        return webView
    }

    func updateNSView(_ webView: WKWebView, context: Context) {
        // Hidden with its pane tab when kept behind another (`StudioKeptPaneTabs`).
        StudioKeptPaneTabs.apply(isShown: context.environment.studioPaneTabIsShown, to: webView)
        context.coordinator.height = $height
        context.coordinator.load(html, into: webView)
    }

    static func dismantleNSView(_ webView: WKWebView, coordinator: MemoryCardVisualizationCoordinator) {
        webView.configuration.userContentController.removeScriptMessageHandler(forName: MemoryCardVisualizationCoordinator.handlerName)
        webView.navigationDelegate = nil
    }

    /// A vertical scroll over the frame scrolls the review, not the frame,
    /// which is sized to its content (`ChatMarkdownView` does the same).
    final class PassThroughScrollWebView: WKWebView {
        override func scrollWheel(with event: NSEvent) {
            guard abs(event.scrollingDeltaY) >= abs(event.scrollingDeltaX) else {
                super.scrollWheel(with: event)
                return
            }
            var ancestor = superview
            while let view = ancestor {
                if let scrollView = view as? NSScrollView {
                    scrollView.scrollWheel(with: event)
                    return
                }
                ancestor = view.superview
            }
            nextResponder?.scrollWheel(with: event)
        }
    }
}
#else
struct MemoryCardVisualizationWebView: UIViewRepresentable {
    let html: String
    @Binding var height: CGFloat

    func makeCoordinator() -> MemoryCardVisualizationCoordinator {
        MemoryCardVisualizationCoordinator(height: $height)
    }

    func makeUIView(context: Context) -> WKWebView {
        let webView = WKWebView(frame: .zero, configuration: MemoryCardVisualizationCoordinator.configuration(coordinator: context.coordinator))
        webView.navigationDelegate = context.coordinator
        webView.isOpaque = false
        webView.backgroundColor = .clear
        webView.scrollView.backgroundColor = .clear
        webView.scrollView.isScrollEnabled = false
        webView.scrollView.bounces = false
        context.coordinator.load(html, into: webView)
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        context.coordinator.height = $height
        context.coordinator.load(html, into: webView)
    }

    static func dismantleUIView(_ webView: WKWebView, coordinator: MemoryCardVisualizationCoordinator) {
        webView.configuration.userContentController.removeScriptMessageHandler(forName: MemoryCardVisualizationCoordinator.handlerName)
        webView.navigationDelegate = nil
    }
}
#endif

// MARK: - Image occlusion

/// The overlay is attached to the fitted image itself, so offsets use its
/// pixels' bounds even when the image is letterboxed by its container.
struct MemoryCardMaskedPicture: View {
    let picture: Image
    let size: CGSize
    let image: MemoryCardImage
    var editing: Binding<[PaperFigureRect]>? = nil
    var revealedAll = false
    var revealFinished: (() -> Void)? = nil

    @GestureState private var drawing: CGRect?
    @State private var revealed = 0
    @State private var started = false

    private var masks: [PaperFigureRect] { editing?.wrappedValue ?? image.masks }

    var body: some View {
        if editing == nil, !revealedAll, !started, let opening = image.prompts.first {
            VStack(alignment: .leading, spacing: 14) {
                question(opening)
                control("Continue to Figure") { started = true }
            }
        } else {
            figure
        }
    }

    private func question(_ words: String) -> some View {
        CardFaceText(words)
            .font(MemoryCardMetrics.frontFont)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var figure: some View {
        VStack(alignment: .leading, spacing: 10) {
            if editing == nil, !revealedAll, image.prompts.indices.contains(revealed + 1) {
                question(image.prompts[revealed + 1])
            }
            picture.resizable()
                .aspectRatio(size, contentMode: .fit)
                .overlay {
                    GeometryReader { geometry in
                        let bounds = geometry.size
                        ZStack(alignment: .topLeading) {
                            ForEach(masks.indices, id: \.self) { index in
                                if editing != nil || (!revealedAll && index >= revealed) {
                                    let mask = masks[index]
                                    Rectangle()
                                        .fill(Color(white: 0.20))
                                        .overlay {
                                            if editing != nil || index == revealed {
                                                Rectangle().strokeBorder(.white, lineWidth: 2)
                                            }
                                        }
                                        .frame(width: mask.width * bounds.width, height: mask.height * bounds.height)
                                        .offset(x: mask.x * bounds.width, y: mask.y * bounds.height)
                                        .zIndex(index == revealed ? 1 : 0)
                                }
                            }
                            if let drawing {
                                Rectangle()
                                    .fill(Color(white: 0.20))
                                    .overlay { Rectangle().strokeBorder(.white, lineWidth: 2) }
                                    .frame(width: drawing.width * bounds.width, height: drawing.height * bounds.height)
                                    .offset(x: drawing.minX * bounds.width, y: drawing.minY * bounds.height)
                                    .zIndex(2)
                            }
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                        .contentShape(Rectangle())
                        .gesture(draw(in: bounds), including: editing == nil ? .none : .gesture)
                        .accessibilityHidden(true)
                    }
                }
                .clipped()
                .accessibilityLabel(image.alt)
            if editing != nil {
                HStack {
                    Text("Drag over the parts to hide.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    control("Undo Last") {
                        if !masks.isEmpty { editing?.wrappedValue.removeLast() }
                    }
                    .disabled(masks.isEmpty)
                    control("Clear All") { editing?.wrappedValue = [] }
                        .disabled(masks.isEmpty)
                }
            } else if !revealedAll, revealed < masks.count {
                control("Reveal Next") {
                    revealed += 1
                    if revealed == masks.count { revealFinished?() }
                }
                .accessibilityValue("\(revealed) of \(masks.count) revealed")
                .accessibilityIdentifier("memory.cards.revealRegion")
            }
        }
    }

    private func control(_ title: String, action: @escaping () -> Void) -> some View {
        Button(title, action: action)
            #if os(macOS)
            .buttonStyle(.hoverWash)
            #else
            .buttonStyle(MobileMemoryPillStyle(kind: .secondary))
            #endif
    }

    private func draw(in size: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 4)
            .updating($drawing) { value, state, _ in
                guard masks.count < MemoryCardImage.maximumMasks else { return }
                state = normalizedRect(from: value, in: size)
            }
            .onEnded { value in
                guard let editing, masks.count < MemoryCardImage.maximumMasks,
                      let rect = normalizedRect(from: value, in: size),
                      rect.width * size.width >= 4, rect.height * size.height >= 4 else { return }
                editing.wrappedValue.append(
                    PaperFigureRect(x: rect.minX, y: rect.minY, width: rect.width, height: rect.height)
                )
            }
    }

    private func normalizedRect(from drag: DragGesture.Value, in size: CGSize) -> CGRect? {
        guard size.width > 0, size.height > 0 else { return nil }
        let startX = min(1, max(0, drag.startLocation.x / size.width))
        let startY = min(1, max(0, drag.startLocation.y / size.height))
        let endX = min(1, max(0, drag.location.x / size.width))
        let endY = min(1, max(0, drag.location.y / size.height))
        return CGRect(x: min(startX, endX), y: min(startY, endY),
                      width: abs(endX - startX), height: abs(endY - startY))
    }
}

struct MemoryCardMaskPicker<Picture: View>: View {
    @Binding var frontImages: [MemoryCardImage]
    @Binding var backImages: [MemoryCardImage]
    @ViewBuilder let picture: (MemoryCardImage, Binding<[PaperFigureRect]>) -> Picture

    @State private var selection: Int?
    @State private var masks: [PaperFigureRect] = []

    private var images: [MemoryCardImage] { frontImages + backImages }
    private var choices: [Int] { images.indices.filter { !images[$0].isAnimation } }

    var body: some View {
        if !choices.isEmpty {
            Group {
                if choices.count == 1, let index = choices.first {
                    Button("Hide Regions") { select(index) }
                    #if os(macOS)
                    .buttonStyle(.hoverWash)
                    #endif
                } else {
                    Menu("Hide Regions") {
                        ForEach(choices, id: \.self) { index in
                            Button("\(index + 1). \(images[index].alt)") { select(index) }
                        }
                    }
                    #if os(macOS)
                    .menuStyle(.borderlessButton)
                    .hoverHighlight()
                    #endif
                }
            }
            .sheet(isPresented: Binding(get: { selection != nil }, set: { if !$0 { selection = nil } })) {
                if let selection, images.indices.contains(selection) {
                    VStack(alignment: .leading, spacing: 16) {
                        picture(images[selection], $masks)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                        HStack {
                            Spacer()
                            Button("Cancel") { self.selection = nil }
                                .keyboardShortcut(.cancelAction)
                            Button("Done") { apply(at: selection) }
                                .keyboardShortcut(.defaultAction)
                        }
                        #if os(macOS)
                        .buttonStyle(.hoverWash)
                        #endif
                    }
                    .textSelection(.disabled)
                    .padding(24)
                    #if os(macOS)
                    .frame(width: 660, height: 530)
                    #endif
                }
            }
        }
    }

    private func select(_ index: Int) {
        masks = images[index].masks
        selection = index
    }

    private func apply(at index: Int) {
        let updated = images.enumerated().map { offset, image in
            if offset == index { return image.withMasks(masks) }
            return masks.isEmpty ? image : image.withMasks([])
        }
        let frontCount = frontImages.count
        frontImages = Array(updated.prefix(frontCount))
        backImages = Array(updated.dropFirst(frontCount))
        selection = nil
    }
}

struct MemoryCardMissingMaskedPicture: View {
    let shown: Bool
    let face: (front: String, back: String)
    let revealFinished: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Picture unavailable", systemImage: "photo.badge.exclamationmark")
                .foregroundStyle(.secondary)
            CardFaceText(CardVisualization.split(face.front).words)
                .font(MemoryCardMetrics.frontFont)
            if shown {
                CardFaceText(CardVisualization.split(face.back).words)
            } else {
                Button("Show Text Answer", action: revealFinished)
                    #if os(macOS)
                    .buttonStyle(.hoverWash)
                    #else
                    .buttonStyle(MobileMemoryPillStyle(kind: .secondary))
                    #endif
            }
        }
    }
}
