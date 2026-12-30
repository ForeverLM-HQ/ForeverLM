#if os(macOS)
import AppKit
import Testing
@testable import ForeverLM

/// The papers a slide prints: which lines name one, and the links they become.
@Suite("Papers on slides")
struct SlidePapersTests {
    /// Authors, journal, year and the words the link covers.
    private static func read(_ text: String) -> [String] {
        SlidePaperText.papers(in: text).map { paper in
            "\(paper.doi ?? "\(paper.authors.joined(separator: "; ")) | \(paper.journal) | \(paper.year)") < \((text as NSString).substring(with: paper.range))"
        }
    }

    @Test("A line with authors, a journal and a year names a paper", arguments: [
        ("Holt et al. Commun Biol (2023)", ["Holt | Commun Biol | 2023 < Holt et al. Commun Biol (2023)"]),
        ("(Adapted from Holt et al. Cell Metab. 2018)", ["Holt | Cell Metab. | 2018 < Holt et al. Cell Metab. 2018"]),
        ("(Holt-Lee et al., JCI 2012)", ["Holt-Lee | JCI | 2012 < Holt-Lee et al., JCI 2012"]),
        ("Holt et al. Nat Aging (Oct 2024) example.org", ["Holt | Nat Aging | 2024 < Holt et al. Nat Aging (Oct 2024)"]),
        ("Holt et al. Aging Cell 2020 Lee et al. Nature 2019", [
            "Holt | Aging Cell | 2020 < Holt et al. Aging Cell 2020", "Lee | Nature | 2019 < Lee et al. Nature 2019",
        ]),
        ("Holt and Lee, Diabetes 2013", ["Holt; Lee | Diabetes | 2013 < Holt and Lee, Diabetes 2013"]),
        ("From Holt and Lee. GeroScience 2021", ["Holt; Lee | GeroScience | 2021 < Holt and Lee. GeroScience 2021"]),
        ("Van der Berg, Holt Z & Lee et al. (2020) Nature Metabolism.", [
            "Van der Berg; Holt Z; Lee | Nature Metabolism. | 2020 < Van der Berg, Holt Z & Lee et al. (2020) Nature Metabolism.",
        ]),
        ("Holt et al. Sci Adv 5, e341 (2019)", ["Holt | Sci Adv | 2019 < Holt et al. Sci Adv 5, e341 (2019)"]),
        ("Stress and Energy\nHolt et al.\nSci Adv 2019", ["Holt | Sci Adv | 2019 < Holt et al.\nSci Adv 2019"]),
        ("See https://doi.org/10.1000/abc.12.", ["10.1000/abc.12 < https://doi.org/10.1000/abc.12"]),
    ])
    func names(text: String, papers: [String]) {
        #expect(Self.read(text) == papers)
        #expect(SlidePaperText.mayNamePapers(text))
    }

