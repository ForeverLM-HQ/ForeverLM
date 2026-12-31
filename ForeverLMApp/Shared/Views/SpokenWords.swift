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
        let text = replacing(sound, in: joiningCoughs(in: said), with: " ")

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

    /// A sentence of a talk as `points` gives it, and when it was said, in seconds.
    struct TimedSentence: Equatable, Sendable {
        let text: String
        let start: Double
        let end: Double
    }

    /// The sentences of a whole transcript, with times. Where in its captions a
    /// sentence starts and ends says when, since captions break anywhere.
    static func timedSentences(_ segments: [(start: Double, text: String)]) -> [TimedSentence] {
        var joined = ""
        var length = 0
        var spots: [(from: Int, to: Int, start: Double, end: Double)] = []
        for (index, segment) in segments.enumerated() {
            let text = joiningCoughs(in: segment.text).split(whereSeparator: \.isWhitespace).joined(separator: " ")
            guard !text.isEmpty else { continue }
            if length > 0 {
                joined += " "
                length += 1
            }
            let end = index + 1 < segments.count ? max(segment.start, segments[index + 1].start) : segment.start + 25
            let to = length + (text as NSString).length
            spots.append((length, to, segment.start, end))
            joined += text
            length = to
        }
        guard !spots.isEmpty else { return [] }

        var spot = 0
        // Asked for in order, so the search never goes back.
        func time(at offset: Int) -> Double {
            while spot + 1 < spots.count, spots[spot + 1].from <= offset { spot += 1 }
            let part = spots[spot]
            let share = Double(offset - part.from) / Double(max(1, part.to - part.from))
            return part.start + (part.end - part.start) * min(1, max(0, share))
        }

        let whole = joined as NSString
        var sentences: [TimedSentence] = []
        var from = 0
        for gap in breaks(in: joined) + [NSRange(location: length, length: 0)] {
            let words = points(in: whole.substring(with: NSRange(location: from, length: gap.location - from))).joined(separator: " ")
            let start = time(at: from), end = time(at: gap.location)
            from = NSMaxRange(gap)
            guard !words.isEmpty else { continue }
            sentences += pieces(of: TimedSentence(text: words, start: start, end: end))
        }
        return sentences
    }

    /// Captions without punctuation are one endless sentence: that is cut in lengths.
    private static func pieces(of sentence: TimedSentence) -> [TimedSentence] {
        let words = sentence.text.split(separator: " ")
        guard words.count > 90 else { return [sentence] }
        let seconds = (sentence.end - sentence.start) / Double(words.count)
        return stride(from: 0, to: words.count, by: 40).map { first in
            let last = min(first + 40, words.count)
            return TimedSentence(
                text: words[first..<last].joined(separator: " "),
                start: sentence.start + seconds * Double(first), end: sentence.start + seconds * Double(last)
            )
        }
    }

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

/// A line in the list of what was said: 0 for a point, more for one that
/// supports the point above it.
struct SpokenPoint: Equatable, Sendable {
    let level: Int
    let text: String
}

/// A talk written down as points, with what supports a point under it
/// (product owner, 2026-12-31: "nested bullet points where some bullets support
/// the previous points"). OpenRouter's free models write them (`TalkPart`), or an
/// assistant through `extract_video_slides`; never a model that costs money.
///
/// Each point has its time in the talk and not a slide's number, so slides can
/// be cut, merged or taken again and still show the points said over them.
/// They stand at the top of the slide block of the source's text, a line each
/// after `linePrefix`, where whoever reads the transcript or the frames passes over them.
struct TalkPoint: Equatable, Sendable {
    let start: Double
    let end: Double
    let text: String
    var under: [SpokenPoint] = []

    static let linePrefix = "Said: "

    struct Unreadable: LocalizedError, Equatable {
        let line: String
        var errorDescription: String? {
            "Nothing was changed: \u{201C}\(line)\u{201D} is no point. A point is \u{201C}[75-88] text\u{201D}, with its start and end in seconds; under it, \u{201C}- text\u{201D}, and two spaces more for each level deeper."
        }
    }

    /// Reads points, a line each: "[75-88] A point", "- what supports it",
    /// "  - what supports that".
    static func read(_ text: String) throws -> [TalkPoint] {
        var points: [TalkPoint] = []
        for line in text.components(separatedBy: .newlines) {
            let words = line.trimmingCharacters(in: .whitespaces)
            guard !words.isEmpty else { continue }
            if words.hasPrefix("- "), let last = points.indices.last {
                let indent = line.prefix { $0 == " " }.count
                let deepest = (points[last].under.last?.level ?? 0) + 1
                points[last].under.append(SpokenPoint(level: min(1 + indent / 2, deepest), text: String(words.dropFirst(2))))
                continue
            }
            guard words.hasPrefix("["), let close = words.firstIndex(of: "]") else { throw Unreadable(line: line) }
            let times = words[words.index(after: words.startIndex)..<close]
                .split(whereSeparator: { $0 == "-" || $0 == "–" })
                .compactMap { Double($0.trimmingCharacters(in: .whitespaces)) }
            let said = words[words.index(after: close)...].trimmingCharacters(in: .whitespaces)
            guard times.count == 2, times.allSatisfy({ $0.isFinite && $0 >= 0 && $0 < 360_000 }), times[1] >= times[0], !said.isEmpty else {
                throw Unreadable(line: line)
            }
            points.append(TalkPoint(start: times[0], end: times[1], text: said))
        }
        return points
    }

