import SwiftUI
import WebKit

#if os(macOS)
import AppKit
#else
import UIKit
#endif

/// A story as a card's files hold it, ready to show: `story.json` read and mapped.
struct ConceptStorySite: Equatable, Sendable {
    let cardID: String
    /// The card's own address, `foreverlm-site://<id>/`.
    let address: URL
    let map: ConceptStoryMap
    /// Changes when any of the card's files does.
    let revision: String

    /// The small pictures of its cards, on the story's own ground.
    @MainActor
    func pictures() -> ConceptStoryPictures {
        ConceptStoryPictures(site: self, ground: ConceptStoryGround(map.story.ground).css(level: 4))
    }

    var stage: URL { ConceptStoryStage.url(site: address, drawings: map.story.drawings ?? []) }

    /// The story in a card's folder; nil where the card is a page like any other.
    static func read(cardID: String, address: URL, directory: URL, revision: String) async -> ConceptStorySite? {
        await Task.detached(priority: .userInitiated) {
            guard let data = try? Data(contentsOf: directory.appendingPathComponent(ConceptStory.fileName)),
                  let story = try? ConceptStory.decoded(data), !story.cards.isEmpty else { return nil }
            return ConceptStorySite(cardID: cardID, address: address, map: ConceptStoryMap(story), revision: revision)
        }.value
    }

    @MainActor
    fileprivate static func install(on configuration: WKWebViewConfiguration) {
        #if os(macOS)
        LocalSiteSchemeHandler.install(on: configuration)
        #else
        MobileLocalSiteSchemeHandler.install(on: configuration)
        #endif
    }
}

/// The open card's picture (`ConceptStoryStage`): one page for the whole story, which draws
/// another card's picture when the card changes.
struct ConceptStoryStageView {
    let site: ConceptStorySite
    let card: ConceptStory.Card
    let part: Int
    /// A sideways swipe over the picture: 1 for on, -1 for back.
    let turn: (Int) -> Void

    @MainActor
    func makeCoordinator() -> Coordinator { Coordinator() }

    @MainActor
    fileprivate func makePage(_ coordinator: Coordinator) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        configuration.preferences.javaScriptCanOpenWindowsAutomatically = false
        ConceptStorySite.install(on: configuration)
        configuration.userContentController.add(coordinator, name: ConceptStoryStage.messageName)
        let page = WKWebView(frame: .zero, configuration: configuration)
        page.navigationDelegate = coordinator
        update(page, coordinator)
        page.load(URLRequest(url: site.stage))
        return page
    }

    @MainActor
    fileprivate func update(_ page: WKWebView, _ coordinator: Coordinator) {
        coordinator.turn = turn
        coordinator.show(ConceptStoryStage.Picture(card), part: part, in: page)
    }

    @MainActor
    fileprivate static func close(_ page: WKWebView) {
        page.configuration.userContentController.removeScriptMessageHandler(forName: ConceptStoryStage.messageName)
        page.navigationDelegate = nil
    }

    @MainActor
    final class Coordinator: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
        var turn: (Int) -> Void = { _ in }
        private var isLoaded = false
        private var picture: ConceptStoryStage.Picture?
        private var part = 0

        func show(_ picture: ConceptStoryStage.Picture, part: Int, in page: WKWebView) {
            let isNew = picture != self.picture
            guard isNew || part != self.part else { return }
            self.picture = picture
            self.part = part
            guard isLoaded else { return }
            page.evaluateJavaScript(isNew ? ConceptStoryStage.show(picture, part: part) + ";0" : ConceptStoryStage.part(part) + ";0")
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            isLoaded = true
            if let picture { webView.evaluateJavaScript(ConceptStoryStage.show(picture, part: part) + ";0") }
        }

        /// WebKit ended the page's process, as it does for one long out of sight.
        func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
            isLoaded = false
            webView.reload()
        }

        /// Only the stage itself loads here: a drawing's link goes nowhere.
        func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction) async -> WKNavigationActionPolicy {
            navigationAction.request.url?.path == "/" + ConceptStoryStage.pageName ? .allow : .cancel
        }

        func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
            guard let turned = (message.body as? [String: Any])?["turn"] as? String else { return }
            turn(turned == "next" ? 1 : -1)
        }
    }
}

