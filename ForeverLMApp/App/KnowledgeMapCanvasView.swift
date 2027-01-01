import OSLog
import SwiftUI
import UniformTypeIdentifiers
import WebKit

// The Mac's side of the parity build (docs/knowledge-map-design.md, "The
// renderer's design"): the messages the page posts for sizing, arrow styles,
// writing in place, menus, keys and clicks are answered in
// `KnowledgeMapCanvasView+Parity.swift`, and the native menu is built in
// `KnowledgeMapCanvasMenu.swift`.

/// A slide's picture as the Canvas's page asks for it: the card, and how many
/// pixels wide it is drawn (`noteWant` in knowledge-map.js).
struct KnowledgeMapPictureWant: Hashable {
    var ref: String
    var width: Int

    /// The page's list, `[[ref, width]]`; anything else in it is left out.
    static func list(_ value: Any?) -> [KnowledgeMapPictureWant] {
        (value as? [Any] ?? []).compactMap { entry in
            guard let pair = entry as? [Any], pair.count == 2, let ref = pair[0] as? String,
                  let width = (pair[1] as? NSNumber)?.intValue, (1...KnowledgeMapFigureFiles.wholeWidth).contains(width) else { return nil }
            return KnowledgeMapPictureWant(ref: ref, width: width)
        }
    }
}

/// The Map's plane: the renderer in `KnowledgeMapResources/` (built from
/// `Web/KnowledgeMap/`), in a web view. It draws and takes pointer input; every
/// change the learner makes comes back as a message, and the model writes it.
///
/// One message handler, `knowledgeMap`, carries `{type, …}`; the page's
/// `window.knowledgeMap` takes the model's layout, cards, lens and commands.
/// The revisions are passed in so a change to any of them updates the view.
struct KnowledgeMapCanvasView: NSViewRepresentable {
    let model: KnowledgeMapModel
    let layoutRevision: Int
    let contentRevision: Int
    let lensRevision: Int
    let summariesRevision: Int
    let commandCount: Int
    let onOpen: (String) -> Void
    let onNoteRequested: (Double, Double) -> Void
    /// Sources, Docs and notebooks dragged in from the rest of the app,
    /// dropped at a point in the view.
    let onDrop: (KnowledgeMapWebView.Drop) -> Void
    /// Sources or Docs dropped on a placed Idea: link them as its evidence.
    let onLinkEvidence: (_ ideaRef: String, _ refs: [String]) -> Void
    /// A Map pane's canvas, or the window the Map was extended to on another
    /// display, which runs no queued commands and reports no view.
    var role: Role = .pane
    /// Filled with the coordinator, for what addresses this canvas itself.
    var handle: KnowledgeMapCanvasHandle?
    // MARK: Proposals and faces (WP-B1)
    var proposalsRevision = 0
    var facesRevision = 0
    // MARK: Memory (WP-B2)
    /// `KnowledgeMapMemory.syncToken`: the Memory layer and a review in place.
    var memorySync = 0
    /// The window this canvas is in: a review in place runs in its own window's canvas only.
    var windowID: UUID?
    /// `KnowledgeMapModel.sharedRevision`: a shared canvas's room, cards and pictures.
    var sharedRevision = 0
    /// The app around the canvas: what opening a card beside the Canvas, a
    /// written Idea and a menu's items reach for beyond the model.
    @Environment(StudioViewModel.self) private var viewModel
    @Environment(StudioWindowState.self) private var windowState

    enum Role {
        case pane
        case extensionWindow
        /// The page an agent's pictures are drawn by, on no screen
        /// (`CanvasAgentScreen`): nobody points at it, and it moves nothing.
        case agent
    }

    static let messageHandlerName = "knowledgeMap"

    func makeCoordinator() -> Coordinator {
        Coordinator(model: model, role: role, onOpen: onOpen, onNoteRequested: onNoteRequested, onLinkEvidence: onLinkEvidence)
    }

