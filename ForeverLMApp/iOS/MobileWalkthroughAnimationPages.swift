import Foundation
import SwiftUI
import WebKit

/// Where a walkthrough step's saved animation (`WalkthroughAnimationReference`)
/// is shown from on the phone.
///
/// A saved animation is an Artifact whose address is the library's own
/// `foreverlm-site://<id>/`: its files travel inside the record's CloudKit
/// body package (its `body` satellite), which the phone
/// fetches and unpacks here, then serves from Caches through
/// `MobileLocalSiteSchemeHandler`. The page gets the kit's walk parameters
/// (`?embed=1&step=N&c=…`), so it shows its stage alone at the step and holds
/// the last frame.
actor MobileAnimationSiteStore {
    static let shared = MobileAnimationSiteStore()

    enum Page: Equatable {
        case local(URL)

        /// The page opened at a place inside it (`ConceptCardLink.part`).
        func opened(at part: String) -> Page {
            switch self {
            case .local(let url): .local(ConceptCardLink.page(url, at: part))
            }
        }

        /// The story among the card's files; nil where the card is a page (`ConceptStory`).
        func story(cardID: String, revision: String?) async -> ConceptStorySite? {
            switch self {
            case .local(let url):
                await ConceptStorySite.read(
                    cardID: cardID, address: url,
                    directory: MobileAnimationSiteStore.siteDirectory(artifactID: cardID), revision: revision ?? ""
                )
            }
        }
    }

    enum PageError: LocalizedError {
        case noAddress
        case noFiles
        case siteNotArrived
        case slideNotArrived

        var errorDescription: String? {
            switch self {
            case .noAddress: return "This animation has no page to show yet."
            case .noFiles: return "This animation's files have not reached iCloud yet."
            case .siteNotArrived: return "This site's files have not reached iCloud yet."
            case .slideNotArrived: return "This slide's files have not reached iCloud yet."
            }
        }
    }

    /// Unpacked sites, one folder a record. Caches, since every byte of it
    /// can be fetched again from the record.
    nonisolated static var root: URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("AnimationSites", isDirectory: true)
    }

    nonisolated static func siteDirectory(artifactID: String) -> URL {
        root.appendingPathComponent(artifactID.lowercased(), isDirectory: true)
    }

    private static let revisionFile = ".revision"
    /// The record's text copy, kept beside the unpacked files: a concept card's
    /// copy opens with the sentence it was saved with (`conceptPoint`).
    private static let textCopyFile = ".textcopy"
    /// The card's page as a small picture (`MobileConceptThumbnails`), kept with the files it was
    /// made from, so a changed card, unpacked afresh, has none until a new one is made.
    /// A slide's has a name of its own: the first ones cut off a slide low on its page.
    nonisolated static func thumbnailFile(artifactID: String, isSlide: Bool) -> URL {
        siteDirectory(artifactID: artifactID).appendingPathComponent(isSlide ? ".thumbnail-slide-120.jpg" : ".thumbnail-120.jpg")
    }
    /// The largest package fetched again only to read a card's text copy,
    /// for a card unpacked before the copy was kept.
    private static let textCopyFetchLimit: Int64 = 3_000_000

    /// The page for a step's reference: the record fetched, its files
    /// unpacked when this phone does not hold its current revision.
    func page(for reference: WalkthroughAnimationReference) async throws -> Page {
        let address = try await siteAddress(animationID: reference.animationID)
        return .local(reference.pageURL(animationURL: address))
    }

    /// The animation's own page, its player and controls, with no walk
    /// parameters: what a Memory card plays.
    func page(forAnimationID animationID: String) async throws -> Page {
        .local(try await siteAddress(animationID: animationID))
    }

    /// Opens the same local site package from the Space's Sites and Animations lists.
    func page(forArtifactID id: String, isAnimation: Bool) async throws -> Page {
        do {
            return .local(try await siteAddress(animationID: id))
        } catch is PageError where !isAnimation {
            throw PageError.siteNotArrived
        }
    }

    /// A slide's page (`MobileSlidePage` finds the slide on it).
    func page(forSlideID id: String) async throws -> Page {
        do {
            return .local(try await siteAddress(animationID: id))
        } catch is PageError {
            throw PageError.slideNotArrived
        }
    }

    /// A concept card's links (`ConceptCardManifest`, its `concept.json`),
    /// read from its unpacked files, and whether those files are the card's
    /// at `revision` (nil: the card has no body to read). A card this phone
    /// does not hold at `revision` is fetched and unpacked first, so opening
    /// it later costs nothing more; a package over `maxBytes` (a video card)
    /// is not fetched for its links, which are then whatever an earlier
    /// unpacking left, not current until the card is opened. The manifest is
    /// nil for a card that keeps no links.
    func conceptManifest(forArtifactID id: String, revision: String?, maxBytes: Int64) async throws -> (manifest: ConceptCardManifest?, current: Bool) {
        let directory = Self.siteDirectory(artifactID: id)
        let marker = directory.appendingPathComponent(Self.revisionFile)
        var held = try? String(contentsOf: marker, encoding: .utf8)
        if let revision, held != revision {
            guard let satellites = await MobileSatellites.current(),
                  let body = try await satellites.artifactBody(id, maxBytes: maxBytes) else { return (nil, false) }
            if body.package != nil || held != nil {
                try unpackIfNeeded(artifactID: id, revision: body.bodyRevision, package: body.package)
            }
            held = try? String(contentsOf: marker, encoding: .utf8)
        }
        let file = directory.appendingPathComponent(ConceptCardManifest.fileName)
        let manifest = ConceptCardManifest.decoded(try? Data(contentsOf: file)).flatMap { $0.isEmpty ? nil : $0 }
        return (manifest, revision == nil || held == revision)
    }

    /// The sentence or two a concept card was saved with, to show beside its
    /// picture (`ConceptCardPoint`): read from the text copy and the page this
    /// phone unpacked, the card fetched first when it is not held. Nil when
    /// the card keeps none, when its page already says it, and when the card
    /// cannot be read here yet.
    func conceptPoint(forArtifactID id: String) async -> String? {
        guard (try? await siteAddress(animationID: id)) != nil else { return nil }
        let directory = Self.siteDirectory(artifactID: id)
        let copyFile = directory.appendingPathComponent(Self.textCopyFile)
        if !FileManager.default.fileExists(atPath: copyFile.path) {
            // Unpacked by a build that kept no copy: read it out of the body
            // once, when that body is still the one unpacked here.
            let held = try? String(contentsOf: directory.appendingPathComponent(Self.revisionFile), encoding: .utf8)
            guard let held, let satellites = await MobileSatellites.current(),
                  let body = try? await satellites.artifactBody(id, maxBytes: Self.textCopyFetchLimit),
                  body.bodyRevision == held, let package = body.package,
                  let decoded = try? ArtifactBodyPackage.decode(package, expectedRevision: held) else { return nil }
            try? Data(decoded.markdown.utf8).write(to: copyFile, options: .atomic)
        }
        guard let copy = try? String(contentsOf: copyFile, encoding: .utf8),
              let html = try? String(contentsOf: directory.appendingPathComponent(SiteFilePath.entryFile), encoding: .utf8) else { return nil }
        return ConceptCardPoint.shown(inTextCopy: copy, pageHTML: html)
    }

    /// The animation's address, once its record is fetched and its files
    /// unpacked here when this phone does not hold its current revision.
    private func siteAddress(animationID: String) async throws -> URL {
        // The Artifact as the phone holds it, its package the `body` satellite, fetched by name
        // (docs/cloudkit-schema-design.md §3.5.15).
        guard let satellites = await MobileSatellites.current(),
              let body = try await satellites.artifactBody(animationID) else { throw PageError.noAddress }
        let localID = body.linkedURL.flatMap(URL.init(string:)).flatMap(LocalSiteServing.siteID(from:))
        if localID != nil || (body.linkedURL == nil && body.package != nil) {
            try unpackIfNeeded(artifactID: animationID, revision: body.bodyRevision, package: body.package)
            return URL(string: "\(LocalSiteServing.scheme)://\(animationID.lowercased())/")!
        }
        throw PageError.noAddress
    }

    private func unpackIfNeeded(artifactID: String, revision: String?, package: Data?) throws {
        let directory = Self.siteDirectory(artifactID: artifactID)
        let marker = directory.appendingPathComponent(Self.revisionFile)
        if let revision,
           let held = try? String(contentsOf: marker, encoding: .utf8),
           held == revision {
            return
        }
        guard let package else {
            // No package in the record: keep whatever this phone unpacked
            // before, if anything.
            if FileManager.default.fileExists(atPath: directory.path) { return }
            throw PageError.noFiles
        }
        let decoded = try ArtifactBodyPackage.decode(package, expectedRevision: revision)
        guard let files = decoded.siteFiles, !files.isEmpty else { throw PageError.noFiles }
        let fileManager = FileManager.default
        let staging = Self.root.appendingPathComponent(".staging-\(UUID().uuidString)", isDirectory: true)
        try fileManager.createDirectory(at: staging, withIntermediateDirectories: true)
        do {
            for file in files {
                guard let path = SiteFilePath.normalize(file.path) else { continue }
                let target = staging.appendingPathComponent(path)
                try fileManager.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
                try file.data.write(to: target, options: .atomic)
            }
            try Data(decoded.markdown.utf8).write(to: staging.appendingPathComponent(Self.textCopyFile), options: .atomic)
            try Data(decoded.revision.utf8).write(to: staging.appendingPathComponent(Self.revisionFile), options: .atomic)
            if fileManager.fileExists(atPath: directory.path) {
                _ = try fileManager.replaceItemAt(directory, withItemAt: staging)
            } else {
                try fileManager.moveItem(at: staging, to: directory)
            }
        } catch {
            try? fileManager.removeItem(at: staging)
            throw error
        }
    }
}

