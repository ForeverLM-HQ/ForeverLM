import AppKit
import Foundation
import SwiftUI
import Testing
@testable import ForeverLM

/// The Space (docs/docs-design.md, "The Space"): the sidebar's places as a
/// window remembers them, the Recents this Mac keeps, and the short dates.
@MainActor
@Suite("Space")
struct SpaceTests {
    @Test("Every place survives the window's key, a team's id included")
    func destinationKeysRoundTrip() {
        let places: [SpaceDestination] = SpaceDestination.places + [.trash, .team("team-1"), .team("a:b")]
        for place in places {
            #expect(SpaceDestination(key: place.key) == place)
        }
        // A key this build does not know, or a team with no id, is All.
        #expect(SpaceDestination(key: "") == .all)
        #expect(SpaceDestination(key: "somewhere") == .all)
        #expect(SpaceDestination(key: "team:") == .all)
    }

    @Test("The sidebar lists ChatGPT's places in its order, Slides before Sites, then Canvases, and no Chats (Home's), and no Ideas")
    func placesAreChatGPTsOrder() {
        #expect(SpaceDestination.places == [.all, .notebooks, .board, .plan, .pages, .slides, .sites, .canvases, .images, .drive])
        #expect(SpaceDestination.places(listsCanvases: false) == [.all, .notebooks, .board, .plan, .pages, .slides, .sites, .images, .drive])
        #expect(SpaceDestination.sidebarPlaces(listsCanvases: true) == [.notebooks, .board, .plan, .pages, .slides, .sites, .canvases, .images, .drive],
                "All is the landing list, not a sidebar row")
        #expect(SpaceDestination.sidebarPlaces(listsCanvases: false) == [.notebooks, .board, .plan, .pages, .slides, .sites, .images, .drive])
        // Concepts is no place of its own: its cards are in decks of slides.
        #expect(SpaceDestination(key: SpaceDestination.animations.key) == .animations)
        #expect(SpaceDestination.chats.openableKind == nil, "Home's list is no pane of the Space")
        // A window that remembered the Chats place opens on All: chats are Home's.
        #expect(SpaceDestination(key: "chats") == .all)
        // Ideas left the sidebar on 2026-10-10 for the chat: a window that
        // remembered the place opens on All.
        #expect(SpaceDestination(key: "ideas") == .all)
        #expect(SpaceDestination.canvases.openableKind == nil, "a canvas opens one at a time, not as a pane of every canvas")
        #expect(SpaceDestination.pages.openableKind == .docs)
        #expect(SpaceDestination.sites.openableKind == .sites)
        #expect(SpaceDestination.all.openableKind == nil)
        #expect(SpaceDestination.trash.openableKind == nil)
    }

    @Test("A record open beside the sidebar lights the place it is listed under")
    func listingPlace() {
        let now = Date()
        let page = ArtifactRecord(id: "p", title: "Page", homeNotebookID: nil, linkedNotebookIDs: [], createdAt: now, updatedAt: now)
        let googleDoc = ArtifactRecord(
            id: "g", title: "Doc", homeNotebookID: nil, linkedNotebookIDs: [],
            linkedURL: "https://docs.google.com/document/d/abc/edit",
            createdAt: now, updatedAt: now
        )
        let trashed = ArtifactRecord(
            id: "t", title: "Old", homeNotebookID: nil, linkedNotebookIDs: [],
            archivedAt: now, createdAt: now, updatedAt: now
        )
        let animation = ArtifactRecord(
            id: "a", title: "Seahorse trace", homeNotebookID: nil, linkedNotebookIDs: [],
            linkedURL: "foreverlm-site://a/", kind: .animation,
            createdAt: now, updatedAt: now
        )
        #expect(SpaceDestination.listing(page) == .pages)
        #expect(SpaceDestination.listing(googleDoc) == .drive)
        #expect(SpaceDestination.listing(trashed) == .trash)
        #expect(SpaceDestination.listing(animation) == .slides)
    }

    @Test("Recents keep the latest opening first, once, within capacity, across launches")
    func recentsOrderAndPersistence() throws {
        let suite = "SpaceTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let recents = SpaceRecents(defaults: defaults)
        recents.note(.artifact, id: "a", at: Date(timeIntervalSince1970: 1))
        recents.note(.image, id: "i", title: "A cell", at: Date(timeIntervalSince1970: 2))
        recents.note(.artifact, id: "a", at: Date(timeIntervalSince1970: 3))
        #expect(recents.items.map(\.id) == ["a", "i"])
        #expect(recents.items.first?.openedAt == Date(timeIntervalSince1970: 3))

        // The same kind and id from another launch reads back the same.
        let reloaded = SpaceRecents(defaults: defaults)
        #expect(reloaded.items == recents.items)
        #expect(reloaded.items.last?.title == "A cell")

        reloaded.forget(.image, id: "i")
        #expect(reloaded.items.map(\.id) == ["a"])

        for index in 0..<(SpaceRecents.capacity + 5) {
            reloaded.note(.artifact, id: "r\(index)")
        }
        #expect(reloaded.items.count == SpaceRecents.capacity)
        #expect(reloaded.items.first?.id == "r\(SpaceRecents.capacity + 4)")
    }

    @Test("An unreadable stored value reads as no Recents")
    func recentsIgnoreForeignShapes() throws {
        let suite = "SpaceTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set("not a list", forKey: SpaceRecents.preferenceKey)
        #expect(SpaceRecents(defaults: defaults).items.isEmpty)
        defaults.set([["k": "artifact"], ["k": "nonsense", "id": "x", "t": 1.0]], forKey: SpaceRecents.preferenceKey)
        #expect(SpaceRecents(defaults: defaults).items.isEmpty)
    }

    @Test("The Space's keys stay on this Mac")
    func keysAreDeviceLocal() {
        for key in [
            SpaceRecents.preferenceKey, SpaceLayout.preferenceKey, SpaceSort.preferenceKey,
            SpaceLayout.groupsByCollectionKey, "space.sidebarHidden",
        ] {
            #expect(SyncedPreferenceKeys.excluded[key] != nil)
            #expect(!SyncedPreferenceKeys.isSynced(key))
        }
    }

    @Test("Dates read as ChatGPT's short ones")
    func shortDates() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        #expect(SpaceDateText.short(now.addingTimeInterval(-20), now: now) == "now")
        #expect(SpaceDateText.short(now.addingTimeInterval(-8 * 60), now: now) == "8m")
        #expect(SpaceDateText.short(now.addingTimeInterval(-8 * 3600), now: now) == "8h")
        #expect(SpaceDateText.short(now.addingTimeInterval(-2 * 86_400), now: now) == "2d")
        #expect(SpaceDateText.short(now.addingTimeInterval(-40 * 86_400), now: now).isEmpty == false)
    }

    @Test("⌘-click chooses one row or lets it go, ⇧-click takes in the run from the last one chosen")
    func selectionClicks() {
        let order = ["a", "b", "c", "d", "e"]
        var selection = SpaceSelection()
        #expect(selection.isEmpty)
        selection.toggle("b")
        #expect(selection.ids == ["b"])
        selection.extend(to: "d", in: order)
        #expect(selection.ordered(in: order) == ["b", "c", "d"])
        // A run upward from the same anchor adds to what is chosen, as Finder's does.
        selection.extend(to: "a", in: order)
        #expect(selection.ordered(in: order) == ["a", "b", "c", "d"])
        selection.toggle("c")
        #expect(selection.ordered(in: order) == ["a", "b", "d"], "⌘-click lets a chosen row go")
        // The row let go is the anchor now: a run from it.
        selection.extend(to: "e", in: order)
        #expect(selection.ordered(in: order) == ["a", "b", "c", "d", "e"])
        #expect(selection.count == 5)
    }

    @Test("Select All takes every row drawn; a row that leaves the list leaves the selection; a run with no anchor chooses one")
    func selectionAllAndPrune() {
        var selection = SpaceSelection()
        selection.extend(to: "c", in: ["a", "b", "c"])
        #expect(selection.ids == ["c"], "no anchor yet: a ⇧-click chooses the one row")
        selection.selectAll(["a", "b", "c"])
        #expect(selection.count == 3)
        selection.keep(only: ["a", "c"])
        #expect(selection.ids == ["a", "c"])
        selection.keep(only: ["c"])
        selection.extend(to: "c", in: ["c", "d"])
        #expect(selection.ids == ["c"])
        selection.clear()
        #expect(selection.isEmpty)
        #expect(SpaceBrowseView.countLabel(1) == "1 Item")
        #expect(SpaceBrowseView.countLabel(4) == "4 Items")
    }

    @Test("A page is found by its text when every word of the search is somewhere in it")
    func pageTextWords() {
        let blocks = [DocGraphText.folded("Membrane potential collapses."), DocGraphText.folded("Then Mitophagy follows.")]
        #expect(DocGraphText.holdsEveryWord(DocGraphText.foldedWords("mitophagy MEMBRANE"), inBlocks: blocks))
        #expect(DocGraphText.holdsEveryWord(DocGraphText.foldedWords("potent"), inBlocks: blocks), "a word's start finds it")
        #expect(!DocGraphText.holdsEveryWord(DocGraphText.foldedWords("mitophagy autophagy"), inBlocks: blocks))
        #expect(!DocGraphText.holdsEveryWord([], inBlocks: blocks), "no words is no match")
        #expect(!DocGraphText.holdsEveryWord(["a"], inBlocks: []))
    }

    @Test("Last activity is the default order, as Codex's Space lists, on the Mac and the phone")
    func defaultSortIsActivity() {
        #expect(SpaceSort.standard == .activity)
        #expect(MobileSpaceSort.standard.rawValue == SpaceSort.standard.rawValue)
        #expect(SpaceSort.created.dateColumnTitle == "Created")
        #expect(SpaceSort.activity.dateColumnTitle == "Last activity")
    }
}

