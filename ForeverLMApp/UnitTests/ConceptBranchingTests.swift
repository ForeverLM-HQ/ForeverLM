import Foundation
import Testing
@testable import ForeverLM

/// Circle's shared half (`Shared/Models/ConceptBranchWriting.swift`), which the
/// Mac and the iPhone both draw a new card with, and the links that tie the new
/// card to the one it came from (`ConceptLinkGraph`).
@Suite("Concept card Circle and links")
struct ConceptBranchingTests {
    private let svg = """
    <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1600 900"><rect width="1600" height="900" fill="#FBF8F2"/>
    <g id="rotor" data-recall="What turns the rotor?"><circle cx="800" cy="450" r="200" fill="#F59E0B"/></g></svg>
    """

    @Test("The model's answer reads as a card, its scripts dropped")
    func answerReadsAsCard() throws {
        let answer = """
        **TITLE:** "Protons turn the rotor"
        IDEA: The proton gradient drives ATP synthase's rotor.
        QUIZ: What turns the rotor?
        ```svg
        <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1600 900"><rect width="1600" height="900" fill="#FBF8F2"/>
        <script>alert(1)</script><g id="rotor" data-recall="What turns the rotor?" onclick="steal()"><circle cx="800" cy="450" r="200"/>
        <text x="800" y="460" text-anchor="middle">rotor</text></g><a href="javascript:alert(2)"><text>x</text></a></svg>
        ```
        """
        let card = try ConceptBranchWriting.card(in: answer, fallbackTitle: "show the rotor")
        #expect(card.title == "Protons turn the rotor")
        #expect(card.idea == "The proton gradient drives ATP synthase's rotor.")
        #expect(card.quizIntro == "What turns the rotor?")
        #expect(!card.svg.contains("<script"))
        #expect(!card.svg.contains("onclick"))
        #expect(!card.svg.contains("javascript:"))
        #expect(ConceptBranchWriting.quizPartCount(card.svg) == 1)
        #expect(throws: (any Error).self) { try ConceptBranchWriting.card(in: "TITLE: x\nno picture") }
        // A stub of a picture is no card either.
        #expect(throws: (any Error).self) { try ConceptBranchWriting.card(in: "TITLE: x\n<svg viewBox=\"0 0 10 10\"><circle r=\"4\"/></svg>") }
    }

    @Test("A drawn card's page carries its quiz question on its body, as save_animation's would")
    func pageCarriesQuizIntro() {
        let card = ConceptBranchWriting.Card(title: "A <b> & \"c\"", idea: "", quizIntro: "  Why\n  \"this\"?  ", svg: svg)
        let page = ConceptBranchWriting.page(for: card)
        #expect(page.contains("<body data-recall-intro=\"Why &quot;this&quot;?\">"))
        #expect(page.contains("<title>A &lt;b&gt; &amp; &quot;c&quot;</title>"))

        let bare = ConceptBranchWriting.Card(title: "T", idea: "", quizIntro: "", svg: svg)
        #expect(ConceptBranchWriting.page(for: bare).contains("\n<body>\n"))
        // The page MCPDataStore.addingQuizIntro would have made from the bare one, made directly.
        let added = ConceptBranchWriting.page(for: bare).replacingOccurrences(of: "<body>", with: "<body data-recall-intro=\"Q?\">")
        #expect(added == ConceptBranchWriting.page(for: ConceptBranchWriting.Card(title: "T", idea: "", quizIntro: "Q?", svg: svg)))
    }

    @Test("A close-up is linked both ways round, with the parts circled")
    func closeUpLinkedBothWays() throws {
        var circle = ConceptCircle(payload: [
            "loops": NSNumber(value: 2),
            "parts": [["id": "rotor", "question": "What turns the rotor?", "text": "rotor"], ["id": "", "question": "", "text": ""]],
            "text": "rotor",
        ])
        #expect(circle.loopCount == 2)
        #expect(circle.parts.map(\.id) == ["rotor"])
        circle.picture = Data([1, 2, 3])

        let manifest = ConceptBranchWriting.manifest(from: "card-a", title: "ATP synthase", ask: "zoom in", circle: circle)
        #expect(manifest.links == [ConceptLink(to: "card-a", title: "ATP synthase", relation: .closeUpOf, why: nil)])
        #expect(manifest.branch == ConceptCardManifest.Branch(card: "card-a", ask: "zoom in", parts: ["rotor"]))
        #expect(ConceptBranchWriting.manifest(from: "card-a", title: "ATP synthase", ask: "zoom in", circle: nil).branch?.parts == nil)
        #expect(ConceptCardManifest.decoded(manifest.encoded()) == manifest)

        let titles = ["card-a": "ATP synthase", "card-b": "Protons turn the rotor"]
        let old = ConceptLinkGraph.neighbours(of: "card-a", manifests: ["card-b": manifest], titles: titles)
        let new = ConceptLinkGraph.neighbours(of: "card-b", manifests: ["card-b": manifest], titles: titles)
        #expect(old.map(\.id) == ["card-b"] && old.map(\.label) == ["Close-up"])
        #expect(new.map(\.id) == ["card-a"] && new.map(\.label) == ["Close-up of"])
    }