#if os(macOS)
extension ConceptStoryStageView: NSViewRepresentable {
    func makeNSView(context: Context) -> WKWebView {
        let page = makePage(context.coordinator)
        page.setValue(false, forKey: "drawsBackground")
        return page
    }

    func updateNSView(_ page: WKWebView, context: Context) {
        // Hidden with its pane tab when kept behind another (`StudioKeptPaneTabs`).
        StudioKeptPaneTabs.apply(isShown: context.environment.studioPaneTabIsShown, to: page)
        update(page, context.coordinator)
    }

    static func dismantleNSView(_ page: WKWebView, coordinator: Coordinator) { close(page) }
}
#else
extension ConceptStoryStageView: UIViewRepresentable {
    func makeUIView(context: Context) -> WKWebView {
        let page = makePage(context.coordinator)
        page.isOpaque = false
        page.backgroundColor = .clear
        page.scrollView.backgroundColor = .clear
        page.scrollView.isScrollEnabled = false
        page.scrollView.contentInsetAdjustmentBehavior = .never
        return page
    }

    func updateUIView(_ page: WKWebView, context: Context) { update(page, context.coordinator) }

    static func dismantleUIView(_ page: WKWebView, coordinator: Coordinator) { close(page) }
}
#endif

/// The small pictures of a story's rows and map. The stage page draws two dozen beside each other
/// and one photograph is taken of them, so a row's pictures come at once; those of a whole book
/// come as its map is scrolled.
@MainActor
final class ConceptStoryPictures {
    private let site: ConceptStorySite
    private let ground: String
    private let cache = NSCache<NSString, CGImage>()
    private var asked: [String] = []
    private var waiting: [String: [CheckedContinuation<CGImage?, Never>]] = [:]
    private var worker: Task<Void, Never>?
    private var page: WKWebView?
    private var load: PageLoad?

    private let columns: Int
    private let lines: Int
    /// In points; twice that in pixels on a screen of today.
    private let size: CGSize
    private let isLarge: Bool

    /// `large` makes slides a page shows a few of (Prof's morning), and lets the page go once they
    /// are made.
    init(site: ConceptStorySite, ground: String, large: Bool = false) {
        self.site = site
        self.ground = ground
        isLarge = large
        (columns, lines) = large ? (2, 3) : (6, 4)
        size = large ? CGSize(width: 480, height: 270) : CGSize(width: 150, height: 100)
        cache.countLimit = 360
    }

    /// The picture where it is already made.
    func held(_ id: String) -> CGImage? { cache.object(forKey: id as NSString) }

    /// The picture, made with the others asked for at about the same time.
    func picture(_ id: String) async -> CGImage? {
        if let held = held(id) { return held }
        return await withCheckedContinuation { continuation in
            if waiting[id] == nil { asked.append(id) }
            waiting[id, default: []].append(continuation)
            if worker == nil { worker = Task { await work() } }
        }
    }

    /// Lets the page go; a later request opens it again.
    func close() {
        worker?.cancel()
        worker = nil
        asked = []
        let left = waiting.values.flatMap { $0 }
        waiting = [:]
        left.forEach { $0.resume(returning: nil) }
        closePage()
    }

    private func work() async {
        // A row asks for its pictures in one pass of the layout: they go in one sheet.
        try? await Task.sleep(for: .milliseconds(30))
        while !Task.isCancelled, !asked.isEmpty {
            // The newest first: what is on screen now, before what was scrolled past.
            let batch = Array(asked.suffix(columns * lines))
            asked.removeLast(batch.count)
            let made = await photograph(batch)
            guard !Task.isCancelled else { return }
            for (index, id) in batch.enumerated() {
                let picture = made.indices.contains(index) ? made[index] : nil
                if let picture { cache.setObject(picture, forKey: id as NSString) }
                (waiting.removeValue(forKey: id) ?? []).forEach { $0.resume(returning: picture) }
            }
        }
        guard !Task.isCancelled else { return }
        worker = nil
        if isLarge { closePage() }
    }

