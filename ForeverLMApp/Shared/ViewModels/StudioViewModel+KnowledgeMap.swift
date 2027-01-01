import Foundation
import ImageIO
#if canImport(PDFKit)
import PDFKit
#endif

/// The Map's routes in and out of the rest of the app
/// (docs/knowledge-map-design.md).
extension StudioViewModel {
    /// The Map in `destinationWindowState` (the window in scope when nil): the
    /// rail's Map row and the chat's lens tools. A notebook the window holds
    /// leaves the way it does for the Library (`.knowledgeMap` routes `.leave`).
    func openKnowledgeMap(in destinationWindowState: StudioWindowState? = nil) {
        activateCenterTab(.knowledgeMap, in: destinationWindowState ?? activeWindowState)
    }

    /// Whether the window whose Canvas `model` is shows it now.
    func knowledgeMapIsOnScreen(_ model: KnowledgeMapModel) -> Bool {
        guard let window = window(showing: model),
              StudioWindowRegistry.shared.states.contains(where: { $0 === window }) else { return false }
        return visibleCenterTabs(in: window).contains(.knowledgeMap)
    }

    /// The model to act on for canvas `canvasID`: the Canvas of the window in
    /// scope when it is open on it, else of a window showing it now, else of
    /// any window open on it; nil when no window is.
    func knowledgeMapModel(showing canvasID: String) -> KnowledgeMapModel? {
        let here = knowledgeMap
        if here.mapID == canvasID { return here }
        let open = windowKnowledgeMaps.filter { $0.mapID == canvasID }
        return open.first { knowledgeMapIsOnScreen($0) } ?? open.first
    }

    /// Whether the Canvas an act made now lands on is on screen: the Canvas
    /// of the window in scope, else of the key window, which is the one a
    /// command, the voice assistant and MCP write to. Another window showing
    /// a canvas of its own does not count: nothing sent here would draw there.
    var knowledgeMapIsOnScreen: Bool {
        // What the window shows: a window holding a notebook shows the
        // notebook, whatever its panes underneath hold: a canvas opened over
        // MCP behind a restored notebook is not on screen, though its pane is
        // in the window's layout.
        knowledgeMapIsOnScreen(knowledgeMap)
    }

    /// What the cards change with, cheap to compare: the Map pane rebuilds its
    /// cards when this moves.
    var knowledgeMapContentSignature: String {
        knowledgeMapContentSignature(for: knowledgeMap)
    }

    /// The same for one window's Canvas: each pane rebuilds its own model's
    /// cards when its own signature moves, so a library change reaches every
    /// window's Canvas and a page placed in one moves only that one.
    func knowledgeMapContentSignature(for knowledgeMap: KnowledgeMapModel) -> String {
        let ideaStamp = ideas.map(\.updatedAt.timeIntervalSince1970).max() ?? 0
        let notebookStamp = learningGoals.map(\.updatedAt.timeIntervalSince1970).max() ?? 0
        return [
            "\(articles.count)", "\(articles.first?.id ?? "")", "\(articles.last?.id ?? "")",
            "\(ideas.count)", "\(ideaStamp)",
            "\(learningGoals.count)", "\(notebookStamp)",
            // A box ticked or unticked changes what a notebook's frame holds.
            "\(notebookChatExclusions.hashValue)",
            "\(reviewSessionLinks.count)", "\(artifacts.count)",
            "\(knowledgeMapClipRevision)",
            // A page card placed or taken off (`KnowledgeMapModel.placedPagesStamp`).
            "\(knowledgeMap.placedPagesStamp)",
            // A paper shown as its page, or put back (`placedPageFacesStamp`), and
            // a source marked read or unread (its tick on the card).
            "\(knowledgeMap.placedPageFacesStamp)",
            "\(articles.reduce(0) { $0 + ($1.isRead ? 1 : 0) })",
            // Another canvas made, renamed, trashed or written, and the Images
            // library changed: the shortcut and picture cards.
            "\(knowledgeMapShortcutCanvases(for: knowledgeMap).map { "\($0.id)\($0.name)\($0.cardCount)\($0.regionCount)" }.joined().hashValue)",
            "\(knowledgeMap.picturesRevision)",
            // A site written or graded (its figures and which are due), and a
            // figure's shape learned from its photograph.
            "\(readFigureSites().stamp)",
            "\(slidesStamp)",
            "\(siteRecallGeneration)",
            "\(siteFilesGeneration)",
            "\(knowledgeMap.figureShapesRevision)",
            // The launch's read of the library done: every card is known.
            "\(knowledgeMapLibraryIsRead)",
            // What another member of a shared canvas brought or reworded.
            "\(knowledgeMap.sharedCardsRevision)",
        ].joined(separator: "|")
    }

    /// The sites whose figures can be cards: the learner's own ForeverLM
    /// sites, not archived, whose files are on this Mac. A team's copy is not
    /// among them (its files are in the team library, which the page server
    /// does not serve), and neither is a Codex site or a Claude artifact.
    var knowledgeMapFigureSites: [ArtifactRecord] {
        readFigureSites().sites
    }

    /// Those sites and a number that moves when one is added, written or
    /// removed, worked out once per change of `artifacts`.
    private func readFigureSites() -> (sites: [ArtifactRecord], stamp: Int) {
        let artifacts = artifacts
        guard activeTeamID == nil else { return ([], 0) }
        if let figureSitesCache { return figureSitesCache }
        let sites = artifacts.filter { artifact in
            artifact.archivedAt == nil && artifact.teamID == nil && artifact.linkedKind == .foreverlmSite
                && LinkedPage.localSiteID(fromURLString: artifact.linkedURL) != nil
        }
        var hasher = Hasher()
        for site in sites {
            hasher.combine(site.id)
            hasher.combine(Int(site.updatedAt.timeIntervalSince1970))
        }
        let read = (sites: sites, stamp: hasher.finalize())
        figureSitesCache = read
        return read
    }

