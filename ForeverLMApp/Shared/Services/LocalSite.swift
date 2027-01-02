import Foundation

/// Where a site's files were read from: a GitHub repository at a ref, under a
/// folder, at the commit the read saw. Reported with the save so the chat can
/// say what it read, and read the same place again.
struct SiteRepositorySource: Equatable, Sendable {
    var repository: String
    var ref: String?
    var path: String?
    var commit: String?

    var payload: [String: Any] {
        var object: [String: Any] = ["repository": repository]
        if let ref, !ref.isEmpty { object["ref"] = ref }
        if let path, !path.isEmpty { object["path"] = path }
        if let commit, !commit.isEmpty { object["commit"] = commit }
        return object
    }

    init(repository: String, ref: String? = nil, path: String? = nil, commit: String? = nil) {
        self.repository = repository
        self.ref = ref
        self.path = path
        self.commit = commit
    }
}

/// A site kept in the library: the author's files, scripts included, stored
/// under the record's folder, synced through the learner's own iCloud inside
/// the Artifact's body asset, and served in the app from `foreverlm-site://`
/// under a CSP sandbox. Nothing is put on the web: publishing to sites.foreverlm.com is retired
/// (product owner, 2026-10-10: "maybe we shouldn't quite
/// have sites that can be published to the web"). Spec: docs/docs-design.md → Sites.
enum LocalSite {
    static let maxFiles = 200
    /// One file passed inline in a tool call.
    static let maxInlineFileBytes = 2_000_000
    /// The inline files of one call together.
    static let maxInlineBytes = 10_000_000
    /// The whole site: its files travel between devices inside the record's
    /// CloudKit body asset, whose package is capped at
    /// `ArtifactBodyPackage.maxPackageBytes`; the rest is the text copy's room.
    static let maxBytes = ArtifactBodyPackage.maxPackageBytes - 3 * 1_024 * 1_024
    static let entryFile = SiteFilePath.entryFile

    /// A file's path inside the site, as the site will store and serve it, or
    /// nil when it cannot be one. A leading `./` or `/` is forgiven.
    static func normalizePath(_ input: String) -> String? {
        SiteFilePath.normalize(input)
    }


    // MARK: - The text copy

    /// The visible text of an HTML page, as the text copy a linked site keeps
    /// for chat (`SitePageText.visible`, which the phone reads a concept
    /// card's page with too).
    static func visibleText(ofHTML html: String) -> String {
        SitePageText.visible(ofHTML: html)
    }

    static func decodeEntities(_ text: String) -> String {
        SitePageText.decodeEntities(text)
    }

    /// The character an entity at `index` stands for and how many source
    /// characters it spans, or nil when the `&` there begins no entity.
    static func decodeEntity(in chars: [Character], at index: Int) -> (Character, Int)? {
        SitePageText.decodeEntity(in: chars, at: index)
    }
}

// MARK: - Changing a passage in place

/// Finds the words a learner selected on a rendered site page in the page's
/// HTML source and replaces exactly them, so the app's **Change** action and
/// `replace_site_text` never rewrite a page to change one line of it.
///
/// The selection arrives as the browser gave it — one line per block it
/// crossed, entities decoded, whitespace as rendered — and the source is the
/// author's file, with its indentation, entities and inline markup. The two
/// meet on the text runs between tags. Each run's text is entity-decoded and
/// whitespace-collapsed; runs separated only by inline tags (`em`, `a`,
/// `span`…) join into one *visible line*, and a block tag, a `br`, or a
/// script or style ends the line, as it ends a line on the screen. A
/// one-line selection matches anywhere inside one visible line, so a word in
/// a paragraph is found and only that word changes. A selection of several
/// lines — the kicker and the heading under it, in two sibling elements —
/// matches the same number of consecutive visible lines: the first as their
/// tail (a drag may start mid-line), the last as their head, the ones between
/// whole. Runs inside `script`, `style`, `title`, `noscript` and `template`,
/// comments and attribute values never match; none of them is text the
/// learner could have selected.
///
/// Exactly one match is required. None means the passage is not in this
/// file's source (drawn by a script, or changed since the page was opened);
/// several mean the selection is too short to name one place. Neither is
/// guessed at.
///
/// The replacement follows the selection's shape: with as many lines as the
/// selection, each visible line's matched text takes its line; otherwise the
/// first matched run takes the whole new text and the other matched runs are
/// emptied, their tags kept. `&`, `<` and `>` in the new text are encoded.
enum SiteTextEdit {
    enum Failure: Error, Equatable, LocalizedError {
        case emptySelection
        case notFound
        case ambiguous(Int)

