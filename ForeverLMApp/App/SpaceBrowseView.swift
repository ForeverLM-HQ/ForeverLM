#if os(macOS)
import AppKit
import SwiftUI

/// One thing the Space lists: a page, a linked Google Doc, a site, a mnemonic
/// reading in no notebook, a canvas, a list, a picture, a
/// notebook or a course, listed under All (docs/docs-design.md, "The Space");
/// or a chat, which Home's list alone shows; or one of the learner's spaces
/// while it is in Trash, which Trash alone lists.
struct SpaceItem: Identifiable {
    enum Kind: Equatable {
        case page, googleDoc, site, animation, reading, canvas, slideDeck, goalList, ideaList, image, notebook, course, chat, space
    }

    /// The record's id, or `image:<image id>` for a picture.
    let id: String
    let kind: Kind
    let title: String
    let createdAt: Date
    let updatedAt: Date
    /// The record, for everything but a picture.
    var artifact: ArtifactRecord?
    /// The picture, for a picture.
    var image: GeneratedImageStore.ImageGroup?
    /// The canvas, for a canvas.
    var canvas: KnowledgeMapCanvas?
    /// The list, for a list of goals or ideas.
    var spaceList: SpaceList?
    /// The deck, for a deck of slides.
    var deck: LibraryDeck?
    /// The notebook, for a notebook.
    var notebook: LearningGoalRecord?
    /// The course's id (its group name), for a course.
    var courseID: String?
    /// The chat, for a chat.
    var chat: ReviewSessionRecord?
    /// The space, for one of the learner's spaces in Trash.
    var pageSpace: PageSpace?
    /// Where it lives, for the list's second column: its notebooks, or for a
    /// team's record the team.
    var location: String?
    /// The team whose record this is when it is listed in My Library
    /// (docs/teams-design.md, decision 18); nil for the learner's own.
    var teamName: String?
    /// Every team holding it: the team whose record it is, or the teams
    /// holding a copy of a personal original.
    var teamIDs: Set<String> = []
    var isPublished = false
    /// Where it lives (`NotebookIndexFiling`), for the notebook filter and
    /// Add to Notebook ▸.
    var filing = NotebookIndexFiling()
    /// Whether the open library owns it, so its menu may rename and trash it.
    var isOwnedHere = true

    var isShared: Bool { teamName != nil || !teamIDs.isEmpty }
    /// In Trash: a record archived, a canvas or a list trashed, or a notebook
    /// archived (Trash is the notebooks' archive).
    var isArchived: Bool {
        artifact?.isArchived == true || canvas?.isTrashed == true || spaceList?.isTrashed == true || deck?.isTrashed == true
            || notebook?.isArchived == true || pageSpace != nil
    }
    var isHidden: Bool { artifact?.isHidden == true || chat?.isHidden == true }
    /// What Trash lists: everything archived or trashed. A picture is deleted
    /// from its sheet and never trashed.
    var isInTrash: Bool { isArchived && kind != .image }

    /// Where Open in Other Window takes it: the same place a click does.
    var otherWindowDestination: StudioWindowDestination? {
        if let canvas { return .canvas(canvas.id) }
        if let spaceList { return .spaceList(spaceList.id) }
        if let deck { return .deck(deck.id) }
        if let notebook { return .notebook(notebook.id) }
        if let courseID { return .course(courseID) }
        if let chat { return .chat(chat.id) }
        guard let artifact else { return nil }
        return teamName != nil ? .teamArtifact(artifact.id) : .doc(artifact.id)
    }
}

/// How the Space's lists are cut: every item, the learner's own, what a team
/// has, what is published on foreverlm.com, and what was hidden — ChatGPT's
/// All / Your items / Shared with you, with ForeverLM's two states beside.
enum SpaceScope: String, CaseIterable, Identifiable {
    case all, yours, shared, published, hidden

    var id: String { rawValue }

    var title: String {
        switch self {
        case .all: return "All"
        case .yours: return "Yours"
        case .shared: return "Shared"
        case .published: return "Published"
        case .hidden: return "Hidden"
        }
    }
}

/// The Space list's order. Last activity is the default, as Codex's Space
/// lists by it (product owner, 2026-10-13: "at first it should be a copy of
/// the codex ... functionality"). Date Created (product owner, 2026-09-29: "just
/// do it by creation date and time") stays one choice away; opening a
/// page is a read and never moves it (docs/ui-design.md, "Opening is a read").
enum SpaceSort: String, CaseIterable, Identifiable {
    case created, activity, name

    static let preferenceKey = Prefs.Space.sort.name
    /// The order a Mac that never chose one lists in.
    static let standard: SpaceSort = .activity

    var id: String { rawValue }

    var title: String {
        switch self {
        case .created: return "Date Created"
        case .activity: return "Last Activity"
        case .name: return "Name"
        }
    }

    /// The list's date column, named for the order it shows.
    var dateColumnTitle: String {
        switch self {
        case .created, .name: return "Created"
        case .activity: return "Last activity"
        }
    }
}

/// List or grid, as ChatGPT's All offers; this Mac's choice.
enum SpaceLayout: String {
    case list, grid

    static let preferenceKey = Prefs.Space.layout.name
    /// All grouped under its collections' headings (the sort and filter
    /// menu's Group by Collection): this Mac's choice, like the layout.
    static let groupsByCollectionKey = Prefs.Space.groupByCollection.name
}

/// The rows chosen in a Space list, as Codex's Space selects several pages
/// ("Select all", "These # selected pages"; docs/codex-parity-audit.md, item
/// 35): ⌘-click adds or takes away one, ⇧-click takes in the run from the last
/// one chosen, and while anything is chosen a plain click does the same as
/// ⌘-click, so the learner is choosing until they clear it. What is chosen is
/// this list's, never stored.
struct SpaceSelection: Equatable {
    private(set) var ids: Set<String> = []
    /// The row a ⇧-click's run starts from: the last one chosen alone.
    private(set) var anchor: String?

    var isEmpty: Bool { ids.isEmpty }
    var count: Int { ids.count }

    func contains(_ id: String) -> Bool { ids.contains(id) }

    /// ⌘-click: chooses `id`, or lets it go; either way it anchors the next run.
    mutating func toggle(_ id: String) {
        if ids.remove(id) == nil { ids.insert(id) }
        anchor = id
    }

    /// ⇧-click: every row from the anchor to `id` in `order` (the list as it is
    /// drawn) is chosen, beside what was chosen already, as Finder adds a run.
    /// With no anchor in the list, `id` is chosen and anchors the next run.
    mutating func extend(to id: String, in order: [String]) {
        guard let anchor, let from = order.firstIndex(of: anchor), let to = order.firstIndex(of: id) else {
            ids.insert(id)
            anchor = id
            return
        }
        ids.formUnion(order[min(from, to)...max(from, to)])
    }

    /// Select All: every row of the list.
    mutating func selectAll(_ order: [String]) {
        ids = Set(order)
        anchor = order.first
    }

    mutating func clear() {
        ids = []
        anchor = nil
    }

    /// What is still on the list: a row gone (trashed, filtered out, moved
    /// elsewhere) is no longer chosen.
    mutating func keep(only shown: Set<String>) {
        ids.formIntersection(shown)
        if let anchor, !shown.contains(anchor) { self.anchor = nil }
    }

    /// The chosen rows in the list's order.
    func ordered(in order: [String]) -> [String] {
        order.filter { ids.contains($0) }
    }
}

/// Every Space item the open library holds, built once a pass.
@MainActor
enum SpaceCatalog {
    /// The learner's decks of slides, each its own name and dates.
    static func deckItems(vm: StudioViewModel) -> [SpaceItem] {
        vm.listedLibraryDecks.map { deck in
            SpaceItem(
                id: deck.id,
                kind: .slideDeck,
                title: deck.name,
                createdAt: deck.createdAt,
                updatedAt: deck.updatedAt,
                deck: deck
            )
        }
    }

    /// The concept cards in no deck: the stories, each a deck of its own, and a
    /// card until it is put in one. A team has no decks: every card it holds.
    static func storyItems(vm: StudioViewModel) -> [SpaceItem] {
        if vm.activeTeamID != nil { return pageItems(vm.artifacts.filter(\.isAnimation), vm: vm) }
        let inDecks = vm.slideIDsInDecks
        return pageItems(vm.conceptCards.filter { !inDecks.contains($0.id.lowercased()) }, vm: vm)
    }

    private static func pageItems(_ artifacts: [ArtifactRecord], vm: StudioViewModel) -> [SpaceItem] {
        var items: [SpaceItem] = []
        items.reserveCapacity(artifacts.count)
        for artifact in artifacts {
            // A member's draft opens through Edit on the team copy; an audio
            // overview is its notebook's; a card deck is a source's private
            // drafts. An animation is listed, in a place of its own
            // (`SpaceDestination.animations`).
            guard !TeamContentIdentity.isDraftArtifactID(artifact.id),
                  !vm.isAudioOverview(artifact),
                  !artifact.isCardDeck else { continue }
            // A reading a notebook holds is listed there alone; in Trash it
            // is listed so it can be restored.
            if !artifact.isArchived, vm.isListedOnlyInItsNotebook(artifact) { continue }
            let kind: SpaceItem.Kind
            if artifact.linkedKind == .googleDoc {
                kind = .googleDoc
            } else if artifact.section == .animations {
                kind = .animation
            } else if artifact.section == .sites {
                kind = .site
            } else if artifact.isMnemonicReading {
                kind = .reading
            } else {
                kind = .page
            }
            let teamName = artifact.teamID.map { id in vm.teams.first { $0.id == id }?.name ?? "a team" }
            let filingIDs = NotebookMembership.filingNotebookIDs(of: artifact)
            let notebookNames = filingIDs.compactMap { $0 }.compactMap { vm.notebook(id: $0)?.title }
            items.append(SpaceItem(
                id: artifact.id,
                kind: kind,
                title: artifact.title,
                createdAt: artifact.createdAt,
                updatedAt: artifact.updatedAt,
                artifact: artifact,
                location: teamName ?? (notebookNames.isEmpty ? nil : notebookNames.map { NotebookTitle($0).text }.joined(separator: ", ")),
                teamName: vm.activeTeamID == nil ? teamName : nil,
                teamIDs: vm.artifactTeamIDs[artifact.id] ?? artifact.teamID.map { Set([$0]) } ?? [],
                isPublished: vm.publishedDocStatuses[artifact.id] != nil,
                filing: .filed(filingIDs),
                isOwnedHere: vm.activeTeamID != nil || artifact.teamID == nil
            ))
        }
        return items
    }

    static func items(vm: StudioViewModel, images: [GeneratedImageStore.ImageGroup]) -> [SpaceItem] {
        var items = pageItems(vm.artifacts, vm: vm)
        // The learner's canvases, where the Space lists them: each its own
        // name and dates, in no notebook and no team.
        for canvas in vm.listedCanvases {
            items.append(SpaceItem(
                id: canvas.id,
                kind: .canvas,
                title: canvas.name,
                createdAt: canvas.createdAt,
                updatedAt: canvas.updatedAt,
                canvas: canvas
            ))
        }
        // The learner's decks of slides, each its own name and dates.
        items += deckItems(vm: vm)
        // The learner's lists of goals and ideas, in no notebook (the
        // column under Notebook stays empty), with the latest change to one
        // of what they hold as their activity.
        for list in vm.listedSpaceLists {
            items.append(SpaceItem(
                id: list.id,
                kind: list.kind == .goals ? .goalList : .ideaList,
                title: list.name,
                createdAt: list.createdAt,
                updatedAt: vm.spaceListContents(list).updatedAt,
                spaceList: list
            ))
        }
        // The notebooks and the courses of the open library (product owner,
        // 2026-10-09: "we need one kind of page with all the notebooks; but
        // perhaps that can just be in spaces"), so All lists them beside the
        // pages. A notebook is dated by the last time the learner worked in
        // it, a course by its first lecture. An archived notebook is listed
        // too, in Trash alone, dated by its last change.
        for goal in vm.notebooks {
            items.append(notebookItem(goal, updatedAt: vm.notebookRecency.lastWorkedAt(goal.id, updatedAt: goal.updatedAt), vm: vm))
        }
        for goal in vm.archivedNotebooks {
            items.append(notebookItem(goal, updatedAt: goal.updatedAt, vm: vm))
        }
        for courseID in vm.shownCourseGroupNames {
            let began = vm.courseLectures(for: courseID).map(\.createdAt).min() ?? Date()
            items.append(SpaceItem(
                id: "course:\(courseID)",
                kind: .course,
                title: vm.courseDisplayName(courseID),
                createdAt: began,
                updatedAt: began,
                courseID: courseID
            ))
        }
        // The learner's spaces in Trash (Codex's Trash holds spaces as
        // pages), dated by when they went there.
        for space in vm.trashedPageSpaces {
            let trashed = vm.pageSpaces.trashedDate(space.id) ?? Date()
            items.append(SpaceItem(
                id: space.id,
                kind: .space,
                title: NotebookTitle(space.name).text,
                createdAt: trashed,
                updatedAt: trashed,
                pageSpace: space
            ))
        }
        for group in images {
            items.append(SpaceItem(
                id: "image:\(group.imageID)",
                kind: .image,
                title: GeneratedImageActions.title(for: group),
                createdAt: group.versions.last?.createdAt ?? group.updatedAt,
                updatedAt: group.updatedAt,
                image: group,
                location: group.notebookID.flatMap { vm.notebook(id: $0) }.map { NotebookTitle($0.title).text },
                filing: .filed([group.notebookID])
            ))
        }
        return items
    }

    /// The chats of the open library, for Home's list (`spaceChats`):
    /// those in a notebook beside those in none, and the hidden ones, which
    /// only its Hidden scope shows. Built only while Chats is on screen, so a
    /// long history is never walked for the other places.
    static func chatItems(vm: StudioViewModel) -> [SpaceItem] {
        // A chat on a Goal is listed under the notebook the Goal draws on,
        // as the rail files it.
        var titles: [String: String] = [:]
        for goal in vm.notebooks + vm.archivedNotebooks {
            titles[goal.id] = NotebookTitle(goal.title).text
        }
        var notebookOfGoal: [String: String] = [:]
        for goal in vm.learningGoals where goal.isGoal {
            if let parent = goal.parentNotebookID, !parent.isEmpty { notebookOfGoal[goal.id] = parent }
        }
        return vm.spaceChats().map { session in
            let notebookID = session.goalID.flatMap { titles[$0] != nil ? $0 : notebookOfGoal[$0] }
            return SpaceItem(
                id: session.id,
                kind: .chat,
                title: session.title.isEmpty ? "Untitled chat" : session.title,
                // A chat keeps no date of its last turn, so it is dated by
                // when it began.
                createdAt: session.createdAt,
                updatedAt: session.createdAt,
                chat: session,
                location: notebookID.flatMap { titles[$0] }.flatMap { $0.isEmpty ? nil : $0 },
                teamIDs: session.teamID.map { Set([$0]) } ?? [],
                filing: .filed([session.goalID]),
                // A team's snapshot is read, never renamed, refiled or deleted.
                isOwnedHere: !session.isTeamSnapshot
            )
        }
    }

    /// A notebook as the Space lists it: its cover or emoji on its colour,
    /// owned here unless its team shared it read-only.
    private static func notebookItem(_ goal: LearningGoalRecord, updatedAt: Date, vm: StudioViewModel) -> SpaceItem {
        let title = NotebookTitle(goal.title).text
        return SpaceItem(
            id: goal.id,
            kind: .notebook,
            title: title.isEmpty ? "Untitled notebook" : title,
            createdAt: goal.createdAt,
            updatedAt: updatedAt,
            notebook: goal,
            filing: .filed([goal.id]),
            isOwnedHere: !vm.isNotebookReadOnly(goal)
        )
    }
}

