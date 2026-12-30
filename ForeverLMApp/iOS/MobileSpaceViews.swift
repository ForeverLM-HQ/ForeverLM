import SwiftUI

// The Space on the iPhone and iPad (docs/docs-design.md, "The Space"; the product owner, 2026-10-07: "yes build
// the space on iphone too", "docs etc all has to work there too"): the Mac's Space sidebar as one list —
// New page, All, Pages, Sites, Pinned, Recents, the spaces and Trash at the foot — each place a list of
// its pages with a page's subpages under it, and a page open in the editor the Mac runs
// (`MobilePageScreen`). A phone pushes each on the shell's stack, as typed routes; a screen with the
// room draws the three side by side as a split view. Which pages a place lists, their order and their
// nesting are `MobileSpaceListing`'s; every act is the store's.

/// Whether the Space is drawn as a split view (sidebar, list, page) rather than pushed screen by
/// screen: a screen in regular width **and** regular height, as Home's gallery asks
/// (`MobileNotebookColumnLayout.usesGallery`). A large phone held sideways, regular width and compact
/// height, keeps the pushed screens; an iPhone Duo opened joins the iPad.
enum MobileSpaceLayout {
    static func usesSplitView(isRegularWidth: Bool, isRegularHeight: Bool) -> Bool {
        isRegularWidth && isRegularHeight
    }
}

/// Where the Space's screens open what the learner chose: on a phone the shell's stack, in the split
/// view its columns.
struct MobileSpaceNavigation {
    var openRoute: (MobileShellRoute) -> Void = { _ in }
    var openPage: (String) -> Void = { _ in }
    var openPlace: (MobileSpacePlace) -> Void = { _ in }
    /// A page put away (Move to Trash, Delete Forever) leaves the screen that shows it.
    var closePage: (String) -> Void = { _ in }
    /// The second page in the first's place, as a daily note steps to another day.
    var replacePage: (_ current: String, _ next: String) -> Void = { _, _ in }
}

extension MobileSpaceNavigation {
    /// The Space on a phone: each place and page pushed on the shell's stack.
    static func stack(_ path: Binding<[MobileShellRoute]>) -> MobileSpaceNavigation {
        MobileSpaceNavigation(
            openRoute: { path.wrappedValue.append($0) },
            openPage: { id in path.wrappedValue.append(.page(id)) },
            openPlace: { place in path.wrappedValue.append(.space(place)) },
            closePage: { id in
                if path.wrappedValue.last?.opensPage(id) == true { path.wrappedValue.removeLast() }
            },
            replacePage: { current, next in
                if path.wrappedValue.last?.opensPage(current) == true {
                    path.wrappedValue[path.wrappedValue.count - 1] = .page(next)
                } else {
                    path.wrappedValue.append(.page(next))
                }
            }
        )
    }
}

private struct MobileSpaceNavigationKey: EnvironmentKey {
    static let defaultValue = MobileSpaceNavigation()
}

private struct MobileSpaceNotebookTitlesKey: EnvironmentKey {
    static let defaultValue: [String: String] = [:]
}

private struct MobileSpaceBooksKey: EnvironmentKey {
    static let defaultValue: [String: MobileCloudBook] = [:]
}

extension EnvironmentValues {
    /// The books the phone knows, by id: a book's deck wears its cover.
    var spaceBooks: [String: MobileCloudBook] {
        get { self[MobileSpaceBooksKey.self] }
        set { self[MobileSpaceBooksKey.self] = newValue }
    }

    var spaceNavigation: MobileSpaceNavigation {
        get { self[MobileSpaceNavigationKey.self] }
        set { self[MobileSpaceNavigationKey.self] = newValue }
    }

    /// The notebooks the phone knows, by id: the column a page row names its notebook in, and what
    /// `[[` and `@` offer beside the pages.
    var spaceNotebookTitles: [String: String] {
        get { self[MobileSpaceNotebookTitlesKey.self] }
        set { self[MobileSpaceNotebookTitlesKey.self] = newValue }
    }
}

// MARK: - The Space on a phone

/// One step of the Space on the shell's stack: with no place the sidebar's list, with one that place's
/// pages.
struct MobileSpaceScreen: View {
    let place: MobileSpacePlace?

    var body: some View {
        MobileSpaceAvailability {
            if let place {
                MobileSpacePlaceScreen(place: place)
            } else {
                MobileSpaceSidebar()
                    .navigationTitle("Space")
            }
        }
    }
}

/// The Space once the phone can show it: a spinner while the replica is read the first time, and a
/// sentence when the phone has no replica.
struct MobileSpaceAvailability<Content: View>: View {
    @ViewBuilder let content: () -> Content

    @Environment(MobileSpaceStore.self) private var store
    @State private var hasRead = false

    var body: some View {
        Group {
            if store.isAvailable, hasRead || !store.pages.isEmpty {
                content()
            } else if !hasRead {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ContentUnavailableView {
                    Label("Not on This iPhone Yet", systemImage: "icloud.and.arrow.down")
                } description: {
                    Text(MobileSpaceError.unavailable.localizedDescription)
                }
                .accessibilityIdentifier("space.unavailable")
            }
        }
        .task {
            // Read once here unless a read already gave the pages: an empty list while the first read
            // runs would say "No pages yet" about a library still arriving.
            if !store.isAvailable || (store.isLoading && store.pages.isEmpty) { await store.refresh() }
            hasRead = true
        }
    }
}

