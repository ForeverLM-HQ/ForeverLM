import Foundation

/// Which web pages are Substack's, so they are listed under Substack and not
/// among the other articles (product owner, 2027-01-01: "make substack a
/// first-class citizen … similar to X").
///
/// A Substack page stays stored as an article: it is read, summarized and
/// synced as one, and every older build still shows it. Only where it is listed
/// follows from its address. `substack.com` and its subdomains say so
/// themselves. A publication on a domain of its own does not, so the Mac asks
/// each such site once (`StudioViewModel.learnSubstackPublications`) and keeps
/// the answer in a synced setting the iPhone reads too.
enum SubstackPublications {
    private static let lock = AppLock()
    nonisolated(unsafe) private static var ownDomains: Set<String> = []

    /// The publications' own domains known so far, without `www.`.
    static var knownDomains: Set<String> {
        lock.lock()
        defer { lock.unlock() }
        return ownDomains
    }

    /// Replaces the known domains. True when that changed them, so the lists
    /// that were sorted by the old ones are sorted again.
    @discardableResult
    static func setKnownDomains(_ domains: some Sequence<String>) -> Bool {
        let next = Set(domains.map { bare($0.lowercased()) }.filter { !$0.isEmpty })
        lock.lock()
        defer { lock.unlock() }
        guard next != ownDomains else { return false }
        ownDomains = next
        return true
    }

    /// Whether a source is listed under Substack: a web page on Substack or on
    /// a publication's own domain. A paper, a podcast or a video keeps its own
    /// list wherever it was published.
    static func lists(sourceType: String, url: String) -> Bool {
        switch sourceType {
        case "article", "manual", "unclassified": return isSubstackAddress(url)
        default: return false
        }
    }

    static func isSubstackAddress(_ address: String) -> Bool {
        guard let host = host(of: address) else { return false }
        if host == "substack.com" || host.hasSuffix(".substack.com") { return true }
        return knownDomains.contains(host)
    }

    /// Whether `address` is a short post (Substack calls them notes):
    /// `substack.com/@<handle>/note/c-<id>`.
    static func isNote(_ address: String) -> Bool {
        guard host(of: address) == "substack.com",
              let parts = URLComponents(string: address)?.path.split(separator: "/"),
              parts.count >= 3, parts[0].hasPrefix("@"), parts[1] == "note" else { return false }
        return parts[2].hasPrefix("c-") && parts[2].dropFirst(2).allSatisfy(\.isNumber) && parts[2].count > 2
    }

    /// An address on Substack without what follows the page's path. Substack
    /// names a post by its path alone; the rest says who shared it.
    static func pageAddress(_ address: String) -> String {
        guard let host = host(of: address), let scheme = address.range(of: "://") else { return address }
        let rest = address[scheme.upperBound...].prefix { $0 != "?" && $0 != "#" }
        let path = rest.firstIndex(of: "/").map { String(rest[$0...]) } ?? ""
        return host + (path.hasSuffix("/") ? String(path.dropLast()) : path)
    }

    /// The domain to ask about, for an article that could be on a publication's
    /// own domain: every Substack article's path is `/p/<slug>`. Nil when the
    /// address already says what it is, or cannot be one.
    static func undecidedDomain(of address: String) -> String? {
        guard !isSubstackAddress(address), let host = host(of: address),
              let parts = URLComponents(string: address)?.path.split(separator: "/"),
              parts.count == 2, parts[0] == "p" else { return nil }
        return host
    }

    /// Whether a page was served by Substack: it loads Substack's own program
    /// and the data that program starts from. A page that only embeds or links
    /// to a Substack post has neither.
    static func isServedBySubstack(html: String) -> Bool {
        html.contains("substackcdn.com/bundle") && html.contains("window._preloads")
    }

    /// The host of a web address in lower case, without `www.`. Read off the
    /// text: every row of the library is asked on each redraw of a list, and
    /// parsing each address as a URL costs far more.
    static func host(of address: String) -> String? {
        guard let scheme = address.range(of: "://"),
              address[..<scheme.lowerBound].lowercased().hasPrefix("http") else { return nil }
        let rest = address[scheme.upperBound...]
        let end = rest.firstIndex { $0 == "/" || $0 == "?" || $0 == "#" || $0 == ":" } ?? rest.endIndex
        let host = bare(rest[..<end].lowercased())
        return host.isEmpty ? nil : host
    }

    private static func bare(_ host: String) -> String {
        host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }
}