/// The notebooks the Space lists now that it is the home (product owner,
/// 2026-10-09; docs/docs-design.md, "The Space"): under All while active, in
/// Trash while archived, and grouped under their collections on request.
@MainActor
@Suite("Notebooks in the Space")
struct SpaceNotebooksTests {
    @Test("An animation is a Space item of its own kind, listed under Animations (product owner, 2026-11-08: \"make sure they do have their own space\")")
    func animationsHaveAPlace() {
        let vm = makeViewModel()
        let now = Date()
        vm.artifacts = [
            ArtifactRecord(
                id: "anim-1", title: "Seahorse trace", homeNotebookID: nil, linkedNotebookIDs: [],
                linkedURL: "foreverlm-site://anim-1/", teamID: vm.activeTeamID, kind: .animation,
                createdAt: now, updatedAt: now
            ),
            ArtifactRecord(id: "page-1", title: "Notes", homeNotebookID: nil, linkedNotebookIDs: [], teamID: vm.activeTeamID, createdAt: now, updatedAt: now),
        ]
        let items = SpaceCatalog.items(vm: vm, images: [])
        #expect(items.first { $0.id == "anim-1" }?.kind == .animation)
        #expect(items.first { $0.id == "page-1" }?.kind == .page)
    }

    private func notebook(_ id: String, archived: Bool = false, at seconds: TimeInterval = 0, teamID: String?) -> LearningGoalRecord {
        let date = Date(timeIntervalSince1970: 1_790_000_000 + seconds)
        return LearningGoalRecord(
            id: id,
            title: id,
            startAt: date,
            endAt: LearningGoalRecord.openEndedEndAt,
            createdAt: date,
            updatedAt: date,
            status: (archived ? LearningGoalStatus.archived : .active).rawValue,
            items: [],
            kind: LearningGoalRecord.companionKind,
            teamID: teamID
        )
    }