    func makeNSView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.userContentController = WKUserContentController()
        configuration.websiteDataStore = .nonPersistent()
        SharedWebKit.applySharedProcessPool(to: configuration)
        SharedWebKit.disableSystemWritingTools(on: configuration)
        // A site's figure plays in place over its card: the renderer frames
        // its page from the site server, shown alone (`?figure=<id>`) and
        // sized to the card (`LocalSiteServing.canvasLiveScript`). Both
        // scripts do nothing in a frame whose address names no figure, the
        // Canvas page itself included.
        LocalSiteSchemeHandler.install(on: configuration)
        configuration.mediaTypesRequiringUserActionForPlayback = .audio
        // A slide's link asks for a window on a click, never by itself.
        configuration.preferences.javaScriptCanOpenWindowsAutomatically = false
        for source in [LocalSiteServing.figureFocusScript, LocalSiteServing.canvasLiveScript] {
            configuration.userContentController.addUserScript(
                WKUserScript(source: source, injectionTime: .atDocumentEnd, forMainFrameOnly: false)
            )
        }
        let webView = KnowledgeMapWebView(frame: .zero, configuration: configuration)
        webView.onDrop = onDrop
        webView.setValue(false, forKey: "drawsBackground")
        // The page zooms its own plane: WebKit's page zoom stays off, and the
        // trackpad's pinch and two-finger double tap are handed to the page
        // (`KnowledgeMapWebView.magnify(with:)`).
        webView.allowsMagnification = false
        let coordinator = context.coordinator
        webView.onPinch = { [weak coordinator] factor, point in coordinator?.pinch(factor, at: point) }
        webView.onPasteCards = { [weak coordinator] in coordinator?.paste(at: nil) }
        webView.onSmartZoom = { [weak coordinator] point in coordinator?.smartZoom(at: point) }
        webView.allowsBackForwardNavigationGestures = false
        webView.configuration.userContentController.add(
            WeakScriptMessageHandler(context.coordinator),
            name: Self.messageHandlerName
        )
        context.coordinator.webView = webView
        webView.navigationDelegate = context.coordinator
        webView.uiDelegate = context.coordinator
        KnowledgeMapCarriedCards.shared.add(context.coordinator)
        context.coordinator.actions = KnowledgeMapCanvasActions(vm: viewModel, windowState: windowState)
        handle?.coordinator = context.coordinator
        guard let page = Bundle.main.url(
            forResource: "knowledge-map",
            withExtension: "html",
            subdirectory: "KnowledgeMapResources"
        ) else {
            let model = model
            Task { @MainActor in model.rendererError = "The Canvas page is missing from this build." }
            return webView
        }
        webView.loadFileURL(page, allowingReadAccessTo: page.deletingLastPathComponent())
        return webView
    }

    func updateNSView(_ webView: WKWebView, context: Context) {
        // Hidden with its pane tab when kept behind another (`StudioKeptPaneTabs`).
        StudioKeptPaneTabs.apply(isShown: context.environment.studioPaneTabIsShown, to: webView)
        context.coordinator.onOpen = onOpen
        context.coordinator.onNoteRequested = onNoteRequested
        context.coordinator.onLinkEvidence = onLinkEvidence
        context.coordinator.actions = KnowledgeMapCanvasActions(vm: viewModel, windowState: windowState)
        context.coordinator.memoryWindowID = windowID // Memory (WP-B2)
        (webView as? KnowledgeMapWebView)?.onDrop = onDrop
        // Pushing drains the model's command queue, a change to observed
        // state; it runs after this update rather than inside it.
        let coordinator = context.coordinator
        Task { @MainActor in coordinator.sync() }
    }

    static func dismantleNSView(_ webView: WKWebView, coordinator: Coordinator) {
        if coordinator.role == .pane, let window = coordinator.actions?.windowState.id {
            coordinator.model.showingWindowIDs.remove(window)
        }
        coordinator.leaveLive()
        KnowledgeMapCarriedCards.shared.remove(coordinator)
        webView.configuration.userContentController.removeScriptMessageHandler(forName: messageHandlerName)
        coordinator.removeRendererHooks()
        coordinator.webView = nil
        KnowledgeMapDisplayExtension.shared.canvasWentAway(coordinator)
    }

    /// The page holds the handler; this keeps it from holding the coordinator.
    private final class WeakScriptMessageHandler: NSObject, WKScriptMessageHandler {
        weak var target: WKScriptMessageHandler?

        init(_ target: WKScriptMessageHandler) {
            self.target = target
        }

        func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
            target?.userContentController(controller, didReceive: message)
        }
    }

    @MainActor
    final class Coordinator: NSObject, WKScriptMessageHandler {
        let model: KnowledgeMapModel
        let role: Role
        var onOpen: (String) -> Void
        var onNoteRequested: (Double, Double) -> Void
        var onLinkEvidence: (String, [String]) -> Void
        weak var webView: WKWebView?
        /// The app around the canvas, set when it is made and on every update.
        var actions: KnowledgeMapCanvasActions?
        /// The display switches last told to the page (nil: not yet), and
        /// whether this canvas put its image exporter on the model.
        var displayPush: String?
        var installedExporter = false
        /// Whose exporter on the model is this pane's (`installImageExporter`).
        let exporterID = UUID()
        var observingDisplay = false
        private(set) var isReady = false
        private var pushedLayout = -1
        private var pushedContent = -1
        private var pushedLens = -1
        private var pushedSummaries = -1
        // MARK: Proposals and faces (WP-B1)
        private var pushedProposals = -1
        private var pushedFaces = -1
        // MARK: Memory (WP-B2)
        var memoryPushes = KnowledgeMapMemoryPushes()
        var memoryWindowID: UUID?
        // MARK: Shared, live (KnowledgeMapCanvasView+Live.swift)
        var live = KnowledgeMapLiveState()
        // MARK: Agents (KnowledgeMapCanvasView+Agents.swift)
        var pushedAgents: [CanvasAgentPresence] = []
        var observingAgents = false
        /// When pictures last went to the page, and whether slides' pictures
        /// are being read or photographed for it: what a picture of the canvas
        /// waits for.
        private(set) var lastPicturesAt: ContinuousClock.Instant?
        var isMakingPictures: Bool { photographing || readsUnderWay > 0 || firstCards != nil }
        /// The cards the page has, and the first ones on their way to it.
        private var sentContent: KnowledgeMapContent?
        private var firstCards: Task<Void, Never>?

        init(
            model: KnowledgeMapModel,
            role: Role,
            onOpen: @escaping (String) -> Void,
            onNoteRequested: @escaping (Double, Double) -> Void,
            onLinkEvidence: @escaping (String, [String]) -> Void
        ) {
            self.model = model
            self.role = role
            self.onOpen = onOpen
            self.onNoteRequested = onNoteRequested
            self.onLinkEvidence = onLinkEvidence
        }

        /// Pushes whatever the page has not seen yet: the cards, then the
        /// layout, then the lens, then the queued commands.
        func sync() {
            guard isReady else { return }
            if pushedContent != model.contentRevision {
                // Nothing goes before the first cards: all else is about them.
                guard let sent = sentContent else { return sendFirstCards() }
                pushedContent = model.contentRevision
                let content = model.content
                sentContent = content
                if let change = KnowledgeMapContentChange(from: sent, to: content) {
                    if !change.isEmpty { call("changeContent", json(change)) }
                } else {
                    call("setContent", json(content))
                }
                sendThumbnails()
            }
            // A page that has its cards already goes there at once.
            if role == .pane, model.returnView != nil, sentContent != nil { goBackToLostView() }
            if pushedLayout != model.layoutRevision {
                pushedLayout = model.layoutRevision
                call("setLayout", json(model.layout))
                // A region's cards change with the layout, and with them
                // whether it still has a summary to show (`summariesPayload`).
                call("setSummaries", json(model.summariesPayload))
                pushedSummaries = model.summariesRevision
                // A page turned asks for the next page's picture, and a
                // picture just placed for its own.
                sendPagePictures()
                sendPlacedPictures()
                sendFigurePictures()
                sendArtwork()
            }
            if pushedLens != model.lensRevision {
                pushedLens = model.lensRevision
                if let lens = model.lens {
                    call("applyLens", json(lens))
                    sendArtwork()
                } else {
                    call("clearLens")
                }
            }
            if pushedSummaries != model.summariesRevision {
                pushedSummaries = model.summariesRevision
                call("setSummaries", json(model.summariesPayload))
            }
            // MARK: Proposals and faces (WP-B1)
            if pushedProposals != model.proposalsRevision {
                pushedProposals = model.proposalsRevision
                call("setProposals", model.proposals.map { json($0) } ?? "null")
            }
            if pushedFaces != model.facesRevision {
                pushedFaces = model.facesRevision
                call("setFaces", json(model.facesPayload))
            }
            // A kept question's Idea, selected without flying to it.
            if role == .pane, let refs = model.askState.takePendingSelection() {
                call("mirror", json(["selection": refs]))
                // The page selects without saying so; the inspector follows,
                // a turn later (this runs while the view updates).
                DispatchQueue.main.async { [model] in
                    model.selection = refs
                    model.selectedRegionID = nil
                    model.selectedEdgeID = nil
                }
                KnowledgeMapDisplayExtension.shared.relay(from: self, method: "mirror", ["selection": refs])
            }
            // MARK: Memory (WP-B2)
            syncMemory()
            syncLive()
            // The queue is the pane's: the window extended to follows the
            // pane's camera and selection instead.
            guard role == .pane else { return }
            let window = actions?.windowState.id
            if let window { model.showingWindowIDs.insert(window) }
            for command in model.takeCommands(for: window) {
                perform(command.action)
            }
        }

        /// All the cards at once, only for a page that has none: with
        /// thousands, writing them out holds up the app, so it is done off the
        /// main actor. What changed meanwhile follows (`sync`).
        private func sendFirstCards() {
            guard firstCards == nil else { return }
            let content = model.content
            firstCards = Task { [weak self] in
                let text = await Task.detached(priority: .userInitiated) {
                    (try? JSONEncoder().encode(content)).map { String(decoding: $0, as: UTF8.self) } ?? "null"
                }.value
                guard let self, !Task.isCancelled else { return }
                self.firstCards = nil
                guard self.isReady else { return }
                self.sentContent = content
                self.call("setContent", text)
                self.sync()
                self.goBackToLostView()
            }
        }

        /// Where the learner was when the page was lost, not the whole canvas,
        /// which is what a page shows once it has its first cards.
        private func goBackToLostView() {
            if lostView == nil, role == .pane { lostView = model.returnView }
            model.returnView = nil
            if let lostView, let webView, lostView.span.w > 0 {
                let scale = Double(webView.bounds.width) / lostView.span.w
                callRenderer("setCamera", jsonObject: [
                    "scale": scale, "stays": true,
                    "ox": Double(webView.bounds.width) / 2 - lostView.center.x * scale,
                    "oy": Double(webView.bounds.height) / 2 - lostView.center.y * scale,
                ])
            }
            lostView = nil
        }

        /// The pictures the page has not been given yet, of the cards it can
        /// draw, rendered off the main actor through the Library's cache and
        /// sent in batches as data URLs (a web view can only be given bytes).
        /// Not the whole library's: thousands of pictures of cards on no
        /// canvas kept the app busy through each launch. One set down later is
        /// sent when the layout changes.
        private var sentThumbnails: Set<String> = []
        private var thumbnailTask: Task<Void, Never>?

        private func sendThumbnails() {
            sendClipPictures()
            sendPlacedPictures()
            sendFigurePictures()
            sendArtwork()
        }

        private func sendArtwork() {
            let drawn = model.drawnRefs
            let pending = model.artworkOrigins
                .filter { drawn.contains($0.key) && !sentThumbnails.contains($0.key) && sentPictures[$0.key] == nil }
                .sorted { $0.key < $1.key }
            guard !pending.isEmpty else { return }
            thumbnailTask?.cancel()
            thumbnailTask = Task { [weak self] in
                var batch: [String: String] = [:]
                for (ref, origin) in pending {
                    if Task.isCancelled { return }
                    guard let image = await SourceArtwork.thumbnail(for: origin, maxPixelSize: 192),
                          let dataURL = await SourceArtwork.encodedDataURL(from: image) else { continue }
                    batch[ref] = dataURL
                    if batch.count >= 24 {
                        self?.pushArtwork(batch)
                        batch = [:]
                    }
                }
                if !batch.isEmpty { self?.pushArtwork(batch) }
            }
        }

        /// The small pictures above, less any picture placed and sent whole
        /// since they were asked for: a late thumbnail must not cover it.
        private func pushArtwork(_ batch: [String: String]) {
            let kept = batch.filter { sentPictures[$0.key] == nil }
            if !kept.isEmpty { pushThumbnails(kept) }
        }

        /// Each placed picture of the Images library, drawn as large as
        /// `pictureSize` rather than as the Library's 192-pixel thumbnail: a
        /// picture is the card itself, read zoomed in, and a slide's words
        /// blur at 192 pixels. Only the placed ones, since the Library may hold
        /// hundreds; one placed later is sent when the layout changes, and one
        /// redrawn (its file changed) is sent again.
        private var sentPictures: [String: SourceArtwork.Origin] = [:]
        private var pictureTask: Task<Void, Never>?
        private static let pictureSize: CGFloat = 1600

        private func sendPlacedPictures() {
            var pending: [(ref: String, origin: SourceArtwork.Origin)] = []
            // A slide's cover is a picture of the library too, placed or not.
            let covers = Set(model.layout.placements.values.compactMap(\.cover).map { KnowledgeMap.ItemRef(kind: .picture, id: $0).description })
            for ref in covers.union(model.layout.placements.keys) where KnowledgeMap.ItemRef(ref)?.kind == .picture {
                guard let origin = model.artworkOrigins[ref], sentPictures[ref] != origin else { continue }
                pending.append((ref, origin))
            }
            pending.sort { $0.ref < $1.ref }
            guard !pending.isEmpty else { return }
            for item in pending { sentPictures[item.ref] = item.origin }
            pictureTask = Task { [weak self] in
                var batch: [String: String] = [:]
                for item in pending {
                    if Task.isCancelled { return }
                    guard let image = await SourceArtwork.thumbnail(for: item.origin, maxPixelSize: Self.pictureSize),
                          let dataURL = await SourceArtwork.encodedDataURL(from: image, quality: 0.9, transparent: covers.contains(item.ref)) else { continue }
                    batch[item.ref] = dataURL
                    if batch.count >= 4 {
                        self?.pushThumbnails(batch)
                        batch = [:]
                    }
                }
                if !batch.isEmpty { self?.pushThumbnails(batch) }
            }
        }

        /// Each placed figure of a site, photographed from its page
        /// (`KnowledgeMapFigurePictures`, which keeps the photographs on disk),
        /// sent small, and its shape told to the model so the card is drawn
        /// as tall as its figure. A sharper picture goes only of the cards the
        /// page shows larger, when it asks (`servePictures`): a canvas can
        /// hold thousands, more than a page can hold whole. The live page can
        /// open immediately. Only
        /// its own version's photograph may follow it. Track the last key
        /// requested per ref so undo also requests a fresh picture.
        private var sentFigures: [String: String] = [:]
        private var pagesToPhotograph: [[KnowledgeMapFigureCard]] = []
        private var photographing = false
        /// The pictures the page asked for last and has not been given, with
        /// the width it draws each at; those being read; and those whose
        /// photograph has to be taken first.
        private var wantedPictures: [KnowledgeMapPictureWant] = []
        private var picturesUnderWay: Set<KnowledgeMapPictureWant> = []
        private var awaitingPhotograph: [String: Int] = [:]
        /// The figures photographed again because their whole photograph was
        /// gone, by cache key: once each, so a full disk starts no endless round.
        private var photographedAgain: Set<String> = []
        /// How often each figure's photograph was tried and not taken, by
        /// cache key: its page can fail to load in time while the Mac is busy.
        private var photographTries: [String: Int] = [:]
        private static let mostPhotographTries = 3
        /// How many wanted pictures are read at once.
        private static let wantedAtOnce = 4
        /// How many rounds of `sendFigurePictures` are reading kept pictures.
        private var readsUnderWay = 0
        /// How many pages are photographed at once, as many as cards' pages.
        private static let figurePagesAtOnce = 3
        /// How many kept pictures are sent at once.
        private static let figuresAtOnce = 48
        /// How often, at most, the cards are built again for the shapes of
        /// kept pictures while those are being sent.
        private static let shapesEvery: Duration = .seconds(1)

        private func sendFigurePictures() {
            // Another member's figure comes with its picture: its site is not on this Mac.
            let placed = model.layout.placements.keys.filter { !model.isForeign($0) }.compactMap { model.figureCards[$0] }
            let refs = Set(placed.map(\.ref))
            sentFigures = sentFigures.filter { refs.contains($0.key) }
            let pending = placed.filter { !isCurrentFigure($0) }
                .sorted { ($0.artifactID, $0.page, $0.figureID) < ($1.artifactID, $1.page, $1.figureID) }
            guard !pending.isEmpty else { return }
            for figure in pending { sentFigures[figure.ref] = KnowledgeMapFigurePictures.cacheKey(figure) }
            readsUnderWay += 1
            Task { [weak self] in
                // A save can overtake any wait, including the first disk
                // lookup. Both cached and freshly taken pictures must match.
                var wanted: [KnowledgeMapFigureCard] = []
                var shapesAt = ContinuousClock.now
                for start in stride(from: 0, to: pending.count, by: Self.figuresAtOnce) {
                    guard let self else { return }
                    let batch = pending[start..<min(start + Self.figuresAtOnce, pending.count)].filter { self.isCurrentFigure($0) }
                    var ready = await KnowledgeMapFigurePictures.shared.readyPictures(for: batch, width: KnowledgeMapFigureFiles.smallWidth)
                    // A photograph from before the sources were written on slides does for a
                    // card this small: it is taken again once it is looked at up close
                    // (`servePictures`), not thousands at a time.
                    let lacking = batch.filter { ready[$0.ref] == nil }
                    if !lacking.isEmpty {
                        let earlier = await KnowledgeMapFigurePictures.shared.readyPictures(for: lacking, width: KnowledgeMapFigureFiles.smallWidth, earlier: true)
                        ready.merge(earlier) { new, _ in new }
                    }
                    let current = batch.filter { self.isCurrentFigure($0) }
                    // Another member of a shared canvas is only ever given the new one.
                    let old = Set(lacking.map(\.ref))
                    wanted += current.filter { ready[$0.ref] == nil || (old.contains($0.ref) && self.needsGiving($0.ref)) }
                    let pictures = ready.filter { ref, _ in current.contains { $0.ref == ref } }
                    let rebuilds = ContinuousClock.now - shapesAt > Self.shapesEvery
                    if rebuilds { shapesAt = .now }
                    self.model.noteFigureAspects(pictures.mapValues(\.aspect), rebuilds: rebuilds)
                    await self.push(pictures, width: KnowledgeMapFigureFiles.smallWidth)
                    await self.giveFigures(current)
                }
                guard let self else { return }
                self.readsUnderWay -= 1
                self.model.noteFigureAspects([:])
                self.queuePhotographs(wanted)
            }
        }

        // Put a new edit ahead of the remaining pages of a large deck.
        // The current round can finish, but stale results cannot be sent.
        private func queuePhotographs(_ figures: [KnowledgeMapFigureCard]) {
            let current = figures.filter { isCurrentFigure($0) }
            guard !current.isEmpty else { return }
            let pages = Dictionary(grouping: current) { "\($0.artifactID)|\($0.page)" }
            pagesToPhotograph.append(contentsOf: pages.sorted { $0.key > $1.key }.map(\.value))
            startPhotographing()
        }

        private func startPhotographing() {
            guard !photographing, !pagesToPhotograph.isEmpty else { return }
            photographing = true
            Task { [weak self] in
                // The next page starts as soon as one is done, the last of the
                // line first: a slow page holds up none of the others.
                await withTaskGroup(of: Void.self) { group in
                    var running = 0
                    while true {
                        while running < Self.figurePagesAtOnce, let page = self?.pagesToPhotograph.popLast() {
                            running += 1
                            group.addTask { @MainActor [weak self] in await self?.sendFigures(page) }
                        }
                        guard await group.next() != nil else { break }
                        running -= 1
                    }
                }
                self?.photographing = false
                // Any that joined the line as its last page was finished.
                self?.startPhotographing()
            }
        }

        /// What the page shows and has no picture of, or none as sharp as it
        /// is drawn: read from disk a few at once, the page's latest list
        /// alone, so what was scrolled past is not read.
        private func servePictures() {
            while picturesUnderWay.count < Self.wantedAtOnce, let index = wantedPictures.firstIndex(where: { !picturesUnderWay.contains($0) }) {
                let want = wantedPictures.remove(at: index)
                guard let figure = model.figureCards[want.ref], isCurrentFigure(figure) else { continue }
                picturesUnderWay.insert(want)
                Task { [weak self] in
                    let picture = await KnowledgeMapFigurePictures.shared.readyPictures(for: [figure], width: want.width)
                    guard let self else { return }
                    if self.isCurrentFigure(figure) {
                        if picture.isEmpty {
                            let earlier = await KnowledgeMapFigurePictures.shared.readyPictures(for: [figure], width: want.width, earlier: true)
                            if self.isCurrentFigure(figure) {
                                await self.push(earlier, width: want.width)
                                self.photographFirst(figure, width: want.width)
                            }
                        } else {
                            await self.push(picture, width: want.width)
                        }
                    }
                    self.picturesUnderWay.remove(want)
                    self.servePictures()
                }
            }
        }

        /// A card on screen whose photograph is not kept goes ahead of the
        /// line, which can be thousands long.
        private func photographFirst(_ figure: KnowledgeMapFigureCard, width: Int) {
            awaitingPhotograph[figure.ref] = width
            if let index = pagesToPhotograph.lastIndex(where: { $0.contains { $0.ref == figure.ref } }) {
                pagesToPhotograph.append(pagesToPhotograph.remove(at: index))
            } else if !KnowledgeMapFigurePictures.shared.isMissing(figure),
                      photographedAgain.insert(KnowledgeMapFigurePictures.cacheKey(figure)).inserted {
                queuePhotographs([figure])
            }
        }

        /// The pictures an export of `refs` at `scale` draws, as sharp as it
        /// draws them, brought to the page before it is drawn. One with no
        /// photograph yet is left as it is.
        func bringExportPictures(scale: Double, refs: String) async throws {
            let answer = try await webView?.evaluateJavaScript("window.knowledgeMap ? window.knowledgeMap.picturesForExport(\(scale), \(refs)) : []")
            let wants = KnowledgeMapPictureWant.list(answer)
            // A few slides get their sources on them first. Many would take too long: those
            // not looked at since go as they were.
            if wants.count <= 40 { _ = await KnowledgeMapFigurePictures.shared.pictures(for: wants.compactMap { model.figureCards[$0.ref] }) }
            for (width, group) in Dictionary(grouping: wants, by: \.width) {
                for start in stride(from: 0, to: group.count, by: 16) {
                    let figures = group[start..<min(start + 16, group.count)].compactMap { model.figureCards[$0.ref] }
                    let new = await KnowledgeMapFigurePictures.shared.readyPictures(for: figures, width: width)
                    let earlier = await KnowledgeMapFigurePictures.shared.readyPictures(for: figures.filter { new[$0.ref] == nil }, width: width, earlier: true)
                    let pictures = new.merging(earlier) { new, _ in new }
                    let list: [[String: Any]] = figures.compactMap { figure in
                        pictures[figure.ref].map { ["ref": figure.ref, "tier": width, "live": figure.liveAddress, "src": $0.dataURL] }
                    }
                    guard !list.isEmpty, let webView else { continue }
                    _ = try await webView.callAsyncJavaScript(
                        "await window.knowledgeMap.setExportPictures(pictures)", arguments: ["pictures": list], in: nil, contentWorld: .page
                    )
                }
            }
        }

        private func isCurrentFigure(_ figure: KnowledgeMapFigureCard) -> Bool {
            sentFigures[figure.ref] == KnowledgeMapFigurePictures.cacheKey(figure)
                && model.figureCards[figure.ref]?.liveAddress == figure.liveAddress
        }

        /// One page's figures, photographed if need be. Publish the sizes
        /// in the same turn as the images, before another save can intervene.
        private func sendFigures(_ group: [KnowledgeMapFigureCard]) async {
            let wanted = group.filter { isCurrentFigure($0) }
            guard !wanted.isEmpty else { return }
            let pictures = await KnowledgeMapFigurePictures.shared.pictures(for: wanted)
            let small = await KnowledgeMapFigurePictures.small(pictures)
            let current = wanted.filter { isCurrentFigure($0) }
            let shown = small.filter { ref, _ in current.contains { $0.ref == ref } }
            var aspects = shown.mapValues(\.aspect)
            var again: [KnowledgeMapFigureCard] = []
            for figure in current where pictures[figure.ref] == nil {
                let key = KnowledgeMapFigurePictures.cacheKey(figure)
                if KnowledgeMapFigurePictures.shared.isMissing(figure) {
                    aspects[figure.ref] = 0
                } else if photographTries[key, default: 0] + 1 < Self.mostPhotographTries {
                    photographTries[key, default: 0] += 1
                    again.append(figure)
                } else {
                    // Its page was saved while it was photographed, or never
                    // loads: asked for again when the next cards arrive.
                    photographTries[key] = nil
                    sentFigures[figure.ref] = ""
                }
            }
            // Behind every other page: the line is taken from its end.
            if !again.isEmpty { pagesToPhotograph.insert(again, at: 0) }
            model.noteFigureAspects(aspects)
            await push(shown, width: KnowledgeMapFigureFiles.smallWidth)
            await giveFigures(current)
            // The page waits for these larger, and does not ask twice.
            for figure in current where !again.contains(where: { $0.ref == figure.ref }) {
                guard let width = awaitingPhotograph.removeValue(forKey: figure.ref), width > KnowledgeMapFigureFiles.smallWidth else { continue }
                wantedPictures.append(KnowledgeMapPictureWant(ref: figure.ref, width: width))
            }
            servePictures()
        }

        /// Gives the page `pictures`, asked for at `width`, and waits until it
        /// has them, so that thousands do not pile up in front of it.
        private func push(_ pictures: [String: KnowledgeMapFigurePicture], width: Int) async {
            guard !pictures.isEmpty else { return }
            // The width its page laid it out at: its live view lays the page
            // out as wide, so it reflows as photographed.
            call("setLiveWidths", json(pictures.mapValues(\.width)))
            // Written by hand: a data URL made here is base64, with nothing
            // to escape, and the encoder reads each of its letters.
            let list = pictures.map { ref, picture in
                "{\"ref\":\(json(ref)),\"tier\":\(width),\"live\":\(json(model.figureCards[ref]?.liveAddress)),\"src\":\"\(picture.dataURL)\"}"
            }.joined(separator: ",")
            await withCheckedContinuation { continuation in
                run("setPictures", ["[" + list + "]"]) { continuation.resume() }
            }
        }

        /// Another member of a shared canvas is given a slide's picture as
        /// large as they can come to look at it: its page is not on their Mac.
        private func giveFigures(_ figures: [KnowledgeMapFigureCard]) async {
            for figure in figures where needsGiving(figure.ref) {
                let picture = await KnowledgeMapFigurePictures.shared.readyPictures(for: [figure], width: Int(Self.pictureSize))[figure.ref]
                if let picture, isCurrentFigure(figure) { givePictures([figure.ref: picture.dataURL]) }
            }
        }

        /// Each clip's picture, drawn from its page region once and kept by
        /// ref: a note written on a clip changes its card, never its picture.
        private var clipTask: Task<Void, Never>?

        /// Each page card's picture, and each page face's, drawn from its PDF's
        /// page once and kept by ref (`page:<sourceID>:<n>`: a page face of that
        /// page and a page card of it are the one picture), four to a push, the
        /// page cards in the order they run and then the page faces.
        private var pageTask: Task<Void, Never>?

        private func sendPagePictures() {
            var pending: [(ref: String, sourceID: String, page: Int)] = []
            for node in model.content.nodes where node.kind == "page" && !sentThumbnails.contains(node.ref) && !model.isForeign(node.ref) {
                guard let parts = KnowledgeMap.ItemRef(node.ref)?.pageParts else { continue }
                pending.append((node.ref, parts.sourceID, parts.page))
            }
            pending.sort { $0.ref.localizedStandardCompare($1.ref) == .orderedAscending }
            // A page face shows the page its placement names, within the PDF.
            var faces: [(ref: String, sourceID: String, page: Int)] = []
            for (ref, placement) in model.layout.placements {
                guard !model.isForeign(ref), let page = placement.page, let node = model.nodesByRef[ref], node.kind == "source",
                      let pageCount = node.pages, pageCount > 0, let item = KnowledgeMap.ItemRef(ref) else { continue }
                let shown = KnowledgeMap.pageRef(sourceID: item.id, page: min(max(page, 1), pageCount))
                if !sentThumbnails.contains(shown), !pending.contains(where: { $0.ref == shown }) {
                    faces.append((shown, item.id, min(max(page, 1), pageCount)))
                }
            }
            faces.sort { $0.ref.localizedStandardCompare($1.ref) == .orderedAscending }
            pending += faces
            guard !pending.isEmpty, let draw = model.pagePicture else { return }
            sentThumbnails.formUnion(pending.map(\.ref))
            pageTask = Task { [weak self] in
                var batch: [String: String] = [:]
                for item in pending {
                    if Task.isCancelled { return }
                    guard let dataURL = await draw(item.sourceID, item.page) else { continue }
                    batch[item.ref] = dataURL
                    if batch.count >= 4 {
                        self?.pushThumbnails(batch)
                        batch = [:]
                    }
                }
                if !batch.isEmpty { self?.pushThumbnails(batch) }
            }
        }

        private func sendClipPictures() {
            sendPagePictures()
            let pending = model.clips.values
                .map { (ref: KnowledgeMap.ItemRef(kind: .clip, id: $0.id).description, clip: $0) }
                .filter { !sentThumbnails.contains($0.ref) }
            guard !pending.isEmpty, let draw = model.clipPicture else { return }
            sentThumbnails.formUnion(pending.map(\.ref))
            clipTask = Task { [weak self] in
                var batch: [String: String] = [:]
                for (ref, clip) in pending {
                    if Task.isCancelled { return }
                    guard let dataURL = await draw(clip) else { continue }
                    batch[ref] = dataURL
                    if batch.count >= 6 {
                        self?.pushThumbnails(batch)
                        batch = [:]
                    }
                }
                if !batch.isEmpty { self?.pushThumbnails(batch) }
            }
        }

        private func pushThumbnails(_ batch: [String: String]) {
            sentThumbnails.formUnion(batch.keys)
            call("setThumbnails", json(batch))
            givePictures(batch)
        }

        func wasSent(_ ref: String) -> Bool {
            sentThumbnails.contains(ref) || sentPictures[ref] != nil || sentFigures[ref] != nil
        }

        /// Draws the pictures of `refs` for the page once more.
        func sendAgain(_ refs: Set<String>) {
            sentThumbnails.subtract(refs)
            for ref in refs {
                sentPictures[ref] = nil
                sentFigures[ref] = nil
            }
            sendThumbnails()
        }

        /// Asks the renderer to do one thing now.
        func perform(_ action: KnowledgeMapCommand.Action) {
            switch action {
            case .focus(let refs, let regionID):
                call("focus", json(refs), regionID.map { json($0) } ?? "null")
            case .mark(let refs):
                call("mark", json(refs))
            case .coverOn(let refs):
                for ref in refs { call("setCovered", json(ref), "true") }
            case .select(let refs):
                call("select", json(refs))
            case .zoom(let factor):
                call("zoom", String(factor))
            case .fit:
                call("fit")
            case .tool(let tool):
                call("setTool", json(tool))
            case .selectRegion(let id):
                call("selectRegion", id.map { json($0) } ?? "null")
            case .selectEdge(let id):
                call("selectEdge", id.map { json($0) } ?? "null")
            case .drop(let x, let y, let refs, let regionName, let notebookID):
                call("dropAt", String(x), String(y), json(refs), regionName.map { json($0) } ?? "null", notebookID.map { json($0) } ?? "null")
            case .dropAtCenter(let refs, let regionName, let notebookID):
                call("dropAtCenter", json(refs), regionName.map { json($0) } ?? "null", notebookID.map { json($0) } ?? "null")
            case .landed(let refs):
                call("landed", json(refs))
            case .voiceShowing(let on):
                call("setVoiceShowing", on ? "true" : "false")
            }
        }

        /// Pastes cards copied on a canvas at `spot` on the plane, else in the
        /// middle of the view; anything else as the web view does.
        func paste(at spot: KnowledgeMapArranging.Spot?) {
            if let actions, let copied = LibraryDeckCopied(pasting: .general) {
                let canvasID = model.mapID
                actions.vm.task(in: actions.windowState) { await actions.vm.addToCanvas(refs: copied.refs, canvasID: canvasID) }
                return
            }
            guard let actions, let copied = KnowledgeMapOutside.Copied(pasting: .general) else {
                (webView as? KnowledgeMapWebView)?.paste(nil)
                return
            }
            let model = model
            actions.vm.task(in: actions.windowState) {
                await actions.vm.pasteKnowledgeMapCards(copied, near: spot, on: model, windowID: actions.windowState.id)
            }
        }

        /// A trackpad pinch: the plane zooms about the pointer by `factor`.
        func pinch(_ factor: Double, at point: CGPoint) {
            call("pinch", String(factor), String(Double(point.x)), String(Double(point.y)))
        }

        /// A two-finger double tap: close in on what is under the pointer, or
        /// back out to everything.
        func smartZoom(at point: CGPoint) {
            call("smartZoom", String(Double(point.x)), String(Double(point.y)))
        }

        /// Calls the page's `window.knowledgeMap` with a JSON argument, for
        /// the display extension's link, camera, drag and mirror.
        func callRenderer(_ method: String, jsonObject: Any?) {
            guard let jsonObject else { return call(method, "null") }
            guard let data = try? JSONSerialization.data(withJSONObject: jsonObject) else { return }
            call(method, String(decoding: data, as: UTF8.self))
        }

        func json<T: Encodable>(_ value: T) -> String {
            guard let data = try? JSONEncoder().encode(value) else { return "null" }
            return String(decoding: data, as: UTF8.self)
        }

        func call(_ method: String, _ arguments: String...) {
            run(method, arguments)
        }

        /// The view the page last told of, and the one to go back to once a
        /// page that was ended is loaded again.
        private var lastView: KnowledgeMapViewport?
        private var lostView: KnowledgeMapViewport?
        private var endedAt: [ContinuousClock.Instant] = []

        /// macOS ended the page (out of memory, or it crashed): it is loaded
        /// again, given everything again and put back where it was. One that
        /// ends three times in a minute is left, with a word on why.
        func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
            let now = ContinuousClock.now
            endedAt = endedAt.filter { now - $0 < .seconds(60) } + [now]
            Logger(subsystem: Bundle.main.bundleIdentifier ?? "ForeverLM", category: "Canvas")
                .error("The canvas's page was ended by the system; ended \(self.endedAt.count) times in a minute")
            isReady = false
            lostView = lastView ?? lostView
            guard endedAt.count < 3 else {
                model.rendererError = "The Canvas stopped several times in a row. Close it and open it again."
                return
            }
            webView.reload()
        }

        /// `done` is called once the page has run it, or cannot.
        private func run(_ method: String, _ arguments: [String], done: @escaping @MainActor () -> Void = {}) {
            guard let webView else { return done() }
            if method == "setThumbnails" || method == "setPictures" { lastPicturesAt = .now }
            let script = "window.knowledgeMap && window.knowledgeMap.\(method)(\(arguments.joined(separator: ",")));"
            webView.evaluateJavaScript(script) { [weak self] _, error in
                Task { @MainActor in done() }
                if let error {
                    Task { @MainActor in
                        guard let self else { return }
                        self.model.rendererError = "The Canvas could not draw: \(error.localizedDescription)"
                        // Which cards the page has is not known now: it gets them all next.
                        if method == "setContent" || method == "changeContent" {
                            self.sentContent = nil
                            self.pushedContent = -1
                        }
                    }
                }
            }
        }

        func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
            // Only the Canvas page itself (`ScriptMessageSender`).
            guard message.isFrom(.appFile),
                  let body = message.body as? [String: Any], let type = body["type"] as? String else { return }
            // Nothing an agent's page says is anyone's act.
            if role == .agent, !["ready", "error", "pictures"].contains(type) { return }
            switch type {
            case "pictures":
                wantedPictures = KnowledgeMapPictureWant.list(body["wants"])
                servePictures()
            case "ready":
                isReady = true
                // A page that had to be loaded again has none of its pictures.
                for task in [thumbnailTask, pictureTask, clipTask, pageTask] { task?.cancel() }
                sentThumbnails.removeAll()
                sentPictures.removeAll()
                sentFigures.removeAll()
                wantedPictures.removeAll()
                awaitingPhotograph.removeAll()
                pushedContent = -1
                sentContent = nil
                firstCards?.cancel()
                firstCards = nil
                pushedLayout = -1
                pushedLens = -1
                pushedSummaries = -1
                pushedProposals = -1 // Proposals and faces (WP-B1)
                pushedFaces = -1
                memoryPushes = KnowledgeMapMemoryPushes() // Memory (WP-B2)
                displayPush = nil
                live = KnowledgeMapLiveState()
                pushedAgents = []
                model.rendererError = nil
                // Linked first, so the window extended to never fits to the
                // whole map on its own.
                if role != .agent { KnowledgeMapDisplayExtension.shared.canvasReady(self) }
                sync()
                installRendererHooks()
                followAgents()
            case "camera":
                guard let scale = KnowledgeMapModel.proposalNumber(body["scale"]), let ox = KnowledgeMapModel.proposalNumber(body["ox"]), let oy = KnowledgeMapModel.proposalNumber(body["oy"]) else { return }
                KnowledgeMapDisplayExtension.shared.cameraMoved(by: self, to: .init(scale: scale, ox: ox, oy: oy))
            case "dragPreview":
                var preview = body
                preview.removeValue(forKey: "type")
                KnowledgeMapDisplayExtension.shared.relay(from: self, method: "previewDrag", preview)
            // Cards dragged out of this canvas, maybe over another one.
            case "carryMoved":
                KnowledgeMapCarriedCards.shared.moved(from: self)
            case "carryPicture":
                KnowledgeMapCarriedCards.shared.show(body.filter { $0.key != "type" }, from: self)
            case "carryEnded":
                KnowledgeMapCarriedCards.shared.end(from: self)
            case "carryDropped":
                KnowledgeMapCarriedCards.shared.dropped(body, from: self)
            case "placed":
                let items = (body["items"] as? [[String: Any]] ?? []).compactMap { item -> (ref: String, x: Double, y: Double)? in
                    guard let ref = item["ref"] as? String, let x = KnowledgeMapModel.proposalNumber(item["x"]), let y = KnowledgeMapModel.proposalNumber(item["y"]) else { return nil }
                    return (ref, x, y)
                }
                model.place(items)
            case "unplace":
                model.unplace(body["refs"] as? [String] ?? [])
            case "regionCreated", "regionChanged":
                guard let region = body["region"] as? [String: Any], let id = region["id"] as? String,
                      let x = KnowledgeMapModel.proposalNumber(region["x"]), let y = KnowledgeMapModel.proposalNumber(region["y"]),
                      let w = KnowledgeMapModel.proposalNumber(region["w"]), let h = KnowledgeMapModel.proposalNumber(region["h"]) else { return }
                let existing = model.layout.regions[id]
                model.saveRegion(
                    id: id,
                    name: existing?.name ?? (region["name"] as? String ?? ""),
                    x: x, y: y, w: w, h: h,
                    color: existing?.color ?? (region["color"] as? String ?? KnowledgeMapModel.regionColors[0]),
                    notebookID: existing.map(\.notebookID) ?? (region["notebookID"] as? String)
                )
                if type == "regionCreated" {
                    model.selectedRegionID = id
                    model.selection = []
                    model.selectedEdgeID = nil
                    KnowledgeMapDisplayExtension.shared.relay(from: self, method: "mirror", ["region": id])
                    // A region with no name is named on the plane next.
                    if model.layout.regions[id]?.name.isEmpty == true {
                        Task { @MainActor [weak self] in
                            try? await Task.sleep(for: .milliseconds(150))
                            self?.sync()
                            self?.call("renameRegion", Self.jsString(id))
                        }
                    }
                }
            case "regionCollapsed":
                // The chevron on a region's name: fold it up, or open it again.
                if let id = body["id"] as? String, let collapsed = body["collapsed"] as? Bool {
                    model.setRegionCollapsed(id, collapsed)
                }
            case "regionDeleted":
                // Delete on a selected region: it goes with everything inside it.
                if let id = body["id"] as? String { model.deleteRegion(id, takingCardsOff: true) }
            case "regionSelected":
                model.selectedRegionID = body["id"] as? String
                if model.selectedRegionID != nil { model.selection = []; model.selectedEdgeID = nil }
                KnowledgeMapDisplayExtension.shared.relay(from: self, method: "mirror", ["region": model.selectedRegionID ?? NSNull()])
            case "edgeRequested":
                // An end may be a region (`region:<id>`); a branch of a mind map is `tree`.
                guard let from = body["from"] as? String, let to = body["to"] as? String else { return }
                if let id = model.addEdge(from: from, to: to, label: "", tree: body["tree"] as? Bool ?? false) {
                    model.selectedEdgeID = id
                    model.send(.selectEdge(id))
                }
            case "edgeSelected":
                model.selectedEdgeID = body["id"] as? String
                if model.selectedEdgeID != nil { model.selection = []; model.selectedRegionID = nil }
                KnowledgeMapDisplayExtension.shared.relay(from: self, method: "mirror", ["edge": model.selectedEdgeID ?? NSNull()])
            case "edgeDeleted":
                if let id = body["id"] as? String { model.deleteEdge(id) }
            case "selection":
                model.selection = body["refs"] as? [String] ?? []
                if !model.selection.isEmpty { model.selectedRegionID = nil; model.selectedEdgeID = nil }
                KnowledgeMapDisplayExtension.shared.relay(from: self, method: "mirror", ["selection": model.selection])
            case "covers":
                // Which slides have their cover off: the page's own, the same in both windows.
                if let uncovered = body["uncovered"] as? [String: String] {
                    model.uncoveredSlides = uncovered
                    KnowledgeMapDisplayExtension.shared.relay(from: self, method: "mirror", ["uncovered": uncovered])
                }
            case "view":
                // What the chat reads as the learner's view is the pane's.
                guard role == .pane else { return }
                var view = KnowledgeMapViewport()
                view.level = body["level"] as? String ?? "regions"
                if let center = body["center"] as? [String: Any], let x = KnowledgeMapModel.proposalNumber(center["x"]), let y = KnowledgeMapModel.proposalNumber(center["y"]) {
                    view.center = (x, y)
                }
                if let span = body["span"] as? [String: Any], let w = KnowledgeMapModel.proposalNumber(span["w"]), let h = KnowledgeMapModel.proposalNumber(span["h"]) {
                    view.span = (w, h)
                }
                lastView = view
                view.visibleRefs = body["visibleRefs"] as? [String] ?? []
                view.visibleRegionIDs = body["visibleRegionIDs"] as? [String] ?? []
                // The zoom readout, and whether anything is in view (Back to content).
                view.scale = KnowledgeMapModel.proposalNumber(body["scale"]) ?? 1
                view.empty = body["empty"] as? Bool ?? false
                view.path = (body["path"] as? [[String: Any]] ?? []).compactMap { step in
                    guard let id = step["id"] as? String, let name = step["name"] as? String else { return nil }
                    return .init(id: id, name: name)
                }
                if view != model.viewport { model.viewport = view }
            case "tool":
                model.tool = body["tool"] as? String ?? "select"
                KnowledgeMapDisplayExtension.shared.relay(from: self, method: "mirror", ["tool": model.tool])
            case "open":
                if let ref = body["ref"] as? String { onOpen(ref) }
            case "linkEvidence":
                if let idea = body["idea"] as? String, let refs = body["refs"] as? [String], !refs.isEmpty {
                    onLinkEvidence(idea, refs)
                }
            case "noteRequested":
                if let x = KnowledgeMapModel.proposalNumber(body["x"]), let y = KnowledgeMapModel.proposalNumber(body["y"]) { onNoteRequested(x, y) }
            case "shortcuts":
                // The pane's own window shows them; the window extended to has no toolbar.
                if role == .pane { model.showsShortcuts.toggle() }
            // MARK: Adding to the canvas (docs/knowledge-map-design.md, "Adding to the canvas")
            case "addRequested":
                // /: the add box, at the pointer when it is over the plane (the
                // message is empty when it is not), in this canvas's window.
                guard role == .pane, let windowID = actions?.windowState.id else { return }
                var spot: CGPoint?
                if let x = KnowledgeMapModel.proposalNumber(body["x"]), let y = KnowledgeMapModel.proposalNumber(body["y"]) { spot = CGPoint(x: x, y: y) }
                model.addBox = KnowledgeMapAddBoxRequest(
                    view: spot,
                    worldX: KnowledgeMapModel.proposalNumber(body["wx"]),
                    worldY: KnowledgeMapModel.proposalNumber(body["wy"]),
                    windowID: windowID
                )
            case "detailsToggled":
                // I: the details of what is selected.
                if role == .pane, model.hasSelection { model.showsDetails.toggle() }
            case "voiceKey":
                // S held or tapped: speaking to the canvas (`KnowledgeMapVoice`).
                guard role == .pane else { return }
                if body["down"] as? Bool == true { KnowledgeMapVoice.shared.keyDown() } else { KnowledgeMapVoice.shared.keyUp() }
            case "voiceEscape":
                // Esc on the plane stops speaking to the canvas, if it is.
                guard role == .pane, KnowledgeMapVoice.shared.isShowing else { return }
                KnowledgeMapVoice.shared.stop()
            case "findRequested":
                // ⌘F: the cursor goes to the find field.
                if role == .pane { model.findFocusRequests += 1 }
            case "undo":
                model.undo()
            case "redo":
                model.redo()
            case "copyRequested":
                // ⌘C and ⌘X: the chosen cards, or the chosen region with what is in it.
                actions?.vm.copyKnowledgeMapCards(
                    body["refs"] as? [String] ?? [], regionID: body["region"] as? String, cut: body["cut"] as? Bool ?? false, on: model
                )
            case "pasteRequested":
                // ⌘V: at the pointer when it is over the plane (the message is empty when it is not).
                var spot: KnowledgeMapArranging.Spot?
                if let x = KnowledgeMapModel.proposalNumber(body["wx"]), let y = KnowledgeMapModel.proposalNumber(body["wy"]) { spot = .init(x: x, y: y) }
                paste(at: spot)
            // MARK: Proposals (WP-B1): the ghosts laid out, one kept or dismissed.
            case "proposalLayout", "proposalKeep", "proposalDismiss":
                model.receiveProposalMessage(type, body)
            case "error":
                model.rendererError = body["message"] as? String ?? "The Canvas could not draw."
            // MARK: Review (WP-B2)
            case "reviewAnchor", "reviewEscape":
                handleReviewMessage(type, body)
            default:
                if handleLiveMessage(type, body) { return }
                // Sizing, arrow styles, writing in place, menus, keys and clicks.
                handleParityMessage(type, body)
            }
        }
    }
}

