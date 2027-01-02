#if os(macOS)
import AppKit
import ImageIO
import Observation
import SwiftUI
import WebKit

/// What a card on the home's Docs tab shows above its title: a photograph of
/// the hosted page for a Site, and for a Doc the opening lines of its body,
/// drawn as a small page.
///
/// Pictures are made once per record revision and kept in
/// `ThumbnailDiskCache` beside the source thumbnails, so a home that lists
/// thirty animations photographs each page the first time it is scrolled past
/// and reads the JPEG from then on. Pages are photographed a few at a time in
/// web views no pane shows — one at a time made a home of 28 animations wait
/// ~90 s, each page ~3 s in line (measured) — and a card scrolled
/// away before its turn leaves the line, so the cards on screen go first. A
/// page that fails or takes too long is left with its kind's glyph for the
/// rest of the session rather than retried on every scroll.
///
/// A record's newest picture is also kept under a key of its own
/// (`earlierKey(id:)`), so a site re-saved since its card was last drawn
/// shows that picture at once while its new one is made, instead of its
/// glyph: agents re-save sites all day, and every save is a new revision.
///
/// A library site saved while the app runs is photographed straight away,
/// behind any card waiting on screen (`prepare(changedFrom:to:)`), so its
/// card is drawn from a JPEG by the time the learner looks.
@MainActor
@Observable
final class ArtifactPreviewStore {
    static let shared = ArtifactPreviewStore()

    /// How a card's picture is made.
    enum Request: Hashable, Sendable {
        /// A hosted page photographed at its address.
        case page(url: URL, kind: LinkedPageKind?)
        /// A picture already on this Mac: an explainer film's poster frame.
        case file(path: String)
    }

    /// Pictures by cache key, for the cards that are drawn now.
    private(set) var images: [String: NSImage] = [:]
    /// Doc excerpts by cache key.
    private(set) var excerpts: [String: String] = [:]

    private var failed: Set<String> = []
    private var queued: Set<String> = []
    /// Keys whose kept picture is being read from disk.
    private var reading: Set<String> = []
    /// Keys whose card shows an earlier revision's picture while this
    /// revision's is made.
    private var showingEarlier: Set<String> = []
    private struct Job {
        let key: String
        let earlierKey: String?
        let request: Request
        /// Made because its record changed, not because a card is waiting:
        /// every card's job goes ahead of it.
        var isBackground: Bool
    }
    private var queue: [Job] = []
    private var running = 0
    private var excerptLoads: Set<String> = []

    private let diskCache: ThumbnailDiskCache
    private let snapshotter: (Request) async -> NSImage?
    /// How many pictures are made at once. Most of a page's ~3 s is waiting —
    /// the load, the settle before the photograph — so a few side by side
    /// cost little more than one.
    private let maximumConcurrent: Int

    static let defaultMaximumConcurrent = 4
    /// Whether saves are photographed ahead of their cards. Off for the app's
    /// own store under unit tests, whose view models save sites with no Space
    /// to show them.
    private let preparesAfterSaves: Bool

    private init() {
        self.diskCache = .shared
        self.snapshotter = { await ArtifactPagePhotographer.shared.image(for: $0) }
        self.maximumConcurrent = Self.defaultMaximumConcurrent
        let environment = ProcessInfo.processInfo.environment
        self.preparesAfterSaves = environment["XCTestConfigurationFilePath"] == nil
            && environment["XCTestBundlePath"] == nil
            && NSClassFromString("XCTestCase") == nil
    }

    /// Test-only: a store with its own cache directory and picture maker.
    init(
        diskCache: ThumbnailDiskCache,
        maximumConcurrent: Int = ArtifactPreviewStore.defaultMaximumConcurrent,
        snapshotter: @escaping (Request) async -> NSImage?
    ) {
        self.diskCache = diskCache
        self.snapshotter = snapshotter
        self.maximumConcurrent = max(1, maximumConcurrent)
        self.preparesAfterSaves = true
    }

    // MARK: Keys

    /// One key per record revision: a republished site or a re-saved
    /// animation gets a fresh picture; an untouched one keeps its JPEG. v1
    /// pictures may be of the notice that a site's files are not here yet.
    nonisolated static func cacheKey(id: String, updatedAt: Date) -> String {
        "artifact-preview:v2:\(id):\(Int(updatedAt.timeIntervalSince1970))"
    }

    /// Where a record's newest picture is kept whatever its revision, for
    /// the card to show while a newer one is made.
    nonisolated static func earlierKey(id: String) -> String {
        "artifact-preview:latest:v2:\(id)"
    }

    // MARK: Pictures

    /// The picture for `key`, if one is ready. Reads only, so a card may ask
    /// while it is drawn; `request` is what consults the disk cache and fills
    /// this in, and a relaunch draws the home from JPEGs without
    /// photographing anything.
    func image(for key: String) -> NSImage? {
        images[key]
    }

    /// Asks for `key`'s picture to be made from `request` if it is not ready,
    /// failed or already waiting. Returns at once; the card redraws when
    /// `images` gains the key. With `earlierKey`, a picture kept there (an
    /// earlier revision's) is shown under `key` until the new one is made,
    /// and the new one is kept there too.
    func request(_ request: Request, for key: String, earlierKey: String? = nil) {
        let waitingOnNewer = showingEarlier.contains(key)
        guard images[key] == nil || waitingOnNewer, !failed.contains(key), !reading.contains(key) else { return }
        if queued.contains(key) {
            // Waiting in the background line: its card is on screen now.
            if let index = queue.firstIndex(where: { $0.key == key && $0.isBackground }) {
                var job = queue.remove(at: index)
                job.isBackground = false
                enqueue(job)
            }
            return
        }
        if !waitingOnNewer {
            if diskCache.holds(key) {
                readKept(request, for: key, earlierKey: earlierKey)
                return
            }
            if let earlierKey, diskCache.holds(earlierKey) {
                let diskCache = diskCache
                Task { [weak self] in
                    let earlier = await Task.detached(priority: .userInitiated) { diskCache.cachedImage(for: earlierKey) }.value
                    // The new one may be made by now.
                    guard let self, let earlier, self.images[key] == nil else { return }
                    self.images[key] = earlier
                    self.showingEarlier.insert(key)
                }
            }
        }
        line(up: request, for: key, earlierKey: earlierKey)
    }

