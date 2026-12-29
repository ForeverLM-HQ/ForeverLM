import SwiftUI

/// A story's cards explained back (`SlideReview`): the card's picture, its words covered, and under
/// it one question at a time with a box to answer in. It takes the story's place on the Mac and the
/// whole screen on the iPhone, so there is one box to type in and nothing else to press.
struct SlideReviewView: View {
    let site: ConceptStorySite
    /// Leaves the review, at the card named.
    let close: (String) -> Void

    @State private var session: SlideReviewSession
    @FocusState private var isAnswering: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    #if os(iOS)
    @StateObject private var dictation = MobileComposerDictation()
    #endif

    private typealias Metrics = ConceptStoryMetrics

    init(site: ConceptStorySite, card: String, host: SlideReviewHost, close: @escaping (String) -> Void) {
        self.site = site
        self.close = close
        _session = State(initialValue: SlideReviewSession(map: site.map, began: card, host: host))
    }

    #if DEBUG
    /// A review already under way, for a picture of it.
    init(site: ConceptStorySite, session: SlideReviewSession) {
        self.site = site
        close = { _ in }
        _session = State(initialValue: session)
    }
    #endif

    private var map: ConceptStoryMap { site.map }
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
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("slide.review")
    }

    // MARK: The parts of the screen

    private var header: some View {
        HStack(spacing: 8) {
            Text(session.phase == .finished ? map.story.title : whereabouts)
                .font(Metrics.headerFont)
                .lineLimit(1)
                .textSelection(.disabled)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button {
                // Nothing said yet, or the result is already up: there is nothing to show first.
                if session.phase == .finished || session.turns.isEmpty { close(session.card) } else { session.finish() }
            } label: {
                Text(session.phase == .finished ? "Close" : "Finish")
                    .font(Metrics.buttonFont)
                    .padding(.horizontal, 14)
                    .frame(minHeight: Metrics.control)
                    .background(Capsule().fill(.white.opacity(0.16)))
                    .contentShape(Capsule())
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

    /// The card's title is part of its answer less often than its words are, and says which card
    /// this is; the one it is under says how the review came here.
    private var whereabouts: String {
        guard let place = map[session.card] else { return map.story.title }
        guard session.card != session.began, let parent = place.parent.flatMap({ map[$0]?.card }) else { return place.card.title }
        return "\(parent.label ?? parent.title) › \(place.card.title)"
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
        if let card = map[session.card]?.card {
            ConceptStoryStageView(site: site, card: card, part: 0) { _ in }
                .frame(maxWidth: .infinity)
                .accessibilityElement(children: .contain)
                .accessibilityLabel(card.title)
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
                if session.showsWords {
                    Text((map[session.card]?.card.words ?? []).joined(separator: " "))
                        .font(Metrics.linkFont)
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
        .id(session.turns.count)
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
                    Text(map[id]?.card.title ?? "")
                        .font(Metrics.wordsFont)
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