// MARK: - The sidebar

/// The Mac's Space sidebar as one list, in its order: **New page** (and **Daily Notes**, the Mac's
/// ⇧⌘D, which opens today's note), **All**, **Pages**, **Sites** and **Google Drive** while it holds a
/// linked Google Doc, then **Pinned**, **Recents** (the first few this device opened), **Spaces** (the
/// learner's own, then the teams, and New Space…) and **Trash** at the foot. A search finds pages in
/// every place by name. On a phone each row is a link pushed on the shell's stack; in the split view a
/// place is the sidebar's selection.
struct MobileSpaceSidebar: View {
    /// The split view's lit place; nil on a phone.
    var selection: Binding<MobileSpacePlace?>? = nil

    @Environment(MobileSpaceStore.self) private var store
    @Environment(MobileSpaceRecents.self) private var recents
    @Environment(\.spaceNavigation) private var navigation
    @State private var actions = MobileSpaceActions()
    @State private var query = ""

    private var isSearching: Bool { !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        List(selection: selection) {
            if isSearching {
                searchResults
            } else {
                Section {
                    Button {
                        actions.newPage(store: store, navigation: navigation, inSpace: selection?.wrappedValue?.pageSpaceID)
                    } label: {
                        Label("New Page", systemImage: "square.and.pencil")
                    }
                    .accessibilityIdentifier("space.sidebar.newPage")
                    Button {
                        actions.openDailyNote(DailyNote.dayKey(for: Date()), store: store, navigation: navigation)
                    } label: {
                        Label("Daily Notes", systemImage: "calendar")
                    }
                    .accessibilityIdentifier("space.sidebar.dailyNotes")
                }
                Section {
                    ForEach(places, id: \.self) { place in
                        placeRow(place)
                    }
                }
                pinnedSection
                recentsSection
                spacesSection
                Section {
                    placeRow(.trash)
                }
            }
        }
        // A split view fills the selected row with the tint and turns its text
        // white, so that fill stays the system blue in Dark Mode.
        .tint(selection == nil ? nil : Color.blue)
        .searchable(text: $query, prompt: "Search Space")
        .refreshable { await store.refresh() }
        .spaceActions(actions)
        .accessibilityIdentifier("space.sidebar")
    }

    /// All, Pages, Sites, and Google Drive while a Google Doc is linked: the phone links none, so an
    /// empty Drive would only ever say so.
    private var places: [MobileSpacePlace] {
        MobileSpacePlace.places.filter { place in
            place != .drive || store.pages.contains { !$0.isTrashed && $0.spaceKind == .googleDoc }
        }
    }

    @ViewBuilder
    private func placeRow(_ place: MobileSpacePlace) -> some View {
        let label = Label {
            Text(MobileSpacePlaceTitle.title(place, store: store))
        } icon: {
            MobileSpacePlaceGlyph(place: place, store: store)
        }
        Group {
            if selection != nil {
                label.tag(place)
            } else {
                NavigationLink(value: MobileShellRoute.space(place)) { label }
            }
        }
        .accessibilityIdentifier("space.sidebar.\(place.key)")
    }

    @ViewBuilder
    private func pageRow(_ page: MobileSpacePage, identifier: String) -> some View {
        let label = Label {
            Text(MobileSpacePageTitle.display(page))
                .lineLimit(1)
        } icon: {
            MobileSpacePageGlyph(page: page)
        }
        Group {
            if selection != nil {
                Button { navigation.openPage(page.id) } label: { label }
                    .tint(.primary)
            } else {
                NavigationLink(value: MobileShellRoute.page(page.id)) { label }
            }
        }
        .spaceRowActions(page)
        .accessibilityIdentifier(identifier)
    }

    /// ChatGPT's **Pinned**, newest pin first, above Recents.
    @ViewBuilder
    private var pinnedSection: some View {
        let pinned = MobileSpaceListing.pinned(store.pages, organization: store.organization)
        let decks = store.organization.pins.orderedPageIDs.compactMap(store.decks.deck).filter { !$0.isTrashed }
        if !pinned.isEmpty || !decks.isEmpty {
            Section("Pinned") {
                ForEach(pinned) { page in
                    pageRow(page, identifier: "space.sidebar.pinned.\(page.id)")
                }
                ForEach(decks) { MobileSpaceDeckRow(deck: $0) }
            }
        }
    }

    @ViewBuilder
    private var recentsSection: some View {
        let shown = recents.shown(among: store.pages)
        if !shown.isEmpty {
            Section("Recents") {
                ForEach(shown) { page in
                    pageRow(page, identifier: "space.sidebar.recent.\(page.id)")
                }
            }
        }
    }

