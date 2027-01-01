import AppKit
import SwiftUI
import Testing
import WebKit
@testable import ForeverLM

/// Explaining a story's cards back (`SlideReview`): where a question can go, what the tutor's reply
/// has to hold, and what is kept.
@MainActor
@Suite("Explaining the cards of a story", .serialized)
struct SlideReviewTests {
    private static func card(_ id: String, _ source: String? = nil, _ rows: [ConceptStory.Row]? = nil) -> ConceptStory.Card {
        ConceptStory.Card(id: id, title: id.uppercased(), words: ["The words of \(id)."], drawing: "d", source: source, rows: rows)
    }

    /// An overview, a card for each of two sources with deeper cards under the first, and older sources under one card.
    private static let map = ConceptStoryMap(ConceptStory(
        title: "Newest", sources: ["a": .init(id: "src_a", name: "A"), "b": .init(id: "src_b", name: "B"), "c": .init(id: "src_c", name: "C")],
        cards: [
            card("overview"),
            card("a", "a?page=1", [
                ConceptStory.Row(id: "r1", cards: [card("a1", "a?page=2", [ConceptStory.Row(id: "r2", cards: [card("a1x")])]), card("a2")]),
                ConceptStory.Row(id: "r3", cards: [card("a3", "a?figure=1")]),
            ]),
            card("b", "b"),
            card("earlier", nil, [ConceptStory.Row(id: "r4", cards: [card("c", "c")])]),
        ]
    ))

    @Test("A question goes to the card, those under it, back up to where the review began, and on in the row")
    func reach() {
        #expect(SlideReview.reachable(from: "a", began: "a", depth: 1, in: Self.map) == ["a", "a1", "a2", "a3"])
        #expect(SlideReview.reachable(from: "a1", began: "a", depth: 2, in: Self.map) == ["a1", "a1x", "a", "a2"])
        // Not above the card the review began on.
        #expect(SlideReview.reachable(from: "a1", began: "a1", depth: 1, in: Self.map) == ["a1", "a1x", "a2"])
        #expect(SlideReview.reachable(from: "a1x", began: "a1", depth: 1, in: Self.map) == ["a1x", "a1"])
        #expect(SlideReview.reachable(from: "none", began: "a", depth: 1, in: Self.map) == [])
    }