/// Serves `foreverlm-site://<id>/…` from the sites the phone unpacked, with
/// the Mac's rule and sandbox policy (`LocalSiteServing`). Files are read off
/// the main thread.
final class MobileLocalSiteSchemeHandler: NSObject, WKURLSchemeHandler {
    static let shared = MobileLocalSiteSchemeHandler()
    /// Serves an animation on a Memory card under
    /// `LocalSiteServing.cardContentSecurityPolicy`, which refuses the network.
    static let cardPlayer = MobileLocalSiteSchemeHandler(contentSecurityPolicy: LocalSiteServing.cardContentSecurityPolicy)

    static func install(on configuration: WKWebViewConfiguration) {
        configuration.setURLSchemeHandler(shared, forURLScheme: LocalSiteServing.scheme)
    }

    static func installCardPlayer(on configuration: WKWebViewConfiguration) {
        configuration.setURLSchemeHandler(cardPlayer, forURLScheme: LocalSiteServing.scheme)
    }

    private let policy: String

    override convenience init() {
        self.init(contentSecurityPolicy: LocalSiteServing.contentSecurityPolicy)
    }

    private init(contentSecurityPolicy: String) {
        policy = contentSecurityPolicy
        super.init()
        MobileSlideSources.shared.refresh()
    }

