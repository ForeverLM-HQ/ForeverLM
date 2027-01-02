import AppKit
import Foundation
import PDFKit

/// What a reference entry prints that names its paper, read by rule.
///
/// Identity is never a model's to decide. A DOI, an arXiv id, a PubMed id or a web address is
/// either printed in the entry or it is not, and the same text always gives the same answer.
enum PaperReferenceIdentity {

    /// The DOI an entry prints, lower-cased: DOIs are case-insensitive, and one form is what
    /// the library and the catalogs compare on. Nil when the entry prints none.
    static func doi(in text: String) -> String? {
        PDFReferenceEntries.doi(inReferenceEntry: text)?.lowercased()
    }

    /// The doi.org address of a DOI.
    static func url(forDOI doi: String) -> String {
        "https://doi.org/\(doi)"
    }

    /// The PubMed address of a PubMed id.
    static func url(forPubMedID id: String) -> String {
        "https://pubmed.ncbi.nlm.nih.gov/\(id)/"
    }

    /// A DOI as stored, bare, from any form an agent or a catalog hands one over in: a doi.org
    /// address, a `doi:` prefix, or the bare `10.…/…`. Nil when it is not a DOI.
    static func normalizedDOI(_ raw: String?) -> String? {
        guard var text = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return nil }
        text = text.removingPercentEncoding ?? text
        if let range = text.range(of: "doi.org/", options: .caseInsensitive) {
            text = String(text[range.upperBound...])
        }
        if text.lowercased().hasPrefix("doi:") { text = String(text.dropFirst(4)) }
        text = text.trimmingCharacters(in: CharacterSet(charactersIn: " .,;)]"))
        guard text.range(of: #"^10\.\d{4,9}/\S+$"#, options: .regularExpression) != nil else { return nil }
        return text.lowercased()
    }

    /// An address an entry prints that names its paper, with the DOI when the address is a
    /// DOI's: the DOI first, then an arXiv id, a PubMed id, then any web address.
    static func printedLink(in text: String) -> (url: String, doi: String?, origin: PaperReference.LinkOrigin)? {
        if let doi = doi(in: text) {
            return (url(forDOI: doi), doi, .printedDOI)
        }
        if let id = firstMatch(of: #"arXiv:\s*(\d{4}\.\d{4,5})(?:v\d+)?"#, in: text)
            ?? firstMatch(of: #"arxiv\.org/(?:abs|pdf)/(\d{4}\.\d{4,5})"#, in: text) {
            return ("https://arxiv.org/abs/\(id)", nil, .printedURL)
        }
        if let id = firstMatch(of: #"(?:PMID|PubMed):?\s*(\d{5,9})"#, in: text) {
            return (url(forPubMedID: id), nil, .printedURL)
        }
        if var address = firstMatch(of: #"(https?://[^\s<>\"]+)"#, in: text) {
            while let last = address.last, ".,;:)]".contains(last) { address.removeLast() }
            guard let parsed = URL(string: address), parsed.host != nil else { return nil }
            return (address, nil, .printedURL)
        }
        return nil
    }

    private static func firstMatch(of pattern: String, in text: String) -> String? {
        guard let expression = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive),
              let match = expression.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              match.numberOfRanges >= 2, let range = Range(match.range(at: 1), in: text) else { return nil }
        return String(text[range])
    }

