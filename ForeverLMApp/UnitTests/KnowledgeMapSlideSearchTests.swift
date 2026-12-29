import Foundation
import Testing
@testable import ForeverLM

/// The canvas's Slides search: which slides a story gives, and what a query finds.
@Suite("Searching slides for a canvas")
struct KnowledgeMapSlideSearchTests {
    private static let json = """
    {"title": "Newest sources", "sources": {"p": {"id": "src_1", "name": "Liver regrowth study"}}, "cards": [
      {"id": "liver", "title": "A regrown liver is younger", "words": ["Gene activity moved back."], "source": "p?page=2", "rows": [
        {"id": "r", "cards": [
          {"id": "clock", "title": "How the clock was read", "words": ["Methylation at many sites."], "rows": [
            {"id": "s", "cards": [{"id": "ramon", "title": "Ramón's control", "words": ["Young liver alone."]}]}
          ]}
        ]}
      ]},
      {"id": "sleep", "title": "Sleep and the liver", "words": ["Nothing else."]}
    ]}
    """

    private static func slides() throws -> [KnowledgeMapFoundSlide] {
        KnowledgeMapSlideSearch.slides(of: ConceptStoryMap(try ConceptStory.decoded(Data(json.utf8))), artifactID: "site")
    }

    private static func found(_ query: String) throws -> [String?] {
        KnowledgeMapSlideSearch.matches(query, in: try slides()).map(\.storyCard)
    }

    @Test("Every card at every depth is a slide, with what is nested under it and the source it comes from")
    func everyDepth() throws {
        let slides = try Self.slides()
        #expect(slides.map(\.storyCard) == ["liver", "clock", "ramon", "sleep"])
        #expect(slides.map(\.deeper) == [2, 1, 0, 0])
        #expect(slides.map(\.origin) == ["Liver regrowth study", "Liver regrowth study", "Liver regrowth study", "Newest sources"])
        #expect(slides[1].ref == KnowledgeMap.figureRef(artifactID: "site", page: "index.html", figureID: "clock"))
    }

    @Test("With nothing typed only the slides on top are listed")
    func nothingTyped() throws {
        #expect(try Self.found("  ") == ["liver", "sleep"])
    }

    @Test("A query is looked for in the title, the text and the source, titles first, whatever its case or accents")
    func queries() throws {
        #expect(try Self.found("SLEEP") == ["sleep"])
        #expect(try Self.found("methylation") == ["clock"])
        #expect(try Self.found("ramon") == ["ramon"])
        #expect(try Self.found("liver") == ["liver", "sleep", "clock", "ramon"])
        #expect(try Self.found("regrowth clock") == ["clock"])
        #expect(try Self.found("telescope").isEmpty)
    }
}
