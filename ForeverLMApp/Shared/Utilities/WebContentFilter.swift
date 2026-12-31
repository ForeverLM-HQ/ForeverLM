import Foundation

/// Which web pages ForeverLM shows. Every web view that can show another
/// site's page asks `answer(for:)` before a page loads, whoever opened it:
/// the learner, a page's own script, a redirect or a chat.
///
/// Two rules, always on:
/// - A site is shown when Cloudflare's filtered DNS (1.1.1.1 for Families)
///   answers for its name. The lookup carries the site's name and nothing
///   else of the address.
/// - A search runs with the engine's own strict setting, put in its address.
///   Engines that take no such setting from an address don't open.
enum WebContentFilter {
    enum Answer: Equatable, Sendable {
        case allow
        /// The same page at the address that carries the strict setting.
        case load(URL)
        /// Not shown; the text says so to the learner.
        case refuse(String)
    }

    static let refusedPage = "ForeverLM's web filter doesn't show this page."
    static let refusedSearch = "ForeverLM can't set a filter on this search engine. Search from the address bar instead."

    /// Whether a load error is this filter's: trying the page again gives the
    /// same answer.
    static func isRefusal(_ message: String) -> Bool {
        message == refusedPage || message == refusedSearch
    }

    static func answer(for url: URL) async -> Answer {
        let search = searchAnswer(for: url)
        if case .refuse = search { return search }
        for host in hosts(in: url) where !isTrusted(host) {
            if await SiteLookup.shared.isFiltered(host) { return .refuse(refusedPage) }
        }
        return search
    }

    /// For a page a web view would not leave for a search: whether to show it.
    static func allows(_ url: URL) async -> Bool {
        if case .refuse = await answer(for: url) { return false }
        return true
    }

    // MARK: Searches

    /// The address with the engine's strict setting, or the address as it is.
    static func filteredSearch(_ url: URL) -> URL {
        if case .load(let filtered) = searchAnswer(for: url) { return filtered }
        return url
    }

