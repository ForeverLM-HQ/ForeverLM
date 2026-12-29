import Foundation
import Testing
@testable import ForeverLM

/// A slide as an item of its own (`Slide`): its page, taking one out of a site
/// with what it is drawn from, and its card on a canvas.
@Suite("Slides of their own")
struct SlideTests {
    private static func file(_ path: String, _ text: String) -> SiteFile { SiteFile(path: path, data: Data(text.utf8)) }
    private static func text(_ path: String, in files: [SiteFile]) -> String? {
        files.first { $0.path == path }.map { String(decoding: $0.data, as: UTF8.self) }
    }

    // MARK: The page

    @Test("Markup alone becomes one 16:9 slide on a page of its own")
    func fragment() throws {
        let page = SlidePage.page(from: "<h1>How a cell \"reads\" age</h1>", title: "How a cell \"reads\" age")
        let slide = try SlidePage.slide(inHTML: page)
        #expect(slide.id == SlidePage.fragmentID)
        #expect(slide.question == "How a cell \"reads\" age")
        #expect(!slide.recalls)
        #expect(page.contains("aspect-ratio:16/9"))
        #expect(page.contains("<h1>How a cell \"reads\" age</h1>"))
    }

    @Test("Markup that is already the slide keeps its element, and a whole page is kept as written")
    func alreadyMarked() throws {
        let marked = SlidePage.page(from: "<section id=\"clock\" data-canvas=\"The clock\"></section>", title: "The clock")
        #expect(try SlidePage.slide(inHTML: marked).id == "clock")
        let whole = "<html><body><figure id=\"a\" data-canvas=\"A\"></figure></body></html>"
        #expect(SlidePage.page(from: whole, title: "Other") == whole)
    }

