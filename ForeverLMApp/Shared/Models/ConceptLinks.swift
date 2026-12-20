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

    /// The link Copy Link copies.
    static func address(_ cardID: String) -> String {
        "https://foreverlm.com/open/site/" + (cardID.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? cardID)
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
