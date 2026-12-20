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
/// to under it, each opening on the stack, and offers Circle.
private struct MobileSpaceLocalSiteScreen: View {
    let item: MobileSpacePage
    @Environment(MobileSpaceStore.self) private var store
    @Environment(\.spaceNavigation) private var navigation
    @State private var page: MobileAnimationSiteStore.Page?
    @State private var failure: String?
    @State private var circling: ConceptReview.Card?

    private var isAnimation: Bool { item.spaceKind == .animation }

    var body: some View {
        Group {
            if let page, isAnimation {
                VStack(spacing: 0) {
                    MobileAnimationPageWebView(page: page)
                    MobileConceptLinkStrip(cardID: item.id) { navigation.openPage($0) }
                        .padding(.vertical, 8)
                }
            } else if let page {
                MobileAnimationPageWebView(page: page)
            } else if let failure {
                ContentUnavailableView(isAnimation ? "Concept Unavailable" : "Site Unavailable",
                                       systemImage: isAnimation ? "play.rectangle" : "globe", description: Text(failure))
            } else {
                ProgressView()
            }
        }
        .safeAreaInset(edge: .bottom) {
            if isAnimation { MobileConceptDrawingBanner(open: { navigation.openPage($0) }) }
        }
        .navigationTitle(MobileSpacePageTitle.display(item))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if isAnimation, page != nil {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        circling = ConceptReview.Card(id: item.id, title: MobileSpacePageTitle.display(item))
                    } label: {
                        Label("Circle", systemImage: "lasso")
                    }
                    .accessibilityIdentifier("concept.circle")
                }
            }
        }
        .fullScreenCover(item: $circling) { card in
            MobileConceptCircleScreen(card: card)
                .environment(store)
        }
        .task(id: item.bodyRevision) {
            do { page = try await MobileAnimationSiteStore.shared.page(forArtifactID: item.id, isAnimation: item.spaceKind == .animation) }
            catch { if !Task.isCancelled { failure = error.localizedDescription } }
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
        .alert("Ideas", isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })) {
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
                if let failure { Text(failure).foregroundStyle(.red) }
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
        .searchable(text: $query)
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

    init(idea: MobileSpaceIdea, canEdit: Bool, save: @escaping (MobileSpaceIdea) async throws -> Void) {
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
                if let failure { Text(failure).foregroundStyle(.red) }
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
        .interactiveDismissDisabled(saving)
    }
}

// MARK: - Concept review