    /// The learner's spaces by name (a leading emoji is the row's icon), then the teams, which are the
    /// shared spaces, and New Space…. A space's own rows rename and delete it.
    private var spacesSection: some View {
        Section("Spaces") {
            ForEach(store.organization.spaces) { space in
                placeRow(.space(space.id))
                    .contextMenu {
                        Button("Rename…", systemImage: "pencil") { actions.beginRenameSpace(space) }
                        Button("Delete Space…", systemImage: "trash", role: .destructive) { actions.deletingSpace = space }
                    }
            }
            ForEach(store.teams) { team in
                placeRow(.team(team.id))
            }
            Button {
                actions.beginNewSpace(moving: [])
            } label: {
                Label("New Space…", systemImage: "plus")
            }
            .accessibilityIdentifier("space.sidebar.newSpace")
        }
    }

    /// Every place's pages by name, from All, the daily notes too: a search is the learner asking for
    /// something by its name.
    @ViewBuilder
    private var searchResults: some View {
        let found = MobileSpaceListing.pages(in: .all, from: store.pages, organization: store.organization, query: query)
            + MobileSpaceListing.pages(in: .images, from: store.pages, organization: store.organization, query: query)
        let lists = store.lists.all.filter { !$0.isTrashed && $0.name.localizedCaseInsensitiveContains(query) }
        let items = store.libraryItems.filter { $0.title.localizedCaseInsensitiveContains(query) }
        let decks = store.decks.all.filter { !$0.isTrashed && $0.name.localizedCaseInsensitiveContains(query) }
        if found.isEmpty && decks.isEmpty && lists.isEmpty && items.isEmpty {
            ContentUnavailableView.search(text: query)
                .listRowBackground(Color.clear)
        } else {
            ForEach(found) { page in
                pageRow(page, identifier: "space.search.\(page.id)")
            }
            ForEach(decks) { MobileSpaceDeckRow(deck: $0) }
            ForEach(lists) { MobileSpaceIdeaListRow(list: $0) }
            ForEach(items) { MobileSpaceLibraryRow(item: $0) }
        }
    }
}

// MARK: - A place's pages

/// What one place lists, as the Mac's Space list draws it: each page with its tile, its name, its
/// notebook and ChatGPT's short date, newest made first (Date Created, so an edit never moves a page;
/// the ⋯ sorts by Last Activity or Name); in All, Pages and a space a page with subpages has a chevron
/// and its subpages under it while open. A search narrows the list by name and flattens it. Tap opens
/// the page; the row's menu and swipes hold the rest.
struct MobileSpacePlaceList: View {
    let place: MobileSpacePlace
    /// The split view's open page; nil on a phone, where every row is a link.
    var selection: Binding<String?>? = nil

    @Environment(MobileSpaceStore.self) private var store
    @Environment(\.spaceNavigation) private var navigation
    @Environment(\.spaceNotebookTitles) private var notebookTitles
    @Environment(\.dismiss) private var dismiss
    @State private var actions = MobileSpaceActions()
    @State private var query = ""
    @State private var makesIdeaList = false
    @State private var conceptReview: ConceptReview?
    /// Concepts narrowed to the cards about one source, by its id; nil lists every card.
    @State private var conceptSource: String?
    @State private var picksConceptSource = false
    @State private var makesConceptCard = false
    /// The cards in no set are listed one by one under their row.
    @State private var showsUnsorted = false
    /// Which pages show their subpages: this device's, as the Mac's `space.pagesExpanded` is.
    @AppStorage(Prefs.Mobile.spacePagesExpanded) private var expandedRaw
    @AppStorage(Prefs.Mobile.spaceSort, default: MobileSpaceSort.standard.rawValue) private var sortRaw

    private var sort: MobileSpaceSort { MobileSpaceSort(rawValue: sortRaw) ?? .standard }
    private var title: String { MobileSpacePlaceTitle.title(place, store: store) }

    private var ideaLists: [SpaceList] {
        store.lists.all.filter { list in
            let inPlace: Bool = switch place {
            case .all: !list.isTrashed
            case .trash: list.isTrashed
            case .space(let id): !list.isTrashed && store.organization.spaceID(ofPage: list.id) == id
            default: false
            }
            return inPlace && (query.isEmpty || list.name.localizedCaseInsensitiveContains(query))
        }
    }

    /// The decks of slides listed with the pages of All and of the space they are filed in.
    private var decks: [LibraryDeck] {
        store.decks.all.filter { deck in
            let inPlace: Bool = switch place {
            case .all: true
            case .space(let id): store.organization.spaceID(ofPage: deck.id) == id
            default: false
            }
            return inPlace && !deck.isTrashed && (query.isEmpty || deck.name.localizedCaseInsensitiveContains(query))
        }
    }

    private var libraryItems: [MobileSpaceLibraryItem] {
        store.libraryItems.filter { item in
            let inPlace: Bool = switch place {
            case .all: true
            case .team(let id): item.spaceID == id
            default: false
            }
            return inPlace && (query.isEmpty || item.title.localizedCaseInsensitiveContains(query))
        }
    }

    /// The sources Concepts' filter offers: those some card is about and this phone has a name for.
    private var conceptSources: [MobileSpaceListing.ConceptSource] {
        place == .animations ? MobileSpaceListing.conceptSources(of: store.pages, titles: store.conceptSourceTitles) : []
    }

    /// The source Concepts is narrowed to, while some card is still about it.
    private var shownConceptSource: MobileSpaceListing.ConceptSource? {
        guard let conceptSource else { return nil }
        return conceptSources.first { $0.id == conceptSource }
    }

