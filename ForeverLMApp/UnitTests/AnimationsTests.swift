import Foundation
import SQLite3
import Testing
@testable import ForeverLM

/// An animation is a record hosted as a ForeverLM site and told apart from one
/// by its own kind (docs/animations-design.md). What has to hold: the kind
/// outranks the link when a section is derived, the kind and the grounding
/// ride the payload and survive a round trip, a payload from a later build
/// with a kind this build does not know still decodes, and the tool that writes
/// a player page around a lone video writes what a browser plays.
@Suite("Animation records")
struct AnimationRecordTests {
    private func record(linkedURL: String?, kind: ArtifactKind? = nil, sourceIDs: [String] = []) -> ArtifactRecord {
        ArtifactRecord(
            id: "a1", title: "Empagliflozin and the TCA cycle", homeNotebookID: nil, linkedNotebookIDs: [],
            linkedURL: linkedURL, kind: kind, sourceIDs: sourceIDs, createdAt: Date(), updatedAt: Date()
        )
    }

    @Test("The kind outranks the link: an animation kept as a ForeverLM site is an Animation, not a Site")
    func sectionByKind() {
        let kept = "foreverlm-site://empa-krebs/"
        #expect(record(linkedURL: kept).section == .sites)
        #expect(record(linkedURL: kept, kind: .animation).section == .animations)
        #expect(record(linkedURL: kept, kind: .animation).linkedKind == .foreverlmSite, "on the wire it is still a ForeverLM site")
        #expect(record(linkedURL: kept, kind: .animation).isAnimation)
        #expect(record(linkedURL: kept, kind: .animation).kindLabel == "Concept")
        #expect(record(linkedURL: kept).kindLabel == "ForeverLM Site")
        #expect(record(linkedURL: nil).kindLabel == nil)
        #expect(ArtifactSection.animations.centerTab == .animations)
        #expect(ArtifactSection.animations.linkedKinds.isEmpty, "no linked kind lands in Animations; the record kind does")
        #expect(StudioCenterTab.permanentTabs.contains(.animations))
        #expect(StudioCenterTab.permanentTabs.contains(.artifacts))
    }

    @Test("The kind and the grounding ride the payload and come back; a record without them encodes as before")
    func payloadRoundTrip() throws {
        let animation = record(linkedURL: "foreverlm-site://empa-krebs/", kind: .animation, sourceIDs: ["src-empa", "src-review"])
        let data = try JSONEncoder().encode(animation)
        let object = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(object["kind"] as? String == "animation")
        #expect(object["sourceIDs"] as? [String] == ["src-empa", "src-review"])
        let decoded = try JSONDecoder().decode(ArtifactRecord.self, from: data)
        #expect(decoded.kind == .animation)
        #expect(decoded.sourceIDs == ["src-empa", "src-review"])
        #expect(decoded.section == .animations)

        // A plain record carries neither key, so its payload is byte-for-byte
        // what a pre-117 build wrote and reads.
        let plain = try JSONSerialization.jsonObject(with: try JSONEncoder().encode(record(linkedURL: nil))) as? [String: Any]
        #expect(plain?["kind"] == nil)
        #expect(plain?["sourceIDs"] == nil)
    }

    @Test("A kind this build does not know decodes as none rather than refusing the record")
    func unknownKindDecodes() throws {
        var object = try #require(JSONSerialization.jsonObject(with: try JSONEncoder().encode(record(linkedURL: "foreverlm-site://x-y-z/"))) as? [String: Any])
        object["kind"] = "hologram"
        object["sourceIDs"] = ["src-1"]
        let decoded = try JSONDecoder().decode(ArtifactRecord.self, from: try JSONSerialization.data(withJSONObject: object))
        #expect(decoded.kind == nil)
        #expect(decoded.section == .sites, "an unknown kind lists the record by its link")
        #expect(decoded.sourceIDs == ["src-1"])
    }

    @Test("A wrong-section refusal names the section the link belongs to")
    func wrongSectionNamesTheKindsSection() {
        let message = LinkedPageError.wrongSection(kind: .codexSite, section: .docs).errorDescription ?? ""
        #expect(message.contains("Link it from Sites, not Pages."))
        let other = LinkedPageError.wrongSection(kind: .googleDoc, section: .animations).errorDescription ?? ""
        #expect(other.contains("Link it from Pages, not Animations."))
    }