        var errorDescription: String? {
            switch self {
            case .emptySelection:
                return "Select the text to change first."
            case .notFound:
                return "That passage was not found in the page's source."
            case .ambiguous(let count):
                return "That text appears \(count) times on the page; select a longer passage."
            }
        }
    }

    struct Change: Equatable {
        /// The file with the passage replaced.
        let html: String
        /// The passage as it was matched, lines joined by newlines.
        let found: String
        /// The new text as written into the file, before encoding.
        let replacement: String
    }

    /// Tags whose contents are not the page's text.
    static let rawTextTags: Set<String> = ["script", "style", "title", "noscript", "template", "textarea"]

    /// Tags that end a visible line, as they end one on the screen.
    static let blockTags: Set<String> = [
        "address", "article", "aside", "blockquote", "body", "br", "caption", "dd", "details", "dialog", "div", "dl", "dt",
        "fieldset", "figcaption", "figure", "footer", "form", "h1", "h2", "h3", "h4", "h5", "h6", "head", "header", "hr",
        "html", "legend", "li", "main", "nav", "ol", "option", "p", "pre", "section", "summary", "table", "tbody", "td",
        "tfoot", "th", "thead", "tr", "ul",
    ]

    /// The selection as lines: entities decoded, whitespace collapsed, each
    /// line trimmed, blank lines dropped.
    static func lines(of text: String) -> [String] {
        LocalSite.decodeEntities(text)
            .split(omittingEmptySubsequences: true, whereSeparator: { $0.isNewline })
            .map { collapsed(String($0)) }
            .filter { !$0.isEmpty }
    }

    /// Whitespace runs to one space, trimmed.
    static func collapsed(_ text: String) -> String {
        var out = ""
        var pendingSpace = false
        for char in text {
            if char.isWhitespace {
                pendingSpace = !out.isEmpty
            } else {
                if pendingSpace { out.append(" ") }
                pendingSpace = false
                out.append(char)
            }
        }
        return out
    }

    /// The new text as it goes into the file: the three characters that would
    /// start markup encoded, nothing else touched.
    static func encoded(_ text: String) -> String {
        var out = ""
        out.reserveCapacity(text.count)
        for char in text {
            switch char {
            case "&": out.append("&amp;")
            case "<": out.append("&lt;")
            case ">": out.append("&gt;")
            default: out.append(char)
            }
        }
        return out
    }

    static func apply(find: String, replace: String, toHTML html: String) throws -> Change {
        let selection = lines(of: find)
        guard !selection.isEmpty else { throw Failure.emptySelection }
        let chars = Array(html)
        let visible = visibleLines(of: chars)
        let matches = matches(for: selection, in: visible)
        guard !matches.isEmpty else { throw Failure.notFound }
        guard matches.count == 1 else { throw Failure.ambiguous(matches.count) }
        let match = matches[0]

        let newLines = lines(of: replace)
        let perLine: [String]
        if newLines.count == selection.count {
            perLine = newLines
        } else {
            perLine = [newLines.joined(separator: "\n")] + Array(repeating: "", count: selection.count - 1)
        }

        // Each selection line's cells, grouped by the run they came from: the
        // first group takes the line's new text, the rest are emptied.
        var edits: [(range: Range<Int>, text: String)] = []
        for (lineIndex, span) in match.enumerated() {
            let cells = visible[span.line].cells[span.range]
            var groups: [(run: Int, range: Range<Int>)] = []
            for cell in cells {
                if let last = groups.last, last.run == cell.run {
                    groups[groups.count - 1].range = last.range.lowerBound..<cell.source.upperBound
                } else {
                    groups.append((cell.run, cell.source))
                }
            }
            for (groupIndex, group) in groups.enumerated() {
                edits.append((group.range, groupIndex == 0 ? encoded(perLine[lineIndex]) : ""))
            }
        }
        var output = chars
        for edit in edits.sorted(by: { $0.range.lowerBound > $1.range.lowerBound }) {
            output.replaceSubrange(edit.range, with: Array(edit.text))
        }
        return Change(
            html: String(output),
            found: selection.joined(separator: "\n"),
            replacement: perLine.filter { !$0.isEmpty }.joined(separator: "\n")
        )
    }

