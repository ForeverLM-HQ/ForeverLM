// A place's tabs: any number of each, every one on a page of its own.

import Foundation

/// The tabs of one place in a window's strip. A place (`StudioCenterTab`) is
/// drawn once, by one view, on what the window state holds for it; that made
/// it one tab, and a second deck took the first one's place (product owner,
/// 2027-01-02: "we need arbitrarily many open tabs out of each type"). So each
/// tab keeps the page it shows while it waits, and the one in front lives in
/// the window state itself, as ever. Chat has its own (`StudioAssistantSessionStore.ChatTab`),
/// and so has the Browser, in its pane.
struct StudioPageTabs: Codable, Equatable {
    /// A place, and its pane where it can stand in several.
    struct Key: Codable, Hashable {
        let place: StudioCenterTab
        var pane: UUID?

        init(_ place: StudioCenterTab, in pane: UUID?) {
            self.place = place
            self.pane = place.canStandInSeveralPanes ? pane : nil
        }

        /// The key after a restart, `panes` naming the panes of then as they
        /// are now. One kept before its place could stand in several panes
        /// names none: the pane the place is open in.
        func resumed(in groups: [StudioCenterTabGroups.Group], panes: [UUID: UUID]) -> Key {
            let now = pane.map { panes[$0] ?? $0 }
            return Key(place, in: now ?? (groups.first { $0.openTabs.contains(place) } ?? groups.first { $0.tabs.contains(place) })?.id)
        }
    }

    struct Tab: Codable, Equatable, Identifiable {
        var id = UUID()
        /// What it was left showing; out of date for the tab in front.
        var page: StudioTabPage?
    }

    /// The tab in front of a place at one moment, for ‹ and › (`StudioWindowPlace`).
    struct Front: Codable, Equatable {
        var key: Key
        var id: UUID
        /// What it showed, where the window's place does not say.
        var page: StudioTabPage?
    }

    /// The places that can have several tabs here.
    static let places: Set<StudioCenterTab> = [
        .artifacts, .reader, .secondaryReader, .notepad, .sites, .knowledgeMap, .atlas, .courses, .plugins, .memory, .library,
    ]

    var key: Key
    private(set) var tabs: [Tab]
    private(set) var frontID: UUID
    /// The tab the place had before it had several: what ‹ means by it in a
    /// step from then.
    private(set) var originID: UUID

    init(_ key: Key) {
        let first = Tab()
        self.key = key
        tabs = [first]
        frontID = first.id
        originID = first.id
    }

    /// The tab in front leaves, on `page`.
    mutating func park(_ page: StudioTabPage?) {
        guard let index = tabs.firstIndex(where: { $0.id == frontID }) else { return }
        tabs[index].page = page
    }

    /// Another tab, in front, right after the one that was.
    mutating func add(id: UUID = UUID()) {
        let index = tabs.firstIndex { $0.id == frontID }
        tabs.insert(Tab(id: id), at: index.map { $0 + 1 } ?? tabs.count)
        frontID = id
    }

    /// Puts a tab in front, one closed since too, and says what it was left on.
    mutating func turn(to id: UUID) -> StudioTabPage? {
        guard let tab = tabs.first(where: { $0.id == id }) else {
            add(id: id)
            return nil
        }
        frontID = id
        return tab.page
    }

    /// Takes a tab out. The one in front gives way to its right neighbour,
    /// else its left: true when it was in front.
    mutating func close(_ id: UUID) -> Bool {
        guard tabs.count > 1, let index = tabs.firstIndex(where: { $0.id == id }) else { return false }
        tabs.remove(at: index)
        guard frontID == id else { return false }
        frontID = tabs[min(index, tabs.count - 1)].id
        return true
    }

    mutating func move(_ id: UUID, to target: UUID) {
        guard let from = tabs.firstIndex(where: { $0.id == id }), let to = tabs.firstIndex(where: { $0.id == target }), from != to else { return }
        tabs.insert(tabs.remove(at: from), at: to)
    }

