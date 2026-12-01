#if os(macOS) && FOREVERLM_DEVELOPMENT && !FOREVERLM_FIRST_RUN
  import SwiftUI
  import WebKit

  struct OpenLearningLabButton: View {
    @Environment(\.openWindow) private var openWindow
    var body: some View {
      Button("Learning Lab…") { openWindow(id: "learning-lab") }
    }
  }

  struct LearningLabView: NSViewRepresentable {
    func makeCoordinator() -> Bridge { Bridge() }
    func makeNSView(context: Context) -> WKWebView {
      let configuration = WKWebViewConfiguration()
      configuration.websiteDataStore = .nonPersistent()
      configuration.userContentController.addScriptMessageHandler(
        context.coordinator, contentWorld: .page, name: "learningLab")
      let web = WKWebView(frame: .zero, configuration: configuration)
      web.navigationDelegate = context.coordinator
      if let entry = Bridge.entry {
        web.loadFileURL(entry, allowingReadAccessTo: entry.deletingLastPathComponent())
      } else {
        web.loadHTMLString(
          "<p>Learning Lab resources are missing from this build.</p>", baseURL: nil)
      }
      return web
    }
    func updateNSView(_ nsView: WKWebView, context: Context) {}
    static func dismantleNSView(_ nsView: WKWebView, coordinator: Bridge) {
      nsView.configuration.userContentController.removeScriptMessageHandler(
        forName: "learningLab", contentWorld: .page)
    }

    @MainActor final class Bridge: NSObject, WKScriptMessageHandlerWithReply, WKNavigationDelegate {
      static let entry = Bundle.main.url(
        forResource: "index", withExtension: "html", subdirectory: "LearningLabResources")
      let library = LearningLabLibrary()

      func webView(
        _ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
        decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
      ) {
        let url = navigationAction.request.url
        if navigationAction.navigationType == .linkActivated, let url, url.scheme == "https" {
          NSWorkspace.shared.open(url)
        }
        decisionHandler(
          url == Self.entry || url?.absoluteString == "about:blank" ? .allow : .cancel)
      }

      func userContentController(
        _ controller: WKUserContentController, didReceive message: WKScriptMessage,
        replyHandler: @escaping (Any?, String?) -> Void
      ) {
        guard message.frameInfo.isMainFrame, message.frameInfo.request.url == Self.entry,
          let body = message.body as? [String: Any], let operation = body["op"] as? String
        else {
          replyHandler(nil, "Unknown Learning Lab request.")
          return
        }
        let id = body["id"] as? String ?? ""
        let figure = body["figure"] as? String ?? ""
        let query = body["query"] as? String ?? ""
        let offset = body["offset"] as? Int ?? 0
        let figures = body["figures"] as? Bool ?? false
        let value = body["value"] as? String ?? ""
        Task {
          do {
            let result = try await library.request(
              operation, id: id, figureID: figure, query: query,
              offset: offset, figures: figures, value: value)
            replyHandler(result, nil)
          } catch { replyHandler(nil, error.localizedDescription) }
        }
      }
    }
  }
#endif