    /// Reads `key`'s kept picture off the main actor, since cards ask while they
    /// are scrolled into sight. A file that is no picture is made again.
    private func readKept(_ request: Request, for key: String, earlierKey: String?) {
        reading.insert(key)
        let diskCache = diskCache
        Task { [weak self] in
            let kept = await Task.detached(priority: .userInitiated) { diskCache.cachedImage(for: key) }.value
            guard let self else { return }
            self.reading.remove(key)
            guard let kept else {
                if !self.queued.contains(key) { self.line(up: request, for: key, earlierKey: earlierKey) }
                return
            }
            self.images[key] = kept
            // A picture made before earlier pictures were kept: keep it
            // now, so the next revision has one to show.
            if let earlierKey, !diskCache.holds(earlierKey) { diskCache.store(kept, for: earlierKey) }
        }
    }

    private func line(up request: Request, for key: String, earlierKey: String?) {
        queued.insert(key)
        enqueue(Job(key: key, earlierKey: earlierKey, request: request, isBackground: false))
        drain()
    }

    /// How recently a record must have changed to be photographed before its
    /// card asks: a save made while the app runs, not every record a reload
    /// or a team switch lists again.
    static let preparationWindow: TimeInterval = 15 * 60

    /// Photographs, behind every card waiting on screen, each library site in
    /// `current` that is new or changed since `previous` and was saved in the
    /// last `preparationWindow`, so its card has its picture by the time it
    /// is drawn. A site on the web is left for its card: loading it costs the
    /// network and may need a sign-in.
    func prepare(changedFrom previous: [ArtifactRecord], to current: [ArtifactRecord], now: Date = Date()) {
        guard preparesAfterSaves else { return }
        let before = Dictionary(previous.map { ($0.id, $0.updatedAt) }, uniquingKeysWith: { first, _ in first })
        var added = false
        for artifact in current {
            guard before[artifact.id] != artifact.updatedAt,
                  now.timeIntervalSince(artifact.updatedAt) < Self.preparationWindow,
                  !artifact.isArchived,
                  artifact.linkedKind == .foreverlmSite,
                  let linkedURL = artifact.linkedURL,
                  let url = URL(string: linkedURL) else { continue }
            let key = Self.cacheKey(id: artifact.id, updatedAt: artifact.updatedAt)
            guard images[key] == nil, !failed.contains(key), !queued.contains(key),
                  !FileManager.default.fileExists(atPath: diskCache.cacheFileURL(for: key).path) else { continue }
            queued.insert(key)
            queue.append(Job(
                key: key,
                earlierKey: Self.earlierKey(id: artifact.id),
                request: .page(url: url, kind: .foreverlmSite),
                isBackground: true
            ))
            added = true
        }
        if added { drain() }
    }

    /// A card's job goes behind the other cards' and ahead of every
    /// background one.
    private func enqueue(_ job: Job) {
        let index = queue.firstIndex(where: \.isBackground) ?? queue.endIndex
        queue.insert(job, at: index)
    }

    /// Takes `key` out of the line if its picture has not been started: its
    /// card left the screen, and the cards still on it should not wait
    /// behind it. The card asks again when it comes back.
    func withdraw(_ key: String) {
        // A background job stays: it was asked for by the save, not the card.
        guard let index = queue.firstIndex(where: { $0.key == key && !$0.isBackground }) else { return }
        queue.remove(at: index)
        queued.remove(key)
    }

    /// Whether a request is for a library site whose files have not reached
    /// this Mac. Its page would only say so, in one line at the top of white,
    /// and that picture would be kept after the files came.
    nonisolated static func awaitsFiles(_ request: Request) -> Bool {
        guard case .page(let url, _) = request, url.scheme == LinkedPage.localSiteScheme else { return false }
        let root = URL(fileURLWithPath: StorageService.libraryRootPath, isDirectory: true)
        return LocalSiteSchemeHandler.fileURL(for: url, contentRoot: root) == nil
    }

    private func drain() {
        while running < maximumConcurrent, !queue.isEmpty {
            let job = queue.removeFirst()
            running += 1
            Task { [weak self] in
                guard let self else { return }
                let image = await self.snapshotter(job.request)
                self.running -= 1
                self.queued.remove(job.key)
                if let image {
                    self.images[job.key] = image
                    self.showingEarlier.remove(job.key)
                    self.diskCache.store(image, for: job.key)
                    if let earlierKey = job.earlierKey {
                        self.diskCache.store(image, for: earlierKey)
                    }
                } else {
                    // The earlier picture, if one is showing, stays. A site
                    // still on its way through iCloud is asked for again
                    // when its card next comes on screen.
                    if !Self.awaitsFiles(job.request) { self.failed.insert(job.key) }
                }
                self.drain()
            }
        }
    }

    // MARK: Excerpts

    /// Loads a Doc's opening lines once per revision through `loader`, which
    /// reads the body; the card redraws when `excerpts` gains the key. A body
    /// that cannot be read leaves the card with its title alone.
    func requestExcerpt(for key: String, title: String, loader: @escaping @Sendable () async throws -> String) {
        guard excerpts[key] == nil, !excerptLoads.contains(key) else { return }
        excerptLoads.insert(key)
        Task { [weak self] in
            let markdown = try? await loader()
            guard let self else { return }
            self.excerptLoads.remove(key)
            self.excerpts[key] = ArtifactPreviewExcerpt.make(markdown: markdown ?? "", title: title)
        }
    }
}

// MARK: - Excerpt

/// The opening lines of a Doc as its card shows them: the prose with the
/// Markdown marks taken out, the title's own heading dropped, the first few
/// hundred characters.
enum ArtifactPreviewExcerpt {
    static let maximumLength = 360