    // MARK: Words changed where they stand

    /// One run of text as the page's own document has it: between two tags,
    /// whitespace collapsed, and which one it is of the runs that read the same.
    struct Run: Equatable, Sendable {
        let text: String
        /// Its place among the runs with this text, from 0, and how many there are.
        let index: Int
        let count: Int
    }

    /// What a run is to read instead.
    struct RunChange: Equatable, Sendable {
        let run: Run
        /// Empty to take the words away. A space at its start or end is kept, and
        /// a newline is a `<br>`.
        let new: String
        /// The line break before it was taken away, so it goes on where the run before ends.
        var joinsLine = false

        var isChange: Bool { joinsLine || new != run.text }
    }

    /// `html` with runs changed and nothing else, or nil when one of them is not
    /// in the source as the page shows it: a script wrote it, or the file has
    /// changed since. The tags around a run and the space beside it stay.
    static func changing(_ changes: [RunChange], inHTML html: String) -> String? {
        let chars = Array(html)
        var places: [String: [Range<Int>]] = [:]
        for line in visibleLines(of: chars) {
            var index = 0
            while index < line.cells.count {
                var end = index
                while end < line.cells.count, line.cells[end].run == line.cells[index].run { end += 1 }
                let cells = line.cells[index..<end]
                if let first = cells.first(where: { $0.char != " " }), let last = cells.last(where: { $0.char != " " }) {
                    places[collapsed(String(cells.map(\.char))), default: []].append(first.source.lowerBound..<last.source.upperBound)
                }
                index = end
            }
        }
        var edits: [(range: Range<Int>, text: String)] = []
        for change in changes {
            guard let found = places[collapsed(change.run.text)], found.count == change.run.count,
                  found.indices.contains(change.run.index) else { return nil }
            let range = found[change.run.index]
            edits.append((range, encoded(change.new).replacingOccurrences(of: "\n", with: "<br>")))
            if change.joinsLine, let before = places.values.joined().map(\.upperBound).filter({ $0 <= range.lowerBound }).max() {
                edits.append((before..<range.lowerBound, withoutBreaks(chars[before..<range.lowerBound])))
            }
        }
        edits.sort { $0.range.lowerBound > $1.range.lowerBound }
        var output = chars
        for edit in edits { output.replaceSubrange(edit.range, with: Array(edit.text)) }
        return String(output)
    }