    /// The years an entry prints: 1900 to 2099, outside any address. A reference prints the
    /// year of its issue, and a title may print another, so every one is a candidate.
    static func years(in text: String) -> [Int] {
        let withoutAddresses = text
            .replacingOccurrences(of: #"10\.\d{4,9}/\S+"#, with: " ", options: .regularExpression)
            .replacingOccurrences(of: #"https?://\S+"#, with: " ", options: .regularExpression)
        // A year may follow a journal's full stop with no space ("J.Immunol.1987,138"), as a
        // typesetter that drops spaces prints it; never a digit, or a digit and its point
        // ("1.2019", a section or a version).
        guard let expression = try? NSRegularExpression(pattern: #"(?<!\d)(?<!\d\.)((?:19|20)\d{2})(?![\d])"#) else { return [] }
        let range = NSRange(withoutAddresses.startIndex..., in: withoutAddresses)
        return expression.matches(in: withoutAddresses, range: range).compactMap { match in
            Range(match.range(at: 1), in: withoutAddresses).flatMap { Int(withoutAddresses[$0]) }
        }
    }

    /// The first words of an entry after its number, on letters and digits alone: what two
    /// readings of one entry share when one closed a hyphenated line up and the other did not.
    static func leadKey(of text: String) -> String {
        String(String.UnicodeScalarView(lettersAndDigits(of: text).unicodeScalars.prefix(48)))
    }

    /// An entry's letters and digits alone, its number, accents and case aside.
    private static func lettersAndDigits(of text: String) -> String {
        var body = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if let number = body.range(of: #"^(?:\[\d{1,3}\]|\(\d{1,3}\)|\d{1,3}[.)]?)\s*"#, options: .regularExpression) {
            body.removeSubrange(number)
        }
        let key = body.precomposedStringWithCompatibilityMapping
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            .unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) }
        return String(String.UnicodeScalarView(key))
    }

    /// Whether `text`, read off the page where a link lands, starts on the end of the entry
    /// above and goes on into `entry`.
    static func text(_ text: String, runsInto entry: String) -> Bool {
        let lead = leadKey(of: entry)
        let shown = lettersAndDigits(of: text)
        return lead.unicodeScalars.count >= 30 && !shown.hasPrefix(lead) && shown.contains(lead)
    }

    /// Whether `text` is `entry` cut off: it starts late, in the entry above, or stops before
    /// the entry does. Another wording of the same reference is not.
    static func text(_ text: String, cutsOff entry: String) -> Bool {
        if self.text(text, runsInto: entry) { return true }
        let shown = lettersAndDigits(of: text)
        let whole = lettersAndDigits(of: entry)
        return shown.count >= 30 && whole.count > shown.count && whole.hasPrefix(shown)
    }

    /// An entry as a catalog search takes it: its number gone, the length held.
    static func searchText(of entry: String) -> String {
        var body = entry.trimmingCharacters(in: .whitespacesAndNewlines)
        if let number = body.range(of: #"^(?:\[\d{1,3}\]|\(\d{1,3}\)|\d{1,3}[.)]?)\s*"#, options: .regularExpression) {
            body.removeSubrange(number)
        }
        return String(body.prefix(400))
    }

    /// The journal, year, volume, first page and first author a PubMed citation match needs.
    /// Nil when the entry does not print enough of them to ask.
    static func pubmedCitation(in entry: String) -> (journal: String, year: String, volume: String, page: String, author: String)? {
        guard let author = PaperReferenceSummary.firstSurname(in: entry),
              let year = years(in: entry).last.map(String.init),
              let locator = volumeAndPage(in: entry),
              let journal = journal(in: entry, year: year) else { return nil }
        return (journal, year, locator.volume, locator.page, author)
    }

    /// Volume and first page as a list prints them: "2018; 5: 333-45", "29:1524–1532",
    /// "Cell 184, 33–63".
    static func volumeAndPage(in entry: String) -> (volume: String, page: String)? {
        let patterns = [
            #"(?:19|20)\d{2}[a-z]?\s*[;,:]\s*(\d+[A-Za-z]?)\s*[:;,]\s*([A-Za-z]?\d+)"#,
            #"\b(\d+[A-Za-z]?)\s*:\s*([A-Za-z]?\d+)\b"#,
            #"\b(\d+[A-Za-z]?)\s*,\s*(\d+)\s*[-–—]"#,
        ]
        for pattern in patterns {
            if let volume = firstMatch(of: pattern, in: entry, group: 1),
               let page = firstMatch(of: pattern, in: entry, group: 2) {
                return (volume, page)
            }
        }
        return nil
    }

    /// The venue between the printed title and the year.
    private static func journal(in entry: String, year: String) -> String? {
        guard let title = PaperReferenceSummary.printedTitle(in: entry),
              let titleRange = entry.range(of: title) else { return nil }
        let after = entry[titleRange.upperBound...]
        guard let yearRange = after.range(of: year) else { return nil }
        let journal = after[..<yearRange.lowerBound]
            .trimmingCharacters(in: CharacterSet(charactersIn: " .,;:()[]"))
        guard journal.count >= 2, journal.count <= 80 else { return nil }
        return journal
    }

    private static func firstMatch(of pattern: String, in text: String, group: Int) -> String? {
        guard let expression = try? NSRegularExpression(pattern: pattern),
              let match = expression.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              match.numberOfRanges > group, let range = Range(match.range(at: group), in: text) else { return nil }
        return String(text[range])
    }
}

// MARK: - Which catalog record an entry names

/// Whether a catalog record is the paper a reference entry prints.
///
/// A catalog's best match for a whole entry is only a candidate: a search always returns
/// something. A record is accepted when the entry prints it — its title letter for letter, or
/// its volume and first page beside its first author — and the year agrees. The first author
/// must be printed too, unless the title, the year, the volume and the first page all agree:
/// a catalog sometimes names a different first author than the list. A record that names no
/// authors is accepted only when the volume and first page agree. Only when exactly one paper
/// is accepted. Two eLife versions of one paper count as one, and a published record is kept
/// over its preprint. Anything looser puts a wrong link on a citation, which reads as a fact.
enum PaperReferenceCatalogMatch {

    /// The one record `entry` names among `records`, or nil.
    static func accepted(
        entry: String,
        among records: [SlideCitationService.ResolvedPaper]
    ) -> SlideCitationService.ResolvedPaper? {
        let matching = preferringPublished(records.filter { accepts($0, entry: entry) })
        if let one = uniquePaper(matching) { return one }
        // A paper and its preprint carry one title, one first author and years a year apart, so
        // both are accepted ("DunedinPACE …" in eLife 11 and on medRxiv). The entry says which
        // it cites: the one whose volume it prints. Still exactly one, or none.
        let issued = matching.filter { record in record.volume.map { printsToken($0, in: entry) } ?? false }
        if let one = uniquePaper(issued) { return one }
        // Two papers can share a title. The one whose volume and first page the entry prints
        // is the one it cites.
        let placed = matching.filter { record in
            guard let volume = record.volume, let page = record.firstPage else { return false }
            return printsToken(volume, in: entry) && printsToken(page, in: entry)
        }
        return uniquePaper(placed)
    }

    static func accepts(_ record: SlideCitationService.ResolvedPaper, entry: String) -> Bool {
        let locatorPrinted: Bool = {
            guard let volume = record.volume, let page = record.firstPage else { return false }
            return printsToken(volume, in: entry) && printsToken(page, in: entry)
        }()
        let titlePrinted = titleIsPrinted(record.title, in: entry, allowingShort: locatorPrinted)
        guard yearAgrees(record, entry: entry, titlePrinted: titlePrinted) else { return false }
        // Title, year, volume and first page together name one paper. A catalog's first author
        // that the list does not print does not then refuse it.
        if titlePrinted && locatorPrinted { return true }
        guard firstAuthorPrinted(record, entry: entry, locatorPrinted: locatorPrinted) else { return false }
        if titlePrinted { return true }
        // The title is not printed in full (a subtitle a list leaves out, a word a line break
        // broke): the record's volume and first page, printed beside its author and year, name
        // the paper as surely. Not a record that names no authors: nothing then tells an editorial
        // from the paper printed there.
        guard locatorPrinted, record.authors != nil, !PaperReferenceIdentity.years(in: entry).isEmpty else { return false }
        return true
    }