    nonisolated static func make(markdown: String, title: String) -> String {
        let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        var lines: [String] = []
        var inFence = false
        for rawLine in markdown.components(separatedBy: .newlines) {
            var line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("```") || line.hasPrefix("~~~") {
                inFence.toggle()
                continue
            }
            if inFence { continue }
            if line.isEmpty { continue }
            // Front matter, comments, images, tables and rules carry nothing
            // a card should show.
            if line.hasPrefix("<!--") || line.hasPrefix("![") || line.hasPrefix("|") { continue }
            if line.allSatisfy({ $0 == "-" || $0 == "*" || $0 == "_" || $0 == "=" }) { continue }
            // Headings: the one that names the doc is the title already.
            if line.hasPrefix("#") {
                line = line.drop(while: { $0 == "#" }).trimmingCharacters(in: .whitespaces)
                if line.caseInsensitiveCompare(trimmedTitle) == .orderedSame { continue }
            }
            if line.hasPrefix(">") { line = line.dropFirst().trimmingCharacters(in: .whitespaces) }
            line = stripListMarker(line)
            line = stripInlineMarks(line)
            if line.isEmpty { continue }
            lines.append(line)
            if lines.joined(separator: " ").count >= maximumLength { break }
        }
        let joined = lines.joined(separator: " ")
        if joined.count <= maximumLength { return joined }
        let cut = joined.index(joined.startIndex, offsetBy: maximumLength)
        return String(joined[..<cut]).trimmingCharacters(in: .whitespaces) + "…"
    }

    private nonisolated static func stripListMarker(_ line: String) -> String {
        var line = line
        for marker in ["- [ ] ", "- [x] ", "- ", "* ", "+ "] where line.hasPrefix(marker) {
            line = String(line.dropFirst(marker.count))
            break
        }
        // "1. " / "12) "
        let digits = line.prefix(while: { $0.isNumber })
        if !digits.isEmpty, digits.count <= 3 {
            let rest = line.dropFirst(digits.count)
            if rest.hasPrefix(". ") || rest.hasPrefix(") ") {
                line = String(rest.dropFirst(2))
            }
        }
        return line.trimmingCharacters(in: .whitespaces)
    }

    private nonisolated static func stripInlineMarks(_ line: String) -> String {
        // Tags a linked doc's export or a pasted page left in the body.
        var text = line.replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression)
            .replacingOccurrences(of: "&nbsp;", with: " ")
        // [label](address) → label; images were dropped above.
        while let open = text.range(of: "["),
              let close = text.range(of: "](", range: open.upperBound..<text.endIndex),
              let end = text.range(of: ")", range: close.upperBound..<text.endIndex) {
            let label = text[open.upperBound..<close.lowerBound]
            text.replaceSubrange(open.lowerBound..<end.upperBound, with: label)
        }
        for mark in ["**", "__", "`", "*", "_", "~~"] {
            text = text.replacingOccurrences(of: mark, with: "")
        }
        return text.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
    }
}

// MARK: - Photographer

/// Photographs hosted pages, each in its own web view held by a window no one
/// sees, and reads poster files off disk.
@MainActor
final class ArtifactPagePhotographer {
    static let shared = ArtifactPagePhotographer()

    /// The page is laid out at a laptop's width and photographed at card
    /// width: text stays legible in the picture and the JPEG stays small.
    static let viewportSize = CGSize(width: 1120, height: 700)
    static let snapshotWidth: CGFloat = 560
    /// How long a page may take to load before its card keeps the glyph.
    static let loadTimeout: Duration = .seconds(20)
    /// How long after the load to let scripts draw before the photograph:
    /// an animation's first frame, a site's web fonts.
    static let settleDelay: Duration = .milliseconds(1400)

    private init() {}

    /// How long after a figure is scrolled to the top before it is measured
    /// and photographed: a page that fades figures in as they scroll into
    /// view has drawn them by then.
    static let figureSettleMilliseconds = 450
    /// The room round a figure in its photograph, in points.
    static let figureMargin: CGFloat = 8
    /// The tallest a figure is photographed; a taller one is cut at this.
    static let tallestFigure: CGFloat = 2400

    func image(for request: ArtifactPreviewStore.Request) async -> NSImage? {
        switch request {
        case .file(let path):
            return await Task.detached(priority: .utility) { NSImage(contentsOfFile: path) }.value
        case .page(let url, let kind):
            guard !ArtifactPreviewStore.awaitsFiles(request) else { return nil }
            return await photograph(url: url, kind: kind)
        }
    }

    private func photograph(url: URL, kind: LinkedPageKind?) async -> NSImage? {
        let configuration = WKWebViewConfiguration()
        SharedWebKit.applySharedProcessPool(to: configuration)
        // The reader's own cookie jar, so a Codex site or a Claude artifact
        // the learner has signed in to photographs as its page and not as
        // the product's sign-in gate.
        configuration.websiteDataStore = .default()
        configuration.preferences.javaScriptCanOpenWindowsAutomatically = false
        configuration.mediaTypesRequiringUserActionForPlayback = .all
        LocalSiteSchemeHandler.install(on: configuration)
        let webView = WKWebView(
            frame: CGRect(origin: .zero, size: Self.viewportSize),
            configuration: configuration
        )
        webView.customUserAgent = SharedWebKit.desktopSafariUserAgent
        let loader = PageLoadObserver()
        webView.navigationDelegate = loader
        webView.uiDelegate = loader
        ArtifactPreviewHostWindow.shared.host(webView)
        defer { ArtifactPreviewHostWindow.shared.release(webView) }

        guard await loader.finished(loading: URLRequest(url: url), in: webView, within: Self.loadTimeout) else { return nil }
        try? await Task.sleep(for: Self.settleDelay)

        let snapshot = WKSnapshotConfiguration()
        snapshot.snapshotWidth = NSNumber(value: Double(Self.snapshotWidth))
        snapshot.afterScreenUpdates = true
        return try? await webView.takeSnapshot(configuration: snapshot)
    }