    var frontPage: StudioTabPage? { tabs.first { $0.id == frontID }?.page }
}

/// What a tab of a place shows.
enum StudioTabPage: Codable, Equatable {
    /// A stay at one place of the Space: a deck, a list, Pages.
    case space(key: String, visitID: UUID)
    /// The Reader's source and those behind it, or the web page over it.
    case source(StudioWindowState.ReaderVisit?, back: [StudioWindowState.ReaderVisit], web: StudioExternalReaderPage?)
    /// A side reader's.
    case sideSource(String?, back: [String])
    case artifact(StudioArtifactPage)
    case canvas(StudioWindowContent.Canvas)
    case atlas(Atlas, focus: String?)
    case course(String?)
    case plugin(String?)
    case memory(notebookID: String?, section: String)
    case library(tab: StudioSidebarTab, showsRecent: Bool, search: String)
}

/// What a Pages or Sites pane shows: a page, or with none open the Space's
/// list at `listKey`.
struct StudioArtifactPage: Codable, Equatable {
    var artifactID: String?
    var listKey: String
}

/// Where the Space stands in one pane (`StudioWindowState.sideSpaces`).
struct StudioSideSpace: Codable, Equatable {
    var key = "all"
    /// The stay there, as `StudioWindowState.spaceVisitID`.
    var visitID = UUID()
}

/// The Space's own place while a Pages pane, which draws the same lists over
/// the same key, shows another.
struct StudioSpaceBehind: Codable, Equatable {
    var key: String
    var visitID: UUID
    /// The key Pages turned the window to.
    var over: String
}

// MARK: - A window's

extension StudioWindowState {
    func pageTabs(of place: StudioCenterTab, in pane: UUID?) -> StudioPageTabs? {
        let key = StudioPageTabs.Key(place, in: pane)
        return pageTabs.first { $0.key == key }
    }

    /// Whether `place` has more than one tab in `pane`'s strip.
    func hasSeveralPageTabs(_ place: StudioCenterTab, in pane: UUID?) -> Bool {
        (pageTabs(of: place, in: pane)?.tabs.count ?? 0) > 1
    }

    /// What `place` shows now; nil where nothing is known of it.
    func pageShown(by place: StudioCenterTab, in pane: UUID?) -> StudioTabPage? {
        switch place {
        case .artifacts:
            let stay = spaceStay(in: pane)
            return .space(key: stay.key, visitID: stay.visitID)
        case .reader:
            return .source(currentReaderVisit, back: readerBackVisits, web: externalReaderPage)
        case .secondaryReader:
            guard let pane else { return nil }
            return .sideSource(sideReaderSources[pane], back: sideReaderBackSources[pane] ?? [])
        case .notepad, .sites:
            let key = StudioPageTabs.Key(place, in: pane)
            return (pageAsks[key] ?? artifactPages[key]).map { .artifact($0) }
        case .knowledgeMap:
            return canvasIfMade.map { .canvas(.init(id: $0.mapID, view: $0.viewport)) }
        case .atlas:
            return atlas.current.map { .atlas($0, focus: atlas.focusID) }
        case .courses:
            return .course(coursePageID)
        case .plugins:
            return .plugin(pluginsLocation.pluginPage?.rawValue)
        case .memory:
            if case .notebook(let id) = memoryPaneScope { return .memory(notebookID: id, section: memoryPaneSection.rawValue) }
            return .memory(notebookID: nil, section: memoryPaneSection.rawValue)
        case .library:
            return .library(tab: sidebarStore.sidebarTab, showsRecent: sidebarStore.showsRecent, search: sidebarStore.searchText)
        default:
            return nil
        }
    }

