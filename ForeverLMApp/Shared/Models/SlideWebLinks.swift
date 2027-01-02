import Foundation

/// What the links on slides become in a file for other people. In ForeverLM a
/// source on a slide opens the library's own copy; a PowerPoint or HTML file is
/// opened by people who have no ForeverLM, so there the same link is the
/// source's address on the web: a paper's DOI, a talk's video at its moment
/// (product owner, 2027-01-02: "Only when we convert to slides for external
/// use; e.g. pptx or html; then it should exchange for a internet url").
///
/// A link to something only the library has (a chat, a Page, a file of the
/// learner's own) keeps its name and opens nothing.
struct SlideWebLinks: Sendable {
    /// What such a link becomes. It starts as an app link does, since the
    /// scripts on slides leave out a source with any other address.
    static let unlinked = "foreverlm:unlinked"

    private let sources: [String: StudioArticle]

    init(_ library: [StudioArticle]) {
        sources = Dictionary(library.map { ($0.id.lowercased(), $0) }, uniquingKeysWith: { first, _ in first })
    }

    /// The web address of a source; nil when it has none.
    func address(ofSource id: String, seconds: Double? = nil) -> String? {
        guard let source = sources[id.lowercased()] else { return nil }
        if source.sourceType == .paper, let doi = source.doi?.trimmingCharacters(in: .whitespacesAndNewlines), doi.hasPrefix("10.") {
            return Self.quoted("https://doi.org/" + doi)
        }
        guard let address = KnowledgeStore.defaultPublicURL(for: source) else { return nil }
        if let seconds, seconds >= 1, address.contains("youtube.com/watch") || address.contains("youtu.be/") {
            return Self.quoted(address + (address.contains("?") ? "&" : "?") + "t=\(Int(seconds))s")
        }
        return Self.quoted(address)
    }

    /// `text` with every link into the library as its web address.
    func text(_ text: String) -> String {
        guard let pattern = Self.pattern else { return text }
        let whole = text as NSString
        var out = "", from = 0
        for match in pattern.matches(in: text, range: NSRange(location: 0, length: whole.length)) {
            func part(_ group: Int) -> String? {
                let range = match.range(at: group)
                return range.location == NSNotFound ? nil : whole.substring(with: range)
            }
            out += whole.substring(with: NSRange(location: from, length: match.range.location - from))
            from = match.range.location + match.range.length
            let id = part(2).map { $0.removingPercentEncoding ?? $0 } ?? ""
            let seconds = part(3).flatMap { query in
                query.range(of: #"(?<=[?&;]t=)\d+(\.\d+)?"#, options: .regularExpression).flatMap { Double(query[$0]) }
            }
            let address = part(1)?.lowercased() == "source" ? address(ofSource: id, seconds: seconds) : nil
            // Two sources without an address stay two: a slide's list drops a link it already has.
            out += address ?? Self.unlinked + "/\(match.range.location)"
        }
        return out + whole.substring(from: from)
    }

    /// A file of a slide's page, its links as web addresses.
    func file(_ data: Data, path: String) -> Data {
        guard ["html", "htm", "js", "mjs", "json", "svg"].contains((path as NSString).pathExtension.lowercased()),
              data.range(of: Data("foreverlm".utf8)) != nil, let text = String(data: data, encoding: .utf8) else { return data }
        return Data(self.text(text).utf8)
    }

    /// A link on a slide's picture as the file holds it; nil when it opens nothing on the web.
    func outside(_ link: KnowledgeMapSlide.Link) -> KnowledgeMapSlide.Link? {
        var link = link
        link.url = text(link.url)
        return link.url.lowercased().hasPrefix("http") ? link : nil
    }

    /// `slide` with the web address of the source whose card it is.
    func sourced(_ slide: KnowledgeMapSlide) -> KnowledgeMapSlide {
        guard slide.source?.isEmpty == false, slide.ref.hasPrefix("source:") else { return slide }
        var slide = slide
        slide.sourceURL = address(ofSource: String(slide.ref.dropFirst("source:".count)))
        return slide
    }

    /// An app link or its web form, in a page, a script or JSON (where a slash
    /// may be written `\/`): what it names, its id and its query. A picture's
    /// address is no link.
    private static let pattern = try? NSRegularExpression(
        pattern: #"(?:foreverlm(?:-dev)?:(?:\\?/){2}|https:(?:\\?/){2}(?:www\.)?foreverlm\.com\\?/open\\?/)(?!image\b)([a-z][a-z-]*)\\?/([A-Za-z0-9_.%~:-]+)((?:\\?/[A-Za-z0-9_.%~:-]+)*(?:\?[^"'`<>\s\\)#]*)?(?:#[^"'`<>\s\\)]*)?)"#,
        options: [.caseInsensitive]
    )

    /// An address that ends no quotation or tag it is written in.
    private static func quoted(_ address: String) -> String {
        var out = address
        for (character, code) in [("\"", "%22"), ("'", "%27"), ("<", "%3C"), (">", "%3E"), ("`", "%60"), ("\\", "%5C"), (" ", "%20")] {
            out = out.replacingOccurrences(of: character, with: code)
        }
        return out
    }
}