    private func page(_ id: String, trashed: Bool) -> SpaceItem {
        let date = Date(timeIntervalSince1970: 1_790_000_000)
        let record = ArtifactRecord(
            id: id, title: id, homeNotebookID: nil, linkedNotebookIDs: [],
            archivedAt: trashed ? date : nil, createdAt: date, updatedAt: date
        )
        return SpaceItem(id: id, kind: .page, title: id, createdAt: date, updatedAt: date, artifact: record)
    }

    @Test("An archived notebook is a Trash item, an active one an All item, each with its cover or emoji")
    func archivedNotebookIsInTrash() {
        let vm = makeViewModel()
        vm.learningGoals = [
            notebook("bio", teamID: vm.activeTeamID),
            notebook("old", archived: true, teamID: vm.activeTeamID),
        ]
        let items = SpaceCatalog.items(vm: vm, images: [])
        let active = items.first { $0.id == "bio" }
        let archived = items.first { $0.id == "old" }
        #expect(active?.kind == .notebook)
        #expect(active?.isArchived == false)
        #expect(active?.isInTrash == false, "an active notebook is never in Trash")
        #expect(archived?.kind == .notebook)
        #expect(archived?.isArchived == true, "so All never lists it")
        #expect(archived?.isInTrash == true)
        #expect(archived?.notebook?.id == "old", "the row draws its cover or emoji from the record")
        #expect(items.filter { $0.kind == .notebook }.count == 2)
    }