    /// Shows `page` in `place`, all but what needs the library: a source's
    /// text and a canvas (`StudioViewModel.showPage`).
    func showPage(_ page: StudioTabPage, in place: StudioCenterTab, pane: UUID?) {
        switch page {
        case .space(let key, let visitID):
            returnToSpace(key, visitID: visitID, in: pane)
        case .source(let visit, let back, let web):
            showReaderVisit(visit, back: back)
            externalReaderPage = web
        case .sideSource(let source, let back):
            if let pane { resumeSideReader(inPane: pane, source: source, back: back) }
        case .artifact(let page):
            pageAsks[.init(place, in: pane)] = page
            if let id = page.artifactID { noteReturn(toArtifact: id) }
        case .canvas:
            break
        case .atlas(let shown, let focus):
            atlas.show(shown, focus: focus)
        case .course(let id):
            if coursePageID != id { coursePageID = id }
        case .plugin(let raw):
            let location = raw.flatMap(PluginPage.init(rawValue:)).map { PluginsPlaceLocation.plugin($0) } ?? .directory
            if pluginsLocation != location { pluginsLocation = location }
        case .memory(let notebookID, let section):
            memoryPaneScope = notebookID.map { .notebook($0) } ?? .allNotebooks
            memoryPaneSection = MemoryPaneSection(rawValue: section) ?? .review
        case .library(let tab, let showsRecent, let search):
            sidebarStore.sidebarTab = tab
            sidebarStore.showsRecent = showsRecent
            sidebarStore.searchText = search
        }
    }

    /// Another tab of `place`, in front: the one that was keeps its page. The
    /// new one shows the same until the caller shows it something; a side
    /// reader, nothing.
    func addPageTab(to place: StudioCenterTab, in pane: UUID?) {
        guard StudioPageTabs.places.contains(place) else { return }
        let page = pageShown(by: place, in: pane)
        changePageTabs(of: .init(place, in: pane)) {
            $0.park(page)
            $0.add()
        }
        // Its own way back, not the one of the tab beside it.
        if place == .secondaryReader, let pane { resumeSideReader(inPane: pane, source: nil, back: []) }
    }

    /// Puts the tab `id` of `place` in front, parking the one that was, and
    /// says what it was left on, for the caller to show.
    func turnPageTab(to id: UUID, of place: StudioCenterTab, in pane: UUID?) -> StudioTabPage? {
        let page = pageShown(by: place, in: pane)
        var next: StudioTabPage?
        changePageTabs(of: .init(place, in: pane)) {
            $0.park(page)
            next = $0.turn(to: id)
        }
        return next
    }

    /// Closes one of several tabs; answers what the place shows next when the
    /// closed one was in front.
    func closePageTab(_ id: UUID, of place: StudioCenterTab, in pane: UUID?) -> StudioTabPage? {
        var next: StudioTabPage?
        changePageTabs(of: .init(place, in: pane)) {
            if $0.close(id) { next = $0.frontPage }
        }
        return next
    }

    func movePageTab(_ id: UUID, to target: UUID, of place: StudioCenterTab, in pane: UUID?) {
        changePageTabs(of: .init(place, in: pane)) { $0.move(id, to: target) }
    }

    private func changePageTabs(of key: StudioPageTabs.Key, _ change: (inout StudioPageTabs) -> Void) {
        if let index = pageTabs.firstIndex(where: { $0.key == key }) {
            change(&pageTabs[index])
        } else {
            var tabs = StudioPageTabs(key)
            change(&tabs)
            pageTabs.append(tabs)
        }
    }

    /// `place` leaves `pane` for one where it is not open, with all its tabs.
    func carryPageTabs(of place: StudioCenterTab, from pane: UUID, to newPane: UUID) {
        pageTabs.removeAll { $0.key == .init(place, in: newPane) }
        guard let index = pageTabs.firstIndex(where: { $0.key == .init(place, in: pane) }) else { return }
        pageTabs[index].key = .init(place, in: newPane)
    }

    // MARK: The Space in each pane

    /// The place the Space of `pane` is on: its own, or the window's.
    func spaceStay(in pane: UUID?) -> StudioSideSpace {
        if let pane, let space = sideSpaces[pane] { return space }
        if let spaceBehind { return .init(key: spaceBehind.key, visitID: spaceBehind.visitID) }
        return .init(key: spaceDestinationKey, visitID: spaceVisitID)
    }

