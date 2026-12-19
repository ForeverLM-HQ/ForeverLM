#if os(macOS)
import SwiftUI
import WebKit

/// A walkthrough step's animation, loaded as one document into a web view
/// that lets nothing in or out: no storage, no navigation, no network beyond
/// the document's own policy (`PaperWalkthroughAnimationDocument`). Hosted
/// under the step's row in the chat transcript, and in `WalkthroughAnimationSheet`
/// when the learner asks for it larger.
struct WalkthroughAnimationWebView: NSViewRepresentable {
    let html: String

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        SharedWebKit.applySharedProcessPool(to: configuration)
        configuration.websiteDataStore = .nonPersistent()
        configuration.preferences.javaScriptCanOpenWindowsAutomatically = false
        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.navigationDelegate = context.coordinator
        webView.uiDelegate = context.coordinator
        webView.setValue(false, forKey: "drawsBackground")
        load(html, into: webView, coordinator: context.coordinator)
        return webView
    }

    func updateNSView(_ webView: WKWebView, context: Context) {
        // Hidden with its pane tab when kept behind another (`StudioKeptPaneTabs`).
        StudioKeptPaneTabs.apply(isShown: context.environment.studioPaneTabIsShown, to: webView)
        load(html, into: webView, coordinator: context.coordinator)
    }

    private func load(_ html: String, into webView: WKWebView, coordinator: Coordinator) {
        guard coordinator.loadedHTML != html else { return }
        coordinator.loadedHTML = html
        webView.loadHTMLString(PaperWalkthroughAnimationDocument.document(for: html), baseURL: nil)
    }

    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate {
        var loadedHTML: String?

        func webView(
            _ webView: WKWebView,
            decidePolicyFor navigationAction: WKNavigationAction,
            decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void
        ) {
            // The document itself loads as about:blank; a link, a form or a
            // frame inside it goes nowhere.
            let isDocument = navigationAction.targetFrame?.isMainFrame == true
                && navigationAction.request.url?.absoluteString == "about:blank"
            decisionHandler(isDocument ? .allow : .cancel)
        }

        func webView(
            _ webView: WKWebView,
            createWebViewWith configuration: WKWebViewConfiguration,
            for navigationAction: WKNavigationAction,
            windowFeatures: WKWindowFeatures
        ) -> WKWebView? {
            nil
        }
    }
}

/// A saved animation's page in a step's card: the page at its library
/// address, `foreverlm-site://<id>/?embed=1&step=N&c=…`, served from the
/// library (`LocalSiteSchemeHandler`) in a store of its own. Navigation stays on the animation; links out, forms
/// and popups go nowhere. The page shows its stage alone at
/// the step and holds the last frame with the motion running.
struct WalkthroughHostedAnimationWebView: NSViewRepresentable {
    let url: URL
    /// Serves the page under the card player's policy, which refuses the
    /// network (`LocalSiteServing.cardContentSecurityPolicy`).
    var restrictsNetwork = false
    /// Set for a concept's Quiz: the page's grades (page, figure, grade),
    /// heard as the site pane hears them (`LocalSiteServing.recallBridgeScript`),
    /// and ForeverLM's recall mode drawn over it (`recallQuizScript`).
    var onRecall: ((String, String, SiteRecallGrade) -> Void)? = nil

