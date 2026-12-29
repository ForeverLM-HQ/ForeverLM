import SwiftUI

/// Where a review's pictures come from: a story's own page, or a canvas's photographs of its slides.
struct SlideReviewPictures {
    /// The picture as it moves; nil where there is only the still one.
    var moving: (@MainActor (ConceptStory.Card) -> AnyView)?
    /// The small still one, by the card's id.
    let still: @MainActor (String) async -> CGImage?

    @MainActor
    static func story(_ site: ConceptStorySite, _ pictures: ConceptStoryPictures) -> SlideReviewPictures {
        SlideReviewPictures(
            moving: { card in AnyView(ConceptStoryStageView(site: site, card: card, part: 0) { _ in }) },
            still: { await pictures.picture($0) }
        )
    }
}

/// A story's cards explained back (`SlideReview`): the card's picture, its title and words covered, and under
/// it one question at a time with a box to answer in. Reviewed as a line of argument, the cards stand
/// in order, numbered. It takes the story's place on the Mac and the whole screen on the iPhone, so
/// there is one box to type in and nothing else to press.
struct SlideReviewView: View {
    let map: ConceptStoryMap
    let pictures: SlideReviewPictures
    /// Leaves the review, at the card named.
    let close: (String) -> Void
    /// In a memory session: what comes after this review.
    let onward: Onward?
    let onActivity: () -> Void

    struct Onward {
        /// How many slides are still to come after this review's own.
        let left: Int
        let title: String
        let go: () -> Void
    }

    @State private var session: SlideReviewSession
    /// In a line: the card looked at large.
    @State private var looked: String?
    @FocusState private var isAnswering: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    #if os(iOS)
    @StateObject private var dictation = MobileComposerDictation()
    #endif

    private typealias Metrics = ConceptStoryMetrics

    /// `items` holds at least one. `onDepth` keeps the detail the learner chooses for next time.
    init(map: ConceptStoryMap, pictures: SlideReviewPictures, items: [SlideReview.Item], depth: Int, host: SlideReviewHost,
         onward: Onward? = nil, onActivity: @escaping () -> Void = {}, onDepth: @escaping (Int) -> Void = { _ in }, close: @escaping (String) -> Void) {
        self.map = map
        self.pictures = pictures
        self.close = close
        self.onward = onward
        self.onActivity = onActivity
        _session = State(initialValue: SlideReviewSession(map: map, items: items, depth: depth, host: host, onDepth: onDepth))
    }

    #if DEBUG
    /// A review already under way, for a picture of it.
    init(pictures: SlideReviewPictures, session: SlideReviewSession) {
        map = session.map
        self.pictures = pictures
        close = { _ in }
        onward = nil
        onActivity = {}
        _session = State(initialValue: session)
    }
    #endif