    /// What stands between two runs, without its line breaks and the space around them.
    private static func withoutBreaks(_ source: ArraySlice<Character>) -> String {
        String(source).replacingOccurrences(of: #"\s*<br\b[^>]*>\s*"#, with: "", options: [.regularExpression, .caseInsensitive])
    }

    /// Whether every one of `runs` can be changed in `html`.
    static func holds(_ runs: [Run], inHTML html: String) -> Bool {
        !runs.isEmpty && changing(runs.map { RunChange(run: $0, new: $0.text) }, inHTML: html) != nil
    }

    // MARK: The source, as visible lines

    /// One character of a visible line: what it reads as, the run it came
    /// from and the source characters it stands for — an entity's whole
    /// spelling, a whitespace run's every character.
    struct Cell: Equatable {
        let char: Character
        let run: Int
        let source: Range<Int>
    }

    struct VisibleLine: Equatable {
        var cells: [Cell] = []
        var text: String { String(cells.map(\.char)) }
        /// The cells between the first and the last that are not spaces.
        var trimmedRange: Range<Int> {
            guard let first = cells.firstIndex(where: { $0.char != " " }),
                  let last = cells.lastIndex(where: { $0.char != " " }) else { return 0..<0 }
            return first..<(last + 1)
        }
    }

    /// The text of the page as the lines it draws, each remembering where its
    /// characters live in the source.
    static func visibleLines(of chars: [Character]) -> [VisibleLine] {
        var lines: [VisibleLine] = []
        var current = VisibleLine()
        var runCount = 0
        func closeLine() {
            if current.cells.contains(where: { $0.char != " " }) { lines.append(current) }
            current = VisibleLine()
        }
        func startsTag(at index: Int) -> Bool {
            guard index + 1 < chars.count, chars[index] == "<" else { return false }
            let next = chars[index + 1]
            return next.isLetter || next == "/" || next == "!" || next == "?"
        }
        func matches(_ word: String, at index: Int) -> Bool {
            let needle = Array(word)
            guard index + needle.count <= chars.count else { return false }
            for (offset, char) in needle.enumerated() where chars[index + offset].lowercased() != String(char) { return false }
            return true
        }
        func tagEnd(from index: Int) -> Int {
            var i = index
            var quote: Character? = nil
            while i < chars.count {
                let char = chars[i]
                if let open = quote {
                    if char == open { quote = nil }
                } else if char == "\"" || char == "'" {
                    quote = char
                } else if char == ">" {
                    return i
                }
                i += 1
            }
            return chars.count - 1
        }

        var index = 0
        while index < chars.count {
            if startsTag(at: index) {
                if matches("<!--", at: index) {
                    var end = index + 4
                    while end < chars.count, !matches("-->", at: end) { end += 1 }
                    index = min(chars.count, end + 3)
                    continue
                }
                if chars[index + 1] == "!" || chars[index + 1] == "?" {
                    index = tagEnd(from: index) + 1
                    continue
                }
                var nameStart = index + 1
                let closing = chars[nameStart] == "/"
                if closing { nameStart += 1 }
                var nameEnd = nameStart
                while nameEnd < chars.count, chars[nameEnd].isLetter || chars[nameEnd].isNumber || chars[nameEnd] == "-" || chars[nameEnd] == ":" {
                    nameEnd += 1
                }
                let name = String(chars[nameStart..<nameEnd]).lowercased()
                let end = tagEnd(from: index)
                if !closing, rawTextTags.contains(name), !(end > index && chars[end - 1] == "/") {
                    // Skip to the matching close tag; its contents are not text.
                    var close = end + 1
                    while close < chars.count {
                        if matches("</\(name)", at: close) {
                            let after = close + name.count + 2
                            if after >= chars.count || chars[after] == ">" || chars[after].isWhitespace { break }
                        }
                        close += 1
                    }
                    closeLine()
                    index = close < chars.count ? tagEnd(from: close) + 1 : chars.count
                    continue
                }
                if blockTags.contains(name) { closeLine() }
                index = end + 1
                continue
            }

            // A text run, up to the next tag.
            var end = index
            while end < chars.count, !startsTag(at: end) { end += 1 }
            let run = runCount
            runCount += 1
            var i = index
            while i < end {
                let char = chars[i]
                if char.isWhitespace {
                    var j = i
                    while j < end, chars[j].isWhitespace { j += 1 }
                    // One space, unless the line already ends in one or is
                    // empty; the source characters then stay as they are.
                    if let last = current.cells.last, last.char != " " {
                        current.cells.append(Cell(char: " ", run: run, source: i..<j))
                    }
                    i = j
                    continue
                }
                if char == "&", let (decoded, length) = LocalSite.decodeEntity(in: chars, at: i) {
                    if decoded.isWhitespace {
                        if let last = current.cells.last, last.char != " " {
                            current.cells.append(Cell(char: " ", run: run, source: i..<(i + length)))
                        }
                    } else {
                        current.cells.append(Cell(char: decoded, run: run, source: i..<(i + length)))
                    }
                    i += length
                    continue
                }
                current.cells.append(Cell(char: char, run: run, source: i..<(i + 1)))
                i += 1
            }
            index = end
        }
        closeLine()
        return lines
    }

    // MARK: Matching

    /// Where a selection line's text sits in a visible line.
    struct Span: Equatable {
        let line: Int
        let range: Range<Int>
    }

    /// Every place the selection reads in the page: one span per selection
    /// line, on consecutive visible lines.
    static func matches(for selection: [String], in lines: [VisibleLine]) -> [[Span]] {
        var found: [[Span]] = []
        if selection.count == 1 {
            let needle = Array(selection[0])
            for (lineIndex, line) in lines.enumerated() {
                let trimmed = line.trimmedRange
                let hay = Array(line.cells[trimmed].map(\.char))
                for start in occurrences(of: needle, in: hay) {
                    let from = trimmed.lowerBound + start
                    found.append([Span(line: lineIndex, range: from..<(from + needle.count))])
                }
            }
            return found
        }
        guard lines.count >= selection.count else { return [] }
        for start in 0...(lines.count - selection.count) {
            var spans: [Span] = []
            for (offset, wanted) in selection.enumerated() {
                let line = lines[start + offset]
                let trimmed = line.trimmedRange
                let text = Array(line.cells[trimmed].map(\.char))
                let needle = Array(wanted)
                let range: Range<Int>?
                if offset == 0 {
                    range = text.count >= needle.count && Array(text.suffix(needle.count)) == needle
                        ? (trimmed.upperBound - needle.count)..<trimmed.upperBound : nil
                } else if offset == selection.count - 1 {
                    range = text.count >= needle.count && Array(text.prefix(needle.count)) == needle
                        ? trimmed.lowerBound..<(trimmed.lowerBound + needle.count) : nil
                } else {
                    range = text == needle ? trimmed : nil
                }
                guard let range else { break }
                spans.append(Span(line: start + offset, range: range))
            }
            if spans.count == selection.count { found.append(spans) }
        }
        return found
    }

    /// Every start of `needle` in `hay`, overlapping ones included.
    static func occurrences(of needle: [Character], in hay: [Character]) -> [Int] {
        guard !needle.isEmpty, hay.count >= needle.count else { return [] }
        var starts: [Int] = []
        for start in 0...(hay.count - needle.count) where hay[start] == needle[0] {
            var matched = true
            for offset in 1..<needle.count where hay[start + offset] != needle[offset] {
                matched = false
                break
            }
            if matched { starts.append(start) }
        }
        return starts
    }
}

// MARK: - Changing one part of a file's own text

/// A change to a site file's source, small enough to say out loud: one piece
/// of the file's text replaced, or one element named by its `id` replaced
/// whole, with every other character of the file left as it was.
///
/// The product owner (2026-12-19), of concept cards: "i need to be able to
/// say like please update this piece". `save_animation` takes the whole page
/// again and `replace_site_text` only the words a reader sees; this is the
/// edit in between, the one an assistant makes while the learner is talking.
/// An element is found by scanning the source as written (comments and the
/// contents of scripts and styles never hold one), so the text an assistant
/// is handed for "this part" is the file's own and its edit applies exactly.
enum SiteSourceEdit {
    struct Edit: Equatable {
        enum Target: Equatable {
            /// A piece of the file's text, character for character.
            case text(String)
            /// The element whose `id` attribute is this, start tag to end tag.
            case element(id: String)
        }
        var target: Target
        var replacement: String
    }