/// The Map's web view. It takes the app's own drags itself, a source from the
/// Sources list or the Library, a Doc from Docs or the home's Docs tab, a
/// notebook from the rail or the home, as the Docs editor's page does
/// (`ArtifactEditorWebView`), and hands every other drag to WebKit.
final class KnowledgeMapWebView: WKWebView {
    struct Drop {
        /// Where it was dropped, in the page's coordinates.
        var point: CGPoint
        var sourceIDs: [String]
        var docIDs: [String]
        var notebookIDs: [String]
        /// Clips cut out of a page in the Reader (`ReaderClipTool`).
        var clips: [StudioClipTransfer] = []
        /// What came from outside the app's own cards: the Finder's files,
        /// pictures, chats from a list, addresses and words pasted
        /// (`KnowledgeMapOutsideDrop`).
        var outside = KnowledgeMapOutsideDrop()
        /// The cards an add-box row carried (`KnowledgeMapCardTransfer`):
        /// the only thing such a drag is taken for.
        var cardRefs: [String] = []
    }

    var onDrop: ((Drop) -> Void)?
    /// Edit ▸ Paste of cards copied on a canvas.
    var onPasteCards: (() -> Void)?
    /// A pinch, as a zoom factor about a point in the page.
    var onPinch: ((Double, CGPoint) -> Void)?

