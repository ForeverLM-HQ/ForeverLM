// Opening and revealing the reader, notebook, artifact and browser surfaces.

import Foundation
#if canImport(PDFKit)
import PDFKit
#endif

extension StudioViewModel {

    // MARK: - Surface accessors

    // Setting one of these to `false` hides only that surface — it never
    // touches what a sibling group is showing.
    var showTasksInReader: Bool {
        get { activeCenterTabs.contains(.tasks) }
        set {
            if newValue {
                activateCenterTab(.tasks)
            } else {
                deactivateCenterTab(.tasks)
            }
        }
    }

    /// Brings the source reader forward in its group — the old "a source takes
    /// the slot back". Sibling groups keep whatever they are showing.
    ///
    /// One exception: when `companion` is the visible surface of the Reader's
    /// own pane — Chat, the focused state every launch starts in, or the Docs
    /// pane a source chip was clicked in — the Reader opens *beside* it
    /// instead of over it.
    /// Reading a source and talking or writing about it is the pair this app
    /// is for, and opening a source is no reason to close the conversation or
    /// the doc. The full-window Library is kept the same way: a source
    /// clicked there opens in the Reader beside it, so the list the learner
    /// is working through stays (docs/notebooks-design.md, "The full-window
    /// Library"). With the Reader's pane showing anything else, that surface
    /// is what the source takes back, exactly as before.
    func clearReaderSurfaces(
        keeping companion: StudioCenterTab = .chat,
        in destinationWindowState: StudioWindowState? = nil
    ) {
        let destination = destinationWindowState ?? activeWindowState
        if let readerPane = destination.centerTabGroups.groups.first(where: { $0.tabs.contains(.reader) }),
           readerPane.activeTab == companion || readerPane.activeTab == .library {
            revealReader(beside: readerPane.activeTab, in: destination)
            return
        }
        activateCenterTab(.reader, in: destination)
    }

    /// The rail's Goals row. A place, like Docs: the list of what the
    /// learner is working toward, in deadline order.
    func openGoalsInReader(in destinationWindowState: StudioWindowState? = nil) {
        activateCenterTab(.goals, in: destinationWindowState ?? activeWindowState)
    }

    /// The rail's Ideas row. A place, like Goals: every thought jotted down,
    /// newest first, and the field to jot the next one.
    func openIdeasInReader(in destinationWindowState: StudioWindowState? = nil) {
        activateCenterTab(.ideas, in: destinationWindowState ?? activeWindowState)
    }

    /// The rail's Docs row. Docs is a place, not a document: clicking it
    /// lands on the index of every doc, the same view each time, rather than
    /// on whichever doc happened to be open when the pane was last shown. A
    /// doc reached from a chat or a Notebook still opens itself, through
    /// `revealArtifact`. The index shows in the window the row was clicked in
    /// (or the one named); a doc open in another Studio window stays open.
    func openNotepadInReader(in destinationWindowState: StudioWindowState? = nil) {
        let destination = destinationWindowState ?? activeWindowState
        destination.artifactCanvasNotebookID = nil
        activateCenterTab(.notepad, in: destination)
        artifactIndexRequest = ArtifactIndexRequest(
            section: .docs,
            windowID: destination.id,
            groupID: paneShowing(.notepad, in: destination)
        )
    }

    /// The rail's Sites row: the same place-not-a-page rule as Docs, for the
    /// section that holds Claude artifacts and Codex sites.
    func openSitesInReader(in destinationWindowState: StudioWindowState? = nil) {
        let destination = destinationWindowState ?? activeWindowState
        activateCenterTab(.sites, in: destination)
        artifactIndexRequest = ArtifactIndexRequest(section: .sites, windowID: destination.id)
    }

    /// The Videos pane, where an explainer film is made and played: the pane
    /// with its list and the last film selected. A film is listed in its
    /// notebook's Studio; this pane is where one opens.
    func openVideosInReader() {
        activateCenterTab(.videos)
    }

    /// The Space: every page, site, picture, idea, canvas, list, notebook and
    /// course, on the place the window last showed (`showSpace` chooses one).
    func openArtifactsInReader(in destinationWindowState: StudioWindowState? = nil) {
        let destination = destinationWindowState ?? activeWindowState
        activateCenterTab(.artifacts, in: destination)
    }

