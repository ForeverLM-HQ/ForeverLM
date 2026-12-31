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
        .task(id: session.phase == .finished) { await session.readStories() }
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
            if let looked, let index = session.line.firstIndex(of: looked) {
                VStack(spacing: 8) {
                    large(looked)
                    lookedAt(index)
                }
            } else {
                line
            }
        } else {
            large(session.card)
        }
    }

    /// Under a card of the line looked at large: on to the ones beside it, or back to all.
    private func lookedAt(_ index: Int) -> some View {
        let line = session.line
        func step(_ by: Int, _ symbol: String, _ name: String) -> some View {
            Button { looked = line[index + by] } label: {
                Image(systemName: symbol)
                    .font(Metrics.buttonFont)
                    .frame(minWidth: Metrics.target, minHeight: Metrics.control)
                    .contentShape(Rectangle())
            }
            .conceptStoryButtonStyle()
            .disabled(!line.indices.contains(index + by))
            .accessibilityLabel(name)
        }
        return HStack(spacing: 8) {
            step(-1, "chevron.left", "Previous")
            Text("\(index + 1) of \(line.count)").font(Metrics.buttonFont).monospacedDigit()
            step(1, "chevron.right", "Next")
            Spacer(minLength: 0)
            Button { looked = nil } label: { capsule("Show All") }
                .conceptStoryButtonStyle()
                .accessibilityIdentifier("slide.review.all")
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
                        if let said = session.background?.said[session.card] {
                            Text("What Was Said").font(Metrics.headerFont).padding(.top, 6)
                            SpokenWordsView(said: said, points: session.background?.points[session.card] ?? [], isInReview: true).font(Metrics.linkFont)
                        }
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
                ForEach(session.told, id: \.self) { root in
                    if let story = session.stories[root] {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(session.basis(root).title).font(Metrics.titleFont).accessibilityAddTraits(.isHeader)
                            if session.told.count > 1, let part = map[root]?.card.title { Text(part).font(Metrics.linkFont).opacity(0.85) }
                            Text(story).font(Metrics.wordsFont).textSelection(.enabled)
                        }
                        .accessibilityIdentifier("slide.review.story")
                    }
                }
                if session.isReadingStories {
                    HStack(spacing: 8) {
                        ProgressView().controlSize(.small)
                        Text("Writing the story, to compare with yours").font(Metrics.linkFont)
                    }
                } else if let failure = session.storyFailure {
                    VStack(alignment: .leading, spacing: 6) {
                        Label(failure, systemImage: "exclamationmark.triangle").font(Metrics.smallFont)
                        Button { Task { await session.readStories() } } label: { capsule("Try Again") }.conceptStoryButtonStyle()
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

#if os(macOS)
/// The story of a deck as a mode of its own, over the whole window (product owner, 2026-12-30: "make
/// sure you make this a nice mode"): the slide large, the others in a strip under it, and beside it a
/// page to say or write it on. Compare holds that against the talk and the papers and asks one
/// question; Show the Story puts the story itself beside the learner's. Return starts a new line.
struct SlideStoryView: View {
    let pictures: SlideReviewPictures
    /// Names the deck, for what was written and not yet compared.
    let placeID: String
    /// Leaves the mode, at the slide named.
    let close: (String) -> Void

    @State private var session: SlideReviewSession
    /// The slide on the stage.
    @State private var shown: String
    /// The parts whose story was asked for.
    @State private var revealed: Set<String> = []
    @State private var speech = StorySpeech()
    @FocusState private var isWriting: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// What was written before Compare, by deck and part, while the app runs: leaving loses nothing.
    private static var drafts: [String: String] = [:]

    private typealias Metrics = ConceptStoryMetrics
    private static let ground = Color(red: 0.075, green: 0.078, blue: 0.09)
    private static let page = Color(red: 0.125, green: 0.129, blue: 0.145)
    private static let thumb = CGSize(width: 112, height: 63)

    /// `start` is the slide to begin on; `items` holds at least one, each a line.
    init(map: ConceptStoryMap, pictures: SlideReviewPictures, items: [SlideReview.Item], start: String?, placeID: String, depth: Int,
         host: SlideReviewHost, onDepth: @escaping (Int) -> Void = { _ in }, close: @escaping (String) -> Void) {
        let session = SlideReviewSession(map: map, items: items, depth: depth, host: host, onDepth: onDepth)
        self.init(pictures: pictures, session: session, start: start, placeID: placeID, close: close)
    }

    /// `showsStory` opens on the comparison, for a picture of it.
    init(pictures: SlideReviewPictures, session: SlideReviewSession, start: String?, placeID: String, showsStory: Bool = false,
         close: @escaping (String) -> Void) {
        self.pictures = pictures
        self.placeID = placeID
        self.close = close
        _session = State(initialValue: session)
        _shown = State(initialValue: start ?? session.line.first ?? "")
        _revealed = State(initialValue: showsStory ? [session.item.card] : [])
    }

    private var root: String { session.item.card }
    private var hasTold: Bool { session.told.contains(root) }
    private var isRevealed: Bool { revealed.contains(root) }
    /// The slide shown, held inside the part and the detail chosen.
    private var index: Int { session.line.firstIndex(of: shown) ?? 0 }
    private var draftKey: String { placeID + "|" + root }

    var body: some View {
        VStack(spacing: 0) {
            header
            GeometryReader { space in
                HStack(spacing: 24) {
                    VStack(spacing: 14) {
                        stage
                        strip
                    }
                    page
                        .frame(width: min(480, max(350, space.size.width * 0.33)))
                }
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 24)
        }
        .background(Self.ground.ignoresSafeArea())
        .environment(\.colorScheme, .dark)
        // The sheet's window too, so the caret and the selection are drawn for a dark page.
        .preferredColorScheme(.dark)
        .foregroundStyle(.white)
        .onAppear {
            takeDraft()
            if hasTold, let about = session.about.first { shown = about }
            if isRevealed { reveal() }
        }
        .onChange(of: session.index) { _, _ in
            shown = session.line.first ?? ""
            takeDraft()
        }
        .onChange(of: session.draft) { _, draft in
            if !hasTold { Self.drafts[draftKey] = draft.isEmpty ? nil : draft }
        }
        .onChange(of: session.turns.count) { _, _ in
            Self.drafts[draftKey] = nil
            // The slide the question is about comes up by itself.
            if let about = session.about.first { shown = about }
        }
        .onDisappear {
            // Left while speaking: the words heard so far are kept too.
            let heard = speech.cancel()
            if !hasTold, !heard.isEmpty { Self.drafts[draftKey] = Self.joined(session.draft, heard) }
            session.finish()
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("slide.story")
    }

    // MARK: Head

    private var header: some View {
        HStack(spacing: 12) {
            Button { close(shown) } label: {
                Image(systemName: "xmark")
                    .font(Metrics.buttonFont)
                    .frame(width: Metrics.control, height: Metrics.control)
                    .contentShape(Rectangle())
            }
            .conceptStoryButtonStyle()
            .keyboardShortcut(.cancelAction)
            .help("Close")
            .accessibilityLabel("Close")
            .accessibilityIdentifier("slide.story.close")
            Text(session.map.story.title).font(Metrics.headerFont).lineLimit(1).truncationMode(.tail)
            if let part = session.map[root]?.card.title {
                Text(part).font(Metrics.linkFont).foregroundStyle(.white.opacity(0.7)).lineLimit(1)
            }
            Spacer(minLength: 12)
            if session.levels > 0 {
                Menu { SlideReviewDetailPicker(levels: session.levels, depth: $session.depth) } label: {
                    Label("Detail", systemImage: "square.3.layers.3d.down.right").labelStyle(.iconOnly)
                }
                .menuStyle(.button)
                .menuIndicator(.hidden)
                .conceptStoryButtonStyle()
                .fixedSize()
                .help("Show the deeper slides too")
                .accessibilityLabel("Detail")
            }
            if session.left > 0 {
                Button { session.next() } label: {
                    Text("Next Part (\(session.left) Left)")
                        .font(Metrics.buttonFont)
                        .padding(.horizontal, 10)
                        .frame(minHeight: Metrics.control)
                        .contentShape(Rectangle())
                }
                .conceptStoryButtonStyle()
                .disabled(speech.phase != .idle)
                .accessibilityIdentifier("slide.story.next")
            }
        }
        .padding(.horizontal, 20)
        .frame(height: 52)
    }

    // MARK: The slides

    private var stage: some View {
        SlideReviewStill(id: session.line.indices.contains(index) ? session.line[index] : shown, pictures: pictures, fills: false)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .accessibilityElement()
            .accessibilityLabel("Slide \(index + 1) of \(session.line.count)")
    }

    private var strip: some View {
        HStack(spacing: 10) {
            stepButton(-1, "chevron.left", "Previous Slide", "[", .leftArrow)
            // A few slides stand in the middle; more than fit scroll.
            if session.line.count <= 16 {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 10) { stripSlides }.padding(3)
                    scrollingStrip
                }
            } else {
                scrollingStrip
            }
            stepButton(1, "chevron.right", "Next Slide", "]", .rightArrow)
        }
        .frame(maxWidth: .infinity)
        .frame(height: Self.thumb.height + 26)
    }

    private var stripSlides: some View {
        ForEach(Array(session.line.enumerated()), id: \.element) { offset, id in stripSlide(id, number: offset + 1) }
    }

    private var scrollingStrip: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal) {
                LazyHStack(spacing: 10) { stripSlides }.padding(3)
            }
            .scrollIndicators(.never)
            .onChange(of: shown) { _, shown in
                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) { proxy.scrollTo(shown, anchor: .center) }
            }
            .onAppear { proxy.scrollTo(shown, anchor: .center) }
        }
    }

    private func stepButton(_ by: Int, _ symbol: String, _ name: String, _ key: KeyEquivalent, _ arrow: KeyEquivalent) -> some View {
        Button { shown = session.line[index + by] } label: {
            Image(systemName: symbol)
                .font(Metrics.buttonFont)
                .frame(width: Metrics.control, height: Self.thumb.height)
                .contentShape(Rectangle())
        }
        .conceptStoryButtonStyle()
        // The arrow keys are the text's, except while speaking: then they turn the slides.
        .keyboardShortcut(speech.phase == .idle ? key : arrow, modifiers: speech.phase == .idle ? .command : [])
        .disabled(!session.line.indices.contains(index + by))
        .opacity(session.line.indices.contains(index + by) ? 1 : 0.3)
        .help("\(name) (⌘\(String(key.character)))")
        .accessibilityLabel(name)
    }

    private func stripSlide(_ id: String, number: Int) -> some View {
        let isShown = session.line.indices.contains(index) && session.line[index] == id
        let isCovered = hasTold && session.covered.contains(id)
        let isAsked = hasTold && !isRevealed && session.about.contains(id)
        return Button { shown = id } label: {
            VStack(spacing: 5) {
                SlideReviewStill(id: id, pictures: pictures, fills: true)
                    .frame(width: Self.thumb.width, height: Self.thumb.height)
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                    .opacity(isShown ? 1 : 0.62)
                    .overlay {
                        if isShown { RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(.white, lineWidth: 2) }
                    }
                HStack(spacing: 3) {
                    Text("\(number)").monospacedDigit()
                    if isCovered { Image(systemName: "checkmark").imageScale(.small) }
                    if isAsked { Image(systemName: "questionmark").imageScale(.small) }
                }
                .font(Metrics.smallFont)
                .foregroundStyle(.white.opacity(isShown || isAsked ? 1 : 0.7))
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .id(id)
        .accessibilityLabel("Slide \(number)")
        .accessibilityValue(isAsked ? "The question is about this slide" : isCovered ? "In your story" : "")
        .accessibilityAddTraits(isShown ? .isSelected : [])
    }

    // MARK: The page

    private var page: some View {
        Group {
            if isRevealed { compared } else if hasTold { asked } else { writing }
        }
        .padding(22)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Self.page))
    }

    private func heading(_ text: String) -> some View {
        Text(text).font(Metrics.titleFont).fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
    }

    private func label(_ text: String) -> some View {
        Text(text).font(Metrics.headerFont).foregroundStyle(.white.opacity(0.7)).accessibilityAddTraits(.isHeader)
    }

    private func words(_ text: String) -> some View {
        Text(text).font(.system(size: 16)).lineSpacing(5).textSelection(.enabled)
            .fixedSize(horizontal: false, vertical: true)
            .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private var failure: some View {
        if let failure = session.failure ?? session.storyFailure ?? session.saveFailure ?? speech.failure {
            Label(failure, systemImage: "exclamationmark.triangle").font(Metrics.smallFont)
        }
    }

    private var writing: some View {
        VStack(alignment: .leading, spacing: 12) {
            heading("What story do these slides tell?")
            answering(hint: "Say or write what each slide adds, why it leads to the next, and what they show together", main: "Compare")
        }
    }

    /// After Compare: what came across, one question about the weakest step, and room to answer it.
    private var asked: some View {
        VStack(alignment: .leading, spacing: 14) {
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: 16) {
                    if !session.said.isEmpty { words(session.said) }
                    Text(session.question)
                        .font(Metrics.wordsFont)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("slide.story.question")
                    if let told = session.firstTelling(root) {
                        VStack(alignment: .leading, spacing: 6) {
                            label("Your Story")
                            words(told).opacity(0.85)
                        }
                    }
                }
            }
            .scrollBounceBehavior(.basedOnSize)
            .id(session.turns.count)
            Divider().overlay(.white.opacity(0.15))
            answering(hint: "Say or write your answer", main: "Answer")
                .frame(height: 210)
        }
    }

    /// Room to answer aloud or in writing. What is said shows as it is said and then stands as text
    /// to correct; nothing is sent until the filled button is pressed, and a pause never ends it.
    @ViewBuilder
    private func answering(hint: String, main title: String) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            if speech.phase == .idle {
                TextEditor(text: $session.draft)
                    .font(.system(size: 17))
                    .lineSpacing(6)
                    .scrollContentBackground(.hidden)
                    .focused($isWriting)
                    .padding(.leading, -5)
                    .overlay(alignment: .topLeading) {
                        if session.draft.isEmpty {
                            Text(hint)
                                .font(.system(size: 17))
                                .lineSpacing(6)
                                .foregroundStyle(.white.opacity(0.6))
                                .allowsHitTesting(false)
                                .accessibilityHidden(true)
                        }
                    }
                    .disabled(session.phase == .asking)
                    .opacity(session.phase == .asking ? 0.6 : 1)
                    .accessibilityLabel(hasTold ? "Your answer" : "Your story")
                    .accessibilityIdentifier("slide.story.text")
            } else {
                ScrollView(.vertical) {
                    Text(spoken.isEmpty ? "Listening. Take your time; a pause doesn't end it." : spoken)
                        .font(.system(size: 17))
                        .lineSpacing(6)
                        .foregroundStyle(.white.opacity(spoken.isEmpty ? 0.6 : 1))
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .defaultScrollAnchor(.bottom)
                .frame(maxHeight: .infinity, alignment: .top)
                .accessibilityIdentifier("slide.story.heard")
            }
            failure
            HStack(spacing: 10) { controls(title) }
                .frame(minHeight: 34)
        }
    }

    /// One filled button at a time, always on Command-Return: Speak, then Done, then `title`.
    @ViewBuilder
    private func controls(_ title: String) -> some View {
        if session.phase == .asking {
            ProgressView().controlSize(.small)
            Text("Comparing").font(Metrics.linkFont)
            Spacer(minLength: 0)
        } else if speech.phase == .hearing {
            StoryLevels(meter: speech.meter)
            main("Done", symbol: "stop.fill") { finishSpeaking() }
                .help("Stop listening and read it back (⌘Return)")
                .accessibilityIdentifier("slide.story.done")
        } else if speech.phase == .writing {
            ProgressView().controlSize(.small)
            Text("Writing down what you said").font(Metrics.linkFont)
            Spacer(minLength: 0)
        } else {
            if hasTold {
                quiet("Show the Story") { reveal() }.accessibilityIdentifier("slide.story.show")
            } else if !session.canSend {
                quiet("I Don't Know") { session.sendDontKnow() }
            }
            Spacer(minLength: 0)
            if session.canSend {
                quiet("Speak", symbol: "mic.fill") { startSpeaking() }
                    .help("Say more; it is added to the text")
                main(title) { session.send() }
                    .help("Compare with the talk and the papers (⌘Return)")
                    .accessibilityIdentifier("slide.story.compare")
            } else {
                main("Speak", symbol: "mic.fill") { startSpeaking() }
                    .help("Say it out loud (⌘Return)")
                    .accessibilityIdentifier("slide.story.speak")
            }
        }
    }

    /// What was typed, then what is being said.
    private var spoken: String { Self.joined(session.draft, speech.words) }

    private static func joined(_ typed: String, _ said: String) -> String {
        [typed, said].map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }.joined(separator: "\n")
    }

    /// The story beside the learner's. A number in it brings up that slide.
    private var compared: some View {
        VStack(alignment: .leading, spacing: 14) {
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: 22) {
                    VStack(alignment: .leading, spacing: 8) {
                        heading(session.basis(root).title)
                        if let story = session.stories[root] {
                            Text(linked(story)).font(.system(size: 16)).lineSpacing(5).tint(.white).textSelection(.enabled)
                                .fixedSize(horizontal: false, vertical: true)
                                .environment(\.openURL, OpenURLAction { url in
                                    if let number = Int(url.lastPathComponent), session.line.indices.contains(number - 1) { shown = session.line[number - 1] }
                                    return .handled
                                })
                                .accessibilityIdentifier("slide.story.told")
                        } else if session.isReadingStories {
                            HStack(spacing: 10) {
                                ProgressView().controlSize(.small)
                                Text("Writing the story").font(Metrics.linkFont)
                            }
                        } else if session.storyFailure != nil {
                            failure
                            quiet("Try Again") { reveal() }
                        }
                    }
                    if let missing = session.turns.last(where: { $0.isLine && $0.card == root && $0.verdict != nil })?.missing, !missing.isEmpty {
                        VStack(alignment: .leading, spacing: 6) {
                            label("Missing in Yours")
                            words(missing)
                        }
                    }
                    if let told = session.firstTelling(root) {
                        VStack(alignment: .leading, spacing: 6) {
                            label("Your Story")
                            words(told)
                        }
                    }
                }
            }
            .scrollBounceBehavior(.basedOnSize)
            HStack {
                Spacer(minLength: 0)
                if session.left > 0 { main("Next Part") { session.next() } } else { main("Done") { close(shown) } }
            }
        }
    }

    // MARK: Acts

    private func quiet(_ title: String, symbol: String? = nil, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let symbol { Image(systemName: symbol) }
                Text(title)
            }
            .font(Metrics.buttonFont).padding(.horizontal, 6).frame(minHeight: Metrics.control).contentShape(Rectangle())
        }
        .conceptStoryButtonStyle()
    }

    /// The one filled button of the page.
    private func main(_ title: String, symbol: String? = nil, action: @escaping () -> Void) -> some View {
        SlideStoryMainButton(title: title, symbol: symbol, action: action)
            .keyboardShortcut(.return, modifiers: .command)
    }

    private func takeDraft() {
        if !hasTold { session.draft = Self.drafts[draftKey] ?? "" }
        isWriting = true
    }

    private func reveal() {
        let root = root
        revealed.insert(root)
        Task { await session.readStories(of: [root]) }
    }

    private func startSpeaking() {
        isWriting = false
        speech.start()
    }

    /// What was said goes after what was typed, to be read and corrected.
    private func finishSpeaking() {
        Task { @MainActor in
            guard let said = await speech.finish() else { return }
            session.draft = Self.joined(session.draft, said)
            isWriting = true
        }
    }

    /// The story with each slide it points at, "(3)", as a link.
    private func linked(_ story: String) -> AttributedString {
        var text = AttributedString(story)
        for match in story.matches(of: /\(([0-9]{1,3})\)/) {
            guard let start = AttributedString.Index(match.range.lowerBound, within: text),
                  let end = AttributedString.Index(match.range.upperBound, within: text) else { continue }
            text[start..<end].link = URL(string: "slide:///\(match.output.1)")
            text[start..<end].underlineStyle = .single
        }
        return text
    }
}

