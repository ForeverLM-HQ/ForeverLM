import Foundation

// MARK: - How concept cards hang together

/// Concept cards that work together link to each other (product owner,
/// 2026-12-19: "if ideas in these visual explainers 'work together' or link to
/// each other then those links should also be there"). A card names the cards
/// it links to in a small file kept with its own files, `concept.json`, so the
/// links travel and sync with the card and need no record of their own. A link
/// is kept by the card that makes it; the other card shows it turned around: a
/// card that builds on this one is one this card leads to, and a card drawn
/// from a circled part of this one is a close-up of it.
struct ConceptLink: Codable, Equatable, Hashable, Sendable {
    enum Relation: String, Codable, CaseIterable, Sendable {
        /// This card needs the other one first.
        case buildsOn = "builds on"
        /// The other card goes on from this one.
        case leadsTo = "leads to"
        /// The two explain one thing together, side by side.
        case worksWith = "works with"
        /// This card shows a part of the other one bigger, inside out.
        case closeUpOf = "close-up of"

        /// The words a caller may use for each, as written or with
        /// underscores, hyphens or camel case.
        static func parse(_ raw: String) -> Relation? {
            let spaced = raw
                .replacingOccurrences(of: "([a-z])([A-Z])", with: "$1 $2", options: .regularExpression)
                .replacingOccurrences(of: "[_-]+", with: " ", options: .regularExpression)
                .lowercased()
                .trimmingCharacters(in: .whitespacesAndNewlines)
            switch spaced {
            case "builds on", "build on", "needs", "requires", "after": return .buildsOn
            case "leads to", "lead to", "before", "next": return .leadsTo
            case "works with", "work with", "related", "related to", "pairs with", "with": return .worksWith
            case "close up of", "closeup of", "close up", "zooms into", "zoom into", "detail of", "part of": return .closeUpOf
            default: return nil
            }
        }
    }

    /// The other card's id, once the link found it.
    var to: String?
    /// The other card's title when the link was made. A link written before
    /// its card exists waits for a card of this title (a batch of cards is
    /// saved one at a time, so the first ones name cards still to come).
    var title: String?
    var relation: Relation
    /// A few words on how the two work together.
    var why: String?
}

/// The file a concept card keeps its links in.
struct ConceptCardManifest: Codable, Equatable, Sendable {
    static let fileName = "concept.json"

    var links: [ConceptLink] = []
    /// Where a card drawn from a circled part of another card came from: the
    /// card, what the learner asked, and the parts they circled.
    var branch: Branch?

    struct Branch: Codable, Equatable, Sendable {
        var card: String
        var ask: String
        var parts: [String]?
    }

    var isEmpty: Bool { links.isEmpty && branch == nil }

    static func decoded(_ data: Data?) -> ConceptCardManifest? {
        guard let data, !data.isEmpty else { return nil }
        return try? JSONDecoder().decode(ConceptCardManifest.self, from: data)
    }

    func encoded() -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return (try? encoder.encode(self)) ?? Data("{}".utf8)
    }
}

/// A card linked to the one being shown, as that card sees it.
struct ConceptNeighbour: Equatable, Identifiable, Sendable {
    /// The other card's id.
    let id: String
    let title: String
    /// How it stands to the card being shown: "Builds on", "Close-up", …
    let label: String
    let why: String?
    /// Where it goes in the strip: what this card needs first, then its
    /// close-ups and partners, then where it leads.
    let order: Int
}

enum ConceptLinkGraph {
    /// A title as links compare it: case and runs of spaces ignored.
    static func titleKey(_ title: String) -> String {
        title.lowercased()
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// The card a link points at: its id when that card is still here, else
    /// the one card whose title matches.
    static func target(of link: ConceptLink, titles: [String: String]) -> String? {
        if let to = link.to, titles[to] != nil { return to }
        guard let title = link.title, !title.isEmpty else { return nil }
        let key = titleKey(title)
        let matches = titles.filter { titleKey($0.value) == key }.map(\.key)
        return matches.count == 1 ? matches[0] : nil
    }

    /// The cards linked to `cardID`: the links it makes, and the links every
    /// other card makes to it, turned around. `titles` holds every concept
    /// card's title by id; `manifests` each card's links by id. A card linked
    /// both ways is listed once, as this card's own link says.
    static func neighbours(
        of cardID: String,
        manifests: [String: ConceptCardManifest],
        titles: [String: String]
    ) -> [ConceptNeighbour] {
        var found: [String: ConceptNeighbour] = [:]
        for link in manifests[cardID]?.links ?? [] {
            guard let other = target(of: link, titles: titles), other != cardID, let title = titles[other] else { continue }
            let (label, order) = ownLabel(link.relation)
            found[other] = ConceptNeighbour(id: other, title: title, label: label, why: link.why, order: order)
        }
        for (otherID, manifest) in manifests where otherID != cardID {
            guard found[otherID] == nil, let title = titles[otherID] else { continue }
            for link in manifest.links where target(of: link, titles: titles) == cardID {
                let (label, order) = turnedLabel(link.relation)
                found[otherID] = ConceptNeighbour(id: otherID, title: title, label: label, why: link.why, order: order)
                break
            }
        }
        return found.values.sorted { ($0.order, $0.title.lowercased()) < ($1.order, $1.title.lowercased()) }
    }

    /// The label of a link this card makes.
    static func ownLabel(_ relation: ConceptLink.Relation) -> (String, Int) {
        switch relation {
        case .buildsOn: return ("Builds on", 0)
        case .closeUpOf: return ("Close-up of", 1)
        case .worksWith: return ("Works with", 2)
        case .leadsTo: return ("Leads to", 4)
        }
    }

    /// The label of a link another card makes to this one.
    static func turnedLabel(_ relation: ConceptLink.Relation) -> (String, Int) {
        switch relation {
        case .buildsOn: return ("Leads to", 4)
        case .leadsTo: return ("Builds on", 0)
        case .worksWith: return ("Works with", 2)
        case .closeUpOf: return ("Close-up", 3)
        }
    }
}

// MARK: - A source's cards, in the order they explain it

/// What the order and the source filter read of a concept card.
struct ConceptCardRef: Equatable, Identifiable, Sendable {
    let id: String
    let title: String
    /// The sources it is about; the first is the one it is listed with.
    let sourceIDs: [String]
    let createdAt: Date
    let updatedAt: Date
}

/// The order concept cards are shown and reviewed in. Several cards about one
/// source are made one after another, each building on the one before, so
/// they are a sequence: the order they were made in is the order they explain
/// the source in, and showing the newest first would run a paper's
/// explanation backwards. A source's cards therefore stay together and in
/// that order wherever cards are listed, and a list narrowed to one source is
/// that sequence alone.
///
/// The learner can choose another order for a source's cards, or have an
/// assistant set one (product owner, 2026-12-20: "i don't like the order of
/// the concept cards related to this source ... can you please change xyz").
/// The chosen order is one synced account Setting per source,
/// `concept.order.<source id>` (`Chosen`), so it follows the account and a
/// device reads one source's order by its key. It names cards by id: the
/// cards it names lead, in its order, and a card it does not name (one made
/// since) follows in the order it was made.
enum ConceptOrder {
    /// Which date puts one source's cards before another's.
    enum Recency: Sendable { case created, activity }

    /// The order cards were made in: the earlier first, then by id.
    static func madeBefore(_ lhs: ConceptCardRef, _ rhs: ConceptCardRef) -> Bool {
        lhs.createdAt != rhs.createdAt ? lhs.createdAt < rhs.createdAt : lhs.id < rhs.id
    }

    /// The order chosen for each source's cards, by the source's id in
    /// lower case: card ids, first to last. A source with no entry keeps the
    /// order its cards were made in.
    typealias Chosen = [String: [String]]

