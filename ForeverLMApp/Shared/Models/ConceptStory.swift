import Foundation

/// A story made of cards, kept inside one concept card: a row of cards on top, and under any card
/// one or more rows of its own, to any depth (a whole book in 600 cards is one item in Concepts,
/// not 600). The card's files hold it as `story.json`; the app draws its rows, words, map and
/// buttons itself, and its drawings come from scripts among the same files (`ConceptStoryStage`).
/// A card without that file is a page, shown as every other page is.
struct ConceptStory: Codable, Equatable, Sendable {
    static let fileName = "story.json"
    /// The colour behind a story that names none of its own.
    static let plainGround = "#1b2a4a"

    var title: String
    /// The colour behind the top row, `#rrggbb`; each step deeper is darker.
    var ground: String?
    /// What the story is made from, shown on its last card.
    var note: String?
    /// What the quiz asks first, before any of its cards.
    var intro: String?
    /// The cards on top are chapters: Next goes into a chapter's first row, and on to the next
    /// chapter at the end of it. Without it Next walks along the row.
    var chapters: Bool?
    /// The library's sources the cards name in `source`, by a short key.
    var sources: [String: Source]?
    /// The scripts, in order, that define `DRAWINGS`.
    var drawings: [String]?
    /// Codes that name a card besides its own (`Place.code`), such as those of an earlier version.
    var codes: [String: String]?
    var cards: [Card]

    struct Source: Codable, Equatable, Sendable {
        var id: String
        var name: String
    }

    struct Link: Codable, Equatable, Sendable {
        var title: String
        var url: String
    }

    struct Row: Codable, Equatable, Sendable {
        var id: String
        var name: String?
        var cards: [Card]
    }

    struct Card: Codable, Equatable, Sendable {
        var id: String
        var title: String
        /// A shorter name, under the card's picture in the top row.
        var label: String?
        /// A line under the title of a card on top.
        var detail: String?
        /// The section the card stands under; cards beside each other with one heading are one group.
        var heading: String?
        /// The text, one sentence or small paragraph at a time.
        var words: [String]
        /// A drawing's name in `DRAWINGS`, or a picture among the card's files.
        var drawing: String?
        var image: String?
        /// For a picture: the part of it shown with each of the words, `[x, y, width, height]` in its pixels.
        var views: [[Double]]?
        /// For a picture: what is ringed with each of the words; null for none.
        var marks: [[Double]?]?
        /// `<key>`, `<key>?page=3`, `<key>?figure=1c`, `<key>?q=words said there` or `<key>?t=95`.
        var source: String?
        var links: [Link]?
        /// Not from the source the story is made from.
        var added: Bool?
        /// What the card asks in the quiz.
        var question: String?
        var rows: [Row]?
    }

    static func decoded(_ data: Data) throws -> ConceptStory {
        try JSONDecoder().decode(ConceptStory.self, from: data)
    }
}

// MARK: - Where each card stands

/// A story with every card looked up by id, and the way through it.
struct ConceptStoryMap: Equatable, Sendable {
    struct Place: Equatable, Sendable {
        let card: ConceptStory.Card
        /// The row it is in, first to last, and where it stands there.
        let row: [String]
        let index: Int
        /// The card its row opens under; nil on top.
        let parent: String?
        /// Which of that card's rows it is in.
        let rowNumber: Int
        /// The card on top of its branch.
        let top: String
        /// How many steps down from the top.
        let level: Int
        /// `8` on top, `8.3` in the first row under that, `8.3b2` in the second row under that.
        let code: String
    }

    let story: ConceptStory
    let places: [String: Place]
    /// Every card's id in the order the story tells them.
    let order: [String]
    private let codes: [String: String]