    /// The year agrees when the entry prints one within a year of the record's (an issue year
    /// against an online-first one) or prints none to compare. When the title is printed too,
    /// a gap of two years still agrees: a list sometimes prints the year a paper was accepted
    /// and the catalog the year it was issued. A record with no year never agrees.
    private static func yearAgrees(
        _ record: SlideCitationService.ResolvedPaper, entry: String, titlePrinted: Bool
    ) -> Bool {
        guard let recordYear = record.year.flatMap({ Int($0.trimmingCharacters(in: .whitespaces)) }) else { return false }
        let printed = PaperReferenceIdentity.years(in: entry)
        guard !printed.isEmpty else { return true }
        let slack = titlePrinted ? 2 : 1
        return printed.contains { abs($0 - recordYear) <= slack }
    }

    /// The title is printed in the entry. A title shorter than 16 letters counts only when the
    /// volume and first page also agree, and then only from 8 letters up.
    private static func titleIsPrinted(_ title: String, in entry: String, allowingShort: Bool) -> Bool {
        if SlideCitationService.referenceEntry(entry, printsTitle: title) { return true }
        guard allowingShort else { return false }
        return PDFReferenceEntries.entry(entry, printsTitle: title, minimumLetters: 8)
    }

    /// The first author's surname is printed somewhere in the entry. A record that names no
    /// authors is accepted only when the volume and first page agree: a proceedings volume
    /// with no authors is otherwise too easy to hang on a paper whose venue was read as the title.
    private static func firstAuthorPrinted(
        _ record: SlideCitationService.ResolvedPaper, entry: String, locatorPrinted: Bool
    ) -> Bool {
        guard let surname = SlideCitationService.firstAuthorSurname(record.authors) else {
            return locatorPrinted
        }
        let key = foldedLetters(surname)
        guard key.count >= 2 else { return false }
        return foldedLetters(entry).contains(key)
    }

    /// When a published record and a preprint both fit, the published one is the paper.
    private static func preferringPublished(
        _ records: [SlideCitationService.ResolvedPaper]
    ) -> [SlideCitationService.ResolvedPaper] {
        let published = records.filter { !isPreprint($0) }
        return published.isEmpty ? records : published
    }

    static func isPreprint(_ record: SlideCitationService.ResolvedPaper) -> Bool {
        let doi = record.doi.lowercased()
        if doi.hasPrefix("10.1101/") || doi.hasPrefix("10.21203/") { return true }
        let journal = (record.journal ?? "").lowercased()
        return journal.contains("biorxiv") || journal.contains("medrxiv") || journal.contains("arxiv")
    }

    /// Two eLife DOIs for one paper (the version of record and a later revision) are one paper.
    private static func paperKey(_ record: SlideCitationService.ResolvedPaper) -> String {
        if isELife(record) {
            let title = foldedLetters(record.title)
            let author = foldedLetters(SlideCitationService.firstAuthorSurname(record.authors) ?? "")
            if title.count >= 8 { return "elife:\(title):\(author)" }
        }
        return record.identityKey
    }

    private static func isELife(_ record: SlideCitationService.ResolvedPaper) -> Bool {
        record.doi.lowercased().hasPrefix("10.7554/elife.")
    }

    /// Exactly one paper among `records`, preferring the version that prints a volume and page.
    private static func uniquePaper(
        _ records: [SlideCitationService.ResolvedPaper]
    ) -> SlideCitationService.ResolvedPaper? {
        let grouped = Dictionary(grouping: records, by: paperKey)
        guard grouped.count == 1, let group = grouped.values.first else { return nil }
        return preferredVersion(group)
    }

    private static func preferredVersion(
        _ records: [SlideCitationService.ResolvedPaper]
    ) -> SlideCitationService.ResolvedPaper? {
        records.min { left, right in
            let leftPlaced = left.volume != nil && left.firstPage != nil
            let rightPlaced = right.volume != nil && right.firstPage != nil
            if leftPlaced != rightPlaced { return leftPlaced }
            if left.doi.count != right.doi.count { return left.doi.count < right.doi.count }
            return left.identityKey < right.identityKey
        }
    }

    private static func foldedLetters(_ value: String) -> String {
        String(value.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            .filter(\.isLetter))
    }

    /// Whether `token` stands in `text` as a whole token: "5" in "2018; 5: 333-45", not in "2015".
    private static func printsToken(_ token: String, in text: String) -> Bool {
        let escaped = NSRegularExpression.escapedPattern(for: token.lowercased())
        let pattern = "(?<![\\p{L}\\p{N}])\(escaped)(?![\\p{L}\\p{N}])"
        return text.lowercased().range(of: pattern, options: .regularExpression) != nil
    }
}

// MARK: - Citation markers

/// A citation by number, read into the entries it names. The author-year half is declared
/// beside the citation card's reader (`ReferenceCitation.swift`), which the iPhone compiles too.
extension PaperCitationMarker {

