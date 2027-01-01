import Foundation
import Observation

/// The Mac's reads and writes of the `map.layout.<mapID>` row
/// (`KnowledgeMapLayout`).
enum KnowledgeMapRows {
    /// A test's own defaults, bound for the task that runs it. While bound,
    /// writes go to the suite and never to the sync rail.
    @TaskLocal static var overrideDefaults: DefaultsOverride? = nil

    struct DefaultsOverride: @unchecked Sendable {
        let defaults: UserDefaults
    }

    /// The defaults this Mac's own choices about the Canvas (its display
    /// switches) are kept in: a test's while it binds them.
    static var defaults: UserDefaults { overrideDefaults?.defaults ?? .standard }

    static func layout(mapID: String) -> KnowledgeMapLayout {
        storedLayout(mapID: mapID) ?? KnowledgeMapLayout()
    }

    /// The row as stored; nil when there is none, which is no canvas.
    static func storedLayout(mapID: String) -> KnowledgeMapLayout? {
        guard let value = defaults.object(forKey: Prefs.Families.mapLayout.name(mapID)) else { return nil }
        guard let text = value as? String else { return KnowledgeMapLayout(preferenceValue: value) }
        if let known = LastRead.shared.layout(of: text, mapID: mapID) { return known }
        guard let layout = KnowledgeMapLayout(preferenceValue: text) else { return nil }
        LastRead.shared.keep(layout, of: text, mapID: mapID)
        return layout
    }

    /// The canvases last read, each with the text it was read from. Every
    /// write reads the row first, and reading thousands of cards again took
    /// about a second; a row that is as it was needs none of it.
    private final class LastRead: @unchecked Sendable {
        static let shared = LastRead()
        private static let most = 8

        private let lock = AppLock()
        private var rows: [(mapID: String, text: String, layout: KnowledgeMapLayout)] = []

        func layout(of text: String, mapID: String) -> KnowledgeMapLayout? {
            lock.lock()
            defer { lock.unlock() }
            guard let row = rows.first(where: { $0.mapID == mapID }), row.text == text else { return nil }
            return row.layout
        }

        func keep(_ layout: KnowledgeMapLayout, of text: String, mapID: String) {
            lock.lock()
            defer { lock.unlock() }
            rows.removeAll { $0.mapID == mapID }
            rows.append((mapID, text, layout))
            if rows.count > Self.most { rows.removeFirst() }
        }

        /// The canvases last written, for the text of their next edit.
        private var written: [(mapID: String, text: KnowledgeMapLayoutText)] = []

        /// The row's text for a layout, made from the last one written.
        func text(of layout: KnowledgeMapLayout, mapID: String) -> String {
            lock.lock()
            let last = written.first { $0.mapID == mapID }?.text
            lock.unlock()
            guard let made = last?.changed(to: layout) ?? KnowledgeMapLayoutText(layout) else { return layout.preferenceValue }
            lock.lock()
            written.removeAll { $0.mapID == mapID }
            written.append((mapID, made))
            if written.count > Self.most { written.removeFirst() }
            lock.unlock()
            return made.text
        }

        /// Every canvas as the list shows it, with the text it was read from.
        private var listed: [String: (text: String, canvas: KnowledgeMapCanvas)] = [:]

        /// The canvas of a row, read only when the row's text changed.
        func canvas(of text: String, mapID: String) -> KnowledgeMapCanvas? {
            lock.lock()
            let known = listed[mapID], isHeld = rows.contains { $0.mapID == mapID }
            lock.unlock()
            if let known, known.text == text { return known.canvas }
            guard let layout = layout(of: text, mapID: mapID) ?? KnowledgeMapLayout(preferenceValue: text) else { return nil }
            // One in use is asked for whole next.
            if isHeld { keep(layout, of: text, mapID: mapID) }
            let canvas = KnowledgeMapCanvas(id: mapID, layout: layout)
            lock.lock()
            listed[mapID] = (text, canvas)
            lock.unlock()
            return canvas
        }

        /// Lets go of the canvases that have no row any more.
        func listOnly(_ mapIDs: Set<String>) {
            lock.lock()
            defer { lock.unlock() }
            listed = listed.filter { mapIDs.contains($0.key) }
        }
    }

    /// Every canvas the rows hold now. The keys are built at runtime, so one
    /// scan of the defaults finds them. Every preference that syncs in asks
    /// for them all, on the main thread, so a row that did not change is not
    /// read again: all of them took more than a second.
    static func canvases() -> KnowledgeMapCanvases {
        var canvases: [KnowledgeMapCanvas] = []
        for (mapID, value) in Prefs.Families.mapLayout.rows(in: defaults) where !mapID.isEmpty {
            if let text = value as? String {
                if let canvas = LastRead.shared.canvas(of: text, mapID: mapID) { canvases.append(canvas) }
            } else if let value, let layout = KnowledgeMapLayout(preferenceValue: value) {
                canvases.append(KnowledgeMapCanvas(id: mapID, layout: layout))
            }
        }
        LastRead.shared.listOnly(Set(canvases.map(\.id)))
        return KnowledgeMapCanvases(canvases)
    }

    /// Removes a canvas's row: Delete Forever.
    static func remove(mapID: String) {
        let key = Prefs.Families.mapLayout.key(mapID)
        if let override = overrideDefaults {
            override.defaults.removeObject(forKey: key.name)
        } else {
            Preferences.reset(key)
        }
    }

    /// A display switch this Mac keeps (the minimap): off
    /// until turned on.
    static func flag(_ key: DeviceKey<Bool?>) -> Bool {
        defaults.bool(forKey: key.name)
    }

    static func setFlag(_ value: Bool, for key: DeviceKey<Bool?>) {
        if let override = overrideDefaults {
            override.defaults.set(value, forKey: key.name)
        } else {
            Preferences.set(value, for: key)
        }
    }

    /// Reads the stored row, applies `change`, and writes the result. Reading
    /// first keeps what a remote write brought in since this Mac last read.
    @discardableResult
    static func update(mapID: String, now: Date = Date(), _ change: (inout KnowledgeMapLayout) -> Void) -> KnowledgeMapLayout {
        var layout = layout(mapID: mapID)
        change(&layout)
        layout.pruneTombstones(now: now.timeIntervalSince1970)
        let key = Prefs.Families.mapLayout.key(mapID)
        let text = LastRead.shared.text(of: layout, mapID: mapID)
        if let override = overrideDefaults {
            override.defaults.set(text, forKey: key.name)
        } else {
            // `PreferenceStore` drops a write that changes nothing.
            Preferences.set(text, for: key)
        }
        // "{}" is what a layout that cannot be written becomes.
        if text != "{}" { LastRead.shared.keep(layout, of: text, mapID: mapID) }
        return layout
    }
}

/// Something the Map pane asks its renderer to do, in order: the chat's
/// focus_map, a toolbar button, a search. Each carries an id so the canvas
/// runs it once.
struct KnowledgeMapCommand: Identifiable, Equatable {
    enum Action: Equatable {
        case focus(refs: [String], regionID: String?)
        /// Ring the cards an assistant's edit touched, leaving the view where the
        /// learner has it: an assistant building a canvas makes many edits in
        /// a row, and a flight to each took the view away from the learner.
        case mark(refs: [String])
        /// Put these slides' covers back on where the learner clicked them off.
        case coverOn(refs: [String])
        case select(refs: [String])
        case zoom(Double)
        case fit
        case tool(String)
        case selectRegion(String?)
        case selectEdge(String?)
        /// Place `refs` around a point in the view (a drop from elsewhere in
        /// the app), under a new region named `regionName` when there is one,
        /// the frame of notebook `notebookID` when that is set. A notebook
        /// whose frame is on the plane already is shown there instead.
        case drop(x: Double, y: Double, refs: [String], regionName: String?, notebookID: String? = nil)
        /// Place `refs` beside the selection, else in the middle of the view:
        /// the Library's Place All, and what the add box and the find field set
        /// down when they were not asked for at a point. The renderer reveals
        /// the block and rings it.
        case dropAtCenter(refs: [String], regionName: String?, notebookID: String? = nil)
        /// Select and ring cards just pasted; the view moves only when they
        /// are outside it.
        case landed(refs: [String])
        /// Whether the bar of a request spoken to the canvas shows: Esc then
        /// closes it and leaves the selection the request made.
        case voiceShowing(Bool)
    }

    let id = UUID()
    let action: Action
    /// The window whose canvas runs it: the one the learner acted in. With
    /// the canvas showing in two windows, a drop or a zoom is carried out in
    /// the window it was made in, at that window's camera.
    var windowID: UUID? = nil
}

/// What the renderer last reported about the view, for the chat's context.
struct KnowledgeMapViewport: Equatable {
    /// One region framing the view, for the chrome's path.
    struct PathStep: Equatable {
        var id: String
        var name: String
    }

    var level: String = "regions"
    var center: (x: Double, y: Double) = (0, 0)
    var span: (w: Double, h: Double) = (0, 0)
    var visibleRefs: [String] = []
    var visibleRegionIDs: [String] = []
    /// The regions framing the view, outermost first: the innermost region
    /// holding the view's middle and most of the view, and those around it
    /// (docs/knowledge-map-design.md, "Regions inside regions").
    var path: [PathStep] = []
    /// The camera's zoom: the readout beside the fit button.
    var scale: Double = 1
    /// Whether nothing drawn is in view (no card, region or ghost): the
    /// Back to content pill shows then.
    var empty = false

    /// Changes when what is on screen does: the zoom level or the cards in
    /// view. The view's caption is written again only then.
    var captionKey: Int {
        var hasher = Hasher()
        hasher.combine(level)
        hasher.combine(visibleRegionIDs.sorted())
        hasher.combine(visibleRefs.prefix(80).sorted())
        return hasher.finalize()
    }

    static func == (lhs: KnowledgeMapViewport, rhs: KnowledgeMapViewport) -> Bool {
        lhs.level == rhs.level && lhs.center == rhs.center && lhs.span == rhs.span
            && lhs.visibleRefs == rhs.visibleRefs && lhs.visibleRegionIDs == rhs.visibleRegionIDs
            && lhs.path == rhs.path && lhs.scale == rhs.scale && lhs.empty == rhs.empty
    }
}

/// One window's canvas: the learner's layout (the synced row), the cards the
/// library gives it, the lens showing, and what the learner has selected.
/// Each window has its own (`StudioWindowState.canvasIfMade`), so two windows
/// show two canvases, or the same one with a camera, a selection and a lens
/// each: a write in one is read by the other from the row
/// (`StudioViewModel.wireCanvasModel`). Opening another canvas replaces the
/// window's model (`StudioViewModel.showCanvas`), so a lens, a selection or
/// an undo step never crosses from one canvas to another.
@MainActor
@Observable
final class KnowledgeMapModel {
    /// The canvas this model shows: its layout row is `map.layout.<mapID>`.
    let mapID: String

    private(set) var layout = KnowledgeMapLayout() {
        // An Undo, another Mac or an assistant can take away the region or
        // arrow the inspector shows; the renderer drops its own selection
        // without saying so, so the inspector would stay up empty.
        didSet {
            heldStanding = nil
            heldOutline = nil
            forgetSelectionOfWhatIsGone()
        }
    }
    /// Which region each card stands in, as `layout` has it: read once for a layout.
    var standing: KnowledgeMapMembership {
        let layout = self.layout
        if let heldStanding { return heldStanding }
        let read = KnowledgeMapMembership(layout)
        heldStanding = read
        return read
    }
    @ObservationIgnored private var heldStanding: KnowledgeMapMembership?
    /// The regions in reading order and how deep cards go under cards, for the
    /// canvas's menu: read once for a layout, since the menu is built again
    /// each time anything over the plane changes.
    var outline: (regions: [KnowledgeMapLayout.RegionOutlineRow], levels: Int) {
        let layout = self.layout
        if let heldOutline { return heldOutline }
        let read = (regions: layout.regionOutline(standing: standing), levels: layout.treeDepth())
        heldOutline = read
        return read
    }
    @ObservationIgnored private var heldOutline: (regions: [KnowledgeMapLayout.RegionOutlineRow], levels: Int)?
    private(set) var content = KnowledgeMapContent(nodes: [], links: [], partial: true)
    /// Bumped whenever `layout` changes, so the canvas pushes it once.
    private(set) var layoutRevision = 0
    private(set) var contentRevision = 0
    /// Each source card's picture, by ref: where the canvas renders it from,
    /// as the Library rows do (`SourceArtwork`). Not observed: the canvas
    /// reads it when it pushes new content.
    @ObservationIgnored var artworkOrigins: [String: SourceArtwork.Origin] = [:]
    /// The slides whose cover the learner clicked off, each with that cover's
    /// `Placement.coverKey`, as the page last said: for the right-click menu.
    @ObservationIgnored var uncoveredSlides: [String: String] = [:]
    /// Each figure clip's printed caption by highlight id, read from the
    /// paper's figure index when the cards are rebuilt: a captioned clip's
    /// card is taller (`KnowledgeMap.clipCaptionHeight`).
    @ObservationIgnored var clipCaptions: [String: String] = [:]
    /// The clips on sources the Canvas shows, by highlight id: a clip card's
    /// picture is drawn from its page region, and its inspector edits its note.
    @ObservationIgnored private(set) var clips: [String: SourceHighlight] = [:]
    /// Draws a clip's picture for the page, as a data URL, from the PDF this
    /// Mac holds; nil when it cannot. Set by the view model.
    @ObservationIgnored var clipPicture: (@MainActor (SourceHighlight) async -> String?)?
    private(set) var lens: KnowledgeMapLens?
    private(set) var lensRevision = 0
    private(set) var commands: [KnowledgeMapCommand] = []

    /// The cards the learner selected or circled.
    var selection: [String] = []
    var selectedRegionID: String?
    var selectedEdgeID: String?
    var hasSelection: Bool { !selection.isEmpty || selectedRegionID != nil || selectedEdgeID != nil }
    /// Whether the details of what is selected show. Off until the learner
    /// asks for them; selecting, dragging or adding never turns it on.
    var showsDetails = false
    /// Counts Show Notes in a slide's menu; the pane shows its notes then.
    var notesRequests = 0
    var tool = "select"
    /// Whether the shortcuts popover shows: the keyboard button, or ? on the plane.
    var showsShortcuts = false
    var viewport = KnowledgeMapViewport()
    /// The view the canvas's page goes to once it has its cards, instead of
    /// the whole canvas (`StudioViewModel.returnToCanvas`).
    @ObservationIgnored var returnView: KnowledgeMapViewport?
    /// Where a note is being written, in world space, while the composer shows.
    var pendingNote: (x: Double, y: Double)?
    /// The renderer's last error, shown in place of the map.
    var rendererError: String?

