import Foundation

/// Prof's morning in slides (product owner, 2026-12-30: "less cards, more slides", "canvas etc"):
/// the slides made of what came into the library, a few to explain back (`SlideReview.today`), and
/// one new slide that may belong beside one on a canvas. What each part holds is worked out here,
/// with nothing but Foundation and no model; `ProfMorningView` shows it.
enum ProfMorning {
    /// How long a slide waits to be looked through before it is no longer new.
    static let newDays = 7
    /// How many new slides the page shows; the rest come up in the slides themselves.
    static let shownNew = 5

    static func newSince(_ now: Date, calendar: Calendar = .current) -> Date {
        calendar.date(byAdding: .day, value: -newDays, to: calendar.startOfDay(for: now)) ?? now
    }

    // MARK: New slides

    /// The slides on top of a story that each sum up one source added since `since`: a source with
    /// several slides on top has no one slide for it. `claimed` holds the sources other stories
    /// have shown, and takes these.
    static func newSlides(in map: ConceptStoryMap, added: [String: Date], since: Date, claimed: inout Set<String>) -> [String] {
        let tops = map.story.cards.compactMap { card in SlideReview.sourceIDs(of: card.id, in: map).first.map { (id: card.id, source: $0) } }
        let count = Dictionary(tops.map { ($0.source, 1) }, uniquingKeysWith: +)
        return tops.filter { top in
            guard count[top.source] == 1, let date = added[top.source], date >= since else { return false }
            return claimed.insert(top.source).inserted
        }.map(\.id)
    }

    /// The story with only these cards on top, each with all that is under it.
    static func only(_ cards: [String], of map: ConceptStoryMap) -> ConceptStoryMap {
        let wanted = Set(cards)
        var story = map.story
        story.cards = story.cards.filter { wanted.contains($0.id) }
        // Next goes from one source to the next, and not down into the first.
        story.chapters = nil
        story.note = nil
        return ConceptStoryMap(story)
    }

    // MARK: The bigger picture

    /// A slide as it is compared: what it is on a canvas, its title, and its title with its words.
    struct Slide: Equatable, Sendable {
        let ref: String
        let title: String
        var words = ""
    }

    struct Match: Equatable, Sendable {
        let new: Slide
        let beside: Slide
        let canvasID: String
        /// The words both hold, the rarest first, as the new slide writes them.
        let shared: [String]
    }

    private static let plain: Set<String> = [
        "about", "after", "again", "also", "among", "because", "been", "before", "being", "between", "both", "could", "does", "during", "each",
        "even", "every", "from", "have", "here", "into", "just", "less", "like", "made", "make", "makes", "many", "more", "most", "much", "only",
        "other", "over", "same", "show", "shows", "slide", "some", "still", "such", "than", "that", "their", "them", "then", "there", "these",
        "they", "this", "those", "through", "under", "until", "very", "were", "what", "when", "where", "which", "while", "will", "with", "without", "would",
    ]

    /// The words of a text by what they are compared by: folded, and cut to their first letters, so
    /// that "mitochondria" and "mitochondrial" are one.
    static func terms(_ text: String) -> [String: String] {
        let folded = text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).lowercased()
        var terms: [String: String] = [:]
        for part in folded.split(whereSeparator: { !$0.isLetter && !$0.isNumber }) where part.count > 3 && !plain.contains(String(part)) && !part.allSatisfy(\.isNumber) {
            var stem = String(part)
            if stem.count > 4, stem.hasSuffix("s"), !stem.hasSuffix("ss") { stem.removeLast() }
            stem = String(stem.prefix(7))
            if terms[stem] == nil { terms[stem] = String(part) }
        }
        return terms
    }

    /// The new slide and the slide on a canvas that have most in common, by the words they share
    /// that few slides hold. Nil where no two share at least two such words, one of them in the
    /// title on the canvas: no suggestion is better than an idle one.
    static func match(new: [Slide], placed: [(canvasID: String, slide: Slide)]) -> Match? {
        guard !new.isEmpty, !placed.isEmpty else { return nil }
        // A slide on two canvases is one text.
        var texts: [String: (title: Set<String>, all: Set<String>)] = [:]
        for entry in placed where texts[entry.slide.ref] == nil {
            let title = Set(terms(entry.slide.title).keys)
            texts[entry.slide.ref] = (title, title.union(terms(entry.slide.words).keys))
        }
        let taken = Set(texts.keys)
        let newTexts = new.filter { !taken.contains($0.ref) }.map { (slide: $0, terms: terms($0.title + "\n" + $0.words)) }
        var holds: [String: Int] = [:]
        for text in texts.values { for term in text.all { holds[term, default: 0] += 1 } }
        let total = Double(texts.count + 1)
        // What more than one slide in twenty says tells no two of them apart.
        let most = max(3, texts.count / 20)
        var best: (score: Double, match: Match)?
        for entry in placed {
            guard let text = texts[entry.slide.ref] else { continue }
            let own = text.all.reduce(0.0) { $0 + log(total / Double(holds[$1] ?? 1)) }
            guard own > 0 else { continue }
            for candidate in newTexts {
                let shared = text.all.filter { candidate.terms[$0] != nil && (holds[$0] ?? 0) <= most }
                guard shared.count > 1, !shared.isDisjoint(with: text.title) else { continue }
                let weight = shared.reduce(0.0) { $0 + log(total / Double(holds[$1] ?? 1)) }
                let score = weight * (weight / own).squareRoot()
                if let best, score <= best.score { continue }
                let words = shared.sorted { (holds[$0] ?? 0, $0) < (holds[$1] ?? 0, $1) }.compactMap { candidate.terms[$0] }
                best = (score, Match(new: candidate.slide, beside: entry.slide, canvasID: entry.canvasID, shared: words))
            }
        }
        return best?.match
    }

    /// What became of the suggestions: one a day is answered, with a yes or a Not Now, and a slide
    /// turned down is not suggested again. Kept as lines of text, the last answer's day first.
    struct Answered: Equatable {
        var day = ""
        var declined: [String] = []
        private static let most = 300

        init(_ text: String?) {
            let lines = (text ?? "").split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
            day = lines.first ?? ""
            declined = Array(lines.dropFirst())
        }

        mutating func answer(on day: String, declining ref: String?) {
            self.day = day
            if let ref { declined = Array((declined + [ref]).suffix(Self.most)) }
        }

        var text: String { ([day] + declined).joined(separator: "\n") }
    }
}