    /// The figures the sites mark (`data-recall` or `data-canvas`, and an
    /// id) as cards, each site's pages read off the main actor, the start
    /// page first. An animation that marks none is one card, its start page
    /// whole (`KnowledgeMap.wholePageFigureID`). The library's own slides
    /// (`Slide`) follow, one card each. The sites are read again
    /// only when one was added, written or graded since. A site with a figure
    /// on `map` has each page's content read too (`contentStamp`).
    private func knowledgeMapFigureCards(for map: KnowledgeMapModel) async -> [KnowledgeMapFigureCard] {
        let generation = siteFilesGeneration
        let (sites, sitesStamp) = readFigureSites()
        let placedRefs = Array(map.layout.placements.keys)
        let placedSites = Set(placedRefs.compactMap { KnowledgeMap.ItemRef($0)?.pictureRecordID })
        let slides = slides
        let stamp = "\(sitesStamp)|\(slidesStamp)|\(siteRecallGeneration)|\(siteFilesGeneration)|" + placedSites.sorted().joined(separator: ",")
        if let library = map.figureLibrary, library.stamp == stamp { return library.cards }
        let root = URL(fileURLWithPath: StorageService.libraryRootPath, isDirectory: true)
        let now = Date()
        // The cards shown for the placed figures so far.
        let shown = map.figureCards
        let wanted: [(record: ArtifactRecord, siteID: String, folder: URL)] = sites.compactMap { site in
            guard let siteID = LinkedPage.localSiteID(fromURLString: site.linkedURL) else { return nil }
            let folder = root
                .appendingPathComponent("Artifacts", isDirectory: true)
                .appendingPathComponent(siteID, isDirectory: true)
                .appendingPathComponent(KnowledgeStore.localSiteFolderName, isDirectory: true)
            return (site, siteID, folder)
        }
        let preferences = Preferences.binding
        let cards: [KnowledgeMapFigureCard] = await Task.detached(priority: .utility) {
            // The placed figures by site.
            let placed = Dictionary(grouping: placedRefs.sorted().compactMap { KnowledgeMap.ItemRef($0)?.figureParts }, by: \.artifactID)
            // All the grades at once: one read for each of thousands of slides
            // took seconds.
            let grades = Prefs.Families.siteRecall.rows(in: preferences.backing)
            func recallState(_ id: String) -> SiteRecallState { SiteRecallState(storedValue: grades[id] ?? nil) }
            var cards: [KnowledgeMapFigureCard] = []
            // Each site and slide lets go of the pages it read before the next.
            for site in wanted { autoreleasepool {
                let state = recallState(site.record.id)
                let title = site.record.title.isEmpty ? (site.record.isAnimation ? "Untitled animation" : "Untitled site") : site.record.title
                // Every card of a story is a slide, whatever its page marks.
                let slides = site.record.isAnimation ? ConceptStorySlide.all(inSite: site.folder) : []
                let under = Dictionary(slides.compactMap { slide in slide.under.map { (slide.id, $0) } }, uniquingKeysWith: { first, _ in first })
                var marked = slides.isEmpty
                    ? SiteRecallFigures.figuresByPage(inSite: site.folder, canvasMarks: true)
                    : [(page: SiteFilePath.entryFile, figures: slides.map { SiteRecallFigure(page: SiteFilePath.entryFile, id: $0.id, question: $0.title, recalls: $0.recalls) })]
                // A story set down whole before its cards could be stays.
                let holdsWhole = placed[site.record.id]?.contains { $0.figureID == KnowledgeMap.wholePageFigureID } == true
                if !slides.isEmpty, holdsWhole {
                    marked[0].figures.append(SiteRecallFigure(page: SiteFilePath.entryFile, id: KnowledgeMap.wholePageFigureID, question: title, recalls: false))
                }
                if marked.isEmpty, site.record.isAnimation,
                   FileManager.default.fileExists(atPath: site.folder.appendingPathComponent(SiteFilePath.entryFile).path) {
                    marked = [(SiteFilePath.entryFile, [SiteRecallFigure(page: SiteFilePath.entryFile, id: KnowledgeMap.wholePageFigureID, question: title, recalls: false)])]
                }
                let contents = placedSites.contains(site.record.id)
                    ? SiteRecallFigures.contentStamps(inSite: site.folder, pages: marked.map(\.page)) : [:]
                for (page, figures) in marked {
                    for figure in figures {
                        cards.append(KnowledgeMapFigureCard(
                            artifactID: site.record.id,
                            siteID: site.siteID,
                            siteTitle: title,
                            revision: Int(site.record.updatedAt.timeIntervalSince1970),
                            page: page,
                            figureID: figure.id,
                            question: figure.question,
                            // Called due only once graded: a figure never
                            // reviewed is due everywhere, which says nothing.
                            isDue: figure.recalls && state.entries[figure.key] != nil && state.isDue(figure, at: now),
                            recalls: figure.recalls,
                            contentStamp: contents[page],
                            story: !slides.isEmpty && figure.id != KnowledgeMap.wholePageFigureID ? true : nil,
                            under: under[figure.id]
                        ))
                    }
                }
                // A site whose files have not reached this Mac still has its
                // cards: the ones shown so far, else blank until they arrive.
                if let waiting = placed[site.record.id],
                   !FileManager.default.fileExists(atPath: site.folder.appendingPathComponent(SiteFilePath.entryFile).path) {
                    cards += waiting.map { figure in
                        shown[KnowledgeMap.figureRef(artifactID: figure.artifactID, page: figure.page, figureID: figure.figureID)]
                            ?? KnowledgeMapFigureCard(
                                artifactID: figure.artifactID, siteID: site.siteID, siteTitle: title,
                                revision: Int(site.record.updatedAt.timeIntervalSince1970),
                                page: figure.page, figureID: figure.figureID, question: title, recalls: false
                            )
                    }
                }
            } }
            for slide in slides { autoreleasepool {
                let state = recallState(slide.id)
                let folder = root
                    .appendingPathComponent("Artifacts", isDirectory: true)
                    .appendingPathComponent(slide.id, isDirectory: true)
                    .appendingPathComponent(KnowledgeStore.localSiteFolderName, isDirectory: true)
                // A slide whose files have not reached this Mac keeps its card,
                // blank until they arrive unless it was shown before.
                guard let mark = SlideMarkCache.shared.mark(ofPage: folder.appendingPathComponent(SiteFilePath.entryFile)) else {
                    if placedSites.contains(slide.id) {
                        cards.append(shown[slide.ref] ?? KnowledgeMapFigureCard(slide, mark: nil))
                    }
                    return
                }
                var card = KnowledgeMapFigureCard(slide, mark: mark)
                card.isDue = mark.recalls && state.entries[mark.key] != nil && state.isDue(mark, at: now)
                if placedSites.contains(slide.id) {
                    card.contentStamp = SiteRecallFigures.contentStamps(inSite: folder, pages: [SiteFilePath.entryFile])[SiteFilePath.entryFile]
                }
                cards.append(card)
            } }
            return cards
        }.value
        if generation == siteFilesGeneration {
            map.figureLibrary = (stamp: stamp, cards: cards)
        }
        return cards
    }

    /// A site's figures in the order the site shows them, as cards.
    func knowledgeMapFigures(ofSite artifactID: String, on map: KnowledgeMapModel) -> [KnowledgeMapFigureCard] {
        (map.figureLibrary?.cards ?? []).filter { $0.artifactID == artifactID }
    }

    /// Where a figure is on the web: its site's loopback address at its page,
    /// scrolled to it (`#<id>`).
    func knowledgeMapFigureAddress(_ figure: KnowledgeMapFigureCard) -> URL? {
        URL(string: LocalSiteWebAddress.url(artifactID: figure.siteID).absoluteString + figure.page + (figure.isWholePage ? "" : "#" + figure.figureID))
    }

    // MARK: Lay Out on Canvas