    /// Resolves once, with whether the page loaded: when the navigation
    /// finishes or fails, or its time is up.
    private final class PageLoadObserver: NSObject, WKNavigationDelegate, WKUIDelegate {
        private var continuation: CheckedContinuation<Bool, Never>?

        @MainActor
        func finished(loading request: URLRequest, in webView: WKWebView, within limit: Duration) async -> Bool {
            // The limit ends the wait itself: a page that never finishes would
            // otherwise keep its place in the line for good.
            let timer = Task { @MainActor [weak self] in
                guard (try? await Task.sleep(for: limit)) != nil else { return }
                self?.resume(false)
                webView.stopLoading()
            }
            defer { timer.cancel() }
            return await withCheckedContinuation { continuation in
                self.continuation = continuation
                webView.load(request)
            }
        }

        private func resume(_ loaded: Bool) {
            continuation?.resume(returning: loaded)
            continuation = nil
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { resume(true) }
        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { resume(false) }
        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) { resume(false) }
        func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { resume(false) }

        func webView(
            _ webView: WKWebView,
            createWebViewWith configuration: WKWebViewConfiguration,
            for navigationAction: WKNavigationAction,
            windowFeatures: WKWindowFeatures
        ) -> WKWebView? { nil }
    }
}

// MARK: - Figures

extension ArtifactPagePhotographer {
    /// What came of photographing figures: the pictures, and the ids looked
    /// for on a loaded page and not found there. An id in neither was not
    /// photographed this time, and can be tried again.
    struct FigureShots {
        var images: [String: NSImage] = [:]
        var notThere: Set<String> = []
    }

    /// Photographs the elements `elementIDs` names on one page of a library
    /// site (`foreverlm-site://<siteID>/<page>`), loading the page once: each
    /// is scrolled to the top, given a moment to draw, and photographed with
    /// a small margin, by element id. An id the page does not hold, or one
    /// that draws nothing, is `notThere`; nothing at all when the page does
    /// not load. The page is shown as it is (no `?recall=`), so no figure is
    /// blacked out. `KnowledgeMap.wholePageFigureID` photographs the page's
    /// first screen, from its top.
    func figures(url: URL, elementIDs: [String], loadTimeout: Duration = ArtifactPagePhotographer.loadTimeout) async -> FigureShots {
        let ids = elementIDs.filter { $0 == KnowledgeMap.wholePageFigureID || LocalSiteServing.isFigureID($0) }
        var shots = FigureShots(notThere: Set(elementIDs).subtracting(ids))
        guard !ids.isEmpty else { return shots }
        let configuration = WKWebViewConfiguration()
        SharedWebKit.applySharedProcessPool(to: configuration)
        // A library site signs in to nothing: no cookie jar of the reader's.
        configuration.websiteDataStore = .nonPersistent()
        configuration.preferences.javaScriptCanOpenWindowsAutomatically = false
        configuration.mediaTypesRequiringUserActionForPlayback = .all
        LocalSiteSchemeHandler.install(on: configuration)
        let webView = WKWebView(frame: CGRect(origin: .zero, size: Self.viewportSize), configuration: configuration)
        webView.customUserAgent = SharedWebKit.desktopSafariUserAgent
        let loader = PageLoadObserver()
        webView.navigationDelegate = loader
        webView.uiDelegate = loader
        ArtifactPreviewHostWindow.shared.host(webView)
        defer { ArtifactPreviewHostWindow.shared.release(webView) }

        guard await loader.finished(loading: URLRequest(url: url), in: webView, within: loadTimeout) else { return shots }
        try? await Task.sleep(for: Self.settleDelay)

        for id in ids {
            if Task.isCancelled { break }
            var box: CGRect
            do {
                guard let measured = try await measureFigure(id, in: webView) else {
                    shots.notThere.insert(id)
                    continue
                }
                box = measured
            } catch { continue }
            // A figure taller than the view: the view grows to hold it (the
            // page lays out again at the new height, so it is measured again).
            // A whole page is its first screen, as photographed from its top.
            let needed = min(Self.tallestFigure, (box.maxY + Self.figureMargin * 2).rounded(.up))
            if id != KnowledgeMap.wholePageFigureID, needed > webView.bounds.height {
                ArtifactPreviewHostWindow.shared.makeRoom(height: needed)
                webView.setFrameSize(NSSize(width: Self.viewportSize.width, height: needed))
                guard let again = try? await measureFigure(id, in: webView) else { continue }
                box = again
            }
            let rect = Self.photographed(box, in: webView.bounds)
            guard rect.width > 8, rect.height > 8 else {
                shots.notThere.insert(id)
                continue
            }
            let snapshot = WKSnapshotConfiguration()
            snapshot.rect = rect
            snapshot.afterScreenUpdates = true
            if let image = try? await webView.takeSnapshot(configuration: snapshot) {
                shots.images[id] = image
            }
        }
        return shots
    }

    /// The links that show on one slide of a library site's page: its sources in
    /// the corner and the papers printed on it, by where they stand on it. Empty
    /// when the page does not load or has none.
    func links(url: URL, elementID id: String) async -> [KnowledgeMapSlide.Link] {
        let configuration = WKWebViewConfiguration()
        SharedWebKit.applySharedProcessPool(to: configuration)
        configuration.websiteDataStore = .nonPersistent()
        configuration.preferences.javaScriptCanOpenWindowsAutomatically = false
        configuration.mediaTypesRequiringUserActionForPlayback = .all
        LocalSiteSchemeHandler.install(on: configuration)
        let webView = WKWebView(frame: CGRect(origin: .zero, size: Self.viewportSize), configuration: configuration)
        webView.customUserAgent = SharedWebKit.desktopSafariUserAgent
        let loader = PageLoadObserver()
        webView.navigationDelegate = loader
        webView.uiDelegate = loader
        ArtifactPreviewHostWindow.shared.host(webView)
        defer { ArtifactPreviewHostWindow.shared.release(webView) }
        guard await loader.finished(loading: URLRequest(url: url), in: webView, within: .seconds(8)),
              let found = try? await webView.callAsyncJavaScript(
                  Self.linksScript,
                  arguments: ["id": id, "whole": KnowledgeMap.wholePageFigureID, "drawing": ConceptStoryStage.drawingMark],
                  in: nil, contentWorld: .defaultClient
              ) as? [[String: Any]] else { return [] }
        return found.compactMap { link in
            guard let url = link["url"] as? String, let box = link["box"] as? [NSNumber], box.count == 4 else { return nil }
            return .init(
                box: CGRect(x: box[0].doubleValue, y: box[1].doubleValue, width: box[2].doubleValue, height: box[3].doubleValue),
                url: url, name: link["name"] as? String ?? ""
            )
        }
    }

