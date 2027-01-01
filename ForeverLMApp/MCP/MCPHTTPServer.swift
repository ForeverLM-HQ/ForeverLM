import Foundation
import Network
import OSLog

#if os(macOS)
import AppKit

// MARK: - HTTP Types

struct HTTPRequest {
    let method: String
    let path: String
    let queryString: String
    let headers: [String: String]
    let body: Data

    var queryParams: [String: String] {
        guard !queryString.isEmpty else { return [:] }
        var result: [String: String] = [:]
        for pair in queryString.split(separator: "&") {
            let parts = pair.split(separator: "=", maxSplits: 1)
            if parts.count == 2 {
                let key = decodeFormURLComponent(String(parts[0]))
                let val = decodeFormURLComponent(String(parts[1]))
                result[key] = val
            }
        }
        return result
    }

    var bodyJSON: [String: Any]? {
        try? JSONSerialization.jsonObject(with: body) as? [String: Any]
    }
}

/// Decode an `application/x-www-form-urlencoded` component. OAuth clients such
/// as ChatGPT encode spaces in multi-value scope parameters as `+`; Foundation's
/// `removingPercentEncoding` deliberately leaves those plus signs untouched.
/// Replace raw plus signs before percent-decoding so `%2B` remains a literal `+`.
func decodeFormURLComponent(_ rawValue: String) -> String {
    let plusDecoded = rawValue.replacingOccurrences(of: "+", with: " ")
    return plusDecoded.removingPercentEncoding ?? plusDecoded
}

struct HTTPResponse {
    let status: Int
    let statusText: String
    var headers: [String: String]
    let body: Data

    static func json(_ value: Any, status: Int = 200) -> HTTPResponse {
        // .fragmentsAllowed: a scalar top-level value would otherwise make
        // JSONSerialization throw an ObjC exception that `try?` cannot catch.
        let data = (try? JSONSerialization.data(withJSONObject: value, options: [.sortedKeys, .fragmentsAllowed])) ?? Data()
        return HTTPResponse(
            status: status,
            statusText: statusText(for: status),
            headers: ["Content-Type": "application/json"],
            body: data
        )
    }

    static func text(_ text: String, status: Int = 200) -> HTTPResponse {
        HTTPResponse(
            status: status,
            statusText: statusText(for: status),
            headers: ["Content-Type": "text/plain"],
            body: Data(text.utf8)
        )
    }

    static func redirect(_ url: String) -> HTTPResponse {
        HTTPResponse(
            status: 302,
            statusText: "Found",
            headers: ["Location": url],
            body: Data()
        )
    }

    static func statusText(for code: Int) -> String {
        switch code {
        case 200: return "OK"
        case 201: return "Created"
        case 202: return "Accepted"
        case 204: return "No Content"
        case 206: return "Partial Content"
        case 301: return "Moved Permanently"
        case 302: return "Found"
        case 400: return "Bad Request"
        case 401: return "Unauthorized"
        case 403: return "Forbidden"
        case 404: return "Not Found"
        case 405: return "Method Not Allowed"
        case 413: return "Payload Too Large"
        case 421: return "Misdirected Request"
        case 429: return "Too Many Requests"
        case 431: return "Request Header Fields Too Large"
        case 500: return "Internal Server Error"
        case 503: return "Service Unavailable"
        default: return "Unknown"
        }
    }
}

// MARK: - Route Handler

typealias RouteHandler = @Sendable (HTTPRequest) async -> HTTPResponse

// MARK: - Loopback listening

extension NWParameters {
    /// TCP for a listener only programs on this Mac can reach. It binds
    /// 127.0.0.1, so it opens no port on Wi-Fi or any other network, and the
    /// one way in from outside stays the relay's outbound tunnel. Every
    /// `NWListener` in the app is built on it (`LoopbackListenerTests`).
    ///
    /// `acceptLocalOnly` alone is not this: it admits every peer on the local
    /// link and leaves the port open on all interfaces, which is how the
    /// sign-in callback listeners answered on the Wi-Fi address until
    /// 2026-11-11. `.any` takes a free port, which the listener reports once
    /// it is ready.
    static func loopbackTCP(port: NWEndpoint.Port = .any) -> NWParameters {
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host: .ipv4(.loopback), port: port)
        return parameters
    }
}

