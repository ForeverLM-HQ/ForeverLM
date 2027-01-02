import AppKit
import CoreGraphics
import CoreText
import Foundation
import PDFKit
import Testing
@testable import ForeverLM

@Suite("Reference citation numbers")
struct ReferenceCitationTests {
    @Test("A range names every number in it, whatever dash the typesetter used")
    func rangeNamesEveryNumber() {
        #expect(ReferenceCitation.numbers(in: "5–7") == [5, 6, 7])
        #expect(ReferenceCitation.numbers(in: "5-7") == [5, 6, 7])
        #expect(ReferenceCitation.numbers(in: "5—7") == [5, 6, 7])
        #expect(ReferenceCitation.numbers(in: "5\u{2212}7") == [5, 6, 7])
        #expect(ReferenceCitation.numbers(in: "5\u{2009}–\u{2009}7") == [5, 6, 7])
        #expect(ReferenceCitation.numbers(in: "1–25")?.count == 25)
    }

    @Test("A list names each number, and a mixed one both its numbers and its ranges, in order")
    func listsAndMixed() {
        #expect(ReferenceCitation.numbers(in: "11,12") == [11, 12])
        #expect(ReferenceCitation.numbers(in: "11, 12") == [11, 12])
        #expect(ReferenceCitation.numbers(in: "1,3–5") == [1, 3, 4, 5])
        #expect(ReferenceCitation.numbers(in: "1–3,5,7–8") == [1, 2, 3, 5, 7, 8])
        #expect(ReferenceCitation.numbers(in: "12") == [12])
        // Each number once, in the order it was named.
        #expect(ReferenceCitation.numbers(in: "3,3,2–4") == [3, 2, 4])
    }

    @Test("Text that is not a citation by number names nothing")
    func notACitation() {
        #expect(ReferenceCitation.numbers(in: "") == nil)
        #expect(ReferenceCitation.numbers(in: "Smith 2019") == nil)
        #expect(ReferenceCitation.numbers(in: "2019") == nil)
        #expect(ReferenceCitation.numbers(in: "7–5") == nil)
        #expect(ReferenceCitation.numbers(in: "5,") == nil)
        #expect(ReferenceCitation.numbers(in: "5-7-9") == nil)
        #expect(ReferenceCitation.numbers(in: "0") == nil)
        #expect(ReferenceCitation.numbers(in: "1–1500") == nil)
    }

    @Test("A range too wide to be read as every number names its two ends")
    func hugeRange() {
        #expect(ReferenceCitation.numbers(in: "1–300") == [1, 300])
    }
}

@Suite("Citations of a range or a list")
struct RangeCitationEntriesTests {
    enum LinkStyle { case endpoints, wholeRange, firstOnly }