    private func photograph(_ ids: [String]) async -> [CGImage?] {
        guard let page = await openPage() else { return [] }
        let pictures = ids.compactMap { site.map[$0].map { ConceptStoryStage.Picture($0.card) } }
        let sheet = ConceptStoryStage.sheet(pictures, columns: columns, width: Int(size.width), height: Int(size.height), ground: ground)
        guard pictures.count == ids.count,
              (try? await page.callAsyncJavaScript(sheet, arguments: [:], in: nil, contentWorld: .page)) != nil else {
            // The page's process may have ended: the next request opens another.
            closePage()
            return []
        }
        let snapshot = WKSnapshotConfiguration()
        snapshot.rect = CGRect(x: 0, y: 0, width: size.width * CGFloat(columns), height: size.height * CGFloat(lines))
        guard let whole = try? await page.takeSnapshot(configuration: snapshot), let image = Self.cgImage(whole) else { return [] }
        let (width, height) = (image.width / columns, image.height / lines)
        return ids.indices.map { index in
            image.cropping(to: CGRect(x: index % columns * width, y: index / columns * height, width: width, height: height))
                .flatMap(Self.copy)
        }
    }

    #if os(macOS)
    private static func cgImage(_ image: NSImage) -> CGImage? { image.cgImage(forProposedRect: nil, context: nil, hints: nil) }
    #else
    private static func cgImage(_ image: UIImage) -> CGImage? { image.cgImage }
    #endif

    /// Its own pixels: a cropped image keeps the whole sheet in memory.
    private static func copy(_ image: CGImage) -> CGImage? {
        guard let context = CGContext(
            data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue
        ) else { return nil }
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        return context.makeImage()
    }

    private func openPage() async -> WKWebView? {
        if let page { return page }
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        configuration.preferences.javaScriptCanOpenWindowsAutomatically = false
        ConceptStorySite.install(on: configuration)
        let frame = CGRect(x: 0, y: 0, width: size.width * CGFloat(columns), height: size.height * CGFloat(lines))
        let page = WKWebView(frame: frame, configuration: configuration)
        // WebKit draws a page only in a window.
        #if os(macOS)
        ArtifactPreviewHostWindow.shared.host(page)
        #else
        guard let window = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene })
            .first(where: { $0.activationState == .foregroundActive })?.windows.first else { return nil }
        page.isUserInteractionEnabled = false
        // Behind the status bar the page would start lower than it is photographed.
        page.scrollView.contentInsetAdjustmentBehavior = .never
        if #available(iOS 26.0, *) {
            // Nor may the system fade its edges, as it does for a page one scrolls.
            page.scrollView.topEdgeEffect.isHidden = true
            page.scrollView.bottomEdgeEffect.isHidden = true
        }
        page.accessibilityElementsHidden = true
        window.insertSubview(page, at: 0)
        #endif
        self.page = page
        let load = PageLoad()
        self.load = load
        page.navigationDelegate = load
        guard await load.finished(site.stage, in: page) else {
            closePage()
            return nil
        }
        return page
    }

    private func closePage() {
        guard let page else { return }
        load?.end()
        load = nil
        page.navigationDelegate = nil
        #if os(macOS)
        ArtifactPreviewHostWindow.shared.release(page)
        #else
        // A story closes while its view goes, where nothing may leave the window.
        DispatchQueue.main.async { page.removeFromSuperview() }
        #endif
        self.page = nil
    }

    /// Answers once: whether the page loaded.
    @MainActor
    private final class PageLoad: NSObject, WKNavigationDelegate {
        private var continuation: CheckedContinuation<Bool, Never>?

        func finished(_ url: URL, in page: WKWebView) async -> Bool {
            await withCheckedContinuation { continuation in
                self.continuation = continuation
                page.load(URLRequest(url: url))
            }
        }

        func end() { answer(false) }

        private func answer(_ loaded: Bool) {
            continuation?.resume(returning: loaded)
            continuation = nil
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { answer(true) }
        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { answer(false) }
        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) { answer(false) }
        func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { answer(false) }
    }
}
