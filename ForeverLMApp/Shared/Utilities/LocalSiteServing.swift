import Foundation
import UniformTypeIdentifiers

/// Serving a site kept in the library at `foreverlm-site://<artifact-id>/…`:
/// which file an address names, and the response a web view gets for it,
/// under the sandbox policy every such page is served with. The Mac's
/// `LocalSiteSchemeHandler` serves from the record's folder in its content
/// root; the phone's `MobileLocalSiteSchemeHandler` from the files it unpacked
/// from the Artifact's CloudKit body, to show a walkthrough's animation by
/// reference. One rule for both, so a page behaves the same on each.
enum LocalSiteServing {
    /// `LinkedPage.localSiteScheme`.
    static let scheme = "foreverlm-site"

    static let contentSecurityPolicy = "sandbox allow-scripts allow-forms allow-popups allow-popups-to-escape-sandbox allow-modals allow-downloads allow-pointer-lock"

    /// The policy an animation on a Memory card is served under: scripts run
    /// in an opaque origin, and nothing loads from anywhere but the animation's
    /// own files (`default-src` names this scheme, `data:` and `blob:`, so a
    /// page's `fetch`, images, fonts, frames and media over the network are
    /// refused), with no forms, popups, modals or downloads.
    static let cardContentSecurityPolicy =
        "sandbox allow-scripts; default-src \(scheme): data: blob: 'unsafe-inline' 'unsafe-eval'; form-action 'none'"

    // MARK: One figure of a saved page

    /// The query that asks a player for one figure of a saved page:
    /// `foreverlm-site://<id>/?figure=<element-id>`. A recall card's back
    /// shows the explainer's figure alone, so the learner checks the picture
    /// they rebuilt from memory against it (product owner, 2026-12-07: "things
    /// are blacked out and I can try to see if I can recall what the image
    /// should look like for each of the steps").
    static let figureQueryName = "figure"

    /// An element id a figure address may carry: 1–64 ASCII letters, digits,
    /// hyphens or underscores.
    static func isFigureID(_ value: String) -> Bool {
        (1...64).contains(value.count) && value.unicodeScalars.allSatisfy {
            ("a"..."z").contains($0) || ("A"..."Z").contains($0) || ("0"..."9").contains($0) || $0 == "-" || $0 == "_"
        }
    }

    /// The figure an address names, when its whole query is one valid
    /// `figure=` item; nil otherwise.
    static func figureID(from url: URL) -> String? {
        guard let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems,
              items.count == 1, items[0].name == figureQueryName,
              let value = items[0].value, isFigureID(value) else { return nil }
        return value
    }

    // MARK: Recall: a page's grades reach the learner's memory

    /// The query a page is opened with when Memory's Review sends the learner
    /// to it: `?recall=<id>,<id>`, the figures due today. ForeverLM draws
    /// nothing over the page (the product owner, 2026-12-08: "Not sure you
    /// have to like block and unblock certain visual things in the app"); a
    /// page with its own recall mode reads the list and hides those figures.
    static let recallQueryName = "recall"

    /// The script message a grade arrives on, in its own content world.
    static let recallMessageName = "foreverlmRecall"

    /// The key of the message a page posts to report a grade:
    /// `window.postMessage({foreverlmRecall: {figure: '<id>', grade: 'got' | 'partly' | 'missed'}}, '*')`.
    /// A posted message's data is copied into every content world, so the
    /// bridge, which runs in its own, receives it whole.
    static let recallMessageKey = "foreverlmRecall"

    /// Run at document end, main frame only, in a content world of its own on
    /// a site kept in the library: it hears the page's recall messages and
    /// passes each valid one to the app with the page's path. The page itself
    /// has no message handler to call; a grade is the only thing it can send,
    /// and only a figure id and one of three words get through.
    static let recallBridgeScript = """
    (function () {
      window.addEventListener('message', function (event) {
        var d = event.data && event.data.\(recallMessageKey);
        if (!d || typeof d.figure !== 'string' || !/^[A-Za-z0-9_-]{1,64}$/.test(d.figure)) return;
        if (['got', 'partly', 'missed'].indexOf(d.grade) < 0) return;
        var path = location.pathname.replace(/^[/]+/, '');
        var page = path ? decodeURIComponent(path) : 'index.html';
        if (/[/]$/.test(page)) page += 'index.html';
        try { window.webkit.messageHandlers.\(recallMessageName).postMessage({ page: page, figure: d.figure, grade: d.grade }); } catch (e) {}
      });
    })();
    """