    /// The points as `read` takes them.
    static func written(_ points: [TalkPoint]) -> String {
        points.flatMap { point in
            ["[\(Int(point.start.rounded()))-\(Int(point.end.rounded()))] \(point.text)"]
                + point.under.map { String(repeating: "  ", count: max(0, $0.level - 1)) + "- " + $0.text }
        }.joined(separator: "\n")
    }

    /// The points kept in a source's slide block; none where it has none.
    static func stored(inSlideBlock block: String) -> [TalkPoint] {
        let lines = block.components(separatedBy: "\n").filter { $0.hasPrefix(linePrefix) }.map { String($0.dropFirst(linePrefix.count)) }
        return (try? read(lines.joined(separator: "\n"))) ?? []
    }

    /// `content` with `points` in its slide block, in place of those there.
    /// Nil when it has no slides.
    static func storing(_ points: [TalkPoint], in content: String) -> String? {
        guard let header = content.range(of: StoredSlideFrames.header) else { return nil }
        let separator = "\n### Slide frame "
        var parts = String(content[header.lowerBound...]).components(separatedBy: separator)
        var preamble = parts[0].components(separatedBy: "\n").filter { !$0.hasPrefix(linePrefix) }
        while preamble.last?.isEmpty == true { preamble.removeLast() }
        if !points.isEmpty { preamble += written(points).components(separatedBy: "\n").map { linePrefix + $0 } }
        parts[0] = (preamble + [""]).joined(separator: "\n")
        return String(content[..<header.lowerBound]) + parts.joined(separator: separator)
    }

    /// Seconds a slide's window is short at either end: frames are looked at
    /// every ten seconds, so the slide was up a little longer than it says.
    private static let windowSlack = 5.0
    /// A point this many seconds of which fall on a slide is shown there, also
    /// when most of it was said over another.
    private static let leastShared = 4.0

    /// What was said while a slide was up, for the list under it.
    static func points(_ points: [TalkPoint], during windows: [(start: Double, end: Double)]) -> [SpokenPoint] {
        points.filter { point in
            let middle = (point.start + point.end) / 2
            return windows.contains { window in
                (middle >= window.start - windowSlack && middle < window.end + windowSlack)
                    || min(point.end, window.end) - max(point.start, window.start) >= leastShared
            }
        }
        .flatMap { [SpokenPoint(level: 0, text: $0.text)] + $0.under }
    }
}

/// What was said over a slide, as a list: the points written for the talk, or
/// its sentences until it has some. On the Mac it is one text, so a selection
/// can run over several points; elsewhere it takes the font and color around it.
struct SpokenWordsView: View {
    let said: String
    var points: [SpokenPoint] = []
    /// On the dark ground of a review, in that view's rounded letters.
    var isInReview = false

    fileprivate static let marks = ["•", "◦", "–"]
    fileprivate static let indent: CGFloat = 18

    var body: some View {
        let lines = points.isEmpty ? SpokenWords.points(in: said).map { SpokenPoint(level: 0, text: $0) } : points
        #if os(macOS)
        SpokenPointsText(lines: lines, isInReview: isInReview)
            .frame(maxWidth: .infinity, alignment: .leading)
        #else
        VStack(alignment: .leading, spacing: 8) {
            ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    if lines.count > 1 {
                        Text(Self.marks[min(line.level, Self.marks.count - 1)]).accessibilityHidden(true)
                    }
                    Text(line.text)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.leading, CGFloat(line.level) * Self.indent)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        #endif
    }
}

#if os(macOS)
/// The points as one selectable text. SwiftUI keeps a selection inside a
/// single `Text`, and a `Text` cannot indent the lines a point wraps to.
/// `SelectionChatBar` puts Add to Chat over what is selected.
private struct SpokenPointsText: NSViewRepresentable {
    let lines: [SpokenPoint]
    let isInReview: Bool

    @Environment(\.uiZoomScale) private var zoom
    @Environment(\.lineSpacing) private var lineSpacing

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> SpokenPointsTextView {
        let storage = NSTextStorage()
        let layout = NSLayoutManager()
        storage.addLayoutManager(layout)
        let container = NSTextContainer(size: NSSize(width: 0, height: CGFloat.greatestFiniteMagnitude))
        container.lineFragmentPadding = 0
        container.widthTracksTextView = true
        layout.addTextContainer(container)
        let view = SpokenPointsTextView(frame: .zero, textContainer: container)
        view.isEditable = false
        view.isSelectable = true
        view.drawsBackground = false
        view.textContainerInset = .zero
        view.isVerticallyResizable = false
        view.isHorizontallyResizable = false
        view.setAccessibilityLabel("What was said")
        view.ownStorage = storage
        return view
    }