    /// **Lay Out on Canvas ▸ <canvas>** for a site: opens that canvas in the
    /// window and sets the site down on it as its card followed by its
    /// figures, in the order the site shows them, framed by a region named
    /// after the site (`layOutSiteFigures`). Only the learner's own ForeverLM
    /// sites, whose pages are on this Mac.
    func layOutSiteOnCanvas(artifactID: String, canvasID: String, in windowState: StudioWindowState?) async {
        guard listsCanvases, !isActiveLibraryReadOnly else { return }
        guard let site = knowledgeMapFigureSites.first(where: { $0.id == artifactID }) else {
            showToast("Only a site of yours made in ForeverLM can be laid out on a canvas")
            return
        }
        let window = windowState ?? activeWindowState
        openCanvas(canvasID, in: window)
        await layOutSiteFigures(site, on: knowledgeMap(in: window), includingSite: true)
    }

    /// **New Canvas…** under Lay Out on Canvas: a canvas named after the site
    /// with the site laid out on it.
    func layOutSiteOnNewCanvas(artifactID: String, named name: String, in windowState: StudioWindowState?) async {
        guard listsCanvases, !isActiveLibraryReadOnly else { return }
        let canvas = createCanvas(named: name)
        await layOutSiteOnCanvas(artifactID: artifactID, canvasID: canvas.id, in: windowState)
    }

    /// Sets a site's figures down on `map` (and the site's own card first
    /// when `includingSite`) as one block framed by a region named after the
    /// site, in free space: near the middle of the view, or to the right of
    /// the site's card when it is on the canvas and not part of the block
    /// (the Canvas's own Lay Out Figures). The figures are photographed
    /// first, so each is set down as tall as it is drawn and none covers
    /// another. One edit, which Undo takes back. A figure already on the
    /// canvas stays where it is; when all are, the view flies to them.
    func layOutSiteFigures(_ site: ArtifactRecord, on map: KnowledgeMapModel, includingSite: Bool) async {
        let title = site.title.isEmpty ? "Untitled site" : site.title
        let siteRef = KnowledgeMap.ItemRef(kind: .doc, id: site.id).description
        await refreshKnowledgeMapContent(for: map)
        let figures = knowledgeMapFigures(ofSite: site.id, on: map)
        guard !figures.isEmpty else {
            if includingSite, map.layout.placements[siteRef] == nil, map.nodesByRef[siteRef] != nil {
                map.placeBlock([siteRef], near: map.arrivalCenter())
                map.send(.focus(refs: [siteRef], regionID: nil))
            }
            showToast("\(title) marks no figures to lay out. A page marks one with an id and data-recall.")
            return
        }
        // A story's slides stand under each other as in the story, with no
        // region around them and no card for the story itself.
        let slides = figures.filter { $0.story == true }
        if !slides.isEmpty {
            putSlides(slides.filter { $0.under == nil }, of: slides, on: map, at: nil, deeper: true)
            return
        }
        #if os(macOS)
        if figures.contains(where: { map.figureAspects[$0.ref] == nil }) {
            showToast("Laying out \(title)…")
            let pictures = await KnowledgeMapFigurePictures.shared.pictures(for: figures)
            var aspects: [String: Double] = [:]
            for figure in figures {
                aspects[figure.ref] = pictures[figure.ref].flatMap(KnowledgeMapFigurePictures.aspect(of:)) ?? 0
            }
            map.noteFigureAspects(aspects)
            await refreshKnowledgeMapContent(for: map)
        }
        #endif
        let refs = (includingSite ? [siteRef] : []) + figures.map(\.ref)
        let fresh = refs.filter { map.layout.placements[$0] == nil && map.nodesByRef[$0] != nil }
        guard !fresh.isEmpty else {
            map.send(.focus(refs: figures.map(\.ref), regionID: nil))
            showToast("\(title) is already laid out on this canvas")
            return
        }
        var near = map.arrivalCenter()
        if !includingSite, let spot = map.layout.placements[siteRef] {
            near = KnowledgeMapArranging.Spot(
                x: spot.x + map.cardWidth(of: siteRef) + 60 + KnowledgeMap.cardWidth * 1.5,
                y: spot.y + KnowledgeMap.cardHeight
            )
        }
        let regionID = map.placeBlock(fresh, near: near, regionName: title)
        map.send(.focus(refs: fresh, regionID: regionID))
    }

    /// Sets one card of a story down on `map` as a slide, near `point` (the
    /// middle of the view when nil), with the slides under it in the story
    /// under it on the Canvas too when `deeper`. One edit, which Undo takes
    /// back. A slide already on the Canvas stays where it is.
    func putStorySlide(
        artifactID: String, cardID: String, on map: KnowledgeMapModel,
        at point: KnowledgeMapArranging.Spot? = nil, deeper: Bool = true
    ) async {
        await refreshKnowledgeMapContent(for: map)
        let slides = knowledgeMapFigures(ofSite: artifactID, on: map).filter { $0.story == true }
        guard let slide = slides.first(where: { $0.figureID == cardID }) else {
            showToast("That slide is not in your library on this Mac")
            return
        }
        putSlides([slide], of: slides, on: map, at: point, deeper: deeper)
    }

    /// **Put Slide on Canvas ▸ <canvas>**: opens that canvas in the window and
    /// sets the slide down on it with the slides under it.
    func putStorySlide(artifactID: String, cardID: String, onCanvas canvasID: String, in windowState: StudioWindowState?) async {
        guard listsCanvases, !isActiveLibraryReadOnly else { return }
        let window = windowState ?? activeWindowState
        openCanvas(canvasID, in: window)
        await putStorySlide(artifactID: artifactID, cardID: cardID, on: knowledgeMap(in: window))
    }

    /// A slide of a deck with the slides under it (`block`, as `LibraryDeck.block` gives them), beside
    /// a slide already there: at its right, or, where that slide is nested, nested under the same
    /// one. One edit, which Undo takes back.
    func putDeckSlides(_ block: [LibraryDeck.Entry], beside other: String, onCanvas canvasID: String, in windowState: StudioWindowState?) async {
        guard listsCanvases, !isActiveLibraryReadOnly, let first = block.first else { return }
        func ref(_ entry: LibraryDeck.Entry) -> String { slide(id: entry.slideID)?.ref ?? KnowledgeMap.slideRef(entry.slideID) }
        let top = ref(first)
        let window = windowState ?? activeWindowState
        openCanvas(canvasID, in: window)
        let map = knowledgeMap(in: window)
        await refreshKnowledgeMapContent(for: map)
        guard !map.isReadOnly else {
            showToast("This canvas can only be looked at")
            return
        }
        guard map.nodesByRef[top] != nil else {
            showToast("That slide is not in your library on this Mac")
            return
        }
        let joins = map.isEditGroupOpen
        if !joins { map.beginEditGroup() }
        defer { if !joins { map.endEditGroup() } }
        if map.layout.placements[top] == nil {
            let spot = map.layout.placements[other]
            if let above = spot?.box.flatMap({ map.layout.regions[$0]?.slide }) {
                _ = map.putSlides([top], under: above)
            } else {
                let point = spot.map { spot in
                    KnowledgeMapArranging.Spot(x: spot.x + map.cardWidth(of: other) * 1.5 + 60, y: spot.y + map.cardHeight(of: other) / 2)
                }
                map.placeBlock([top], near: point ?? map.arrivalCenter(), style: KnowledgeMapCardStyle(w: KnowledgeMap.cardWidthRange.upperBound))
            }
        }
        // Each slide with those right under it; what is on the canvas already stays where it is.
        var placed = Set(map.layout.placements.keys)
        var under: [(slide: String, refs: [String])] = []
        for (index, entry) in block.enumerated() {
            let refs = block[(index + 1)...].prefix { $0.level > entry.level }.filter { $0.level == entry.level + 1 }
                .map { ref($0) }
                .filter { map.nodesByRef[$0] != nil && placed.insert($0).inserted }
            if !refs.isEmpty { under.append((slide: ref(entry), refs: refs)) }
        }
        if !under.isEmpty { _ = map.putSlides(under) }
        map.send(.focus(refs: [top], regionID: nil))
    }

