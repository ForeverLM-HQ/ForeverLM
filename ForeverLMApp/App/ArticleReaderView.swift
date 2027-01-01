#if os(macOS)
import AppKit
import Combine
import SwiftUI
import WebKit

enum ArticleMathRendering {
    static let injectionScript = """
    (function() {
        function hasLikelyMath() {
            var body = document.body;
            if (!body) { return false; }
            var text = body.innerText || '';
            return /(\\$\\$|\\\\\\(|\\\\\\[|\\\\begin\\{|\\\\frac|\\\\cdot|\\\\sum|\\\\int|\\\\epsilon|\\\\alpha|\\\\beta|\\\\gamma|\\\\delta|\\\\theta|\\\\lambda|\\\\mu|\\\\pi|\\\\sigma|\\\\sim|[^\\\\]\\$[^\\s\\$][\\s\\S]{0,180}[^\\\\]\\$)/.test(text);
        }

        function typesetMath() {
            if (window.MathJax && window.MathJax.typesetPromise) {
                window.MathJax.typesetPromise().catch(function(error) {
                    console.warn('[ForeverLM] MathJax typeset failed', error);
                });
            }
        }

        if (window.foreverLMMathRenderingInstalled) {
            typesetMath();
            return;
        }
        if (!hasLikelyMath()) { return; }

        window.foreverLMMathRenderingInstalled = true;
        window.MathJax = window.MathJax || {};
        window.MathJax.tex = Object.assign({}, window.MathJax.tex || {}, {
            inlineMath: [['$', '$'], ['\\\\(', '\\\\)']],
            displayMath: [['$$', '$$'], ['\\\\[', '\\\\]']],
            processEscapes: true
        });
        window.MathJax.options = Object.assign({}, window.MathJax.options || {}, {
            skipHtmlTags: ['script', 'noscript', 'style', 'textarea', 'pre', 'code'],
            ignoreHtmlClass: 'tex2jax_ignore'
        });

        if (window.MathJax && window.MathJax.typesetPromise) {
            typesetMath();
        } else if (!document.getElementById('foreverlm-mathjax-script')) {
            var script = document.createElement('script');
            script.id = 'foreverlm-mathjax-script';
            script.async = true;
            script.src = 'https://cdn.jsdelivr.net/npm/mathjax@3/es5/tex-chtml.js';
            script.onload = typesetMath;
            (document.head || document.documentElement).appendChild(script);
        }

        var pendingTypeset = null;
        function scheduleTypeset() {
            if (pendingTypeset) { clearTimeout(pendingTypeset); }
            pendingTypeset = setTimeout(function() {
                pendingTypeset = null;
                typesetMath();
            }, 350);
        }

        setTimeout(typesetMath, 800);
        setTimeout(typesetMath, 1800);
        if (document.body && window.MutationObserver) {
            new MutationObserver(scheduleTypeset).observe(document.body, {
                childList: true,
                subtree: true,
                characterData: true
            });
        }
    })();
    """
}

// MARK: - Article Reader View

/// The browser-history surface the reader chrome controls. Keeping the small
/// contract separate from `WKWebView` lets the state and its toolbar actions be
/// exercised without constructing a live web process.
@MainActor
protocol ArticleReaderNavigationTarget: AnyObject {
    var readerCanGoBack: Bool { get }
    var readerCanGoForward: Bool { get }
    var readerCurrentURL: URL? { get }

    @discardableResult func navigateReaderBack() -> Bool
    @discardableResult func navigateReaderForward() -> Bool
}

@MainActor
extension WKWebView: ArticleReaderNavigationTarget {
    var readerCanGoBack: Bool { backForwardList.backItem != nil }
    var readerCanGoForward: Bool { backForwardList.forwardItem != nil }
    var readerCurrentURL: URL? { url }

    @discardableResult
    func navigateReaderBack() -> Bool {
        navigateReader(to: backForwardList.backItem)
    }

    @discardableResult
    func navigateReaderForward() -> Bool {
        navigateReader(to: backForwardList.forwardItem)
    }

