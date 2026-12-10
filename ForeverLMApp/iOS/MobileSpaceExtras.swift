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
                    Link("Open Animation", destination: url)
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

private struct MobileSpaceLocalSiteScreen: View {
    let item: MobileSpacePage
    @State private var page: MobileAnimationSiteStore.Page?
    @State private var failure: String?

    var body: some View {
        Group {
            if let page {
                MobileAnimationPageWebView(page: page)
            } else if let failure {
                let isAnimation = item.spaceKind == .animation
                ContentUnavailableView(isAnimation ? "Animation Unavailable" : "Site Unavailable",
                                       systemImage: isAnimation ? "play.rectangle" : "globe", description: Text(failure))
            } else {
                ProgressView()
            }
        }
        .navigationTitle(MobileSpacePageTitle.display(item))
        .navigationBarTitleDisplayMode(.inline)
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