    /// How a chosen order is keyed: by the source's id in lower case, in the
    /// Setting's name and in `Chosen` alike.
    static func key(for sourceID: String) -> String {
        sourceID.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    /// Cards in the order they were made, put in a chosen order: the cards
    /// it names first, as it names them, then the rest as made. An id that
    /// names none of these cards is passed over, and a card named twice
    /// stands where it was named first.
    static func arranged(_ made: [ConceptCardRef], as chosen: [String]?) -> [ConceptCardRef] {
        guard let chosen, !chosen.isEmpty else { return made }
        var byID: [String: ConceptCardRef] = [:]
        for card in made { byID[card.id.lowercased()] = card }
        var placed = Set<String>()
        var result: [ConceptCardRef] = []
        for id in chosen {
            let key = id.lowercased()
            guard let card = byID[key], placed.insert(key).inserted else { continue }
            result.append(card)
        }
        return result + made.filter { !placed.contains($0.id.lowercased()) }
    }

    /// The cards about one source, in the order they explain it: every card
    /// that names the source, first or not.
    static func sequence(about sourceID: String, in cards: [ConceptCardRef], chosen: Chosen = [:]) -> [ConceptCardRef] {
        arranged(cards.filter { $0.sourceIDs.contains(sourceID) }.sorted(by: madeBefore), as: chosen[key(for: sourceID)])
    }

    /// A chosen order as its Setting holds it: the card ids as a JSON list.
    static func storedValue(_ cardIDs: [String]) -> String? {
        (try? JSONSerialization.data(withJSONObject: cardIDs, options: [.withoutEscapingSlashes]))
            .map { String(decoding: $0, as: UTF8.self) }
    }

    /// The card ids a stored row holds; nil for a row that is not a list of
    /// ids, and for an empty one.
    static func cardIDs(storedValue: Any?) -> [String]? {
        guard let text = storedValue as? String, let data = text.data(using: .utf8),
              let ids = (try? JSONSerialization.jsonObject(with: data)) as? [String] else { return nil }
        let kept = ids.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        return kept.isEmpty ? nil : kept
    }

    /// The chosen orders a family's rows hold, by source.
    static func chosen(rows: [String: Any?]) -> Chosen {
        var chosen: Chosen = [:]
        for (sourceID, value) in rows {
            if let ids = cardIDs(storedValue: value) { chosen[key(for: sourceID)] = ids }
        }
        return chosen
    }

    /// A step a card takes among its source's cards.
    enum Move: Sendable { case earlier, later, first, last }

    /// The order to keep after one card of `sequence` takes a step: every
    /// card's id, so the order holds whatever is made later. Nil when the
    /// card is not among them or already stands there.
    static func moving(_ cardID: String, _ move: Move, in sequence: [ConceptCardRef]) -> [String]? {
        var ids = sequence.map(\.id)
        guard let index = ids.firstIndex(where: { $0.lowercased() == cardID.lowercased() }) else { return nil }
        let target: Int
        switch move {
        case .earlier: target = index - 1
        case .later: target = index + 1
        case .first: target = 0
        case .last: target = ids.count - 1
        }
        guard target != index, ids.indices.contains(target) else { return nil }
        ids.insert(ids.remove(at: index), at: target)
        return ids
    }

    /// Every card once, a source's cards together and in the order they were
    /// made: the source with the newest card first. A card is listed with the
    /// first source it names; a card about no source stands alone.
    static func listing(
        _ cards: [ConceptCardRef],
        by recency: Recency = .created,
        chosen: Chosen = [:]
    ) -> [ConceptCardRef] {
        let sourcePrefix = "source:"
        var runs: [String: [ConceptCardRef]] = [:]
        for card in cards {
            runs[card.sourceIDs.first.map { sourcePrefix + $0 } ?? "card:" + card.id, default: []].append(card)
        }
        struct Run {
            let key: String
            let newest: Date
            let cards: [ConceptCardRef]
        }
        let ordered: [Run] = runs.map { key, run in
            let dates: [Date] = run.map { recency == .created ? $0.createdAt : $0.updatedAt }
            let order: [String]? = key.hasPrefix(sourcePrefix)
                ? chosen[self.key(for: String(key.dropFirst(sourcePrefix.count)))] : nil
            return Run(key: key, newest: dates.max() ?? .distantPast, cards: arranged(run.sorted(by: madeBefore), as: order))
        }
        .sorted { lhs, rhs in
            lhs.newest != rhs.newest ? lhs.newest > rhs.newest : lhs.key < rhs.key
        }
        return ordered.flatMap(\.cards)
    }

    /// A source some card is about, for the filter: how many cards name it
    /// and when the newest of them was made.
    struct SourceCount: Equatable, Identifiable, Sendable {
        let id: String
        let count: Int
        let newest: Date
    }

    /// Every source the cards name, the one explained most recently first.
    static func sources(of cards: [ConceptCardRef]) -> [SourceCount] {
        var counts: [String: (count: Int, newest: Date)] = [:]
        for card in cards {
            for sourceID in Set(card.sourceIDs) {
                let held = counts[sourceID] ?? (0, .distantPast)
                counts[sourceID] = (held.count + 1, max(held.newest, card.createdAt))
            }
        }
        let found: [SourceCount] = counts.map { SourceCount(id: $0.key, count: $0.value.count, newest: $0.value.newest) }
        return found.sorted { lhs, rhs in
            lhs.newest != rhs.newest ? lhs.newest > rhs.newest : lhs.id < rhs.id
        }
    }

    /// Where a card stands among the cards about a source: the one before it
    /// and the one after, for stepping through an explanation.
    struct Place: Equatable, Sendable {
        let sourceID: String
        /// Zero-based.
        let index: Int
        let count: Int
        let previous: String?
        let next: String?
    }

    /// The card's place among the cards about `sourceID`, or about the first
    /// source it names. Nil for a card about no source, a card that does not
    /// name the source, and a card that is the only one about it.
    static func place(
        of cardID: String,
        in cards: [ConceptCardRef],
        about sourceID: String? = nil,
        chosen: Chosen = [:]
    ) -> Place? {
        guard let card = cards.first(where: { $0.id == cardID }),
              let sourceID = sourceID ?? card.sourceIDs.first else { return nil }
        let sequence = sequence(about: sourceID, in: cards, chosen: chosen)
        guard sequence.count > 1, let index = sequence.firstIndex(where: { $0.id == cardID }) else { return nil }
        return Place(
            sourceID: sourceID,
            index: index,
            count: sequence.count,
            previous: index > 0 ? sequence[index - 1].id : nil,
            next: index + 1 < sequence.count ? sequence[index + 1].id : nil
        )
    }

    /// Going through the cards one at a time: the card one step before
    /// (`-1`) or after (`1`) `cardID` in `listed`, the cards as Concepts
    /// lists them now. Nil at the list's ends, where there is no card to
    /// step to. A card the list no longer holds (a search or a source filter
    /// left it out while it was on screen) steps to the list's first card,
    /// either way, so the learner is never stranded on it.
    static func step(from cardID: String, by direction: Int, in listed: [String]) -> String? {
        guard let index = listed.firstIndex(of: cardID) else { return listed.first }
        let target = index + direction
        return listed.indices.contains(target) && target != index ? listed[target] : nil
    }
}

// MARK: - Sets: cards in an order of their own

/// A named run of concept cards in an order the learner, or an assistant for
/// them, chose: a subject taught card by card, whatever sources the cards
/// came from (product owner, 2026-12-20, of 83 cards an assistant had put in
/// teaching order under six headings, as a Page of links: "you should be
/// able to give those concept cards a better home than it has right now;
/// where it's just a page with links"). `ConceptOrder` cannot hold that: it
/// orders the cards about one source, and a set's cards are about many.
///
/// Concepts lists each set under its name, in the sets' order and each
/// set's cards in theirs, ahead of the cards in no set, and One by One walks
/// them that way. A set is one synced account Setting, `concept.set.<set
/// id>`, so it follows the account, and a set changed on one device never
/// overwrites another set changed elsewhere. A card has one home: it is in
/// at most one set.
struct ConceptSet: Equatable, Identifiable, Sendable {
    /// Lower-case, and the tail of the Setting's name.
    let id: String
    var name: String
    /// The cards, first to last. An id whose card is gone is passed over
    /// wherever cards are listed.
    var cardIDs: [String]
    /// Where the set stands among the sets, the lowest first.
    var position: Double
    /// The cards this set opens from, each in some other set: under such a
    /// card the set is a deeper run the learner can go into and come back
    /// from (product owner, 2026-12-25: "a row at the top of sequential cards,
    /// then under each card there can be one or more sequences of cards that
    /// explain concepts", with no limit on how many or how deep). Empty for a
    /// set that stands at the top. `ConceptWeb` reads the whole of it.
    var opensFrom: [String] = []
}

enum ConceptSets {
    /// An id for a new set.
    static func newID() -> String { "set-" + UUID().uuidString.lowercased().prefix(8) }