    /// What the list shows: the place's pages that pass the search, in order; in Concepts, a source's
    /// cards together and in the order they explain it, or the one source's cards alone.
    private var shownPages: [MobileSpacePage] {
        MobileSpaceListing.pages(in: place, from: store.pages, organization: store.organization, query: query, sort: sort,
                                 conceptSource: shownConceptSource?.id, conceptOrder: store.conceptOrder,
                                 conceptSets: store.conceptSets)
    }

    /// Concepts as its sets and the cards in no set, where a set is one row to open and swipe
    /// through; nil wherever the plain list of cards is shown: another place, a library with no
    /// set, one source's cards, by name, and a search, which finds single cards.
    private func conceptStories(_ shown: [MobileSpacePage]) -> [MobileSpaceListing.ConceptSetSection]? {
        guard place == .animations, query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        let sets = MobileSpaceListing.conceptSetsInUse(store.conceptSets, sort: sort, about: shownConceptSource?.id)
        return MobileSpaceListing.conceptSetSections(shown.filter(MobileSpaceListing.isConceptCard), sets: sets)
    }

    /// Opens a source a card is about, from a pass through cards.
    private func openConceptSource(_ sourceID: String) {
        navigation.openRoute(.source(sourceID, notebookID: nil))
    }

    var body: some View {
        let shown = shownPages
        let source = shownConceptSource
        let nests = MobileSpaceListing.nests(place, query: query, organization: store.organization)
        let stories = conceptStories(shown)
        // Under the sets only the cards in no set are rows; a set's cards are in its story.
        let unsorted = stories?.first { $0.set == nil }
        let listed = stories == nil ? shown : unsorted?.pages ?? []
        let entries = MobileSpaceListing.entries(listed, nests: nests, organization: store.organization,
                                                 expanded: MobileSpaceExpansion.ids(expandedRaw))
        // Every row keeps the chevron's column while any has one, so the tiles line up.
        let reservesDisclosure = nests && entries.contains { $0.hasChildren }
        let ideas = ideaLists
        let items = libraryItems
        let decks = decks
        List(selection: selection) {
            if let source {
                MobileConceptSourceRow(source: source, change: { picksConceptSource = true }, clear: { conceptSource = nil })
            }
            if let stories {
                Section("Sets") {
                    ForEach(stories.filter { $0.set != nil }) { story in
                        MobileConceptSetRow(section: story) { mode in
                            conceptReview = ConceptReview(cards: story.cards, mode: mode, heading: story.title)
                        }
                    }
                }
                if !entries.isEmpty {
                    // One row, not a run of loose cards under the sets, until it is asked for.
                    Section {
                        DisclosureGroup(isExpanded: $showsUnsorted) {
                            ForEach(entries) { entry in
                                row(entry, reservesDisclosure: reservesDisclosure, conceptSource: source)
                            }
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(unsorted?.title ?? "")
                                Text(unsorted?.countText ?? "")
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                            }
                            .accessibilityElement(children: .combine)
                        }
                        .accessibilityIdentifier("space.concepts.unsorted")
                    }
                }
            } else {
                ForEach(entries) { entry in
                    row(entry, reservesDisclosure: reservesDisclosure, conceptSource: source)
                }
            }
            ForEach(decks) { MobileSpaceDeckRow(deck: $0) }
            ForEach(ideas) { MobileSpaceIdeaListRow(list: $0) }
            ForEach(items) { MobileSpaceLibraryRow(item: $0) }
        }
        // A split view fills the selected row with the tint and turns its text
        // white, so that fill stays the system blue in Dark Mode.
        .tint(selection == nil ? nil : Color.blue)
        .overlay {
            if entries.isEmpty && stories == nil && decks.isEmpty && ideas.isEmpty && items.isEmpty { emptyState }
        }
        .animation(.easeInOut(duration: 0.2), value: entries.map(\.id))
        .navigationTitle(title)
        .searchable(text: $query, prompt: "Search by name")
        .refreshable { await store.refresh() }
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                if place == .animations, !conceptSources.isEmpty {
                    Button {
                        picksConceptSource = true
                    } label: {
                        Label("Source", systemImage: source == nil ? "line.3.horizontal.decrease.circle" : "line.3.horizontal.decrease.circle.fill")
                    }
                    .accessibilityValue(source?.title ?? "All sources")
                    .accessibilityIdentifier("space.concepts.source")
                }
                if place == .animations {
                    Button {
                        makesConceptCard = true
                    } label: {
                        Label("New Concept Card", systemImage: "plus")
                    }
                    .accessibilityIdentifier("space.concepts.new")
                }
                listMenu
                if offersNewPage {
                    Button {
                        actions.newPage(store: store, navigation: navigation, inSpace: place.pageSpaceID)
                    } label: {
                        Label("New Page", systemImage: "square.and.pencil")
                    }
                    .accessibilityIdentifier("space.list.newPage")
                }
            }
        }
        .fullScreenCover(item: $conceptReview) { review in
            MobileConceptReviewView(review: review, openSource: openConceptSource)
                .environment(store)
        }
        .sheet(isPresented: $picksConceptSource) {
            MobileConceptSourcePicker(sources: conceptSources, selected: source?.id) { conceptSource = $0 }
        }
        .sheet(isPresented: $makesConceptCard) {
            MobileConceptNewCardSheet(source: source.map { MobileConceptNewCardSheet.Source(id: $0.id, title: $0.title) })
                .environment(store)
        }
        .safeAreaInset(edge: .bottom) {
            if place == .animations { MobileConceptDrawingBanner(open: { navigation.openPage($0) }) }
        }
        .sheet(isPresented: $makesIdeaList) {
            MobileSpaceNameSheet(title: "New Ideas List", name: SpaceList.Kind.ideas.newName) { name in
                let spaceID = place.pageSpaceID
                let id = try await store.writeSpaceItems { try $0.makeIdeaList(name: name, spaceID: spaceID) }
                navigation.openPlace(.list(id))
            }
        }
        .spaceActions(actions)
        // A space deleted here or on another device: the list shows All in its place, as the Mac's does.
        .onChange(of: isGoneSpace) { _, gone in
            guard gone else { return }
            if selection != nil { navigation.openPlace(.all) } else { dismiss() }
        }
        .accessibilityIdentifier("space.list.\(place.key)")
    }

    private var isGoneSpace: Bool {
        guard let id = place.pageSpaceID, store.isAvailable else { return false }
        return store.organization.space(id) == nil
    }

    /// New page files in a space while it is the place, as the Mac's New ▾ › Page does; Sites, Google
    /// Drive, a team and Trash make none.
    private var offersNewPage: Bool {
        switch place {
        case .all, .pages, .space: return true
        default: return false
        }
    }

    @ViewBuilder
    private func row(_ entry: MobileSpaceListing.Entry, reservesDisclosure: Bool, conceptSource: MobileSpaceListing.ConceptSource?) -> some View {
        let content = MobileSpacePageRow(
            page: entry.page,
            detail: detail(entry.page, conceptSource: conceptSource),
            level: entry.level,
            reservesDisclosure: reservesDisclosure,
            disclosure: entry.hasChildren ? MobileSpacePageRow.Disclosure(isExpanded: entry.isExpanded) { toggle(entry.page.id) } : nil,
            isSelected: selection?.wrappedValue == entry.page.id
        )
        Group {
            if selection != nil {
                content.tag(entry.page.id)
            } else {
                NavigationLink(value: MobileShellRoute.page(entry.page.id)) { content }
            }
        }
        .spaceRowActions(entry.page)
        .accessibilityIdentifier("space.item.\(entry.page.id)")
    }

    private func toggle(_ pageID: String) {
        var ids = MobileSpaceExpansion.ids(expandedRaw)
        if ids.remove(pageID) == nil { ids.insert(pageID) }
        expandedRaw = MobileSpaceExpansion.raw(ids)
    }

    /// The row's second line: the notebook the page is in, else the team it is shared with, then its
    /// short date — when it went to Trash, in Trash.
    private func detail(_ page: MobileSpacePage, conceptSource: MobileSpaceListing.ConceptSource?) -> String {
        if page.spaceKind == .animation, place != .trash {
            // A card of the source Concepts is narrowed to says where it stands among that
            // source's cards; any other card names the source it is listed with.
            if let source = conceptSource {
                let cards = MobileSpaceListing.conceptRefs(in: store.pages)
                if let stands = ConceptOrder.place(of: page.id, in: cards, about: source.id, chosen: store.conceptOrder) {
                    return "\(stands.index + 1) of \(stands.count)"
                }
            } else if let name = page.sourceIDs.first.flatMap({ store.conceptSourceTitles[$0] }) {
                return name + " · " + MobileSpaceDateText.short(MobileSpaceListing.date(of: page, in: place, sort: sort))
            }
        }
        var parts: [String] = []
        if let notebookID = page.notebookIDs.first, let name = notebookTitles[notebookID] {
            parts.append(name)
        } else if let teamID = page.teamID, place != .team(teamID), let team = store.teams.first(where: { $0.id == teamID }) {
            parts.append(team.name)
        }
        parts.append(MobileSpaceDateText.short(MobileSpaceListing.date(of: page, in: place, sort: sort)))
        return parts.joined(separator: " · ")
    }

    /// Sort By, a space's Rename… and Delete Space…, and Trash's Empty Trash…, as the Mac's view menu
    /// and its place's pill hold them.
    private var listMenu: some View {
        Menu {
            if place == .all || place.pageSpaceID != nil {
                Button("New Ideas List", systemImage: "lightbulb") { makesIdeaList = true }
            }
            if place == .animations {
                // The cards as listed: narrowed to a source or by a search, and in the list's order.
                let cards = shownPages.filter(MobileSpaceListing.isConceptCard)
                    .map { ConceptReview.Card(id: $0.id, title: MobileSpacePageTitle.display($0)) }
                let heading = shownConceptSource?.title
                Section {
                    Button("One by One", systemImage: "rectangle.stack") {
                        conceptReview = ConceptReview(cards: cards, mode: .look, heading: heading)
                    }
                    Button("Picture It First", systemImage: "eye.slash") {
                        conceptReview = ConceptReview(cards: cards, mode: .recall, heading: heading)
                    }
                    Button("Quiz", systemImage: "questionmark.square.dashed") {
                        conceptReview = ConceptReview(cards: cards, mode: .quiz, heading: heading)
                    }
                }
                .disabled(cards.isEmpty)
            }

            Picker("Sort By", selection: $sortRaw) {
                ForEach(MobileSpaceSort.allCases) { option in
                    Text(option.title).tag(option.rawValue)
                }
            }
            .pickerStyle(.inline)
            if let id = place.pageSpaceID, let space = store.organization.space(id) {
                Section {
                    Button("Rename…", systemImage: "pencil") { actions.beginRenameSpace(space) }
                    Button("Delete Space…", systemImage: "trash", role: .destructive) { actions.deletingSpace = space }
                }
            }
            if place == .trash {
                let trashed = store.pages.filter { $0.isTrashed && $0.isOwn }
                Section {
                    Button("Empty Trash…", systemImage: "trash.slash", role: .destructive) { actions.deletingForever = trashed }
                        .disabled(trashed.isEmpty)
                }
            }
        } label: {
            Image(systemName: "ellipsis.circle")
        }
        .accessibilityLabel("View options")
        .accessibilityValue("Sorted by \(sort.title)")
        .accessibilityIdentifier("space.list.menu")
    }

    /// Short, in the Mac's words: a search that found nothing, an empty Trash or place, and New Page
    /// where a page can be made.
    @ViewBuilder
    private var emptyState: some View {
        if !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            ContentUnavailableView.search(text: query)
        } else {
            switch place {
            case .trash:
                ContentUnavailableView("Trash is empty", systemImage: "trash")
            case .drive:
                ContentUnavailableView("No Google Docs linked", systemImage: "externaldrive")
            case .sites:
                ContentUnavailableView("No sites yet", systemImage: "globe")
            case .plan, .board, .notebooks, .list, .slides, .deck:
                EmptyView()
            case .animations:
                ContentUnavailableView("No concepts yet", systemImage: MobileSpacePlace.animations.symbolName)
            case .images:
                ContentUnavailableView("No synced images", systemImage: MobileSpacePlace.images.symbolName)
            case .team(let id):
                ContentUnavailableView("Nothing shared with \(store.teams.first { $0.id == id }?.name ?? "this space") yet",
                                       systemImage: "person.2")
            case .space, .pages, .all:
                ContentUnavailableView {
                    Label(place == .all ? "Nothing here yet" : "No pages yet",
                          systemImage: place.pageSpaceID == nil ? "doc.text" : "square.stack")
                } actions: {
                    Button("New Page") {
                        actions.newPage(store: store, navigation: navigation, inSpace: place.pageSpaceID)
                    }
                    .buttonStyle(.mainAction)
                }
            }
        }
    }
}