    private func putSlides(
        _ tops: [KnowledgeMapFigureCard], of slides: [KnowledgeMapFigureCard], on map: KnowledgeMapModel,
        at point: KnowledgeMapArranging.Spot?, deeper: Bool
    ) {
        guard !map.isReadOnly else {
            showToast("This canvas can only be looked at")
            return
        }
        let refs = tops.map(\.ref).filter { map.nodesByRef[$0] != nil }
        guard !refs.isEmpty else {
            showToast("That slide cannot be placed on this canvas")
            return
        }
        let joins = map.isEditGroupOpen
        if !joins { map.beginEditGroup() }
        defer { if !joins { map.endEditGroup() } }
        let fresh = refs.filter { map.layout.placements[$0] == nil }
        if !fresh.isEmpty {
            map.placeBlock(fresh, near: point ?? map.arrivalCenter(), style: KnowledgeMapCardStyle(w: KnowledgeMap.cardWidthRange.upperBound))
        }
        if deeper {
            var placed = Set(map.layout.placements.keys)
            _ = map.putSlides(ConceptStorySlide.steps(under: tops, of: slides).compactMap { step in
                let below = step.below.filter { map.nodesByRef[$0] != nil && placed.insert($0).inserted }
                return below.isEmpty ? nil : (slide: step.slide, refs: below)
            })
        }
        map.send(.focus(refs: refs, regionID: nil))
    }

    /// A figure card's double-click: its site in the Browser pane, at the
    /// figure's page and scrolled to it, in the tab already showing the site
    /// when there is one; `beside` keeps the Canvas on screen next to it (Open
    /// Beside). A figure whose site has gone opens nothing and says so.
    func openKnowledgeMapFigure(_ ref: String, in windowState: StudioWindowState, beside: Bool = false) {
        guard let figure = knowledgeMap(in: windowState).figureCards[ref] ?? knowledgeMap.figureCards[ref],
              let url = knowledgeMapFigureAddress(figure) else {
            showToast(ref.hasPrefix("slide:") ? "That slide is no longer in your library" : "That figure's site is no longer in your library")
            return
        }
        if beside {
            revealCenterTab(.browser, beside: .knowledgeMap, in: windowState)
        } else {
            activateCenterTab(.browser, in: windowState)
        }
        browserOpenRequest = BrowserOpenRequest(url: url, windowID: windowState.id, reusesSiteTab: true, goesToAddress: true)
        // A slide is no page of the Space, so its Recents don't list it.
        if figure.own != true { SpaceRecents.shared.note(.artifact, id: figure.artifactID) }
    }

    /// The other canvases the open one can hold a shortcut card to: those the
    /// Space lists, not in Trash, not the open one.
    var knowledgeMapShortcutCanvases: [KnowledgeMapCanvas] {
        knowledgeMapShortcutCanvases(for: knowledgeMap)
    }

    /// The other canvases `map`'s canvas can hold a shortcut card to.
    func knowledgeMapShortcutCanvases(for map: KnowledgeMapModel) -> [KnowledgeMapCanvas] {
        listedCanvases.filter { !$0.isTrashed && $0.id != map.mapID }
    }

    /// The Images library as picture cards: each image's name and shape, and
    /// the file its picture is drawn from. The store is read again only when
    /// its folder changed (`GeneratedImageStore.folderStamp`), and a picture's
    /// shape is read from its file once. A team's library holds none (the
    /// pictures are this Mac's files).
    private func knowledgeMapPictureCards(for map: KnowledgeMapModel) async -> [KnowledgeMapPictureCard] {
        guard activeTeamID == nil else { return [] }
        // The notices counted before the read are the ones it already holds; one that lands
        // while it runs is read again next time.
        let revision = map.picturesRevision
        let stamp = await Task.detached(priority: .utility) { GeneratedImageStore.folderStamp() }.value
        if let library = map.pictureLibrary, library.stamp == stamp, library.revision == map.picturesRevision {
            return library.cards
        }
        let groups = await GeneratedImageActions.loadDrawn()
        let known = Dictionary((map.pictureLibrary?.cards ?? []).compactMap { card in
            card.path.flatMap { path in card.aspect.map { (path, $0) } }
        }, uniquingKeysWith: { first, _ in first })
        let paths = groups.map { $0.latest.path }
        let read: [String: Double] = await Task.detached(priority: .utility) {
            var shapes: [String: Double] = [:]
            for path in paths where known[path] == nil {
                if let aspect = Self.imageAspect(atPath: path) { shapes[path] = aspect }
            }
            return shapes
        }.value
        let cards = groups.map { group -> KnowledgeMapPictureCard in
            let path = group.latest.path
            return KnowledgeMapPictureCard(
                imageID: group.imageID,
                title: GeneratedImageActions.title(for: group),
                aspect: known[path] ?? read[path],
                path: path
            )
        }
        map.pictureLibrary = (stamp: stamp, revision: revision, cards: cards)
        return cards
    }

    /// A picture file's width over its height, from its header alone.
    nonisolated private static func imageAspect(atPath path: String) -> Double? {
        guard let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = (properties[kCGImagePropertyPixelWidth] as? NSNumber)?.doubleValue,
              let height = (properties[kCGImagePropertyPixelHeight] as? NSNumber)?.doubleValue,
              width > 0, height > 0 else { return nil }
        return width / height
    }

    // MARK: Cards kept for the next launch

    /// Whether the launch's read of the library is over, so a placed card
    /// with nothing behind it is gone and not still to come. A read that
    /// failed says nothing about what is gone.
    var knowledgeMapLibraryIsRead: Bool {
        hasLoadedArtifactsOnce && !artifactsReadFailed && hasCompletedInitialQueueLoad && libraryLoadErrorMessage == nil
    }