    /// The pane whose Space a request by name reaches, the one
    /// `StudioCenterTabGroups.activating` brings forward; nil with none open.
    var spacePane: UUID? {
        centerTabGroups.openIndex(of: .artifacts, focusedGroupID: focusedGroupID).map { centerTabGroups.groups[$0].id }
    }

    /// The places of every Space in front, in the panes' order.
    var visibleSpaceKeys: [String] {
        centerTabGroups.groups.filter { $0.activeTab == .artifacts }.map { spaceStay(in: $0.id).key }
    }

    /// The decks on screen.
    var visibleDeckIDs: [String] { visibleSpaceKeys.compactMap { SpaceDestination(key: $0).deckID } }

    /// Whether the Space on the window's own place is in front.
    var showsOwnSpace: Bool {
        centerTabGroups.groups.contains { $0.activeTab == .artifacts && sideSpaces[$0.id] == nil }
    }

    /// Whether what is asked of the Space is for the one in `pane`; nil for a
    /// view that is in none, such as a Pages pane's list.
    func spaceTakesAsks(in pane: UUID?) -> Bool {
        guard let pane, let spacePane else { return true }
        return pane == spacePane
    }

    /// A place already in front in one of several panes is asked for there,
    /// unless the learner was last in another Space.
    func focusSpace(showing key: String) {
        guard spacePane != focusedGroupID, let pane = centerTabGroups.groups.first(where: { $0.activeTab == .artifacts && spaceStay(in: $0.id).key == key }),
              pane.id != spacePane else { return }
        focusedGroupID = pane.id
    }

    /// The Spaces of a restart take their panes, and their places once those
    /// are read (`finishSideSpace`).
    func resumeSideSpaces(_ spaces: [UUID: StudioSideSpace]) {
        sideSpaces = spaces.mapValues { StudioSideSpace(visitID: $0.visitID) }
        settleSideSpaces()
    }

    /// Not over a place chosen meanwhile.
    func finishSideSpace(_ space: StudioSideSpace, in pane: UUID) {
        guard let now = sideSpaces[pane], now.visitID == space.visitID, now != space else { return }
        sideSpaces[pane] = space
    }

    /// A Pages or Sites pane shows the Space's list at `key`. A Space tab
    /// waiting behind it, or beside it, keeps the place it was on.
    func turnPagesList(to key: String) {
        guard spaceDestinationKey != key else { return }
        let groups = centerTabGroups.groups
        if spaceBehind != nil {
            spaceBehind?.over = key
        } else if let own = groups.first(where: { $0.openTabs.contains(.artifacts) && sideSpaces[$0.id] == nil }) {
            if own.activeTab == .artifacts {
                sideSpaces[own.id] = .init(key: spaceDestinationKey, visitID: spaceVisitID)
            } else {
                spaceBehind = .init(key: spaceDestinationKey, visitID: spaceVisitID, over: key)
            }
        }
        spaceDestinationKey = key
    }

    /// The Space goes to `key`: the one in `pane`, or asked for by name, the
    /// one that comes forward for it (`spacePane`).
    func turnSpace(to key: String, in pane: UUID? = nil) {
        if let pane = pane ?? spacePane, let space = sideSpaces[pane] {
            if space.key != key { sideSpaces[pane] = .init(key: key) }
            return
        }
        if spaceBehind != nil { spaceBehind = nil }
        if spaceDestinationKey != key { spaceDestinationKey = key }
    }

    /// Lets go of the tabs of panes that are gone.
    func prunePageTabs() {
        let panes = centerTabGroups.groups
        let stands: (StudioPageTabs.Key) -> Bool = { key in
            guard let pane = key.pane else { return true }
            return panes.contains { $0.id == pane && $0.tabs.contains(key.place) }
        }
        let kept = pageTabs.filter { stands($0.key) }
        if kept.count != pageTabs.count { pageTabs = kept }
        let pages = artifactPages.filter { stands($0.key) }
        if pages.count != artifactPages.count { artifactPages = pages }
        let asks = pageAsks.filter { stands($0.key) }
        if asks.count != pageAsks.count { pageAsks = asks }
    }

