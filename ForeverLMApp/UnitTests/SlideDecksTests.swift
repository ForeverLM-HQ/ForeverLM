#if os(macOS)
import AppKit
import PDFKit
import Testing
@testable import ForeverLM

/// The decks of the library (`SlideDeck`): which PDF is one, finding a slide,
/// and the page a deck's slide becomes on a canvas.
@Suite("Slide decks")
struct SlideDecksTests {
    private static func frame(_ index: Int, at seconds: Double?, text: String = "") -> DeckSlide {
        DeckSlide(
            sourceID: "talk", number: index,
            place: .frame(YouTubeSlideFrameContext(
                index: index, timeSeconds: seconds, windows: [], imagePath: "none.jpg", recognizedText: text
            )),
            text: text
        )
    }

    private static func deck(_ id: String, _ title: String, _ slides: [DeckSlide] = []) -> SlideDeck {
        SlideDeck(sourceID: id, title: title, kind: .video, added: Date(timeIntervalSince1970: 0), slides: slides)
    }

    private static func pdf(_ sizes: [CGSize]) throws -> String {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).pdf")
        let context = try #require(CGContext(url as CFURL, mediaBox: nil, nil))
        for size in sizes {
            var box = CGRect(origin: .zero, size: size)
            context.beginPage(mediaBox: &box)
            context.setFillColor(CGColor(red: 0, green: 0, blue: 1, alpha: 1))
            context.fill(CGRect(x: 10, y: 10, width: 60, height: 60))
            context.endPage()
        }
        context.closePDF()
        return url.path
    }

    @Test("A slide from a talk has what was said over it as notes, under the talk's name and the time")
    func spokenNotes() {
        let said = [SpokenPoint(level: 0, text: "Energy flows."), SpokenPoint(level: 1, text: "It never stops."), SpokenPoint(level: 2, text: "Not in sleep.")]
        #expect(TalkSlideNotes.text(said, talk: "A Talk", at: 75) == """
        From the talk \u{201C}A Talk\u{201D}, at 1:15:

        \u{2022} Energy flows.
            \u{2013} It never stops.
                \u{2013} Not in sleep.
        """)
        #expect(TalkSlideNotes.text([], talk: "A Talk", at: 75) == nil)
        #expect(TalkSlideNotes.notes(inContent: "A transcript with no slides.", talkID: "talk", title: "A Talk").isEmpty)
        #expect(DeckSlide.key(of: YouTubeSlideFrameContext(index: 3, timeSeconds: 75.4, windows: [], imagePath: "", recognizedText: ""), in: "talk") == "talk#t=75")
    }

    @Test("A PDF is a deck when its pages are wide and of one shape")
    func whichPDF() throws {
        let slides = try Self.pdf(Array(repeating: CGSize(width: 960, height: 540), count: 4))
        let paper = try Self.pdf(Array(repeating: CGSize(width: 612, height: 792), count: 4))
        let poster = try Self.pdf([CGSize(width: 1_200, height: 800)])
        let cache = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).appendingPathComponent("pages.json")
        defer { for path in [slides, paper, poster, cache.path] { try? FileManager.default.removeItem(atPath: path) } }
        #expect(SlidePDF.pageCounts(atPaths: [slides, paper, poster], cache: cache) == [slides: 4])
        // The same again from what was kept.
        #expect(SlidePDF.pageCounts(atPaths: [slides, paper, poster], cache: cache) == [slides: 4])
        #expect(!SlidePDF.isDeck(pageCount: 20, shapes: [1.78, 0.77, 1.78]))
        #expect(SlidePDF.isDeck(pageCount: 20, shapes: [1.33, 1.33, 1.33]))

        let page = DeckSlide(sourceID: "deck", number: 2, place: .page(2, path: slides), text: "")
        let picture = try #require(DeckSlidePicture.file(of: page))
        let image = try #require(NSBitmapImageRep(data: picture.data))
        #expect(image.pixelsWide >= 1_900 && abs(Double(image.pixelsWide) / Double(image.pixelsHigh) - 16.0 / 9.0) < 0.02)
        // Exported it is the same file; one PowerPoint can't read is written again.
        let exported = try #require(CanvasSlidePictures.picture(from: picture.data))
        #expect(exported.data == picture.data && exported.format == "jpeg" && exported.width == Double(image.pixelsWide))
        let tiff = try #require(image.tiffRepresentation)
        #expect(CanvasSlidePictures.picture(from: tiff)?.format == "jpeg")
        #expect(CanvasSlidePictures.picture(from: Data("words".utf8)) == nil)
    }

    @Test("Words find a deck by its title and a slide by what is written on it")
    func search() {
        let decks = [
            Self.deck("a", "Mitochondrial dynamics", [Self.frame(1, at: 0, text: "Fusion and fission")]),
            Self.deck("b", "A talk on Ramón y Cajal", [Self.frame(1, at: 5, text: "Mitochondria in the axon")]),
        ]
        #expect(SlideDeckSearch.matches("  ", in: decks).decks.count == 2)
        #expect(SlideDeckSearch.matches("", in: decks).slides.isEmpty)
        let found = SlideDeckSearch.matches("mitochondria", in: decks)
        #expect(found.decks.map(\.sourceID) == ["a"])
        #expect(found.slides.map(\.text) == ["Mitochondria in the axon"])
        #expect(SlideDeckSearch.matches("ramon", in: decks).decks.map(\.sourceID) == ["b"])
    }

    @Test("A slide is called by its first line of words, else by its deck")
    func titles() {
        #expect(Self.frame(3, at: 1, text: "12\n%% 4 | 7\nHow cells  divide\nMore").title(inDeck: "A talk") == "How cells divide")
        #expect(Self.frame(3, at: 1, text: "12").title(inDeck: "A talk") == "A talk, slide 3")
    }

    @Test("Its page is one slide that leads back to its moment, and is known again")
    func page() throws {
        let slide = Self.frame(7, at: 754.4, text: "Fusion \"and\" <fission>")
        let title = slide.title(inDeck: "A talk")
        let html = DeckSlidePage.html(for: slide, title: title, deck: Self.deck("talk", "A <talk>"), picture: "slide.jpg")
        let marked = try SlidePage.slide(inHTML: html)
        #expect(marked.id == SlidePage.fragmentID && marked.question == title && !marked.recalls)
        #expect(html.contains("href=\"foreverlm://source/talk?t=754\"") && html.contains("A &lt;talk&gt;"))
        #expect(DeckSlidePage.key(inHTML: html) == slide.key)
        // Drawn from its picture, unless the page was written on since.
        #expect(DeckSlidePage.picture(inHTML: html) == "slide.jpg")
        #expect(DeckSlidePage.picture(inHTML: html.replacingOccurrences(of: "</section>", with: "<p>Mine</p></section>")) == nil)
        #expect(DeckSlidePage.picture(inHTML: SlidePage.page(from: "<img src=\"slide.jpg\" alt=\"\">", title: "Mine")) == nil)
        #expect(DeckSlidePage.key(inHTML: SlidePage.page(from: "<p>Mine</p>", title: "Mine")) == nil)

        let document = DeckSlide(sourceID: "deck", number: 9, place: .page(9, path: "/none.pdf"), text: "")
        #expect(DeckSlidePage.html(for: document, title: "T", deck: Self.deck("deck", "D"), picture: "slide.jpg").contains("foreverlm://source/deck?page=9"))
    }

    @Test("A paper's figures become slides, each once, called by its caption and leading back to it")
    func paperFigures() throws {
        func figure(_ label: String, page: Int, _ caption: String) -> PaperFigureRecord {
            PaperFigureRecord(id: "\(label)-\(page)", sourceID: "paper", figureLabel: label, pageIndex: page, caption: caption, analysis: nil)
        }
        let figures = [
            figure("Fig. 1", page: 2, "Fig. 1. Stress raises energy use. (A) Design."),
            figure("Fig. 2", page: 4, "Fig. 2. Cells age faster. (A) Telomeres."),
            figure("Fig. 2", page: 5, "Fig. 2. (continued)"),
        ]
        #expect(PaperFigureSlides.chosen(nil, from: figures).figures.map(\.pageIndex) == [2, 4])
        let named = PaperFigureSlides.chosen(["2", "Figure 1", "Figure 9"], from: figures)
        #expect(named.figures.map(\.pageIndex) == [4, 2] && named.unknown == ["Figure 9"])

        let crop = PaperFigureRect(x: 0, y: 0.5, width: 0.5, height: 0.5)
        let path = try Self.pdf([CGSize(width: 600, height: 800)])
        defer { try? FileManager.default.removeItem(atPath: path) }
        let slide = DeckSlide(sourceID: "paper", number: 1, place: .figure("Fig. 1", page: 1, crop: crop, path: path), text: figures[0].caption)
        let title = slide.title(inDeck: "A paper")
        #expect(title == "Stress raises energy use")
        let html = DeckSlidePage.html(for: slide, title: title, deck: Self.deck("paper", "A paper"), picture: "slide.jpg")
        #expect(html.contains("href=\"foreverlm://source/paper?figure=Fig%2E%201\"") && html.contains(">Open Fig. 1<"))
        #expect(DeckSlidePage.key(inHTML: html) == "paper#figure=fig. 1" && DeckSlidePage.picture(inHTML: html) == "slide.jpg")
        let image = try #require(DeckSlidePicture.file(of: slide).flatMap { NSBitmapImageRep(data: $0.data) })
        #expect(image.pixelsHigh == 2_400 && image.pixelsWide == 1_800)
    }

    @Test("Links to its papers lie over its picture and leave it the same slide")
    func paperLinks() throws {
        let slide = Self.frame(1, at: nil, text: "Fusion")
        let html = DeckSlidePage.html(for: slide, title: "Fusion", deck: Self.deck("talk", "A talk"), picture: "slide.jpg")
        let area = SlidePaperArea(
            box: CGRect(x: 0.5, y: 0.9, width: 0.4, height: 0.05),
            link: SlidePaperLink(doi: "10.1000/x<1>", title: "Fusion & \"fission\"")
        )
        // A picture of 4 by 3 stands in the middle three quarters.
        let linked = SlidePaperBlock.set([area], in: html, shape: 4.0 / 3.0)
        #expect(linked.contains("href=\"https://doi.org/10.1000/x%3C1%3E\"") && linked.contains("Open paper: Fusion &amp; &quot;fission&quot;"))
        let box = try #require(SlidePaperBlock.boxes(in: linked).first)
        #expect(abs(box.minX - 0.5) < 0.001 && abs(box.width - 0.3) < 0.001 && abs(box.minY - 0.9) < 0.001)
        #expect(DeckSlidePage.picture(inHTML: linked) == "slide.jpg" && DeckSlidePage.key(inHTML: linked) == slide.key)
        // Set again they take the place of the ones before; with none the page is as it was.
        #expect(SlidePaperBlock.set([area], in: linked, shape: 4.0 / 3.0) == linked)
        #expect(SlidePaperBlock.set([], in: linked, shape: 4.0 / 3.0) == html)
        #expect(try SlidePage.slide(inHTML: linked).id == SlidePage.fragmentID)
    }

    @Test("A PDF that is no source is a deck of all its pages, whose slides lead to it on the web")
    func fileDeck() throws {
        let path = try Self.pdf(Array(repeating: CGSize(width: 960, height: 540), count: 2))
        defer { try? FileManager.default.removeItem(atPath: path) }
        let url = URL(fileURLWithPath: path)
        let deck = try #require(SlidePDF.deck(at: url, sourceID: nil, title: "D", address: "https://example.com/a.pdf"))
        #expect(deck.slides.map(\.key) == (1...2).map { "file:\(url.lastPathComponent)#page=\($0)" })
        let html = DeckSlidePage.html(for: deck.slides[1], title: "T", deck: deck, picture: "slide.jpg")
        #expect(html.contains("href=\"https://example.com/a.pdf#page=2\"") && !html.contains("foreverlm://source"))
        #expect(DeckSlidePage.key(inHTML: html) == deck.slides[1].key)
        #expect(SlidePDF.deck(at: url, sourceID: "s", title: "D", address: nil)?.slides.first?.key == "s#page=1")

        // Its slide is drawn without a web view, 16 by 9 whatever the page is.
        #expect(DeckSlidePage.picture(inHTML: html) == "slide.jpg")
        let site = FileManager.default.temporaryDirectory.appendingPathComponent("DeckSlide_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: site, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: site) }
        try Data(html.utf8).write(to: site.appendingPathComponent(SiteFilePath.entryFile))
        #expect(DeckSlidePage.drawing(inSite: site) == nil, "its picture is not here yet")
        try #require(DeckSlidePicture.file(of: deck.slides[1])).data.write(to: site.appendingPathComponent("slide.jpg"))
        let drawn = try #require(DeckSlidePage.drawing(inSite: site))
        #expect(drawn.width == 2240 && drawn.height == 1260)
        #expect(DeckSlidePage.sourceName(inHTML: html) == "D")
        #expect(DeckSlidePage.sourceName(inHTML: html.replacingOccurrences(
            of: "<p>D</p>", with: "<p>Energy &amp; aging, a talk about the brain (Picard, Yale, Dec 2023)</p>"
        )) == "Picard 2023")
    }

    /// A valid PDF of one wide page beside an unused stream that makes the file
    /// larger than `bytes`: a hole, so it takes no room on the disk.
    private static func largePDF(over bytes: Int) throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).pdf")
        #expect(FileManager.default.createFile(atPath: url.path, contents: nil))
        let file = try FileHandle(forWritingTo: url)
        defer { try? file.close() }
        var offsets: [UInt64] = []
        func write(_ text: String) throws { try file.write(contentsOf: Data(text.utf8)) }
        func object(_ body: String) throws {
            offsets.append(try file.offset())
            try write("\(offsets.count) 0 obj\n\(body)")
        }
        try write("%PDF-1.4\n")
        try object("<< /Type /Catalog /Pages 2 0 R >>\nendobj\n")
        try object("<< /Type /Pages /Kids [3 0 R] /Count 1 >>\nendobj\n")
        try object("<< /Type /Page /Parent 2 0 R /MediaBox [0 0 960 540] /Contents 4 0 R /Resources << >> >>\nendobj\n")
        let drawing = "0 0 1 rg 10 10 60 60 re f"
        try object("<< /Length \(drawing.utf8.count) >>\nstream\n\(drawing)\nendstream\nendobj\n")
        try object("<< /Length \(bytes) >>\nstream\n")
        try file.seek(toOffset: try file.offset() + UInt64(bytes))
        try write("\nendstream\nendobj\n")
        let table = try file.offset()
        try write("xref\n0 \(offsets.count + 1)\n0000000000 65535 f \n")
        for offset in offsets { try write(String(format: "%010llu 00000 n \n", offset)) }
        try write("trailer\n<< /Size \(offsets.count + 1) /Root 1 0 R >>\nstartxref\n\(table)\n%%EOF\n")
        return url
    }

    @Test("A PDF over the limit for files read whole becomes slides; a text file that large is refused")
    func largeFile() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("LargePDF_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = try Self.largePDF(over: MCPDataStore.maxClientFileBytesReadWhole)
        let text = url.deletingPathExtension().appendingPathExtension("txt")
        defer { for file in [folder, url, text] { try? FileManager.default.removeItem(at: file) } }
        let store = MCPDataStore(dbPath: folder.appendingPathComponent("knowledge.db").path)

        let allowed = try store.validateClientProvidedPath(url.path, readWhole: false)
        let deck = try #require(SlidePDF.deck(at: allowed, sourceID: nil, title: "D", address: nil))
        #expect(deck.slides.count == 1)
        #expect(DeckSlidePicture.file(of: deck.slides[0]) != nil)
        #expect(SourceService.canOpenPDF(at: allowed.path))
        #expect(store.clientReadableLocalURL(url.path) == allowed.path)

        try FileManager.default.copyItem(at: url, to: text)
        #expect(store.clientReadableLocalURL(text.path) == nil)
        await #expect(throws: MCPError.self) { try await store.importLocalFile(filePath: text.path, kind: nil, title: nil, approvedSpendUSD: nil) }
    }
}
#endif