    private let queue = DispatchQueue(label: "com.foreverlm.mobile-local-site", qos: .userInitiated, attributes: .concurrent)
    private let lock = AppLock()
    private var stoppedTasks = Set<ObjectIdentifier>()

    func webView(_ webView: WKWebView, start urlSchemeTask: WKURLSchemeTask) {
        let request = urlSchemeTask.request
        let key = ObjectIdentifier(urlSchemeTask)
        let policy = policy
        queue.async { [weak self] in
            let answer = LocalSiteServing.answer(
                for: request,
                missingPage: "This animation has no such page on this phone yet.",
                contentSecurityPolicy: policy,
                slideSources: MobileSlideSources.shared.style
            ) { MobileAnimationSiteStore.siteDirectory(artifactID: $0) }
            DispatchQueue.main.async {
                guard let self, !self.consumeStopped(key) else { return }
                urlSchemeTask.didReceive(answer.response)
                urlSchemeTask.didReceive(answer.body)
                urlSchemeTask.didFinish()
            }
        }
    }

    func webView(_ webView: WKWebView, stop urlSchemeTask: WKURLSchemeTask) {
        lock.lock()
        stoppedTasks.insert(ObjectIdentifier(urlSchemeTask))
        lock.unlock()
    }

    private func consumeStopped(_ key: ObjectIdentifier) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return stoppedTasks.remove(key) != nil
    }
}