/// What beside the Space sidebar shows for a place: the place's name, the
/// search and New on one line, the filters and the view controls under it,
/// then the items as a list (ChatGPT's default: Name | Notebook | Created) or
/// a grid of pictures; Images as a grid of pictures always, Trash with
/// Restore and Delete Forever.
struct SpaceBrowseView: View {
    @Environment(StudioViewModel.self) private var vm
    /// The window the list is in, where a canvas opens.
    @Environment(StudioWindowState.self) private var windowState: StudioWindowState?
    @Environment(\.studioSpacePane) private var spacePane
    let destination: SpaceDestination
    /// Draws the place's name as a menu of every place: the pane is too
    /// narrow for the sidebar, which has stepped aside.
    let showsPlaceMenu: Bool
    @Binding var searchText: String
    /// Bumped by the sidebar's search: the field takes the focus.
    let searchFocusRequest: Int
    let onSelectPlace: (SpaceDestination) -> Void
    /// Opens a record; pictures open here, in their sheet.
    let onOpen: (ArtifactRecord) -> Void
    let onNewPage: () -> Void
    let onLink: (ArtifactSection) -> Void
    let onNewSpace: () -> Void
    /// False for a place kept behind the one shown (`KeptPlaces`): it takes
    /// nothing asked of the window, goes nowhere, and lists what it last did.
    var isInFront = true
    @State private var lastItems = LastItems()
    private final class LastItems { var items: [SpaceItem]? }

    @WindowStorage(Prefs.Space.layout, default: SpaceLayout.list) private var layout: SpaceLayout
    @WindowStorage(Prefs.Space.sort, default: SpaceSort.standard) private var sort: SpaceSort
    @State private var scope: SpaceScope = .all
    @State private var notebookFilter: ArtifactsNotebookFilter = .all
    @State private var images: [GeneratedImageStore.ImageGroup] = []
    @State private var openedImage: GeneratedImageStore.ImageGroup?
    @State private var conceptReview: ConceptReview?
    /// The rows of the source table Concepts is narrowed to
    /// (`ConceptSourceChoice.id`: a source, or a book), and whether the
    /// table is up.
    @State private var conceptSourcesChosen: Set<String> = []
    @State private var pickingConceptSource = false
    /// The card Concepts shows alone, in place of its grid (`ConceptViewer`);
    /// nil while the grid is up.
    @State private var conceptCardID: String?
    @State private var renaming: SpaceItem?
    @State private var renameDraft = ""
    /// The page Move to Page… is asking a parent for.
    @State private var movingToPage: ArtifactRecord?
    /// The chat Move to Notebook… is asking a notebook for.
    @State private var movingChat: ReviewSessionRecord?
    /// The pages whose subpages the list shows, as their ids joined by commas:
    /// this Mac's own arrangement, like Recents' fold (`space.pagesExpanded`).
    @WindowStorage(Prefs.Space.pagesExpanded) private var expandedPagesRaw
    /// The records Delete Forever or Empty Trash asks about.
    @State private var deletingForever: [String] = []
    /// The list whose Rename… its own name's menu asked for.
    @State private var renamingList: SpaceList?
    @State private var listWidth: CGFloat = 0
    /// All under its collections' headings (`SpaceLayout.groupsByCollectionKey`).
    @WindowStorage(Prefs.Space.groupByCollection) private var groupsByCollection
    /// The question a notebook's menu asked, answered on its row or card.
    @State private var notebookDialog: SpaceNotebookDialog?
    /// The chat Delete… asks about.
    @State private var deletingChat: SpaceItem?
    /// The name a collection is asked for: New Collection… under a notebook's
    /// Add to Collection ▸, or a heading's Rename Collection….
    @State private var collectionNameRequest: NotebookCollectionNameRequest?
    /// The collection a heading's Delete Collection… asks about.
    @State private var collectionToDelete: NotebookCollection?
    /// A set of concept cards whose name is being asked for.
    @State private var conceptSetNameRequest: ConceptSetNameRequest?
    /// The web of sets shown as a map.
    @State private var conceptWebRequest: ConceptWebRequest?
    /// The rows chosen for the selection bar (`SpaceSelection`).
    @State private var selection = SpaceSelection()
    /// The pages whose text holds the search's words (`pageIDsMatchingText`),
    /// and the search they answer, so a stale answer finds nothing.
    @State private var textMatches: Set<String> = []
    @State private var textMatchesQuery = ""
    private let previews = ArtifactPreviewStore.shared

    private var query: String { searchText.trimmingCharacters(in: .whitespacesAndNewlines) }

    /// Pictures are this Mac's files, read only where they are listed: in
    /// Images alone. All leaves them out, as a space does, since a talk's
    /// slides saved for a canvas are dozens of pictures that buried the
    /// learner's pages (product owner, 2026-10-13: "why do all these things
    /// show up like this?", then "yes please do that").
    private var listsImages: Bool {
        vm.activeTeamID == nil && destination == .images
    }

    var body: some View {
        // The Board is columns of cards, wider than a place's column, with a
        // head of its own (`SpaceBoardPage`); the Plan is a list of quarters
        // or weeks, not of items (`SpacePlanPage`); every other place is a
        // list of items.
        if destination == .board {
            SpaceBoardPage(searchText: $searchText, searchFocusRequest: searchFocusRequest)
                .environment(\.spacePlaceNamedBySidebar, !showsPlaceMenu)
        } else if destination == .plan {
            SpacePlanPage()
                .environment(\.spacePlaceNamedBySidebar, !showsPlaceMenu)
        } else if let deckID = destination.deckID, let deck = vm.shownLibraryDeck(deckID) {
            LibraryDeckPage(deck: deck, showDecks: {
                onSelectPlace(.slides)
                windowState?.returnToSpacePlace(SpaceDestination.slides.key, in: spacePane)
            }, paneTabIsInFront: isInFront)
                .id(deck.id)
        } else {
            placeList
        }
    }

    /// What the place chooses from. Behind another place it is what was read
    /// last, so a change to the library reads the catalog once, not once a
    /// place kept.
    private var catalogItems: [SpaceItem] {
        if !isInFront, let last = lastItems.items { return last }
        let items = switch destination {
        case .chats: SpaceCatalog.chatItems(vm: vm)
        case .slides: SpaceCatalog.deckItems(vm: vm) + SpaceCatalog.storyItems(vm: vm)
        default: SpaceCatalog.items(vm: vm, images: listsImages ? images : [])
        }
        lastItems.items = items
        return items
    }

