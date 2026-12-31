import AppKit
import SwiftUI
import WebKit

/// A view that draws its own bar over selected words: the readers, a chat's
/// transcript, the Page editor. `SelectionChatBar` leaves those alone.
@MainActor
protocol OwnSelectionBar: NSView {}

extension FindablePDFView: OwnSelectionBar {}

/// Add to Chat over any other words selected in the app: the words under a
/// talk's slide, a card, a panel, a sheet, a web page. It watches the app's
/// windows rather than single views, so text added later has the bar without
/// anything being written for it. A view can say where its words come from
/// with `passageOrigin(_:)`; without that the chat still gets the words.
@MainActor
final class SelectionChatBar {
    static let shared = SelectionChatBar()

    private struct Passage {
        /// Read when a button is pressed: asking a web page earlier would hold
        /// the app up for every click in it.
        let text: () -> String
        let surrounding: String?
        /// In the window's coordinates.
        let rect: CGRect
        let origin: PassageOrigin?
        weak var window: NSWindow?
    }

    private var monitor: Any?
    private var observer: NSObjectProtocol?
    private var bar: NSHostingView<ReaderSelectionPill>?
    private var passage: Passage?
    private var pressed: (point: CGPoint, window: Int)?
    private var pendingCheck: Task<Void, Never>?

    /// Once per process; later calls do nothing.
    func install() {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(
            matching: [.leftMouseDown, .leftMouseUp, .rightMouseDown, .scrollWheel, .keyDown]
        ) { [weak self] event in
            MainActor.assumeIsolated { self?.note(event) }
            return event
        }
        // An AppKit text view follows the mouse in a loop of its own, so its
        // mouse-up never reaches the monitor. This is posted as the drag ends.
        observer = NotificationCenter.default.addObserver(
            forName: NSTextView.didChangeSelectionNotification, object: nil, queue: .main
        ) { [weak self] note in
            MainActor.assumeIsolated {
                guard let self, let view = note.object as? NSTextView, !view.isEditable,
                      let window = view.window, window.firstResponder === view else { return }
                self.check(window, from: nil)
            }
        }
    }

    // MARK: Watching

    private func note(_ event: NSEvent) {
        switch event.type {
        case .leftMouseDown, .rightMouseDown:
            if let bar, !bar.isHidden, bar.window === event.window,
               bar.bounds.contains(bar.convert(event.locationInWindow, from: nil)) { return }
            hide()
            pressed = event.type == .leftMouseDown ? (event.locationInWindow, event.windowNumber) : nil
        case .leftMouseUp:
            guard let window = event.window, let pressed, pressed.window == event.windowNumber else { return }
            self.pressed = nil
            let up = event.locationInWindow
            // A press that neither moved nor was a double click selects nothing.
            guard event.clickCount > 1 || event.modifierFlags.contains(.shift)
                    || hypot(up.x - pressed.point.x, up.y - pressed.point.y) > 3 else { return }
            check(window, from: (pressed.point, up))
        case .scrollWheel:
            if passage?.window === event.window { hide() }
        case .keyDown:
            let command = event.modifierFlags.contains(.command)
            // ⇧⌘K and ⌘C act on the words, so the bar stays for them.
            if !command { hide() }
            let selects = command ? event.charactersIgnoringModifiers == "a"
                : event.modifierFlags.contains(.shift) && event.specialKey.map(Self.arrows.contains) == true
            if selects, let window = event.window { check(window, from: nil) }
        default:
            break
        }
    }

    private static let arrows: Set<NSEvent.SpecialKey> = [.leftArrow, .rightArrow, .upArrow, .downArrow]

    /// Looks for selected words once the event has been handled. A web page
    /// tells the app of its selection a little later than text of the app.
    private func check(_ window: NSWindow, from drag: (down: CGPoint, up: CGPoint)?) {
        pendingCheck?.cancel()
        pendingCheck = Task { [weak self, weak window] in
            for wait in [60, 200] {
                try? await Task.sleep(for: .milliseconds(wait))
                guard !Task.isCancelled, let self, let window else { return }
                if let found = self.passage(in: window, from: drag) {
                    self.show(found, in: window)
                    return
                }
            }
            self?.hide()
        }
    }