    /// The canvases' kept cards on this Mac; nil where they are not kept: in a
    /// team's library and in screen record mode, which list only part of the
    /// library, and in a test.
    private var knowledgeMapKeptCardsFolder: URL? {
        guard activeTeamID == nil, !ScreenRecordMode.isEffective, screenRecordScope == nil, !ForeverLMRuntimeIdentity.isTestHost else { return nil }
        return ForeverLMRuntimeIdentity.applicationSupportRootURL
            .appendingPathComponent("Caches", isDirectory: true)
            .appendingPathComponent("CanvasCards", isDirectory: true)
    }

    /// Shows a canvas just opened with the cards it had last, until the
    /// library is read. A small file, read at once: the canvas's first frame
    /// is the whole canvas.
    func showKeptKnowledgeMapCards(on map: KnowledgeMapModel) {
        guard let folder = knowledgeMapKeptCardsFolder,
              let kept = KnowledgeMapKeptCards.read(from: KnowledgeMapKeptCards.fileURL(mapID: map.mapID, in: folder)) else { return }
        map.showKeptCards(kept)
    }

    /// Keeps a canvas's cards for the next launch when they changed since they
    /// were last kept: a second later and off the main actor, one write at a
    /// time and only the newest cards, however often this is asked meanwhile.
    func keepKnowledgeMapCards(of map: KnowledgeMapModel) {
        guard let folder = knowledgeMapKeptCardsFolder else { return }
        map.cardsMayDiffer = true
        guard map.keepingCards == nil else { return }
        let file = KnowledgeMapKeptCards.fileURL(mapID: map.mapID, in: folder)
        map.keepingCards = Task { [logger] in
            while map.cardsMayDiffer {
                try? await Task.sleep(for: .seconds(1))
                map.cardsMayDiffer = false
                guard let cards = map.cardsToKeep else { continue }
                let last = map.cardsLastKept
                let kept = await Task.detached(priority: .utility) {
                    guard cards != last else { return true }
                    do {
                        try cards.write(to: file)
                        return true
                    } catch {
                        logger.error("Keeping a canvas's cards failed: \(error.localizedDescription)")
                        return false
                    }
                }.value
                if kept { map.cardsLastKept = cards }
            }
            map.keepingCards = nil
        }
    }

    /// Rebuilds a Canvas's cards from the library on this Mac, with each
    /// source's first highlight read in one query: `model`'s, else those of
    /// the window in scope (the key window's). The model is taken once, so a
    /// window that turns to another canvas or loses the key while this reads
    /// still gets its own cards. Each window's pane asks for its own when
    /// its signature moves (`knowledgeMapContentSignature(for:)`), which is
    /// how a library change reaches every window. One read of a canvas runs at
    /// a time, and one follows for all who asked meanwhile
    /// (`KnowledgeMapModel.readContent`).
    func refreshKnowledgeMapContent(for model: KnowledgeMapModel? = nil) async {
        let map = model ?? knowledgeMap
        await map.readContent { await self.readKnowledgeMapContent(for: map) }
    }

    /// The same for a pane whose signature moved, which nobody waits for: it
    /// lets the app rest after the last read. False when the signature moved
    /// again meanwhile, and the pane's next task has it.
    func refreshKnowledgeMapContentWhenRested(for map: KnowledgeMapModel) async -> Bool {
        let rest = map.contentReadRest
        if rest > 0 { try? await Task.sleep(for: .seconds(rest)) }
        guard !Task.isCancelled else { return false }
        await refreshKnowledgeMapContent(for: map)
        return !Task.isCancelled
    }

    private func readKnowledgeMapContent(for knowledgeMap: KnowledgeMapModel) async {
        // The Docs and sites are read by the first pane that needs them. A
        // launch that opens on a canvas has no other, and its slides came only
        // once something else read them, a sync most often.
        if !hasLoadedArtifactsOnce || artifactsReadFailed { await loadArtifacts() }
        let turn = knowledgeMap.beginContentRead()
        let libraryIsRead = knowledgeMapLibraryIsRead
        let sources = articles.filter { $0.status == .active && !$0.isHidden }
        var firstHighlights: [String: String] = [:]
        var clips: [SourceHighlight] = []
        let notebookSources: Set<String> = canvas(of: knowledgeMap)?.notebookID
            .flatMap { notebook(id: $0)?.approvedSourceIDs }
            .map { Set($0.map(canonicalSourceID)) } ?? []
        do {
            let highlights = try await storage.sourceHighlights(sourceIDs: sources.map(\.id))
            let placed = Set(knowledgeMap.layout.placements.keys), pending = knowledgeMap.pendingPassageIDs
            (firstHighlights, clips) = await Task.detached(priority: .userInitiated) {
                Self.knowledgeMapHighlights(highlights, placed: placed, pending: pending, notebookSources: notebookSources)
            }.value
        } catch {
            // A card shows without its highlight rather than the Map without
            // its cards; the failure is logged, not hidden.
            logger.error("Canvas could not read highlights: \(error.localizedDescription)")
        }
        await findPassagePages(for: clips, on: knowledgeMap)
        await loadKnowledgeMapPageShapes(for: knowledgeMap)
        let papersWithPages = await knowledgeMapPapersWithPages()
        await loadKnowledgeMapPageFaces(for: knowledgeMap, papersWithPages: papersWithPages)
        let captions = await knowledgeMapFigureCaptions(for: clips)
        var groupTitles: [String: String] = [:]
        var origins: [String: SourceArtwork.Origin] = [:]
        for group in Set(sources.compactMap(\.parentGroup)) {
            groupTitles[group] = groupDisplayTitle(group)
        }
        for (id, origin) in await SourceArtwork.origins(for: sources) {
            origins[KnowledgeMap.ItemRef(kind: .source, id: id).description] = origin
        }
        // Pictures of the Images library: drawn from their own files.
        let pictures = await knowledgeMapPictureCards(for: knowledgeMap)
        for picture in pictures {
            if let path = picture.path { origins[picture.ref] = .file(path) }
        }
        // The figures the library's sites mark: photographed from their pages
        // by the Canvas itself (`KnowledgeMapFigurePictures`), not from here.
        // A save starts another read. Never publish a snapshot assembled
        // across two revisions, even if the newer read has yet to finish.
        let generation = siteFilesGeneration
        let figures = await knowledgeMapFigureCards(for: knowledgeMap)
        guard generation == siteFilesGeneration, knowledgeMap.finishContentRead(turn) else { return }
        knowledgeMap.artworkOrigins = origins
        if knowledgeMap.clipPicture == nil {
            knowledgeMap.clipPicture = { [weak self] clip in await self?.knowledgeMapClipPicture(clip) }
        }
        if knowledgeMap.pagePicture == nil {
            knowledgeMap.pagePicture = { [weak self] sourceID, page in await self?.knowledgeMapPagePicture(sourceID: sourceID, page: page) }
        }
        await knowledgeMap.rebuildContent(from: KnowledgeMapLibrary(
            articles: sources,
            ideas: ideas,
            notebooks: notebooks,
            chats: reviewSessionLinks,
            artifacts: artifacts,
            firstHighlights: firstHighlights,
            groupTitles: groupTitles,
            unticked: notebookChatExclusions,
            clips: clips.sorted { $0.createdAt < $1.createdAt },
            passagePages: knowledgeMap.passagePages,
            pages: knowledgeMap.pageRefs.map { ref in
                KnowledgeMapPageCard(ref: ref, aspect: knowledgeMap.pageAspects[ref].flatMap { $0 > 0 ? $0 : nil })
            },
            captions: captions,
            canvases: knowledgeMapShortcutCanvases(for: knowledgeMap),
            pictures: pictures,
            figures: figures,
            libraryIsRead: libraryIsRead
        ), papersWithPages: papersWithPages)
        keepKnowledgeMapCards(of: knowledgeMap)
        shareKnowledgeMapCards(of: knowledgeMap)
        knowledgeMap.linkNotebookRegions()
        knowledgeMap.takeUntickedOffFrames(notebookChatExclusions)
    }