    @Test("Trash lists the trashed pages first and the archived notebooks after them, each run in its own order")
    func trashOrdersNotebooksLast() {
        let vm = makeViewModel()
        vm.learningGoals = [
            notebook("aging", archived: true, teamID: vm.activeTeamID),
            notebook("bio", archived: true, teamID: vm.activeTeamID),
        ]
        let notebooks = SpaceCatalog.items(vm: vm, images: []).filter { $0.kind == .notebook }
        let trashed = [notebooks[0], page("zeta", trashed: true), notebooks[1], page("alpha", trashed: true)]
        let ordered = SpaceCatalog.trashOrder(trashed)
        #expect(ordered.map(\.id) == ["zeta", "alpha", notebooks[0].id, notebooks[1].id])
        let everyOneInTrash = ordered.allSatisfy { $0.isInTrash }
        #expect(everyOneInTrash)
    }

    @Test("Chats lists a notebook's chats beside the loose and the hidden ones, never a memory review, whatever the rail's filter")
    func chatsPlaceListsEveryChat() {
        let vm = makeViewModel()
        let date = Date(timeIntervalSince1970: 1_790_000_000)
        vm.learningGoals = [notebook("bio", teamID: vm.activeTeamID)]
        vm.reviewSessionLinks = [
            ReviewSessionRecord(id: "in-bio", title: "About cells", createdAt: date, status: "active", sourceIDs: ["s1"], goalID: "bio"),
            ReviewSessionRecord(id: "loose", title: "", createdAt: date.addingTimeInterval(60), status: "active", sourceIDs: []),
            ReviewSessionRecord(id: "tucked", title: "Put away", createdAt: date.addingTimeInterval(120), status: "active", sourceIDs: [], hiddenAt: date),
            ReviewSessionRecord(id: MemoryReviewSession.sessionID(for: date), title: "Memory", createdAt: date, status: "active", sourceIDs: []),
        ]
        // The rail's chats can be narrowed to a source; the Space's Chats never is.
        vm.reviewSessionFilter = .source("s1")
        let items = SpaceCatalog.chatItems(vm: vm)
        #expect(items.map(\.id) == ["tucked", "loose", "in-bio"], "newest first; a day's memory review is Memory's")
        let byID = Dictionary(uniqueKeysWithValues: items.map { ($0.id, $0) })
        #expect(byID["in-bio"]?.kind == .chat)
        #expect(byID["in-bio"]?.location == "bio", "the Notebook column names the chat's notebook")
        #expect(byID["loose"]?.location == nil, "a chat in no notebook reads —")
        #expect(byID["loose"]?.title == "Untitled chat")
        #expect(byID["tucked"]?.isHidden == true, "so only the Hidden scope lists it")
        #expect(byID["in-bio"]?.otherWindowDestination == .chat("in-bio"))
        #expect(byID["in-bio"].map { vm.notebooksHolding($0.filing) } == ["bio"])
        #expect(byID["loose"].map { vm.notebooksHolding($0.filing).isEmpty } == true, "Not in a Notebook finds it")
    }

    @Test("A page in the Trash is a Trash item and a live page is not")
    func pagesFollowTheSameRule() {
        #expect(page("a", trashed: true).isInTrash)
        #expect(!page("b", trashed: false).isInTrash)
    }

