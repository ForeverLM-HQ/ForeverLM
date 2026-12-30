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
    }
}
#endif
