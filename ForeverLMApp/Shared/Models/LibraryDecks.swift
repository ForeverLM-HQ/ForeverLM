import Foundation

// MARK: - Decks of slides in the Space
//
// A book's slides belong together in one place that is not a canvas: "those
// can just be in a thing called slides; which should have that individual
// deck", "a canvas is really just to see the bigger picture and connect
// different ideas together" (product owner, 2026-12-30). A deck is the
// learner's: a name and its slides in order, each a level under the one it
// goes deeper into. The slides stay records of their own (`Slide`), so one can
// be in a deck and on a canvas at once, and neither takes it from the other.
//
// The slides of a talk or a PDF are that source's own (`SlideDeck`,
// `App/SlideDecks.swift`) and stay in the Library.

/// One deck: its id, name and dates, and its slides.
struct LibraryDeck: Identifiable, Equatable, Hashable, Sendable {
    /// A slide's place in a deck.
    struct Entry: Equatable, Hashable, Sendable {
        let slideID: String
        /// 0 for a slide under no other. Never more than one below the slide
        /// before it.
        var level: Int

        init(_ slideID: String, level: Int = 0) {
            self.slideID = slideID.lowercased()
            self.level = level
        }
    }

    let id: String
    var name: String
    let createdAt: Date
    /// When the row was last written.
    var updatedAt: Date
    /// When it went to Trash; nil while it is in use.
    var trashedAt: Date?
    /// The slides in the order they are read, each once. A slide deleted from
    /// the library, or not on this device yet, keeps its place: who draws the
    /// deck reads past it.
    private(set) var entries: [Entry]

    init(id: String, name: String, createdAt: Date, updatedAt: Date, trashedAt: Date? = nil, entries: [Entry] = []) {
        self.id = id
        self.name = name
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.trashedAt = trashedAt
        self.entries = Self.settled(entries)
    }

    var isTrashed: Bool { trashedAt != nil }
    var slideIDs: [String] { entries.map(\.slideID) }

    func index(of slideID: String) -> Int? {
        let id = slideID.lowercased()
        return entries.firstIndex { $0.slideID == id }
    }

    /// Each slide once, where it stands first, and no slide more than one
    /// level below the one before it.
    static func settled(_ entries: [Entry]) -> [Entry] {
        var seen: Set<String> = []
        var out: [Entry] = []
        for var entry in entries where !entry.slideID.isEmpty && seen.insert(entry.slideID).inserted {
            entry.level = min(max(entry.level, 0), out.last.map { $0.level + 1 } ?? 0)
            out.append(entry)
        }
        return out
    }

    // MARK: Reading the nesting

    /// The places a slide and everything under it take.
    func span(at index: Int) -> Range<Int> {
        guard entries.indices.contains(index) else { return index..<index }
        var end = index + 1
        while end < entries.count, entries[end].level > entries[index].level { end += 1 }
        return index..<end
    }

    /// The slide a slide is under; nil for one under no other.
    func parentIndex(of index: Int) -> Int? {
        guard entries.indices.contains(index), entries[index].level > 0 else { return nil }
        return entries[..<index].lastIndex { $0.level < entries[index].level }
    }

    /// The slides that `isHere`, nested as if the others were not there: what
    /// is under a missing slide moves up a level.
    func entries(where isHere: (String) -> Bool) -> [Entry] {
        var missing: [Int] = []
        var out: [Entry] = []
        for entry in entries {
            missing.removeAll { $0 >= entry.level }
            if isHere(entry.slideID) {
                out.append(Entry(entry.slideID, level: entry.level - missing.count))
            } else {
                missing.append(entry.level)
            }
        }
        return Self.settled(out)
    }

    // MARK: Changing it

    mutating func replace(with new: [Entry]) { entries = Self.settled(new) }

    /// Where slides go in.
    enum Place: Equatable, Sendable {
        case end
        /// As the last slides under this one.
        case under(String)
        /// Right after this one and what is under it, on its level.
        case after(String)
        /// Right before this one, on its level.
        case before(String)
    }