    /// No Apple Intelligence badge on a selection (`SharedWebKit.allowsWritingToolsAffordance(in:)`).
    @objc(allowsWritingToolsAffordance)
    var allowsWritingToolsAffordance: Bool { SharedWebKit.allowsWritingToolsAffordance(in: self) }
    /// macOS 27.0.1 shows the badge without asking the property above; an empty
    /// selection rect keeps it hidden (`SharedWebKit.unionRectInVisibleSelectedRange(in:)`).
    @objc(unionRectInVisibleSelectedRange)
    var unionRectInVisibleSelectedRange: NSRect { SharedWebKit.unionRectInVisibleSelectedRange(in: self) }
    /// A two-finger double tap at a point in the page.
    var onSmartZoom: ((CGPoint) -> Void)?
    private var ownsCurrentDrag = false

    private static let cardType = NSPasteboard.PasteboardType(UTType.knowledgeMapCard.identifier)

    private static let carriedTypes = [
        cardType,
        ArtifactEditorWebView.sourceTransferType,
        ArtifactEditorWebView.artifactTransferType,
        ArtifactEditorWebView.notebookTransferType,
        NSPasteboard.PasteboardType(UTType.studioClip.identifier),
    ] + KnowledgeMapOutsideDrop.draggedTypes

    override init(frame: CGRect, configuration: WKWebViewConfiguration) {
        super.init(frame: frame, configuration: configuration)
        registerForDraggedTypes(registeredDraggedTypes + Self.carriedTypes)
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        registerForDraggedTypes(registeredDraggedTypes + Self.carriedTypes)
    }

