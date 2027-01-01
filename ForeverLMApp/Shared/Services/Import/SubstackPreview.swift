import Foundation

/// What Substack shows of a post that has little or no article text: an
/// episode or video with a line under it, or a post for paying subscribers.
///
/// Such a page is whole as it is, so it is kept as the post's title, its
/// summary and the words it does show, and never reported as a page that could
/// not be read (product owner, 2027-01-01, of five paid episodes in red: "fix
/// this"). A subscriber signed in to Substack in ForeverLM gets the full text,
/// which then is long enough to be read as any article.
struct SubstackPreview: Equatable, Sendable {
    let title: String
    let summary: String
    let authorName: String?
    let publication: String?
    let isForSubscribers: Bool
    /// The paragraphs the page shows, still escaped as HTML, without tags.
    let paragraphs: [String]
    let permalink: String

    /// The post on `html`, or nil when the page is not one Substack served, or
    /// is not a post: a bot check and a "not found" page carry no such record.
    static func parse(html: String, url: String) -> SubstackPreview? {
        guard SubstackPublications.isServedBySubstack(html: html),
              let record = SubstackNote.records(in: html).first(where: {
                  $0["headline"] is String && $0["isAccessibleForFree"] != nil
              }),
              let title = text(record["headline"]) else { return nil }
        let authors = (record["author"] as? [[String: Any]]) ?? (record["author"] as? [String: Any]).map { [$0] } ?? []
        let names = authors.compactMap { text($0["name"]) }
        return SubstackPreview(
            title: title,
            // "Listen now (25 mins) | …" is the page's button, not the summary.
            summary: (text(record["description"]) ?? "").replacingOccurrences(
                of: #"^(Listen|Watch) now(\s*\([^)]*\))?(\s*\|\s*|$)"#, with: "", options: .regularExpression
            ),
            authorName: names.isEmpty ? nil : names.joined(separator: ", "),
            publication: text((record["publisher"] as? [String: Any])?["name"]),
            isForSubscribers: record["isAccessibleForFree"] as? Bool == false,
            paragraphs: shownParagraphs(in: html),
            permalink: text(record["url"]) ?? url
        )
    }

    /// One plain sentence on why there is no more, the last line of the text.
    var closingLine: String {
        guard isForSubscribers else { return "This is all the text on the post\u{2019}s page." }
        guard let publication else { return "The rest is for paid subscribers." }
        return "The rest is for paid subscribers of \(publication)."
    }

    /// The saved document. `SourceService` takes the source's text from it as
    /// from any page.
    var archiveHTML: String {
        var body = "<h1>\(title.htmlEscaped)</h1>\n"
        if let authorName { body += "<p><strong>\(authorName.htmlEscaped)</strong></p>\n" }
        if !summary.isEmpty { body += "<p>\(summary.htmlEscaped)</p>\n" }
        for paragraph in paragraphs where paragraph != summary.htmlEscaped { body += "<p>\(paragraph)</p>\n" }
        body += "<p><em>\(closingLine.htmlEscaped)</em></p>\n"
        body += "<p><a href=\"\(permalink.htmlEscaped)\">\(permalink.htmlEscaped)</a></p>\n"
        return """
        <!DOCTYPE html>
        <html><head><meta charset="utf-8"><title>\(title.htmlEscaped)</title></head>
        <body><article>\(body)</article></body></html>
        """
    }

    private static func text(_ value: Any?) -> String? {
        let trimmed = (value as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? nil : trimmed
    }

    /// The post's own paragraphs: what stands between the start of its text
    /// and the subscribe box or the end of the post.
    private static func shownParagraphs(in html: String) -> [String] {
        guard let start = html.range(of: #"class="available-content""#) else { return [] }
        var shown = html[start.upperBound...]
        for end in [#"data-testid="paywall""#, #"class="post-footer"#, "</article>", "<script"] {
            if let range = shown.range(of: end) { shown = shown[..<range.lowerBound] }
        }
        var found: [String] = []
        while let open = shown.range(of: #"<p(\s[^>]*)?>"#, options: .regularExpression),
              let close = shown.range(of: "</p>", range: open.upperBound..<shown.endIndex) {
            let words = shown[open.upperBound..<close.lowerBound]
                .replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if !words.isEmpty { found.append(words) }
            shown = shown[close.upperBound...]
        }
        return found
    }
}
