import Foundation
import Testing
@testable import ForeverLM

@Suite("Prof's morning in slides")
struct ProfMorningTests {
    private let now = Date(timeIntervalSince1970: 1_797_000_000)

    /// Cards on top, each about the source named, one with a card under it.
    private func story(_ tops: [(id: String, source: String)]) -> ConceptStoryMap {
        let cards = tops.map { top in
            ConceptStory.Card(
                id: top.id, title: "About " + top.id, words: ["Words"], source: top.source,
                rows: [.init(id: "r-" + top.id, name: nil, cards: [.init(id: top.id + "-1", title: "Deeper", words: [], source: top.source)])]
            )
        }
        let sources = Dictionary(tops.map { ($0.source, ConceptStory.Source(id: $0.source, name: $0.source)) }, uniquingKeysWith: { first, _ in first })
        return ConceptStoryMap(ConceptStory(title: "New", note: "Made at night", chapters: true, sources: sources, cards: cards))
    }

    @Test("A new slide sums up one source added these days, and each source has one across stories")
    func newSlides() {
        let since = ProfMorning.newSince(now)
        let added = ["new": now, "old": since.addingTimeInterval(-1), "twice": now, "other": now]
        var claimed: Set<String> = []
        let first = story([("a", "new"), ("b", "old"), ("c", "twice"), ("d", "twice"), ("e", "gone")])
        // Two slides on top about one source: neither is its summary.
        #expect(ProfMorning.newSlides(in: first, added: added, since: since, claimed: &claimed) == ["a"])
        #expect(ProfMorning.newSlides(in: story([("f", "new"), ("g", "other")]), added: added, since: since, claimed: &claimed) == ["g"])
    }

    @Test("A story cut to its new slides keeps what is under them, and Next goes from one to the next")
    func only() {
        let cut = ProfMorning.only(["c", "a"], of: story([("a", "x"), ("b", "y"), ("c", "z")]))
        #expect(cut.order == ["a", "a-1", "c", "c-1"])
        #expect(cut["a"]?.row == ["a", "c"])
        #expect(cut.story.chapters == nil)
        #expect(cut.story.note == nil)
    }

    private func placed(_ slides: [(ref: String, title: String, words: String)]) -> [(canvasID: String, slide: ProfMorning.Slide)] {
        slides.map { ("canvas", ProfMorning.Slide(ref: $0.ref, title: $0.title, words: $0.words)) }
    }

    @Test("The suggestion goes by uncommon words both slides hold, one of them in the title on the canvas")
    func match() throws {
        let canvas = placed([
            ("p1", "The heart pumps blood through two circuits", "One to the lungs, one to the body."),
            ("p2", "Mitochondria set how fast cells age", "Their membrane potential falls."),
            ("p3", "Bones store calcium", "The body takes it back when it needs to."),
        ])
        let new = [
            ProfMorning.Slide(ref: "n1", title: "Trains leave on time", words: "Most of them."),
            ProfMorning.Slide(ref: "n2", title: "A lower mitochondrial potential slows ageing", words: "Measured across the membrane in worms."),
        ]
        let match = try #require(ProfMorning.match(new: new, placed: canvas))
        #expect(match.new.ref == "n2")
        #expect(match.beside.ref == "p2")
        #expect(Set(match.shared) == ["mitochondrial", "membrane", "potential"])
        // Nothing in common, or only one word: no suggestion.
        #expect(ProfMorning.match(new: [new[0]], placed: canvas) == nil)
        #expect(ProfMorning.match(new: [.init(ref: "n3", title: "Calcium in milk")], placed: canvas) == nil)
        // A slide on the canvas already is not suggested.
        #expect(ProfMorning.match(new: [new[1]], placed: canvas + placed([("n2", new[1].title, new[1].words)])) == nil)
        #expect(ProfMorning.match(new: [], placed: canvas) == nil)
        #expect(ProfMorning.match(new: new, placed: []) == nil)
    }

    @Test("Words every slide says tell no two apart")
    func commonWords() {
        let canvas = placed((1...8).map { ("p\($0)", "Protein folding inside cells", "Part \($0)") })
        #expect(ProfMorning.match(new: [.init(ref: "n", title: "Protein folding goes wrong")], placed: canvas) == nil)
    }

    @Test("One answer a day, and a slide turned down stays turned down")
    func answered() {
        var answered = ProfMorning.Answered(nil)
        #expect(answered.declined.isEmpty)
        answered.answer(on: "2026-12-30", declining: "figure:a/index.html#b")
        answered.answer(on: "2026-12-31", declining: nil)
        let read = ProfMorning.Answered(answered.text)
        #expect(read == answered)
        #expect(read.day == "2026-12-31")
        #expect(read.declined == ["figure:a/index.html#b"])
    }

    @Test("No cards are drafted at night unless asked for, and the briefing counts none")
    @MainActor
    func noCards() {
        #expect(!Prefs.Memory.profDraftsCards.defaultValue)
        var briefing = Prof.Briefing(day: now)
        briefing.cardsToday = 12
        briefing.toCheck = 3
        #expect(briefing.isEmpty)
        briefing.explain = [.init(id: "paper", title: "Cell study", note: "worth revisiting")]
        let text = Prof.message(briefing)
        #expect(!text.localizedCaseInsensitiveContains("card"))
    }
}
