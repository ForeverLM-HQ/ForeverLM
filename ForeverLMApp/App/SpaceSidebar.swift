#if os(macOS)
import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// The courses, listed first in the Space's sidebar (product owner, 2026-10-09:
/// "also courses under spaces then"). The Courses list is a pane of its own
/// (`.courses`) that draws this sidebar beside it, as a canvas does, so the
/// Space is the one home. The notebooks have no row: the Space's All lists
/// them. A hub
/// is never a `SpaceDestination`: the Space's lists do not browse it, and
/// the window's `spaceDestinationKey` never holds one.
enum SpaceHub: String, CaseIterable, Identifiable, Sendable {
    case courses

    var id: String { rawValue }

    var title: String {
        switch self {
        case .courses: return "Courses"
        }
    }

    var symbolName: String {
        switch self {
        case .courses: return "graduationcap"
        }
    }

    /// The tab a click shows (`showSpaceTab`).
    var tab: SpaceTab {
        switch self {
        case .courses: return .courses
        }
    }
}

/// One place in the Space sidebar (docs/docs-design.md, "The Space").
///
/// The product owner, 2026-10-06, showing ChatGPT's Space: "maybe just copy this spaces
/// design entirely from chatgpt; it looks good". The sidebar is ChatGPT's —
/// New page, then All, Pages, Sites, Images, Google Drive, the Recents, the
/// Spaces and Trash at the foot. There is no Ideas row beside the
/// pictures (product owner, 2026-10-10: "goals can perhaps just be
/// visible via chat; same with ideas perhaps"): the chat lists and jots them
/// (`list_ideas`, `create_idea`), and a list of ideas the learner keeps is a
/// Space item (`.list`). A window that remembered a place that is gone opens on All.
enum SpaceDestination: Hashable, Sendable {
    case all
    /// The learner's notebooks, and only those: the row that links them
    /// from the sidebar (product owner,
    /// 2026-10-10: "notebooks have to be linked here").
    case notebooks
    /// The learner's own Board: To do, In progress and Done as columns of
    /// cards, and a Today view of the day's plan (docs-site/board.md). Its
    /// cards are tasks of one Notebook (`TeamContentIdentity.personalBoardNotebookID`).
    case board
    /// The learner's quarter plans, each a Page made from its template on
    /// first open (`PlanQuarter`), as Cal Newport plans a season; the week
    /// and the day are the Calendar, which `/plan` fills (docs-site/plan.md).
    case plan
    /// Every chat, in a notebook or in none: Home's list (`HomePane`), which
    /// the Space draws with this view. It is no place of the Space (product owner,
    /// 2026-10-16: "so maybe chats shouldn't be under spaces"): the Home place
    /// holds it, so no sidebar row, shortcut or stored window place names it.
    case chats
    case pages
    /// The learner's decks of slides (`LibraryDecks`): a book's slides as one
    /// item, in order and nested (product owner, 2026-12-30: "slides should
    /// also be in spaces as a standalone thing").
    case slides
    case sites
    /// Every animation (`ArtifactKind.animation`), the moving explanations a
    /// chat or an assistant drew from sources and saved with save_animation
    /// (docs/animations-design.md). A place of its own (product owner,
    /// 2026-11-08: "make sure they do have their own space"); each opens
    /// in the Animations pane.
    case animations
    /// The learner's canvases (`KnowledgeMapCanvas`): a beta place, listed
    /// only where the Canvas shows (`BetaFeatures`) and in My Library.
    case canvases
    case images
    case drive
    case trash
    /// What one team holds or was given, a team being a space in the sync
    /// design (AGENTS.md, Teams): a shared space.
    case team(String)
    /// One of the learner's own spaces of pages (`PageSpaces`), by its id.
    case space(String)
    /// One of the learner's lists of goals or ideas (`SpaceLists`), shown as
    /// its page: what it holds.
    case list(String)
    /// One deck of slides, shown as its page: its slides, one large.
    case deck(String)

    /// The places listed under New page, in the sidebar's order.
    static let places: [SpaceDestination] = [.all, .notebooks, .board, .plan, .pages, .slides, .sites, .canvases, .images, .drive]

    /// The places the sidebar keeps under More, folded by default: the ones
    /// visited now and then. Claude's sidebar leads with four rows and
    /// ChatGPT's folds the rest under More; eleven rows above Recents made the
    /// Space read as busy (product owner, 2026-12-09: "That sidebar and stuff
    /// makes it feel way too busy"). Notebooks, Plan, Board and Pages stay
    /// out, and Trash joins these rather than standing alone at the foot.
    /// Slides stays out too: the concept cards, the first, visual pass over what
    /// comes in (product owner, 2026-12-18), are in its decks.
    static let sidebarMorePlaces: [SpaceDestination] = [.sites, .canvases, .images, .drive, .trash]

    /// The places this Mac lists: Canvases only where canvases are listed
    /// (`StudioViewModel.listsCanvases`).
    static func places(listsCanvases: Bool) -> [SpaceDestination] {
        listsCanvases ? places : places.filter { $0 != .canvases }
    }

    /// The rows the sidebar draws: the places without All. All is still the
    /// Space's landing list and its search, and the list header's place menu
    /// names it, but it is no row (product owner, 2026-10-09: "i don't want all
    /// here").
    static func sidebarPlaces(listsCanvases: Bool) -> [SpaceDestination] {
        places(listsCanvases: listsCanvases).filter { $0 != .all }
    }

    init(key: String) {
        switch key {
        case "notebooks": self = .notebooks
        case "board": self = .board
        case "plan": self = .plan
        case "pages": self = .pages
        case "slides": self = .slides
        case "sites": self = .sites
        case "animations": self = .animations
        case "canvases": self = .canvases
        case "images": self = .images
        case "drive": self = .drive
        case "trash": self = .trash
        default:
            if key.hasPrefix(Self.teamPrefix), key.count > Self.teamPrefix.count {
                self = .team(String(key.dropFirst(Self.teamPrefix.count)))
            } else if key.hasPrefix(Self.spacePrefix), key.count > Self.spacePrefix.count {
                self = .space(String(key.dropFirst(Self.spacePrefix.count)))
            } else if key.hasPrefix(Self.listPrefix), key.count > Self.listPrefix.count {
                self = .list(String(key.dropFirst(Self.listPrefix.count)))
            } else if key.hasPrefix(Self.deckPrefix), key.count > Self.deckPrefix.count {
                self = .deck(String(key.dropFirst(Self.deckPrefix.count)))
            } else {
                self = .all
            }
        }
    }

    /// How the window remembers the place (`StudioWindowState.spaceDestinationKey`).
    var key: String {
        switch self {
        case .all: return "all"
        case .notebooks: return "notebooks"
        case .board: return "board"
        case .plan: return "plan"
        case .chats: return "chats"
        case .pages: return "pages"
        case .slides: return "slides"
        case .sites: return "sites"
        case .animations: return "animations"
        case .canvases: return "canvases"
        case .images: return "images"
        case .drive: return "drive"
        case .trash: return "trash"
        case .team(let id): return Self.teamPrefix + id
        case .space(let id): return Self.spacePrefix + id
        case .list(let id): return Self.listPrefix + id
        case .deck(let id): return Self.deckPrefix + id
        }
    }

    private static let teamPrefix = "team:"
    private static let spacePrefix = "space:"
    private static let listPrefix = "list:"
    private static let deckPrefix = "deck:"

    /// The deck this place shows, nil for every other place.
    var deckID: String? {
        if case .deck(let id) = self { return id }
        return nil
    }

    /// The list this place shows, nil for every other place.
    var spaceListID: String? {
        if case .list(let id) = self { return id }
        return nil
    }

    /// The space of pages this place is, nil for every other place.
    var pageSpaceID: String? {
        if case .space(let id) = self { return id }
        return nil
    }

    /// The place's name; a team's and a space's are their own, which the
    /// caller looks up.
    var title: String {
        switch self {
        case .all: return "All"
        case .notebooks: return "Notebooks"
        case .board: return "Board"
        case .plan: return "Plan"
        case .chats: return "Home"
        case .pages: return "Pages"
        case .slides: return "Slides"
        case .sites: return "Sites"
        case .animations: return "Slides"
        case .canvases: return "Canvases"
        case .images: return "Images"
        case .drive: return "Google Drive"
        case .trash: return "Trash"
        case .team, .space: return "Space"
        case .list: return "List"
        case .deck: return "Slides"
        }
    }

    var symbolName: String {
        switch self {
        case .all: return "rectangle.stack"
        case .notebooks: return NotebookGlyph.systemImage
        case .board: return "rectangle.split.3x1"
        case .plan: return "target"
        case .chats: return "house"
        case .pages: return "doc.text"
        case .slides, .deck: return Slide.symbolName
        case .sites: return "globe"
        case .animations: return ArtifactKind.animation.symbolName
        case .canvases: return KnowledgeMap.symbolName
        case .images: return "photo"
        case .drive: return "externaldrive"
        case .trash: return "trash"
        case .team: return "person.2"
        case .space: return "square.stack"
        case .list: return "checklist"
        }
    }

    /// The green tag after the place's name in the sidebar: Beta on Canvases
    /// (product owner, 2026-10-10: "add a green 'beta' button to show that it's
    /// still in beta"), on Pages (product owner, 2026-11-18: "don't work all
    /// these things as beta, just canvases and probably pages") and on Sites
    /// (2026-11-18: "sites also beta"); nil for every other row.
    var badge: String? {
        switch self {
        case .canvases, .pages, .sites: return "Beta"
        default: return nil
        }
    }

