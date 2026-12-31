import CoreGraphics
import Foundation

// MARK: - The papers a slide prints
//
// "in all slides, if there are some papers referenced, can you make sure those
// are clickable in our slides viewer?", "already during ingestion" (product
// owner, 2026-12-30). A slide credits a paper in a line such as "Holt et al. Sci
// Adv 2019", with no title and no address. This file finds those lines and
// writes the links into the slide's own page, so they work wherever the slide is
// shown: in a deck, on a canvas and on the iPhone. Which paper a line means is
// asked of Crossref (`SlideCitationService.paper(printedAs:)`); the work is done
// by `SlidePaperLinker`.

/// One paper as a slide names it: by its authors, journal and year, or by its DOI.
struct PrintedPaper: Equatable, Sendable {
    var authors: [String] = []
    var journal = ""
    var year = ""
    var volume: String?
    var doi: String?
    /// Where it stands in the text that was read, in UTF-16 units.
    var range: NSRange

    /// What the answer is kept under: the same line on another slide is the same paper.
    var key: String {
        if let doi { return "doi:" + doi.lowercased() }
        return ([authors.joined(separator: ";"), journal, year, volume ?? ""].joined(separator: "|"))
            .lowercased().split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
}

/// The paper a line turned out to mean.
struct SlidePaperLink: Codable, Equatable, Sendable {
    let doi: String
    let title: String
    var authors: String?
    var journal: String?
    var year: String?

    var url: URL? {
        doi.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed).flatMap { URL(string: "https://doi.org/" + $0) }
    }
}

/// A linked line on a slide's picture: its place as parts of the picture's width
/// and height, from the top left.
struct SlidePaperArea: Codable, Equatable, Sendable {
    let box: CGRect
    let link: SlidePaperLink
}

// MARK: - Reading the lines

enum SlidePaperText {
    private static let start = #"(?:\p{Lu}[\p{L}.\-]*|eLife|bioRxiv|medRxiv|iScience|npj|mBio)"#
    private static let noEtAl = #"(?!(?i:et\.?\s*al\b))"#
    private static let separator = #"\.?\s*[,.:;]?\s*\(?"#
    private static let year = #"((?:19|20)\d{2})(?!\d)[a-c]?\)?"#

