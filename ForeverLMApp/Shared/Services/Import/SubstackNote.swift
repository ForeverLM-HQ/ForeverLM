import Foundation

/// A short post on Substack (a note), read from its own page.
///
/// The page around a note is Substack's feed: the note's words come twice, cut
/// short the first time, and run on into a preview of whatever it links to. The
/// page also describes the note once, whole, in the schema.org record it
/// publishes for search engines, and that is what is kept.
struct SubstackNote: Equatable, Sendable {
    let authorName: String
    let handle: String
    let text: String
    let publishedAt: Date?
    /// The picture the page shows for the note's own image or the post it
    /// shares; nil when the note has neither.
    let imageURL: String?
    let permalink: String

    /// The note at `url`, from the page already fetched or else from the page
    /// as Substack shows it to anyone: to someone signed in, Substack sends a
    /// page its scripts fill, without the record. Nil when `url` is no note.
    static func read(html: String, url: String) async -> SubstackNote? {
        guard SubstackPublications.isNote(url) else { return nil }
        if let note = parse(html: html, url: url) { return note }
        guard let address = URL(string: url),
              let page = await SubstackAppLink.signedOutPageHTML(address) else { return nil }
        return parse(html: page, url: url)
    }

    /// The note on `html`, or nil when the page carries no such record.
    static func parse(html: String, url: String) -> SubstackNote? {
        for record in records(in: html) where record["@type"] as? String == "SocialMediaPosting" {
            guard let text = (record["text"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
                  let author = record["author"] as? [String: Any],
                  let name = (author["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !name.isEmpty else { continue }
            let image = imageURL(in: html)
            guard !text.isEmpty || image != nil else { continue }
            return SubstackNote(
                authorName: name,
                handle: author["alternateName"] as? String ?? "",
                text: text,
                publishedAt: (record["datePublished"] as? String).flatMap { ISO8601DateFormatter().date(from: $0) },
                imageURL: image,
                permalink: record["url"] as? String ?? url
            )
        }
        return nil
    }

    /// Named as an X post is: who wrote it and how it opens.
    var sourceTitle: String { Self.title(handle: handle, authorName: authorName, text: text) }

    static func title(handle: String, authorName: String, text: String) -> String {
        let flattened = text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        let opening = flattened.count > 80 ? String(flattened.prefix(80)) + "…" : flattened
        let label = handle.isEmpty ? authorName : "@\(handle)"
        return opening.isEmpty ? label : "\(label): \(opening)"
    }

    /// The saved document. `SourceService` takes the source's text, title and
    /// author from it as from any page, so the Mac's reader, the phone, search
    /// and the assistant read the same words.
    var archiveHTML: String {
        var byline = handle.isEmpty ? authorName : "\(authorName) (@\(handle))"
        if let publishedAt { byline += " · \(Self.dateFormatter.string(from: publishedAt))" }
        var body = "<h1>\(sourceTitle.htmlEscaped)</h1>\n<p><strong>\(byline.htmlEscaped)</strong></p>\n"
        for line in text.components(separatedBy: "\n") {
            let paragraph = line.trimmingCharacters(in: .whitespaces)
            if !paragraph.isEmpty { body += "<p>\(Self.linked(paragraph))</p>\n" }
        }
        if let imageURL { body += "<figure><img src=\"\(imageURL.htmlEscaped)\" alt=\"\"></figure>\n" }
        body += "<p><a href=\"\(permalink.htmlEscaped)\">\(permalink.htmlEscaped)</a></p>\n"
        return """
        <!DOCTYPE html>
        <html><head><meta charset="utf-8"><title>\(sourceTitle.htmlEscaped)</title>\
        <meta name="author" content="\(authorName.htmlEscaped)"></head>
        <body><article>\(body)</article></body></html>
        """
    }

    /// A paragraph with its web addresses as links.
    private static func linked(_ paragraph: String) -> String {
        var result = ""
        var rest = paragraph[...]
        while let match = rest.range(of: #"https?://[^\s<>"]*[^\s<>".,;:!?)\]]"#, options: .regularExpression) {
            let address = String(rest[match]).htmlEscaped
            result += String(rest[..<match.lowerBound]).htmlEscaped + "<a href=\"\(address)\">\(address)</a>"
            rest = rest[match.upperBound...]
        }
        return result + String(rest).htmlEscaped
    }

    /// The schema.org records a page publishes for search engines.
    static func records(in html: String) -> [[String: Any]] {
        var found: [[String: Any]] = []
        var rest = html[...]
        while let open = rest.range(of: #"<script[^>]*application/ld\+json[^>]*>"#, options: .regularExpression),
              let close = rest.range(of: "</script>", range: open.upperBound..<rest.endIndex) {
            let data = Data(rest[open.upperBound..<close.lowerBound].utf8)
            if let record = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] { found.append(record) }
            rest = rest[close.upperBound...]
        }
        return found
    }

    /// The page's preview picture, when it shows the note's own image or what
    /// the note shares. For a note that is only words Substack puts the
    /// author's portrait there, which is no part of the note.
    private static func imageURL(in html: String) -> String? {
        guard let tag = html.range(of: #"<meta[^>]*property="og:image"[^>]*>"#, options: .regularExpression),
              let value = html[tag].range(of: #"content="[^"]+""#, options: .regularExpression) else { return nil }
        let address = html[value].dropFirst(9).dropLast().replacingOccurrences(of: "&amp;", with: "&")
        if address.contains("attachmentsOnly") { return address }
        guard let file = address.components(separatedBy: "%2F").last, file.count > 20 else { return nil }
        // Named as one of the note's pictures in the page's data.
        let pattern = #"imageUrl[\\]*":\s*[\\]*"[^"\\]*"# + NSRegularExpression.escapedPattern(for: file)
        return html.range(of: pattern, options: .regularExpression) == nil ? nil : address
    }

    private static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        // The text syncs, so it reads the same on every device.
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "MMM d, yyyy 'at' HH:mm 'UTC'"
        return formatter
    }()
}