// MARK: - HTTP Server

final class MCPHTTPServer: @unchecked Sendable {
    /// Loopback port for personal-URL discovery
    /// (`MCPServerLauncher.startLoopbackListener`): local plugins ask it for
    /// `/mcp-url`.
    static let loopbackPort = ForeverLMRuntimeIdentity.mcpLoopbackPort

    private var listener: NWListener?
    private var routes: [(method: String, pathPrefix: String, handler: RouteHandler)] = []
    private let logger = Logger(subsystem: "ForeverLM", category: "MCPHTTPServer")
    private let queue = DispatchQueue(
        label: "\(ForeverLMRuntimeIdentity.keychainService).mcp-http",
        attributes: .concurrent
    )

    /// Hard ceilings so a malicious/broken client can't exhaust memory by never
    /// terminating the header block or by declaring an enormous Content-Length.
    private let maxHeaderBytes = 64 * 1024
    private let maxBodyBytes = 8 * 1024 * 1024 // 8 MB

    /// Register a route. Use "*" for method to match any method.
    func route(_ method: String, _ pathPrefix: String, handler: @escaping RouteHandler) {
        routes.append((method: method, pathPrefix: pathPrefix, handler: handler))
    }

    func start(port: UInt16 = ForeverLMRuntimeIdentity.mcpLoopbackPort) throws {
        let l = try NWListener(using: .loopbackTCP(port: NWEndpoint.Port(rawValue: port)!))
        l.newConnectionHandler = { [weak self] conn in
            self?.handleConnection(conn)
        }
        l.stateUpdateHandler = { [weak self] state in
            switch state {
            case .ready:
                self?.logger.info("HTTP server listening on 127.0.0.1:\(port)")
            case .failed(let error):
                self?.logger.error("Listener failed: \(error.localizedDescription)")
            default:
                break
            }
        }
        l.start(queue: queue)
        listener = l
    }

    func stop() {
        listener?.cancel()
        listener = nil
    }

    // MARK: - Connection Handling

    private func handleConnection(_ connection: NWConnection) {
        connection.start(queue: queue)
        receiveRequest(connection, buffer: Data())
    }