    /// Run at document end in a card's player, Mac and iPhone. When the
    /// address names a figure, the page shows that element alone: every
    /// sibling along its ancestor chain is hidden and the containers lose
    /// their margins, then a resize event lets figures drawn to their box
    /// redraw at the new size. The element is found by `id`, or by
    /// `data-recall-id` for a page that keeps ids for something else. With no
    /// figure in the address, or none by that name, the page shows whole.
    static let figureFocusScript = """
    (function () {
      var id = new URLSearchParams(location.search).get('\(figureQueryName)');
      if (!id || !/^[A-Za-z0-9_-]{1,64}$/.test(id)) return;
      var skip = /^(SCRIPT|STYLE|LINK|META|TEMPLATE|NOSCRIPT)$/;
      function focus() {
        var el = document.getElementById(id) || document.querySelector('[data-recall-id="' + id + '"]');
        if (!el) return false;
        var chain = new Set();
        for (var n = el; n; n = n.parentElement) chain.add(n);
        for (var a = el; a.parentElement; a = a.parentElement) {
          var parent = a.parentElement;
          Array.prototype.forEach.call(parent.children, function (child) {
            if (!chain.has(child) && !skip.test(child.tagName)) child.style.setProperty('display', 'none', 'important');
          });
          if (parent !== document.documentElement) {
            parent.style.setProperty('margin', '0', 'important');
            parent.style.setProperty('padding', '0', 'important');
            parent.style.setProperty('max-width', 'none', 'important');
            parent.style.setProperty('position', 'static', 'important');
            if (getComputedStyle(parent).display === 'grid') parent.style.setProperty('grid-template-columns', 'minmax(0, 1fr)', 'important');
          }
        }
        el.style.setProperty('margin', '0', 'important');
        el.style.setProperty('grid-column', '1 / -1', 'important');
        el.style.setProperty('max-width', 'none', 'important');
        document.body.style.setProperty('padding', '12px', 'important');
        document.documentElement.setAttribute('data-foreverlm-figure', id);
        window.scrollTo(0, 0);
        window.dispatchEvent(new Event('resize'));
        return true;
      }
      if (!focus()) document.addEventListener('DOMContentLoaded', focus);
    })();
    """

    /// Run at document end, after `figureFocusScript`, in every frame of the
    /// Canvas, where a site's figure plays in place over its card
    /// (`knowledge-map.js`, `positionLive`). Only in a frame whose address
    /// asks for a figure: the page keeps the figure's margin as the Mac's
    /// photograph of it did (8 points), never scrolls, and tells the Canvas
    /// how tall the figure is now (`{foreverlmLive: {h}}`), again whenever it
    /// grows or shrinks, so the frame shows all of it. A whole page
    /// (`figure=@page`) is shown from its top, as photographed.
    static let canvasLiveScript = """
    (function () {
      if (window === window.top) return;
      var id = new URLSearchParams(location.search).get('\(figureQueryName)');
      if (!id) return;
      var root = document.documentElement;
      function start() {
        if (!document.body) return;
        root.style.setProperty('overflow', 'hidden', 'important');
        var el = root.hasAttribute('data-foreverlm-figure')
          ? (document.getElementById(id) || document.querySelector('[data-recall-id="' + id + '"]'))
          : null;
        if (!el) { window.scrollTo(0, 0); return; }
        document.body.style.setProperty('padding', '8px', 'important');
        window.dispatchEvent(new Event('resize'));
        var last = 0;
        function report() {
          var h = Math.ceil(el.getBoundingClientRect().bottom + window.scrollY + 8);
          if (h === last || h < 1) return;
          last = h;
          try { window.parent.postMessage({ foreverlmLive: { h: h } }, '*'); } catch (e) {}
        }
        report();
        if (window.ResizeObserver) new ResizeObserver(report).observe(el);
        window.addEventListener('load', report);
      }
      if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', start); else start();
    })();
    """