    @Test("5–7 with an endpoint linked each shows entries 5, 6 and 7, whichever endpoint is pointed at")
    func endpointsLinked() async throws {
        for key in ["first", "last"] {
            let paper = try Self.paper(citation: "5–7", style: .endpoints)
            let entries = PDFReferenceEntries(.bytes(paper.data))
            let cited = await entries.entries(for: .init(pageIndex: 0, bounds: try #require(paper.links[key])))
            #expect(cited.map(\.number) == [5, 6, 7])
            #expect(cited.map { $0.text.prefix(3) } == ["5. ", "6. ", "7. "])
        }
    }

    @Test("5–7 linked as one link, or by its first number only, shows every entry too")
    func wholeRangeAndFirstOnly() async throws {
        for (style, key) in [(LinkStyle.wholeRange, "whole"), (.firstOnly, "first")] {
            let paper = try Self.paper(citation: "5–7", style: style)
            let entries = PDFReferenceEntries(.bytes(paper.data))
            let cited = await entries.entries(for: .init(pageIndex: 0, bounds: try #require(paper.links[key])))
            #expect(cited.map(\.number) == [5, 6, 7])
        }
    }

    @Test("A hyphen range, and a citation set in the body's size between brackets, read the same")
    func hyphenAndBrackets() async throws {
        let hyphen = try Self.paper(citation: "5-7", style: .endpoints)
        let hyphenCited = await PDFReferenceEntries(.bytes(hyphen.data))
            .entries(for: .init(pageIndex: 0, bounds: try #require(hyphen.links["first"])))
        #expect(hyphenCited.map(\.number) == [5, 6, 7])
        let bracket = try Self.paper(citation: "5, 6", style: .endpoints, bracketed: true)
        let bracketCited = await PDFReferenceEntries(.bytes(bracket.data))
            .entries(for: .init(pageIndex: 0, bounds: try #require(bracket.links["last"])))
        #expect(bracketCited.map(\.number) == [5, 6])
    }

    @Test("A mixed list names its ranges' middles and skips what it does not name")
    func mixedList() async throws {
        let paper = try Self.paper(citation: "1,3–5", style: .firstOnly)
        let cited = await PDFReferenceEntries(.bytes(paper.data))
            .entries(for: .init(pageIndex: 0, bounds: try #require(paper.links["first"])))
        #expect(cited.map(\.number) == [1, 3, 4, 5])
    }

    @Test("Each entry stops where the next begins, and none runs on into the entry after the range")
    func entriesStopAtTheirNumbers() async throws {
        let paper = try Self.paper(citation: "5–7", style: .endpoints)
        let cited = await PDFReferenceEntries(.bytes(paper.data))
            .entries(for: .init(pageIndex: 0, bounds: try #require(paper.links["first"])))
        let five = try #require(cited.first)
        #expect(five.text.hasSuffix("Science 286, 774-779."))
        #expect(!five.text.contains("6."))
        let seven = try #require(cited.last)
        #expect(seven.text.hasSuffix("Cell 9, 99-100."))
        #expect(!seven.text.contains("White"))
    }

    @Test("A list that goes on past the foot of a page is still read in order")
    func listBreaksAcrossPages() async throws {
        let paper = try Self.paper(citation: "5–7", style: .endpoints, breakAfterSix: true)
        let cited = await PDFReferenceEntries(.bytes(paper.data))
            .entries(for: .init(pageIndex: 0, bounds: try #require(paper.links["first"])))
        #expect(cited.map(\.number) == [5, 6, 7])
        #expect(cited.last?.pieces.first?.pageIndex == 2)
    }

    @Test("Each number of a list linked on its own shows the entry its own link lands on")
    func eachNumberItsOwnLanding() async throws {
        // "6,7" with each number linked: the 7's link is entry 7's, though
        // the run it sits in begins with 6. The entries print no numbers, so
        // only the links can tell them apart.
        let paper = try Self.paper(citation: "6,7", style: .endpoints, numbered: false)
        for key in ["first", "last"] {
            let cited = await PDFReferenceEntries(.bytes(paper.data))
                .entries(for: .init(pageIndex: 0, bounds: try #require(paper.links[key])))
            #expect(cited.map(\.number) == [6, 7])
            #expect(cited.first?.text.hasPrefix("Hart-Wells") == true)
            #expect(cited.last?.text.hasPrefix("Kim, S.") == true)
        }
    }

    @Test("A range's unlinked middle lands where the paper cites it alone, though no entry prints a number")
    func middleBorrowedFromItsOwnCitation() async throws {
        // "5–7" links 5 and 7 only, and nothing in the list says which entry
        // is 6; the paper's own "6", cited alone further on, lands on it.
        let paper = try Self.paper(citation: "5–7", style: .endpoints, numbered: false, alsoCited: [6])
        let cited = await PDFReferenceEntries(.bytes(paper.data))
            .entries(for: .init(pageIndex: 0, bounds: try #require(paper.links["first"])))
        #expect(cited.map(\.number) == [5, 6, 7])
        #expect(cited.dropFirst().first?.text.hasPrefix("Hart-Wells") == true)
    }

    @Test("A link that covers its number's comma still lands on its own number")
    func linkOverItsComma() async throws {
        // MDPI's links over "[30,152]" take its comma.
        let paper = try Self.paper(citation: "6,7", style: .endpoints, numbered: false, linksTakeSeparator: true)
        let cited = await PDFReferenceEntries(.bytes(paper.data))
            .entries(for: .init(pageIndex: 0, bounds: try #require(paper.links["last"])))
        #expect(cited.map(\.number) == [6, 7])
        #expect(cited.last?.text.hasPrefix("Kim, S.") == true)
    }

    @Test("A bracketed list's unlinked middle is found by its bracketed number")
    func bracketedListMiddle() async throws {
        let paper = try Self.paper(citation: "5–7", style: .endpoints, bracketedEntries: true)
        let cited = await PDFReferenceEntries(.bytes(paper.data))
            .entries(for: .init(pageIndex: 0, bounds: try #require(paper.links["first"])))
        #expect(cited.map(\.number) == [5, 6, 7])
        #expect(cited.dropFirst().first?.text.hasPrefix("[6] Hart-Wells") == true)
    }

    @Test("A link that lands one entry off shows the entry that prints its number")
    func landingOneOff() async throws {
        // BMC's link for "9" lands on entry 10; the list says which is 9.
        let paper = try Self.paper(citation: "5", style: .firstOnly, landsOneEntryLate: true)
        let cited = await PDFReferenceEntries(.bytes(paper.data))
            .entries(for: .init(pageIndex: 0, bounds: try #require(paper.links["first"])))
        #expect(cited.map { $0.text.prefix(12) } == ["5. Michikawa"])
    }

    @Test("A single number is the one entry its link lands on, with no number of its own")
    func singleNumber() async throws {
        let paper = try Self.paper(citation: "5", style: .firstOnly)
        let cited = await PDFReferenceEntries(.bytes(paper.data))
            .entries(for: .init(pageIndex: 0, bounds: try #require(paper.links["first"])))
        #expect(cited.count == 1)
        #expect(cited.first?.number == nil)
        #expect(cited.first?.text.hasPrefix("5. Michikawa") == true)
    }

    @Test("A list's or a range's card belongs to the whole citation, what stands between its numbers included")
    func wholeCitationHoldsTheGap() async throws {
        for citation in ["5,6", "5–7"] {
            let paper = try Self.paper(citation: citation, style: .endpoints)
            let first = try #require(paper.links["first"]), last = try #require(paper.links["last"])
            let between = CGPoint(x: (first.maxX + last.minX) / 2, y: first.midY)
            let entries = PDFReferenceEntries(.bytes(paper.data))
            for link in [first, last] {
                let whole = try #require(await entries.citationBounds(for: .init(pageIndex: 0, bounds: link)))
                for point in [between, CGPoint(x: first.midX, y: first.midY), CGPoint(x: last.midX, y: last.midY)] {
                    #expect(ReaderPDFReferencePreview.citation([whole], holds: point))
                }
                #expect(!ReaderPDFReferencePreview.citation([whole], holds: CGPoint(x: last.maxX + 20, y: last.midY)))
            }
        }
        let alone = try Self.paper(citation: "5", style: .firstOnly)
        let bounds = await PDFReferenceEntries(.bytes(alone.data))
            .citationBounds(for: .init(pageIndex: 0, bounds: try #require(alone.links["first"])))
        #expect(bounds == nil)
    }

    @Test("An entry carries the page characters its text is read from")
    func entryCarriesItsCharacters() async throws {
        let paper = try Self.paper(citation: "5", style: .firstOnly)
        let document = try #require(PDFDocument(data: paper.data))
        let cited = await PDFReferenceEntries(.bytes(paper.data))
            .entries(for: .init(pageIndex: 0, bounds: try #require(paper.links["first"])))
        let entry = try #require(cited.first)
        let words = entry.pieces.map { piece -> String in
            let text = (document.page(at: piece.pageIndex)?.string ?? "") as NSString
            return text.substring(with: piece.range)
        }.joined(separator: " ")
        #expect(words.contains("Mazzucchelli"))
        #expect(words.contains("774-779"))
    }

    // MARK: Fixture

    struct Paper {
        let data: Data
        let links: [String: CGRect]
    }

    /// Page 0: a sentence with a superscript citation (or a bracketed one set
    /// in the body's size) linked as `style` says. Then the reference list,
    /// entries 1 to 9 with hanging indents, of which only the numbers the
    /// links land on have a destination. Unless `numbered`, the entries print
    /// no numbers; with `bracketedEntries` they print "[5]". `alsoCited` adds
    /// a citation of each number alone, linked, on a line of its own, and
    /// `linksTakeSeparator` stretches each endpoint's link over the comma or
    /// dash between them. With `landsOneEntryLate`, each link lands on the
    /// entry after its own.
    static func paper(
        citation: String,
        style: LinkStyle,
        bracketed: Bool = false,
        breakAfterSix: Bool = false,
        numbered: Bool = true,
        bracketedEntries: Bool = false,
        alsoCited: [Int] = [],
        linksTakeSeparator: Bool = false,
        landsOneEntryLate: Bool = false
    ) throws -> Paper {
        let data = NSMutableData()
        let consumer = try #require(CGDataConsumer(data: data as CFMutableData))
        var mediaBox = CGRect(x: 0, y: 0, width: 612, height: 792)
        let context = try #require(CGContext(consumer: consumer, mediaBox: &mediaBox, nil))
        let body = CTFontCreateWithName("Helvetica" as CFString, 10, nil)
        let small = CTFontCreateWithName("Helvetica" as CFString, bracketed ? 10 : 6.5, nil)
        func width(_ text: String, _ font: CTFont) -> CGFloat {
            let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [.font: font]))
            return CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))
        }
        func draw(_ text: String, _ font: CTFont, x: CGFloat, baseline: CGFloat) {
            context.textPosition = CGPoint(x: x, y: baseline)
            CTLineDraw(CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [.font: font])), context)
        }
        let cited = try #require(ReferenceCitation.numbers(in: citation))
        var links: [String: CGRect] = [:]
        context.beginPDFPage(nil)
        let lead = "Proteins are imported into the organelle"
        draw(lead, body, x: 72, baseline: 700)
        var x = 72 + width(lead, body)
        if bracketed {
            draw(" [", body, x: x, baseline: 700)
            x += width(" [", body)
        }
        // One character at a time, so each part's rectangle is known.
        var spans: [(text: String, rect: CGRect)] = []
        for character in citation {
            let text = String(character)
            let advance = width(text, small)
            let baseline: CGFloat = bracketed ? 700 : 705
            draw(text, small, x: x, baseline: baseline)
            spans.append((text, CGRect(x: x, y: baseline - 1, width: advance, height: 7)))
            x += advance
        }
        if bracketed {
            draw("]", body, x: x, baseline: 700)
            x += width("]", body)
        }
        draw(" and then it folds.", body, x: x + 1, baseline: 700)
        func isDigit(_ index: Int) -> Bool { spans[index].text.first?.isNumber == true }
        func rect(_ from: Int, _ to: Int) -> CGRect { spans[from...to].map(\.rect).reduce(CGRect.null) { $0.union($1) } }
        var firstEnd = 0
        while firstEnd + 1 < spans.count, isDigit(firstEnd + 1) { firstEnd += 1 }
        let firstLinkEnd = linksTakeSeparator ? min(firstEnd + 1, spans.count - 1) : firstEnd
        var lastStart = spans.count - 1
        while lastStart > 0, isDigit(lastStart - 1) { lastStart -= 1 }
        let lastLinkStart = linksTakeSeparator ? max(lastStart - 1, 0) : lastStart
        switch style {
        case .endpoints:
            links["first"] = rect(0, firstLinkEnd)
            links["last"] = rect(lastLinkStart, spans.count - 1)
            context.setDestination("bib\(cited.first!)" as CFString, for: links["first"]!)
            context.setDestination("bib\(cited.last!)" as CFString, for: links["last"]!)
        case .wholeRange:
            links["whole"] = rect(0, spans.count - 1)
            context.setDestination("bib\(cited.first!)" as CFString, for: links["whole"]!)
        case .firstOnly:
            links["first"] = rect(0, firstEnd)
            context.setDestination("bib\(cited.first!)" as CFString, for: links["first"]!)
        }
        var alsoBaseline: CGFloat = 660
        for number in alsoCited {
            let lead = "As shown before"
            draw(lead, body, x: 72, baseline: alsoBaseline)
            let x = 72 + width(lead, body)
            draw("\(number)", small, x: x, baseline: alsoBaseline + 5)
            let rect = CGRect(x: x, y: alsoBaseline + 4, width: width("\(number)", small), height: 7)
            context.setDestination("bib\(number)" as CFString, for: rect)
            draw(" in a second experiment.", body, x: x + width("\(number)", small) + 1, baseline: alsoBaseline)
            alsoBaseline -= 24
        }
        context.endPDFPage()

        context.beginPDFPage(nil)
        let landed = (style == .endpoints ? [cited.first!, cited.last!] : [cited.first!]) + alsoCited
        let references: [(number: Int, lines: [String])] = [
            (1, ["Smith, A. and Lee, B. (2020). Segmenting the shapes of", "mitochondrial networks. Nat. Methods 17, 101-109."]),
            (2, ["Jones, C. (2021). Live imaging of organelle dynamics.", "Cell 7, 1-9."]),
            (3, ["Brown, D. (2019). An entry that nobody cites.", "Science 1, 2-3."]),
            (4, ["Green, E. (2018). Import of precursor proteins into", "mitochondria. J. Biol. Chem. 4, 5-6."]),
            (5, ["Michikawa, Y., Mazzucchelli, F. (1999). Aging-dependent large", "accumulation of point mutations. Science 286, 774-779."]),
            (6, ["Hart-Wells, A. (2002). A middle entry that is not linked.", "Nature 3, 30-31."]),
            (7, ["Kim, S. and Park, J. (2005). The last cited entry in the", "range. Cell 9, 99-100."]),
            (8, ["White, F. (2007). Not cited at all.", "Mol. Cell 1, 1-2."]),
            (9, ["Black, G. (2008). Also not cited.", "EMBO J. 2, 3-4."]),
        ]
        var baseline: CGFloat = 700
        for entry in references {
            if landed.contains(entry.number - (landsOneEntryLate ? 1 : 0)) {
                context.addDestination("bib\(entry.number - (landsOneEntryLate ? 1 : 0))" as CFString, at: CGPoint(x: 70, y: baseline + 10))
            }
            for (index, line) in entry.lines.enumerated() {
                let label = bracketedEntries ? "[\(entry.number)]" : "\(entry.number)."
                let text = index == 0 && numbered ? "\(label) \(line)" : line
                draw(text, body, x: index == 0 ? 72 : 84, baseline: baseline)
                baseline -= 12
            }
            baseline -= 4
            if breakAfterSix, entry.number == 6 {
                context.endPDFPage()
                context.beginPDFPage(nil)
                baseline = 700
            }
        }
        context.endPDFPage()
        context.closePDF()
        return Paper(data: data as Data, links: links)
    }
}

@Suite("Citations a PDF prints but does not link")
struct PrintedReferenceCitationTests {
    @Test("A bracketed citation is found with every number it names, a range read whole")
    func bracketsFound() {
        let text = "slows down by an order of magnitude [26]\nand rises [3, 5–7]; see also [1,2]."
        #expect(ReferenceCitation.printed(in: text).map(\.numbers) == [[26], [3, 5, 6, 7], [1, 2]])
        let first = ReferenceCitation.printed(in: text)[0].range
        #expect((text as NSString).substring(with: first) == "[26]")
    }

    @Test("A bracket that reads no citation numbers is not a citation")
    func notCitations() {
        #expect(ReferenceCitation.printed(in: "[Ca2+] rose, [0] held, [12–8] ran backwards, [abc]").isEmpty)
    }

    @Test("Full-width brackets, and a space inside the brackets, still make a citation")
    func fullWidth() {
        #expect(ReferenceCitation.printed(in: "drift \u{FF3B}12\u{FF3D}. Then [ 5 ] again").map(\.numbers) == [[12], [5]])
        #expect(ReferenceCitation.printed(in: "Reference:\n\u{FF3B}1\u{FF3D}Maegawa S, Lu Y").isEmpty)
    }

    @Test("An entry of a bracketed reference list is not a citation of it; a citation wrapped to a new line is")
    func listEntriesLeftOut() {
        #expect(ReferenceCitation.printed(in: "References\n[12] Smith J. 2001. A title.").isEmpty)
        #expect(ReferenceCitation.printed(in: "tunnelling\n[26] and free-radical leak").map(\.numbers) == [[26]])
    }

    @Test("A numbered list, or one in citation order, is read by place; an alphabetical author-year list is not")
    func listOrder() {
        func index(_ labels: [String]) -> PaperReferenceIndex {
            PaperReferenceIndex(sourceID: "s", references: labels.enumerated().map {
                PaperReference(sourceID: "s", ordinal: $0.offset + 1, label: $0.element, text: $0.element)
            })
        }
        #expect(PrintedCitationReader.listsInCitationOrder(index(["1", "2", "3"]).references))
        #expect(PrintedCitationReader.listsInCitationOrder(index(["Jacobi 2015", "Lee 2003", "Buck 2016", "Adams 2001", "Zhou 2008", "Chen 2010"]).references))
        #expect(!PrintedCitationReader.listsInCitationOrder(index(["Adams 2001", "Buck 2016", "Chen 2010", "Jacobi 2015", "Lee 2003", "Zhou 2008"]).references))
        #expect(!PrintedCitationReader.listsInCitationOrder(index([]).references))
    }

    // MARK: Names and years

    private func list(_ entries: [(label: String, text: String)]) -> [PaperReference] {
        entries.enumerated().map {
            PaperReference(sourceID: "s", ordinal: $0.offset + 1, label: $0.element.label, text: $0.element.text)
        }
    }

    private var authorYearList: [PaperReference] {
        list([
            ("Adams 2004", "Adams SS, Kemp ME, 2004. Acute stress."),
            ("Adams 2004", "Adams SS, Green TL, Kemp ME, 2004. The social self."),
            ("Damas 2018", "Damas A, 2018. The strange order."),
            ("Holt-Glover 1984", "Holt-Glover JK, Garner W, 1984. Immunity."),
            ("Holt-Glover 1995", "Holt-Glover JK, Marsh PT, 1995. Slowing."),
            ("Kolb 2001", "Kolb GF, Mool M, Le, 2001. Dysregulation."),
            ("Pike 2018a", "Pike M, Epps ES, 2018a. An energetic view."),
            ("Pike 2018b", "Pike M, Prater AA, 2018b. A mitochondrial index."),
            ("Yang 2021", "Yang X, Heiman M, 2021. Physical bioenergetics."),
        ])
    }

    private func cited(_ text: String, in references: [PaperReference]) -> [[Int]] {
        PrintedCitationReader.ReferenceList(references).marks(in: text).map(\.ordinals)
    }

    @Test("A citation by name and year names its entry, in parentheses or in the sentence")
    func namesAndYears() {
        let text = "ability to transform\nenergy (Yang et al., 2021). The cost of life (Damas,\n2018); Yang and Heiman (2021) agree."
        #expect(cited(text, in: authorYearList) == [[9], [3], [9]])
        let mark = PrintedCitationReader.ReferenceList(authorYearList).marks(in: text)[0]
        #expect((text as NSString).substring(with: mark.range) == "Yang et al., 2021")
    }

    @Test("Several years, year letters, and a name broken at the line's end")
    func yearsAndBreaks() {
        #expect(cited("(Pike et al., 2018a, b; Pike et al. 2018b)", in: authorYearList) == [[7, 8], [8]])
        #expect(cited("wounds heal slower (Holt-\nGlover et al., 1984, 1995)", in: authorYearList) == [[4, 5]])
        #expect(cited("as Yang\u{2019}s (2021) review, and in 2021 again", in: authorYearList) == [[9]])
        #expect(cited("(Kolb and Le Mool, 2001)", in: authorYearList) == [[6]])
    }

    @Test("A list printed with numbers answers citations by name and year too")
    func namesInANumberedList() {
        let numbered = list([
            ("1", "Alder AC, Birch RS (1996) Moss under a hedge. J Example 122(4):535\u{2013}541"),
            ("2", "Holt ZB, Fenn DB, Park CA et al (2017) How hedges grow. Example 7(1):17450"),
            ("3", "Yang, X. (2021) Leaves in autumn. Example 2, 15\u{2013}37"),
            ("4", "Example Society handbook, 8th edition"),
        ])
        #expect(cited("Mosses rest (Holt et al. 2017; Alder and Birch 1996), as Yang (2021) saw.", in: numbered) == [[2], [1], [3]])
        #expect(cited("Mosses rest [2], and grow (Miller 2017).", in: numbered) == [[2]])
    }

    @Test("An entry that is only a DOI is named by its catalog record, once, also between direction marks")
    func namesFromTheCatalog() {
        func entry(_ ordinal: Int, _ doi: String, _ authors: String, _ year: String) -> PaperReference {
            var entry = PaperReference(sourceID: "s", ordinal: ordinal, label: "\(ordinal)", text: "doi:\(doi)")
            entry.url = "https://doi.org/\(doi)"
            entry.authors = authors
            entry.year = year
            return entry
        }
        let deposited = [
            entry(1, "10.1000/a", "Alder; Birch", "1996"), entry(2, "10.1000/b", "Zara Holt; Fenn; Park", "2017"),
            entry(3, "10.1000/a", "Alder; Birch", "1996"),
        ]
        #expect(cited("Mosses rest (Alder and Birch, 1996).", in: deposited) == [[1]])
        let text = "\u{202D}grow\u{202C}\u{202D}(Holt\u{202C}\u{202D}et\u{202C}\u{202D}al.,\u{202C}\u{202D}2017)"
        #expect(cited(text, in: deposited) == [[2]])
    }

    @Test("The second author tells two papers of one author and year apart; a stranger names nothing")
    func secondAuthor() {
        // Both papers name Kemp; the card shows both rather than guess.
        #expect(cited("(Adams and Kemp, 2004)", in: authorYearList) == [[1, 2]])
        #expect(cited("(Adams, Green, & Kemp, 2004)", in: authorYearList) == [[2]])
        #expect(cited("(Adams et al., 2004)", in: authorYearList) == [[1, 2]])
        #expect(cited("(Yang and Smith, 2021), (Miller, 2018), In 2018, Table 2021", in: authorYearList).isEmpty)
        #expect(cited("Damas A, 2018. The strange order.", in: authorYearList).isEmpty)
    }

    // MARK: Raised numbers and parentheses

    private func numberedList(_ count: Int) -> [PaperReference] {
        list((1...count).map { ("\($0)", "Entry \($0).") })
    }

    @Test("A paper drawn with raised citations gets them all, and not its exponents, isotopes or affiliations")
    func raisedNumbers() throws {
        let data = try Self.page { draw in
            draw([("Zara Holt", false), ("1", true), (", Ann Lee", false), ("2", true)], 740)
            draw([("Cells divide", false), ("1,2", true), (" and then rest.", false), ("3\u{2013}5", true), (" The area was 4 cm", false), ("2", true)], 700)
            draw([("Later work", false), ("6", true), (" used 7 mice and ", false), ("8", true), ("C tracing in a cell line", false), ("7", true)], 680)
        }
        let document = try #require(PDFDocument(data: data))
        let reading = PrintedCitationReader.read(document, references: numberedList(10))
        let found = reading.pages[0] ?? []
        #expect(Set(found.map(\.ordinals)) == [[1, 2], [3, 4, 5], [6], [7]])
        #expect(found.allSatisfy { $0.style == .superscript && !$0.isLinkedByFile })
        #expect(PrintedCitationReader.problem(of: reading, entryCount: 10) == nil)
        #expect(PrintedCitationReader.problem(of: PrintedCitationReader.read(document, references: numberedList(10), onlyUntilHalfIsCited: true), entryCount: 10) == nil)
        #expect(PrintedCitationReader.problem(of: reading, entryCount: 0) == .noReferenceList)
        #expect(PrintedCitationReader.problem(of: nil, entryCount: 10) == .noPDF)
        var linked = PrintedCitationReader.Reading()
        linked.hasText = true
        #expect(PrintedCitationReader.problem(of: linked, entryCount: 10) == .fewCitationsOpen)
        linked.fileLinkCount = 10
        #expect(PrintedCitationReader.problem(of: linked, entryCount: 10) == nil)
    }

    @Test("Numbers in parentheses are citations only in a paper that cites that way")
    func parentheses() {
        let list = PrintedCitationReader.ReferenceList(numberedList(10))
        let science = list.marks(in: "Cells divide (1, 2). They rest (3\u{2013}5), and grow (6).")
        #expect(science.map(\.ordinals) == [[1, 2], [3, 4, 5], [6]])
        #expect(PrintedCitationReader.stylesInUse(science, entryCount: 10).contains(.parentheses))
        let equations = list.marks(in: "Cells divide [1, 2], rest [3\u{2013}5] and grow [6]; see equation (1) and (2).")
        #expect(!PrintedCitationReader.stylesInUse(equations, entryCount: 10).contains(.parentheses))
    }

    @Test("Numbers glued to ordinary words are citations when they reach half of the list, and names are not")
    func gluedNumbers() {
        typealias Reader = PrintedCitationReader
        let list = Reader.ReferenceList(numberedList(10))
        let text = "Moss lost water4. Its structure8,9 held in the hedges.10 The unc3 gene and SOD1, CB6F1 and CO2 "
            + "at 7 sites, 5 of them wet; unc3 again. It grows with age6, as shown1-2 before."
        let ordinals = { (found: [Int: [Reader.RaisedNumber]]) in found[0]?.map(\.mark.ordinals) ?? [] }
        let glued = [0: Reader.gluedNumbers(in: text, isFirstPage: false, list: list)]
        #expect(ordinals(glued) == [[4], [8, 9], [10], [3], [3], [6], [1, 2]])
        let named = Reader.withoutNames(glued)
        #expect(ordinals(named) == [[4], [8, 9], [10], [6], [1, 2]])

        var numbers = Reader.RaisedNumbers(glued: named)
        #expect(ordinals(numbers.citations(entryCount: 10)) == ordinals(named))
        #expect(numbers.citations(entryCount: 40).isEmpty)
        // How the page sets them says it more surely; PDFKit may call the raised ones lowered.
        numbers.down = [0: Array(named[0]?.prefix(2) ?? [])]
        #expect(ordinals(numbers.citations(entryCount: 10)) == [[4], [8, 9]])
        numbers.up = [0: Array(named[0]?.suffix(3) ?? [])]
        #expect(ordinals(numbers.citations(entryCount: 10)) == [[10], [6], [1, 2]])
    }

    @Test("How a page is set is asked only of a paper whose brackets don't already reach half of its list")
    func raisedNumbersAreReadOnlyWhereNeeded() {
        let list = PrintedCitationReader.ReferenceList(numberedList(10))
        let bracketed = list.marks(in: "Cells divide [1, 2], rest [3\u{2013}5] and grow.")
        #expect(PrintedCitationReader.citesWithoutRaisedNumbers(bracketed, entryCount: 10))
        #expect(!PrintedCitationReader.citesWithoutRaisedNumbers(bracketed, entryCount: 11))
        let equations = list.marks(in: "Cells divide; see equation (1) and (2).")
        #expect(!PrintedCitationReader.citesWithoutRaisedNumbers(equations, entryCount: 4))
    }

    /// One page of lines, each made of pieces set in the text's size or small and raised.
    private static func page(_ content: (([(String, Bool)], CGFloat) -> Void) -> Void) throws -> Data {
        let data = NSMutableData()
        let consumer = try #require(CGDataConsumer(data: data as CFMutableData))
        var mediaBox = CGRect(x: 0, y: 0, width: 612, height: 792)
        let context = try #require(CGContext(consumer: consumer, mediaBox: &mediaBox, nil))
        context.beginPDFPage(nil)
        content { pieces, baseline in
            var x: CGFloat = 72
            for (text, raised) in pieces {
                let font = CTFontCreateWithName("Helvetica" as CFString, raised ? 6.5 : 10, nil)
                let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [.font: font]))
                context.textPosition = CGPoint(x: x, y: baseline + (raised ? 4 : 0))
                CTLineDraw(line, context)
                x += CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))
            }
        }
        context.endPDFPage()
        context.closePDF()
        return data as Data
    }
}