    private func carries(_ sender: NSDraggingInfo) -> Bool {
        sender.draggingPasteboard.availableType(from: Self.carriedTypes) != nil
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        ownsCurrentDrag = onDrop != nil && carries(sender)
        return ownsCurrentDrag ? .copy : super.draggingEntered(sender)
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        ownsCurrentDrag ? .copy : super.draggingUpdated(sender)
    }

    override func draggingExited(_ sender: NSDraggingInfo?) {
        guard ownsCurrentDrag else { return super.draggingExited(sender) }
    }

    override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool {
        ownsCurrentDrag ? true : super.prepareForDragOperation(sender)
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        guard ownsCurrentDrag, let onDrop else { return super.performDragOperation(sender) }
        let pasteboard = sender.draggingPasteboard
        // A row of the add box carries the cards themselves, and
        // its kind's own drag besides, for a chat or an Idea to take: here the
        // cards are all it is.
        let cardRefs = (pasteboard.pasteboardItems ?? []).flatMap { item in
            item.data(forType: Self.cardType)
                .flatMap { try? JSONDecoder().decode(KnowledgeMapCardTransfer.self, from: $0) }?.refs ?? []
        }
        if !cardRefs.isEmpty {
            onDrop(Drop(point: pagePoint(sender.draggingLocation), sourceIDs: [], docIDs: [], notebookIDs: [], cardRefs: cardRefs))
            return true
        }
        var sourceIDs: [String] = []
        for transfer in ArtifactEditorWebView.sourceTransfers(on: pasteboard) {
            sourceIDs.append(contentsOf: transfer.articleIds ?? [transfer.articleId])
        }
        var docIDs: [String] = []
        var notebookIDs: [String] = []
        for transfer in ArtifactEditorWebView.linkTransfers(on: pasteboard) {
            switch transfer.link {
            case .doc(let id): docIDs.append(id)
            case .notebook(let id): notebookIDs.append(id)
            case .chat, .quiz, .idea, .canvas: break
            }
        }
        let clipType = NSPasteboard.PasteboardType(UTType.studioClip.identifier)
        let clips = (pasteboard.pasteboardItems ?? []).compactMap { item in
            item.data(forType: clipType).flatMap { try? JSONDecoder().decode(StudioClipTransfer.self, from: $0) }
        }
        let point = pagePoint(sender.draggingLocation)
        let isApps = !sourceIDs.isEmpty || !docIDs.isEmpty || !notebookIDs.isEmpty || !clips.isEmpty
        let outside = KnowledgeMapOutsideDrop(dragging: pasteboard, includingFiles: !isApps)
        // Files an app promises (the Screenshots thumbnail, Photos, a picture
        // dragged from a browser) arrive in a folder of ours first.
        let promised = isApps || !outside.isEmpty ? [] : pasteboard.readObjects(forClasses: [NSFilePromiseReceiver.self]) as? [NSFilePromiseReceiver] ?? []
        if !promised.isEmpty {
            receive(promised) { urls, folder in
                var delivered = KnowledgeMapOutsideDrop()
                delivered.fileURLs = urls
                delivered.stagingDirectory = folder
                onDrop(Drop(point: point, sourceIDs: [], docIDs: [], notebookIDs: [], outside: delivered))
            }
            return true
        }
        guard isApps || !outside.isEmpty else { return false }
        onDrop(Drop(point: point, sourceIDs: sourceIDs, docIDs: docIDs, notebookIDs: notebookIDs, clips: clips, outside: outside))
        return true
    }

