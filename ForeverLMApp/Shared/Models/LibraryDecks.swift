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
    /// What a run of slides in the deck is about, by the id of its first slide:
    /// a chapter, or one of several lines of thought under one slide.
    var names: [String: String]

    init(
        id: String, name: String, createdAt: Date, updatedAt: Date, trashedAt: Date? = nil,
        entries: [Entry] = [], names: [String: String] = [:]
    ) {
        self.id = id
        self.name = name
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.trashedAt = trashedAt
        self.entries = Self.settled(entries)
        self.names = names
    }

    var isTrashed: Bool { trashedAt != nil }

    // MARK: A book's deck

    /// The book this is the deck of, whose cover is its picture (product owner,
    /// 2026-12-30: "can the book slides have the book cover in there?"): the one
    /// with the deck's name as its title. Nil for a deck of anything else, and
    /// where two books have that title. `titles` are the books' by their ids.
    func bookID(titles: [String: String]) -> String? {
        let name = Self.comparable(name)
        guard !name.isEmpty else { return nil }
        let books = titles.filter {
            Self.comparable($0.value).compare(name, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame
        }
        return books.count == 1 ? books.first?.key : nil
    }

    private static func comparable(_ name: String) -> String {
        name.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "\u{2019}", with: "'")
    }

    // MARK: A slide in no deck

    /// A slide in no deck is shown on the same page a deck is, as a deck of
    /// that one slide which is never stored; its id says which slide.
    static let oneSlidePrefix = "slide:"
    var isOneSlide: Bool { id.hasPrefix(Self.oneSlidePrefix) }

    static func oneSlideDeckID(_ slideID: String) -> String { oneSlidePrefix + slideID.lowercased() }

    static func slideID(ofOneSlideDeck deckID: String) -> String? {
        deckID.hasPrefix(oneSlidePrefix) ? String(deckID.dropFirst(oneSlidePrefix.count)) : nil
    }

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
    func entries(where isHere: (String) -> Bool) -> [Entry] { Self.entries(entries, where: isHere) }

    static func entries(_ entries: [Entry], where isHere: (String) -> Bool) -> [Entry] {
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
        return settled(out)
    }

    // MARK: Sections

    /// The level a deck's sections stand on: the first, or the one under the
    /// slide that holds the whole deck, as a book's first slide holds its chapters.
    static func sectionLevel(of entries: [Entry]) -> Int {
        entries.count > 1 && entries.filter { $0.level == 0 }.count == 1 ? 1 : 0
    }

    /// The sections of slides in their order, each from its first slide on. A
    /// name begins one (`names`), which runs to the next on its level. Where no
    /// name stands on `sectionLevel`, each slide there with others under it heads
    /// a section of those, so a deck made in any way has its chapters.
    static func sections(_ entries: [Entry], names: [String: String]) -> [LibraryDeckSection] {
        let level = sectionLevel(of: entries)
        let isNamed = entries.contains { $0.level == level && names[$0.slideID]?.isEmpty == false }
        return entries.indices.compactMap { index in
            let entry = entries[index]
            if let name = names[entry.slideID], !name.isEmpty {
                let end = entries[(index + 1)...].firstIndex {
                    $0.level < entry.level || ($0.level == entry.level && names[$0.slideID]?.isEmpty == false)
                } ?? entries.count
                return LibraryDeckSection(id: entry.slideID, name: name, level: entry.level, range: index..<end)
            }
            guard !isNamed, entry.level == level, index + 1 < entries.count, entries[index + 1].level > level else { return nil }
            let end = entries[(index + 1)...].firstIndex { $0.level <= level } ?? entries.count
            return LibraryDeckSection(id: entry.slideID, name: nil, level: level, range: index..<end)
        }
    }

    /// The slides of a section on its own level, which the others are under.
    func members(of section: LibraryDeckSection) -> [String] {
        entries[section.range.clamped(to: entries.indices)].filter { $0.level == section.level }.map(\.slideID)
    }

    /// The names of sections whose first slide is in the deck.
    var heldNames: [String: String] {
        let held = Set(slideIDs)
        return names.filter { held.contains($0.key) && !$0.value.isEmpty }
    }

    /// A section keeps its name when its first slide leaves it: the next one
    /// carries it. `before` is the deck before slides were taken out, or `moving` moved.
    private mutating func keepSectionNames(from before: LibraryDeck, moving: Set<String> = []) {
        guard !names.isEmpty else { return }
        let was = Dictionary(uniqueKeysWithValues: before.entries.enumerated().map { ($1.slideID, $0) })
        for section in Self.sections(before.entries, names: before.names) {
            let first = index(of: section.id)
            guard let name = section.name, names[section.id] == name, first == nil || moving.contains(section.id),
                  let next = before.members(of: section).dropFirst().first(where: { !moving.contains($0) && index(of: $0) != nil }),
                  let at = index(of: next), names[next] == nil else { continue }
            // Still at its head: nothing from before the section came between.
            if let first, first < at, entries[first].level == section.level,
               !entries[(first + 1)..<at].contains(where: { was[$0.slideID].map { $0 < section.range.lowerBound } ?? false }) { continue }
            names[section.id] = nil
            names[next] = name
        }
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
        let before = self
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
        keepSectionNames(from: before, moving: coming)
        return true
    }

    /// Takes slides out. What was under one goes with it when `withUnder`,
    /// else it moves up a level.
    mutating func remove(_ slideIDs: Set<String>, withUnder: Bool = false) {
        let ids = Set(slideIDs.map { $0.lowercased() })
        let before = self
        defer { keepSectionNames(from: before) }
        if withUnder {
            let gone = entries.indices.filter { ids.contains(entries[$0].slideID) }.reduce(into: Set<Int>()) { $0.formUnion(span(at: $1)) }
            entries = Self.settled(entries.indices.filter { !gone.contains($0) }.map { entries[$0] })
        } else {
            entries = entries { !ids.contains($0) }
        }
    }

    /// Puts a slide taken out back where it was in `before`, with what was
    /// under it. In a deck changed since, it goes after the slide it followed.
    mutating func putBack(_ slideID: String, from before: LibraryDeck) {
        guard index(of: slideID) == nil, let was = before.index(of: slideID) else { return }
        var without = before
        without.remove([slideID])
        guard without.entries != entries else {
            entries = before.entries
            names = before.names
            return
        }
        let slide = before.entries[was]
        var at = 0
        for earlier in before.entries[..<was].reversed() {
            guard let index = index(of: earlier.slideID) else { continue }
            at = index + 1
            break
        }
        // Not between a slide and what is under it.
        while at < entries.count, entries[at].level > slide.level { at += 1 }
        var now = entries
        now.insert(slide, at: at)
        entries = Self.settled(now)
        // The name its section went on under is its again.
        if let name = before.names[slide.slideID] {
            for (id, other) in names where other == name && before.names[id] == nil { names[id] = nil }
            names[slide.slideID] = name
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

    /// Right below `slideID`, as the first of what is under it, `moving` left
    /// out of account; as its only one when nothing is.
    func top(under slideID: String, besides moving: Set<String> = []) -> Place {
        guard let index = index(of: slideID) else { return .end }
        let level = entries[index].level + 1
        return entries[span(at: index)].first { $0.level == level && !moving.contains($0.slideID) }
            .map { .before($0.slideID) } ?? .under(slideID)
    }

    /// The slides of `slideIDs`, each with everything under it, in the deck's
    /// order; one under another of them comes with that one.
    func block(ofAll slideIDs: Set<String>) -> [Entry] {
        var out: [Entry] = []
        var index = 0
        while index < entries.count {
            guard slideIDs.contains(entries[index].slideID) else {
                index += 1
                continue
            }
            out += block(of: entries[index].slideID)
            index = span(at: index).upperBound
        }
        return out
    }
}

/// A run of slides in a deck's list under a header of its own.
struct LibraryDeckSection: Equatable, Hashable, Sendable {
    /// Its first slide.
    let id: String
    /// Nil for one that goes by the title of its first slide, which holds the others.
    let name: String?
    let level: Int
    /// Where its slides are in the deck.
    let range: Range<Int>
}

/// The learner's decks, each one synced preference row
/// (`SyncedPreferenceKeys.syncedPrefixes`): `slideDeck.<deckID>`, a JSON String
/// `{"name", "created", "at", "trashed", "slides", "names"}` (seconds since
/// 1970; `trashed` absent while it is in use). `slides` is the order, one id a
/// slide with a `>` before it for each level it is under others; `names`, left
/// out when there are none, says what the run a slide begins is about. One row per deck,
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
        let isOther = [SlideTalks.idPrefix, SlideNotes.idPrefix, StoryMoves.idPrefix].contains { id.hasPrefix($0) }
        return id.isEmpty || isOther ? nil : id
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
        var names: [String: String]?
    }

    static func rowValue(_ deck: LibraryDeck) -> String {
        let held = Set(deck.slideIDs)
        let names = deck.names.filter { held.contains($0.key) && !$0.value.isEmpty }
        let row = Row(
            name: deck.name,
            created: deck.createdAt.timeIntervalSince1970,
            at: deck.updatedAt.timeIntervalSince1970,
            trashed: deck.trashedAt?.timeIntervalSince1970,
            slides: deck.entries.map { String(repeating: ">", count: $0.level) + $0.slideID },
            names: names.isEmpty ? nil : names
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
            },
            names: row.names ?? [:]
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
}

