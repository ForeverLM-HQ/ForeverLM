import OSLog
import SwiftUI

/// Shared by the phone's stack and iPad's split view.
struct MobileSpacePlaceScreen: View {
    let place: MobileSpacePlace
    var selection: Binding<String?>?
    @Environment(\.spaceNavigation) private var navigation

    var body: some View {
        switch place {
        case .board:
            MobileSpaceBoard()
        case .notebooks:
            MobileNotebooksScreen(filter: .all, open: navigation.openRoute)
        case .plan:
            MobilePlanList(selection: selection)
        case .list(let id):
            MobileSpaceIdeaList(listID: id)
        case .slides:
            MobileSpaceDecksScreen()
        case .deck(let id):
            MobileSpaceDeckScreen(deckID: id)
        default:
            MobileSpacePlaceList(place: place, selection: selection)
        }
    }
}

/// A Page route is also the existing address of an animation or a synced picture.
struct MobileSpaceItemScreen: View {
    let pageID: String
    @Environment(MobileSpaceStore.self) private var store
    @Environment(MobileSpaceRecents.self) private var recents

    var body: some View {
        let item = store.pages.first { $0.id == pageID }
        switch item?.spaceKind {
        case .animation:
            if let item {
                if let url = MobileSpacePageMenuItems.webAddress(item) {
                    Link("Open Concept", destination: url)
                        .navigationTitle(MobileSpacePageTitle.display(item))
                        .onAppear { recents.note(item.id) }
                } else {
                    MobileSpaceLocalSiteScreen(item: item)
                        .onAppear { recents.note(item.id) }
                }
            }
        case .site:
            if let item, let url = item.linkedURL.flatMap(URL.init(string:)), LocalSiteServing.siteID(from: url) != nil {
                MobileSpaceLocalSiteScreen(item: item)
                    .onAppear { recents.note(item.id) }
            } else {
                MobilePageScreen(pageID: pageID)
            }
        case .image:
            if let item {
                MobileSpaceImageScreen(item: item)
                    .onAppear { recents.note(item.id) }
            }
        default:
            MobilePageScreen(pageID: pageID)
        }
    }
}

/// A site or a concept card from the Space. A card shows the cards it is linked
/// to under it, each opening on the stack, and takes what should change at its foot.
private struct MobileSpaceLocalSiteScreen: View {
    let item: MobileSpacePage
    @Environment(MobileSpaceStore.self) private var store
    @Environment(\.spaceNavigation) private var navigation
    @Environment(\.openURL) private var openURL
    @State private var page: MobileAnimationSiteStore.Page?
    /// The revision the page was unpacked at: its address stays the same when the card
    /// changes, so a new revision takes a new web view.
    @State private var pageRevision: String?
    /// The link to one place inside the card that was last followed. The page opens there in a web
    /// view of its own, also from another place in it.
    @State private var openedPart: ConceptPartRequest?
    @State private var failure: String?
    @State private var circling: MobileConceptCirclePurpose?
    /// How tall the screen is: the rows of cards take a share of it.
    @State private var height: CGFloat = 0
    /// The story the card's files hold, shown in place of its page.
    @State private var story: ConceptStorySite?
    /// Memory opened the story for what is due in it.
    @State private var dueToken: UUID?

    private var isAnimation: Bool { item.spaceKind == .animation }
    /// For a screenshot of the review (`-foreverlm-uitest-space-explain`).
    private var startsExplaining: Bool {
        #if DEBUG
        MobileSpaceHarness.isEnabled && ProcessInfo.processInfo.arguments.contains(MobileSpaceHarness.explainArgument)
        #else
        false
        #endif
    }
    private var card: ConceptReview.Card { ConceptReview.Card(id: item.id, title: MobileSpacePageTitle.display(item)) }

    var body: some View {
        Group {
            if let story {
                ConceptStoryView(site: story, asked: openedPart?.part, askedToken: openedPart?.token,
                                 startsExplaining: startsExplaining,
                                 reviewHost: MobileSlideReview.host(cardID: item.id, title: card.title),
                                 dueToken: dueToken) { follow($0) }
                    .id(story.revision)
            } else if let page, isAnimation {
                let strips = MobileSpaceListing.conceptWeb(in: store.pages, sets: store.conceptSets).strips(of: item.id)
                VStack(spacing: 0) {
                    // The rows of cards around it in its web; a tap turns this screen to that card.
                    MobileConceptWebRows(strips: strips, maxHeight: height * ConceptWebRowMetrics.share) { cardID, _ in
                        if cardID != item.id { navigation.replacePage(item.id, cardID) }
                    }
                    MobileAnimationPageWebView(page: openedPart.map { page.opened(at: $0.part) } ?? page, scrolls: true)
                        .id([pageRevision, openedPart?.token.uuidString])
                    // What the picture shows, in words, then the sources it is about, then where
                    // the card stands in its set (else among its source's cards), then the cards
                    // it is linked to. Each keeps its own
                    // margin, so a card with none of them gives the picture the whole screen.
                    MobileConceptPointLine(cardID: item.id, revision: item.bodyRevision, margin: 8)
                    MobileConceptSourceLine(cardID: item.id) { navigation.openRoute(.source($0, notebookID: nil)) }
                    if strips.isEmpty {
                        MobileConceptStepper(cardID: item.id) { navigation.replacePage(item.id, $0) }
                    }
                    MobileConceptLinkStrip(cardID: item.id) { navigation.openPage($0) }
                        .padding(.vertical, 8)
                }
            } else if let page {
                MobileAnimationPageWebView(page: openedPart.map { page.opened(at: $0.part) } ?? page, scrolls: true)
                    .id([pageRevision, openedPart?.token.uuidString])
            } else if let failure {
                ContentUnavailableView(isAnimation ? "Concept Unavailable" : "Site Unavailable",
                                       systemImage: isAnimation ? "play.rectangle" : "globe", description: Text(failure))
            } else {
                ProgressView()
            }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
        .safeAreaInset(edge: .bottom) {
            if isAnimation {
                VStack(spacing: 0) {
                    MobileConceptDrawingBanner(open: { navigation.openPage($0) })
                    if page != nil {
                        MobileConceptChangeBar(card: card) { circling = $0 }
                            .id(item.id)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                    }
                }
            }
        }
        .navigationTitle(MobileSpacePageTitle.display(item))
        .navigationBarTitleDisplayMode(.inline)
        // A story says its own name, on a ground of its own colour under the bar.
        .toolbar {
            if story != nil {
                ToolbarItem(placement: .principal) { Color.clear.frame(width: 1, height: 1).accessibilityHidden(true) }
            }
        }
        .toolbarColorScheme(story == nil ? nil : .dark, for: .navigationBar)
        .fullScreenCover(item: $circling) { purpose in
            MobileConceptCircleScreen(card: card, purpose: purpose)
                .environment(store)
        }
        .onChange(of: store.conceptPart, initial: true) { _, request in
            guard let request, request.cardID == item.id else { return }
            store.conceptPart = nil
            openedPart = request
        }
        .task(id: [item.id, item.bodyRevision]) {
            do {
                let opened = try await MobileAnimationSiteStore.shared.page(forArtifactID: item.id, isAnimation: item.spaceKind == .animation)
                let read = isAnimation ? await opened.story(cardID: item.id, revision: item.bodyRevision) : nil
                guard !Task.isCancelled else { return }
                pageRevision = item.bodyRevision
                if read != nil, MobileSlideReview.takeAsked(item.id) { dueToken = UUID() }
                story = read
                page = opened
            }
            catch { if !Task.isCancelled { failure = error.localizedDescription } }
        }
    }

    /// A story's link: a source of the library opens here, any other address where it belongs.
    private func follow(_ url: URL) {
        if case .source(let id)? = MobileDeepLink.parse(url) {
            navigation.openRoute(.source(id, notebookID: nil))
        } else {
            openURL(url)
        }
    }
}

private struct MobileSpaceImageScreen: View {
    let item: MobileSpacePage
    @Environment(MobileSpaceStore.self) private var store
    @State private var picture: UIImage?
    @State private var failure: String?

