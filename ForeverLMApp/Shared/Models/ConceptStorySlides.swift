import Foundation

/// A card of a story as the Canvas takes it: a slide, and the slide it stands under.
struct ConceptStorySlide: Equatable, Sendable {
    let id: String
    let title: String
    /// Whether the card asks something in the quiz.
    let recalls: Bool
    /// The card its row opens under; nil on top.
    let under: String?

    /// Every card of the story, in the order the story tells them; those whose id cannot be one
    /// element's are left out.
    static func all(of map: ConceptStoryMap) -> [ConceptStorySlide] {
        map.order.compactMap { id in
            guard LocalSiteServing.isFigureID(id), let place = map[id] else { return nil }
            return ConceptStorySlide(
                id: id, title: place.card.title, recalls: place.card.question?.isEmpty == false, under: place.parent
            )
        }
    }

    /// The slides of the story among a site's files; none where it is no story. Reads the file:
    /// call it off the main actor.
    static func all(inSite folder: URL) -> [ConceptStorySlide] {
        guard let data = try? Data(contentsOf: folder.appendingPathComponent(ConceptStory.fileName)),
              let story = try? ConceptStory.decoded(data) else { return [] }
        return all(of: ConceptStoryMap(story))
    }

    /// Which slides go under which, from `tops` down, the slide above always before those under it.
    static func steps(
        under tops: [KnowledgeMapFigureCard], of slides: [KnowledgeMapFigureCard]
    ) -> [(slide: String, below: [String])] {
        let under = Dictionary(grouping: slides.filter { $0.under != nil }) { $0.under ?? "" }
        var steps: [(slide: String, below: [String])] = []
        var level = tops
        var seen = Set(tops.map(\.figureID))
        while !level.isEmpty {
            var next: [KnowledgeMapFigureCard] = []
            for slide in level {
                let below = (under[slide.figureID] ?? []).filter { seen.insert($0.figureID).inserted }
                if !below.isEmpty { steps.append((slide.ref, below.map(\.ref))) }
                next += below
            }
            level = next
        }
        return steps
    }
}