    /// Each source's first highlight, and the clips and passages that are
    /// cards, out of every highlight in the library.
    nonisolated private static func knowledgeMapHighlights(
        _ highlights: [String: [SourceHighlight]], placed: Set<String>, pending: Set<String>, notebookSources: Set<String>
    ) -> (first: [String: String], clips: [SourceHighlight]) {
        var first: [String: String] = [:], clips: [SourceHighlight] = []
        for (sourceID, list) in highlights {
            let quote = list.lazy
                .map { $0.quote.trimmingCharacters(in: .whitespacesAndNewlines) }
                .first { !$0.isEmpty }
            if let quote { first[sourceID] = String(quote.prefix(240)) }
            // Clips are filed under the id the source is shown by.
            for clip in list where ReaderClip.isClip(clip) {
                clips.append(ReaderClip.filed(clip, under: sourceID))
            }
            // A passage is a card once it is on a canvas, was just made for
            // one, or is in a source of the open canvas's notebook, whose
            // Library offers it. Not every highlight in the library.
            for mark in list where ReaderClip.isPassage(mark) {
                let ref = KnowledgeMap.ItemRef(kind: .clip, id: mark.id).description
                if placed.contains(ref) || pending.contains(mark.id) || notebookSources.contains(sourceID) {
                    clips.append(ReaderClip.filed(mark, under: sourceID))
                }
            }
        }
        return (first, clips)
    }

    /// The printed caption of the figure each clip was cut from, by highlight
    /// id: the words after its label ("Atlas of lysosomal changes during
    /// aging…"), read from the paper's figure index (a database read; no
    /// model and no PDF). A clip is its figure when its name starts with the
    /// figure's label ("Figure 2", "Figure 2B"); the longest label wins. A
    /// clip that names no figure has no caption.
    private func knowledgeMapFigureCaptions(for clips: [SourceHighlight]) async -> [String: String] {
        let bySource = await Task.detached(priority: .userInitiated) {
            Dictionary(grouping: clips.filter { ReaderClip.isClip($0) && ReaderClip.page(of: $0) != nil }, by: \.sourceID)
        }.value
        var read: [(clips: [SourceHighlight], figures: [PaperFigureRecord])] = []
        for (sourceID, group) in bySource {
            guard let figures = await loggedRead("paper figures", { try await storage.paperFigures(sourceID: sourceID) }), !figures.isEmpty else { continue }
            read.append((group, figures))
        }
        return await Task.detached(priority: .userInitiated) { [read] in Self.figureCaptions(read) }.value
    }

    nonisolated private static func figureCaptions(_ read: [(clips: [SourceHighlight], figures: [PaperFigureRecord])]) -> [String: String] {
        var captions: [String: String] = [:]
        for (clips, figures) in read {
            for clip in clips {
                let name = ReaderClip.title(of: clip).lowercased()
                guard let figure = figures
                    .filter({ name.hasPrefix($0.figureLabel.lowercased()) })
                    .max(by: { $0.figureLabel.count < $1.figureLabel.count })
                else { continue }
                let words = PaperWalkthroughWriting.displayCaption(
                    for: figure, in: figures,
                    label: \.figureLabel, pageIndex: \.pageIndex, caption: \.caption
                )
                if let title = PaperFigureCaptionTitle.title(from: words), !title.isEmpty {
                    captions[clip.id] = title
                }
            }
        }
        return captions
    }

    /// The page of each passage card whose mark has no page geometry, found
    /// by searching the paper's own PDF for its first words, once, off the
    /// main actor (reading the PDF may pull it down from iCloud).
    private func findPassagePages(for clips: [SourceHighlight], on knowledgeMap: KnowledgeMapModel) async {
        #if canImport(PDFKit)
        let wanted: [(id: String, quote: String, article: StudioArticle)] = clips.compactMap { clip in
            guard ReaderClip.isPassage(clip), clip.pdfAnchor == nil, knowledgeMap.passagePages[clip.id] == nil,
                  let article = articlesById[clip.sourceID] else { return nil }
            return (clip.id, clip.quote, article)
        }
        guard !wanted.isEmpty else { return }
        let found: [String: Int] = await Task.detached(priority: .utility) {
            // 0 is "searched, not found", so a refresh does not search again.
            var pages: [String: Int] = Dictionary(uniqueKeysWithValues: wanted.map { ($0.id, 0) })
            var documents: [String: PDFDocument] = [:]
            for item in wanted {
                // Resolving the path stats an iCloud-backed file: here, off the main actor.
                // A book chapter is searched in its own pages of the book's file.
                guard let location = item.article.pdfPages else { continue }
                let document = documents[location.cacheKey] ?? location.document()
                guard let document else { continue }
                documents[location.cacheKey] = document
                let words = item.quote.split(whereSeparator: \.isWhitespace).prefix(12).joined(separator: " ")
                guard !words.isEmpty,
                      let page = document.findString(words, withOptions: [.caseInsensitive]).first?.pages.first else { continue }
                let index = document.index(for: page)
                if index != NSNotFound { pages[item.id] = index + 1 }
            }
            return pages
        }.value
        for (id, page) in found { knowledgeMap.passagePages[id] = page }
        #endif
    }

    /// Writes the summaries the Map is missing: each cluster whose cards
    /// changed since its summary was written. Waits for the learner to stop
    /// moving things first, asks once for a burst of moves, and stops at the
    /// daily background AI cap.
    func refreshKnowledgeMapSummaries() async {
        let map = knowledgeMap
        let request = map.beginSummaryRequest()
        do { try await Task.sleep(for: .seconds(2)) } catch { return }
        // A cluster the cache holds a summary for needs no model call.
        await map.summaryCacheLoaded()
        guard map.isLatestSummaryRequest(request) else { return }
        let stale = map.staleClusters()
        guard !stale.isEmpty else { return }
        guard let config = KeychainService.resolveConfig(for: .mapSummaries) else {
            logger.info("Canvas summaries wait: \(KeychainService.backgroundAIUnavailableMessage(for: .mapSummaries) ?? "no Canvas Summaries model is set up")")
            return
        }
        guard await backgroundAIBudget.check().allowsBackgroundSpend else {
            logger.info("Canvas summaries wait for tomorrow: the daily background AI limit is reached")
            return
        }
        var start = 0
        while start < stale.count {
            let batch = Array(stale[start..<min(start + KnowledgeMapSummaries.clustersPerCall, stale.count)])
            start += batch.count
            do {
                let written = try await aiService.knowledgeMapClusterSummaries(batch, config: config)
                guard map.isLatestSummaryRequest(request) else { return }
                map.storeSummaries(written)
            } catch {
                logger.error("Canvas summaries failed: \(error.localizedDescription)")
                return
            }
        }
    }

