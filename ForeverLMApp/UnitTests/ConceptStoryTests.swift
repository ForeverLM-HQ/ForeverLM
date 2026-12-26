import Foundation
import Testing
@testable import ForeverLM

/// A story made of cards (`story.json`): where each card stands, the way through it, the checks
/// before it is saved, and the changes an assistant makes to it.
@Suite("Stories made of cards")
struct ConceptStoryTests {
    private static let json = """
    {
     "title": "Two chapters", "chapters": true, "ground": "#0e3690",
     "sources": {"ch1": {"id": "src_1", "name": "chapter 1"}},
     "drawings": ["drawings.js"],
     "codes": {"ep": "two", "old1": "one-b"},
     "kept": {"by": "a newer version"},
     "cards": [
      {"id": "one", "title": "Chapter 1", "label": "1 First", "words": ["One.", "Two."], "drawing": "gear", "source": "ch1?page=3", "rows": [
       {"id": "one-story", "name": "The story", "cards": [
        {"id": "one-a", "title": "A", "heading": "Part 1", "words": ["A."], "drawing": "gear"},
        {"id": "one-b", "title": "B", "heading": "Part 1", "words": ["B1.", "B2."], "drawing": "gear", "rows": [
         {"id": "why", "name": "Why", "cards": [{"id": "why-1", "title": "Why 1", "words": ["W."], "drawing": "gear"}]},
         {"id": "figures", "name": "Figures", "cards": [{"id": "fig-1", "title": "Figure", "words": ["F."], "image": "fig.jpg", "views": [[0, 0, 10, 10]]}, {"id": "fig-2", "title": "Figure 2", "words": ["F."], "image": "fig.jpg"}]}
        ]},
        {"id": "one-c", "title": "C", "heading": "Part 2", "words": ["C."], "drawing": "gear", "added": true}
       ]}
      ]},
      {"id": "two", "title": "Epilogue", "words": ["End."], "drawing": "gear", "rows": [
       {"id": "two-story", "cards": [{"id": "two-a", "title": "Last", "words": ["Z."], "drawing": "gear"}]}
      ]}
     ]
    }
    """

    private static func map() throws -> ConceptStoryMap { ConceptStoryMap(try ConceptStory.decoded(Data(json.utf8))) }

    @Test("A web page with its own cards is known as a deck, by its word or by its kit's parts")
    func decks() {
        #expect(ConceptDeck.isDeck(html: #"<head><meta name="foreverlm-keys" content="arrows"></head>"#))
        #expect(ConceptDeck.isDeck(html: #"<div id="tree"></div><button id="map-open">Map</button><button id="next">Next</button>"#))
        #expect(!ConceptDeck.isDeck(html: #"<meta name="viewport" content="width=device-width"><button id="next">Next</button> arrows"#))
    }

    @Test("Every card has a code, and is found by its id, its code or a code it had before")
    func codes() throws {
        let map = try Self.map()
        #expect(map.order == ["one", "one-a", "one-b", "why-1", "fig-1", "fig-2", "one-c", "two", "two-a"])
        #expect(["one", "one-b", "why-1", "fig-2", "two-a"].map { map[$0]?.code } == ["1", "1.2", "1.2a1", "1.2b2", "2.1"])
        #expect(map.card(named: "1.2b2") == "fig-2")
        #expect(map.card(named: "old1") == "one-b")
        #expect(map.card(named: "one-c") == "one-c")
        #expect(map.card(named: "9.9") == nil)
    }

    @Test("Over a card stand the top row, each row on the way down, and the rows under it")
    func levels() throws {
        let map = try Self.map()
        let levels = map.levels(of: "one-b")
        #expect(levels.map(\.id) == ["", "one", "one-b"])
        #expect(levels.map(\.chosen) == ["one", "one-b", nil])
        #expect(levels.map(\.holdsOpen) == [false, true, false])
        #expect(levels[2].rows.map(\.id) == ["why", "figures"])
        #expect(map.levels(of: "one-c").count == 2)
        #expect(ConceptStoryMap.groups(levels[1].rows[0].cards).map(\.heading) == ["Part 1", "Part 2"])
        #expect(map.heading(of: "fig-1") == "Part 1")
        #expect(map.heading(of: "one") == nil)
    }

    @Test("Next goes through the words, into a chapter, along its row and on to the next chapter; a deeper row leads back up")
    func next() throws {
        let map = try Self.map()
        #expect(map.next(from: "one", words: 0) == .init(title: "Next", step: .words(1)))
        #expect(map.next(from: "one", words: 1) == .init(title: "Start", step: .card("one-a", atEnd: false)))
        #expect(map.next(from: "one-b", words: 1) == .init(title: "Next", step: .card("one-c", atEnd: false)))
        #expect(map.next(from: "one-c", words: 0) == .init(title: "Next Chapter", step: .card("two", atEnd: false)))
        #expect(map.next(from: "why-1", words: 0) == .init(title: "Back Up", step: .card("one-b", atEnd: false)))
        #expect(map.next(from: "two-a", words: 0) == .init(title: "Start Again", step: .card("one", atEnd: false)))
        #expect(map.last == "two-a")
        #expect(map.back(from: "one", words: 0) == nil)
        #expect(map.back(from: "one-c", words: 0) == .init(title: "Back", step: .card("one-b", atEnd: true)))
        #expect(map.back(from: "why-1", words: 0) == .init(title: "Up", step: .card("one-b", atEnd: false)))

        var plain = map.story
        plain.chapters = nil
        let row = ConceptStoryMap(plain)
        #expect(row.next(from: "one", words: 1) == .init(title: "Next", step: .card("two", atEnd: false)))
        #expect(row.next(from: "one-c", words: 0) == .init(title: "Back Up", step: .card("one", atEnd: false)))
        #expect(row.last == "two")
    }