/// How this account shows a slide's sources (`SlideSourcesStyle`), as last read:
/// a slide is not held up for iCloud to answer.
final class MobileSlideSources: @unchecked Sendable {
    static let shared = MobileSlideSources()

    private let lock = AppLock()
    private var known = SlideSourcesStyle.fallback

    var style: SlideSourcesStyle {
        lock.lock()
        defer { lock.unlock() }
        return known
    }

    func refresh() {
        Task {
            guard let stored = try? await MobileModelPreferenceStore.shared.valueOrDefault(for: Prefs.Readers.slideSources) else { return }
            set(SlideSourcesStyle(stored: stored))
        }
    }

    private func set(_ style: SlideSourcesStyle) {
        lock.lock()
        known = style
        lock.unlock()
    }
}

/// A step's saved animation in its card: fetched, then shown at the step
/// the reference pins. A failure says why instead of drawing nothing.
struct MobileWalkthroughReferencedAnimation: View {
    let reference: WalkthroughAnimationReference

    private enum LoadState {
        case loading
        case loaded(MobileAnimationSiteStore.Page)
        case failed(String)
    }

    @State private var state: LoadState = .loading

    var body: some View {
        Group {
            switch state {
            case .loading:
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            case .loaded(let page):
                MobileAnimationPageWebView(page: page)
            case .failed(let message):
                Label(message, systemImage: "exclamationmark.triangle")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .textSelection(.disabled)
            }
        }
        .task(id: reference) {
            state = .loading
            do {
                state = .loaded(try await MobileAnimationSiteStore.shared.page(for: reference))
            } catch is CancellationError {
                return
            } catch {
                state = .failed(error.localizedDescription)
            }
        }
    }
}

/// The animation's page in a store of its own. Navigation stays on the
/// animation — its own scheme and host — and links out, forms to elsewhere
/// and popups go nowhere, as on the Mac.
struct MobileAnimationPageWebView: UIViewRepresentable {
    let page: MobileAnimationSiteStore.Page
    /// A Memory card's player: the card player's policy (no network), and the
    /// page scrolls inside its frame, where a walk's stage does not.
    var isCardPlayer = false
    /// Set for a concept's Quiz: the page's grades (page, figure, grade),
    /// heard as the Mac hears them (`LocalSiteServing.recallBridgeScript`),
    /// and ForeverLM's recall mode drawn over it (`recallQuizScript`).
    var onRecall: ((String, String, SiteRecallGrade) -> Void)? = nil
    /// Set while the learner circles part of a concept card: the page is a
    /// sheet to draw loops on with a finger (`ConceptCircleScript`), and each
    /// loop closed reports what the loops enclose, with a picture of the card
    /// as it then looks.
    var onCircle: ((ConceptCircle) -> Void)? = nil
    /// Moved on to take the loops away.
    var circleClearGeneration = 0
    /// A page read on its own, not a walk's stage: one taller than the screen scrolls.
    var scrolls = false
    /// Told the page's own background once it has one, for the screen around it to take.
    var onPageColor: ((UIColor) -> Void)? = nil