    // MARK: Reading the selection

    private func passage(in window: NSWindow, from drag: (down: CGPoint, up: CGPoint)?) -> Passage? {
        // An alert's words are not something to chat about.
        guard NSApp.modalWindow == nil, let responder = window.firstResponder as? NSView else { return nil }
        let chain = Array(sequence(first: responder, next: { $0.superview }))
        guard !chain.contains(where: { $0 is any OwnSelectionBar }) else { return nil }

        let view: NSView
        let text: () -> String
        var surrounding: String?
        var rect: CGRect?
        if let page = chain.lazy.compactMap({ $0 as? WKWebView }).first {
            guard Self.hasPlainSelection(page) else { return nil }
            view = page
            text = { [weak page] in page.map(Self.selectedText) ?? "" }
        } else if let textView = responder as? NSTextView {
            // Words being written stay with their field.
            let range = textView.selectedRange()
            guard !textView.isEditable, range.length > 0 else { return nil }
            let words = (textView.string as NSString).substring(with: range)
            guard Self.hasWords(words) else { return nil }
            view = textView
            text = { words }
            surrounding = textView.string
            rect = Self.rect(of: range, in: textView, window: window)
        } else {
            // Selectable SwiftUI text on macOS 27: a view of its own per text,
            // which answers for its selection to accessibility.
            guard let words = responder.accessibilitySelectedText(), Self.hasWords(words) else { return nil }
            view = responder
            text = { words }
            surrounding = responder.accessibilityValue() as? String
        }

        let shown = view.convert(view.visibleRect, to: nil)
        if let drag {
            // Selected before and still selected, while the press was elsewhere.
            guard shown.contains(drag.down) else { return nil }
            rect = rect ?? Self.rect(from: drag.down, to: drag.up).intersection(shown)
        }
        let place = rect ?? CGRect(x: shown.minX, y: shown.maxY - 1, width: shown.width, height: 1)
        return Passage(
            text: text, surrounding: surrounding, rect: place,
            origin: PassageOriginView.origin(at: CGPoint(x: place.midX, y: place.midY), in: window), window: window
        )
    }

