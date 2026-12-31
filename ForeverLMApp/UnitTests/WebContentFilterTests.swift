import Foundation
import Testing
@testable import ForeverLM

@Suite("Web content filter")
struct WebContentFilterTests {
    private func filtered(_ address: String) throws -> String {
        WebContentFilter.filteredSearch(try #require(URL(string: address))).absoluteString
    }

    @Test("A search carries the engine's strict setting, once, with its words untouched")
    func searchSetting() throws {
        #expect(try filtered("https://www.google.com/search?q=a%2Bb+c") == "https://www.google.com/search?q=a%2Bb+c&safe=active")
        #expect(try filtered("https://www.google.co.uk/search?safe=off&q=mito&udm=2") == "https://www.google.co.uk/search?q=mito&udm=2&safe=active")
        #expect(try filtered("https://www.bing.com/images/search?q=mito") == "https://www.bing.com/images/search?q=mito&adlt=strict")
        #expect(try filtered("https://duckduckgo.com/?q=mito&kp=-2") == "https://duckduckgo.com/?q=mito&kp=1")
        // Already set: asked again after the reload, it must not loop.
        let set = try #require(URL(string: "https://www.google.com/search?q=mito&safe=active"))
        #expect(WebContentFilter.searchAnswer(for: set) == .allow)
    }

    @Test("Pages that are no search keep their address; an engine without the setting is refused")
    func otherPages() throws {
        for address in ["https://scholar.google.com/scholar?q=mito", "https://docs.google.com/document/d/1", "https://pubmed.ncbi.nlm.nih.gov/?term=breast+cancer"] {
            #expect(WebContentFilter.searchAnswer(for: try #require(URL(string: address))) == .allow, "\(address)")
        }
        let brave = try #require(URL(string: "https://search.brave.com/search?q=mito"))
        #expect(WebContentFilter.searchAnswer(for: brave) == .refuse(WebContentFilter.refusedSearch))
    }

    @Test("The site behind a translated or archived copy is checked too; this Mac's pages are not")
    func hosts() throws {
        func hosts(_ address: String) throws -> [String] { WebContentFilter.hosts(in: try #require(URL(string: address))) }
        #expect(try hosts("https://my--site-example-com.translate.goog/a") == ["my--site-example-com.translate.goog", "my-site.example.com"])
        #expect(try hosts("https://web.archive.org/web/2020/https://example.com/a") == ["web.archive.org", "example.com"])
        #expect(try hosts("http://127.0.0.1:8622/site/").isEmpty)
        #expect(try hosts("http://localhost:3000/").isEmpty)
    }

    @Test("Research sites open without a lookup, whole names only")
    func trusted() {
        #expect(WebContentFilter.isTrusted("pubmed.ncbi.nlm.nih.gov"))
        #expect(WebContentFilter.isTrusted("www.biorxiv.org"))
        #expect(!WebContentFilter.isTrusted("notnature.com"))
    }

    @Test("Only an answer of 0.0.0.0 filters a site")
    func dnsAnswer() {
        func read(_ json: String) -> Bool? { WebContentFilter.isFiltered(dnsAnswer: Data(json.utf8)) }
        #expect(read(#"{"Status":0,"Answer":[{"name":"a.com","type":1,"TTL":60,"data":"0.0.0.0"}]}"#) == true)
        #expect(read(#"{"Status":0,"Answer":[{"name":"a.com","type":5,"TTL":60,"data":"b.com."},{"name":"b.com","type":1,"TTL":60,"data":"1.2.3.4"}]}"#) == false)
        #expect(read(#"{"Status":3}"#) == false)
        #expect(read("not json") == nil)
    }
}