    /// The record a local site address names, lowercased as WebKit hands a
    /// host back; nil for any other address.
    static func siteID(from url: URL) -> String? {
        guard url.scheme?.lowercased() == scheme,
              let host = url.host?.lowercased(), !host.isEmpty,
              !host.contains(".."),
              host.unicodeScalars.allSatisfy({ CharacterSet.alphanumerics.contains($0) || "-_".unicodeScalars.contains($0) }) else {
            return nil
        }
        return host
    }

    /// The file a request names inside the record's site folder, or nil when
    /// the address is not one of the record's files.
    static func fileURL(for url: URL, siteDirectory: (String) -> URL) -> URL? {
        guard let artifactID = siteID(from: url) else { return nil }
        let site = siteDirectory(artifactID)
        let rawPath = url.path.removingPercentEncoding ?? url.path
        var relative = rawPath.split(separator: "/").joined(separator: "/")
        if relative.isEmpty || rawPath.hasSuffix("/") {
            relative = relative.isEmpty ? SiteFilePath.entryFile : relative + "/" + SiteFilePath.entryFile
        }
        guard let path = SiteFilePath.normalize(relative) else { return nil }
        var file = site.appendingPathComponent(path)
        var isDirectory: ObjCBool = false
        if FileManager.default.fileExists(atPath: file.path, isDirectory: &isDirectory), isDirectory.boolValue {
            file = file.appendingPathComponent(SiteFilePath.entryFile)
        }
        return FileManager.default.fileExists(atPath: file.path) ? file : nil
    }

    static func answer(
        for request: URLRequest,
        missingPage: String,
        contentSecurityPolicy policy: String = LocalSiteServing.contentSecurityPolicy,
        siteDirectory: (String) -> URL
    ) -> (response: URLResponse, body: Data) {
        let url = request.url ?? URL(string: "\(scheme)://missing/")!
        var headers = [
            "Content-Security-Policy": policy,
            "Access-Control-Allow-Origin": "*",
            "Cache-Control": "no-cache",
            "X-Content-Type-Options": "nosniff",
        ]
        guard let file = fileURL(for: url, siteDirectory: siteDirectory),
              let data = try? Data(contentsOf: file, options: [.mappedIfSafe]) else {
            let body = Data("<!doctype html><title>There is no page here</title><p>\(missingPage)</p>".utf8)
            headers["Content-Type"] = "text/html; charset=utf-8"
            let response = HTTPURLResponse(url: url, statusCode: 404, httpVersion: "HTTP/1.1", headerFields: headers)!
            return (response, body)
        }
        var type = UTType(filenameExtension: file.pathExtension)?.preferredMIMEType ?? "application/octet-stream"
        if type.hasPrefix("text/") || type == "application/javascript" || type == "application/json" || type == "image/svg+xml" {
            type += "; charset=utf-8"
        }
        headers["Content-Type"] = type
        headers["Accept-Ranges"] = "bytes"
        if let range = request.value(forHTTPHeaderField: "Range"), let bounds = byteRange(range, length: data.count) {
            headers["Content-Range"] = "bytes \(bounds.lowerBound)-\(bounds.upperBound - 1)/\(data.count)"
            headers["Content-Length"] = String(bounds.count)
            let response = HTTPURLResponse(url: url, statusCode: 206, httpVersion: "HTTP/1.1", headerFields: headers)!
            return (response, data.subdata(in: bounds))
        }
        headers["Content-Length"] = String(data.count)
        let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: headers)!
        return (response, data)
    }

    /// `bytes=a-b`, `bytes=a-` or `bytes=-n` as a half-open range inside the
    /// file; nil for anything else, which is answered whole.
    static func byteRange(_ header: String, length: Int) -> Range<Int>? {
        guard length > 0, header.lowercased().hasPrefix("bytes=") else { return nil }
        let spec = header.dropFirst("bytes=".count).split(separator: ",").first.map(String.init) ?? ""
        let parts = spec.split(separator: "-", omittingEmptySubsequences: false).map { $0.trimmingCharacters(in: .whitespaces) }
        guard parts.count == 2 else { return nil }
        if parts[0].isEmpty {
            guard let suffix = Int(parts[1]), suffix > 0 else { return nil }
            return max(0, length - suffix)..<length
        }
        guard let start = Int(parts[0]), start < length else { return nil }
        let end = parts[1].isEmpty ? length - 1 : min(Int(parts[1]) ?? (length - 1), length - 1)
        guard end >= start else { return nil }
        return start..<(end + 1)
    }
}