    /// The numbers a numbered marker names, in order, with ranges expanded: "5", "5–7" (5, 6, 7),
    /// "5,7", "[12]", "(3)", and the superscript digits a PDF carries ("⁵⁻⁷"). A range names every
    /// entry in it although the PDF links only the first of them. Empty for a marker with any
    /// letter in it, which is an author-year citation, and for a range that runs backwards or
    /// past 60 entries, which is a figure panel or a year span.
    static func numbers(in marker: String) -> [Int] {
        let folded = foldedDigits(marker)
        guard !folded.contains(where: \.isLetter) else { return [] }
        let tokens = folded
            .split(whereSeparator: { ",;\u{2009}\u{00A0} \t\n".contains($0) })
            .map { $0.trimmingCharacters(in: CharacterSet(charactersIn: "[]()")) }
            .filter { !$0.isEmpty }
        var numbers: [Int] = []
        for token in tokens {
            let parts = token.split(separator: "-", omittingEmptySubsequences: true).compactMap { Int($0) }
            let hasDash = token.contains("-")
            if hasDash {
                guard parts.count == 2, parts[0] <= parts[1], parts[1] - parts[0] <= 60 else { return [] }
                numbers += Array(parts[0]...parts[1])
            } else if let number = Int(token) {
                numbers.append(number)
            } else {
                return []
            }
        }
        return numbers
    }

    /// Superscript digits, the dash forms and the comma forms a PDF's text carries, as plain.
    private static func foldedDigits(_ marker: String) -> String {
        var folded = ""
        for scalar in marker.unicodeScalars {
            switch scalar.value {
            case 0x2070: folded += "0"
            case 0x00B9: folded += "1"
            case 0x00B2: folded += "2"
            case 0x00B3: folded += "3"
            case 0x2074...0x2079: folded += String(Int(scalar.value) - 0x2070)
            case 0x2080...0x2089: folded += String(Int(scalar.value) - 0x2080)
            case 0x207B, 0x2010, 0x2011, 0x2012, 0x2013, 0x2014, 0x2212: folded += "-"
            case 0x02D2, 0x201A, 0x060C: folded += ","
            default: folded.unicodeScalars.append(scalar)
            }
        }
        return folded
    }
}

extension PaperCitationMarker.AuthorYear {
    /// Whether the entry label ("Smith 2019", "Smith 2019a") is this citation's paper.
    func matches(label: String) -> Bool {
        guard let space = label.lastIndex(of: " ") else { return false }
        let labelSurname = String(label[..<space])
        let tail = String(label[label.index(after: space)...])
        let labelYear = String(tail.prefix(4))
        let labelSuffix = tail.count > 4 ? String(tail.dropFirst(4)) : nil
        guard labelYear == year, SlideCitationService.surnamesMatch(labelSurname, surname) else { return false }
        guard let suffix else { return true }
        return labelSuffix == suffix
    }
}

// MARK: - The citations a paper prints

/// Finds every citation a paper's text prints, in whatever style its journal sets them, and
/// names the entries of the stored reference list each one cites: "[26]", "(26)", a raised
/// "26" and "(Yang et al., 2021)". The reader lays a link over the ones the PDF does not link
/// itself, so in every paper a citation opens its reference (product owner, 2026-12-30: "those
/// things have to be clickable").
///
/// A link is only laid where the list has the entry. Brackets and names say what they are; a
/// number in parentheses may be an equation's and a raised one an exponent or an affiliation,
/// so those two count only in a paper that cites a good part of its list that way.
enum PrintedCitationReader {

    enum Style: String, Sendable, CaseIterable {
        case brackets, parentheses, superscript, authorYear
    }

    /// A citation in a page's text.
    struct Mark: Equatable, Sendable {
        let range: NSRange
        let ordinals: [Int]
        let style: Style
    }

    /// A citation where it stands on the page, one rectangle a line.
    struct Citation: Equatable, Sendable {
        let lines: [CGRect]
        let ordinals: [Int]
        let style: Style
        /// Whether the PDF has a link of its own there.
        let isLinkedByFile: Bool
    }

    struct Reading: Sendable {
        /// By page of the paper's file.
        var pages: [Int: [Citation]] = [:]
        /// Whether the file has any text to find a citation in.
        var hasText = false
        /// Links of the PDF's own that lead to a place in it: a publisher's PDF has one on
        /// each citation, and they open its entry with no help from the text.
        var fileLinkCount = 0

        var citations: [Citation] { pages.values.flatMap { $0 } }
        var citedOrdinals: Set<Int> { Set(citations.flatMap(\.ordinals)) }
    }