    /// Puts slides in, their own nesting kept; one that is in the deck already
    /// moves there. False, with nothing changed, when the place is not in the
    /// deck or is among the slides themselves.
    @discardableResult
    mutating func insert(_ new: [Entry], at place: Place) -> Bool {
        let new = Self.settled(new)
        guard !new.isEmpty else { return false }
        let coming = Set(new.map(\.slideID))
        var left = self
        left.entries = Self.settled(entries.filter { !coming.contains($0.slideID) })
        let at: Int
        let level: Int
        switch place {
        case .end:
            at = left.entries.count
            level = 0
        case .under(let id):
            guard let index = left.index(of: id) else { return false }
            at = left.span(at: index).upperBound
            level = left.entries[index].level + 1
        case .after(let id):
            guard let index = left.index(of: id) else { return false }
            at = left.span(at: index).upperBound
            level = left.entries[index].level
        case .before(let id):
            guard let index = left.index(of: id) else { return false }
            at = index
            level = left.entries[index].level
        }
        left.entries.insert(contentsOf: new.map { Entry($0.slideID, level: $0.level + level) }, at: at)
        entries = Self.settled(left.entries)
        return true
    }

    /// Takes slides out. What was under one goes with it when `withUnder`,
    /// else it moves up a level.
    mutating func remove(_ slideIDs: Set<String>, withUnder: Bool = false) {
        let ids = Set(slideIDs.map { $0.lowercased() })
        if withUnder {
            let gone = entries.indices.filter { ids.contains(entries[$0].slideID) }.reduce(into: Set<Int>()) { $0.formUnion(span(at: $1)) }
            entries = Self.settled(entries.indices.filter { !gone.contains($0) }.map { entries[$0] })
        } else {
            entries = entries { !ids.contains($0) }
        }
    }

    enum Step: Equatable, Sendable { case up, down, deeper, out }

    /// Where a step takes the slide at `index`: past the slide beside it, under
    /// the slide above it, or out from under the one it is under. Nil when there
    /// is no such step.
    private func place(for step: Step, at index: Int) -> Place? {
        let level = entries[index].level
        switch step {
        case .up, .deeper:
            // The slide before it, under the same one.
            guard let before = entries[..<index].lastIndex(where: { $0.level <= level }), entries[before].level == level else { return nil }
            return step == .up ? .before(entries[before].slideID) : .under(entries[before].slideID)
        case .down:
            let after = span(at: index).upperBound
            guard after < entries.count, entries[after].level == level else { return nil }
            return .after(entries[after].slideID)
        case .out:
            return parentIndex(of: index).map { .after(entries[$0].slideID) }
        }
    }

    /// Whether `moved` would move the slide. It makes no deck to find out, so a
    /// menu can ask.
    func canMove(_ slideID: String, _ step: Step) -> Bool {
        index(of: slideID).flatMap { place(for: step, at: $0) } != nil
    }

    /// A slide with everything under it, moved one step; nil when there is no
    /// such step.
    func moved(_ slideID: String, _ step: Step) -> LibraryDeck? {
        guard let index = index(of: slideID), let place = place(for: step, at: index) else { return nil }
        var copy = self
        copy.insert(block(of: slideID), at: place)
        return copy
    }

    /// The slide `slideID` with everything under it, as `insert` takes it.
    func block(of slideID: String) -> [Entry] {
        guard let index = index(of: slideID) else { return [] }
        return entries[span(at: index)].map { Entry($0.slideID, level: $0.level - entries[index].level) }
    }
}

/// The learner's decks, each one synced preference row
/// (`SyncedPreferenceKeys.syncedPrefixes`): `slideDeck.<deckID>`, a JSON String
/// `{"name", "created", "at", "trashed", "slides"}` (seconds since 1970;
/// `trashed` absent while it is in use). `slides` is the order, one id a slide
/// with a `>` before it for each level it is under others. One row per deck,
/// the newer write winning whole; 300 slides are about 12 KB of it.
/// Foundation only, as `SpaceLists` is.
struct LibraryDecks: Equatable, Sendable {
    static let idPrefix = "deck-"
    static let newName = "Untitled Deck"
    /// More than this is more than one deck, and its row stays far from the
    /// size a record can have.
    static let slideLimit = 2000

    private(set) var decks: [String: LibraryDeck]

    init(decks: [String: LibraryDeck] = [:]) { self.decks = decks }

    /// The decks in a set of preference rows, the rest ignored.
    init(rows: [String: Any]) {
        var decks: [String: LibraryDeck] = [:]
        for (key, value) in rows {
            if let id = Self.deckID(fromKey: key), let deck = Self.deck(id: id, rowValue: value) { decks[id] = deck }
        }
        self.init(decks: decks)
    }