    private static let recallContentWorld = WKContentWorld.world(name: "ForeverLMConceptRecall")
    /// Circle's own world, as on the Mac: the page cannot reach its handler.
    private static let circleContentWorld = WKContentWorld.world(name: "ForeverLMConceptCircle")
    private static let circleMessageName = "foreverlmConceptCircle"

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        configuration.preferences.javaScriptCanOpenWindowsAutomatically = false
        configuration.allowsInlineMediaPlayback = true
        if isCardPlayer {
            MobileLocalSiteSchemeHandler.installCardPlayer(on: configuration)
            // A recall card's `?figure=` address shows that figure alone.
            configuration.userContentController.addUserScript(
                WKUserScript(source: LocalSiteServing.figureFocusScript, injectionTime: .atDocumentEnd, forMainFrameOnly: true)
            )
        } else {
            MobileLocalSiteSchemeHandler.install(on: configuration)
        }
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
        context.coordinator.onCircle = onCircle
        context.coordinator.appliedCircleClear = circleClearGeneration
        if onCircle != nil {
            let controller = configuration.userContentController
            controller.addUserScript(WKUserScript(
                source: ConceptCircleScript.source(messageName: Self.circleMessageName),
                injectionTime: .atDocumentEnd, forMainFrameOnly: true, in: Self.circleContentWorld
            ))
            // The sheet is up as soon as the page is: the screen is for drawing.
            controller.addUserScript(WKUserScript(
                source: "window.__foreverlmSiteCircle && window.__foreverlmSiteCircle(true);",
                injectionTime: .atDocumentEnd, forMainFrameOnly: true, in: Self.circleContentWorld
            ))
            controller.add(context.coordinator, contentWorld: Self.circleContentWorld, name: Self.circleMessageName)
        }
        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.navigationDelegate = context.coordinator
        webView.uiDelegate = context.coordinator
        webView.isOpaque = false
        webView.backgroundColor = .clear
        webView.scrollView.isScrollEnabled = isCardPlayer || scrolls
        context.coordinator.onPageColor = onPageColor
        load(into: webView, coordinator: context.coordinator)
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        context.coordinator.onRecall = onRecall
        context.coordinator.onCircle = onCircle
        context.coordinator.onPageColor = onPageColor
        if onCircle != nil, context.coordinator.appliedCircleClear != circleClearGeneration {
            context.coordinator.appliedCircleClear = circleClearGeneration
            webView.evaluateJavaScript(
                "window.__foreverlmSiteCircleClear && window.__foreverlmSiteCircleClear();",
                in: nil, in: Self.circleContentWorld, completionHandler: nil
            )
        }
        load(into: webView, coordinator: context.coordinator)
    }

    static func dismantleUIView(_ webView: WKWebView, coordinator: Coordinator) {
        webView.configuration.userContentController.removeScriptMessageHandler(forName: LocalSiteServing.recallMessageName, contentWorld: recallContentWorld)
        webView.configuration.userContentController.removeScriptMessageHandler(forName: circleMessageName, contentWorld: circleContentWorld)
    }

    private func load(into webView: WKWebView, coordinator: Coordinator) {
        guard coordinator.loaded != page else { return }
        coordinator.loaded = page
        switch page {
        case .local(let url):
            coordinator.home = url
            webView.load(URLRequest(url: url))
        }
    }

    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandler {
        var loaded: MobileAnimationSiteStore.Page?
        var home: URL?
        var onRecall: ((String, String, SiteRecallGrade) -> Void)?
        var onCircle: ((ConceptCircle) -> Void)?
        var appliedCircleClear = 0
        var onPageColor: ((UIColor) -> Void)?
        private var reports = 0

        /// The page's own background, read once it has loaded: the body's, else the
        /// document's. A page that paints neither, or paints one that is see-through, reports none.
        private func reportPageColor(of webView: WKWebView) {
            let script = """
            [document.body, document.documentElement].map(e => e ? (getComputedStyle(e).backgroundColor.match(/[\\d.]+/g) || []).map(Number) : [])
                .find(c => c.length === 3 || c[3] === 1) || null
            """
            webView.evaluateJavaScript(script, in: nil, in: .defaultClient) { [weak self] result in
                guard case .success(let value) = result, let parts = value as? [Double], parts.count >= 3 else { return }
                self?.onPageColor?(UIColor(red: parts[0] / 255, green: parts[1] / 255, blue: parts[2] / 255, alpha: 1))
            }
        }

        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            if message.name == MobileAnimationPageWebView.circleMessageName {
                guard let body = message.body as? [String: Any], body["type"] as? String == "circleDrawn",
                      let webView = message.webView else { return }
                report(ConceptCircle(payload: body), in: webView)
                return
            }
            guard message.name == LocalSiteServing.recallMessageName,
                  let body = message.body as? [String: Any],
                  let page = body["page"] as? String, let figure = body["figure"] as? String,
                  let grade = (body["grade"] as? String).flatMap(SiteRecallGrade.init(rawValue:)) else { return }
            onRecall?(page, figure, grade)
        }

        /// A card opened to circle reports at once, with no loops: the card as
        /// it looks goes with a request that circles nothing, as on the Mac.
        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            if onPageColor != nil { reportPageColor(of: webView) }
            guard onCircle != nil else { return }
            report(ConceptCircle(), in: webView)
        }

        /// What the loops enclose, with the card as it now looks, the loops
        /// on it: the picture a model that reads pictures is shown.
        private func report(_ circle: ConceptCircle, in webView: WKWebView) {
            reports += 1
            let report = reports
            let configuration = WKSnapshotConfiguration()
            configuration.afterScreenUpdates = true
            webView.takeSnapshot(with: configuration) { [weak self] image, _ in
                // A loop drawn while an earlier picture was taken wins.
                guard let self, report == self.reports else { return }
                var circle = circle
                circle.picture = image.flatMap(Self.jpeg)
                self.onCircle?(circle)
            }
        }

        /// The picture as JPEG, at most 1600 pixels on its longer side.
        static func jpeg(_ image: UIImage) -> Data? {
            let width = image.size.width * image.scale
            let height = image.size.height * image.scale
            guard width > 0, height > 0 else { return nil }
            let factor = min(1, 1_600 / max(width, height))
            let size = CGSize(width: (width * factor).rounded(), height: (height * factor).rounded())
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1
            format.opaque = true
            let drawn = UIGraphicsImageRenderer(size: size, format: format).image { context in
                UIColor.white.setFill()
                context.fill(CGRect(origin: .zero, size: size))
                image.draw(in: CGRect(origin: .zero, size: size))
            }
            return drawn.jpegData(compressionQuality: 0.82)
        }

        func webView(
            _ webView: WKWebView,
            decidePolicyFor navigationAction: WKNavigationAction,
            decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void
        ) {
            guard let url = navigationAction.request.url, let home else {
                decisionHandler(.cancel)
                return
            }
            let sameSite = url.scheme?.lowercased() == home.scheme?.lowercased()
                && url.host?.lowercased() == home.host?.lowercased()
            decisionHandler(sameSite || url.absoluteString == "about:blank" ? .allow : .cancel)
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

/// A Memory card's animation on the phone: the animation's record fetched when
/// the face is on screen (a card holds no web view for a face nobody is
/// looking at), then played from its own page in the card player's web view,
/// with the page's controls. A failure says why instead of drawing nothing.
struct MobileCardAnimationView: View {
    let image: MemoryCardImage

    private enum LoadState {
        case loading
        case loaded(MobileAnimationSiteStore.Page)
        case failed(String)
    }

    @State private var state: LoadState = .loading

    var body: some View {
        Group {
            switch state {
            case .loading:
                ProgressView()
                    .frame(maxWidth: .infinity, minHeight: 90)
            case .loaded(let page):
                MobileAnimationPageWebView(page: page, isCardPlayer: true)
                    .frame(height: 340)
            case .failed(let message):
                Label(message, systemImage: "exclamationmark.triangle")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 90)
                    .textSelection(.disabled)
            }
        }
        .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.primary.opacity(0.08)))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(image.alt)
        .accessibilityIdentifier("memory.cards.animation")
        .task(id: image.target) {
            guard let animationID = image.animationID else {
                state = .failed("This animation's address is not one this phone can play.")
                return
            }
            state = .loading
            do {
                var page = try await MobileAnimationSiteStore.shared.page(forAnimationID: animationID)
                // A recall card shows one figure: the Mac's `?figure=` address.
                if let figure = image.figureID, case .local(let root) = page,
                   var components = URLComponents(url: root, resolvingAgainstBaseURL: false) {
                    components.queryItems = [URLQueryItem(name: LocalSiteServing.figureQueryName, value: figure)]
                    if let url = components.url { page = .local(url) }
                }
                state = .loaded(page)
            } catch is CancellationError {
                return
            } catch {
                state = .failed(error.localizedDescription)
            }
        }
    }
}