    var body: some View {
        Group {
            if let picture {
                Image(uiImage: picture).resizable().scaledToFit()
                    .accessibilityLabel(MobileSpacePageTitle.display(item))
            } else if let failure {
                ContentUnavailableView("Image Unavailable", systemImage: "photo", description: Text(failure))
            } else {
                ProgressView()
            }
        }
        .navigationTitle(MobileSpacePageTitle.display(item))
        .navigationBarTitleDisplayMode(.inline)
        .task(id: item.bodyRevision) {
            do {
                let data = try await store.imageData(for: item.id)
                guard let image = UIImage(data: data) else {
                    throw MobileSpaceError.refused("This image could not be read.")
                }
                picture = image
            } catch {
                if !Task.isCancelled { failure = error.localizedDescription }
            }
        }
    }
}

struct MobileSpaceInlineText: View {
    let markdown: String
    var options: [MobileBoardLinkOption] = []
    @Environment(\.spaceNotebookTitles) private var notebooks
    @Environment(MobileSpaceStore.self) private var store

    var body: some View {
        Text(render())
            .multilineTextAlignment(.leading)
            .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func render() -> AttributedString {
        var result = (try? AttributedString(markdown: markdown,
            options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(markdown)
        let plain = String(result.characters)
        let matches = plain.matches(of: /foreverlm(?:-dev)?:\/\/[^\s<>"'()\[\]]+/)
        for match in matches.reversed() {
            let address = ChatSourceEvidence.trimmingTrailingLinkPunctuation(plain[match.range])
            guard let end = AttributedString.Index(address.endIndex, within: result),
                  let start = AttributedString.Index(address.startIndex, within: result) else { continue }
            let url = URL(string: String(address))
            var replacement = AttributedString(url.map(title(for:)) ?? "Missing item")
            replacement.link = url
            result.replaceSubrange(start..<end, with: replacement)
        }
        return result
    }

    private func title(for url: URL) -> String {
        switch MobileDeepLink.parse(url) {
        case .source(let id): return options.first { $0.target == .source(id) }?.title ?? "Missing source"
        case .doc(let id): return store.pages.first { $0.id == id }.map(MobileSpacePageTitle.display) ?? "Missing page"
        case .notebook(let id): return notebooks[id] ?? "Missing notebook"
        case .chat(let id): return options.first { $0.target == .chat(id) }?.title ?? "Missing chat"
        default: return "Linked item"
        }
    }

    static func missing(_ target: NotebookTaskLink.Target) -> String {
        switch target {
        case .chat: return "Missing chat"
        case .page: return "Missing page"
        case .source: return "Missing source"
        }
    }
}

struct MobileSpaceLibraryRow: View {
    let item: MobileSpaceLibraryItem
    @Environment(\.spaceNavigation) private var navigation

    var body: some View {
        Button {
            navigation.openRoute(item.route)
        } label: {
            Label(item.title, systemImage: item.symbol)
        }
        .tint(.primary)
    }
}

struct MobileSpaceIdeaListRow: View {
    let list: SpaceList
    @Environment(MobileSpaceStore.self) private var store
    @Environment(\.spaceNavigation) private var navigation
    @State private var renames = false
    @State private var deletes = false
    @State private var failure: String?

    var body: some View {
        Button {
            navigation.openPlace(.list(list.id))
        } label: {
            Label(list.name, systemImage: "lightbulb")
        }
        .tint(.primary)
        .contextMenu {
            if list.isTrashed {
                Button("Restore", systemImage: "arrow.uturn.backward") { change { try $0.updateIdeaList(list.id, trashed: false) } }
                Button("Delete Forever", systemImage: "trash.slash", role: .destructive) { deletes = true }
            } else {
                Button("Rename", systemImage: "pencil") { renames = true }
                Button("Move to Trash", systemImage: "trash", role: .destructive) { change { try $0.updateIdeaList(list.id, trashed: true) } }
            }
        }
        .sheet(isPresented: $renames) {
            MobileSpaceNameSheet(title: "Rename List", name: list.name) { name in
                try await store.writeSpaceItems { try $0.updateIdeaList(list.id, name: name) }
            }
        }
        .confirmationDialog("Delete this list forever?", isPresented: $deletes, titleVisibility: .visible) {
            Button("Delete Forever", role: .destructive) { change { try $0.deleteIdeaList(list.id) } }
        }
        .alert("Couldn\u{2019}t Save the Change", isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(failure ?? "")
        }
    }

    private func change(_ action: @escaping (inout MobileWrite) throws -> Void) {
        Task {
            do { try await store.writeSpaceItems(action) }
            catch { failure = error.localizedDescription }
        }
    }
}

struct MobileSpaceNameSheet: View {
    let title: String
    @State var name: String
    let save: (String) async throws -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var failure: String?
    @State private var saving = false

    var body: some View {
        NavigationStack {
            Form {
                TextField("Name", text: $name)
                    .submitLabel(.done)
                if let failure { Text(failure).foregroundStyle(.errorText) }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        Task {
                            saving = true
                            defer { saving = false }
                            do {
                                try await save(name)
                                dismiss()
                            } catch {
                                failure = error.localizedDescription
                            }
                        }
                    }
                    .disabled(SpaceLists.cleanedName(name) == nil)
                }
            }
            .disabled(saving)
        }
        .interactiveDismissDisabled(saving)
    }
}

private struct MobileSpaceIdeaList: View {
    let listID: String
    @Environment(MobileSpaceStore.self) private var store
    @State private var ideas: [MobileSpaceIdea]?
    @State private var editor: MobileSpaceIdea?
    @State private var failure: String?
    @State private var query = ""
    @State private var reloads: MobileReloadCoalescer?
    @State private var readVersion = 0

    var body: some View {
        List {
            if let ideas {
                let shown = ideas.filter { query.isEmpty || $0.title.localizedCaseInsensitiveContains(query) }
                ForEach(shown) { idea in
                    Button {
                        editor = idea
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            MobileSpaceInlineText(markdown: idea.title).font(.body.weight(.medium))
                            if !idea.body.isEmpty {
                                MobileSpaceInlineText(markdown: idea.body).lineLimit(2).foregroundStyle(.secondary)
                            }
                        }
                    }
                    .tint(.primary)
                }
                if shown.isEmpty { Text(query.isEmpty ? "No ideas yet" : "No matching ideas").foregroundStyle(.secondary) }
            } else if let failure {
                Text(failure).foregroundStyle(.secondary)
            } else {
                ProgressView()
            }
        }
        .navigationTitle(store.lists.list(listID)?.name ?? "Ideas")
        .searchable(text: $query, prompt: "Search ideas")
        .toolbar {
            if store.lists.list(listID)?.isTrashed == false {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("New Idea", systemImage: "plus") {
                        editor = MobileSpaceIdea(id: UUID().uuidString.lowercased(), title: "", body: "")
                    }
                }
            }
        }
        .refreshable { await reload() }
        .task {
            reloads = MobileReloadCoalescer { await reload() }
            await reload()
        }
        .onReceive(NotificationCenter.default.publisher(for: .mobileReplicaDidChange)) { _ in reloads?.changed() }
        .onDisappear {
            reloads?.cancel()
            reloads = nil
        }
        .sheet(item: $editor) { idea in
            let original = ideas?.first { $0.id == idea.id }
            MobileSpaceIdeaSheet(idea: idea, canEdit: store.lists.list(listID)?.isTrashed == false) { draft in
                try await store.writeSpaceItems { try $0.saveIdea(draft, original: original, listID: listID) }
                await reload()
            }
        }
    }

    private func reload() async {
        readVersion += 1
        let version = readVersion
        do {
            let latest = try await store.ideas(in: listID)
            if version == readVersion, !Task.isCancelled { ideas = latest }
        } catch {
            if version == readVersion, !Task.isCancelled {
                ideas = nil
                failure = error.localizedDescription
            }
        }
    }
}

private struct MobileSpaceIdeaSheet: View {
    let canEdit: Bool
    let save: (MobileSpaceIdea) async throws -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var draft: MobileSpaceIdea
    @State private var editing: Bool
    @State private var saving = false
    @State private var failure: String?
    private let opened: MobileSpaceIdea