    static func key(for id: String) -> String {
        id.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    /// A name as it is kept: trimmed, on one line.
    static func cleanName(_ name: String) -> String {
        name.split(whereSeparator: \.isNewline).joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// A set as its Setting holds it: `{"name", "cards", "position"}`, with
    /// `"opens_from"` for a set that opens from cards.
    static func storedValue(_ set: ConceptSet) -> String? {
        var object: [String: Any] = ["name": set.name, "cards": set.cardIDs, "position": set.position]
        if !set.opensFrom.isEmpty { object["opens_from"] = set.opensFrom }
        return (try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys, .withoutEscapingSlashes]))
            .map { String(decoding: $0, as: UTF8.self) }
    }

    /// The set a stored row holds; nil for a row that is not one, and for a
    /// set with no name.
    static func set(id: String, storedValue: Any?) -> ConceptSet? {
        guard let text = storedValue as? String, let data = text.data(using: .utf8),
              let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return nil }
        let name = cleanName(object["name"] as? String ?? "")
        guard !name.isEmpty else { return nil }
        func ids(_ field: String) -> [String] {
            (object[field] as? [String] ?? [])
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
        }
        return ConceptSet(
            id: key(for: id), name: name, cardIDs: ids("cards"),
            position: (object["position"] as? NSNumber)?.doubleValue ?? 0,
            opensFrom: ids("opens_from")
        )
    }

    /// The sets a family's rows hold, in their order (`inOrder`), each card
    /// in the first set that names it.
    static func listed(rows: [String: Any?]) -> [ConceptSet] {
        oneHomeEach(inOrder(rows.compactMap { set(id: $0.key, storedValue: $0.value) }))
    }

    /// Sets by position, then by name, then by id.
    static func inOrder(_ sets: [ConceptSet]) -> [ConceptSet] {
        sets.sorted { lhs, rhs in
            if lhs.position != rhs.position { return lhs.position < rhs.position }
            let order = lhs.name.localizedStandardCompare(rhs.name)
            return order != .orderedSame ? order == .orderedAscending : lhs.id < rhs.id
        }
    }

    /// Every card in one set only: the first that names it, where it is
    /// named first. Two devices can each file a card while apart.
    static func oneHomeEach(_ sets: [ConceptSet]) -> [ConceptSet] {
        var placed = Set<String>()
        return sets.map { set in
            var kept = set
            kept.cardIDs = set.cardIDs.filter { placed.insert($0.lowercased()).inserted }
            return kept
        }
    }

    /// The set a card is in.
    static func home(of cardID: String, in sets: [ConceptSet]) -> ConceptSet? {
        let key = cardID.lowercased()
        return sets.first { $0.cardIDs.contains { $0.lowercased() == key } }
    }

    /// One heading's worth of a list of cards: a set's cards, or (`set`
    /// nil) the cards in no set.
    struct Run: Equatable, Sendable {
        let set: ConceptSet?
        let cardIDs: [String]
    }

    /// `listed` (the cards a list shows, in its own order) under the sets:
    /// each set that holds any of them, in the sets' order with its cards in
    /// the set's, then the cards in no set as they were listed. A set none
    /// of whose cards are listed has no run.
    static func runs(of listed: [String], in sets: [ConceptSet]) -> [Run] {
        var byKey: [String: String] = [:]
        for id in listed where byKey[id.lowercased()] == nil { byKey[id.lowercased()] = id }
        var placed = Set<String>()
        var runs: [Run] = []
        for set in sets {
            var ids: [String] = []
            for cardID in set.cardIDs {
                let key = cardID.lowercased()
                guard let id = byKey[key], placed.insert(key).inserted else { continue }
                ids.append(id)
            }
            if !ids.isEmpty { runs.append(Run(set: set, cardIDs: ids)) }
        }
        let rest = listed.filter { !placed.contains($0.lowercased()) }
        if !rest.isEmpty { runs.append(Run(set: nil, cardIDs: rest)) }
        return runs
    }

    /// `listed` in the order the sets give it (`runs`): what One by One
    /// steps through.
    static func arranged(_ listed: [String], in sets: [ConceptSet]) -> [String] {
        runs(of: listed, in: sets).flatMap(\.cardIDs)
    }

    // MARK: Changes

    /// The sets after `cardIDs` are filed in one of them, at its end and in
    /// the order given: a card already there stays where it stands, and a
    /// card in another set leaves it.
    static func adding(_ cardIDs: [String], to setID: String, in sets: [ConceptSet]) -> [ConceptSet] {
        let target = key(for: setID)
        let moved = Set(cardIDs.map { $0.lowercased() })
        return sets.map { set in
            var changed = set
            if set.id == target {
                var held = Set(set.cardIDs.map { $0.lowercased() })
                changed.cardIDs = set.cardIDs + cardIDs.filter { held.insert($0.lowercased()).inserted }
            } else {
                changed.cardIDs = set.cardIDs.filter { !moved.contains($0.lowercased()) }
            }
            return changed
        }
    }

    /// The sets after `cardIDs` are the whole of one of them, in the order
    /// given, each named once: those cards leave any other set.
    static func setting(_ cardIDs: [String], as setID: String, in sets: [ConceptSet]) -> [ConceptSet] {
        let target = key(for: setID)
        var seen = Set<String>()
        let unique = cardIDs.filter { seen.insert($0.lowercased()).inserted }
        return sets.map { set in
            var changed = set
            changed.cardIDs = set.id == target ? unique : set.cardIDs.filter { !seen.contains($0.lowercased()) }
            return changed
        }
    }

    /// The sets after `cardIDs` are in none of them.
    static func removing(_ cardIDs: [String], from sets: [ConceptSet]) -> [ConceptSet] {
        let gone = Set(cardIDs.map { $0.lowercased() })
        return sets.map { set in
            var changed = set
            changed.cardIDs = set.cardIDs.filter { !gone.contains($0.lowercased()) }
            return changed
        }
    }

    /// The sets, in order, after one of them is put at `index` (zero-based,
    /// held within the list): every set's position is its place, 1 up.
    static func placing(_ setID: String, at index: Int, in sets: [ConceptSet]) -> [ConceptSet] {
        var ordered = inOrder(sets)
        guard let from = ordered.firstIndex(where: { $0.id == key(for: setID) }) else { return ordered }
        let moved = ordered.remove(at: from)
        ordered.insert(moved, at: min(max(index, 0), ordered.count))
        return ordered.enumerated().map { place, set in
            var numbered = set
            numbered.position = Double(place + 1)
            return numbered
        }
    }

    /// The position a set made now takes: after every other.
    static func nextPosition(in sets: [ConceptSet]) -> Double {
        (sets.map(\.position).max() ?? 0) + 1
    }
}

// MARK: - Webs: sets that open from cards

/// A card of a map, with the rows of cards that open under it.
struct ConceptMapCard: Equatable, Identifiable, Sendable {
    let id: String
    var rows: [ConceptMapRow] = []
}

/// A row of cards under a card of a map.
struct ConceptMapRow: Equatable, Identifiable, Sendable {
    let id: String
    let name: String
    /// What a click on its name opens.
    let firstCardID: String
    /// Empty for a row already drawn under another card.
    let cards: [ConceptMapCard]

    /// How many cards it holds, with everything under them.
    var cardCount: Int { cards.reduce(cards.count) { $0 + $1.rows.reduce(0) { $0 + $1.cardCount } } }
}

/// The sets as a web: which stand at the top, and which open from a card,
/// under it, as deep as they go. It is worked out from the sets each time and
/// never stored, so it can not disagree with them.
///
/// Every set with a card is somewhere in it. A set whose cards to open from
/// are gone, or are in no set, stands at the top again, and so does the first
/// of a ring of sets that only open from each other. A set may open from
/// several cards, in one web or in many. A book is hundreds of cards here, so
/// each question is answered from an index made once.
struct ConceptWeb: Sendable {
    /// Every set with a card to show, in the sets' order.
    let sets: [ConceptSet]
    /// The sets Concepts lists: those that open from no card in another set.
    let top: [ConceptSet]
    private let byID: [String: ConceptSet]
    /// The set each card is in, by the card's id in lower case.
    private let homes: [String: String]
    /// The sets each card opens, in the sets' order, by the card's id in lower case.
    private let opened: [String: [String]]
    /// The card each set below the top is first reached from.
    private let reachedFrom: [String: String]

