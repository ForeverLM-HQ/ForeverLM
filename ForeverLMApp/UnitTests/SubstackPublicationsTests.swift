import Foundation
import Testing
@testable import ForeverLM

@Suite("Substack's own list")
struct SubstackPublicationsTests {
    @Test("A Substack page is listed under Substack, any other page and any paper is not")
    func listing() {
        #expect(StudioSidebarTab.knowledgeTab(sourceType: .article, url: "https://example.substack.com/p/a-post") == .substack)
        #expect(StudioSidebarTab.knowledgeTab(sourceType: .manual, url: "https://substack.com/@zaraholt/note/c-12345") == .substack)
        #expect(StudioSidebarTab.knowledgeTab(sourceType: .article, url: "https://example.org/substack.com/p/a-post") == .articles)
        #expect(StudioSidebarTab.knowledgeTab(sourceType: .article, url: "https://notsubstack.com/p/a-post") == .articles)
        #expect(StudioSidebarTab.knowledgeTab(sourceType: .paper, url: "https://example.substack.com/p/a-post") == .papers)
    }

    @Test("Only an article at /p/<slug> on an unknown domain is asked about")
    func undecided() {
        #expect(SubstackPublications.undecidedDomain(of: "https://www.Example.net/p/a-post?utm=1") == "example.net")
        #expect(SubstackPublications.undecidedDomain(of: "https://example.net/blog/a-post") == nil)
        #expect(SubstackPublications.undecidedDomain(of: "https://example.substack.com/p/a-post") == nil)
    }

    @Test("A short post is told from a full one")
    func notes() {
        #expect(SubstackPublications.isNote("https://substack.com/@zaraholt/note/c-12345?r=1"))
        #expect(!SubstackPublications.isNote("https://substack.com/@zaraholt/p-12345"))
        // However short, its saved text is never cleared as "not the article".
        #expect(StudioViewModel.nonArticleReason(text: "Two words", title: "", url: "https://substack.com/@zaraholt/note/c-1") == nil)
        #expect(StudioViewModel.nonArticleReason(text: "Two words", title: "", url: "https://example.org/p/a-post") != nil)
        #expect(!SubstackPublications.isNote("https://example.substack.com/p/a-post"))
    }

    @Test("A short post is read whole from the page's own record")
    func parsesNote() throws {
        let html = """
        <html><head><script type="application/ld+json">{"@type":"SocialMediaPosting","text":"First line & more.\\n\\nSee https://example.org/a.",\
        "author":{"@type":"Person","name":"Zara Holt","alternateName":"zaraholt"},"datePublished":"2026-05-01T10:00:00Z"}</script></head>
        <body>The feed around it</body></html>
        """
        let note = try #require(SubstackNote.parse(html: html, url: "https://substack.com/@zaraholt/note/c-1"))
        #expect(note.authorName == "Zara Holt")
        #expect(note.sourceTitle == "@zaraholt: First line & more. See https://example.org/a.")
        #expect(note.archiveHTML.contains("<p>First line &amp; more.</p>"))
        #expect(note.archiveHTML.contains("<a href=\"https://example.org/a\">https://example.org/a</a>."))
        #expect(!note.archiveHTML.contains("The feed around it"))
    }
}