    private var ground: ConceptStoryGround { ConceptStoryGround(map.story.ground) }

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                ground.color(level: map[session.card]?.level ?? 0)
                    .ignoresSafeArea()
                    .animation(reduceMotion ? nil : .easeOut(duration: 0.35), value: session.card)
                VStack(spacing: 0) {
                    header
                    if session.phase == .finished { result } else { review(in: proxy.size) }
                }
                .frame(maxWidth: 1180, maxHeight: .infinity, alignment: .top)
            }
        }
        .environment(\.colorScheme, .dark)
        .foregroundStyle(.white)
        #if os(iOS)
        .task { await dictation.refreshAvailability() }
        .onDisappear { Task { await dictation.cancel() } }
        #endif
        // Left without Finish, what was explained is still scheduled.
        .onDisappear { session.finish() }
        .onChange(of: session.index) { _, _ in looked = nil }
        .onChange(of: session.draft) { _, _ in onActivity() }
        .onChange(of: session.turns.count) { _, _ in onActivity() }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("slide.review")
    }

    // MARK: The parts of the screen

    private var header: some View {
        HStack(spacing: 8) {
            Text(session.phase == .finished ? map.story.title : SlideReview.place(of: session.card, in: map))
                .font(Metrics.headerFont)
                .lineLimit(1)
                .textSelection(.disabled)
                .frame(maxWidth: .infinity, alignment: .leading)
            if session.phase != .finished {
                if session.levels > 0 { detail }
                let left = session.left + (onward?.left ?? 0)
                if left > 0 {
                    Button { if session.left > 0 { session.next() } else { onward?.go() } } label: { capsule("Next (\(left) Left)") }
                        .conceptStoryButtonStyle()
                        .accessibilityIdentifier("slide.review.next")
                }
            } else if let onward {
                Button(action: onward.go) { capsule(onward.title) }
                    .conceptStoryButtonStyle()
                    .accessibilityIdentifier("slide.review.onward")
            }
            Button {
                // Nothing said yet, or the result is already up: there is nothing to show first.
                if session.phase == .finished || session.turns.isEmpty { close(session.card) } else { session.finish() }
            } label: {
                capsule(session.phase == .finished ? "Close" : "Finish")
            }
            .conceptStoryButtonStyle()
            #if os(macOS)
            .keyboardShortcut(.cancelAction)
            #endif
            .accessibilityIdentifier("slide.review.finish")
        }
        .padding(.horizontal, Metrics.margin)
        .padding(.vertical, 6)
    }

    private func capsule(_ title: String) -> some View {
        Text(title)
            .font(Metrics.buttonFont)
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 14)
            .frame(minHeight: Metrics.control)
            .background(Capsule().fill(.white.opacity(0.16)))
            .contentShape(Capsule())
    }

    private var detail: some View {
        Menu {
            SlideReviewDetailPicker(levels: session.levels, depth: $session.depth)
        } label: {
            Label("Detail", systemImage: "square.3.layers.3d.down.right")
                .labelStyle(.iconOnly)
                .font(Metrics.buttonFont)
                .frame(minWidth: Metrics.control, minHeight: Metrics.control)
                .contentShape(Rectangle())
        }
        .menuStyle(.button)
        .menuIndicator(.hidden)
        .conceptStoryButtonStyle()
        .fixedSize()
        .help("How much detail you are asked for")
        .accessibilityLabel("Detail")
        .accessibilityValue(SlideReview.detail(min(session.depth, session.levels)))
        .accessibilityIdentifier("slide.review.detail")
    }

    @ViewBuilder
    private func review(in size: CGSize) -> some View {
        let isWide = size.width >= Metrics.wide && size.width > size.height * 0.9
        if isWide {
            HStack(alignment: .center, spacing: 32) {
                picture.frame(maxHeight: 640)
                VStack(spacing: 12) {
                    talk(isWide: true)
                    answer
                }
                .frame(width: min(440, size.width * 0.42))
            }
            .padding(.horizontal, Metrics.margin)
            .padding(.vertical, 12)
            .frame(maxHeight: .infinity)
        } else {
            VStack(spacing: 10) {
                picture.frame(height: max(120, size.height * 0.36))
                talk(isWide: false)
                answer
            }
            .padding(.horizontal, Metrics.margin)
            .padding(.bottom, 8)
        }
    }

    @ViewBuilder
    private var picture: some View {
        if session.item.isLine {
            if let looked, session.line.contains(looked) {
                large(looked)
                    .contentShape(Rectangle())
                    .overlay(alignment: .topLeading) {
                        Button { self.looked = nil } label: { capsule("All Cards") }
                            .conceptStoryButtonStyle()
                            .accessibilityIdentifier("slide.review.all")
                    }
            } else {
                line
            }
        } else {
            large(session.card)
        }
    }

    /// The cards of the line in order. The ones the question is about are ringed, and those whose
    /// place in the argument came across are ticked.
    private var line: some View {
        let cards = session.line, covered = session.covered
        let top = cards.compactMap { map[$0]?.level }.min() ?? 0
        return ScrollView(.vertical) {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 116, maximum: 200), spacing: 10)], spacing: 10) {
                ForEach(Array(cards.enumerated()), id: \.element) { index, id in
                    let isAbout = session.about.contains(id), isCovered = covered.contains(id)
                    Button { looked = id } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            SlideReviewStill(id: id, pictures: pictures, fills: true)
                                .aspectRatio(1.6, contentMode: .fit)
                                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                                .overlay {
                                    if isAbout { RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(.white, lineWidth: 3) }
                                }
                            HStack(spacing: 4) {
                                Text("\(index + 1)").monospacedDigit()
                                if isCovered { Image(systemName: "checkmark") }
                                if (map[id]?.level ?? top) > top { Text("Detail").opacity(0.8) }
                            }
                            .font(Metrics.smallFont)
                            if session.showsWords {
                                Text(map[id]?.card.title ?? "").font(Metrics.smallFont).multilineTextAlignment(.leading)
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .conceptStoryButtonStyle()
                    .accessibilityLabel(session.showsWords ? "\(index + 1). \(map[id]?.card.title ?? "")" : "Card \(index + 1)")
                    .accessibilityValue(isCovered ? "Explained" : "")
                    .accessibilityHint("Shows this card large")
                    .accessibilityIdentifier("slide.review.line.\(index + 1)")
                }
            }
            .padding(3)
        }
        .scrollBounceBehavior(.basedOnSize)
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder
    private func large(_ id: String) -> some View {
        if let card = map[id]?.card {
            Group {
                if let moving = pictures.moving { moving(card) } else { SlideReviewStill(id: id, pictures: pictures, fills: false) }
            }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .accessibilityElement(children: .contain)
                .accessibilityLabel(session.showsWords ? card.title : "The card's picture")
        }
    }

    private func talk(isWide: Bool) -> some View {
        ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: 12) {
                if !session.said.isEmpty {
                    Text(session.said).font(Metrics.linkFont).opacity(0.85)
                }
                Text(session.question)
                    .font(isWide ? Metrics.wideWordsFont : Metrics.wordsFont)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("slide.review.question")
                if session.showsWords, !session.item.isLine {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(map[session.card]?.card.title ?? "").font(Metrics.headerFont)
                        Text((map[session.card]?.card.words ?? []).joined(separator: " ")).font(Metrics.linkFont)
                    }
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(.white.opacity(0.12)))
                        .accessibilityIdentifier("slide.review.words")
                }
                if let failure = session.failure ?? session.saveFailure {
                    Label(failure, systemImage: "exclamationmark.triangle").font(Metrics.smallFont)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 4)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: session.showsWords)
        }
        .scrollBounceBehavior(.basedOnSize)
        .id("\(session.index)|\(session.turns.count)")
    }

    // MARK: Answering

    private var answer: some View {
        VStack(spacing: 6) {
            Group {
                #if os(macOS)
                MemoryCardAttemptBox(text: $session.draft, onSubmit: { session.send() }, task: .chat, identifier: "slide.review.answer")
                #else
                MobileCardAttemptComposer(text: $session.draft, dictation: dictation, focus: $isAnswering, identifierPrefix: "slide.review") {
                    session.send()
                }
                #endif
            }
            .disabled(session.phase == .asking)
            .opacity(session.phase == .asking ? 0.5 : 1)
            HStack(spacing: 8) {
                if session.phase == .asking {
                    ProgressView().controlSize(.small)
                    Text("Reading your answer").font(Metrics.smallFont)
                    Spacer(minLength: 0)
                } else {
                    quiet("I Don't Know", identifier: "slide.review.dontknow") { session.sendDontKnow() }
                    Spacer(minLength: 0)
                    quiet(session.showsWords ? "Hide Text" : "Show Text", identifier: "slide.review.show") { session.showsWords.toggle() }
                }
            }
            .frame(minHeight: Metrics.control)
        }
    }

    private func quiet(_ title: String, identifier: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(Metrics.buttonFont)
                .padding(.horizontal, 6)
                .frame(minHeight: Metrics.control)
                .contentShape(Rectangle())
        }
        .conceptStoryButtonStyle()
        .accessibilityIdentifier(identifier)
    }

    // MARK: What came of it

    private var result: some View {
        let outcome = session.outcome
        return ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: 22) {
                ForEach(session.missingInLines, id: \.self) { missing in
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Missing in the Argument").font(Metrics.titleFont).accessibilityAddTraits(.isHeader)
                        Text(missing).font(Metrics.wordsFont)
                    }
                }
                if !outcome.shaky.isEmpty { list("To Come Back To", outcome.shaky) }
                if !outcome.held.isEmpty { list("You Explained", outcome.held) }
                if outcome.held.isEmpty, outcome.shaky.isEmpty {
                    Text("Nothing was explained this time.").font(Metrics.wordsFont)
                }
                if let failure = session.saveFailure {
                    Label(failure, systemImage: "exclamationmark.triangle").font(Metrics.smallFont)
                }
            }
            .frame(maxWidth: 620, alignment: .leading)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, Metrics.margin)
            .padding(.vertical, 16)
        }
        .accessibilityIdentifier("slide.review.result")
    }

    private func list(_ title: String, _ cards: [String]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(Metrics.titleFont).accessibilityAddTraits(.isHeader)
            ForEach(cards, id: \.self) { id in
                Button { close(id) } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(map[id]?.card.title ?? "").font(Metrics.wordsFont)
                        if let missing = session.missing(id) { Text(missing).font(Metrics.linkFont).opacity(0.85) }
                    }
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, minHeight: Metrics.target, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .conceptStoryButtonStyle()
                .accessibilityHint("Opens this card")
            }
        }
    }
}

/// How many levels under what is reviewed the questions may go.
struct SlideReviewDetailPicker: View {
    let levels: Int
    @Binding var depth: Int

    var body: some View {
        // What was chosen for a deeper set stays chosen; here it means all there is.
        Picker("Detail", selection: Binding(get: { min(depth, levels) }, set: { depth = $0 })) {
            ForEach(0...max(0, levels), id: \.self) { Text(SlideReview.detail($0)).tag($0) }
        }
        .pickerStyle(.inline)
    }
}

/// A card's still picture.
private struct SlideReviewStill: View {
    let id: String
    let pictures: SlideReviewPictures
    /// Fills its frame, cut at the edges, instead of standing whole in it.
    let fills: Bool
    @State private var image: CGImage?

    var body: some View {
        Color.black.opacity(fills ? 0.35 : 0)
            .overlay {
                if let image {
                    Image(decorative: image, scale: 2).resizable().aspectRatio(contentMode: fills ? .fill : .fit)
                }
            }
            .clipped()
            .task(id: id) { image = await pictures.still(id) }
            .accessibilityHidden(true)
    }
}