    /// Navigate to the exact history item represented by the enabled toolbar
    /// state. A page can change its history between SwiftUI's render and the
    /// click; if WebKit rejects that item, loading its URL still honors the
    /// user's action instead of leaving an enabled button as a silent no-op.
    private func navigateReader(to item: WKBackForwardListItem?) -> Bool {
        guard let item else { return false }
        stopLoading()
        if go(to: item) != nil { return true }
        return load(URLRequest(url: item.url)) != nil
    }
}

/// A WKWebView-based article reader for the Studio detail pane.
/// Shows the actual rendered webpage instead of extracted text, with a browser-like toolbar
/// and text selection → card generation support.
@MainActor
@Observable
final class ArticleReaderChromeState {
    private(set) var canGoBack = false
    private(set) var canGoForward = false
    var currentURL: URL?

    /// The navigation surface currently represented by this chrome. Keeping it here
    /// makes the action and its enabled state one piece of state: an outgoing
    /// reader can no longer clear a closure after the incoming reader has already
    /// published `canGoBack = true`.
    @ObservationIgnored private weak var navigationTarget: (any ArticleReaderNavigationTarget)?

    var hasNavigationTarget: Bool {
        navigationTarget != nil
    }

    func liveBrowserURL() -> URL? {
        navigationTarget?.readerCurrentURL
    }

    func bindNavigation(to target: any ArticleReaderNavigationTarget) {
        navigationTarget = target
        updateNavigationState(from: target)
    }

    /// Identity-checking matters during source switches: dismantling the old
    /// representable may happen after the replacement has bound its WebView.
    func unbindNavigation(from target: any ArticleReaderNavigationTarget) {
        guard navigationTarget === target else { return }
        navigationTarget = nil
        canGoBack = false
        canGoForward = false
    }

    func updateNavigationState(
        from target: any ArticleReaderNavigationTarget,
        currentURL: URL? = nil
    ) {
        guard navigationTarget === target else { return }
        canGoBack = target.readerCanGoBack
        canGoForward = target.readerCanGoForward
        let resolvedURL = currentURL ?? target.readerCurrentURL
        if let resolvedURL, resolvedURL.hasWebScheme {
            self.currentURL = resolvedURL
        }
    }

    func goBack() {
        guard let target = navigationTarget else { return }
        guard target.readerCanGoBack, target.navigateReaderBack() else {
            updateNavigationState(from: target)
            return
        }
        updateNavigationState(from: target)
    }

    func goForward() {
        guard let target = navigationTarget else { return }
        guard target.readerCanGoForward, target.navigateReaderForward() else {
            updateNavigationState(from: target)
            return
        }
        updateNavigationState(from: target)
    }

    func reset() {
        canGoBack = false
        canGoForward = false
        currentURL = nil
        navigationTarget = nil
    }
}

enum ArticleReaderZoom {
    static let minScale: CGFloat = 0.7
    static let maxScale: CGFloat = 1.8
    static let defaultScale: CGFloat = 1.0
    static let step: CGFloat = 0.1
    static let tolerance: CGFloat = 0.001

    static func clamped(_ scale: CGFloat) -> CGFloat {
        min(max(scale, minScale), maxScale)
    }

    static func differs(_ lhs: CGFloat, _ rhs: CGFloat) -> Bool {
        abs(lhs - rhs) > tolerance
    }

    @MainActor
    static func apply(_ scale: CGFloat, to webView: WKWebView) {
        let clamped = clamped(scale)
        guard differs(webView.pageZoom, clamped) else { return }
        ReaderPinchAnchor.setPageZoom(clamped, of: webView)
    }
}

/// Back/forward control for reader toolbars, wherever the toolbar is mounted.
///
/// Docked in a Studio window the row hangs in the titlebar band. There an
/// `NSButton` — the previous form of this control — lit up under the pointer
/// (its tracking area still fired) but never received the mouse-down: AppKit's
/// `hitTest(_:)` returns SwiftUI's hosting view for a point in the band and the
/// press became a window drag, so Back looked live and did nothing. On the
/// shipped 0.10.0 (50) that was every Back press while reading a book. The band
/// host says so through `studioTitlebarBandControls`, and this then renders a
/// `TitlebarBandButton`, whose surface the titlebar mouse router delivers the
/// click to. The pop-out reader's `NSToolbar` and in-flow toolbars keep the
/// native button, which works there.
struct ReaderNavigationButton: View {
    let systemImage: String
    let title: String?
    let help: String
    let isEnabled: Bool
    let action: () -> Void