    /// Writes the caption for what is on screen, once the learner has paused
    /// on it, when they asked for captions. A view seen before reuses its
    /// caption; panning on cancels the one being written.
    func refreshKnowledgeMapViewCaption() async {
        let map = knowledgeMap
        guard map.describesView else { return }
        let key = map.viewport.captionKey
        if let cached = map.cachedCaption(for: key) {
            map.viewCaption = cached
            return
        }
        do { try await Task.sleep(for: .milliseconds(1400)) } catch { return }
        let view = map.captionView()
        guard !view.cards.isEmpty || !view.regions.isEmpty else {
            map.viewCaption = nil
            return
        }
        guard let config = KeychainService.resolveConfig(for: .mapSummaries) else {
            map.viewCaption = KeychainService.backgroundAIUnavailableMessage(for: .mapSummaries)
                ?? "Set up AI in Settings to describe the view."
            return
        }
        guard await backgroundAIBudget.check().allowsBackgroundSpend else {
            map.viewCaption = "The daily background AI limit is reached; captions resume tomorrow."
            return
        }
        do {
            let caption = try await aiService.knowledgeMapViewCaption(view, config: config)
            guard !Task.isCancelled else { return }
            map.setCaption(caption, for: key)
        } catch {
            guard !Task.isCancelled else { return }
            logger.error("Canvas caption failed: \(error.localizedDescription)")
            map.viewCaption = "Could not describe this view: \(error.localizedDescription)"
        }
    }

    /// A card's double-click: a source opens in the Reader (a paper shown as
    /// its page at that page), a Doc where Docs open, an Idea in Ideas, a
    /// shortcut card opens that canvas, a chat opens beside the Canvas, a
    /// picture is shown where the Space lists Images.
    func openKnowledgeMapItem(_ ref: String, in windowState: StudioWindowState) async {
        if openForeignKnowledgeMapItem(ref, on: knowledgeMap(in: windowState)) { return }
        guard let item = KnowledgeMap.ItemRef(ref) else { return }
        switch item.kind {
        case .source:
            await selectArticle(item.id, in: windowState, revealingReader: true)
            requestReaderPassage(nil, page: knowledgeMap(in: windowState).layout.placements[ref]?.page, for: canonicalSourceID(item.id), in: windowState)
        case .doc:
            revealArtifact(item.id, in: windowState)
        case .idea:
            openIdeasInReader(in: windowState)
        case .clip:
            await openKnowledgeMapClip(item.id, in: windowState)
        case .page:
            if let parts = item.pageParts {
                await openKnowledgeMapPage(sourceID: parts.sourceID, page: parts.page, in: windowState)
            }
        case .canvas:
            // A canvas gone since the card was set down says so, and stays.
            refreshCanvasesFromRows()
            guard canvases.canvas(item.id) != nil else {
                showToast("That canvas is no longer there")
                return
            }
            openCanvas(item.id, in: windowState)
        case .chat:
            // As a mark's linked chat opens: the chat comes on screen beside
            // the Canvas, and the chat is the one resumed in it.
            inWindow(windowState) {
                revealChat(beside: .knowledgeMap)
                requestResumeReviewSession(item.id)
            }
        case .picture:
            windowState.spaceDestinationKey = SpaceDestination.images.key
            openArtifactsInReader(in: windowState)
        case .slide:
            // On the deck page, where its speaker notes are, never as a web page.
            if !showSlideOrDeck(item.id, in: windowState) { openKnowledgeMapFigure(ref, in: windowState) }
        case .figure:
            openKnowledgeMapFigure(ref, in: windowState)
        }
    }

    /// A canvas's card let go over a window with no canvas opens there: a slide
    /// in its deck, anything else as a double-click opens it.
    func openCarriedCard(_ ref: String, in windowState: StudioWindowState) async {
        if let item = KnowledgeMap.ItemRef(ref), item.kind == .slide || item.kind == .figure,
           showSlideOrDeck(item.id, in: windowState) { return }
        await openKnowledgeMapItem(ref, in: windowState)
    }

    /// ⌘⌫ on the Canvas: an Idea is archived (it leaves the plane and the open
    /// list, and Ideas holds it under Archived to bring back or delete for
    /// good: Ideas have no Trash of their own), and any other card is taken
    /// off the Canvas, as ⌫ does. Nothing else is deleted from the library.
    func deleteKnowledgeMapItems(_ refs: [String]) async {
        // The canvas they were deleted on: the key window may change while
        // an Idea is archived.
        let knowledgeMap = knowledgeMap
        guard !knowledgeMap.isReadOnly else { return }
        let items = refs.compactMap(KnowledgeMap.ItemRef.init)
        let ideaIDs = items.filter { $0.kind == .idea }.map(\.id)
        let others = items.filter { $0.kind != .idea }.map(\.description)
        // On a shared canvas an Idea leaves the plane for everyone; only its holder has it to archive.
        knowledgeMap.unplace(knowledgeMap.shared == nil ? others : items.map(\.description))
        for id in ideaIDs {
            guard let idea = ideas.first(where: { $0.id == id }), idea.status == .open else { continue }
            await setIdeaStatus(ideaID: id, status: .archived)
        }
        knowledgeMap.selection.removeAll { ref in refs.contains(ref) }
    }

    /// What a drop from elsewhere in the app puts on the Map: the sources and
    /// Docs dragged, and for a notebook its ticked sources and what it made, under a
    /// region that is the notebook's frame (named after it, linked to it) when
    /// the notebook is all that was dropped.
    func knowledgeMapDrop(sourceIDs: [String], docIDs: [String], notebookIDs: [String], on model: KnowledgeMapModel? = nil) -> (refs: [String], regionName: String?, notebookID: String?) {
        let knowledgeMap = model ?? self.knowledgeMap
        var refs: [String] = []
        var seen: Set<String> = []
        func add(_ ref: KnowledgeMap.ItemRef) {
            let key = ref.description
            if seen.insert(key).inserted { refs.append(key) }
        }
        for id in sourceIDs { add(.init(kind: .source, id: canonicalSourceID(id))) }
        for id in docIDs { add(.init(kind: .doc, id: id)) }
        var droppedNotebooks: [LearningGoalRecord] = []
        for id in notebookIDs {
            guard let notebook = notebook(id: id) else { continue }
            droppedNotebooks.append(notebook)
            let unticked = notebookChatExclusions[id] ?? []
            for sourceID in notebook.approvedSourceIDs where !unticked.contains(sourceID) { add(.init(kind: .source, id: sourceID)) }
            for artifact in artifacts where artifact.homeNotebookID == id || artifact.linkedNotebookIDs.contains(id) {
                add(.init(kind: .doc, id: artifact.id))
            }
        }
        let framed = sourceIDs.isEmpty && docIDs.isEmpty && droppedNotebooks.count == 1 ? droppedNotebooks.first : nil
        return (refs.filter { knowledgeMap.nodesByRef[$0] != nil }, framed.map { NotebookTitle($0.title).text }, framed?.id)
    }