    /// What one edit replaced, for the answer.
    struct Change: Equatable {
        var target: Edit.Target
        var before: String
        var after: String
    }

    struct Applied: Equatable {
        var text: String
        var changes: [Change]
    }

    enum Failure: Error, LocalizedError, Equatable {
        case emptyFind
        case textNotFound(String)
        case textAmbiguous(String, Int)
        case noElement(String)
        case severalElements(String, Int)
        case unclosedElement(String)
        case unchanged

        var errorDescription: String? {
            switch self {
            case .emptyFind:
                return "find is empty. Pass the text to replace as it is in the file, or name an element with element_id."
            case .textNotFound(let find):
                return "“\(Self.sample(find))” does not occur in the file. find is the file's own text, character for character, which can differ from what the page shows once its scripts have run; read the file with read_site_file, or name the element with element_id."
            case .textAmbiguous(let find, let count):
                return "“\(Self.sample(find))” occurs \(count) times in the file. Pass more of the text around it so it names one place, or name the element with element_id."
            case .noElement(let id):
                return "No element in the file has id “\(id)”. An element a script makes while the page runs is not in the file; read the file with read_site_file and pass find instead."
            case .severalElements(let id, let count):
                return "\(count) elements in the file have id “\(id)”. Pass find with the text of the one to change."
            case .unclosedElement(let id):
                return "The element with id “\(id)” has no end tag in the file. Pass find with the text to change instead."
            case .unchanged:
                return "Nothing changed: the replacement is the text the file already holds."
            }
        }

        static func sample(_ text: String) -> String {
            let line = text.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
                .trimmingCharacters(in: .whitespaces)
            return line.count > 80 ? String(line.prefix(80)) + "…" : line
        }
    }

    /// The edits made in order, each on the text the one before it left. All
    /// of them apply or none does.
    static func apply(_ edits: [Edit], to original: String) throws -> Applied {
        var text = original
        var changes: [Change] = []
        for edit in edits {
            switch edit.target {
            case .text(let find):
                let located = try textRange(of: find, replacement: edit.replacement, in: text)
                changes.append(Change(target: edit.target, before: String(text[located.range]), after: located.replacement))
                text.replaceSubrange(located.range, with: located.replacement)
            case .element(let id):
                let range = try elementRange(id: id, in: text)
                changes.append(Change(target: edit.target, before: String(text[range]), after: edit.replacement))
                text.replaceSubrange(range, with: edit.replacement)
            }
        }
        guard text != original else { throw Failure.unchanged }
        return Applied(text: text, changes: changes)
    }