    @Test("A page holds exactly one slide")
    func oneSlide() {
        #expect(throws: SlidePage.Problem.noSlide) { try SlidePage.slide(inHTML: "<html><body><p>Words</p></body></html>") }
        #expect(throws: SlidePage.Problem.severalSlides(["a", "b"])) {
            try SlidePage.slide(inHTML: "<figure id=\"a\" data-canvas=\"A\"></figure><figure id=\"b\" data-canvas=\"B\"></figure>")
        }
    }

    // MARK: Out of a site

    private static let site = [
        file("index.html", """
        <html><head><link rel="stylesheet" href="deck.css"><script src="deck.js"></script></head><body>
        <figure id="one" data-canvas="One"><img src="one.png"><a href="more.html">More</a></figure>
        <p>Between</p>
        <figure id="two" data-canvas="Two"><img src="two.png"></figure>
        </body></html>
        """),
        file("more.html", "<html><body><figure id=\"more\" data-recall=\"Why?\"><script src=\"more.js\"></script></figure></body></html>"),
        file("deck.css", "body{background:url(ground.png)}"),
        file("deck.js", "for (const n of [1, 2]) image.src = `drawn-${n}.webp`"),
        file("more.js", "draw('more.json')"),
        file("more.json", "{}"),
        file("ground.png", "ground"), file("one.png", "1"), file("two.png", "2"), file("spare.png", "spare"),
        file("drawn-1.webp", "d1"), file("drawn-2.webp", "d2"),
    ]

    @Test("A slide takes its own page and what that page is drawn from, without the other slides")
    func taken() throws {
        let taken = try SlidePage.Site(files: Self.site).slide("two", on: "index.html")
        #expect(taken.files.map(\.path).sorted() == ["deck.css", "deck.js", "drawn-1.webp", "drawn-2.webp", "ground.png", "index.html", "two.png"])
        let page = try #require(Self.text("index.html", in: taken.files))
        #expect(!page.contains("id=\"one\"") && page.contains("<p>Between</p>") && page.contains("deck.css"))
        #expect(try SlidePage.slide(inHTML: page).id == "two")
        #expect(taken.slide.question == "Two")
        #expect(taken.linkedPages.isEmpty)
        // Its script puts these names together; nothing asks for spare.png.
        #expect(taken.guessed == ["drawn-1.webp", "drawn-2.webp"])
    }

    @Test("Another page becomes the slide's start page, and a link to a page left behind is named")
    func otherPage() throws {
        let site = SlidePage.Site(files: Self.site)
        let more = try site.slide("more", on: "more.html")
        #expect(more.files.map(\.path).sorted() == ["index.html", "more.js", "more.json"])
        #expect(more.slide.recalls)
        #expect(try site.slide("one", on: "index.html").linkedPages == ["more.html"])
        #expect(throws: SlidePage.Problem.notOnPage("three", page: "index.html")) { try site.slide("three", on: "index.html") }
        #expect(throws: SlidePage.Problem.noPage("gone.html")) { try site.slide("one", on: "gone.html") }
    }

    @Test("A grade given on the site holds for the slide")
    func schedule() throws {
        let figure = SiteRecallFigure(page: "more.html", id: "more", question: "Why?")
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let graded = SiteRecallState().graded(figure, .got, at: now)
        let own = try #require(SlidePage.schedule(of: figure, from: graded))
        #expect(own.entries == ["index.html#more": graded.entries["more.html#more"]!])
        #expect(SlidePage.schedule(of: figure, from: SiteRecallState()) == nil)
    }

    // MARK: On a canvas

    @Test("Its card is slide:<id>, a slide before it was ever photographed")
    func card() throws {
        let record = ArtifactRecord(
            id: "0A1B", title: "The clock", homeNotebookID: nil, linkedNotebookIDs: [], isDraft: false,
            linkedURL: "foreverlm-site://0a1b/", teamID: nil, kind: .slide, sourceIDs: ["s"],
            createdAt: Date(timeIntervalSince1970: 1), updatedAt: Date(timeIntervalSince1970: 2)
        )
        let slide = try #require(Slide(record))
        #expect(slide.record.id == record.id && slide.record.kind == .slide && slide.record.sourceIDs == ["s"])
        let card = KnowledgeMapFigureCard(slide, mark: nil)
        #expect(card.ref == "slide:0A1B" && card.ref == slide.ref)
        #expect(card.isSlide(aspect: nil) && card.isSlide(aspect: 1.2))
        #expect(KnowledgeMap.ItemRef(card.ref)?.kind == .slide)
        #expect(KnowledgeMap.ItemRef(card.ref)?.pictureRecordID == "0A1B")
        #expect(KnowledgeMap.ItemRef("figure:site/index.html#a")?.pictureRecordID == "site")
        var site = record
        site.kind = nil
        #expect(Slide(site) == nil)
    }

    @Test("A card that gets a new ref keeps its place, look, cover, the slides under it and its arrows")
    func rename() throws {
        var layout = KnowledgeMapLayout()
        var top = KnowledgeMapLayout.Placement(x: 10, y: 20, at: 1)
        top.w = 480
        top.cover = "logo"
        layout.setPlacement("figure:s/index.html#a", top)
        layout.setPlacement("figure:s/index.html#b", .init(x: 30, y: 400, at: 1))
        layout.setPlacement("idea:i", .init(x: 900, y: 20, at: 1))
        var box = KnowledgeMapLayout.Region(name: "", x: 0, y: 380, w: 500, h: 300, color: "", at: 1)
        box.slide = "figure:s/index.html#a"
        layout.setRegion("r", box)
        layout.setEdge("e", .init(from: "idea:i", to: "figure:s/index.html#a", label: "why", at: 1))
        let before = layout

        let renamed = layout.rename(["figure:s/index.html#a": "slide:a", "figure:s/index.html#b": "slide:b", "figure:s/index.html#gone": "slide:c"], at: 5)
        #expect(renamed == ["figure:s/index.html#a", "figure:s/index.html#b"])
        #expect(Set(layout.placements.keys) == ["slide:a", "slide:b", "idea:i"])
        var expected = top
        expected.at = 5
        expected.was = "figure:s/index.html#a"
        #expect(layout.placements["slide:a"] == expected)
        // A link given out before still finds the card, also once it is moved and saved.
        layout.place("slide:a", x: 70, y: 80, at: 6)
        let read = try #require(KnowledgeMapLayout(preferenceValue: layout.preferenceValue))
        #expect(read.placedRef(for: "figure:s/index.html#a") == "slide:a")
        #expect(read.placedRef(for: "slide:b") == "slide:b" && read.placedRef(for: "figure:s/index.html#gone") == nil)
        #expect(layout.regions["r"]?.slide == "slide:a")
        #expect(layout.edges["e"]?.to == "slide:a" && layout.edges["e"]?.from == "idea:i" && layout.edges["e"]?.label == "why")

        // Another Mac that still has the old cards takes the change in whole.
        let merged = before.merged(with: layout)
        #expect(Set(merged.placements.keys) == Set(layout.placements.keys))
        #expect(merged.regions["r"]?.slide == "slide:a" && merged.edges["e"]?.to == "slide:a")

        // A slide already there is not written over.
        var taken = before
        taken.setPlacement("slide:a", .init(x: 1, y: 1, at: 2))
        #expect(taken.rename(["figure:s/index.html#a": "slide:a"], at: 5).isEmpty)
        #expect(taken.placements["figure:s/index.html#a"] != nil)
    }
}
