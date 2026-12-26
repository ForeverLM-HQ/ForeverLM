import Foundation

/// Changes to a story's `story.json`, made on the file's own fields, so what a newer version of the
/// app keeps there stays. All of a call's changes are made or none is.
enum ConceptStoryEdit {
    struct Failure: LocalizedError, Equatable {
        let message: String
        var errorDescription: String? { message }
    }

    typealias Object = [String: Any]

    static let kinds = ["change_card", "add_cards", "move_cards", "remove_cards", "add_row", "change_row", "remove_row", "change_story"]
    static let cardFields: Set<String> = ["title", "label", "detail", "heading", "words", "drawing", "image", "views", "marks", "source", "links", "added", "question"]
    static let storyFields: Set<String> = ["title", "ground", "note", "intro", "chapters", "sources", "drawings", "codes"]
    /// The row every story has: the cards on top.
    static let topRow = "top"

    /// The story after `changes`, and what each did, in a sentence.
    static func apply(_ changes: [Any], to story: Object) throws -> (story: Object, done: [String]) {
        var web = try Web(story)
        var done: [String] = []
        for (number, change) in changes.enumerated() {
            guard let change = change as? Object else { throw Failure(message: "changes[\(number)] is not an object.") }
            do {
                done.append(try web.apply(change))
            } catch let failure as Failure {
                throw Failure(message: "changes[\(number)]: \(failure.message)")
            }
        }
        return (web.object, done)
    }

    static func object(from data: Data) throws -> Object {
        guard let object = try JSONSerialization.jsonObject(with: data) as? Object else {
            throw Failure(message: "\(ConceptStory.fileName) is not a JSON object.")
        }
        return object
    }