    /// A link in a shut window (the list behind "+1") takes no room, and is left out.
    static let linksScript = """
    const el = id === whole ? document.documentElement
      : document.getElementById(id) || document.querySelector('[data-recall-id="' + CSS.escape(id) + '"]');
    if (!el) return [];
    for (let tries = 0; tries < 80 && el.hasAttribute(drawing); tries++) await new Promise(done => setTimeout(done, 50));
    await new Promise(done => setTimeout(done, 200));
    const slide = el.getBoundingClientRect(), out = [];
    if (!slide.width || !slide.height) return out;
    const read = (root) => {
      for (const at of root.querySelectorAll('*')) {
        if (at.shadowRoot) read(at.shadowRoot);
        if (at.localName !== 'a' || !/^(https?|foreverlm[a-z-]*):/i.test(at.href)) continue;
        const r = at.getBoundingClientRect();
        const left = Math.max(r.left, slide.left), top = Math.max(r.top, slide.top);
        const width = Math.min(r.right, slide.right) - left, height = Math.min(r.bottom, slide.bottom) - top;
        if (width < 2 || height < 2 || getComputedStyle(at).visibility === 'hidden') continue;
        out.push({ url: at.href, name: (at.getAttribute('aria-label') || at.textContent).trim().slice(0, 200),
          box: [(left - slide.left) / slide.width, (top - slide.top) / slide.height, width / slide.width, height / slide.height] });
      }
    };
    read(el);
    return out;
    """

    /// What is photographed of an element at `box`: it and a small margin, as
    /// far as the view reaches. A slide is photographed edge to edge: its card
    /// is the slide alone, and one that fills its page has room for a margin
    /// only below, which made its picture no slide's shape.
    static func photographed(_ box: CGRect, in bounds: CGRect) -> CGRect {
        let isSlide = box.height > 0 && KnowledgeMap.isSlideShape(Double(box.width / box.height))
        let margin = isSlide ? 0 : figureMargin
        return box.insetBy(dx: -margin, dy: -margin).intersection(bounds)
    }

    /// Scrolls the element to the top of the view (its margin still in
    /// view above it), waits for it to draw, and
    /// returns its box in the view; nil when the page has no such element or
    /// it takes no room. Throws when the page did not answer.
    private func measureFigure(_ id: String, in webView: WKWebView) async throws -> CGRect? {
        let body = """
        if (id === whole) {
          window.scrollTo(0, 0);
          await new Promise(done => setTimeout(done, ms));
          const h = Math.min(window.innerHeight, document.documentElement.scrollHeight);
          return [margin, margin, window.innerWidth - margin * 2, h - margin * 2];
        }
        const el = document.getElementById(id) || document.querySelector('[data-recall-id="' + CSS.escape(id) + '"]');
        if (!el) return [];
        el.scrollIntoView({ block: 'start', inline: 'nearest' });
        window.scrollBy(0, -margin);
        for (let tries = 0; tries < 80 && el.hasAttribute(drawing); tries++) await new Promise(done => setTimeout(done, 50));
        await new Promise(done => setTimeout(done, ms));
        const r = el.getBoundingClientRect();
        return [r.left, r.top, r.width, r.height];
        """
        guard let numbers = try await webView.callAsyncJavaScript(
            body,
            arguments: ["id": id, "ms": Self.figureSettleMilliseconds, "margin": Double(Self.figureMargin), "whole": KnowledgeMap.wholePageFigureID, "drawing": ConceptStoryStage.drawingMark],
            in: nil,
            contentWorld: .defaultClient
        ) as? [NSNumber], numbers.count == 4 else { return nil }
        let rect = CGRect(
            x: numbers[0].doubleValue, y: numbers[1].doubleValue,
            width: numbers[2].doubleValue, height: numbers[3].doubleValue
        )
        return rect.width >= 1 && rect.height >= 1 ? rect : nil
    }
}

/// A figure's photograph as the Canvas's page is given it: at one width, with
/// the size its page drew it at.
struct KnowledgeMapFigurePicture: Sendable {
    var jpeg: Data
    /// The width its page laid it out at, in points.
    var width: Double
    /// Its width over its height; 0 for a picture of no size.
    var aspect: Double

    init(jpeg: Data, size: CGSize) {
        self.jpeg = jpeg
        width = Double(size.width)
        aspect = size.width > 0 && size.height > 0 ? Double(size.width / size.height) : 0
    }

    var dataURL: String { SourceArtwork.jpegDataURL(of: jpeg) }
}

/// The photographs' files, for use off the main actor. Each figure has two:
/// its photograph whole, and a small one the Canvas keeps for every card, with
/// the whole one's size noted in it. The whole one can be thrown out when they
/// fill their folder; its card then still has its picture, and is photographed
/// again only when it is looked at up close.
enum KnowledgeMapFigureFiles {
    /// The narrowest a picture is asked for, and the widest: whole
    /// (`TIERS` in knowledge-map.js).
    static let smallWidth = 160, wholeWidth = 4096