    @Test("Group by Collection puts each notebook under every collection it is in, then everything else")
    func groupsUnderCollections() {
        let vm = makeViewModel()
        vm.learningGoals = (["aging", "bio", "neuro", "loose"]).map { notebook($0, teamID: vm.activeTeamID) }
        let items = SpaceCatalog.items(vm: vm, images: [])
            .filter { $0.kind == .notebook }
            .sorted { $0.title < $1.title }
        let collections = NotebookCollections(
            names: ["nbc-a": "Aging", "nbc-b": "Brains", "nbc-empty": "Zeta"],
            memberships: ["aging": ["nbc-a"], "bio": ["nbc-a", "nbc-b"], "neuro": ["nbc-b"]]
        )
        let sections = SpaceCatalog.groupedByCollection(
            items + [page("a-page", trashed: false)],
            ordered: collections.ordered,
            collections: collections,
            keepsEmpty: true
        )
        #expect(sections.map(\.id) == ["nbc-a", "nbc-b", "nbc-empty", "none"])
        #expect(sections[0].items.map(\.id) == ["aging", "bio"])
        #expect(sections[1].items.map(\.id) == ["bio", "neuro"], "a notebook in two collections is in both runs")
        #expect(sections[2].items.isEmpty, "an empty collection keeps its heading so it can be renamed or deleted")
        #expect(sections[3].collection == nil)
        #expect(sections[3].items.map(\.id) == ["loose", "a-page"], "the other kinds and the uncollected notebooks")

        // Narrowed by a search, a scope or a notebook filter, an empty collection has no heading.
        let narrowed = SpaceCatalog.groupedByCollection(
            items, ordered: collections.ordered, collections: collections, keepsEmpty: false
        )
        #expect(narrowed.map(\.id) == ["nbc-a", "nbc-b", "none"])
    }

    @Test("A library with no collection offers no grouping and every item is one run")
    func noCollectionsNoHeadings() {
        let vm = makeViewModel()
        vm.learningGoals = [notebook("bio", teamID: vm.activeTeamID)]
        let items = SpaceCatalog.items(vm: vm, images: [])
        let sections = SpaceCatalog.groupedByCollection(items, ordered: [], collections: NotebookCollections(), keepsEmpty: true)
        #expect(sections.map(\.id) == ["none"])
        #expect(sections[0].items.map(\.id) == items.map(\.id))
    }
}

/// A link to a concept card opens the card itself (product owner, 2026-12-26:
/// "it doesn't open the correct thing right away; it just goes to concept").
@MainActor
@Suite("A link to a concept card")
struct ConceptCardLinkOpeningTests {
    private static let cardID = "dd75535a-725f-4a68-8749-ee68632208e7"