    /// What the badge means, shown when the pointer rests on it (product
    /// owner, 2026-10-12: "we are actively developing the canvases feature
    /// to make it look and feel nice"); nil where there is no badge.
    var badgeNote: String? {
        switch self {
        case .canvases: return "We're actively developing Canvases to make them look and feel right."
        case .pages: return "We're actively developing Pages to make them look and feel right."
        case .sites: return "We're actively developing Sites to make them look and feel right."
        default: return nil
        }
    }

    /// The Pages home's kind a place opens in a pane of its own, for the
    /// row's drag to an edge and its Open Beside; nil for a place with no
    /// pane of its own.
    var openableKind: ArtifactsHomeKind? {
        switch self {
        case .pages: return .docs
        case .sites: return .sites
        default: return nil
        }
    }

    /// The place a record is listed under, for the sidebar's highlight while
    /// the record is open beside it.
    static func listing(_ artifact: ArtifactRecord) -> SpaceDestination {
        if artifact.isArchived { return .trash }
        if artifact.linkedKind == .googleDoc { return .drive }
        switch artifact.section {
        case .sites: return .sites
        case .animations: return .slides
        default: return .pages
        }
    }

    /// The place a canvas is listed under: Trash while it is there, else
    /// Canvases, or the window's own space while the canvas is in it.
    static func listing(_ canvas: KnowledgeMapCanvas, within place: SpaceDestination?, spaces: PageSpaces) -> SpaceDestination {
        if canvas.isTrashed { return .trash }
        if let spaceID = place?.pageSpaceID, spaces.spaceID(ofPage: canvas.id) == spaceID { return place ?? .canvases }
        return .canvases
    }

    /// The same, but the window's own space while the record is in it: a page
    /// opened from a space keeps its space lit, and New page files beside it.
    static func listing(_ artifact: ArtifactRecord, within place: SpaceDestination, spaces: PageSpaces) -> SpaceDestination {
        if let spaceID = place.pageSpaceID, !artifact.isArchived, spaces.spaceID(ofPage: artifact.id) == spaceID {
            return place
        }
        return listing(artifact)
    }
}

/// The sidebar's measures and colours, shared by the Space home and the page
/// pane so the two read as one surface when a page opens from a list.
enum SpaceSidebarMetrics {
    static let width: CGFloat = 244
    /// The sidebar's top line — the Space's name, the bell, the search — as
    /// its first row.
    static let headerHeight: CGFloat = 44
    static let rowHeight: CGFloat = 28
    static let rowCornerRadius: CGFloat = 8
    /// How many Recents the sidebar shows.
    static let recentsShown = 8
    /// The pane width under which the sidebar steps aside for the content.
    static let minimumPaneWidth: CGFloat = 600

    /// ChatGPT's sidebar is a step off the page: #F9F9F9 beside white.
    static let background = Color.primary.opacity(0.028)
    /// Codex's selected row, measured off its window: #EDEDED
    /// on #FAFAFA, a 5% step; a hover is under half of it, so it never reads
    /// as a second selection (`StudioDesign.selectionFill`).
    static let selectedFill = Color.primary.opacity(0.05)
    static let hoverFill = Color.primary.opacity(0.02)
}

/// The sidebar's top line, its first row: the Space's name and the search,
/// as ChatGPT draws them; the Space has no bell; the strip's is the one
/// inbox. It sits under the window's chrome, not on
/// it, as Codex's sidebar title does, so the band over the sidebar holds only
/// the traffic lights, ‹ › and the sidebar toggle in every state (product
/// owner, 2026-10-12: "make sure the top left looks clean at all times"). It
/// has no hide control: the window's sidebar toggle, by the traffic lights,
/// folds this sidebar with the rail; the sidebar stands only in the pane
/// under that toggle (`StudioWindowState.allowsSpaceSidebar`).
struct SpaceSidebarHeader: View {
    @Environment(StudioViewModel.self) private var vm
    let onSearch: () -> Void

    /// The Space's name, or a team's, on every place alike. It once hid under
    /// a tab titled "Space", but a Space tab names its place (Board, Plan), so
    /// the line came and went between places (product owner, 2026-11-21:
    /// "for some things i see Space in the top left but others no; make that
    /// consistent").
    private var name: String {
        vm.activeTeamID == nil ? "Space" : vm.activeLibraryTitle
    }

    var body: some View {
        HStack(spacing: 2) {
            Text(name)
                .zoomedSystemFont(size: 15, weight: .semibold)
                .lineLimit(1)
                .truncationMode(.tail)
                .textSelection(.disabled)
            Spacer(minLength: 4)
            SpaceHeaderIconButton(systemImage: "magnifyingglass", help: "Search the Space", action: onSearch)
                .accessibilityIdentifier("space.sidebar.search")
        }
        // In line with the rows' glyphs: the list's 8 and a row's own 8.
        .padding(.leading, 16)
        .padding(.trailing, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(Rectangle())
    }
}

/// What the chrome line holds over the Space sidebar: nothing but the
/// window's own controls, which the window draws over the leading pane — the
/// traffic lights, ‹ › and the sidebar toggle — the one pane a sidebar
/// stands in (`StudioWindowState.allowsSpaceSidebar`). With no band (full
/// screen) the line is in flow above the sidebar and takes its tone, back
/// under the leading inset too, so the sidebar is one column from the card's
/// top edge, as Codex's is (product owner, 2026-10-12: "this top left still
/// looks a bit bad with colors").
struct SpaceSidebarChromeSpace: View {
    @Environment(\.studioTitlebarBandHeight) private var titlebarBandHeight
    @Environment(\.studioCenterPaneHeaderLeadingInset) private var headerLeadingInset

    var body: some View {
        Color.clear
            .frame(width: max(0, SpaceSidebarMetrics.width - headerLeadingInset))
            .frame(maxHeight: .infinity)
            .background {
                if titlebarBandHeight == nil {
                    SpaceSidebarMetrics.background
                        .padding(.leading, -headerLeadingInset)
                }
            }
            .accessibilityHidden(true)
    }
}

/// The start of a Space pane's chrome line: over a shown sidebar, its space
/// and its divider; otherwise nothing. The sidebar stands only in the
/// window's leading pane, where the window's own toggle folds it, so no pane
/// draws a toggle of its own (product owner, 2026-12-09: "1 sidebar max").
struct SpaceSidebarChromeLead: View {
    /// Whether the sidebar is on screen beside the pane's content.
    let showsSidebar: Bool

    var body: some View {
        if showsSidebar {
            SpaceSidebarChromeSpace()
            // The sidebar's divider, on the chrome line, as Codex draws the
            // one between its sidebar and the thread.
            StudioChromeLineDivider()
        }
    }
}

/// A quiet glyph button for the sidebar's top line.
struct SpaceHeaderIconButton: View {
    let systemImage: String
    let help: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .zoomedSystemFont(size: 12.5, weight: .medium)
                .foregroundStyle(.secondary)
                .frame(width: 26, height: 26)
                .contentShape(Rectangle())
        }
        .buttonStyle(.hoverWash(cornerRadius: 7, inset: 0, opacity: 0.09))
        .help(help)
        .accessibilityLabel(help)
    }
}

/// The sidebar: New page, the places, Recents, Spaces, and Trash at the foot.
/// Drawn by the Space home and by the page pane beside an open page, with the
/// same width, rows and colour, so opening a page from a list changes only
/// what is beside the sidebar.
struct SpaceSidebar: View {
    @Environment(StudioViewModel.self) private var vm
    /// The window the sidebar is in, where New Canvas opens what it makes.
    @Environment(StudioWindowState.self) private var windowState: StudioWindowState?
    /// The place highlighted: the list on screen, or where the open page is
    /// listed. Nil highlights none.
    let selection: SpaceDestination?
    /// The record or canvas open beside the sidebar, whose Pinned or Recents
    /// row is highlighted.
    let openArtifactID: String?
    /// The courses, lit while their list is beside the sidebar; nil in every
    /// other pane, where a place or a page is lit.
    var hub: SpaceHub? = nil
    let onSelect: (SpaceDestination) -> Void
    let onOpenRecent: (SpaceRecents.Item) -> Void
    let onNewPage: () -> Void
    let onLink: (ArtifactSection) -> Void
    let onNewSpace: () -> Void
    /// The search glyph on the sidebar's top line (`SpaceSidebarHeader`):
    /// with it the sidebar draws that line as its own first row, under the
    /// window's chrome, as Codex's sidebar does (product owner, 2026-10-12:
    /// "make sure the top left looks clean at all times"). Nil for a sidebar
    /// drawn without its line.
    var onSearch: (() -> Void)? = nil
    /// The space whose Rename… is asking.
    @State private var renamingSpace: PageSpace?
    @State private var spaceNameDraft = ""
    /// The space row a dragged page is over.
    @State private var dropTargetSpaceID: String?
    /// The Pinned row a dragged pin is over, and the pin dragged.
    @State private var pinDropTargetID: String?
    @State private var pinDraggedID: String?
    /// The page whose Rename… is asking, from a Pinned or Recents row.
    @State private var renamingPage: ArtifactRecord?
    @State private var pageNameDraft = ""
    /// The canvas whose Rename… is asking, from a Pinned or Recents row.
    @State private var renamingCanvas: KnowledgeMapCanvas?
    /// The list whose Rename… is asking, from a Pinned or Recents row.
    @State private var renamingList: SpaceList?
    /// The deck whose Rename… is asking, from a Pinned or Recents row.
    @State private var renamingDeck: LibraryDeck?
    /// Recents folds under its header, as ChatGPT's does. This Mac's own
    /// arrangement, like the list it folds.
    @WindowStorage(Prefs.Space.sidebarRecentsFolded) private var recentsFolded
    /// Whether More shows the places it folds (`sidebarMorePlaces`). This
    /// Mac's own arrangement, like Recents' fold.
    @WindowStorage(Prefs.Space.sidebarMoreOpen) private var moreOpen

