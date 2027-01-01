import Foundation

// MARK: - The words of a slide on a canvas, for finding it
//
// "i need to be able to search canvases", by a name a slide only mentions
// (product owner, 2027-01-01). A card was found by its
// title alone, and a slide's title is its first line. What is printed on it,
// in a picture too, and its speaker notes are searched as well
// (`KnowledgeMapAddSearch`). Who reads them is `SlideTextReader`. Foundation only.

struct KnowledgeMapSlideWords: Equatable, Sendable {
    /// What is printed on the slide, and its speaker notes, as they are written.
    let printed: String
    let notes: String
    /// Both, lower-cased once: a canvas holds thousands of slides, and each is searched on every key.
    let lowered: String

    init(printed: String, notes: String = "") {
        self.printed = printed
        self.notes = notes
        lowered = (printed + "\n" + notes).lowercased()
    }

    /// The line that says why a slide was found.
    struct Excerpt: Equatable, Sendable {
        var before: String
        var match: String
        var after: String
        var isFromNotes: Bool

        var text: String { before + match + after }
    }

    /// The line holding the first of the query's words that is found, cut to
    /// about `length` letters around it; nil when none of them is in the words.
    func excerpt(for query: String, length: Int = 90) -> Excerpt? {
        for word in query.split(whereSeparator: \.isWhitespace) {
            for (text, isFromNotes) in [(printed, false), (notes, true)] {
                guard let hit = Self.wordStart(String(word), in: text) else { continue }
                let start = text[..<hit.lowerBound].lastIndex(where: \.isNewline).map(text.index(after:)) ?? text.startIndex
                let end = text[hit.upperBound...].firstIndex(where: \.isNewline) ?? text.endIndex
                let room = max(0, length - text.distance(from: hit.lowerBound, to: hit.upperBound))
                var before = String(text[start..<hit.lowerBound]), after = String(text[hit.upperBound..<end])
                let kept = min(before.count, max(room / 3, room - after.count))
                if before.count > kept {
                    before = String(before.suffix(kept))
                    // Not from the middle of a word.
                    if let space = before.firstIndex(where: \.isWhitespace) { before = String(before[before.index(after: space)...]) }
                    before = "…" + before
                }
                if after.count > room - min(kept, room) { after = String(after.prefix(room - min(kept, room))) + "…" }
                return Excerpt(
                    before: String(before.drop(while: \.isWhitespace)), match: String(text[hit]),
                    after: after, isFromNotes: isFromNotes
                )
            }
        }
        return nil
    }

    /// Where a word of `text` starts with `word`: "cell" is in "cellular", not in "excellent".
    private static func wordStart(_ word: String, in text: String) -> Range<String.Index>? {
        var from = text.startIndex
        while let hit = text.range(of: word, options: .caseInsensitive, range: from..<text.endIndex) {
            guard hit.lowerBound > text.startIndex else { return hit }
            let previous = text[text.index(before: hit.lowerBound)]
            if !previous.isLetter && !previous.isNumber { return hit }
            from = text.index(after: hit.lowerBound)
        }
        return nil
    }
}

/// The slides a search found on the canvas, gone through one by one.
struct KnowledgeMapFindStops: Equatable, Sendable {
    let refs: [String]
    private(set) var index: Int

    init?(refs: [String], at ref: String) {
        guard let index = refs.firstIndex(of: ref) else { return nil }
        self.refs = refs
        self.index = index
    }

    var ref: String { refs[index] }

    /// The next or the one before; round again after the last.
    mutating func step(_ by: Int) { index = (index + by + refs.count) % refs.count }
}
