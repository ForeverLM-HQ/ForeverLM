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
enum ConceptOrder {
    /// Which date puts one source's cards before another's.
    enum Recency: Sendable { case created, activity }

    /// The order cards were made in: the earlier first, then by id.
    static func madeBefore(_ lhs: ConceptCardRef, _ rhs: ConceptCardRef) -> Bool {
        lhs.createdAt != rhs.createdAt ? lhs.createdAt < rhs.createdAt : lhs.id < rhs.id
    }

    /// The cards about one source, in the order they explain it: every card
    /// that names the source, first or not.
    static func sequence(about sourceID: String, in cards: [ConceptCardRef]) -> [ConceptCardRef] {
        cards.filter { $0.sourceIDs.contains(sourceID) }.sorted(by: madeBefore)
    }

    /// Every card once, a source's cards together and in the order they were
    /// made: the source with the newest card first. A card is listed with the
    /// first source it names; a card about no source stands alone.
    static func listing(_ cards: [ConceptCardRef], by recency: Recency = .created) -> [ConceptCardRef] {
        var runs: [String: [ConceptCardRef]] = [:]
        for card in cards {
            runs[card.sourceIDs.first.map { "source:" + $0 } ?? "card:" + card.id, default: []].append(card)
        }
        struct Run {
            let key: String
            let newest: Date
            let cards: [ConceptCardRef]
        }
        let ordered: [Run] = runs.map { key, run in
            let dates: [Date] = run.map { recency == .created ? $0.createdAt : $0.updatedAt }
            return Run(key: key, newest: dates.max() ?? .distantPast, cards: run.sorted(by: madeBefore))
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
    static func place(of cardID: String, in cards: [ConceptCardRef], about sourceID: String? = nil) -> Place? {
        guard let card = cards.first(where: { $0.id == cardID }),
              let sourceID = sourceID ?? card.sourceIDs.first else { return nil }
        let sequence = sequence(about: sourceID, in: cards)
        guard sequence.count > 1, let index = sequence.firstIndex(where: { $0.id == cardID }) else { return nil }
        return Place(
            sourceID: sourceID,
            index: index,
            count: sequence.count,
            previous: index > 0 ? sequence[index - 1].id : nil,
            next: index + 1 < sequence.count ? sequence[index + 1].id : nil
        )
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