// MARK: - Rows

/// One page in a list: its tile in its kind's colour, its name with a team's and a draft's marks, and
/// a quiet second line. A page with subpages leads with a chevron; a subpage is indented under it.
struct MobileSpacePageRow: View {
    struct Disclosure {
        let isExpanded: Bool
        let toggle: () -> Void
    }

    let page: MobileSpacePage
    var detail: String? = nil
    var level = 0
    var reservesDisclosure = false
    var disclosure: Disclosure? = nil
    /// The split view's open page, drawn on the accent: its tile and chevron in white.
    var isSelected = false

    /// How far each level of subpage is drawn in, and the chevron's column.
    private static let indentPerLevel: CGFloat = 16
    private static let disclosureWidth: CGFloat = 28

    var body: some View {
        HStack(spacing: 12) {
            if reservesDisclosure || level > 0 {
                HStack(spacing: 0) {
                    Color.clear.frame(width: CGFloat(level) * Self.indentPerLevel, height: 1)
                    if let disclosure {
                        Button(action: disclosure.toggle) {
                            Image(systemName: "chevron.right")
                                .font(.footnote.weight(.semibold))
                                .rotationEffect(.degrees(disclosure.isExpanded ? 90 : 0))
                                .frame(width: Self.disclosureWidth, height: MobileDesign.Metrics.minimumTouchTarget)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.borderless)
                        .tint(isSelected ? .white : Color(uiColor: .secondaryLabel))
                        .accessibilityLabel(disclosure.isExpanded ? "Hide subpages of \(MobileSpacePageTitle.display(page))"
                                                                  : "Show subpages of \(MobileSpacePageTitle.display(page))")
                        .accessibilityIdentifier("space.item.\(page.id).disclosure")
                    } else {
                        Color.clear.frame(width: Self.disclosureWidth, height: 1)
                    }
                }
            }
            MobileSpaceTile(page: page, onAccent: isSelected)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(MobileSpacePageTitle.display(page))
                        .font(.body)
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    if page.teamID != nil {
                        Image(systemName: "person.2")
                            .font(.caption)
                            .foregroundStyle(.tertiary)
                            .accessibilityLabel("Shared")
                    }
                    if page.isDraft {
                        Text("Draft")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1.5)
                            .background(Color.primary.opacity(0.07), in: Capsule())
                    }
                }
                if let detail, !detail.isEmpty {
                    Text(detail)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 2)
    }
}