    static func searchAnswer(for url: URL) -> Answer {
        guard url.scheme?.lowercased().hasPrefix("http") == true, let host = normalized(url.host) else { return .allow }
        if enginesWithoutSetting.contains(withoutPrefix(host)) { return .refuse(refusedSearch) }
        let path = url.path.lowercased()
        let setting: URLQueryItem
        if isGoogleSearchHost(host), path.hasPrefix("/search") {
            setting = URLQueryItem(name: "safe", value: "active")
        } else if isHost(host, in: "bing.com"), path.contains("search") || path.hasPrefix("/images") || path.hasPrefix("/videos") {
            setting = URLQueryItem(name: "adlt", value: "strict")
        } else if isHost(host, in: "duckduckgo.com"), url.query?.isEmpty == false {
            setting = URLQueryItem(name: "kp", value: "1")
        } else {
            return .allow
        }
        guard var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return .refuse(refusedSearch) }
        // The encoded items, so the learner's words stay exactly as typed.
        var items = components.percentEncodedQueryItems ?? []
        let present = items.filter { $0.name.lowercased() == setting.name }
        if present.count == 1, present[0] == setting { return .allow }
        items.removeAll { $0.name.lowercased() == setting.name }
        items.append(setting)
        components.percentEncodedQueryItems = items
        return components.url.map(Answer.load) ?? .refuse(refusedSearch)
    }

    /// Search pages that take no strict setting from their address, named
    /// without `www.` or `m.`.
    private static let enginesWithoutSetting: Set<String> = [
        "html.duckduckgo.com", "lite.duckduckgo.com", "cn.bing.com",
        "yandex.com", "yandex.ru", "ya.ru", "search.brave.com", "search.yahoo.com", "search.aol.com",
        "startpage.com", "qwant.com", "baidu.com", "image.baidu.com", "ecosia.org",
        "yep.com", "mojeek.com", "presearch.com",
    ]

    /// `google.com`, `www.google.nl`, `images.google.co.uk`; never
    /// `scholar.google.com` or another of Google's own products.
    private static func isGoogleSearchHost(_ host: String) -> Bool {
        host.range(
            of: #"^((www|images|ipv4|wap)\.)?google\.(com|[a-z]{2}|cat|com?\.[a-z]{2})$"#,
            options: .regularExpression
        ) != nil
    }

    // MARK: Sites

    /// The sites whose content an address shows: its own, and the one behind
    /// a translated or an archived copy.
    static func hosts(in url: URL) -> [String] {
        guard let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https",
              let host = normalized(url.host), isPublicName(host) else { return [] }
        var hosts = [host]
        var inner: String?
        if host.hasSuffix(".translate.goog") {
            // `www-example-com.translate.goog`; a hyphen of the name's own is doubled.
            inner = host.dropLast(".translate.goog".count)
                .replacingOccurrences(of: "--", with: "\u{0}")
                .replacingOccurrences(of: "-", with: ".")
                .replacingOccurrences(of: "\u{0}", with: "-")
        } else if host.hasPrefix("translate.google.") {
            inner = URLComponents(url: url, resolvingAgainstBaseURL: false)?
                .queryItems?.first { $0.name == "u" }?.value.flatMap(hostName(inAddress:))
        } else if host == "web.archive.org" {
            // `/web/20200101000000/https://example.com/page`
            let parts = url.path.split(separator: "/", maxSplits: 2)
            if parts.count == 3, parts[0] == "web" { inner = hostName(inAddress: String(parts[2])) }
        }
        if let inner = normalized(inner), isPublicName(inner) { hosts.append(inner) }
        return hosts
    }

    private static func hostName(inAddress address: String) -> String? {
        let bare = address.replacingOccurrences(of: #"^https?:/+"#, with: "", options: [.regularExpression, .caseInsensitive])
        return URL(string: "https://" + bare)?.host
    }

    private static func normalized(_ host: String?) -> String? {
        guard var host = host?.lowercased() else { return nil }
        while host.hasSuffix(".") { host.removeLast() }
        return host.isEmpty ? nil : host
    }

    private static func withoutPrefix(_ host: String) -> String {
        for prefix in ["www.", "m."] where host.hasPrefix(prefix) { return String(host.dropFirst(prefix.count)) }
        return host
    }

    private static func isHost(_ host: String, in domain: String) -> Bool {
        host == domain || host.hasSuffix("." + domain)
    }

    /// A name public DNS can know: not this Mac, a device on the network, or
    /// a bare IP address.
    private static func isPublicName(_ host: String) -> Bool {
        guard host.contains("."), !host.contains(":"), !host.hasSuffix(".local"), !host.hasSuffix(".localhost") else { return false }
        return host.range(of: #"^[0-9.]+$"#, options: .regularExpression) == nil
    }

    /// Research, reference and the services ForeverLM works with. They open
    /// without a lookup, so no wrong classification can keep a paper away.
    static func isTrusted(_ host: String) -> Bool {
        trustedDomains.contains { isHost(host, in: $0) }
    }

    private static let trustedDomains = [
        "edu", "gov", "ac.uk", "nhs.uk", "who.int", "europa.eu",
        "doi.org", "crossref.org", "arxiv.org", "biorxiv.org", "medrxiv.org", "europepmc.org",
        "nature.com", "science.org", "cell.com", "sciencedirect.com", "elsevier.com", "springer.com",
        "wiley.com", "tandfonline.com", "sagepub.com", "oup.com", "bmj.com", "nejm.org", "thelancet.com",
        "jamanetwork.com", "plos.org", "pnas.org", "frontiersin.org", "mdpi.com", "biomedcentral.com",
        "elifesciences.org", "acs.org", "rsc.org", "cshlp.org", "physiology.org", "ahajournals.org",
        "jstor.org", "researchgate.net", "semanticscholar.org", "wikipedia.org",
        "google.com", "github.com", "apple.com", "openai.com", "chatgpt.com", "claude.ai", "anthropic.com",
        "foreverlm.com",
    ]

    // MARK: Lookup

    /// What a filtered DNS answer says of a name: true when the filter holds
    /// it back, false when it answers, nil when there is no answer to read.
    static func isFiltered(dnsAnswer data: Data) -> Bool? {
        struct Reply: Decodable {
            struct Record: Decodable {
                let type: Int
                let data: String
            }
            let Status: Int
            let Answer: [Record]?
        }
        guard let reply = try? JSONDecoder().decode(Reply.self, from: data) else { return nil }
        let addresses = (reply.Answer ?? []).filter { $0.type == 1 }.map(\.data)
        // Cloudflare answers 0.0.0.0 for a name it filters.
        return !addresses.isEmpty && addresses.allSatisfy { $0 == "0.0.0.0" }
    }

    /// Looks a site's name up once per launch.
    private actor SiteLookup {
        static let shared = SiteLookup()

        private var known: [String: Bool] = [:]
        private var running: [String: Task<Bool?, Never>] = [:]
        private let session: URLSession = {
            let configuration = URLSessionConfiguration.ephemeral
            configuration.timeoutIntervalForRequest = 3
            configuration.timeoutIntervalForResource = 3
            configuration.httpShouldSetCookies = false
            return URLSession(configuration: configuration)
        }()

        /// A lookup that fails (no connection, a network that refuses it)
        /// shows the page and is asked again next time: the filter must not
        /// take the whole web away with it.
        func isFiltered(_ host: String) async -> Bool {
            if let answer = known[host] { return answer }
            let task: Task<Bool?, Never>
            if let current = running[host] {
                task = current
            } else {
                let session = session
                task = Task { await Self.lookUp(host, session: session) }
                running[host] = task
            }
            let answer = await task.value
            running[host] = nil
            guard let answer else { return false }
            if known.count >= 5_000 { known.removeAll() }
            known[host] = answer
            return answer
        }

        private static func lookUp(_ host: String, session: URLSession) async -> Bool? {
            var components = URLComponents(string: "https://family.cloudflare-dns.com/dns-query")
            components?.queryItems = [URLQueryItem(name: "name", value: host), URLQueryItem(name: "type", value: "A")]
            guard let url = components?.url else { return nil }
            var request = URLRequest(url: url)
            request.setValue("application/dns-json", forHTTPHeaderField: "Accept")
            guard let (data, response) = try? await session.data(for: request),
                  (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
            return WebContentFilter.isFiltered(dnsAnswer: data)
        }
    }
}