    private var recents: SpaceRecents { SpaceRecents.shared }

    var body: some View {
        VStack(spacing: 0) {
            if let onSearch {
                SpaceSidebarHeader(onSearch: onSearch)
                    .frame(height: SpaceSidebarMetrics.headerHeight)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 1) {
                    newPageRow
                        .padding(.bottom, 10)
                    // Notebooks lead, the place the learner works in; then
                    // the few places visited daily, and More for the rest.
                    ForEach(primaryPlaces, id: \.self) { place in
                        placeRow(place)
                    }
                    moreSection
                    pinnedSection
                    recentsSection
                    spacesSection
                }
                .padding(.horizontal, 8)
                .padding(.top, 4)
                .padding(.bottom, 12)
            }
            .scrollIndicators(.automatic)
        }
        .frame(maxHeight: .infinity)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Space")
        .canvasRenameAlert($renamingCanvas)
        .spaceListRenameAlert($renamingList)
        .libraryDeckRenameAlert($renamingDeck)
        .alert(
            "Rename Page",
            isPresented: Binding(
                get: { renamingPage != nil },
                set: { if !$0 { renamingPage = nil } }
            ),
            presenting: renamingPage
        ) { page in
            TextField("Name", text: $pageNameDraft)
            Button("Cancel", role: .cancel) {}
            Button("Rename") {
                let title = pageNameDraft.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !title.isEmpty, title != page.title else { return }
                Task { await vm.updateArtifact(artifactID: page.id, title: title) }
            }
            .disabled(pageNameDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
        .alert(
            "Rename Space",
            isPresented: Binding(
                get: { renamingSpace != nil },
                set: { if !$0 { renamingSpace = nil } }
            ),
            presenting: renamingSpace
        ) { space in
            TextField("Name", text: $spaceNameDraft)
            Button("Cancel", role: .cancel) {}
            Button("Rename") { vm.renamePageSpace(space.id, to: spaceNameDraft) }
                .disabled(PageSpaces.cleanedName(spaceNameDraft) == nil)
        }
    }

    // MARK: Rows

    /// New leads the sidebar, ChatGPT's first row made a page's: New Page,
    /// with the ⋯ of every other thing the Space makes. A chat is not made
    /// here (product owner, 2026-10-16: "new chat should not live under
    /// spaces"): Home's + and its sidebar's New chat start one, and the Space has no New
    /// chat row. ⇧⌘N makes a page in the space on screen; elsewhere it is
    /// File › New Page.
    private var newPageRow: some View {
        SpaceSidebarRow(
            title: "New Page",
            isSelected: false,
            accessibilityIdentifier: "space.sidebar.newPage",
            action: onNewPage
        ) {
            Image(systemName: "doc.badge.plus")
                .zoomedSystemFont(size: 13, weight: .regular)
        } trailing: {
            Menu {
                newMenuItems
            } label: {
                Image(systemName: "ellipsis")
                    .zoomedSystemFont(size: 11, weight: .semibold)
                    .foregroundStyle(.secondary)
                    .frame(width: 22, height: 20)
                    .contentShape(Rectangle())
            }
            .menuStyle(.button)
            .menuIndicator(.hidden)
            .buttonStyle(.hoverWash(cornerRadius: 6, inset: 0, opacity: 0.10))
            .fixedSize()
            .help("More ways to add")
            .accessibilityLabel("More ways to add")
        }
        // The ⋯ shows under a pointer; a tap or a right-click has its menu.
        .contextMenu { newMenuItems }
        // The shortcut the Pages home's New Page button carried.
        .background {
            Button("New Page", action: onNewPage)
                .keyboardShortcut("n", modifiers: [.command, .shift])
                .opacity(0)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }

    /// Everything the Space makes: New Page's ⋯ and right-click.
    @ViewBuilder
    private var newMenuItems: some View {
        Button("New Page", systemImage: "doc.badge.plus", action: onNewPage)
        // Codex's Create image and Start from template.
        Button("New Image", systemImage: "photo") {
            vm.requestImageChat(in: windowState)
        }
        Menu {
            ForEach(SpacePageTemplate.all) { template in
                Button(template.title, systemImage: template.systemImage) {
                    Task { await vm.createPage(from: template, inPageSpace: selection?.pageSpaceID, in: windowState) }
                }
            }
        } label: {
            Label("New Page from Template", systemImage: "doc.on.doc")
        }
        .disabled(vm.isActiveLibraryReadOnly)
        Button("New Notebook", systemImage: NotebookGlyph.systemImage) {
            vm.makeAndOpenNotebook(in: windowState)
        }
        .disabled(vm.isActiveLibraryReadOnly)
        Button(ArtifactSection.docs.linkActionTitle, systemImage: "link.badge.plus") { onLink(.docs) }
        Button(ArtifactSection.sites.linkActionTitle, systemImage: "link.badge.plus") { onLink(.sites) }
        // A walkthrough or explainer built in Claude or Codex, kept
        // as files: the whole folder becomes a Site.
        Button("Add Site from Folder…", systemImage: "folder.badge.plus") {
            Task { await vm.addSiteFromFolder(inPageSpace: selection?.pageSpaceID, in: windowState) }
        }
        .disabled(vm.isActiveLibraryReadOnly)
        if vm.listsCanvases {
            Button("New Canvas", systemImage: KnowledgeMap.symbolName) {
                vm.makeAndOpenCanvas(inPageSpace: selection?.pageSpaceID, in: windowState)
            }
        }
        if vm.activeTeamID == nil {
            Button("New Slide Deck", systemImage: Slide.symbolName) {
                vm.makeAndOpenDeck(inPageSpace: selection?.pageSpaceID, in: windowState)
            }
            Divider()
            Button("New Space…", systemImage: "square.stack", action: onNewSpace)
        }
    }

    // MARK: Places

    /// The places always listed, in order.
    private var primaryPlaces: [SpaceDestination] {
        let folded = Set(SpaceDestination.sidebarMorePlaces)
        return SpaceDestination.sidebarPlaces(listsCanvases: vm.listsCanvases).filter { !folded.contains($0) }
    }

    /// The places under More, as this Mac lists them.
    private var morePlaces: [SpaceDestination] {
        let listed = Set(SpaceDestination.sidebarPlaces(listsCanvases: vm.listsCanvases))
        return SpaceDestination.sidebarMorePlaces.filter { listed.contains($0) || $0 == .trash }
    }

    /// More, ChatGPT's: one quiet row that opens the places visited now and
    /// then — Courses and the rarer places, Trash last. Folded, the place on
    /// screen still shows under it, so the lit row never hides.
    @ViewBuilder
    private var moreSection: some View {
        let litHub = hub != nil
        let litPlace = morePlaces.first { $0 == selection }
        SpaceSidebarRow(
            title: moreOpen ? "Less" : "More",
            isSelected: false,
            accessibilityIdentifier: "space.sidebar.more",
            action: { withAnimation(.easeInOut(duration: 0.18)) { moreOpen.toggle() } }
        ) {
            Image(systemName: moreOpen ? "chevron.up" : "ellipsis")
                .zoomedSystemFont(size: 12, weight: .medium)
                .foregroundStyle(.secondary)
        } trailing: {
            EmptyView()
        }
        if moreOpen {
            ForEach(SpaceHub.allCases) { hub in
                hubRow(hub)
            }
            ForEach(morePlaces, id: \.self) { place in
                placeRow(place)
            }
        } else {
            if litHub {
                ForEach(SpaceHub.allCases.filter { $0 == hub }) { hub in
                    hubRow(hub)
                }
            }
            if let litPlace {
                placeRow(litPlace)
            }
        }
    }

    /// Courses: a click shows that pane in this window, the sidebar staying
    /// where it is.
    private func hubRow(_ target: SpaceHub) -> some View {
        SpaceSidebarRow(
            title: target.title,
            isSelected: hub == target,
            accessibilityIdentifier: "space.sidebar.hub.\(target.rawValue)",
            action: {
                guard hub != target else { return }
                vm.showSpaceTab(target.tab, in: windowState ?? vm.activeWindowState)
            }
        ) {
            Image(systemName: target.symbolName)
                .zoomedSystemFont(size: 13, weight: .regular)
        } trailing: {
            EmptyView()
        }
        // To an edge of the center it opens beside; onto the icon strip it
        // is kept there.
        .onDrag {
            let shortcut = StudioRailShortcut(hub: target)
            shortcut.beginDrag()
            return shortcut.dragProvider()
        }
        .contextMenu {
            OtherWindowMenuItem(.courses)
        }
    }

    /// Whether the deck on screen has no row of its own to light: then Slides,
    /// where it is listed, is lit.
    private var isDeckLitUnderSlides: Bool {
        guard let id = selection?.deckID else { return false }
        return !vm.pagePins.orderedPageIDs.contains(id) && !shownRecents.contains { $0.deck?.id == id }
    }

    @ViewBuilder
    private func placeRow(_ place: SpaceDestination) -> some View {
        let row = SpaceSidebarRow(
            title: place.title,
            isSelected: selection == place || (place == .slides && (isDeckLitUnderSlides || selection == .animations)),
            accessibilityIdentifier: "space.sidebar.\(place.key)",
            badge: place.badge,
            badgeNote: place.badgeNote,
            action: { onSelect(place) }
        ) {
            placeIcon(place)
        } trailing: {
            EmptyView()
        }
        if let shortcut = StudioRailShortcut(key: place.key) {
            // Dragged onto the icon strip, the place is kept there, its
            // glyph alone. Pages and Sites each open in a pane of their own
            // as well: dragged to an edge of the center, or from the
            // right-click.
            let draggable = row.onDrag {
                shortcut.beginDrag()
                return shortcut.dragProvider()
            }
            if let kind = place.openableKind {
                draggable.contextMenu {
                    Button("Open \(kind.title) Beside", systemImage: "rectangle.split.2x1") { kind.openBeside(in: vm) }
                    OtherWindowMenuItem(kind.otherWindowDestination)
                }
            } else {
                draggable
            }
        } else {
            row
        }
    }

    @ViewBuilder
    private func placeIcon(_ place: SpaceDestination) -> some View {
        if place == .drive {
            Image("GoogleDriveIcon")
                .resizable()
                .scaledToFit()
                .frame(width: 14, height: 14)
                .accessibilityHidden(true)
        } else {
            Image(systemName: place.symbolName)
                .zoomedSystemFont(size: 13, weight: .regular)
        }
    }

    // MARK: Recents

    /// One Recents row: the opening, its name now, and the record or canvas
    /// it opens.
    struct RecentRow: Identifiable {
        let item: SpaceRecents.Item
        let title: String
        let artifact: ArtifactRecord?
        var canvas: KnowledgeMapCanvas? = nil
        var list: SpaceList? = nil
        var deck: LibraryDeck? = nil
        var id: String { "\(item.kind.rawValue):\(item.id)" }

        /// What the row opens, for a drag of it to a pane or another window.
        @MainActor func destination(vm: StudioViewModel) -> StudioWindowDestination {
            switch item.kind {
            case .artifact: return artifact?.teamID != nil && vm.activeTeamID == nil ? .teamArtifact(item.id) : .doc(item.id)
            case .image: return .image(item.id)
            case .canvas: return .canvas(item.id)
            case .list: return .spaceList(item.id)
            case .deck: return .deck(item.id)
            }
        }
    }

    /// What this Mac opened last, that the open library still holds and has
    /// not put in Trash.
    private var shownRecents: [RecentRow] {
        Self.recentRows(recents.items, vm: vm)
    }

    /// The first `limit` of `items` the open library still holds, has not
    /// put in Trash, and, in Screen record mode, lets on screen: a page as
    /// `artifacts` lists it (narrowed as it loads), a canvas or a list as the
    /// Space lists them (`listedCanvases`, `listedSpaceLists`), a picture by
    /// the date it was drawn (`ScreenRecordScope.allowsImage`). A take's
    /// Recents name only what the learner's library holds, never other canvases.
    static func recentRows(
        _ items: [SpaceRecents.Item], vm: StudioViewModel, limit: Int = SpaceSidebarMetrics.recentsShown
    ) -> [RecentRow] {
        var shown: [RecentRow] = []
        for item in items {
            guard shown.count < limit else { break }
            switch item.kind {
            case .artifact:
                guard let artifact = vm.artifacts.first(where: { $0.id == item.id }),
                      !artifact.isArchived, !artifact.isHidden,
                      !TeamContentIdentity.isDraftArtifactID(artifact.id) else { continue }
                shown.append(RecentRow(item: item, title: artifact.title, artifact: artifact))
            case .image:
                // A picture is this Mac's file; a team library holds none.
                guard vm.activeTeamID == nil,
                      vm.screenRecordScope?.allowsImage(id: item.id, createdAt: item.createdAt) ?? true else { continue }
                shown.append(RecentRow(item: item, title: item.title ?? GeneratedImageActions.untitled, artifact: nil))
            case .canvas:
                // A canvas is the learner's own: listed where canvases are.
                guard vm.listsCanvases, let canvas = vm.canvases.canvas(item.id), !canvas.isTrashed,
                      vm.isVisibleInRecordingMode(canvas) else { continue }
                shown.append(RecentRow(item: item, title: canvas.name, artifact: nil, canvas: canvas))
            case .list:
                // A list is the learner's own: listed in My Library.
                guard vm.activeTeamID == nil, let list = vm.spaceLists.list(item.id), !list.isTrashed,
                      vm.isVisibleInRecordingMode(list) else { continue }
                shown.append(RecentRow(item: item, title: list.name, artifact: nil, list: list))
            case .deck:
                guard vm.activeTeamID == nil, let deck = vm.libraryDecks.deck(item.id), !deck.isTrashed,
                      vm.isVisibleInRecordingMode(deck) else { continue }
                shown.append(RecentRow(item: item, title: deck.name, artifact: nil, deck: deck))
            }
        }
        return shown
    }

    /// One Pinned row: a page, a canvas or a list, in the pins' one order.
    enum PinnedRow: Identifiable {
        case page(ArtifactRecord)
        case canvas(KnowledgeMapCanvas)
        case list(SpaceList)
        case deck(LibraryDeck)

        var id: String {
            switch self {
            case .page(let artifact): return artifact.id
            case .canvas(let canvas): return canvas.id
            case .list(let list): return list.id
            case .deck(let deck): return deck.id
            }
        }

        /// What the row opens, for a drag of it to another pane or window.
        @MainActor func destination(vm: StudioViewModel) -> StudioWindowDestination {
            switch self {
            case .page(let artifact):
                return artifact.teamID != nil && vm.activeTeamID == nil ? .teamArtifact(artifact.id) : .doc(artifact.id)
            case .canvas(let canvas): return .canvas(canvas.id)
            case .list(let list): return .spaceList(list.id)
            case .deck(let deck): return .deck(deck.id)
            }
        }
    }

    /// The pinned pages, canvases and lists, in the order their pin rows
    /// give (`PagePins.orderedPageIDs`): the newest pin first until the
    /// learner drags one elsewhere.
    private var pinnedRows: [PinnedRow] {
        var byID: [String: PinnedRow] = [:]
        for artifact in vm.pinnedPages { byID[artifact.id] = .page(artifact) }
        for canvas in vm.pinnedCanvases { byID[canvas.id] = .canvas(canvas) }
        for list in vm.pinnedSpaceLists { byID[list.id] = .list(list) }
        for deck in vm.pinnedLibraryDecks { byID[deck.id] = .deck(deck) }
        return vm.pagePins.orderedPageIDs.compactMap { byID[$0] }
    }

    /// ChatGPT's **Pinned**: the pages, canvases and lists the learner
    /// pinned, above Recents, in one order. A row dragged onto another moves
    /// there, as Codex's pinned rows reorder by drag (`movePin`). Each row has
    /// Recents' own menu.
    @ViewBuilder
    private var pinnedSection: some View {
        let rows = pinnedRows
        if !rows.isEmpty {
            SpaceSidebarSectionHeader(title: "Pinned")
            ForEach(rows) { row in
                pinnedRow(row)
                    .onDrag {
                        pinDraggedID = row.id
                        let provider = NSItemProvider()
                        let data = Data(row.id.utf8)
                        provider.registerDataRepresentation(forTypeIdentifier: UTType.spacePin.identifier, visibility: .ownProcess) { completion in
                            completion(data, nil)
                            return nil
                        }
                        // Dropped on a pane, here or in another window, it
                        // opens there.
                        return StudioItemDragPayload.carry(row.destination(vm: vm), on: provider)
                    }
                    .overlay(alignment: pinDropEdge(onto: row.id, in: rows) == .bottom ? .bottom : .top) {
                        if pinDropTargetID == row.id {
                            Capsule()
                                .fill(Color.accentColor)
                                .frame(height: 2)
                                .padding(.horizontal, 6)
                                .allowsHitTesting(false)
                        }
                    }
                    .onDrop(of: [.spacePin], isTargeted: Binding(
                        get: { pinDropTargetID == row.id },
                        set: { isTargeted in
                            if isTargeted {
                                pinDropTargetID = row.id
                            } else if pinDropTargetID == row.id {
                                pinDropTargetID = nil
                            }
                        }
                    )) { providers in
                        dropPin(providers, onto: row.id, in: rows)
                    }
            }
        }
    }

    @ViewBuilder
    private func pinnedRow(_ row: PinnedRow) -> some View {
        switch row {
        case .page(let artifact):
            pageRow(
                artifact,
                identifier: "space.sidebar.pinned.\(artifact.id)",
                open: { onOpenRecent(SpaceRecents.Item(kind: .artifact, id: artifact.id, openedAt: Date())) }
            )
        case .canvas(let canvas):
            canvasRow(canvas, identifier: "space.sidebar.pinned.\(canvas.id)")
        case .list(let list):
            listRow(list, identifier: "space.sidebar.pinned.\(list.id)")
        case .deck(let deck):
            deckRow(deck, identifier: "space.sidebar.pinned.\(deck.id)")
        }
    }

    /// Where a pin dropped on `targetID` lands: a row dragged down lands
    /// under the row it is dropped on, one dragged up above it, so the first
    /// and the last place are both in reach. Unknown until the drag says
    /// which row it carries, so the line is drawn over the row meanwhile.
    private func pinDropEdge(onto targetID: String, in rows: [PinnedRow]) -> VerticalEdge {
        guard let dragged = pinDraggedID,
              let from = rows.firstIndex(where: { $0.id == dragged }),
              let to = rows.firstIndex(where: { $0.id == targetID }) else { return .top }
        return from < to ? .bottom : .top
    }

    private func dropPin(_ providers: [NSItemProvider], onto targetID: String, in rows: [PinnedRow]) -> Bool {
        pinDropTargetID = nil
        guard let provider = providers.first(where: { $0.hasItemConformingToTypeIdentifier(UTType.spacePin.identifier) }) else { return false }
        let order = rows.map(\.id)
        provider.loadDataRepresentation(forTypeIdentifier: UTType.spacePin.identifier) { data, _ in
            guard let data, let dragged = String(data: data, encoding: .utf8) else { return }
            Task { @MainActor in
                pinDraggedID = nil
                guard dragged != targetID,
                      let from = order.firstIndex(of: dragged),
                      let to = order.firstIndex(of: targetID) else { return }
                // Down: under the target, so above the row after it (none:
                // last). Up: above the target.
                let before: String? = from < to ? (to + 1 < order.count ? order[to + 1] : nil) : targetID
                vm.movePin(dragged, before: before)
            }
        }
        return true
    }

    /// A row for a list of goals or ideas: its glyph and name, lit while its
    /// page shows, and a list's menu under the ⋯ and on right-click
    /// (`SpaceListMenuItems`).
    private func listRow(_ list: SpaceList, identifier: String, onRemoveFromRecents: (() -> Void)? = nil) -> some View {
        SpaceSidebarRow(
            title: list.name,
            isSelected: selection == .list(list.id),
            accessibilityIdentifier: identifier,
            action: { onSelect(.list(list.id)) }
        ) {
            Image(systemName: list.kind.symbolName)
                .zoomedSystemFont(size: 13, weight: .regular)
        } trailing: {
            Menu {
                SpaceListMenuItems(list: list, onRename: { renamingList = list })
                SpaceRemoveFromRecentsItem(action: onRemoveFromRecents)
            } label: {
                Image(systemName: "ellipsis")
                    .zoomedSystemFont(size: 11, weight: .semibold)
                    .foregroundStyle(.secondary)
                    .frame(width: 22, height: 20)
                    .contentShape(Rectangle())
            }
            .menuStyle(.button)
            .menuIndicator(.hidden)
            .buttonStyle(.hoverWash(cornerRadius: 6, inset: 0, opacity: 0.10))
            .fixedSize()
            .help("List options")
            .accessibilityLabel("List options")
        }
        .contextMenu {
            SpaceListMenuItems(list: list, onRename: { renamingList = list })
            SpaceRemoveFromRecentsItem(action: onRemoveFromRecents)
        }
    }

    /// A row for a deck of slides: its glyph and name, lit while its page
    /// shows, and a deck's menu under the ⋯ and on right-click
    /// (`LibraryDeckMenuItems`).
    private func deckRow(_ deck: LibraryDeck, identifier: String, onRemoveFromRecents: (() -> Void)? = nil) -> some View {
        SpaceSidebarRow(
            title: deck.name,
            isSelected: selection == .deck(deck.id),
            accessibilityIdentifier: identifier,
            action: { onSelect(.deck(deck.id)) }
        ) {
            Image(systemName: Slide.symbolName)
                .zoomedSystemFont(size: 13, weight: .regular)
        } trailing: {
            Menu {
                LibraryDeckMenuItems(deck: deck, onRename: { renamingDeck = deck })
                SpaceRemoveFromRecentsItem(action: onRemoveFromRecents)
            } label: {
                Image(systemName: "ellipsis")
                    .zoomedSystemFont(size: 11, weight: .semibold)
                    .foregroundStyle(.secondary)
                    .frame(width: 22, height: 20)
                    .contentShape(Rectangle())
            }
            .menuStyle(.button)
            .menuIndicator(.hidden)
            .buttonStyle(.hoverWash(cornerRadius: 6, inset: 0, opacity: 0.10))
            .fixedSize()
            .help("Deck options")
            .accessibilityLabel("Deck options")
        }
        .contextMenu {
            LibraryDeckMenuItems(deck: deck, onRename: { renamingDeck = deck })
            SpaceRemoveFromRecentsItem(action: onRemoveFromRecents)
        }
    }

    /// A row for a canvas: its glyph and name, and a canvas's menu under the
    /// ⋯ and on right-click (`SpaceCanvasMenuItems`).
    private func canvasRow(_ canvas: KnowledgeMapCanvas, identifier: String, onRemoveFromRecents: (() -> Void)? = nil) -> some View {
        SpaceSidebarRow(
            title: canvas.name,
            isSelected: canvas.id == openArtifactID,
            accessibilityIdentifier: identifier,
            action: { onOpenRecent(SpaceRecents.Item(kind: .canvas, id: canvas.id, openedAt: Date())) }
        ) {
            SpaceCanvasGlyph(size: 13)
        } trailing: {
            Menu {
                SpaceCanvasMenuItems(canvas: canvas, onRename: { renamingCanvas = canvas })
                SpaceRemoveFromRecentsItem(action: onRemoveFromRecents)
            } label: {
                Image(systemName: "ellipsis")
                    .zoomedSystemFont(size: 11, weight: .semibold)
                    .foregroundStyle(.secondary)
                    .frame(width: 22, height: 20)
                    .contentShape(Rectangle())
            }
            .menuStyle(.button)
            .menuIndicator(.hidden)
            .buttonStyle(.hoverWash(cornerRadius: 6, inset: 0, opacity: 0.10))
            .fixedSize()
            .help("Canvas options")
            .accessibilityLabel("Canvas options")
        }
        .contextMenu {
            SpaceCanvasMenuItems(canvas: canvas, onRename: { renamingCanvas = canvas })
            SpaceRemoveFromRecentsItem(action: onRemoveFromRecents)
        }
    }

    /// A row for a page: its glyph and name, the ⋯ and open-in-another-window
    /// under the pointer, and the same menu on right-click (ChatGPT's page
    /// row: Rename, Pin, Delete, Share, Copy, Download as Markdown, Open in
    /// new window).
    @ViewBuilder
    private func pageRow(
        _ artifact: ArtifactRecord, identifier: String, onRemoveFromRecents: (() -> Void)? = nil, open: @escaping () -> Void
    ) -> some View {
        SpaceSidebarRow(
            title: artifact.title,
            isSelected: artifact.id == openArtifactID,
            accessibilityIdentifier: identifier,
            action: open
        ) {
            SpaceItemGlyph(artifact: artifact, size: 13)
        } trailing: {
            HStack(spacing: 0) {
                Menu {
                    SpacePageRowMenuItems(artifact: artifact, onRename: { beginRename(artifact) })
                    SpaceRemoveFromRecentsItem(action: onRemoveFromRecents)
                } label: {
                    Image(systemName: "ellipsis")
                        .zoomedSystemFont(size: 11, weight: .semibold)
                        .foregroundStyle(.secondary)
                        .frame(width: 22, height: 20)
                        .contentShape(Rectangle())
                }
                .menuStyle(.button)
                .menuIndicator(.hidden)
                .buttonStyle(.hoverWash(cornerRadius: 6, inset: 0, opacity: 0.10))
                .fixedSize()
                .help("Page options")
                .accessibilityLabel("Page options")
                OtherWindowMenuItem(artifact.teamID != nil && vm.activeTeamID == nil
                                    ? .teamArtifact(artifact.id) : .doc(artifact.id))
                    .labelStyle(.iconOnly)
                    .menuStyle(.button)
                    .menuIndicator(.hidden)
                    .buttonStyle(.hoverWash(cornerRadius: 6, inset: 0, opacity: 0.10))
                    .foregroundStyle(.secondary)
                    .frame(width: 22, height: 20)
                    .fixedSize()
                    .help("Open in new window")
            }
        }
        .contextMenu {
            SpacePageRowMenuItems(artifact: artifact, onRename: { beginRename(artifact) })
            SpaceRemoveFromRecentsItem(action: onRemoveFromRecents)
        }
    }

    private func beginRename(_ artifact: ArtifactRecord) {
        pageNameDraft = artifact.title
        renamingPage = artifact
    }

    @ViewBuilder
    private var recentsSection: some View {
        let shown = shownRecents
        if !shown.isEmpty {
            SpaceSidebarSectionHeader(title: "Recents", folded: $recentsFolded)
            if !recentsFolded {
                ForEach(shown) { entry in
                    // Every Recents row can leave Recents, as Codex's can;
                    // the thing itself stays where it is.
                    let forget = { recents.forget(entry.item.kind, id: entry.item.id) }
                    Group {
                        if let artifact = entry.artifact {
                            pageRow(
                                artifact,
                                identifier: "space.sidebar.recent.\(entry.item.id)",
                                onRemoveFromRecents: forget,
                                open: { onOpenRecent(entry.item) }
                            )
                        } else if let canvas = entry.canvas {
                            canvasRow(canvas, identifier: "space.sidebar.recent.\(entry.item.id)", onRemoveFromRecents: forget)
                        } else if let list = entry.list {
                            listRow(list, identifier: "space.sidebar.recent.\(entry.item.id)", onRemoveFromRecents: forget)
                        } else if let deck = entry.deck {
                            deckRow(deck, identifier: "space.sidebar.recent.\(entry.item.id)", onRemoveFromRecents: forget)
                        } else {
                            SpaceSidebarRow(
                                title: entry.title,
                                isSelected: false,
                                accessibilityIdentifier: "space.sidebar.recent.\(entry.item.id)",
                                action: { onOpenRecent(entry.item) }
                            ) {
                                SpaceItemGlyph(artifact: nil, isImage: entry.item.kind == .image, size: 13)
                            } trailing: {
                                EmptyView()
                            }
                            .contextMenu {
                                SpaceRemoveFromRecentsItem(action: forget)
                            }
                        }
                    }
                    .onDrag { StudioItemDragPayload.carry(entry.destination(vm: vm), on: NSItemProvider()) }
                }
            }
        }
    }

    // MARK: Spaces

    /// In My Library: the learner's spaces of pages (`PageSpaces`), each row
    /// listing its pages, then the teams, the shared spaces, each row listing
    /// what is shared with that team. In a team's library the rows switch
    /// library, My Library first. In Screen record mode only the spaces and
    /// teams holding something on screen (`orderedPageSpaces`, `shownTeams`).
    @ViewBuilder
    private var spacesSection: some View {
        if let activeTeamID = vm.activeTeamID {
            SpaceSidebarSectionHeader(title: "Spaces")
            SpaceSidebarRow(
                title: "My Library",
                isSelected: false,
                accessibilityIdentifier: "space.sidebar.myLibrary",
                action: { Task { await vm.setActiveTeam(nil) } }
            ) {
                Image(systemName: "person.crop.circle")
                    .zoomedSystemFont(size: 13, weight: .regular)
            } trailing: {
                EmptyView()
            }
            ForEach(vm.shownTeams.filter { $0.id != activeTeamID }) { team in
                SpaceSidebarRow(
                    title: team.name,
                    isSelected: false,
                    accessibilityIdentifier: "space.sidebar.team.\(team.id)",
                    action: { Task { await vm.setActiveTeam(team.id) } }
                ) {
                    SpaceTeamMark(name: team.name)
                } trailing: {
                    EmptyView()
                }
            }
        } else {
            SpaceSidebarSectionHeader(title: "Spaces") {
                Button(action: onNewSpace) {
                    Image(systemName: "plus")
                        .zoomedSystemFont(size: 10.5, weight: .semibold)
                        .foregroundStyle(.secondary)
                        .frame(width: 20, height: 18)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.hoverWash(cornerRadius: 5, inset: 0, opacity: 0.10))
                .help("New space")
                .accessibilityLabel("New space")
                .accessibilityIdentifier("space.sidebar.newSpace")
            }
            ForEach(vm.orderedPageSpaces) { space in
                pageSpaceRow(space)
            }
            ForEach(vm.shownTeams) { team in
                SpaceSidebarRow(
                    title: team.name,
                    isSelected: selection == .team(team.id),
                    accessibilityIdentifier: "space.sidebar.team.\(team.id)",
                    action: { onSelect(.team(team.id)) }
                ) {
                    SpaceTeamMark(name: team.name)
                } trailing: {
                    SpaceRowMoreMenu(help: "Space options") { teamMenuItems(team) }
                }
                .contextMenu { teamMenuItems(team) }
            }
        }
    }

    /// One of the learner's spaces: its name (a leading emoji drawn as its
    /// icon), its pages beside it when chosen, and a page dropped on it moved
    /// there, as Move to Space ▸ moves one.
    private func pageSpaceRow(_ space: PageSpace) -> some View {
        SpaceSidebarRow(
            title: NotebookTitle(space.name).text,
            isSelected: selection == .space(space.id),
            accessibilityIdentifier: "space.sidebar.space.\(space.id)",
            action: { onSelect(.space(space.id)) }
        ) {
            PageSpaceGlyph(name: space.name)
        } trailing: {
            SpaceRowMoreMenu(help: "Space options") { pageSpaceMenuItems(space) }
        }
        .overlay {
            if dropTargetSpaceID == space.id {
                RoundedRectangle(cornerRadius: SpaceSidebarMetrics.rowCornerRadius, style: .continuous)
                    .strokeBorder(Color.accentColor, lineWidth: 1.5)
                    .allowsHitTesting(false)
            }
        }
        .onDrop(of: [.studioArtifact], isTargeted: Binding(
            get: { dropTargetSpaceID == space.id },
            set: { isTargeted in
                if isTargeted {
                    dropTargetSpaceID = space.id
                } else if dropTargetSpaceID == space.id {
                    dropTargetSpaceID = nil
                }
            }
        )) { providers in
            dropPages(providers, into: space.id)
        }
        .contextMenu { pageSpaceMenuItems(space) }
    }

    /// A space's ⋯ (under the pointer, as Codex's space rows have one) and
    /// right-click. Move to Trash asks nothing, as a page's does: Trash
    /// holds the space until Restore or Delete Forever, and its pages stay in
    /// All meanwhile. A list showing the space shows All once it is in Trash
    /// (`SpaceBrowseView`); a page open beside the sidebar stays.
    @ViewBuilder
    private func pageSpaceMenuItems(_ space: PageSpace) -> some View {
        Button("Rename…", systemImage: "pencil") {
            spaceNameDraft = space.name
            renamingSpace = space
        }
        Button("Move to Trash", systemImage: "trash", role: .destructive) {
            vm.movePageSpaceToTrash(space.id)
        }
    }

    /// A team's ⋯ and right-click.
    @ViewBuilder
    private func teamMenuItems(_ team: TeamRecord) -> some View {
        Button("Invite People…", systemImage: "person.badge.plus") {
            TeamSharingService.shared.presentMembers(for: team)
        }
        Button("Open \(team.name)’s Library", systemImage: "arrow.right.circle") {
            Task { await vm.setActiveTeam(team.id) }
        }
    }

    /// A page row dropped on a space: the page moves there. Only a record a
    /// space can hold moves (`canFileInPageSpace`).
    private func dropPages(_ providers: [NSItemProvider], into spaceID: String) -> Bool {
        StudioDragVisibility.shared.endSoon()
        let pages = providers.filter { $0.hasItemConformingToTypeIdentifier(UTType.studioArtifact.identifier) }
        guard !pages.isEmpty else { return false }
        for provider in pages {
            provider.loadDataRepresentation(forTypeIdentifier: UTType.studioArtifact.identifier) { data, _ in
                guard let data,
                      let transfer = try? JSONDecoder().decode(StudioArtifactTransfer.self, from: data) else { return }
                Task { @MainActor in
                    guard let artifact = vm.artifacts.first(where: { $0.id == transfer.artifactID }),
                          vm.canFileInPageSpace(artifact) else { return }
                    vm.movePages([artifact.id], toPageSpace: spaceID)
                }
            }
        }
        return true
    }
}

/// A sidebar row as ChatGPT draws one: a 16-point monochrome glyph, the
/// name, a grey fill when chosen and a lighter one under the pointer, and a
/// trailing control that shows only under the pointer.
struct SpaceSidebarRow<Icon: View, Trailing: View>: View {
    let title: String
    let isSelected: Bool
    var accessibilityIdentifier: String? = nil
    /// A small green tag after the title, always shown (`SpaceDestination.badge`).
    var badge: String? = nil
    /// What the badge means, its tooltip and the row's.
    var badgeNote: String? = nil
    let action: () -> Void
    @ViewBuilder let icon: () -> Icon
    @ViewBuilder let trailing: () -> Trailing
    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                icon()
                    .foregroundStyle(isSelected ? Color.primary : Color.primary.opacity(0.78))
                    .frame(width: 16, height: 16)
                Text(title)
                    .zoomedSystemFont(size: 13, weight: isSelected ? .medium : .regular)
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                if let badge {
                    SpaceSidebarBadge(text: badge)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 8)
            .frame(minHeight: SpaceSidebarMetrics.rowHeight)
            .background(
                RoundedRectangle(cornerRadius: SpaceSidebarMetrics.rowCornerRadius, style: .continuous)
                    .fill(isSelected
                          ? SpaceSidebarMetrics.selectedFill
                          : (isHovering ? SpaceSidebarMetrics.hoverFill : Color.clear))
            )
            .contentShape(RoundedRectangle(cornerRadius: SpaceSidebarMetrics.rowCornerRadius, style: .continuous))
        }
        // The row paints its own hover fill (AGENTS.md, "Every button lights
        // up under the pointer": a row that washes itself takes `.plain`).
        .buttonStyle(.plain)
        .ownsRowHoverWash()
        .overlay(alignment: .trailing) {
            trailing()
                .padding(.trailing, 4)
                .opacity(isHovering ? 1 : 0)
        }
        .onHover { isHovering = $0 }
        .help(rowHelp)
        .accessibilityLabel(badge.map { "\(title), \($0)" } ?? title)
        .accessibilityHint(badgeNote ?? "")
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
        .accessibilityIdentifier(accessibilityIdentifier ?? "")
    }

