#if os(macOS)
  import SwiftUI
  import WebKit

  enum LearningLabExercise: String, CaseIterable, Encodable, Identifiable {
    case predict, rebuild, compare, transfer, model
    var id: Self { self }
    var title: String {
      switch self {
      case .predict: "Predict a figure"
      case .rebuild: "Rebuild a mechanism"
      case .compare: "Compare evidence"
      case .transfer: "Transfer an idea"
      case .model: "Change a model"
      }
    }
  }

  struct LearningLabContext: Identifiable, Encodable {
    struct Source: Encodable {
      let id, title: String
      let quote: String?
      let page: Int?
    }
    let id = UUID()
    let notebookID, notebookTitle, teamID: String?
    let source: Source?
    let exercise: LearningLabExercise

    @MainActor init(vm: StudioViewModel, window: StudioWindowState, notebook: LearningGoalRecord? = nil,
                    article: StudioArticle? = nil, selection: String = "", exercise: LearningLabExercise = .predict) {
      let book = notebook ?? window.notebook.flatMap { vm.notebook(id: $0.notebookID) }
      notebookID = book?.id
      notebookTitle = book?.title
      teamID = book?.teamID ?? vm.activeTeamID
      self.exercise = exercise
      source = article.map { a in
        let page = a.isPDF ? vm.readingProgressStore.page(for: a.id) ?? a.readingPositionPage : nil
        return Source(id: a.id, title: vm.displayTitle(for: a),
                      quote: selection.isEmpty ? nil : String(selection.prefix(8000)),
                      page: page.flatMap { $0 >= 0 ? $0 : nil })
      }
    }

    var draftScope: String {
      guard teamID != nil || notebookID != nil || source != nil else { return "" }
      return [teamID, notebookID, source?.id].map { $0.map { Data($0.utf8).base64EncodedString() } ?? "-" }.joined(separator: ":")
    }
  }

  struct LearningLabSheetHost: ViewModifier {
    @Environment(StudioWindowState.self) private var window
    @Environment(StudioViewModel.self) private var vm
    func body(content: Content) -> some View {
      content.sheet(item: Bindable(window).learningLab) { context in
        LearningLabView(context: context, vm: vm, window: window)
          .frame(minWidth: 650, idealWidth: 1000, minHeight: 430, idealHeight: 680)
          .interactiveDismissDisabled()
          .accessibilityIdentifier("studio.learningLab")
      }
    }
  }

  struct LearningLabView: NSViewRepresentable {
    let context: LearningLabContext
    let vm: StudioViewModel
    let window: StudioWindowState
    func makeCoordinator() -> Bridge { Bridge(self) }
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
      let host: LearningLabView
      let library: LearningLabLibrary
      init(_ host: LearningLabView) {
        self.host = host
        library = LearningLabLibrary(teamID: host.context.teamID, draftScope: host.context.draftScope)
      }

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
            switch operation {
            case "context":
              let encoded = try JSONEncoder().encode(host.context)
              replyHandler(String(decoding: encoded, as: UTF8.self), nil)
              return
            case "done":
              replyHandler("true", nil)
              host.window.learningLab = nil
              return
            case "openReader":
              if host.vm.articlesById[id] == nil, body["unarchive"] as? Bool != true {
                throw KnowledgeStoreError.invalidData("This source is no longer active. Reopen it in the picker.")
              }
              let opened = await host.vm.openLinkedSourceInReader(id, passage: body["quote"] as? String,
                page: body["page"] as? Int, in: host.window)
              guard opened != nil else { throw LearningLabLibrary.Failure.source }
              replyHandler("true", nil)
              host.window.learningLab = nil
              return
            case "createPage":
              guard let exercise = LearningLabExercise(rawValue: id), !value.isEmpty,
                    value.utf8.count <= ArtifactRecord.markdownByteLimit,
                    let sources = body["sourceIDs"] as? [String], sources.count <= 8 else {
                throw LearningLabLibrary.Failure.request
              }
              let snapshot = try await host.vm.storage.createLearningLabPage(
                title: exercise.title, markdown: value, illustration: body["illustration"] as? String,
                sourceIDs: sources, notebookID: host.context.notebookID, teamID: host.context.teamID)
              await host.vm.loadArtifacts()
              host.vm.revealArtifact(snapshot.artifact.id, in: host.window)
              replyHandler("true", nil)
              host.window.learningLab = nil
              return
            default: break
            }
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