    @ViewBuilder
    private var placeList: some View {
        // Chats lists the chats and nothing else, and no other place lists one.
        // Slides lists the decks and the stories alone, so a page saved meanwhile
        // neither builds the catalog for it nor draws it again.
        let all = catalogItems
        let inPlace = all.filter { lists($0) }
        // Read once for the whole list: the notebook filter asks for every
        // notebook's id, and asking per item rebuilt the notebook list for
        // each row on every redraw.
        let filters = SpaceItemFilters(
            scope: effectiveScope,
            notebookFilter: effectiveNotebookFilter,
            query: query,
            textMatches: textMatchesQuery == query ? textMatches : [],
            conceptSources: effectiveConceptSources
        )
        let filtered = sorted(inPlace.filter { passesFilters($0, filters) })
        // Trash lists what was trashed first, then the archived notebooks.
        let shown = destination == .trash ? SpaceCatalog.trashOrder(filtered) : filtered
        let sections = collectionSections(shown) ?? conceptSetSections(shown)
        let runs = sections ?? [SpaceCollectionSection(collection: nil, items: shown)]
        // The rows as they are drawn, for a ⇧-click's run and Select All.
        let drawn = selectsRows ? drawnOrder(runs) : []
        let selected = selection.isEmpty ? [] : shown.filter { selection.contains($0.id) }
        // Concepts with one card up: the head stays, and the card takes the
        // rest of the pane in place of the grid.
        let viewed = conceptViewerItem(in: all)
        let walk = ConceptWalk(
            filters: conceptWalkKey(filters),
            listed: viewed == nil ? [] : shown.map(\.id),
            viewedID: viewed?.id
        )
        Group {
            if let viewed, let card = viewed.artifact {
                conceptViewer(viewed, card: card, inPlace: inPlace, shown: shown)
            } else {
                placeScroll(inPlace: inPlace, shown: shown, sections: sections, runs: runs, drawn: drawn, selected: selected)
            }
        }
        .task(id: listsImages) { await loadImages() }
        // The card on screen went (deleted, hidden, or another library came
        // up): Concepts is its grid again.
        //
        // A card the list held and no longer does gives way to one it does
        // hold: the first, when a filter left it out (product owner,
        // 2026-12-21: "if the card that's currently shown doesn't match that
        // filter; it should auto switch to a card that does"), else the one
        // that stood after it. A card a link asked for that the list never
        // held (hidden, in Trash) stays, as it did.
        .onChange(of: walk) { old, new in
            guard let shownID = conceptCardID else { return }
            if old.listed.contains(shownID), !new.listed.contains(shownID) {
                conceptCardID = old.filters != new.filters
                    ? new.listed.first
                    : ConceptWalk.successor(of: shownID, in: old.listed, among: new.listed)
            } else if new.viewedID == nil {
                conceptCardID = nil
            }
        }
        .sheet(isPresented: $pickingConceptSource) {
            ConceptSourceSheet(
                sources: conceptSourceChoices,
                chosen: $conceptSourcesChosen,
                close: { pickingConceptSource = false }
            )
        }
        // What pages say, searched off the main actor once the typing rests.
        .task(id: searchesPageText ? query : "") {
            let asked = searchesPageText ? query : ""
            guard !asked.isEmpty else {
                textMatches = []
                textMatchesQuery = ""
                return
            }
            try? await Task.sleep(for: .milliseconds(180))
            guard !Task.isCancelled else { return }
            let found = await vm.pageIDsMatchingText(asked)
            guard !Task.isCancelled else { return }
            textMatches = found
            textMatchesQuery = asked
        }
        // A card asked for from elsewhere (a link, a chat, a close-up just
        // drawn) is shown here, alone. The place and the card are heard as one
        // change: a link asks for both at once, and heard apart, the card was
        // taken first and then cleared with the place that was left, so the
        // link landed on the grid (product owner, 2026-12-26: "it doesn't open
        // the correct thing right away; it just goes to concept").
        .onChange(of: PlaceAsk(destination: destination, conceptCardID: windowState?.conceptViewerNextCardID, isInFront: isInFront), initial: true) { old, new in
            if old.destination != new.destination {
                scope = .all
                conceptSourcesChosen = []
                conceptCardID = nil
                selection.clear()
            }
            takeRequestedConceptCard()
            leaveConceptsWithoutCard()
        }
        .onChange(of: conceptCardID) { _, _ in leaveConceptsWithoutCard() }
        .onChange(of: drawn) { _, drawn in
            selection.keep(only: Set(drawn))
        }
        .onChange(of: isInFront && isMissingPlace, initial: true) { _, isMissing in
            if isMissing { onSelectPlace(.all) }
        }
        // A list shown is a Recents entry, as a page opened is; one gone
        // since (deleted here or elsewhere) shows All instead.
        .onChange(of: isInFront ? destination.spaceListID : nil, initial: true) { _, id in
            guard let id else { return }
            if vm.spaceLists.list(id) == nil {
                onSelectPlace(.all)
            } else {
                SpaceRecents.shared.note(.list, id: id)
            }
        }
        // A deck shown draws its own page; one gone since shows the others.
        .onChange(of: isInFront ? destination.deckID : nil, initial: true) { _, id in
            if id != nil { onSelectPlace(.slides) }
        }
        .spaceListRenameAlert($renamingList)
        .notebookCollectionNamePrompt($collectionNameRequest)
        .conceptSetNamePrompt($conceptSetNameRequest)
        .sheet(item: $conceptWebRequest) { request in
            ConceptWebMap(
                web: conceptWeb(over: inPlace),
                request: request,
                cards: Dictionary(
                    inPlace.compactMap { item in item.artifact.map { (item.id.lowercased(), $0) } },
                    uniquingKeysWith: { first, _ in first }
                ),
                open: { cardID in
                    conceptWebRequest = nil
                    conceptCardID = cardID
                },
                delete: { set in
                    deleteConceptSet(set)
                    if set.id == request.root { conceptWebRequest = nil }
                }
            )
        }
        .notebookCollectionDeleteConfirmation($collectionToDelete)
        .sheet(item: $conceptReview) { review in
            ConceptReviewSheet(review: review)
        }
        .sheet(item: $movingToPage) { page in
            PageParentPickerSheet(page: page)
        }
        .sheet(item: $movingChat) { chat in
            VStack(alignment: .leading, spacing: 0) {
                Text("Move \u{2018}\(chat.title)\u{2019} to a notebook")
                    .zoomedSystemFont(size: 13, weight: .semibold)
                    .lineLimit(2)
                    .padding(.horizontal, 12)
                    .padding(.top, 12)
                    .padding(.bottom, 4)
                NotebookPickerPopover(
                    placeholder: "Search notebooks",
                    notebooks: vm.notebooks,
                    checkedIDs: chat.goalID.map { [$0] } ?? [],
                    none: chat.goalID.map { goalID in
                        .init(title: vm.notebook(id: goalID)?.isGoal == true ? "Remove from Goal" : "Remove from Notebook") {
                            Task { await vm.moveReviewSession(chat.id, toNotebook: nil) }
                        }
                    },
                    pick: { picked in
                        if picked.id != chat.goalID {
                            Task { await vm.moveReviewSession(chat.id, toNotebook: picked.id) }
                        }
                    },
                    close: { movingChat = nil }
                )
            }
            .environment(vm)
        }
        .confirmationDialog(
            "Delete ‘\(deletingChat?.title ?? "this chat")’?",
            isPresented: Binding(
                get: { deletingChat != nil },
                set: { if !$0 { deletingChat = nil } }
            ),
            titleVisibility: .visible,
            presenting: deletingChat
        ) { item in
            Button("Delete", role: .destructive) {
                StudioAssistantSessionStore.deleteSessionEverywhere(item.id)
                Task { await vm.deleteReviewSessionLink(item.id) }
            }
        } message: { _ in
            Text("The chat and its transcript are deleted. This can’t be undone; Hide keeps it out of the list instead.")
        }
        // A picture dropped on a pane opens once Images has read its files.
        .onChange(of: "\(windowState?.imageAsk ?? "")|\(images.count)", initial: true) { _, _ in
            guard isInFront, destination == .images, let asked = windowState?.imageAsk, windowState?.spaceTakesAsks(in: spacePane) == true,
                  let group = images.first(where: { $0.imageID == asked }) else { return }
            windowState?.imageAsk = nil
            openedImage = group
        }
        .sheet(item: $openedImage, onDismiss: {
            Task { await loadImages() }
        }) { group in
            GeneratedImageSheet(group: group) {
                openedImage = nil
                Task {
                    if await GeneratedImageActions.trash(group) {
                        SpaceRecents.shared.forget(.image, id: group.imageID)
                    }
                    await loadImages()
                }
            }
        }
        .alert(
            renaming?.kind == .image ? "Rename Image" : "Rename",
            isPresented: Binding(
                get: { renaming != nil },
                set: { if !$0 { renaming = nil } }
            )
        ) {
            TextField("Name", text: $renameDraft)
            Button("Cancel", role: .cancel) {}
            Button("Rename") { commitRename() }
                .disabled(renameDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
        .confirmationDialog(
            deletingForever.count == 1
                ? "Delete ‘\(title(ofArtifact: deletingForever[0]))’ forever?"
                : "Delete \(deletingForever.count) items forever?",
            isPresented: Binding(
                get: { !deletingForever.isEmpty },
                set: { if !$0 { deletingForever = [] } }
            ),
            titleVisibility: .visible
        ) {
            Button(deletingForever.count == 1 ? "Delete Forever" : "Delete All Forever", role: .destructive) {
                let ids = deletingForever
                deletingForever = []
                // A canvas, a list and a deck are rows, not records: each goes on its
                // own route.
                let canvasIDs = ids.filter { vm.canvases.canvas($0) != nil }
                let listIDs = ids.filter { vm.spaceLists.list($0) != nil }
                let deckIDs = ids.filter { vm.libraryDecks.deck($0) != nil }
                let spaceIDs = ids.filter { vm.pageSpaces.isTrashed($0) }
                let artifactIDs = ids.filter { !canvasIDs.contains($0) && !listIDs.contains($0) && !deckIDs.contains($0) && !spaceIDs.contains($0) }
                if !canvasIDs.isEmpty { vm.deleteCanvasesForever(canvasIDs) }
                if !listIDs.isEmpty { vm.deleteSpaceListsForever(listIDs) }
                if !deckIDs.isEmpty { vm.deleteLibraryDecksForever(deckIDs) }
                for spaceID in spaceIDs { vm.deletePageSpace(spaceID) }
                guard !artifactIDs.isEmpty else { return }
                Task {
                    await vm.deleteArtifactsForever(artifactIDs)
                    for id in artifactIDs { SpaceRecents.shared.forget(.artifact, id: id) }
                }
            }
        } message: {
            Text("This can’t be undone. A linked Google Doc or site is only unlinked; the page itself is not touched. A list’s goals and ideas and a deck’s slides are kept, and a space’s pages stay in All.")
        }
    }

    /// The place as a scrolling list: its head, then its items as a list or
    /// a grid, with the selection bar over the foot while rows are chosen.
    private func placeScroll(
        inPlace: [SpaceItem],
        shown: [SpaceItem],
        sections: [SpaceCollectionSection]?,
        runs: [SpaceCollectionSection],
        drawn: [String],
        selected: [SpaceItem]
    ) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                header(inPlace: inPlace, shown: shown)
                if showsCreateStrip {
                    SpaceCreateStrip(spaceID: destination.pageSpaceID, onNewPage: onNewPage)
                        .padding(.top, 18)
                }
                if let list = openList {
                    SpaceListPage(list: list, query: searchText)
                        .padding(.top, 16)
                } else if destination == .slides {
                    let decks = shown.filter { $0.kind == .slideDeck }
                    let stories = shown.filter { $0.kind != .slideDeck }
                    if !decks.isEmpty {
                        grid([SpaceCollectionSection(collection: nil, items: decks)], headings: false, order: drawn, selected: selected)
                            .padding(.top, 18)
                    }
                    if !stories.isEmpty {
                        SlideDeckHeading(title: "Stories")
                            .padding(.top, 20)
                        grid([SpaceCollectionSection(collection: nil, items: stories)], headings: false, order: drawn, selected: selected)
                            .padding(.top, 8)
                    }
                    // A talk's or a PDF's slides are that source's own; one
                    // place lists them all (product owner, 2026-12-30).
                    SlideDeckShelfView(query: query, hidesEmpty: !shown.isEmpty)
                        .padding(.top, shown.isEmpty ? 18 : 28)
                } else if shown.isEmpty {
                    emptyState
                        .frame(maxWidth: .infinity)
                        .padding(.top, SpacePlaceMetrics.emptyTopPadding)
                        .padding(.bottom, 32)
                } else if destination == .images || destination == .animations || (layout == .grid && destination != .chats) {
                    grid(runs, headings: sections != nil, order: drawn, selected: selected)
                        .padding(.top, 18)
                } else {
                    list(runs, headings: sections != nil, order: drawn, selected: selected)
                        .padding(.top, 14)
                }
            }
            .spacePlaceColumn()
            .remembersScroll("space:\(destination.key)")
            // Room under the last row for the selection bar.
            .padding(.bottom, selected.isEmpty ? 0 : 64)
        }
        .scrollIndicators(.automatic)
        .overlay(alignment: .bottom) {
            if !selected.isEmpty {
                selectionBar(selected, drawn: drawn)
                    .padding(.bottom, 18)
                    .transition(.edgeSlide(.bottom))
            }
        }
        .animation(.easeOut(duration: 0.15), value: selected.isEmpty)
    }

    // MARK: One concept card at a time

    /// The card Concepts shows alone: the one asked for, while the place is
    /// Concepts, the window can hold its page, and the library still holds
    /// the card (one Concepts does not list, hidden or in Trash, is shown
    /// when a link asks for it). Nil shows the grid.
    private func conceptViewerItem(in all: [SpaceItem]) -> SpaceItem? {
        guard destination == .animations, windowState != nil, let conceptCardID else { return nil }
        return all.first { $0.id == conceptCardID && $0.kind == .animation && $0.artifact != nil }
    }

    /// The card this window was asked to show (`StudioViewModel.showConceptCard`),
    /// once Concepts is the place on screen. The filters that could leave it
    /// out of the walk are cleared, so the arrows start from it.
    private func takeRequestedConceptCard() {
        guard isInFront, destination == .animations, let windowState, let cardID = windowState.conceptViewerNextCardID,
              windowState.spaceTakesAsks(in: spacePane) else { return }
        windowState.conceptViewerNextCardID = nil
        if conceptCardID == nil { conceptSourcesChosen = [] }
        conceptCardID = cardID
    }

    /// `.animations` only shows a card that is in no deck, alone: with none to
    /// show, and in a window that remembered it as Concepts, the place is Slides
    /// (product owner, 2026-12-30: "we also don't need concepts anymore").
    private func leaveConceptsWithoutCard() {
        if isInFront, destination == .animations, conceptCardID == nil, vm.activeTeamID == nil { onSelectPlace(.slides) }
    }

    /// The place this list shows and the concept card asked for in it.
    private struct PlaceAsk: Equatable {
        let destination: SpaceDestination
        let conceptCardID: String?
        let isInFront: Bool
    }

    /// What the one-card view walks, to tell when the card on screen has
    /// left it: the filters as one value, the cards they leave in order,
    /// and the card on screen while the library still holds it.
    private struct ConceptWalk: Equatable {
        var filters = ""
        var listed: [String] = []
        var viewedID: String?

        /// The card to show when `cardID` leaves the list: the nearest one
        /// after it that is still listed, else the nearest before; nil when
        /// none is.
        static func successor(of cardID: String, in old: [String], among new: [String]) -> String? {
            guard let index = old.firstIndex(of: cardID) else { return new.first }
            let kept = Set(new)
            return old[(index + 1)...].first(where: kept.contains) ?? old[..<index].last(where: kept.contains)
        }
    }

    /// What decides which cards Concepts walks, as one value: a change in
    /// it is a filter the learner applied.
    private func conceptWalkKey(_ filters: SpaceItemFilters) -> String {
        guard destination == .animations else { return "" }
        return [
            filters.scope.rawValue,
            filters.conceptSources.sorted().joined(separator: ","),
            "\(filters.notebookFilter)",
            filters.query,
        ].joined(separator: "|")
    }

    /// One card with the pane to itself (`ConceptViewer`): no head over it.
    /// Which cards the arrows walk is still the scope, the sources and the
    /// search, all under the card's ⋯ with the way back to the grid.
    private func conceptViewer(_ item: SpaceItem, card: ArtifactRecord, inPlace: [SpaceItem], shown: [SpaceItem]) -> some View {
        // The arrows keep to the card's own row of its web; a filter or a
        // search walks every card it finds.
        let web = conceptWeb(over: inPlace)
        let every = shown.map(\.id)
        let listed = listsConceptWebs ? web.walk(from: card.id, in: every) : every
        // Trash is the archive, so the card can come back: from the toast's
        // Undo, or from Trash. A team's card is not the learner's to trash.
        let canTrash = item.isOwnedHere && !vm.isActiveLibraryReadOnly
        return ConceptViewer(
            card: card,
            listed: listed,
            setPlace: conceptSetPlace(of: card.id, in: shown),
            web: web,
            showWeb: { conceptWebRequest = $0 },
            // A linked card Concepts does not list (a team's, seen from
            // My Library) opens as any page does.
            show: { cardID in
                if inPlace.contains(where: { $0.id == cardID }) {
                    conceptCardID = cardID
                } else if let record = vm.artifacts.first(where: { $0.id == cardID }) {
                    onOpen(record)
                }
            },
            showAll: { conceptCardID = nil },
            // The card after it takes its place, or the one before the
            // last; with none left Concepts is its grid again.
            trash: canTrash ? {
                conceptCardID = ConceptOrder.step(from: card.id, by: 1, in: listed)
                    ?? ConceptOrder.step(from: card.id, by: -1, in: listed)
                Task { await vm.moveArtifactToTrash(card.id) }
            } : nil,
            cardMenu: { menuItems(for: item) },
            listMenu: { conceptWalkMenu(inPlace: inPlace, shown: shown) }
        )
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityIdentifier("space.concepts.viewer")
    }

    /// The first rows of the one-card view's ⋯: back to every card, then
    /// what the head's rows hold over the grid (the scopes, the sources, the
    /// order, the ways to be tested), and the other places where the
    /// sidebar that lists them has stepped aside.
    @ViewBuilder
    private func conceptWalkMenu(inPlace: [SpaceItem], shown: [SpaceItem]) -> some View {
        Button("All Slides", systemImage: "square.grid.2x2") { conceptCardID = nil }
        Divider()
        let scopes = scopes(inPlace: inPlace)
        if scopes.count > 1 {
            Picker("Show", selection: Binding(get: { effectiveScope }, set: { scope = $0 })) {
                ForEach(scopes) { Text($0.title).tag($0) }
            }
            .pickerStyle(.inline)
        }
        Button(conceptSourcesTitle.map { "Sources: \($0)\u{2026}" } ?? "Choose Sources\u{2026}", systemImage: "book") {
            pickingConceptSource = true
        }
        if !effectiveConceptSources.isEmpty {
            Button("Show Every Source\u{2019}s Cards") { conceptSourcesChosen = [] }
        }
        Picker("Sort By", selection: Binding(get: { effectiveSort }, set: { sort = $0 })) {
            ForEach(sortOptions) { Text($0.title).tag($0) }
        }
        .pickerStyle(.menu)
        Menu("Review") { conceptReviewItems(shown: shown) }
            .disabled(shown.isEmpty)
        if showsPlaceMenu {
            Menu("Go To") {
                ForEach(SpaceDestination.places(listsCanvases: vm.listsCanvases) + [.trash], id: \.self) { place in
                    Button(place.title, systemImage: place.symbolName) { onSelectPlace(place) }
                }
            }
        }
    }

    /// Concepts' two views, as List | Grid is elsewhere: every card as a
    /// picture, or one card at a time.
    @ViewBuilder
    private func conceptViewButtons(shown: [SpaceItem]) -> some View {
        conceptViewButton(isOn: conceptCardID == nil, systemImage: "square.grid.2x2", help: "Grid", id: "space.concepts.grid") {
            conceptCardID = nil
        }
        conceptViewButton(isOn: conceptCardID != nil, systemImage: "rectangle", help: "One by One", id: "space.concepts.oneByOne") {
            if conceptCardID == nil { conceptCardID = shown.first?.id }
        }
        .disabled(conceptCardID == nil && shown.isEmpty)
    }

    private func conceptViewButton(isOn: Bool, systemImage: String, help: String, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .zoomedSystemFont(size: 12, weight: .medium)
                .foregroundStyle(isOn ? Color.primary : Color.secondary)
                .frame(width: 28, height: 26)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(Color.primary.opacity(isOn ? 0.07 : 0))
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.hoverWash(cornerRadius: 7, inset: 0))
        .help(help)
        .accessibilityLabel(help)
        .accessibilityAddTraits(isOn ? .isSelected : [])
        .accessibilityIdentifier(id)
    }

    // MARK: Which items

    /// Whether the place lists the item at all, before the filters.
    private func lists(_ item: SpaceItem) -> Bool {
        if destination == .trash { return item.isInTrash }
        guard !item.isArchived else { return false }
        switch destination {
        case .all: return item.kind != .image
        case .notebooks: return item.kind == .notebook
        case .chats: return item.kind == .chat
        case .pages: return item.kind == .page || item.kind == .reading
        // A story is a deck of its own; a card is listed until it is in one.
        case .slides: return item.kind == .slideDeck || item.kind == .animation
        case .sites: return item.kind == .site
        case .animations: return item.kind == .animation
        case .canvases: return item.kind == .canvas
        case .images: return item.kind == .image
        case .drive: return item.kind == .googleDoc
        // A list's page draws what it holds (`SpaceListPage`), not items.
        case .trash, .list, .deck, .board, .plan: return false
        case .team(let id): return item.teamIDs.contains(id)
        case .space(let id): return item.kind != .image && vm.pageSpaces.spaceID(ofPage: item.id) == id
        }
    }

    /// A space gone since it was chosen — deleted here or on another device —
    /// or chosen before a team's library opened, which has none of the
    /// learner's spaces; or, in Screen record mode, a space, team or list the
    /// take may not show, left chosen from before the mode went on, whose
    /// name the header would say: the list shows All instead.
    private var isMissingPlace: Bool {
        if let id = destination.pageSpaceID {
            if vm.activeTeamID != nil || vm.pageSpaces.space(id) == nil || vm.pageSpaces.isTrashed(id) { return true }
            return vm.isScreenRecordModeActive && !vm.orderedPageSpaces.contains { $0.id == id }
        }
        guard vm.isScreenRecordModeActive else { return false }
        if case .team(let id) = destination {
            return !vm.shownTeams.contains { $0.id == id }
        }
        if let id = destination.spaceListID {
            return !vm.listedSpaceLists.contains { $0.id == id }
        }
        return false
    }

    /// What `passesFilters` asks of every item, read once per pass.
    private struct SpaceItemFilters {
        let scope: SpaceScope
        let notebookFilter: ArtifactsNotebookFilter
        let query: String
        /// The pages whose text holds the search's words.
        var textMatches: Set<String> = []
        /// The sources Concepts is narrowed to; none is every source.
        var conceptSources: Set<String> = []
    }

    /// Whether the place's search reads what pages say as well as names:
    /// wherever pages are listed (Codex's "Search spaces and content").
    private var searchesPageText: Bool {
        switch destination {
        case .all, .pages, .space, .team: return true
        default: return false
        }
    }

    /// The scope, the notebook filter, the hidden rule, the daily-note rule
    /// and the search.
    private func passesFilters(_ item: SpaceItem, _ filters: SpaceItemFilters) -> Bool {
        let effectiveScope = filters.scope
        let effectiveNotebookFilter = filters.notebookFilter
        let query = filters.query
        // A hidden record is off every list but Hidden's; in Trash it is
        // listed so it can be restored or deleted.
        if destination != .trash, item.isHidden != (effectiveScope == .hidden) { return false }
        switch effectiveScope {
        case .all, .hidden: break
        case .yours: if item.teamName != nil { return false }
        case .shared: if !item.isShared { return false }
        case .published: if !item.isPublished { return false }
        }
        if effectiveNotebookFilter != .all,
           !effectiveNotebookFilter.admits(livingIn: vm.notebooksHolding(item.filing)) { return false }
        if !filters.conceptSources.isEmpty,
           item.artifact?.sourceIDs.contains(where: filters.conceptSources.contains) != true { return false }
        // An empty daily note is reached by its day; one with writing is listed, and a search finds any.
        if item.kind == .page,
           !NotesGraphDocListing.isListed(id: item.id, title: item.title, createdAt: item.createdAt,
                                          updatedAt: item.updatedAt, searchQuery: query) { return false }
        guard !query.isEmpty else { return true }
        if item.title.localizedCaseInsensitiveContains(query) { return true }
        if item.location?.localizedCaseInsensitiveContains(query) == true { return true }
        // A page is also found by what it says.
        if item.artifact != nil, filters.textMatches.contains(item.id) { return true }
        if let prompt = item.image?.latest.details?.text, prompt.localizedCaseInsensitiveContains(query) { return true }
        // A notebook is also found by what it says about itself, as the
        // Notebooks home's search found it.
        if let goal = item.notebook,
           [goal.summary, goal.description, goal.topic].contains(where: { $0?.localizedCaseInsensitiveContains(query) == true }) {
            return true
        }
        return false
    }

    /// Whether the Space offers Group by Collection: on All, once the learner
    /// has a collection (which they make from a notebook's Add to Collection ▸).
    private var offersCollectionGrouping: Bool {
        destination == .all && !vm.orderedNotebookCollections.isEmpty
    }

    /// Whether All is drawn under its collections' headings: the choice made,
    /// and no search, which finds a match wherever it sits.
    private var groupsListByCollection: Bool {
        offersCollectionGrouping && groupsByCollection && query.isEmpty
    }

    /// `shown` under each collection's heading while the list is grouped, nil
    /// while it is not.
    private func collectionSections(_ shown: [SpaceItem]) -> [SpaceCollectionSection]? {
        guard groupsListByCollection else { return nil }
        return SpaceCatalog.groupedByCollection(
            shown,
            ordered: vm.orderedNotebookCollections,
            collections: vm.notebookCollections,
            // An empty collection keeps its heading while nothing narrows the list.
            keepsEmpty: effectiveScope == .all && effectiveNotebookFilter == .all
        )
    }

    /// The learner's sets of concept cards while Concepts lists under them:
    /// in My Library, every source's cards, in any order but by name. None
    /// elsewhere.
    private var conceptSetsInUse: [ConceptSet] {
        guard destination == .animations, vm.activeTeamID == nil, effectiveConceptSource == nil,
              effectiveSort != .name else { return [] }
        return ConceptSetStore.shared.sets
    }

    /// The sets as a web over the cards Concepts holds; empty wherever sets
    /// do not apply.
    private func conceptWeb(over items: [SpaceItem]) -> ConceptWeb {
        guard destination == .animations, vm.activeTeamID == nil else { return ConceptWeb([]) }
        let sets = ConceptSetStore.shared.sets
        return sets.isEmpty ? ConceptWeb([]) : ConceptWeb(sets, held: Set(items.map(\.id)))
    }

    /// Whether Concepts lists only the sets at the top of a web, the others
    /// reached from the card they open under (product owner, 2026-12-25:
    /// "maybe I should only look at sets"). A search or a filter looks for
    /// cards, so it lists every set that holds one.
    private var listsConceptWebs: Bool {
        !conceptSetsInUse.isEmpty && query.isEmpty && effectiveScope == .all && effectiveNotebookFilter == .all
    }

    /// `shown` (already in the sets' order, `sorted`) under each set's
    /// heading, then the cards in no set; nil while no card shown is in a
    /// set, and wherever sets do not apply.
    private func conceptSetSections(_ shown: [SpaceItem]) -> [SpaceCollectionSection]? {
        let sets = conceptSetsInUse
        guard !sets.isEmpty else { return nil }
        if listsConceptWebs {
            let web = ConceptWeb(sets, held: Set(shown.map(\.id)))
            guard !web.top.isEmpty else { return nil }
            let byKey = Dictionary(shown.map { ($0.id.lowercased(), $0) }, uniquingKeysWith: { first, _ in first })
            let top = web.top.map { set in
                SpaceCollectionSection(collection: nil, items: set.cardIDs.compactMap { byKey[$0.lowercased()] }, conceptSet: set)
            }
            let loose = shown.filter { web.home(of: $0.id) == nil }
            return loose.isEmpty ? top : top + [SpaceCollectionSection(collection: nil, items: loose)]
        }
        let runs = ConceptSets.runs(of: shown.map(\.id), in: sets)
        guard runs.contains(where: { $0.set != nil }) else { return nil }
        let byID = Dictionary(shown.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return runs.map { run in
            SpaceCollectionSection(collection: nil, items: run.cardIDs.compactMap { byID[$0] }, conceptSet: run.set)
        }
    }

    /// The set's name and the card's number in it ("Mitochondrial energy",
    /// 3 of 14) for a card shown alone, while the list is under the sets'
    /// headings and the card is in a set.
    private func conceptSetPlace(of cardID: String, in shown: [SpaceItem]) -> ConceptPlace? {
        guard !conceptSetsInUse.isEmpty, let set = ConceptSetStore.shared.home(of: cardID) else { return nil }
        let inSet = ConceptSets.runs(of: shown.map(\.id), in: [set]).first { $0.set != nil }?.cardIDs ?? []
        guard inSet.count > 1, let index = inSet.firstIndex(of: cardID) else { return nil }
        return ConceptPlace(setName: set.name, number: index + 1, count: inSet.count)
    }

    /// A set's heading in Concepts, or the heading of the cards in no set.
    @ViewBuilder
    private func conceptSetHeading(for section: SpaceCollectionSection) -> some View {
        if let set = section.conceptSet {
            // The web over every card there is, not the section's alone.
            let web = ConceptWeb(ConceptSetStore.shared.sets, held: Set(vm.artifacts.lazy.filter(\.isAnimation).map(\.id)))
            let sets = listsConceptWebs ? web.top : web.sets
            let index = sets.firstIndex { $0.id == set.id }
            let earlier = index.flatMap { $0 > 0 ? sets[$0 - 1].id : nil }
            let later = index.flatMap { $0 + 1 < sets.count ? sets[$0 + 1].id : nil }
            let deeper = listsConceptWebs ? web.deeperCount(under: set.id) : 0
            ConceptSetHeading(
                title: set.name,
                count: section.items.count,
                deeper: deeper,
                actions: ConceptSetHeading.Actions(
                    goThrough: { conceptCardID = section.items.first?.id },
                    showWeb: deeper == 0 ? nil : { conceptWebRequest = ConceptWebRequest(root: set.id) },
                    rename: { ConceptSetStore.shared.rename(set.id, to: $0) },
                    moveEarlier: moveConceptSet(set.id, toPlaceOf: earlier),
                    moveLater: moveConceptSet(set.id, toPlaceOf: later),
                    delete: { deleteConceptSet(set) }
                )
            )
        } else {
            ConceptSetHeading(title: "Not sorted yet", count: section.items.count)
        }
    }

    /// Moves a set past `other`, the one listed before or after it; nil at
    /// that end of the list.
    private func moveConceptSet(_ setID: String, toPlaceOf other: String?) -> (() -> Void)? {
        guard let other else { return nil }
        return { ConceptSetStore.shared.move(setID, toPlaceOf: other) }
    }

    /// The cards stay; the set and its order come back with Undo.
    private func deleteConceptSet(_ set: ConceptSet) {
        let before = ConceptSetStore.shared.sets
        ConceptSetStore.shared.delete(set.id)
        vm.showToast("Deleted the set \u{201C}\(set.name)\u{201D}", undo: {
            await MainActor.run { ConceptSetStore.shared.keep(before) }
        })
    }

    /// The order as it applies here: a chat keeps no date of its last turn,
    /// so Chats offers Date Created and Name, and Last Activity is Date Created.
    private var effectiveSort: SpaceSort {
        destination == .chats && sort == .activity ? .created : sort
    }

    private var sortOptions: [SpaceSort] {
        destination == .chats ? [.created, .name] : SpaceSort.allCases
    }

    private func sorted(_ items: [SpaceItem]) -> [SpaceItem] {
        // Concepts keeps a source's cards together and in the order they
        // explain it (`ConceptOrder`), the source explained last first;
        // narrowed to one source it is that sequence. By Name is by name.
        if destination == .animations, effectiveSort != .name {
            let refs = items.compactMap { $0.artifact.map(ConceptCardRef.init) }
            // A source's cards stand in the order the learner chose for
            // them, where they chose one (`ConceptOrderStore`).
            let chosen = ConceptOrderStore.shared.chosen
            let ordered = effectiveConceptSource.map { ConceptOrder.sequence(about: $0, in: refs, chosen: chosen) }
                ?? ConceptOrder.listing(refs, by: effectiveSort == .activity ? .activity : .created, chosen: chosen)
            let byID = Dictionary(items.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            // The sets lead, in their order and each set's cards in its own
            // (`ConceptSet`); the cards in no set follow as above.
            return ConceptSets.arranged(ordered.map(\.id), in: conceptSetsInUse).compactMap { byID[$0] }
        }
        return items.sorted { lhs, rhs in
            switch effectiveSort {
            case .created where lhs.createdAt != rhs.createdAt:
                return lhs.createdAt > rhs.createdAt
            case .activity where lhs.updatedAt != rhs.updatedAt:
                return lhs.updatedAt > rhs.updatedAt
            case .name:
                let order = lhs.title.localizedStandardCompare(rhs.title)
                if order != .orderedSame { return order == .orderedAscending }
            default:
                break
            }
            return lhs.id < rhs.id
        }
    }

    /// The scopes the place offers, All always: Yours and Shared only in My
    /// Library with a team to share into; Published only where a page can be;
    /// Hidden only while something is hidden there.
    private func scopes(inPlace: [SpaceItem]) -> [SpaceScope] {
        // A canvas is the learner's own, never shared, published or hidden.
        guard destination != .trash, destination != .images, destination != .canvases, destination != .slides,
              destination.spaceListID == nil else { return [.all] }
        var scopes: [SpaceScope] = [.all]
        // The learner's chats are their own; a team's transcripts are in its library.
        if vm.activeTeamID == nil, !vm.teams.isEmpty, !isTeamPlace, destination != .chats {
            scopes += [.yours, .shared]
        }
        if destination == .all || destination == .pages || isTeamPlace || destination.pageSpaceID != nil {
            scopes.append(.published)
        }
        if inPlace.contains(where: \.isHidden) {
            scopes.append(.hidden)
        }
        // All alone too: every place draws the same row, so each list starts
        // at the same height (product owner, 2026-10-12: "this needs to look
        // much more consistent").
        return scopes
    }

    private var isTeamPlace: Bool {
        if case .team = destination { return true }
        return false
    }

    /// The scope as it applies now: one the place does not offer is All.
    private var effectiveScope: SpaceScope {
        switch scope {
        case .yours, .shared:
            return vm.activeTeamID == nil && !vm.teams.isEmpty && !isTeamPlace ? scope : .all
        default:
            return scope
        }
    }

    /// A notebook gone since it was chosen is every notebook again.
    private var effectiveNotebookFilter: ArtifactsNotebookFilter {
        notebookFilter.effective(notebookIDs: Set(vm.notebooks.map(\.id)))
    }

    /// The sources the concept cards here explain, for the source table:
    /// those still in the library, a book as one row, the one explained
    /// most recently first.
    private var conceptSourceChoices: [ConceptSourceChoice] {
        vm.conceptSourceChoices(of: ConceptReview.refs(in: vm.artifacts))
    }

    /// The table's rows Concepts is narrowed to: none anywhere else, and
    /// none of the rows no card names any more. Nothing is read while no row
    /// is chosen, which is most of the time.
    private var chosenConceptSourceChoices: [ConceptSourceChoice] {
        guard destination == .animations, !conceptSourcesChosen.isEmpty else { return [] }
        return conceptSourceChoices.filter { conceptSourcesChosen.contains($0.id) }
    }

    /// The sources Concepts is narrowed to, a chosen book's chapters among
    /// them; none is every source.
    private var effectiveConceptSources: Set<String> {
        Set(chosenConceptSourceChoices.flatMap(\.sourceIDs))
    }

    /// The one source Concepts is narrowed to, whose cards are then listed
    /// in the order they explain it; nil for every source, and for several.
    private var effectiveConceptSource: String? {
        let sources = effectiveConceptSources
        return sources.count == 1 ? sources.first : nil
    }

    /// What Concepts is narrowed to, in words: a source's or a book's name,
    /// or how many of them; nil while every source's cards are listed.
    private var conceptSourcesTitle: String? {
        let chosen = chosenConceptSourceChoices
        switch chosen.count {
        case 0: return nil
        case 1: return chosen[0].title
        default: return "\(chosen.count) sources"
        }
    }

    private func loadImages() async {
        guard listsImages else {
            if !images.isEmpty { images = [] }
            return
        }
        let groups = await GeneratedImageActions.loadDrawn()
        guard !Task.isCancelled else { return }
        if groups != images { images = groups }
    }

    // MARK: Selection

    /// Whether the place's rows can be chosen: every list of things but
    /// Chats (a chat's menu acts on one) and Images (a picture's sheet is
    /// where it is renamed or trashed), and never a list's own page.
    private var selectsRows: Bool {
        destination != .chats && destination != .images && openList == nil
    }

    /// The ids of the rows as they are drawn: a list's rows with their open
    /// subpages, or a grid's cards, section by section.
    private func drawnOrder(_ runs: [SpaceCollectionSection]) -> [String] {
        var seen: Set<String> = []
        let ids = layout == .list
            ? runs.flatMap { listEntries($0.items).map(\.id) }
            : runs.flatMap { $0.items.map(\.id) }
        return ids.filter { seen.insert($0).inserted }
    }

    /// What the chosen rows can have done to them, each act holding only the
    /// rows it applies to: Codex's Move to Space, Pin and Move to Trash, or in
    /// Trash its Restore and Delete Forever.
    private struct SelectionTargets {
        var pages: [ArtifactRecord] = []
        var filedIDs: [String] = []
        var pinIDs: [String] = []
        var trashArtifactIDs: [String] = []
        var trashCanvasIDs: [String] = []
        var trashListIDs: [String] = []
        var trashDeckIDs: [String] = []
        var archiveNotebookIDs: [String] = []
        var restorable: [SpaceItem] = []
        var deletableIDs: [String] = []

        var trashCount: Int { trashArtifactIDs.count + trashCanvasIDs.count + trashListIDs.count + trashDeckIDs.count + archiveNotebookIDs.count }
    }

    private func selectionTargets(_ items: [SpaceItem]) -> SelectionTargets {
        var targets = SelectionTargets()
        let ownLibrary = vm.activeTeamID == nil
        for item in items {
            if destination == .trash {
                guard item.isOwnedHere else { continue }
                if restoreAction(for: item) != nil { targets.restorable.append(item) }
                if let id = item.artifact?.id ?? item.canvas?.id ?? item.spaceList?.id ?? item.deck?.id ?? item.pageSpace?.id { targets.deletableIDs.append(id) }
                continue
            }
            if let artifact = item.artifact {
                if vm.canFileInPageSpace(artifact) { targets.pages.append(artifact) }
                if ownLibrary, artifact.teamID == nil { targets.pinIDs.append(artifact.id) }
                if item.isOwnedHere { targets.trashArtifactIDs.append(artifact.id) }
            } else if let canvas = item.canvas {
                targets.filedIDs.append(canvas.id)
                targets.pinIDs.append(canvas.id)
                targets.trashCanvasIDs.append(canvas.id)
            } else if let list = item.spaceList {
                targets.filedIDs.append(list.id)
                targets.pinIDs.append(list.id)
                targets.trashListIDs.append(list.id)
            } else if let deck = item.deck {
                targets.filedIDs.append(deck.id)
                targets.pinIDs.append(deck.id)
                targets.trashDeckIDs.append(deck.id)
            } else if let goal = item.notebook, item.isOwnedHere, !goal.isArchived {
                // Trash is the notebooks' archive.
                targets.archiveNotebookIDs.append(goal.id)
            }
        }
        return targets
    }

    /// The selection's acts, as menu items: on the selection bar and on the
    /// right-click of any chosen row.
    @ViewBuilder
    private func selectionActions(_ items: [SpaceItem]) -> some View {
        let targets = selectionTargets(items)
        if destination == .trash {
            if !targets.restorable.isEmpty {
                Button("Restore \(Self.countLabel(targets.restorable.count))", systemImage: "arrow.uturn.backward") {
                    restore(targets.restorable)
                }
            }
            if !targets.deletableIDs.isEmpty {
                Button("Delete \(Self.countLabel(targets.deletableIDs.count)) Forever…", systemImage: "trash", role: .destructive) {
                    deletingForever = targets.deletableIDs
                }
            }
        } else {
            if !targets.pages.isEmpty || !targets.filedIDs.isEmpty {
                PageSpaceMenu(pages: targets.pages, itemIDs: targets.filedIDs)
            }
            // The chosen cards into a set, in the order they are listed.
            if destination == .animations, vm.activeTeamID == nil {
                let cardIDs = items.filter { $0.kind == .animation && $0.isOwnedHere }
                    .compactMap { $0.artifact }.filter { $0.teamID == nil }.map(\.id)
                if !cardIDs.isEmpty {
                    ConceptSetMenuItems(cardIDs: cardIDs) {
                        conceptSetNameRequest = .create(adding: cardIDs)
                    }
                }
            }
            if !targets.pinIDs.isEmpty {
                let allPinned = targets.pinIDs.allSatisfy { vm.isPagePinned($0) }
                Button(allPinned ? "Unpin" : "Pin", systemImage: allPinned ? "pin.slash" : "pin") {
                    for id in targets.pinIDs { vm.setPagePinned(id, pinned: !allPinned) }
                }
            }
            if targets.trashCount > 0 {
                Button("Move \(Self.countLabel(targets.trashCount)) to Trash", systemImage: "trash", role: .destructive) {
                    moveToTrash(targets)
                }
            }
        }
    }

    /// "1 Item", "3 Items": what a bulk act's name counts.
    static func countLabel(_ count: Int) -> String {
        count == 1 ? "1 Item" : "\(count) Items"
    }

    private func moveToTrash(_ targets: SelectionTargets) {
        selection.clear()
        if !targets.trashCanvasIDs.isEmpty { vm.moveCanvasesToTrash(targets.trashCanvasIDs) }
        if !targets.trashListIDs.isEmpty { vm.moveSpaceListsToTrash(targets.trashListIDs) }
        if !targets.trashDeckIDs.isEmpty { vm.moveLibraryDecksToTrash(targets.trashDeckIDs) }
        let artifactIDs = targets.trashArtifactIDs
        let notebookIDs = targets.archiveNotebookIDs
        Task {
            if !artifactIDs.isEmpty { await vm.moveArtifactsToTrash(artifactIDs) }
            for id in notebookIDs { await vm.setGoalStatus(goalID: id, status: .archived) }
        }
    }

    private func restore(_ items: [SpaceItem]) {
        selection.clear()
        let canvasIDs = items.compactMap { $0.canvas?.id }
        let listIDs = items.compactMap { $0.spaceList?.id }
        let deckIDs = items.compactMap { $0.deck?.id }
        let artifactIDs = items.compactMap { $0.artifact?.id }
        let notebookIDs = items.compactMap { $0.notebook?.id }
        let spaceIDs = items.compactMap { $0.pageSpace?.id }
        if !canvasIDs.isEmpty { vm.restoreCanvases(canvasIDs) }
        if !listIDs.isEmpty { vm.restoreSpaceLists(listIDs) }
        if !deckIDs.isEmpty { vm.restoreLibraryDecks(deckIDs) }
        if !spaceIDs.isEmpty { vm.restorePageSpaces(spaceIDs) }
        Task {
            if !artifactIDs.isEmpty { await vm.restoreArtifactsFromTrash(artifactIDs) }
            for id in notebookIDs { await vm.setGoalStatus(goalID: id, status: .active) }
        }
    }

    /// Codex's bar over a list with rows chosen: how many, the acts, Select
    /// All, and × to let them all go.
    private func selectionBar(_ selected: [SpaceItem], drawn: [String]) -> some View {
        HStack(spacing: 4) {
            Text("\(selected.count) selected")
                .zoomedSystemFont(size: 12.5, weight: .semibold)
                .monospacedDigit()
                .padding(.leading, 10)
                .padding(.trailing, 6)
                .textSelection(.disabled)
            Divider().frame(height: 16)
            HStack(spacing: 2) {
                selectionActions(selected)
            }
            .labelStyle(.titleAndIcon)
            .buttonStyle(.hoverWash(cornerRadius: 7, inset: -4))
            .menuStyle(.button)
            .menuIndicator(.hidden)
            .zoomedSystemFont(size: 12.5, weight: .medium)
            .fixedSize()
            .padding(.horizontal, 6)
            Divider().frame(height: 16)
            if selected.count < drawn.count {
                Button("Select All") { selection.selectAll(drawn) }
                    .buttonStyle(.hoverWash(cornerRadius: 7, inset: -4))
                    .zoomedSystemFont(size: 12.5, weight: .medium)
                    .fixedSize()
                    .padding(.horizontal, 6)
                    .accessibilityIdentifier("space.selection.selectAll")
            }
            Button {
                selection.clear()
            } label: {
                Image(systemName: "xmark")
                    .zoomedSystemFont(size: 11, weight: .semibold)
                    .foregroundStyle(.secondary)
                    .frame(width: 24, height: 24)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.hoverWash(in: Circle(), inset: 0))
            .help("Clear selection")
            .accessibilityLabel("Clear selection")
            .accessibilityIdentifier("space.selection.clear")
        }
        .padding(.horizontal, 8)
        .frame(height: 40)
        .background(
            Capsule(style: .continuous)
                .fill(Color(nsColor: .textBackgroundColor))
                .shadow(color: .black.opacity(0.12), radius: 12, y: 4)
        )
        .overlay(Capsule(style: .continuous).strokeBorder(Color.primary.opacity(0.09), lineWidth: 1))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(selected.count) selected")
        .accessibilityIdentifier("space.selection.bar")
    }

    // MARK: Header

    private var placeTitle: String { vm.spacePlaceTitle(destination) }

    /// The list this place shows, while it is there.
    private var openList: SpaceList? {
        destination.spaceListID.flatMap { vm.spaceLists.list($0) }
    }

    /// ChatGPT's Create strip, over All and over a space, where the open
    /// library is the learner's own and nothing is searched for.
    private var showsCreateStrip: Bool {
        (destination == .all || destination.pageSpaceID != nil)
            && vm.activeTeamID == nil && !vm.isActiveLibraryReadOnly && query.isEmpty
    }

    /// Whether the head names the place. Beside the sidebar its lit row
    /// already does, and the tab over the pane says Space or Pages, so All,
    /// Notebooks, Pages and the rest start with their scopes (product owner,
    /// 2026-11-07, of "All" over an All pill under the Space tab). Without the
    /// sidebar the name is the place menu, the way to the other places. A
    /// list, a space and a team keep their names, and Chats, which has no row.
    private var namesPlace: Bool {
        if showsPlaceMenu || openList != nil { return true }
        switch destination {
        case .space, .team, .chats: return true
        default: return false
        }
    }

    private var searchPrompt: String {
        searchesPageText ? "Search names and text" : "Search by name"
    }

    private func header(inPlace: [SpaceItem], shown: [SpaceItem]) -> some View {
        let scopes = scopes(inPlace: inPlace)
        return VStack(alignment: .leading, spacing: 14) {
            if namesPlace {
                SpacePlaceHeader(
                    searchText: $searchText,
                    searchFocusRequest: searchFocusRequest,
                    searchPrompt: searchPrompt
                ) {
                    titleView
                } actions: {
                    primaryActions(shown: shown)
                }
                // The same row on every place, empty or not: the scopes, then
                // sort and filter. A list's page has its own.
                if openList == nil {
                    HStack(spacing: 8) {
                        scopePills(scopes)
                        Spacer(minLength: 8)
                        viewControls(shown: shown)
                    }
                }
            } else {
                unnamedHead(scopes: scopes, shown: shown)
            }
            // How long Trash keeps things: until it is emptied, since Trash
            // is the archive (docs/docs-design.md, "The Space as Codex's").
            if destination == .trash {
                Text(SpaceTrashWording.retention)
                    .zoomedSystemFont(size: 12)
                    .foregroundStyle(.secondary)
                    .textSelection(.disabled)
                    .accessibilityIdentifier("space.trash.retention")
            }
        }
    }

    /// A head with no name: one row of the scopes, then the search, sort and
    /// filter, and the one action; in a column too narrow for it, the search
    /// and the action over the scopes and the view controls.
    private func unnamedHead(scopes: [SpaceScope], shown: [SpaceItem]) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) {
                scopePills(scopes)
                    .fixedSize(horizontal: true, vertical: true)
                Spacer(minLength: 12)
                placeSearch
                    .frame(width: SpacePlaceMetrics.searchWidth)
                viewControls(shown: shown)
                primaryActions(shown: shown)
            }
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 10) {
                    placeSearch
                    primaryActions(shown: shown)
                }
                HStack(spacing: 8) {
                    scopePills(scopes)
                    Spacer(minLength: 8)
                    viewControls(shown: shown)
                }
            }
        }
    }

    private var placeSearch: some View {
        SpaceSearchField(text: $searchText, prompt: searchPrompt, focusRequest: searchFocusRequest)
    }

    @ViewBuilder
    private var titleView: some View {
        if let list = openList {
            // A list's name is its menu, as a page's is over the page.
            Menu {
                SpaceListMenuItems(list: list, onRename: { renamingList = list })
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: list.kind.symbolName)
                        .font(.system(size: 18, weight: .medium))
                        .foregroundStyle(SpaceKindStyle.tint(list.kind == .goals ? .goalList : .ideaList))
                    Text(list.name)
                        .font(SpacePlaceMetrics.titleFont)
                        .lineLimit(1)
                    Image(systemName: "chevron.down")
                        .zoomedSystemFont(size: 11, weight: .semibold)
                        .foregroundStyle(.secondary)
                }
                .foregroundStyle(.primary)
                .padding(.horizontal, 4)
                .contentShape(Rectangle())
            }
            .menuStyle(.button)
            .menuIndicator(.hidden)
            .buttonStyle(.hoverWash(cornerRadius: 7, inset: -2))
            .fixedSize()
            .accessibilityLabel("\(list.name), list options")
            .accessibilityIdentifier("space.list.menu")
        } else if showsPlaceMenu {
            Menu {
                ForEach(SpaceDestination.places(listsCanvases: vm.listsCanvases) + [.trash], id: \.self) { place in
                    Button(place.title, systemImage: place.symbolName) { onSelectPlace(place) }
                }
                if vm.activeTeamID == nil, !vm.orderedPageSpaces.isEmpty || !vm.shownTeams.isEmpty {
                    Section("Spaces") {
                        ForEach(vm.orderedPageSpaces) { space in
                            Button(space.name) { onSelectPlace(.space(space.id)) }
                        }
                        ForEach(vm.shownTeams) { team in
                            Button(team.name) { onSelectPlace(.team(team.id)) }
                        }
                    }
                }
            } label: {
                HStack(spacing: 6) {
                    Text(placeTitle)
                        .font(SpacePlaceMetrics.titleFont)
                        .lineLimit(1)
                    Image(systemName: "chevron.down")
                        .zoomedSystemFont(size: 11, weight: .semibold)
                        .foregroundStyle(.secondary)
                }
                .foregroundStyle(.primary)
                .padding(.horizontal, 4)
                .contentShape(Rectangle())
            }
            .menuStyle(.button)
            .menuIndicator(.hidden)
            .buttonStyle(.hoverWash(cornerRadius: 7, inset: -2))
            .fixedSize()
            .accessibilityLabel("\(placeTitle), choose a place")
        } else {
            SpacePlaceTitle(title: placeTitle)
        }
    }

    /// The place's one next step, a dark pill named for what the place lists
    /// and with no glyph, as Codex's New is: New ▾ on All and a space, New
    /// Page, Link a Site…, New Notebook, New Chat, New Canvas, Link a Google
    /// Doc… on theirs, Empty Trash in Trash, Invite on a team's space. An
    /// empty place offers the same pill under its line.
    @ViewBuilder
    private func primaryActions(shown: [SpaceItem]) -> some View {
        switch destination {
        case .trash:
            let deletable = shown.filter(\.isOwnedHere).compactMap { $0.artifact?.id ?? $0.canvas?.id ?? $0.spaceList?.id ?? $0.deck?.id ?? $0.pageSpace?.id }
            if !deletable.isEmpty {
                Button("Empty Trash", role: .destructive) { deletingForever = deletable }
                    .buttonStyle(.bordered)
                    .controlSize(.regular)
                    .accessibilityIdentifier("space.emptyTrash")
            }
        case .drive:
            SpaceDarkPillButton(title: ArtifactSection.docs.linkActionTitle, systemImage: nil, image: nil) {
                onLink(.docs)
            }
            .accessibilityIdentifier("space.linkGoogleDoc")
        // Concepts has no action of its own in its head: a card is asked for
        // in a chat or drawn by an assistant, and a button for it sat over
        // every card (product owner, 2026-12-21: "get rid of that animate a
        // source button").
        case .images, .board, .plan, .animations, .deck:
            EmptyView()
        case .slides:
            if vm.activeTeamID == nil {
                SpaceDarkPillButton(title: "New Deck", systemImage: nil, image: nil) { newDeck() }
                    .accessibilityIdentifier("space.newDeck")
            }
        case .notebooks:
            // The place lists only notebooks, so its one next step makes
            // one: a page, a list or a canvas made here would not show in it.
            if !vm.isActiveLibraryReadOnly {
                SpaceDarkPillButton(title: "New Notebook", systemImage: nil, image: nil) { newNotebook() }
                    .accessibilityIdentifier("space.newNotebook")
            }
        case .canvases:
            SpaceDarkPillButton(title: "New Canvas", systemImage: nil, image: nil) { newCanvas() }
                .accessibilityIdentifier("space.newCanvas")
        case .chats:
            SpaceDarkPillButton(title: "New Chat", systemImage: nil, image: nil) { newChat() }
                .accessibilityIdentifier("space.newChat")
        case .list:
            if let list = openList, !list.isTrashed {
                SpaceListAddMenu(list: list)
            }
        case .team(let id):
            if let team = vm.teams.first(where: { $0.id == id }) {
                Button("Open Library") { Task { await vm.setActiveTeam(team.id) } }
                    .buttonStyle(.bordered)
                    .controlSize(.regular)
                    .help("Switch to \(team.name)’s library")
                SpaceDarkPillButton(title: "Invite", systemImage: nil, image: nil) {
                    TeamSharingService.shared.presentMembers(for: team)
                }
            }
        // Pages and Sites list only pages and sites, so their one next step
        // makes one, as Notebooks' does; New ▾ with every kind stays where
        // every kind is listed.
        case .pages:
            if !vm.isActiveLibraryReadOnly {
                SpaceDarkPillButton(title: "New Page", systemImage: nil, image: nil, action: onNewPage)
                    .accessibilityIdentifier("space.newPage")
            }
        case .sites:
            if !vm.isActiveLibraryReadOnly {
                SpaceDarkPillButton(title: ArtifactSection.sites.linkActionTitle, systemImage: nil, image: nil) { onLink(.sites) }
                    .accessibilityIdentifier("space.linkSite")
            }
        case .all, .space:
            if !vm.isActiveLibraryReadOnly {
                newMenu
            }
        }
    }

    private var newMenu: some View {
        SpaceDarkPillMenu(title: "New", sections: newMenuSections)
            .accessibilityIdentifier("space.new")
    }

    /// New's rows, in Codex's groups: what you make (Page, then Codex's Create
    /// image), then a space, then a page from a template (Codex's "Start from
    /// template"), then what you link from elsewhere.
    private var newMenuSections: [[SpaceMenuItem]] {
        var make: [SpaceMenuItem] = [
            SpaceMenuItem(id: "space.new.page", title: "Page", systemImage: "doc.text", action: onNewPage),
            SpaceMenuItem(id: "space.new.image", title: "Image", systemImage: "photo") {
                vm.requestImageChat(in: windowState)
            },
        ]
        // The Notebooks home's New notebook, which the Space took over:
        // made at once, named by ForeverLM, and opened in this window.
        if destination == .all {
            make.append(SpaceMenuItem(id: "space.new.notebook", title: "Notebook", systemImage: NotebookGlyph.systemImage) { newNotebook() })
        }
        if vm.listsCanvases {
            make.append(SpaceMenuItem(id: "space.new.canvas", title: "Canvas", systemImage: KnowledgeMap.symbolName) { newCanvas() })
            // The sources selected in the Sources list, on a canvas of their own.
            // Whether any is selected is all the row needs; their order in
            // the list is read on the click. Read here, it built the window's
            // whole source listing each time this header redrew (35 of 271
            // samples of a 2.8 s stall, 2026-12-15).
            if let windowState, !windowState.sidebarSelectedSourceIDs.isEmpty {
                make.append(SpaceMenuItem(id: "space.new.canvasFromSources", title: "Canvas from Selected Sources", systemImage: "square.on.square.dashed") {
                    let selected = vm.inWindow(windowState) { vm.sourceIDsInCurrentDisplayOrder(windowState.sidebarSelectedSourceIDs) }
                    guard !selected.isEmpty else { return }
                    vm.makeCanvasFromSources(sourceIDs: selected, in: windowState)
                })
            }
        }
        if vm.activeTeamID == nil {
            make.append(SpaceMenuItem(id: "space.new.deck", title: "Slide Deck", systemImage: Slide.symbolName) { newDeck() })
        }
        let space: [SpaceMenuItem] = vm.activeTeamID == nil
            ? [SpaceMenuItem(id: "space.new.space", title: "Space\u{2026}", systemImage: "square.stack", action: onNewSpace)]
            : []
        let spaceID = destination.pageSpaceID
        let templates: [SpaceMenuItem] = SpacePageTemplate.all.map { template in
            SpaceMenuItem(id: "space.new.template.\(template.id)", title: template.title, systemImage: template.systemImage, trailing: "Template") {
                Task { await vm.createPage(from: template, inPageSpace: spaceID, in: windowState) }
            }
        }
        let link: [SpaceMenuItem] = [
            SpaceMenuItem(id: "space.new.linkDoc", title: ArtifactSection.docs.linkActionTitle, systemImage: "link") { onLink(.docs) },
            SpaceMenuItem(id: "space.new.linkSite", title: ArtifactSection.sites.linkActionTitle, systemImage: "globe") { onLink(.sites) },
        ]
        return [make, space, templates, link]
    }

    /// **New ▸ Notebook** on All and **New Notebook** on Notebooks: made at
    /// once, named by ForeverLM, and opened in this window, where an empty
    /// notebook leads with Add sources.
    private func newNotebook() {
        vm.makeAndOpenNotebook(in: windowState)
    }

    /// **New Chat** on Chats: as the sidebar's New chat, in the window's
    /// notebook while it holds one, else a chat in none.
    private func newChat() {
        vm.inWindow(windowState ?? vm.activeWindowState) { vm.requestNewChat() }
    }

    /// **New ▸ Canvas**: made in the space on screen, when it is one, and
    /// opened in this window.
    private func newCanvas() {
        vm.makeAndOpenCanvas(inPageSpace: destination.pageSpaceID, in: windowState)
    }

    /// **New Deck** on Slides and **New ▸ Slide Deck**: empty, in the space on
    /// screen when it is one, and opened.
    private func newDeck() {
        vm.makeAndOpenDeck(inPageSpace: destination.pageSpaceID, in: windowState)
    }

    private func scopePills(_ scopes: [SpaceScope]) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 2) {
                ForEach(scopes) { pill in
                    SpaceScopePill(title: pill.title, isSelected: effectiveScope == pill) {
                        scope = pill
                    }
                    .accessibilityIdentifier("space.scope.\(pill.rawValue)")
                }
                if destination == .animations {
                    conceptSourcePill
                    // The changes asked for on these cards, and a way to
                    // ask for one about the source in view.
                    ConceptRequestButton(scope: { conceptRequestScope }, style: .pill)
                }
            }
        }
        .scrollBounceBehavior(.basedOnSize)
        .fixedSize(horizontal: false, vertical: true)
    }

    /// What a request written here is about while Concepts shows one
    /// source's cards: that source and its cards, in the order they explain
    /// it. Nil while every source's cards are listed. Read when the request
    /// popover opens, not while the list draws.
    private var conceptRequestScope: ConceptRequestScope? {
        guard let sourceID = effectiveConceptSource, let title = vm.conceptSourceTitle(sourceID) else { return nil }
        let cards = ConceptOrder.sequence(
            about: sourceID, in: ConceptReview.refs(in: vm.artifacts), chosen: ConceptOrderStore.shared.chosen
        )
        return ConceptRequestScope(sourceID: sourceID, sourceTitle: title, cardIDs: cards.map(\.id))
    }

    /// Concepts' source filter, beside its scopes: Source while every card
    /// is listed, the source's name while the list is narrowed to one, and
    /// how many while it is narrowed to several, with its own × to list
    /// every card again. A click opens the sources that have cards as a
    /// table to choose in (`ConceptSourceSheet`).
    @ViewBuilder
    private var conceptSourcePill: some View {
        let title = conceptSourcesTitle
        if title != nil || ConceptReview.refs(in: vm.artifacts).contains(where: { !$0.sourceIDs.isEmpty }) {
            HStack(spacing: 0) {
                SpaceScopePill(title: title?.truncatedForPill ?? "Source", isSelected: title != nil) {
                    pickingConceptSource = true
                }
                .help(title.map { "Showing the cards about \($0)" } ?? "Choose the sources whose cards are shown")
                .accessibilityIdentifier("space.concepts.source")
                if title != nil {
                    Button {
                        conceptSourcesChosen = []
                    } label: {
                        Image(systemName: "xmark")
                            .zoomedSystemFont(size: 9, weight: .semibold)
                            .foregroundStyle(.secondary)
                            .frame(width: 20, height: 22)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.hoverWash(cornerRadius: 6, inset: 0))
                    .help("Show every source\u{2019}s cards")
                    .accessibilityLabel("Show every source\u{2019}s cards")
                    .accessibilityIdentifier("space.concepts.source.clear")
                }
            }
        }
    }

    /// The order and the notebook filter in one menu, then List | Grid.
    private func viewControls(shown: [SpaceItem]) -> some View {
        HStack(spacing: 2) {
            Menu {
                Picker("Sort By", selection: Binding(get: { effectiveSort }, set: { sort = $0 })) {
                    ForEach(sortOptions) { option in
                        Text(option.title).tag(option)
                    }
                }
                .pickerStyle(.inline)
                let notebooks = vm.notebooks.sorted(by: NotebooksHomeSort.titleOrder)
                if !notebooks.isEmpty {
                    Picker("Notebook", selection: $notebookFilter) {
                        Text("All Notebooks").tag(ArtifactsNotebookFilter.all)
                        Text("Not in a Notebook").tag(ArtifactsNotebookFilter.notInNotebook)
                        ForEach(notebooks) { notebook in
                            Text(NotebookTitle(notebook.title).text).tag(ArtifactsNotebookFilter.notebook(notebook.id))
                        }
                    }
                    .pickerStyle(.menu)
                }
                // The Notebooks home's collections, as headings over their
                // notebooks in All (Group by Collection).
                if offersCollectionGrouping {
                    Divider()
                    Toggle("Group by Collection", isOn: $groupsByCollection)
                }
            } label: {
                Image(systemName: "line.3.horizontal.decrease")
                    .zoomedSystemFont(size: 12, weight: .medium)
                    .foregroundStyle(effectiveNotebookFilter == .all && !groupsListByCollection ? Color.secondary : Color.accentColor)
                    .frame(width: 28, height: 26)
                    .contentShape(Rectangle())
            }
            .menuStyle(.button)
            .menuIndicator(.hidden)
            .buttonStyle(.hoverWash(cornerRadius: 7, inset: 0))
            .fixedSize()
            .help("Sort and filter")
            .accessibilityLabel("Sort and filter")
            .accessibilityIdentifier("space.sortFilter")

            // A chat has no preview to draw on a card: Chats is a list; the
            // Images are pictures, and Concepts are ideas seen before read
            // (product owner, 2026-12-18: "the first pass should always be
            // purely visual"): always a grid.
            if destination != .chats, destination != .images, destination != .animations {
                layoutButton(.list, systemImage: "list.bullet", help: "List")
                layoutButton(.grid, systemImage: "square.grid.2x2", help: "Grid")
            }
            if destination == .animations {
                // The one-card view needs the window its page opens in.
                if windowState != nil {
                    conceptViewButtons(shown: shown)
                }
                conceptReviewMenu(shown: shown)
            }
        }
    }

    /// Concepts' ways to be tested (product owner, 2026-12-18: "they can be
    /// just reviewed one by one but they can also be reviewed in flashcard
    /// mode"): see a card's title, picture it, then reveal it; or have its
    /// parts covered and asked. Looking at each in turn is the one-card view
    /// beside this menu (`ConceptViewer`), where a sheet used to be.
    ///
    /// It goes through the cards as they are listed: every card, a source's
    /// cards in the order they explain it, or only the cards the source
    /// filter and the search leave.
    private func conceptReviewMenu(shown: [SpaceItem]) -> some View {
        Menu {
            conceptReviewItems(shown: shown)
        } label: {
            Image(systemName: "rectangle.stack")
                .zoomedSystemFont(size: 12, weight: .medium)
                .foregroundStyle(Color.secondary)
                .frame(width: 28, height: 26)
                .contentShape(Rectangle())
        }
        .menuStyle(.button)
        .menuIndicator(.hidden)
        .buttonStyle(.hoverWash(cornerRadius: 7, inset: 0))
        .fixedSize()
        .disabled(shown.isEmpty)
        .help("Review slides")
        .accessibilityLabel("Review slides")
        .accessibilityIdentifier("space.conceptReview")
    }

    /// The two ways to be tested, over the cards as they are listed: the
    /// grid's review menu, and the one-card view's ⋯ ▸ Review.
    @ViewBuilder
    private func conceptReviewItems(shown: [SpaceItem]) -> some View {
        Button("Picture It First") { startConceptReview(.recall, shown: shown) }
        Button("Quiz") { startConceptReview(.quiz, shown: shown) }
    }

    private func startConceptReview(_ mode: ConceptReview.Mode, shown: [SpaceItem]) {
        let cards = shown.compactMap { item in
            item.artifact.map { ConceptReview.Card(id: $0.id, title: $0.title.isEmpty ? ArtifactKind.animation.label : $0.title) }
        }
        // Named for the source or the book while the list is one's cards.
        let chosen = chosenConceptSourceChoices
        conceptReview = ConceptReview(cards: cards, mode: mode, heading: chosen.count == 1 ? chosen[0].title : nil)
    }

    private func layoutButton(_ option: SpaceLayout, systemImage: String, help: String) -> some View {
        Button {
            layout = option
        } label: {
            Image(systemName: systemImage)
                .zoomedSystemFont(size: 12, weight: .medium)
                .foregroundStyle(layout == option ? Color.primary : Color.secondary)
                .frame(width: 28, height: 26)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(Color.primary.opacity(layout == option ? 0.07 : 0))
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.hoverWash(cornerRadius: 7, inset: 0))
        .help(help)
        .accessibilityLabel(help)
        .accessibilityAddTraits(layout == option ? [.isSelected] : [])
    }

    // MARK: List

    /// The Notebook column, while the list is wide enough; Notebooks has
    /// none, since a notebook lives in no notebook (every row read "—").
    private var showsLocationColumn: Bool {
        destination != .notebooks && (listWidth <= 0 || listWidth >= 560)
    }
    private var locationColumnWidth: CGFloat { min(240, max(120, listWidth * 0.24)) }
    private static let dateColumnWidth: CGFloat = 104

    /// One row of the list: an item, how far in it is drawn, and whether it
    /// holds subpages (`PageParents`).
    private struct ListEntry: Identifiable {
        let item: SpaceItem
        var level = 0
        var hasChildren = false
        var isExpanded = false

        var id: String { item.id }
    }

    /// Whether the list draws a page's subpages under it. In All, Pages and a
    /// space, as a list: a search or a filter flattens it (a match is shown
    /// wherever it sits), Grid stays flat, grouping by collection flattens it,
    /// and a team's library has no subpages.
    private var nestsList: Bool {
        vm.activeTeamID == nil
            && layout == .list
            && !groupsListByCollection
            && (destination == .all || destination == .pages || destination.pageSpaceID != nil)
            && query.isEmpty
            && effectiveScope == .all
            && effectiveNotebookFilter == .all
            && !vm.pageParents.isEmpty
    }

    private var expandedPageIDs: Set<String> {
        Set(expandedPagesRaw.split(separator: ",").map(String.init))
    }

    private func toggleExpanded(_ pageID: String) {
        var ids = expandedPageIDs
        if ids.remove(pageID) == nil { ids.insert(pageID) }
        expandedPagesRaw = ids.sorted().joined(separator: ",")
    }

    private func expand(_ pageID: String) {
        var ids = expandedPageIDs
        guard ids.insert(pageID).inserted else { return }
        expandedPagesRaw = ids.sorted().joined(separator: ",")
    }

    /// The items as the list's rows. Nested, a page that sits under another
    /// page of this list is drawn under it, only while its parent is open;
    /// otherwise each item is a row of its own, in the list's order.
    private func listEntries(_ shown: [SpaceItem]) -> [ListEntry] {
        let flat = shown.map { ListEntry(item: $0) }
        guard nestsList else { return flat }
        let nestableIDs = Set(shown.compactMap { item -> String? in
            guard item.kind == .page, let artifact = item.artifact, vm.canNestPage(artifact) else { return nil }
            return item.id
        })
        guard !nestableIDs.isEmpty else { return flat }
        let tree = vm.pageParents.tree(among: shown.map(\.id).filter { nestableIDs.contains($0) })
        guard shown.contains(where: { tree.hasChildren($0.id) }) else { return flat }
        let byID = Dictionary(shown.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        // Each top-level page's rows: itself, then what is open under it.
        var segments: [String: [PageParents.Tree.ListRow]] = [:]
        var root: String?
        for row in tree.listRows(expanded: expandedPageIDs) {
            if row.level == 0 { root = row.id }
            if let root { segments[root, default: []].append(row) }
        }
        var entries: [ListEntry] = []
        entries.reserveCapacity(shown.count)
        for item in shown {
            guard nestableIDs.contains(item.id) else {
                entries.append(ListEntry(item: item))
                continue
            }
            // A subpage is drawn under its parent, not on its own.
            guard tree.parentID(ofPage: item.id) == nil else { continue }
            for row in segments[item.id] ?? [] {
                guard let member = byID[row.id] else { continue }
                entries.append(ListEntry(item: member, level: row.level, hasChildren: row.hasChildren, isExpanded: row.isExpanded))
            }
        }
        return entries
    }

    /// One run of the list: a collection's heading (while grouped) and its rows.
    private struct ListRun: Identifiable {
        let section: SpaceCollectionSection
        let entries: [ListEntry]

        var id: String { section.id }
    }

    /// The collection's heading over its notebooks, or the last run's.
    @ViewBuilder
    private func collectionHeading(for section: SpaceCollectionSection) -> some View {
        if destination == .animations {
            conceptSetHeading(for: section)
        } else if let collection = section.collection {
            let title = NotebookTitle(collection.name)
            SpaceCollectionHeading(
                title: title.text.isEmpty ? collection.name : title.text,
                icon: title.icon,
                count: section.items.count,
                actions: (
                    rename: { collectionNameRequest = .rename(collection) },
                    delete: { collectionToDelete = collection }
                )
            )
        } else {
            SpaceCollectionHeading(title: "Everything else", icon: nil, count: section.items.count)
        }
    }

    private func list(_ sections: [SpaceCollectionSection], headings: Bool, order: [String], selected: [SpaceItem]) -> some View {
        let runs = sections.map { ListRun(section: $0, entries: listEntries($0.items)) }
        // A chevron's column is kept in every row once any row has one, so the
        // tiles line up.
        let reservesDisclosure = runs.contains { run in run.entries.contains { $0.hasChildren || $0.level > 0 } }
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                Text("Name")
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.leading, reservesDisclosure ? 40 + SpaceListMetrics.disclosureColumnWidth : 40)
                if showsLocationColumn {
                    Text(isTeamPlace ? "In" : "Notebook")
                        .frame(width: locationColumnWidth, alignment: .leading)
                }
                Text(destination == .trash ? "Trashed" : effectiveSort.dateColumnTitle)
                    .frame(width: Self.dateColumnWidth, alignment: .leading)
                Color.clear.frame(width: 26, height: 1)
            }
            .zoomedSystemFont(size: 11.5, weight: .medium)
            .foregroundStyle(.secondary)
            .textSelection(.disabled)
            .padding(.horizontal, 8)
            .padding(.bottom, 6)
            Divider()
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(runs) { run in
                    if headings {
                        collectionHeading(for: run.section)
                    }
                    ForEach(run.entries) { entry in
                        let item = entry.item
                        SpaceListRow(
                            item: item,
                            isSelected: selection.contains(item.id),
                            tile: { tile(for: item, size: 28) },
                            showsLocation: showsLocationColumn,
                            locationWidth: locationColumnWidth,
                            dateWidth: Self.dateColumnWidth,
                            dateText: SpaceDateText.short(date(for: item)),
                            restore: restoreAction(for: item),
                            level: entry.level,
                            reservesDisclosure: reservesDisclosure,
                            disclosure: entry.hasChildren
                                ? SpaceRowDisclosure(isExpanded: entry.isExpanded) { toggleExpanded(item.id) }
                                : nil,
                            open: { activate(item, order: order) },
                            menu: { menuItems(for: item, selected: selected) }
                        )
                        .onDrag { dragProvider(for: item) }
                        // A source dropped on a notebook's row joins it.
                        .spaceNotebookDropTarget(goal: item.notebook, cornerRadius: 8)
                        .spaceNotebookDialogs(goal: item.notebook, dialog: $notebookDialog)
                        Divider().opacity(0.6)
                    }
                }
            }
        }
        .onGeometryChange(for: CGFloat.self, of: { $0.size.width }) { listWidth = $0 }
    }

    /// Trash's Restore, on a row the open library owns.
    private func restoreAction(for item: SpaceItem) -> (() -> Void)? {
        guard destination == .trash, item.isOwnedHere else { return nil }
        if let space = item.pageSpace {
            return { vm.restorePageSpaces([space.id]) }
        }
        if let canvas = item.canvas {
            return { vm.restoreCanvases([canvas.id]) }
        }
        if let list = item.spaceList {
            return { vm.restoreSpaceLists([list.id]) }
        }
        if let deck = item.deck {
            return { vm.restoreLibraryDecks([deck.id]) }
        }
        // An archived notebook comes back active, into All.
        if let goal = item.notebook {
            return { Task { await vm.setGoalStatus(goalID: goal.id, status: .active) } }
        }
        guard let id = item.artifact?.id else { return nil }
        return { Task { await vm.restoreArtifactFromTrash(id) } }
    }

    /// The date column: when it was trashed, in Trash — an archived notebook
    /// by its last change, which archiving is — else the sort's.
    private func date(for item: SpaceItem) -> Date {
        if destination == .trash,
           let archivedAt = item.artifact?.archivedAt ?? item.canvas?.trashedAt ?? item.spaceList?.trashedAt ?? item.deck?.trashedAt
            ?? item.notebook?.updatedAt ?? (item.pageSpace == nil ? nil : item.updatedAt) {
            return archivedAt
        }
        return effectiveSort == .activity ? item.updatedAt : item.createdAt
    }

    // MARK: Grid

    private func grid(_ sections: [SpaceCollectionSection], headings: Bool, order: [String], selected: [SpaceItem]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(sections) { section in
                if headings {
                    collectionHeading(for: section)
                }
                LazyVGrid(
                    columns: [GridItem(.adaptive(minimum: destination == .images ? 170 : 210, maximum: 300), spacing: 16)],
                    alignment: .leading,
                    spacing: 18
                ) {
                    ForEach(section.items) { item in
                        SpaceGridCard(
                            item: item,
                            isSelected: selection.contains(item.id),
                            previews: previews,
                            loadExcerpt: { id in try await vm.artifactMarkdown(id).markdown },
                            dateText: conceptPlaceText(of: item, in: section) ?? SpaceDateText.short(date(for: item)),
                            open: { activate(item, order: order) },
                            menu: { menuItems(for: item, selected: selected) }
                        )
                        .onDrag { dragProvider(for: item) }
                        // A source dropped on a notebook's card joins it.
                        .spaceNotebookDropTarget(goal: item.notebook, cornerRadius: 12)
                        .spaceNotebookDialogs(goal: item.notebook, dialog: $notebookDialog)
                    }
                }
            }
        }
    }

    /// "2 of 5" under a card while Concepts lists one source's cards in the
    /// order they explain it, where its date is otherwise; nil elsewhere.
    private func conceptPlaceText(of item: SpaceItem, in section: SpaceCollectionSection) -> String? {
        let items = section.items
        // A set's cards are numbered the same way, under its heading.
        guard (effectiveConceptSource != nil && effectiveSort != .name) || section.conceptSet != nil, items.count > 1,
              let index = items.firstIndex(where: { $0.id == item.id }) else { return nil }
        return "\(index + 1) of \(items.count)"
    }

    // MARK: Tiles

    /// The item's tile: a picture's own thumbnail, else its kind's glyph in its
    /// colour on a soft square, as ChatGPT's list draws a page or an image.
    @ViewBuilder
    private func tile(for item: SpaceItem, size: CGFloat) -> some View {
        let shape = RoundedRectangle(cornerRadius: size * 0.3, style: .continuous)
        Group {
            if let listing = item.image?.latest {
                SpaceImageThumbnail(path: listing.path, cacheKey: SpaceImageThumbnail.cacheKey(listing), previews: previews)
            } else if let goal = item.notebook {
                // A notebook is drawn as the rest of the app draws it: its
                // cover, else its emoji on its colour.
                NotebookIconView(notebookID: goal.id, size: size, cornerRadius: size * 0.3, plate: NotebookTint.color(for: goal.id)) {
                    Text(NotebookTitle(goal.title).displayIcon)
                        .font(.system(size: size * 0.5))
                }
            } else {
                ZStack {
                    SpaceKindStyle.tint(item.kind).opacity(0.10)
                    if let linkedKind = item.artifact?.linkedKind {
                        LinkedPageIcon(kind: linkedKind, height: size * 0.5)
                    } else {
                        Image(systemName: SpaceKindStyle.symbol(item.kind))
                            .font(.system(size: size * 0.42, weight: .medium))
                            .foregroundStyle(SpaceKindStyle.tint(item.kind))
                    }
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(shape)
        .overlay { shape.strokeBorder(Color.primary.opacity(0.09), lineWidth: 1) }
        .accessibilityHidden(true)
    }

    // MARK: Actions

    /// A click on a row or a card: ⌘ chooses it or lets it go, ⇧ takes in the
    /// run from the last one chosen, and while anything is chosen a plain
    /// click chooses too (`SpaceSelection`); otherwise it opens.
    private func activate(_ item: SpaceItem, order: [String]) {
        guard selectsRows else { return open(item) }
        let flags = NSEvent.modifierFlags
        if flags.contains(.command) {
            selection.toggle(item.id)
        } else if flags.contains(.shift) {
            selection.extend(to: item.id, in: order)
        } else if !selection.isEmpty {
            selection.toggle(item.id)
        } else {
            open(item)
        }
    }

    private func open(_ item: SpaceItem) {
        if let canvas = item.canvas {
            vm.openCanvas(canvas.id, in: windowState)
        } else if let goal = item.notebook {
            if let windowState {
                vm.inWindow(windowState) { vm.openNotebookInReader(goal.id) }
            } else {
                vm.openNotebookInReader(goal.id)
            }
        } else if let courseID = item.courseID {
            vm.openCourse(courseID, in: windowState)
        } else if let chat = item.chat {
            // In its notebook when it is filed in one, as the rail opens it.
            vm.inWindow(windowState ?? vm.activeWindowState) { vm.requestResumeReviewSession(chat.id) }
        } else if let list = item.spaceList {
            onSelectPlace(.list(list.id))
        } else if let deck = item.deck {
            onSelectPlace(.deck(deck.id))
        } else if let group = item.image {
            SpaceRecents.shared.note(.image, id: group.imageID, title: GeneratedImageActions.title(for: group), createdAt: group.updatedAt)
            openedImage = group
        } else if let artifact = item.artifact {
            // A card picked in Concepts is shown there, one at a time, with
            // the rest a key away (`ConceptViewer`).
            if destination == .animations, item.kind == .animation, windowState != nil {
                conceptCardID = artifact.id
                SpaceRecents.shared.note(.artifact, id: artifact.id)
            } else {
                // From any other place the Space turns to Concepts for an
                // own card (`ArtifactCanvas`, on the page it is asked to open).
                onOpen(artifact)
            }
        }
    }

    private func dragProvider(for item: SpaceItem) -> NSItemProvider {
        // A canvas, a list, a deck, a notebook or a course opens on the pane it is
        // dropped on, in this window or another (product owner, 2026-12-30: "when
        // i drag slides from 1 window to another; it should open those slides
        // there"). A space in Trash has nowhere to open.
        if item.pageSpace != nil { return NSItemProvider() }
        if item.canvas != nil || item.spaceList != nil || item.deck != nil || item.notebook != nil || item.courseID != nil {
            guard let destination = item.otherWindowDestination, !item.isInTrash else { return NSItemProvider() }
            let provider = StudioItemDragPayload.carry(destination, on: NSItemProvider())
            provider.suggestedName = item.title
            return provider
        }
        // A chat drags as the rail's row does: to a pane's edge, or onto a notebook.
        if let chat = item.chat {
            StudioDragVisibility.shared.begin(sessionID: chat.id)
            return reviewSessionDragProvider(for: ReviewSessionTransfer(from: chat))
        }
        if let listing = item.image?.latest {
            return GeneratedImageActions.dragProvider(listing)
        }
        guard let artifact = item.artifact else { return NSItemProvider() }
        StudioDragVisibility.shared.begin(centerTab: artifact.section.centerTab, artifactID: artifact.id)
        return studioArtifactDragProvider(for: artifact)
    }

    /// A row's or card's ⋯ and right-click; on one of several chosen rows,
    /// what the selection bar does, for all of them.
    @ViewBuilder
    private func menuItems(for item: SpaceItem, selected: [SpaceItem] = []) -> some View {
        if selected.count > 1, selected.contains(where: { $0.id == item.id }) {
            selectionActions(selected)
        } else if let goal = item.notebook {
            SpaceNotebookMenuItems(
                goal: goal,
                onOpen: { open(item) },
                onNewCollection: { collectionNameRequest = .create(adding: [goal.id]) },
                dialog: $notebookDialog
            )
        } else if let space = item.pageSpace {
            // A space in Trash: back to the sidebar, or gone for good.
            Button("Restore", systemImage: "arrow.uturn.backward") { vm.restorePageSpaces([space.id]) }
            Divider()
            Button("Delete Forever…", systemImage: "trash", role: .destructive) {
                deletingForever = [space.id]
            }
        } else if item.courseID != nil {
            Button("Open") { open(item) }
            if let destination = item.otherWindowDestination {
                OtherWindowMenuItem(destination)
            }
        } else if let chat = item.chat {
            chatMenuItems(chat, item: item)
        } else if let canvas = item.canvas {
            SpaceCanvasMenuItems(
                canvas: canvas,
                onOpen: { open(item) },
                onRename: {
                    renameDraft = item.title
                    renaming = item
                }
            )
            if canvas.isTrashed {
                Divider()
                Button("Delete Forever…", systemImage: "trash", role: .destructive) {
                    deletingForever = [canvas.id]
                }
            }
        } else if let list = item.spaceList {
            SpaceListMenuItems(
                list: list,
                onOpen: { open(item) },
                onRename: {
                    renameDraft = item.title
                    renaming = item
                }
            )
            if list.isTrashed {
                Divider()
                Button("Delete Forever…", systemImage: "trash", role: .destructive) {
                    deletingForever = [list.id]
                }
            }
        } else if let deck = item.deck {
            LibraryDeckMenuItems(
                deck: deck,
                onOpen: { open(item) },
                onRename: {
                    renameDraft = item.title
                    renaming = item
                }
            )
            if deck.isTrashed {
                Divider()
                Button("Delete Forever…", systemImage: "trash", role: .destructive) {
                    deletingForever = [deck.id]
                }
            }
        } else if let group = item.image {
            Button("Open") { open(item) }
            Divider()
            GeneratedImageActions.menuItems(
                for: group,
                onRename: { _ in
                    renameDraft = item.title
                    renaming = item
                },
                onTrash: { group in
                    Task {
                        if await GeneratedImageActions.trash(group) {
                            SpaceRecents.shared.forget(.image, id: group.imageID)
                        }
                        await loadImages()
                    }
                },
                notebook: GeneratedImageNotebookFiling(
                    livesIn: { Set([group.notebookID].compactMap { $0 }) },
                    set: { notebookID in
                        Task {
                            _ = await GeneratedImageActions.setNotebook(group, to: notebookID)
                            await loadImages()
                        }
                    }
                )
            )
        } else if let artifact = item.artifact {
            if item.isArchived {
                if item.isOwnedHere {
                    Button("Restore", systemImage: "arrow.uturn.backward") {
                        Task { await vm.restoreArtifactFromTrash(artifact.id) }
                    }
                    Divider()
                    Button("Delete Forever…", systemImage: "trash", role: .destructive) {
                        deletingForever = [artifact.id]
                    }
                }
            } else {
                // Codex's page row menu first, in its order: Rename · Pin ·
                // Delete (Move to Trash, since Trash is the archive) │ Share ·
                // Copy ▸ · Download │ Open in new window. ForeverLM's own
                // follow under one divider (docs/codex-parity-audit.md, item 36).
                if item.isOwnedHere {
                    if !artifact.namesItself {
                        Button("Rename…", systemImage: "pencil") {
                            renameDraft = item.title
                            renaming = item
                        }
                    }
                    SpacePagePinItem(artifact: artifact)
                    // A set is the learner's own arrangement of their cards.
                    if item.kind == .animation, vm.activeTeamID == nil, artifact.teamID == nil {
                        ConceptSetMenuItems(cardIDs: [artifact.id]) {
                            conceptSetNameRequest = .create(adding: [artifact.id])
                        }
                    }
                    if item.kind == .animation {
                        // An animation has no Trash, as in the Animations
                        // pane: it is deleted, after the question.
                        Button("Delete…", systemImage: "trash", role: .destructive) {
                            deletingForever = [artifact.id]
                        }
                    } else {
                        Button(vm.trashTitle(for: artifact.id), systemImage: "trash", role: .destructive) {
                            Task { await vm.moveArtifactToTrash(artifact.id) }
                        }
                    }
                }
                if SpacePageSharingItems.applies(to: artifact) {
                    Divider()
                    SpacePageSharingItems(artifact: artifact)
                }
                if let destination = item.otherWindowDestination {
                    Divider()
                    OtherWindowMenuItem(destination)
                }
                Divider()
                Button("Add to Chat", systemImage: "message") {
                    Task { await vm.attachDocToChat(artifact.id) }
                }
                KnowledgeMapAddToCanvasMenu(refs: ["doc:\(artifact.id)"])
                KnowledgeMapLayOutSiteMenu(artifact: artifact)
                if let linkedURL = artifact.linkedURL, let url = URL(string: linkedURL), url.scheme?.hasPrefix("http") == true {
                    Button("Open in Browser", systemImage: "safari") { NSWorkspace.shared.open(url) }
                }
                if item.isOwnedHere {
                    NotebookFilingMenuItems(
                        sourceIDs: artifact.sourceIDs,
                        livesIn: { vm.notebooksHolding(item.filing) },
                        add: { notebookID in Task { await vm.addArtifact(artifact.id, toNotebook: notebookID) } },
                        remove: { notebookID in Task { await vm.removeArtifact(artifact.id, fromNotebook: notebookID) } }
                    )
                    PageSpaceMenu(page: artifact)
                    KnowledgeMapOnCanvasesSection(ref: "doc:\(artifact.id)", windowState: nil)
                    if item.kind == .page {
                        PageNestMenuItems(
                            page: artifact,
                            onMoveToPage: { movingToPage = artifact },
                            onCreatedSubpage: { subpage in
                                expand(artifact.id)
                                onOpen(subpage)
                            }
                        )
                    }
                    if item.kind == .page, artifact.teamID == nil {
                        ShareWithTeamMenu(excludedTeamIDs: item.teamIDs) { teamID in
                            Task { await vm.shareArtifact(artifact.id, withTeam: teamID) }
                        }
                    }
                }
                Button(item.isHidden ? "Show in Lists" : "Hide", systemImage: item.isHidden ? "eye" : "eye.slash") {
                    Task { await vm.setArtifactHidden(artifactID: artifact.id, isHidden: !item.isHidden) }
                }
            }
        }
    }

    /// A chat's ⋯ and right-click: the rail's, with Rename… and Delete… asking
    /// as the Space's other menus do.
    @ViewBuilder
    private func chatMenuItems(_ chat: ReviewSessionRecord, item: SpaceItem) -> some View {
        Button("Open") { open(item) }
        if let destination = item.otherWindowDestination {
            OtherWindowMenuItem(destination)
        }
        Button("Copy Link", systemImage: "link") {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(StudioEntityLink.chat(chat.id).markdownDestination, forType: .string)
            vm.showToast("Link copied")
        }
        KnowledgeMapAddToCanvasMenu(refs: [KnowledgeMapOutside.chatRef(chat.id)])
        Divider()
        // Codex's marks on a chat, as the sidebar row has them: its pin, which
        // follows the account, and this Mac's unread dot.
        let isPinned = vm.isChatPinned(chat.id)
        Button(isPinned ? "Unpin Chat" : "Pin Chat", systemImage: isPinned ? "pin.slash" : "pin") {
            vm.setChatPinned(chat.id, pinned: !isPinned)
        }
        let isUnread = ChatReadMarks.shared.isUnread(chat.id)
        Button(isUnread ? "Mark as Read" : "Mark as Unread", systemImage: isUnread ? "checkmark.circle" : "circle") {
            if isUnread {
                ChatReadMarks.shared.markRead(chat.id)
            } else {
                ChatReadMarks.shared.markUnread(chat.id)
            }
        }
        if item.isOwnedHere {
            Button("Rename…", systemImage: "pencil") {
                renameDraft = item.title
                renaming = item
            }
            if !vm.notebooks.isEmpty {
                // A sheet with a search field, not a menu of every notebook.
                Button("Move to Notebook…", systemImage: "folder") { movingChat = chat }
            }
        }
        Divider()
        Button(item.isHidden ? "Show in Lists" : "Hide", systemImage: item.isHidden ? "eye" : "eye.slash") {
            Task { await vm.setReviewSessionHidden(chat.id, hidden: !item.isHidden) }
        }
        if item.isOwnedHere {
            Button("Delete…", systemImage: "trash", role: .destructive) {
                deletingChat = item
            }
        }
    }

    private func commitRename() {
        guard let item = renaming else { return }
        let title = renameDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        renaming = nil
        guard !title.isEmpty, title != item.title else { return }
        if let canvas = item.canvas {
            vm.renameCanvas(canvas.id, to: title)
        } else if let list = item.spaceList {
            vm.renameSpaceList(list.id, to: title)
        } else if let deck = item.deck {
            vm.renameLibraryDeck(deck.id, to: title)
        } else if let chat = item.chat {
            Task { await vm.renameReviewSession(chat.id, title: title) }
        } else if let group = item.image {
            Task {
                if await GeneratedImageActions.rename(group, to: title) {
                    SpaceRecents.shared.note(.image, id: group.imageID, title: title, createdAt: group.updatedAt)
                }
                await loadImages()
            }
        } else if let artifact = item.artifact {
            Task { await vm.updateArtifact(artifactID: artifact.id, title: title) }
        }
    }

    private func title(ofArtifact id: String) -> String {
        vm.artifacts.first { $0.id == id }?.title ?? vm.canvases.canvas(id)?.name ?? vm.spaceLists.list(id)?.name
            ?? vm.libraryDecks.deck(id)?.name ?? vm.pageSpaces.space(id).map { NotebookTitle($0.name).text } ?? "this item"
    }

    // MARK: Empty

    @ViewBuilder
    private var emptyState: some View {
        VStack(spacing: 12) {
            if !query.isEmpty {
                emptyLine(systemImage: "magnifyingglass", "No results for “\(query)”")
            } else if effectiveScope != .all || effectiveNotebookFilter != .all {
                emptyLine(systemImage: "line.3.horizontal.decrease", "Nothing here")
                Button("Show Everything") {
                    scope = .all
                    notebookFilter = .all
                }
                .buttonStyle(.link)
            } else {
                switch destination {
                case .trash:
                    emptyLine(systemImage: "trash", "Trash is empty")
                case .images:
                    emptyLine(systemImage: "photo", "No images yet")
                case .drive:
                    emptyLine(systemImage: SpaceDestination.drive.symbolName, "No Google Docs linked")
                    SpaceDarkPillButton(title: ArtifactSection.docs.linkActionTitle, systemImage: nil, image: nil) { onLink(.docs) }
                case .sites:
                    emptyLine(systemImage: SpaceDestination.sites.symbolName, "No sites yet")
                    if !vm.isActiveLibraryReadOnly {
                        SpaceDarkPillButton(title: ArtifactSection.sites.linkActionTitle, systemImage: nil, image: nil) { onLink(.sites) }
                    }
                case .animations:
                    emptyLine(systemImage: SpaceDestination.animations.symbolName, "No slides yet")
                    if !vm.isActiveLibraryReadOnly {
                        SpaceDarkPillButton(title: ArtifactSection.animations.linkActionTitle, systemImage: nil, image: nil) {
                            vm.requestAnimationChat()
                        }
                    }
                case .canvases:
                    emptyLine(systemImage: KnowledgeMap.symbolName, "No canvases yet")
                    SpaceDarkPillButton(title: "New Canvas", systemImage: nil, image: nil) { newCanvas() }
                case .team(let id):
                    emptyLine(systemImage: "person.2", "Nothing shared with \(vm.teams.first { $0.id == id }?.name ?? "this space") yet")
                case .space:
                    emptyLine(systemImage: "square.stack", "No pages yet")
                    if !vm.isActiveLibraryReadOnly {
                        SpaceDarkPillButton(title: "New Page", systemImage: nil, image: nil, action: onNewPage)
                    }
                case .chats:
                    emptyLine(systemImage: "bubble.left.and.bubble.right", "No chats yet")
                    SpaceDarkPillButton(title: "New Chat", systemImage: nil, image: nil) { newChat() }
                case .notebooks:
                    emptyLine(systemImage: NotebookGlyph.systemImage, "No notebooks yet")
                    if !vm.isActiveLibraryReadOnly {
                        SpaceDarkPillButton(title: "New Notebook", systemImage: nil, image: nil) { newNotebook() }
                    }
                case .all, .pages:
                    emptyLine(systemImage: SpaceDestination.pages.symbolName, destination == .pages ? "No pages yet" : "Nothing here yet")
                    if !vm.isActiveLibraryReadOnly {
                        SpaceDarkPillButton(title: "New Page", systemImage: nil, image: nil, action: onNewPage)
                    }
                case .slides:
                    emptyLine(systemImage: SpaceDestination.slides.symbolName, "No decks yet")
                    if vm.activeTeamID == nil {
                        SpaceDarkPillButton(title: "New Deck", systemImage: nil, image: nil) { newDeck() }
                    }
                case .list, .deck, .board, .plan:
                    EmptyView()
                }
            }
        }
    }

    private func emptyLine(systemImage: String, _ text: String) -> some View {
        SpaceEmptyLine(systemImage: systemImage, text: text)
    }
}


// MARK: - Concept review

extension ConceptCardRef {
    init(_ artifact: ArtifactRecord) {
        self.init(
            id: artifact.id,
            title: artifact.title,
            sourceIDs: artifact.sourceIDs,
            createdAt: artifact.createdAt,
            updatedAt: artifact.updatedAt
        )
    }
}

extension ConceptReview {
    /// The concept cards the learner has, as the order and the source filter
    /// read them: hidden and trashed ones and a team's drafts left out.
    static func refs(in artifacts: [ArtifactRecord]) -> [ConceptCardRef] {
        artifacts
            .filter { $0.isAnimation && !$0.isHidden && !$0.isArchived && !TeamContentIdentity.isDraftArtifactID($0.id) }
            .map(ConceptCardRef.init)
    }

    /// Every card, as Concepts lists them: a source's cards together and in
    /// the order they explain it, the source explained last first.
    static func cards(in artifacts: [ArtifactRecord], chosen: ConceptOrder.Chosen = [:]) -> [Card] {
        ConceptOrder.listing(refs(in: artifacts), chosen: chosen)
            .map { Card(id: $0.id, title: $0.title.isEmpty ? ArtifactKind.animation.label : $0.title) }
    }
}

private extension String {
    /// A source's name as a filter pill shows it: cut to what fits beside
    /// the other pills, the whole name in the pill's help.
    var truncatedForPill: String {
        count > 44 ? String(prefix(42)).trimmingCharacters(in: .whitespaces) + "\u{2026}" : self
    }
}

/// The review sheet. One by One shows each card's picture with Previous and
/// Next. Picture It First shows only the title; the learner sees the picture
/// in their head, then Show reveals it and they say whether they had it.
struct ConceptReviewSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(StudioViewModel.self) private var vm
    let review: ConceptReview

    @State private var index = 0
    @State private var queue: [ConceptReview.Card] = []
    @State private var revealed = false
    @State private var held = 0
    /// The card in view is a page with its own cards, which the arrow keys go through.
    @State private var isDeck = false

    private var current: ConceptReview.Card? {
        review.mode == .recall ? queue.first : (review.cards.indices.contains(index) ? review.cards[index] : nil)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(review.mode == .look ? "Slides" : ConceptReview.title(review.mode))
                    .font(.headline)
                // The source whose cards these are, when they are one's.
                if let heading = review.heading {
                    Text(heading)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
                Spacer()
                // A change to the card in view, asked for without leaving
                // the pass.
                if let card = current {
                    ConceptRequestButton(cardID: card.id)
                }
                Text(progress)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                Button("Done") { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            Divider()
            if let card = current {
                cardView(card)
            } else {
                finished
            }
        }
        .frame(minWidth: 760, idealWidth: 960, minHeight: 560, idealHeight: 720)
        .onAppear { queue = review.cards }
        .task(id: current?.id) {
            guard let id = current?.id else { return }
            isDeck = false
            let found = await ConceptDeck.isDeck(in: LocalSiteSchemeHandler.siteDirectory(
                artifactID: id, contentRoot: URL(fileURLWithPath: StorageService.libraryRootPath, isDirectory: true)
            ))
            if !Task.isCancelled { isDeck = found }
        }
    }

    private var progress: String {
        switch review.mode {
        case .look, .quiz: return "\(min(index + 1, review.cards.count)) of \(review.cards.count)"
        case .recall: return "\(held) of \(review.cards.count) pictured"
        }
    }

    @ViewBuilder
    private func cardView(_ card: ConceptReview.Card) -> some View {
        switch review.mode {
        case .look, .quiz:
            VStack(spacing: 0) {
                if review.mode == .quiz {
                    // Each part's grade schedules that part (`SiteRecallState`).
                    WalkthroughHostedAnimationWebView(
                        url: LocalSiteServing.quizURL(LinkedPage.localSiteURL(artifactID: card.id)),
                        restrictsNetwork: true,
                        onRecall: { page, figure, grade in
                            vm.recordSiteRecall(artifactID: card.id, page: page, figureID: figure, grade: grade)
                        }
                    )
                    .id(card.id)
                } else {
                    WalkthroughHostedAnimationWebView(url: LinkedPage.localSiteURL(artifactID: card.id), restrictsNetwork: true)
                        .id(card.id)
                    // What the picture shows, in words. A quiz leaves it
                    // out: it would answer the covered parts.
                    ConceptPointLine(artifactID: card.id)
                        .id(card.id)
                }
                Divider()
                HStack {
                    Button("Previous") { index -= 1 }
                        .keyboardShortcut(isDeck ? nil : KeyboardShortcut(.leftArrow, modifiers: []))
                        .disabled(index == 0)
                    Spacer()
                    Text(card.title).lineLimit(1).foregroundStyle(.secondary)
                    Spacer()
                    Button(index + 1 < review.cards.count ? "Next" : "Finish") {
                        if index + 1 < review.cards.count { index += 1 } else { dismiss() }
                    }
                    .keyboardShortcut(isDeck ? nil : KeyboardShortcut(.rightArrow, modifiers: []))
                }
                .padding(12)
            }
        case .recall:
            if revealed {
                VStack(spacing: 0) {
                    WalkthroughHostedAnimationWebView(url: LinkedPage.localSiteURL(artifactID: card.id), restrictsNetwork: true)
                        .id(card.id)
                    ConceptPointLine(artifactID: card.id)
                        .id(card.id)
                    Divider()
                    HStack {
                        Text(card.title).lineLimit(1).foregroundStyle(.secondary)
                        Spacer()
                        Button("Not Yet") { grade(holdsIt: false) }
                            .keyboardShortcut("1", modifiers: [])
                        Button("Had It") { grade(holdsIt: true) }
                            .keyboardShortcut("2", modifiers: [])
                            .buttonStyle(.borderedProminent)
                    }
                    .padding(12)
                }
            } else {
                VStack(spacing: 18) {
                    Spacer()
                    Text(card.title)
                        .font(.system(size: 28, weight: .semibold))
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 48)
                    Text("Picture it, then show it.")
                        .foregroundStyle(.secondary)
                    Button("Show") { revealed = true }
                        .keyboardShortcut(.space, modifiers: [])
                        .controlSize(.large)
                        .buttonStyle(.borderedProminent)
                    Spacer()
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    private func grade(holdsIt: Bool) {
        if holdsIt { held += 1 }
        queue = ConceptReview.queue(after: queue, holdsIt: holdsIt)
        revealed = false
    }

    private var finished: some View {
        VStack(spacing: 12) {
            Spacer()
            Text(review.cards.isEmpty ? "No cards yet." : "All \(review.cards.count) pictured.")
                .font(.title3.weight(.semibold))
            Button("Done") { dismiss() }
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

#endif
