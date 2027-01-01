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

    @Test("A deck's sections: its names, else each slide on the first level that holds others, under a book's first slide too")
    func sections() {
        func read(_ deck: LibraryDeck) -> [String] {
            LibraryDeck.sections(deck.entries, names: deck.names).map { "\($0.id) \($0.name ?? "-") \($0.range.lowerBound)-\($0.range.upperBound)" }
        }
        var flat = deck([("a", 0), ("b", 1), ("c", 0), ("d", 0), ("e", 1)])
        #expect(read(flat) == ["a - 0-2", "d - 3-5"])
        #expect(read(deck([("book", 0), ("a", 1), ("b", 2), ("c", 1)])) == ["a - 1-3"])
        #expect(read(deck([("a", 0), ("b", 0)])).isEmpty)
        flat.names = ["a": "One", "c": "Two"]
        #expect(read(flat) == ["a One 0-2", "c Two 2-5"])
    }

    @Test("A section keeps its name when its first slide is taken out or moved away, and the name goes along with a section of one")
    func sectionNames() {
        var before = deck([("a", 0), ("b", 0), ("c", 0), ("d", 0)])
        before.names = ["b": "Two", "d": "Three"]
        var removed = before
        removed.remove(["b"])
        #expect(removed.names == ["c": "Two", "d": "Three"])
        var below = before
        below.insert([.init("b")], at: .after("c"))
        #expect(below.names == ["c": "Two", "d": "Three"])
        var above = before
        above.insert([.init("b")], at: .before("a"))
        #expect(above.names == ["c": "Two", "d": "Three"])
        var alone = before
        alone.insert([.init("d")], at: .before("a"))
        #expect(alone.names == ["b": "Two", "d": "Three"])
        // One dropped right below its first slide comes into it.
        var joined = before
        joined.insert([.init("a")], at: .after("b"))
        #expect(joined.names == before.names)
        removed.putBack("b", from: before)
        #expect(removed.names == before.names)
        // A whole section moved keeps it.
        var whole = before
        whole.insert([.init("b"), .init("c")], at: .after("d"))
        #expect(whole.names == before.names)
    }

    @Test("The names of runs are kept with the slides that begin them, and go with them")
    func names() {
        var made = deck([("a", 0), ("b", 1)])
        #expect(!LibraryDecks.rowValue(made).contains("names"))
        made.names = ["b": "Why it matters", "gone": "Nothing"]
        #expect(LibraryDecks.deck(id: "deck-1", rowValue: LibraryDecks.rowValue(made))?.names == ["b": "Why it matters"])
    }

    // MARK: Sets of cards that became decks

    @Test("An old set's row is no deck, and a link to it or to one of its cards finds the deck and the slide")
    func moves() {
        let rows: [String: Any] = [
            LibraryDecks.key(deckID: "deck-1"): LibraryDecks.rowValue(deck([("a", 0)])),
            LibraryDecks.key(deckID: StoryMoves.idPrefix + "old-set"): #"{"deck":"deck-1","slides":{"c1":"A"}}"#,
            LibraryDecks.key(deckID: StoryMoves.idPrefix + "broken"): "not json",
        ]
        #expect(LibraryDecks(rows: rows).all.map(\.id) == ["deck-1"])
        let moves = StoryMoves(rows: rows)
        #expect(moves.moves.count == 1)
        #expect(moves.place(of: "OLD-SET", part: "c1")?.slideID == "a")
        #expect(moves.place(of: "old-set", part: "gone")?.deckID == "deck-1")
        #expect(moves.place(of: "old-set", part: "gone")?.slideID == nil)
        #expect(moves.place(of: "deck-1") == nil)
    }

    // MARK: Speaker notes

    @Test("A slide's notes are no deck, are read by its id in any case, and empty ones are none")
    func notes() {
        let rows: [String: Any] = [
            LibraryDecks.key(deckID: "deck-1"): LibraryDecks.rowValue(deck([("a", 0)])),
            LibraryDecks.key(deckID: SlideNotes.rowID("A")): "Say this.\r\n\r\nThen this.\n",
            LibraryDecks.key(deckID: SlideNotes.rowID("b")): " \n ",
        ]
        #expect(LibraryDecks(rows: rows).all.map(\.id) == ["deck-1"])
        #expect(SlideTalks(rows: rows).addresses.isEmpty)
        let notes = SlideNotes(rows: rows)
        #expect(notes.texts == ["a": "Say this.\n\nThen this."])
        #expect(notes.text(of: "A") == notes.text(of: "a") && notes.text(of: "b") == nil)
        #expect(notes.text(ofCard: KnowledgeMap.slideRef("A")) == notes.text(of: "a"))
        #expect(notes.text(ofCard: "doc:a") == notes.text(of: "a") && notes.text(ofCard: "source:a") == nil)
        #expect(notes.setting("  ", for: "A").texts.isEmpty)
        #expect(SlideNotes.cleaned(String(repeating: "x", count: SlideNotes.mostLetters + 5))?.count == SlideNotes.mostLetters)
    }

    // MARK: The talk slides are from

    @Test("A talk's row is no deck, holds for a deck and a slide alike, and a slide without its own goes by its deck's")
    func talks() {
        let web = "https://www.youtube.com/watch?v=abcdefghijk"
        let rows: [String: Any] = [
            LibraryDecks.key(deckID: "deck-1"): LibraryDecks.rowValue(deck([("a", 0)])),
            LibraryDecks.key(deckID: SlideTalks.rowID("deck-1")): "foreverlm://source/src_1?t=90",
            LibraryDecks.key(deckID: SlideTalks.rowID("B")): web,
        ]
        #expect(LibraryDecks(rows: rows).all.map(\.id) == ["deck-1"])
        let talks = SlideTalks(rows: rows)
        #expect(talks.addresses.count == 2)
        #expect(talks.url(of: "deck-1").flatMap(SlideTalks.sourceID) == "src_1")
        #expect(talks.url(ofSlide: "a", inDeck: "deck-1") == talks.url(of: "deck-1"))
        #expect(talks.url(ofSlide: "b", inDeck: "deck-1")?.absoluteString == web)
        #expect(talks.setting(nil, for: "b").url(ofSlide: "b", inDeck: "deck-1") == talks.url(of: "deck-1"))
        #expect(SlideTalks.address(ofSource: "src_1", seconds: 90.4) == "foreverlm://source/src_1?t=90")
        #expect(SlideTalks.address(ofSource: "src_1") == "foreverlm://source/src_1")
        #expect(SlideTalks.webAddress(web) == web)
        #expect(SlideTalks.webAddress("mitochondria") == nil && SlideTalks.webAddress("file:///tmp/a.b") == nil)
    }

    @Test("A deck with a book's title is that book's; one that only holds the title, or fits two books, is none")
    func book() {
        let titles = ["1": "Cell Physics", "2": "Principles of Cell Physics", "3": "The Turtle\u{2019}s Shell", "4": "Energy", "5": "Energy"]
        #expect(deck([], name: "Cell Physics").bookID(titles: titles) == "1")
        #expect(deck([], name: "principles of cell physics ").bookID(titles: titles) == "2")
        #expect(deck([], name: "The Turtle's Shell").bookID(titles: titles) == "3")
        #expect(deck([], name: "Cell Physics 4").bookID(titles: titles) == nil)
        #expect(deck([], name: "Energy").bookID(titles: titles) == nil)
        #expect(deck([], name: "").bookID(titles: ["6": ""]) == nil)
    }

    // MARK: Concept cards into decks

    private func card(_ id: String, source: String? = nil, at: Double = 0) -> ConceptDeckMove.Card {
        .init(id: id, title: id, source: source, createdAt: Date(timeIntervalSince1970: at))
    }

    private func moved(
        _ sets: [ConceptSet], _ cards: [ConceptDeckMove.Card],
        after earlier: (decks: LibraryDecks, moved: ConceptDeckMove.Moved) = (LibraryDecks(), .init())
    ) -> (decks: LibraryDecks, moved: ConceptDeckMove.Moved) {
        let made = ConceptDeckMove.decks(
            sets: sets, cards: cards, moved: earlier.moved, decks: earlier.decks,
            sourceTitle: { "About " + $0 }, now: Date(timeIntervalSince1970: 9)
        )
        return (made.changed.reduce(earlier.decks) { $0.setting($1, for: $1.id) }, made.moved)
    }

    @Test("A web becomes a deck: each set under the card it opens from, once, with its name; other cards by source")
    func conceptWeb() {
        let sets = [
            ConceptSet(id: "set-top", name: "Aging", cardIDs: ["A", "b"], position: 1),
            ConceptSet(id: "set-x", name: "Causes", cardIDs: ["c", "d"], position: 2, opensFrom: ["a", "b"]),
            ConceptSet(id: "set-y", name: "Tests", cardIDs: ["e"], position: 3, opensFrom: ["a"]),
        ]
        let cards = [card("A", at: 3), card("b", at: 7), card("c"), card("d"), card("e"), card("f", source: "s"), card("g"), card("h", source: "s")]
        let first = moved(sets, cards)
        let web = first.decks.deck("deck-set-top")
        #expect(outline(web) == "a >c >d >e b")
        #expect(web?.name == "Aging")
        #expect(web?.names == ["c": "Causes", "e": "Tests"])
        #expect(web?.createdAt == Date(timeIntervalSince1970: 7))
        let single = first.decks.deck(ConceptDeckMove.singleDeckID)
        #expect(outline(single) == "f h g")
        #expect(single?.names == ["f": "About s"])
        #expect(first.moved.sets.count + first.moved.single.count == cards.count)
        #expect(first.decks.all.count == 2)
        // Nothing left to do, and the row that says so is no deck.
        let again = moved(sets, cards, after: first)
        #expect(again.decks == first.decks && again.moved == first.moved)
        #expect(ConceptDeckMove.Moved(rowValue: first.moved.rowValue) == first.moved)
        #expect(LibraryDecks(rows: [ConceptDeckMove.Moved.key: first.moved.rowValue]).all.isEmpty)
    }

    @Test("What the learner did to a deck stays; a card made since goes in beside its own, also one that was on its own")
    func conceptCardsLater() {
        var sets = [ConceptSet(id: "set-t", name: "T", cardIDs: ["a", "b"], position: 1)]
        var state = moved(sets, [card("a"), card("b"), card("x")])
        var changed = state.decks.deck("deck-set-t")
        changed?.remove(["b"])
        changed?.name = "Mine"
        state.decks = state.decks.setting(changed, for: "deck-set-t")
        sets[0].cardIDs = ["a", "x", "b", "c"]
        let later = moved(sets, [card("a"), card("b"), card("c"), card("x")], after: state)
        #expect(outline(later.decks.deck("deck-set-t")) == "a x c")
        #expect(later.decks.deck("deck-set-t")?.name == "Mine")
        #expect(later.decks.deck(ConceptDeckMove.singleDeckID)?.entries.isEmpty == true)
        // A deck deleted forever does not come back, and nothing new goes into one in Trash.
        let gone = moved(sets, [card("a"), card("b"), card("c"), card("x")], after: (later.decks.setting(nil, for: "deck-set-t"), later.moved))
        #expect(gone.decks.deck("deck-set-t") == nil)
        var trashed = later.decks.deck("deck-set-t")
        trashed?.trashedAt = Date(timeIntervalSince1970: 1)
        sets[0].cardIDs.append("n")
        let new = moved(sets, [card("a"), card("b"), card("c"), card("x"), card("n")], after: (later.decks.setting(trashed, for: "deck-set-t"), later.moved))
        #expect(new.decks.deck("deck-set-t") == trashed)
        #expect(outline(new.decks.deck("deck-set-t-2")) == "n")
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

    @Test("A slide put back is where it was, with what was under it; in a deck changed since, after the slide it followed")
    func putBack() {
        let before = deck([("a", 0), ("b", 1), ("c", 2), ("d", 1), ("e", 0)])
        for id in ["a", "b", "c", "d", "e"] {
            var book = before
            book.remove([id])
            book.putBack(id, from: before)
            #expect(book.entries == before.entries)
        }
        var changed = before
        changed.remove(["d"])
        changed.insert([.init("x")], at: .under("c"))
        changed.putBack("d", from: before)
        #expect(outline(changed) == "a >b >>c >>>x >d e")
        // Already there: nothing moves.
        changed.putBack("d", from: before)
        #expect(outline(changed) == "a >b >>c >>>x >d e")
    }

    @Test("Undo puts a removed slide back, one at a time, and Redo takes it out again")
    @MainActor
    func undoRemove() throws {
        let suite = "LibraryDecksTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
        defer {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: root)
        }
        PageSpaceRows.$overrideDefaults.withValue(.init(defaults: defaults)) {
            let vm = StudioViewModel(storageService: StorageService(storeRoot: root), observeCloudKitChanges: false)
            let id = vm.createLibraryDeck(named: "Book", entries: [.init("a"), .init("b", level: 1), .init("c")]).id
            let undo = UndoManager()
            undo.groupsByEvent = false
            @MainActor func remove(_ slide: String) {
                undo.beginUndoGrouping()
                vm.removeSlide(slide, fromDeck: id, undo: undo, in: nil)
                undo.endUndoGrouping()
            }
            func stored() -> String { outline(LibraryDeckRows.read().deck(id)) }
            remove("a")
            remove("c")
            #expect(stored() == "b")
            undo.undo()
            #expect(stored() == "b c")
            undo.undo()
            #expect(stored() == "a >b c" && !undo.canUndo)
            undo.redo()
            #expect(stored() == "b c")
            undo.undo()
            #expect(stored() == "a >b c")
        }
    }

    @Test("Several slides are taken with what is under each, once, and put anywhere together")
    func several() {
        let book = deck([("a", 0), ("b", 1), ("c", 2), ("d", 1), ("e", 0), ("f", 0)])
        #expect(outline(book.block(ofAll: ["b", "c", "e"])) == "b >c e")
        #expect(outline(book.block(ofAll: ["a", "d", "f"])) == "a >b >>c >d f")
        #expect(book.block(ofAll: ["gone"]).isEmpty)
        for place in [LibraryDeck.Place.before("a"), .after("f"), .under("f"), .end, book.top(under: "a", besides: ["b", "e"])] {
            var moved = book
            let put = moved.insert(moved.block(ofAll: ["b", "e"]), at: place)
            #expect(put)
            #expect(Set(moved.slideIDs) == Set(book.slideIDs) && moved.entries.count == 6, "\(place)")
        }
        // At the foot of an open slide: before the first of its own that stays.
        #expect(book.top(under: "a") == .before("b"))
        #expect(book.top(under: "a", besides: ["b"]) == .before("d"))
        #expect(book.top(under: "e") == .under("e"))
    }

    @Test("Undo takes a moved slide back, and Redo moves it again")
    @MainActor
    func undoMove() throws {
        let suite = "LibraryDecksTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
        defer {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: root)
        }
        PageSpaceRows.$overrideDefaults.withValue(.init(defaults: defaults)) {
            let vm = StudioViewModel(storageService: StorageService(storeRoot: root), observeCloudKitChanges: false)
            let id = vm.createLibraryDeck(named: "Book", entries: [.init("a"), .init("b", level: 1), .init("c")]).id
            let undo = UndoManager()
            undo.groupsByEvent = false
            func stored() -> String { outline(LibraryDeckRows.read().deck(id)) }
            undo.beginUndoGrouping()
            vm.editDeck(id, "Move Slide", undo: undo, in: nil) { $0.insert($0.block(of: "a"), at: .after("c")) }
            undo.endUndoGrouping()
            #expect(stored() == "c a >b")
            undo.undo()
            #expect(stored() == "a >b c" && !undo.canUndo)
            undo.redo()
            #expect(stored() == "c a >b")
            undo.undo()
            #expect(stored() == "a >b c")

            // Changed by an assistant meanwhile: Undo leaves that alone.
            undo.beginUndoGrouping()
            vm.editDeck(id, "Remove Slides", undo: undo, in: nil) { $0.remove(["a", "c"]) }
            undo.endUndoGrouping()
            #expect(stored() == "b")
            vm.updateLibraryDeck(id) { $0.insert([.init("x")], at: .end) }
            undo.undo()
            #expect(stored() == "b x")
            // More slides than a deck holds: nothing is written.
            let many = (0...LibraryDecks.slideLimit).map { LibraryDeck.Entry("s\($0)") }
            #expect(!vm.editDeck(id, "Paste", undo: undo, in: nil) { $0.insert(many, at: .end) })
            #expect(stored() == "b x")
        }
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