/// Where the cards of a set that became a deck are now (product owner, 2027-01-01:
/// "concepts is removed entirely; everything goes to slides"): a row of the decks'
/// family that is no deck itself, `slideDeck.story.<old id>`, a JSON String
/// `{"deck", "slides": {"<card>": "<slide id>"}}`. The old set is in Trash, and a
/// link to it, or to one card in it, opens the deck at that slide.
struct StoryMoves: Equatable, Sendable {
    static let idPrefix = "story."

    struct Move: Codable, Equatable, Sendable {
        let deck: String
        let slides: [String: String]
    }

    /// By the old set's id, in lower case.
    private(set) var moves: [String: Move]

    init(moves: [String: Move] = [:]) { self.moves = moves }

    /// The moves in a set of preference rows, the rest ignored.
    init(rows: [String: Any]) {
        let prefix = Prefs.Families.slideDeck.prefix + Self.idPrefix
        var moves: [String: Move] = [:]
        for (key, value) in rows where key.hasPrefix(prefix) {
            guard let text = value as? String, let move = try? JSONDecoder().decode(Move.self, from: Data(text.utf8)) else { continue }
            moves[String(key.dropFirst(prefix.count)).lowercased()] = move
        }
        self.init(moves: moves)
    }

    /// The deck a link to `id` opens, and the slide where it names a card that became one.
    func place(of id: String, part: String? = nil) -> (deckID: String, slideID: String?)? {
        guard let move = moves[id.lowercased()] else { return nil }
        let slide = part.flatMap { move.slides[$0] ?? move.slides[$0.lowercased()] }
        return (move.deck, slide?.lowercased())
    }
}