// MARK: - Small pictures of concept cards

/// Each concept card's page as a small picture, for the rows of cards over an open one
/// (`ConceptWebRows`). A row can hold hundreds of cards, so a card's page is opened once, behind
/// the app, photographed and closed again, and the picture kept beside the card's files.
@MainActor
@Observable
final class MobileConceptThumbnails {
    static let shared = MobileConceptThumbnails()

    /// The page is laid out this wide, twice a phone's width, so the picture holds the whole of
    /// a card rather than its top corner.
    private static let layout = CGSize(width: 780, height: 520)
    /// The picture's width in points: enough for a card at the top of the map (`ConceptCardMap`),
    /// and small enough to keep a few hundred.
    private static let pictureWidth: CGFloat = 120
    private static let largeWidth: CGFloat = 400
    private static let loadTimeout: Duration = .seconds(20)
    /// How long a loaded page has to draw its first frame.
    private static let settleDelay: Duration = .milliseconds(800)
    private static let maximumConcurrent = 3
    /// The most pictures kept in memory; the rest are read from their files again.
    private static let maximumKept = 200

    /// Pictures by `key`.
    private(set) var images: [String: UIImage] = [:]
    @ObservationIgnored private var order: [String] = []
    @ObservationIgnored private var waiting: [(key: String, cardID: String, number: Int, isSlide: Bool)] = []
    @ObservationIgnored private var asked: Set<String> = []
    @ObservationIgnored private var running = 0
    @ObservationIgnored private let larges: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        cache.countLimit = 24
        return cache
    }()

    private init() {}

    /// A changed card is another picture.
    nonisolated static func key(cardID: String, revision: String?) -> String {
        cardID.lowercased() + ":" + (revision ?? "")
    }

    /// Has the card's picture made if it is not ready or on its way. The first cards of every row
    /// come before the rest: `number` is the card's place in its row.
    /// A slide's picture is the slide alone, not the page around it.
    func request(cardID: String, revision: String?, number: Int, isSlide: Bool = false) {
        let key = Self.key(cardID: cardID, revision: revision)
        guard images[key] == nil, asked.insert(key).inserted else { return }
        waiting.insert((key, cardID, number, isSlide), at: waiting.firstIndex { $0.number > number } ?? waiting.endIndex)
        // Once every row on screen has asked.
        Task { drain() }
    }

    /// A slide's picture as wide as the phone, for a page that shows a few large. Made once, and made
    /// again when the slide changed.
    func large(_ slide: MobileSpaceSlide) async -> UIImage? {
        let key = Self.key(cardID: slide.id, revision: slide.revision) as NSString
        if let held = larges.object(forKey: key) { return held }
        guard case .local(let url)? = try? await MobileAnimationSiteStore.shared.page(forSlideID: slide.id),
              let image = await Self.photograph(url, isSlide: true, width: Self.largeWidth) else { return nil }
        larges.setObject(image, forKey: key)
        return image
    }

    /// Takes a card scrolled away out of the line, so those on screen do not wait behind it.
    func withdraw(_ key: String) {
        guard let index = waiting.firstIndex(where: { $0.key == key }) else { return }
        waiting.remove(at: index)
        asked.remove(key)
    }

    private func drain() {
        while running < Self.maximumConcurrent, !waiting.isEmpty {
            let job = waiting.removeFirst()
            running += 1
            Task {
                let image = await Self.picture(of: job.cardID, isSlide: job.isSlide)
                running -= 1
                // One that failed (no network, say) is asked for again when it is next on screen.
                asked.remove(job.key)
                if let image { keep(image, for: job.key) }
                drain()
            }
        }
    }

    private func keep(_ image: UIImage, for key: String) {
        images[key] = image
        order.append(key)
        if order.count > Self.maximumKept { images[order.removeFirst()] = nil }
    }

    private static func picture(of cardID: String, isSlide: Bool) async -> UIImage? {
        // Also brings the card's files up to its current revision, which drops an older picture.
        guard case .local(let url)? = try? await MobileAnimationSiteStore.shared.page(forArtifactID: cardID, isAnimation: true)
        else { return nil }
        let file = MobileAnimationSiteStore.thumbnailFile(artifactID: cardID, isSlide: isSlide)
        let held = await Task.detached(priority: .utility) {
            UIImage(contentsOfFile: file.path)?.preparingForDisplay()
        }.value
        if let held { return held }
        guard let image = await photograph(url, isSlide: isSlide) else { return nil }
        Task.detached(priority: .utility) {
            try? image.jpegData(compressionQuality: 0.8)?.write(to: file, options: .atomic)
        }
        return image
    }

    private static func photograph(_ url: URL, isSlide: Bool, width: CGFloat = pictureWidth) async -> UIImage? {
        // WebKit draws a page only in a window: this one lies behind the app's own views.
        // Cards on screen as the app comes forward ask before its scene is active.
        var active: UIWindow?
        for _ in 0..<50 {
            active = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
                .first { $0.activationState == .foregroundActive }?.windows.first
            if active != nil { break }
            try? await Task.sleep(for: .milliseconds(100))
        }
        guard let window = active else { return nil }
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        configuration.preferences.javaScriptCanOpenWindowsAutomatically = false
        configuration.mediaTypesRequiringUserActionForPlayback = .all
        if isSlide { MobileSlidePage.prepare(configuration) } else { MobileLocalSiteSchemeHandler.install(on: configuration) }
        let webView = WKWebView(frame: CGRect(origin: .zero, size: isSlide ? MobileSlidePage.layout : layout), configuration: configuration)
        webView.isUserInteractionEnabled = false
        // The window's safe area would push the slide down.
        if isSlide { webView.scrollView.contentInsetAdjustmentBehavior = .never }
        webView.accessibilityElementsHidden = true
        let load = PageLoad()
        webView.navigationDelegate = load
        window.insertSubview(webView, at: 0)
        defer { webView.removeFromSuperview() }
        guard await load.finished(url, in: webView, timeout: loadTimeout) else { return nil }
        try? await Task.sleep(for: settleDelay)
        let snapshot = WKSnapshotConfiguration()
        snapshot.snapshotWidth = NSNumber(value: Double(width))
        if isSlide, var slide = await MobileSlidePage.frame(in: webView) {
            // One lower on its page is whole only once the page is laid out that tall.
            let height = MobileSlidePage.pageHeight(for: slide)
            if height > webView.bounds.height {
                webView.frame.size.height = height
                try? await Task.sleep(for: .milliseconds(300))
                slide = await MobileSlidePage.frame(in: webView) ?? slide
            }
            snapshot.rect = slide.intersection(webView.bounds)
        }
        return try? await webView.takeSnapshot(configuration: snapshot)
    }

    /// Answers once: whether the page loaded in time.
    @MainActor
    private final class PageLoad: NSObject, WKNavigationDelegate {
        private var continuation: CheckedContinuation<Bool, Never>?

        func finished(_ url: URL, in webView: WKWebView, timeout: Duration) async -> Bool {
            let limit = Task { [weak self] in
                try await Task.sleep(for: timeout)
                self?.resume(false)
            }
            defer { limit.cancel() }
            return await withCheckedContinuation { continuation in
                self.continuation = continuation
                webView.load(URLRequest(url: url))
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
    }
}