    /// `held` is the cards there are to show; nil takes every card a set
    /// names. A card not held is passed over.
    init(_ all: [ConceptSet], held: Set<String>? = nil) {
        let present = held.map { Set($0.map { $0.lowercased() }) }
        let sets = ConceptSets.oneHomeEach(ConceptSets.inOrder(all)).compactMap { set -> ConceptSet? in
            var kept = set
            if let present { kept.cardIDs = set.cardIDs.filter { present.contains($0.lowercased()) } }
            return kept.cardIDs.isEmpty ? nil : kept
        }
        var homes: [String: String] = [:]
        for set in sets { for card in set.cardIDs { homes[card.lowercased()] = set.id } }
        var opened: [String: [String]] = [:]
        var hasOpener = Set<String>()
        for set in sets {
            var named = Set<String>()
            for card in set.opensFrom {
                let key = card.lowercased()
                guard let home = homes[key], home != set.id, named.insert(key).inserted else { continue }
                opened[key, default: []].append(set.id)
                hasOpener.insert(set.id)
            }
        }
        let byID = Dictionary(sets.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        // Down from the sets nothing opens; then, for each set still not
        // reached (a ring), from the first of them.
        var top = Set<String>()
        var reached = Set<String>()
        var reachedFrom: [String: String] = [:]
        func descend(from start: String) {
            top.insert(start)
            reached.insert(start)
            var waiting = [start]
            var next = 0
            while next < waiting.count {
                for card in byID[waiting[next]]?.cardIDs ?? [] {
                    for id in opened[card.lowercased()] ?? [] where reached.insert(id).inserted {
                        reachedFrom[id] = card
                        waiting.append(id)
                    }
                }
                next += 1
            }
        }
        for set in sets where !hasOpener.contains(set.id) { descend(from: set.id) }
        for set in sets where !reached.contains(set.id) { descend(from: set.id) }
        self.sets = sets
        self.top = sets.filter { top.contains($0.id) }
        self.byID = byID
        self.homes = homes
        self.opened = opened
        self.reachedFrom = reachedFrom
    }

    func set(_ id: String) -> ConceptSet? { byID[ConceptSets.key(for: id)] }

    /// The set a card is in.
    func home(of cardID: String) -> ConceptSet? { homes[cardID.lowercased()].flatMap { byID[$0] } }

    /// The sets that open under a card, in order.
    func opened(from cardID: String) -> [ConceptSet] {
        (opened[cardID.lowercased()] ?? []).compactMap { byID[$0] }
    }

    /// The card a set is gone back to when it was not come to from one: the
    /// first that opens it on the way down from the top. Nil at the top.
    func opener(of setID: String) -> String? { reachedFrom[ConceptSets.key(for: setID)] }

    /// The card to go back to from `cardID`. `trail` is the cards the learner
    /// went deeper from, the last one last; one that does not open the set
    /// now shown is stale and passed over.
    func back(from cardID: String, trail: [String] = []) -> String? {
        guard let home = home(of: cardID) else { return nil }
        if let last = trail.last, opened(from: last).contains(where: { $0.id == home.id }) { return last }
        return opener(of: home.id)
    }

    /// One row of cards over an open card (`strips`).
    struct Strip: Equatable, Identifiable, Sendable {
        enum Place: Equatable, Sendable {
            /// A row above the open card's, on the way down to it.
            case path
            /// The row the open card is in.
            case current
            /// A set that opens under the open card.
            case below
        }

        /// Unique among the rows: on a path round a ring, a set has a row each time.
        let id: String
        let set: ConceptSet
        let place: Place
        /// The row's card that is open or was gone deeper from; nil for a row below.
        let cardID: String?
        /// The cards gone deeper from to reach this row, the last one last: the trail once one
        /// of its cards is opened.
        let openers: [String]
        /// The row's cards with sets under them, in lower case.
        let leads: Set<String>
    }

    /// The rows over an open card (product owner, 2026-12-26: "there should be new rows that can
    /// basically expand with the sequences that are downstream of this page; and there can be
    /// arbitrarily many recursively"): one for each set on the way down to it from the top, its
    /// own among them, then one for each set that opens under it. `trail` is as for `back`. None
    /// for a card in no set, or alone in a set with nothing over or under it.
    func strips(of cardID: String, trail: [String] = []) -> [Strip] {
        guard let home = home(of: cardID) else { return [] }
        var path = [(set: home, card: cardID)]
        var trail = trail
        while let from = back(from: path[path.count - 1].card, trail: trail), let above = self.home(of: from) {
            if trail.last == from { trail.removeLast() } else { trail = [] }
            path.append((above, from))
        }
        path.reverse()
        var strips: [Strip] = []
        var openers: [String] = []
        func add(_ set: ConceptSet, _ place: Strip.Place, _ card: String?) {
            strips.append(Strip(
                id: "\(openers.count):\(set.id)", set: set, place: place, cardID: card, openers: openers,
                leads: Set(set.cardIDs.map { $0.lowercased() }.filter { opened[$0] != nil })
            ))
        }
        for (index, step) in path.enumerated() {
            add(step.set, index == path.count - 1 ? .current : .path, step.card)
            openers.append(step.card)
        }
        for set in opened(from: cardID) { add(set, .below, nil) }
        return strips.count == 1 && home.cardIDs.count == 1 ? [] : strips
    }

    /// The top set a set is under, itself for one at the top.
    func root(of setID: String) -> ConceptSet? {
        var current = ConceptSets.key(for: setID)
        while let card = reachedFrom[current], let above = homes[card.lowercased()] { current = above }
        return byID[current]
    }

    /// One line of a web read from the top down.
    struct Row: Equatable, Identifiable, Sendable {
        /// Unique in the outline: a set that opens from two cards has two rows.
        let id: String
        let set: ConceptSet
        /// 0 for the set the outline starts at.
        let level: Int
        /// The card it opens from here; nil for the set the outline starts at.
        let from: String?
        /// The set has a row above with what is under it: this one only points there.
        let isRepeat: Bool
    }

    /// A set and every set under it, each after the card it opens from, in the
    /// order they are read.
    func outline(of setID: String) -> [Row] {
        guard let start = set(setID) else { return [] }
        var rows: [Row] = []
        var seen = Set<String>()
        var waiting: [(set: ConceptSet, level: Int, from: String?)] = [(start, 0, nil)]
        while let next = waiting.popLast() {
            let isFirst = seen.insert(next.set.id).inserted
            rows.append(Row(id: "\(rows.count):\(next.set.id)", set: next.set, level: next.level, from: next.from, isRepeat: !isFirst))
            guard isFirst else { continue }
            let below = next.set.cardIDs.flatMap { card in opened(from: card).map { (set: $0, level: next.level + 1, from: Optional(card)) } }
            waiting.append(contentsOf: below.reversed())
        }
        return rows
    }

    /// A set's cards as the map draws them (`ConceptCardMap`): each with the sets that open under
    /// it, and those sets' cards with theirs. A set that opens under several cards has its cards
    /// under the first; under the others only its name stands.
    func map(of setID: String) -> [ConceptMapCard] {
        guard let start = set(setID) else { return [] }
        var shown: Set<String> = [start.id]
        func cards(of set: ConceptSet) -> [ConceptMapCard] {
            set.cardIDs.map { id in
                ConceptMapCard(id: id, rows: opened(from: id).map { below in
                    let isFirst = shown.insert(below.id).inserted
                    return ConceptMapRow(
                        id: below.id, name: below.name, firstCardID: below.cardIDs.first ?? id,
                        cards: isFirst ? cards(of: below) : []
                    )
                })
            }
        }
        return cards(of: start)
    }

    /// How many cards are in the sets under a set, each counted once.
    func deeperCount(under setID: String) -> Int {
        outline(of: setID).dropFirst().filter { !$0.isRepeat }.reduce(0) { $0 + $1.set.cardIDs.count }
    }

    /// "8 cards", or "8 cards, 41 deeper" for a set with sets under it.
    func countText(of set: ConceptSet) -> String {
        let count = set.cardIDs.count
        let own = count == 1 ? "1 card" : "\(count) cards"
        let deeper = deeperCount(under: set.id)
        return deeper == 0 ? own : "\(own), \(deeper) deeper"
    }

    /// The cards of `listed` that ← and → step through from `cardID`: its own
    /// set's, for a set that opens from a card, so the end of a deeper run
    /// never runs on into another; else the top sets' cards and those in no set.
    func walk(from cardID: String, in listed: [String]) -> [String] {
        let atTop = Set(top.map(\.id))
        if let home = home(of: cardID), !atTop.contains(home.id) {
            let held = Set(listed.map { $0.lowercased() })
            return home.cardIDs.filter { held.contains($0.lowercased()) }
        }
        return listed.filter { card in homes[card.lowercased()].map(atTop.contains) ?? true }
    }
}

/// Changes to the sets of a web, asked for together and made together or not
/// at all (`edit_concept_web`; product owner, 2026-12-25: "I should be able to
/// easily tell AI what to change about the whole web of cards and you should
/// have all the tools to make those edits").
enum ConceptWebEdit {
    struct Refusal: Error, Equatable { let message: String }