    init(idea: MobileSpaceIdea, canEdit: Bool, save: @escaping (MobileSpaceIdea) async throws -> Void) {
        opened = idea
        self.canEdit = canEdit
        self.save = save
        _draft = State(initialValue: idea)
        _editing = State(initialValue: idea.title.isEmpty && canEdit)
    }

    var body: some View {
        NavigationStack {
            Form {
                if editing {
                    TextField("Title", text: $draft.title)
                    TextField("Notes", text: $draft.body, axis: .vertical)
                        .lineLimit(3...12)
                } else {
                    MobileSpaceInlineText(markdown: draft.title).font(.headline)
                    if !draft.body.isEmpty { MobileSpaceInlineText(markdown: draft.body) }
                }
                if let failure { Text(failure).foregroundStyle(.errorText) }
            }
            .navigationTitle("Idea")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(editing ? "Cancel" : "Done") { dismiss() } }
                if canEdit {
                    ToolbarItem(placement: .confirmationAction) {
                        if editing {
                            Button("Save") {
                                Task {
                                    saving = true
                                    defer { saving = false }
                                    do {
                                        try await save(draft)
                                        dismiss()
                                    } catch {
                                        failure = error.localizedDescription
                                    }
                                }
                            }
                            .disabled(MobileSpaceListing.cleanedTitle(draft.title) == nil)
                        } else {
                            Button("Edit") { editing = true }
                        }
                    }
                }
            }
            .disabled(saving)
        }
        // A swipe never throws away what was typed; Cancel does.
        .interactiveDismissDisabled(saving || draft != opened)
    }
}

// MARK: - Concept review

/// A quiz can receive more than one tap while a replica transaction is in flight.
/// Keep the first uncommitted grade and any later taps in order until Retry succeeds.
@MainActor @Observable
final class MobileConceptGradeQueue {
    private let store: MobileModelPreferenceStore
    private var pending: [MobileConceptGrade] = []
    @ObservationIgnored private(set) var saving: Task<Void, Never>?
    private(set) var failed = false
    var hasPending: Bool { !pending.isEmpty }

    init(store: MobileModelPreferenceStore = .shared) {
        self.store = store
    }

    func enqueue(_ result: MobileConceptGrade) {
        pending.append(result)
        if saving == nil && !failed { saving = Task { await drain() } }
    }

    func retry() {
        guard failed else { return }
        failed = false
        saving = Task { await drain() }
    }

    private func drain() async {
        defer { saving = nil }
        while let result = pending.first {
            do {
                try await store.recordConceptGrade(result)
                pending.removeFirst()
            } catch {
                Logger(subsystem: "com.foreverlm.mobile", category: "ConceptQuiz")
                    .error("Saving a concept quiz grade failed: \(error.localizedDescription, privacy: .private)")
                failed = true
                return
            }
        }
    }
}