    // MARK: Keys

    static func key(deckID: String) -> String { Prefs.Families.slideDeck.prefix + deckID }

    static func deckID(fromKey key: String) -> String? {
        guard key.hasPrefix(Prefs.Families.slideDeck.prefix) else { return nil }
        let id = String(key.dropFirst(Prefs.Families.slideDeck.prefix.count))
        return id.isEmpty ? nil : id
    }

    static func newDeckID() -> String { idPrefix + UUID().uuidString.lowercased() }

    static func cleanedName(_ raw: String) -> String? { PageSpaces.cleanedName(raw) }

    // MARK: The row

    private struct Row: Codable {
        var name: String
        var created: Double
        var at: Double
        var trashed: Double?
        var slides: [String]
    }

    static func rowValue(_ deck: LibraryDeck) -> String {
        let row = Row(
            name: deck.name,
            created: deck.createdAt.timeIntervalSince1970,
            at: deck.updatedAt.timeIntervalSince1970,
            trashed: deck.trashedAt?.timeIntervalSince1970,
            slides: deck.entries.map { String(repeating: ">", count: $0.level) + $0.slideID }
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        guard let data = try? encoder.encode(row) else { return "{}" }
        return String(decoding: data, as: UTF8.self)
    }

    static func deck(id: String, rowValue value: Any?) -> LibraryDeck? {
        let data: Data
        switch value {
        case let text as String: data = Data(text.utf8)
        case let raw as Data: data = raw
        default: return nil
        }
        guard let row = try? JSONDecoder().decode(Row.self, from: data), let name = cleanedName(row.name) else { return nil }
        return LibraryDeck(
            id: id, name: name,
            createdAt: Date(timeIntervalSince1970: row.created),
            updatedAt: Date(timeIntervalSince1970: row.at),
            trashedAt: row.trashed.map { Date(timeIntervalSince1970: $0) },
            entries: row.slides.map { text in
                let slide = text.drop { $0 == ">" }
                return LibraryDeck.Entry(String(slide), level: text.count - slide.count)
            }
        )
    }

    // MARK: Reading

    func deck(_ id: String) -> LibraryDeck? { decks[id] }

    /// Every deck, newest first, then by id.
    var all: [LibraryDeck] {
        decks.values.sorted { $0.createdAt != $1.createdAt ? $0.createdAt > $1.createdAt : $0.id < $1.id }
    }

    /// The decks in use that hold a slide, by name.
    func holding(_ slideID: String) -> [LibraryDeck] {
        all.filter { !$0.isTrashed && $0.index(of: slideID) != nil }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    func setting(_ deck: LibraryDeck?, for id: String) -> LibraryDecks {
        var copy = self
        copy.decks[id] = deck
        return copy
    }

    // MARK: From a canvas

    /// A card of a canvas and everything under it; nothing when it is not there.
    static func places(under top: String, in order: [KnowledgeMapSlides.Place]) -> [KnowledgeMapSlides.Place] {
        guard let start = order.firstIndex(where: { $0.ref == top }) else { return [] }
        let end = order[(start + 1)...].firstIndex { $0.level <= order[start].level } ?? order.endIndex
        return Array(order[start..<end])
    }

    /// The slides of a canvas in the order a deck of them has
    /// (`KnowledgeMapSlides.order`), as deck entries. A card that is no slide of
    /// the library's own is left out, and what is under it moves up. `top` keeps
    /// only that slide and everything under it.
    static func entries(from order: [KnowledgeMapSlides.Place], top: String? = nil) -> [LibraryDeck.Entry] {
        let places = top.map { Self.places(under: $0, in: order) } ?? order
        // Read as a deck whose other cards are missing, so nesting closes up.
        let all = LibraryDeck(
            id: "", name: "", createdAt: .distantPast, updatedAt: .distantPast,
            entries: places.map { .init($0.ref, level: $0.level - (places.first?.level ?? 1)) }
        )
        return all.entries { slideID(of: $0) != nil }.compactMap { entry in
            slideID(of: entry.slideID).map { .init($0, level: entry.level) }
        }
    }

    /// The slide a card is, or an id or a link names; nil for another card.
    static func slideID(of ref: String) -> String? {
        guard let item = KnowledgeMap.ItemRef(ref), item.kind == .slide else { return nil }
        return item.id.lowercased()
    }
}
