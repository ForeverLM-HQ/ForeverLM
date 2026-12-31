import SwiftUI

/// What was said over a slide, made ready to read. Only what is shown changes:
/// the stored transcript, and the words a tutor compares an answer with, stay
/// as they were said. It is done by rule, not by a model, so it costs nothing
/// and holds for every talk, those already in the library included.
enum SpokenWords {
    // MARK: Points

    /// `said` as points, a sentence each: without the uhs and ums, the sounds
    /// the captions note ("[clears throat]") and small words said twice in a
    /// row. Every other word stays, in its order.
    static func points(in said: String) -> [String] {
        let hasFillers = !usesUmAsWord(said)
        var text = replacing(sound, in: joiningCoughs(in: said), with: " ")

        var points: [String] = []
        for sentence in sentences(in: text) {
            let isTurn = sentence.drop(while: \.isWhitespace).hasPrefix(">>")
            let words = cleaned(sentence, removingFillers: hasFillers)
            guard !words.isEmpty else { continue }
            // "You can't see it." goes with the sentence before it, unless
            // somebody else says it.
            if !isTurn, wordCount(words) < shortSentence, let last = points.indices.last {
                points[last] += " " + words
            } else {
                points.append(words)
            }
        }
        return points
    }

    private static let shortSentence = 5

    private static func cleaned(_ sentence: String, removingFillers: Bool) -> String {
        var text = sentence.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.hasPrefix(">>") { text = String(text.dropFirst(2)) }
        text = replacing(whitespace, in: text, with: " ").trimmingCharacters(in: .whitespaces)
        if removingFillers {
            text = replacing(loneFiller, in: text, with: "")
            text = replacing(filler, in: text, with: "")
            text = replacing(stutter, in: text, with: "$1")
        }
        text = replacing(spaceBeforePunctuation, in: text, with: "$1")
        text = replacing(repeatedComma, in: text, with: ",")
        text = replacing(commaBeforeEnd, in: text, with: "$1")
        text = replacing(leadingPunctuation, in: text, with: "")
        text = replacing(whitespace, in: text, with: " ").trimmingCharacters(in: .whitespaces)
        guard text.contains(where: { $0.isLetter || $0.isNumber }) else { return "" }

        // "Uh, if you ask" becomes "If you ask"; "mRNA" stays as written.
        if let start = text.firstIndex(where: { !"\"“‘(".contains($0) }) {
            let word = text[start...].prefix { $0.isLetter || $0.isNumber || $0 == "'" || $0 == "’" }
            if let first = word.first, first.isLetter, !word.contains(where: { $0.isUppercase || $0.isNumber }) {
                text.replaceSubrange(start...start, with: first.uppercased())
            }
        }
        return text
    }

    /// "um" is a word of its own in German and Portuguese.
    private static func usesUmAsWord(_ text: String) -> Bool {
        matches(otherLanguage, in: text) && !matches(english, in: text)
    }

    // MARK: Whole sentences

    /// The words before `texts[index]` that belong to the sentence it begins
    /// in. Captions break where their time is up, so a slide's words would
    /// otherwise start in the middle of one.
    static func sentenceStart(before index: Int, in texts: [String]) -> String {
        guard !startsTurn(texts[index]) else { return "" }
        var first = index
        while first > 0, index - first < farthestPart {
            first -= 1
            if startsTurn(texts[first]) { break }
        }
        guard first < index else { return "" }
        let before = texts[first..<index].joined(separator: " ")
        let joined = before + " " + texts[index]
        let length = (before as NSString).length
        let lastBreak = breaks(in: joined).last { $0.location <= length }
        let words: String
        if let lastBreak {
            words = (before as NSString).substring(from: min(NSMaxRange(lastBreak), length))
        } else {
            words = first == 0 || startsTurn(texts[first]) ? before : ""
        }
        return wordCount(words) <= longestPart ? words : ""
    }

    /// The words after `texts[index]` that finish the sentence it ends in.
    static func sentenceEnd(after index: Int, in texts: [String]) -> String {
        var last = index
        while last + 1 < texts.count, last - index < farthestPart, !startsTurn(texts[last + 1]) {
            last += 1
        }
        guard last > index else { return "" }
        let after = texts[(index + 1)...last].joined(separator: " ")
        let joined = (texts[index] + " " + after) as NSString
        let length = (texts[index] as NSString).length
        let nextBreak = breaks(in: joined as String).first { $0.location >= length }
        let words: String
        if let nextBreak {
            let start = min(length + 1, nextBreak.location)
            words = joined.substring(with: NSRange(location: start, length: nextBreak.location - start))
        } else {
            words = last + 1 == texts.count || startsTurn(texts[last + 1]) ? after : ""
        }
        return wordCount(words) <= longestPart ? words.trimmingCharacters(in: .whitespaces) : ""
    }

    /// Captions looked through for a sentence's other end, and the most words
    /// added: a transcript without punctuation has no sentences to complete.
    private static let farthestPart = 8
    private static let longestPart = 200

    /// A meeting's line opens with who speaks: "Marcus Lindqvist: I'm back."
    static func startsTurn(_ text: String) -> Bool { matches(speakerName, in: text) }