    private func makeViewModel() throws -> (StudioViewModel, URL) {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("ConceptCardLink_\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        return (StudioViewModel(storageService: StorageService(storeRoot: root), observeCloudKitChanges: false), root)
    }

    private func card(_ id: String) -> ArtifactRecord {
        ArtifactRecord(
            id: id, title: "Card \(id)", homeNotebookID: nil, linkedNotebookIDs: [],
            linkedURL: "foreverlm-site://\(id)/", kind: .animation, createdAt: Date(), updatedAt: Date()
        )
    }

    /// The Space's list as a window holds it: its place is the window's.
    private struct Host: View {
        let window: StudioWindowState
        @State private var search = ""

        var body: some View {
            SpaceBrowseView(
                destination: SpaceDestination(key: window.spaceDestinationKey),
                showsPlaceMenu: false, searchText: $search, searchFocusRequest: 0,
                onSelectPlace: { window.spaceDestinationKey = $0.key },
                onOpen: { _ in }, onNewPage: {}, onLink: { _ in }, onNewSpace: {}
            )
        }
    }

    @Test("The card opens from any place of the Space, not only from Slides",
          arguments: [SpaceDestination.all, .notebooks, .pages, .slides])
    func opensTheCardFromAnyPlace(place: SpaceDestination) async throws {
        let (vm, root) = try makeViewModel()
        defer { try? FileManager.default.removeItem(at: root) }
        vm.artifacts = [card("another-card"), card(Self.cardID)]
        vm.hasLoadedArtifactsOnce = true
        let state = vm.activeWindowState
        state.spaceDestinationKey = place.key

        let window = NSWindow(contentRect: CGRect(x: -20_000, y: -20_000, width: 900, height: 700),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer {
            window.orderOut(nil)
            window.contentView = nil
        }
        window.contentView = NSHostingView(rootView: Host(window: state).environment(vm).environment(state))
        window.orderFrontRegardless()
        for _ in 0..<10 {
            window.displayIfNeeded()
            try await Task.sleep(for: .milliseconds(25))
        }
        #expect(state.linkedArtifactIDsOnScreen.isEmpty, "the list is up, with no card open")

        await vm.open(.doc(Self.cardID), at: "11c3")
        #expect(state.spaceDestinationKey == SpaceDestination.animations.key)
        for _ in 0..<80 where !state.linkedArtifactIDsOnScreen.contains(Self.cardID) {
            window.displayIfNeeded()
            try await Task.sleep(for: .milliseconds(25))
        }
        #expect(state.linkedArtifactIDsOnScreen == [Self.cardID], "the card's own page is what the Space shows")
        #expect(state.conceptViewerNextCardID == nil)
        #expect(vm.conceptPartRequest == nil, "the card's page took the place inside it")
    }

    @Test("A card in a deck opens in its deck, the one on screen first; one in none opens alone")
    func opensInItsDeck() throws {
        let (vm, root) = try makeViewModel()
        defer { try? FileManager.default.removeItem(at: root) }
        vm.artifacts = [card("in-two"), card("in-none")]
        var decks = LibraryDecks()
        for id in ["deck-a", "deck-b"] {
            decks = decks.setting(LibraryDeck(id: id, name: id, createdAt: Date(), updatedAt: Date(), entries: [.init("in-two")]), for: id)
        }
        vm.libraryDecks = decks
        let state = vm.activeWindowState
        state.spaceDestinationKey = SpaceDestination.deck("deck-b").key
        #expect(vm.placeAsking(forConceptCard: "in-two", in: state) == .deck("deck-b"))
        #expect(state.deckSlideAsk == .init(deckID: "deck-b", slideID: "in-two"))
        #expect(state.conceptViewerNextCardID == nil)
        #expect(vm.placeAsking(forConceptCard: "in-none", in: state) == .animations)
        #expect(state.conceptViewerNextCardID == "in-none")
        #expect(state.deckSlideAsk == nil)
    }

    @Test("A link to one place inside a card asks the card's page for it; a card's plain link and a page's anchor do not")
    func asksForThePart() async throws {
        let (vm, root) = try makeViewModel()
        defer { try? FileManager.default.removeItem(at: root) }
        let now = Date()
        vm.artifacts = [
            card(Self.cardID),
            ArtifactRecord(id: "page", title: "Page", homeNotebookID: nil, linkedNotebookIDs: [], createdAt: now, updatedAt: now),
        ]
        await vm.open(.doc(Self.cardID))
        #expect(vm.conceptPartRequest == nil)
        await vm.open(.doc("page"), at: "11c3")
        #expect(vm.conceptPartRequest == nil)

        await vm.open(.doc(Self.cardID), at: "11c3")
        let first = try #require(vm.conceptPartRequest)
        #expect(first.cardID == Self.cardID)
        #expect(first.part == "11c3")
        await vm.open(.doc(Self.cardID), at: "11c3")
        #expect(vm.conceptPartRequest != first, "the same link again goes back to the place")
    }

    @Test("A link to a card still on its way says so, and opens the card when it arrives")
    func waitsForACardOnItsWay() async throws {
        let (vm, root) = try makeViewModel()
        defer { try? FileManager.default.removeItem(at: root) }
        let opening = Task { await vm.open(.doc(Self.cardID)) }
        for _ in 0..<80 where vm.awaitedArtifactID == nil { try await Task.sleep(for: .milliseconds(25)) }
        #expect(vm.awaitedArtifactID == Self.cardID)
        #expect(vm.toastMessage?.contains("iCloud") == true)
        #expect(vm.activeWindowState.conceptViewerNextCardID == nil)
        vm.artifacts = [card(Self.cardID)]
        await opening.value
        #expect(vm.activeWindowState.conceptViewerNextCardID == Self.cardID)
        #expect(vm.awaitedArtifactID == nil)
    }
}