    /// The one place `find` sits in the text. A file with Windows line ends
    /// is matched by text written with plain ones, and the replacement then
    /// takes the file's line ends too.
    static func textRange(
        of find: String,
        replacement: String,
        in text: String
    ) throws -> (range: Range<String.Index>, replacement: String) {
        guard !find.isEmpty else { throw Failure.emptyFind }
        var needle = find
        var replacement = replacement
        var found = literalRanges(of: needle, in: text)
        if found.isEmpty, text.contains("\r\n"), find.contains("\n"), !find.contains("\r\n") {
            needle = find.replacingOccurrences(of: "\n", with: "\r\n")
            replacement = replacement.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\n", with: "\r\n")
            found = literalRanges(of: needle, in: text)
        }
        guard let range = found.first else { throw Failure.textNotFound(find) }
        guard found.count == 1 else { throw Failure.textAmbiguous(find, found.count) }
        return (range, replacement)
    }

    static func literalRanges(of needle: String, in text: String) -> [Range<String.Index>] {
        var ranges: [Range<String.Index>] = []
        var from = text.startIndex
        while from < text.endIndex, let range = text.range(of: needle, options: .literal, range: from..<text.endIndex) {
            ranges.append(range)
            from = range.upperBound
        }
        return ranges
    }

    /// The source of the element with this id, or nil when the file has no
    /// such element, several, or one with no end tag.
    static func elementSource(id: String, in html: String) -> String? {
        guard let range = try? elementRange(id: id, in: html) else { return nil }
        return String(html[range])
    }

    /// Elements that never have an end tag.
    static let voidTags: Set<String> = [
        "area", "base", "br", "col", "embed", "hr", "img", "input", "link", "meta", "source", "track", "wbr",
    ]

    /// Elements whose contents are text to the parser, never tags.
    static let rawTextTags: Set<String> = ["script", "style", "textarea", "title"]

    private struct Tag {
        var start: Int
        /// The index after the tag's `>`.
        var end: Int
        var name: String
        var isClosing: Bool
        var isSelfClosing: Bool
        var id: String?
    }

    /// The element's whole source, from the `<` of its start tag to the `>`
    /// of its end tag.
    static func elementRange(id rawID: String, in html: String) throws -> Range<String.Index> {
        let span = try elementSpan(id: rawID, in: scanTags(Array(html)))
        return html.index(html.startIndex, offsetBy: span.lowerBound)..<html.index(html.startIndex, offsetBy: span.upperBound)
    }

    private static func elementSpan(id rawID: String, in tags: [Tag]) throws -> Range<Int> {
        let id = rawID.trimmingCharacters(in: .whitespacesAndNewlines)
        let holders = tags.indices.filter { !tags[$0].isClosing && tags[$0].id == id }
        guard let holder = holders.first, !id.isEmpty else { throw Failure.noElement(rawID) }
        guard holders.count == 1 else { throw Failure.severalElements(id, holders.count) }
        let open = tags[holder]
        var end = open.end
        if !open.isSelfClosing, !voidTags.contains(open.name) {
            var depth = 1
            var closed = false
            for tag in tags[(holder + 1)...] where tag.name == open.name {
                if tag.isClosing {
                    depth -= 1
                    if depth == 0 {
                        end = tag.end
                        closed = true
                        break
                    }
                } else if !tag.isSelfClosing {
                    depth += 1
                }
            }
            guard closed else { throw Failure.unclosedElement(id) }
        }
        return open.start..<end
    }

    /// The source without the elements of these ids. One that holds the element
    /// `keeping`, or lies in it, stays, and so does one the file has twice or
    /// never closes. The file is read once, however many go.
    static func removingElements(ids: [String], keeping kept: String, from html: String) -> String {
        let chars = Array(html)
        let tags = scanTags(chars)
        guard let own = try? elementSpan(id: kept, in: tags) else { return html }
        let gone = ids.compactMap { try? elementSpan(id: $0, in: tags) }.filter { !$0.overlaps(own) }.sorted { $0.lowerBound < $1.lowerBound }
        var out: [Character] = []
        var from = 0
        for span in gone where span.upperBound > from {
            if span.lowerBound > from { out += chars[from..<span.lowerBound] }
            from = span.upperBound
        }
        return String(out + chars[from...])
    }