    init(_ story: ConceptStory) {
        self.story = story
        var places: [String: Place] = [:]
        var order: [String] = []
        func walk(_ cards: [ConceptStory.Card], parent: Place?, rowNumber: Int, prefix: String) {
            let row = cards.map(\.id)
            for (index, card) in cards.enumerated() {
                let place = Place(
                    card: card, row: row, index: index, parent: parent?.card.id, rowNumber: rowNumber,
                    top: parent?.top ?? card.id, level: parent.map { $0.level + 1 } ?? 0, code: prefix + "\(index + 1)"
                )
                places[card.id] = place
                order.append(card.id)
                for (number, below) in (card.rows ?? []).enumerated() {
                    walk(below.cards, parent: place, rowNumber: number,
                         prefix: place.code + (parent == nil && number == 0 ? "." : Self.letters(number)))
                }
            }
        }
        walk(story.cards, parent: nil, rowNumber: 0, prefix: "")
        self.places = places
        self.order = order
        var codes = Dictionary(places.map { ($0.value.code, $0.key) }, uniquingKeysWith: { first, _ in first })
        for (code, id) in story.codes ?? [:] where places[id] != nil { codes[code] = id }
        self.codes = codes
    }

    /// `a` … `z`, then `aa`, `ab`: a card has as many rows as it needs.
    private static func letters(_ number: Int) -> String {
        let letter = String(UnicodeScalar(UInt8(97 + number % 26)))
        return number < 26 ? letter : letters(number / 26 - 1) + letter
    }

    subscript(id: String) -> Place? { places[id] }

    /// The card a link names: its id, its code, or a code it had before.
    func card(named name: String) -> String? {
        places[name] != nil ? name : codes[name]
    }

    /// The cards from the top down to `id`, itself last.
    func path(to id: String) -> [String] {
        var path: [String] = []
        var next: String? = id
        while let id = next, let place = places[id] {
            path.insert(id, at: 0)
            next = place.parent
        }
        return path
    }

    func rows(under id: String) -> [ConceptStory.Row] { places[id]?.card.rows?.filter { !$0.cards.isEmpty } ?? [] }

    /// The section a card stands in: its own, or that of the nearest card over it with one.
    func heading(of id: String) -> String? {
        path(to: id).last { places[$0]?.card.heading != nil }.flatMap { places[$0]?.card.heading }
    }

    // MARK: The rows over the picture

    /// What stands side by side at one depth: the rows under one card, or the top row alone.
    struct Level: Equatable, Identifiable, Sendable {
        /// The card the rows open under; empty for the top row.
        let id: String
        let rows: [ConceptStory.Row]
        /// The card of this level that is open, or on the way down to the open one.
        let chosen: String?
        /// The chosen card is the open one.
        let holdsOpen: Bool
    }

    /// The top row, the rows at each step down to `id`, and the rows under it.
    func levels(of id: String) -> [Level] {
        let path = path(to: id)
        guard !path.isEmpty else { return [] }
        var levels = path.enumerated().map { step, card in
            Level(
                id: step == 0 ? "" : path[step - 1],
                rows: step == 0 ? [ConceptStory.Row(id: "top", name: nil, cards: story.cards)] : rows(under: path[step - 1]),
                chosen: card, holdsOpen: step == path.count - 1
            )
        }
        let below = rows(under: id)
        if !below.isEmpty { levels.append(Level(id: id, rows: below, chosen: nil, holdsOpen: false)) }
        return levels
    }

    /// Cards beside each other under one heading.
    struct Group: Equatable, Identifiable, Sendable {
        let heading: String?
        let cards: [ConceptStory.Card]
        var id: String { cards.first?.id ?? "" }
    }

    static func groups(_ cards: [ConceptStory.Card]) -> [Group] {
        var groups: [Group] = []
        for card in cards {
            if let last = groups.last, last.heading == card.heading {
                groups[groups.count - 1] = Group(heading: last.heading, cards: last.cards + [card])
            } else {
                groups.append(Group(heading: card.heading, cards: [card]))
            }
        }
        return groups
    }