    @Test("A lone video gets a player page that names the video and escapes the words around it")
    func playerPage() {
        let page = MCPDataStore.animationPlayerHTML(
            title: "Electrons & <intermediates>",
            description: "With and without EMPA.",
            videoPath: "renders/tca.mp4"
        )
        #expect(page.contains("<title>Electrons &amp; &lt;intermediates&gt;</title>"))
        #expect(page.contains("<h1>Electrons &amp; &lt;intermediates&gt;</h1>"))
        #expect(page.contains("<p class=\"lede\">With and without EMPA.</p>"))
        #expect(page.contains("<source src=\"renders/tca.mp4\" type=\"video/mp4\">"))
        #expect(page.contains("<video controls autoplay loop muted playsinline"))
        #expect(MCPDataStore.isAnimationVideoPath("a/b.WEBM"))
        #expect(!MCPDataStore.isAnimationVideoPath("index.html"))
        #expect(MCPDataStore.videoMIMEType(forPath: "x.mov") == "video/quicktime")
        #expect(MCPDataStore.videoMIMEType(forPath: "x.svg") == nil)
    }

    @Test("The text copy is the description, the page's words and the sources by name, without repeating itself")
    func textCopy() {
        let copy = MCPDataStore.animationTextCopy(
            description: "How EMPA shifts the TCA cycle.",
            pageText: "Play  Pause  Step 1: citrate",
            sourceTitles: ["Empagliflozin improves cardiac energetics", ""]
        )
        #expect(copy == "How EMPA shifts the TCA cycle.\n\nPlay  Pause  Step 1: citrate\n\nAbout: Empagliflozin improves cardiac energetics")
        #expect(MCPDataStore.animationTextCopy(description: "Same", pageText: "Same", sourceTitles: []) == "Same")
        #expect(MCPDataStore.animationTextCopy(description: "", pageText: "", sourceTitles: []).isEmpty)
    }