    @Environment(\.studioTitlebarBandControls) private var onTitlebarBand

    init(
        systemImage: String,
        title: String? = nil,
        help: String,
        isEnabled: Bool,
        action: @escaping () -> Void
    ) {
        self.systemImage = systemImage
        self.title = title
        self.help = help
        self.isEnabled = isEnabled
        self.action = action
    }

    var body: some View {
        if onTitlebarBand {
            TitlebarBandButton(
                help: help,
                accessibilityIdentifier: ReaderTitlebarActionButton.accessibilityIdentifier(forSystemImage: systemImage),
                controlSize: StudioPanelChrome.readerCloseButtonSize,
                controlWidth: ReaderTitlebarActionButton.bandControlWidth(
                    title: title,
                    controlSize: StudioPanelChrome.readerCloseButtonSize
                ),
                isEnabled: isEnabled,
                action: action
            ) {
                ReaderTitlebarActionLabel(systemImage: systemImage, title: title, isEnabled: isEnabled)
            }
        } else {
            ReaderNavigationNativeButton(
                systemImage: systemImage,
                title: title,
                help: help,
                isEnabled: isEnabled,
                action: action
            )
        }
    }
}

/// The SwiftUI-drawn face of a band-mounted reader action: the same 12pt medium
/// symbol and secondary/tertiary tint `ReaderTitlebarActionButton` paints, so
/// the control looks identical whichever surface owns the click.
struct ReaderTitlebarActionLabel: View {
    let systemImage: String
    let title: String?
    let isEnabled: Bool

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: systemImage)
                .font(.system(size: 12, weight: .medium))
            if let title, !title.isEmpty {
                Text(title)
                    .font(.system(size: NSFont.smallSystemFontSize, weight: .medium))
                    .lineLimit(1)
            }
        }
        .foregroundStyle(isEnabled ? Color.secondary : Color(nsColor: .tertiaryLabelColor))
    }
}

/// The native form of `ReaderNavigationButton`, for toolbars outside the
/// titlebar band: an `NSButton` that owns its hit target and refuses window
/// dragging.
struct ReaderNavigationNativeButton: NSViewRepresentable {
    let systemImage: String
    var title: String? = nil
    let help: String
    let isEnabled: Bool
    let action: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(action: action)
    }

    func makeNSView(context: Context) -> ReaderTitlebarActionButton {
        let button = ReaderTitlebarActionButton()
        button.target = context.coordinator
        button.action = #selector(Coordinator.performAction(_:))
        return button
    }

    func updateNSView(_ button: ReaderTitlebarActionButton, context: Context) {
        // Hidden with its pane tab when kept behind another (`StudioKeptPaneTabs`).
        StudioKeptPaneTabs.apply(isShown: context.environment.studioPaneTabIsShown, to: button)
        context.coordinator.action = action
        button.configure(
            systemImage: systemImage,
            title: title,
            help: help,
            isEnabled: isEnabled,
            accessibilityIdentifier: ReaderTitlebarActionButton.accessibilityIdentifier(forSystemImage: systemImage)
        )
    }

    @MainActor
    final class Coordinator: NSObject {
        var action: () -> Void

        init(action: @escaping () -> Void) {
            self.action = action
        }

        @objc func performAction(_ sender: NSButton) {
            action()
        }
    }
}

/// Whether a loaded URL is still the document a source names.
///
/// Split out of the reader's coordinator so it can be tested: a publisher's
/// sign-in round trip returns to the article with query it added, and the
/// reader has to recognise that page as the source's own before it saves what
/// it renders.
enum ArticleReaderPageIdentity {
    /// True when `url` names the same document as `sourceURL` and differs only
    /// by query the site added. A source URL that carries its own query is
    /// refused: on a site that addresses documents as `?id=…`, a different
    /// query is a different document.
    static func isSameDocumentIgnoringAddedQuery(_ url: URL?, sourceURL: URL?) -> Bool {
        guard let url, let sourceURL,
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              let parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let sourceParts = URLComponents(url: sourceURL, resolvingAgainstBaseURL: false),
              sourceParts.query == nil,
              let host = parts.host?.lowercased(),
              let sourceHost = sourceParts.host?.lowercased() else { return false }
        guard host == sourceHost else { return false }
        return normalizedPath(parts.path) == normalizedPath(sourceParts.path)
    }