/// Concepts' two ways through on the iPhone, as the Mac's `ConceptReviewSheet`:
/// One by One swipes from card to card; Picture It First shows the title, the
/// learner pictures the card, Show reveals it, Not Yet brings it round again.
struct MobileConceptReviewView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(MobileSpaceStore.self) private var spaceStore
    let review: ConceptReview

    @State private var index = 0
    @State private var queue: [ConceptReview.Card] = []
    @State private var revealed = false
    @State private var held = 0
    /// One by One's cards: the review's, and any card opened from a link or
    /// drawn here that it did not hold, put after the card shown.
    @State private var lookCards: [ConceptReview.Card]
    @State private var circling: ConceptReview.Card?

    init(review: ConceptReview) {
        self.review = review
        _lookCards = State(initialValue: review.cards)
    }

    /// A page that is a concept card to go through: an animation that is
    /// neither trashed, hidden nor a draft.
    static func isCard(_ page: MobileSpacePage) -> Bool {
        page.spaceKind == .animation && !page.isTrashed && !page.isHidden && !page.isDraft
    }

    static func cards(in pages: [MobileSpacePage]) -> [ConceptReview.Card] {
        pages
            .filter(isCard)
            .sorted { $0.createdAt > $1.createdAt }
            .map { ConceptReview.Card(id: $0.id, title: MobileSpacePageTitle.display($0)) }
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
            .navigationTitle(review.mode == .look ? "Concepts" : ConceptReview.title(review.mode))
            .navigationBarTitleDisplayMode(.inline)
            .safeAreaInset(edge: .bottom) {
                MobileConceptDrawingBanner(open: review.mode == .look ? { show($0) } : nil)
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
                ToolbarItem(placement: .primaryAction) {
                    Text(progress).foregroundStyle(.secondary).monospacedDigit()
                }
                if review.mode == .look, lookCards.indices.contains(index) {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button {
                            circling = lookCards[index]
                        } label: {
                            Label("Circle", systemImage: "lasso")
                        }
                        .accessibilityIdentifier("concept.circle")
                    }
                }
            }
        }
        .fullScreenCover(item: $circling) { card in
            MobileConceptCircleScreen(card: card)
                .environment(spaceStore)
        }
        .onAppear { queue = review.cards }
    }

    private var progress: String {
        switch review.mode {
        case .look: return "\(min(index + 1, lookCards.count)) of \(lookCards.count)"
        case .quiz: return "\(min(index + 1, review.cards.count)) of \(review.cards.count)"
        case .recall: return "\(held) of \(review.cards.count)"
        }
    }

    /// One by One turns to `cardID`: a card it holds, or one it does not
    /// (drawn just now), put after the card shown.
    private func show(_ cardID: String) {
        if let offset = lookCards.firstIndex(where: { $0.id == cardID }) {
            withAnimation { index = offset }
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
                MobileConceptCardPage(cardID: card.id, quiz: true)
                    .id(card.id)
                HStack {
                    Button("Previous") { index -= 1 }
                        .disabled(index == 0)
                    Spacer()
                    Text(card.title)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    Spacer()
                    Button(index + 1 < review.cards.count ? "Next" : "Finish") {
                        if index + 1 < review.cards.count { index += 1 } else { dismiss() }
                    }
                }
                .padding(.horizontal)
                .padding(.bottom, 12)
            }
        } else {
            ContentUnavailableView("No concepts yet", systemImage: "rectangle.stack")
        }
    }

    private var look: some View {
        TabView(selection: $index) {
            ForEach(Array(lookCards.enumerated()), id: \.element.id) { offset, card in
                VStack(spacing: 8) {
                    MobileConceptCardPage(cardID: card.id)
                    MobileConceptLinkStrip(cardID: card.id) { show($0) }
                    Text(card.title)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal)
                        .padding(.bottom, 28)
                }
                .tag(offset)
            }
        }
        .tabViewStyle(.page(indexDisplayMode: .never))
    }

    @ViewBuilder
    private var recall: some View {
        if let card = queue.first {
            if revealed {
                VStack(spacing: 12) {
                    MobileConceptCardPage(cardID: card.id)
                        .id(card.id)
                    HStack(spacing: 12) {
                        Button("Not Yet") { grade(holdsIt: false) }
                            .buttonStyle(.bordered)
                            .frame(maxWidth: .infinity)
                        Button("Had It") { grade(holdsIt: true) }
                            .buttonStyle(.borderedProminent)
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
                        .buttonStyle(.borderedProminent)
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
    /// Opens the page with every marked part covered (`?recall=*`), each grade
    /// recorded in the concept's synced schedule.
    var quiz = false
    @State private var page: MobileAnimationSiteStore.Page?
    @State private var failure: String?

    var body: some View {
        Group {
            if let page, quiz, case .local(let url) = page {
                MobileAnimationPageWebView(page: .local(LocalSiteServing.quizURL(url)), onRecall: { [cardID] pagePath, figure, grade in
                    Task { await Self.record(artifactID: cardID, page: pagePath, figureID: figure, grade: grade) }
                })
            } else if let page {
                MobileAnimationPageWebView(page: page)
            } else if let failure {
                ContentUnavailableView("Concept Unavailable", systemImage: "play.rectangle", description: Text(failure))
            } else {
                ProgressView()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task(id: cardID) {
            do {
                page = try await MobileAnimationSiteStore.shared.page(forArtifactID: cardID, isAnimation: true)
                MobileConceptLinkStore.shared.shown(cardID)
            } catch { if !Task.isCancelled { failure = error.localizedDescription } }
        }
    }

    /// One part's grade, written to the concept's synced row
    /// (`site.recall.<artifactID>`), the row the Mac schedules from; graded in
    /// order, so two grades in quick succession both land.
    @MainActor private static var writes: Task<Void, Never>?

    @MainActor
    static func record(artifactID: String, page: String, figureID: String, grade: SiteRecallGrade) async {
        guard LocalSiteServing.isFigureID(figureID), let page = SiteFilePath.normalize(page) else { return }
        let previous = writes
        let task = Task {
            await previous?.value
            let name = Prefs.Families.siteRecall.key(artifactID).name
            let store = MobileModelPreferenceStore.shared
            do {
                let figure = SiteRecallFigure(page: page, id: figureID, question: "")
                let next = SiteRecallState(storedValue: try await store.string(forKey: name)).graded(figure, grade, at: Date())
                if let value = next.storedValue { try await store.setString(value, forKey: name) }
            } catch {
                Logger(subsystem: "com.foreverlm.mobile", category: "ConceptQuiz")
                    .error("Saving a concept quiz grade failed: \(error.localizedDescription, privacy: .public)")
            }
        }
        writes = task
        await task.value
    }
}

// MARK: - Home's concepts

/// Home's Concepts tab: the newest concept cards as pictures, with nothing
/// else on the page (product owner, 2026-12-18: "i want these visual cards to
/// be way more central to the app"; 2026-12-20: "concept cards should be on a
/// separate tab from the main chat"). One picture across a phone, a grid on a
/// wider screen. A tap goes through them One by One from that card; Review
/// offers One by One, Picture It First and Quiz over all of them.
struct MobileHomeConcepts: View {
    /// Opens the Space's Concepts, which lists every card.
    let showAll: () -> Void

    @Environment(MobileSpaceStore.self) private var spaceStore
    @State private var review: ConceptReview?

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
        let cards = MobileConceptReviewView.cards(in: spaceStore.pages)
        GeometryReader { proxy in
            let grid = Self.grid(width: proxy.size.width - 2 * MobileHomeMetrics.margin)
            ScrollView {
                VStack(alignment: .leading, spacing: MobileDesign.Spacing.medium) {
                    HStack {
                        Text(cards.count == 1 ? "1 concept" : "\(cards.count) concepts")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        Spacer(minLength: 0)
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
                    LazyVGrid(
                        columns: Array(
                            repeating: GridItem(.fixed(grid.cardWidth), spacing: Self.gap, alignment: .top),
                            count: grid.columns
                        ),
                        alignment: .leading,
                        spacing: MobileDesign.Spacing.large
                    ) {
                        ForEach(cards.prefix(Self.limit)) { card in
                            Button { open(card.id, in: cards) } label: {
                                cardView(card, width: grid.cardWidth)
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("home.concept.\(card.id)")
                        }
                    }
                    if cards.count > Self.limit {
                        Button(action: showAll) {
                            Text("See all\u{2026}")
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
            MobileConceptReviewView(review: review)
                .environment(spaceStore)
        }
        .accessibilityIdentifier("home.concepts")
    }

    /// One by One over every card, starting at this one.
    private func open(_ id: String, in cards: [ConceptReview.Card]) {
        guard let index = cards.firstIndex(where: { $0.id == id }) else { return }
        review = ConceptReview(cards: Array(cards[index...] + cards[..<index]), mode: .look)
    }

    private func cardView(_ card: ConceptReview.Card, width: CGFloat) -> some View {
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        let scale = width / Self.pageSize.width
        let size = CGSize(width: width, height: Self.pageSize.height * scale)
        return VStack(alignment: .leading, spacing: 6) {
            MobileConceptCardPage(cardID: card.id)
                .frame(width: Self.pageSize.width, height: Self.pageSize.height)
                .scaleEffect(scale)
                .frame(width: size.width, height: size.height)
                .allowsHitTesting(false)
                .background(Color.secondary.opacity(0.08))
                .clipShape(shape)
                .overlay(shape.strokeBorder(Color.primary.opacity(0.1), lineWidth: 0.5))
            Text(card.title)
                .font(.footnote.weight(.medium))
                .lineLimit(1)
                .frame(width: size.width, alignment: .leading)
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}