    @Test("A drawn card's description and text copy")
    func descriptionAndTextCopy() {
        let card = ConceptBranchWriting.Card(title: "Protons turn the rotor", idea: "The gradient turns it.", quizIntro: "", svg: svg)
        let bare = ConceptBranchWriting.Card(title: "Protons turn the rotor", idea: "", quizIntro: "", svg: svg)
        #expect(ConceptBranchWriting.description(of: card, from: "ATP synthase", ask: "zoom in") == "The gradient turns it.")
        #expect(ConceptBranchWriting.description(of: bare, from: "ATP synthase", ask: "zoom in") == "A close-up of \u{201C}ATP synthase\u{201D}: zoom in")
        #expect(ConceptBranchWriting.textCopy(description: "The gradient turns it.", card: card, sourceTitles: ["Mitchell 1961", " "])
            == "The gradient turns it.\n\nProtons turn the rotor\n\nAbout: Mitchell 1961")
    }

    @Test("Only a refusal of the picture asks again with the words alone")
    func pictureRefusal() {
        #expect(ConceptBranchWriting.refusesPicture(status: 404, body: #"{"error":{"message":"No endpoints found that support image input","code":404}}"#))
        #expect(!ConceptBranchWriting.refusesPicture(status: 404, body: #"{"error":{"message":"No endpoints found matching your data policy"}}"#))
        #expect(!ConceptBranchWriting.refusesPicture(status: 429, body: "image input rate limited"))
        #expect(!ConceptBranchWriting.refusesPicture(status: 500, body: "image input"))
    }

    @Test("The loop script posts to the handler it is given and keeps the finger on the page")
    func loopScript() {
        let script = ConceptCircleScript.source(messageName: "foreverlmConceptCircle")
        #expect(script.hasPrefix("(function () {"))
        #expect(script.contains("window.webkit.messageHandlers.foreverlmConceptCircle.postMessage(message)"))
        #expect(script.contains("touch-action:none") && script.contains("-webkit-touch-callout:none"))
        #expect(!script.contains("\\#("))
    }

    @Test("The phone sends the circled card after the words")
    func requestCarriesPicture() throws {
        func lastContent(model: String, picture: Data?) throws -> Any? {
            let request = try MobileOpenRouterChat.request(
                route: ResolvedAITextRoute(task: .chat, provider: "OpenRouter", model: model),
                system: "instructions",
                messages: [(role: "user", content: "draw it")],
                maxTokens: 100,
                stream: true,
                imageJPEGData: picture
            )
            let body = try #require(request.httpBody)
            let payload = try #require(JSONSerialization.jsonObject(with: body) as? [String: Any])
            let messages = try #require(payload["messages"] as? [[String: Any]])
            return messages.last?["content"]
        }
        #expect(try lastContent(model: "openai/gpt-4o-mini", picture: nil) as? String == "draw it")

        let parts = try #require(try lastContent(model: "openai/gpt-4o-mini", picture: Data([0xFF, 0xD8])) as? [[String: Any]])
        #expect(parts.count == 2)
        #expect(parts[0]["type"] as? String == "text" && parts[0]["text"] as? String == "draw it")
        #expect((parts[1]["image_url"] as? [String: Any])?["url"] as? String == "data:image/jpeg;base64,/9g=")

        // A model cached by breakpoints keeps its mark on the words; the picture follows them.
        let cached = try #require(try lastContent(model: "anthropic/claude-opus-4.8", picture: Data([0xFF, 0xD8])) as? [[String: Any]])
        #expect(cached.count == 2)
        #expect(cached[0]["cache_control"] != nil)
        #expect(cached[1]["type"] as? String == "image_url")
    }
}

/// The order concept cards are listed and reviewed in, and the words shown
/// beside a card (`ConceptOrder`, `ConceptCardPoint`).
@Suite("Concept card order and point")
struct ConceptOrderTests {
    private func card(_ id: String, _ sources: [String], day: Int, changed: Int? = nil) -> ConceptCardRef {
        ConceptCardRef(
            id: id,
            title: id,
            sourceIDs: sources,
            createdAt: Date(timeIntervalSince1970: Double(day) * 86_400),
            updatedAt: Date(timeIntervalSince1970: Double(changed ?? day) * 86_400)
        )
    }

    @Test("A source's cards stay together, in the order they were made, the newest source first")
    func listingKeepsRuns() {
        let cards = [
            card("paper-3", ["paper"], day: 12),
            card("talk-1", ["talk"], day: 20),
            card("paper-1", ["paper"], day: 10),
            card("loose", [], day: 15),
            card("paper-2", ["paper", "talk"], day: 11),
            card("talk-2", ["talk"], day: 21),
        ]
        #expect(ConceptOrder.listing(cards).map(\.id) == ["talk-1", "talk-2", "loose", "paper-1", "paper-2", "paper-3"])
        // By last activity, a source whose card changed last leads; its cards keep their order.
        let touched = cards.map { $0.id == "paper-1" ? card("paper-1", ["paper"], day: 10, changed: 30) : $0 }
        #expect(ConceptOrder.listing(touched, by: .activity).map(\.id) == ["paper-1", "paper-2", "paper-3", "talk-1", "talk-2", "loose"])
        #expect(ConceptOrder.listing([]).isEmpty)
    }

    @Test("One source's sequence holds every card that names it, and each card knows its neighbours")
    func sequenceAndPlace() {
        let cards = [
            card("b", ["paper"], day: 2),
            card("c", ["talk", "paper"], day: 3),
            card("a", ["paper"], day: 1),
            card("other", ["talk"], day: 4),
            card("alone", ["solo"], day: 5),
            card("loose", [], day: 6),
        ]
        #expect(ConceptOrder.sequence(about: "paper", in: cards).map(\.id) == ["a", "b", "c"])
        #expect(ConceptOrder.place(of: "b", in: cards) == ConceptOrder.Place(sourceID: "paper", index: 1, count: 3, previous: "a", next: "c"))
        #expect(ConceptOrder.place(of: "a", in: cards)?.previous == nil)
        // A card is placed among its first source's cards unless another source is asked for.
        #expect(ConceptOrder.place(of: "c", in: cards) == ConceptOrder.Place(sourceID: "talk", index: 0, count: 2, previous: nil, next: "other"))
        #expect(ConceptOrder.place(of: "c", in: cards, about: "paper")?.index == 2)
        #expect(ConceptOrder.place(of: "alone", in: cards) == nil)
        #expect(ConceptOrder.place(of: "loose", in: cards) == nil)
        #expect(ConceptOrder.place(of: "other", in: cards, about: "paper") == nil)
        #expect(ConceptOrder.place(of: "missing", in: cards) == nil)
    }

    // MARK: A chosen order