    /// The row's tooltip: its name, and with a badge the badge and what it
    /// means, so the note shows wherever on the row the pointer rests.
    private var rowHelp: String {
        guard let badge else { return title }
        guard let badgeNote else { return "\(title) (\(badge))" }
        return "\(title) (\(badge)): \(badgeNote)"
    }
}

/// The green tag a sidebar row wears after its name, such as Beta on
/// Canvases: the Studio's green, its text over a pale wash, deeper in a light
/// window and lighter in a dark one so it reads in both.
private struct SpaceSidebarBadge: View {
    let text: String

    var body: some View {
        Text(text)
            .zoomedSystemFont(size: 10, weight: .semibold)
            .foregroundStyle(NotebookStudioHue.green.glyph)
            .textSelection(.disabled)
            .padding(.horizontal, 6)
            .padding(.vertical, 1.5)
            .background(Capsule(style: .continuous).fill(NotebookStudioHue.green.wash))
            .fixedSize()
            .accessibilityHidden(true)
    }
}

/// A sidebar row's ⋯, shown under the pointer (`SpaceSidebarRow` fades its
/// trailing control in), holding the row's menu.
struct SpaceRowMoreMenu<Items: View>: View {
    let help: String
    @ViewBuilder let items: () -> Items

    var body: some View {
        Menu {
            items()
        } label: {
            Image(systemName: "ellipsis")
                .zoomedSystemFont(size: 11, weight: .semibold)
                .foregroundStyle(.secondary)
                .frame(width: 22, height: 20)
                .contentShape(Rectangle())
        }
        .menuStyle(.button)
        .menuIndicator(.hidden)
        .buttonStyle(.hoverWash(cornerRadius: 6, inset: 0, opacity: 0.10))
        .fixedSize()
        .help(help)
        .accessibilityLabel(help)
    }
}