    struct Outcome: Equatable, Sendable {
        var sets: [ConceptSet]
        /// What each change did, in words, in order.
        var log: [String]
        /// The ids given to new sets, by the name a later change used for them.
        var made: [String: String]
        /// Sets left with no card, which are not kept.
        var emptied: [ConceptSet]
    }

    /// `sets` after `changes`, first to last. `card` finds a card's id from
    /// what the caller called it, nil for one that is not the learner's own
    /// concept card.
    static func applying(_ changes: [[String: Any]], to sets: [ConceptSet], card: (String) -> String?) throws -> Outcome {
        guard !changes.isEmpty else { throw Refusal(message: "changes is empty. Pass at least one change.") }
        var sets = ConceptSets.inOrder(sets)
        var log: [String] = []
        var made: [String: String] = [:]
        for (index, change) in changes.enumerated() {
            let label = "Change \(index + 1)"
            func refuse(_ why: String) -> Refusal { Refusal(message: "\(label): \(why) Nothing was changed.") }
            func text(_ field: String) throws -> String? {
                guard let raw = change[field] else { return nil }
                guard let value = raw as? String else { throw refuse("\(field) must be text.") }
                return value.trimmingCharacters(in: .whitespacesAndNewlines)
            }
            func cards(_ field: String) throws -> [String]? {
                guard let raw = change[field] else { return nil }
                guard let handles = raw as? [String] else { throw refuse("\(field) must be a list of cards.") }
                var seen = Set<String>()
                var ids: [String] = []
                for handle in handles {
                    guard let id = card(handle) else { throw refuse("\(handle) is not an animated slide of the learner's own.") }
                    guard seen.insert(id.lowercased()).inserted else { throw refuse("\(handle) is named twice in \(field).") }
                    ids.append(id)
                }
                return ids
            }
            func found(_ field: String) throws -> Int {
                guard let handle = try text(field), !handle.isEmpty else { throw refuse("\(field) is missing.") }
                let key = made[handle] ?? ConceptSets.key(for: handle)
                if let at = sets.firstIndex(where: { $0.id == key }) { return at }
                let named = sets.indices.filter { sets[$0].name.compare(handle, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame }
                guard named.count == 1 else {
                    throw refuse(named.isEmpty ? "No set answers to \(handle)." : "Several sets are called \(handle); pass the set_id.")
                }
                return named[0]
            }
            /// Puts the set where before or after says, among all the sets.
            func place(_ id: String) throws {
                let fields = ["before", "after"].filter { change[$0] != nil }
                guard let field = fields.first else { return }
                guard fields.count == 1 else { throw refuse("Pass before or after, not both.") }
                let other = sets[try found(field)].id
                guard other != id else { throw refuse("A set can not stand \(field) itself.") }
                let rest = sets.filter { $0.id != id }
                let at = rest.firstIndex { $0.id == other } ?? 0
                sets = ConceptSets.placing(id, at: field == "before" ? at : at + 1, in: sets)
            }
            func openFrom(_ id: String) throws {
                guard let from = try cards("opens_from"), let at = sets.firstIndex(where: { $0.id == id }) else { return }
                sets[at].opensFrom = from
            }
            func cleanName() throws -> String? {
                guard let name = try text("name").map(ConceptSets.cleanName) else { return nil }
                guard !name.isEmpty else { throw refuse("name is empty.") }
                return name
            }
            let action = try text("action") ?? ""
            let known: Set<String>
            switch action {
            case "create_set": known = ["name", "cards", "opens_from", "before", "after", "as"]
            case "change_set": known = ["set", "name", "cards", "opens_from", "before", "after"]
            case "move_cards": known = ["cards", "set", "before_card", "after_card"]
            case "remove_cards": known = ["cards"]
            case "delete_set": known = ["set"]
            default: throw refuse("action must be create_set, change_set, move_cards, remove_cards or delete_set.")
            }
            // A field that does nothing here is a change the caller believes was made.
            if let stray = change.keys.filter({ $0 != "action" && !known.contains($0) }).sorted().first {
                throw refuse("\(action) takes no \(stray).")
            }
            switch action {
            case "create_set":
                guard let name = try cleanName() else { throw refuse("A new set needs a name.") }
                let set = ConceptSet(id: ConceptSets.newID(), name: name, cardIDs: [], position: ConceptSets.nextPosition(in: sets))
                sets.append(set)
                if let handle = try text("as"), !handle.isEmpty {
                    guard made[handle] == nil else { throw refuse("\(handle) already names a set made here.") }
                    made[handle] = set.id
                }
                if let ids = try cards("cards") { sets = ConceptSets.setting(ids, as: set.id, in: sets) }
                try openFrom(set.id)
                try place(set.id)
                log.append("Made \u{201C}\(name)\u{201D}")
            case "change_set":
                let at = try found("set")
                let id = sets[at].id
                let name = sets[at].name
                guard change.keys.contains(where: { $0 != "action" && $0 != "set" }) else { throw refuse("It changes nothing.") }
                if let renamed = try cleanName() { sets[at].name = renamed }
                if let ids = try cards("cards") { sets = ConceptSets.setting(ids, as: id, in: sets) }
                try openFrom(id)
                try place(id)
                log.append("Changed \u{201C}\(name)\u{201D}")
            case "move_cards":
                let id = sets[try found("set")].id
                guard let ids = try cards("cards"), !ids.isEmpty else { throw refuse("cards is missing.") }
                let fields = ["before_card", "after_card"].filter { change[$0] != nil }
                guard fields.count < 2 else { throw refuse("Pass before_card or after_card, not both.") }
                sets = ConceptSets.removing(ids, from: sets)
                guard let at = sets.firstIndex(where: { $0.id == id }) else { throw refuse("No set answers to \(id).") }
                var spot = sets[at].cardIDs.count
                if let field = fields.first {
                    let handle = try text(field) ?? ""
                    guard let beside = card(handle)?.lowercased(),
                          let index = sets[at].cardIDs.firstIndex(where: { $0.lowercased() == beside }) else {
                        throw refuse("\(handle) is not another card in \u{201C}\(sets[at].name)\u{201D}.")
                    }
                    spot = field == "before_card" ? index : index + 1
                }
                sets[at].cardIDs.insert(contentsOf: ids, at: spot)
                log.append("Moved \(ids.count == 1 ? "1 card" : "\(ids.count) cards") to \u{201C}\(sets[at].name)\u{201D}")
            case "remove_cards":
                guard let ids = try cards("cards"), !ids.isEmpty else { throw refuse("cards is missing.") }
                sets = ConceptSets.removing(ids, from: sets)
                log.append("Took \(ids.count == 1 ? "1 card" : "\(ids.count) cards") out of the sets")
            default:
                let gone = sets.remove(at: try found("set"))
                log.append("Deleted the set \u{201C}\(gone.name)\u{201D}; its cards stay")
            }
        }
        for set in sets {
            let own = Set(set.cardIDs.map { $0.lowercased() })
            if set.opensFrom.contains(where: { own.contains($0.lowercased()) }) {
                throw Refusal(message: "\u{201C}\(set.name)\u{201D} would open from one of its own cards. A set opens from a card in another set. Nothing was changed.")
            }
        }
        return Outcome(sets: sets.filter { !$0.cardIDs.isEmpty }, log: log, made: made, emptied: sets.filter(\.cardIDs.isEmpty))
    }
}

/// The sets as they were before an assistant changed them, so the change can
/// be taken back: only the sets it touched, each as its Setting held it.
struct ConceptSetChange: Codable, Equatable, Sendable {
    let id: String
    let at: Date
    let summary: String
    /// Each touched set's stored value before and after; nil where there was
    /// no such set.
    let before: [String: String?]
    let after: [String: String?]