    @Test("The chosen detail is a limit, which only a learner who asks to go deeper passes")
    func detail() throws {
        let map = Self.map
        #expect(SlideReview.reachable(from: "a", began: "a", depth: 0, in: map) == ["a"])
        #expect(SlideReview.deeper(from: "a", began: "a", depth: 0, in: map) == ["a1", "a2", "a3"])
        #expect(SlideReview.reachable(from: "a1", began: "a", depth: 1, in: map) == ["a1", "a", "a2"])
        #expect(SlideReview.deeper(from: "a", began: "a", depth: 1, in: map) == [])
        #expect(SlideReview.levels(under: SlideReview.Item(card: "a"), in: map) == 2)
        #expect(SlideReview.levels(under: SlideReview.Item(card: "b"), in: map) == 0)
        #expect(SlideReview.levels(under: SlideReview.Item(card: "a", isLine: true), in: map) == 1)
        let down = #"{"verdict":null,"said":"","question":"What moves?","card":"a1","deeper":true}"#
        #expect(try SlideReview.reply(from: down, reachable: ["a"], deeper: ["a1"]).card == "a1")
        #expect(throws: SlideReview.ReplyError.unreadable) {
            try SlideReview.reply(from: down.replacingOccurrences(of: "true", with: "false"), reachable: ["a"], deeper: ["a1"])
        }
        let text = SlideReview.message(map: map, card: "a", began: "a", depth: 0, turns: [], question: "Q", answer: "A")
        #expect(text.contains("- [a1] deeper than chosen: A1."))
    }

    @Test("A line is the cards under a card, else its row; sources beside each other argue nothing")
    func lines() throws {
        let map = Self.map
        #expect(SlideReview.line(at: "a", in: map) == SlideReview.Item(card: "a", isLine: true))
        #expect(SlideReview.line(at: "a2", in: map) == SlideReview.Item(card: "a", isLine: true))
        #expect(SlideReview.line(at: "b", in: map) == nil && SlideReview.line(at: "c", in: map) == nil)
        #expect(SlideReview.line(under: "a", depth: 0, in: map) == ["a1", "a2", "a3"])
        #expect(SlideReview.line(under: "a", depth: 1, in: map) == ["a1", "a1x", "a2", "a3"])
        let sample = ConceptStoryMap(ConceptStorySample.story)
        #expect(SlideReview.line(under: "", depth: 0, in: sample) == ["chapter-1", "chapter-2", "chapter-3"])

        let line = ["a1", "a2", "a3"]
        let text = SlideReview.lineMessage(map: map, root: "a", line: line, turns: [], question: "Q", answer: "A")
        #expect(text.contains("1. [a1] A1. The words of a1.\n2. [a2]") && text.hasSuffix("newest answer: A"))
        let reply = try SlideReview.lineReply(
            from: #"{"verdict":"partial","said":"S","question":"Why does 2 follow?","cards":["[a2]","gone"],"covered":["a1"],"show_words":false}"#, root: "a", line: line)
        #expect(reply.about == ["a2"] && reply.covered == ["a1"] && reply.card == "a" && reply.verdict == .partial)

        func told(_ verdict: SlideReview.Verdict, _ covered: [String]) -> SlideReview.Turn {
            SlideReview.Turn(card: "a", question: "Q", answer: "A", said: "S", verdict: verdict, at: Date(), isLine: true, covered: covered)
        }
        let partial = SlideReview.outcome([told(.partial, ["a1"])], lines: ["a": line], in: map)
        #expect(partial.held == ["a1"] && partial.shaky == ["a2", "a3"])
        let held = SlideReview.outcome([told(.partial, ["a1"]), told(.held, ["a2"])], lines: ["a": line], in: map)
        #expect(held.held == ["a1", "a2"] && held.shaky == [])
    }

    @Test("A card that asks a question is due until it is explained once; everything explained comes back on its day")
    func due() {
        var story = Self.map.story
        story.cards[1].question = "What did A find?"
        story.cards[2].question = "What did B find?"
        let map = ConceptStoryMap(story)
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let day: (Int) -> Date = { now.addingTimeInterval(Double($0) * 86_400) }
        func graded(_ state: SiteRecallState, _ item: SlideReview.Item, _ grade: SiteRecallGrade) -> SiteRecallState {
            state.graded(SiteRecallFigure(page: SiteFilePath.entryFile, id: item.scheduleID, question: ""), grade, at: now)
        }
        let a = SlideReview.Item(card: "a"), b = SlideReview.Item(card: "b"), line = SlideReview.Item(card: "a", isLine: true)
        #expect(SlideReview.due(in: map, state: SiteRecallState(), at: now) == [a, b])
        // Skipped days leave it due.
        #expect(SlideReview.due(in: map, state: SiteRecallState(), at: day(9)) == [a, b])
        let state = graded(graded(SiteRecallState(), a, .got), line, .missed)
        #expect(SlideReview.due(in: map, state: state, at: now) == [b])
        #expect(SlideReview.due(in: map, state: state, at: day(1)) == [b, line])
        #expect(SlideReview.due(in: map, state: state, at: day(3)) == [a, b, line])
        #expect(SlideReview.Item(scheduleID: "line_a", in: map) == line && SlideReview.Item(scheduleID: "gone", in: map) == nil)
        #expect(LocalSiteServing.isFigureID(line.scheduleID) && LocalSiteServing.isFigureID(SlideReview.Item(card: "", isLine: true).scheduleID))
    }

    @Test("What is due is asked one after another, each graded once by its first explanation")
    func queue() async throws {
        let kept = Kept()
        kept.replies = ["held", "missing", "held"]
        var host = SlideReviewHost(ask: { _, _, _ in #"{"verdict":"\#(kept.replies.removeFirst())","said":"S","question":"Q","card":""}"# }, save: { _ in })
        host.grade = { item, grade in kept.grades[item.card] = grade }
        let session = SlideReviewSession(map: Self.map, items: ["a", "b", "c"].map { SlideReview.Item(card: $0) }, host: host)
        for number in 1...3 {
            session.draft = "answer"
            session.send()
            try await Self.wait { session.turns.count == number }
            if number != 2 { session.next() }
        }
        #expect(session.card == "c" && session.left == 0 && session.question == SlideReview.opening)
        session.finish()
        try await Self.wait { kept.grades.count == 2 }
        // Nothing was said about c, so it stays due.
        #expect(kept.grades == ["a": .got, "b": .partly])
    }

    @Test("Slides from a canvas make a story: nested ones are deeper cards, with the words on their page")
    func canvasSlides() {
        let slides = [("s1", 1), ("s2", 3), ("s3", 3), ("s4", 1)].map { SlideReviewDeck.Slide(id: $0.0, level: $0.1, title: $0.0, words: "") }
        let map = SlideReviewDeck.map(title: "Talk", slides: slides)
        #expect(map.order == ["s1", "s2", "s3", "s4"] && map["s3"]?.parent == "s1" && map["s4"]?.level == 0)
        #expect(SlideReview.line(at: "s4", in: map) == SlideReview.Item(card: "", isLine: true))
        let page = #"<section id="x">no</section><section class="slide" id="one"><style>p{}</style><h2>Heat &amp; age</h2><section>Inner</section><script>go()</script></section><p>after</p>"#
        #expect(SlideReviewDeck.words(ofElement: "one", inHTML: page) == "Heat & age Inner")
        #expect(SlideReviewDeck.words(ofElement: "none", inHTML: page) == "")
    }

    @Test("Only the card that every other card of its source is under stands for the source")
    func sources() {
        #expect(SlideReview.sourceIDs(of: "a1x", in: Self.map) == ["src_a"])
        #expect(SlideReview.sourceIDs(of: "overview", in: Self.map) == [])
        #expect(["overview", "a", "a1", "b", "earlier", "c"].filter { SlideReview.standsForItsSource($0, in: Self.map) } == ["a", "b", "c"])
    }

    @Test("While a card is explained its title is not shown, since it says the answer")
    func placeWithoutTitle() {
        let map = ConceptStorySample.story
        let places = ConceptStoryMap(map)
        #expect(SlideReview.place(of: "chapter-1", in: places) == "1 The Motor")
        #expect(SlideReview.place(of: "dyes", in: places) == "1 The Motor › How the voltage is measured")
        #expect(SlideReview.place(of: "a", in: Self.map) == "Newest")
    }

    @Test("A reply needs a question about a card the review can go to")
    func replies() throws {
        let reachable = ["a", "a1"]
        let deeper = try SlideReview.reply(
            from: #"```json {"verdict":"partial","said":"The charge is there.","question":"What moves?","card":"[a1]","show_words":false} ```"#, reachable: reachable)
        #expect(deeper == SlideReview.Reply(verdict: .partial, said: "The charge is there.", question: "What moves?", card: "a1", showsWords: false))
        let asked = try SlideReview.reply(from: #"{"verdict":null,"said":"It is a pump.","question":"So what moves?"}"#, reachable: reachable)
        #expect(asked.verdict == nil && asked.card == "a")
        for unusable in ["", "What moves?", #"{"verdict":"held","said":"Yes."}"#, #"{"verdict":"held","question":"Why?","card":"b"}"#,
                         #"{"verdict":"great","question":"Why?","card":"a"}"#] {
            #expect(throws: SlideReview.ReplyError.unreadable) { try SlideReview.reply(from: unusable, reachable: reachable) }
        }
    }

    @Test("The tutor is told the card's words, the cards it can go to and how each has held")
    func message() {
        let turn = SlideReview.Turn(card: "a1", question: "Q1", answer: "A1", said: "S1", verdict: .missing, at: Date())
        let text = SlideReview.message(map: Self.map, card: "a", began: "a", depth: 1, turns: [turn], question: "Q2", answer: "A2")
        #expect(text.contains("The words of a."))
        #expect(text.contains("- [a1] under this card: A1. The words of a1. (so far: missing)"))
        #expect(!text.contains("[b]"))
        #expect(text.contains("You just asked: Q2"))
        #expect(text.hasSuffix("The learner's newest answer: A2"))
    }

    private final class Kept {
        var records: [SlideReview.Record] = []
        var replies: [String] = []
        var grades: [String: SiteRecallGrade] = [:]
    }
    private struct Offline: LocalizedError { var errorDescription: String? { "Offline" } }

    private static func wait(_ until: () -> Bool) async throws {
        for _ in 0..<200 where !until() { try await Task.sleep(for: .milliseconds(10)) }
        #expect(until())
    }

    @Test("A gap takes the review to the card under it, and every answer is kept")
    func goesDeeper() async throws {
        let kept = Kept()
        kept.replies = [
            #"{"verdict":"partial","said":"S1","question":"What moves?","missing":"the pump","card":"a1","show_words":false}"#,
            #"{"verdict":"missing","said":"S2","question":"Say it back.","card":"a1","show_words":true}"#,
            #"{"verdict":"held","said":"S3","question":"And the whole?","card":"a","show_words":false}"#,
            #"{"verdict":"held","said":"S4","question":"Why?","card":"a","show_words":false}"#,
        ]
        let session = SlideReviewSession(map: Self.map, items: [SlideReview.Item(card: "a")], depth: 1, host: SlideReviewHost(
            ask: { _, _, _ in kept.replies.removeFirst() }, save: { kept.records.append($0) },
            address: { "https://foreverlm.com/open/site/x#\($0)" }))
        #expect(!session.canSend)
        var seen: [String] = []
        for number in 1...4 {
            session.draft = "answer \(number)"
            session.send()
            try await Self.wait { session.turns.count == number }
            seen.append("\(session.card) \(session.showsWords)")
        }
        // Words shown on the deeper card are covered again on the way back up.
        #expect(seen == ["a1 false", "a1 true", "a false", "a false"])
        #expect(session.outcome.held == ["a", "a1"] && session.outcome.shaky == [])
        try await Self.wait { kept.records.count == 4 }
        let record = try #require(kept.records.last)
        #expect(SlideReview.sessionIDPrefix.hasPrefix(TeachBack.sessionIDPrefix) && TeachBack.isSessionID(record.id))
        #expect(record.topic == "Explain: A (Newest)" && record.sourceIDs == ["src_a"] && record.summary == "Explained: A; A1. Graded: A: partly.")
        #expect(record.exchanges[0].note == "Card: A\nhttps://foreverlm.com/open/site/x#a\nDetail: One Level Deeper\nMissing: the pump")
        #expect(record.exchanges.map(\.turn.question) == [SlideReview.opening, "What moves?", "Say it back.", "And the whole?"])
        #expect(record.exchanges.map(\.explainsSource) == [true, false, false, true])
    }

    @Test("A day asks as many slides as its minutes hold: some new, newest source first, some come back; the rest wait unseen")
    func today() {
        #expect(SlideReview.mostADay(minutes: 15) == 5)
        let day: (Int) -> Date = { Date(timeIntervalSince1970: Double($0) * 86_400) }
        func story(_ id: String, _ waiting: [SlideReview.Waiting], explained: Int = 0, introduced: Int = 0) -> SiteRecallDue {
            var due = SiteRecallDue(artifactID: id, title: id, page: "index.html", figureIDs: waiting.map(\.scheduleID), figureCount: 9, kind: .story)
            due.waiting = waiting
            due.explainedToday = explained
            due.introducedToday = introduced
            return due
        }
        func new(_ number: Int) -> SlideReview.Waiting { SlideReview.Waiting(scheduleID: "n", due: nil, sourceIDs: ["src\(number)"]) }
        // A library's worth of new slides, a source each, the last added last.
        let library = (0..<3_000).map { story("L\($0)", [new($0)]) }
        let added = Dictionary(uniqueKeysWithValues: (0..<3_000).map { ("src\($0)", day($0)) })
        let known = story("K", [3, 1, 2, 4].map { SlideReview.Waiting(scheduleID: "k\($0)", due: day($0), sourceIDs: []) })
        let today = SlideReview.today(library + [known], minutes: 15, added: added)
        #expect(today.dealt.map(\.artifactID) == ["L2999", "K", "L2998", "L2997"])
        #expect(today.dealt[1].figureIDs == ["k1", "k2"] && today.count == 5)
        #expect(today.listed.map(\.artifactID) == ["L2997", "L2998", "L2999", "K"] && today.listed.last?.figureIDs.count == 4)
        // What was explained today is not dealt again; without new ones the others fill the day.
        #expect(SlideReview.today(library + [story("D", [], explained: 5, introduced: 3)], minutes: 15, added: added).count == 0)
        let later = SlideReview.today(library + [known, story("D", [], explained: 3, introduced: 3)], minutes: 15, added: added)
        #expect(later.dealt.map(\.figureIDs) == [["k1", "k2"]])
        #expect(SlideReview.today([known], minutes: 15, added: [:]).count == 4)
        #expect(SlideReview.today([], minutes: 15, added: [:]) == SlideReview.Today())
    }

    @Test("A slide explained before is due by its schedule alone; a schedule another card handed over is not asked")
    func slideBySchedule() throws {
        let now = Date(timeIntervalSince1970: 1_797_000_000)
        let figure = SiteRecallFigure(page: SiteFilePath.entryFile, id: "slide", question: "Why?")
        let state = SiteRecallState().graded(figure, .got, at: now.addingTimeInterval(-10 * 86_400))
        var entries = state.entries
        entries[SiteRecallState.movedKey(cardID: "old", slideKey: figure.key)] = entries[figure.key]
        let moved = SiteRecallState(entries: entries)
        let due = try #require(SlideReview.waiting(slideID: "s", title: "Slide", sourceIDs: ["p"], state: moved, at: now))
        #expect(due.figureIDs == ["slide"])
        #expect(due.waiting.first?.sourceIDs == ["p"])
        #expect(due.kind == .slides)
        #expect(SlideReview.waiting(slideID: "s", title: "Slide", sourceIDs: [], state: state, at: now.addingTimeInterval(-9 * 86_400)) == nil)
    }

    @Test("A slide asks its own question; a mark that is no question asks what it shows")
    func ownQuestion() {
        #expect(SlideReviewDeck.question(" Why does it fall? ") == "Why does it fall?")
        #expect(SlideReviewDeck.question("The heart") == nil)
        let map = SlideReviewDeck.map(title: "Deck", slides: [.init(id: "s1", level: 0, title: "A", words: "B", question: "Why?"), .init(id: "s2", level: 0, title: "C", words: "D")])
        #expect(SlideReview.opening(.init(card: "s1"), in: map) == "Why?")
        #expect(SlideReview.opening(.init(card: "s2"), in: map) == SlideReview.opening)
    }

    @Test("Memory counts slides with the cards, and says which they are")
    func dayCounts() {
        let cards = MemoryCardDayCounts(due: 6, new: 4, practice: 2)
        #expect(cards.with(slides: 0) == cards)
        let both = cards.with(slides: 3)
        #expect(both.today == 13 && both.cardsToday == 10)
        #expect(both.todayCaption == "to review today")
        #expect(both.todayLine == "3 slides · 6 due · 4 new")
        let slides = MemoryCardDayCounts.zero.with(slides: 1)
        #expect(slides.todayCaption == "slide today" && slides.todayLine == nil)
        #expect(MemoryPane.primaryTitle(state: .open, counts: slides) == "Start Review")
    }

    private static func slides(_ levels: [Int]) -> [SlideReviewDeck.Slide] {
        levels.enumerated().map { SlideReviewDeck.Slide(id: "s\($0.offset + 1)", level: $0.element, title: "T\($0.offset + 1)", words: "") }
    }

    @Test("A long deck is told in parts, by its names or evenly, starting at the slide shown")
    func parts() {
        let short = Self.slides(Array(repeating: 0, count: 16))
        #expect(SlideReviewDeck.parts(short) == short)
        #expect(SlideReviewDeck.stories(in: SlideReviewDeck.map(title: "D", slides: short)) == [SlideReview.Item(card: "", isLine: true)])
        #expect(SlideReviewDeck.stories(in: SlideReviewDeck.map(title: "D", slides: Self.slides([0]))) == [])

        let long = SlideReviewDeck.map(title: "D", slides: SlideReviewDeck.parts(Self.slides(Array(repeating: 0, count: 30))))
        #expect(long.story.cards.map(\.title) == ["Slides 1 to 10", "Slides 11 to 20", "Slides 21 to 30"])
        #expect(SlideReviewDeck.stories(in: long, from: "s15").map(\.card) == ["part-2", "part-3", "part-1"])
        #expect(SlideReview.line(under: "part-2", depth: 0, in: long).first == "s11")
        #expect(SlideReview.place(of: "part-2", in: long) == "Slides 11 to 20")

        // A name begins a part, what is nested stays under its slide, and one slide alone joins the part before it.
        let named = SlideReviewDeck.map(title: "D", slides: SlideReviewDeck.parts(Self.slides([0, 1, 0, 0, 0, 0]), names: ["s4": "Aging", "s6": "End"]))
        #expect(named.story.cards.map(\.title) == ["Slides 1 to 3", "Aging (slides 4 to 6)"])
        #expect(SlideReview.line(under: "part-1", depth: 0, in: named) == ["s1", "s3"])
        #expect(SlideReview.line(under: "part-1", depth: 1, in: named) == ["s1", "s2", "s3"])
        // The one slide over all the others is not a step of their story.
        #expect(SlideReviewDeck.parts(Self.slides([0, 1, 1])).map(\.id) == ["s2", "s3"])
    }

    @Test("A deck's slides are found among the frames of its talk by the words on both")
    func matching() {
        let shown = SlideReviewDeck.matches(
            [(id: "s1", text: "Energy cost of aging cells rises"), (id: "s2", text: "Mitochondria transform food into charge"), (id: "s3", text: "Thanks")],
            frames: [(index: 4, text: "MITOCHONDRIA transform food into charge 12"), (index: 5, text: "Energy cost of aging cells"), (index: 6, text: "Thanks"), (index: 7, text: "Something else is written on this")]
        )
        #expect(shown == [4: "s2", 5: "s1"])
    }

    @Test("The talk and the papers reach the tutor only for the slides asked about")
    func background() {
        var background = SlideReview.Background(said: ["a1": "Cells pay for repair."], transcript: "THE WHOLE TALK")
        background.papers = [.init(title: "Repair costs", text: "We measured repair.", cards: ["a1", "b"]), .init(title: "Other", text: "", cards: ["b"])]
        let text = SlideReview.lineMessage(map: Self.map, root: "a", line: ["a1", "a2"], turns: [], question: "Q", answer: "A", background: background)
        #expect(text.contains("- [a1] Cells pay for repair.") && text.contains("- On [a1]: Repair costs. We measured repair.") && !text.contains("Other"))
        // One of two slides was matched, so the whole talk is not sent; for slides without a match it is.
        #expect(!text.contains("THE WHOLE TALK"))
        #expect(SlideReview.backgroundMessage(background, cards: ["a2", "a3"])?.contains("THE WHOLE TALK") == true)
        #expect(SlideReview.backgroundMessage(SlideReview.Background(), cards: ["a1"]) == nil && SlideReview.backgroundMessage(nil, cards: ["a1"]) == nil)
        #expect(background.basis(for: ["a1"]) == .talk)
        background = SlideReview.Background(papers: background.papers)
        #expect(background.basis(for: ["b"]) == .papers && background.basis(for: ["a2"]) == .slides)
    }

    @Test("The story is written once the learner has told theirs, and kept with the review")
    func story() async throws {
        final class Kept { var asked: [String] = []; var record: SlideReview.Record? }
        let kept = Kept()
        var host = SlideReviewHost(ask: { system, message, _ in
            kept.asked.append(message)
            return system == SlideReview.storyPrompt ? #"{"story":"Repair costs energy (1)."}"# : #"{"verdict":"partial","said":"S","question":"Q","covered":["a1"]}"#
        }, save: { kept.record = $0 })
        host.background = { SlideReview.Background(said: ["a1": "Cells pay for repair."]) }
        let session = SlideReviewSession(map: Self.map, items: [SlideReview.Item(card: "a", isLine: true)], host: host)
        await session.readStories()
        #expect(kept.asked.isEmpty)
        session.draft = "Cells repair themselves."
        session.send()
        try await Self.wait { session.turns.count == 1 }
        #expect(kept.asked.first?.contains("Cells pay for repair.") == true)
        session.finish()
        await session.readStories()
        #expect(session.stories == ["a": "Repair costs energy (1)."] && session.basis("a") == .talk)
        try await Self.wait { kept.record?.summary.hasSuffix("The story: Repair costs energy (1).") == true }
    }

    @Test("An answer that got no reply stays in the box, and nothing is counted")
    func failure() async throws {
        let session = SlideReviewSession(map: Self.map, items: [SlideReview.Item(card: "a")], host: SlideReviewHost(ask: { _, _, _ in throw Offline() }, save: { _ in }))
        session.draft = "my answer"
        session.send()
        try await Self.wait { session.failure != nil }
        #expect(session.draft == "my answer" && session.turns.isEmpty && session.phase == .answering && session.failure == "Offline")
    }

    @Test("A story told aloud keeps the fuller of the two transcripts")
    func spokenStory() {
        let heard = "old cells spend more energy and so growth gets less"
        #expect(StorySpeech.fuller(written: "Old cells spend more energy, and so growth gets less.", heard: heard) == "Old cells spend more energy, and so growth gets less.")
        #expect(StorySpeech.fuller(written: "Old cells", heard: heard) == heard)
        #expect(StorySpeech.fuller(written: "", heard: heard) == heard)
        #expect(StorySpeech.fuller(written: "Old cells.", heard: "") == "Old cells.")
    }

    @Test("A slide goes as deep as the speaker did")
    func speakersDepth() {
        func stay(_ words: Int, visits: Int = 1) -> SlideReview.Stay { .init(seconds: 20, words: words, visits: visits, usualWords: 80) }
        #expect(stay(20).depth == .passing && stay(39).depth == .passing)
        #expect(stay(80).depth == .usual && stay(70, visits: 2).depth == .usual)
        #expect(stay(128).depth == .key && stay(80, visits: 2).depth == .key)
        #expect(stay(50).adding(stay(50)).depth == .key, "one slide captured twice")

        let background = SlideReview.Background(said: ["a1": "Look at this one."], stays: ["a1": stay(4)])
        #expect(SlideReview.backgroundMessage(background, cards: ["a1"])?.contains("- [a1] (shown in passing: 20 seconds, 4 words") == true)
    }

    @Test("What a chat asks of the slide quiz")
    func quizAsk() {
        #expect(SlideQuiz.Ask(arguments: [:]) == SlideQuiz.Ask(number: 1))
        #expect(SlideQuiz.Ask(arguments: ["deck_id": "deck-1", "slide": 3, "graded_slide": 2, "score": 12]) == SlideQuiz.Ask(deckID: "deck-1", number: 3, graded: 2, score: 10))
        #expect(SlideQuiz.Ask(arguments: ["source_id": " talk ", "graded_slide": "9", "score": 7.5]) == SlideQuiz.Ask(sourceID: "talk", number: nil, graded: 9, score: 7.5))
        #expect(SlideQuiz.grade(8) == .got && SlideQuiz.grade(4) == .partly && SlideQuiz.grade(3.5) == .missed)
    }

    @Test("The quiz hands the chat the talk and the papers, and goes on by itself until the last slide")
    func quizMaterial() {
        var material = SlideQuiz.Material(place: ("source_id", "talk"), title: "Energy and Aging", number: 2, count: 3, isInOtherWindow: true, hasPicture: true)
        material.said = "Old cells use more energy."
        material.stay = .init(seconds: 95, words: 200, visits: 1, usualWords: 80)
        material.papers = [.init(title: "Costly Repair", text: "We measured it.", cards: [], sourceID: "src-1")]
        let text = SlideQuiz.message(material)
        #expect(text.contains("other window") && text.contains("a slide the speaker dwelt on") && text.contains("Old cells use more energy."))
        #expect(text.contains("Costly Repair (in the library, source_id src-1). We measured it."))
        #expect(text.contains("call open_quiz_slide with slide 3, graded_slide 2"))
        material.number = 3
        material.said = nil
        material.unmatchedTalk = "talk"
        #expect(SlideQuiz.message(material).contains("call open_quiz_slide with graded_slide 3"))
        #expect(SlideQuiz.message(material).contains("No moment of the talk (source_id talk) could be matched to this slide"))
    }

    @Test("A deck or talk in the daily review asks what came back, the key slides left, and the story once half of them is explained")
    func slideSet() {
        let day: (Double) -> Date = { Date(timeIntervalSince1970: 1_700_000_000 + $0 * 86_400) }
        let map = SlideReviewDeck.map(title: "Talk", slides: (1...4).map { .init(id: "s\($0)", level: 0, title: "", words: "") })
        func waiting(_ explained: [Int: Date], told: SiteRecallState = SiteRecallState()) -> [String] {
            let depths: [SlideReview.Stay.Depth] = [.key, .passing, .usual, .key]
            let slides = depths.enumerated().map { index, depth in
                SlideSet.Slide(card: "s\(index + 1)", token: "t\(index)", depth: depth, isExplained: explained[index] != nil, due: explained[index])
            }
            return SlideSet.waiting(id: "talk", title: "Talk", map: map, slides: slides, state: told, sourceID: "talk", at: day(0))?.figureIDs ?? []
        }
        #expect(waiting([2: day(9)]) == ["t0", "t3"])
        #expect(waiting([0: day(-1), 2: day(9)]) == ["t0", "t3", "line_"])
        let told = SiteRecallState().graded(SiteRecallFigure(page: "index.html", id: "line_", question: ""), .got, at: day(-1))
        #expect(waiting([0: day(9), 3: day(9)], told: told).isEmpty)
        #expect(SlideSet.items(["t3", "gone", "line_"], cards: ["t3": "s4"], in: map) == [.init(card: "s4"), .init(card: "", isLine: true)])

        // What the learner is going through takes every other place among the new ones.
        func story(_ id: String, isBegun: Bool) -> SiteRecallDue {
            var due = SiteRecallDue(artifactID: id, title: id, page: "index.html", figureIDs: ["a", "b", "c"], figureCount: 3, kind: isBegun ? .set : .story)
            due.waiting = due.figureIDs.map { SlideReview.Waiting(scheduleID: $0, due: nil, sourceIDs: [], isBegun: isBegun) }
            return due
        }
        let today = SlideReview.today([story("new", isBegun: false), story("begun", isBegun: true)], minutes: 9, added: [:])
        #expect(today.dealt.map(\.artifactID) == ["begun", "new"] && today.dealt[0].figureIDs == ["a", "b"])
    }

    @Test("A graded slide rests for a year unless the talk rests on it, its point was missed, or it was due anyway")
    func slideRests() {
        #expect(SlideQuiz.rests(nil, depth: .passing, grade: .missed) && !SlideQuiz.rests(nil, depth: .key, grade: .got))
        #expect(SlideQuiz.rests(nil, depth: .usual, grade: .got) && !SlideQuiz.rests(nil, depth: nil, grade: .partly))
        #expect(!SlideQuiz.rests(true, depth: .passing, grade: .got) && SlideQuiz.rests(false, depth: .key, grade: .got))
        let now = Date(timeIntervalSince1970: 1_700_000_000), figure = SiteRecallFigure(page: "index.html", id: "t1", question: "")
        let rested = SiteRecallState().graded(figure, .got, at: now, rests: true)
        #expect(rested.entries[figure.key]?.intervalDays == 365)
        #expect(rested.graded(figure, .missed, at: now).entries[figure.key]?.intervalDays == 1)
        #expect(SiteRecallState().graded(figure, .got, at: now).graded(figure, .got, at: now, rests: true).entries[figure.key]?.intervalDays == 8)
    }

    @Test("Every chat a pane shows can quiz on slides, and the button sends its request at once")
    func quizIsOffered() {
        func offered(_ opens: Bool) -> Bool {
            ReviewSessionManager.nativeToolSpecsForTesting(
                hasAttachedSource: false, appTools: [], hasSynthesisContext: false, notebookScopeID: nil, opensTeachBack: opens
            ).contains { $0.name == SlideQuiz.toolName }
        }
        #expect(offered(true) && !offered(false))
        let request = ReaderSelectionExplanationRequest(slideQuiz: .init(title: "Energy and Aging", ask: .init(deckID: "deck-1", number: 4)))
        #expect(request.sendsAtOnce && !request.isReaderSelection)
        #expect(request.selectedText.contains("from slide 4") && request.contextualContent().contains("deck_id deck-1 and slide 4"))
    }

    @Test("Pictures of the story mode, where a folder is named for them", arguments: ["writing", "asked", "compared"])
    func drawsStoryMode(_ moment: String) async throws {
        guard let folder = ProcessInfo.processInfo.environment["FOREVERLM_PICTURES"], !folder.isEmpty else { return }
        let titles = ["Aging cells spend more energy", "What do they spend it on?", "Repair and signaling rise", "Growth and upkeep get less", "The energy budget is fixed", "So the tissue declines"]
        let slides = titles.enumerated().map { SlideReviewDeck.Slide(id: "s\($0.offset + 1)", level: 0, title: $0.element, words: $0.element) }
        var host = SlideReviewHost(ask: { system, _, _ in
            system == SlideReview.storyPrompt
                ? #"{"story":"Old cells use more energy than young ones (1). The question is where it goes (2). It goes to repair and to signals sent to other cells (3), and because the budget is fixed (5), growth and upkeep get less (4). That is why the tissue declines (6)."}"#
                : #"{"verdict":"partial","said":"You have the rise in cost and the decline at the end.","question":"What has to be true of the budget in 5 for repair in 3 to take something away in 4?","cards":["s5"],"covered":["s1","s6"],"missing":"That the budget is fixed, so repair takes from growth."}"#
        }, save: { _ in })
        host.background = { SlideReview.Background(said: ["s1": "Old cells use more energy."]) }
        let session = SlideReviewSession(map: SlideReviewDeck.map(title: "Energy and Aging", slides: slides), items: [SlideReview.Item(card: "", isLine: true)], host: host)
        if moment != "writing" {
            session.draft = "Old cells burn more energy, and in the end the tissue gets worse."
            session.send()
            try await Self.wait { session.turns.count == 1 }
        }
        let pictures = SlideReviewPictures(still: { id in
            let face = Text(slides.first { $0.id == id }?.title ?? "").font(.system(size: 64, weight: .semibold)).foregroundStyle(.black)
                .multilineTextAlignment(.center).frame(width: 1_120, height: 630).background(.white)
            return ImageRenderer(content: face).cgImage
        })
        let size = CGSize(width: 1_440, height: 860)
        let window = NSWindow(contentRect: CGRect(origin: .zero, size: size), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: SlideStoryView(
            pictures: pictures, session: session, start: "s1", placeID: UUID().uuidString, showsStory: moment == "compared", close: { _ in }
        ))
        window.orderBack(nil)
        try await Task.sleep(for: .seconds(2))
        let view = try #require(window.contentView)
        let bitmap = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: bitmap)
        try #require(bitmap.representation(using: .png, properties: [:]))
            .write(to: URL(fileURLWithPath: folder, isDirectory: true).appendingPathComponent("mac-story-\(moment).png"))
        window.close()
    }

    @Test("Pictures of a review, where a folder is named for them", arguments: ["asked", "line", "result"])
    func drawsPictures(_ moment: String) async throws {
        guard let folder = ProcessInfo.processInfo.environment["FOREVERLM_PICTURES"], !folder.isEmpty else { return }
        let id = "test-review-" + UUID().uuidString.lowercased()
        let root = URL(fileURLWithPath: StorageService.libraryRootPath, isDirectory: true)
        let directory = LocalSiteSchemeHandler.siteDirectory(artifactID: id, contentRoot: root)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory.deletingLastPathComponent()) }
        for file in ConceptStorySample.files { try Data(file.text.utf8).write(to: directory.appendingPathComponent(file.path)) }
        let address = try #require(URL(string: "foreverlm-site://\(id)/"))
        let site = try #require(await ConceptStorySite.read(cardID: id, address: address, directory: directory, revision: "1"))
        let isLine = moment == "line"
        let reply = isLine
            ? #"{"verdict":"partial","said":"The pump and the charge are there; what they lead to is not yet.","question":"What does the charge in 2 make possible in 3?","cards":["voltage","turn"],"covered":["gradient","voltage"],"show_words":false}"#
            : #"{"verdict":"partial","said":"You have the charge; what keeps it there is still missing.","question":"How would you find out how large that charge is?","card":"dyes","show_words":false}"#
        let session = SlideReviewSession(map: site.map, items: [SlideReview.Item(card: isLine ? "chapter-1" : "voltage", isLine: isLine)], depth: 1, host: SlideReviewHost(ask: { _, _, _ in reply }, save: { _ in }))
        session.draft = "The inside is negative."
        session.send()
        try await Self.wait { session.turns.count == 1 }
        if moment == "result" { session.finish() }

        let pictures = ConceptStoryPictures(site: site, ground: "#0e3690")
        defer { pictures.close() }
        let size = CGSize(width: 1100, height: 720)
        let window = NSWindow(contentRect: CGRect(origin: .zero, size: size), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: SlideReviewView(pictures: .story(site, pictures), session: session))
        window.orderBack(nil)
        try await Task.sleep(for: .seconds(4))
        let view = try #require(window.contentView)
        let bitmap = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: bitmap)
        func page(in view: NSView) -> WKWebView? { view as? WKWebView ?? view.subviews.lazy.compactMap(page).first }
        let image = NSImage(size: size)
        image.addRepresentation(bitmap)
        // A web view draws in a process of its own, which the cache above does not hold.
        if let stage = page(in: view), let drawn = try? await stage.takeSnapshot(configuration: nil) {
            let frame = stage.convert(stage.bounds, to: view)
            image.lockFocus()
            drawn.draw(in: view.isFlipped ? CGRect(x: frame.minX, y: size.height - frame.maxY, width: frame.width, height: frame.height) : frame)
            image.unlockFocus()
        }
        let data = try #require(image.tiffRepresentation.flatMap(NSBitmapImageRep.init(data:))?.representation(using: .png, properties: [:]))
        try data.write(to: URL(fileURLWithPath: folder, isDirectory: true).appendingPathComponent("mac-review-\(moment).png"))
        window.close()
    }
}
