#if os(macOS)
import AppKit
import SwiftUI
import WebKit

// MARK: - One slide of a deck, live
//
// The slide large on a deck's page (`LibraryDeckPage`): its own page, played,
// clicked and followed as on a canvas. deck-stage.html frames it and keeps the
// slide before it up until the next is drawn.

/// What the stage tells the page: a key pressed on it, or a right-click.
struct LibraryDeckStage: NSViewRepresentable {
    /// The slide's address (`KnowledgeMapFigureCard.liveAddress`); nil for one
    /// whose page is not on this Mac.
    let address: String?
    let title: String
    let onKey: (String) -> Void
    let onLink: (URL) -> Void
    /// The address of the slide now drawn; nil when none is.
    let onShown: (String?) -> Void
    /// The slide's menu, as the page's own right-click builds it.
    let menu: () -> NSMenu?

    static let handlerName = "deckStage"

    /// In a slide's frame: the keys that turn the page, unless the slide used
    /// one itself or a field is being typed in.
    static let keyScript = """
    (function () {
      if (window === window.top) return;
      window.addEventListener('keydown', function (event) {
        if (event.defaultPrevented || event.metaKey || event.ctrlKey || event.altKey) return;
        if (!/^(Arrow(Left|Right|Up|Down)|Page(Up|Down)|Home|End)$/.test(event.key)) return;
        var el = event.composedPath()[0];
        if (el && el.closest && (el.isContentEditable || el.closest('input, textarea, select, [role="slider"], video, audio'))) return;
        event.preventDefault();
        window.parent.postMessage({ foreverlmDeckKey: event.key }, '*');
      });
    })();
    """

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.userContentController = WKUserContentController()
        configuration.websiteDataStore = .nonPersistent()
        SharedWebKit.applySharedProcessPool(to: configuration)
        SharedWebKit.disableSystemWritingTools(on: configuration)
        LocalSiteSchemeHandler.install(on: configuration)
        configuration.mediaTypesRequiringUserActionForPlayback = .audio
        configuration.preferences.javaScriptCanOpenWindowsAutomatically = false
        for source in [LocalSiteServing.figureFocusScript, LocalSiteServing.canvasLiveScript, Self.keyScript] {
            configuration.userContentController.addUserScript(
                WKUserScript(source: source, injectionTime: .atDocumentEnd, forMainFrameOnly: false)
            )
        }
        configuration.userContentController.add(Relay(context.coordinator), name: Self.handlerName)
        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.setValue(false, forKey: "drawsBackground")
        webView.allowsMagnification = false
        webView.allowsBackForwardNavigationGestures = false
        webView.navigationDelegate = context.coordinator
        webView.uiDelegate = context.coordinator
        context.coordinator.webView = webView
        if let page = Bundle.main.url(forResource: "deck-stage", withExtension: "html", subdirectory: "KnowledgeMapResources") {
            webView.loadFileURL(page, allowingReadAccessTo: page.deletingLastPathComponent())
        }
        return webView
    }

    func updateNSView(_ webView: WKWebView, context: Context) {
        StudioKeptPaneTabs.apply(isShown: context.environment.studioPaneTabIsShown, to: webView)
        context.coordinator.parent = self
        context.coordinator.show()
    }

    static func dismantleNSView(_ webView: WKWebView, coordinator: Coordinator) {
        webView.configuration.userContentController.removeScriptMessageHandler(forName: handlerName)
        webView.stopLoading()
        coordinator.webView = nil
    }

    /// The page holds the handler; this keeps it from holding the coordinator.
    private final class Relay: NSObject, WKScriptMessageHandler {
        weak var target: Coordinator?

        init(_ target: Coordinator) { self.target = target }

        func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
            guard message.frameInfo.isMainFrame else { return }
            target?.receive(message.body)
        }
    }

    @MainActor
    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate {
        var parent: LibraryDeckStage
        weak var webView: WKWebView?
        private var isReady = false
        private var shown: String?

        init(_ parent: LibraryDeckStage) { self.parent = parent }

        func show() {
            let address = parent.address ?? ""
            guard isReady, shown != address, let webView else { return }
            shown = address
            webView.callAsyncJavaScript(
                "showSlide(url, title)", arguments: ["url": address, "title": parent.title],
                in: nil, in: .page, completionHandler: nil
            )
        }

        func receive(_ body: Any) {
            guard let body = body as? [String: Any] else { return }
            if body["ready"] as? Bool == true {
                isReady = true
                shown = nil
                parent.onShown(nil)
                show()
            } else if let drawn = body["shown"] as? String {
                parent.onShown(drawn.isEmpty ? nil : drawn)
            } else if let key = body["key"] as? String {
                parent.onKey(key)
            } else if let at = body["menu"] as? [String: Any], let webView,
                      let x = (at["x"] as? NSNumber)?.doubleValue, let y = (at["y"] as? NSNumber)?.doubleValue {
                let point = NSPoint(x: x, y: webView.isFlipped ? y : webView.bounds.height - y)
                parent.menu()?.popUp(positioning: nil, at: point, in: webView)
            }
        }

        func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction) async -> WKNavigationActionPolicy {
            guard let url = navigationAction.request.url else { return .allow }
            switch KnowledgeMapLinkAnswer.answer(for: url, isClick: navigationAction.navigationType == .linkActivated) {
            case .load: return .allow
            case .refuse: return .cancel
            case .open:
                parent.onLink(url)
                return .cancel
            }
        }

        func webView(
            _ webView: WKWebView,
            createWebViewWith configuration: WKWebViewConfiguration,
            for navigationAction: WKNavigationAction,
            windowFeatures: WKWindowFeatures
        ) -> WKWebView? {
            if let url = navigationAction.request.url, url.scheme?.lowercased() != "about" { parent.onLink(url) }
            return nil
        }

        func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
            isReady = false
            parent.onShown(nil)
            webView.reload()
        }
    }
}
#endif
