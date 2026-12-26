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
        let places = KnowledgeMapSlides.order(layout: Self.deck(), isKnown: { _ in true }, cardSize: { _ in (240, 120) })
        #expect(places.map(\.ref) == ["a", "a1", "a11", "a2", "b", "c"].map { "idea:" + $0 })
        #expect(places.map(\.level) == [1, 2, 3, 2, 1, 1])
        #expect(places.filter(\.isHidden).map(\.ref) == ["idea:a11"])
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