    /// Reads the whole paper. Slow (every page's text, and how it is set), so never on the main actor.
    ///
    /// How a page is set (`PDFPage.attributedString`) is asked for only in a paper that cites no
    /// other way: it takes nearly all of the time, and PDFKit never lets go of what it makes for
    /// it, some megabytes a paper (measured 2026-12-30; a check of 1,132 papers left 8 GB).
    /// `onlyUntilHalfIsCited` stops asking once the raised numbers reach half of the list, all
    /// that `problem(of:entryCount:)` wants to know.
    static func read(_ document: PDFDocument, references: [PaperReference], onlyUntilHalfIsCited: Bool = false) -> Reading {
        var reading = Reading()
        let list = ReferenceList(references)
        var marks: [Int: [Mark]] = [:]
        for pageIndex in 0..<document.pageCount {
            if Task.isCancelled { return Reading() }
            autoreleasepool {
                guard let page = document.page(at: pageIndex), let text = page.string, !text.isEmpty else { return }
                reading.hasText = true
                marks[pageIndex] = list.marks(in: text)
                reading.fileLinkCount += page.annotations.filter { annotation in
                    (annotation.type ?? "").lowercased().contains("link") && annotation.url == nil
                        && (annotation.destination != nil || annotation.action is PDFActionGoTo)
                }.count
            }
        }
        if list.isNumbered, !citesWithoutRaisedNumbers(marks.values.flatMap { $0 }, entryCount: references.count) {
            var found = RaisedNumbers()
            for pageIndex in marks.keys {
                if Task.isCancelled { return Reading() }
                autoreleasepool {
                    guard let text = document.page(at: pageIndex)?.string else { return }
                    found.glued[pageIndex] = gluedNumbers(in: text, isFirstPage: pageIndex == 0, list: list)
                }
            }
            found.glued = withoutNames(found.glued)
            // A check only asks whether half is cited: numbers glued to words that reach it answer.
            if !(onlyUntilHalfIsCited && reachesHalf(found.glued, entryCount: references.count)) {
                for pageIndex in marks.keys.sorted() {
                    if Task.isCancelled { return Reading() }
                    if onlyUntilHalfIsCited, reachesHalf(found.up, entryCount: references.count) { break }
                    autoreleasepool {
                        guard let page = document.page(at: pageIndex), let text = page.string else { return }
                        let set = raised(on: page, text: text, isFirstPage: pageIndex == 0, list: list)
                        found.up[pageIndex] = set.up
                        found.down[pageIndex] = set.down
                    }
                }
            }
            for (pageIndex, chosen) in found.citations(entryCount: references.count) {
                marks[pageIndex, default: []] += chosen.map(\.mark)
            }
        }
        let styles = stylesInUse(marks.values.flatMap { $0 }, entryCount: references.count)
        for (pageIndex, found) in marks {
            if Task.isCancelled { return Reading() }
            autoreleasepool {
                guard let page = document.page(at: pageIndex) else { return }
                let links = page.annotations.filter { ($0.type ?? "").lowercased().contains("link") }.map(\.bounds)
                let placed = found.filter { styles.contains($0.style) }.compactMap { mark -> Citation? in
                    guard let selection = page.selection(for: mark.range) else { return nil }
                    // A raised number is a small target: a little is added around it.
                    let margin: CGFloat = mark.style == .superscript ? -1.5 : 0
                    let lines = selection.selectionsByLine().map { $0.bounds(for: page) }
                        .filter { !$0.isNull && $0.width > 0 && $0.height > 0 }
                        .map { $0.insetBy(dx: margin, dy: margin) }
                    guard !lines.isEmpty else { return nil }
                    let linked = lines.contains { line in links.contains { $0.insetBy(dx: -1, dy: -1).intersects(line) } }
                    return Citation(lines: lines, ordinals: mark.ordinals, style: mark.style, isLinkedByFile: linked)
                }
                if !placed.isEmpty { reading.pages[pageIndex] = placed }
            }
        }
        return reading
    }

    /// Whether numbers in brackets or parentheses, or names and years, already reach half of the
    /// list, so that this is how the paper cites.
    static func citesWithoutRaisedNumbers(_ marks: [Mark], entryCount: Int) -> Bool {
        [Style.brackets, .parentheses, .authorYear].contains { style in
            let cited = Set(marks.lazy.filter { $0.style == style }.flatMap(\.ordinals)).count
            return cited >= 3 && cited * 2 >= entryCount
        }
    }

    /// How many entries a style has to name to be how a paper cites: three, and three in ten.
    static func leastCited(entryCount: Int) -> Int {
        max(3, Int((Double(entryCount) * 0.3).rounded(.up)))
    }

    /// The styles whose marks are citations in this paper. Parentheses and raised numbers have
    /// to name at least three entries and three in ten of the list, and more of it than the
    /// other numbered styles do.
    static func stylesInUse(_ marks: [Mark], entryCount: Int) -> Set<Style> {
        func coverage(_ style: Style) -> Int {
            Set(marks.lazy.filter { $0.style == style }.flatMap(\.ordinals)).count
        }
        let needed = leastCited(entryCount: entryCount)
        let brackets = coverage(.brackets), parentheses = coverage(.parentheses), raised = coverage(.superscript)
        var styles: Set<Style> = [.brackets, .authorYear]
        if raised >= needed, raised > brackets, raised >= parentheses { styles.insert(.superscript) }
        if parentheses >= needed, parentheses > brackets, parentheses > raised { styles.insert(.parentheses) }
        return styles
    }

    /// Why a paper's citations open nothing, or too little.
    enum Problem: String, Sendable {
        case noPDF = "no_pdf"
        case noText = "no_text"
        case noReferenceList = "no_reference_list"
        case fewCitationsOpen = "few_citations_open"
        /// The paper took longer to read than one call may; says nothing about its citations.
        case notChecked = "not_checked"
    }

    /// `reading` nil when the paper has no file here. A paper cites every entry of its list, so
    /// citations that reach less than half of it say that one of the two was read wrongly.
    static func problem(of reading: Reading?, entryCount: Int) -> Problem? {
        guard let reading else { return .noPDF }
        guard reading.hasText else { return .noText }
        guard entryCount > 0 else { return .noReferenceList }
        // The PDF's own links count too: one for every entry or more is a publisher's set.
        return reading.citedOrdinals.count * 2 < entryCount && reading.fileLinkCount < entryCount ? .fewCitationsOpen : nil
    }

    // MARK: Raised numbers

    private static let raisedPattern = try! NSRegularExpression(
        pattern: #"(?<=[\p{L}.,;:)\]”"’'%?!])[ \x{00A0}\x{2009}\x{200A}\x{202F}]?(\d{1,3}(?:\s?[,\-\x{2010}-\x{2014}\x{2212}]\s?\d{1,3})*)(?![\d+\p{L}])"#
    )

    /// Where PDFKit's text keeps how far a character stands above its line. The place of a
    /// selection cannot say it: a raised number's box is as high as the line's.
    private static let baselineOffset = NSAttributedString.Key("CTBaselineOffset")

    /// A number that may be a raised citation, and the word it stands after.
    struct RaisedNumber: Equatable {
        let mark: Mark
        let word: String
    }