    /// The photograph no wider than `width` pixels; nil when there is none.
    static func picture(for key: String, width: Int) async -> KnowledgeMapFigurePicture? {
        if width <= smallWidth {
            if let kept = (try? Data(contentsOf: ThumbnailDiskCache.smallSlides.cacheFileURL(for: key))).flatMap(small(kept:)) { return kept }
            guard let whole = whole(for: key), let made = narrowed(whole, to: smallWidth) else { return nil }
            await ThumbnailDiskCache.smallSlides.store(jpeg: made.jpeg, for: key)
            return made
        }
        return whole(for: key).flatMap { narrowed($0, to: width) }
    }

    /// Keeps a photograph taken just now, both ways.
    static func keep(_ image: CGImage, size: CGSize, for key: String) async {
        guard let jpeg = jpeg(of: image, quality: 0.85, size: size) else { return }
        await ThumbnailDiskCache.slides.store(jpeg: jpeg, for: key)
        guard let small = narrowed(jpeg, to: smallWidth) else { return }
        await ThumbnailDiskCache.smallSlides.store(jpeg: small.jpeg, for: key)
    }

    /// The whole photograph's file. One made before slides had a folder of
    /// their own is moved there from among the thumbnails.
    static func whole(for key: String) -> Data? {
        let file = ThumbnailDiskCache.slides.cacheFileURL(for: key)
        if let data = try? Data(contentsOf: file) { return data }
        let earlier = ThumbnailDiskCache.shared.cacheFileURL(for: key)
        guard let data = try? Data(contentsOf: earlier) else { return nil }
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? FileManager.default.moveItem(at: earlier, to: file)
        return data
    }

    private static func small(kept data: Data) -> KnowledgeMapFigurePicture? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil), let size = size(of: source) else { return nil }
        return KnowledgeMapFigurePicture(jpeg: data, size: size)
    }

    /// `data` no wider than `width`: its own bytes when it already is.
    static func narrowed(_ data: Data, to width: Int) -> KnowledgeMapFigurePicture? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil), let size = size(of: source),
              let pixels = pixels(of: source) else { return nil }
        if Int(pixels.width) <= width { return KnowledgeMapFigurePicture(jpeg: data, size: size) }
        // The longer side is what ImageIO is told.
        let longer = (Double(width) * max(1, Double(pixels.height / pixels.width))).rounded()
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: longer,
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary),
              let jpeg = jpeg(of: image, quality: 0.85, size: size) else { return nil }
        return KnowledgeMapFigurePicture(jpeg: jpeg, size: size)
    }

    private static func pixels(of source: CGImageSource) -> CGSize? {
        guard let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Double, let height = properties[kCGImagePropertyPixelHeight] as? Double,
              width > 0, height > 0 else { return nil }
        return CGSize(width: width, height: height)
    }

    /// The size its page drew it at, noted in the file. A file from before
    /// that goes by its pixels: no figure is wider than the page it was
    /// photographed on, so a wider picture is of a Retina display, two to a point.
    private static func size(of source: CGImageSource) -> CGSize? {
        guard let pixels = pixels(of: source) else { return nil }
        let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        let exif = properties?[kCGImagePropertyExifDictionary] as? [CFString: Any]
        let noted = (exif?[kCGImagePropertyExifUserComment] as? String)?.split(separator: "x").compactMap { Double($0) } ?? []
        if noted.count == 2, noted[0] > 0, noted[1] > 0 { return CGSize(width: noted[0], height: noted[1]) }
        let scale: CGFloat = pixels.width > ArtifactPagePhotographer.viewportSize.width ? 2 : 1
        return CGSize(width: pixels.width / scale, height: pixels.height / scale)
    }

    static func jpeg(of image: CGImage, quality: Double, size: CGSize) -> Data? {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, "public.jpeg" as CFString, 1, nil) else { return nil }
        let properties: [CFString: Any] = [
            kCGImageDestinationLossyCompressionQuality: quality,
            kCGImagePropertyExifDictionary: [kCGImagePropertyExifUserComment: "\(Double(size.width))x\(Double(size.height))"],
        ]
        CGImageDestinationAddImage(destination, image, properties as CFDictionary)
        return CGImageDestinationFinalize(destination) ? data as Data : nil
    }
}

/// The photographs of site figures the Canvas draws as cards
/// (`KnowledgeMapFigureCard`): each made once per version of its page and
/// kept on disk (`KnowledgeMapFigureFiles`), so a canvas reopened draws its
/// figures from JPEGs without loading a page. None is kept in memory: a canvas
/// can hold thousands. A page's figures are photographed together
/// from one load of the page, and a page asked for twice while it is being
/// photographed is photographed once.
@MainActor
final class KnowledgeMapFigurePictures {
    static let shared = KnowledgeMapFigurePictures()

    /// Figures looked for on their page and not found there, by cache key:
    /// not photographed again until their page changes.
    private var missing: Set<String> = []
    private var pagesUnderWay: [String: Task<[String: NSImage], Never>] = [:]
    /// The slides of a deck's list waiting to be photographed. Each takes a web
    /// view, made on the main thread: scrolling through a deck made one for
    /// every row that went by, all at once.
    private let line = NewestFirstLine(limit: 3)

    private init() {}

    nonisolated static func cacheKey(_ figure: KnowledgeMapFigureCard) -> String {
        // v4 to v6: its sources written on it, where there was an icon.
        key(figure, figure.story == true ? "v5" : figure.recalls ? "v6" : "v4")
    }

    /// Where the photograph from before that is kept.
    nonisolated static func earlierKey(_ figure: KnowledgeMapFigureCard) -> String {
        key(figure, figure.story == true ? "v3" : figure.recalls ? "v1" : "v2")
    }

    private nonisolated static func key(_ figure: KnowledgeMapFigureCard, _ made: String) -> String {
        "site-figure:\(made):\(figure.artifactID):\(figure.version):\(figure.page)#\(figure.figureID)"
    }

