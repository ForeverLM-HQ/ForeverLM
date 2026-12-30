import Foundation

// MARK: - Decks of slides in the Space
//
// The learner's decks (`LibraryDecks`), items in the Space beside their pages,
// sites and canvases. Every act writes a deck's synced preference row through
// `PreferenceStore` and keeps `libraryDecks` as the row reads back. Nothing
// here changes a slide, or a canvas a slide is on. A deck files in a space and
// pins through the page rows, as a list does.

/// The Mac's reads and writes of the deck rows, as `SpaceListRows` is for the
/// lists; a test binds `PageSpaceRows.overrideDefaults`.
enum LibraryDeckRows {
    private static var defaults: UserDefaults { PageSpaceRows.overrideDefaults?.defaults ?? .standard }

    static func read() -> LibraryDecks {
        LibraryDecks(rows: PageSpaceRows.storedRows(of: Prefs.Families.slideDeck, in: defaults))
    }

    /// Writes a deck's row; nil removes it.
    static func write(_ deck: LibraryDeck?, deckID: String) {
        PageSpaceRows.writeRow(
            deck.map(LibraryDecks.rowValue), for: Prefs.Families.slideDeck.key(deckID),
            override: PageSpaceRows.overrideDefaults?.defaults
        )
    }
}

extension StudioViewModel {
    /// The decks the Space lists: the learner's own, in My Library. In Screen
    /// record mode only those made during the take.
    var listedLibraryDecks: [LibraryDeck] {
        guard activeTeamID == nil else { return [] }
        guard screenRecordScope != nil else { return libraryDecks.all }
        return libraryDecks.all.filter { isVisibleInRecordingMode($0) }
    }

    /// The decks that are pinned and not in Trash, the newest pin first.
    var pinnedLibraryDecks: [LibraryDeck] {
        guard activeTeamID == nil else { return [] }
        return pagePins.orderedPageIDs.compactMap { id in
            guard let deck = libraryDecks.deck(id), !deck.isTrashed, isVisibleInRecordingMode(deck) else { return nil }
            return deck
        }
    }

    /// The slides of a deck the library holds, in order, each with its level.
    func slides(ofDeck deck: LibraryDeck) -> [(slide: Slide, level: Int)] {
        let byID = slidesByID
        if let read = deckSlidesCache[deck.id], read.deck == deck { return read.slides }
        let read = deck.entries { byID[$0] != nil }.compactMap { entry in
            byID[entry.slideID].map { (slide: $0, level: entry.level) }
        }
        deckSlidesCache[deck.id] = (deck, read)
        return read
    }

    /// The first slide of a deck the library holds, which is its cover.
    func firstSlide(ofDeck deck: LibraryDeck) -> Slide? {
        let byID = slidesByID
        return deck.entries.lazy.compactMap { byID[$0.slideID] }.first
    }

    /// Shows a deck in the window's Space, as `openSpaceList` does a list.
    func openLibraryDeck(_ deckID: String, in destinationWindowState: StudioWindowState? = nil) {
        let window = destinationWindowState ?? activeWindowState
        let key = SpaceDestination.deck(deckID).key
        if window.spaceDestinationKey != key { window.spaceDestinationKey = key }
        openArtifactsInReader(in: window)
    }

    /// The deck a place of the Space shows: one of the learner's, or the slide
    /// in no deck it stands for.
    func shownLibraryDeck(_ deckID: String) -> LibraryDeck? {
        guard let slideID = LibraryDeck.slideID(ofOneSlideDeck: deckID) else {
            return listedLibraryDecks.first { $0.id == deckID }
        }
        guard let slide = slide(id: slideID) else { return nil }
        return LibraryDeck(
            id: deckID, name: slide.title.isEmpty ? Slide.kindName : slide.title,
            createdAt: slide.createdAt, updatedAt: slide.updatedAt, entries: [.init(slide.id)]
        )
    }