    private static func hasWords(_ text: String) -> Bool {
        !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// Where the words are, going by the pointer: the line it went down on,
    /// the one it came up on and those between.
    static func rect(from down: CGPoint, to up: CGPoint) -> CGRect {
        CGRect(x: min(down.x, up.x), y: min(down.y, up.y), width: max(abs(down.x - up.x), 1), height: abs(down.y - up.y))
            .insetBy(dx: 0, dy: -10)
    }

    private static func rect(of range: NSRange, in view: NSTextView, window: NSWindow) -> CGRect? {
        let first = view.firstRect(forCharacterRange: NSRange(location: range.location, length: 1), actualRange: nil)
        let last = view.firstRect(forCharacterRange: NSRange(location: NSMaxRange(range) - 1, length: 1), actualRange: nil)
        guard first.height > 0, last.height > 0 else { return nil }
        let shown = view.convert(view.visibleRect, to: nil)
        let rect = window.convertFromScreen(first.union(last)).intersection(shown)
        return rect.isNull ? nil : rect
    }

    // MARK: Web pages

    /// WebKit answers to the old name of plain text only.
    private static let pageText = NSPasteboard.PasteboardType("NSStringPboardType")

    /// Words selected in a page that has no bar of its own, outside a field
    /// being written in. WebKit knows this without asking the page.
    private static func hasPlainSelection(_ page: WKWebView) -> Bool {
        guard page.validRequestor(forSendType: pageText, returnType: nil) != nil,
              page.validRequestor(forSendType: pageText, returnType: pageText) == nil,
              BrowserSitePage.siteID(of: page.url) == nil else { return false }
        return !page.configuration.userContentController.userScripts.contains { script in
            // A Browser tab carries the site's script on every page; the
            // address above says whether it runs.
            ownBarMarks.contains(where: script.source.contains) && !script.source.contains("location.port ===")
        }
    }

    /// Set by the scripts that draw a bar inside the page:
    /// `ReaderSelectionCalloutJavaScript`, `LinkedDocWebView.selectionCalloutScript`.
    private static let ownBarMarks = ["foreverLMReaderUserSelectionInstalled", "__foreverlmSiteSelectionInstalled"]

    /// The words as the page would hand them to a Service, from whichever
    /// frame holds them, on a pasteboard of their own.
    private static func selectedText(in page: WKWebView) -> String {
        let selector = NSSelectorFromString("writeSelectionToPasteboard:types:")
        guard page.responds(to: selector), let method = page.method(for: selector) else { return "" }
        typealias Write = @convention(c) (AnyObject, Selector, NSPasteboard, NSArray) -> Bool
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        guard unsafeBitCast(method, to: Write.self)(page, selector, pasteboard, [pageText.rawValue] as NSArray) else { return "" }
        return pasteboard.string(forType: pageText) ?? pasteboard.string(forType: .string) ?? ""
    }

    // MARK: The bar

    private func show(_ found: Passage, in window: NSWindow) {
        // Over the window's content, beside it rather than in it: a SwiftUI
        // view does not expect views it did not make.
        guard let content = window.contentView, let frame = content.superview else { return }
        hide()
        passage = found
        let asksBeside = found.origin?.sourceID != nil && found.origin?.isReader == true
        let pill = NSHostingView(rootView: ReaderSelectionPill(
            chatLabel: "Add to Chat",
            chatAction: { [weak self] in self?.addToChat() },
            sideChatAction: asksBeside ? { [weak self] in self?.openSideChat() } : nil,
            highlightAction: nil
        ))
        let size = pill.fittingSize
        let area = content.convert(content.bounds, to: nil)
        // A reference card draws its highlight colours above the words.
        let below = window.firstResponder is ReferenceTextView
        let origin = Self.barOrigin(over: found.rect, size: size, in: area, below: below)
        pill.frame = frame.convert(CGRect(origin: origin, size: size), from: nil)
        frame.addSubview(pill, positioned: .above, relativeTo: nil)
        bar = pill
    }

    /// Over the words where there is room, else under them, and always inside
    /// `area`. Window coordinates, which grow upward.
    static func barOrigin(over words: CGRect, size: CGSize, in area: CGRect, below: Bool = false) -> CGPoint {
        let gap: CGFloat = 8, margin: CGFloat = 8
        let x = max(area.minX + margin, min(words.midX - size.width / 2, area.maxX - size.width - margin))
        var y = words.maxY + gap
        if below { y = words.minY - gap - size.height - 32 }
        if y + size.height > area.maxY - margin { y = words.minY - gap - size.height }
        return CGPoint(x: x, y: max(area.minY + margin, min(y, area.maxY - size.height - margin)))
    }

    private func hide() {
        pendingCheck?.cancel()
        bar?.removeFromSuperview()
        bar = nil
        passage = nil
    }

    // MARK: Actions

    /// ⇧⌘K: the words the bar is over go to Chat. False when the window in
    /// use shows no bar, and the shortcut does what it does otherwise.
    func takesChatShortcut() -> Bool {
        guard passage?.window?.isKeyWindow == true else { return false }
        addToChat()
        return true
    }

    private func addToChat() {
        guard let passage, let window = passage.window, let vm = AppModelBridge.studio else { return }
        let text = passage.text()
        hide()
        guard Self.hasWords(text) else {
            vm.showToast("Those words could not be read")
            return
        }
        if let quote = passage.origin?.quote {
            quote(text)
            return
        }
        vm.inWindow(Self.studioWindow(of: window)) {
            if let origin = passage.origin, let sourceID = origin.sourceID, origin.isReader {
                vm.requestReaderSelectionExplanation(sourceID: sourceID, selectedText: text, place: origin.place)
                return
            }
            let sourceID = passage.origin?.sourceID.map(vm.canonicalSourceID)
            let title = [sourceID.flatMap { vm.articlesById[$0]?.title } ?? Self.title(of: window), passage.origin?.place]
                .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", ")
            let surrounding = passage.surrounding.flatMap { $0.count <= 6_000 ? $0 : nil }
            vm.openCenterTabBeside(.chat)
            vm.requestChatAboutPassage(ReaderSelectionExplanationRequest(
                sourceIDs: sourceID.map { [$0] } ?? [],
                selectedText: text.trimmingCharacters(in: .whitespacesAndNewlines),
                contextTitle: title.isEmpty ? "Text shown in ForeverLM" : title,
                contextExcerpt: surrounding
            ))
        }
    }