    // MARK: Next and Back

    enum Step: Equatable, Sendable {
        /// The next or the previous of the open card's own words.
        case words(Int)
        /// Another card, opened at its first words, or at its last on the way back.
        case card(String, atEnd: Bool)
    }

    struct Move: Equatable, Sendable {
        let title: String
        let step: Step
    }

    private var hasChapters: Bool { story.chapters == true }

    func next(from id: String, words: Int) -> Move? {
        guard let place = places[id] else { return nil }
        if words + 1 < place.card.words.count { return Move(title: "Next", step: .words(words + 1)) }
        if place.level == 0, hasChapters, let first = rows(under: id).first?.cards.first {
            return Move(title: "Start", step: .card(first.id, atEnd: false))
        }
        if place.index + 1 < place.row.count {
            return Move(title: "Next", step: .card(place.row[place.index + 1], atEnd: false))
        }
        if let parent = place.parent {
            // The end of a chapter's own row; every other row goes back to the card it opens under.
            if hasChapters, place.level == 1, place.rowNumber == 0, let chapter = places[parent] {
                if chapter.index + 1 < chapter.row.count {
                    return Move(title: "Next Chapter", step: .card(chapter.row[chapter.index + 1], atEnd: false))
                }
            } else {
                return Move(title: "Back Up", step: .card(parent, atEnd: false))
            }
        }
        guard let first = order.first, first != id else { return nil }
        return Move(title: "Start Again", step: .card(first, atEnd: false))
    }

    func back(from id: String, words: Int) -> Move? {
        guard let place = places[id] else { return nil }
        if words > 0 { return Move(title: "Back", step: .words(words - 1)) }
        if place.index > 0 { return Move(title: "Back", step: .card(place.row[place.index - 1], atEnd: true)) }
        return place.parent.map { Move(title: "Up", step: .card($0, atEnd: false)) }
    }

    /// The card the story ends on: Next has nothing new after it.
    var last: String? {
        guard let top = story.cards.last else { return nil }
        return hasChapters ? rows(under: top.id).first?.cards.last?.id ?? top.id : top.id
    }

    // MARK: Sources

    struct SourceLink: Equatable, Identifiable, Sendable {
        let title: String
        let url: URL
        var id: String { title + url.absoluteString }
    }

    /// Where a card's `source` and `links` lead, its source first.
    func links(of card: ConceptStory.Card) -> [SourceLink] {
        var links: [SourceLink] = []
        if let named = card.source, let place = Self.sourcePlace(named), let source = story.sources?[place.key] {
            var components = URLComponents()
            components.scheme = "https"
            components.host = "foreverlm.com"
            components.path = "/open/source/" + source.id
            if let query = place.query { components.queryItems = [URLQueryItem(name: query.name, value: query.value)] }
            if let url = components.url {
                links.append(SourceLink(title: card.image == nil ? "Read this in \(source.name)" : "Open this figure in \(source.name)", url: url))
            }
        }
        for link in card.links ?? [] {
            if let url = URL(string: link.url) { links.append(SourceLink(title: link.title, url: url)) }
        }
        return links
    }

    static let sourceQueries: Set<String> = ["page", "figure", "q", "t"]

    static func sourcePlace(_ text: String) -> (key: String, query: (name: String, value: String)?)? {
        let parts = text.split(separator: "?", maxSplits: 1, omittingEmptySubsequences: false).map(String.init)
        guard let key = parts.first, !key.isEmpty else { return nil }
        guard parts.count == 2 else { return (key, nil) }
        let query = parts[1].split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false).map(String.init)
        guard query.count == 2, sourceQueries.contains(query[0]), !query[1].isEmpty else { return nil }
        return (key, (query[0], query[1]))
    }
}

// MARK: - Checking a story

extension ConceptStory {
    /// The most words a card shows at once before it reads as a wall of text.
    static let mostWordsAtOnce = 40

