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

extension StorageService {
    /// The links each card keeps, by card id: only the cards that keep a
    /// concept.json with something in it.
    func conceptManifests(of artifactIDs: [String]) -> [String: ConceptCardManifest] {
        var manifests: [String: ConceptCardManifest] = [:]
        for id in artifactIDs {
            guard let data = try? readLocalSiteFile(artifactID: id, path: ConceptCardManifest.fileName),
                  let manifest = ConceptCardManifest.decoded(data), !manifest.isEmpty else { continue }
            manifests[id] = manifest
        }
        return manifests
    }
}