    private func receiveRequest(_ connection: NWConnection, buffer: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 1_048_576) { [weak self] data, _, isComplete, error in
            guard let self else { connection.cancel(); return }

            if let error {
                self.logger.debug("Connection receive error: \(error.localizedDescription)")
                connection.cancel()
                return
            }

            guard let data, !data.isEmpty else {
                if isComplete { connection.cancel() }
                return
            }

            let accumulated = buffer + data
            let bytes = [UInt8](accumulated)

            // Look for end of headers (\r\n\r\n)
            guard let headerEndIndex = self.findHeaderEnd(bytes) else {
                // Cap unterminated header accumulation so a client that never sends
                // \r\n\r\n can't grow the buffer without bound.
                if accumulated.count > self.maxHeaderBytes {
                    self.send(connection, .text("Request Header Fields Too Large", status: 431))
                    connection.cancel()
                    return
                }
                // Need more data for headers
                self.receiveRequest(connection, buffer: accumulated)
                return
            }

            if headerEndIndex > self.maxHeaderBytes {
                self.send(connection, .text("Request Header Fields Too Large", status: 431))
                connection.cancel()
                return
            }

            let headerData = accumulated[..<headerEndIndex]
            let bodyStart = headerEndIndex + 4 // skip \r\n\r\n

            guard let headerStr = String(data: headerData, encoding: .utf8) else {
                connection.cancel()
                return
            }

            let contentLength = self.parseContentLength(headerStr)
            if contentLength < 0 {
                self.send(connection, .text("Bad Request", status: 400))
                connection.cancel()
                return
            }
            // Reject an oversized declared body before buffering it (memory-exhaustion DoS).
            if contentLength > self.maxBodyBytes {
                self.send(connection, .text("Payload Too Large", status: 413))
                connection.cancel()
                return
            }
            let bodyAvailable = accumulated.count - bodyStart

            if bodyAvailable < contentLength {
                // Need more body data
                self.receiveRequest(connection, buffer: accumulated)
                return
            }

            // Full request received
            let bodyData = accumulated[bodyStart..<(bodyStart + contentLength)]

            guard let request = self.parseRequest(headerStr, body: Data(bodyData)) else {
                self.send(connection, .text("Bad Request", status: 400))
                return
            }

            // A client is waiting on every request, so it outranks the app's
            // maintenance on the storage actor's priority-ordered queue.
            Task(priority: .userInitiated) {
                let response = await self.dispatch(request)
                self.send(connection, response)
                // Support keep-alive: receive next request
                let remaining = accumulated[(bodyStart + contentLength)...]
                self.receiveRequest(connection, buffer: Data(remaining))
            }
        }
    }

    private func findHeaderEnd(_ bytes: [UInt8]) -> Int? {
        guard bytes.count >= 4 else { return nil }
        for i in 0...(bytes.count - 4) {
            if bytes[i] == 0x0D && bytes[i+1] == 0x0A && bytes[i+2] == 0x0D && bytes[i+3] == 0x0A {
                return i
            }
        }
        return nil
    }

    private func parseContentLength(_ headers: String) -> Int {
        for line in headers.components(separatedBy: "\r\n") {
            let lower = line.lowercased()
            if lower.hasPrefix("content-length:") {
                let value = line.dropFirst("content-length:".count).trimmingCharacters(in: .whitespaces)
                // A present-but-unparseable Content-Length is a protocol error, not "0".
                return Int(value) ?? -1
            }
        }
        return 0
    }

    private func parseRequest(_ headerStr: String, body: Data) -> HTTPRequest? {
        let lines = headerStr.components(separatedBy: "\r\n")
        guard let requestLine = lines.first else { return nil }
        let parts = requestLine.split(separator: " ", maxSplits: 2)
        guard parts.count >= 2 else { return nil }

        let method = String(parts[0])
        let fullPath = String(parts[1])

        let (path, query): (String, String)
        if let qIndex = fullPath.firstIndex(of: "?") {
            path = String(fullPath[..<qIndex])
            query = String(fullPath[fullPath.index(after: qIndex)...])
        } else {
            path = fullPath
            query = ""
        }

        var headers: [String: String] = [:]
        for line in lines.dropFirst() {
            if let colonIndex = line.firstIndex(of: ":") {
                let key = line[..<colonIndex].trimmingCharacters(in: .whitespaces).lowercased()
                let value = line[line.index(after: colonIndex)...].trimmingCharacters(in: .whitespaces)
                headers[key] = value
            }
        }

        return HTTPRequest(method: method, path: path, queryString: query, headers: headers, body: body)
    }

    private func dispatch(_ request: HTTPRequest) async -> HTTPResponse {
        // Find matching route (first match wins)
        for route in routes {
            if (route.method == "*" || route.method == request.method) &&
               request.path.hasPrefix(route.pathPrefix) {
                return await route.handler(request)
            }
        }
        return .json(["error": "Not found"], status: 404)
    }

    private func send(_ connection: NWConnection, _ response: HTTPResponse) {
        var header = "HTTP/1.1 \(response.status) \(response.statusText)\r\n"
        var allHeaders = response.headers
        allHeaders["Content-Length"] = "\(response.body.count)"
        allHeaders["Connection"] = "keep-alive"
        if allHeaders["Access-Control-Allow-Origin"] == nil {
            allHeaders["Access-Control-Allow-Origin"] = "*"
        }
        for (key, value) in allHeaders {
            // Strip control characters (CR/LF included) from both name and value so a
            // tainted header value can't inject extra headers or split the response.
            header += "\(sanitizedHeaderField(key)): \(sanitizedHeaderField(value))\r\n"
        }
        header += "\r\n"

        let responseData = Data(header.utf8) + response.body
        connection.send(content: responseData, completion: .contentProcessed { _ in })
    }

    /// Remove control characters (including CR and LF) from an outgoing header
    /// field name or value to prevent response-splitting / header-injection.
    private func sanitizedHeaderField(_ value: String) -> String {
        String(value.unicodeScalars.filter { scalar in
            scalar.value >= 0x20 && scalar.value != 0x7F
        })
    }
}

// MARK: - Library sites on this Mac