    /// Takes the files an app promised into a folder of ours, and hands over
    /// the files that arrived with the folder, which the import removes when
    /// it is done.
    private func receive(_ receivers: [NSFilePromiseReceiver], then finish: @escaping ([URL], URL) -> Void) {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("ForeverLM-CanvasDrop-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let group = DispatchGroup()
        var arrived: [URL] = []
        for receiver in receivers {
            group.enter()
            receiver.receivePromisedFiles(atDestination: folder, options: [:], operationQueue: .main) { url, error in
                if error == nil { arrived.append(url) }
                group.leave()
            }
        }
        group.notify(queue: .main) { finish(arrived, folder) }
    }

    /// ⌘V: set down in the middle of the view, as a drop there would be. A clip
    /// the Reader's Clip tool copied; files copied in the Finder; a picture; a
    /// web address or DOI (imported as a source); a `foreverlm://` address (the
    /// card it names, a notebook as its sources in a frame); or a few words (an
    /// Idea). The page is one canvas with no field of its own, so a paste is
    /// never text typed into it.
    @objc func paste(_ sender: Any?) {
        if let onPasteCards, KnowledgeMapOutside.Copied.isOn(.general) || LibraryDeckCopied.isOn(.general) { return onPasteCards() }
        guard let onDrop else { return }
        let clipType = NSPasteboard.PasteboardType(UTType.studioClip.identifier)
        let clips = (NSPasteboard.general.pasteboardItems ?? []).compactMap { item in
            item.data(forType: clipType).flatMap { try? JSONDecoder().decode(StudioClipTransfer.self, from: $0) }
        }
        var outside = clips.isEmpty ? KnowledgeMapOutsideDrop(pasting: NSPasteboard.general) : KnowledgeMapOutsideDrop()
        let notebookIDs = outside.takeNotebookIDs()
        guard !clips.isEmpty || !notebookIDs.isEmpty || !outside.isEmpty else { return }
        onDrop(Drop(point: CGPoint(x: bounds.midX, y: bounds.midY), sourceIDs: [], docIDs: [], notebookIDs: notebookIDs, clips: clips, outside: outside))
    }

    /// A point in the window as the page measures it: from the view's top left.
    fileprivate func pagePoint(_ windowPoint: NSPoint) -> CGPoint {
        let local = convert(windowPoint, from: nil)
        return CGPoint(x: local.x, y: isFlipped ? local.y : bounds.height - local.y)
    }

    /// The page zooms its own plane. With WebKit's page zoom off a pinch would
    /// reach the page, if at all, as WebKit's gesture events; it is handed
    /// over directly instead, so it zooms the plane in every WebKit.
    /// `locationInWindow` is undefined for gesture events; the live pointer is
    /// where the pinch is, as the readers route it (`gesturePointerLocation`).
    override func magnify(with event: NSEvent) {
        guard let onPinch, let window else { return super.magnify(with: event) }
        let factor = 1 + Double(event.magnification)
        guard factor > 0 else { return }
        onPinch(factor, pagePoint(window.gesturePointerLocation))
    }

    override func smartMagnify(with event: NSEvent) {
        guard let onSmartZoom, let window else { return super.smartMagnify(with: event) }
        onSmartZoom(pagePoint(window.gesturePointerLocation))
    }

    override func concludeDragOperation(_ sender: NSDraggingInfo?) {
        guard ownsCurrentDrag else { return super.concludeDragOperation(sender) }
    }

    override func draggingEnded(_ sender: NSDraggingInfo) {
        guard ownsCurrentDrag else { return super.draggingEnded(sender) }
        ownsCurrentDrag = false
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// The canvas a Map view hosts, so what addresses that renderer itself (Extend
/// to Other Display, a drop on the window extended to) can reach it.
@MainActor
final class KnowledgeMapCanvasHandle {
    weak var coordinator: KnowledgeMapCanvasView.Coordinator?
}

/// Cards dragged from one canvas to another in another window, as on two
/// monitors. The page under the press keeps the pointer for the whole drag and
/// can't see other windows, so it says when it moves outside its view; the
/// canvas in front there draws a picture of what is carried, and what is let go
/// is set down as a paste would, where it was let go. The cards stay on the
/// first canvas too, unless ⌘ is held as they are let go.
@MainActor
final class KnowledgeMapCarriedCards {
    static let shared = KnowledgeMapCarriedCards()

    private let canvases = NSHashTable<KnowledgeMapCanvasView.Coordinator>.weakObjects()
    private weak var source: KnowledgeMapCanvasView.Coordinator?
    private weak var target: KnowledgeMapCanvasView.Coordinator?
    /// The Studio window under the pointer when it shows no canvas: a card let
    /// go there opens there (product owner, 2026-12-30: "i should be able to
    /// drag anything from left to right and it should work"), and stays where
    /// it is on its own canvas.
    private weak var window: StudioWindowState?

    func add(_ canvas: KnowledgeMapCanvasView.Coordinator) {
        if canvas.role != .agent { canvases.add(canvas) }
    }

    func remove(_ canvas: KnowledgeMapCanvasView.Coordinator) {
        canvases.remove(canvas)
        if canvas === source { end(from: canvas) }
        if canvas === target { target = nil }
    }

    func moved(from canvas: KnowledgeMapCanvasView.Coordinator) {
        if canvas !== source {
            leaveTarget()
            source = canvas
        }
        let over = self.canvas(under: NSEvent.mouseLocation, besides: canvas)
        let window = over == nil ? self.window(under: NSEvent.mouseLocation, besides: canvas) : nil
        if over !== target || window !== self.window {
            leaveTarget()
            target = over
            self.window = window
            // Off and on again, so the page sends its picture to each canvas.
            canvas.call("carriedAway", "false")
            if over != nil || window != nil { canvas.call("carriedAway", "true") }
        }
        guard let over, let point = pagePoint(in: over) else { return }
        over.callRenderer("carriedOver", jsonObject: ["x": Double(point.x), "y": Double(point.y)])
    }

    func show(_ picture: [String: Any], from canvas: KnowledgeMapCanvasView.Coordinator) {
        guard canvas === source, !picture.isEmpty else { return }
        target?.callRenderer("carriedOver", jsonObject: picture)
    }

    func end(from canvas: KnowledgeMapCanvasView.Coordinator) {
        guard canvas === source else { return }
        leaveTarget()
        source = nil
    }

    /// The card a drop on a window with no canvas opens: the one chosen, or
    /// the top of the stack held.
    nonisolated static func opened(refs: [String], chosen: [String]) -> String? {
        refs.first(where: chosen.contains) ?? refs.first
    }

    func dropped(_ body: [String: Any], from canvas: KnowledgeMapCanvasView.Coordinator) {
        if canvas === source, let window, let actions = canvas.actions {
            end(from: canvas)
            guard let ref = Self.opened(refs: body["refs"] as? [String] ?? [], chosen: body["chosen"] as? [String] ?? []) else { return }
            StudioWorkspaceWindowCoordinator.shared.bringToFront(window)
            actions.vm.task(in: window) { await actions.vm.openCarriedCard(ref, in: window) }
            return
        }
        guard canvas === source, let over = target, let point = pagePoint(in: over), let page = over.webView, let actions = over.actions,
              let grab = body["grab"] as? [String: Any],
              let x = KnowledgeMapModel.proposalNumber(grab["x"]), let y = KnowledgeMapModel.proposalNumber(grab["y"]) else { return end(from: canvas) }
        // The picture stays where it was let go until the cards are there.
        source = nil
        target = nil
        let from = canvas.model, to = over.model
        let moves = body["move"] as? Bool ?? false
        guard var copied = from.copied(body["refs"] as? [String] ?? [], regionID: body["region"] as? String) else {
            over.callRenderer("carriedOver", jsonObject: nil)
            return
        }
        // Only what was chosen is chosen there, not all that lies under it.
        let chosen = Set(body["chosen"] as? [String] ?? [])
        let kept = copied.refs.filter(chosen.contains)
        if !kept.isEmpty { copied.refs = kept }
        let cards = copied
        // ⌘Z next takes back what was just set down.
        page.window?.makeKeyAndOrderFront(nil)
        page.window?.makeFirstResponder(page)
        actions.vm.task(in: actions.windowState) { [weak over] in
            defer { over?.callRenderer("carriedOver", jsonObject: nil) }
            let world = try? await page.evaluateJavaScript("window.knowledgeMap.worldAt(\(Double(point.x)), \(Double(point.y)))") as? [Double]
            guard let world, world.count == 2 else { return }
            let landed = await actions.vm.pasteKnowledgeMapCards(
                cards, near: .init(x: world[0], y: world[1]), holding: .init(x: x, y: y), on: to, windowID: actions.windowState.id
            )
            if moves, landed, !from.isReadOnly { from.takeOff(cards) }
        }
    }

    private func leaveTarget() {
        target?.callRenderer("carriedOver", jsonObject: nil)
        target = nil
        window = nil
    }

    /// The Studio window in front at `point` on the screen, when it is another
    /// than the one the cards are in and shows no canvas.
    private func window(under point: NSPoint, besides source: KnowledgeMapCanvasView.Coordinator) -> StudioWindowState? {
        let front = NSWindow.windowNumber(at: point, belowWindowWithWindowNumber: 0)
        return StudioWindowRegistry.shared.states.first { state in
            state !== source.actions?.windowState
                && StudioWorkspaceWindowCoordinator.shared.window(for: state)?.windowNumber == front
                && !state.centerTabGroups.groups.contains { $0.activeTab == .knowledgeMap }
        }
    }

    /// The canvas in the frontmost window at `point` on the screen, when it is
    /// another canvas than the one the cards are on.
    private func canvas(under point: NSPoint, besides source: KnowledgeMapCanvasView.Coordinator) -> KnowledgeMapCanvasView.Coordinator? {
        let front = NSWindow.windowNumber(at: point, belowWindowWithWindowNumber: 0)
        return canvases.allObjects.first { canvas in
            guard canvas !== source, canvas.isReady, canvas.model.mapID != source.model.mapID,
                  let view = canvas.webView, let window = view.window, window.windowNumber == front,
                  !view.isHiddenOrHasHiddenAncestor else { return false }
            return window.convertToScreen(view.convert(view.bounds, to: nil)).contains(point)
        }
    }

    private func pagePoint(in canvas: KnowledgeMapCanvasView.Coordinator) -> CGPoint? {
        guard let view = canvas.webView as? KnowledgeMapWebView, let window = view.window else { return nil }
        return view.pagePoint(window.convertPoint(fromScreen: NSEvent.mouseLocation))
    }
}

/// The Map extended to a second display (docs/knowledge-map-design.md,
/// "Extending to another display"). A second Map window fills the other
/// screen's visible frame and shows the region of the plane next to the
/// first window's, on the side the displays are arranged, so the two read as
/// one wide canvas. One camera: whichever window a pan or zoom happens in
/// leads, and the other's camera is derived from it
/// (`KnowledgeMapDisplays`). Both canvases draw the one `KnowledgeMapModel`,
/// so a card placed in either shows in both, and a card dragged past the
/// shared edge goes on into the other window.
///
/// The Canvas runs across the two displays the learner picked, or two monitors
/// when they picked none, wherever the Studio window was: the window fills the
/// first of them, the second window the other (`KnowledgeMapDisplays.Pair`),
/// and it goes back to where it was when the extension ends. One window can't do this: with "Displays
/// have separate Spaces" on, macOS draws a window on one display only.
///
/// Closing the second window, closing the Map pane or Stop Extending ends it.
/// While one of the two displays is away (unplugged, asleep, or not there yet
/// as the app starts) the second window closes, and it comes back with the
/// display: it is never left on another one. Quitting the app, an update and closing the Studio
/// window do not: the same canvas comes back across the same displays, with
/// the same view, when it next opens (`KnowledgeMapDisplays.Session`; product
/// owner, 2026-12-29).
@MainActor
@Observable
final class KnowledgeMapDisplayExtension {
    static let shared = KnowledgeMapDisplayExtension()

    private(set) var isActive = false
    /// The displays connected now.
    private(set) var screens = KnowledgeMapDisplayExtension.connectedScreens()
    /// The learner's own picks, one for each set of displays they have had
    /// connected (`Prefs.KnowledgeMap.displayPairs`): a pick made with one
    /// monitor at hand says nothing about a desk with two.
    private var picks = Preferences.value(Prefs.KnowledgeMap.displayPairs) as? [String: String] ?? [:]
    /// Whether each display zooms and moves on its own. Joined again, the two
    /// are one plane (product owner, 2026-12-29).
    private(set) var zoomsSeparately = false
    /// The displays the Canvas is on while it is extended.
    private var activeIDs: Set<String>?
    /// The first window's display and the second's.
    @ObservationIgnored private var firstID: String?
    @ObservationIgnored private var secondID: String?

    /// How many displays are connected; two are needed.
    var displayCount: Int { screens.count }

    /// What the View menu and the canvas's own menu call it.
    var commandTitle: String {
        isActive ? "Stop Extending Canvas" : "Show Canvas Across Two Displays"
    }

    /// The displays the Canvas goes to from a window on `window`: the
    /// learner's pick for the displays connected now, else the default.
    private func pair(from window: CGRect) -> KnowledgeMapDisplays.Pair? {
        if let pick = picks[KnowledgeMapDisplays.key(screens.map(\.id))],
           let chosen = KnowledgeMapDisplays.choices(among: screens).first(where: { KnowledgeMapDisplays.key($0.map(\.id)) == pick }) {
            return KnowledgeMapDisplays.join(chosen[0], chosen[1], window: window)
        }
        return KnowledgeMapDisplays.defaultPair(from: window, among: screens)
    }

    /// Whether `choice` is what the Canvas is on, or would go to.
    func isCurrent(_ choice: [KnowledgeMapDisplays.Screen]) -> Bool {
        let window = NSApp.mainWindow?.screen ?? NSScreen.main
        return (activeIDs ?? pair(from: window?.frame ?? .zero)?.ids) == Set(choice.map(\.id))
    }

    /// Remembers the learner's pick. A Canvas already extended moves to it;
    /// returns false when there is none, for the caller to start one.
    func pick(_ choice: [KnowledgeMapDisplays.Screen]) -> Bool {
        picks[KnowledgeMapDisplays.key(screens.map(\.id))] = KnowledgeMapDisplays.key(choice.map(\.id))
        Preferences.set(picks, for: Prefs.KnowledgeMap.displayPairs)
        guard isActive, let primary, let viewModel, let windowState else { return false }
        start(from: primary, viewModel: viewModel, windowState: windowState)
        return true
    }

    @ObservationIgnored private weak var viewModel: StudioViewModel?
    @ObservationIgnored private weak var windowState: StudioWindowState?
    @ObservationIgnored private weak var primary: KnowledgeMapCanvasView.Coordinator?
    @ObservationIgnored private weak var secondary: KnowledgeMapCanvasView.Coordinator?
    @ObservationIgnored private var window: NSWindow?
    @ObservationIgnored private var side: KnowledgeMapDisplays.Side = .right
    /// Draws two monitors macOS has corner to corner as side by side (`KnowledgeMapDisplays.Pair.shift`).
    @ObservationIgnored private var secondShift = CGVector.zero
    /// The first window's camera, the one both are derived from.
    @ObservationIgnored private var camera: KnowledgeMapDisplays.Camera?
    /// The second window's own camera while the displays zoom separately.
    @ObservationIgnored private var secondCamera: KnowledgeMapDisplays.Camera?
    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    @ObservationIgnored private var isStopping = false
    /// Where the Studio window was before it filled an external display, and
    /// the frame it was given there.
    @ObservationIgnored private var moved: (window: NSWindow, from: NSRect, to: NSRect)?
    /// Waits for the Studio window to leave full screen before it is moved.
    @ObservationIgnored private var fullScreenExit: NSObjectProtocol?
    /// Whether a canvas opening now may bring back the extension it had: from
    /// launch until one has.
    @ObservationIgnored private var mayResume = true
    /// The canvas that goes across its two displays again when both are here.
    @ObservationIgnored private weak var awaitingDisplays: KnowledgeMapCanvasView.Coordinator?
    /// Runs `displaysSettled` a second after the last change.
    @ObservationIgnored private var settling: Task<Void, Never>?
    /// Whether the displays themselves changed since they last settled, so a
    /// window on the wrong one was put there by macOS.
    @ObservationIgnored private var displaysChanged = false
    /// The view to give the first window again once the second is there.
    @ObservationIgnored private var resumedCamera: KnowledgeMapDisplays.Camera?
    /// The second window goes into full screen once its canvas is there, as
    /// it was when the app quit.
    @ObservationIgnored private var resumesFullScreen = false
    /// Writes the session a moment after the camera settles.
    @ObservationIgnored private var saving: Task<Void, Never>?
    /// Forgets the session unless the app is quitting (`stop`).
    @ObservationIgnored private var forgetting: Task<Void, Never>?
    /// The first link that knows both views spreads the canvas over them.
    @ObservationIgnored private var hasSpread = false

    private init() {
        NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.screensChanged() }
        }
        NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.forgetting?.cancel()
                self?.saveSession()
            }
        }
    }

    /// Whether `canvas` is the window the Map is extended from.
    func isExtending(from canvas: KnowledgeMapCanvasView.Coordinator?) -> Bool {
        isActive && canvas != nil && primary === canvas
    }

    /// Whether `window` is the Studio window the Canvas goes on from.
    func isUsing(_ window: NSWindow) -> Bool {
        isActive && primary?.webView?.window === window
    }

    /// The Studio window whose canvas is across two displays now.
    var windowExtended: StudioWindowState? { isActive ? windowState : nil }

    /// Opens the second Map window on the other display, continuing the plane
    /// from `canvas`'s window. Opens, Docs and notes from it go to
    /// `windowState`, the window extended from.
    ///
    /// `session` brings back an extension the app was quit with, on its own
    /// displays and at its own view.
    func start(
        from canvas: KnowledgeMapCanvasView.Coordinator,
        viewModel: StudioViewModel,
        windowState: StudioWindowState,
        resuming session: KnowledgeMapDisplays.Session? = nil
    ) {
        stop()
        guard let primaryWindow = canvas.webView?.window,
              let primaryScreen = primaryWindow.screen ?? NSScreen.main else { return }
        screens = Self.connectedScreens()
        let found = session.map { $0.pair(among: screens, window: primaryScreen.frame) } ?? self.pair(from: primaryScreen.frame)
        guard let pair = found,
              let first = Self.screen(pair.first.id), let other = Self.screen(pair.second.id) else {
            viewModel.showToast("Connect another display to extend the Canvas")
            return
        }
        if primaryWindow.styleMask.contains(.fullScreen) {
            // Full screen on its own display already is what is wanted;
            // elsewhere the window has to come out of it to be moved.
            if first != primaryScreen {
                startAfterFullScreen(primaryWindow, from: canvas, viewModel: viewModel, windowState: windowState, resuming: session)
                return
            }
        } else {
            let from = primaryWindow.frame
            primaryWindow.setFrame(first.visibleFrame, display: true)
            // Quit while extended, the window opens as it filled the display.
            moved = (primaryWindow, session?.windowFrame ?? from, primaryWindow.frame)
        }
        side = pair.side
        secondShift = pair.shift
        self.viewModel = viewModel
        self.windowState = windowState
        activeIDs = pair.ids
        firstID = pair.first.id
        secondID = pair.second.id
        awaitingDisplays = nil
        hasSpread = session?.camera != nil
        primary = canvas
        camera = session?.camera
        secondCamera = camera == nil ? nil : session?.secondCamera
        zoomsSeparately = secondCamera != nil
        resumedCamera = camera
        resumesFullScreen = session?.secondIsFullScreen == true

        let handle = KnowledgeMapCanvasHandle()
        let root = KnowledgeMapExtensionView(handle: handle, primaryWindow: primaryWindow)
            .environment(viewModel)
            .environment(windowState)
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: other.visibleFrame.size),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false,
            screen: other
        )
        window.title = "Canvas"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isReleasedWhenClosed = false
        window.collectionBehavior.insert(.fullScreenPrimary)
        window.contentView = NSHostingView(rootView: root)
        window.setFrame(other.visibleFrame, display: true)
        window.orderFront(nil)
        self.window = window
        isActive = true

        let center = NotificationCenter.default
        observers = [
            center.addObserver(forName: NSWindow.willCloseNotification, object: window, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.stop(.lost) }
            },
            center.addObserver(forName: NSWindow.willCloseNotification, object: primaryWindow, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.stop(.windowClosed) }
            },
        ]
        for observed in [window, primaryWindow] {
            for name in [NSWindow.didMoveNotification, NSWindow.didResizeNotification, NSWindow.didChangeScreenNotification] {
                observers.append(center.addObserver(forName: name, object: observed, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated { self?.geometryChanged() }
                })
            }
        }
        for name in [NSWindow.didEnterFullScreenNotification, NSWindow.didExitFullScreenNotification] {
            observers.append(center.addObserver(forName: name, object: window, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.saveSessionSoon() }
            })
        }
        // The pane resizing inside its window (the rail, a pane beside it).
        if let webView = canvas.webView {
            webView.postsFrameChangedNotifications = true
            observers.append(center.addObserver(forName: NSView.frameDidChangeNotification, object: webView, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.geometryChanged() }
            })
        }
        // The first window sends its camera now; the second takes it once
        // its page is ready.
        link(canvas, facing: side, announce: camera == nil)
        if let camera { canvas.callRenderer("setCamera", jsonObject: cameraObject(camera, restores: true)) }
        saveSession()
        // Both windows are where they were put, also when macOS had its own
        // idea of it (an app that has just started, displays still waking).
        displaysChanged = true
        settleSoon()
    }

    // MARK: Across launches

    /// The session as it is now, written for the next launch.
    private func saveSession() {
        saving?.cancel()
        saving = nil
        guard isActive, let primary, let activeIDs else { return }
        let session = KnowledgeMapDisplays.Session(
            canvasID: primary.model.mapID,
            displays: activeIDs.sorted(),
            camera: camera,
            windowFrame: moved?.from,
            // Not in it yet while it is being brought back.
            secondIsFullScreen: resumesFullScreen || window?.styleMask.contains(.fullScreen) == true,
            secondCamera: zoomsSeparately ? secondCamera : nil
        )
        Preferences.set(try? JSONEncoder().encode(session), for: Prefs.KnowledgeMap.extendedCanvas)
    }

    /// Writes it once the view has been still for a second.
    private func saveSessionSoon() {
        saving?.cancel()
        saving = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled else { return }
            self?.saveSession()
        }
    }

    private func forgetSession() {
        Preferences.set(nil, for: Prefs.KnowledgeMap.extendedCanvas)
    }

    /// A canvas has opened in a Studio window: when it is the one that was
    /// across two displays as the app was quit, and both are connected, it
    /// goes across them again. With one missing it opens as any canvas does,
    /// and goes across them once that display is there (`screensChanged`).
    private func resume(from canvas: KnowledgeMapCanvasView.Coordinator, attempt: Int = 0) {
        guard mayResume, !isActive,
              let data = Preferences.value(Prefs.KnowledgeMap.extendedCanvas),
              let session = try? JSONDecoder().decode(KnowledgeMapDisplays.Session.self, from: data),
              session.canvasID == canvas.model.mapID,
              let actions = canvas.actions else { return }
        guard let screen = canvas.webView?.window?.screen else {
            // The page can be ready before its window is on screen.
            guard attempt < 20 else { return }
            Task { [weak self, weak canvas] in
                try? await Task.sleep(for: .milliseconds(250))
                guard let canvas else { return }
                self?.resume(from: canvas, attempt: attempt + 1)
            }
            return
        }
        guard session.pair(among: Self.connectedScreens(), window: screen.frame) != nil else {
            awaitingDisplays = canvas
            return
        }
        mayResume = false
        awaitingDisplays = nil
        start(from: canvas, viewModel: actions.vm, windowState: actions.windowState, resuming: session)
    }

    /// Leaves full screen, then starts again with a window that can be moved.
    private func startAfterFullScreen(
        _ window: NSWindow,
        from canvas: KnowledgeMapCanvasView.Coordinator,
        viewModel: StudioViewModel,
        windowState: StudioWindowState,
        resuming session: KnowledgeMapDisplays.Session?
    ) {
        fullScreenExit = NotificationCenter.default.addObserver(
            forName: NSWindow.didExitFullScreenNotification, object: window, queue: .main
        ) { [weak self, weak canvas, weak viewModel, weak windowState] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.forgetFullScreenExit()
                guard let canvas, let viewModel, let windowState else { return }
                self.start(from: canvas, viewModel: viewModel, windowState: windowState, resuming: session)
            }
        }
        window.toggleFullScreen(nil)
    }

    private func forgetFullScreenExit() {
        if let fullScreenExit { NotificationCenter.default.removeObserver(fullScreenExit) }
        fullScreenExit = nil
    }

    /// The Studio window goes back to where it was, unless it has been moved
    /// since or that display is gone.
    private func putWindowBack() {
        guard let moved else { return }
        self.moved = nil
        guard moved.window.frame == moved.to, !moved.window.styleMask.contains(.fullScreen),
              NSScreen.screens.contains(where: { $0.frame.intersects(moved.from) }) else { return }
        moved.window.setFrame(moved.from, display: true)
    }

    /// The displays connected now. macOS gives no public way to tell an
    /// iPad over Sidecar but its name, a brand in every language.
    private static func connectedScreens() -> [KnowledgeMapDisplays.Screen] {
        NSScreen.screens.map { screen in
            let isBuiltIn = number(of: screen).map { CGDisplayIsBuiltin($0) != 0 } ?? false
            return KnowledgeMapDisplays.Screen(
                id: id(of: screen),
                name: screen.localizedName,
                frame: screen.frame,
                kind: isBuiltIn ? .builtIn : screen.localizedName.contains("Sidecar") ? .tablet : .monitor
            )
        }
    }

    private static func screen(_ id: String) -> NSScreen? {
        NSScreen.screens.first { self.id(of: $0) == id }
    }

    /// The display's own id, the same after it is plugged in again.
    private static func id(of screen: NSScreen) -> String {
        guard let number = Self.number(of: screen) else { return screen.localizedName }
        guard let uuid = CGDisplayCreateUUIDFromDisplayID(number)?.takeRetainedValue() else { return String(number) }
        return CFUUIDCreateString(nil, uuid) as String
    }

    private static func number(of screen: NSScreen) -> CGDirectDisplayID? {
        (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
    }

    enum Ending {
        /// Stop Extending Canvas, or another pair picked: over.
        case asked
        /// The Studio window closed: it comes back with its canvas.
        case windowClosed
        /// The second window or the pane went: over, unless that is the app
        /// quitting, which takes them down as well.
        case lost
        /// One of the two displays went: it comes back with the display.
        case displayGone
    }

    func stop(_ ending: Ending = .asked) {
        forgetFullScreenExit()
        guard isActive, !isStopping else { return }
        isStopping = true
        defer { isStopping = false }
        if ending == .displayGone {
            // What macOS made of the windows as the display went is not the
            // learner's arrangement: the session stays as it was written.
            saving?.cancel()
            saving = nil
        } else {
            saveSession()
        }
        forgetting?.cancel()
        forgetting = nil
        switch ending {
        case .asked:
            forgetSession()
        case .windowClosed:
            mayResume = true
        case .lost:
            forgetting = Task { [weak self] in
                try? await Task.sleep(for: .seconds(2))
                guard !Task.isCancelled, let self, !self.isActive else { return }
                self.forgetSession()
            }
        case .displayGone:
            mayResume = true
            awaitingDisplays = primary
        }
        resumedCamera = nil
        resumesFullScreen = false
        for observer in observers { NotificationCenter.default.removeObserver(observer) }
        observers = []
        primary?.callRenderer("setLink", jsonObject: nil)
        primary = nil
        secondary = nil
        camera = nil
        secondCamera = nil
        zoomsSeparately = false
        let closing = window
        window = nil
        isActive = false
        activeIDs = nil
        firstID = nil
        secondID = nil
        closing?.close()
        putWindowBack()
    }

    // MARK: From the canvases

    func canvasReady(_ canvas: KnowledgeMapCanvasView.Coordinator) {
        guard isActive else {
            if canvas.role == .pane { resume(from: canvas) }
            return
        }
        if canvas.role == .extensionWindow {
            secondary = canvas
            // Both frames are known now, so both pages get the gap between them.
            if let primary { link(primary, facing: side, announce: false) }
            link(canvas, facing: side.opposite, announce: false)
            // The window may have settled its size since it was given its view.
            if let resumedCamera {
                camera = resumedCamera
                self.resumedCamera = nil
                primary?.callRenderer("setCamera", jsonObject: cameraObject(resumedCamera, restores: true))
            }
            if zoomsSeparately, let secondCamera {
                canvas.callRenderer("setCamera", jsonObject: cameraObject(secondCamera))
            } else {
                pushSecondaryCamera()
            }
            if resumesFullScreen, let window {
                FullScreenReturn.shared.enter(window)
                resumesFullScreen = false
            }
        } else if canvas === primary {
            // The pane's page loaded again (its web content restarted).
            link(canvas, facing: side, announce: true)
        }
    }

    func canvasWentAway(_ canvas: KnowledgeMapCanvasView.Coordinator) {
        guard isActive, canvas === primary || canvas === secondary else { return }
        stop(.lost)
    }

    /// A pan or zoom in one window: it leads, and the other follows.
    func cameraMoved(by canvas: KnowledgeMapCanvasView.Coordinator, to moved: KnowledgeMapDisplays.Camera) {
        guard isActive else { return }
        saveSessionSoon()
        if zoomsSeparately {
            // Neither follows; each knows where the other is, for a card
            // carried across.
            if canvas === primary {
                camera = moved
                secondary?.callRenderer("setPeerCamera", jsonObject: cameraObject(moved))
            } else if canvas === secondary {
                secondCamera = moved
                primary?.callRenderer("setPeerCamera", jsonObject: cameraObject(moved))
            }
            return
        }
        if canvas === primary {
            camera = moved
            pushSecondaryCamera()
        } else if canvas === secondary, let frames = frames() {
            let derived = KnowledgeMapDisplays.primaryCamera(following: moved, side: side, primary: frames.primary, secondary: frames.secondary)
            camera = derived
            primary?.callRenderer("setCamera", jsonObject: cameraObject(derived))
        }
    }

    /// Lets each display zoom and move on its own, from the views they have,
    /// or joins them again: the display in use keeps its view, and the other
    /// goes to its place beside it.
    func setZoomsSeparately(_ separate: Bool) {
        guard isActive, separate != zoomsSeparately, let primary, let secondary, let frames = frames(), let camera else { return }
        if separate {
            secondCamera = KnowledgeMapDisplays.secondaryCamera(following: camera, side: side, primary: frames.primary, secondary: frames.secondary)
            zoomsSeparately = true
            linkBoth()
        } else {
            let second = secondCamera
            zoomsSeparately = false
            secondCamera = nil
            linkBoth()
            if window?.isKeyWindow == true, let second {
                let derived = KnowledgeMapDisplays.primaryCamera(following: second, side: side, primary: frames.primary, secondary: frames.secondary)
                self.camera = derived
                primary.callRenderer("setCamera", jsonObject: cameraObject(derived, eases: true))
            } else {
                let derived = KnowledgeMapDisplays.secondaryCamera(following: camera, side: side, primary: frames.primary, secondary: frames.secondary)
                secondary.callRenderer("setCamera", jsonObject: cameraObject(derived, eases: true))
            }
        }
        saveSession()
    }

    /// Hands what one window's page reported (its drag in progress, what it
    /// selected, its tool) to the other's.
    func relay(from canvas: KnowledgeMapCanvasView.Coordinator, method: String, _ payload: [String: Any]) {
        guard isActive else { return }
        let peer = canvas === primary ? secondary : canvas === secondary ? primary : nil
        peer?.callRenderer(method, jsonObject: payload)
    }

    // MARK: Geometry

    /// Each canvas's frame in global screen space, in points, the second's
    /// moved level with the first when the monitors are corner to corner.
    private func frames() -> (primary: CGRect, secondary: CGRect)? {
        guard let first = primary?.webView, let second = secondary?.webView,
              let a = Self.screenFrame(of: first), let b = Self.screenFrame(of: second) else { return nil }
        return (a, b.offsetBy(dx: secondShift.dx, dy: secondShift.dy))
    }

    private static func screenFrame(of view: NSView) -> CGRect? {
        guard let window = view.window else { return nil }
        return window.convertToScreen(view.convert(view.bounds, to: nil))
    }

    private func link(_ canvas: KnowledgeMapCanvasView.Coordinator, facing: KnowledgeMapDisplays.Side, announce: Bool) {
        var link: [String: Any] = [
            "edge": facing.rendererEdge,
            "gap": 0,
            "announce": announce,
            "follows": canvas.role == .extensionWindow,
            // A view brought back is not replaced by the first fit.
            "keepsView": canvas.role == .pane && camera != nil,
            "separate": zoomsSeparately,
        ]
        if zoomsSeparately, let peer = canvas.role == .extensionWindow ? camera : secondCamera {
            link["peerCamera"] = cameraObject(peer)
        }
        if let frames = frames() {
            let isSecond = canvas.role == .extensionWindow
            let peer = KnowledgeMapDisplays.peerRect(side: side, primary: frames.primary, secondary: frames.secondary, seenFromSecondary: isSecond)
            link["gap"] = KnowledgeMapDisplays.gap(side: side, primary: frames.primary, secondary: frames.secondary)
            link["peer"] = ["x": Double(peer.minX), "y": Double(peer.minY), "w": Double(peer.width), "h": Double(peer.height)]
            if !isSecond, !hasSpread {
                hasSpread = true
                link["spread"] = true
            }
        }
        canvas.callRenderer("setLink", jsonObject: link)
    }

    private func linkBoth() {
        if let primary { link(primary, facing: side, announce: false) }
        if let secondary { link(secondary, facing: side.opposite, announce: false) }
    }

    /// The second window beside the first; its own view stays while the
    /// displays zoom separately.
    private func pushSecondaryCamera() {
        guard !zoomsSeparately, let camera, let frames = frames() else { return }
        let derived = KnowledgeMapDisplays.secondaryCamera(following: camera, side: side, primary: frames.primary, secondary: frames.secondary)
        secondary?.callRenderer("setCamera", jsonObject: cameraObject(derived))
    }

    /// `restores` marks the view the app was quit with: the page leaves it
    /// when the learner has followed a link to a card meanwhile. `eases` flies
    /// there, as the two displays join again.
    private func cameraObject(_ camera: KnowledgeMapDisplays.Camera, restores: Bool = false, eases: Bool = false) -> [String: Any] {
        ["scale": camera.scale, "ox": camera.ox, "oy": camera.oy, "restores": restores, "eases": eases]
    }

    /// A window moved or resized: the first window stays where it is on the
    /// plane, and the second is derived again; the drag gap is measured again.
    private func geometryChanged() {
        guard isActive else { return }
        if let first = primary?.webView?.window?.screen, let second = window?.screen, first == second {
            // Both windows on one display: the learner carried one over, or
            // macOS did as a display went. Which it is shows in a moment.
            if isMissingDisplay { stop(.displayGone) } else { settleSoon() }
            return
        }
        linkBoth()
        pushSecondaryCamera()
    }

    /// Whether one of the two displays the Canvas is on is not connected.
    private var isMissingDisplay: Bool {
        guard let activeIDs else { return false }
        return !activeIDs.isSubset(of: Self.connectedScreens().map(\.id))
    }

    private func screensChanged() {
        screens = Self.connectedScreens()
        if isActive, isMissingDisplay || displayCount < 2 {
            stop(.displayGone)
        }
        guard isActive || awaitingDisplays != nil else { return }
        displaysChanged = true
        settleSoon()
        if isActive { geometryChanged() }
    }

    /// Displays come and go in several steps as they wake or are plugged in:
    /// the windows are placed once those are over.
    private func settleSoon() {
        settling?.cancel()
        settling = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled else { return }
            self?.displaysSettled()
        }
    }

    private func displaysSettled() {
        let changed = displaysChanged
        displaysChanged = false
        guard isActive else {
            if let awaitingDisplays { resume(from: awaitingDisplays) }
            return
        }
        if changed {
            // macOS moves a window off a display that goes away, however
            // briefly, and leaves it there when the display is back.
            if let first = moved?.window, let firstID, put(first, on: firstID) { moved?.to = first.frame }
            if let window, let secondID { put(window, on: secondID) }
        }
        if let first = primary?.webView?.window?.screen, first == window?.screen {
            // Nothing to extend onto.
            stop(.lost)
        } else {
            geometryChanged()
        }
    }

    /// Fills the display with the window, unless it is on it already.
    @discardableResult
    private func put(_ window: NSWindow, on id: String) -> Bool {
        guard let display = Self.screen(id), window.screen != display,
              !window.styleMask.contains(.fullScreen) else { return false }
        window.setFrame(display.visibleFrame, display: true)
        return true
    }
}

