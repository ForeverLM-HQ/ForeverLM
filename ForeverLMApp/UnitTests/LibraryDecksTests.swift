import Foundation
import Testing
@testable import ForeverLM

/// Decks in the Space: a book's slides as one item, in order and nested, each
/// deck a synced row of its own (product owner, 2026-12-30).
@Suite("Decks in the Space")
struct LibraryDecksTests {
    private func deck(_ entries: [(String, Int)], name: String = "A Book", trashed: Double? = nil) -> LibraryDeck {
        LibraryDeck(
            id: "deck-1", name: name,
            createdAt: Date(timeIntervalSince1970: 100), updatedAt: Date(timeIntervalSince1970: 200),
            trashedAt: trashed.map { Date(timeIntervalSince1970: $0) },
            entries: entries.map { .init($0.0, level: $0.1) }
        )
    }

    private func outline(_ deck: LibraryDeck?) -> String {
        outline(deck?.entries ?? [])
    }

    private func outline(_ entries: [LibraryDeck.Entry]) -> String {
        entries.map { String(repeating: ">", count: $0.level) + $0.slideID }.joined(separator: " ")
    }

    @Test("A deck's row round-trips, with its order and nesting; one that does not read is no deck")
    func row() {
        let made = deck([("a", 0), ("b", 1), ("c", 2), ("d", 0)], trashed: 300)
        let value = LibraryDecks.rowValue(made)
        #expect(value.contains(#"["a",">b",">>c","d"]"#))
        #expect(LibraryDecks.deck(id: "deck-1", rowValue: value) == made)
        #expect(LibraryDecks.deck(id: "deck-1", rowValue: "not json") == nil)
        #expect(LibraryDecks(rows: [LibraryDecks.key(deckID: "deck-1"): value, "map.layout.x": value]).all == [made])
    }

    @Test("Each slide is in a deck once, and none is more than one level under the slide before it")
    func settled() {
        #expect(outline(deck([("A", 3), ("b", 4), ("a", 0), ("c", 1)])) == "a >b >c")
    }

    @Test("Slides go in at the end, under a slide or beside it, and one already there moves with its own nesting")
    func insert() {
        var book = deck([("a", 0), ("b", 1), ("c", 0)])
        let addedEnd = book.insert([.init("d"), .init("e", level: 1)], at: .end)
        #expect(addedEnd)
        #expect(outline(book) == "a >b c d >e")
        let addedUnder = book.insert([.init("f")], at: .under("a"))
        #expect(addedUnder)
        #expect(outline(book) == "a >b >f c d >e")
        let moved = book.insert(book.block(of: "d"), at: .before("a"))
        #expect(moved)
        #expect(outline(book) == "d >e a >b >f c")
        let nowhere = book.insert([.init("g")], at: .under("gone"))
        #expect(!nowhere)
        let intoItself = book.insert(book.block(of: "a"), at: .under("b"))
        #expect(!intoItself)
        #expect(outline(book) == "d >e a >b >f c")
    }

    @Test("A slide moves with everything under it, one step at a time")
    func steps() {
        let book = deck([("a", 0), ("b", 1), ("c", 1), ("d", 0), ("e", 1)])
        #expect(outline(book.moved("d", .up)) == "d >e a >b >c")
        #expect(outline(book.moved("a", .down)) == "d >e a >b >c")
        #expect(outline(book.moved("d", .deeper)) == "a >b >c >d >>e")
        #expect(outline(book.moved("b", .out)) == "a >c b d >e")
        #expect(outline(book.moved("c", .up)) == "a >c >b d >e")
        #expect(book.moved("b", .up) == nil)
        #expect(book.moved("c", .down) == nil)
        #expect(book.moved("a", .deeper) == nil)
        #expect(book.moved("a", .out) == nil)
        for slide in book.slideIDs + ["gone"] {
            for step in [LibraryDeck.Step.up, .down, .deeper, .out] {
                #expect(book.canMove(slide, step) == (book.moved(slide, step) != nil))
            }
        }
    }

    @Test("What was under a slide taken out, or not here, moves up a level")
    func remove() {
        var book = deck([("a", 0), ("b", 1), ("c", 2), ("d", 1), ("e", 0)])
        #expect(outline(book.entries { $0 != "b" }) == "a >c >d e")
        #expect(outline(book.entries { $0 != "a" }) == "b >c d e")
        book.remove(["b"])
        #expect(outline(book) == "a >c >d e")
        book.remove(["a"], withUnder: true)
        #expect(outline(book) == "e")
    }

    @Test("A canvas's slides become a deck in their order; a top slide takes only what is under it")
    func fromCanvas() {
        let order: [KnowledgeMapSlides.Place] = [
            ("slide:a", 1), ("slide:a1", 2), ("source:x", 2), ("slide:a2", 3), ("slide:b", 1), ("slide:b1", 2),
        ].map { .init(ref: $0.0, level: $0.1, isHidden: false) }
        #expect(outline(LibraryDecks.entries(from: order)) == "a >a1 >a2 b >b1")
        #expect(outline(LibraryDecks.entries(from: order, top: "slide:b")) == "b >b1")
        #expect(outline(LibraryDecks.entries(from: order, top: "slide:a1")) == "a1")
        #expect(LibraryDecks.entries(from: order, top: "slide:gone").isEmpty)
    }

    @Test("Slides waiting to be photographed go newest first, and one scrolled away leaves the line")
    @MainActor
    func newestFirst() async {
        @MainActor final class Order { var names: [String] = [] }
        let line = NewestFirstLine(limit: 1)
        let order = Order()
        let first = await line.enter()
        #expect(first)
        func waiter(_ name: String) -> Task<Void, Never> {
            Task { @MainActor in
                guard await line.enter() else { return }
                order.names.append(name)
                line.leave()
            }
        }
        var tasks: [Task<Void, Never>] = []
        for (index, name) in ["a", "b", "c"].enumerated() {
            tasks.append(waiter(name))
            while line.count < index + 1 { await Task.yield() }
        }
        tasks[1].cancel()
        await tasks[1].value
        #expect(line.count == 2)
        line.leave()
        for task in tasks { await task.value }
        #expect(order.names == ["c", "a"])
    }
}
