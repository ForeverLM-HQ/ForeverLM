import Foundation

/// What a Substack profile likes, as its public page shows it to anyone: the
/// "Likes" a reader gives articles and short posts.
///
/// Substack has no official way to ask. This is the address its own profile
/// page reads, which it can change or close at any time, and its terms do not
/// allow automatic reading. So it is off until someone names a profile (product
/// owner, 2027-01-01, asked with that on the table: "Import my likes
/// automatically"), no sign-in goes along, and it asks for no more than what
/// is new, a page at a time.
enum SubstackLikes {
    struct Like: Equatable, Sendable {
        let address: String
        let title: String
        let likedAt: Date
    }

    struct Page: Sendable {
        let likes: [Like]
        /// The oldest like on the page, also of a kind that is not imported.
        let oldest: Date?
        let nextCursor: String?
    }

    enum Failure: LocalizedError, Equatable {
        case noSuchProfile(String)
        case refused(Int)
        case changed

        var errorDescription: String? {
            switch self {
            case .noSuchProfile(let handle): return "Substack has no profile named @\(handle)."
            case .refused(let status): return "Substack did not answer (\(status))."
            case .changed: return "Substack changed how it shows likes, so they can't be read."
            }
        }
    }

    /// The first time, likes from this far back come in, as with a reading list.
    static let firstImportWindow: TimeInterval = 30 * 24 * 3600
    /// Twelve likes a page: a stop for a profile that likes without end.
    private static let maximumPages = 10

    /// A profile's handle from what was typed: the handle, with or without
    /// "@", or the profile's address. Nil when it is neither.
    static func handle(from typed: String) -> String? {
        var text = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        if let at = text.range(of: "substack.com/@") { text = String(text[at.upperBound...]) }
        if text.hasPrefix("@") { text.removeFirst() }
        text = String(text.prefix { $0 != "/" && $0 != "?" }).lowercased()
        guard !text.isEmpty, text.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") }) else { return nil }
        return text
    }

    /// The likes given after `since`, newest first.
    static func fetch(
        handle: String,
        since: Date,
        load: @Sendable (URL) async throws -> (Data, Int) = SubstackLikes.load
    ) async throws -> [Like] {
        guard let profileURL = URL(string: "https://substack.com/api/v1/user/\(handle)/public_profile") else {
            throw Failure.noSuchProfile(handle)
        }
        let (profile, status) = try await load(profileURL)
        if status == 404 { throw Failure.noSuchProfile(handle) }
        guard status == 200 else { throw Failure.refused(status) }
        guard let record = (try? JSONSerialization.jsonObject(with: profile)) as? [String: Any],
              let id = (record["id"] as? NSNumber)?.int64Value else { throw Failure.changed }

        var found: [Like] = []
        var cursor: String?
        for page in 0..<maximumPages {
            // Unhurried: this is a page made for a person to scroll.
            if page > 0 { try await Task.sleep(for: .seconds(2)) }
            var components = URLComponents(string: "https://substack.com/api/v1/reader/feed/profile/\(id)")
            components?.queryItems = [URLQueryItem(name: "types[]", value: "like")]
                + (cursor.map { [URLQueryItem(name: "cursor", value: $0)] } ?? [])
            guard let url = components?.url else { throw Failure.changed }
            let (data, status) = try await load(url)
            guard status == 200 else { throw Failure.refused(status) }
            let result = try parse(data)
            found += result.likes.filter { $0.likedAt > since }
            guard let oldest = result.oldest, oldest > since, let next = result.nextCursor else { break }
            cursor = next
        }
        return found
    }

    /// One page of the profile's likes. A like on a comment under an article is
    /// left out: it has no page of its own worth keeping.
    static func parse(_ data: Data) throws -> Page {
        guard let record = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let items = record["items"] as? [[String: Any]] else { throw Failure.changed }
        var likes: [Like] = []
        var oldest: Date?
        for item in items {
            guard let context = item["context"] as? [String: Any],
                  let kind = context["type"] as? String, kind.hasSuffix("_like"),
                  let likedAt = (context["timestamp"] as? String).flatMap(date) else { continue }
            oldest = min(oldest ?? likedAt, likedAt)
            if let post = item["post"] as? [String: Any], let address = post["canonical_url"] as? String,
               address.hasPrefix("https://") {
                likes.append(Like(address: address, title: post["title"] as? String ?? "", likedAt: likedAt))
            } else if let note = item["comment"] as? [String: Any], note["type"] as? String == "feed",
                      let id = (note["id"] as? NSNumber)?.int64Value,
                      let handle = note["handle"] as? String, !handle.isEmpty {
                likes.append(Like(
                    address: "https://substack.com/@\(handle)/note/c-\(id)",
                    title: SubstackNote.title(handle: handle, authorName: "", text: note["body"] as? String ?? ""),
                    likedAt: likedAt
                ))
            }
        }
        if !items.isEmpty, oldest == nil { throw Failure.changed }
        return Page(likes: likes, oldest: oldest, nextCursor: record["nextCursor"] as? String)
    }

    private static func date(_ text: String) -> Date? {
        (try? Date(text, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: true)))
            ?? (try? Date(text, strategy: .iso8601))
    }

    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.urlCredentialStorage = nil
        return URLSession(configuration: configuration)
    }()

    static func load(_ url: URL) async throws -> (Data, Int) {
        var request = URLRequest(url: url, timeoutInterval: 20)
        request.httpShouldHandleCookies = false
        request.setValue(SharedWebKit.desktopSafariUserAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let (data, response) = try await session.data(for: request)
        return (data, (response as? HTTPURLResponse)?.statusCode ?? 0)
    }
}
