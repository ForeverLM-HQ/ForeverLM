import Foundation
import Testing
@testable import ForeverLM

@Suite("Prof's morning in slides")
struct ProfMorningTests {
    private let now = Date(timeIntervalSince1970: 1_797_000_000)

    private func deck(_ entries: [(String, Int)]) -> LibraryDeck {
        LibraryDeck(id: "deck-1", name: "New", createdAt: now, updatedAt: now, entries: entries.map { .init($0.0, level: $0.1) })
    }

    @Test("A source added these days has one new slide, the highest about it, and each source has one across decks")
    func newSlides() {
        let since = ProfMorning.newSince(now)
        let added = ["new": now, "old": since.addingTimeInterval(-1), "twice": now, "other": now]
        let sources = ["a": ["new"], "a1": ["new"], "b": ["old"], "c": ["gone"], "c1": ["twice"], "c2": ["twice"], "d": ["new", "other"]]
        var claimed: Set<String> = []
        func new(_ entries: [(String, Int)]) -> [String] {
            ProfMorning.newSlides(in: deck(entries).entries, sources: { sources[$0] ?? [] }, added: added, since: since, claimed: &claimed)
        }
        #expect(new([("a", 0), ("a1", 1), ("b", 0), ("c", 0), ("c1", 1), ("c2", 1)]) == ["a", "c1"])
        #expect(new([("a", 0), ("d", 0)]) == ["d"])
    }

    @Test("The new slides follow one another, each with what is deeper under it")
    func steps() {
        let slides = ProfMorning.shown(["a", "c"], in: deck([("a", 0), ("a1", 1), ("a2", 1), ("b", 0), ("c", 0), ("c1", 1)]))
        #expect(slides.map(\.slideID) == ["a", "a1", "a2", "c", "c1"])
        #expect(ProfMorning.step(.next, from: 0, in: slides) == 3)
        #expect(ProfMorning.step(.deeper, from: 0, in: slides) == 1)
        #expect(ProfMorning.step(.next, from: 1, in: slides) == 2)
        #expect(ProfMorning.step(.next, from: 2, in: slides) == 3)
        #expect(ProfMorning.step(.out, from: 2, in: slides) == 0)
        #expect(ProfMorning.step(.previous, from: 3, in: slides) == 0)
        #expect(ProfMorning.step(.next, from: 4, in: slides) == nil)
        #expect(ProfMorning.step(.deeper, from: 4, in: slides) == nil)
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