    /// A trailing slash is not a different document.
    private static func normalizedPath(_ path: String) -> String {
        var trimmed = path
        while trimmed.count > 1, trimmed.hasSuffix("/") { trimmed.removeLast() }
        return trimmed.isEmpty ? "/" : trimmed
    }
}

/// A Reader owns one source document; the Browser owns navigation beyond it.
/// A fragment jump (and a publisher-added query on the source URL) stays in
/// the Reader because it is still a location within the source. An HTTP(S)
/// destination that names another document goes to the Browser.
enum ReaderWebLinkRouting {
    static func opensInBrowser(_ destination: URL?, sourceDocument: URL?) -> Bool {
        guard let destination, destination.hasWebScheme else { return false }
        guard let sourceDocument else { return true }
        if sameDocument(destination, sourceDocument) { return false }
        return !ArticleReaderPageIdentity.isSameDocumentIgnoringAddedQuery(
            destination,
            sourceURL: sourceDocument
        )
    }

    private static func sameDocument(_ lhs: URL, _ rhs: URL) -> Bool {
        if lhs == rhs { return true }
        var lhsParts = URLComponents(url: lhs, resolvingAgainstBaseURL: false)
        var rhsParts = URLComponents(url: rhs, resolvingAgainstBaseURL: false)
        lhsParts?.fragment = nil
        rhsParts?.fragment = nil
        return lhsParts?.url == rhsParts?.url
    }
}

#endif

// MARK: - Reading view

/// Asks for the learner's words and makes their reading version of an article
/// (`ArticleReadingViewService`). One run per source at a time; the Reader
/// redraws on its own when the saved view changes.
@MainActor
@Observable
final class ArticleReadingViewMaker {
    static let shared = ArticleReadingViewMaker()

    private(set) var making: Set<String> = []

    func askAndMake(for article: StudioArticle) {
        guard !making.contains(article.id) else { return }
        let alert = NSAlert()
        alert.messageText = "How do you want to read this?"
        alert.informativeText = "Say it in your own words. The article itself is not changed, and you can switch back to the original any time."
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 380, height: 24))
        field.placeholderString = "Remove the inline citations"
        field.stringValue = ArticleReadingViewStore.load(sourceID: article.id)?.instruction
            ?? "Remove the inline citations"
        alert.accessoryView = field
        alert.addButton(withTitle: "Make Reading View")
        alert.addButton(withTitle: "Cancel")
        AppModal.show(alert) { [weak self] response in
            guard response == .alertFirstButtonReturn else { return }
            self?.make(article, instruction: field.stringValue)
        }
    }

    func make(_ article: StudioArticle, instruction: String) {
        guard !making.contains(article.id) else { return }
        making.insert(article.id)
        Task { [weak self] in
            defer { self?.making.remove(article.id) }
            do {
                let view = try await ArticleReadingViewService.make(
                    sourceID: article.id,
                    title: article.title,
                    instruction: instruction
                )
                if view.removals.isEmpty {
                    Self.tell("Nothing to Hide", "The model found nothing in this article that matches “\(view.instruction)”.")
                }
            } catch {
                Self.tell("Couldn’t Make a Reading View", error.localizedDescription)
            }
        }
    }

    private static func tell(_ title: String, _ message: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.addButton(withTitle: "OK")
        AppModal.show(alert)
    }
}

/// The ⋯ menu's reading-view items for an article.
struct ArticleReadingViewMenuItems: View {
    let article: StudioArticle