    private static let etAl = pattern(#"\b[Ee][Tt]\.?\s*[Aa][Ll]\b"#)
    private static let and = pattern(#"\s(?:and|&)\s"#)
    /// "Sci Adv 5, 341 (Oct 2019)": the journal first. 1 journal, 2 volume, 3 year.
    private static let journalFirst = pattern([
        separator, "(", noEtAl, start, #"(?:\s+"#, noEtAl, #"(?:\p{L}[\p{L}.\-]*|&)){0,7}?)[,.]?"#,
        #"(?:[\s,]+(\d{1,4})(?:\s?\([\d\-–]{1,7}\))?(?:\s?[:,]\s?\p{L}{0,6}\d[\w.\-–]*)?)?"#,
        #"[\s,;]*\(?(?:(?:Jan|Feb|Mar|Apr|May|Jun|Jul|Aug|Sep|Oct|Nov|Dec)[a-z]*\.?\s+)?"#, year,
    ].joined())
    /// "(2019) Sci Adv": the year first. 1 year, 2 journal.
    private static let yearFirst = pattern([
        separator, year, #"[,.:]?\s*("#, noEtAl, start, #"(?:\s+"#, noEtAl,
        #"(?:\p{Lu}[\p{L}.\-]*|of|the|and|in|for|&)){0,7}+)(?=\s*(?:[,;:)\]\d(]|\n|$))"#,
    ].joined())
    private static let secondAuthor = pattern(#"((?:\p{Ll}{2,3}\s){0,2}\p{Lu}[\p{L}'’\-]+)[.,](?=\s)"#)
    private static let doi = pattern(#"(?:(?:https?://)?(?:dx\.)?doi\.org/|\b[Dd][Oo][Ii]:?\s*)?\b10\.\d{4,9}/[^\s"<>]+"#)
    private static let word = pattern(#"\p{Lu}[\p{L}'’\-‐‑–]*\p{Ll}[\p{L}'’\-‐‑–]*"#)
    private static let initials = pattern(#"(?:\p{Lu}\.?-?){1,3}"#)
    private static let token = pattern(#"\S+"#)

    private static let particles: Set<String> = [
        "van", "von", "der", "den", "de", "del", "della", "di", "da", "du", "la", "le", "ten", "ter",
    ]
    /// Capitalised words that lead up to a name and are none.
    private static let noise: Set<String> = [
        "from", "in", "by", "see", "after", "figure", "fig", "source", "sources", "adapted", "modified", "data",
        "image", "credit", "ref", "reference", "references", "the", "and", "with",
    ]

    /// Whether `text` can hold such a line at all.
    static func mayNamePapers(_ text: String) -> Bool {
        text.range(of: #"\bet\.?(?:\s|&nbsp;)*al\b|\b10\.\d{4,9}/|(?:and|&(?:amp;)?)\s[^\n]{2,80}(?:19|20)\d{2}"#, options: [.regularExpression, .caseInsensitive]) != nil
    }

    /// Whether a slide with this text is worth a model's look: a slide that shows a paper, in
    /// a line or as a picture of its first page, nearly always prints a year, "et al" or a DOI.
    static func mayShowPapers(_ text: String) -> Bool {
        text.allSatisfy(\.isWhitespace)
            || text.range(of: #"\b(?:19|20)\d{2}\b|\bet\.?\s*al\b|\b10\.\d{4,9}/|\bdoi\b"#, options: [.regularExpression, .caseInsensitive]) != nil
    }

    /// The papers named in `text`, in order. A newline is a wrapped line. A line
    /// that lacks its journal or year names no paper for certain and is left out.
    static func papers(in text: String) -> [PrintedPaper] {
        let whole = text as NSString
        var found: [PrintedPaper] = []
        func add(_ paper: PrintedPaper) {
            guard !found.contains(where: { NSIntersectionRange($0.range, paper.range).length > 0 }) else { return }
            var paper = paper
            // The bracket around the line is not part of it.
            while paper.range.length > 0, whole.character(at: NSMaxRange(paper.range) - 1) == 0x29, !whole.substring(with: paper.range).contains("(") {
                paper.range.length -= 1
            }
            found.append(paper)
        }

        for match in doi.matches(in: text, range: NSRange(location: 0, length: whole.length)) {
            let printed = whole.substring(with: match.range)
            guard let number = printed.range(of: #"10\.\d{4,9}/"#, options: .regularExpression),
                  let read = SlideCitationService.printedDOI(String(printed[number.lowerBound...])) else { continue }
            let kept = (printed as NSString).range(of: read)
            let length = kept.location == NSNotFound ? match.range.length : NSMaxRange(kept)
            add(PrintedPaper(doi: read, range: NSRange(location: match.range.location, length: length)))
        }
        for match in etAl.matches(in: text, range: NSRange(location: 0, length: whole.length)) {
            guard let names = authors(before: match.range.location, in: whole, within: 160, several: true) else { continue }
            let after = window(from: NSMaxRange(match.range), length: 140, in: whole)
            func paper(_ found: NSTextCheckingResult, journal: Int, volume: Int?, year: Int) -> PrintedPaper {
                PrintedPaper(
                    authors: names.authors, journal: whole.substring(with: found.range(at: journal)), year: whole.substring(with: found.range(at: year)),
                    volume: volume.flatMap { part($0, of: found, in: whole) },
                    range: NSRange(location: names.start, length: NSMaxRange(found.range) - names.start)
                )
            }
            if let found = journalFirst.firstMatch(in: text, options: .anchored, range: after) {
                add(paper(found, journal: 1, volume: 2, year: 3))
            } else if let found = yearFirst.firstMatch(in: text, options: .anchored, range: after) {
                add(paper(found, journal: 2, volume: nil, year: 1))
            }
        }
        for match in and.matches(in: text, range: NSRange(location: 0, length: whole.length)) {
            guard let second = secondAuthor.firstMatch(in: text, options: .anchored, range: window(from: NSMaxRange(match.range), length: 60, in: whole)),
                  let first = authors(before: match.range.location, in: whole, within: 60, several: false),
                  let found = journalFirst.firstMatch(in: text, options: .anchored, range: window(from: NSMaxRange(second.range), length: 140, in: whole)) else { continue }
            add(PrintedPaper(
                authors: first.authors + [whole.substring(with: second.range(at: 1))],
                journal: whole.substring(with: found.range(at: 1)), year: whole.substring(with: found.range(at: 3)),
                volume: part(2, of: found, in: whole),
                range: NSRange(location: first.start, length: NSMaxRange(found.range) - first.start)
            ))
        }
        return found.sorted { $0.range.location < $1.range.location }
    }

    /// The names that end at `end`, read backwards from it a word at a time:
    /// "Holt Z, Lee B, van der Berg". Nil when no name stands there.
    private static func authors(before end: Int, in text: NSString, within: Int, several: Bool) -> (authors: [String], start: Int)? {
        let from = max(0, end - within)
        let words = token.matches(in: text as String, range: NSRange(location: from, length: end - from)).map(\.range)
        var names: [String] = [], name: [String] = [], capitals = 0, start: Int?
        // True where another name may follow: at the end, after "and" and after a comma.
        var joined = true, isFirst = true
        var next = end
        func finishName() {
            if capitals > 0 { names.append(name.reversed().joined(separator: " ")) }
            name = []
            capitals = 0
        }
        for range in words.reversed() {
            let printed = text.substring(with: range)
            // A bracket or quote opens the line here: nothing before it belongs to it.
            let opened = printed.drop { !$0.isLetter && $0 != "&" }
            let opens = opened.count < printed.count
            var core = String(opened)
            let hasComma = core.hasSuffix(",")
            while core.hasSuffix(",") { core.removeLast() }
            let begins = range.location + (printed as NSString).length - (String(opened) as NSString).length
            if core == "and" || core == "&" {
                guard several, !isFirst else { break }
                finishName()
                joined = true
            } else {
                let gap = text.substring(with: NSRange(location: NSMaxRange(range), length: next - NSMaxRange(range)))
                if gap.contains("\n"), !hasComma, !joined { break }
                if hasComma, !isFirst {
                    guard several else { break }
                    if capitals > 0 { finishName() }
                }
                if matches(initials, core) {
                    name.append(core)
                } else if capitals > 0, particles.contains(core.lowercased()) {
                    name.append(core)
                } else if capitals < 2, matches(word, core), !noise.contains(core.lowercased()) {
                    name.append(core)
                    capitals += 1
                } else {
                    break
                }
                if capitals > 0 { start = begins }
                joined = false
            }
            isFirst = false
            next = range.location
            if opens || names.count == 6 { break }
        }
        finishName()
        guard !names.isEmpty, let start else { return nil }
        return (names.reversed(), start)
    }

    private static func pattern(_ text: String) -> NSRegularExpression {
        try! NSRegularExpression(pattern: text)
    }

    private static func matches(_ pattern: NSRegularExpression, _ text: String) -> Bool {
        let whole = NSRange(location: 0, length: (text as NSString).length)
        return pattern.firstMatch(in: text, options: .anchored, range: whole)?.range == whole
    }

    private static func window(from start: Int, length: Int, in text: NSString) -> NSRange {
        NSRange(location: start, length: min(length, text.length - start))
    }

    private static func part(_ index: Int, of match: NSTextCheckingResult, in text: NSString) -> String? {
        let range = match.range(at: index)
        return range.location == NSNotFound ? nil : text.substring(with: range)
    }

    // MARK: Lines read from a picture

    /// A line of text on a picture: its place, and that of a part of it, as
    /// `SlidePaperArea` counts them.
    struct Line {
        let text: String
        let box: CGRect
        let part: (NSRange) -> CGRect?
    }

    /// The papers named on a picture and where each stands. One that runs on into
    /// the line under it has a place on both.
    static func papers(on lines: [Line]) -> [(paper: PrintedPaper, boxes: [CGRect])] {
        var found: [(paper: PrintedPaper, boxes: [CGRect])] = []
        var taken: [Int: [NSRange]] = [:]
        for (index, line) in lines.enumerated() {
            for paper in papers(in: line.text) {
                taken[index, default: []].append(paper.range)
                found.append((paper, [line.part(paper.range) ?? line.box]))
            }
        }
        for (index, line) in lines.enumerated() {
            guard let below = lineBelow(index, in: lines) else { continue }
            let length = (line.text as NSString).length
            for paper in papers(in: line.text + "\n" + lines[below].text)
            where paper.range.location < length && NSMaxRange(paper.range) > length + 1 {
                let upper = NSRange(location: paper.range.location, length: length - paper.range.location)
                let lower = NSRange(location: 0, length: NSMaxRange(paper.range) - length - 1)
                let isTaken = taken[index, default: []].contains { NSIntersectionRange($0, upper).length > 0 }
                    || taken[below, default: []].contains { NSIntersectionRange($0, lower).length > 0 }
                guard !isTaken else { continue }
                taken[index, default: []].append(upper)
                taken[below, default: []].append(lower)
                found.append((paper, [line.part(upper) ?? line.box, lines[below].part(lower) ?? lines[below].box]))
            }
        }
        return found
    }

    /// The line a wrapped one goes on in: close under it, over the same width and as large.
    private static func lineBelow(_ index: Int, in lines: [Line]) -> Int? {
        let line = lines[index].box
        return lines.indices.filter { other in
            let box = lines[other].box
            let gap = box.minY - line.maxY
            let shared = min(box.maxX, line.maxX) - max(box.minX, line.minX)
            return other != index && gap > -0.4 * line.height && gap < 0.9 * line.height
                && box.midY > line.midY && box.height > 0.6 * line.height && box.height < 1.6 * line.height
                && shared > 0.3 * min(box.width, line.width)
        }.min { lines[$0].box.minY < lines[$1].box.minY }
    }

    // MARK: Journals

    /// A journal's full name where slides print a short one that Crossref does not know.
    static func fullName(ofJournal printed: String) -> String {
        let short = printed.lowercased().replacingOccurrences(of: ".", with: " ").split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return journalNames[short] ?? printed.trimmingCharacters(in: CharacterSet(charactersIn: " .\n"))
    }

    private static let journalNames: [String: String] = [
        "pnas": "Proceedings of the National Academy of Sciences",
        "pnas usa": "Proceedings of the National Academy of Sciences",
        "proc natl acad sci": "Proceedings of the National Academy of Sciences",
        "proc natl acad sci usa": "Proceedings of the National Academy of Sciences",
        "proc natl acad sci u s a": "Proceedings of the National Academy of Sciences",
        "pnec": "Psychoneuroendocrinology", "psychoneuroendocrinol": "Psychoneuroendocrinology",
        "psychoneuroendo": "Psychoneuroendocrinology",
        "jbc": "Journal of Biological Chemistry", "j biol chem": "Journal of Biological Chemistry",
        "jci": "Journal of Clinical Investigation", "j clin invest": "Journal of Clinical Investigation",
        "jci insight": "JCI Insight",
        "nejm": "New England Journal of Medicine", "n engl j med": "New England Journal of Medicine",
        "nat commun": "Nature Communications", "nat comm": "Nature Communications", "nat comms": "Nature Communications",
        "commun biol": "Communications Biology", "comm biol": "Communications Biology",
        "nat aging": "Nature Aging", "nat metab": "Nature Metabolism", "nat med": "Nature Medicine",
        "nat genet": "Nature Genetics", "nat neurosci": "Nature Neuroscience", "nat methods": "Nature Methods",
        "nat biotechnol": "Nature Biotechnology", "nat biotech": "Nature Biotechnology",
        "nat cell biol": "Nature Cell Biology", "nat chem biol": "Nature Chemical Biology",
        "nat immunol": "Nature Immunology", "nat struct mol biol": "Nature Structural & Molecular Biology",
        "nat rev mol cell biol": "Nature Reviews Molecular Cell Biology", "nat rev neurosci": "Nature Reviews Neuroscience",
        "nat rev genet": "Nature Reviews Genetics", "nat rev endocrinol": "Nature Reviews Endocrinology",
        "sci adv": "Science Advances", "sci rep": "Scientific Reports", "sci transl med": "Science Translational Medicine",
        "sci signal": "Science Signaling",
        "cell metab": "Cell Metabolism", "cell rep": "Cell Reports", "cell rep med": "Cell Reports Medicine",
        "mol cell": "Molecular Cell", "dev cell": "Developmental Cell", "cell syst": "Cell Systems",
        "curr biol": "Current Biology", "embo j": "The EMBO Journal", "embo rep": "EMBO reports",
        "j cell biol": "Journal of Cell Biology", "jcb": "Journal of Cell Biology",
        "j physiol": "The Journal of Physiology", "j neurosci": "Journal of Neuroscience",
        "nucleic acids res": "Nucleic Acids Research", "nar": "Nucleic Acids Research",
        "hum mol genet": "Human Molecular Genetics", "faseb j": "The FASEB Journal",
        "biol psychiatry": "Biological Psychiatry", "mol psychiatry": "Molecular Psychiatry",
        "psychosom med": "Psychosomatic Medicine", "trends cell biol": "Trends in Cell Biology",
        "trends endocrinol metab": "Trends in Endocrinology & Metabolism",
        "mol genet metab": "Molecular Genetics and Metabolism",
        "nat hum behav": "Nature Human Behaviour", "nat hum behaviour": "Nature Human Behaviour",
        "sci data": "Scientific Data", "life sci alliance": "Life Science Alliance",
        "biol psychiatr": "Biological Psychiatry", "endocr rev": "Endocrine Reviews",
        "neurosci biobehav rev": "Neuroscience & Biobehavioral Reviews",
        "science transl med": "Science Translational Medicine",
        "ajp cell physiol": "American Journal of Physiology-Cell Physiology",
        "am j physiol cell physiol": "American Journal of Physiology-Cell Physiology",
        "j am geriatr": "Journal of the American Geriatrics Society",
        "j am geriatr soc": "Journal of the American Geriatrics Society",
        "nbt": "Nature Biotechnology", "nature biotech": "Nature Biotechnology",
        "nature comm": "Nature Communications", "nature bme": "Nature Biomedical Engineering",
        "nrdd": "Nature Reviews Drug Discovery", "nat nanotechnol": "Nature Nanotechnology",
        "nat nano": "Nature Nanotechnology", "jacs": "Journal of the American Chemical Society",
        "hmg": "Human Molecular Genetics", "ajhg": "The American Journal of Human Genetics",
        "anal chem": "Analytical Chemistry", "chem sci": "Chemical Science",
        "circ res": "Circulation Research", "exp neurol": "Experimental Neurology",
        "ann neurol": "Annals of Neurology", "annals neurol": "Annals of Neurology",
        "jama neurol": "JAMA Neurology", "mol cell neurosci": "Molecular and Cellular Neuroscience",
        "kidney int": "Kidney International", "j mol biol": "Journal of Molecular Biology",
        "biochem j": "Biochemical Journal", "trends biochem sci": "Trends in Biochemical Sciences",
        "trends in biochem sci": "Trends in Biochemical Sciences", "free radic biol med": "Free Radical Biology and Medicine",
        "j inherit metab dis": "Journal of Inherited Metabolic Disease", "jap": "Journal of Applied Physiology",
        "ajrccm": "American Journal of Respiratory and Critical Care Medicine", "j endocr soc": "Journal of the Endocrine Society",
        "ann thorac surg": "The Annals of Thoracic Surgery", "j thorac cardiovasc surg": "The Journal of Thoracic and Cardiovascular Surgery",
        "j heart lung transplant": "The Journal of Heart and Lung Transplantation",
        "mol metab": "Molecular Metabolism", "plos biol": "PLOS Biology", "plos genet": "PLOS Genetics",
    ]
}

// MARK: - Links over a slide's picture

/// The part of a picture slide's page that lays a link over each line. It stands
/// between two marks, so it can be taken out again and the page is as it was made.
enum SlidePaperBlock {
    private static let opening = "<!--papers-->"
    private static let closing = "<!--/papers-->\n"
    /// The rest of the page's slide begins here, over the links.
    private static let place = "<button id=\"sources\""

    static func removed(from html: String) -> String {
        guard let start = html.range(of: opening),
              let end = html.range(of: closing, range: start.upperBound..<html.endIndex) else { return html }
        return html.replacingCharacters(in: start.lowerBound..<end.upperBound, with: "")
    }

    /// The page with links over `areas` of its picture, `shape` wide for each
    /// part high, in place of those it had.
    static func set(_ areas: [SlidePaperArea], in html: String, shape: CGFloat) -> String {
        let plain = removed(from: html)
        guard !areas.isEmpty, shape > 0, let button = plain.range(of: place) else { return plain }
        // The picture stands whole in the middle of a slide of 16 by 9.
        let slide: CGFloat = 16.0 / 9.0
        let width = min(1, shape / slide), height = min(1, slide / shape)
        func percent(_ part: CGFloat) -> String {
            String(format: "%.2f%%", locale: Locale(identifier: "en_US_POSIX"), Double(min(max(part, 0), 1)) * 100)
        }
        let links = areas.compactMap { area -> String? in
            guard let url = area.link.url else { return nil }
            let style = "left:\(percent((1 - width) / 2 + area.box.minX * width));top:\(percent((1 - height) / 2 + area.box.minY * height));"
                + "width:\(percent(area.box.width * width));height:\(percent(area.box.height * height))"
            return "<a class=\"paper\" href=\"\(escaped(url.absoluteString))\" aria-label=\"\(escaped("Open paper: " + area.link.title))\" data-paper=\"\(escaped(area.link.title))\" style=\"\(style)\"></a>\n"
        }
        guard !links.isEmpty else { return plain }
        let block = """
        \(opening)<style>
        .paper{position:absolute;box-sizing:border-box;border-bottom:.16cqw solid #2f8ef4}
        .paper::after{content:"";position:absolute;inset:-.5cqw -.3cqw}
        .paper:hover{background:rgba(47,142,244,.16)}
        .paper:focus-visible{outline:.2cqw solid #2f8ef4;outline-offset:.2cqw}
        </style>
        \(links.joined())\(closing)
        """
        return plain.replacingCharacters(in: button.lowerBound..<button.lowerBound, with: block)
    }

    /// Where the page's links stand, as parts of the slide, from its top left.
    static func boxes(in html: String) -> [CGRect] {
        guard let start = html.range(of: opening), let end = html.range(of: closing, range: start.upperBound..<html.endIndex) else { return [] }
        let block = String(html[start.upperBound..<end.lowerBound])
        guard let pattern = try? NSRegularExpression(pattern: #"left:([\d.]+)%;top:([\d.]+)%;width:([\d.]+)%;height:([\d.]+)%"#) else { return [] }
        let text = block as NSString
        return pattern.matches(in: block, range: NSRange(location: 0, length: text.length)).map { match in
            let parts = (1...4).map { CGFloat(Double(text.substring(with: match.range(at: $0))) ?? 0) / 100 }
            return CGRect(x: parts[0], y: parts[1], width: parts[2], height: parts[3])
        }
    }

    fileprivate static func escaped(_ text: String) -> String {
        text.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;").replacingOccurrences(of: "\"", with: "&quot;")
    }
}

// MARK: - The papers of a deck

/// A paper that slides of a deck link to, and the first of them that does.
struct DeckPaper: Identifiable, Equatable, Sendable {
    let url: URL
    let title: String
    let slideID: String
    /// Where that slide stands in the deck, counted from 1.
    let number: Int

    var id: String { url.absoluteString.lowercased() }

    /// The papers linked on `pages`, a deck's slides in order, each once.
    static func papers(on pages: [(slideID: String, html: String)]) -> [DeckPaper] {
        guard let pattern = try? NSRegularExpression(pattern: #"<a [^>]*?href="(https://doi\.org/[^"]+)"[^>]*? data-paper="([^"]*)""#) else { return [] }
        var seen: Set<String> = [], papers: [DeckPaper] = []
        for (offset, page) in pages.enumerated() where page.html.contains("data-paper=") {
            let text = page.html as NSString
            for match in pattern.matches(in: page.html, range: NSRange(location: 0, length: text.length)) {
                guard let url = URL(string: unescaped(text.substring(with: match.range(at: 1)))) else { continue }
                let paper = DeckPaper(url: url, title: unescaped(text.substring(with: match.range(at: 2))), slideID: page.slideID, number: offset + 1)
                if seen.insert(paper.id).inserted { papers.append(paper) }
            }
        }
        return papers
    }

    private static func unescaped(_ text: String) -> String {
        text.replacingOccurrences(of: "&quot;", with: "\"").replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&lt;", with: "<").replacingOccurrences(of: "&amp;", with: "&")
    }
}

// MARK: - Links in a slide's own words

/// A slide written as a page, by an assistant: its papers stand in its text.
enum SlidePaperPage {
    private static let inline: Set<String> = [
        "b", "i", "em", "strong", "span", "sub", "sup", "small", "tspan", "cite", "u", "font", "mark", "wbr",
    ]
    /// What holds no words of the slide, or a link already.
    private static let passed: Set<String> = [
        "a", "script", "style", "title", "head", "button", "textarea", "template", "noscript", "desc", "select",
    ]

    static func papers(in html: String) -> [PrintedPaper] {
        SlidePaperText.mayNamePapers(html) ? places(in: Array(html.utf16)).map(\.paper) : []
    }

    /// The page with each paper of `links`, by `PrintedPaper.key`, made a link in
    /// its own colour. What is a link already stays as it is.
    static func linked(_ html: String, links: [String: SlidePaperLink]) -> String {
        guard !links.isEmpty else { return html }
        var units = Array(html.utf16)
        for place in places(in: units).reversed() {
            guard let link = links[place.paper.key], let url = link.url else { continue }
            units.insert(contentsOf: Array("</a>".utf16), at: place.end)
            let tag = "<a href=\"\(SlidePaperBlock.escaped(url.absoluteString))\" data-paper=\"\(SlidePaperBlock.escaped(link.title))\" style=\"color:inherit;text-decoration:underline\">"
            units.insert(contentsOf: Array(tag.utf16), at: place.start)
        }
        return String(decoding: units, as: UTF16.self)
    }

    /// Each paper with where it begins and ends in the page. One that a tag cuts
    /// across is left out: a link around it would break the page.
    private static func places(in html: [UInt16]) -> [(paper: PrintedPaper, start: Int, end: Int)] {
        var found: [(paper: PrintedPaper, start: Int, end: Int)] = []
        // One stretch of words, and where each unit of it stands in the page.
        var text: [UInt16] = [], starts: [Int] = [], ends: [Int] = []
        var tags: [(at: Int, name: String, closes: Bool)] = []

        func finish() {
            defer { text = []; starts = []; ends = []; tags = [] }
            guard text.count > 8 else { return }
            for paper in SlidePaperText.papers(in: String(decoding: text, as: UTF16.self)) {
                let last = NSMaxRange(paper.range) - 1
                guard paper.range.location < starts.count, last < ends.count, last >= paper.range.location else { continue }
                let start = starts[paper.range.location], end = ends[last]
                var open: [String] = [], isWhole = true
                for tag in tags where tag.at >= start && tag.at < end {
                    if !tag.closes {
                        open.append(tag.name)
                    } else if open.last == tag.name {
                        open.removeLast()
                    } else {
                        isWhole = false
                    }
                }
                if isWhole, open.isEmpty { found.append((paper, start, end)) }
            }
        }
        func add(_ units: [UInt16], from start: Int, to end: Int) {
            for unit in units {
                text.append(unit)
                starts.append(start)
                ends.append(end)
            }
        }
        func index(of wanted: String, from start: Int) -> Int? {
            let wanted = Array(wanted.utf16)
            var at = start
            while at + wanted.count <= html.count {
                if zip(html[at...], wanted).allSatisfy({ lowercased($0) == $1 }) { return at }
                at += 1
            }
            return nil
        }

        let less = UInt16(0x3C), greater = UInt16(0x3E), ampersand = UInt16(0x26)
        var at = 0
        while at < html.count {
            let unit = html[at]
            if unit == ampersand, let read = entity(at: at, in: html) {
                add(read.units, from: at, to: at + read.length)
                at += read.length
                continue
            }
            guard unit == less, at + 1 < html.count else {
                // A page's own line breaks are spaces.
                add([unit == 0x0A || unit == 0x0D || unit == 0x09 || unit == 0xA0 ? 0x20 : unit], from: at, to: at + 1)
                at += 1
                continue
            }
            if html[at...].starts(with: "<!--".utf16) {
                at = index(of: "-->", from: at + 4).map { $0 + 3 } ?? html.count
                continue
            }
            let closes = html[at + 1] == 0x2F
            var end = at + (closes ? 2 : 1)
            let nameStart = end
            while end < html.count, isNameUnit(html[end]) { end += 1 }
            let name = String(decoding: html[nameStart..<end], as: UTF16.self).lowercased()
            guard !name.isEmpty || html[at + 1] == 0x21 || html[at + 1] == 0x3F else {
                add([unit], from: at, to: at + 1)
                at += 1
                continue
            }
            var quote: UInt16?
            while end < html.count {
                if let open = quote {
                    if html[end] == open { quote = nil }
                } else if html[end] == 0x22 || html[end] == 0x27 {
                    quote = html[end]
                } else if html[end] == greater {
                    break
                }
                end += 1
            }
            let after = min(end + 1, html.count)
            let isEmpty = end > at && end <= html.count && html[end - 1] == 0x2F
            if name == "br" {
                add([0x0A], from: at, to: at)
            } else if inline.contains(name) {
                if name == "tspan", !closes, String(decoding: html[at..<after], as: UTF16.self).range(of: #"\s(?:x|y|dy)="#, options: .regularExpression) != nil {
                    add([0x0A], from: at, to: at)
                }
                if name != "wbr", !isEmpty { tags.append((at, name, closes)) }
            } else {
                finish()
                if passed.contains(name), !closes, !isEmpty {
                    let close = index(of: "</" + name, from: after) ?? html.count
                    at = html[close...].firstIndex(of: greater).map { $0 + 1 } ?? html.count
                    continue
                }
            }
            at = after
        }
        finish()
        return found
    }

    private static func lowercased(_ unit: UInt16) -> UInt16 { (0x41...0x5A).contains(unit) ? unit + 0x20 : unit }

    private static func isNameUnit(_ unit: UInt16) -> Bool {
        (0x61...0x7A).contains(lowercased(unit)) || (0x30...0x39).contains(unit) || unit == 0x2D || unit == 0x3A
    }

    private static func entity(at start: Int, in html: [UInt16]) -> (units: [UInt16], length: Int)? {
        let end = min(start + 12, html.count)
        guard let close = html[start..<end].firstIndex(of: 0x3B) else { return nil }
        let printed = Array(String(decoding: html[start...close], as: UTF16.self))
        guard let (character, length) = SitePageText.decodeEntity(in: printed, at: 0), length == printed.count else { return nil }
        let units = Array(String(character).utf16)
        return (units == [0xA0] ? [0x20] : units, close - start + 1)
    }
}