/// A section's small grey label, and a control that shows beside it.
struct SpaceSidebarSectionHeader<Trailing: View>: View {
    let title: String
    /// A header that folds its section, with ChatGPT's chevron after the
    /// name ("Recents ⌄"); nil for one that does not.
    var folded: Binding<Bool>? = nil
    @ViewBuilder let trailing: () -> Trailing
    @State private var isHovering = false

    init(title: String, folded: Binding<Bool>? = nil, @ViewBuilder trailing: @escaping () -> Trailing) {
        self.title = title
        self.folded = folded
        self.trailing = trailing
    }

    var body: some View {
        HStack(spacing: 4) {
            Text(title)
                .zoomedSystemFont(size: 11.5, weight: .medium)
                .foregroundStyle(.secondary)
                .textSelection(.disabled)
            if let folded {
                Image(systemName: "chevron.down")
                    .zoomedSystemFont(size: 9, weight: .semibold)
                    .foregroundStyle(.secondary)
                    .rotationEffect(.degrees(folded.wrappedValue ? -90 : 0))
                    .accessibilityHidden(true)
            }
            Spacer(minLength: 0)
            // Under the pointer only, as the rows' own controls are.
            trailing()
                .opacity(isHovering ? 1 : 0)
        }
        .padding(.horizontal, 8)
        .frame(minHeight: 20)
        .padding(.top, 16)
        .padding(.bottom, 4)
        .contentShape(Rectangle())
        .onHover { isHovering = $0 }
        .onTapGesture {
            if let folded { folded.wrappedValue.toggle() }
        }
        .accessibilityAddTraits(.isHeader)
        .accessibilityValue(folded.map { $0.wrappedValue ? "Folded" : "Open" } ?? "")
        .accessibilityActions {
            if let folded {
                Button(folded.wrappedValue ? "Unfold" : "Fold") { folded.wrappedValue.toggle() }
            }
        }
    }
}