    /// Sources or Docs dropped on a placed Idea become its evidence: linked
    /// to the Idea (listed in Ideas too), and drawn under it on the Map.
    func linkKnowledgeMapEvidence(ideaRef: String, refs: [String]) async {
        guard let idea = KnowledgeMap.ItemRef(ideaRef), idea.kind == .idea else { return }
        // The canvas the drop was made on, kept across the awaits.
        let knowledgeMap = knowledgeMap
        let items = refs.compactMap(KnowledgeMap.ItemRef.init)
        // A clip dropped on an Idea links the paper it was cut from as the
        // Idea's evidence, and is set down just under the Idea, side by side:
        // the figure beside the thought it bears on.
        let clipRefs = items.filter { $0.kind == .clip }.map(\.description)
        let clipSources = items.filter { $0.kind == .clip }.compactMap { knowledgeMap.clips[$0.id]?.sourceID }
        let sourceIDs = items.filter { $0.kind == .source }.map(\.id) + clipSources
        let docIDs = items.filter { $0.kind == .doc }.map(\.id)
        if !sourceIDs.isEmpty { await linkIdea(ideaID: idea.id, kind: .source, targetIDs: Array(Set(sourceIDs)).sorted()) }
        if !docIDs.isEmpty { await linkIdea(ideaID: idea.id, kind: .artifact, targetIDs: docIDs) }
        await refreshKnowledgeMapContent(for: knowledgeMap)
        if !clipRefs.isEmpty, let spot = knowledgeMap.layout.placements[ideaRef] {
            let y = spot.y + KnowledgeMap.cardHeight + 30
            knowledgeMap.place(clipRefs.enumerated().map { index, ref in
                (ref: ref, x: spot.x + Double(index) * (KnowledgeMap.cardWidth + 30), y: y)
            })
        }
    }

    /// Writes a note where the learner clicked: an Idea (the learner's own
    /// thought, listed in Ideas too) placed on the Map at that spot.
    func createKnowledgeMapNote(_ text: String, at spot: (x: Double, y: Double), on model: KnowledgeMapModel? = nil) async {
        // The canvas written on: another may be opened while the Idea is made,
        // and the note belongs where it was written.
        let canvas = model ?? knowledgeMap
        guard let idea = await createIdea(title: text) else { return }
        await refreshKnowledgeMapContent(for: canvas)
        canvas.place([(ref: KnowledgeMap.ItemRef(kind: .idea, id: idea.id).description, x: spot.x, y: spot.y)])
    }

    /// What `createKnowledgeMapIdea` made: the card's ref, and whether it was made
    /// empty for the learner to type into (the title it wears until then is
    /// `knowledgeMapNewIdeaTitle`, and the page forgets it if it is left empty).
    struct KnowledgeMapNewIdea: Equatable {
        var ref: String
        var fresh: Bool
    }

    /// The title an Idea made empty for typing wears until it is written: an
    /// Idea needs at least a few words.
    static let knowledgeMapNewIdeaTitle = "New idea"

    /// A new Idea from the Canvas's own editor (the words the learner wrote on
    /// the plane), a mind map's Return or Tab (empty, for typing into), or an
    /// option-drag copy of another Idea: made, placed at `spot`, and, in a mind
    /// map, joined to its parent by a branch.
    ///
    /// - `parentRef`: the Idea it hangs from; it is set a column to the right of
    ///   it, after the parent's other children, and the branch is drawn.
    /// - `after`: the Idea it follows (a sibling in a mind map): set just under
    ///   it in the order the tree reads, which is the order of the stored spots.
    /// - `regionID`: the region it is in, grown to hold it.
    /// - `copyOf`: an Idea whose title and note it takes.
    @discardableResult
    func createKnowledgeMapIdea(
        title: String,
        note: String?,
        at spot: (x: Double, y: Double),
        parentRef: String? = nil,
        after: String? = nil,
        regionID: String? = nil,
        copyOf: String? = nil,
        on model: KnowledgeMapModel? = nil
    ) async -> KnowledgeMapNewIdea? {
        let map = model ?? knowledgeMap
        var words = (title: title, note: note)
        if let copyOf, let source = KnowledgeMap.ItemRef(copyOf), source.kind == .idea,
           let idea = ideas.first(where: { $0.id == source.id }) {
            words = (idea.title, idea.notes)
        }
        let fresh = IdeaRecord.normalizedTitle(words.title).isEmpty
        let written = words.note?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard let idea = await createIdea(
            title: fresh ? Self.knowledgeMapNewIdeaTitle : words.title,
            notes: written.isEmpty ? nil : written
        ) else { return nil }
        await refreshKnowledgeMapContent(for: map)
        let ref = KnowledgeMap.ItemRef(kind: .idea, id: idea.id).description
        var x = spot.x, y = spot.y
        if let parentRef, let parent = map.layout.placements[parentRef] {
            x = parent.x + (parent.w ?? KnowledgeMap.cardWidth) + 60
            let below = map.treeChildren(of: parentRef).compactMap { map.layout.placements[$0]?.y }
            y = (below.max() ?? (parent.y - 1)) + 1
        } else if let after, let before = map.layout.placements[after] {
            x = before.x
            y = before.y + 0.5
        }
        map.place([(ref: ref, x: x, y: y)])
        if let parentRef { _ = map.addEdge(from: parentRef, to: ref, label: "", tree: true) }
        if let regionID { map.growRegion(regionID, toHold: [ref]) }
        return KnowledgeMapNewIdea(ref: ref, fresh: fresh)
    }

    /// **Ask in Chat**: opens a fresh chat beside the Canvas with the cards as
    /// its context: a chip each over the composer and a line each for the
    /// model (`KnowledgeMapChatContext`), the text of the sources among them
    /// loaded at once, and nothing typed in the composer.
    func requestChatAboutKnowledgeMapSelection(_ refs: [String]) {
        let cards = knowledgeMapChatCards(refs)
        let handOff = KnowledgeMapChatCards(
            windowID: activeWindowState.id,
            canvasID: knowledgeMap.mapID,
            canvasName: openCanvasName,
            cards: cards,
            replaces: true
        )
        openChatBesideKnowledgeMap(
            draft: nil,
            sourceIDs: knowledgeMapChatSourceIDs(cards),
            selection: refs,
            cards: handOff
        )
        showToast(Self.addedToChatMessage(refs.count == 1 ? "Card" : "Selection", elsewhere: chatRequestElsewhereNotice))
    }
}
