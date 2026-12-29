import Foundation

// MARK: - Finding a slide to put on a canvas
//
// The canvas's Slides button opens a search over every slide in the library
// (`KnowledgeMapSlidePicker`): each card of each story (`ConceptStory`), at any
// depth, and the slides other sites mark. Nothing puts a slide on a canvas but
// the learner choosing it there. What is found, and in which order, is decided
// here with nothing but Foundation.

/// A slide the search can find.
struct KnowledgeMapFoundSlide: Identifiable, Equatable, Sendable {
    /// Its card on a canvas (`KnowledgeMap.figureRef`), which names it here too.
    let ref: String
    let artifactID: String
    /// The card of the site's story it is; nil for a slide of any other site.
    var storyCard: String?
    let title: String
    /// Where it comes from: the source it names, else its story or site.
    let origin: String
    /// How many slides are nested under it, at any depth.
    var deeper = 0
    /// In its story's top row, or a slide of a site without a story: listed before anything is typed.
    var isTop = true
    /// The title, and all that is searched, folded once (`KnowledgeMapSlideSearch.folded`).
    fileprivate let foldedTitle: String
    fileprivate let haystack: String

    var id: String { ref }

    init(
        ref: String, artifactID: String, storyCard: String? = nil, title: String, origin: String,
        deeper: Int = 0, isTop: Bool = true, words: [String] = []
    ) {
        self.ref = ref
        self.artifactID = artifactID
        self.storyCard = storyCard
        self.title = title
        self.origin = origin
        self.deeper = deeper
        self.isTop = isTop
        foldedTitle = KnowledgeMapSlideSearch.folded(title)
        haystack = KnowledgeMapSlideSearch.folded(([title, origin] + words).joined(separator: "\n"))
    }
}

enum KnowledgeMapSlideSearch {
    /// The most slides listed at once; past it the list asks for more words.
    static let shown = 120

    /// Without case or accents, so "Hallmarks" finds "hallmarks" and "Ramon" finds "Ramón".
    static func folded(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
    }

    /// A story's cards as slides, in the order the story tells them.
    static func slides(of map: ConceptStoryMap, artifactID: String) -> [KnowledgeMapFoundSlide] {
        let story = map.story
        func count(under card: ConceptStory.Card) -> Int {
            (card.rows ?? []).flatMap(\.cards).reduce(0) { $0 + 1 + count(under: $1) }
        }
        return map.order.compactMap { id in
            guard let place = map[id] else { return nil }
            // The card's own source, else that of the nearest card over it.
            let key = map.path(to: id).last { map[$0]?.card.source != nil }.flatMap { map[$0]?.card.source }
            let source = key.flatMap { $0.split(separator: "?", maxSplits: 1).first }.flatMap { story.sources?[String($0)]?.name }
            return KnowledgeMapFoundSlide(
                ref: KnowledgeMap.figureRef(artifactID: artifactID, page: SiteFilePath.entryFile, figureID: id),
                artifactID: artifactID,
                storyCard: id,
                title: place.card.title,
                origin: source ?? story.title,
                deeper: count(under: place.card),
                isTop: place.level == 0,
                words: place.card.words + [story.title, place.card.label, place.card.detail, map.heading(of: id)].compactMap { $0 }
            )
        }
    }

    /// The slides that hold every word of `query`: a title that starts with it
    /// first, then a title with a word starting with its first word, then a
    /// title holding all of it, then those that only say it in their text,
    /// source or story; each in the order given. With nothing typed, the
    /// slides on top, whose deeper ones come along.
    static func matches(_ query: String, in slides: [KnowledgeMapFoundSlide]) -> [KnowledgeMapFoundSlide] {
        let words = folded(query).split(whereSeparator: \.isWhitespace).map(String.init)
        guard let first = words.first else { return slides.filter(\.isTop) }
        let phrase = words.joined(separator: " ")
        var ranked: [[KnowledgeMapFoundSlide]] = [[], [], [], []]
        for slide in slides where words.allSatisfy({ slide.haystack.contains($0) }) {
            let title = slide.foldedTitle
            let rank = if title.hasPrefix(phrase) {
                0
            } else if !words.allSatisfy({ title.contains($0) }) {
                3
            } else if title.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).contains(where: { $0.hasPrefix(first) }) {
                1
            } else {
                2
            }
            ranked[rank].append(slide)
        }
        return ranked.flatMap { $0 }
    }
}