    static let kept = 20

    static func between(_ old: [ConceptSet], _ new: [ConceptSet], summary: String, at: Date = Date()) -> ConceptSetChange? {
        let was = Dictionary(old.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let now = Dictionary(new.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var before: [String: String?] = [:]
        var after: [String: String?] = [:]
        for id in Set(was.keys).union(now.keys) where was[id] != now[id] {
            before[id] = .some(was[id].flatMap(ConceptSets.storedValue))
            after[id] = .some(now[id].flatMap(ConceptSets.storedValue))
        }
        guard !before.isEmpty else { return nil }
        return ConceptSetChange(id: "edit-" + UUID().uuidString.lowercased().prefix(8), at: at, summary: summary, before: before, after: after)
    }

    /// `sets` with the change taken back; nil when a set it touched was
    /// changed again since, which taking it back would lose.
    func undone(in sets: [ConceptSet]) -> [ConceptSet]? {
        let now = Dictionary(sets.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        for (id, value) in after {
            guard now[id] == value.flatMap({ ConceptSets.set(id: id, storedValue: $0) }) else { return nil }
        }
        let back = before.compactMap { id, value in value.flatMap { ConceptSets.set(id: id, storedValue: $0) } }
        return ConceptSets.inOrder(sets.filter { before[$0.id] == nil } + back)
    }
}

// MARK: - A card's page in another app's browser

/// What ForeverLM adds to a concept card's page where the card is opened
/// outside the app: at its address on this Mac, `http://127.0.0.1:<port>/<card
/// id>/`, in the in-app browser of Codex or ChatGPT or any browser (product
/// owner, 2026-12-20: "also make sure the design within the within-codex app
/// foreverlm viewer is also nice"). There the page stood alone, a picture
/// with none of what the app shows around it. The caption gives it the same
/// three things, in one floating strip at the foot of the page: the words
/// that say what the picture shows, the sources it explains (each a link
/// that opens the source in ForeverLM), and the card before and after it in
/// its set or among its source's cards.
///
/// It is markup only, in a shadow tree of its own, so the page's styles do
/// not reach it and it runs no script on the page; its × folds it away. A
/// request with `bare=1` gets the page as stored, for an assistant checking
/// its own drawing.
struct ConceptCardCaption: Equatable, Sendable {
    struct Source: Equatable, Sendable {
        let id: String
        let title: String
    }

    /// Where the card stands among the cards it is taught with.
    struct Place: Equatable, Sendable {
        /// The set's name, or the source's title.
        let name: String
        /// One-based.
        let number: Int
        let count: Int
        let previousID: String?
        let nextID: String?
    }

    let title: String
    /// What the picture shows, in a sentence or two; nil when the page says
    /// it itself (`ConceptCardPoint`).
    let point: String?
    let sources: [Source]
    let place: Place?

    /// Nothing to add: no words, no source, no neighbour.
    var isEmpty: Bool { (point ?? "").isEmpty && sources.isEmpty && place == nil }

    /// The card a request path asks for the page of: `/<id>/` or
    /// `/<id>/index.html`, the only page the caption is added to. Nil for a
    /// file of the card's and for any other path.
    static func cardID(forEntryPath path: String) -> String? {
        let segments = path.split(separator: "/", omittingEmptySubsequences: true)
        guard segments.count == 1 || (segments.count == 2 && segments[1].lowercased() == "index.html") else { return nil }
        return segments.first.map { String($0).lowercased() }
    }

    /// Whether the request asks for the page alone.
    static func asksForBarePage(query: String) -> Bool {
        query.split(separator: "&").contains { $0 == "bare=1" || $0 == "bare" }
    }

    /// `page` with the caption in it: before the end of its body, or at the
    /// end of a page with no closing tag.
    func adding(to page: String) -> String {
        guard !isEmpty else { return page }
        let caption = html
        if let end = page.range(of: "</body>", options: [.caseInsensitive, .backwards]) {
            return page.replacingCharacters(in: end.lowerBound..<end.lowerBound, with: caption)
        }
        return page + caption
    }

    static func escaped(_ text: String) -> String {
        text.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
    }

    private static func pathSegment(_ id: String) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-_.~")
        return id.addingPercentEncoding(withAllowedCharacters: allowed) ?? ""
    }

    private static func step(_ glyph: String, to cardID: String?, label: String) -> String {
        guard let cardID, !pathSegment(cardID).isEmpty else {
            return "<span class=\"b off\" aria-hidden=\"true\">\(glyph)</span>"
        }
        return "<a class=\"b\" href=\"../\(pathSegment(cardID.lowercased()))/\" title=\"\(label)\" aria-label=\"\(label)\">\(glyph)</a>"
    }

    var html: String {
        var head = ""
        if let place {
            head += Self.step("\u{2039}", to: place.previousID, label: "Previous Card")
            head += Self.step("\u{203A}", to: place.nextID, label: "Next Card")
            head += "<span class=\"p\">\(place.number) of \(place.count)</span>"
            head += "<span class=\"g\">\(Self.escaped(place.name))</span>"
        } else {
            head += "<span class=\"g\">\(Self.escaped(title))</span>"
        }
        var body = "<div class=\"r\">\(head)<label class=\"b x\" for=\"h\" title=\"Hide\">\u{00D7}</label></div>"
        if let point, !point.isEmpty {
            body += "<div class=\"t\">\(Self.escaped(point))</div>"
        }
        if !sources.isEmpty {
            let chips = sources.map { source in
                "<a href=\"https://foreverlm.com/open/source/\(Self.pathSegment(source.id))\" target=\"_blank\" rel=\"noopener\" title=\"Open in ForeverLM\">\(Self.escaped(source.title))</a>"
            }
            body += "<div class=\"s\">\(chips.joined())</div>"
        }
        // What the folded strip says: where the card stands, or what it is.
        let folded = Self.escaped(place.map { "\($0.number) of \($0.count)" } ?? "About this card")
        return """
        <div data-foreverlm-site-mark data-foreverlm-card-caption><template shadowrootmode="open"><style>\(Self.style)</style>\
        <div class="w"><input type="checkbox" id="h" aria-label="Hide the card's caption">\
        <div class="c">\(body)</div>\
        <label class="o" for="h" title="Show the card's words and sources">\(folded)</label>\
        </div></template></div>
        """
    }

    /// One strip, floating at the foot of the page and no wider than it;
    /// light or dark with the system. Nothing in it can grow the page.
    static let style = """
    :host{all:initial}\
    .w{position:fixed;left:0;right:0;bottom:10px;display:flex;justify-content:center;pointer-events:none;\
    z-index:2147483000;font:13px/1.4 -apple-system,BlinkMacSystemFont,"Segoe UI",sans-serif;color:#1d1d1f}\
    #h{position:absolute;opacity:0;pointer-events:none}\
    .c,.o{pointer-events:auto;box-sizing:border-box;background:rgba(255,255,255,.93);border:1px solid rgba(0,0,0,.1);\
    box-shadow:0 6px 24px rgba(0,0,0,.14);-webkit-backdrop-filter:blur(14px);backdrop-filter:blur(14px)}\
    .c{width:max-content;max-width:min(860px,calc(100vw - 20px));padding:7px 8px 9px 12px;border-radius:14px}\
    .r{display:flex;align-items:center;gap:6px;min-width:0}\
    a{color:inherit;text-decoration:none}\
    .b{flex:none;display:inline-flex;align-items:center;justify-content:center;width:24px;height:24px;border-radius:7px;\
    color:#555;font-size:17px;line-height:1}\
    a.b:hover,.x:hover{background:rgba(0,0,0,.07)}\
    .off{opacity:.3}\
    .p{flex:none;color:#6e6e73;white-space:nowrap;font-variant-numeric:tabular-nums}\
    .g{flex:1 1 auto;min-width:0;font-weight:600;white-space:nowrap;overflow:hidden;text-overflow:ellipsis}\
    .x{margin-left:auto;cursor:pointer}\
    .t{margin:4px 4px 0 0;display:-webkit-box;-webkit-line-clamp:3;-webkit-box-orient:vertical;overflow:hidden}\
    .s{display:flex;flex-wrap:wrap;gap:6px;margin:7px 4px 0 0}\
    .s a{max-width:280px;overflow:hidden;text-overflow:ellipsis;white-space:nowrap;padding:2px 9px;border-radius:999px;\
    background:rgba(0,0,0,.06);font-size:12px;color:#3a3a3c}\
    .s a:hover{background:rgba(0,0,0,.11)}\
    .o{display:none;margin-left:auto;margin-right:10px;padding:3px 10px;border-radius:999px;cursor:pointer;font-size:12px;\
    color:#3a3a3c;font-variant-numeric:tabular-nums}\
    #h:checked~.c{display:none}\
    #h:checked~.o{display:inline-flex}\
    #h:focus-visible~.c .x,#h:focus-visible~.o{outline:2px solid #0a84ff;outline-offset:1px}\
    @media (prefers-color-scheme:dark){\
    .w{color:#f5f5f7}\
    .c,.o{background:rgba(44,44,46,.92);border-color:rgba(255,255,255,.14)}\
    .b{color:#c7c7cc}.p{color:#a1a1a6}\
    a.b:hover,.x:hover{background:rgba(255,255,255,.12)}\
    .s a,.o{color:#e5e5ea}.s a{background:rgba(255,255,255,.12)}\
    .s a:hover{background:rgba(255,255,255,.2)}}\
    @media print{.w{display:none}}
    """
}

// MARK: - The words beside a card

/// A picture alone can leave its point unsaid (product owner, 2026-12-20, of
/// a card drawn with labels only: "there still has to be some relevant text;
/// either besides the image or inside the image. something still needs to
/// make the point. but it can't be a 'wall of text'"). Every card is saved
/// with a sentence or two saying what it shows (`save_animation`'s
/// description), and that is shown beside the picture wherever the card is.
///
/// The description is kept as the head of the card's text copy, which
/// `MCPDataStore.animationTextCopy` writes as the description, then what the
/// page says, then "About: " and the sources' names. This reads it back out.
enum ConceptCardPoint {
    /// The paragraph a text copy ends on when the card names sources.
    static let sourcesPrefix = "About: "

    /// The description a card was saved with, given its text copy and what
    /// its page says now (`LocalSite.visibleText`). Nil when it was saved
    /// with none, and when the copy is not laid out as it was written (the
    /// learner reloaded it from the rendered page): nothing is guessed.
    static func point(inTextCopy copy: String, pageText: String) -> String? {
        var rest = copy.trimmingCharacters(in: .whitespacesAndNewlines)
        if let last = rest.range(of: "\n\n", options: .backwards), rest[last.upperBound...].hasPrefix(sourcesPrefix) {
            rest = String(rest[..<last.lowerBound])
        } else if rest.hasPrefix(sourcesPrefix), !rest.contains("\n\n") {
            return nil
        }
        let page = pageText.trimmingCharacters(in: .whitespacesAndNewlines)
        if page.isEmpty { return rest.isEmpty ? nil : rest }
        guard rest != page, rest.hasSuffix("\n\n" + page) else { return nil }
        let point = rest.dropLast(page.count + 2).trimmingCharacters(in: .whitespacesAndNewlines)
        return point.isEmpty ? nil : point
    }

    /// Whether the page already says the point in its own words, so saying
    /// it again beside the page would repeat it: case and spacing ignored.
    static func isSaid(_ point: String, byPageText pageText: String) -> Bool {
        let needle = ConceptLinkGraph.titleKey(point)
        return !needle.isEmpty && ConceptLinkGraph.titleKey(pageText).contains(needle)
    }
}

// MARK: - A card's link

/// A place inside a card's page to open it at. The page's own view takes the
/// request and clears it. Asking for the same place twice is two requests:
/// the learner may have moved on from it in between.
struct ConceptPartRequest: Equatable, Sendable {
    let cardID: String
    let part: String
    /// The Mac window it was asked for in, whose page alone takes it.
    var windowID: UUID? = nil
    let token = UUID()
}

/// The link that names one concept card to a person, to the chat and to an
/// assistant reading a request (product owner, 2026-12-20: "i'll need a way
/// to easily get a link for a concept card ... to easily point to those cards
/// in chat; with some link or something"). It is the web form every library
/// page already has, `https://foreverlm.com/open/site/<card id>`
/// (`StudioEntityLink.webAddress`): a click opens the card in ForeverLM, a
/// chat outside the app makes it clickable, and the id in it is the card's
/// `animation_id`, which every site and animation tool takes as given. It is
/// made from the id alone, so copying one needs no network.
enum ConceptCardLink {
    static let hosts: Set<String> = ["foreverlm.com", "www.foreverlm.com"]

    /// The link Copy Link copies; with `part`, the link to one place inside
    /// the card's page (`part(from:)`).
    static func address(_ cardID: String, part: String? = nil) -> String {
        "https://foreverlm.com/open/site/" + (cardID.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? cardID)
            + (part.map { "#" + $0 } ?? "")
    }

    /// The place inside a page a link names after its `#`, as on any web
    /// page: a card holding a whole book is hundreds of smaller cards, each
    /// with a code of its own (`…/open/site/<card id>#11c3`; product owner,
    /// 2026-12-26: "it needs to be fixed such that there are deeper links").
    /// The page reads it from its own address. Nil when the link names none,
    /// or holds what no such code does.
    ///
    /// `?card=11c3` names it too, for an address kept as a source's: what tells
    /// two sources apart drops everything after a `#` (`URLNormalizer`).
    static func part(from url: URL) -> String? {
        let named = url.fragment ?? URLComponents(url: url, resolvingAgainstBaseURL: false)?
            .queryItems?.first { $0.name == "card" }?.value
        guard let part = named, (1...100).contains(part.count),
              part.range(of: "^[A-Za-z0-9._-]+$", options: .regularExpression) != nil else { return nil }
        return part
    }

    /// The file of a site of lecture pages that is its course's picture, 16:9.
    static let courseCoverFile = "cover.png"

    /// The file of such a site that is one lecture's picture in the course's list, 16:9.
    static func lecturePictureFile(_ part: String) -> String { "pictures/\(part).png" }

    /// The page a course material stands for: a lecture that is a page rather
    /// than a video or a text is kept in a site (or a card story) in the
    /// library, several to a site, and filed in the course under the page's own
    /// address (`…/open/site/<id>?card=I-7`). Its row opens that page. Nil for a
    /// material that is a text of its own, and for an address that names a site
    /// but no place in it.
    static func lecturePage(at address: String?) -> ConceptPartRequest? {
        guard let url = address.flatMap(URL.init(string:)), url.scheme?.lowercased() == "https",
              let cardID = cardID(from: url), let part = part(from: url) else { return nil }
        return ConceptPartRequest(cardID: cardID, part: part)
    }

    /// `page` opened at `part`.
    static func page(_ page: URL, at part: String) -> URL {
        var components = URLComponents(url: page, resolvingAgainstBaseURL: false)
        components?.fragment = part
        return components?.url ?? page
    }

    /// The card an address names, in any form a card is addressed by: the
    /// link above, the app's own `foreverlm://doc/<id>`, the card's page
    /// `foreverlm-site://<id>/…`, or its address on this Mac
    /// `http://127.0.0.1:<port>/<id>/…`. Nil for any other address. Whether a
    /// card of that id exists is the caller's to check, and for the last
    /// form it has to be (`isLoose`).
    static func cardID(from url: URL) -> String? {
        guard let scheme = url.scheme?.lowercased(), let host = url.host?.lowercased(), !host.isEmpty else { return nil }
        let parts = url.pathComponents.filter { $0 != "/" }
        let raw: String?
        switch scheme {
        case "https" where hosts.contains(host):
            guard parts.count == 3, parts[0] == "open", ["site", "doc"].contains(parts[1].lowercased()) else { return nil }
            raw = parts[2]
        case "foreverlm", "foreverlm-dev":
            guard ["doc", "site"].contains(host) else { return nil }
            raw = parts.first
        case "foreverlm-site":
            raw = host
        case "http" where host == "127.0.0.1" || host == "localhost":
            raw = parts.first
        default:
            return nil
        }
        let id = (raw?.removingPercentEncoding ?? raw)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return id.isEmpty ? nil : id
    }

    /// Whether an address names a card only if a card of that id exists: an
    /// address on this Mac, which any local server's page has too.
    static func isLoose(_ url: URL) -> Bool {
        url.scheme?.lowercased() == "http"
    }

    /// An address in running text, up to the space, bracket or quote that
    /// ends it.
    private static let addressExpression = try? NSRegularExpression(
        pattern: #"(?:https?|foreverlm(?:-dev)?(?:-site)?)://[^\s<>()\[\]"'`]+"#,
        options: [.caseInsensitive]
    )

    /// Each address in `text` that names a card, with where it stands, in
    /// order. The full stop or comma a sentence ends on is not part of it.
    /// `loose` marks an address that names a card only if one of that id
    /// exists.
    static func mentions(in text: String) -> [(range: Range<String.Index>, cardID: String, loose: Bool)] {
        guard let addressExpression else { return [] }
        let whole = NSRange(text.startIndex..<text.endIndex, in: text)
        return addressExpression.matches(in: text, range: whole).compactMap { match in
            guard var range = Range(match.range, in: text) else { return nil }
            while let last = text[range].last, ".,;:!?".contains(last) {
                range = range.lowerBound..<text.index(before: range.upperBound)
            }
            guard let url = URL(string: String(text[range])), let id = cardID(from: url) else { return nil }
            return (range, id, isLoose(url))
        }
    }

    /// The cards `text` points at by link, each once, in the order named.
    /// An address on this Mac counts only for an id `isCard` knows, and not
    /// at all without it.
    static func cardIDs(in text: String, isCard: ((String) -> Bool)? = nil) -> [String] {
        var seen = Set<String>()
        return mentions(in: text).compactMap { mention in
            if mention.loose, isCard?(mention.cardID) != true { return nil }
            return seen.insert(mention.cardID.lowercased()).inserted ? mention.cardID : nil
        }
    }
}

// MARK: - Changes asked for, to be made later

/// A change the learner asked for while no assistant could take it: on a
/// flight, going through their cards (product owner, 2026-12-20: "i imagine
/// i'll be flying (offline mode); and reviewing some concept cards and then i
/// might want to introduce some changes; e.g. i don't like the order of the
/// concept cards related to this source ... then as soon as i have internet
/// again; codex should be able to take that one"). It holds their words, the
/// cards it is about and when it was said, and waits until an assistant
/// connected to ForeverLM takes it (`get_explainer_digest`) and says what it
/// did (`finish_concept_request`).
///
/// One synced account Setting per request (`concept.request.<id>`), so a
/// request written on one device never overwrites one written on another.
/// Writing one touches nothing but this device's own store.
struct ConceptChangeRequest: Codable, Equatable, Identifiable, Sendable {
    /// `req-` and eight hex digits.
    var id: String
    /// What the learner typed, as typed, links included.
    var text: String
    /// The cards it is about: the ones it was written on, then the ones its
    /// text links to.
    var cardIDs: [String]
    /// The source whose cards it is about as a set (their order, a card
    /// missing from them), when it was written on one source's cards.
    var sourceID: String?
    var at: Date
    /// When an assistant finished it; nil while it waits.
    var doneAt: Date?
    /// What the assistant did, in its words.
    var outcome: String?

    var isPending: Bool { doneAt == nil }

    /// The longest request kept. A longer one is refused, never cut.
    static let textLimit = 4_000
    static let outcomeLimit = 600
    /// Finished requests kept for the learner to read; older ones go.
    static let finishedKept = 20

    enum CodingKeys: String, CodingKey {
        case id, text, cardIDs = "cards", sourceID = "source", at, doneAt = "done_at", outcome
    }

    static func newID() -> String {
        "req-" + UUID().uuidString.replacingOccurrences(of: "-", with: "").prefix(8).lowercased()
    }

    /// A request as written: the words trimmed, and the cards it was written
    /// on joined by the cards its words link to, each once (`isCard` says
    /// which ids are cards, for a link that is an address on this Mac). Nil
    /// with no words, and for words past `textLimit`.
    static func made(
        text raw: String,
        about attached: [String] = [],
        sourceID: String? = nil,
        isCard: ((String) -> Bool)? = nil,
        at now: Date = Date(),
        id: String = newID()
    ) -> ConceptChangeRequest? {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, text.count <= textLimit else { return nil }
        var seen = Set<String>()
        let cards = (attached + ConceptCardLink.cardIDs(in: text, isCard: isCard))
            .filter { seen.insert($0.lowercased()).inserted }
        return ConceptChangeRequest(id: id, text: text, cardIDs: cards, sourceID: sourceID, at: now, doneAt: nil, outcome: nil)
    }

    /// The request finished, with what was done; an outcome past
    /// `outcomeLimit` is cut, since it is the assistant's summary.
    func finished(outcome raw: String?, at now: Date = Date()) -> ConceptChangeRequest {
        var copy = self
        copy.doneAt = now
        let words = raw?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        copy.outcome = words.isEmpty ? nil
            : (words.count > Self.outcomeLimit ? String(words.prefix(Self.outcomeLimit - 1)) + "\u{2026}" : words)
        return copy
    }

    // The stored row: JSON text, dates as whole seconds since 1970.

    init(id: String, text: String, cardIDs: [String], sourceID: String?, at: Date, doneAt: Date?, outcome: String?) {
        self.id = id
        self.text = text
        self.cardIDs = cardIDs
        self.sourceID = sourceID
        self.at = at
        self.doneAt = doneAt
        self.outcome = outcome
    }

    /// The request a stored row holds; nil for a row that is not one.
    init?(id: String, storedValue: Any?) {
        guard let text = storedValue as? String, let data = text.data(using: .utf8) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        guard var request = try? decoder.decode(ConceptChangeRequest.self, from: data) else { return nil }
        request.id = id
        self = request
    }

    var storedValue: String? {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .custom { date, encoder in
            var container = encoder.singleValueContainer()
            try container.encode(Int(date.timeIntervalSince1970.rounded()))
        }
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return (try? encoder.encode(self)).map { String(decoding: $0, as: UTF8.self) }
    }

    /// The requests as the learner reads them: the waiting ones first, the
    /// newest at the top, then the finished ones, the latest finished first.
    static func listed(_ requests: [ConceptChangeRequest]) -> [ConceptChangeRequest] {
        let waiting = requests.filter(\.isPending).sorted { ($0.at, $0.id) > ($1.at, $1.id) }
        let finished = requests.filter { !$0.isPending }
            .sorted { ($0.doneAt ?? $0.at, $0.id) > ($1.doneAt ?? $1.at, $1.id) }
        return waiting + finished
    }

    /// The waiting requests in the order to take them: the oldest first.
    static func queue(_ requests: [ConceptChangeRequest]) -> [ConceptChangeRequest] {
        requests.filter(\.isPending).sorted { ($0.at, $0.id) < ($1.at, $1.id) }
    }

    /// The finished requests past the `finishedKept` latest: the rows to drop.
    static func outdated(_ requests: [ConceptChangeRequest]) -> [ConceptChangeRequest] {
        Array(listed(requests).filter { !$0.isPending }.dropFirst(finishedKept))
    }

    /// The request's words with each card link it holds drawn as the card's
    /// title (DESIGN.md: an app address is never shown as text), as inline
    /// Markdown. `title` gives a card's name by id, nil for a card that is
    /// gone, which reads "Missing card". An address on this Mac that names
    /// no card is some other page, and stays as written.
    func markdown(title: (String) -> String?) -> String {
        var result = ""
        var cursor = text.startIndex
        for mention in ConceptCardLink.mentions(in: text) {
            let name = title(mention.cardID)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if mention.loose, name.isEmpty { continue }
            result += Self.escaped(String(text[cursor..<mention.range.lowerBound]))
            result += "[\(Self.escaped(name.isEmpty ? "Missing card" : name))](\(ConceptCardLink.address(mention.cardID)))"
            cursor = mention.range.upperBound
        }
        return result + Self.escaped(String(text[cursor...]))
    }

    /// Plain words as inline Markdown reads them: nothing in them is markup.
    private static func escaped(_ plain: String) -> String {
        var out = ""
        for character in plain {
            if "\\`*_[]<>~".contains(character) { out.append("\\") }
            out.append(character)
        }
        return out
    }
}