    // MARK: Over a restart

    /// Every place with several tabs, the one in front on what it shows now.
    var pageTabsForRestart: [StudioPageTabs]? {
        let several = pageTabs.filter { $0.tabs.count > 1 }.map { tabs in
            var tabs = tabs
            tabs.park(pageShown(by: tabs.key.place, in: tabs.key.pane))
            return tabs
        }
        return several.isEmpty ? nil : several
    }

    /// Puts them back, `panes` naming the panes of then as they are now.
    func resumePageTabs(_ tabs: [StudioPageTabs], panes: [UUID: UUID]) {
        pageTabs = tabs.map { tabs in
            var tabs = tabs
            tabs.key = tabs.key.resumed(in: centerTabGroups.groups, panes: panes)
            return tabs
        }
        // What a restart does not put back in its own way.
        for tabs in pageTabs where [.atlas, .memory, .library, .notepad, .sites].contains(tabs.key.place) {
            if let page = tabs.frontPage { showPage(page, in: tabs.key.place, pane: tabs.key.pane) }
        }
    }
}

// MARK: - Opening, choosing, closing and moving

extension StudioViewModel {
    /// Shows a tab's page in `place`.
    func showPage(_ page: StudioTabPage, in place: StudioCenterTab, pane: UUID?, of window: StudioWindowState) {
        window.showPage(page, in: place, pane: pane)
        switch page {
        case .source(let visit?, _, let web):
            guard articlesById[visit.sourceID] != nil else { return }
            Task {
                guard window.readerArticleID == visit.sourceID else { return }
                await selectArticle(visit.sourceID, in: window, returning: true)
                if window.readerArticleID == visit.sourceID { window.externalReaderPage = web }
            }
        case .canvas(let canvas):
            returnToCanvas(canvas.id, in: window, at: canvas.width > 0 ? canvas.view : nil)
        case .artifact(let page):
            guard place == .notepad else { return }
            let scope = page.artifactID.flatMap { docsCanvasScope(for: $0, in: window) }
            if window.artifactCanvasNotebookID != scope { window.artifactCanvasNotebookID = scope }
        default:
            break
        }
    }

    /// A strip's +: another tab of `place`, on its first page, whatever the
    /// ones already open show (product owner, 2027-01-02: "when i click space
    /// it just goes to the slide deck that's already open"). A place that is
    /// not open opens in the pane at `groupIndex`; one that stands once in a
    /// window gets its tab where it stands.
    func openNewTab(of place: StudioCenterTab, inPaneAt groupIndex: Int, in window: StudioWindowState) {
        let groups = window.centerTabGroups.groups
        guard !BetaFeatures.unofferedCenterTabs.contains(place), groups.indices.contains(groupIndex) else { return }
        let pane = groups[groupIndex]
        var place = place
        // The window's Reader in another pane: this pane gets a side reader.
        if place == .reader, !pane.openTabs.contains(.reader),
           pane.openTabs.contains(.secondaryReader) || groups.contains(where: { $0.openTabs.contains(.reader) }) {
            place = .secondaryReader
        }
        guard let standing = pageTabPane(of: place, preferring: pane.id, in: window) else {
            if place == .secondaryReader {
                window.resumeSideReader(inPane: pane.id, source: nil, back: [])
                receiveCenterTab(place, arriving: .strip(group: groupIndex, position: .max), in: window)
                return
            }
            // Beside another Space it opens as another tab of that one would.
            let first: StudioTabPage? = window.spacePane == nil ? .space(key: SpaceDestination.all.key, visitID: UUID()) : firstPage(of: place, in: window)
            replaceCenterPane(at: groupIndex, with: place, in: window)
            if place == .artifacts, let first {
                window.focusedGroupID = pane.id
                window.showPage(first, in: place, pane: pane.id)
            }
            return
        }
        if StudioPageTabs.places.contains(place) {
            if place == .reader { window.pinReaderSelection(to: selectedArticleId) }
            let first = firstPage(of: place, in: window)
            window.addPageTab(to: place, in: standing)
            if let first { showPage(first, in: place, pane: standing, of: window) }
        }
        window.focusedGroupID = standing
        activateCenterTab(place, in: window)
    }