    /// Opens one of the Space's kinds in a column beside what is on screen
    /// (product owner, 2026-09-29: "make sure we can also open 2 different
    /// artifact panes side by side; e.g. docs and ideas"). The pane kept is
    /// one of those kinds already showing — another kind's first, so asking
    /// for Ideas with Docs on screen gives Docs beside Ideas, then the Docs
    /// tab the request came from. With neither on screen it opens beside
    /// the way a rail row does. A kind already on screen stays where it is.
    func openArtifactKindBeside(_ tab: StudioCenterTab) {
        let visible = centerTabGroups.groups.map(\.activeTab)
        guard !visible.contains(tab) else { return }
        let companion = visible.first { $0 != tab && StudioCenterTab.artifactKinds.contains($0) }
            ?? visible.first { $0 == .artifacts }
        if let companion {
            revealCenterTab(tab, beside: companion)
        } else {
            openCenterTabBeside(tab)
        }
    }

    /// The rail's Browser row: the pane with whatever tabs it had.
    func openBrowserInReader() {
        activateCenterTab(.browser)
    }

    /// Where a site opens in the Browser pane, as Codex opens one in its
    /// in-app browser (product owner, 2026-12-11: "make sure that sites in
    /// foreverlm are just opened in a browser window? like in codex"): a
    /// ForeverLM site at its address on this Mac, served live from the
    /// library; a Codex site or a Claude artifact at its own address. Nil for
    /// anything else, and for a site that keeps the Sites pane: a team's copy
    /// (its files are in the team's library, which the address does not
    /// serve), and one Memory's Review is opening at its figures, whose
    /// grades come back through the pane's recall bridge.
    func siteBrowserAddress(for record: ArtifactRecord) -> URL? {
        // A concept card is a site's files too, but it is not browsed: it is
        // gone through in Concepts, with its words, its sources and the
        // cards beside it (`showConceptCard`).
        guard record.isLinked, !record.isAnimation, let kind = record.linkedKind, kind.section == .sites,
              siteRecallRequest?.artifactID != record.id else { return nil }
        if kind == .foreverlmSite {
            guard record.teamID == nil, activeTeamID == nil,
                  let siteID = LinkedPage.localSiteID(fromURLString: record.linkedURL) else { return nil }
            return LocalSiteWebAddress.url(artifactID: siteID)
        }
        return record.linkedURL.flatMap(URL.init(string:))
    }

    /// A site in the Browser pane, in the tab that already shows it when
    /// there is one; false when the record is not a site that opens there.
    @discardableResult
    func openSiteInBrowser(_ record: ArtifactRecord, in destinationWindowState: StudioWindowState? = nil) -> Bool {
        guard let url = siteBrowserAddress(for: record) else { return false }
        let destination = destinationWindowState ?? activeWindowState
        activateCenterTab(.browser, in: destination)
        browserOpenRequest = BrowserOpenRequest(
            url: url,
            profileID: record.linkedKind == .foreverlmSite ? nil : LinkedPageProfiles.shared.profile(for: record.id, in: BrowserProfileStore.shared).id,
            windowID: destination.id,
            reusesSiteTab: true
        )
        // The Space's recents list it the way they list a page opened there.
        // A slide is no page of the Space.
        if record.kind != .slide { SpaceRecents.shared.note(.artifact, id: record.id) }
        return true
    }

    /// Whether a concept card is shown in Concepts' one-card view
    /// (`ConceptViewer`): the learner's own card in My Library. A team's
    /// card keeps its own page, as does one Memory's Review is opening at
    /// its figures.
    func showsInConceptViewer(_ record: ArtifactRecord) -> Bool {
        record.isAnimation && record.teamID == nil && activeTeamID == nil
            && siteRecallRequest?.artifactID != record.id
            && LinkedPage.localSiteID(fromURLString: record.linkedURL) != nil
    }

    /// A concept card in the deck that holds it, or alone when none does, in the
    /// window in scope (or the one named): where a card opens by any route
    /// (product owner, 2026-12-20, of a card that opened as a bare page in
    /// the Browser: "is there now a nice interface where i can go through
    /// the concept cards"). With `companion` the Space comes forward beside
    /// that surface, which stays where it is.
    func showConceptCard(
        _ cardID: String,
        in destinationWindowState: StudioWindowState? = nil,
        beside companion: StudioCenterTab? = nil
    ) {
        let destination = destinationWindowState ?? activeWindowState
        let place = placeAsking(forConceptCard: cardID, in: destination)
        if destination.spaceDestinationKey != place.key { destination.spaceDestinationKey = place.key }
        // In its deck it stands beside a chat that is on screen, as a slide does
        // (`showSlideOrDeck`).
        let chat: StudioCenterTab? = place.deckID != nil && destination.centerTabGroups.groups.contains { $0.activeTab == .chat } ? .chat : nil
        if let companion = companion ?? chat {
            revealCenterTab(.artifacts, beside: companion, in: destination)
        } else {
            activateCenterTab(.artifacts, in: destination)
        }
        SpaceRecents.shared.note(.artifact, id: cardID)
    }