    var body: some View {
        let maker = ArticleReadingViewMaker.shared
        let isMaking = maker.making.contains(article.id)
        let view = ArticleReadingViewStore.load(sourceID: article.id)

        Button {
            maker.askAndMake(for: article)
        } label: {
            Label(isMaking ? "Making Reading View…" : "Reading View…", systemImage: "text.badge.minus")
        }
        .disabled(isMaking)

        if let view {
            Button {
                ArticleReadingViewStore.setShown(!view.isShown, sourceID: article.id)
            } label: {
                Label(
                    view.isShown ? "Show Original" : "Show My Reading View",
                    systemImage: view.isShown ? "doc.plaintext" : "text.badge.checkmark"
                )
            }
            Button {
                ArticleReadingViewStore.remove(sourceID: article.id)
            } label: {
                Label("Remove Reading View", systemImage: "trash")
            }
        }
    }
}

extension URL {
    /// Whether the address is an http or https link, the kind a reader can
    /// hand to a browser.
    var hasWebScheme: Bool {
        guard let scheme = scheme?.lowercased() else { return false }
        return scheme == "http" || scheme == "https"
    }
}

// MARK: - A paper's reading view

/// Makes a paper's reading view when the learner asks for one in the Reader's
/// ⋯ menu (`PaperReadingViewService`). One run per paper at a time; the
/// Reader redraws on its own when the saved view changes.
@MainActor
@Observable
final class PaperReadingViewMaker {
    static let shared = PaperReadingViewMaker()

    private(set) var making: Set<String> = []

    func make(_ article: StudioArticle) {
        guard !making.contains(article.id) else { return }
        making.insert(article.id)
        Task { [weak self] in
            defer { self?.making.remove(article.id) }
            do {
                // The click is the learner's ask: the two passes are theirs,
                // not background work.
                try await AIUsageAttribution.$learnerAsked.withValue(true) {
                    _ = try await PaperReadingViewService.make(sourceID: article.id, title: article.title)
                }
            } catch {
                Self.tell("Couldn’t Make a Reading View", error.localizedDescription)
            }
        }
    }

    func setShown(_ shown: Bool, for article: StudioArticle) {
        do {
            try PaperReadingViewStore.setShown(shown, sourceID: article.id)
        } catch {
            Self.tell("Couldn’t Switch the Reading View", error.localizedDescription)
        }
    }

    func remove(for article: StudioArticle) {
        do {
            try PaperReadingViewStore.remove(sourceID: article.id)
        } catch {
            Self.tell("Couldn’t Remove the Reading View", error.localizedDescription)
        }
    }

    private static func tell(_ title: String, _ message: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.addButton(withTitle: "OK")
        AppModal.show(alert)
    }
}

/// The ⋯ menu's reading-view items for a paper: make one, switch between it
/// and the PDF, remove it.
struct PaperReadingViewMenuItems: View {
    let article: StudioArticle

    var body: some View {
        let maker = PaperReadingViewMaker.shared
        let isMaking = maker.making.contains(article.id)
        let view = PaperReadingViewStore.load(sourceID: article.id)

        if let view {
            Button {
                maker.setShown(!view.isShown, for: article)
            } label: {
                Label(
                    view.isShown ? "Show PDF" : "Show Reading View",
                    systemImage: view.isShown ? "doc.richtext" : "text.justify.left"
                )
            }
            Button {
                maker.make(article)
            } label: {
                Label(isMaking ? "Making Reading View…" : "Make Reading View Again", systemImage: "arrow.clockwise")
            }
            .disabled(isMaking)
            Button {
                maker.remove(for: article)
            } label: {
                Label("Remove Reading View", systemImage: "trash")
            }
        } else {
            Button {
                maker.make(article)
            } label: {
                Label(isMaking ? "Making Reading View…" : "Reading View", systemImage: "text.justify.left")
            }
            .disabled(isMaking)
            .help("Re-sets the paper's text as one column, its citations as superscript numbers")
        }
    }
}

/// A paper's Reader: its reading view while one is shown, else its PDF. A
/// source that is not a paper always shows `pdf`.
struct PaperReaderSwitch<PDF: View>: View {
    let article: StudioArticle
    let zoomScale: CGFloat
    @ViewBuilder let pdf: () -> PDF

    /// Bumped when this paper's reading view is made, switched or removed,
    /// so the store is asked again.
    @State private var changes = 0