/// Serves the sites kept in the library at
/// `http://127.0.0.1:<LocalSiteWebAddress.port>/<site-id>/…`, live from the
/// library's files, so a site opens in any browser on this Mac — the in-app
/// browser of Codex or ChatGPT included — with no copy of its own. Its own
/// listener and port, apart from the MCP loopback (`/mcp-url`), so a page has
/// nothing else at its origin; every page is served under the sandbox policy
/// the app's `foreverlm-site://` pages get (scripts in an opaque origin). GET
/// and HEAD only, and only for a request whose `Host` is this Mac's loopback.
@MainActor
final class LocalSiteHTTPServer {
    static let shared = LocalSiteHTTPServer()

    private var server: MCPHTTPServer?
    private let logger = Logger(subsystem: "ForeverLM", category: "LocalSiteHTTPServer")

    /// Starts the listener once; a port already in use is logged, and the
    /// sites still open in the app.
    func start() {
        guard server == nil else { return }
        let port = LocalSiteWebAddress.port
        let contentRoot = URL(fileURLWithPath: StorageService.libraryRootPath, isDirectory: true)
        let http = MCPHTTPServer()
        http.route("*", "/") { request in
            if let link = AppLinkHandoff.link(for: request, port: port) {
                return await AppLinkHandoff.open(link)
            }
            let answer = Self.response(to: request, port: port, contentRoot: contentRoot)
            return await Self.captioned(answer, for: request)
        }
        do {
            try http.start(port: port)
            server = http
        } catch {
            logger.warning("Library site listener failed to start on \(port): \(error.localizedDescription)")
        }
    }

    nonisolated static func response(to request: HTTPRequest, port: UInt16, contentRoot: URL) -> HTTPResponse {
        guard LocalSiteWebAddress.isLoopbackHost(request.headers["host"], port: port) else {
            return page("This address only answers on this Mac.", status: 421)
        }
        guard request.method == "GET" || request.method == "HEAD" else {
            var refused = page("A library site is read with GET.", status: 405)
            refused.headers["Allow"] = "GET, HEAD"
            return refused
        }
        let segments = request.path.split(separator: "/", omittingEmptySubsequences: true)
        // `/<id>` without its slash: the page's relative links need the folder.
        if segments.count == 1, !request.path.hasSuffix("/") {
            var moved = page("", status: 301)
            let query = request.queryString.isEmpty ? "" : "?\(request.queryString)"
            moved.headers["Location"] = "/\(segments[0].lowercased())/\(query)"
            return moved
        }
        guard let address = LocalSiteWebAddress.libraryURL(forPath: request.path, query: request.queryString) else {
            return page("Name a site: copy its link from the site's menu in ForeverLM.", status: 404)
        }
        var urlRequest = URLRequest(url: address)
        if let range = request.headers["range"] { urlRequest.setValue(range, forHTTPHeaderField: "Range") }
        let answer = LocalSiteServing.answer(
            for: urlRequest,
            missingPage: "This site has no such page on this Mac. A site saved on another device arrives with iCloud sync.",
            slideSources: SlideSourcesStyle(stored: Preferences.value(Prefs.Readers.slideSources))
        ) { artifactID in
            // `LocalSiteSchemeHandler.siteDirectory`, which is main-actor bound.
            contentRoot
                .appendingPathComponent("Artifacts", isDirectory: true)
                .appendingPathComponent(artifactID, isDirectory: true)
                .appendingPathComponent(KnowledgeStore.localSiteFolderName, isDirectory: true)
        }
        let http = answer.response as? HTTPURLResponse
        var headers: [String: String] = [:]
        for (key, value) in http?.allHeaderFields ?? [:] {
            if let key = key as? String, let value = value as? String, key.lowercased() != "content-length" {
                headers[key] = value
            }
        }
        headers["Referrer-Policy"] = "no-referrer"
        let status = http?.statusCode ?? 200
        return HTTPResponse(
            status: status,
            statusText: HTTPResponse.statusText(for: status),
            headers: headers,
            body: request.method == "HEAD" ? Data() : answer.body
        )
    }