extension SpaceSidebarSectionHeader where Trailing == EmptyView {
    init(title: String, folded: Binding<Bool>? = nil) {
        self.init(title: title, folded: folded) { EmptyView() }
    }
}

/// ChatGPT's page row menu, on a Pinned or Recents row's ⋯ and right-click and
/// on a list row's: Rename… · Pin · Delete | Share… · Copy ▸ · Download as
/// Markdown | Open in new window (product owner, 2026-10-07, with the Codex app's
/// own menu: "need full parity"). Delete is **Move to Trash**: Trash is the
/// archive, so nothing is lost. A team's page and a record that is no
/// Markdown page (a site, a linked Google Doc) show only what applies.
struct SpacePageRowMenuItems: View {
    @Environment(StudioViewModel.self) private var vm
    let artifact: ArtifactRecord
    /// The row's own Rename… (an alert beside the list); nil leaves it out.
    var onRename: (() -> Void)? = nil

    private var isOwn: Bool { artifact.teamID == nil && vm.activeTeamID == nil }

    var body: some View {
        if isOwn {
            if let onRename, !artifact.namesItself {
                Button("Rename…", systemImage: "pencil", action: onRename)
            }
            SpacePagePinItem(artifact: artifact)
            Button(vm.trashTitle(for: artifact.id), systemImage: "trash", role: .destructive) {
                Task { await vm.moveArtifactToTrash(artifact.id) }
            }
            Divider()
        }
        if SpacePageSharingItems.applies(to: artifact) {
            SpacePageSharingItems(artifact: artifact)
            Divider()
        }
        if LibrarySiteCopyLinkItem.applies(to: artifact) {
            LibrarySiteCopyLinkItem(artifact: artifact)
            Divider()
        }
        OtherWindowMenuItem(artifact.teamID != nil && vm.activeTeamID == nil
                            ? .teamArtifact(artifact.id) : .doc(artifact.id))
    }
}