/// A page's tile: its kind's glyph on a soft square of the kind's colour, as the Mac's list draws it —
/// blue for a page, as ChatGPT's — and a calendar for a daily note.
struct MobileSpaceTile: View {
    let page: MobileSpacePage
    var size: CGFloat = 34
    /// Drawn on a selected row's accent, where the kind's colour would vanish.
    var onAccent = false

    var body: some View {
        let tint = onAccent ? Color.white : MobileSpaceKindStyle.tint(page)
        RoundedRectangle(cornerRadius: size * 0.26, style: .continuous)
            .fill(tint.opacity(onAccent ? 0.22 : 0.13))
            .overlay {
                Image(systemName: MobileSpaceKindStyle.symbol(page))
                    .font(.system(size: size * 0.44, weight: .medium))
                    .foregroundStyle(tint)
            }
            .overlay {
                RoundedRectangle(cornerRadius: size * 0.26, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.07), lineWidth: 0.5)
            }
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

/// A page's glyph alone, monochrome like the sidebar's other icons.
struct MobileSpacePageGlyph: View {
    let page: MobileSpacePage

    var body: some View {
        Image(systemName: MobileSpaceKindStyle.symbol(page))
            .foregroundStyle(.secondary)
            .accessibilityHidden(true)
    }
}

/// A place's icon in the sidebar: the place's glyph, a space's leading emoji (else a quiet stack), and
/// a team's first letter on a soft square.
struct MobileSpacePlaceGlyph: View {
    let place: MobileSpacePlace
    let store: MobileSpaceStore

