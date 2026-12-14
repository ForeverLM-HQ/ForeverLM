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
        \(placeScript)
        }
        """
    }

    /// Reports where the page stands, so a chat beside it knows "this slide"
    /// (product owner, 2026-12-13: a site's slide with its figure enlarged,
    /// and the chat knew only the site's address). Read from what any page
    /// marks for assistive tech, never from one site's own code: the address's
    /// fragment, the heading in view, and an open dialog with its heading and
    /// its pressed, selected or current controls. Posted when it changes, at
    /// most four times a second.
    static let placeScript = """
        (() => {
          const post = (value) => { try { window.webkit.messageHandlers.\(LinkedDocWebView.selectionMessageName).postMessage(value); } catch (_) {} };
          const clean = (text) => (text || '').replace(/\\s+/g, ' ').trim().slice(0, 140);
          const shown = (el) => {
            const box = el.getBoundingClientRect();
            if (box.width <= 0 || box.height <= 0) return false;
            if (box.bottom < 0 || box.top > innerHeight) return false;
            const style = getComputedStyle(el);
            return style.visibility !== 'hidden' && style.display !== 'none';
          };
          const heading = (root, skip) => {
            for (const el of root.querySelectorAll('h1, h2, h3')) {
              if (skip && skip.some((d) => d.contains(el))) continue;
              const text = clean(el.textContent);
              if (text && shown(el)) return text;
            }
            return '';
          };
          const chosen = (root) => [...root.querySelectorAll('[aria-pressed="true"], [aria-selected="true"], [aria-current]:not([aria-current="false"])')]
            .filter(shown).map((el) => clean(el.getAttribute('aria-label') || el.textContent)).filter(Boolean).slice(0, 3);
          const describe = () => {
            const parts = [];
            const page = location.pathname.split('/').slice(2).join('/');
            if (page && page !== 'index.html') parts.push(page);
            if (location.hash.length > 1) parts.push(decodeURIComponent(location.hash));
            const open = [...document.querySelectorAll('dialog[open], [aria-modal="true"]')].filter(shown);
            const inView = heading(document, open);
            if (inView) parts.push('heading in view \\u201C' + inView + '\\u201D');
            const top = open[open.length - 1];
            if (top) {
              const name = clean(top.getAttribute('aria-label'));
              const title = heading(top);
              let line = 'open over it: ' + (name || 'a dialog') + (title ? ' \\u201C' + title + '\\u201D' : '');
              const picked = chosen(top);
              if (picked.length) line += ', chosen: ' + picked.join(', ');
              parts.push(line);
            }
            return parts.join('; ');
          };
          let last = null, timer = null;
          const report = () => {
            timer = null;
            const place = describe();
            if (place === last) return;
            last = place;
            post({ type: 'place', href: location.href, place });
          };
          const soon = () => { if (!timer) timer = setTimeout(report, 250); };
          addEventListener('hashchange', soon);
          addEventListener('popstate', soon);
          addEventListener('scroll', soon, { passive: true, capture: true });
          addEventListener('click', soon, true);
          addEventListener('keyup', soon, true);
          new MutationObserver(soon).observe(document.documentElement, {
            subtree: true, childList: true,
            attributes: true, attributeFilter: ['open', 'aria-pressed', 'aria-selected', 'aria-current', 'aria-modal', 'hidden'],
          });
          report();
        })();
        """

    /// What the chat is told a site's page in the Browser shows: what the
    /// page last reported for this site, or else its page and fragment read
    /// off the address. Nil for the site's front page with nothing named.
    @MainActor
    static func place(of tab: BrowserTab, url: URL, siteID: String) -> String? {
        if let reported = tab.sitePlace, reported.siteID == siteID {
            return reported.text.isEmpty ? nil : reported.text
        }
        var parts: [String] = []
        let page = url.pathComponents.dropFirst(2).joined(separator: "/")
        if !page.isEmpty, page != "index.html" { parts.append(page) }
        if let fragment = url.fragment, !fragment.isEmpty { parts.append("#" + fragment) }
        return parts.isEmpty ? nil : parts.joined(separator: "; ")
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
            if payload["type"] as? String == "place" {
                guard let href = (payload["href"] as? String).flatMap(URL.init(string:)),
                      let siteID = BrowserSitePage.siteID(of: href) else { return }
                let text = String((payload["place"] as? String ?? "").prefix(600))
                if tab?.sitePlace?.siteID != siteID || tab?.sitePlace?.text != text {
                    tab?.sitePlace = (siteID, text)
                }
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