    private static let recallContentWorld = WKContentWorld.world(name: "ForeverLMConceptRecall")

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        SharedWebKit.applySharedProcessPool(to: configuration)
        configuration.websiteDataStore = .nonPersistent()
        configuration.preferences.javaScriptCanOpenWindowsAutomatically = false
        if restrictsNetwork {
            LocalSiteSchemeHandler.installCardPlayer(on: configuration)
        } else {
            LocalSiteSchemeHandler.install(on: configuration)
        }
        // A recall card's `?figure=` address shows that figure alone.
        configuration.userContentController.addUserScript(
            WKUserScript(source: LocalSiteServing.figureFocusScript, injectionTime: .atDocumentEnd, forMainFrameOnly: true)
        )
        context.coordinator.onRecall = onRecall
        if onRecall != nil {
            configuration.userContentController.addUserScript(
                WKUserScript(source: LocalSiteServing.recallBridgeScript, injectionTime: .atDocumentEnd, forMainFrameOnly: true, in: Self.recallContentWorld)
            )
            configuration.userContentController.add(context.coordinator, contentWorld: Self.recallContentWorld, name: LocalSiteServing.recallMessageName)
            configuration.userContentController.addUserScript(
                WKUserScript(source: LocalSiteServing.recallQuizScript, injectionTime: .atDocumentEnd, forMainFrameOnly: true)
            )
        }
        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.navigationDelegate = context.coordinator
        webView.uiDelegate = context.coordinator
        webView.customUserAgent = SharedWebKit.desktopSafariUserAgent
        load(url, into: webView, coordinator: context.coordinator)
        return webView
    }

    func updateNSView(_ webView: WKWebView, context: Context) {
        // Hidden with its pane tab when kept behind another (`StudioKeptPaneTabs`).
        StudioKeptPaneTabs.apply(isShown: context.environment.studioPaneTabIsShown, to: webView)
        context.coordinator.onRecall = onRecall
        load(url, into: webView, coordinator: context.coordinator)
    }

    static func dismantleNSView(_ webView: WKWebView, coordinator: Coordinator) {
        webView.configuration.userContentController.removeScriptMessageHandler(forName: LocalSiteServing.recallMessageName, contentWorld: recallContentWorld)
    }

    private func load(_ url: URL, into webView: WKWebView, coordinator: Coordinator) {
        guard coordinator.loadedURL != url else { return }
        coordinator.loadedURL = url
        webView.load(URLRequest(url: url))
    }

    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandler {
        var loadedURL: URL?
        var onRecall: ((String, String, SiteRecallGrade) -> Void)?

        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            guard message.name == LocalSiteServing.recallMessageName,
                  let body = message.body as? [String: Any],
                  let page = body["page"] as? String, let figure = body["figure"] as? String,
                  let grade = (body["grade"] as? String).flatMap(SiteRecallGrade.init(rawValue:)) else { return }
            onRecall?(page, figure, grade)
        }

        func webView(
            _ webView: WKWebView,
            decidePolicyFor navigationAction: WKNavigationAction,
            decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void
        ) {
            // The page itself; a link out of the site, a form or a frame to
            // anywhere else goes nowhere.
            let url = navigationAction.request.url
            let onSite = url.flatMap(LinkedPage.localSiteID(from:)) != nil
            let isDocument = navigationAction.targetFrame?.isMainFrame == true
            decisionHandler(onSite && (isDocument || navigationAction.navigationType == .other) ? .allow : .cancel)
        }

        func webView(
            _ webView: WKWebView,
            createWebViewWith configuration: WKWebViewConfiguration,
            for navigationAction: WKNavigationAction,
            windowFeatures: WKWindowFeatures
        ) -> WKWebView? {
            nil
        }
    }
}

/// The animation played large, as a sheet over the window — the way the
/// image lightbox enlarges a picture.
struct WalkthroughAnimationSheet: View {
    @Environment(\.dismiss) private var dismiss
    let title: String
    let content: WalkthroughAnimationContent
    var restrictsNetwork = false

    init(title: String, content: WalkthroughAnimationContent, restrictsNetwork: Bool = false) {
        self.title = title
        self.content = content
        self.restrictsNetwork = restrictsNetwork
    }

    init(title: String, html: String) {
        self.init(title: title, content: .inline(html: html))
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(title)
                    .font(.headline)
                    .lineLimit(1)
                Spacer()
                Button("Done") { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            Divider()
            switch content {
            case .inline(let html): WalkthroughAnimationWebView(html: html)
            case .hosted(let url): WalkthroughHostedAnimationWebView(url: url, restrictsNetwork: restrictsNetwork)
            }
        }
        .frame(minWidth: 720, idealWidth: 900, minHeight: 480, idealHeight: 640)
    }
}
#endif