    func updateNSView(_ view: SpokenPointsTextView, context: Context) {
        StudioKeptPaneTabs.apply(isShown: context.environment.studioPaneTabIsShown, to: view)
        let look = Look(lines: lines, isInReview: isInReview, zoom: zoom, lineSpacing: lineSpacing)
        // Setting the text again would drop the learner's selection.
        guard context.coordinator.look != look else { return }
        let isSameText = context.coordinator.look?.lines == lines
        let selected = view.selectedRange()
        context.coordinator.look = look
        context.coordinator.measured = nil
        view.marks = lines.count > 1 ? look.marks : []
        view.textStorage?.setAttributedString(look.text)
        view.setSelectedRange(isSameText ? selected : NSRange(location: 0, length: 0))
        view.needsDisplay = true
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView view: SpokenPointsTextView, context: Context) -> CGSize? {
        guard let look = context.coordinator.look else { return nil }
        // SwiftUI also asks for the least and the most room.
        let width = proposal.width.map { $0.isFinite ? max($0, 1) : 640 } ?? 640
        if let measured = context.coordinator.measured, measured.width == width { return measured }
        // Beside the view's own layout, which keeps the width it is shown at.
        let storage = NSTextStorage(attributedString: look.text)
        let layout = NSLayoutManager()
        storage.addLayoutManager(layout)
        let container = NSTextContainer(size: NSSize(width: width, height: CGFloat.greatestFiniteMagnitude))
        container.lineFragmentPadding = 0
        layout.addTextContainer(container)
        // A layout manager does not keep its text alive.
        let height = withExtendedLifetime(storage) {
            layout.ensureLayout(for: container)
            return layout.usedRect(for: container).height
        }
        let size = CGSize(width: width, height: ceil(height))
        context.coordinator.measured = size
        return size
    }

    final class Coordinator {
        var look: Look?
        var measured: CGSize?
    }

    struct Look: Equatable {
        let lines: [SpokenPoint]
        let isInReview: Bool
        let zoom: CGFloat
        let lineSpacing: CGFloat

        private var font: NSFont {
            if isInReview {
                let plain = NSFont.systemFont(ofSize: 13)
                return plain.fontDescriptor.withDesign(.rounded).flatMap { NSFont(descriptor: $0, size: 13) } ?? plain
            }
            return .systemFont(ofSize: NSFont.preferredFont(forTextStyle: .body).pointSize * zoom)
        }

        private var color: NSColor { isInReview ? .white : .labelColor }

        /// Room for the marks, where there is a list.
        private var markWidth: CGFloat { lines.count > 1 ? 16 : 0 }

        private func start(of line: SpokenPoint) -> CGFloat { CGFloat(line.level) * SpokenWordsView.indent }

        /// A paragraph a point. The marks are drawn beside it and are no part
        /// of the text, so they are not in what is copied or sent to a chat.
        var text: NSAttributedString {
            let text = NSMutableAttributedString()
            for (index, line) in lines.enumerated() {
                let style = NSMutableParagraphStyle()
                style.firstLineHeadIndent = start(of: line) + markWidth
                style.headIndent = start(of: line) + markWidth
                style.lineSpacing = lineSpacing
                let isLast = index == lines.count - 1
                style.paragraphSpacing = isLast ? 0 : max(0, 8 - lineSpacing)
                text.append(NSAttributedString(string: line.text + (isLast ? "" : "\n"), attributes: [
                    .font: font, .foregroundColor: color, .paragraphStyle: style,
                ]))
            }
            return text
        }

        var marks: [SpokenPointsTextView.Mark] {
            var location = 0
            return lines.map { line in
                defer { location += (line.text as NSString).length + 1 }
                let mark = SpokenWordsView.marks[min(line.level, SpokenWordsView.marks.count - 1)]
                return .init(
                    location: location, x: start(of: line),
                    text: NSAttributedString(string: mark, attributes: [.font: font, .foregroundColor: color])
                )
            }
        }
    }
}

private final class SpokenPointsTextView: NSTextView {
    struct Mark {
        /// Where its point starts in the text.
        let location: Int
        let x: CGFloat
        let text: NSAttributedString
    }

    var marks: [Mark] = []
    /// A text view made from a container does not keep its text alive.
    var ownStorage: NSTextStorage?

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        guard let layoutManager, let length = textStorage?.length else { return }
        for mark in marks where mark.location < length {
            let glyph = layoutManager.glyphIndexForCharacter(at: mark.location)
            let line = layoutManager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
            guard line.intersects(dirtyRect) else { continue }
            mark.text.draw(at: NSPoint(x: mark.x, y: line.minY))
        }
    }

    /// Without ⌘ or ⇧ a key does nothing to words that are only read: the
    /// arrows, Space and Escape go on to the slides around them.
    override func keyDown(with event: NSEvent) {
        if event.modifierFlags.isDisjoint(with: [.command, .shift, .option, .control]), let nextResponder {
            nextResponder.keyDown(with: event)
        } else {
            super.keyDown(with: event)
        }
    }
}
#endif