    // MARK: Memory
    /// The Memory layer's marks and a review in place (KnowledgeMapModel+Memory.swift).
    let memory = KnowledgeMapMemory()

    /// The model's summaries of clusters and regions, by cluster key
    /// (`KnowledgeMapSummaries`), read from this Mac's cache off the main actor
    /// when the model is made (`summaryCacheLoaded()`).
    private(set) var summaries: [String: KnowledgeMapSummaries.Summary] = [:]
    private(set) var summariesRevision = 0
    /// The cache read `init` starts.
    @ObservationIgnored private var summaryCacheLoad: Task<Void, Never>?
    /// Whether ForeverLM writes a caption for what is in view as the learner
    /// explores. Off until they turn it on: every caption is a model call.
    var describesView = false {
        didSet { if !describesView { viewCaption = nil } }
    }
    /// The caption for what is on screen now, when `describesView` is on.
    var viewCaption: String?
    @ObservationIgnored private var captionCache: [Int: String] = [:]
    @ObservationIgnored private var summaryRequest = 0

    // MARK: Proposals

    /// ForeverLM's answer to the learner's last Ask, drawn dotted until each
    /// proposal is kept or dismissed; nil when none shows, and never while a
    /// lens shows. Written only by `KnowledgeMapModel+Proposals.swift`.
    var proposals: KnowledgeMapProposalSet?
    /// Bumped whenever `proposals` changes, so the canvas pushes them once.
    var proposalsRevision = 0
    /// The Ask under way, for the inspector's progress row.
    var asking: CanvasAskTool?
    @ObservationIgnored let askState = KnowledgeMapAskState()

    // MARK: Shared with other people (KnowledgeMapModel+Shared.swift)

    /// How this canvas is shared; nil for a canvas nobody else sees.
    @ObservationIgnored var shared: SharedCanvasState?
    /// The live room of the shared canvas, which the page joins while it is open.
    @ObservationIgnored var sharedRoom: SharedCanvasRoom?
    /// What the canvas's cards say, by ref, as the members wrote them.
    @ObservationIgnored var sharedCards: [String: SharedCanvasCard] = [:]
    /// The pictures of the cards other people brought, by ref, and the ones this Mac gave (their
    /// version only): `SharedCanvasPictures`.
    @ObservationIgnored var sharedPictures = SharedCanvasPictures()
    /// What this Mac last said about its own cards (`cardsToShare`).
    @ObservationIgnored var statedCards: [String: SharedCanvasCard] = [:]
    /// Cards written here that the open room has not been sent yet.
    @ObservationIgnored var cardsForRoom: [SharedCanvasCard] = []
    /// The cards drawn from what another member wrote: this library does not hold them.
    @ObservationIgnored private(set) var foreignRefs: Set<String> = []
    /// The people who have the canvas open now, but for this one.
    var people: [SharedCanvasPerson] = []
    /// Bumped when the room or the pictures above change, so the canvas passes them on once.
    var sharedRevision = 0
    /// Bumped when what the cards say changes, so they are built again.
    var sharedCardsRevision = 0

    // MARK: The popup

    /// The card ⌘-click floats over the plane, one at a time
    /// (`StudioViewModel.showKnowledgeMapPopup`, `KnowledgeMapPopupLayer`);
    /// nil when none shows. Never stored.
    var popup: KnowledgeMapPopup?
    // MARK: Display (the parity build)

    /// Whether the minimap shows in the corner of the plane: this Mac's
    /// choice, remembered here and never synced, off until turned on.
    var showsMinimap = KnowledgeMapRows.flag(Prefs.KnowledgeMap.showsMinimap) {
        didSet {
            guard showsMinimap != oldValue else { return }
            KnowledgeMapRows.setFlag(showsMinimap, for: Prefs.KnowledgeMap.showsMinimap)
            displayRevision &+= 1
        }
    }

    /// What the add box and the find field search, lower-cased once per change
    /// of the cards rather than on every keystroke.
    @ObservationIgnored private var cachedAddSearchIndex: (revision: Int, words: Int, index: KnowledgeMapAddSearch.Index)?

    /// What is printed on the slides of this canvas and said over them, by ref
    /// (`StudioViewModel.readSlideWordsSoon`), and how many pictures of slides
    /// are still to be read.
    @ObservationIgnored private(set) var slideWords: [String: KnowledgeMapSlideWords] = [:]
    private(set) var slideWordsRevision = 0
    private(set) var unreadSlides = 0
    @ObservationIgnored var slideWordsTask: Task<Void, Never>?

    func setSlideWords(_ words: [String: KnowledgeMapSlideWords], unread: Int) {
        if unreadSlides != unread { unreadSlides = unread }
        guard slideWords != words else { return }
        slideWords = words
        slideWordsRevision &+= 1
    }

    var addSearchIndex: KnowledgeMapAddSearch.Index {
        if let cached = cachedAddSearchIndex, cached.revision == contentRevision, cached.words == slideWordsRevision { return cached.index }
        let index = KnowledgeMapAddSearch.Index(content: content, slides: slideWords)
        cachedAddSearchIndex = (contentRevision, slideWordsRevision, index)
        return index
    }

    /// Where the add box is asked for, in the window it was asked in
    /// (`KnowledgeMapAddBoxRequest`); nil when it is closed. Never stored.
    var addBox: KnowledgeMapAddBoxRequest?

    /// Bumped by ⌘F on the plane, so the pane moves the cursor into its find
    /// field.
    var findFocusRequests = 0

    /// Focus mode: everything but the selection and what is joined to it is
    /// dimmed. Never stored; it ends with the canvas's model.
    var focusMode = false {
        didSet {
            guard focusMode != oldValue else { return }
            displayRevision &+= 1
        }
    }

    /// Bumped when the minimap or Focus is switched, so the canvas pushes
    /// the display once.
    private(set) var displayRevision = 0

    /// Draws the plane to a PNG, at `scale` times its size and, with refs, of
    /// just those cards' bounds. Installed by the pane's canvas while it is
    /// ready and cleared when it goes; nil while no Canvas pane shows. Export
    /// as Image and `screenshot_canvas` use it.
    /// The height each Idea draws at when it has none of its own, as the page
    /// measured its words (its `ideaHeights` message): a wordy Idea grows past
    /// the usual 120 to show them, and what the Mac lays out leaves it the room.
    @ObservationIgnored var measuredIdeaHeights: [String: Double] = [:]

    typealias ImageExporter = @MainActor (_ scale: Double, _ refs: [String]?) async throws -> Data

    /// What draws the plane as a picture (Export as Image, `screenshot_canvas`):
    /// the newest canvas pane still open. Each pane puts its own here and takes
    /// only its own away, so closing one of two windows showing the canvas
    /// leaves the other's.
    var imageExporter: ImageExporter? {
        get { imageExporters.last?.export }
        // Set directly (a test), it is one more exporter, the newest.
        set {
            imageExporters.removeAll { $0.owner == Self.directExporter }
            if let newValue { imageExporters.append((Self.directExporter, newValue)) }
        }
    }
    private static let directExporter = UUID()
    @ObservationIgnored private var imageExporters: [(owner: UUID, export: ImageExporter)] = []

    func installImageExporter(_ owner: UUID, _ export: @escaping ImageExporter) {
        imageExporters.removeAll { $0.owner == owner }
        imageExporters.append((owner, export))
    }

    func removeImageExporter(_ owner: UUID) {
        imageExporters.removeAll { $0.owner == owner }
    }

    /// Each picture card's width over its height by ref (`picture:<id>`), read
    /// from the file when the cards are rebuilt; 0 once looked for and not found.
    @ObservationIgnored var pictureAspects: [String: Double] = [:]
    /// Moves when the Images library does (a picture drawn, saved, renamed,
    /// trashed or arrived from another Mac), so the cards are read again
    /// (`StudioViewModel.knowledgeMapContentSignature`).
    private(set) var picturesRevision = 0
    @ObservationIgnored private var imageObservers: [RemoteRowObserver] = []
    /// The Images library as last read (`StudioViewModel.knowledgeMapPictureCards`):
    /// the folder's stamp and `picturesRevision` it was read at, and the cards.
    @ObservationIgnored var pictureLibrary: (stamp: Int, revision: Int, cards: [KnowledgeMapPictureCard])?

    /// Slides of this canvas being explained (`SlideReview`), over the canvas.
    var slideReview: KnowledgeMapSlideReview?

    // MARK: Site figures

    /// The figures the library's ForeverLM sites mark, by ref
    /// (`figure:<artifactID>/<page>#<id>`), as last read
    /// (`StudioViewModel.knowledgeMapFigureCards`).
    @ObservationIgnored var figureCards: [String: KnowledgeMapFigureCard] = [:]
    /// The sites as last read for their figures: a stamp of which sites and
    /// when each was written, and the cards. Read again when the stamp moves.
    @ObservationIgnored var figureLibrary: (stamp: String, cards: [KnowledgeMapFigureCard])?
    /// Each figure card's width over its height, by ref, from its photograph
    /// (`KnowledgeMapFigurePictures`); 0 once photographed and not found on
    /// its page. Kept across rebuilds: a figure's shape is its picture's.
    @ObservationIgnored var figureAspects: [String: Double] = [:]
    /// Moves when a figure's shape is first learned, so the cards are built
    /// again at their real height (`StudioViewModel.knowledgeMapContentSignature`).
    private(set) var figureShapesRevision = 0

    /// Whether shapes were noted that `figureShapesRevision` has not moved for.
    @ObservationIgnored private var hasNewFigureShapes = false

    /// Records the shapes of photographed figures; moves
    /// `figureShapesRevision` when any changed. With `rebuilds` false it moves
    /// at a later call: every card is built again each time, too much for each
    /// few of thousands of pictures.
    func noteFigureAspects(_ aspects: [String: Double], rebuilds: Bool = true) {
        for (ref, aspect) in aspects where figureAspects[ref] != aspect {
            figureAspects[ref] = aspect
            hasNewFigureShapes = true
        }
        guard rebuilds, hasNewFigureShapes else { return }
        hasNewFigureShapes = false
        figureShapesRevision &+= 1
    }

    // MARK: Faces

    /// The written faces of the drawn source cards, by ref
    /// (`KnowledgeMapModel+Faces.swift`).
    var faces: [String: KnowledgeMapFaces.Face] = [:]
    var facesRevision = 0
    /// Whether source cards show their written faces: per Mac, on by default.
    var showsWrittenFaces = KnowledgeMapFaces.isEnabledOnThisMac {
        didSet {
            KnowledgeMapFaces.isEnabledOnThisMac = showsWrittenFaces
            facesRevision &+= 1
        }
    }
    @ObservationIgnored let facesState = KnowledgeMapFacesState()

    @ObservationIgnored private var remoteObserver: RemoteRowObserver?
    /// Told after each write of the row, so the Space's list of canvases
    /// follows the open one (its name, its last activity).
    /// Passages just made for this canvas (`build_canvas`), shown as cards
    /// before they are placed.
    @ObservationIgnored var pendingPassageIDs: Set<String> = []
    /// The page of a passage marked without page geometry (over MCP, or in
    /// an article), found by searching its paper's PDF once; by highlight id.
    @ObservationIgnored var passagePages: [String: Int] = [:]
    /// Page cards (`page:<sourceID>:<n>`) just made for this canvas, shown
    /// before they are placed, as pending passages are.
    @ObservationIgnored var pendingPageRefs: Set<String> = []
    /// Each page card's width over its height, from the PDF's own page, by
    /// ref; 0 once looked for and not found, so a refresh does not look again.
    @ObservationIgnored var pageAspects: [String: Double] = [:]
    /// Draws one page of a PDF source as a data URL, from the PDF this Mac
    /// holds; nil when it cannot. Set by the view model.
    @ObservationIgnored var pagePicture: (@MainActor (_ sourceID: String, _ page: Int) async -> String?)?
    /// What this Mac has read of the PDF of each source the canvas may draw as
    /// its page (a paper placed with `page`, or one a first placement would
    /// give a page), by source id: how many pages it has and the first one's
    /// shape (`StudioViewModel.loadKnowledgeMapPageFaces`). A page count of 0
    /// means looked at and no PDF.
    @ObservationIgnored var pageFaces: [String: KnowledgeMapPageFace] = [:]
    /// Whether a source placed for the first time shows its page: its type is
    /// paper and its PDF is on this Mac. Set by the view model
    /// (`StudioViewModel.knowledgeMapSourceShowsPage`); without it no card is
    /// given a page.
    @ObservationIgnored var pageFaceDefault: ((String) -> Bool)?

    /// The page cards the canvas draws: those placed on it and those just
    /// made for it. A page is a card only once it is on a canvas.
    var pageRefs: [String] {
        let placed = layout.placements.keys.filter { $0.hasPrefix("page:") }
        return Array(Set(placed).union(pendingPageRefs)).sorted()
    }

    /// Moves whenever a page card is placed or taken off, so the cards are
    /// read again (`StudioViewModel.knowledgeMapContentSignature`).
    var placedPagesStamp: Int {
        layout.placements.keys.reduce(0) { $0 &+ ($1.hasPrefix("page:") ? $1.hashValue : 0) }
    }

    /// A found page; nil while unfound or not searched for.
    func passagePage(_ highlightID: String) -> Int? {
        passagePages[highlightID].flatMap { $0 > 0 ? $0 : nil }
    }
    /// Set on an agent's model, which no page draws: what it asks of one goes
    /// here instead (`StudioViewModel.perform(_:for:)`).
    @ObservationIgnored var onCommand: ((KnowledgeMapCommand.Action) -> Void)?
    @ObservationIgnored var onLayoutWritten: ((String, KnowledgeMapLayout) -> Void)?
    /// Sources the learner set down inside a notebook's frame, by notebook:
    /// the frame is the notebook on the plane, so they join it.
    @ObservationIgnored var onSourcesSetDownInFrame: ((_ notebookID: String, _ sourceIDs: [String]) -> Void)?
    /// The same for Docs (and sites, animations: anything a notebook made).
    @ObservationIgnored var onDocsSetDownInFrame: ((_ notebookID: String, _ docIDs: [String]) -> Void)?
    @ObservationIgnored private(set) var nodesByRef: [String: KnowledgeMapNode] = [:]
    /// What the Canvas Summaries model reads about each notebook beside its
    /// cards' titles (`KnowledgeMapModel.notebookContext`), by notebook id.
    @ObservationIgnored private(set) var notebookContexts: [String: String] = [:]