    /// Asks the window for a concept card and says which place shows it: its deck,
    /// the one on screen first, or `.animations`, which shows a card in no deck.
    func placeAsking(forConceptCard cardID: String, in destination: StudioWindowState) -> SpaceDestination {
        let id = cardID.lowercased()
        if activeTeamID == nil, conceptSlidesByID[id] != nil {
            let decks = libraryDecks.all.filter { !$0.isTrashed && $0.slideIDs.contains(id) }
            let onScreen = SpaceDestination(key: destination.spaceDestinationKey).deckID
            if let deck = decks.first(where: { $0.id == onScreen }) ?? decks.first {
                destination.conceptViewerNextCardID = nil
                destination.deckSlideAsk = .init(deckID: deck.id, slideID: id)
                return .deck(deck.id)
            }
        }
        destination.deckSlideAsk = nil
        destination.conceptViewerNextCardID = cardID
        return .animations
    }

    /// Opens a page in the Browser pane, in a new tab. The Library profile
    /// unless a profile is named, so a page saved from the tab lands where
    /// the readers can use its cookies.
    func openInBrowser(
        _ url: URL,
        profileID: UUID? = nil,
        in destinationWindowState: StudioWindowState? = nil
    ) {
        let destination = destinationWindowState ?? activeWindowState
        activateCenterTab(.browser, in: destination)
        browserOpenRequest = BrowserOpenRequest(url: url, profileID: profileID, windowID: destination.id)
    }

    /// Brings a specific doc forward — the way back from a chat to the passage
    /// it started on, an output of a notebook's Studio, a doc's link. A doc
    /// filed in the notebook the window holds opens in the notebook's own
    /// Docs (`docsCanvasScope`); any other doc in the global canvas, never in
    /// one scoped to a Notebook it is not filed under, which would silently
    /// show nothing. A Claude artifact or a Codex site comes forward in
    /// Sites, a Markdown doc or a Google Doc in Docs; a record this window
    /// has not loaded is taken for a Doc.
    /// The doc comes forward in the window the request was made in (or the
    /// one named), and in no other: a second Studio window keeps what it shows.
    ///
    /// With `companion` the pane comes forward *beside* that surface, which
    /// stays where it is (the Canvas's Open Beside).
    ///
    /// With `pane` the page opens in that pane and no other: a row clicked in
    /// a pane opens there, beside a page another pane already shows (product
    /// owner, 2026-11-22: "it should just always open it in the panel where we
    /// are clicking").
    func revealArtifact(_ artifactID: String, in destinationWindowState: StudioWindowState? = nil, beside companion: StudioCenterTab? = nil, pane: UUID? = nil) {
        let destination = destinationWindowState ?? activeWindowState
        if showMovedStory(artifactID, in: destination, beside: companion) { return }
        // A slide or a deck is shown where slides are, not as a page.
        if showSlideOrDeck(artifactID, in: destination, beside: companion) { return }
        if let record = pageRecord(id: artifactID), openSiteInBrowser(record, in: destination) {
            return
        }
        if let record = artifacts.first(where: { $0.id == artifactID }), showsInConceptViewer(record) {
            showConceptCard(artifactID, in: destination, beside: companion)
            return
        }
        let section = artifactSection(of: artifactID)
        if section == .docs {
            let scope = docsCanvasScope(for: artifactID, in: destination)
            if destination.artifactCanvasNotebookID != scope { destination.artifactCanvasNotebookID = scope }
        }
        if let pane,
           let index = destination.centerTabGroups.groups.firstIndex(where: { $0.id == pane }),
           let layout = destination.centerTabGroups.replacingPane(at: index, with: section.centerTab) {
            if layout != destination.centerTabGroups { destination.centerTabGroups = layout }
            destination.focusedGroupID = pane
            artifactRevealRequest = ArtifactRevealRequest(
                artifactID: artifactID,
                section: section,
                windowID: destination.id,
                groupID: pane
            )
            return
        }
        if let companion {
            revealCenterTab(section.centerTab, beside: companion, in: destination)
        } else {
            activateCenterTab(section.centerTab, in: destination)
        }
        artifactRevealRequest = ArtifactRevealRequest(
            artifactID: artifactID,
            section: section,
            windowID: destination.id,
            groupID: paneShowing(section.centerTab, in: destination)
        )
    }

    /// The pane a request for `tab`'s content goes to when the window shows
    /// `tab` in more than one pane (`StudioCenterTab.copyablePlaces`): the
    /// one last clicked in, else the first showing it. Nil when only one pane
    /// can answer, so every canvas of the window may.
    func paneShowing(_ tab: StudioCenterTab, in window: StudioWindowState) -> UUID? {
        let showing = window.centerTabGroups.groups.filter { $0.activeTab == tab }
        guard showing.count > 1 else { return nil }
        return (showing.first { $0.id == window.focusedGroupID } ?? showing[0]).id
    }