    /// The pane `place` is open in: `pane` itself where it can stand in
    /// several. Nil when it is not open.
    private func pageTabPane(of place: StudioCenterTab, preferring pane: UUID?, in window: StudioWindowState) -> UUID? {
        let open = window.centerTabGroups.groups.filter { $0.openTabs.contains(place) }
        let preferred = open.first { $0.id == pane }
        return (place.canStandInSeveralPanes && pane != nil ? preferred : preferred ?? open.first)?.id
    }

    /// What a new tab of `place` opens on. Beside a deck the Space opens on
    /// the decks, so another one is a click away.
    func firstPage(of place: StudioCenterTab, in window: StudioWindowState) -> StudioTabPage? {
        switch place {
        case .artifacts:
            guard case .space(let key, _)? = window.pageShown(by: .artifacts, in: window.spacePane) else { return nil }
            let shown = SpaceDestination(key: key)
            let first: SpaceDestination = shown.deckID != nil || shown == .slides ? .slides : .all
            return .space(key: first.key, visitID: UUID())
        case .reader: return .source(nil, back: [], web: nil)
        case .secondaryReader: return .sideSource(nil, back: [])
        case .notepad: return .artifact(.init(artifactID: nil, listKey: SpaceDestination.pages.key))
        case .sites: return .artifact(.init(artifactID: nil, listKey: SpaceDestination.sites.key))
        case .courses: return .course(nil)
        case .plugins: return .plugin(nil)
        case .memory: return .memory(notebookID: nil, section: MemoryPaneSection.review.rawValue)
        case .library:
            return .library(tab: window.sidebarStore.sidebarTab, showsRecent: window.sidebarStore.showsRecent, search: "")
        default: return nil
        }
    }

    /// Makes room for something about to be shown in `place` by the ordinary
    /// route, without it taking the page that is there: Open in New Tab.
    func prepareNewTab(of place: StudioCenterTab, in window: StudioWindowState) {
        let pane = pageTabPane(of: place, preferring: window.focusedGroupID, in: window)
            ?? pageTabPane(of: place, preferring: nil, in: window)
        guard let pane else { return }
        if place == .reader { window.pinReaderSelection(to: selectedArticleId) }
        window.addPageTab(to: place, in: pane)
        switch place {
        // Its own way back, and its own stay, even at the page beside it.
        case .reader: window.showPage(.source(nil, back: [], web: nil), in: place, pane: pane)
        case .artifacts: window.returnToSpace(window.spaceStay(in: pane).key, visitID: UUID(), in: pane)
        default: break
        }
        window.focusedGroupID = pane
    }

    /// Puts a tab of `place` in front of the others there.
    func bringPageTabForward(_ id: UUID, of place: StudioCenterTab, in pane: UUID?, of window: StudioWindowState) {
        guard let tabs = window.pageTabs(of: place, in: pane), tabs.frontID != id, tabs.tabs.contains(where: { $0.id == id }) else { return }
        if place == .reader { window.pinReaderSelection(to: selectedArticleId) }
        if let page = window.turnPageTab(to: id, of: place, in: pane) { showPage(page, in: place, pane: pane, of: window) }
    }

    /// A click on a tab of `place` in the strip of the pane `pane`.
    func selectPageTab(_ id: UUID, of place: StudioCenterTab, in pane: UUID, of window: StudioWindowState) {
        bringPageTabForward(id, of: place, in: pane, of: window)
        selectTab(of: place, in: pane, of: window)
    }

    /// A click on the one tab of `place` there.
    func selectTab(of place: StudioCenterTab, in pane: UUID, of window: StudioWindowState) {
        // A list in a Pages tab comes back as its own, not as the one the
        // Space went to since.
        if let page = window.artifactPages[.init(place, in: pane)], page.artifactID == nil,
           let group = window.centerTabGroups.groups.first(where: { $0.id == pane }), group.activeTab != place,
           window.pageAsks[.init(place, in: pane)] == nil {
            window.pageAsks[.init(place, in: pane)] = page
        }
        window.focusedGroupID = pane
        activateCenterTab(place, in: window)
    }