/// Hears a story told aloud. The words show as they are said where this Mac can hear them itself
/// (`KnowledgeMapVoiceListener`); the chat's transcription model then writes the whole of it down.
/// Without that it is recorded and written down after. A pause never stops it: a story is long.
@MainActor
@Observable
final class StorySpeech {
    enum Phase { case idle, hearing, writing }

    private(set) var phase = Phase.idle
    /// The words so far, while they are said.
    private(set) var words = ""
    private(set) var failure: String?
    /// The microphone's level, for a view of its own (`StoryLevels`).
    private(set) var meter = DictationMeter()

    @ObservationIgnored private lazy var dictation = ReviewDictationService()
    /// A `KnowledgeMapVoiceListener`, on a macOS that has it.
    @ObservationIgnored private var listener: AnyObject?
    @ObservationIgnored private var starting: Task<Void, Never>?
    /// Each start and cancel is a new run; what an older one still brings in is dropped.
    @ObservationIgnored private var run = 0

    func start() {
        guard phase == .idle else { return }
        run += 1
        phase = .hearing
        words = ""
        failure = nil
        meter = DictationMeter()
        let id = run
        starting = Task { await open(id) }
    }

    private func open(_ id: Int) async {
        if #available(macOS 26.0, *), let locale = await KnowledgeMapVoiceListener.locale(),
           await KnowledgeMapVoiceListener.isReady(for: locale) {
            guard id == run, phase == .hearing else { return }
            let hearing = KnowledgeMapVoiceListener()
            let meter = meter
            let began = Date()
            hearing.onWords = { [weak self] words in
                if let self, id == self.run { self.words = words }
            }
            hearing.onLevel = { level in
                meter.levels = Array(meter.levels.dropFirst()) + [level]
                let seconds = Int(Date().timeIntervalSince(began))
                if seconds != meter.seconds { meter.seconds = seconds }
            }
            listener = hearing
            do {
                try await hearing.start(locale: locale)
                if id != run { hearing.cancel() }
                return
            } catch KnowledgeMapVoiceListener.Failure.microphoneDenied {
                hearing.cancel()
                guard id == run else { return }
                listener = nil
                failure = KnowledgeMapVoiceListener.Failure.microphoneDenied.localizedDescription
                phase = .idle
                return
            } catch {
                // This Mac cannot hear it after all: it is recorded instead.
                hearing.cancel()
                if id == run { listener = nil }
            }
        }
        guard id == run, phase == .hearing else { return }
        meter = dictation.meter
        await dictation.startRecording()
        guard id == run else { return }
        if !dictation.isRecording {
            failure = dictation.errorMessage ?? "Could not start listening"
            phase = .idle
        }
    }