    @Test("The papers a card links are found once each by their own address; other links are left alone")
    func linkedPapers() {
        let page = """
        <p><a href="https://www.nature.com/articles/s41598-022-13461-1#Fig1">Figure 1</a>
        <a href="https://www.nature.com/articles/s41598-022-13461-1#:~:text=However%2C%20patterns">the passage</a>
        <a href="https://www.nature.com/articles/s41586-025-09261-y/figures/2">Figure 2</a>
        <a href="https://doi.org/10.1016/j.cell.2024.01.001">Cell</a>
        <a href="https://pubmed.ncbi.nlm.nih.gov/38602181/">PubMed</a>
        <a href="https://pmc.ncbi.nlm.nih.gov/articles/PMC11866497/">PMC</a>
        <a href="https://pmc.ncbi.nlm.nih.gov/articles/PMC11866497/figure/fig4/">PMC Figure 4</a>
        <a href="https://www.nature.com/articles/d41586-024-00001-1">Nature news</a>
        <a href="https://foreverlm.com/open/source/src_1?figure=1">held</a>
        <a href="https://www.nia.nih.gov/research/dab/interventions-testing-program-itp">a web page</a></p>
        """
        let files = [
            SiteFile(path: "index.html", data: Data(page.utf8)),
            SiteFile(path: "notes.txt", data: Data("https://doi.org/10.1000/ignored".utf8)),
        ]
        #expect(MCPDataStore.linkedPaperAddresses(inFiles: files) == [
            "https://www.nature.com/articles/s41598-022-13461-1",
            "https://www.nature.com/articles/s41586-025-09261-y",
            "https://doi.org/10.1016/j.cell.2024.01.001",
            "https://pubmed.ncbi.nlm.nih.gov/38602181/",
            "https://pmc.ncbi.nlm.nih.gov/articles/PMC11866497/",
        ])
        #expect(PaperService.paperAddress(ofFigurePage: "https://pmc.ncbi.nlm.nih.gov/articles/PMC11866497/figure/fig4/") == "https://pmc.ncbi.nlm.nih.gov/articles/PMC11866497")
        #expect(PaperService.paperAddress(ofFigurePage: "https://www.nature.com/articles/s41586-025-09261-y/figures/2#x") == "https://www.nature.com/articles/s41586-025-09261-y")
        #expect(PaperService.paperAddress(ofFigurePage: "https://pmc.ncbi.nlm.nih.gov/articles/PMC11866497/") == nil)
    }

    @Test("A PubMed or PubMed Central link is asked about by its id, and the answer's DOI is the paper's")
    func pubMedLinksNameTheirPaperByDOI() {
        #expect(PaperService.europePMCQuery(forPubMedAddress: "https://pubmed.ncbi.nlm.nih.gov/41056945/") == "EXT_ID:41056945 AND SRC:MED")
        #expect(PaperService.europePMCQuery(forPubMedAddress: "https://pmc.ncbi.nlm.nih.gov/articles/PMC11866497/figure/fig4/") == "PMCID:PMC11866497")
        #expect(PaperService.europePMCQuery(forPubMedAddress: "https://doi.org/10.1016/j.cmet.2025.09.002") == nil)
        let found = Data(#"{"hitCount":1,"resultList":{"result":[{"pmid":"41056945","doi":"10.1016/j.cmet.2025.09.002"}]}}"#.utf8)
        #expect(PaperService.registeredDOI(inEuropePMCAnswer: found) == "10.1016/j.cmet.2025.09.002")
        // A search that finds nothing, or a paper with no DOI on record, is an answer: none.
        #expect(PaperService.registeredDOI(inEuropePMCAnswer: Data(#"{"hitCount":0,"resultList":{"result":[]}}"#.utf8)) == "")
        #expect(PaperService.registeredDOI(inEuropePMCAnswer: Data(#"{"resultList":{"result":[{"pmid":"1"}]}}"#.utf8)) == "")
        // Anything else is no answer, so the id is asked about again.
        #expect(PaperService.registeredDOI(inEuropePMCAnswer: Data("<html>busy</html>".utf8)) == nil)
    }

    @Test("A saved card's answer names the web links to sources the library holds, and the sources its page never links")
    func cardSourceLinkAdvice() {
        let address = "https://doi.org/10.1016/j.cmet.2025.09.002"
        var cards = SiteSourceCards.Attachment()
        cards.cards[address] = SiteSourceCards.Card(
            sourceID: "src_paper", title: "The energy resistance principle", subtitle: "Paper", kind: "paper", glyph: "P",
            url: nil, thumbnail: nil, thumbnailURL: nil
        )
        cards.addresses = [address]
        #expect(MCPDataStore.webLinkedSources(in: cards) == [[
            "address": address,
            "source_id": "src_paper",
            "title": "The energy resistance principle",
            "link": "https://foreverlm.com/open/source/src_paper",
        ]])
        // The episode is named in plain words; the paper is linked, by its web address.
        let page = SiteFile(path: "index.html", data: Data("<p>From the episode. <a href=\"\(address)\">study</a></p>".utf8))
        #expect(MCPDataStore.sourcesThePageNeverLinks(sourceIDs: ["src_episode", "src_paper"], files: [page], cards: cards) == ["src_episode"])
        // A link a script builds from its data counts.
        let scripted = SiteFile(
            path: "index.html",
            data: Data(#"<script>const refs=[["Episode","https://foreverlm.com/open/source/src_episode"]]</script>"#.utf8)
        )
        #expect(MCPDataStore.sourcesThePageNeverLinks(sourceIDs: ["src_episode"], files: [scripted], cards: SiteSourceCards.Attachment()).isEmpty)
    }

    @Test("A card's sources are listed once each: the ones it explains, then the others its page links")
    func cardSourcesListedOnce() {
        let episode = StudioArticle(url: "https://example.com/episode", title: "Episode", sourceType: .podcast)
        let paper = StudioArticle(url: "https://doi.org/10.1000/x", title: "Paper", sourceType: .paper)
        let held = [episode.id: episode, paper.id: paper]
        let sources = ConceptCardSources.resolved(
            explained: [episode.id, "gone"],
            linked: [paper.id, episode.id, paper.id],
            canonicalID: { $0 },
            article: { held[$0] }
        )
        #expect(sources.explained.map(\.id) == [episode.id])
        #expect(sources.linked.map(\.id) == [paper.id])
        #expect(ConceptCardSources.resolved(explained: ["gone"], linked: [], canonicalID: { $0 }, article: { held[$0] }).isEmpty)
    }

    @Test("A link to one of a Nature paper's figures names the paper")
    func natureFigureLinksNameThePaper() {
        #expect(PaperService.extractDOI(from: "https://www.nature.com/articles/s41598-022-13461-1#Fig1") == "10.1038/s41598-022-13461-1")
        #expect(PaperService.extractDOI(from: "https://www.nature.com/articles/s41586-025-09261-y/figures/2") == "10.1038/s41586-025-09261-y")
        #expect(PaperService.extractDOI(from: "https://www.nature.com/articles/s41598-022-13461-1.pdf?x=1") == "10.1038/s41598-022-13461-1")
        #expect(PaperService.extractDOI(from: "https://www.nature.com/articles/nprot.2012.058") == "10.1038/nprot.2012.058")
    }

    @Test("A web link to a paper carries its figure and its passage into Reader")
    func webAddressAnchors() throws {
        func figure(_ address: String) throws -> String? {
            SourceWebAddressAnchor.figure(in: try #require(URL(string: address)))
        }
        #expect(try figure("https://www.nature.com/articles/s41598-022-13461-1#Fig1") == "Figure 1")
        #expect(try figure("https://www.nature.com/articles/s41586-025-09261-y/figures/2") == "Figure 2")
        #expect(try figure("https://pmc.ncbi.nlm.nih.gov/articles/PMC12383277/#F3") == "Figure 3")
        #expect(try figure("https://pmc.ncbi.nlm.nih.gov/articles/PMC11866497/figure/fig4/") == "Figure 4")
        #expect(try figure("https://www.nature.com/articles/s41598-022-13461-1#Sec2") == nil)
        #expect(try figure("https://www.nature.com/articles/s41598-022-13461-1") == nil)
        let passage = SourceWebAddressAnchor.passage(
            in: try #require(URL(string: "https://www.nature.com/articles/s41598-022-13461-1#:~:text=However%2C%20patterns%20of%20spaceflight%20bone%20loss"))
        )
        #expect(passage == "However, patterns of spaceflight bone loss")
        let framed = SourceWebAddressAnchor.passage(
            in: try #require(URL(string: "https://example.org/paper#Fig1:~:text=before-,the%20words,the%20end,-after"))
        )
        #expect(framed == "the words")
        #expect(SourceWebAddressAnchor.passage(in: try #require(URL(string: "https://example.org/paper#Fig1"))) == nil)
    }

    @Test("Files are split by how their bytes arrive, and an entry naming both routes is refused")
    func fileSplitting() throws {
        let split = try MCPDataStore.splitAnimationFiles([
            ["path": "index.html", "content": "<h1>x</h1>"],
            ["path": "tca.mp4", "local_path": "/tmp/tca.mp4"],
        ])
        #expect(split.inline.count == 1)
        #expect(split.local.count == 1)
        #expect(split.local.first?["local_path"] as? String == "/tmp/tca.mp4")
        #expect(throws: (any Error).self) {
            _ = try MCPDataStore.splitAnimationFiles([["path": "a.js", "content": "1", "local_path": "/tmp/a.js"]])
        }
        #expect(throws: (any Error).self) {
            _ = try MCPDataStore.splitAnimationFiles(["not an object"])
        }
    }

    @Test("A local file is read from this Mac and named by its own name, past the inline limit too; a missing path or a folder is refused")
    func localFileOnDisk() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("foreverlm-animation-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appendingPathComponent("krebs-cycle.mp4")
        try Data(repeating: 7, count: 2_500_000).write(to: file)

        let read = try MCPDataStore.localSiteFile(["local_path": file.path]) { try Data(contentsOf: URL(fileURLWithPath: $0)) }
        #expect(read.path == "krebs-cycle.mp4", "with no path the file's own name is the path")
        #expect(read.data.count == 2_500_000, "a file read from this Mac is not held to the 2 MB inline limit")

        // A name the site cannot serve is refused with the way to name it.
        let spaced = directory.appendingPathComponent("Krebs Cycle.mp4")
        try Data(count: 4).write(to: spaced)
        #expect(throws: (any Error).self) {
            _ = try MCPDataStore.localSiteFile(["local_path": spaced.path]) { try Data(contentsOf: URL(fileURLWithPath: $0)) }
        }
        let renamed = try MCPDataStore.localSiteFile(["local_path": spaced.path, "path": "krebs.mp4"]) { try Data(contentsOf: URL(fileURLWithPath: $0)) }
        #expect(renamed.path == "krebs.mp4")

        let named = try MCPDataStore.localSiteFile(["local_path": file.path, "path": "renders/tca.mp4"]) { try Data(contentsOf: URL(fileURLWithPath: $0)) }
        #expect(named.path == "renders/tca.mp4")

        #expect(throws: (any Error).self) {
            _ = try MCPDataStore.localSiteFile(["local_path": directory.appendingPathComponent("missing.mp4").path]) { _ in Data() }
        }
        #expect(throws: (any Error).self) {
            _ = try MCPDataStore.localSiteFile(["local_path": directory.path]) { _ in Data() }
        }
    }

    @Test("A lone picture is framed with its title and nothing else")
    func lonePictureConcept() {
        #expect(MCPDataStore.isConceptPicturePath("figures/pump.SVG"))
        #expect(!MCPDataStore.isConceptPicturePath("pump.mp4"))
        let page = MCPDataStore.conceptPictureHTML(title: "Protons <in>", picturePath: "pump.png")
        #expect(page.contains("<img src=\"pump.png\" alt=\"Protons &lt;in&gt;\">"))
        #expect(page.contains("<p>Protons &lt;in&gt;</p>"))
    }

    @Test("A picture's quiz parts become marked regions over it, read back as the quiz")
    func picturePartsQuiz() throws {
        let parts = try MCPDataStore.conceptPictureParts([
            ["question": "Why do protons flow back <here>?", "x": 0.1, "y": 0.2, "width": 0.3, "height": 0.25],
            ["question": "What turns?", "x": 0.5, "y": 0.5, "width": 0.5, "height": 0.5],
        ])
        let page = MCPDataStore.conceptPictureHTML(title: "ATP synthase", picturePath: "pump.png", intro: "Picture the motor.", parts: parts)
        #expect(page.contains("<body data-recall-intro=\"Picture the motor.\">"))
        #expect(page.contains("id=\"part-1\" data-recall=\"Why do protons flow back &lt;here&gt;?\""))
        #expect(page.contains("left:10.000%;top:20.000%;width:30.000%;height:25.000%"))
        #expect(page.contains(MCPDataStore.conceptPictureMarker))
        let figures = SiteRecallFigures.figures(inHTML: page, page: "index.html")
        #expect(figures.map(\.id) == ["part-1", "part-2"])
        #expect(figures.first?.question == "Why do protons flow back <here>?")
        #expect(MCPDataStore.quizSummary(ofHTML: page).hasPrefix("Its quiz covers 2 parts in this order: 1. Why do protons flow back <here>? 2. What turns?"))
        #expect(MCPDataStore.quizSummary(ofHTML: "<body><svg></svg></body>").hasPrefix("It has no quiz yet"))
        #expect(throws: MCPError.self) { try MCPDataStore.conceptPictureParts([["question": "Off the edge", "x": 0.8, "y": 0, "width": 0.5, "height": 0.1]]) }
        #expect(throws: MCPError.self) { try MCPDataStore.conceptPictureParts([["question": " ", "x": 0, "y": 0, "width": 0.5, "height": 0.1]]) }
    }

    @Test("The opening question goes on a written page's body once")
    func quizIntroOnBody() {
        let page = MCPDataStore.addingQuizIntro("See the \"gradient\"", to: "<html><body class=\"x\"><svg/></body></html>")
        #expect(page == "<html><body data-recall-intro=\"See the &quot;gradient&quot;\" class=\"x\"><svg/></body></html>")
        #expect(MCPDataStore.addingQuizIntro("Again", to: page) == page)
        #expect(MCPDataStore.addingQuizIntro("No body", to: "<svg/>") == "<svg/>")
    }

    @Test("Quiz asks for every marked figure")
    func quizURL() throws {
        let url = try #require(URL(string: "foreverlm-site://abc/"))
        #expect(LocalSiteServing.quizURL(url).absoluteString == "foreverlm-site://abc/?recall=*")
        #expect(ConceptReview.title(.quiz) == "Quiz")
    }

    @Test("Picture It First brings a card not yet held round again")
    func conceptReviewQueue() {
        let a = ConceptReview.Card(id: "a", title: "A"), b = ConceptReview.Card(id: "b", title: "B")
        #expect(ConceptReview.queue(after: [a, b], holdsIt: true) == [b])
        #expect(ConceptReview.queue(after: [a, b], holdsIt: false) == [b, a])
        #expect(ConceptReview.queue(after: [], holdsIt: false).isEmpty)
    }
}