/// The talk that slides are from: one address a deck, or a single slide, kept in
/// a row of the decks' family that is no deck itself, `slideDeck.talk.<id>`, so
/// a slide in no deck has one too. A slide without its own goes by its deck's.
///
/// This is the one place the link is kept. What a talk lists as its slides is
/// read from here, so the two ways can't disagree.
struct SlideTalks: Equatable, Sendable {
    static let idPrefix = "talk."

    /// By the id of the deck or the slide, in lower case.
    private(set) var addresses: [String: String]

    init(addresses: [String: String] = [:]) { self.addresses = addresses }

    /// The talks in a set of preference rows, the rest ignored.
    init(rows: [String: Any]) {
        let prefix = Prefs.Families.slideDeck.prefix + Self.idPrefix
        var addresses: [String: String] = [:]
        for (key, value) in rows where key.hasPrefix(prefix) {
            if let address = value as? String, URL(string: address) != nil { addresses[String(key.dropFirst(prefix.count))] = address }
        }
        self.init(addresses: addresses)
    }

    /// The name in the family of the row of a deck or a slide.
    static func rowID(_ id: String) -> String { idPrefix + id.lowercased() }

    /// A deck's or a slide's own talk.
    func url(of id: String) -> URL? { addresses[id.lowercased()].flatMap { URL(string: $0) } }