    /// Shows a slide or a deck by its id where slides are shown, in the
    /// window's Space, never as a page in the Browser (product owner,
    /// 2026-12-30: "it should just natively be able to render a slide"). A
    /// slide comes up in the deck that holds it, the one on screen first, and
    /// alone when none does. It stands beside a chat that is on screen, so the
    /// conversation it was opened from stays. False when the id is neither.
    @discardableResult
    func showSlideOrDeck(
        _ id: String, in destinationWindowState: StudioWindowState? = nil, beside companion: StudioCenterTab? = nil
    ) -> Bool {
        let window = destinationWindowState ?? activeWindowState
        let place: String
        if listedLibraryDecks.contains(where: { $0.id == id }) {
            place = id
        } else if let slide = slide(id: id), siteRecallRequest?.artifactID != slide.id {
            let slideID = slide.id.lowercased()
            let holding = listedLibraryDecks.filter { !$0.isTrashed && $0.index(of: slideID) != nil }
            let onScreen = SpaceDestination(key: window.spaceDestinationKey).deckID
            place = (holding.first { $0.id == onScreen } ?? holding.first)?.id ?? LibraryDeck.oneSlideDeckID(slideID)
            window.deckSlideAsk = .init(deckID: place, slideID: slideID)
        } else {
            return false
        }
        let key = SpaceDestination.deck(place).key
        if window.spaceDestinationKey != key { window.spaceDestinationKey = key }
        let chat: StudioCenterTab? = window.centerTabGroups.groups.contains { $0.activeTab == .chat } ? .chat : nil
        if let companion = companion ?? chat {
            revealCenterTab(.artifacts, beside: companion, in: window)
        } else {
            activateCenterTab(.artifacts, in: window)
        }
        return true
    }

    // MARK: Changing decks

    @discardableResult
    func createLibraryDeck(
        named name: String?, entries: [LibraryDeck.Entry] = [], inPageSpace spaceID: String? = nil, now: Date = Date()
    ) -> LibraryDeck {
        let deck = writeLibraryDeck(LibraryDeck(
            id: LibraryDecks.newDeckID(),
            name: name.flatMap(LibraryDecks.cleanedName) ?? LibraryDecks.newName,
            createdAt: now, updatedAt: now, entries: entries
        ))
        if let spaceID { filePages([deck.id], inPageSpace: spaceID) }
        return deck
    }

    /// Changes a deck as it is stored now; nil when it is gone. A change that
    /// leaves it as it was writes nothing.
    @discardableResult
    func updateLibraryDeck(_ deckID: String, now: Date = Date(), _ change: (inout LibraryDeck) -> Void) -> LibraryDeck? {
        refreshLibraryDecksFromRows()
        guard let deck = libraryDecks.deck(deckID) else { return nil }
        var changed = deck
        change(&changed)
        guard changed != deck else { return deck }
        changed.updatedAt = now
        return writeLibraryDeck(changed)
    }

    func renameLibraryDeck(_ deckID: String, to name: String) {
        guard let name = LibraryDecks.cleanedName(name) else { return }
        updateLibraryDeck(deckID) { $0.name = name }
    }

    /// **Move to Trash**: the decks leave the Space's lists; their slides stay
    /// in the library and on the canvases that hold them.
    func moveLibraryDecksToTrash(_ deckIDs: [String], now: Date = Date()) {
        refreshLibraryDecksFromRows()
        let moving = deckIDs.filter { libraryDecks.deck($0)?.isTrashed == false }
        guard !moving.isEmpty else { return }
        for id in moving { updateLibraryDeck(id, now: now) { $0.trashedAt = now } }
        showToast(moving.count == 1 ? "Moved to Trash" : "Moved \(moving.count) decks to Trash")
    }

    func restoreLibraryDecks(_ deckIDs: [String]) {
        for id in deckIDs { updateLibraryDeck(id) { $0.trashedAt = nil } }
    }