    var body: some View {
        switch place {
        case .space(let id):
            if let icon = store.organization.space(id).flatMap({ NotebookTitle($0.name).icon }) {
                Text(icon)
                    .accessibilityHidden(true)
            } else {
                Image(systemName: place.symbolName)
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
            }
        case .team(let id):
            let name = store.teams.first { $0.id == id }?.name ?? ""
            Text(String(name.prefix(1)).uppercased())
                .font(.caption.weight(.bold))
                .foregroundStyle(Color(uiColor: .secondaryLabel))
                .frame(width: 22, height: 22)
                .background(Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                .accessibilityHidden(true)
        default:
            Image(systemName: place.symbolName)
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
        }
    }
}

// MARK: - Words and marks

/// A place's name: its own for a place, a space's without its emoji, a team's.
enum MobileSpacePlaceTitle {
    @MainActor
    static func title(_ place: MobileSpacePlace, store: MobileSpaceStore) -> String {
        switch place {
        case .space(let id):
            return store.organization.space(id).map { NotebookTitle($0.name).text } ?? place.title
        case .team(let id):
            return store.teams.first { $0.id == id }?.name ?? place.title
        default:
            return place.title
        }
    }
}

/// What a row and the page call a page: its title, or Untitled Page while it has none.
enum MobileSpacePageTitle {
    static func display(_ page: MobileSpacePage) -> String {
        let trimmed = page.title.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? MobileSpaceListing.untitledTitle : trimmed
    }

    /// Whether a title is the placeholder a new page is given (and the name pages had before they
    /// were called pages), which the page's title field shows as its placeholder.
    static func isPlaceholder(_ title: String) -> Bool {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty || trimmed == MobileSpaceListing.untitledTitle || trimmed == "Untitled Doc"
    }
}

/// Each kind's colour and glyph, the Mac's (`SpaceKindStyle`).
enum MobileSpaceKindStyle {
    static func tint(_ page: MobileSpacePage) -> Color {
        switch page.spaceKind {
        case .page: return .accentColor
        case .googleDoc: return .accentColor
        case .site: return .tealText
        case .animation: return .warningText
        case .image: return .pink
        case .reading: return .purple
        }
    }

    static func symbol(_ page: MobileSpacePage) -> String {
        if page.isDailyNote { return "calendar" }
        switch page.spaceKind {
        case .page: return "doc.text.fill"
        case .googleDoc: return "doc.richtext"
        case .site: return "globe"
        case .animation: return MobileSpacePlace.animations.symbolName
        case .image: return MobileSpacePlace.images.symbolName
        case .reading: return "text.book.closed.fill"
        }
    }
}

/// ChatGPT's short dates, the Mac's (`SpaceDateText`): "now", "8m", "8h", "2d", then the day.
enum MobileSpaceDateText {
    static func short(_ date: Date, now: Date = Date()) -> String {
        let seconds = now.timeIntervalSince(date)
        if seconds < 60 { return "now" }
        if seconds < 3600 { return "\(Int(seconds / 60))m" }
        if seconds < MemoryTutorScheduler.secondsPerDay { return "\(Int(seconds / 3600))h" }
        if seconds < 7 * MemoryTutorScheduler.secondsPerDay { return "\(Int(seconds / MemoryTutorScheduler.secondsPerDay))d" }
        let calendar = Calendar.current
        if calendar.component(.year, from: date) == calendar.component(.year, from: now) {
            return date.formatted(.dateTime.month(.abbreviated).day())
        }
        return date.formatted(.dateTime.month(.abbreviated).day().year())
    }
}

/// Which pages show their subpages in a list: this device's own arrangement, kept as ids one to a
/// line, and opened when New Subpage makes a page under one.
enum MobileSpaceExpansion {
    static func ids(_ raw: String) -> Set<String> {
        Set(raw.split(separator: "\n").map(String.init))
    }

