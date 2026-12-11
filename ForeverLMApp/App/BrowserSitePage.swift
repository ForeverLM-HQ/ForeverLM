import AppKit
import WebKit

/// A ForeverLM site's page in the Browser pane, where sites open as Codex
/// opens them in its in-app browser (product owner, 2026-12-11). The page is
/// the site's address on this Mac (`LocalSiteWebAddress`), and it gets what the
/// site pane gave it: the selection bar on highlighted words (Add to Chat,
/// Copy) and Ask for changes, the element picker (Add to Chat, Explain,
/// Copy). Both are `LinkedDocWebView.selectionCalloutScript`, run in its own
/// content world, so the page cannot post to the handler itself; on any other
/// page the script does nothing.
enum BrowserSitePage {
    /// The library site a Browser address shows: this app's site server only,
    /// so a page another ForeverLM serves (Dev beside the release) is a page.
    static func siteID(of url: URL?) -> String? {
        guard let url, url.port == Int(LocalSiteWebAddress.port) else { return nil }
        return LocalSiteWebAddress.siteID(from: url)
    }

    /// The selection script, run only where the page is one of this app's sites.
    static var script: String {
        """
        if (location.protocol === 'http:' && (location.hostname === '127.0.0.1' || location.hostname === 'localhost')
            && location.port === '\(LocalSiteWebAddress.port)') {
        \(LinkedDocWebView.selectionCalloutScript(canChange: false))
        }
        """
    }

    /// Installed once, when the tab's web view is made; a popup copies the
    /// configuration with it.
    @MainActor
    static func install(in controller: WKUserContentController, for tab: BrowserTab) {
        controller.addUserScript(
            WKUserScript(source: script, injectionTime: .atDocumentEnd, forMainFrameOnly: true, in: LinkedDocWebView.selectionContentWorld)
        )
        controller.add(Handler(tab: tab), contentWorld: LinkedDocWebView.selectionContentWorld, name: LinkedDocWebView.selectionMessageName)
    }

    /// The payload with its page named by its library address
    /// (`foreverlm-site://<id>/page.html`), the form the site pane reports and
    /// `read_site_file` reads; nil when the page is not a library site.
    static func libraryPayload(_ payload: [String: Any]) -> [String: Any]? {
        guard let href = payload["href"] as? String,
              let components = URLComponents(string: href),
              let url = components.url, siteID(of: url) != nil,
              let library = LocalSiteWebAddress.libraryURL(forPath: components.percentEncodedPath, query: "") else { return nil }
        var rewritten = payload
        rewritten["href"] = library.absoluteString + (components.fragment.map { "#\($0)" } ?? "")
        return rewritten
    }

    @MainActor
    final class Handler: NSObject, WKScriptMessageHandler {
        private weak var tab: BrowserTab?

        init(tab: BrowserTab) {
            self.tab = tab
        }

        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            guard message.frameInfo.isMainFrame, let payload = message.body as? [String: Any] else { return }
            if payload["type"] as? String == "pickEnded" {
                tab?.pickingEnded()
                return
            }
            guard let library = BrowserSitePage.libraryPayload(payload),
                  let selectionMessage = LinkedPageSelectionMessage(body: library),
                  let vm = AppModelBridge.studio else { return }
            let siteID = (library["href"] as? String).flatMap(URL.init(string:)).flatMap(LocalSiteServing.siteID(from:))
            guard let artifact = vm.artifacts.first(where: {
                $0.teamID == nil && LinkedPage.localSiteID(fromURLString: $0.linkedURL) == siteID
            }) else {
                vm.showToast("This site is not in your library")
                return
            }
            switch selectionMessage {
            case .addToChat(let selection):
                let webView = message.webView
                Task { @MainActor in
                    var pictured = selection
                    if selection.isElement, let webView, let rect = selection.elementRect {
                        pictured.picture = await LinkedDocWebView.Coordinator.picture(of: rect, in: webView)
                    }
                    vm.addSiteSelectionToChat(pictured, of: artifact, beside: .browser)
                }
            case .copy(let selection):
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(selection.portablePrompt(siteTitle: artifact.title), forType: .string)
                vm.showToast(selection.isElement ? "Element copied" : "Site selection copied")
            case .change:
                // Not offered here: a change to the site goes through the chat.
                break
            }
        }
    }
}

/// Whether two Browser addresses show the same site, so opening a site again
/// brings its tab forward: one library site, whatever its page; any other
/// address, the same page.
enum BrowserSiteAddress {
    static func sameSite(_ lhs: URL?, _ rhs: URL?) -> Bool {
        guard let lhs, let rhs else { return false }
        if let left = BrowserSitePage.siteID(of: lhs) { return left == BrowserSitePage.siteID(of: rhs) }
        guard BrowserSitePage.siteID(of: rhs) == nil else { return false }
        return lhs.scheme?.lowercased() == rhs.scheme?.lowercased()
            && lhs.host?.lowercased() == rhs.host?.lowercased()
            && lhs.path == rhs.path
    }
}