/// **Copy Link** for a site kept in the library: its address on this Mac,
/// `http://127.0.0.1:<port>/<id>/` (`LocalSiteWebAddress`), which opens the
/// site live from the library in any browser here, Codex's and ChatGPT's
/// in-app browsers included, and which ForeverLM's MCP site tools
/// (`read_site_file`, `replace_site_text`, `save_site`) take as the site, so
/// "fix this site: <link>" reaches it (product owner, 2026-12-11: "i have a
/// site here in foreverlm; i want to open it in codex and paste a link in the
/// in-app browser").
///
/// A concept card's link is the one that names it anywhere, not only on this
/// Mac: `https://foreverlm.com/open/site/<id>` (`ConceptCardLink`), which
/// opens the card in ForeverLM when clicked and names it to a chat or an
/// assistant when pasted, on any device (product owner, 2026-12-20: "i'll
/// need a way to easily get a link for a concept card").
struct LibrarySiteCopyLinkItem: View {
    @Environment(StudioViewModel.self) private var vm
    let artifact: ArtifactRecord

    static func applies(to artifact: ArtifactRecord) -> Bool {
        LinkedPage.localSiteID(fromURLString: artifact.linkedURL) != nil
    }

    var body: some View {
        if let siteID = LinkedPage.localSiteID(fromURLString: artifact.linkedURL) {
            Button("Copy Link", systemImage: "link") {
                let link = artifact.isAnimation
                    ? ConceptCardLink.address(artifact.id)
                    : LocalSiteWebAddress.url(artifactID: siteID).absoluteString
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(link, forType: .string)
                vm.showToast("Link copied")
            }
            .help(artifact.isAnimation
                  ? "A link to this card: paste it into a chat or a request to point at it, or click it to open the card"
                  : "This site's address on this Mac: paste it into a browser such as Codex's or ChatGPT's to open it, or into a chat connected to ForeverLM to change it")
        }
    }
}

/// **Pin** and **Unpin**, for the learner's own pages.
struct SpacePagePinItem: View {
    @Environment(StudioViewModel.self) private var vm
    let artifact: ArtifactRecord

    var body: some View {
        let pinned = vm.isPagePinned(artifact.id)
        Button(pinned ? "Unpin" : "Pin", systemImage: pinned ? "pin.slash" : "pin") {
            vm.setPagePinned(artifact.id, pinned: !pinned)
        }
    }
}

/// **Remove from Recents** at the foot of a Recents row's menu, after a
/// divider; nothing on a row that is not a Recents row (`action` nil).
struct SpaceRemoveFromRecentsItem: View {
    let action: (() -> Void)?

    var body: some View {
        if let action {
            Divider()
            Button("Remove from Recents", systemImage: "clock.badge.xmark", action: action)
        }
    }
}

/// **Share…**, **Copy ▸** (as Markdown, the link) and **Download as
/// Markdown**: what ChatGPT's page menu offers for taking a page out, for a
/// Markdown page. A site or a linked Google Doc has no Markdown body to give.
struct SpacePageSharingItems: View {
    @Environment(StudioViewModel.self) private var vm
    let artifact: ArtifactRecord

    static func applies(to artifact: ArtifactRecord) -> Bool {
        artifact.section == .docs && artifact.linkedKind == nil
    }

    var body: some View {
        // A Doc someone shared with this account is theirs to share.
        if vm.sharedDocs[artifact.id]?.isOwner != false {
            Button("Share…", systemImage: "square.and.arrow.up") {
                ArtifactSharingService.shared.presentShare(artifactID: artifact.id, title: artifact.title)
            }
        }
        if vm.sharedDocs[artifact.id]?.isOwner == true {
            Button("Stop Sharing", systemImage: "person.crop.circle.badge.xmark") {
                Task { await vm.stopSharingDoc(artifact.id) }
            }
        }
        Menu {
            Button("Copy as Markdown", systemImage: "doc.plaintext") { copyMarkdown() }
            Button("Copy Link", systemImage: "link") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(StudioEntityLink.doc(artifact.id).markdownDestination, forType: .string)
                vm.showToast("Link copied")
            }
        } label: {
            Label("Copy", systemImage: "doc.on.doc")
        }
        Button("Download as Markdown", systemImage: "arrow.down.to.line") { downloadMarkdown() }
    }

    private func copyMarkdown() {
        Task {
            do {
                let snapshot = try await vm.artifactMarkdown(artifact.id)
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(snapshot.markdown, forType: .string)
                vm.showToast("Copied as Markdown")
            } catch {
                vm.errorMessage = error.localizedDescription
            }
        }
    }

    private func downloadMarkdown() {
        Task {
            do {
                let snapshot = try await vm.artifactMarkdown(artifact.id)
                guard let url = await PageExport.chooseDestination(title: artifact.title, format: .markdown) else { return }
                try await PageExport.write(Data(snapshot.markdown.utf8), to: url)
                vm.showToast("Exported \(url.lastPathComponent)")
            } catch {
                vm.errorMessage = error.localizedDescription
            }
        }
    }
}