    /// A concept card's own page with what ForeverLM shows around the card
    /// (`ConceptCardCaption`): its words, its sources and the cards beside
    /// it, so the card is not a bare picture in another app's browser. Every
    /// other answer is returned as it is: a card's other files, a site that
    /// is not a card, a part of a page (`Range`), and a request with
    /// `bare=1`.
    nonisolated static func captioned(_ answer: HTTPResponse, for request: HTTPRequest) async -> HTTPResponse {
        guard answer.status == 200, request.method == "GET", request.headers["range"] == nil,
              answer.headers.contains(where: { $0.key.lowercased() == "content-type" && $0.value.lowercased().hasPrefix("text/html") }),
              !ConceptCardCaption.asksForBarePage(query: request.queryString),
              let cardID = ConceptCardCaption.cardID(forEntryPath: request.path),
              let caption = await MCPDataStore().conceptCardCaption(siteID: cardID) else { return answer }
        let page = caption.adding(to: String(decoding: answer.body, as: UTF8.self))
        return HTTPResponse(status: answer.status, statusText: answer.statusText, headers: answer.headers, body: Data(page.utf8))
    }

    nonisolated private static func page(_ text: String, status: Int) -> HTTPResponse {
        HTTPResponse(
            status: status,
            statusText: HTTPResponse.statusText(for: status),
            headers: [
                "Content-Type": "text/html; charset=utf-8",
                "Content-Security-Policy": LocalSiteServing.contentSecurityPolicy,
                "X-Content-Type-Options": "nosniff",
            ],
            body: Data("<!doctype html><title>ForeverLM</title><p>\(text)</p>".utf8)
        )
    }
}

// MARK: - Links handed over by the website's opening page

/// `http://127.0.0.1:<LocalSiteWebAddress.port>/open/<kind>/<id>`: opens in
/// ForeverLM what `https://foreverlm.com/open/<kind>/<id>` names.
///
/// The browser pane inside a chat app drops every `foreverlm://` address, so
/// the page at a foreverlm.com link could neither open the app nor offer a
/// button that did (product owner, 2026-12-31: "clicking that open in
/// foreverlm isn't even working"). Such a pane does show pages on this Mac, so
/// the opening page goes here instead, and the app opens the link itself.
///
/// It does what a click on the web link does and nothing more: the kinds that
/// page knows, the places inside a source it passes on, never an `action`.
/// Only a page the learner's browser goes to counts, not a picture, frame or
/// script on some other page, nor a page fetched ahead of a click.
enum AppLinkHandoff {
    static let kinds: Set<String> = ["source", "site", "doc", "notebook", "canvas"]
    static let sourcePlaces = ["figure", "page", "q", "t"]

    /// The web link a request asks to open, or nil when it asks for none.
    static func link(for request: HTTPRequest, port: UInt16) -> URL? {
        guard request.method == "GET",
              LocalSiteWebAddress.isLoopbackHost(request.headers["host"], port: port),
              request.headers["sec-purpose"] == nil, request.headers["purpose"] == nil,
              ["document", nil].contains(request.headers["sec-fetch-dest"]?.lowercased()) else { return nil }
        let parts = request.path.split(separator: "/", omittingEmptySubsequences: true).map(String.init)
        guard parts.count == 3, parts[0] == "open", kinds.contains(parts[1]),
              let id = parts[2].removingPercentEncoding?.trimmingCharacters(in: .whitespacesAndNewlines),
              !id.isEmpty, id.count <= 200, !id.contains("/"),
              var link = URLComponents(string: StudioEntityLink.webAddress(kind: parts[1], id: id)) else { return nil }
        let query = request.queryParams
        if parts[1] == "source" {
            let places = sourcePlaces.compactMap { name in query[name].map { URLQueryItem(name: name, value: $0) } }
            if !places.isEmpty { link.queryItems = places }
        } else if let card = query["card"], card.count <= 1_000 {
            // What a web link names after its `#`, which a browser never sends.
            link.percentEncodedFragment = CanvasCardLink.encode(card)
        }
        return link.url
    }

