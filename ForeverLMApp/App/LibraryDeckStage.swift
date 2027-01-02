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
    /// The slide, for a drag of it to another pane or window, and its picture.
    let dragged: () -> (destination: StudioWindowDestination, picture: NSImage?)?
    /// A click on nothing the slide uses itself. Given only where the slide is
    /// on the whole display, whose black surround is no part of its look.
    var onClick: (() -> Void)?
    /// What a double-click on the slide's words does; nil where they stay as they are.
    var words: () -> SlideWordsEditing? = { nil }
    /// Told while they are typed in.
    var typing: SlideWordsTyping?

    static let handlerName = "deckStage"

    /// In a slide's frame: the keys that turn the page or delete the slide, and ⌘C, ⌘X, ⌘V and ⌘D
    /// for the slide as in the list, unless the slide used one itself, words are selected to copy,
    /// or a field is being typed in.
    static let keyScript = """
    (function () {
      if (window === window.top) return;
      window.addEventListener('keydown', function (event) {
        if (event.defaultPrevented || event.ctrlKey || event.altKey) return;
        if (event.metaKey) {
          if (event.shiftKey || event.repeat || !/^[cxvd]$/i.test(event.key)) return;
          if (/^[cx]$/i.test(event.key) && String(getSelection())) return;
        } else if (!/^(Arrow(Left|Right|Up|Down)|Page(Up|Down)|Home|End|Backspace|Delete)$/.test(event.key)) return;
        if (event.repeat && /^(Backspace|Delete)$/.test(event.key)) return;
        var el = event.composedPath()[0];
        if (el && el.closest && (el.isContentEditable || el.closest('input, textarea, select, [role="slider"], video, audio'))) return;
        event.preventDefault();
        window.parent.postMessage({ foreverlmDeckKey: (event.metaKey ? 'Meta+' + event.key.toLowerCase() : event.key) }, '*');
      });
    })();
    """

    /// In a slide's frame: a press where the slide has nothing of its own to
    /// press, select or move may drag the slide out (`SlideDragOut`).
    static let grabScript = """
    (function () {
      if (window === window.top) return;
      function onWords(x, y) {
        var at = document.caretRangeFromPoint && document.caretRangeFromPoint(x, y);
        if (!at || at.startContainer.nodeType !== 3) return false;
        var words = document.createRange();
        words.selectNodeContents(at.startContainer);
        return Array.prototype.some.call(words.getClientRects(), function (r) {
          return x >= r.left && x <= r.right && y >= r.top && y <= r.bottom;
        });
      }
      window.addEventListener('pointerdown', function (event) {
        if (event.button !== 0 || event.ctrlKey || event.defaultPrevented) return;
        var el = event.composedPath()[0];
        if (!el || !el.closest || el.isContentEditable) return;
        if (el.closest('a, button, input, textarea, select, label, summary, video, audio, canvas, iframe, [role], [tabindex], [onclick], [onpointerdown], [onmousedown], [draggable="true"]')) return;
        for (var up = el; up; up = up.parentElement) {
          var style = getComputedStyle(up);
          if (style.touchAction !== 'auto' || !/^(auto|default|text)$/.test(style.cursor)) return;
        }
        if (onWords(event.clientX, event.clientY)) return;
        window.parent.postMessage({ foreverlmDeckGrab: true }, '*');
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
        for source in [LocalSiteServing.figureFocusScript, LocalSiteServing.canvasLiveScript, Self.keyScript, Self.grabScript, SlideWords.script] {
            configuration.userContentController.addUserScript(
                WKUserScript(source: source, injectionTime: .atDocumentEnd, forMainFrameOnly: false)
            )
        }
        configuration.userContentController.add(Relay(context.coordinator), name: Self.handlerName)
        let webView = SlideStageWebView(frame: .zero, configuration: configuration)
        webView.words = typing
        webView.setValue(false, forKey: "drawsBackground")
        // That window is dark; the slide looks as it does in the app.
        if onClick != nil { webView.appearance = NSApp.effectiveAppearance }
        webView.allowsMagnification = false
        webView.allowsBackForwardNavigationGestures = false
        webView.navigationDelegate = context.coordinator
        webView.uiDelegate = context.coordinator
        context.coordinator.webView = webView
        context.coordinator.dragOut.watch(webView)
        if let page = Bundle.main.url(forResource: "deck-stage", withExtension: "html", subdirectory: "KnowledgeMapResources") {
            webView.loadFileURL(page, allowingReadAccessTo: page.deletingLastPathComponent())
        }
        return webView
    }

    func updateNSView(_ webView: WKWebView, context: Context) {
        StudioKeptPaneTabs.apply(isShown: context.environment.studioPaneTabIsShown, to: webView)
        context.coordinator.parent = self
        (webView as? SlideStageWebView)?.words = typing
        typing?.end = { [weak coordinator = context.coordinator] in coordinator?.finishWords() }
        context.coordinator.show()
    }

    static func dismantleNSView(_ webView: WKWebView, coordinator: Coordinator) {
        webView.configuration.userContentController.removeScriptMessageHandler(forName: handlerName)
        coordinator.dragOut.stop()
        coordinator.endWords()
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
        private(set) lazy var dragOut = SlideDragOut({ [weak self] in self?.parent.dragged() }, clicked: { [weak self] in self?.parent.onClick?() })
        private var isReady = false
        private var shown: String?
        /// The slide whose words are typed in, and what they read so far.
        private var editing: SlideWordsEditing?
        private var typed: [SiteTextEdit.RunChange] = []

        init(_ parent: LibraryDeckStage) { self.parent = parent }

        func show() {
            let address = parent.address ?? ""
            guard isReady, shown != address, let webView else { return }
            // A change just saved is drawn once the next one is typed.
            if let editing, parent.words()?.slideID == editing.slideID { return }
            shown = address
            webView.callAsyncJavaScript(
                "showSlide(url, title)", arguments: ["url": address, "title": parent.title],
                in: nil, in: .page, completionHandler: nil
            )
        }

        // MARK: Its words

        private func askedForWords(_ asked: [String: Any]) {
            endWords()
            guard let editing = parent.words() else { return }
            if asked["picture"] as? Bool == true { return editing.isPicture() }
            let runs = SlideWords.runs(asked["runs"])
            guard !runs.isEmpty else { return }
            Task { [weak self] in
                guard await editing.begin(runs), let self, let webView = self.webView,
                      self.parent.words()?.slideID == editing.slideID else { return }
                self.editing = editing
                (webView as? SlideStageWebView)?.isTyping = true
                webView.callAsyncJavaScript("editWords()", arguments: [:], in: nil, in: .page, completionHandler: nil)
            }
        }

        /// Keeps what was typed, also when the page went before it said it was done.
        func endWords() {
            guard let editing else { return }
            let typed = typed
            self.editing = nil
            self.typed = []
            (webView as? SlideStageWebView)?.isTyping = false
            if !typed.isEmpty {
                editing.save(typed) { [weak self] in
                    self?.webView?.callAsyncJavaScript("forgetSlide()", arguments: [:], in: nil, in: .page, completionHandler: nil)
                    self?.shown = nil
                    self?.show()
                }
            }
            show()
        }

        /// Ends the typing from outside the page.
        func finishWords() {
            guard editing != nil else { return }
            endWords()
            webView?.callAsyncJavaScript("finishWords()", arguments: [:], in: nil, in: .page, completionHandler: nil)
        }

        func receive(_ body: Any) {
            guard let body = body as? [String: Any] else { return }
            if let asked = body["words"] as? [String: Any] {
                askedForWords(asked)
            } else if let now = body["typed"] as? [String: Any] {
                guard editing != nil else { return }
                typed = SlideWords.changes(now["changes"])
                if now["done"] as? Bool == true { endWords() }
            } else if body["ready"] as? Bool == true {
                endWords()
                isReady = true
                shown = nil
                parent.onShown(nil)
                show()
            } else if let drawn = body["shown"] as? String {
                endWords()
                parent.onShown(drawn.isEmpty ? nil : drawn)
            } else if body["grab"] as? Bool == true {
                dragOut.arm()
            } else if body["beside"] as? Bool == true {
                parent.onClick?()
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
            endWords()
            parent.onShown(nil)
            webView.reload()
        }
    }
}

/// Drags the slide shown large out of its web page, onto another pane or window
/// (product owner, 2026-12-30: "dragging a slide to the other window still opens
/// spaces"). The page has the mouse, so the press is watched on its way there;
/// the slide says whether it was on nothing of its own (`grabScript`), and only
/// then does moving it pick the slide up.
@MainActor
final class SlideDragOut: NSObject, NSDraggingSource {
    private let dragged: () -> (destination: StudioWindowDestination, picture: NSImage?)?
    /// Let go where it was pressed.
    private let clicked: () -> Void
    private weak var view: NSView?
    private var monitor: Any?
    private var press: NSEvent?
    private var isArmed = false

    init(_ dragged: @escaping () -> (destination: StudioWindowDestination, picture: NSImage?)?, clicked: @escaping () -> Void = {}) {
        self.dragged = dragged
        self.clicked = clicked
    }

    func watch(_ view: NSView) {
        stop()
        self.view = view
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .leftMouseDragged, .leftMouseUp]) { [weak self] event in
            self?.heard(event) == true ? nil : event
        }
    }

    func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        press = nil
        isArmed = false
    }

    /// The press in hand was on nothing the slide uses.
    func arm() { isArmed = press != nil }

    /// True when the event picked the slide up, and is the page's no longer.
    private func heard(_ event: NSEvent) -> Bool {
        guard let view, let window = view.window else { return false }
        switch event.type {
        case .leftMouseDown:
            isArmed = false
            press = nil
            // On the page itself, not on something over it.
            guard event.window === window, event.clickCount < 2,
                  let hit = window.contentView?.superview?.hitTest(event.locationInWindow), hit.isDescendant(of: view) else { return false }
            press = event
            return false
        case .leftMouseDragged:
            guard isArmed, let press,
                  hypot(event.locationInWindow.x - press.locationInWindow.x, event.locationInWindow.y - press.locationInWindow.y) > 4,
                  let slide = dragged() else { return false }
            self.press = nil
            isArmed = false
            let item = NSDraggingItem(pasteboardWriter: StudioItemDragPayload.pasteboardItem(for: slide.destination))
            let at = view.convert(press.locationInWindow, from: nil)
            let picture = slide.picture ?? NSImage(systemSymbolName: Slide.symbolName, accessibilityDescription: nil)
            let shape = slide.picture?.size ?? NSSize(width: 16, height: 9)
            let size = NSSize(width: 200, height: shape.width > 0 ? 200 * shape.height / shape.width : 112)
            item.setDraggingFrame(NSRect(x: at.x - size.width / 2, y: at.y - size.height / 2, width: size.width, height: size.height), contents: picture)
            view.beginDraggingSession(with: [item], event: press, source: self)
            return true
        default:
            let isClick = isArmed && press != nil
            press = nil
            isArmed = false
            if isClick { clicked() }
            return false
        }
    }

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        context == .withinApplication ? .copy : []
    }

    /// The drag took the mouse-up, which the page is still waiting for.
    func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
        guard let view, let window = view.window, let up = NSEvent.mouseEvent(
            with: .leftMouseUp, location: window.convertPoint(fromScreen: screenPoint), modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil,
            eventNumber: 0, clickCount: 1, pressure: 0
        ) else { return }
        view.mouseUp(with: up)
    }
}
#endif