    /// Everything said, written down; nil when nothing was, or the mode was left.
    func finish() async -> String? {
        guard phase == .hearing else { return nil }
        phase = .writing
        let id = run
        await starting?.value
        guard id == run, phase == .writing else { return nil }
        var said: String?
        if #available(macOS 26.0, *), let hearing = listener as? KnowledgeMapVoiceListener {
            listener = nil
            let (heard, recording) = await hearing.finish()
            said = heard
            if let recording {
                let written = try? await dictation.transcribeRecording(at: recording)
                try? FileManager.default.removeItem(at: recording)
                said = Self.fuller(written: written ?? "", heard: heard)
            }
        } else {
            // There is no second copy of the words here, so a failed call is tried once more.
            said = await dictation.stopAndTranscribe(attempts: 2)
        }
        guard id == run else { return nil }
        phase = .idle
        words = ""
        if let said, !said.isEmpty { return said }
        failure = dictation.errorMessage ?? "Nothing was heard"
        return nil
    }

    /// Stops, and gives back the words heard so far.
    func cancel() -> String {
        run += 1
        if #available(macOS 26.0, *), let hearing = listener as? KnowledgeMapVoiceListener { hearing.cancel() }
        listener = nil
        dictation.cancelRecording()
        phase = .idle
        defer { words = "" }
        return words
    }

    /// The model's text, unless it broke off well before the words this Mac heard.
    nonisolated static func fuller(written: String, heard: String) -> String {
        let written = written.trimmingCharacters(in: .whitespacesAndNewlines)
        return written.count * 10 >= heard.count * 6 && !written.isEmpty ? written : heard
    }
}