    /// The photograph of each figure of `figures` as its page is now, by ref
    /// and no wider than `width` pixels, for those made before. Read off the
    /// main actor, a few at once. With `earlier`, those from before their sources
    /// were written on them (`earlierKey`), for a card to show until it has its new one.
    func readyPictures(for figures: [KnowledgeMapFigureCard], width: Int, earlier: Bool = false) async -> [String: KnowledgeMapFigurePicture] {
        let keys = figures.map { ($0.ref, earlier ? Self.earlierKey($0) : Self.cacheKey($0)) }
        return await Task.detached(priority: .userInitiated) {
            await withTaskGroup(of: [String: KnowledgeMapFigurePicture].self) { group in
                let lanes = 4
                for lane in 0..<min(lanes, keys.count) {
                    group.addTask {
                        var read: [String: KnowledgeMapFigurePicture] = [:]
                        for index in stride(from: lane, to: keys.count, by: lanes) {
                            read[keys[index].0] = await KnowledgeMapFigureFiles.picture(for: keys[index].1, width: width)
                        }
                        return read
                    }
                }
                return await group.reduce(into: [:]) { $0.merge($1) { first, _ in first } }
            }
        }.value
    }

    /// `images` small, as the Canvas keeps every card's, made off the main actor.
    static func small(_ images: [String: NSImage]) async -> [String: KnowledgeMapFigurePicture] {
        let taken = images.compactMapValues { image in
            image.cgImage(forProposedRect: nil, context: nil, hints: nil).map { ($0, image.size) }
        }
        return await Task.detached(priority: .userInitiated) {
            taken.compactMapValues { image, size in
                KnowledgeMapFigureFiles.jpeg(of: image, quality: 0.9, size: size)
                    .flatMap { KnowledgeMapFigureFiles.narrowed($0, to: KnowledgeMapFigureFiles.smallWidth) }
            }
        }.value
    }

    /// Whether `figure` was looked for on its page and is not there.
    func isMissing(_ figure: KnowledgeMapFigureCard) -> Bool {
        missing.contains(Self.cacheKey(figure))
    }

    /// The photograph of each figure of `figures` there is one of, by ref:
    /// from the disk, else photographed from its page now. A
    /// figure its page does not hold is left out, and so is one whose page
    /// was saved again while it was photographed.
    func pictures(for figures: [KnowledgeMapFigureCard]) async -> [String: NSImage] {
        var result: [String: NSImage] = [:]
        var wanted: [KnowledgeMapFigureCard] = []
        for figure in figures {
            let key = Self.cacheKey(figure)
            // Read off the main actor: a whole photograph can be a megabyte.
            let kept = await Task.detached(priority: .userInitiated) {
                KnowledgeMapFigureFiles.whole(for: key).flatMap(NSImage.init(data:))
            }.value
            if let kept {
                result[figure.ref] = kept
            } else if !missing.contains(key) {
                wanted.append(figure)
            }
        }
        // One load per page: its figures together.
        let byPage = Dictionary(grouping: wanted) { "\($0.siteID)|\($0.version)|\($0.page)" }
        for (pageKey, group) in byPage.sorted(by: { $0.key < $1.key }) {
            let shot: [String: NSImage]
            if let underWay = pagesUnderWay[pageKey] {
                shot = await underWay.value
            } else {
                let task = Task { @MainActor () -> [String: NSImage] in
                    if let drawn = await self.drawn(group) { return drawn }
                    return await self.photograph(group)
                }
                pagesUnderWay[pageKey] = task
                shot = await task.value
                pagesUnderWay[pageKey] = nil
            }
            for figure in group {
                if let image = shot[Self.cacheKey(figure)] { result[figure.ref] = image }
            }
        }
        return result
    }

    /// A slide's photograph no wider than `width` pixels, for a deck's list: it
    /// shows hundreds, and the whole ones would fill the memory. One never
    /// photographed waits its turn (`line`), and leaves the line when its row
    /// is scrolled away.
    func smallPicture(for figure: KnowledgeMapFigureCard, width: Int = 480) async -> NSImage? {
        if let kept = await keptPicture(for: figure, width: width) { return kept }
        guard await line.enter() else { return nil }
        defer { line.leave() }
        guard !Task.isCancelled, let taken = await pictures(for: [figure])[figure.ref] else { return nil }
        // Now kept on disk, unless the disk is full.
        return await keptPicture(for: figure, width: width) ?? taken
    }

    /// The same when it was photographed before; nil otherwise.
    func keptPicture(for figure: KnowledgeMapFigureCard, width: Int, earlier: Bool = false) async -> NSImage? {
        guard let kept = await readyPictures(for: [figure], width: width, earlier: earlier)[figure.ref] else { return nil }
        return await Task.detached(priority: .userInitiated) { ThumbnailDiskCache.decoded(kept.jpeg) }.value
    }

    /// A slide that is one picture, drawn from its file: by cache key. A web
    /// view takes about two seconds for each, most of it waiting, and a deck
    /// from a PDF has nothing but these. Nil for any other page.
    private func drawn(_ group: [KnowledgeMapFigureCard]) async -> [String: NSImage]? {
        guard group.count == 1, let figure = group.first, figure.own == true, figure.story != true else { return nil }
        let folder = LocalSiteSchemeHandler.siteDirectory(
            artifactID: figure.siteID,
            contentRoot: URL(fileURLWithPath: StorageService.libraryRootPath, isDirectory: true)
        )
        let key = Self.cacheKey(figure), size = DeckSlidePage.drawnSize
        let image = await Task.detached(priority: .userInitiated) { () -> CGImage? in
            guard let image = DeckSlidePage.drawing(inSite: folder) else { return nil }
            await KnowledgeMapFigureFiles.keep(image, size: size, for: key)
            return image
        }.value
        return image.map { [key: NSImage(cgImage: $0, size: size)] }
    }

    /// The page that holds `group`, figures of one page.
    static func address(of group: [KnowledgeMapFigureCard]) -> URL? {
        guard let first = group.first else { return nil }
        return URL(string: "\(LocalSiteServing.scheme)://\(first.siteID.lowercased())/\(first.page)?v=\(first.version)"
            + (first.story == true ? "&slides=" + group.map(\.figureID).joined(separator: ",") : ""))
    }