    static func raw(_ ids: Set<String>) -> String {
        ids.sorted().joined(separator: "\n")
    }

    static func expand(_ pageID: String, defaults: UserDefaults = .standard) {
        Preferences.withStorage(defaults) {
            var current = ids(Preferences.value(Prefs.Mobile.spacePagesExpanded))
            guard current.insert(pageID).inserted else { return }
            Preferences.set(raw(current), for: Prefs.Mobile.spacePagesExpanded)
        }
    }
}

// MARK: - The split view

/// What the Space opens with when the split view is presented: a place, and a page open in it.
struct MobileSpaceCoverRequest: Identifiable, Equatable {
    let id = UUID()
    var place: MobileSpacePlace = .all
    var pageID: String?
}

/// The Space on a screen with room, the app's one split view: the sidebar of places, the place's
/// pages, and the open page, as the Mac draws the sidebar beside a list or a page. A link to another
/// page opens it in the page's column; one to a source or a notebook closes the Space and follows it
/// in the shell, where the Reader and the notebooks live.
struct MobileSpaceSplitView: View {
    /// Closes the Space; nil in the harness, which has nothing under it.
    var onClose: (() -> Void)?
    /// A link the Space does not open itself, followed under it.
    var onFollow: (MobileDeepLink) -> Void = { _ in }
    var onOpenRoute: (MobileShellRoute) -> Void

    @Environment(MobileSpaceStore.self) private var store
    @State private var place: MobileSpacePlace?
    @State private var pageID: String?

    init(request: MobileSpaceCoverRequest = MobileSpaceCoverRequest(), onClose: (() -> Void)? = nil,
         onFollow: @escaping (MobileDeepLink) -> Void = { _ in },
         onOpenRoute: @escaping (MobileShellRoute) -> Void = { _ in }) {
        self.onClose = onClose
        self.onFollow = onFollow
        self.onOpenRoute = onOpenRoute
        _place = State(initialValue: request.place)
        _pageID = State(initialValue: request.pageID)
    }

    private var usesDetailForPlace: Bool {
        switch place {
        case .board, .notebooks, .list, .slides, .deck: return true
        default: return false
        }
    }

    var body: some View {
        Group {
            if usesDetailForPlace, let place {
                NavigationSplitView {
                    sidebar
                } detail: {
                    MobileSpacePlaceScreen(place: place)
                        .id(place)
                }
            } else {
                NavigationSplitView {
                    sidebar
                } content: {
                    if let place, store.isAvailable {
                        MobileSpacePlaceScreen(place: place, selection: $pageID)
                            .id(place)
                    }
                } detail: {
                    if let pageID {
                        MobileSpaceItemScreen(pageID: pageID)
                            .id(pageID)
                    } else {
                        Text("No page open")
                            .font(.body)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
            }
        }
        .environment(\.spaceNavigation, MobileSpaceNavigation(
            openRoute: { route in
                if case .page(let id) = route { open(id) } else { onOpenRoute(route) }
            },
            openPage: { id in open(id) },
            openPlace: { next in place = next },
            closePage: { id in if pageID == id { pageID = nil } },
            replacePage: { _, next in open(next) }
        ))
        .environment(\.openURL, OpenURLAction { url in follow(url) })
        .onChange(of: place) { _, _ in
            if usesDetailForPlace { pageID = nil }
            showNewestConcept()
        }
        .task {
            // Opened on a page (today's note from Home): its place is the one that lists it.
            if let pageID { open(pageID) } else { showNewestConcept() }
        }
    }

    /// Concepts shows its newest card beside the list when nothing else is open, so the page column
    /// holds a picture rather than "No page open" (product owner, 2026-12-20: "we also need concept
    /// cards centrally on the ipad now").
    private func showNewestConcept() {
        guard place == .animations, pageID == nil,
              let newest = MobileConceptReviewView.cards(in: store.pages, chosen: store.conceptOrder).first else { return }
        pageID = newest.id
    }

    private var sidebar: some View {
        MobileSpaceAvailability {
            MobileSpaceSidebar(selection: $place)
        }
        .navigationTitle("Space")
        .toolbar {
            if let onClose {
                ToolbarItem(placement: .topBarLeading) {
                    Button(action: onClose) {
                        Label("Close", systemImage: "xmark")
                    }
                    .accessibilityIdentifier("space.close")
                }
            }
        }
    }

    /// A page opened from a row, a link or New page: its place stays lit while it lists the page, else
    /// the place the page is listed under (`MobileSpacePlace.listing`).
    private func open(_ id: String) {
        pageID = id
        guard let page = store.pages.first(where: { $0.id == id }) else { return }
        if let place, MobileSpaceListing.lists(place, page, organization: store.organization) { return }
        place = MobileSpacePlace.listing(page, within: place, organization: store.organization)
    }

    private func follow(_ url: URL) -> OpenURLAction.Result {
        guard let link = MobileDeepLink.parse(url) else {
            // An Idea is the Mac's; the web goes to the browser.
            return url.scheme?.lowercased() == MobileDeepLink.productScheme ? .handled : .systemAction
        }
        store.notePart(of: link, from: url)
        if case .doc(let id) = link {
            open(id)
        } else {
            onFollow(link)
        }
        return .handled
    }
}