/// Showing the canvas across two displays, in the View menu and the canvas's
/// own menu: start or stop, whether the two zoom as one, and which two once
/// there is a choice.
struct KnowledgeMapDisplayMenuItems: View {
    var canStart = true
    /// The View menu's, which holds the key.
    var isMenuBar = false
    /// Starts it, or stops it, from the canvas the menu belongs to.
    let toggle: () -> Void

    var body: some View {
        let displays = KnowledgeMapDisplayExtension.shared
        let choices = KnowledgeMapDisplays.choices(among: displays.screens)
        let names = KnowledgeMapDisplays.names(of: displays.screens)
        Button(displays.commandTitle, systemImage: "display.2") {
            if displays.isActive { displays.stop() } else { toggle() }
        }
        .disabled(!displays.isActive && !canStart)
        .accessibilityIdentifier("knowledgeMap.extendDisplay")
        if displays.isActive {
            Toggle("Zoom Displays Separately", isOn: Binding(
                get: { displays.zoomsSeparately },
                set: { displays.setZoomsSeparately($0) }
            ))
            .keyboardShortcut(isMenuBar ? ShellKeyboardShortcuts.zoomDisplaysSeparately.first?.keyboardShortcut : nil)
            .accessibilityIdentifier("knowledgeMap.zoomDisplaysSeparately")
        }
        if choices.count > 1 {
            Menu("Canvas Displays", systemImage: "display") {
                ForEach(choices, id: \.pairID) { choice in
                    Toggle(choice.compactMap { names[$0.id] }.joined(separator: " and "), isOn: Binding(
                        get: { displays.isCurrent(choice) },
                        set: { _ in if !displays.pick(choice) { toggle() } }
                    ))
                }
            }
            .disabled(!displays.isActive && !canStart)
            .accessibilityIdentifier("knowledgeMap.displays")
        }
    }
}

private extension [KnowledgeMapDisplays.Screen] {
    var pairID: String { KnowledgeMapDisplays.key(map(\.id)) }
}