    /// Photographs `group`, figures of one page, and keeps them: by cache key.
    private func photograph(_ group: [KnowledgeMapFigureCard]) async -> [String: NSImage] {
        guard let first = group.first, let url = Self.address(of: group) else { return [:] }
        let shots = await ArtifactPagePhotographer.shared.figures(url: url, elementIDs: group.map(\.figureID))
        // Saved again meanwhile: the photograph may be of either page.
        if let stamp = first.contentStamp {
            let folder = LocalSiteSchemeHandler.siteDirectory(
                artifactID: first.siteID,
                contentRoot: URL(fileURLWithPath: StorageService.libraryRootPath, isDirectory: true)
            )
            let page = first.page
            let now = await Task.detached(priority: .utility) { SiteRecallFigures.contentStamps(inSite: folder, pages: [page])[page] }.value
            guard now == stamp else { return [:] }
        }
        var taken: [String: NSImage] = [:]
        for figure in group {
            let key = Self.cacheKey(figure)
            if let image = shots.images[figure.figureID] {
                taken[key] = image
                if let snapshot = image.cgImage(forProposedRect: nil, context: nil, hints: nil) {
                    let size = image.size
                    await Task.detached(priority: .userInitiated) {
                        await KnowledgeMapFigureFiles.keep(snapshot, size: size, for: key)
                    }.value
                }
            } else if shots.notThere.contains(figure.figureID) {
                missing.insert(key)
            }
        }
        return taken
    }

    /// A photograph's width over its height.
    nonisolated static func aspect(of image: NSImage) -> Double? {
        let size = image.size
        guard size.width > 0, size.height > 0 else { return nil }
        return Double(size.width / size.height)
    }
}

/// Lets a few through at once; of those waiting, the last to come goes first,
/// since it is the one on screen. One whose task is cancelled leaves the line.
@MainActor
final class NewestFirstLine {
    private let limit: Int
    private var running = 0
    private var lastID = 0
    private var waiting: [(id: Int, continuation: CheckedContinuation<Bool, Never>)] = []

    init(limit: Int) { self.limit = limit }

    /// How many wait.
    var count: Int { waiting.count }

    /// True once it is the caller's turn, who then calls `leave()`; false when
    /// its task was cancelled first.
    func enter() async -> Bool {
        guard !Task.isCancelled else { return false }
        if running < limit {
            running += 1
            return true
        }
        lastID += 1
        let id = lastID
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                if Task.isCancelled {
                    continuation.resume(returning: false)
                } else {
                    waiting.append((id, continuation))
                }
            }
        } onCancel: {
            Task { @MainActor in self.withdraw(id) }
        }
    }

    func leave() {
        if let next = waiting.popLast() {
            next.continuation.resume(returning: true)
        } else {
            running -= 1
        }
    }

    private func withdraw(_ id: Int) {
        guard let index = waiting.firstIndex(where: { $0.id == id }) else { return }
        waiting.remove(at: index).continuation.resume(returning: false)
    }
}

// MARK: - Host window

/// A transparent, mouse-transparent window at the main screen's corner that
/// holds the web view being photographed. It has to be on a screen: WebKit
/// treats a window entirely off-screen as occluded and stops drawing the page
/// (measured for the chat's browser tools), and a page that never
/// draws photographs blank. Ordered out again once nothing is being made.
@MainActor
final class ArtifactPreviewHostWindow {
    static let shared = ArtifactPreviewHostWindow()

    private var window: NSWindow?
    private var leaving: Task<Void, Never>?
    /// How long the empty window stays. A deck being edited is photographed
    /// slide after slide; taken away and put back for each, the window made
    /// macOS look again at what is under the mouse every second or two.
    private static let linger: Duration = .seconds(30)

    private init() {}

    func host(_ webView: WKWebView) {
        leaving?.cancel()
        let window = window ?? makeWindow()
        guard let content = window.contentView else { return }
        webView.frame = CGRect(origin: .zero, size: ArtifactPagePhotographer.viewportSize)
        webView.autoresizingMask = []
        content.addSubview(webView)
        if let screen = NSScreen.main ?? NSScreen.screens.first {
            window.setFrameOrigin(NSPoint(x: screen.frame.minX, y: screen.frame.minY))
        }
        if !window.isVisible {
            window.orderBack(nil)
        }
    }

    /// Makes the window at least `height` tall, so a web view grown to hold
    /// a tall figure is still wholly on it (a part off the window does not
    /// draw). It does not shrink again: it is invisible either way.
    func makeRoom(height: CGFloat) {
        guard let window, window.frame.height < height else { return }
        window.setContentSize(NSSize(width: max(window.frame.width, ArtifactPagePhotographer.viewportSize.width), height: height))
        window.contentView?.frame = NSRect(origin: .zero, size: window.contentRect(forFrameRect: window.frame).size)
    }

    func release(_ webView: WKWebView) {
        webView.navigationDelegate = nil
        webView.uiDelegate = nil
        webView.stopLoading()
        webView.removeFromSuperview()
        guard let window, window.contentView?.subviews.isEmpty ?? true else { return }
        leaving?.cancel()
        leaving = Task {
            try? await Task.sleep(for: Self.linger)
            guard !Task.isCancelled, window.contentView?.subviews.isEmpty ?? true else { return }
            window.orderOut(nil)
        }
    }

    private func makeWindow() -> NSWindow {
        let size = ArtifactPagePhotographer.viewportSize
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        window.alphaValue = 0
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.ignoresMouseEvents = true
        window.hidesOnDeactivate = false
        window.isExcludedFromWindowsMenu = true
        window.level = NSWindow.Level(rawValue: NSWindow.Level.normal.rawValue - 1)
        window.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary, .transient]
        window.contentView = NSView(frame: NSRect(origin: .zero, size: size))
        window.setAccessibilityElement(false)
        self.window = window
        return window
    }
}
#endif