    init(mapID: String) {
        self.mapID = mapID
        reloadLayout()
        let token = NotificationCenter.default.addObserver(
            forName: PreferenceStore.didChangeRemotely,
            object: nil,
            queue: .main
        ) { [weak self] note in
            let keys = note.userInfo?[PreferenceStore.changedKeysKey] as? Set<String> ?? []
            MainActor.assumeIsolated {
                guard let self, keys.contains(Prefs.Families.mapLayout.name(self.mapID)) else { return }
                self.reloadLayout()
            }
        }
        remoteObserver = RemoteRowObserver(token: token)
        for name in [Notification.Name.generatedImagesChanged, .generatedImagesArrived] {
            let observer = NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.picturesRevision &+= 1 }
            }
            imageObservers.append(RemoteRowObserver(token: observer))
        }
        summaryCacheLoad = Task { [weak self] in
            let cached = await KnowledgeMapSummaries.loadCache()
            guard let self, !cached.isEmpty else { return }
            // A summary written since the model was made is newer than the cache's.
            self.summaries = cached.merging(self.summaries) { _, written in written }
            self.summariesRevision &+= 1
        }
    }

    /// Waits until the summaries this Mac cached are in `summaries`, so a
    /// caller deciding which clusters need a model call never pays for one the
    /// cache holds.
    func summaryCacheLoaded() async {
        await summaryCacheLoad?.value
    }

    /// Holds the observer of remote rows and lets it go with the model, so a
    /// canvas opened and left leaves nothing listening behind it.
    final class RemoteRowObserver {
        let token: NSObjectProtocol

        init(token: NSObjectProtocol) {
            self.token = token
        }

        deinit {
            NotificationCenter.default.removeObserver(token)
        }
    }

    // MARK: Layout

    private func forgetSelectionOfWhatIsGone() {
        if let id = selectedRegionID, layout.regions[id] == nil { selectedRegionID = nil }
        if let id = selectedEdgeID, layout.edges[id] == nil { selectedEdgeID = nil }
    }

    func reloadLayout() {
        var stored = KnowledgeMapRows.layout(mapID: mapID)
        // What the room brought to someone who may only look is not in the row yet.
        if isReadOnly { stored = stored.merged(with: layout) }
        guard stored != layout else { return }
        layout = stored
        layoutRevision &+= 1
        buildSharedCardsIfPlaced()
        tidySlideBoxes()
    }

    /// Writes a change to the learner's row. A change the learner made is
    /// remembered for Undo; one the app makes on its own (linking a notebook's
    /// frame) is not.
    ///
    /// A source the change places for the first time shows its page
    /// (`pageFaceDefault`) when the write is the learner's own, one Undo
    /// takes back (`undoable`, not `sealed`): Undo, Redo, Restore and the app's
    /// own writes never add it, and a card already placed keeps its face.
    /// `pagesForPapers` is false for a write that asked for the usual card.
    func updateLayout(undoable: Bool = true, sealed: Bool = false, pagesForPapers: Bool = true, _ change: (inout KnowledgeMapLayout, Double) -> Void) {
        // Shared to look at only: the page is told the canvas again, so what was dragged goes back.
        guard !isReadOnly else {
            layoutRevision &+= 1
            return
        }
        let now = Date()
        let stamp = now.timeIntervalSince1970
        var before = KnowledgeMapLayout()
        layout = KnowledgeMapRows.update(mapID: mapID, now: now) { row in
            // Before the change: it may move a stack that does not say yet which slides are its own.
            let read = row
            row.settleSlideBoxes()
            before = row
            change(&row, stamp)
            if undoable, !sealed, pagesForPapers { showPapersAsPages(in: &row, placedSince: before) }
            tidySlideBoxes(in: &row, at: stamp)
            row.settleSlideBoxes(since: before, at: stamp)
            row.dateAfter(read)
        }
        layoutRevision &+= 1
        if undoable { remember(KnowledgeMapEdit(before: before, after: layout, at: now, sealed: sealed)) }
        onLayoutWritten?(mapID, layout)
    }

    /// Takes in what another person wrote on the shared canvas, entry by entry. Never an Undo step:
    /// Undo takes back this person's own edits.
    func receive(_ incoming: KnowledgeMapLayout) {
        let theirs = incoming.withoutOwnMarks
        let merged = isReadOnly
            ? layout.merged(with: theirs)
            : KnowledgeMapRows.update(mapID: mapID) { row in row = row.merged(with: theirs) }
        guard merged != layout else { return }
        layout = merged
        layoutRevision &+= 1
        buildSharedCardsIfPlaced()
        if !isReadOnly { onLayoutWritten?(mapID, merged) }
    }

    // MARK: Slides under a slide

    /// Every write leaves the boxes under slides without a name or a color of
    /// their own (`KnowledgeMapLayout.tidySlideBoxes`), whoever wrote it.
    private func tidySlideBoxes(in row: inout KnowledgeMapLayout, at: Double) {
        guard !figureCards.isEmpty else { return }
        let placements = row.placements
        row.tidySlideBoxes(isSlide: isSlideCard, cardSize: { self.cardSize(of: $0, in: placements) }, at: at)
    }

    /// The same for a canvas just opened or synced, written only when it holds
    /// one to clean. The app's own write, never an Undo step.
    private func tidySlideBoxes() {
        guard !isReadOnly else { return }
        var tidied = layout
        tidySlideBoxes(in: &tidied, at: 0)
        tidied.settleSlideBoxes()
        guard tidied != layout else { return }
        updateLayout(undoable: false) { _, _ in }
    }

    /// A card's size as `placements` has it; a slide keeps its shape.
    private func cardSize(of ref: String, in placements: [String: KnowledgeMapLayout.Placement]) -> (w: Double, h: Double) {
        let width = placements[ref]?.w ?? cardWidth(of: ref)
        return (width, isSlideCard(ref) ? kindCardHeight(of: ref, width: width) : cardHeight(of: ref))
    }

    /// Puts slides under a slide on the canvas, small, as dropping them on it
    /// does; the slides under it already stay. Returns the region that holds
    /// them.
    func putSlides(_ refs: [String], under slide: String) -> String? {
        putSlides([(slide: slide, refs: refs)]).first ?? nil
    }

    /// The same for many slides, each with those under it, as one write: a
    /// slide may stand under one set down earlier in the list. A write reads
    /// and stores the whole canvas, and each other window on it reads it again,
    /// so one for each slide held up the app for over a second on a canvas of
    /// 3,000 cards (2026-12-29). Returns each slide's region; nil for a slide
    /// that is not on the canvas.
    func putSlides(_ steps: [(slide: String, refs: [String])]) -> [String?] {
        guard !steps.isEmpty else { return [] }
        var ids: [String?] = []
        updateLayout { row, at in
            // Only the slides a step puts down change their size.
            var sizes: [String: (w: Double, h: Double)] = [:]
            for step in steps {
                let placements = row.placements
                let size = { (ref: String) -> (w: Double, h: Double) in
                    if let known = sizes[ref] { return known }
                    let read = self.cardSize(of: ref, in: placements)
                    sizes[ref] = read
                    return read
                }
                ids.append(row.putSlides(step.refs, under: step.slide, cardSize: size, newID: Self.newRegionID, at: at))
                for ref in step.refs { sizes[ref] = nil }
            }
        }
        return ids
    }

    /// Lays out the slides in a box under a slide afresh, with the slides under
    /// them, as one edit; `collapsed` folds or opens every box in it. False when
    /// it holds more than slides, or a box in it is locked.
    func tidySlides(inBox id: String, collapsed: Bool? = nil) -> Bool {
        var done = false
        updateLayout { row, at in
            let placements = row.placements
            done = row.tidySlides(
                inBox: id, collapsed: collapsed, isSlide: { self.isSlideCard($0) },
                cardSize: { self.cardSize(of: $0, in: placements) }, at: at
            )
        }
        if done, collapsed == true { selection.removeAll { refsInRegion(id).contains($0) } }
        return done
    }

    // MARK: Undo

    /// The learner's edits, newest last, and the ones undone since, each with
    /// only what it changed (`KnowledgeMapEdit.trimmed`).
    @ObservationIgnored private var undoEdits: [KnowledgeMapEdit] = []
    @ObservationIgnored private var redoEdits: [KnowledgeMapEdit] = []
    /// The whole canvas as the newest edit left it; nil after an Undo or Redo.
    @ObservationIgnored private var layoutAfterEdit: KnowledgeMapLayout?
    private(set) var canUndo = false
    private(set) var canRedo = false
    /// How many edits Undo goes back through.
    static let undoDepth = 100
    /// Writes closer together than this are one edit: a drop and the frame it
    /// reflows, a region moved with its cards, a burst of arrow-key nudges.
    static let editBurst: TimeInterval = 0.6

    /// While a group is open, every edit after its first joins that first one:
    /// a request spoken to the Canvas is one Undo step however long its edits
    /// take to arrive (`KnowledgeMapVoice`). The group's first edit is a step
    /// of its own, never joined to one the learner made just before.
    @ObservationIgnored private var editGroup: (isOpen: Bool, hasStep: Bool) = (false, false)

    func beginEditGroup() { editGroup = (true, false) }

    /// When the newest step Undo takes back was last written: a request
    /// spoken to the Canvas offers its own Undo while it is still that step.
    var newestUndoStep: Date? { undoEdits.last?.at }

    func endEditGroup() { editGroup = (false, false) }

    /// Whether a group is open: a call nested in one (a spoken request's
    /// edits) joins it rather than opening its own.
    var isEditGroupOpen: Bool { editGroup.isOpen }

    private func remember(_ edit: KnowledgeMapEdit) {
        guard edit.changes else { return }
        defer { if editGroup.isOpen { editGroup.hasStep = true } }
        // A burst joins only edits written one straight after the other: a
        // write in between (another Mac's, or the app's own, which Undo does
        // not take back) would otherwise be folded into the step and undone
        // with it.
        let joins = editGroup.isOpen
            ? editGroup.hasStep
            : undoEdits.last.map { last in
                guard edit.at.timeIntervalSince(last.at) < Self.editBurst, let layoutAfterEdit else { return false }
                return edit.before.placements == layoutAfterEdit.placements
                    && edit.before.regions == layoutAfterEdit.regions
                    && edit.before.edges == layoutAfterEdit.edges
            } ?? false
        layoutAfterEdit = edit.after
        let own = edit.trimmed
        // A sealed edit (a Restore) is a step of its own, whatever came
        // within the burst before or after it.
        if let last = undoEdits.last, !edit.sealed, !last.sealed, joins, redoEdits.isEmpty {
            undoEdits[undoEdits.count - 1] = last.joined(with: own)
        } else {
            undoEdits.append(own)
            if undoEdits.count > Self.undoDepth { undoEdits.removeFirst(undoEdits.count - Self.undoDepth) }
        }
        redoEdits.removeAll()
        canUndo = true
        canRedo = false
    }

    /// **Restore** a named version (`KnowledgeMapVersions`): the canvas's
    /// cards, regions and arrows become the snapshot's, as one edit that Undo
    /// takes back. What the snapshot lacks is removed with tombstones, so
    /// another Mac follows; the canvas's name, Trash mark, notebook and date
    /// stay the current row's (`KnowledgeMapVersionRestore.apply`). False when
    /// the canvas already held exactly that.
    @discardableResult
    func restoreLayoutSnapshot(_ snapshot: KnowledgeMapLayout) -> Bool {
        var before = KnowledgeMapLayout()
        updateLayout(sealed: true) { layout, at in
            before = layout
            KnowledgeMapVersionRestore.apply(snapshot, to: &layout, at: at)
        }
        return KnowledgeMapEdit(before: before, after: layout, at: Date()).changes
    }

    /// Takes back the learner's last edit: each entry it changed gets its old
    /// value back, written as the newest write so every Mac takes it.
    func undo() {
        guard let edit = undoEdits.popLast() else { return }
        updateLayout(undoable: false) { layout, at in edit.restore(edit.before, into: &layout, at: at) }
        redoEdits.append(edit)
        layoutAfterEdit = nil
        canUndo = !undoEdits.isEmpty
        canRedo = true
    }

    func redo() {
        guard let edit = redoEdits.popLast() else { return }
        updateLayout(undoable: false) { layout, at in edit.restore(edit.after, into: &layout, at: at) }
        undoEdits.append(edit)
        layoutAfterEdit = nil
        canUndo = true
        canRedo = !redoEdits.isEmpty
    }

    func place(_ items: [(ref: String, x: Double, y: Double)]) {
        guard !items.isEmpty else { return }
        updateLayout { layout, at in
            for item in items { layout.place(item.ref, x: item.x, y: item.y, at: at) }
        }
        joinFrames(items.map(\.ref))
    }

    /// Sources and Docs set down inside a notebook's frame join that
    /// notebook, however they were set down: dragged, or placed by a call.
    func joinFrames(_ refs: [String]) {
        var sourcesByNotebook: [String: [String]] = [:]
        var docsByNotebook: [String: [String]] = [:]
        for item in refs {
            guard let ref = KnowledgeMap.ItemRef(item), ref.kind == .source || ref.kind == .doc,
                  let frame = regionID(containing: item),
                  let notebookID = layout.regions[frame]?.notebookID else { continue }
            if ref.kind == .source {
                sourcesByNotebook[notebookID, default: []].append(ref.id)
            } else {
                docsByNotebook[notebookID, default: []].append(ref.id)
            }
        }
        for (notebookID, ids) in sourcesByNotebook { onSourcesSetDownInFrame?(notebookID, ids) }
        for (notebookID, ids) in docsByNotebook { onDocsSetDownInFrame?(notebookID, ids) }
    }

    /// Sends cards back to the shore; their arrows go with them.
    func unplace(_ refs: [String]) {
        let placed = refs.filter { layout.placements[$0] != nil }
        guard !placed.isEmpty else { return }
        updateLayout { layout, at in
            for ref in placed { layout.unplace(ref, at: at) }
        }
        selection.removeAll { placed.contains($0) }
    }

    /// **Copy** of cards, or of a region with what is in it; nil when none of
    /// it is on the canvas. Another member's card is theirs: no other canvas of
    /// this library could draw it.
    func copied(_ refs: [String], regionID: String? = nil) -> KnowledgeMapOutside.Copied? {
        var own = layout
        own.placements = own.placements.filter { !isForeign($0.key) }
        return KnowledgeMapOutside.copying(refs, regionID: regionID, from: own, canvasID: mapID) { (self.cardWidth(of: $0), self.cardHeight(of: $0)) }
    }

    /// **Cut**: what was copied comes off the canvas, as one edit.
    func takeOff(_ copied: KnowledgeMapOutside.Copied) {
        updateLayout(sealed: true) { row, at in
            for id in copied.layout.regions.keys { row.removeRegion(id, at: at) }
            for ref in copied.layout.placements.keys { row.unplace(ref, at: at) }
        }
        selection.removeAll { copied.layout.placements[$0] != nil }
        if let id = selectedRegionID, layout.regions[id] == nil { selectedRegionID = nil }
    }

    func saveRegion(id: String, name: String, x: Double, y: Double, w: Double, h: Double, color: String, notebookID: String? = nil) {
        // A move or a resize never unfolds a region the learner folded up, nor
        // unlocks it, nor sets its layout free.
        let existing = layout.regions[id]
        updateLayout { layout, at in
            var region = KnowledgeMapLayout.Region(name: name, x: x, y: y, w: w, h: h, color: color, at: at, notebookID: notebookID, collapsed: existing?.collapsed)
            region.locked = existing?.locked
            region.layout = existing?.layout
            region.slide = existing?.slide
            region.box = existing?.box
            layout.setRegion(id, region)
        }
    }

    /// Folds a region up, or opens it again: while folded it draws as its
    /// name and count and its cards are not drawn, but they stay placed
    /// where they are, and an arrow to one waits for it. One Undo step.
    func setRegionCollapsed(_ id: String, _ collapsed: Bool) {
        guard var region = layout.regions[id], region.isCollapsed != collapsed else { return }
        region.collapsed = collapsed ? true : nil
        updateLayout { layout, at in
            region.at = at
            layout.setRegion(id, region)
        }
        if collapsed { selection.removeAll { refsInRegion(id).contains($0) } }
    }

    /// A region named exactly as one notebook is called, and linked to none,
    /// becomes that notebook's frame: the learner set the notebook down, or
    /// named the region after it. Two notebooks of one name link neither.
    func linkNotebookRegions() {
        // A region's name on someone else's canvas names none of this library's notebooks.
        guard !isSomeoneElses else { return }
        var byTitle: [String: [String]] = [:]
        for notebook in content.notebooks {
            byTitle[Self.titleKey(notebook.title), default: []].append(notebook.id)
        }
        let links = layout.regions.compactMap { id, region -> (String, String)? in
            guard region.notebookID == nil, !region.name.isEmpty,
                  let ids = byTitle[Self.titleKey(region.name)], ids.count == 1 else { return nil }
            return (id, ids[0])
        }
        guard !links.isEmpty else { return }
        updateLayout(undoable: false) { layout, at in
            for (id, notebookID) in links {
                guard var region = layout.regions[id] else { continue }
                region.notebookID = notebookID
                region.at = at
                layout.setRegion(id, region)
            }
        }
    }

    /// The unticked sources `takeUntickedOffFrames` last worked from; nil
    /// until the cards are first built on this launch.
    @ObservationIgnored private var framesUnticked: [String: Set<String>]?

    /// A source the learner unticked in a notebook (here, on another device
    /// or over MCP) leaves that notebook's frame: placed in it, it goes back
    /// off the plane, as it is not drawn there unplaced either. Works only
    /// when the ticks changed since it last ran (and once a launch, which
    /// tidies a frame laid out before this rule), so a source the learner
    /// sets down in the frame afterwards stays where they put it. The app's
    /// own write, never an Undo step.
    func takeUntickedOffFrames(_ unticked: [String: Set<String>]) {
        guard unticked != framesUnticked, !isSomeoneElses else { return }
        framesUnticked = unticked
        var off: [String] = []
        for (id, region) in layout.regions {
            guard let notebookID = region.notebookID, let left = unticked[notebookID] else { continue }
            for sourceID in left.sorted() {
                let ref = KnowledgeMap.ItemRef(kind: .source, id: sourceID).description
                if regionID(containing: ref) == id { off.append(ref) }
            }
        }
        guard !off.isEmpty else { return }
        updateLayout(undoable: false) { layout, at in
            for ref in off { layout.unplace(ref, at: at) }
        }
        selection.removeAll { off.contains($0) }
    }

    /// The notebook a region is the frame of, when it still exists.
    func notebook(ofRegion id: String) -> KnowledgeMapNotebook? {
        guard let notebookID = layout.regions[id]?.notebookID else { return nil }
        return content.notebooks.first { $0.id == notebookID }
    }

    nonisolated static func titleKey(_ title: String) -> String {
        title.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    func renameRegion(_ id: String, to name: String) {
        guard var region = layout.regions[id] else { return }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard region.name != trimmed else { return }
        region.name = trimmed
        updateLayout { layout, at in
            region.at = at
            layout.setRegion(id, region)
        }
    }

    func recolorRegion(_ id: String, to color: String) {
        guard var region = layout.regions[id], region.color != color else { return }
        region.color = color
        updateLayout { layout, at in
            region.at = at
            layout.setRegion(id, region)
        }
    }

    func deleteRegion(_ id: String) {
        updateLayout { layout, at in layout.removeRegion(id, at: at) }
        if selectedRegionID == id { selectedRegionID = nil }
    }

    /// Draws an arrow between two ends: placed cards, or regions
    /// (`region:<regionID>`). A card off the map has nowhere for an arrow to
    /// start, so a card end must be placed. The arrow already drawn between
    /// the two is returned and left as it is.
    @discardableResult
    func addEdge(from: String, to: String) -> String? {
        if let existing = layout.edges.first(where: { $0.value.from == from && $0.value.to == to })?.key {
            return existing
        }
        return addEdge(from: from, to: to, label: "", tree: false)
    }

    func relabelEdge(_ id: String, to label: String) {
        guard var edge = layout.edges[id] else { return }
        let trimmed = label.trimmingCharacters(in: .whitespacesAndNewlines)
        guard edge.label != trimmed else { return }
        edge.label = trimmed
        updateLayout { layout, at in
            edge.at = at
            layout.setEdge(id, edge)
        }
    }

    func deleteEdge(_ id: String) {
        updateLayout { layout, at in layout.removeEdge(id, at: at) }
        if selectedEdgeID == id { selectedEdgeID = nil }
    }

    // MARK: Arranging on the learner's word

    // What the learner asks a chat or an assistant to do on the plane
    // (MCPTools+KnowledgeMap.swift): each is one write of theirs, an Undo step like
    // a drag. Cards already placed elsewhere move.

    private typealias Spot = KnowledgeMapArranging.Spot
    typealias Rect = KnowledgeMapArranging.Rect

    private func rect(of region: KnowledgeMapLayout.Region) -> Rect {
        Rect(x: region.x, y: region.y, w: region.w, h: region.h)
    }

    /// A card's height on the plane, as the renderer draws it: a folded card's
    /// title line, else the learner's own (`Placement.h`), else the kind's
    /// natural one (`naturalCardHeight(of:)`). The learner's own height holds
    /// the card's annotation too.
    func cardHeight(of ref: String) -> Double {
        if let placement = layout.placements[ref] {
            if placement.isFolded { return KnowledgeMap.foldedCardHeight }
            // A height written before the floor was the renderer's is drawn at it.
            // A slide keeps its shape at any width, whatever height it was given.
            if let height = placement.h, !isSlideCard(ref) { return max(KnowledgeMap.smallestCardHeight, height) }
        }
        return naturalCardHeight(of: ref)
    }

    /// A card's width on the plane: the learner's own (`Placement.w`), else a
    /// mind-map node's (`isMindMapNode`), else the usual 240.
    func cardWidth(of ref: String) -> Double {
        if let width = layout.placements[ref]?.w { return width }
        return mindMapNodeSize(of: ref)?.w ?? KnowledgeMap.cardWidth
    }

    /// The height a card has before the learner sizes it: a clip is as tall as
    /// its picture, a page as tall as the page, a picture as tall as its
    /// shape, a paper shown as its page (`Placement.page`, its PDF read) as
    /// tall as the page at the card's width over the foot naming it, a
    /// mind-map node as tall as its words, every other card the one size;
    /// and, for any card but an Idea, the room for its annotation under that.
    func naturalCardHeight(of ref: String) -> Double {
        if ref.hasPrefix("idea:") { return mindMapNodeSize(of: ref)?.h ?? measuredIdeaHeights[ref] ?? KnowledgeMap.cardHeight }
        let width = cardWidth(of: ref)
        return kindCardHeight(of: ref, width: width) + KnowledgeMap.annotationHeight(layout.placements[ref]?.annotation, width: width)
    }

    /// Whether `ref` is a site's slide (`KnowledgeMapFigureCard.isSlide`).
    func isSlideCard(_ ref: String) -> Bool {
        figureCards[ref]?.isSlide(aspect: figureAspects[ref].flatMap { $0 > 0 ? $0 : nil }) ?? false
    }

    /// What kind of card `ref` is makes it: the height of its picture, its page
    /// or its page face, else the one size.
    func kindCardHeight(of ref: String, width: Double) -> Double {
        // Another member's card is as tall as they wrote it; a figure's shape came with it.
        if foreignRefs.contains(ref), figureCards[ref] == nil, let node = nodesByRef[ref] {
            if layout.placements[ref]?.page != nil, node.pages ?? 0 > 0 { return KnowledgeMap.pageFaceHeight(aspect: node.aspect, width: width) }
            return node.h ?? KnowledgeMap.cardHeight
        }
        if ref.hasPrefix("page:") {
            return KnowledgeMap.pageHeight(aspect: pageAspects[ref].flatMap { $0 > 0 ? $0 : nil })
        }
        if ref.hasPrefix("picture:") {
            return KnowledgeMap.pictureHeight(aspect: pictureAspects[ref].flatMap { $0 > 0 ? $0 : nil })
        }
        if ref.hasPrefix("figure:") || ref.hasPrefix("slide:") {
            let aspect = figureAspects[ref].flatMap { $0 > 0 ? $0 : nil }
            let isSlide = isSlideCard(ref)
            return KnowledgeMap.figureHeight(aspect: aspect, isSlide: isSlide) * (isSlide ? width / KnowledgeMap.cardWidth : 1)
        }
        if let item = KnowledgeMap.ItemRef(ref), item.kind == .source,
           layout.placements[ref]?.page != nil, let face = pageFaces[item.id], face.pageCount > 0 {
            return KnowledgeMap.pageFaceHeight(aspect: face.aspect, width: width)
        }
        guard let item = KnowledgeMap.ItemRef(ref), item.kind == .clip, let clip = clips[item.id] else {
            return KnowledgeMap.cardHeight
        }
        if ReaderClip.isPassage(clip) { return KnowledgeMap.passageHeight }
        return KnowledgeMap.clipHeight(aspect: ReaderClip.aspect(of: clip), captioned: clipCaptions[clip.id] != nil)
    }

    /// The placed cards, but for `moving`, each as large as it is drawn.
    private func placedCards(excluding moving: Set<String>) -> [Rect] {
        layout.placements.filter { !moving.contains($0.key) }.map {
            Rect(x: $0.value.x, y: $0.value.y, w: cardWidth(of: $0.key), h: cardHeight(of: $0.key))
        }
    }

    /// What the plane holds, but for `moving`: the placed cards and the regions.
    func occupied(excluding moving: Set<String>) -> [Rect] {
        placedCards(excluding: moving) + layout.regions.values.map(rect(of:))
    }

    /// Where something set down "here" goes: the middle of what the learner
    /// is looking at, or right of everything when the Canvas has not been
    /// shown on this run.
    func arrivalCenter() -> KnowledgeMapArranging.Spot {
        if viewport.span.w > 0 { return Spot(x: viewport.center.x, y: viewport.center.y) }
        let all = occupied(excluding: [])
        guard let right = all.map({ $0.x + $0.w }).max(), let top = all.map(\.y).min() else { return Spot(x: 0, y: 0) }
        return Spot(x: right + 800, y: top + 300)
    }

    /// The card a ref is on the plane as: its top left.
    func spot(of ref: String) -> KnowledgeMapArranging.Spot? {
        layout.placements[ref].map { Spot(x: $0.x, y: $0.y) }
    }

    /// Sets `refs` down in region `id`, in free cells of its grid; the region
    /// grows to hold them. False when there is no such region.
    ///
    /// `style` is the look the cards take on (their size, fold, colour and
    /// page) and `annotations` the words under some of them (by ref), written
    /// with them in the same edit; the cells are laid out for the size they
    /// will have.
    @discardableResult
    func place(_ refs: [String], inRegion id: String, style: KnowledgeMapCardStyle? = nil, annotations: [String: String] = [:]) -> Bool {
        guard var region = layout.regions[id] else { return false }
        guard !refs.isEmpty else { return true }
        let sizes = sizes(of: refs, style: style, annotations: annotations)
        let laid = KnowledgeMapArranging.spots(
            heights: sizes.heights, widths: sizes.widths, in: rect(of: region), taken: placedCards(excluding: Set(refs))
        )
        updateLayout(pagesForPapers: style?.page != 0) { layout, at in
            for (ref, spot) in zip(refs, laid.spots) { layout.place(ref, x: spot.x, y: spot.y, at: at) }
            apply(style, annotations: annotations, to: refs, in: &layout, at: at)
            if laid.height > region.h {
                region.h = laid.height.rounded(.up)
                region.at = at
                layout.setRegion(id, region)
            }
        }
        joinFrames(refs)
        return true
    }

    /// Sets `refs` down as one block in free space as near `center` as it
    /// can be, with a region around them when `regionName` is given (linked
    /// to `notebookID` as its frame). Returns the new region's id.
    @discardableResult
    func placeBlock(
        _ refs: [String],
        near center: KnowledgeMapArranging.Spot,
        regionName: String? = nil,
        notebookID: String? = nil,
        color: String? = nil,
        style: KnowledgeMapCardStyle? = nil,
        locked: Bool = false,
        annotations: [String: String] = [:]
    ) -> String? {
        let moving = Set(refs)
        let sizes = sizes(of: refs, style: style, annotations: annotations)
        let size = refs.isEmpty
            ? KnowledgeMapArranging.emptyRegionSize
            : { let f = KnowledgeMapArranging.block(heights: sizes.heights, widths: sizes.widths, origin: Spot(x: 0, y: 0)).frame; return (w: f.w, h: f.h) }()
        let origin = KnowledgeMapArranging.freeOrigin(size: size, near: center, occupied: occupied(excluding: moving))
        let laid = KnowledgeMapArranging.block(
            heights: sizes.heights, widths: sizes.widths,
            origin: Spot(x: origin.x + KnowledgeMapArranging.insetX, y: origin.y + KnowledgeMapArranging.insetY)
        )
        let frame = refs.isEmpty ? Rect(x: origin.x, y: origin.y, w: size.w, h: size.h) : laid.frame
        let id = regionName.map { _ in Self.newRegionID() }
        let tint = color ?? nextRegionColor()
        updateLayout(pagesForPapers: style?.page != 0) { layout, at in
            for (ref, spot) in zip(refs, laid.spots) { layout.place(ref, x: spot.x, y: spot.y, at: at) }
            apply(style, annotations: annotations, to: refs, in: &layout, at: at)
            if let id, let regionName {
                layout.setRegion(id, .init(
                    name: regionName,
                    x: frame.x, y: frame.y, w: frame.w, h: frame.h,
                    color: tint,
                    at: at,
                    notebookID: notebookID,
                    locked: locked ? true : nil
                ))
            }
        }
        joinFrames(refs)
        return id
    }

    /// Each card's height and width as it will be drawn once set down with
    /// `style` and `annotations`: the style's own where it names one, else
    /// the card's now, or (a card not placed yet) what it will be given: a
    /// paper's page when it is set down showing one, a note's room under it.
    private func sizes(of refs: [String], style: KnowledgeMapCardStyle?, annotations: [String: String]) -> (heights: [Double], widths: [Double]?) {
        let widths: [Double]? = (style?.w == nil && !refs.contains { layout.placements[$0]?.w != nil }) ? nil : refs.map { ref in
            style?.w.map { min(max($0, KnowledgeMap.cardWidthRange.lowerBound), KnowledgeMap.cardWidthRange.upperBound) } ?? cardWidth(of: ref)
        }
        let heights = refs.enumerated().map { index, ref in
            heightWhenSetDown(ref, width: widths?[index] ?? KnowledgeMap.cardWidth, style: style, annotation: annotations[ref])
        }
        return (heights, widths)
    }

    /// Writes `style` and `annotations` onto the placements of `refs`.
    private func apply(_ style: KnowledgeMapCardStyle?, annotations: [String: String] = [:], to refs: [String], in row: inout KnowledgeMapLayout, at: Double) {
        guard style?.isEmpty == false || !annotations.isEmpty else { return }
        for ref in refs {
            guard var placement = row.placements[ref] else { continue }
            var edit = style?.edit(for: ref) ?? KnowledgeMapPlacementStyle(ref: ref)
            if let words = annotations[ref] { edit.annotation = .set(words) }
            guard !edit.isKeep else { continue }
            placement = placement.styled(by: edit)
            placement.at = at
            row.setPlacement(ref, placement)
        }
    }

    /// Draws a region around cards already placed, moving none of them.
    func makeRegion(around refs: [String], name: String, notebookID: String? = nil, color: String? = nil, locked: Bool = false) -> String? {
        let rects = refs.compactMap { ref in layout.placements[ref].map { Rect(x: $0.x, y: $0.y, w: cardWidth(of: ref), h: cardHeight(of: ref)) } }
        guard rects.count == refs.count, let first = rects.first else { return nil }
        let bounds = rects.dropFirst().reduce(first) { $0.union($1) }
        let id = Self.newRegionID()
        let tint = color ?? nextRegionColor()
        updateLayout { layout, at in
            layout.setRegion(id, .init(
                name: name,
                x: bounds.x - KnowledgeMapArranging.insetX, y: bounds.y - KnowledgeMapArranging.insetY,
                w: bounds.w + KnowledgeMapArranging.insetX * 2, h: bounds.h + KnowledgeMapArranging.insetY + KnowledgeMapArranging.insetX,
                color: tint,
                at: at,
                notebookID: notebookID,
                locked: locked ? true : nil
            ))
        }
        return id
    }

    /// Sets the pages of a PDF source down as one row, left to right, in a
    /// region named for the paper, as near `center` (the middle of the view
    /// by default) as free space allows. A page already on the canvas stays
    /// where it is. `aspects` is each page's width over its height, so every
    /// card is as tall as its page. Returns the region and the cards set
    /// down, or nil when every page was on the canvas already.
    @discardableResult
    func layOutPages(
        sourceID: String,
        pages: [Int],
        aspects: [Int: Double],
        regionName: String,
        near center: KnowledgeMapArranging.Spot? = nil,
        color: String? = nil,
        collapsed: Bool = false
    ) -> (regionID: String, refs: [String])? {
        let fresh = pages.filter { layout.placements[KnowledgeMap.pageRef(sourceID: sourceID, page: $0)] == nil }
        guard !fresh.isEmpty else { return nil }
        let refs = fresh.map { KnowledgeMap.pageRef(sourceID: sourceID, page: $0) }
        for (page, ref) in zip(fresh, refs) { pageAspects[ref] = aspects[page] ?? pageAspects[ref] ?? 0 }
        return layOutRow(refs, regionName: regionName, near: center, color: color, collapsed: collapsed)
    }

    /// Sets cards down as one row, left to right, in a region named
    /// `regionName`, as near `center` as free space allows: a paper's pages,
    /// or its figures ("Figures only"). A card on the canvas already stays
    /// where it is. Returns the region and the cards set down, or nil when
    /// every card was on the canvas already.
    @discardableResult
    func layOutRow(
        _ wanted: [String],
        regionName: String,
        near center: KnowledgeMapArranging.Spot? = nil,
        color: String? = nil,
        collapsed: Bool = false
    ) -> (regionID: String, refs: [String])? {
        let refs = wanted.filter { layout.placements[$0] == nil }
        guard !refs.isEmpty else { return nil }
        let heights = refs.map(cardHeight(of:))
        let size = KnowledgeMapArranging.row(heights: heights, origin: Spot(x: 0, y: 0)).frame
        // The row starts at the left of what the learner is looking at when it
        // is wider than the view (so page 1 is in view and the rest runs off
        // to the right), and is centred when it fits.
        let middle = center ?? arrivalCenter()
        let halfView = viewport.span.w > 0 ? viewport.span.w / 2 - 80 : size.w / 2
        let left = (middle.x - min(size.w / 2, halfView)).rounded()
        let origin = KnowledgeMapArranging.freeRowOrigin(
            size: (size.w, size.h), left: left, top: (middle.y - size.h / 2).rounded(), occupied: occupied(excluding: Set(refs))
        )
        let laid = KnowledgeMapArranging.row(
            heights: heights,
            origin: Spot(x: origin.x + KnowledgeMapArranging.insetX, y: origin.y + KnowledgeMapArranging.insetY)
        )
        let id = Self.newRegionID()
        let tint = color ?? nextRegionColor()
        updateLayout { layout, at in
            for (ref, spot) in zip(refs, laid.spots) { layout.place(ref, x: spot.x, y: spot.y, at: at) }
            layout.setRegion(id, .init(
                name: regionName,
                x: laid.frame.x, y: laid.frame.y, w: laid.frame.w, h: laid.frame.h,
                color: tint,
                at: at,
                collapsed: collapsed ? true : nil
            ))
        }
        return (id, refs)
    }

    /// Lays a talk out as a storyboard (Lay Out the Talk): each slide of
    /// `talk`, in order, with the papers it cites hung under it and an arrow
    /// from the slide to each, in one region named `regionName` where there is
    /// room near `center`. One Undo step. Each card is laid out at the height
    /// it will be drawn at (`heightWhenSetDown`: a paper whose PDF is here
    /// shows its first page).
    ///
    /// Laid out again (once more of the papers are in the library), the
    /// slides on the canvas keep their spots and a paper new to the canvas
    /// hangs at the foot of its slide's column; when the column then runs into
    /// the next row of slides, everything of the storyboard from that row down
    /// moves down to make room, and the region grows to hold it. A paper
    /// already on the canvas keeps its spot and still gets its arrows; a paper
    /// cited by several slides hangs under the first and gets an arrow from
    /// each. Nil when there was nothing to set down or join.
    func layOutStoryboard(
        _ talk: [(slide: String, papers: [String])],
        regionName: String,
        near center: KnowledgeMapArranging.Spot? = nil,
        color: String? = nil
    ) -> (regionID: String?, slides: [String], papers: [String])? {
        let gap = KnowledgeMapArranging.gap
        let fresh = talk.filter { layout.placements[$0.slide] == nil }
        let standing = talk.filter { layout.placements[$0.slide] != nil }
        // Each paper hangs once, under the first slide that cites it.
        var hanging = Set<String>()
        func hangable(_ papers: [String]) -> [String] {
            papers.filter { paper in
                guard layout.placements[paper] == nil, nodesByRef[paper] != nil, !hanging.contains(paper) else { return false }
                hanging.insert(paper)
                return true
            }
        }
        let hung = fresh.map { hangable($0.papers) }
        let underStanding = standing.map { hangable($0.papers) }
        func height(_ ref: String) -> Double {
            layout.placements[ref] == nil ? heightWhenSetDown(ref) : cardHeight(of: ref)
        }

        // Papers under slides on the canvas already: at the foot of the slide's
        // column, the rows under it pushed down when the column runs into them.
        var spots = layout.placements.mapValues { Spot(x: $0.x, y: $0.y) }
        var later: [String] = []
        var moved = Set<String>()
        // The regions the work touches, with the cards each must hold.
        var holds: [String: Set<String>] = [:]
        let talkSlides = standing.map(\.slide)
        for (entry, papers) in zip(standing, underStanding) where !papers.isEmpty {
            guard let slide = spots[entry.slide], layout.placements[entry.slide] != nil else { continue }
            let regionID = self.regionID(containing: entry.slide)
            if let regionID, holds[regionID] == nil { holds[regionID] = Set(refsInRegion(regionID)) }
            let nextTop = talkSlides.compactMap { spots[$0]?.y }.filter { $0 > slide.y + 1 }.min()
            // The column's foot: down the cards stacked straight under the slide,
            // one gap apart (the next row of slides sits three gaps down).
            var y = slide.y + height(entry.slide) + gap
            while let below = spots.first(where: { ref, spot in
                ref != entry.slide && abs(spot.x - slide.x) < 1 && spot.y >= y - gap - 1 && spot.y <= y + 1
                    && (nextTop.map { spot.y < $0 - 1 } ?? true)
            }) {
                y = below.value.y + height(below.key) + gap
            }
            // Not told the talk's other slides, the next row is the first card further down this column.
            let rowBelow = nextTop ?? spots.filter { ref, spot in
                ref != entry.slide && abs(spot.x - slide.x) < 1 && spot.y >= y - gap - 1
            }.map(\.value.y).min()
            for paper in papers {
                spots[paper] = Spot(x: slide.x, y: y)
                later.append(paper)
                if let regionID { holds[regionID, default: []].insert(paper) }
                y += height(paper) + gap
            }
            let foot = y - gap
            // A locked region's cards stay put.
            let pushes = regionID.map { layout.regions[$0]?.isLocked != true } ?? true
            if pushes, let nextTop = rowBelow, foot + gap * 3 > nextTop {
                let delta = foot + gap * 3 - nextTop
                let below: [String] = spots.compactMap { ref, spot in
                    guard spot.y >= nextTop - 1, !later.contains(ref) else { return nil }
                    if let regionID { return holds[regionID]?.contains(ref) == true ? ref : nil }
                    let left = talkSlides.compactMap { spots[$0]?.x }.min() ?? slide.x
                    let right = (talkSlides.compactMap { spots[$0]?.x }.max() ?? slide.x) + KnowledgeMap.cardWidth
                    return spot.x >= left - 1 && spot.x <= right ? ref : nil
                }
                for ref in below {
                    spots[ref]?.y += delta
                    moved.insert(ref)
                }
            }
        }

        // Every arrow a slide gives, to the papers placed now and those on the canvas already.
        let joins: [(String, String)] = talk.flatMap { entry in
            entry.papers.filter { layout.placements[$0] != nil || hanging.contains($0) }.map { (entry.slide, $0) }
        }
        let newJoins = joins.filter { join in !layout.edges.values.contains { $0.from == join.0 && $0.to == join.1 } }
        guard !fresh.isEmpty || !later.isEmpty || !newJoins.isEmpty else { return nil }

        var board: (slides: [Spot], hung: [[Spot]], frame: Rect)?
        if !fresh.isEmpty {
            let slideHeights = fresh.map { height($0.slide) }
            let hungHeights = hung.map { $0.map(height) }
            let size = KnowledgeMapArranging.storyboard(slideHeights: slideHeights, hung: hungHeights, origin: Spot(x: 0, y: 0)).frame
            let middle = center ?? arrivalCenter()
            let shifted = later + moved.sorted()
            let origin = KnowledgeMapArranging.freeRowOrigin(
                size: (size.w, size.h),
                left: (middle.x - size.w / 2).rounded(),
                top: (middle.y - min(size.h, viewport.span.h > 0 ? viewport.span.h - 160 : size.h) / 2).rounded(),
                occupied: occupied(excluding: Set(shifted)) + shifted.compactMap { ref in
                    spots[ref].map { Rect(x: $0.x, y: $0.y, w: cardWidth(of: ref), h: height(ref)) }
                }
            )
            board = KnowledgeMapArranging.storyboard(
                slideHeights: slideHeights,
                hung: hungHeights,
                origin: Spot(x: origin.x + KnowledgeMapArranging.insetX, y: origin.y + KnowledgeMapArranging.insetY)
            )
        }
        // Each touched region's foot, from where its cards end up.
        var feet: [String: Double] = [:]
        for (regionID, refs) in holds {
            let bottom = refs.compactMap { ref in spots[ref].map { $0.y + height(ref) } }.max() ?? 0
            feet[regionID] = bottom + KnowledgeMapArranging.insetX
        }
        let id = board == nil ? nil : Self.newRegionID()
        let tint = color ?? nextRegionColor()
        updateLayout { layout, at in
            if let board, let id {
                for (entry, spot) in zip(fresh, board.slides) { layout.place(entry.slide, x: spot.x, y: spot.y, at: at) }
                for (papers, spots) in zip(hung, board.hung) {
                    for (paper, spot) in zip(papers, spots) { layout.place(paper, x: spot.x, y: spot.y, at: at) }
                }
                layout.setRegion(id, .init(
                    name: regionName,
                    x: board.frame.x, y: board.frame.y, w: board.frame.w, h: board.frame.h,
                    color: tint,
                    at: at
                ))
            }
            for ref in later + moved.sorted() {
                guard let spot = spots[ref] else { continue }
                layout.place(ref, x: spot.x, y: spot.y, at: at)
            }
            for (from, to) in newJoins {
                layout.setEdge("e" + UUID().uuidString.prefix(8).lowercased(), .init(from: from, to: to, label: "", at: at))
            }
            for (regionID, foot) in feet {
                guard var region = layout.regions[regionID], !region.isLocked, foot > region.y + region.h else { continue }
                region.h = foot - region.y
                region.at = at
                layout.setRegion(regionID, region)
            }
        }
        return (id, fresh.map(\.slide), hung.flatMap { $0 } + later)
    }

    /// The cards a region carries when it moves: those whose middle its
    /// frame holds, as the renderer's move takes them.
    func refsInRegion(_ id: String) -> [String] {
        let standing = self.standing
        return layout.placements.keys.filter { standing.region(id, holds: $0) }.sorted()
    }

    /// The point of a placed card a region holds it by: its middle. A card
    /// the learner sized or folded is held by the middle of that size; every
    /// other card by the usual 240 by 120, as the renderer reads it.
    nonisolated static func regionMiddle(of placement: KnowledgeMapLayout.Placement) -> (x: Double, y: Double) {
        let width = placement.w ?? KnowledgeMap.cardWidth
        let height = placement.isFolded
            ? KnowledgeMap.foldedCardHeight
            : (placement.h.map { max(KnowledgeMap.smallestCardHeight, $0) } ?? KnowledgeMap.cardHeight)
        return (placement.x + width / 2, placement.y + height / 2)
    }

    /// Moves, resizes, recolours, renames or (un)links a region in one write;
    /// a move carries its cards. Nil leaves that part as it is.
    func editRegion(
        _ id: String,
        name: String? = nil,
        color: String? = nil,
        origin: KnowledgeMapArranging.Spot? = nil,
        size: (w: Double, h: Double)? = nil,
        notebookID: String?? = nil,
        collapsed: Bool? = nil
    ) {
        guard var region = layout.regions[id] else { return }
        let carried = origin == nil ? [] : refsInRegion(id)
        // The boxes under the slides it carries, and the regions in those, go with them.
        let inner = origin == nil ? [] : layout.regionIDsInside(id)
        let dx = origin.map { $0.x - region.x } ?? 0, dy = origin.map { $0.y - region.y } ?? 0
        if let name { region.name = name.trimmingCharacters(in: .whitespacesAndNewlines) }
        if let color { region.color = color }
        if let origin { region.x = origin.x; region.y = origin.y }
        if let size { region.w = max(size.w, KnowledgeMap.cardWidth + 40); region.h = max(size.h, KnowledgeMap.cardHeight + 40) }
        if let notebookID { region.notebookID = notebookID }
        if let collapsed { region.collapsed = collapsed ? true : nil }
        updateLayout { layout, at in
            for ref in carried {
                guard let spot = layout.placements[ref] else { continue }
                layout.place(ref, x: spot.x + dx, y: spot.y + dy, at: at)
            }
            for key in inner {
                guard var moved = layout.regions[key] else { continue }
                moved.x += dx
                moved.y += dy
                moved.at = at
                layout.setRegion(key, moved)
            }
            region.at = at
            layout.setRegion(id, region)
        }
    }

    /// Deletes a region; with `takingCardsOff` everything inside it goes too,
    /// in the same write: its cards leave the plane and the regions drawn
    /// inside it go. One Undo brings the lot back.
    func deleteRegion(_ id: String, takingCardsOff: Bool) {
        let cards = takingCardsOff ? refsInRegion(id) : []
        let inner = takingCardsOff ? layout.regionIDsInside(id) : []
        updateLayout { layout, at in
            for ref in cards { layout.unplace(ref, at: at) }
            for region in inner { layout.removeRegion(region, at: at) }
            layout.removeRegion(id, at: at)
        }
        if let selected = selectedRegionID, selected == id || inner.contains(selected) { selectedRegionID = nil }
        selection.removeAll { cards.contains($0) }
    }

    static func newRegionID() -> String {
        "r" + UUID().uuidString.prefix(8).lowercased()
    }

    /// The tint the renderer gives the next region it draws.
    func nextRegionColor() -> String {
        Self.regionColors[layout.regions.count % Self.regionColors.count]
    }

    // MARK: Renderer commands

    /// The window a command goes to when its sender names none: the window
    /// the learner works in (set by the app, `wireCanvasModel`).
    @ObservationIgnored var activeWindowID: () -> UUID? = { nil }
    /// The windows whose panes show this canvas now.
    @ObservationIgnored var showingWindowIDs: Set<UUID> = []

    func send(_ action: KnowledgeMapCommand.Action, in windowID: UUID? = nil) {
        if let onCommand { return onCommand(action) }
        commands.append(KnowledgeMapCommand(action: action, windowID: windowID ?? activeWindowID()))
    }

    /// A pane takes the queued commands it runs: those meant for its window,
    /// those meant for none, and those meant for a window that shows no
    /// canvas (the first pane to look runs them).
    func takeCommands(for windowID: UUID?) -> [KnowledgeMapCommand] {
        let taken = commands.filter { command in
            guard let target = command.windowID else { return true }
            return target == windowID || !showingWindowIDs.contains(target)
        }
        guard !taken.isEmpty else { return [] }
        let ids = Set(taken.map(\.id))
        commands.removeAll { ids.contains($0.id) }
        return taken
    }

    // MARK: Lenses

    enum LensError: LocalizedError, Equatable {
        case empty
        case noKnownItems

        var errorDescription: String? {
            switch self {
            case .empty: return "The lens names no cards."
            case .noKnownItems: return "None of the lens's cards are in the library on the canvas."
            }
        }
    }

    /// Lays the lens out around what the learner is looking at and shows it.
    /// Returns the lens shown; throws when it would show nothing.
    @discardableResult
    func apply(_ request: KnowledgeMapLensRequest) throws -> KnowledgeMapLens {
        guard !request.items.isEmpty else { throw LensError.empty }
        // Before the renderer has reported a view (the Map never shown on this
        // run), the lens lands left of the shore rather than on top of it.
        let center = viewport.span.w > 0 ? viewport.center : (x: -4000.0, y: 0.0)
        let laid = KnowledgeMapLens.laidOut(
            request, center: center, height: { self.cardHeight(of: $0.description) },
            known: { nodesByRef[$0.description] != nil }
        )
        guard !laid.positions.isEmpty else { throw LensError.noKnownItems }
        clearProposals() // A lens and proposals never show together.
        lens = laid
        lensRevision &+= 1
        return laid
    }

    func clearLens() {
        guard lens != nil else { return }
        lens = nil
        lensRevision &+= 1
    }

    /// The learner keeps the lens: its spots become their placements and its
    /// groups their regions, and their own map shows again with them in it.
    func keepLens() {
        guard let lens else { return }
        updateLayout { layout, at in
            for (ref, spot) in lens.positions {
                layout.place(ref, x: spot.x, y: spot.y, at: at)
            }
            for (index, frame) in lens.frames.enumerated() {
                let id = "r" + UUID().uuidString.prefix(8).lowercased()
                layout.setRegion(id, .init(
                    name: frame.label,
                    x: frame.x, y: frame.y, w: frame.w, h: frame.h,
                    color: Self.regionColors[index % Self.regionColors.count],
                    at: at
                ))
            }
        }
        self.lens = nil
        lensRevision &+= 1
    }

    // MARK: What is on the plane

    /// How many cards the learner has placed that the library still holds.
    var placedCount: Int {
        layout.placements.keys.reduce(0) { $0 + (nodesByRef[$1] != nil ? 1 : 0) }
    }

    /// The open Ideas not on the map yet, newest first: the add box's Recent
    /// ideas, and what the canvas's voice may name.
    var unplacedIdeaRefs: [String] {
        content.nodes.filter { $0.kind == "idea" && layout.placements[$0.ref] == nil }.map(\.ref)
    }

    /// An Idea's evidence: the sources and Docs linked to it.
    func evidence(of ideaRef: String) -> [String] {
        content.links.filter { $0.kind == "idea" && $0.a == ideaRef }.map(\.b)
    }

    /// The renderer's region tints, offered in the region inspector.
    static let regionColors = ["#7F77DD", "#1D9E75", "#D85A30", "#D4537E", "#BA7517", "#378ADD", "#639922", "#888780"]

    /// The cards the page can draw now: the placed ones, those a lens brings
    /// in, the paper a placed clip or page is from, and a placed Idea's evidence.
    var drawnRefs: Set<String> {
        let placed = Set(layout.placements.keys)
        var refs = placed
        if let lens { refs.formUnion(lens.positions.keys) }
        refs.formUnion(placed.compactMap { nodesByRef[$0]?.src })
        for link in content.links where link.kind == "idea" && placed.contains(link.a) { refs.insert(link.b) }
        return refs
    }

    // MARK: Cards kept for the next launch

    /// Reads of the library for this canvas begun, and the newest one built:
    /// a slow read that ends after a later one never takes its cards away.
    @ObservationIgnored private(set) var contentReadsBegun = 0
    @ObservationIgnored private var newestContentRead = 0
    @ObservationIgnored private let contentReads = ReadsInTurn()

    /// Runs `read`, one at a time (`ReadsInTurn`). Reads that overlapped held
    /// up the app and each other: a deck saved slide by slide began one for
    /// each slide.
    func readContent(_ read: @escaping @MainActor () async -> Void) async {
        await contentReads.run(read)
    }

    /// How long a read that nobody waits for leaves the app alone first:
    /// twice what the last one took, at most three seconds, counted from its
    /// end. A run of saves is then read a few times and not once for each.
    var contentReadRest: TimeInterval { contentReads.rest(times: 2, atMost: 3) }

    func beginContentRead() -> Int {
        contentReadsBegun += 1
        return contentReadsBegun
    }

    /// Whether the read `turn` may still build the cards.
    func finishContentRead(_ turn: Int) -> Bool {
        guard turn > newestContentRead else { return false }
        newestContentRead = turn
        return true
    }

    /// The cards shown until the library is read; nil once it is.
    @ObservationIgnored private(set) var keptCards: KnowledgeMapKeptCards?
    /// What was last written for the next launch, whether the cards may have
    /// changed since, and the task that writes them.
    @ObservationIgnored var cardsLastKept: KnowledgeMapKeptCards?
    @ObservationIgnored var cardsMayDiffer = false
    @ObservationIgnored var keepingCards: Task<Void, Never>?

    /// Shows the cards this canvas had when the app was last open, until the
    /// library's own are here. Nothing once a card has been read.
    func showKeptCards(_ kept: KnowledgeMapKeptCards) {
        guard content.nodes.isEmpty else { return }
        keptCards = kept
        figureCards = Dictionary(kept.figures.map { ($0.ref, $0) }, uniquingKeysWith: { first, _ in first })
        figureAspects.merge(kept.aspects) { known, _ in known }
        let nodes = kept.filling([], placed: Set(layout.placements.keys))
        content = KnowledgeMapContent(nodes: nodes, links: [], partial: true)
        nodesByRef = Dictionary(nodes.map { ($0.ref, $0) }, uniquingKeysWith: { first, _ in first })
        contentRevision &+= 1
    }

    /// Whether the canvas has cards that are still to come: the library is
    /// being read and most of what is placed is not here, so the page shows
    /// nothing yet (`awaitingCards` in the page).
    var awaitsCards: Bool {
        content.partial == true && (layout.placements.count - placedCount) * 10 > layout.placements.count
    }

    /// The placed cards as they are now, to keep; nil until the library is read.
    var cardsToKeep: KnowledgeMapKeptCards? {
        guard keptCards == nil, content.partial != true, contentRevision > 0 else { return nil }
        let refs = layout.placements.keys.sorted()
        return KnowledgeMapKeptCards(
            nodes: refs.compactMap { nodesByRef[$0] },
            figures: refs.compactMap { figureCards[$0] },
            aspects: figureAspects.filter { layout.placements[$0.key] != nil }
        )
    }

    // MARK: Content

    /// Rebuilds the cards from the library on this Mac: every active source,
    /// every Doc and other thing a notebook made, and every open Idea, with
    /// what each card says at each zoom level, and
    /// the computed relations the renderer draws from a focused card.
    func rebuildContent(
        articles: [StudioArticle],
        ideas: [IdeaRecord],
        notebooks: [LearningGoalRecord],
        chats: [ReviewSessionRecord],
        artifacts: [ArtifactRecord],
        firstHighlights: [String: String],
        groupTitles: [String: String] = [:],
        unticked: [String: Set<String>] = [:],
        clips: [SourceHighlight] = [],
        passagePages: [String: Int] = [:],
        pages: [KnowledgeMapPageCard] = [],
        captions: [String: String] = [:],
        canvases: [KnowledgeMapCanvas] = [],
        pictures: [KnowledgeMapPictureCard] = [],
        figures: [KnowledgeMapFigureCard] = [],
        libraryIsRead: Bool = true
    ) {
        let library = KnowledgeMapLibrary(
            articles: articles, ideas: ideas, notebooks: notebooks, chats: chats, artifacts: artifacts,
            firstHighlights: firstHighlights, groupTitles: groupTitles, unticked: unticked, clips: clips,
            passagePages: passagePages, pages: pages, captions: captions, canvases: canvases,
            pictures: pictures, figures: figures, libraryIsRead: libraryIsRead
        )
        let papers = Set(articles.lazy.filter { $0.sourceType == .paper && self.pageFaceDefault?($0.id) == true }.map(\.id))
        show(KnowledgeMapBuiltCards(
            library, mapID: mapID, figureAspects: figureAspects, pageFaces: pageFaces, facesWhenPlaced: unplaced(papers)
        ), of: library)
    }

    /// The same with the cards built off the main actor, which a library of
    /// thousands of slides held up. `papersWithPages` are the papers whose PDF
    /// this Mac holds.
    func rebuildContent(from library: KnowledgeMapLibrary, papersWithPages: Set<String>) async {
        let mapID = mapID, figureAspects = figureAspects, pageFaces = pageFaces
        let facesWhenPlaced = unplaced(papersWithPages)
        let cards = await Task.detached(priority: .userInitiated) {
            KnowledgeMapBuiltCards(library, mapID: mapID, figureAspects: figureAspects, pageFaces: pageFaces, facesWhenPlaced: facesWhenPlaced)
        }.value
        show(cards, of: library)
    }

    private func show(_ cards: KnowledgeMapBuiltCards, of library: KnowledgeMapLibrary) {
        clipCaptions = library.captions
        if library.libraryIsRead { keptCards = nil }
        figureCards = cards.figureCards
        for figure in keptCards?.figures ?? [] where figureCards[figure.ref] == nil { figureCards[figure.ref] = figure }
        pictureAspects = Dictionary(
            library.pictures.map { ($0.ref, $0.aspect ?? 0) },
            uniquingKeysWith: { first, _ in first }
        )
        var built = cards.content
        fillSharedCards(into: &built)
        if !library.libraryIsRead {
            // What the library has not given yet stays as it was kept.
            built.partial = true
            if let keptCards { built.nodes = keptCards.filling(built.nodes, placed: Set(layout.placements.keys)) }
        }
        clips = cards.clips
        notebookContexts = cards.notebookContexts
        tidySlideBoxes()
        guard built != content else { return }
        content = built
        nodesByRef = Dictionary(built.nodes.map { ($0.ref, $0) }, uniquingKeysWith: { first, _ in first })
        contentRevision &+= 1
    }

    /// The placed cards this library does not hold, as the member who brought them wrote them.
    private func fillSharedCards(into built: inout KnowledgeMapContent) {
        foreignRefs = []
        guard shared != nil, !sharedCards.isEmpty else { return }
        let held = Set(built.nodes.map(\.ref))
        for ref in layout.placements.keys.sorted() where !held.contains(ref) {
            guard let card = sharedCards[ref], !isArchivedHere(card) else { continue }
            foreignRefs.insert(ref)
            built.nodes.append(card.node)
            if let figure = card.figure { figureCards[ref] = figure }
            if let aspect = card.aspect, aspect > 0 {
                if card.node.kind == "picture" { pictureAspects[ref] = aspect } else { figureAspects[ref] = aspect }
            }
        }
    }

    /// What the Canvas Summaries model reads about a notebook, so a frame's
    /// takeaways come from what the notebook says and what the learner marked
    /// in its sources, never from titles alone: its description, research
    /// questions, the start of its notes, and the first highlight of up to
    /// twelve of its sources. Empty when the notebook has none of these.
    nonisolated static func notebookContext(_ notebook: LearningGoalRecord, firstHighlights: [String: String]) -> String {
        var parts: [String] = []
        if let summary = notebook.summary?.trimmingCharacters(in: .whitespacesAndNewlines), !summary.isEmpty {
            parts.append("Description: " + summary)
        }
        let questions = (notebook.researchQuestions ?? [])
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        if !questions.isEmpty {
            parts.append("Research questions:\n" + questions.prefix(6).map { "- " + $0 }.joined(separator: "\n"))
        }
        if let notes = notebook.notes?.trimmingCharacters(in: .whitespacesAndNewlines), !notes.isEmpty {
            parts.append("Notes (start):\n" + String(notes.prefix(1500)))
        }
        let highlights = notebook.approvedSourceIDs.compactMap { firstHighlights[$0] }.prefix(12)
        if !highlights.isEmpty {
            parts.append("Highlights the learner made in its sources:\n" + highlights.map { "- " + $0 }.joined(separator: "\n"))
        }
        return parts.joined(separator: "\n\n")
    }

    /// The papers not on this canvas yet that show their page once set down
    /// (`pageFaceDefault`), so the page lays a drop out for the page each
    /// becomes (`KnowledgeMapNode.faces`).
    private func unplaced(_ papers: Set<String>) -> Set<String> {
        guard pageFaceDefault != nil else { return [] }
        return papers.filter { layout.placements[KnowledgeMap.ItemRef(kind: .source, id: $0).description] == nil }
    }

    /// Kept apart from the model so a test builds it from plain records.
    /// `unticked` is each notebook's unticked sources by Notebook id
    /// (`NotebookChatSelection`): a notebook's frame holds only what the
    /// notebook reads now.
    nonisolated static func content(
        articles: [StudioArticle],
        ideas: [IdeaRecord],
        notebooks: [LearningGoalRecord],
        chats: [ReviewSessionRecord],
        artifacts: [ArtifactRecord],
        firstHighlights: [String: String],
        groupTitles: [String: String] = [:],
        unticked: [String: Set<String>] = [:],
        clips: [SourceHighlight] = [],
        passagePages: [String: Int] = [:],
        pages: [KnowledgeMapPageCard] = [],
        captions: [String: String] = [:],
        canvases: [KnowledgeMapCanvas] = [],
        pictures: [KnowledgeMapPictureCard] = [],
        figures: [KnowledgeMapFigureCard] = [],
        figureAspects: [String: Double] = [:],
        pageFaces: [String: KnowledgeMapPageFace] = [:],
        facesWhenPlaced: Set<String> = []
    ) -> KnowledgeMapContent {
        let sources = articles.filter { $0.status == .active && !$0.isHidden }
        let sourceIDs = Set(sources.map(\.id))

        var notebooksBySource: [String: [String]] = [:]
        for notebook in notebooks {
            for item in notebook.items where sourceIDs.contains(item.sourceID) {
                let title = NotebookTitle(notebook.title).text
                if notebooksBySource[item.sourceID]?.contains(title) != true {
                    notebooksBySource[item.sourceID, default: []].append(title)
                }
            }
        }
        var chatsBySource: [String: Int] = [:]
        for chat in chats {
            for id in Set(chat.sourceIDs) where sourceIDs.contains(id) { chatsBySource[id, default: 0] += 1 }
        }
        var docsBySource: [String: Int] = [:]
        for artifact in artifacts {
            for id in Set(artifact.sourceIDs) where sourceIDs.contains(id) { docsBySource[id, default: 0] += 1 }
        }

        var nodes: [KnowledgeMapNode] = []
        nodes.reserveCapacity(sources.count + ideas.count + artifacts.count)
        for source in sources {
            let inNotebooks = notebooksBySource[source.id] ?? []
            var detail: [String] = []
            if !inNotebooks.isEmpty { detail.append("In " + inNotebooks.joined(separator: ", ")) }
            if let chats = chatsBySource[source.id] { detail.append(chats == 1 ? "1 chat" : "\(chats) chats") }
            if let docs = docsBySource[source.id] { detail.append(docs == 1 ? "1 page" : "\(docs) pages") }
            if let quote = firstHighlights[source.id] { detail.append("“\(quote)”") }
            // A paper's PDF read on this Mac gives its card the page to draw.
            let face = pageFaces[source.id].flatMap { $0.pageCount > 0 ? $0 : nil }
            nodes.append(KnowledgeMapNode(
                ref: KnowledgeMap.ItemRef(kind: .source, id: source.id).description,
                kind: "source",
                type: mapType(source.sourceType),
                title: source.title,
                sub: subtitle(source, groupTitle: source.parentGroup.flatMap { groupTitles[$0] }),
                detail: detail,
                shore: inNotebooks.first ?? "Not in a notebook",
                group: source.parentGroup,
                groupTitle: source.parentGroup.flatMap { groupTitles[$0] },
                pages: face?.pageCount,
                aspect: face?.aspect,
                faces: facesWhenPlaced.contains(source.id) && pageFaces[source.id]?.pageCount != 0 ? true : nil,
                read: source.isRead ? true : nil
            ))
        }
        let notebookTitles = Dictionary(notebooks.map { ($0.id, NotebookTitle($0.title).text) }, uniquingKeysWith: { first, _ in first })
        // What notebooks made: Docs, reports, sites, animations, audio
        // overviews and readings. A source's private deck of cards to check is
        // the learner's memory state, never a card here.
        for artifact in mapArtifacts(artifacts) {
            let home = artifact.homeNotebookID.flatMap { notebookTitles[$0] }
                ?? artifact.linkedNotebookIDs.lazy.compactMap { notebookTitles[$0] }.first
            let cited = artifact.sourceIDs.filter { sourceIDs.contains($0) }.count
            var parts = [docTypeName(artifact)]
            if cited > 0 { parts.append(cited == 1 ? "1 source" : "\(cited) sources") }
            nodes.append(KnowledgeMapNode(
                ref: KnowledgeMap.ItemRef(kind: .doc, id: artifact.id).description,
                kind: "doc",
                type: docType(artifact),
                title: artifact.title.isEmpty ? "Untitled" : artifact.title,
                sub: parts.joined(separator: " · "),
                detail: home.map { ["In " + $0] } ?? [],
                shore: home ?? "Pages"
            ))
        }
        for idea in ideas where idea.status == .open {
            let notebook = idea.links.first { $0.kind == .notebook }.flatMap { notebookTitles[$0.targetID] }
            let note = idea.notes?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            nodes.append(KnowledgeMapNode(
                ref: KnowledgeMap.ItemRef(kind: .idea, id: idea.id).description,
                kind: "idea",
                type: "idea",
                title: idea.title,
                sub: note.isEmpty ? KnowledgeMapAddSearch.noteLessIdeaLine : note,
                detail: [],
                shore: notebook ?? "Ideas"
            ))
        }

        nodes += shortcutNodes(chats: chats, canvases: canvases, pictures: pictures, notebookTitles: notebookTitles)
        nodes += figureNodes(figures, aspects: figureAspects)

        // Clips cut out of the shown sources' pages: as wide as any card and as
        // tall as the picture, named by the figure they hold, with the
        // learner's note under it.
        let sourcesByID = Dictionary(sources.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var clipLinks: [(clip: String, source: String)] = []
        for clip in clips {
            guard let source = sourcesByID[clip.sourceID] else { continue }
            let ref = KnowledgeMap.ItemRef(kind: .clip, id: clip.id).description
            let sourceRef = KnowledgeMap.ItemRef(kind: .source, id: source.id).description
            let byline = paperByline(source)
            let note = clip.note.trimmingCharacters(in: .whitespacesAndNewlines)
            // A passage: the quoted words, and the paper it came from.
            if ReaderClip.isPassage(clip) {
                let words = clip.quote.trimmingCharacters(in: .whitespacesAndNewlines)
                let page = ReaderClip.passagePage(of: clip) ?? passagePages[clip.id].flatMap { $0 > 0 ? $0 : nil }
                nodes.append(KnowledgeMapNode(
                    ref: ref,
                    kind: "clip",
                    type: "clip",
                    title: page.map { "p. \($0) · \(source.title)" } ?? source.title,
                    sub: page.map { "\(source.title) · p. \($0)" } ?? source.title,
                    detail: note.isEmpty ? [] : [note],
                    shore: notebooksBySource[source.id]?.first ?? "Clips",
                    h: KnowledgeMap.passageHeight,
                    quote: String(words.prefix(600)),
                    src: sourceRef,
                    byline: byline
                ))
                clipLinks.append((ref, KnowledgeMap.ItemRef(kind: .source, id: source.id).description))
                continue
            }
            // A figure names its page; a talk's slide names its moment in its title.
            let place: String
            if let page = ReaderClip.page(of: clip) {
                place = "\(source.title) · p. \(page)"
            } else if ReaderClip.slide(of: clip) != nil {
                place = source.title
            } else {
                continue
            }
            nodes.append(KnowledgeMapNode(
                ref: ref,
                kind: "clip",
                type: "clip",
                title: ReaderClip.title(of: clip),
                sub: place,
                detail: note.isEmpty ? [] : [note],
                shore: notebooksBySource[source.id]?.first ?? "Clips",
                h: KnowledgeMap.clipHeight(aspect: ReaderClip.aspect(of: clip), captioned: captions[clip.id] != nil),
                caption: captions[clip.id],
                src: sourceRef,
                byline: byline
            ))
            clipLinks.append((ref, KnowledgeMap.ItemRef(kind: .source, id: source.id).description))
        }

        // Pages of PDF sources, one card each, as tall as the page: drawn from
        // the PDF itself, so nothing about them is stored but where they sit.
        for page in pages {
            guard let item = KnowledgeMap.ItemRef(page.ref), let parts = item.pageParts,
                  let source = sourcesByID[parts.sourceID] else { continue }
            nodes.append(KnowledgeMapNode(
                ref: page.ref,
                kind: "page",
                type: "page",
                title: "Page \(parts.page)",
                sub: source.title,
                detail: [],
                shore: notebooksBySource[source.id]?.first ?? "Pages",
                h: KnowledgeMap.pageHeight(aspect: page.aspect),
                src: KnowledgeMap.ItemRef(kind: .source, id: source.id).description,
                byline: paperByline(source)
            ))
            clipLinks.append((page.ref, KnowledgeMap.ItemRef(kind: .source, id: source.id).description))
        }

        // Relations: sources discussed in one chat, cited by one Doc, or
        // linked by one Idea. A chat or Doc over very many sources says little
        // about any pair, so it is left out.
        var seen: Set<String> = []
        var links: [KnowledgeMapLink] = []
        func link(_ a: String, _ b: String, _ kind: String) {
            guard a != b, links.count < 20_000 else { return }
            let key = a < b ? a + "|" + b : b + "|" + a
            guard seen.insert(key).inserted else { return }
            links.append(KnowledgeMapLink(a: a, b: b, kind: kind))
        }
        func pairs(_ ids: [String], kind: String) {
            let refs = Array(Set(ids.filter { sourceIDs.contains($0) })).sorted()
                .map { KnowledgeMap.ItemRef(kind: .source, id: $0).description }
            guard refs.count >= 2, refs.count <= 12 else { return }
            for i in 0..<refs.count { for j in (i + 1)..<refs.count { link(refs[i], refs[j], kind) } }
        }
        for chat in chats { pairs(chat.sourceIDs, kind: "chat") }
        // A clip and the source it was cut from.
        for pair in clipLinks { link(pair.clip, pair.source, "clip") }
        for artifact in mapArtifacts(artifacts) {
            let docRef = KnowledgeMap.ItemRef(kind: .doc, id: artifact.id).description
            for id in Set(artifact.sourceIDs) where sourceIDs.contains(id) {
                link(docRef, KnowledgeMap.ItemRef(kind: .source, id: id).description, "doc")
            }
        }
        // An Idea's sources and Docs: its evidence, which hangs under it.
        let docIDs = Set(mapArtifacts(artifacts).map(\.id))
        for idea in ideas where idea.status == .open {
            let ideaRef = KnowledgeMap.ItemRef(kind: .idea, id: idea.id).description
            for target in idea.links {
                if target.kind == .source, sourceIDs.contains(target.targetID) {
                    link(ideaRef, KnowledgeMap.ItemRef(kind: .source, id: target.targetID).description, "idea")
                } else if target.kind == .artifact, docIDs.contains(target.targetID) {
                    link(ideaRef, KnowledgeMap.ItemRef(kind: .doc, id: target.targetID).description, "idea")
                }
            }
        }
        // Each notebook with the cards it holds, for the regions linked to it:
        // its ticked sources and what it made. A source the learner unticked
        // is not for now, so its frame does not draw it.
        let shown = Set(nodes.map(\.ref))
        let madeThings = mapArtifacts(artifacts)
        let notebookEntries: [KnowledgeMapNotebook] = notebooks.map { notebook in
            let left = unticked[notebook.id] ?? []
            var refs = notebook.approvedSourceIDs.filter { !left.contains($0) }.map { KnowledgeMap.ItemRef(kind: .source, id: $0).description }
            for artifact in madeThings where artifact.homeNotebookID == notebook.id || artifact.linkedNotebookIDs.contains(notebook.id) {
                refs.append(KnowledgeMap.ItemRef(kind: .doc, id: artifact.id).description)
            }
            return KnowledgeMapNotebook(
                id: notebook.id,
                title: NotebookTitle(notebook.title).text,
                summary: notebook.summary?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "",
                refs: refs.filter { shown.contains($0) }
            )
        }
        return KnowledgeMapContent(nodes: nodes, links: links, notebooks: notebookEntries)
    }

    /// The made things the Map shows: not archived, not hidden, never a
    /// card deck.
    nonisolated static func mapArtifacts(_ artifacts: [ArtifactRecord]) -> [ArtifactRecord] {
        artifacts.filter { !$0.isArchived && !$0.isHidden && !$0.isCardDeck }
    }

    nonisolated static func docType(_ artifact: ArtifactRecord) -> String {
        if artifact.isLinked { return "site" }
        switch artifact.kind {
        case .animation: return "animation"
        case .audioOverview: return "audio"
        case .mnemonicReading: return "reading"
        case .slide: return "slide"
        case .flashcards, nil: return "doc"
        }
    }

    nonisolated static func docTypeName(_ artifact: ArtifactRecord) -> String {
        switch docType(artifact) {
        case "site": return "Site"
        case "animation": return "Animation"
        case "audio": return "Audio overview"
        case "reading": return "Reading"
        default: return "Page"
        }
    }

    nonisolated static func mapType(_ type: StudioSourceType) -> String {
        switch type {
        case .paper: return "paper"
        case .podcast: return "podcast"
        case .video: return "video"
        case .book: return "book"
        case .meeting: return "meeting"
        case .course: return "course"
        case .xPost: return "xPost"
        case .article, .manual, .unclassified: return "article"
        }
    }

    /// A paper's banner line as the Library shows it: "de Baat & Levin ·
    /// bioRxiv · 2026". Nil when the paper names none of them.
    nonisolated static func paperByline(_ source: StudioArticle) -> String? {
        let parts = [
            (source.author, StudioArticle.unknownPaperAuthor),
            (source.journal, StudioArticle.unknownPaperJournal),
            (source.publishedYear, StudioArticle.unknownPaperYear),
        ].compactMap { value, unknown -> String? in
            guard let text = value?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty, text != unknown else { return nil }
            return text
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    nonisolated static func subtitle(_ source: StudioArticle, groupTitle: String? = nil) -> String {
        var parts: [String] = []
        // A chapter, an episode or a lecture names what it belongs to first.
        if let groupTitle = groupTitle?.trimmingCharacters(in: .whitespacesAndNewlines), !groupTitle.isEmpty {
            parts.append(groupTitle)
        }
        if let author = source.author?.trimmingCharacters(in: .whitespacesAndNewlines),
           !author.isEmpty, author != StudioArticle.unknownPaperAuthor {
            parts.append(author)
        }
        if let year = source.publishedYear?.trimmingCharacters(in: .whitespacesAndNewlines),
           !year.isEmpty, year != StudioArticle.unknownPaperYear {
            parts.append(year)
        }
        if let journal = source.journal?.trimmingCharacters(in: .whitespacesAndNewlines),
           !journal.isEmpty, journal != StudioArticle.unknownPaperJournal {
            parts.append(journal)
        }
        // A local file's "domain" is its path on this Mac: never a subtitle.
        if parts.isEmpty, !source.domain.isEmpty, !source.domain.hasPrefix("/"), !source.domain.hasPrefix("~") {
            parts.append(source.domain)
        }
        return parts.joined(separator: " · ")
    }

    // MARK: Levels of abstraction

    /// The clusters the Map shows a summary for: each region the learner drew
    /// holding at least `minimumCards` placed cards. Cards not placed are not
    /// on the plane, so they have nothing to summarise.
    func clusters() -> [KnowledgeMapSummaries.Cluster] {
        var result: [KnowledgeMapSummaries.Cluster] = []
        var byRegion: [String: [String]] = [:]
        for ref in layout.placements.keys where nodesByRef[ref] != nil {
            if let region = regionID(containing: ref) { byRegion[region, default: []].append(ref) }
        }
        // The rows under a slide show no summary: the slide says what they are.
        for (id, region) in layout.regions where region.slide == nil {
            var refs = byRegion[id] ?? []
            var name = region.name.isEmpty ? "Untitled region" : region.name
            var context = ""
            // A notebook's frame also draws the notebook's cards not placed
            // anywhere, and its takeaways read what the notebook says.
            if let notebook = notebook(ofRegion: id) {
                let unplaced = notebook.refs.filter { layout.placements[$0] == nil && !refs.contains($0) }
                refs += unplaced
                name = notebook.title
                context = notebookContexts[notebook.id] ?? ""
            }
            guard refs.count >= KnowledgeMapSummaries.minimumCards else { continue }
            result.append(.init(key: "r:" + id, name: name, titles: refs.map(title(of:)), context: context))
        }
        return result.sorted { $0.key < $1.key }
    }

    /// The clusters whose summary is missing or was written from other cards.
    func staleClusters() -> [KnowledgeMapSummaries.Cluster] {
        clusters().filter { summaries[$0.key]?.fingerprint != $0.fingerprint }
    }

    /// A summary request's number; only the latest one goes on to the model,
    /// so a burst of moves asks once.
    func beginSummaryRequest() -> Int {
        summaryRequest &+= 1
        return summaryRequest
    }

    func isLatestSummaryRequest(_ request: Int) -> Bool { request == summaryRequest }

    func storeSummaries(_ written: [String: KnowledgeMapSummaries.Summary]) {
        guard !written.isEmpty else { return }
        summaries.merge(written) { _, new in new }
        KnowledgeMapSummaries.saveCache(summaries)
        summariesRevision &+= 1
    }

    /// What the renderer draws under each name: notebook clusters by name,
    /// regions by id, each with its short and long line.
    struct SummariesPayload: Encodable {
        struct Lines: Encodable { var short: String; var long: String; var takeaways: [String] }
        var clusters: [String: Lines]
        var regions: [String: Lines]
    }

    var summariesPayload: SummariesPayload {
        var clusters: [String: SummariesPayload.Lines] = [:]
        var regions: [String: SummariesPayload.Lines] = [:]
        // A region cut below `minimumCards`, or gone, is never summarised
        // again, so its last summary would stay under its name describing
        // cards it no longer holds. Only a region that still has a summary
        // coming is drawn with one (a stale one stands until its new one is
        // written).
        let summarised = Set(self.clusters().map(\.key))
        for (key, summary) in summaries {
            if key.hasPrefix("r:"), !summarised.contains(key) { continue }
            let lines = SummariesPayload.Lines(short: summary.short, long: summary.long, takeaways: summary.takeaways ?? [])
            if key.hasPrefix("nb:") { clusters[String(key.dropFirst(3))] = lines }
            if key.hasPrefix("r:") { regions[String(key.dropFirst(2))] = lines }
        }
        return SummariesPayload(clusters: clusters, regions: regions)
    }

    /// What is on screen, for the caption: up to 40 cards with who and when.
    func captionView() -> KnowledgeMapSummaries.View {
        let cards = viewport.visibleRefs.prefix(40).compactMap { ref -> String? in
            guard let node = nodesByRef[ref] else { return nil }
            return node.sub.isEmpty ? node.title : node.title + " — " + node.sub
        }
        let regions = viewport.visibleRegionIDs.compactMap { layout.regions[$0]?.name }.filter { !$0.isEmpty }
        return .init(level: viewport.level, regions: regions, cards: cards)
    }

    func cachedCaption(for key: Int) -> String? { captionCache[key] }

    func setCaption(_ caption: String, for key: Int) {
        captionCache[key] = caption
        if captionCache.count > 200 { captionCache.removeAll() }
        if viewport.captionKey == key, describesView { viewCaption = caption }
    }

    // MARK: Reading the map, for the chat

    func title(of ref: String) -> String {
        nodesByRef[ref]?.title ?? ref
    }

    /// The region a placed card sits in: the smallest one holding its centre.
    func regionID(containing ref: String) -> String? {
        standing.home(of: ref)
    }

    /// The name of the nearest region with one around a placed card: for a
    /// slide under another, the region its stack stands in.
    func namedRegion(around ref: String) -> String? {
        guard let id = regionID(containing: ref) else { return nil }
        return ([id] + Array(layout.regionPath(of: id, standing).reversed())).lazy
            .compactMap { self.layout.regions[$0]?.name.trimmingCharacters(in: .whitespacesAndNewlines) }
            .first { !$0.isEmpty }
    }
}

// MARK: - The library a canvas's cards are built from

/// What was read of the library for a canvas, whole, so its cards can be
/// built off the main actor (`KnowledgeMapModel.rebuildContent(from:)`).
struct KnowledgeMapLibrary: @unchecked Sendable {
    let articles: [StudioArticle]
    let ideas: [IdeaRecord]
    let notebooks: [LearningGoalRecord]
    let chats: [ReviewSessionRecord]
    let artifacts: [ArtifactRecord]
    let firstHighlights: [String: String]
    let groupTitles: [String: String]
    let unticked: [String: Set<String>]
    let clips: [SourceHighlight]
    let passagePages: [String: Int]
    let pages: [KnowledgeMapPageCard]
    let captions: [String: String]
    let canvases: [KnowledgeMapCanvas]
    let pictures: [KnowledgeMapPictureCard]
    let figures: [KnowledgeMapFigureCard]
    let libraryIsRead: Bool
}

/// The cards built from a library, with what the model keeps beside them.
struct KnowledgeMapBuiltCards: @unchecked Sendable {
    let content: KnowledgeMapContent
    let figureCards: [String: KnowledgeMapFigureCard]
    let clips: [String: SourceHighlight]
    let notebookContexts: [String: String]

    init(
        _ library: KnowledgeMapLibrary,
        mapID: String,
        figureAspects: [String: Double],
        pageFaces: [String: KnowledgeMapPageFace],
        facesWhenPlaced: Set<String>
    ) {
        content = KnowledgeMapModel.content(
            articles: library.articles,
            ideas: library.ideas,
            notebooks: library.notebooks,
            chats: library.chats,
            artifacts: library.artifacts,
            firstHighlights: library.firstHighlights,
            groupTitles: library.groupTitles,
            unticked: library.unticked,
            clips: library.clips,
            passagePages: library.passagePages,
            pages: library.pages,
            captions: library.captions,
            // A canvas holds no shortcut to itself.
            canvases: library.canvases.filter { $0.id != mapID },
            pictures: library.pictures,
            figures: library.figures,
            figureAspects: figureAspects,
            pageFaces: pageFaces,
            facesWhenPlaced: facesWhenPlaced
        )
        figureCards = Dictionary(library.figures.map { ($0.ref, $0) }, uniquingKeysWith: { first, _ in first })
        clips = Dictionary(library.clips.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        notebookContexts = Dictionary(
            library.notebooks.map { ($0.id, KnowledgeMapModel.notebookContext($0, firstHighlights: library.firstHighlights)) },
            uniquingKeysWith: { first, _ in first }
        )
    }
}

/// Reads of the same thing, one at a time: asked for while one runs, a single
/// read follows it for everyone who asked meanwhile. A read that has not begun
/// sees every change made so far, so the asker's own is in it when `run`
/// returns.
@MainActor
final class ReadsInTurn {
    private var running: Task<Void, Never>?
    private var next: Task<Void, Never>?
    /// The read that waits for the rest after the last one.
    private var rested: Task<Void, Never>?
    /// When the last read ended and how long it took, in seconds of uptime.
    private var last: (ended: TimeInterval, took: TimeInterval)?

    nonisolated init() {}

    func run(_ read: @escaping @MainActor () async -> Void) async {
        if let next { return await next.value }
        let before = running
        let mine = Task { @MainActor in
            if let before {
                await before.value
                running = next
                next = nil
            }
            let began = ProcessInfo.processInfo.systemUptime
            await read()
            let ended = ProcessInfo.processInfo.systemUptime
            last = (ended, ended - began)
            if next == nil { running = nil }
        }
        if before == nil { running = mine } else { next = mine }
        await mine.value
    }

    /// The same for a read whose asker can wait: it lets the app rest first,
    /// and everyone who asks meanwhile gets that one read.
    func runWhenRested(times: Double, atMost longest: TimeInterval, _ read: @escaping @MainActor () async -> Void) async {
        if let rested { return await rested.value }
        let rest = self.rest(times: times, atMost: longest)
        let mine = Task { @MainActor in
            if rest > 0 { try? await Task.sleep(for: .seconds(rest)) }
            rested = nil
            await run(read)
        }
        rested = mine
        await mine.value
    }

    /// What is left of a rest of `times` what the last read took, a quarter of
    /// a second at least and `longest` at most, counted from its end.
    func rest(times: Double, atMost longest: TimeInterval) -> TimeInterval {
        guard let last else { return 0 }
        return max(0, last.ended + min(longest, max(0.25, last.took * times)) - ProcessInfo.processInfo.systemUptime)
    }
}