    static func data(_ story: Object) throws -> Data {
        try JSONSerialization.data(withJSONObject: story, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
    }

    /// An id made from a title: `Why most genes matter` → `why-most-genes-matter`.
    static func slug(_ title: String) -> String {
        let folded = title.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en_US_POSIX"))
        let words = folded.unicodeScalars.split { !(("a"..."z").contains($0) || ("0"..."9").contains($0)) }.map(String.init)
        var slug = ""
        for word in words where slug.count + word.count < 60 { slug += (slug.isEmpty ? "" : "-") + word }
        return slug.isEmpty ? "card" : slug
    }

    // MARK: -

    /// The story taken apart: every card and row by id, each row holding its cards' ids.
    private struct Web {
        var root: Object
        var cards: [String: Object] = [:]
        var rows: [String: Object] = [:]
        var cardIDs: [String: [String]] = [:]
        var rowIDs: [String: [String]] = [:]

        init(_ story: Object) throws {
            root = story
            root["cards"] = nil
            cardIDs[topRow] = try take(story["cards"])
        }

        /// Takes in cards with everything under them; returns their ids.
        mutating func take(_ value: Any?) throws -> [String] {
            guard let list = value as? [Any] else { throw Failure(message: "cards is a list of cards.") }
            return try list.map { entry in
                guard var card = entry as? Object else { throw Failure(message: "A card is an object.") }
                let id = try newID(card["id"], from: card["title"], taken: { cards[$0] != nil }, what: "card")
                let below = card["rows"]
                card["rows"] = nil
                card["id"] = id
                cards[id] = card
                rowIDs[id] = try (below as? [Any] ?? []).map { try takeRow($0) }
                return id
            }
        }

        mutating func takeRow(_ entry: Any) throws -> String {
            guard var row = entry as? Object else { throw Failure(message: "A row is an object with name and cards.") }
            let id = try newID(row["id"], from: row["name"], taken: { rows[$0] != nil || $0 == topRow }, what: "row")
            let held = row["cards"]
            row["cards"] = nil
            row["id"] = id
            rows[id] = row
            cardIDs[id] = try take(held)
            return id
        }

        /// The id given, which has to be free, or one made from the title.
        func newID(_ given: Any?, from title: Any?, taken: (String) -> Bool, what: String) throws -> String {
            if let given = given as? String {
                guard !taken(given) else { throw Failure(message: "There is already a \(what) with id \(given).") }
                return given
            }
            let base = slug(title as? String ?? what)
            var id = base, number = 2
            while taken(id) { id = "\(base)-\(number)"; number += 1 }
            return id
        }

        var object: Object {
            func build(_ id: String) -> Object {
                var card = cards[id] ?? [:]
                let below = (rowIDs[id] ?? []).map { rowID -> Object in
                    var row = rows[rowID] ?? [:]
                    row["cards"] = (cardIDs[rowID] ?? []).map(build)
                    return row
                }
                if !below.isEmpty { card["rows"] = below }
                return card
            }
            var story = root
            story["cards"] = (cardIDs[topRow] ?? []).map(build)
            return story
        }

        // MARK: Changes

        mutating func apply(_ change: Object) throws -> String {
            switch change["action"] as? String {
            case "change_card":
                let id = try card(change["id"])
                try Self.set(change["set"], allowed: cardFields, in: &cards[id]!)
                return "Changed card \(id)."
            case "add_cards":
                let row = try row(change)
                let new = try take(change["cards"])
                guard !new.isEmpty else { throw Failure(message: "cards is empty.") }
                try place(new, in: row, change)
                return "Added \(new.joined(separator: ", "))."
            case "move_cards":
                let ids = try list(change["ids"])
                let row = try row(change)
                for id in ids where isUnder(row: row, card: id) { throw Failure(message: "Card \(id) cannot go under itself.") }
                for key in cardIDs.keys { cardIDs[key]?.removeAll(where: ids.contains) }
                try place(ids, in: row, change)
                try dropEmptyRows()
                return "Moved \(ids.joined(separator: ", "))."
            case "remove_cards":
                let ids = try list(change["ids"])
                let before = cards.count
                ids.forEach { remove($0) }
                try dropEmptyRows()
                return "Removed \(ids.joined(separator: ", "))" + (before - cards.count > ids.count ? " and the \(before - cards.count - ids.count) cards under them." : ".")
            case "add_row":
                let parent = try card(change["under"])
                guard let given = change["row"] else { throw Failure(message: "row is required: {name, cards}.") }
                let id = try takeRow(given)
                guard cardIDs[id]?.isEmpty == false else { throw Failure(message: "A row needs at least one card.") }
                try placeRow(id, under: parent, change)
                return "Added row \(id) under \(parent)."
            case "change_row":
                let id = try rowID(change["id"])
                if let name = change["name"] { rows[id]?["name"] = name is NSNull ? nil : name }
                if change["under"] != nil || change["after"] != nil || change["first"] != nil {
                    let parent = try change["under"].map { try card($0) } ?? rowIDs.first { $0.value.contains(id) }?.key ?? ""
                    guard !contains(row: id, card: parent) else { throw Failure(message: "Row \(id) cannot go under one of its own cards.") }
                    for key in rowIDs.keys { rowIDs[key]?.removeAll { $0 == id } }
                    try placeRow(id, under: parent, change)
                }
                return "Changed row \(id)."
            case "remove_row":
                let id = try rowID(change["id"])
                let before = cards.count
                removeRow(id)
                return "Removed row \(id) with its \(before - cards.count) cards."
            case "change_story":
                try Self.set(change["set"], allowed: storyFields, in: &root)
                return "Changed the story's own fields."
            default:
                throw Failure(message: "action is one of \(kinds.joined(separator: ", ")).")
            }
        }

        func card(_ value: Any?) throws -> String {
            guard let id = value as? String, cards[id] != nil else { throw Failure(message: "There is no card \(value as? String ?? "named here").") }
            return id
        }

        func rowID(_ value: Any?) throws -> String {
            guard let id = value as? String, rows[id] != nil else { throw Failure(message: "There is no row \(value as? String ?? "named here").") }
            return id
        }

        func list(_ value: Any?) throws -> [String] {
            guard let ids = value as? [Any], !ids.isEmpty else { throw Failure(message: "ids is a list of card ids.") }
            let named = try ids.map { try card($0) }
            guard Set(named).count == named.count else { throw Failure(message: "ids names a card twice.") }
            return named
        }

        /// The row cards go to: the one named, or the one the card in `after` is in.
        func row(_ change: Object) throws -> String {
            if let given = change["row"] {
                return given as? String == topRow ? topRow : try rowID(given)
            }
            guard change["after"] != nil else { throw Failure(message: "Say where: row (a row's id, or \(topRow)), or after (a card's id).") }
            let after = try card(change["after"])
            return cardIDs.first { $0.value.contains(after) }?.key ?? topRow
        }

        mutating func place(_ ids: [String], in row: String, _ change: Object) throws {
            let position = try position(change, in: cardIDs[row] ?? [])
            cardIDs[row]?.insert(contentsOf: ids, at: position)
        }

        mutating func placeRow(_ id: String, under parent: String, _ change: Object) throws {
            let position = try position(change, in: rowIDs[parent] ?? [])
            rowIDs[parent, default: []].insert(id, at: position)
        }

        /// After what `after` names, first where `first` is true, else last.
        func position(_ change: Object, in list: [String]) throws -> Int {
            if let after = change["after"] {
                guard let after = after as? String, let index = list.firstIndex(of: after) else {
                    throw Failure(message: "\(change["after"] as? String ?? "after") is not in that row, or is moving itself.")
                }
                return index + 1
            }
            return change["first"] as? Bool == true ? 0 : list.count
        }

        static func set(_ value: Any?, allowed: Set<String>, in object: inout Object) throws {
            guard let fields = value as? Object, !fields.isEmpty else { throw Failure(message: "set is an object of fields to change.") }
            for (key, value) in fields {
                guard allowed.contains(key) else { throw Failure(message: "\(key) cannot be set; what can: \(allowed.sorted().joined(separator: ", ")).") }
                object[key] = value is NSNull ? nil : value
            }
        }

        /// Whether `row` is somewhere under `card`.
        func isUnder(row: String, card: String) -> Bool {
            (rowIDs[card] ?? []).contains { $0 == row || contains(row: $0, below: row) }
        }

        func contains(row: String, below: String) -> Bool {
            (cardIDs[row] ?? []).contains { isUnder(row: below, card: $0) }
        }

        func contains(row: String, card: String) -> Bool {
            (cardIDs[row] ?? []).contains { id in id == card || (rowIDs[id] ?? []).contains { contains(row: $0, card: card) } }
        }

        mutating func remove(_ id: String) {
            (rowIDs[id] ?? []).forEach { removeRow($0) }
            rowIDs[id] = nil
            cards[id] = nil
            for key in cardIDs.keys { cardIDs[key]?.removeAll { $0 == id } }
        }

        mutating func removeRow(_ id: String) {
            (cardIDs[id] ?? []).forEach { remove($0) }
            cardIDs[id] = nil
            rows[id] = nil
            for key in rowIDs.keys { rowIDs[key]?.removeAll { $0 == id } }
        }

        /// A row whose last card has left goes with it.
        mutating func dropEmptyRows() throws {
            for (id, held) in cardIDs where held.isEmpty {
                guard id != topRow else { throw Failure(message: "The top row needs at least one card.") }
                removeRow(id)
            }
        }
    }
}