    @Test("A refused request to Crossref is sent again before the one behind it, and one that stays refused is no answer")
    func queue() async throws {
        actor Server {
            var asked: [String] = []
            func answer(_ request: URLRequest) throws -> (Data, URLResponse) {
                let url = try #require(request.url), name = url.lastPathComponent
                asked.append(name)
                let refuses = name == "never" || (name == "first" && asked.count == 1)
                let response = try #require(HTTPURLResponse(
                    url: url, statusCode: refuses ? 429 : 200, httpVersion: nil,
                    headerFields: refuses ? ["Retry-After": "0"] : [:]
                ))
                return (Data(), response)
            }
        }
        let server = Server()
        let queue = CrossrefQueue(interval: 0.05, waits: [0.05, 0.05]) { try await server.answer($0) }
        @Sendable func status(_ name: String) async throws -> Int? {
            let url = try #require(URL(string: "https://api.crossref.org/works/\(name)"))
            return (try await queue.data(for: URLRequest(url: url)).1 as? HTTPURLResponse)?.statusCode
        }
        async let first = status("first")
        while await server.asked.isEmpty { await Task.yield() }
        async let second = status("second")
        #expect(try await first == 200)
        #expect(try await second == 200)
        #expect(await server.asked == ["first", "first", "second"])
        #expect(try await status("never") == 429)
        #expect(await server.asked.count == 6)
    }

    @Test("A model is given a talk's slide once, and one it could not read three times")
    func scans() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let frames = try (1...3).map { number in
            let picture = folder.appendingPathComponent("\(number).jpg")
            if number < 3 { try Data([1]).write(to: picture) }
            return YouTubeSlideFrameContext(index: number, timeSeconds: 0, windows: [], imagePath: picture.path, recognizedText: "")
        }
        let paths = frames.map(\.imagePath), file = folder.appendingPathComponent("papers.json")
        let linker = SlidePaperLinker(ledger: file, lookUp: { _ in .unanswered })
        // The third has no picture here.
        #expect(await linker.unscanned(among: frames).map(\.index) == [1, 2])
        await linker.markScanned([paths[0], paths[1]], unread: [paths[1]])
        #expect(await linker.unscanned(among: frames).map(\.index) == [2])
        await linker.markScanned([paths[1]], unread: [paths[1]])
        await linker.save()
        let later = SlidePaperLinker(ledger: file, lookUp: { _ in .unanswered })
        #expect(await later.unscanned(among: frames).map(\.index) == [2])
        await later.markScanned([paths[1]], unread: [paths[1]])
        #expect(await later.unscanned(among: frames).isEmpty)

        #expect(["Holt, 2019", "Holt et al", "doi: 10.1000/abc", ""].allSatisfy(SlidePaperText.mayShowPapers))
        #expect(!SlidePaperText.mayShowPapers("Cells grow 20 times in 12019 steps"))
    }

    @Test("A picture slide says in its description whether it names a paper")
    func description() {
        func page(_ words: String) -> String { "<style>#from{color:#06c}</style><img src=\"slide.jpg\" alt=\"Stress and Energy\n\(words)\nNot human\">" }
        #expect(SlidePaperText.mayNamePapers(page("Holt et al. Sci Adv 2019")))
        #expect(!SlidePaperText.mayNamePapers(page("Cells grow")))
    }

    @Test("A line that lacks its journal or year names none", arguments: [
        "Holt et al., 2018", "Holt et al. (bioRxiv)", "Holt et al. in preparation", "Holt et al. (under review)",
        "In 2019 Holt et al. showed that this held in 2020", "Holt et al 2019, Cells grow", "Stress and Energy in 2020", "",
    ])
    func namesNone(text: String) {
        #expect(Self.read(text).isEmpty)
    }

    @Test("A long text without papers is read at once")
    func longText() {
        for text in ["Zara Holt, Bo Lee and ", "Holt et al. Nature ", "A. B. C. "] {
            #expect(SlidePaperText.papers(in: String(repeating: text, count: 2_000)).isEmpty)
        }
    }

    @Test("A line on a picture goes on in the one under it, not in the one beside it")
    func wrappedLine() {
        func line(_ text: String, _ x: CGFloat, _ y: CGFloat) -> SlidePaperText.Line {
            SlidePaperText.Line(text: text, box: CGRect(x: x, y: y, width: 0.2, height: 0.03)) { _ in nil }
        }
        let found = SlidePaperText.papers(on: [line("Holt et al.", 0.1, 0.8), line("Nature 2020", 0.6, 0.8), line("Sci Adv 2019", 0.1, 0.835)])
        #expect(found.count == 1 && found.first?.paper.journal == "Sci Adv")
        #expect(found.first?.boxes.map(\.minY) == [0.8, 0.835])
    }

    @Test("In a page's words the line becomes a link, once, and tags stay whole")
    func pageWords() {
        let link = SlidePaperLink(doi: "10.1000/abc", title: "Fusion")
        func linked(_ html: String) -> String {
            SlidePaperPage.linked(html, links: Dictionary(SlidePaperPage.papers(in: html).map { ($0.key, link) }, uniquingKeysWith: { first, _ in first }))
        }
        let open = "<a href=\"https://doi.org/10.1000/abc\" data-paper=\"Fusion\" style=\"color:inherit;text-decoration:underline\">"
        let page = "<style>p{}</style><p>Data: Holt <i>et&nbsp;al.</i> <b>Sci&#32;Adv</b> 2019.</p><script>'Holt et al. Sci Adv 2019'</script>"
        let once = linked(page)
        #expect(once == page.replacingOccurrences(of: "Holt <i>et&nbsp;al.</i> <b>Sci&#32;Adv</b> 2019", with: open + "Holt <i>et&nbsp;al.</i> <b>Sci&#32;Adv</b> 2019</a>"))
        #expect(linked(once) == once)
        // Two blocks are two texts, and a tag that begins inside the line and ends after it stays.
        for page in ["<p>Holt et al.</p><p>Sci Adv 2019</p>", "<p>Holt <i>et al. Sci Adv 2019 and more</i></p>"] { #expect(linked(page) == page) }
        #expect(linked("<svg><text><tspan x=\"0\">Holt et al.</tspan><tspan x=\"0\" dy=\"9\">Sci Adv 2019</tspan></text></svg>")
            == "<svg><text><tspan x=\"0\">Holt et al.</tspan><tspan x=\"0\" dy=\"9\">Sci Adv 2019</tspan></text></svg>")
    }

    @Test("A deck lists each paper once, with the first slide that prints it")
    func deckPapers() {
        func page(_ doi: String, _ title: String) -> String {
            SlidePaperPage.linked("<p>Holt et al. Nature 2020</p>", links: ["holt|nature|2020|": SlidePaperLink(doi: doi, title: title)])
        }
        let papers = DeckPaper.papers(on: [
            ("a", "<p><a href=\"https://doi.org/10.1000/other\">Mine</a></p>"), ("b", page("10.1000/x", "Heat & \"light\"")),
            ("c", page("10.1000/X", "Again")), ("d", page("10.1000/y", "Cold")),
        ])
        #expect(papers.map(\.title) == ["Heat & \"light\"", "Cold"] && papers.map(\.number) == [2, 4] && papers.map(\.slideID) == ["b", "d"])
    }

    @Test("A paper found on a talk's slide takes the place of the line a scan could not match")
    func sameCitation() {
        let frame = YouTubeSlideFrameContext(index: 1, timeSeconds: 60, windows: [], imagePath: "one.jpg", recognizedText: "")
        let link = SlidePaperLink(doi: "10.1000/x", title: "Fusion", authors: "Holt; Lee", journal: "Diabetes", year: "2013")
        let paper = StudioViewModel.citedPaper(link, in: "talk", on: frame)
        #expect(paper.status == .pending && paper.url == "https://doi.org/10.1000/x" && paper.slideImagePath == "one.jpg")
        func row(_ authors: String, _ year: String, _ path: String, _ status: VideoCitedPaper.Status) -> VideoCitedPaper {
            VideoCitedPaper(sourceID: "talk", title: "", authors: authors, year: year, slideImagePath: path, status: status)
        }
        #expect(StudioViewModel.isSameCitation(row("Holt", "2013", "one.jpg", .unresolved), as: paper))
        #expect(!StudioViewModel.isSameCitation(row("Holt", "2013", "two.jpg", .unresolved), as: paper))
        #expect(!StudioViewModel.isSameCitation(row("Holt", "2013", "one.jpg", .dismissed), as: paper))
        #expect(!StudioViewModel.isSameCitation(row("Kim", "2013", "one.jpg", .unresolved), as: paper))
    }

    @Test("Papers are found on a picture, looked up once, and one nobody knows gets no link")
    func picture() async throws {
        let image = NSImage(size: NSSize(width: 1_600, height: 900), flipped: false) { rect in
            NSColor.white.setFill()
            rect.fill()
            let font = [NSAttributedString.Key.font: NSFont.systemFont(ofSize: 40), .foregroundColor: NSColor.black]
            ("Holt et al. Sci Adv 2019" as NSString).draw(at: NSPoint(x: 1_000, y: 60), withAttributes: font)
            ("Lee et al. Nature 2020" as NSString).draw(at: NSPoint(x: 100, y: 700), withAttributes: font)
            return true
        }
        let bitmap = try #require(image.cgImage(forProposedRect: nil, context: nil, hints: nil))
        let data = try #require(NSBitmapImageRep(cgImage: bitmap).representation(using: .png, properties: [:]))
        let ledger = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).appendingPathComponent("papers.json")
        defer { try? FileManager.default.removeItem(at: ledger.deletingLastPathComponent()) }

        let known: SlidePaperLinker.LookUp = { paper in
            paper.authors == ["Holt"] ? .paper(.init(doi: "10.1000/abc", title: "Fusion", journal: "Science Advances", year: "2019")) : .noPaper
        }
        let slide = DeckSlide(sourceID: "deck", number: 1, place: .page(1, path: "/none.pdf"), text: "")
        let deck = SlideDeck(sourceID: "deck", title: "Deck", kind: .document, added: Date(), slides: [])
        let html = DeckSlidePage.html(for: slide, title: "T", deck: deck, picture: "slide.png")
        let linker = SlidePaperLinker(ledger: ledger, lookUp: known)

        // A talk's slide: its text says nothing about it, so only its picture tells.
        let picture = ledger.deletingLastPathComponent().appendingPathComponent("talk.png")
        try FileManager.default.createDirectory(at: picture.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: picture)
        let frame = YouTubeSlideFrameContext(index: 1, timeSeconds: 0, windows: [], imagePath: picture.path, recognizedText: "")
        #expect(await linker.unscanned(among: [frame], hintingAtPapers: true).isEmpty)
        #expect(await linker.areas(onPictureAt: picture.path).map(\.link.doi) == ["10.1000/abc"])
        #expect(await linker.hasRead(pictureAt: picture.path))
        #expect(await linker.unscanned(among: [frame], hintingAtPapers: true) == [frame])

        let page = try #require(await linker.page(html, picture: data))
        let boxes = SlidePaperBlock.boxes(in: page.html)
        #expect(page.isOpen && boxes.count == 1 && page.html.contains("https://doi.org/10.1000/abc"))
        let box = try #require(boxes.first)
        #expect(box.minX > 0.6 && box.minX < 0.65 && box.minY > 0.85 && box.maxX < 1)
        await linker.save()

        // Known from before, so with no network it is the same page.
        let offline = SlidePaperLinker(ledger: ledger, lookUp: { _ in .unanswered })
        #expect(await offline.page(html, picture: data) == page)
        #expect(await SlidePaperLinker(ledger: nil, lookUp: { _ in .unanswered }).page(html, picture: data) == nil)
    }
}
#endif