    /// The × of a tab of `place`: that page alone when there are others.
    func closePageTab(_ id: UUID, of place: StudioCenterTab, in pane: UUID, of window: StudioWindowState) {
        guard window.hasSeveralPageTabs(place, in: pane) else {
            closeCenterTab(place, fromGroup: pane, in: window)
            return
        }
        if let page = window.closePageTab(id, of: place, in: pane) { showPage(page, in: place, pane: pane, of: window) }
    }

    /// Closes the page `place` shows when other tabs of it are behind: false
    /// when it is the only one, and the place itself is to close.
    func closeFrontPageTab(of place: StudioCenterTab, in pane: UUID, of window: StudioWindowState) -> Bool {
        guard window.hasSeveralPageTabs(place, in: pane), let tabs = window.pageTabs(of: place, in: pane) else { return false }
        closePageTab(tabs.frontID, of: place, in: pane, of: window)
        return true
    }

    /// Opens `place` in the pane at `groupIndex`, in another tab when the pane
    /// has it open. Returns the pane.
    private func land(_ place: StudioCenterTab, inPaneAt groupIndex: Int, position: Int, in window: StudioWindowState) -> UUID? {
        let groups = window.centerTabGroups.groups
        guard groups.indices.contains(groupIndex) else { return nil }
        if groups[groupIndex].openTabs.contains(place) { window.addPageTab(to: place, in: groups[groupIndex].id) }
        return receiveCenterTab(place, arriving: .strip(group: groupIndex, position: position), in: window)
    }

    /// The page in front of `place` goes to another pane by itself, the other
    /// tabs staying: for a place that can stand beside itself. False when the
    /// whole place is to move. `landing` opens the place it becomes there.
    func peelPageTab(
        of place: StudioCenterTab, from pane: UUID, in window: StudioWindowState, landing: (StudioCenterTab) -> UUID?
    ) -> Bool {
        guard window.hasSeveralPageTabs(place, in: pane), let copy = place.splitCopy else { return false }
        if place == .reader { window.pinReaderSelection(to: selectedArticleId) }
        guard let page = window.pageShown(by: place, in: pane) else { return false }
        var moved = page
        if case .source(let visit, let back, let web) = page {
            // A side reader shows no web page.
            guard web == nil else { return false }
            moved = .sideSource(visit?.sourceID, back: back.map(\.sourceID))
        }
        _ = closeFrontPageTab(of: place, in: pane, of: window)
        guard let newPane = landing(copy) else { return true }
        showPage(moved, in: copy, pane: newPane, of: window)
        return true
    }

    /// `peelPageTab` onto the strip of the pane at `groupIndex`.
    func peelPageTab(of place: StudioCenterTab, from pane: UUID, toPaneAt groupIndex: Int, position: Int, in window: StudioWindowState) -> Bool {
        peelPageTab(of: place, from: pane, in: window) { land($0, inPaneAt: groupIndex, position: position, in: window) }
    }

    /// `peelPageTab` into a new pane at `index`, or at the pane limit into the
    /// one at that end.
    func peelPageTab(of place: StudioCenterTab, from pane: UUID, toNewPaneAt index: Int, in window: StudioWindowState) -> Bool {
        peelPageTab(of: place, from: pane, in: window) { copy in
            var layout = window.centerTabGroups
            guard layout.canCreateDraggedGroup else {
                return land(copy, inPaneAt: index == 0 ? 0 : layout.groups.count - 1, position: .max, in: window)
            }
            let new = StudioCenterTabGroups.Group(tabs: [copy], activeTab: copy)
            layout.groups.insert(new, at: max(0, min(index, layout.groups.count)))
            window.centerTabGroups = layout
            window.focusedGroupID = new.id
            return new.id
        }
    }
}
