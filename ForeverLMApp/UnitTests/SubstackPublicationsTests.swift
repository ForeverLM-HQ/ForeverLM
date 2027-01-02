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

    @Test("A post shared from the app is the post a like names")
    func pageAddress() {
        #expect(SubstackPublications.pageAddress("https://www.example.substack.com/p/a-post/?r=abc&utm_medium=ios") == "example.substack.com/p/a-post")
        #expect(SubstackPublications.pageAddress("https://example.substack.com/p/a-post") == "example.substack.com/p/a-post")
        #expect(SubstackPublications.pageAddress("https://example.substack.com/p/b-post") != "example.substack.com/p/a-post")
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

    @Test("A paid episode is kept as what its page shows, not refused")
    func paidEpisode() throws {
        let html = #"""
        <html><head><script src="https://substackcdn.com/bundle/main.js"></script><script>window._preloads = 1</script>
        <script type="application/ld+json">{"@type":"NewsArticle","headline":"An Episode","description":"Listen now (25 mins) | On letters",
        "isAccessibleForFree":false,"author":[{"name":"Zara Holt"}],"publisher":{"name":"Example Letters"}}</script></head>
        <body><div class="available-content"><div class="body markup"><p>One <em>free</em> line &amp; no more.</p></div></div>
        <div data-testid="paywall"><p>Subscribe</p></div></body></html>
        """#
        let url = "https://example.substack.com/p/an-episode"
        let preview = try #require(SourceService.substackPreview(.insufficientContent, pageText: "One free line", html: html, url: url))
        #expect(preview.authorName == "Zara Holt")
        #expect(preview.summary == "On letters")
        #expect(preview.paragraphs == ["One free line &amp; no more."])
        #expect(preview.closingLine == "The rest is for paid subscribers of Example Letters.")
        // Kept at the next launch too, where any other site's page this short is not.
        #expect(StudioViewModel.nonArticleReason(text: "One free line", title: "", url: url) == nil)
        #expect(SubstackPreview.parse(html: "<html><body>404</body></html>", url: url) == nil)
    }

    private static let page = #"""
    {"items":[
      {"context":{"type":"note_like","timestamp":"2026-05-03T10:00:00.500Z"},"comment":{"id":42,"type":"feed","handle":"zaraholt","body":"A short thought"}},
      {"context":{"type":"post_like","timestamp":"2026-05-02T10:00:00.000Z"},"post":{"canonical_url":"https://example.org/p/a-post","title":"A Post"}},
      {"context":{"type":"post_like","timestamp":"2026-04-01T10:00:00.000Z"},"post":{"canonical_url":"https://example.org/p/old","title":"Old"}}
    ],"nextCursor":"more"}
    """#

    @Test("Likes stop at the last one read, and name articles and short posts")
    func likes() async throws {
        let since = try #require(ISO8601DateFormatter().date(from: "2026-05-01T00:00:00Z"))
        let likes = try await SubstackLikes.fetch(handle: "zaraholt", since: since) { url in
            (Data((url.path.hasSuffix("public_profile") ? #"{"id":7}"# : Self.page).utf8), 200)
        }
        #expect(likes.map(\.address) == ["https://substack.com/@zaraholt/note/c-42", "https://example.org/p/a-post"])
        #expect(likes.map(\.title) == ["@zaraholt: A short thought", "A Post"])
    }

    @Test("A page that no longer reads as likes is an error, not an empty list")
    func changedLikes() {
        #expect(throws: SubstackLikes.Failure.changed) { try SubstackLikes.parse(Data(#"{"items":[{"kind":"x"}]}"#.utf8)) }
        #expect(SubstackLikes.handle(from: "https://substack.com/@ZaraHolt/likes") == "zaraholt")
        #expect(SubstackLikes.handle(from: "zara holt") == nil)
    }
}