    /// The Notebook a doc opens scoped to in `windowState`: the notebook the
    /// window holds when the doc is filed there, so its list and its New Doc
    /// are the notebook's; nil — every doc — otherwise.
    func docsCanvasScope(for artifactID: String, in windowState: StudioWindowState) -> String? {
        guard let notebookID = windowState.NotebookID,
              let record = artifacts.first(where: { $0.id == artifactID }),
              NotebookOutputs.isFiled(record, in: notebookID) else { return nil }
        return notebookID
    }

    /// Docs or Sites for a record id, read from the loaded library.
    func artifactSection(of artifactID: String) -> ArtifactSection {
        artifacts.first(where: { $0.id == artifactID }).map(section(of:)) ?? .docs
    }

    /// Docs or Sites for a record: the record's own answer, by its link. A
    /// Google Doc and every Markdown doc are Docs, published or not; a Claude
    /// artifact, a Codex site or a ForeverLM site is a Site. A Markdown doc stays a Doc
    /// when it has a page on foreverlm.com (product owner: "sites should only hold actual
    /// sites, published docs stay in docs"), so publication moves
    /// nothing. Kept as the one place every canvas and `revealArtifact` ask.
    func section(of artifact: ArtifactRecord) -> ArtifactSection {
        artifact.section
    }

    /// Opens one notebook in the window in scope — the single definition of
    /// "open a notebook", shared by the rail's folder rows, the Space's rows,
    /// links and Siri. The notebook workspace then draws the window
    /// (`openNotebook(_:in:startsNotebookChat:)`). Opening writes nothing
    /// synced: that window's scene snapshot, which `get_app_context` names,
    /// and the active Notebook (`activeNotebookId`), a preference on this Mac
    /// only. An archived Notebook opens to be read as well, and does not move
    /// the active one.
    func openNotebookInReader(_ notebookID: String) {
        openNotebook(notebookID)
    }

    /// The notebook open in the key window (nil while it holds none and its
    /// Space shows). The notebook belongs to the window
    /// (`StudioWindowState.notebook`); this forwards to `activeWindowState`
    /// the way `centerTabGroups` does, so imperative navigation — and an
    /// `inWindow` scope — opens and reads the notebook of the window it acts
    /// in. Views that render one window read their own window's notebook.
    var workbenchNotebookID: String? {
        get { activeWindowState.NotebookID }
        set { activeWindowState.NotebookID = newValue }
    }

    /// Closes `notebookID` in every window that holds it: an archived or
    /// deleted notebook is open nowhere, and each of those windows shows the
    /// Space (`leaveNotebookForSpace`).
    func closeNotebookInEveryWindow(_ notebookID: String) {
        for state in allWindowStates where state.NotebookID == notebookID {
            leaveNotebookForSpace(in: state)
        }
    }

    /// Every window that holds `notebookID` holds `survivorID` instead: a
    /// merged notebook lives on in the one it was folded into, and so does
    /// the last time it was worked in on this Mac.
    func moveNotebookInEveryWindow(_ notebookID: String, to survivorID: String) {
        for state in allWindowStates where state.NotebookID == notebookID {
            state.NotebookID = survivorID
        }
        var recency = notebookRecency
        recency.merge(notebookID, into: survivorID)
        if recency != notebookRecency {
            notebookRecency = recency
            recency.save(to: notebookRecencyDefaults)
        }
    }

    /// Optional Notebook scope for the Docs pane of the window in scope
    /// (`StudioWindowState.artifactCanvasNotebookID`), forwarded the way
    /// `workbenchNotebookID` is so an `inWindow` scope reads and sets its own
    /// window's. Transient UI state rather than persisted navigation: opening
    /// Docs from the rail always clears it and returns to the learner's
    /// complete list.
    var artifactCanvasNotebookID: String? {
        get { activeWindowState.artifactCanvasNotebookID }
        set { activeWindowState.artifactCanvasNotebookID = newValue }
    }

    /// Notebook currently emphasized in the key window's navigation rail.
    /// Opening a notebook makes its folder active. Sticky on purpose — it
    /// survives switching to Schedule or opening a source, so the rail keeps
    /// showing which notebook the learner is working in. Cleared by going back
    /// to the notebook gallery.
    var railScopedNotebook: LearningGoalRecord? {
        railScopedNotebook(in: activeWindowState)
    }

    /// The active Notebook `windowState` holds as its notebook, for that
    /// window's own rail and voice scope.
    func railScopedNotebook(in windowState: StudioWindowState) -> LearningGoalRecord? {
        guard let notebookID = windowState.NotebookID else { return nil }
        return notebooks.first { $0.id == notebookID }
    }

}