    /// What keeps a story from being shown right, each said with the card it is on. `files` are the
    /// paths of the card's other files; `scripts` the text of the drawing scripts among them.
    func problems(files: Set<String>, scripts: [String: String]) -> [String] {
        var problems: [String] = []
        if title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { problems.append("the story has no title") }
        if cards.isEmpty { problems.append("the story has no cards") }
        if let ground, ground.range(of: "^#[0-9A-Fa-f]{6}$", options: .regularExpression) == nil {
            problems.append("ground “\(ground)” is not a colour written #rrggbb")
        }
        for script in drawings ?? [] where !files.contains(script) {
            problems.append("drawings names \(script), which is not among the card's files")
        }
        var ids = Set<String>()
        var rowIDs: Set<String> = ["top"]
        func check(_ card: Card) {
            let at = "card \(card.id)"
            if !Self.isID(card.id) { problems.append("\(at): an id is 1 to 100 letters, digits, dots, hyphens and underscores") }
            if !ids.insert(card.id).inserted { problems.append("\(at): two cards have this id") }
            if card.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { problems.append("\(at) has no title") }
            if card.words.isEmpty || card.words.contains(where: { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) {
                problems.append("\(at): words holds one or more texts, none of them empty")
            }
            for text in card.words where text.split(whereSeparator: \.isWhitespace).count > Self.mostWordsAtOnce {
                problems.append("\(at): “\(text.prefix(40))…” is over \(Self.mostWordsAtOnce) words; split it into two texts")
            }
            switch (card.drawing, card.image) {
            case (nil, nil): problems.append("\(at) has no picture: give it drawing or image")
            case (.some, .some): problems.append("\(at) has both drawing and image")
            case (.some(let drawing), nil):
                if !scripts.values.contains(where: { $0.contains(drawing) }) {
                    problems.append("\(at): no script in drawings holds a drawing named \(drawing)")
                }
            case (nil, .some(let image)):
                if !files.contains(image) { problems.append("\(at): its picture \(image) is not among the card's files") }
            }
            if let views = card.views, card.image == nil || views.count != card.words.count || views.contains(where: { !Self.isBox($0) }) {
                problems.append("\(at): views goes with image, one [x, y, width, height] for each of the words")
            }
            if let marks = card.marks, card.views == nil || marks.count != card.words.count || marks.contains(where: { $0.map { !Self.isBox($0) } ?? false }) {
                problems.append("\(at): marks goes with views, one [x, y, width, height] or null for each of the words")
            }
            if let source = card.source {
                if let place = ConceptStoryMap.sourcePlace(source) {
                    if sources?[place.key] == nil { problems.append("\(at): \(place.key) is not in sources") }
                } else {
                    problems.append("\(at): source “\(source)” is not key, key?page=, key?figure=, key?q= or key?t=")
                }
            }
            for link in card.links ?? [] where !(link.url.hasPrefix("https://") || link.url.hasPrefix("foreverlm://")) {
                problems.append("\(at): the link \(link.title) is not an https address")
            }
            for row in card.rows ?? [] {
                if !Self.isID(row.id) || !rowIDs.insert(row.id).inserted { problems.append("row \(row.id) under \(at): its id is taken, or is not an id") }
                if row.cards.isEmpty { problems.append("row \(row.id) under \(at) has no cards") }
                row.cards.forEach(check)
            }
        }
        cards.forEach(check)
        for (code, id) in codes ?? [:] where !ids.contains(id) || !Self.isID(code) {
            problems.append("codes: \(code) names \(id), which is not a card")
        }
        return problems
    }

    static func isID(_ text: String) -> Bool {
        text.range(of: "^[A-Za-z0-9._-]{1,100}$", options: .regularExpression) != nil
    }

    private static func isBox(_ box: [Double]) -> Bool { box.count == 4 && box[2] > 0 && box[3] > 0 }
}