    /// "my time >> [clears throat] >> running a lab" is one sentence.
    static func joiningCoughs(in text: String) -> String { replacing(sameSpeaker, in: text, with: " ") }

    // MARK: Text

    private static func sentences(in text: String) -> [String] {
        let whole = text as NSString
        var sentences: [String] = []
        var start = 0
        for gap in breaks(in: text) {
            sentences.append(whole.substring(with: NSRange(location: start, length: gap.location - start)))
            start = NSMaxRange(gap)
        }
        sentences.append(whole.substring(from: start))
        return sentences
    }

    private static func breaks(in text: String) -> [NSRange] {
        sentenceBreak.matches(in: text, range: NSRange(location: 0, length: (text as NSString).length)).map(\.range)
    }

    private static func wordCount(_ text: String) -> Int { text.split(whereSeparator: \.isWhitespace).count }

    private static func matches(_ regex: NSRegularExpression, in text: String) -> Bool {
        regex.firstMatch(in: text, range: NSRange(location: 0, length: (text as NSString).length)) != nil
    }

    private static func replacing(_ regex: NSRegularExpression, in text: String, with template: String) -> String {
        regex.stringByReplacingMatches(in: text, range: NSRange(location: 0, length: (text as NSString).length), withTemplate: template)
    }

    // Constant patterns: one that does not compile is a programming error.
    private static func regex(_ pattern: String, _ options: NSRegularExpression.Options = .caseInsensitive) -> NSRegularExpression {
        try! NSRegularExpression(pattern: pattern, options: options)
    }

    /// Sounds only: "[inaudible]" says that words are missing, and stays.
    private static let soundPattern = #"[\[(](?:(?:clears|clearing) (?:his |her |their )?throat|throat clearing|laughs?|laughter|laughing|chuckles?|chuckling|snorts?|snorting|sniffs?|sniffles|sniffling|coughs?|coughing|sighs?|sighing|gasps?|breathes|inhales|exhales|applause|applauding|clapping|cheering|cheers|music|music playing|upbeat music|background noise|noise|silence)[\])]"#
    private static let sound = regex(soundPattern)
    /// The captions mark a new speaker with ">>"; around a cough it is the same one.
    private static let sameSpeaker = regex(#">>\s*(?:"# + soundPattern + #"\s*)+>>"#)
    private static let sentenceBreak = regex(#"(?<=[.?!…]|[.?!…]["”’)\]])(?<!\b(?:Dr|Mr|Ms|Mrs|Prof|St|vs|al|approx|Fig|No)\.)\s+(?=["“‘(\[]?[\p{Lu}\d]|[\[(]|>>|(?:u+h+m*|u+m+|h+m+)\b)|\s+(?=>>)|\n+"#, [])
    /// "Um." as a sentence.
    private static let loneFiller = regex(#"(?<=^|[.?!…]\s)(?:(?:u+h+m*|u+m+|e+r+m+|h+m+)\b[,\s]*)+(?<!\s)[.?!…]+(?:\s+|$)"#)
    /// Not "uh-huh", which is an answer, nor "5 um", which is a length.
    private static let filler = regex(#"(?<![\p{L}\d'’-])(?<!\b\d{1,3} )(?:u+h+m*|u+m+|e+r+m+|h+m+)(?![\p{L}\d'’-])(?:\s*,)?\s*"#)
    /// Only words that are never meant twice: "very very" and "is is" stay, and so does "complex I, I think".
    private static let stutter = regex(#"(?<![\p{L}\d'’-])(?<!(?:complex|type|phase|class|vitamin|hepatitis|photosystem) )(the|a|an|and|or|but|of|in|on|at|to|for|from|with|by|as|if|so|i|it|we|you|they|he|she|there|these|this|our|my|your|their|its|are|was|be|because|it's|that's|there's|we're|they're|what|when|which)(?:,?\s+\1)+(?![\p{L}\d'’-])"#)
    private static let speakerName = regex(#"^\*{0,2}\p{Lu}[\p{L}\d.'’-]*(?: [\p{Lu}\d(][\p{L}\d.'’)-]*){0,4}:\*{0,2}(?=\s|$)"#, [])
    private static let otherLanguage = regex(#"\b(?:und|der|das|nicht|que|não|uma)\b"#)
    private static let english = regex(#"\b(?:the|and|of)\b"#)
    private static let whitespace = regex(#"\s+"#)
    private static let spaceBeforePunctuation = regex(#"\s+([,.?!;:…])"#)
    private static let repeatedComma = regex(#",(?:\s*,)+"#)
    private static let commaBeforeEnd = regex(#",\s*([.?!…])"#)
    private static let leadingPunctuation = regex(#"^[\s,;:.]+"#)
}

/// What was said over a slide, as a list of points. It takes the font and
/// color around it.
struct SpokenWordsView: View {
    let said: String

    var body: some View {
        let points = SpokenWords.points(in: said)
        VStack(alignment: .leading, spacing: 8) {
            ForEach(Array(points.enumerated()), id: \.offset) { _, point in
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    if points.count > 1 {
                        Text("•").accessibilityHidden(true)
                    }
                    Text(point)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