    /// Every tag of the source in order, comments and the contents of
    /// scripts and styles passed over.
    private static func scanTags(_ chars: [Character]) -> [Tag] {
        func matches(_ text: String, at index: Int) -> Bool {
            let wanted = Array(text)
            guard index + wanted.count <= chars.count else { return false }
            for offset in wanted.indices where String(chars[index + offset]).lowercased() != String(wanted[offset]) {
                return false
            }
            return true
        }
        func isNameCharacter(_ char: Character) -> Bool {
            char.isLetter || char.isNumber || char == "-" || char == ":" || char == "_" || char == "."
        }
        /// The index of the tag's `>`, quotes respected; the last character
        /// when the tag never ends.
        func tagEnd(from index: Int) -> Int {
            var i = index
            var quote: Character? = nil
            while i < chars.count {
                let char = chars[i]
                if let open = quote {
                    if char == open { quote = nil }
                } else if char == "\"" || char == "'" {
                    quote = char
                } else if char == ">" {
                    return i
                }
                i += 1
            }
            return chars.count - 1
        }
        /// The value of the tag's `id` attribute, read between the name and
        /// the `>`.
        func idAttribute(from start: Int, to end: Int) -> String? {
            var i = start
            while i < end {
                while i < end, chars[i].isWhitespace || chars[i] == "/" { i += 1 }
                let nameStart = i
                while i < end, !chars[i].isWhitespace, chars[i] != "=", chars[i] != "/" { i += 1 }
                guard i > nameStart else { i += 1; continue }
                let name = String(chars[nameStart..<i]).lowercased()
                while i < end, chars[i].isWhitespace { i += 1 }
                var value: String? = nil
                if i < end, chars[i] == "=" {
                    i += 1
                    while i < end, chars[i].isWhitespace { i += 1 }
                    if i < end, chars[i] == "\"" || chars[i] == "'" {
                        let quote = chars[i]
                        let valueStart = i + 1
                        i = valueStart
                        while i < end, chars[i] != quote { i += 1 }
                        value = String(chars[valueStart..<i])
                        i += 1
                    } else {
                        let valueStart = i
                        while i < end, !chars[i].isWhitespace { i += 1 }
                        value = String(chars[valueStart..<i])
                    }
                }
                if name == "id", let value { return value.trimmingCharacters(in: .whitespacesAndNewlines) }
            }
            return nil
        }

        var tags: [Tag] = []
        var index = 0
        while index < chars.count {
            guard chars[index] == "<", index + 1 < chars.count else { index += 1; continue }
            if matches("<!--", at: index) {
                var end = index + 4
                while end < chars.count, !(chars[end] == "-" && matches("-->", at: end)) { end += 1 }
                index = min(chars.count, end + 3)
                continue
            }
            let next = chars[index + 1]
            if next == "!" || next == "?" {
                index = tagEnd(from: index) + 1
                continue
            }
            var nameStart = index + 1
            let isClosing = next == "/"
            if isClosing { nameStart += 1 }
            guard nameStart < chars.count, chars[nameStart].isLetter else { index += 1; continue }
            var nameEnd = nameStart
            while nameEnd < chars.count, isNameCharacter(chars[nameEnd]) { nameEnd += 1 }
            let name = String(chars[nameStart..<nameEnd]).lowercased()
            let close = tagEnd(from: index)
            let isSelfClosing = !isClosing && close > index && chars[close - 1] == "/"
            tags.append(Tag(
                start: index,
                end: close + 1,
                name: name,
                isClosing: isClosing,
                isSelfClosing: isSelfClosing,
                id: isClosing ? nil : idAttribute(from: nameEnd, to: isSelfClosing ? close - 1 : close)
            ))
            index = close + 1
            if !isClosing, !isSelfClosing, rawTextTags.contains(name) {
                // Up to its own end tag the contents are text: a "<" in a
                // script is a comparison, never a tag.
                var end = index
                while end < chars.count {
                    if chars[end] == "<", matches("</\(name)", at: end) {
                        let after = end + name.count + 2
                        if after >= chars.count || chars[after] == ">" || chars[after].isWhitespace || chars[after] == "/" { break }
                    }
                    end += 1
                }
                index = end
            }
        }
        return tags
    }
}