/// A team's mark in the sidebar: its first letter on a soft square.
struct SpaceTeamMark: View {
    let name: String

    var body: some View {
        Text(String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(1)).uppercased())
            .font(.system(size: 10, weight: .bold))
            .foregroundStyle(.secondary)
            .frame(width: 15, height: 15)
            .background(Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 4, style: .continuous))
            .accessibilityHidden(true)
    }
}

/// What kind of thing a row is, at a glance: a page, a Google Doc, a site,
/// a picture.
struct SpaceItemGlyph: View {
    let artifact: ArtifactRecord?
    var isImage = false
    var size: CGFloat = 13

    var body: some View {
        if isImage {
            Image(systemName: "photo")
                .zoomedSystemFont(size: size, weight: .regular)
        } else if let artifact, let linkedKind = artifact.linkedKind {
            LinkedPageIcon(kind: linkedKind, height: size + 1)
        } else if artifact?.isMnemonicReading == true {
            Image(systemName: "text.book.closed")
                .zoomedSystemFont(size: size, weight: .regular)
        } else {
            Image(systemName: "doc.text")
                .zoomedSystemFont(size: size, weight: .regular)
        }
    }
}

/// **New space**, as ChatGPT's New ▸ Space asks for one: a name, and a
/// folded **Invite people**. Without it Create makes one of the learner's own
/// spaces at once, with nothing sent anywhere (`createPageSpace`); unfolded,
/// Create makes a shared space — a team (`createTeam`) — and opens the
/// system's sharing sheet to invite people by name or email
/// (`TeamSharingService`). The product owner, 2026-10-06: "perhaps we also need a
/// 'spaces' equivalent"; until then New space always made a team.
struct SpaceNewSpaceSheet: View {
    @Environment(StudioViewModel.self) private var vm
    @Environment(\.dismiss) private var dismiss
    /// Hears of the place made: the learner's space, or the team.
    let onCreated: (SpaceDestination) -> Void
    @State private var name = ""
    @State private var invitesPeople = false
    @State private var isCreating = false
    @State private var errorText: String?
    @FocusState private var nameFocused: Bool

    private var canCreate: Bool { PageSpaces.cleanedName(name) != nil && !isCreating }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("New space")
                .zoomedSystemFont(size: 15, weight: .semibold)
            TextField("Name your space", text: $name)
                .textFieldStyle(.roundedBorder)
                .focused($nameFocused)
                .onSubmit(create)
                .disabled(isCreating)
                .accessibilityIdentifier("space.newSpace.name")
            DisclosureGroup("Invite people", isExpanded: $invitesPeople) {
                Text("After Create, choose who to invite by name or email.")
                    .zoomedSystemFont(size: 12)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, 4)
            }
            .zoomedSystemFont(size: 12.5)
            .disabled(isCreating)
            .accessibilityIdentifier("space.newSpace.invite")
            if let errorText {
                Text(errorText)
                    .zoomedSystemFont(size: 12)
                    .foregroundStyle(.errorText)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 8) {
                if isCreating {
                    ProgressView()
                        .controlSize(.small)
                }
                Spacer()
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Create", action: create)
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(.borderedProminent)
                    .disabled(!canCreate)
                    .accessibilityIdentifier("space.newSpace.create")
            }
        }
        .padding(20)
        .frame(width: 380)
        .onAppear { nameFocused = true }
    }

    private func create() {
        guard canCreate, let cleaned = PageSpaces.cleanedName(name) else { return }
        guard invitesPeople else {
            guard let space = vm.createPageSpace(named: cleaned) else { return }
            dismiss()
            onCreated(.space(space.id))
            return
        }
        isCreating = true
        errorText = nil
        Task {
            do {
                let team = try await vm.createTeam(name: cleaned)
                isCreating = false
                dismiss()
                onCreated(.team(team.id))
                TeamSharingService.shared.presentMembers(for: team)
            } catch {
                isCreating = false
                errorText = error.localizedDescription
            }
        }
    }
}

// MARK: - The Space around a hub pane

/// A hub pane drawn inside the Space: the sidebar on the leading edge with
/// the hub lit, the pane beside it, and on the chrome line the sidebar's own
/// header over the sidebar, as on the Space's own pane. A canvas
/// opens the same way (`KnowledgeMapPane`) and a page does (`ArtifactCanvas`),
/// so going from the courses to a page changes only what is beside the
/// sidebar. The sidebar's hide state and the room it needs are the Space's
/// (`StudioWindowState.spaceSidebarHidden`, `SpaceSidebarMetrics.minimumPaneWidth`).
struct SpaceFrame<Content: View>: View {
    @Environment(StudioViewModel.self) private var vm
    /// The window this pane is in. Absent outside a Studio window.
    @Environment(StudioWindowState.self) private var windowState: StudioWindowState?
    @Environment(\.studioCenterPaneHeaderLeadingInset) private var headerLeadingInset
    @Environment(\.studioPaneGroupID) private var paneGroupID
    private var sidebarHiddenByLearner: Bool { windowState?.spaceSidebarHidden ?? false }
    /// The one pane a sidebar may stand beside (`StudioWindowState.allowsSpaceSidebar`).
    @Environment(\.studioPaneIsLeading) private var paneIsLeading
    @State private var paneWidth: CGFloat = 0
    @State private var linkSection: ArtifactSection?
    @State private var linkedArtifactID: String?
    @State private var isCreatingSpace = false

    private let hub: SpaceHub
    private let content: Content

    init(hub: SpaceHub, @ViewBuilder content: () -> Content) {
        self.hub = hub
        self.content = content()
    }

    /// Whether the pane may hold the sidebar, with room for it beside its
    /// content.
    private var fitsSidebar: Bool {
        (windowState?.allowsSpaceSidebar(inLeadingPane: paneIsLeading) ?? true)
            && (paneWidth <= 0 || paneWidth >= SpaceSidebarMetrics.minimumPaneWidth)
    }

    private var showsSidebar: Bool {
        !sidebarHiddenByLearner && fitsSidebar
    }

    var body: some View {
        HStack(spacing: 0) {
            if showsSidebar {
                SpaceSidebar(
                    selection: nil,
                    openArtifactID: nil,
                    hub: hub,
                    onSelect: showPlace,
                    onOpenRecent: openRecent,
                    onNewPage: newPage,
                    onLink: { linkSection = $0 },
                    onNewSpace: { isCreatingSpace = true },
                    onSearch: { showPlace(.all) }
                )
                .frame(width: SpaceSidebarMetrics.width)
                .transition(.edgeSlide(.leading))
                Divider()
            }
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .animation(.easeInOut(duration: 0.18), value: showsSidebar)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onGeometryChange(for: CGFloat.self, of: { $0.size.width }) { paneWidth = $0 }
        .background(alignment: .leading) {
            if showsSidebar {
                SpaceSidebarMetrics.background
                    .frame(width: SpaceSidebarMetrics.width)
            }
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .studioChromeLineHeader {
            HStack(spacing: 0) {
                // The sidebar's top line is its first row.
                SpaceSidebarChromeLead(showsSidebar: showsSidebar)
                Spacer(minLength: 0)
            }
        }
        .sheet(item: $linkSection, onDismiss: {
            guard let id = linkedArtifactID else { return }
            linkedArtifactID = nil
            vm.revealArtifact(id, in: windowState ?? vm.activeWindowState)
        }) { section in
            LinkPageSheet(section: section) { urlString in
                let artifact = try await vm.linkPage(
                    urlString: urlString,
                    in: section,
                    homeNotebookID: nil,
                    linkedNotebookIDs: []
                )
                linkedArtifactID = artifact.id
            }
        }
        .sheet(isPresented: $isCreatingSpace) {
            SpaceNewSpaceSheet(onCreated: showPlace)
        }
    }

    // MARK: Actions

    /// A place of the Space: the Space tab takes this pane's place, showing
    /// it.
    private func showPlace(_ place: SpaceDestination) {
        let window = windowState ?? vm.activeWindowState
        vm.showSpaceTab(.space, in: window)
        window.turnSpace(to: place.key, in: paneGroupID.flatMap { pane in
            window.centerTabGroups.groups.contains { $0.id == pane && $0.activeTab == .artifacts } ? pane : nil
        })
    }

    private func openRecent(_ item: SpaceRecents.Item) {
        let window = windowState ?? vm.activeWindowState
        switch item.kind {
        case .artifact:
            guard let artifact = vm.artifacts.first(where: { $0.id == item.id }) else { return }
            if vm.activeTeamID == nil, artifact.teamID != nil {
                Task { await vm.openTeamArtifact(artifact.id, in: window) }
            } else {
                vm.revealArtifact(artifact.id, in: window)
            }
        case .canvas:
            vm.openCanvas(item.id, in: window)
        case .list:
            showPlace(.list(item.id))
        case .deck:
            showPlace(.deck(item.id))
        case .image:
            showPlace(.images)
        }
    }

    /// New page: made in the open library, in no notebook, and opened.
    private func newPage() {
        let window = windowState ?? vm.activeWindowState
        Task {
            do {
                let snapshot = try await vm.createArtifact(
                    title: ArtifactPlaceholderTitle.current,
                    homeNotebookID: nil,
                    linkedNotebookIDs: [],
                    pageSpaceID: nil
                )
                vm.revealArtifact(snapshot.artifact.id, in: window)
            } catch {
                vm.errorMessage = error.localizedDescription
            }
        }
    }
}
#endif