/// The microphone's level and how long it has been open, redrawn apart from the page.
private struct StoryLevels: View {
    @ObservedObject var meter: DictationMeter

    var body: some View {
        HStack(spacing: 10) {
            HStack(spacing: 3) {
                ForEach(Array(meter.levels.suffix(24).enumerated()), id: \.offset) { _, level in
                    Capsule().frame(width: 3, height: max(3, 26 * level))
                }
            }
            .frame(height: 26)
            Text(String(format: "%d:%02d", meter.seconds / 60, meter.seconds % 60))
                .font(ConceptStoryMetrics.linkFont)
                .monospacedDigit()
            Spacer(minLength: 0)
        }
        .foregroundStyle(.white.opacity(0.85))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Listening")
    }
}

private struct SlideStoryMainButton: View {
    let title: String
    var symbol: String?
    let action: () -> Void
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let symbol { Image(systemName: symbol) }
                Text(title)
            }
                .font(ConceptStoryMetrics.buttonFont)
                .foregroundStyle(.black)
                .padding(.horizontal, 16)
                .frame(minHeight: 34)
                .background(Capsule().fill(.white.opacity(isEnabled ? 1 : 0.4)))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}
#endif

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
                        .clipShape(RoundedRectangle(cornerRadius: fills ? 0 : 10, style: .continuous))
                }
            }
            .clipped()
            .task(id: id) { image = await pictures.still(id) }
            .accessibilityHidden(true)
    }
}