    var body: some View {
        Group {
            if article.sourceType == .paper,
               let readingView = PaperReadingViewStore.load(sourceID: article.id),
               readingView.isShown {
                PaperReadingViewPane(article: article, readingView: readingView, zoomScale: zoomScale)
            } else {
                pdf()
            }
        }
        .id(changes)
        .onReceive(NotificationCenter.default.publisher(for: .paperReadingViewChanged)) { note in
            guard note.userInfo?["sourceID"] as? String == article.id else { return }
            changes += 1
        }
    }
}

/// The paper as one column of text: headings, paragraphs, and each citation
/// as superscript numbers that open the reference they name.
struct PaperReadingViewPane: View {
    let article: StudioArticle
    let readingView: PaperReadingView
    let zoomScale: CGFloat

    @Environment(StudioViewModel.self) private var vm
    @Environment(\.readerOpensCitedSource) private var opensCitedSource
    @Environment(StudioWindowState.self) private var windowState: StudioWindowState?
    @Environment(\.studioPaneGroupID) private var paneGroupID
    @State private var rows: [Row] = []
    @State private var index: PaperReferenceIndex?
    @State private var shown: Shown?

    struct Row: Identifiable {
        let id: Int
        let isHeading: Bool
        let text: AttributedString
    }

    /// The reference a clicked number opened, and the paragraph it is in.
    struct Shown: Equatable {
        let row: Int
        let ordinal: Int
        let number: Int
    }

    private static let citationScheme = "foreverlm-citation"
    private var bodySize: CGFloat { 15 * zoomScale }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 14 * zoomScale) {
                ForEach(rows) { row in
                    paragraph(row)
                }
            }
            .frame(maxWidth: 680 * zoomScale, alignment: .leading)
            .padding(.horizontal, 32)
            .padding(.vertical, 28)
            .frame(maxWidth: .infinity)
        }
        .background(Color(nsColor: .textBackgroundColor))
        .environment(\.openURL, OpenURLAction { url in
            guard url.scheme == Self.citationScheme else { return .systemAction }
            open(url)
            return .handled
        })
        .task(id: "\(article.id)|\(readingView.createdAt.timeIntervalSince1970)|\(zoomScale)") { await build() }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("reader.paperReadingView")
    }

    private func paragraph(_ row: Row) -> some View {
        Text(row.text)
            .font(.system(size: row.isHeading ? bodySize * 1.15 : bodySize, weight: row.isHeading ? .semibold : .regular))
            .lineSpacing(bodySize * 0.35)
            .textSelection(.enabled)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, row.isHeading ? 10 * zoomScale : 0)
            .popover(
                isPresented: Binding(
                    get: { shown?.row == row.id },
                    set: { if !$0, shown?.row == row.id { shown = nil } }
                ),
                arrowEdge: .trailing
            ) {
                if let shown, let reference = index?.reference(forNumber: shown.ordinal) {
                    PaperReadingReferenceCard(
                        reference: reference,
                        number: shown.number,
                        openSource: { sourceID in
                            self.shown = nil
                            if let opensCitedSource {
                                opensCitedSource(sourceID)
                            } else {
                                Task { await vm.selectReaderSource(sourceID) }
                            }
                        },
                        openAddedSource: { sourceID in
                            self.shown = nil
                            if let opensCitedSource {
                                opensCitedSource(sourceID)
                            } else {
                                let window = windowState ?? vm.activeWindowState
                                Task { await vm.openAddedSourceInNewTab(sourceID, inPane: paneGroupID, in: window) }
                            }
                        }
                    )
                    .environment(vm)
                }
            }
    }

    /// The rows as drawn: the stored paragraphs with the citations the
    /// paper's reference list can name turned into numbers.
    private func build() async {
        let index = await vm.paperReferenceIndex(forSource: article.id)
        let paragraphs = readingView.paragraphs
        let size = bodySize
        let built = await Task.detached(priority: .userInitiated) {
            let runs = PaperReadingViewBuilder.runs(of: paragraphs, index: index)
            return zip(paragraphs, runs).enumerated().map { offset, pair in
                Row(id: offset, isHeading: pair.0.isHeading, text: Self.attributed(pair.1, row: offset, size: size))
            }
        }.value
        guard !Task.isCancelled else { return }
        self.index = index
        rows = built
    }

    /// A paragraph's runs as text: each citation's numbers small and raised,
    /// each number a link naming its paragraph, its reference and itself.
    nonisolated static func attributed(_ runs: [PaperReadingRun], row: Int, size: CGFloat) -> AttributedString {
        var text = AttributedString()
        func raised(_ string: String) -> AttributedString {
            var piece = AttributedString(string)
            piece.swiftUI.font = .system(size: size * 0.66)
            piece.swiftUI.baselineOffset = size * 0.4
            return piece
        }
        for run in runs {
            switch run {
            case .text(let string):
                text.append(AttributedString(string))
            case .citation(let references):
                for (offset, reference) in references.enumerated() {
                    if offset > 0 { text.append(raised(",")) }
                    var number = raised(String(reference.number))
                    number.link = URL(string: "\(citationScheme)://\(row)/\(reference.ordinal)/\(reference.number)")
                    text.append(number)
                }
            }
        }
        return text
    }

    private func open(_ url: URL) {
        let parts = url.pathComponents.filter { $0 != "/" }
        guard let row = url.host.flatMap(Int.init), parts.count == 2,
              let ordinal = Int(parts[0]), let number = Int(parts[1]) else { return }
        shown = Shown(row: row, ordinal: ordinal, number: number)
    }
}