    /// **Delete Forever**: the decks' rows go, with their place in a space and
    /// their pin. The slides stay. Only a deck in Trash is deleted.
    func deleteLibraryDecksForever(_ deckIDs: [String]) {
        refreshLibraryDecksFromRows()
        let deleting = deckIDs.filter { libraryDecks.deck($0)?.isTrashed == true }
        guard !deleting.isEmpty else { return }
        for id in deleting {
            LibraryDeckRows.write(nil, deckID: id)
            libraryDecks = libraryDecks.setting(nil, for: id)
            setPagePinned(id, pinned: false)
            SpaceRecents.shared.forget(.deck, id: id)
        }
        forgetPageSpaces(of: deleting)
    }

    /// The rows as stored now, before an act writes over them.
    func refreshLibraryDecksFromRows() {
        let stored = LibraryDeckRows.read()
        if stored != libraryDecks { libraryDecks = stored }
    }

    @discardableResult
    private func writeLibraryDeck(_ deck: LibraryDeck) -> LibraryDeck {
        let stored = LibraryDecks.deck(id: deck.id, rowValue: LibraryDecks.rowValue(deck)) ?? deck
        LibraryDeckRows.write(stored, deckID: stored.id)
        libraryDecks = libraryDecks.setting(stored, for: stored.id)
        return stored
    }

    // MARK: From a canvas or a source

    /// The library's slides on a canvas, in the order and nesting the canvas
    /// shows them; with `top`, the id of a slide, that one and everything under
    /// it, and nil when it is not there. `leftOut` counts the cards shown as
    /// slides that are parts of a site or no longer here. The canvas is read,
    /// never changed, and need not be open.
    func deckEntries(fromCanvas canvasID: String, top: String? = nil) -> (entries: [LibraryDeck.Entry], leftOut: Int)? {
        let layout = KnowledgeMapRows.layout(mapID: canvasID)
        let isSlide = { (ref: String) in ref.hasPrefix("slide:") || ref.hasPrefix("figure:") }
        var order = KnowledgeMapSlides.order(layout: layout, isKnown: { _ in true }, isSlide: isSlide) { ref in
            let spot = layout.placements[ref]
            let width = spot?.w ?? KnowledgeMap.cardWidth
            if spot?.isFolded == true { return (width, KnowledgeMap.foldedCardHeight) }
            return (width, isSlide(ref) ? width / KnowledgeMap.slideAspect : spot?.h ?? KnowledgeMap.cardHeight)
        }
        if let top {
            // A canvas writes a card as it was given; an id is read in any case.
            guard let start = order.first(where: { LibraryDecks.slideID(of: $0.ref) == top.lowercased() }) else { return nil }
            order = LibraryDecks.places(under: start.ref, in: order)
        }
        let held = Set(slides.map { $0.id.lowercased() })
        let read = LibraryDeck(
            id: "", name: "", createdAt: .distantPast, updatedAt: .distantPast,
            entries: LibraryDecks.entries(from: order)
        )
        let entries = read.entries { held.contains($0) }
        return (entries, order.filter { isSlide($0.ref) }.count - entries.count)
    }

    /// The talk, recording or PDF of slides a source is; nil for any other.
    func sourceDeck(_ sourceID: String) async -> SlideDeck? {
        let id = canonicalSourceID(sourceID)
        return await readSlideDecks()?.first { canonicalSourceID($0.sourceID) == id && !$0.slides.isEmpty }
    }

    /// A source's or a PDF's slides as slides of the library: the ones made
    /// before, also those in `known`, else new ones, at most `limit` a call.
    /// `leftOut` counts those whose picture is not on this Mac, `remaining` the
    /// ones for the next call.
    func deckEntries(
        from deck: SlideDeck, known: Set<String>, limit: Int
    ) async throws -> (entries: [LibraryDeck.Entry], leftOut: Int, remaining: Int) {
        let read = try await slidesOfLibrary(for: deck.slides.map { (slide: $0, deck: deck) }, among: known, newAtMost: limit)
        try await reloadSlides()
        let entries = LibraryDeck.settled(read.refs.compactMap { LibraryDecks.slideID(of: $0).map { .init($0) } })
        return (entries, read.reached - entries.count, deck.slides.count - read.reached)
    }
}