    @Test("A card's source opens at its page")
    func sources() throws {
        let map = try Self.map()
        let card = try #require(map["one"]?.card)
        #expect(map.links(of: card).map(\.url.absoluteString) == ["https://foreverlm.com/open/source/src_1?page=3"])
        #expect(ConceptStoryMap.sourcePlace("ch1?q=what a cell is")?.query?.value == "what a cell is")
        #expect(ConceptStoryMap.sourcePlace("ch1?where=3") == nil)
    }

    @Test("A story is checked before it is saved, and each fault names its card")
    func problems() throws {
        let story = try Self.map().story
        let files: Set<String> = ["drawings.js", "fig.jpg"]
        #expect(story.problems(files: files, scripts: ["drawings.js": "const DRAWINGS={gear:t=>''}"]) == [])
        #expect(story.problems(files: ["drawings.js"], scripts: ["drawings.js": "gear"]).contains { $0.contains("fig.jpg") })
        var broken = story
        broken.cards[1].id = "one"
        broken.cards[1].words = []
        broken.cards[1].drawing = nil
        broken.cards[0].source = "ch9?page=1"
        let problems = broken.problems(files: files, scripts: ["drawings.js": "gear"])
        #expect(problems.contains("card one: two cards have this id"))
        #expect(problems.contains { $0.contains("words holds one or more") })
        #expect(problems.contains { $0.contains("no picture") })
        #expect(problems.contains { $0.contains("ch9 is not in sources") })
        #expect(problems.contains { $0.contains("codes: ep") })
    }

    // MARK: Changes

    private static func applied(_ changes: [[String: Any]]) throws -> (map: ConceptStoryMap, object: [String: Any]) {
        let result = try ConceptStoryEdit.apply(changes, to: ConceptStoryEdit.object(from: Data(json.utf8)))
        return (ConceptStoryMap(try ConceptStory.decoded(ConceptStoryEdit.data(result.story))), result.story)
    }

    @Test("Cards and rows are changed, added, moved and removed, and what the app does not know stays")
    func changes() throws {
        let (map, object) = try Self.applied([
            ["action": "change_card", "id": "one-a", "set": ["title": "A new title", "heading": NSNull()]],
            ["action": "add_cards", "after": "one-a", "cards": [["title": "What a cell is", "words": ["New."], "drawing": "gear"]]],
            ["action": "move_cards", "ids": ["why-1"], "row": "two-story", "first": true],
            ["action": "add_row", "under": "one-c", "row": ["name": "How we know", "cards": [["title": "What a cell is", "words": ["X."], "drawing": "gear"]]]],
            ["action": "remove_cards", "ids": ["fig-1"]],
            ["action": "change_story", "set": ["title": "New name"]],
        ])
        #expect(map.story.title == "New name")
        #expect(map["one-a"]?.card.title == "A new title")
        #expect(map["one-a"]?.card.heading == nil)
        #expect(map["one-a"]?.row == ["one-a", "what-a-cell-is", "one-b", "one-c"])
        #expect(map["why-1"]?.row == ["why-1", "two-a"])
        // The row its only card left is gone.
        #expect(map.rows(under: "one-b").map(\.id) == ["figures"])
        #expect(map["what-a-cell-is-2"]?.parent == "one-c")
        #expect(map["fig-1"] == nil)
        #expect((object["kept"] as? [String: String])?["by"] == "a newer version")
    }

    @Test("Rows are renamed, put in another order, moved under another card and removed with their cards")
    func rows() throws {
        let (map, _) = try Self.applied([
            ["action": "change_row", "id": "figures", "first": true, "name": "The figures"],
            ["action": "change_row", "id": "why", "under": "two-a"],
        ])
        #expect(map.rows(under: "one-b").map(\.name) == ["The figures"])
        #expect(map["why-1"]?.code == "2.1a1")
        #expect(try Self.applied([["action": "remove_row", "id": "one-story"]]).map.order == ["one", "two", "two-a"])
    }

    @Test("A change that cannot be made says why, and none is made")
    func refusals() throws {
        func failure(_ change: [String: Any]) -> String? {
            do { _ = try Self.applied([change]); return nil } catch { return error.localizedDescription }
        }
        #expect(failure(["action": "move_cards", "ids": ["one-b"], "row": "why"])?.contains("under itself") == true)
        #expect(failure(["action": "change_row", "id": "one-story", "under": "why-1"])?.contains("one of its own cards") == true)
        #expect(failure(["action": "change_card", "id": "nope", "set": ["title": "x"]])?.contains("no card nope") == true)
        #expect(failure(["action": "change_card", "id": "one", "set": ["rows": []]])?.contains("rows cannot be set") == true)
        #expect(failure(["action": "add_cards", "row": "why", "cards": [["id": "one", "title": "x", "words": ["x"]]]])?.contains("already a card") == true)
        #expect(failure(["action": "remove_cards", "ids": ["one", "two"]])?.contains("top row") == true)
        #expect(failure(["action": "fly"])?.contains("action is one of") == true)
    }
}
