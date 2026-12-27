import Foundation
import Testing
@testable import ForeverLM

/// Export as PowerPoint: the order of the slides, and the ones hidden.
@Suite("Map: a canvas as slides")
struct KnowledgeMapSlidesTests {
    /// Two loose cards in a row, a third under them; a › a2, a1 (closed) › a11.
    private static func deck() -> KnowledgeMapLayout {
        var layout = KnowledgeMapLayout()
        for (ref, x, y) in [("b", 400.0, 10.0), ("a", 0, 0), ("c", 0, 500), ("a2", 300, 200), ("a1", 300, 60), ("a11", 600, 60)] {
            layout.place("idea:" + ref, x: x, y: y, at: 1)
        }
        for (from, to) in [("a", "a2"), ("a", "a1"), ("a1", "a11")] {
            layout.setEdge(from + to, .init(from: "idea:" + from, to: "idea:" + to, label: "", at: 1, tree: true))
        }
        layout.placements["idea:a1"]?.closed = true
        return layout
    }

    @Test("A card's own cards follow it, rows read left to right, and what is hidden is in its place as a hidden slide")
    func order() {
        let places = KnowledgeMapSlides.order(layout: Self.deck(), isKnown: { _ in true }, isSlide: { _ in false }, cardSize: { _ in (240, 120) })
        #expect(places.map(\.ref) == ["a", "a1", "a11", "a2", "b", "c"].map { "idea:" + $0 })
        #expect(places.map(\.level) == [1, 2, 3, 2, 1, 1])
        #expect(places.filter(\.isHidden).map(\.ref) == ["idea:a11"])
    }

    @Test("The slides in the box under a slide come right after it, a level down, hidden while the box is folded; a group's do not")
    func slideBoxes() {
        var layout = KnowledgeMapLayout()
        var widths: [String: Double] = [:]
        for (ref, x, y, w) in [("a", 0.0, 0.0, 720.0), ("b", 750, 0, 720), ("a1", 50, 525, 295), ("a2", 375, 525, 295), ("a11", 100, 811, 295), ("c", 0, 1500, 720)] {
            layout.place(ref, x: x, y: y, at: 1)
            widths[ref] = w
        }
        layout.setRegion("box", .init(name: "Deeper", x: 0, y: 465, w: 720, h: 640, color: "#1D9E75", at: 1, collapsed: true))
        layout.setRegion("inner", .init(name: "Deeper still", x: 50, y: 751, w: 395, h: 276, color: "#1D9E75", at: 1))
        layout.setRegion("group", .init(name: "Methods", x: -20, y: 1440, w: 760, h: 500, color: "#378ADD", at: 1))
        let places = KnowledgeMapSlides.order(
            layout: layout, isKnown: { _ in true }, isSlide: { _ in true },
            cardSize: { ref in (widths[ref] ?? 0, (widths[ref] ?? 0) * 9 / 16) }
        )
        #expect(places.map(\.ref) == ["a", "a1", "a11", "a2", "b", "c"])
        #expect(places.map(\.level) == [1, 2, 3, 2, 1, 1])
        #expect(places.filter(\.isHidden).map(\.ref) == ["a1", "a11", "a2"])
    }

    @Test("A box set down a little lower or to the side is still its slide's; one far below, or past another slide or region, is not")
    func looseSlideBoxes() {
        func levels(boxY: Double, x: Double = 0, between: Bool = false) -> [Int] {
            var layout = KnowledgeMapLayout()
            layout.place("a", x: 0, y: 0, at: 1)
            layout.place("a1", x: x + 50, y: boxY + 60, at: 1)
            layout.setRegion("box", .init(name: "Deeper", x: x, y: boxY, w: 2345, h: 276, color: "#1D9E75", at: 1))
            if between { layout.setRegion("other", .init(name: "Methods", x: 0, y: 420, w: 720, h: 80, color: "#378ADD", at: 1)) }
            return KnowledgeMapSlides.order(
                layout: layout, isKnown: { _ in true }, isSlide: { _ in true },
                cardSize: { ref in ref == "a" ? (720, 405) : (295, 166) }
            ).map(\.level)
        }
        #expect(levels(boxY: 498) == [1, 2])
        #expect(levels(boxY: 600, x: 120) == [1, 2])
        #expect(levels(boxY: 700) == [1, 1])
        #expect(levels(boxY: 498, x: 300) == [1, 1])
        #expect(levels(boxY: 510, between: true) == [1, 1])
    }

    @Test("The file marks a hidden slide as hidden, and holds the words escaped and the picture")
    func package() throws {
        let parts = KnowledgeMapSlides.package([
            .init(ref: "idea:a", title: "NAD+ < 10 & falling", body: ["One", "Two"]),
            .init(ref: "picture:p", title: "Figure", picture: .init(data: Data([1, 2]), format: "png", width: 100, height: 50), isHidden: true),
        ], title: "Norn")
        let text = Dictionary(uniqueKeysWithValues: parts.map { ($0.name, String(decoding: $0.data, as: UTF8.self)) })
        let first = try #require(text["ppt/slides/slide1.xml"]), second = try #require(text["ppt/slides/slide2.xml"])
        #expect(first.contains("NAD+ &lt; 10 &amp; falling") && !first.contains("show=\"0\""))
        #expect(second.contains("show=\"0\"") && second.contains("r:embed=\"rId2\""))
        #expect(parts.first { $0.name == "ppt/media/image2.png" }?.data == Data([1, 2]))
        for part in parts where part.name.hasSuffix(".xml") || part.name.hasSuffix(".rels") {
            #expect(XMLParser(data: part.data).parse(), "\(part.name)")
        }
    }

    @Test("A site's slide fills its slide, with its title off it and no deck name")
    func wholeSlide() throws {
        let ref = "figure:s/index.html#why"
        var layout = KnowledgeMapLayout()
        layout.place(ref, x: 0, y: 0, at: 1)
        let node = KnowledgeMapNode(ref: ref, kind: "figure", type: "figure", title: "Why age?", sub: "Norn · Slides", detail: [], shore: "", slide: true)
        let slides = KnowledgeMapSlides.slides(
            layout: layout, nodes: [ref: node], cardSize: { _ in (240, 135) },
            pictures: [ref: .init(data: Data([1]), format: "jpeg", width: 1600, height: 900)]
        )
        let xml = try #require(KnowledgeMapSlides.package(slides, title: "Norn").first { $0.name == "ppt/slides/slide1.xml" }.map { String(decoding: $0.data, as: UTF8.self) })
        #expect(xml.contains("<a:off x=\"0\" y=\"0\"/><a:ext cx=\"12192000\" cy=\"6858000\"/>"))
        #expect(xml.contains("Why age?") && xml.contains("y=\"-1219200\""))
        #expect(!xml.contains("Norn · Slides"))
    }
}