/// One reference, opened from its number in the reading view: who and what
/// it is, the way to it in the library (or into it), and its link.
private struct PaperReadingReferenceCard: View {
    let reference: PaperReference
    let number: Int
    let openSource: (String) -> Void
    /// Opens the paper the card just added, beside the one being read.
    let openAddedSource: (String) -> Void

    @Environment(StudioViewModel.self) private var vm
    @State private var status: ArtifactReferenceStatus?
    @State private var isAdding = false

    var body: some View {
        let summary = PaperReferenceSummary(entryText: reference.text, stored: reference)
        VStack(alignment: .leading, spacing: 8) {
            if let title = summary.title {
                VStack(alignment: .leading, spacing: 3) {
                    Text([String(number), summary.byline].compactMap { $0 }.joined(separator: " · "))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(title)
                        .font(.callout)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .textSelection(.enabled)
            } else {
                Text(reference.text)
                    .font(.callout)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let link = reference.linkURL {
                HStack(spacing: 12) {
                    action(href: link.absoluteString)
                    Spacer(minLength: 0)
                    Button { WebLinkOpening.open(link) } label: {
                        Label(ReaderReferenceLink.displayText(for: link), systemImage: "link")
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    .buttonStyle(.hoverWash(cornerRadius: 6, inset: -4))
                    .help("Open \(link.absoluteString)")
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
        }
        .frame(width: 360, alignment: .leading)
        .padding(12)
        .task(id: reference.id) {
            guard let href = reference.linkURL?.absoluteString else { return }
            status = await vm.referenceLibraryStatuses(for: [href])[href]
        }
    }

    @ViewBuilder
    private func action(href: String) -> some View {
        if isAdding {
            HStack(spacing: 6) {
                ProgressView().controlSize(.mini)
                Text("Adding…")
            }
            .fixedSize()
        } else if let status {
            switch status.state {
            case .inLibrary:
                if let sourceID = status.sourceID {
                    Button { openSource(sourceID) } label: { Label("Open", systemImage: "arrow.up.right") }
                        .buttonStyle(.hoverWash(cornerRadius: 6, inset: -4))
                        .fixedSize()
                }
            case .absent:
                Button { add(href) } label: { Label("Add to Library", systemImage: "plus") }
                    .buttonStyle(.hoverWash(cornerRadius: 6, inset: -4))
                    .fixedSize()
            case .failed:
                Text(status.message ?? "The paper could not be added.")
            case .adding, .requestable, .requested, .fulfillable:
                EmptyView()
            }
        }
    }

    private func add(_ href: String) {
        isAdding = true
        Task {
            let added = await vm.addReferenceToLibrary(href)
            isAdding = false
            status = added
            if added.state == .inLibrary, let sourceID = added.sourceID { openAddedSource(sourceID) }
        }
    }
}