/// One by One, Picture It First and Quiz over the cards in this pass.
struct MobileConceptReviewView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(MobileSpaceStore.self) private var spaceStore
    let review: ConceptReview
    /// Opens a source a card is about, in the Reader. One by One shows a card's sources only
    /// where this is given; the pass closes first.
    let openSource: ((String) -> Void)?

    @State private var index = 0
    @State private var queue: [ConceptReview.Card] = []
    @State private var revealed = false
    @State private var held = 0
    @State private var grades = MobileConceptGradeQueue()
    @State private var confirmDiscard = false
    /// One by One's cards: the review's, and any card opened from a link or
    /// drawn here that it did not hold, put after the card shown.
    @State private var lookCards: [ConceptReview.Card]
    /// The set or source One by One is going through now, by name.
    @State private var lookHeading: String?
    /// The cards the learner went deeper from, the last one last (`ConceptWeb.strips`).
    @State private var trail: [String] = []
    /// The pass as it was before going deeper: a card of it is gone back to among its own cards.
    @State private var pass: Pass?
    /// A new one draws the pager afresh, so it opens at the card asked for.
    @State private var levelID = UUID()
    /// The web of the card on screen, as a map.
    @State private var showsMap = false
    /// The sheet to circle on, over the card it was opened from.
    @State private var circling: Circling?
    /// Each card's own background, once its page is drawn (`MobileAnimationPageWebView.onPageColor`).
    @State private var pageColors: [String: UIColor] = [:]
    /// The cards that are stories of their own: a swipe goes through the story, not the pass.
    @State private var stories: Set<String> = []
    @Environment(\.openURL) private var openURL
    @Environment(\.colorScheme) private var colorScheme

    private struct Pass {
        let cards: [ConceptReview.Card]
        let heading: String?
    }

    private struct Circling: Identifiable {
        let card: ConceptReview.Card
        let purpose: MobileConceptCirclePurpose
        var id: String { card.id + purpose.rawValue }
    }

    /// A pass a story's last page starts over the same cards: Quiz or Picture It First.
    @State private var testing: ConceptReview?

    init(review: ConceptReview, openSource: ((String) -> Void)? = nil) {
        self.review = review
        self.openSource = openSource
        _lookCards = State(initialValue: review.cards)
        _lookHeading = State(initialValue: review.heading)
    }

    /// A page that is a concept card to go through: an animation that is
    /// neither trashed, hidden nor a draft.
    static func isCard(_ page: MobileSpacePage) -> Bool {
        MobileSpaceListing.isConceptCard(page)
    }

    /// Every card, in the order Concepts lists them: a source's cards
    /// together and in the order they explain it (the order chosen for the
    /// source, where one was), the source explained last first
    /// (`ConceptOrder`).
    /// Home shows them this way, newest explanation first; Concepts itself puts the sets first
    /// (`MobileSpaceListing.conceptOrdered`).
    static func cards(in pages: [MobileSpacePage], chosen: ConceptOrder.Chosen = [:]) -> [ConceptReview.Card] {
        ConceptOrder.listing(MobileSpaceListing.conceptRefs(in: pages), chosen: chosen)
            .map { ConceptReview.Card(id: $0.id, title: $0.title) }
    }

    var body: some View {
        NavigationStack {
            Group {
                switch review.mode {
                case .look: look
                case .recall: recall
                case .quiz: quiz
                }
            }
            .fullScreenCover(item: $testing) { pass in
                MobileConceptReviewView(review: pass, openSource: openSource)
                    .environment(spaceStore)
            }
            .navigationTitle(modeTitle)
            .navigationBarTitleDisplayMode(.inline)
            // One by One has no bar over the card (product owner, 2026-12-25: "The top bar i
            // don't like and don't want to show by default"): Done, Change and Circle are at its
            // foot. A card in a web has the rows of cards around it there (2026-12-26: "i am
            // looking for this at the top"). A quiz keeps its bar.
            .toolbar(review.mode == .look ? .hidden : .automatic, for: .navigationBar)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                VStack(spacing: 0) {
                    MobileConceptDrawingBanner(open: review.mode == .look ? { show($0) } : nil)
                    if review.mode == .look {
                        lookFoot
                    }
                }
            }
            .background {
                if let lookColor { Color(uiColor: lookColor).ignoresSafeArea() }
            }
            .toolbar {
                // A pass through one source's cards names the source under the mode.
                if let heading = review.heading {
                    ToolbarItem(placement: .principal) {
                        VStack(spacing: 0) {
                            Text(modeTitle)
                                .font(.subheadline.weight(.semibold))
                            Text(heading)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        .accessibilityElement(children: .combine)
                        .accessibilityIdentifier("concepts.review.heading")
                    }
                }
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") {
                        if grades.failed { confirmDiscard = true } else { dismiss() }
                    }
                    .disabled(grades.hasPending && !grades.failed)
                    .confirmationDialog("Discard unsaved grades?", isPresented: $confirmDiscard, titleVisibility: .visible) {
                        Button("Discard", role: .destructive) { dismiss() }
                        Button("Cancel", role: .cancel) {}
                    }
                }
                ToolbarItem(placement: .primaryAction) {
                    Text(progress).foregroundStyle(.secondary).monospacedDigit().fixedSize()
                }
            }
        }
        .interactiveDismissDisabled(grades.hasPending)
        .fullScreenCover(item: $circling) { circling in
            MobileConceptCircleScreen(card: circling.card, purpose: circling.purpose)
                .environment(spaceStore)
        }
        .sheet(isPresented: $showsMap) {
            if let card = shownCard, let root = web.home(of: card.id).flatMap({ web.root(of: $0.id) }) {
                MobileConceptWebMap(web: web, root: root, openCard: card.id) { cardID in
                    showsMap = false
                    if let set = web.home(of: cardID) { enter(set, at: cardID, trail: []) }
                }
            }
        }
        .onAppear { queue = review.cards }
    }

    // MARK: Going deeper

    private var web: ConceptWeb {
        MobileSpaceListing.conceptWeb(in: spaceStore.pages, sets: spaceStore.conceptSets)
    }

    private var cardTitles: [String: String] {
        Dictionary(MobileSpaceListing.conceptRefs(in: spaceStore.pages).map { ($0.id.lowercased(), $0.title) },
                   uniquingKeysWith: { first, _ in first })
    }

    /// The card on screen; on the page after the last, the last.
    private var shownCard: ConceptReview.Card? {
        lookCards.indices.contains(index) ? lookCards[index] : lookCards.last
    }

    /// Goes through `set` from `cardID`, reached by way of the cards in `openers`.
    private func enter(_ set: ConceptSet, at cardID: String, trail openers: [String]) {
        func position(in cards: [ConceptReview.Card]) -> Int? {
            cards.firstIndex { $0.id.lowercased() == cardID.lowercased() }
        }
        if trail.isEmpty, pass == nil { pass = Pass(cards: lookCards, heading: lookHeading) }
        trail = openers
        // The pass the learner came with, where the card is one of its own: it can run on past
        // the set.
        if openers.isEmpty, let pass, let start = position(in: pass.cards) {
            turn(to: pass.cards, at: start, heading: pass.heading)
            self.pass = nil
            return
        }
        let titles = cardTitles
        let cards = set.cardIDs.compactMap { id in titles[id.lowercased()].map { ConceptReview.Card(id: id, title: $0) } }
        guard let start = position(in: cards) else { return }
        turn(to: cards, at: start, heading: set.name)
    }

    /// The rows over the card on screen.
    private var strips: [ConceptWeb.Strip] {
        shownCard.map { web.strips(of: $0.id, trail: trail) } ?? []
    }

    /// The card this set was gone into from, with its row.
    private var above: (card: String, strip: ConceptWeb.Strip)? {
        strips.last { $0.place == .path }.flatMap { strip in strip.cardID.map { ($0, strip) } }
    }

    private func turn(to cards: [ConceptReview.Card], at start: Int, heading: String?) {
        // The cards already on screen: only the one shown changes.
        if cards == lookCards {
            withAnimation { index = start }
            return
        }
        withAnimation(.easeInOut(duration: 0.2)) {
            lookCards = cards
            index = start
            lookHeading = heading
            levelID = UUID()
        }
    }

    /// The card's own background around it, so the card and its foot read as one page. Only
    /// where it suits the appearance the words over it are drawn for: a light card in Dark
    /// Mode keeps the system's background.
    private var lookColor: UIColor? {
        guard review.mode == .look, lookCards.indices.contains(index),
              let color = pageColors[lookCards[index].id] else { return nil }
        var (red, green, blue): (CGFloat, CGFloat, CGFloat) = (0, 0, 0)
        guard color.getRed(&red, green: &green, blue: &blue, alpha: nil) else { return nil }
        let brightness = 0.299 * red + 0.587 * green + 0.114 * blue
        return (brightness > 0.5) == (colorScheme == .light) ? color : nil
    }

    /// Done, and what should change on the card shown.
    private var lookFoot: some View {
        HStack(alignment: .bottom, spacing: 8) {
            Button { dismiss() } label: {
                Image(systemName: "xmark")
                    .font(.body.weight(.semibold))
                    .frame(width: 48, height: 48)
                    .background(Circle().fill(.regularMaterial))
                    .overlay(Circle().strokeBorder(Color.primary.opacity(0.1)))
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Done")
            .accessibilityIdentifier("concepts.review.done")
            if showsStory {
                stepButton("chevron.left", to: index - 1, label: "Previous Concept")
                stepButton("chevron.right", to: index + 1, label: "Next Concept")
            }
            if lookCards.indices.contains(index) {
                let card = lookCards[index]
                MobileConceptChangeBar(card: card, place: progress) { circling = Circling(card: card, purpose: $0) }
                    .id(card.id)
            } else {
                Spacer(minLength: 0)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    /// To the concept before or after a story, where a swipe stays inside the story.
    private func stepButton(_ symbol: String, to target: Int, label: String) -> some View {
        let isThere = target >= 0 && target < lookCards.count + (lookHeading == nil ? 0 : 1)
        return Button { withAnimation { index = target } } label: {
            Image(systemName: symbol)
                .font(.body.weight(.semibold))
                .frame(width: 48, height: 48)
                .background(Circle().fill(.regularMaterial))
                .overlay(Circle().strokeBorder(Color.primary.opacity(0.1)))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .disabled(!isThere)
        .opacity(isThere ? 1 : 0.4)
        .accessibilityLabel(label)
    }

    private var modeTitle: String {
        review.mode == .look ? "Concepts" : ConceptReview.title(review.mode)
    }

    private var progress: String {
        switch review.mode {
        case .look: return "\(min(index + 1, lookCards.count)) of \(lookCards.count)"
        case .quiz: return "\(min(index + 1, review.cards.count)) of \(review.cards.count)"
        case .recall: return "\(held) of \(review.cards.count)"
        }
    }

    /// The card's body as the phone holds it now: a change made here, or its Undo, draws the page again.
    private func revision(of cardID: String) -> String? {
        spaceStore.pages.first { $0.id == cardID }?.bodyRevision
    }

    /// One by One turns to `cardID`: a card it holds, or one it does not
    /// (drawn just now), put after the card shown.
    private func show(_ cardID: String) {
        if let offset = lookCards.firstIndex(where: { $0.id == cardID }) {
            withAnimation { index = offset }
            return
        }
        // A card in another set is shown in that set, with the way back.
        if let home = web.home(of: cardID) {
            // Under the card shown, the way down to it is kept.
            let below = strips.first { $0.place == .below && $0.set.id == home.id }
            enter(home, at: cardID, trail: below?.openers ?? [])
            return
        }
        guard let card = Self.cards(in: spaceStore.pages).first(where: { $0.id == cardID }) else { return }
        let position = lookCards.isEmpty ? 0 : min(index + 1, lookCards.count)
        lookCards.insert(card, at: position)
        withAnimation { index = position }
    }

    /// One card at a time with every part it marks covered; the page asks
    /// each part's question and uncovers it on a tap, and each grade
    /// schedules that part. Previous and Next rather than a swipe, so the
    /// page's own taps stay the page's.
    @ViewBuilder
    private var quiz: some View {
        if review.cards.indices.contains(index) {
            let card = review.cards[index]
            VStack(spacing: 8) {
                MobileConceptCardPage(cardID: card.id, onRecall: { page, figure, grade in
                    grades.enqueue(MobileConceptGrade(artifactID: card.id, page: page, figureID: figure, grade: grade, at: Date()))
                })
                .id(card.id)
                .allowsHitTesting(!grades.failed)
                HStack {
                    if grades.failed {
                        Text("Grade not saved")
                        Spacer()
                        Button("Retry") { grades.retry() }
                    } else {
                        Button("Previous") { index -= 1 }
                            .disabled(index == 0 || grades.hasPending)
                        Spacer()
                        if grades.hasPending {
                            ProgressView("Saving grade")
                        } else {
                            Text(card.title)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        Spacer()
                        Button(index + 1 < review.cards.count ? "Next" : "Finish") {
                            if index + 1 < review.cards.count { index += 1 } else { dismiss() }
                        }
                        .disabled(grades.hasPending)
                    }
                }
                .padding(.horizontal)
                .padding(.bottom, 12)
            }
        } else {
            ContentUnavailableView("No concepts yet", systemImage: "rectangle.stack")
        }
    }

    /// One card a page, swiped through: the picture, what it shows in words, the sources it is
    /// about (each opening in the Reader, which closes the pass), the cards it is linked to and
    /// where it stands in the pass; its name is in the lasso's menu, since most pages open with it.
    /// A pass through one set's or one source's cards ends on a page that offers to be tested on them (product owner, 2026-12-20: "for each one i need the ability to get quizzed
    /// on it too"; "the text and context behind the picture and the associated sources have to be
    /// shown; also on iphone and ipad").
    ///
    /// Over a card in a web are the rows of cards that lead to it and on from it.
    private var look: some View {
        let strips = strips
        let isWeb = strips.count > 1 || strips.contains { !$0.leads.isEmpty }
        return GeometryReader { proxy in
            VStack(spacing: 0) {
                if !showsStory {
                    MobileConceptWebRows(strips: strips, maxHeight: proxy.size.height * ConceptWebRowMetrics.share,
                                         showWeb: isWeb ? { showsMap = true } : nil) { cardID, strip in
                        enter(strip.set, at: cardID, trail: strip.openers)
                    }
                }
                pager(isUnderRows: !strips.isEmpty)
            }
        }
    }

    /// The card on screen is a story.
    private var showsStory: Bool {
        lookCards.indices.contains(index) && stories.contains(lookCards[index].id)
    }

    /// A story's link: a source opens in the Reader, which closes the pass, as a card's source does.
    private func follow(_ url: URL) {
        if case .source(let id)? = MobileDeepLink.parse(url), let openSource {
            dismiss()
            openSource(id)
        } else {
            openURL(url)
        }
    }

    private func pager(isUnderRows: Bool) -> some View {
        TabView(selection: $index) {
            ForEach(Array(lookCards.enumerated()), id: \.element.id) { offset, card in
                VStack(spacing: 8) {
                    MobileConceptCardPage(cardID: card.id, revision: revision(of: card.id),
                                          onPageColor: { pageColors[card.id] = $0 },
                                          onStory: { stories.insert(card.id) }, openStoryLink: { follow($0) })
                    // A story says its own words and names its own sources.
                    if !stories.contains(card.id) {
                        MobileConceptPointLine(cardID: card.id, revision: revision(of: card.id))
                        if let openSource {
                            MobileConceptSourceLine(cardID: card.id) { sourceID in
                                dismiss()
                                openSource(sourceID)
                            }
                        }
                        MobileConceptLinkStrip(cardID: card.id) { show($0) }
                        // The card's own row says where it stands.
                        if !isUnderRows {
                            Text("\(offset + 1) of \(lookCards.count)")
                                .font(.caption)
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .background(MobilePagerHold(isHeld: showsStory && offset == index))
                .tag(offset)
            }
            if lookHeading != nil, !lookCards.isEmpty {
                lookEnd.tag(lookCards.count)
            }
        }
        .tabViewStyle(.page(indexDisplayMode: .never))
        .id(levelID)
    }

    /// The page after a story's last card: the story's name, and a test on the cards just seen.
    /// After a deeper set, the way back up comes first.
    private var lookEnd: some View {
        VStack(spacing: 14) {
            Spacer()
            Text(lookHeading ?? "")
                .font(.title2.weight(.semibold))
                .multilineTextAlignment(.center)
            Text(lookCards.count == 1 ? "1 card" : "\(lookCards.count) cards")
                .foregroundStyle(.secondary)
            VStack(spacing: 10) {
                if let above {
                    Button { enter(above.strip.set, at: above.card, trail: above.strip.openers) } label: {
                        Text("Back to \u{201C}\(cardTitles[above.card.lowercased()] ?? above.strip.set.name)\u{201D}")
                            .lineLimit(2)
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.mainAction)
                    .accessibilityIdentifier("concepts.story.back")
                    quizButton.buttonStyle(.bordered)
                } else {
                    quizButton.buttonStyle(.mainAction)
                }
                Button {
                    testing = ConceptReview(cards: lookCards, mode: .recall, heading: lookHeading)
                } label: {
                    Text(ConceptReview.title(.recall)).frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .accessibilityIdentifier("concepts.story.recall")
                Button("Start Over") { withAnimation { index = 0 } }
                    .frame(minHeight: MobileDesign.Metrics.minimumTouchTarget)
                    .accessibilityIdentifier("concepts.story.again")
            }
            .controlSize(.large)
            .frame(maxWidth: 320)
            .padding(.top, 8)
            Spacer()
        }
        .padding(.horizontal, 28)
        .accessibilityIdentifier("concepts.story.end")
    }

    private var quizButton: some View {
        Button {
            testing = ConceptReview(cards: lookCards, mode: .quiz, heading: lookHeading)
        } label: {
            Text(ConceptReview.title(.quiz)).frame(maxWidth: .infinity)
        }
        .accessibilityIdentifier("concepts.story.quiz")
    }

    @ViewBuilder
    private var recall: some View {
        if let card = queue.first {
            if revealed {
                VStack(spacing: 12) {
                    MobileConceptCardPage(cardID: card.id)
                        .id(card.id)
                    MobileConceptPointLine(cardID: card.id)
                        .id(card.id)
                    HStack(spacing: 12) {
                        Button("Not Yet") { grade(holdsIt: false) }
                            .buttonStyle(.bordered)
                            .frame(maxWidth: .infinity)
                        Button("Had It") { grade(holdsIt: true) }
                            .buttonStyle(.mainAction)
                            .frame(maxWidth: .infinity)
                    }
                    .controlSize(.large)
                    .padding([.horizontal, .bottom])
                }
            } else {
                VStack(spacing: 18) {
                    Spacer()
                    Text(card.title)
                        .font(.title.weight(.semibold))
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 28)
                    Text("Picture it, then show it.")
                        .foregroundStyle(.secondary)
                    Button("Show") { revealed = true }
                        .buttonStyle(.mainAction)
                        .controlSize(.large)
                    Spacer()
                }
            }
        } else {
            ContentUnavailableView {
                Label(review.cards.isEmpty ? "No concepts yet" : "All \(review.cards.count) pictured", systemImage: "checkmark.circle")
            } actions: {
                Button("Done") { dismiss() }
            }
        }
    }

    private func grade(holdsIt: Bool) {
        if holdsIt { held += 1 }
        queue = ConceptReview.queue(after: queue, holdsIt: holdsIt)
        revealed = false
    }
}

/// One concept card's page, read from the synced animation as its Space row opens it.
private struct MobileConceptCardPage: View {
    let cardID: String
    /// The card's body revision where the screen follows it: a new one opens the page again, at
    /// the same address, in a new web view. A quiz leaves it out, so a card changed on another
    /// device does not cover its parts again halfway.
    var revision: String? = nil
    var onPageColor: ((UIColor) -> Void)? = nil
    /// Opens the page with every marked part covered (`?recall=*`), each grade
    /// recorded in the concept's synced schedule.
    var onRecall: ((String, String, SiteRecallGrade) -> Void)? = nil
    /// Told once when the card turns out to be a story, which is then shown as one.
    var onStory: (() -> Void)? = nil
    /// Opens a source, or another address, a story's card links.
    var openStoryLink: ((URL) -> Void)? = nil
    @State private var page: MobileAnimationSiteStore.Page?
    @State private var pageRevision: String?
    @State private var story: ConceptStorySite?
    @Environment(\.openURL) private var openURL
    @State private var failure: String?

    var body: some View {
        Group {
            if let page, let onRecall, case .local(let url) = page {
                MobileAnimationPageWebView(page: .local(LocalSiteServing.quizURL(url)), onRecall: onRecall, scrolls: true)
            } else if let story {
                ConceptStoryView(site: story, reviewHost: MobileSlideReview.host(cardID: cardID, title: story.map.story.title)) { url in
                    if let openStoryLink { openStoryLink(url) } else { openURL(url) }
                }
                .id(story.revision)
            } else if let page {
                MobileAnimationPageWebView(page: page, scrolls: true, onPageColor: onPageColor)
                    .id(pageRevision)
            } else if let failure {
                ContentUnavailableView("Concept Unavailable", systemImage: "play.rectangle", description: Text(failure))
            } else {
                ProgressView()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task(id: [cardID, revision]) {
            do {
                let opened = try await MobileAnimationSiteStore.shared.page(forArtifactID: cardID, isAnimation: true)
                // A quiz covers parts of the page itself.
                let read = onRecall == nil ? await opened.story(cardID: cardID, revision: revision) : nil
                guard !Task.isCancelled else { return }
                pageRevision = revision
                story = read
                if read != nil { onStory?() }
                page = opened
                MobileConceptLinkStore.shared.shown(cardID)
            } catch { if !Task.isCancelled { failure = error.localizedDescription } }
        }
    }
}

/// Holds the pager it is in still while `isHeld`, so a swipe is the page's own.
private struct MobilePagerHold: UIViewRepresentable {
    let isHeld: Bool

    func makeUIView(context: Context) -> Hold { Hold() }

    func updateUIView(_ view: Hold, context: Context) {
        view.isHeld = isHeld
        view.apply()
    }

    static func dismantleUIView(_ view: Hold, coordinator: ()) {
        view.isHeld = false
        view.apply()
    }

    final class Hold: UIView {
        var isHeld = false
        private weak var held: UIScrollView?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            apply()
        }

        func apply() {
            guard isHeld, window != nil else {
                held?.isScrollEnabled = true
                held = nil
                return
            }
            var view = superview
            while let next = view {
                if let pager = next as? UIScrollView, pager.isPagingEnabled {
                    pager.isScrollEnabled = false
                    held = pager
                    return
                }
                view = next.superview
            }
        }
    }
}

// MARK: - A source's concept cards

/// The sentence or two a card was saved with, under its picture: what the
/// picture shows, in words, so a card drawn with labels alone still makes its
/// point (product owner, 2026-12-20: "there still has to be some relevant
/// text; either besides the image or inside the image ... but it can't be a
/// 'wall of text'"). A few lines at most; nothing is drawn for a card that
/// keeps none, and a quiz leaves it out, since it would answer the covered
/// parts.
struct MobileConceptPointLine: View {
    let cardID: String
    /// The card's body revision where the screen knows it: the words are read
    /// again after the card changes.
    var revision: String? = nil
    /// Room above and below the words, where the screen stacks without
    /// spacing; none is taken by a card that has no words.
    var margin: CGFloat = 0
    @State private var point: String?

    var body: some View {
        VStack(spacing: 0) {
            if let point {
                Text(point)
                    .font(.callout)
                    .multilineTextAlignment(.center)
                    .lineLimit(5)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: 640)
                    .padding(.horizontal)
                    .padding(.vertical, margin)
                    .accessibilityIdentifier("concept.point")
            }
        }
        .frame(maxWidth: .infinity)
        .task(id: cardID + "\n" + (revision ?? "")) {
            let read = await MobileAnimationSiteStore.shared.conceptPoint(forArtifactID: cardID)
            if !Task.isCancelled, read != point { point = read }
        }
    }
}

/// Where an open card stands in its set, or (a card in no set) among the cards
/// about its source, with the card before and the card after one tap away, so
/// an explanation in several cards is read in order. Nothing for a card that
/// is alone there.
struct MobileConceptStepper: View {
    let cardID: String
    let open: (String) -> Void
    @Environment(MobileSpaceStore.self) private var spaceStore

    /// A card's place in the run it is stepped through, and what the run is called.
    struct Standing: Equatable {
        let index: Int
        let count: Int
        let previous: String?
        let next: String?
        /// The set's name, or the source's where this phone holds it.
        let name: String?
        /// "in" a set, "about" a source: the word the spoken label joins the name with.
        let joiner: String
    }

    /// The set a card is in comes first: its cards are a taught order across sources. A set of one
    /// card, and a card in no set, fall back to the card's source.
    static func standing(of cardID: String, cards: [ConceptCardRef], sets: [ConceptSet], chosen: ConceptOrder.Chosen,
                         sourceTitles: [String: String]) -> Standing? {
        if let place = MobileSpaceListing.conceptSetPlace(of: cardID, among: cards, sets: sets), place.count > 1 {
            return Standing(index: place.index, count: place.count, previous: place.previous, next: place.next,
                            name: place.set.name, joiner: "in")
        }
        guard let place = ConceptOrder.place(of: cardID, in: cards, chosen: chosen) else { return nil }
        return Standing(index: place.index, count: place.count, previous: place.previous, next: place.next,
                        name: sourceTitles[place.sourceID], joiner: "about")
    }

    var body: some View {
        let stands = Self.standing(of: cardID, cards: MobileSpaceListing.conceptRefs(in: spaceStore.pages),
                                   sets: spaceStore.conceptSets, chosen: spaceStore.conceptOrder,
                                   sourceTitles: spaceStore.conceptSourceTitles)
        VStack(spacing: 0) {
            if let stands {
                let source = stands.name
                HStack(spacing: 2) {
                    step("chevron.left", to: stands.previous, label: "Previous Card", identifier: "concept.step.previous")
                    Text("\(stands.index + 1) of \(stands.count)")
                        .font(.footnote.weight(.medium))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .accessibilityLabel(source.map { "Card \(stands.index + 1) of \(stands.count) \(stands.joiner) \($0)" }
                                            ?? "Card \(stands.index + 1) of \(stands.count)")
                    step("chevron.right", to: stands.next, label: "Next Card", identifier: "concept.step.next")
                    if let source {
                        Text(source)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .accessibilityHidden(true)
                    }
                }
                .padding(.horizontal)
                .accessibilityElement(children: .contain)
            }
        }
    }

    private func step(_ symbol: String, to cardID: String?, label: String, identifier: String) -> some View {
        Button {
            if let cardID { open(cardID) }
        } label: {
            Image(systemName: symbol)
                .font(.footnote.weight(.semibold))
                .frame(width: MobileDesign.Metrics.minimumTouchTarget, height: MobileDesign.Metrics.minimumTouchTarget)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(cardID == nil ? .tertiary : .primary)
        .disabled(cardID == nil)
        .accessibilityLabel(label)
        .accessibilityIdentifier(identifier)
    }
}

/// The rows over an open card of a web (`ConceptWebRows`), with the pictures this phone made of
/// each card's page (`MobileConceptThumbnails`).
struct MobileConceptWebRows: View {
    let strips: [ConceptWeb.Strip]
    let maxHeight: CGFloat
    var showWeb: (() -> Void)? = nil
    let open: (String, ConceptWeb.Strip) -> Void
    @Environment(MobileSpaceStore.self) private var spaceStore

    var body: some View {
        if !strips.isEmpty {
            let pages = Dictionary(spaceStore.pages.lazy.filter(MobileSpaceListing.isConceptCard).map { ($0.id.lowercased(), $0) },
                                   uniquingKeysWith: { first, _ in first })
            ConceptWebRows(strips: strips, maxHeight: maxHeight, titles: pages.mapValues(MobileSpacePageTitle.display),
                           showWeb: showWeb, open: { id, strip in open(pages[id.lowercased()]?.id ?? id, strip) }) { id, number in
                MobileConceptThumbnail(cardID: pages[id.lowercased()]?.id ?? id, revision: pages[id.lowercased()]?.bodyRevision,
                                       number: number)
            }
        }
    }
}

/// One card's page as a small picture; its number, in a row that has them, until the picture is ready.
private struct MobileConceptThumbnail: View {
    let cardID: String
    let revision: String?
    var number: Int?
    private let thumbnails = MobileConceptThumbnails.shared

    var body: some View {
        let key = MobileConceptThumbnails.key(cardID: cardID, revision: revision)
        Color.clear
            .overlay {
                if let image = thumbnails.images[key] {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                } else if let number {
                    Text("\(number)")
                        .font(.caption2.weight(.medium))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
            }
            .onAppear { thumbnails.request(cardID: cardID, revision: revision, number: number ?? 0) }
            .onChange(of: key) { _, _ in thumbnails.request(cardID: cardID, revision: revision, number: number ?? 0) }
            .onDisappear { thumbnails.withdraw(key) }
    }
}

/// A whole web as a map (`ConceptCardMap`): every card a small picture, each set in a box under
/// the card it opens from.
struct MobileConceptWebMap: View {
    let web: ConceptWeb
    let root: ConceptSet
    /// The card on screen.
    let openCard: String?
    let open: (String) -> Void
    @Environment(MobileSpaceStore.self) private var spaceStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let pages = Dictionary(spaceStore.pages.lazy.filter(MobileSpaceListing.isConceptCard).map { ($0.id.lowercased(), $0) },
                               uniquingKeysWith: { first, _ in first })
        NavigationStack {
            ConceptCardMap(cards: web.map(of: root.id), openCard: openCard, titles: pages.mapValues(MobileSpacePageTitle.display),
                           open: open,
                           picture: { id in
                               MobileConceptThumbnail(cardID: pages[id.lowercased()]?.id ?? id, revision: pages[id.lowercased()]?.bodyRevision)
                           },
                           rowMenu: { _ in EmptyView() })
                .navigationTitle(root.name)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } }
                }
        }
        .presentationDetents([.large])
        .accessibilityIdentifier("concepts.web.mapSheet")
    }
}

/// The sources a card is about, under its picture, each one tap from the
/// Reader: where the picture came from (product owner, 2026-12-20: "the text
/// and context behind the picture and the associated sources have to be
/// shown; also on iphone and ipad"). Side by side while they fit, else a row
/// to scroll. Nothing for a card about no source this phone can name.
struct MobileConceptSourceLine: View {
    let cardID: String
    let open: (String) -> Void
    @Environment(MobileSpaceStore.self) private var spaceStore

    var body: some View {
        let sources = MobileSpaceListing.conceptSources(ofCard: cardID, in: spaceStore.pages,
                                                        titles: spaceStore.conceptSourceTitles)
        VStack(spacing: 0) {
            if !sources.isEmpty {
                ViewThatFits(in: .horizontal) {
                    chips(sources)
                    ScrollView(.horizontal, showsIndicators: false) { chips(sources) }
                }
            }
        }
        .frame(maxWidth: .infinity)
    }

    private func chips(_ sources: [MobileSpaceListing.ConceptCardSource]) -> some View {
        HStack(spacing: 8) {
            ForEach(sources) { source in
                Button { open(source.id) } label: {
                    Label(source.title, systemImage: "doc.text")
                        .font(.footnote)
                        .lineLimit(1)
                        .frame(maxWidth: 260)
                        .fixedSize(horizontal: true, vertical: false)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(Color.primary.opacity(0.06), in: Capsule())
                        .frame(minHeight: MobileDesign.Metrics.minimumTouchTarget)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .accessibilityLabel("Source: \(source.title)")
                .accessibilityHint("Opens the source")
                .accessibilityIdentifier("concept.source.\(source.id)")
            }
        }
        .padding(.horizontal)
    }
}

/// A set of concept cards in Concepts: one row for the whole story, not a row
/// a card. A tap opens it to swipe through card by card; Quiz tests on its
/// cards alone, and a long press offers Picture It First too.
struct MobileConceptSetRow: View {
    let section: MobileSpaceListing.ConceptSetSection
    let start: (ConceptReview.Mode) -> Void

    var body: some View {
        HStack(spacing: 8) {
            Button { start(.look) } label: {
                HStack(spacing: 12) {
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(Color.primary.opacity(0.07))
                        .overlay {
                            Image(systemName: "rectangle.stack")
                                .font(.system(size: 15, weight: .medium))
                                .foregroundStyle(.secondary)
                        }
                        .frame(width: 34, height: 34)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(section.title)
                            .font(.body)
                            .foregroundStyle(.primary)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                        Text(section.countText)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            // Plain, so the name stays the text's colour: a borderless button tints it.
            .buttonStyle(.plain)
            .accessibilityLabel("\(section.title), \(section.countText)")
            .accessibilityHint("Swipe through the cards")
            Button(ConceptReview.title(.quiz)) { start(.quiz) }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .accessibilityLabel("Quiz on \(section.title)")
                .accessibilityIdentifier("space.concepts.set.\(section.id).quiz")
        }
        .padding(.vertical, 2)
        .contextMenu {
            Button(ConceptReview.title(.look), systemImage: "rectangle.stack") { start(.look) }
            Button(ConceptReview.title(.recall), systemImage: "eye.slash") { start(.recall) }
            Button(ConceptReview.title(.quiz), systemImage: "questionmark.square.dashed") { start(.quiz) }
        }
        .accessibilityIdentifier("space.concepts.set.\(section.id)")
    }
}

/// The source Concepts is narrowed to, at the head of its list: its name, how
/// many cards explain it, a tap to pick another and a button to list every
/// card again.
struct MobileConceptSourceRow: View {
    let source: MobileSpaceListing.ConceptSource
    let change: () -> Void
    let clear: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Button(action: change) {
                HStack(spacing: 12) {
                    Image(systemName: "line.3.horizontal.decrease")
                        .foregroundStyle(.secondary)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(source.title)
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(.primary)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                        Text(source.count == 1 ? "1 concept" : "\(source.count) concepts, in order")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("Source: \(source.title)")
            .accessibilityHint("Picks another source")
            .accessibilityIdentifier("space.concepts.source.shown")
            Button(action: clear) {
                Image(systemName: "xmark.circle.fill")
                    .foregroundStyle(.tertiary)
                    .frame(width: MobileDesign.Metrics.minimumTouchTarget, height: MobileDesign.Metrics.minimumTouchTarget)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("Show all concepts")
            .accessibilityIdentifier("space.concepts.source.clear")
        }
    }
}

/// Picks the source Concepts is narrowed to: the sources that have cards, the
/// one explained last first, searched by name. A list to search rather than a
/// menu, since a library's cards are about a hundred sources.
struct MobileConceptSourcePicker: View {
    let sources: [MobileSpaceListing.ConceptSource]
    let selected: String?
    let choose: (String?) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""

    private var matches: [MobileSpaceListing.ConceptSource] {
        let words = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return words.isEmpty ? sources : sources.filter { $0.title.localizedCaseInsensitiveContains(words) }
    }

    var body: some View {
        let matches = matches
        NavigationStack {
            List {
                if query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    row(id: nil, title: "All Sources", detail: nil)
                        .accessibilityIdentifier("concept.source.all")
                }
                ForEach(matches) { source in
                    row(id: source.id, title: source.title, detail: source.count == 1 ? "1 concept" : "\(source.count) concepts")
                        .accessibilityIdentifier("concept.source.\(source.id)")
                }
            }
            .overlay {
                if matches.isEmpty { ContentUnavailableView.search(text: query) }
            }
            .navigationTitle("Source")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search sources")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
    }

    private func row(id: String?, title: String, detail: String?) -> some View {
        Button {
            choose(id)
            dismiss()
        } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .foregroundStyle(.primary)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                    if let detail {
                        Text(detail)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 0)
                if id == selected {
                    Image(systemName: "checkmark")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(.tint)
                        .accessibilityHidden(true)
                }
            }
            .contentShape(Rectangle())
        }
        .accessibilityAddTraits(id == selected ? .isSelected : [])
    }
}

// MARK: - Home's concepts

/// Home's Concepts tab: the concept cards as pictures, the source explained
/// last first and its cards in the order they explain it, with nothing
/// else on the page (product owner, 2026-12-18: "i want these visual cards to
/// be way more central to the app"; 2026-12-20: "concept cards should be on a
/// separate tab from the main chat"). One picture across a phone, a grid on a
/// wider screen. A tap goes through them One by One from that card; Review
/// offers One by One, Picture It First and Quiz over all of them.
struct MobileHomeConcepts: View {
    /// Opens the Space's Concepts, which lists every card.
    let showAll: () -> Void
    /// Opens a source a card is about, in the Reader.
    var openSource: ((String) -> Void)? = nil

    @Environment(MobileSpaceStore.self) private var spaceStore
    @State private var review: ConceptReview?
    @State private var makesCard = false

    /// As many pictures as the tab draws. Each is a live page, so the rest
    /// are reached through Review and See all.
    static let limit = 12
    /// The page is laid out at a phone's width and scaled to the card, so a
    /// card shows the concept as it is drawn rather than squeezed into a
    /// thumbnail.
    private static let pageSize = CGSize(width: 390, height: 260)
    /// The narrowest a picture is drawn: a second column starts once two of
    /// these fit side by side.
    static let minimumCardWidth: CGFloat = 280
    static let gap: CGFloat = MobileDesign.Spacing.medium

    /// Whether Home has a Concepts tab at all.
    static func hasCards(in pages: [MobileSpacePage]) -> Bool {
        pages.contains(where: MobileConceptReviewView.isCard)
    }

    /// How many pictures go across a page this wide (between its margins),
    /// and how wide each is: as many columns as fit at `minimumCardWidth`,
    /// sharing the width evenly.
    static func grid(width: CGFloat) -> (columns: Int, cardWidth: CGFloat) {
        guard width > 0 else { return (1, 0) }
        let columns = max(1, Int((width + gap) / (minimumCardWidth + gap)))
        return (columns, (width - gap * CGFloat(columns - 1)) / CGFloat(columns))
    }

    var body: some View {
        let cards = MobileConceptReviewView.cards(in: spaceStore.pages, chosen: spaceStore.conceptOrder)
        let sections = MobileSpaceListing.conceptSetRuns(in: spaceStore.pages, sets: spaceStore.conceptSets,
                                                         chosen: spaceStore.conceptOrder)
        let stories = sections.filter { $0.set != nil }
        let unsorted = sections.first { $0.set == nil }
        GeometryReader { proxy in
            let grid = Self.grid(width: proxy.size.width - 2 * MobileHomeMetrics.margin)
            ScrollView {
                VStack(alignment: .leading, spacing: MobileDesign.Spacing.medium) {
                    HStack {
                        Text(stories.isEmpty
                             ? (cards.count == 1 ? "1 concept" : "\(cards.count) concepts")
                             : (stories.count == 1 ? "1 set" : "\(stories.count) sets"))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        Spacer(minLength: 0)
                        Button {
                            makesCard = true
                        } label: {
                            Label("New", systemImage: "plus")
                                .font(.subheadline.weight(.medium))
                        }
                        .accessibilityLabel("New Concept Card")
                        .accessibilityIdentifier("home.concepts.new")
                        Menu {
                            Button("One by One") { review = ConceptReview(cards: cards, mode: .look) }
                            Button("Picture It First") { review = ConceptReview(cards: cards, mode: .recall) }
                            Button("Quiz") { review = ConceptReview(cards: cards, mode: .quiz) }
                        } label: {
                            Label("Review", systemImage: "rectangle.stack")
                                .font(.subheadline.weight(.medium))
                        }
                        .accessibilityIdentifier("home.concepts.review")
                    }
                    MobileConceptDrawingBanner(open: { id in open(id, in: cards) }, inset: 0)
                    // With sets, Home is the sets at the top of each web and one row for the cards
                    // in none (product owner, 2026-12-25, of 217 loose cards: "maybe I should
                    // only look at sets"); without, the newest cards.
                    LazyVGrid(
                        columns: Array(
                            repeating: GridItem(.fixed(grid.cardWidth), spacing: Self.gap, alignment: .top),
                            count: grid.columns
                        ),
                        alignment: .leading,
                        spacing: MobileDesign.Spacing.large
                    ) {
                        ForEach(stories) { story in
                            storyTile(story, width: grid.cardWidth)
                        }
                        ForEach(stories.isEmpty ? Array(cards.prefix(Self.limit)) : []) { card in
                            Button { open(card.id, in: cards) } label: {
                                cardView(card, width: grid.cardWidth)
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("home.concept.\(card.id)")
                        }
                    }
                    if let unsorted {
                        unsortedRow(unsorted)
                    }
                    if stories.isEmpty, cards.count > Self.limit {
                        Button(action: showAll) {
                            Text("See All\u{2026}")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity, minHeight: MobileDesign.Metrics.minimumTouchTarget, alignment: .leading)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("home.concepts.all")
                    }
                }
                .padding(.horizontal, MobileHomeMetrics.margin)
                .padding(.bottom, MobileDesign.Spacing.large)
            }
        }
        .fullScreenCover(item: $review) { review in
            MobileConceptReviewView(review: review, openSource: openSource)
                .environment(spaceStore)
        }
        .sheet(isPresented: $makesCard) {
            MobileConceptNewCardSheet()
                .environment(spaceStore)
        }
        .accessibilityIdentifier("home.concepts")
    }

    /// The cards in no set, as one row: a tap goes through them one by one.
    private func unsortedRow(_ section: MobileSpaceListing.ConceptSetSection) -> some View {
        Button {
            review = ConceptReview(cards: section.cards, mode: .look, heading: section.title)
        } label: {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(section.title)
                        .font(.body)
                    Text(section.countText)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
            .frame(minHeight: MobileDesign.Metrics.minimumTouchTarget)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint("Swipe through the cards")
        .accessibilityIdentifier("home.concepts.unsorted")
    }

    /// A set, with its first card as the cover: a tap swipes through it card by card, Quiz tests
    /// on its cards alone, a long press offers Picture It First too. Covers are live pages, so
    /// the grid draws them as they come into view.
    private func storyTile(_ story: MobileSpaceListing.ConceptSetSection, width: CGFloat) -> some View {
        let start: (ConceptReview.Mode) -> Void = { mode in
            review = ConceptReview(cards: story.cards, mode: mode, heading: story.title)
        }
        return VStack(alignment: .leading, spacing: 4) {
            Button { start(.look) } label: {
                VStack(alignment: .leading, spacing: 6) {
                    if let cover = story.pages.first {
                        picture(cover.id, width: width)
                    }
                    // Two lines kept for every name, so the counts and Quiz line up across the grid.
                    Text(story.title)
                        .font(.footnote.weight(.medium))
                        .lineLimit(2, reservesSpace: true)
                        .multilineTextAlignment(.leading)
                        .frame(width: width, alignment: .leading)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(story.title), \(story.countText)")
            .accessibilityHint("Swipe through the cards")
            HStack {
                Text(story.countText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer(minLength: 0)
                Button(ConceptReview.title(.quiz)) { start(.quiz) }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .accessibilityLabel("Quiz on \(story.title)")
                    .accessibilityIdentifier("home.concepts.\(story.id).quiz")
            }
            .frame(width: width)
        }
        .contextMenu {
            Button(ConceptReview.title(.look), systemImage: "rectangle.stack") { start(.look) }
            Button(ConceptReview.title(.recall), systemImage: "eye.slash") { start(.recall) }
            Button(ConceptReview.title(.quiz), systemImage: "questionmark.square.dashed") { start(.quiz) }
        }
        .accessibilityIdentifier("home.concepts.\(story.id)")
    }

    /// One by One over every card, starting at this one.
    private func open(_ id: String, in cards: [ConceptReview.Card]) {
        guard let index = cards.firstIndex(where: { $0.id == id }) else { return }
        review = ConceptReview(cards: Array(cards[index...] + cards[..<index]), mode: .look)
    }

    /// A card's page as a picture `width` across: laid out at a phone's width and scaled.
    private func picture(_ cardID: String, width: CGFloat) -> some View {
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        let scale = width / Self.pageSize.width
        let size = CGSize(width: width, height: Self.pageSize.height * scale)
        return MobileConceptCardPage(cardID: cardID, revision: spaceStore.pages.first { $0.id == cardID }?.bodyRevision)
            .frame(width: Self.pageSize.width, height: Self.pageSize.height)
            .scaleEffect(scale)
            .frame(width: size.width, height: size.height)
            .allowsHitTesting(false)
            .background(Color.secondary.opacity(0.08))
            .clipShape(shape)
            .overlay(shape.strokeBorder(Color.primary.opacity(0.1), lineWidth: 0.5))
    }

    private func cardView(_ card: ConceptReview.Card, width: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            picture(card.id, width: width)
            Text(card.title)
                .font(.footnote.weight(.medium))
                .lineLimit(1)
                .frame(width: width, alignment: .leading)
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}