    private func openSideChat() {
        guard let passage, let window = passage.window, let sourceID = passage.origin?.sourceID,
              let vm = AppModelBridge.studio else { return }
        let text = passage.text()
        hide()
        vm.inWindow(Self.studioWindow(of: window)) {
            vm.openReaderSideChat(
                sourceID: sourceID, passage: text,
                markOnScreen: window.convertToScreen(passage.rect), windowNumber: window.windowNumber
            )
        }
    }

    /// The page open in the pane the words are in, where that is a web page.
    private static func title(of window: NSWindow) -> String? {
        var view = window.firstResponder as? NSView
        while let shown = view, !(shown is WKWebView) { view = shown.superview }
        guard let page = view as? WKWebView else { return nil }
        let address = page.url.flatMap { ["http", "https"].contains($0.scheme?.lowercased() ?? "") ? $0.absoluteString : nil }
        return [page.title, address].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", ")
    }

    /// The Studio window a popover or a sheet belongs to, or the window itself.
    private static func studioWindow(of window: NSWindow) -> StudioWindowState? {
        for candidate in sequence(first: window, next: { $0.sheetParent ?? $0.parent }) {
            if let state = StudioWindowRegistry.shared.states.first(where: {
                StudioWorkspaceWindowCoordinator.shared.window(for: $0) === candidate
            }) { return state }
        }
        return nil
    }
}

// MARK: - Where words come from

/// What a view tells the chat about words selected in it.
struct PassageOrigin {
    var sourceID: String?
    /// Where in the source: "slide 13 of 50, at 10:45".
    var place: String?
    /// The words are in the Reader, which can open a side chat over them.
    var isReader = false
    /// A chat's own words become a quote in that chat.
    var quote: ((String) -> Void)?
}

extension View {
    /// Says where the words in this view come from. The smallest view around
    /// a selection that says so wins.
    func passageOrigin(_ origin: PassageOrigin) -> some View {
        background { PassageOriginMarker(origin: origin).accessibilityHidden(true) }
    }
}

private struct PassageOriginMarker: NSViewRepresentable {
    let origin: PassageOrigin
    @Environment(\.studioPaneTabIsShown) private var paneTabIsShown

    func makeNSView(context: Context) -> PassageOriginView { PassageOriginView() }

    func updateNSView(_ view: PassageOriginView, context: Context) {
        view.origin = paneTabIsShown ? origin : nil
    }
}

final class PassageOriginView: NSView {
    fileprivate var origin: PassageOrigin?

    private static let onScreen = NSHashTable<PassageOriginView>.weakObjects()

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil { Self.onScreen.remove(self) } else { Self.onScreen.add(self) }
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    static func origin(at point: CGPoint, in window: NSWindow) -> PassageOrigin? {
        onScreen.allObjects
            .filter { $0.origin != nil && $0.window === window && !$0.isHiddenOrHasHiddenAncestor }
            .map { (view: $0, frame: $0.convert($0.bounds, to: nil)) }
            .filter { $0.frame.contains(point) }
            .min { $0.frame.width * $0.frame.height < $1.frame.width * $1.frame.height }?
            .view.origin
    }
}