    /// A paper's numbers that may be raised citations, by page and by what says so.
    struct RaisedNumbers {
        /// Set smaller and above the line.
        var up: [Int: [RaisedNumber]] = [:]
        /// Set smaller and, by PDFKit's word, below the line. In some papers it says that of the
        /// raised numbers (measured 2026-12-30), as it does of the 2 in "O2".
        var down: [Int: [RaisedNumber]] = [:]
        /// Set like the text and with no space after a word ("loss4"): some papers' text keeps
        /// nothing else of a raised number (measured 2026-12-30).
        var glued: [Int: [RaisedNumber]] = [:]

        /// The surest kind that names enough of the list to be how the paper cites. The glued
        /// ones are a guess from the text alone, so they have to reach half of it.
        func citations(entryCount: Int) -> [Int: [RaisedNumber]] {
            let needed = PrintedCitationReader.leastCited(entryCount: entryCount)
            if PrintedCitationReader.citedCount(up) >= needed { return up }
            if PrintedCitationReader.citedCount(down) >= needed { return down }
            return PrintedCitationReader.reachesHalf(glued, entryCount: entryCount) ? glued : up
        }
    }

    private static func citedCount(_ numbers: [Int: [RaisedNumber]]) -> Int {
        Set(numbers.values.flatMap { $0 }.flatMap(\.mark.ordinals)).count
    }

    static func reachesHalf(_ numbers: [Int: [RaisedNumber]], entryCount: Int) -> Bool {
        citedCount(numbers) >= max(3, (entryCount + 1) / 2)
    }

    /// The numbers with no space after an ordinary word ("mice15", "loss4,7"), or after the
    /// punctuation that closes one ("in mice.15"). A word with a capital or a digit is a name
    /// ("SOD1", "CB6F1").
    static func gluedNumbers(in text: String, isFirstPage: Bool, list: ReferenceList) -> [RaisedNumber] {
        guard list.isNumbered else { return [] }
        let ns = text as NSString
        return raisedCandidates(in: text, isFirstPage: isFirstPage).compactMap { range in
            let start = max(0, range.location - 40)
            let lead = ns.substring(with: NSRange(location: start, length: range.location - start))
            guard let found = lead.range(
                of: #"(?<![\p{L}\d])(?:\p{Ll}{3,}|\p{Ll}{4,}[.,;:)”"’'])$"#, options: .regularExpression
            ) else { return nil }
            let word = lead[found].filter(\.isLetter)
            guard !["fig", "figs", "ref", "refs", "eqs", "vol", "vols", "table", "tables", "pages"].contains(word),
                  let ordinals = list.ordinals(named: ns.substring(with: range)) else { return nil }
            return RaisedNumber(mark: Mark(range: range, ordinals: ordinals, style: .superscript), word: word)
        }
    }

    /// Less the words that stand before one and the same number twice or more, and before no
    /// other: a name in small letters ("unc13", "daf16"), not a citation.
    static func withoutNames(_ numbers: [Int: [RaisedNumber]]) -> [Int: [RaisedNumber]] {
        let byWord = Dictionary(grouping: numbers.values.flatMap { $0 }, by: \.word)
        let names = Set(byWord.filter { _, found in
            found.count >= 2 && Set(found.map(\.mark.ordinals)).count == 1
        }.keys)
        return numbers.mapValues { $0.filter { !names.contains($0.word) } }
    }

    /// The raised numbers on a page that name entries. The text only says where a number
    /// stands; that it is raised is read from how it is set beside the character before it.
    private static func raised(
        on page: PDFPage, text: String, isFirstPage: Bool, list: ReferenceList
    ) -> (up: [RaisedNumber], down: [RaisedNumber]) {
        guard list.isNumbered else { return ([], []) }
        let ns = text as NSString
        let named = raisedCandidates(in: text, isFirstPage: isFirstPage).compactMap { range in
            list.ordinals(named: ns.substring(with: range)).map { (range: range, ordinals: $0) }
        }
        guard !named.isEmpty, let set = page.attributedString, set.length == ns.length else { return ([], []) }
        func setting(_ index: Int) -> (size: CGFloat, offset: CGFloat)? {
            let attributes = set.attributes(at: index, effectiveRange: nil)
            guard let font = attributes[.font] as? NSFont else { return nil }
            let offset = (attributes[baselineOffset] ?? attributes[.baselineOffset]) as? NSNumber
            return (font.pointSize, CGFloat(offset?.doubleValue ?? 0))
        }
        var up: [RaisedNumber] = [], down: [RaisedNumber] = []
        for (range, ordinals) in named {
            var before = range.location - 1
            while before >= 0, let scalar = Unicode.Scalar(ns.character(at: before)), CharacterSet.whitespaces.contains(scalar) { before -= 1 }
            guard before >= 0, let own = setting(range.location), let word = setting(before) else { continue }
            let number = RaisedNumber(mark: Mark(range: range, ordinals: ordinals, style: .superscript), word: "")
            if isRaised(size: own.size, offset: own.offset, besideSize: word.size, offset: word.offset) {
                up.append(number)
            } else if isRaised(size: own.size, offset: -own.offset, besideSize: word.size, offset: -word.offset),
                      Unicode.Scalar(ns.character(at: before)).map({ !CharacterSet.uppercaseLetters.contains($0) }) ?? false {
                // After a capital it is a formula's ("CO2", "pCO2").
                down.append(number)
            }
        }
        return (up, down)
    }

    /// Smaller than the text and well above its line. Measured in a Nature Communications
    /// paper: six tenths of the text's size, four tenths of it up; plain text strays by less
    /// than a thousandth.
    static func isRaised(size: CGFloat, offset: CGFloat, besideSize: CGFloat, offset besideOffset: CGFloat) -> Bool {
        size > 0 && size < besideSize * 0.9 && offset - besideOffset > besideSize * 0.12
    }