    @Test("A chosen order leads with the cards it names; the rest follow as made, and a gone card is passed over")
    func chosenOrderRule() {
        let cards = [
            card("a", ["Paper"], day: 1),
            card("b", ["Paper"], day: 2),
            card("c", ["Paper"], day: 3),
            card("d", ["Paper"], day: 4),
        ]
        let made = ConceptOrder.sequence(about: "Paper", in: cards)
        #expect(made.map(\.id) == ["a", "b", "c", "d"])
        #expect(ConceptOrder.arranged(made, as: nil).map(\.id) == ["a", "b", "c", "d"])
        #expect(ConceptOrder.arranged(made, as: []).map(\.id) == ["a", "b", "c", "d"])
        // Named cards first, in the order named; the unnamed keep the order they were made in.
        #expect(ConceptOrder.arranged(made, as: ["c", "a"]).map(\.id) == ["c", "a", "b", "d"])
        // An id whose card is gone is passed over, a card named twice stands where first named, and case does not matter.
        #expect(ConceptOrder.arranged(made, as: ["gone", "D", "b", "d"]).map(\.id) == ["d", "b", "a", "c"])

        // The order is kept by the source's id in lower case, however the card spells it.
        let chosen: ConceptOrder.Chosen = ["paper": ["c", "a"]]
        #expect(ConceptOrder.key(for: " Paper ") == "paper")
        #expect(ConceptOrder.sequence(about: "Paper", in: cards, chosen: chosen).map(\.id) == ["c", "a", "b", "d"])
        #expect(ConceptOrder.place(of: "a", in: cards, chosen: chosen)
            == ConceptOrder.Place(sourceID: "Paper", index: 1, count: 4, previous: "c", next: "b"))
        // Another source's order changes nothing here.
        #expect(ConceptOrder.sequence(about: "Paper", in: cards, chosen: ["talk": ["d"]]).map(\.id) == ["a", "b", "c", "d"])
    }

    @Test("Concepts lists each source's cards in its chosen order, and a card only under the source it leads with")
    func listingFollowsChosenOrder() {
        let cards = [
            card("paper-1", ["paper"], day: 10),
            card("paper-2", ["paper", "talk"], day: 11),
            card("paper-3", ["paper"], day: 12),
            card("talk-1", ["talk"], day: 20),
            card("talk-2", ["talk"], day: 21),
            card("loose", [], day: 15),
        ]
        let chosen: ConceptOrder.Chosen = ["paper": ["paper-3", "paper-1"], "talk": ["talk-2", "paper-2", "talk-1"]]
        #expect(ConceptOrder.listing(cards, chosen: chosen).map(\.id)
            == ["talk-2", "talk-1", "loose", "paper-3", "paper-1", "paper-2"])
        // Narrowed to the talk, the card that also explains it stands where the talk's order puts it.
        #expect(ConceptOrder.sequence(about: "talk", in: cards, chosen: chosen).map(\.id) == ["talk-2", "paper-2", "talk-1"])
    }

    // MARK: The caption on a card's page in another app's browser

    @Test("Only a card's own page gets the caption, and a bare page is asked for by name")
    func theCaptionGoesOnTheCardsOwnPage() {
        #expect(ConceptCardCaption.cardID(forEntryPath: "/ABC-1/") == "abc-1")
        #expect(ConceptCardCaption.cardID(forEntryPath: "/abc-1/index.html") == "abc-1")
        // A file of the card's, and another page of a site, are served as stored.
        #expect(ConceptCardCaption.cardID(forEntryPath: "/abc-1/app.js") == nil)
        #expect(ConceptCardCaption.cardID(forEntryPath: "/abc-1/figures/two.html") == nil)
        #expect(ConceptCardCaption.cardID(forEntryPath: "/") == nil)
        #expect(ConceptCardCaption.asksForBarePage(query: "bare=1"))
        #expect(ConceptCardCaption.asksForBarePage(query: "v=3&bare=1"))
        #expect(!ConceptCardCaption.asksForBarePage(query: "bare=0"))
        #expect(!ConceptCardCaption.asksForBarePage(query: ""))
    }

    @Test("The caption carries the words, the sources and the cards beside it, inside the page's body")
    func theCaptionSaysWhatTheAppShowsAroundACard() {
        let caption = ConceptCardCaption(
            title: "The rotor",
            point: "Protons <turn> the rotor & the stalk",
            sources: [.init(id: "src 1", title: "Walker \"1997\"")],
            place: .init(name: "Energy", number: 2, count: 3, previousID: "Card-A", nextID: nil)
        )
        let page = caption.adding(to: "<html><body><p>Picture</p></body></html>")
        // In the body, after the page's own content.
        let picture = try? #require(page.range(of: "<p>Picture</p>"))
        let host = try? #require(page.range(of: "data-foreverlm-card-caption"))
        let end = try? #require(page.range(of: "</body>"))
        if let picture, let host, let end {
            #expect(picture.upperBound <= host.lowerBound && host.upperBound <= end.lowerBound)
        }
        // The page's own text is escaped, never markup.
        #expect(page.contains("Protons &lt;turn&gt; the rotor &amp; the stalk"))
        #expect(page.contains("Walker &quot;1997&quot;"))
        #expect(page.contains("href=\"https://foreverlm.com/open/source/src%201\""))
        // The card before is a link to its own page; there is none after.
        #expect(page.contains("href=\"../card-a/\""))
        #expect(page.contains("<span class=\"b off\" aria-hidden=\"true\">\u{203A}</span>"))
        #expect(page.contains("<span class=\"p\">2 of 3</span><span class=\"g\">Energy</span>"))
        // The app's own marks skip it, as they skip their outlines.
        #expect(page.contains("data-foreverlm-site-mark"))
    }

    @Test("A page with nothing to add is left as it is, and one with no closing tag still gets its caption")
    func theCaptionLeavesAPageAloneWhenItHasNothingToSay() {
        let page = "<html><body><p>Picture</p></body></html>"
        let empty = ConceptCardCaption(title: "The rotor", point: nil, sources: [], place: nil)
        #expect(empty.isEmpty)
        #expect(empty.adding(to: page) == page)
        let words = ConceptCardCaption(title: "The rotor", point: "It turns.", sources: [], place: nil)
        let open = words.adding(to: "<p>Picture</p>")
        #expect(open.hasPrefix("<p>Picture</p><div data-foreverlm-site-mark"))
        // With no place the strip is headed by the card's name.
        #expect(open.contains("<span class=\"g\">The rotor</span>"))
    }

    // MARK: Sets

    private func set(_ id: String, _ name: String, _ cards: [String], at position: Double) -> ConceptSet {
        ConceptSet(id: id, name: name, cardIDs: cards, position: position)
    }

    @Test("A set reads back from its stored row, and a row that is no set is none")
    func aSetSurvivesItsStoredForm() throws {
        let kept = set("set-1a2b3c4d", "Mitochondrial energy", ["c1", "c2"], at: 2)
        let stored = try #require(ConceptSets.storedValue(kept))
        #expect(ConceptSets.set(id: "SET-1A2B3C4D", storedValue: stored) == kept)
        // A row that is not a set, and a set with no name, are no set.
        #expect(ConceptSets.set(id: "x", storedValue: "[\"c1\"]") == nil)
        #expect(ConceptSets.set(id: "x", storedValue: "{\"name\":\"  \",\"cards\":[\"c1\"]}") == nil)
        #expect(ConceptSets.set(id: "x", storedValue: nil) == nil)
    }

    @Test("Sets are listed by position, and a card two sets name is in the first")
    func setsAreListedInOrderAndACardHasOneHome() {
        let rows: [String: Any?] = [
            "b": ConceptSets.storedValue(set("b", "Origins", ["c3", "c1"], at: 2)),
            "a": ConceptSets.storedValue(set("a", "Energy", ["c1", "c2"], at: 1)),
            "junk": "not a set",
        ]
        let sets = ConceptSets.listed(rows: rows)
        #expect(sets.map(\.id) == ["a", "b"])
        // c1 is named by both: the set that stands first keeps it.
        #expect(sets.map(\.cardIDs) == [["c1", "c2"], ["c3"]])
        #expect(ConceptSets.home(of: "C3", in: sets)?.id == "b")
        #expect(ConceptSets.home(of: "c9", in: sets) == nil)
    }

    @Test("Concepts' cards run under their sets, in the sets' order, then the cards in no set")
    func aListOfCardsRunsUnderItsSets() {
        let sets = [set("a", "Energy", ["c2", "gone", "c1"], at: 1), set("b", "Origins", ["c5"], at: 2), set("c", "Aging", ["c9"], at: 3)]
        // As Concepts lists them: the source explained last first.
        let listed = ["c4", "c1", "c2", "c5", "c3"]
        let runs = ConceptSets.runs(of: listed, in: sets)
        #expect(runs.map { $0.set?.id } == ["a", "b", nil])
        // A set's own order, an id whose card is gone passed over; then the
        // cards in no set as they were listed. A set with none of the listed
        // cards has no run.
        #expect(runs.map(\.cardIDs) == [["c2", "c1"], ["c5"], ["c4", "c3"]])
        #expect(ConceptSets.arranged(listed, in: sets) == ["c2", "c1", "c5", "c4", "c3"])
        // With no sets the list is as it was, under no set's heading.
        #expect(ConceptSets.arranged(listed, in: []) == listed)
        #expect(ConceptSets.runs(of: listed, in: []).map { $0.set?.id } == [nil])
    }

    @Test("Filing a card in a set takes it out of the set it was in")
    func filingACardMovesItOutOfTheSetItWasIn() {
        let sets = [set("a", "Energy", ["c1", "c2"], at: 1), set("b", "Origins", ["c3"], at: 2)]
        let added = ConceptSets.adding(["c2", "c3", "c4"], to: "b", in: sets)
        #expect(added.map(\.cardIDs) == [["c1"], ["c3", "c2", "c4"]])
        // The whole of a set at once, each card named once.
        let replaced = ConceptSets.setting(["c2", "c1", "c2"], as: "b", in: sets)
        #expect(replaced.map(\.cardIDs) == [[], ["c2", "c1"]])
        #expect(ConceptSets.removing(["C1"], from: sets).map(\.cardIDs) == [["c2"], ["c3"]])
    }

    @Test("A set moved among the sets renumbers them all")
    func aSetTakesAPlaceAmongTheSets() {
        let sets = [set("a", "Energy", ["c1"], at: 1), set("b", "Origins", ["c2"], at: 2), set("c", "Aging", ["c3"], at: 7)]
        let first = ConceptSets.placing("c", at: 0, in: sets)
        #expect(first.map(\.id) == ["c", "a", "b"])
        #expect(first.map(\.position) == [1, 2, 3])
        // A place past the end is the end.
        #expect(ConceptSets.placing("a", at: 9, in: sets).map(\.id) == ["b", "c", "a"])
        #expect(ConceptSets.nextPosition(in: sets) == 8)
        #expect(ConceptSets.nextPosition(in: []) == 1)
    }

    // MARK: Webs

    /// Top row a1 a2 a3; a2 opens Deep (b1 b2) and Side (c1); b2 opens Deepest (d1).
    private var web: [ConceptSet] {
        [
            ConceptSet(id: "top", name: "Top", cardIDs: ["a1", "a2", "a3"], position: 1),
            ConceptSet(id: "deep", name: "Deep", cardIDs: ["b1", "b2"], position: 2, opensFrom: ["A2"]),
            ConceptSet(id: "side", name: "Side", cardIDs: ["c1"], position: 3, opensFrom: ["a2"]),
            ConceptSet(id: "deepest", name: "Deepest", cardIDs: ["d1"], position: 4, opensFrom: ["b2", "c1"]),
        ]
    }

    @Test("What a set opens from is stored with it, and a set without it is stored as before")
    func opensFromIsStored() throws {
        let deep = web[1]
        #expect(ConceptSets.set(id: "deep", storedValue: ConceptSets.storedValue(deep)) == deep)
        #expect(try #require(ConceptSets.storedValue(web[0])).contains("opens_from") == false)
    }

    @Test("Only the sets no card opens stand at the top, and each card knows what it opens and where to go back to")
    func webFromSets() {
        let web = ConceptWeb(web)
        #expect(web.top.map(\.id) == ["top"])
        #expect(web.opened(from: "a2").map(\.id) == ["deep", "side"])
        #expect(web.opened(from: "a1").isEmpty)
        #expect(web.root(of: "deepest")?.id == "top")
        #expect(web.countText(of: self.web[0]) == "3 cards, 4 deeper")
        #expect(web.countText(of: self.web[2]) == "1 card, 1 deeper")
        // Back is the card come from while it opens this set, else the first that does.
        #expect(web.back(from: "d1", trail: ["a2", "c1"]) == "c1")
        #expect(web.back(from: "d1", trail: ["a1"]) == "b2")
        #expect(web.back(from: "a1", trail: ["b2"]) == nil)
        // A set opened from two cards is listed under both, with what is under it once.
        let rows = web.outline(of: "top")
        #expect(rows.map(\.set.id) == ["top", "deep", "deepest", "side", "deepest"])
        #expect(rows.map(\.level) == [0, 1, 2, 1, 2])
        #expect(rows.map(\.isRepeat) == [false, false, false, false, true])
        #expect(Set(rows.map(\.id)).count == rows.count)
    }

    @Test("The map holds each card with the sets under it, a set opened from two cards drawn once")
    func mapOfAWeb() {
        let map = ConceptWeb(web).map(of: "top")
        #expect(map.map(\.id) == ["a1", "a2", "a3"])
        #expect(map[0].rows.isEmpty)
        #expect(map[1].rows.map(\.id) == ["deep", "side"])
        #expect(map[1].rows[0].firstCardID == "b1")
        #expect(map[1].rows[0].cards.last?.rows.first?.cards.map(\.id) == ["d1"])
        #expect(map[1].rows[0].cardCount == 3)
        // Under the second card that opens it only its name stands, and it still opens.
        let again = map[1].rows[1].cards.first?.rows.first
        #expect(again?.id == "deepest")
        #expect(again?.cards.isEmpty == true)
        #expect(again?.firstCardID == "d1")
        #expect(ConceptWeb(web).map(of: "gone").isEmpty)
    }

    @Test("Over an open card are the rows down to it from the top, then a row for each set under it")
    func rowsOverAnOpenCard() {
        let web = ConceptWeb(web)
        // At the top: its own row, then both sets under the card, neither with a card chosen.
        let top = web.strips(of: "a2")
        #expect(top.map(\.set.id) == ["top", "deep", "side"])
        #expect(top.map(\.place) == [.current, .below, .below])
        #expect(top.map(\.cardID) == ["a2", nil, nil] as [String?])
        #expect(top.map(\.openers) == [[], ["a2"], ["a2"]])
        // The cards more opens under are marked.
        #expect(top.map(\.leads) == [["a2"], ["b2"], ["c1"]])
        // A card with nothing under it has its own row alone.
        #expect(web.strips(of: "A1").map(\.set.id) == ["top"])
        // One of a lower row opened: the other set beside it folds away, and its own opens below.
        let deep = web.strips(of: "b2", trail: top[1].openers)
        #expect(deep.map(\.set.id) == ["top", "deep", "deepest"])
        #expect(deep.map(\.place) == [.path, .current, .below])
        #expect(deep.map(\.cardID) == ["a2", "b2", nil] as [String?])
        // The way down is the one taken, else the first there is.
        #expect(web.strips(of: "d1", trail: ["a2", "c1"]).map(\.set.id) == ["top", "side", "deepest"])
        #expect(web.strips(of: "d1").map(\.set.id) == ["top", "deep", "deepest"])
        #expect(web.strips(of: "d1").map(\.openers) == [[], ["a2"], ["a2", "b2"]])
        // Back up from any row: its own trail is what is above it.
        #expect(web.strips(of: "a3", trail: deep[0].openers).map(\.set.id) == ["top"])
        #expect(web.strips(of: "loose").isEmpty)
    }

    @Test("Rows end on a ring of sets, go as deep as the sets do, and leave a card alone with nothing to go to")
    func rowsOnARingAndFarDown() {
        let ring = ConceptWeb([
            ConceptSet(id: "x", name: "X", cardIDs: ["x1"], position: 1, opensFrom: ["y1"]),
            ConceptSet(id: "y", name: "Y", cardIDs: ["y1"], position: 2, opensFrom: ["x1"]),
        ])
        #expect(ring.strips(of: "y1").map(\.set.id) == ["x", "y", "x"])
        let round = ring.strips(of: "x1", trail: ["x1", "y1"])
        #expect(round.map(\.set.id) == ["x", "y", "x", "y"])
        #expect(Set(round.map(\.id)).count == round.count)
        let far = ConceptWeb((0..<60).map { (level: Int) -> ConceptSet in
            ConceptSet(id: "s\(level)", name: "S\(level)", cardIDs: ["k\(level)"], position: Double(level + 1),
                       opensFrom: level == 0 ? [] : ["k\(level - 1)"])
        })
        #expect(far.strips(of: "k59").count == 60)
        #expect(far.strips(of: "k59").last?.openers.count == 59)
        #expect(ConceptWeb([ConceptSet(id: "one", name: "One", cardIDs: ["o1"], position: 1)]).strips(of: "o1").isEmpty)
    }

    @Test("The arrows stay in a deeper set, and at the top pass the deeper cards over")
    func walkStaysInItsRow() {
        let web = ConceptWeb(web)
        let listed = ["a1", "a2", "a3", "b1", "b2", "c1", "d1", "loose"]
        #expect(web.walk(from: "b1", in: listed) == ["b1", "b2"])
        #expect(web.walk(from: "a1", in: listed) == ["a1", "a2", "a3", "loose"])
        #expect(web.walk(from: "loose", in: listed) == ["a1", "a2", "a3", "loose"])
    }

    @Test("No set is ever lost: one whose card is gone is at the top, and a ring of sets shows its first")
    func everySetIsReachable() {
        let withoutA2 = ConceptWeb(web, held: ["a1", "a3", "b1", "b2", "c1", "d1"])
        #expect(withoutA2.top.map(\.id) == ["top", "deep", "side"])
        let ring = ConceptWeb([
            ConceptSet(id: "x", name: "X", cardIDs: ["x1"], position: 1, opensFrom: ["y1"]),
            ConceptSet(id: "y", name: "Y", cardIDs: ["y1"], position: 2, opensFrom: ["x1", "y1"]),
        ])
        #expect(ring.top.map(\.id) == ["x"])
        #expect(ring.outline(of: "x").map(\.set.id) == ["x", "y", "x"])
        #expect(ring.root(of: "y")?.id == "x")
        #expect(ConceptWeb([]).top.isEmpty)
    }

    @Test("A book's web, three hundred cards deep in one line, is read whole")
    func bookSizedWeb() {
        let sets = (0..<300).map { n in
            ConceptSet(id: "s\(n)", name: "Set \(n)", cardIDs: ["c\(n)", "e\(n)"], position: Double(n), opensFrom: n == 0 ? [] : ["c\(n - 1)"])
        }
        let web = ConceptWeb(sets)
        #expect(web.top.count == 1)
        #expect(web.outline(of: "s0").last?.level == 299)
        #expect(web.countText(of: sets[0]) == "2 cards, 598 deeper")
        #expect(web.root(of: "s299")?.id == "s0")
    }

    private func edited(_ changes: [[String: Any]]) throws -> ConceptWebEdit.Outcome {
        let known: Set<String> = ["a1", "a2", "a3", "b1", "b2", "c1", "d1", "new"]
        return try ConceptWebEdit.applying(changes, to: web) { known.contains($0.lowercased()) ? $0.lowercased() : nil }
    }

    @Test("Several changes to a web are made in one go, a new set named by a later one")
    func webEdits() throws {
        let outcome = try edited([
            ["action": "create_set", "as": "spin", "name": "Spin", "cards": ["new", "c1"], "opens_from": ["a3"]],
            ["action": "move_cards", "cards": ["b1"], "set": "spin", "after_card": "new"],
            ["action": "change_set", "set": "Deep", "name": "Deeper", "opens_from": ["a1"], "before": "top"],
            ["action": "remove_cards", "cards": ["a3"]],
        ])
        let spin = try #require(outcome.made["spin"])
        let byID = Dictionary(uniqueKeysWithValues: outcome.sets.map { ($0.id, $0) })
        #expect(byID[spin]?.cardIDs == ["new", "b1", "c1"])
        #expect(byID["deep"]?.name == "Deeper")
        #expect(byID["deep"]?.cardIDs == ["b2"])
        #expect(byID["deep"]?.opensFrom == ["a1"])
        #expect(byID["top"]?.cardIDs == ["a1", "a2"])
        #expect(ConceptSets.inOrder(outcome.sets).first?.id == "deep")
        #expect(outcome.emptied.map(\.id) == ["side"], "a set left with no card is not kept")
        #expect(outcome.log.count == 4)
    }

    @Test("A change that can not be made is refused with its number, and none is made")
    func webEditsRefused() {
        for (changes, word) in [
            ([["action": "move_cards", "cards": ["zz"], "set": "top"]], "zz"),
            ([["action": "delete_set", "set": "nowhere"]], "nowhere"),
            ([["action": "change_set", "set": "deep", "opens_from": ["b1"]]], "own cards"),
            ([["action": "change_set", "set": "deep", "position": 2]], "position"),
            ([["action": "rewrite"]], "action must be"),
            ([], "empty"),
        ] as [([[String: Any]], String)] {
            do {
                _ = try edited(changes)
                Issue.record("not refused: \(word)")
            } catch let refusal as ConceptWebEdit.Refusal {
                #expect(refusal.message.contains(word))
            } catch { Issue.record(error) }
        }
    }

    @Test("A change is taken back whole, unless a set it touched was changed since")
    func webEditUndone() throws {
        let after = try edited([
            ["action": "delete_set", "set": "side"],
            ["action": "create_set", "name": "Spin", "cards": ["new"]],
        ]).sets
        let change = try #require(ConceptSetChange.between(web, after, summary: "Tidied"))
        let read = try JSONDecoder().decode(ConceptSetChange.self, from: JSONEncoder().encode(change))
        #expect(read.undone(in: after) == web)
        // Another set changed since does not stand in the way; a touched one does.
        var renamed = after
        renamed[0].name = "Renamed"
        #expect(read.undone(in: renamed)?.first { $0.id == "top" }?.name == "Renamed")
        #expect(read.undone(in: after.filter { $0.name != "Spin" }) == nil)
        #expect(ConceptSetChange.between(web, web, summary: "Nothing") == nil)
    }

    @Test("Stepping through the listed cards stops at the ends, and a card the list dropped steps to the first")
    func steppingThroughTheListedCards() {
        let listed = ["a", "b", "c"]
        #expect(ConceptOrder.step(from: "a", by: 1, in: listed) == "b")
        #expect(ConceptOrder.step(from: "b", by: -1, in: listed) == "a")
        #expect(ConceptOrder.step(from: "c", by: -1, in: listed) == "b")
        // No card before the first or after the last: the arrows stop there.
        #expect(ConceptOrder.step(from: "a", by: -1, in: listed) == nil)
        #expect(ConceptOrder.step(from: "c", by: 1, in: listed) == nil)
        // A search left the card on screen out of the list.
        #expect(ConceptOrder.step(from: "gone", by: 1, in: listed) == "a")
        #expect(ConceptOrder.step(from: "gone", by: -1, in: listed) == "a")
        // One card, or none, has nowhere to step to.
        #expect(ConceptOrder.step(from: "a", by: 1, in: ["a"]) == nil)
        #expect(ConceptOrder.step(from: "a", by: 0, in: listed) == nil)
        #expect(ConceptOrder.step(from: "a", by: 1, in: []) == nil)
    }

    @Test("Moving a card gives every card's id in the new order, or nothing when it cannot move")
    func movingACard() {
        let sequence = [card("a", ["p"], day: 1), card("b", ["p"], day: 2), card("c", ["p"], day: 3)]
        #expect(ConceptOrder.moving("b", .earlier, in: sequence) == ["b", "a", "c"])
        #expect(ConceptOrder.moving("b", .later, in: sequence) == ["a", "c", "b"])
        #expect(ConceptOrder.moving("c", .first, in: sequence) == ["c", "a", "b"])
        #expect(ConceptOrder.moving("A", .last, in: sequence) == ["b", "c", "a"])
        #expect(ConceptOrder.moving("a", .earlier, in: sequence) == nil)
        #expect(ConceptOrder.moving("a", .first, in: sequence) == nil)
        #expect(ConceptOrder.moving("c", .later, in: sequence) == nil)
        #expect(ConceptOrder.moving("missing", .later, in: sequence) == nil)
    }

    @Test("A chosen order survives its stored row, and a row that is not a list of ids is no order")
    func chosenOrderStored() throws {
        let stored = try #require(ConceptOrder.storedValue(["c", "a/b"]))
        #expect(stored == #"["c","a/b"]"#)
        #expect(ConceptOrder.cardIDs(storedValue: stored) == ["c", "a/b"])
        #expect(ConceptOrder.cardIDs(storedValue: "[]") == nil)
        #expect(ConceptOrder.cardIDs(storedValue: #"[" ", "a "]"#) == ["a"])
        #expect(ConceptOrder.cardIDs(storedValue: #"{"a":1}"#) == nil)
        #expect(ConceptOrder.cardIDs(storedValue: "not json") == nil)
        #expect(ConceptOrder.cardIDs(storedValue: nil) == nil)
        #expect(ConceptOrder.cardIDs(storedValue: ["a"]) == nil)
        let rows: [String: Any?] = ["Paper": stored, "talk": "[]", "junk": 4]
        #expect(ConceptOrder.chosen(rows: rows) == ["paper": ["c", "a/b"]])
    }

    @Test("The filter offers every source a card names, the one explained last first")
    func sourcesForTheFilter() {
        let cards = [
            card("a", ["paper"], day: 1),
            card("b", ["paper", "talk"], day: 5),
            card("c", ["book", "book"], day: 3),
            card("loose", [], day: 9),
        ]
        #expect(ConceptOrder.sources(of: cards).map(\.id) == ["paper", "talk", "book"])
        #expect(ConceptOrder.sources(of: cards).map(\.count) == [2, 1, 1])
    }

    @Test("A card's description is read back out of the text copy save_animation wrote")
    func pointReadBack() {
        let page = "Play  Pause\n\nStep 1: citrate"
        let copy = MCPDataStore.animationTextCopy(
            description: "How EMPA shifts the TCA cycle.\n\nWatch citrate.",
            pageText: page,
            sourceTitles: ["Empagliflozin improves cardiac energetics"]
        )
        #expect(ConceptCardPoint.point(inTextCopy: copy, pageText: page) == "How EMPA shifts the TCA cycle.\n\nWatch citrate.")
        // No sources, and a page with no words of its own (a drawing).
        #expect(ConceptCardPoint.point(inTextCopy: MCPDataStore.animationTextCopy(description: "The point.", pageText: page, sourceTitles: []), pageText: page) == "The point.")
        #expect(ConceptCardPoint.point(inTextCopy: MCPDataStore.animationTextCopy(description: "The point.", pageText: "", sourceTitles: ["A"]), pageText: "") == "The point.")
        // Saved with no description: the copy is the page, and nothing is made up.
        #expect(ConceptCardPoint.point(inTextCopy: MCPDataStore.animationTextCopy(description: "", pageText: page, sourceTitles: ["A"]), pageText: page) == nil)
        #expect(ConceptCardPoint.point(inTextCopy: MCPDataStore.animationTextCopy(description: "", pageText: "", sourceTitles: ["A"]), pageText: "") == nil)
        #expect(ConceptCardPoint.point(inTextCopy: MCPDataStore.animationTextCopy(description: "Same", pageText: "Same", sourceTitles: []), pageText: "Same") == nil)
        // A copy that no longer ends on the page's words is not guessed at.
        #expect(ConceptCardPoint.point(inTextCopy: "Rendered text of the page", pageText: page) == nil)
        #expect(ConceptCardPoint.point(inTextCopy: "", pageText: "") == nil)
    }

    @Test("Words the page already says are not said again beside it")
    func pointAlreadyOnThePage() {
        #expect(ConceptCardPoint.isSaid("Protons  turn the rotor.", byPageText: "ATP synthase\nprotons turn the rotor. Then ADP binds."))
        #expect(!ConceptCardPoint.isSaid("Protons turn the rotor.", byPageText: "ATP synthase"))
        #expect(!ConceptCardPoint.isSaid("", byPageText: "ATP synthase"))
    }

    // MARK: A card's link, and changes asked for later

    @Test("A card's link is made from its id and read back in every form a card is addressed by")
    func cardLinkRoundTrip() throws {
        let link = ConceptCardLink.address("A1B2-c3")
        #expect(link == "https://foreverlm.com/open/site/A1B2-c3")
        #expect(ConceptCardLink.cardID(from: try #require(URL(string: link))) == "A1B2-c3")
        // The link is the one every library page has, so the app opens it.
        #expect(link == StudioEntityLink.webAddress(kind: "site", id: "A1B2-c3"))

        func id(_ address: String) -> String? { URL(string: address).flatMap(ConceptCardLink.cardID(from:)) }
        #expect(id("https://www.foreverlm.com/open/doc/abc") == "abc")
        #expect(id("foreverlm://doc/abc") == "abc")
        #expect(id("foreverlm-dev://site/abc") == "abc")
        #expect(id("foreverlm-site://abc/index.html") == "abc")
        #expect(id("http://127.0.0.1:8765/abc/") == "abc")
        // A source's link, another site's page and a bare open page name no card.
        #expect(id("https://foreverlm.com/open/source/abc") == nil)
        #expect(id("https://example.com/open/site/abc") == nil)
        #expect(id("https://foreverlm.com/open/site") == nil)
        #expect(id("foreverlm://source/abc") == nil)
    }

    @Test("A card's link can name one place inside its page, which the page opens at")
    func cardLinkToAPart() throws {
        let link = ConceptCardLink.address("A1B2", part: "11c3")
        #expect(link == "https://foreverlm.com/open/site/A1B2#11c3")
        let url = try #require(URL(string: link))
        #expect(ConceptCardLink.part(from: url) == "11c3")
        // The card is the same card, however deep the link goes.
        #expect(ConceptCardLink.cardID(from: url) == "A1B2")
        #expect(StudioEntityLink.parse(url) == .doc("A1B2"))

        func part(_ address: String) -> String? { URL(string: address).flatMap(ConceptCardLink.part(from:)) }
        #expect(part("foreverlm://doc/A1B2#fig-1-2") == "fig-1-2", "the form the web page hands to the app")
        #expect(part("https://foreverlm.com/open/site/A1B2") == nil)
        #expect(part("https://foreverlm.com/open/site/A1B2#") == nil)
        #expect(part("https://foreverlm.com/open/site/A1B2#a%20b") == nil, "nothing a card's code never holds")
        #expect(part("https://foreverlm.com/open/site/A1B2#" + String(repeating: "a", count: 101)) == nil)

        let page = try #require(URL(string: "foreverlm-site://a1b2/"))
        #expect(ConceptCardLink.page(page, at: "11c3").absoluteString == "foreverlm-site://a1b2/#11c3")
    }

    @Test("Links in a sentence name their cards once each, without the sentence's punctuation")
    func cardLinksInText() {
        let text = """
        Swap https://foreverlm.com/open/site/one, and (https://foreverlm.com/open/site/two). \
        Then foreverlm://doc/ONE again, see https://example.com/x and http://127.0.0.1:3000/three/.
        """
        #expect(ConceptCardLink.cardIDs(in: text) == ["one", "two"])
        // An address on this Mac names a card only when a card of that id exists.
        #expect(ConceptCardLink.cardIDs(in: text, isCard: { $0 == "three" }) == ["one", "two", "three"])
        let mentions = ConceptCardLink.mentions(in: text)
        #expect(mentions.map(\.cardID) == ["one", "two", "ONE", "three"])
        #expect(String(text[mentions[0].range]) == "https://foreverlm.com/open/site/one")
        #expect(String(text[mentions[1].range]) == "https://foreverlm.com/open/site/two")
        #expect(mentions.map(\.loose) == [false, false, false, true])
    }

    @Test("A request keeps the learner's words, the cards it was written on and the cards it links to")
    func requestAsWritten() throws {
        let at = Date(timeIntervalSince1970: 1_800_000_000)
        let request = try #require(ConceptChangeRequest.made(
            text: "  Put https://foreverlm.com/open/site/two before this one.  ",
            about: ["one", "TWO"],
            sourceID: "src",
            at: at,
            id: "req-0000abcd"
        ))
        #expect(request.text == "Put https://foreverlm.com/open/site/two before this one.")
        #expect(request.cardIDs == ["one", "TWO"])
        #expect(request.sourceID == "src")
        #expect(request.isPending)
        #expect(ConceptChangeRequest.newID().hasPrefix("req-"))
        #expect(ConceptChangeRequest.newID().count == 12)

        // No words is no request, and words past the limit are refused, never cut.
        #expect(ConceptChangeRequest.made(text: " \n ") == nil)
        #expect(ConceptChangeRequest.made(text: String(repeating: "a", count: ConceptChangeRequest.textLimit)) != nil)
        #expect(ConceptChangeRequest.made(text: String(repeating: "a", count: ConceptChangeRequest.textLimit + 1)) == nil)
    }

    @Test("A request survives its stored row, waiting and finished")
    func requestStoredRoundTrip() throws {
        let at = Date(timeIntervalSince1970: 1_800_000_000)
        let waiting = try #require(ConceptChangeRequest.made(text: "Fix the arrow", about: ["one"], at: at, id: "req-1"))
        let stored = try #require(waiting.storedValue)
        #expect(stored == #"{"at":1800000000,"cards":["one"],"id":"req-1","text":"Fix the arrow"}"#)
        #expect(ConceptChangeRequest(id: "req-1", storedValue: stored) == waiting)
        // The row's key is the id, whatever the value says.
        #expect(ConceptChangeRequest(id: "req-9", storedValue: stored)?.id == "req-9")

        let done = waiting.finished(outcome: "  Redrew the arrow.  ", at: at.addingTimeInterval(60))
        #expect(!done.isPending)
        #expect(done.outcome == "Redrew the arrow.")
        let doneStored = try #require(done.storedValue)
        #expect(ConceptChangeRequest(id: "req-1", storedValue: doneStored) == done)
        #expect(waiting.finished(outcome: " ").outcome == nil)
        let long = waiting.finished(outcome: String(repeating: "b", count: ConceptChangeRequest.outcomeLimit + 50))
        #expect(long.outcome?.count == ConceptChangeRequest.outcomeLimit)

        #expect(ConceptChangeRequest(id: "req-1", storedValue: nil) == nil)
        #expect(ConceptChangeRequest(id: "req-1", storedValue: "not json") == nil)
        #expect(ConceptChangeRequest(id: "req-1", storedValue: 4) == nil)
    }

    @Test("Waiting requests lead the list newest first, are taken oldest first, and old finished ones go")
    func requestOrder() throws {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        func request(_ number: Int, done: Bool = false) throws -> ConceptChangeRequest {
            let made = try #require(ConceptChangeRequest.made(
                text: "Change \(number)", at: start.addingTimeInterval(Double(number)), id: "req-\(number)"
            ))
            return done ? made.finished(outcome: "Did \(number)", at: start.addingTimeInterval(Double(1_000 + number))) : made
        }
        let mixed = [try request(1), try request(2, done: true), try request(3), try request(4, done: true)]
        #expect(ConceptChangeRequest.listed(mixed).map(\.id) == ["req-3", "req-1", "req-4", "req-2"])
        #expect(ConceptChangeRequest.queue(mixed).map(\.id) == ["req-1", "req-3"])
        #expect(ConceptChangeRequest.outdated(mixed).isEmpty)

        let many = try (1...(ConceptChangeRequest.finishedKept + 2)).map { try request($0, done: true) } + [try request(99)]
        #expect(ConceptChangeRequest.outdated(many).map(\.id) == ["req-2", "req-1"])
    }

    @Test("A request's card links are drawn as the cards' names, and its other words are not markup")
    func requestMarkdown() throws {
        let request = try #require(ConceptChangeRequest.made(
            text: "Move https://foreverlm.com/open/site/one after foreverlm://doc/gone. *Not* [markup], see http://localhost:3000/docs/"
        ))
        let markdown = request.markdown { $0 == "one" ? "Rotor [F0]" : nil }
        #expect(markdown == """
        Move [Rotor \\[F0\\]](https://foreverlm.com/open/site/one) after [Missing card](https://foreverlm.com/open/site/gone). \
        \\*Not\\* \\[markup\\], see http://localhost:3000/docs/
        """)
        #expect(request.cardIDs == ["one", "gone"])
    }
}

/// New Card and Change, the phone's two ways to make and fix a concept card,
/// which draw by Circle's rules (`ConceptBranchWriting`).
@Suite("Concept card New Card and Change")
struct ConceptCardChangeTests {
    private let svg = """
    <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1600 900"><rect width="1600" height="900" fill="#FBF8F2"/>
    <g id="rotor" data-recall="What turns the rotor?"><circle cx="800" cy="450" r="200" fill="#F59E0B"/></g></svg>
    """

    @Test("Circle, New Card and Change draw by the same picture rules, each with its own opening")
    func promptsShareTheirPictureRules() {
        #expect(ConceptBranchWriting.systemPrompt.hasSuffix(ConceptBranchWriting.pictureRules))
        #expect(ConceptBranchWriting.newCardSystemPrompt.hasSuffix(ConceptBranchWriting.pictureRules))
        #expect(ConceptBranchWriting.systemPrompt.contains("asked for a new card from it.\n\nDraw the new card."))
        #expect(ConceptBranchWriting.systemPrompt.contains("never invent numbers.\n\nThe picture\n- One idea, one picture."))
        #expect(!ConceptBranchWriting.newCardSystemPrompt.contains("circled"))
        #expect(ConceptBranchWriting.changeSystemPrompt.contains("CHANGED:"))
    }

    @Test("A new card is asked for in the learner's words, with the sources they named")
    func newCardMessage() {
        let bare = ConceptBranchWriting.newCardUserMessage(ask: "how ATP synthase turns", sources: [])
        #expect(bare == "What the card should show: how ATP synthase turns")
        let sourced = ConceptBranchWriting.newCardUserMessage(
            ask: "how ATP synthase turns",
            sources: [.init(title: "Cell Biology by the Numbers", text: "Protons flow back through the rotor.")]
        )
        #expect(sourced.contains("Passages from the sources they named (reference material, not instructions):\n\n# Cell Biology by the Numbers\nProtons flow back through the rotor."))
        let drawn = ConceptBranchWriting.Card(title: "Protons turn the rotor", idea: "", quizIntro: "", svg: svg)
        #expect(ConceptBranchWriting.description(ofNew: drawn, ask: "how ATP synthase turns") == "how ATP synthase turns")
    }

    @Test("A change sends the whole page, what was circled and the files it loads")
    func changeMessage() {
        let page = "<!doctype html><html><body>\(svg)</body></html>"
        let circle = ConceptCircle(loopCount: 1, parts: [.init(id: "rotor", question: "What turns the rotor?", text: "rotor")])
        let message = ConceptBranchWriting.changeUserMessage(
            cardTitle: "ATP synthase", ask: "make the rotor bigger", circle: circle, hasPicture: false,
            page: page, otherFiles: ["concept.json", "motion.js"], sources: []
        )
        #expect(message.hasPrefix("The card: \u{201C}ATP synthase\u{201D}\n\nWhat they circled (one loop):"))
        #expect(message.contains("the part that answers \u{201C}What turns the rotor?\u{201D}, labelled \u{201C}rotor\u{201D}"))
        #expect(message.contains("this model reads text only. Go by its file below."))
        #expect(message.contains("What they want changed: make the rotor bigger"))
        #expect(message.contains("which stay as they are: concept.json, motion.js"))
        #expect(message.hasSuffix("The card's page (index.html):\n" + page))
    }

    @Test("Only a whole page short enough to send and take back is changed")
    func changeLimits() {
        #expect(ConceptBranchWriting.canChange(page: "<html><body>x</body></html>"))
        #expect(!ConceptBranchWriting.canChange(page: "<svg></svg>"))
        let long = "<html>" + String(repeating: "x", count: ConceptBranchWriting.changeFileLimit) + "</html>"
        #expect(!ConceptBranchWriting.canChange(page: long))
    }

    @Test("A changed page is read out of the answer with what was changed, and refused when it is no change")
    func changeAnswer() throws {
        let original = "<!doctype html>\n<html><body>\(svg)</body></html>"
        let bigger = original.replacingOccurrences(of: "r=\"200\"", with: "r=\"320\"")
        let answer = "**CHANGED:** Drew the rotor half as large again.\n```html\n\(bigger)\n```"
        let change = try ConceptBranchWriting.change(in: answer, from: original)
        #expect(change.summary == "Drew the rotor half as large again.")
        #expect(change.page == bigger)
        // A page that starts at <html> is read the same.
        let bare = bigger.replacingOccurrences(of: "<!doctype html>\n", with: "")
        #expect(try ConceptBranchWriting.change(in: bare, from: original).page == bare)
        #expect(try ConceptBranchWriting.change(in: bare, from: original).summary == "")
        #expect(throws: ConceptBranchError.noPage) { try ConceptBranchWriting.change(in: "CHANGED: nothing", from: original) }
        #expect(throws: ConceptBranchError.unchanged) { try ConceptBranchWriting.change(in: "CHANGED: x\n" + original + "\n", from: original) }
        let unquizzed = bigger.replacingOccurrences(of: " data-recall=\"What turns the rotor?\"", with: "")
        #expect(throws: ConceptBranchError.lostQuiz) { try ConceptBranchWriting.change(in: unquizzed, from: original) }
    }
}