    /// The talk a slide is from as it is shown in a deck: its own, else the deck's.
    func url(ofSlide slideID: String, inDeck deckID: String) -> URL? { url(of: slideID) ?? url(of: deckID) }

    func setting(_ address: String?, for id: String) -> SlideTalks {
        var copy = self
        copy.addresses[id.lowercased()] = address
        return copy
    }

    // MARK: Addresses

    /// A talk in the library, as every row writes it; `seconds` where in it.
    static func address(ofSource sourceID: String, seconds: Double? = nil) -> String? {
        var parts = URLComponents()
        parts.scheme = "foreverlm"
        parts.host = "source"
        parts.path = "/" + sourceID
        if let seconds, seconds >= 1 { parts.queryItems = [URLQueryItem(name: "t", value: String(Int(seconds)))] }
        return parts.string
    }

    /// The source a row's address names; nil for one on the web.
    static func sourceID(in url: URL) -> String? {
        guard url.scheme == "foreverlm", url.host == "source" else { return nil }
        return url.pathComponents.dropFirst().first
    }

    /// An address on the web as it is kept; nil for anything else.
    static func webAddress(_ raw: String) -> String? {
        guard let url = URL(string: raw), ["http", "https"].contains(url.scheme?.lowercased()), url.host?.contains(".") == true else { return nil }
        return url.absoluteString
    }
}

/// What the speaker says while a slide is shown: plain text, one row a slide in
/// the decks' family, `slideDeck.notes.<slide id>`, that is no deck itself. It is
/// the slide's and not a deck's, so a slide has the same notes in every deck and
/// on every canvas. It is no part of the slide's page: nothing of it is drawn on
/// the slide, and writing notes does not make the slide draw again.
struct SlideNotes: Equatable, Sendable {
    static let idPrefix = "notes."
    /// About twenty minutes of talking; a synced row has to stay small.
    static let mostLetters = 20_000

    /// By the id of the slide, in lower case.
    private(set) var texts: [String: String]

    init(texts: [String: String] = [:]) { self.texts = texts }

    /// The notes in a set of preference rows, the rest ignored.
    init(rows: [String: Any]) {
        let prefix = Prefs.Families.slideDeck.prefix + Self.idPrefix
        var texts: [String: String] = [:]
        for (key, value) in rows where key.hasPrefix(prefix) {
            if let text = (value as? String).flatMap(Self.cleaned) { texts[String(key.dropFirst(prefix.count))] = text }
        }
        self.init(texts: texts)
    }

    /// The name in the family of a slide's row.
    static func rowID(_ slideID: String) -> String { idPrefix + slideID.lowercased() }

    func text(of slideID: String) -> String? { texts[slideID.lowercased()] }

    func setting(_ text: String?, for slideID: String) -> SlideNotes {
        var copy = self
        copy.texts[slideID.lowercased()] = text.flatMap(Self.cleaned)
        return copy
    }

    /// Notes as they are kept: one kind of line break, no empty lines around
    /// them, cut to `mostLetters`. Nil when nothing is left.
    static func cleaned(_ raw: String) -> String? {
        let text = raw.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : String(text.prefix(mostLetters))
    }
}