    /// The numbers in a page's text that could be raised citations: straight after a word or its
    /// punctuation, and neither a unit's or a symbol's exponent ("cm2", "R2") nor, on the first
    /// page, an author's affiliation ("Zara Holt1,2, Ann Lee3").
    static func raisedCandidates(in text: String, isFirstPage: Bool) -> [NSRange] {
        let ns = text as NSString
        return raisedPattern.matches(in: text, range: NSRange(location: 0, length: ns.length)).compactMap { match in
            let range = match.range(at: 1)
            let start = max(0, range.location - 40)
            let lead = ns.substring(with: NSRange(location: start, length: range.location - start))
            let word = lead.trimmingCharacters(in: .whitespaces)
                .components(separatedBy: CharacterSet.letters.inverted).last ?? ""
            let endsOnWord = lead.trimmingCharacters(in: .whitespaces).last?.isLetter == true
            if endsOnWord, word.count <= 2 || ["log", "min"].contains(word.lowercased()) { return nil }
            if isFirstPage, word.first?.isUppercase == true {
                let rest = ns.substring(with: NSRange(location: NSMaxRange(range), length: min(12, ns.length - NSMaxRange(range))))
                if rest.range(of: #"^\s*(?:$|[,*†‡§¶&;✉]|and\s+\p{Lu}|\p{Lu})"#, options: .regularExpression) != nil { return nil }
            }
            return range
        }
    }

    // MARK: The list

    /// A stored reference list, ready to be asked what a mark names.
    struct ReferenceList {
        /// Whether a number names an entry by its place (`listsInCitationOrder`).
        let isNumbered: Bool
        private let known: Set<Int>
        private let byYear: [String: [PaperReference]]

        init(_ references: [PaperReference]) {
            isNumbered = PrintedCitationReader.listsInCitationOrder(references)
            known = Set(references.map(\.ordinal))
            var byYear: [String: [PaperReference]] = [:]
            var links: Set<String> = []
            for var reference in references {
                // A list printed with numbers in a paper that cites by name and year ("Holt et
                // al. 2017" names entry 12): the entry's own author and year say what it is called.
                if reference.label == String(reference.ordinal) {
                    guard let named = PaperReferenceParser.authorYearLabel(of: reference.text)
                        ?? Self.catalogLabel(of: reference) else { continue }
                    // A deposited list can hold a paper twice: its first entry answers.
                    if let url = reference.url, !links.insert(url).inserted { continue }
                    reference.label = named
                }
                guard let space = reference.label.lastIndex(of: " ") else { continue }
                let year = String(reference.label[reference.label.index(after: space)...].prefix(4))
                byYear[year, default: []].append(reference)
            }
            self.byYear = byYear
        }

        /// The first author and year a catalog gave an entry that prints neither: a publisher may
        /// deposit no more of it than its DOI.
        private static func catalogLabel(of reference: PaperReference) -> String? {
            guard let first = reference.authors?.split(separator: ";").first,
                  let surname = first.split(whereSeparator: \.isWhitespace).last,
                  let year = reference.year, year.range(of: #"^(?:1[5-9]|20)\d{2}$"#, options: .regularExpression) != nil
            else { return nil }
            return "\(surname) \(year)"
        }

        /// The entries a run of numbers names; nil unless the list has every one.
        func ordinals(named text: String) -> [Int]? {
            guard let numbers = ReferenceCitation.numbers(in: text), !numbers.isEmpty,
                  numbers.allSatisfy(known.contains) else { return nil }
            return numbers
        }

        /// The citations a page's words alone show: by bracket, parenthesis, or name and year.
        func marks(in pageText: String) -> [Mark] {
            // A PDF made by Google Docs has marks for the writing direction around every word
            // ("Holt\u{202C}\u{202D}et"). A space in place of each keeps every range where it is.
            let text = pageText.replacingOccurrences(
                of: #"[\x{200E}\x{200F}\x{202A}-\x{202E}\x{2066}-\x{2069}]"#, with: " ", options: .regularExpression
            )
            var marks: [Mark] = []
            if isNumbered {
                for (style, found) in [(Style.brackets, ReferenceCitation.printed(in: text)),
                                       (.parentheses, ReferenceCitation.printedInParentheses(in: text))] {
                    marks += found.filter { $0.numbers.allSatisfy(known.contains) }
                        .map { Mark(range: $0.range, ordinals: $0.numbers, style: style) }
                }
            }
            if !byYear.isEmpty { marks += authorYearMarks(in: text) }
            return marks
        }

        private func authorYearMarks(in text: String) -> [Mark] {
            let ns = text as NSString
            return PrintedCitationReader.authorYearPattern
                .matches(in: text, range: NSRange(location: 0, length: ns.length))
                .compactMap { match in
                    let names = ns.substring(with: match.range(at: 1))
                    let years = ns.substring(with: match.range(at: 2))
                    let ordinals = entries(by: names, in: years)
                    return ordinals.isEmpty ? nil : Mark(range: match.range, ordinals: ordinals, style: .authorYear)
                }
        }

        private func entries(by printedNames: String, in printedYears: String) -> [Int] {
            let names = PrintedCitationReader.surnames(in: printedNames)
            guard !names.isEmpty else { return [] }
            var found: [Int] = []
            for (year, suffix) in PrintedCitationReader.years(in: printedYears) {
                let sameYear = byYear[year] ?? []
                // The first name is the first author; in a row of names, one before it may be
                // the sentence's own word ("In Mice, Holt and Lee (2004)").
                for (position, name) in names.enumerated() {
                    let citation = PaperCitationMarker.AuthorYear(surname: name, year: year, suffix: suffix)
                    var candidates = sameYear.filter { citation.matches(label: $0.label) }
                    if candidates.isEmpty {
                        candidates = sameYear.filter { PDFReferenceEntries.authorYearCitation(citation, names: $0.label) }
                    }
                    // "2018a" of a list that prints the paper as "2018".
                    if candidates.isEmpty, suffix != nil {
                        let plain = PaperCitationMarker.AuthorYear(surname: name, year: year, suffix: nil)
                        let unlettered = sameYear.filter { $0.label.last?.isNumber == true && plain.matches(label: $0.label) }
                        if unlettered.count == 1 { candidates = unlettered }
                    }
                    let others = names.dropFirst(position + 1)
                    let withOthers = candidates.filter { candidate in
                        let head = PrintedCitationReader.letters(String(candidate.text.prefix(300)) + " " + (candidate.authors ?? ""))
                        // A particle may be printed apart from its name ("Moal M, Le").
                        return others.allSatisfy { other in
                            head.contains(PrintedCitationReader.letters(other.components(separatedBy: .whitespacesAndNewlines).last ?? other))
                        }
                    }
                    // "Holt and Lee, 2004" is not "Holt, Park, 2004", unless the entry stops at "et al.".
                    candidates = withOthers.isEmpty && position == 0
                        ? candidates.filter { $0.text.contains("et al") } : withOthers
                    // The same surname whole before one that only ends alike.
                    let exact = candidates.filter {
                        PrintedCitationReader.letters(String($0.label.dropLast($0.label.last?.isLetter == true ? 6 : 5)))
                            == PrintedCitationReader.letters(name)
                    }
                    if !exact.isEmpty { candidates = exact }
                    guard !candidates.isEmpty else { continue }
                    for candidate in candidates where !found.contains(candidate.ordinal) { found.append(candidate.ordinal) }
                    break
                }
            }
            return found
        }
    }

    /// Whether "[26]" is the list's 26th entry. A numbered list is; so is one stored in print
    /// order that prints no numbers, its entries labelled by author and year (MDPI, EMBO
    /// Reports), when that order is not the alphabet's: an author-year paper's list is
    /// alphabetical, and a bracket in its text names no entry by place.
    static func listsInCitationOrder(_ references: [PaperReference]) -> Bool {
        guard !references.isEmpty else { return false }
        if references.allSatisfy({ $0.label == String($0.ordinal) }) { return true }
        guard references.count >= 5 else { return false }
        let labels = references.map { $0.label.lowercased() }
        let inOrder = zip(labels, labels.dropFirst()).filter { $0 <= $1 }.count
        return Double(inOrder) < Double(labels.count - 1) * 0.8
    }

    // MARK: Names and years

    /// Group 1 the names, group 2 the years: "Yang et al., 2021", "Holt and Lee (2003)",
    /// "Holt, Lee, & Park 2004", "Kiecolt-⏎Glaser et al., 1984, 1995", "Picard et al., 2018a, b".
    /// Any of it may run over a line's end.
    private static let authorYearPattern: NSRegularExpression = {
        let name = #"(?:(?:[Vv]an|[Vv]on|[Dd]e|[Dd]er|[Dd]en|[Dd]i|[Dd]a|[Dd]el|[Ll]a|[Ll]e|[Ee]l|[Aa]l|[Tt]en|[Tt]er|[Dd]os|[Dd]u)\s+)*\p{Lu}[\p{L}'\x{2019}\x{2010}\x{2011}\-]+(?:(?<=[\-\x{2010}\x{2011}\x{00AD}])\s*\n\s*\p{L}[\p{L}'\x{2019}\x{2010}\x{2011}\-]+)?"#
        let year = #"(?:1[5-9]|20)\d{2}(?:[a-z](?:\s*,\s*[a-z](?![\p{L}\d]))*)?(?![\p{L}\d])"#
        return try! NSRegularExpression(pattern:
            "(?<![\\p{L}\\-])(\(name)(?:(?:\\s*,\\s*\(name)){0,5}\\s*,?\\s*(?:and|&)\\s+\(name))?(?:\\s*,?\\s*et\\s*al(?![\\p{L}])\\.?)?)"
            + "\\s*,?\\s*[(\\[]?\\s*(\(year)(?:\\s*(?:,|&|and)\\s*\(year))*)"
        )
    }()

    /// The surnames of a citation's names, a line's hyphen closed up and a possessive dropped.
    static func surnames(in names: String) -> [String] {
        names
            .replacingOccurrences(of: #"(?<=\p{L})([\-\x{2010}\x{2011}])\s*\n\s*(?=\p{Lu})"#, with: "$1", options: .regularExpression)
            .replacingOccurrences(of: #"(?<=\p{L})[\-\x{2010}\x{2011}\x{00AD}]\s*\n\s*(?=\p{Ll})"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"\s*,?\s*et\s*al\.?\s*$"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"\s+(?:and|&)\s+|\s*&\s*"#, with: ",", options: .regularExpression)
            .split(separator: ",")
            .map {
                $0.trimmingCharacters(in: .whitespacesAndNewlines)
                    .replacingOccurrences(of: #"['\x{2019}]s$"#, with: "", options: .regularExpression)
            }
            .filter { !$0.isEmpty }
    }

    /// "2018a, b" as 2018a and 2018b; "1984, 1995" as both.
    static func years(in text: String) -> [(year: String, suffix: String?)] {
        var found: [(year: String, suffix: String?)] = []
        for token in text.components(separatedBy: CharacterSet.alphanumerics.inverted) where !token.isEmpty && token != "and" {
            if token.count >= 4 {
                found.append((String(token.prefix(4)), token.count > 4 ? String(token.dropFirst(4)) : nil))
            } else if let last = found.last {
                found.append((last.year, token))
            }
        }
        return found
    }

    static func letters(_ value: String) -> String {
        value.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).filter(\.isLetter)
    }
}