    /// Opens the link the way macOS hands one over, which also brings back a
    /// window when ForeverLM is only in the menu bar.
    @MainActor
    static func open(_ link: URL) async -> HTTPResponse {
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        NSWorkspace.shared.open([link], withApplicationAt: Bundle.main.bundleURL, configuration: configuration) { _, _ in }
        return HTTPResponse(
            status: 200,
            statusText: HTTPResponse.statusText(for: 200),
            headers: [
                "Content-Type": "text/html; charset=utf-8",
                "Content-Security-Policy": "default-src 'none'; style-src 'unsafe-inline'; script-src 'unsafe-inline'; frame-ancestors 'none'; base-uri 'none'; form-action 'none'",
                "Cache-Control": "no-store",
                "Referrer-Policy": "no-referrer",
                "X-Content-Type-Options": "nosniff",
            ],
            body: Data(openedPage.utf8)
        )
    }

    /// What is left in the browser: it closes itself where the browser lets it.
    static let openedPage = """
    <!doctype html><html lang="en"><meta charset="utf-8"><meta name="viewport" content="width=device-width">
    <title>Opened in ForeverLM</title>
    <style>:root{color-scheme:light dark}body{margin:0;min-height:100vh;display:grid;place-items:center;\
    font:600 20px/1.5 -apple-system,BlinkMacSystemFont,sans-serif;background:#fafafa;color:#1d1d1f}\
    @media(prefers-color-scheme:dark){body{background:#111;color:#f5f5f7}}</style>
    <h1 style="font:inherit">Opened in ForeverLM</h1><script>window.close()</script></html>
    """
}

// MARK: - Shared MCP Authorization

/// Constant-time string comparison so bearer-token checks don't leak length or
/// content via timing. Returns false immediately on length mismatch (length is
/// not itself secret for these fixed-format tokens).
func constantTimeEquals(_ a: String, _ b: String) -> Bool {
    let lhs = Array(a.utf8)
    let rhs = Array(b.utf8)
    guard lhs.count == rhs.count else { return false }
    var diff: UInt8 = 0
    for i in 0..<lhs.count {
        diff |= lhs[i] ^ rhs[i]
    }
    return diff == 0
}

/// The outcome of authorizing a `POST /mcp` request: the validated token's
/// access context (client identity + granted scope), or the 401 to send back.
enum MCPAuthorization {
    case authorized(MCPAccessContext)
    case unauthorized(HTTPResponse)
}

/// Authorize a `POST /mcp` request. Used by the hosted relay client so the
/// bearer-auth policy lives in exactly one place. On success the returned
/// context carries the granted scope; the protocol handler filters tool
/// visibility and dispatch with it, so every request re-derives its authority
/// from the token rather than from any session state.
///
/// Only per-install OAuth access tokens (minted through the owner-consent pairing
/// flow) are accepted. The build-time provisioning secret must never authorize
/// `/mcp`: it is identical in every distributed binary, so accepting it here would
/// let anyone who extracts it from one app copy read any user's knowledge base
/// through their hosted MCP URL.
///
/// No entitlement check happens here; the gate is the app lock (product owner,
/// 2026-10-10: the free days over and nothing paid). The hosted gateway
/// refuses `tools/call` for a locked account on the account server's word. A
/// call on this Mac's own bearer never passes the gateway, so it is marked
/// `arrivedWithoutGateway` and `MCPProtocolHandler.appLockRefusal` refuses it
/// the same way. While locked the tunnel itself does not run either
/// (`MCPServerLauncher.startHostedTunnel`).
func authorizeMCPRequest(_ request: HTTPRequest) async -> MCPAuthorization {
    // The public ChatGPT directory uses one universal OAuth endpoint. Its
    // gateway signs the exact request with this installation's tunnel token;
    // verify that proof before considering the per-install bearer-token path.
    if let access = await MCPGatewayAuthorizationVerifier.shared.validate(request) {
        return .authorized(access)
    }

    guard let auth = request.headers["authorization"],
          auth.lowercased().hasPrefix("bearer ") else {
        return .unauthorized(.json(["error": "Unauthorized"], status: 401))
    }
    let token = String(auth.dropFirst(7))

    let oauthProvider = await MCPOAuthProvider.sharedProvider()
    if var access = await oauthProvider.validateAccessToken(token) {
        access.arrivedWithoutGateway = true
        return .authorized(access)
    }

    return .unauthorized(.json(["error": "Unauthorized"], status: 401))
}

#endif