/// A site kept in the library at a web address on this Mac,
/// `http://127.0.0.1:<port>/<site-id>/`, served live from the library by the
/// app (`LocalSiteHTTPServer`), so it opens in any browser here — the in-app
/// browser of Codex or ChatGPT included — with the library's copy the only
/// one (product owner, 2026-12-11: "i have a site here in foreverlm; i want to
/// open it in codex and paste a link in the in-app browser"). The same address
/// names the site to ForeverLM's MCP site tools, so one link both shows the
/// site and asks a chat to change it.
///
/// The listener binds 127.0.0.1 only, on a port of its own (the MCP loopback
/// port + 100), and serves the pages under the same sandbox policy as
/// `foreverlm-site://`: scripts run in an opaque origin.
enum LocalSiteWebAddress {
    static var port: UInt16 { ForeverLMRuntimeIdentity.mcpLoopbackPort + 100 }
    static let loopbackHosts: Set<String> = ["127.0.0.1", "localhost"]

    /// The address of a site's start page.
    static func url(artifactID: String) -> URL {
        URL(string: "http://127.0.0.1:\(port)/\(artifactID.lowercased())/")!
    }

    /// The site a loopback address names (any ForeverLM port, so a link
    /// copied from the Dev app still names its site), or nil.
    static func siteID(from url: URL) -> String? {
        guard url.scheme?.lowercased() == "http",
              let host = url.host?.lowercased(), loopbackHosts.contains(host) else { return nil }
        guard let first = url.pathComponents.first(where: { $0 != "/" }) else { return nil }
        return LocalSiteServing.siteID(from: URL(string: "\(LocalSiteServing.scheme)://\(first.lowercased())/") ?? url)
    }

    /// The loopback address of a library site's file:
    /// `foreverlm-site://<id>/scan.webp` → `http://127.0.0.1:<port>/<id>/scan.webp`,
    /// query and fragment kept. A site's link that opens "in a new window"
    /// goes there, where a browser can show it; nothing outside this app
    /// reads `foreverlm-site://`. Nil for any other address.
    static func webURL(forLibraryURL url: URL) -> URL? {
        guard let id = LocalSiteServing.siteID(from: url),
              var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return nil }
        let path = components.percentEncodedPath
        components.scheme = "http"
        components.host = "127.0.0.1"
        components.port = Int(port)
        components.user = nil
        components.password = nil
        components.percentEncodedPath = "/\(id)" + (path.hasPrefix("/") ? path : "/" + path)
        return components.url
    }

    /// The library address a loopback request path stands for:
    /// `/<id>/about.html` → `foreverlm-site://<id>/about.html`. Nil when the
    /// path names no site.
    static func libraryURL(forPath path: String, query: String) -> URL? {
        let parts = path.split(separator: "/", maxSplits: 1, omittingEmptySubsequences: true)
        guard let first = parts.first else { return nil }
        let id = String(first).lowercased()
        let rest = parts.count > 1 ? String(parts[1]) : ""
        var address = "\(LocalSiteServing.scheme)://\(id)/\(rest)"
        if !query.isEmpty { address += "?\(query)" }
        guard let url = URL(string: address), LocalSiteServing.siteID(from: url) == id else { return nil }
        return url
    }

    /// Whether a request's `Host` names this Mac's loopback at `port`. A page
    /// that rebinds its own hostname to 127.0.0.1 still sends that hostname,
    /// so it is refused.
    static func isLoopbackHost(_ hostHeader: String?, port: UInt16) -> Bool {
        guard let value = hostHeader?.lowercased() else { return false }
        return loopbackHosts.contains { value == "\($0):\(port)" }
    }
}
