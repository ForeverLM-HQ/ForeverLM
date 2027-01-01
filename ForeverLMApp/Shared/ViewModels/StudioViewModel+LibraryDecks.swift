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

    static func read() -> LibraryDecks { LibraryDecks(rows: rows()) }
    static func readTalks() -> SlideTalks { SlideTalks(rows: rows()) }
    static func readNotes() -> SlideNotes { SlideNotes(rows: rows()) }
    static func readStoryMoves() -> StoryMoves { StoryMoves(rows: rows()) }

    static func rows() -> [String: Any] { PageSpaceRows.storedRows(of: Prefs.Families.slideDeck, in: defaults) }

    /// Writes the talk of a deck or a slide; nil removes it.
    static func writeTalk(_ address: String?, id: String) {
        PageSpaceRows.writeRow(
            address, for: Prefs.Families.slideDeck.key(SlideTalks.rowID(id)),
            override: PageSpaceRows.overrideDefaults?.defaults
        )
    }

    /// Writes a slide's speaker notes; nil removes them.
    static func writeNotes(_ text: String?, slideID: String) {
        PageSpaceRows.writeRow(
            text, for: Prefs.Families.slideDeck.key(SlideNotes.rowID(slideID)),
            override: PageSpaceRows.overrideDefaults?.defaults
        )
    }

    /// Writes a deck's row; nil removes it.
    static func write(_ deck: LibraryDeck?, deckID: String) {
        PageSpaceRows.writeRow(
            deck.map(LibraryDecks.rowValue), for: Prefs.Families.slideDeck.key(deckID),
            override: PageSpaceRows.overrideDefaults?.defaults
        )
    }

    /// Whether the slides taken from talks earlier have got their notes (`TalkSlideNotes`).
    static var wroteSpokenNotes: Bool {
        get { PageSpaceRows.storedRows(of: Prefs.Families.slideDeck, in: defaults)[Prefs.Families.slideDeck.prefix + "talkNotes"] != nil }
        set {
            PageSpaceRows.writeRow(
                newValue ? "written" : nil, for: Prefs.Families.slideDeck.key("talkNotes"),
                override: PageSpaceRows.overrideDefaults?.defaults
            )
        }
    }

    /// The concept cards that were moved into decks (`ConceptDeckMove`).
    static var movedConcepts: ConceptDeckMove.Moved {
        get { ConceptDeckMove.Moved(rowValue: PageSpaceRows.storedRows(of: Prefs.Families.slideDeck, in: defaults)[ConceptDeckMove.Moved.key]) }
        set {
            PageSpaceRows.writeRow(
                newValue.rowValue, for: Prefs.Families.slideDeck.key("concepts"),
                override: PageSpaceRows.overrideDefaults?.defaults
            )
        }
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
        // Both read first, so whoever draws from this is drawn again when they change.
        let byID = slidesByID, cards = conceptSlidesByID
        if let read = deckSlidesCache[deck.id], read.deck == deck { return read.slides }
        let read = deck.entries { byID[$0] != nil || cards[$0] != nil }.compactMap { entry in
            (byID[entry.slideID] ?? cards[entry.slideID]).map { (slide: $0, level: entry.level) }
        }
        deckSlidesCache[deck.id] = (deck, read)
        return read
    }

    /// The first slide of a deck the library holds, which is its cover.
    func firstSlide(ofDeck deck: LibraryDeck) -> Slide? {
        let byID = slidesByID, cards = conceptSlidesByID
        return deck.entries.lazy.compactMap { byID[$0.slideID] ?? cards[$0.slideID] }.first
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
        _ id: String, in destinationWindowState: StudioWindowState? = nil, beside companion: StudioCenterTab? = nil,
        takesKeys: Bool = true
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
            window.deckSlideAsk = .init(deckID: place, slideID: slideID, takesKeys: takesKeys)
        } else {
            return false
        }
        showDeckPlace(place, in: window, beside: companion)
        return true
    }

    /// Shows a slide in the deck it was taken from, which need not be the first
    /// that holds it; as `showSlideOrDeck` does once it has left that deck.
    func showSlide(_ slideID: String, inDeck deckID: String, in window: StudioWindowState, isQuiz: Bool = false, takesKeys: Bool = true) {
        let slideID = slideID.lowercased()
        guard shownLibraryDeck(deckID)?.index(of: slideID) != nil else {
            showSlideOrDeck(slideID, in: window, takesKeys: takesKeys)
            return
        }
        window.deckSlideAsk = .init(deckID: deckID, slideID: slideID, isQuiz: isQuiz, takesKeys: takesKeys)
        showDeckPlace(deckID, in: window, beside: nil)
    }

    /// A link to a set of cards that became a deck opens that deck, at the slide the card it names
    /// became. False for an id that did not move, or whose deck is gone.
    @discardableResult
    func showMovedStory(
        _ id: String, part: String? = nil, in destinationWindowState: StudioWindowState? = nil, beside companion: StudioCenterTab? = nil
    ) -> Bool {
        guard activeTeamID == nil, let place = storyMoves.place(of: id, part: part),
              let deck = libraryDecks.deck(place.deckID), !deck.isTrashed else { return false }
        let window = destinationWindowState ?? activeWindowState
        if let slideID = place.slideID, deck.index(of: slideID) != nil {
            window.deckSlideAsk = .init(deckID: deck.id, slideID: slideID)
        }
        showDeckPlace(deck.id, in: window, beside: companion)
        return true
    }

    /// The Space on a deck, beside `companion` or a chat that is on screen.
    private func showDeckPlace(_ deckID: String, in window: StudioWindowState, beside companion: StudioCenterTab?) {
        let key = SpaceDestination.deck(deckID).key
        if window.spaceDestinationKey != key { window.spaceDestinationKey = key }
        let chat: StudioCenterTab? = window.centerTabGroups.groups.contains { $0.activeTab == .chat } ? .chat : nil
        if let companion = companion ?? chat {
            revealCenterTab(.artifacts, beside: companion, in: window)
        } else {
            activateCenterTab(.artifacts, in: window)
        }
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
            setSlideTalk(nil, of: id)
            libraryDecks = libraryDecks.setting(nil, for: id)
            setPagePinned(id, pinned: false)
            SpaceRecents.shared.forget(.deck, id: id)
        }
        forgetPageSpaces(of: deleting)
    }

    /// The rows as stored now, before an act writes over them.
    func refreshLibraryDecksFromRows() {
        let rows = LibraryDeckRows.rows()
        let stored = LibraryDecks(rows: rows), talks = SlideTalks(rows: rows), notes = SlideNotes(rows: rows)
        if stored != libraryDecks { libraryDecks = stored }
        if talks != slideTalks { slideTalks = talks }
        if notes != slideNotes { slideNotes = notes }
        let moves = StoryMoves(rows: rows)
        if moves != storyMoves { storyMoves = moves }
    }

    @discardableResult
    private func writeLibraryDeck(_ deck: LibraryDeck) -> LibraryDeck {
        let stored = LibraryDecks.deck(id: deck.id, rowValue: LibraryDecks.rowValue(deck)) ?? deck
        LibraryDeckRows.write(stored, deckID: stored.id)
        libraryDecks = libraryDecks.setting(stored, for: stored.id)
        return stored
    }

    // MARK: Speaker notes

    /// Writes what is said with a slide; nil or empty takes its notes away.
    func setSlideNotes(_ text: String?, of slideID: String) {
        let text = text.flatMap(SlideNotes.cleaned)
        guard slideNotes.text(of: slideID) != text else { return }
        LibraryDeckRows.writeNotes(text, slideID: slideID)
        slideNotes = slideNotes.setting(text, for: slideID)
    }

    /// The slide of the library a card on a canvas is, whose notes can be written:
    /// a slide, or a concept card, which is a slide in its deck. Nil for any other card.
    func notedSlideID(ofCard ref: String) -> String? {
        guard let item = KnowledgeMap.ItemRef(ref) else { return nil }
        let id = item.id.lowercased()
        switch item.kind {
        case .slide: return slidesByID[id] == nil ? nil : id
        case .doc: return conceptSlidesByID[id] == nil ? nil : id
        default: return nil
        }
    }

    // MARK: The talk slides are from

    /// Links a deck or a slide to its talk, an address from `slideTalkAddress`;
    /// nil takes the link away.
    func setSlideTalk(_ address: String?, of id: String) {
        guard slideTalks.addresses[id.lowercased()] != address else { return }
        LibraryDeckRows.writeTalk(address, id: id)
        slideTalks = slideTalks.setting(address, for: id)
    }

    /// What a talk was given as, as it is kept: a source's id or link, or a web
    /// address, which becomes the library's own copy of that page when there is
    /// one, at the moment the address names. Nil when it is none of these, or a
    /// source that is not in the library.
    func slideTalkAddress(_ raw: String) -> String? {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        if let url = URL(string: text), let link = ChatMarkdownView.sourceLink(from: url) {
            let id = canonicalSourceID(link.sourceID)
            return articlesById[id] == nil ? nil : SlideTalks.address(ofSource: id, seconds: link.seconds)
        }
        guard let web = SlideTalks.webAddress(text) else {
            let id = canonicalSourceID(text)
            return articlesById[id] == nil ? nil : SlideTalks.address(ofSource: id)
        }
        guard let id = slideTalkSourceID(atWebAddress: web) else { return web }
        let items = URLComponents(string: web)?.queryItems ?? []
        let moment = items.first { ["t", "start"].contains($0.name) }?.value
        return SlideTalks.address(ofSource: id, seconds: SourceLinkTimeAnchor.seconds(from: moment))
    }

    private func slideTalkSourceID(atWebAddress address: String) -> String? {
        let video = ForeverLMCore.youtubeVideoID(from: address).map { "https://www.youtube.com/watch?v=\($0)" }
        return librarySourceID(forURL: video ?? address).map { canonicalSourceID($0) }
    }

    /// The talk of the library an address leads to, also one that was added after
    /// its web address was linked.
    func slideTalkSourceID(_ url: URL) -> String? {
        SlideTalks.sourceID(in: url).map { canonicalSourceID($0) } ?? slideTalkSourceID(atWebAddress: url.absoluteString)
    }

    /// The name of the talk an address leads to; nil for one only on the web.
    func slideTalkTitle(_ url: URL) -> String? {
        slideTalkSourceID(url).flatMap { articlesById[$0]?.title }
    }

    /// The decks, and the slides linked by themselves, that are from a talk, by name.
    func slidesOfTalk(_ sourceID: String) -> [(id: String, name: String)] {
        let talk = canonicalSourceID(sourceID)
        return slideTalks.addresses.compactMap { id, address -> (id: String, name: String)? in
            guard let url = URL(string: address), slideTalkSourceID(url) == talk else { return nil }
            if let deck = listedLibraryDecks.first(where: { $0.id == id }) { return deck.isTrashed ? nil : (id, deck.name) }
            guard let slide = slidesByID[id] ?? conceptSlidesByID[id] else { return nil }
            return (id, slide.title.isEmpty ? Slide.kindName : slide.title)
        }
        .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    // MARK: From a canvas or a source

    /// The library's slides on a canvas, in the order and nesting the canvas
    /// shows them; with `top`, the id of a slide, that one and everything under
    /// it, and nil when it is not there. `leftOut` counts the cards shown as
    /// slides that are parts of a site or no longer here. The canvas is read,
    /// never changed, and need not be open.
    func deckEntries(fromCanvas canvasID: String, top: String? = nil) -> (entries: [LibraryDeck.Entry], leftOut: Int)? {
        deckEntries(in: KnowledgeMapRows.layout(mapID: canvasID), top: top)
    }

    /// The slides among cards copied on a canvas, as a deck nests them.
    func deckEntries(in layout: KnowledgeMapLayout) -> [LibraryDeck.Entry] { deckEntries(in: layout, top: nil)?.entries ?? [] }

    private func deckEntries(in layout: KnowledgeMapLayout, top: String?) -> (entries: [LibraryDeck.Entry], leftOut: Int)? {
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

    /// A paper's figures as a deck (`PaperFigureSlides`); nil for a source with
    /// no PDF on this Mac.
    func figureDeck(_ sourceID: String, labels: [String]?) async throws -> (deck: SlideDeck, unknown: [String], uncut: [String])? {
        let id = canonicalSourceID(sourceID)
        guard let article = articles.first(where: { $0.id == id }), let path = article.resolvedFileLocation,
              (path as NSString).pathExtension.lowercased() == "pdf" else { return nil }
        let figures = try await paperFigureIndexer.figuresForReading(sourceID: id)
        let title = article.title
        return await Task.detached(priority: .userInitiated) {
            PaperFigureSlides.deck(sourceID: id, title: title, path: path, figures: figures, labels: labels)
        }.value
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

// MARK: - Concept cards into decks

/// Which decks the learner's concept cards go into: "all those individual
/// slide decks in the canvases should be stored as slides. and the existing
/// concepts can perhaps also be stored that way", "have to migrate those to
/// slides" (product owner, 2026-12-30). Each web of sets becomes a deck, a set
/// that opens from a card going under that card with its name kept; cards in no
/// set go into one deck, a source's together under its title. A story is a deck
/// of its own already.
///
/// A card is moved once. After that the deck is the learner's to change, and a
/// card made since goes in beside the ones it was filed with. The cards, their
/// links, what was graded and the sets are left as they are.
enum ConceptDeckMove {
    struct Card: Equatable, Sendable {
        let id: String
        let title: String
        /// The source it is listed with.
        let source: String?
        let createdAt: Date
    }

    /// Where each moved card went, in a row of the decks' family that is no deck
    /// itself: a deck deleted forever does not come back.
    struct Moved: Codable, Equatable, Sendable {
        static let key = LibraryDecks.key(deckID: "concepts")
        /// Cards of a set, and cards that were in none, by lowercased id.
        var sets: Set<String> = []
        var single: Set<String> = []

        var isEmpty: Bool { sets.isEmpty && single.isEmpty }

        init() {}

        init(rowValue: Any?) {
            guard let text = rowValue as? String,
                  let read = try? JSONDecoder().decode(Moved.self, from: Data(text.utf8)) else { return }
            self = read
        }

        var rowValue: String {
            let row = ["sets": sets.sorted(), "single": single.sorted()]
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys]
            return (try? encoder.encode(row)).map { String(decoding: $0, as: UTF8.self) } ?? "{}"
        }
    }

    static let singleDeckID = LibraryDecks.idPrefix + "single-slides"
    static let singleDeckName = "Single Slides"

    static func deckID(ofSet setID: String) -> String { LibraryDecks.idPrefix + setID }

    /// A card of a web in the order it is read, and what it stands beside.
    struct Place: Equatable, Sendable {
        let id: String
        let level: Int
        /// The set it begins, for one that opens from a card.
        let name: String?
        let under: String?
        let after: String?
    }

    static func places(of setID: String, in web: ConceptWeb) -> [Place] {
        var out: [Place] = []
        func add(_ cards: [ConceptMapCard], level: Int, name: String?, under: String?) {
            var previous: String?
            for card in cards {
                let id = card.id.lowercased()
                out.append(Place(id: id, level: level, name: previous == nil ? name : nil, under: under, after: previous))
                for row in card.rows { add(row.cards, level: level + 1, name: row.name, under: id) }
                previous = id
            }
        }
        add(web.map(of: setID), level: 0, name: nil, under: nil)
        return out
    }

    /// The decks that are made or changed, and what is moved after them. `cards`
    /// are every card but the stories in no set, a source's together.
    static func decks(
        sets: [ConceptSet], cards: [Card], moved before: Moved, decks held: LibraryDecks,
        sourceTitle: (String) -> String?, now: Date
    ) -> (changed: [LibraryDeck], moved: Moved) {
        let byID = Dictionary(cards.map { ($0.id.lowercased(), $0) }, uniquingKeysWith: { first, _ in first })
        let web = ConceptWeb(sets, held: Set(byID.keys))
        var decks = held
        var moved = before
        var changed: [String] = []

        /// A deck that is there and not in Trash, else a new one: a card made
        /// since never lands in Trash.
        func deck(_ id: String, name: String, holding ids: [String]) -> LibraryDeck {
            var tried = id
            var number = 2
            while decks.deck(tried)?.isTrashed == true {
                tried = "\(id)-\(number)"
                number += 1
            }
            return decks.deck(tried) ?? LibraryDeck(
                id: tried, name: LibraryDecks.cleanedName(name) ?? LibraryDecks.newName,
                createdAt: ids.compactMap { byID[$0]?.createdAt }.max() ?? now, updatedAt: now
            )
        }
        func keep(_ deck: LibraryDeck) {
            guard deck != decks.deck(deck.id) else { return }
            decks = decks.setting(deck, for: deck.id)
            if !changed.contains(deck.id) { changed.append(deck.id) }
        }

        for top in web.top {
            let new = places(of: top.id, in: web).filter { !moved.sets.contains($0.id) }
            guard !new.isEmpty else { continue }
            var target = deck(deckID(ofSet: top.id), name: top.name, holding: new.map(\.id))
            for place in new {
                let entry = [LibraryDeck.Entry(place.id)]
                if let after = place.after, target.insert(entry, at: .after(after)) {
                } else if let under = place.under, target.insert(entry, at: .under(under)) {
                } else {
                    target.insert(entry, at: .end)
                }
                if let name = place.name { target.names[place.id] = name }
                moved.sets.insert(place.id)
                // Filed since it was moved on its own.
                if moved.single.remove(place.id) != nil, var single = decks.deck(singleDeckID), single.index(of: place.id) != nil {
                    single.remove([place.id])
                    keep(single)
                }
            }
            keep(target)
        }

        let single = cards.filter { card in
            let id = card.id.lowercased()
            return web.home(of: id) == nil && !moved.sets.contains(id) && !moved.single.contains(id)
        }
        if !single.isEmpty {
            var target = deck(singleDeckID, name: singleDeckName, holding: single.map { $0.id.lowercased() })
            for card in single {
                let id = card.id.lowercased()
                let beside = card.source.flatMap { source in target.slideIDs.last { byID[$0]?.source == source } }
                target.insert([.init(id)], at: beside.map { .after($0) } ?? .end)
                if beside == nil, let title = card.source.flatMap(sourceTitle) { target.names[id] = title }
                moved.single.insert(id)
            }
            keep(target)
        }
        return (changed.compactMap { decks.deck($0) }, moved)
    }
}

extension StudioViewModel {
    /// What a deck can hold: the library's slides, and the learner's concept cards.
    var deckableSlides: [Slide] { slides + (activeTeamID == nil ? conceptCards.compactMap(Slide.init(card:)) : []) }

    /// Everything some deck in use holds, by lowercased id.
    var slideIDsInDecks: Set<String> { Set(listedLibraryDecks.filter { !$0.isTrashed }.flatMap(\.slideIDs)) }

    /// Puts the concept cards that are in no deck yet into theirs, a moment after
    /// the last change to a card or a set.
    func moveConceptsIntoDecksSoon() {
        guard !ForeverLMRuntimeIdentity.isTestHost else { return }
        conceptDeckMove?.cancel()
        conceptDeckMove = Task { [weak self] in
            var wait = 3
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(wait))
                guard !Task.isCancelled, let self, await !self.moveConceptsIntoDecks() else { return }
                wait = 30
            }
        }
    }

    /// False when the library is not all here yet, to try again later.
    func moveConceptsIntoDecks() async -> Bool {
        // The next read of the learner's own library asks again.
        guard activeTeamID == nil, screenRecordScope == nil, !ScreenRecordMode.isEffective else { return true }
        guard hasLoadedArtifactsOnce, !artifactsReadFailed, hasCompletedInitialQueueLoad else { return false }
        let refs = ConceptReview.refs(in: artifacts.filter { $0.teamID == nil })
        guard !refs.isEmpty else { return true }
        let moved = LibraryDeckRows.movedConcepts
        // The first move waits for what other devices have: a library still
        // arriving would write half a deck over a whole one.
        if moved.isEmpty, let session = MacSyncSession.current {
            let phase = await session.snapshot().phase
            guard phase == .upToDate || phase == .noAccount else { return false }
        }
        let sets = ConceptSetStore.stored()
        let filed = Set(sets.flatMap(\.cardIDs).map { $0.lowercased() })
        let unfiled = refs.filter { !filed.contains($0.id.lowercased()) }.map(\.id)
        let stories = await Self.storyIDs(among: unfiled)
        guard !Task.isCancelled else { return true }
        let cards = ConceptOrder.listing(refs, chosen: ConceptOrder.chosen(rows: Prefs.Families.conceptOrder.rows()))
            .filter { !stories.contains($0.id) }
            .map { ConceptDeckMove.Card(id: $0.id, title: $0.title, source: $0.sourceIDs.first, createdAt: $0.createdAt) }
        refreshLibraryDecksFromRows()
        let made = ConceptDeckMove.decks(
            sets: sets, cards: cards, moved: moved, decks: libraryDecks,
            sourceTitle: { conceptSourceTitle($0) }, now: Date()
        )
        guard made.moved != moved else { return true }
        for deck in made.changed {
            var deck = deck
            deck.updatedAt = Date()
            writeLibraryDeck(deck)
        }
        LibraryDeckRows.movedConcepts = made.moved
        logger.info("Moved concept cards into \(made.changed.count) decks of slides")
        return true
    }

    /// The cards that are stories (`ConceptStory`), or whose files are not on
    /// this Mac yet, which does not tell.
    private nonisolated static func storyIDs(among ids: [String]) async -> Set<String> {
        await Task.detached(priority: .utility) {
            let root = URL(fileURLWithPath: StorageService.libraryRootPath, isDirectory: true)
                .appendingPathComponent("Artifacts", isDirectory: true)
            return Set(ids.filter { id in
                let site = root.appendingPathComponent(id, isDirectory: true)
                    .appendingPathComponent(KnowledgeStore.localSiteFolderName, isDirectory: true)
                func has(_ name: String) -> Bool { FileManager.default.fileExists(atPath: site.appendingPathComponent(name).path) }
                return has(ConceptStory.fileName) || !has(SiteFilePath.entryFile)
            })
        }.value
    }
}
