import SwiftUI

struct MobileSpaceBoard: View {
    @Environment(MobileSpaceStore.self) private var store
    @State private var board: MobileBoardSnapshot?
    @State private var lens = NotebookTaskBoard.Lens.all
    @State private var query = ""
    @State private var referenceOptions: [MobileBoardLinkOption] = []
    @State private var selected = NotebookTaskBoard.Column.status(.todo)
    @State private var editor: CardEditor?
    @State private var listEditor: ListEditor?
    @State private var deletingList: NotebookTaskList?
    @State private var deletingCard: NotebookTaskRecord?
    @State private var failure: String?
    @State private var writing = false
    @State private var refreshes: MobileReloadCoalescer?
    @State private var generation = 0
    @ScaledMetric(relativeTo: .body) private var minimumColumnWidth = 190.0

    var body: some View {
        Group {
            if let board {
                let cards = NotebookTaskBoard.matching(NotebookTaskBoard.lensed(board.cards, lens, now: Date()), query: query)
                let columns = NotebookTaskBoard.sections(cards, lists: board.lists, lens: lens)
                VStack(spacing: 0) {
                    Picker("Show", selection: $lens) {
                        ForEach(NotebookTaskBoard.Lens.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                    // More scopes than a segmented control has room for on a phone.
                    .pickerStyle(.menu)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    // A standing list is made the first time its scope is chosen.
                    .onChange(of: lens) { _, chosen in
                        guard let standing = chosen.standingList,
                              !board.lists.contains(where: { $0.id == standing.rawValue }) else { return }
                        run { try $0.changeBoardList(.ensure(standing)) }
                    }
                    .padding(.horizontal)
                    .padding(.vertical, 8)
                    GeometryReader { geometry in
                        let spacing = 12.0
                        let inset = 16.0
                        let width = geometry.size.width - inset * 2 - spacing * CGFloat(columns.count - 1)
                        if width >= minimumColumnWidth * CGFloat(columns.count) {
                            HStack(alignment: .top, spacing: spacing) {
                                ForEach(columns, id: \.column) { section in
                                    column(section).frame(width: width / CGFloat(columns.count))
                                }
                            }
                            .padding(.horizontal, inset)
                        } else {
                            compactColumns(columns)
                        }
                    }
                }
            } else if failure != nil {
                ContentUnavailableView {
                    Label("Board Unavailable", systemImage: "rectangle.split.3x1")
                } actions: {
                    Button("Retry") { Task { await reload() } }
                }
            } else {
                ProgressView()
            }
        }
        .navigationTitle("Board")
        .searchable(text: $query, prompt: "Search cards")
        .toolbar {
            if board != nil {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button(newCardTitle, systemImage: "plus") { add(to: newCardColumn) }
                    Menu("Board Actions", systemImage: "ellipsis.circle") {
                        Button("New List", systemImage: "list.bullet") { listEditor = ListEditor() }
                    }
                }
            }
        }
        .disabled(writing)
        .task {
            refreshes = MobileReloadCoalescer { await reload() }
            await reload()
            #if DEBUG
            if let shown = MobileSpaceHarness.boardLens { lens = shown }
            #endif
        }
        .onDisappear {
            refreshes?.cancel()
            refreshes = nil
        }
        .onReceive(NotificationCenter.default.publisher(for: .mobileReplicaDidChange)) { _ in refreshes?.changed() }
        .sheet(item: $editor) { entry in
            MobileBoardCardSheet(entry: entry, board: board ?? MobileBoardSnapshot()) { change in
                try await write(change)
            }
        }
        .sheet(item: $listEditor) { entry in
            MobileSpaceNameSheet(title: entry.list == nil ? "New List" : "Rename List", name: entry.list?.title ?? "") { name in
                let change: MobileWrite.BoardListChange = entry.list.map { .rename($0.id, name) } ?? .create(name)
                try await write { try $0.changeBoardList(change) }
            }
        }
        .confirmationDialog("Delete this list and its cards?", isPresented: presenting($deletingList), titleVisibility: .visible) {
            if let list = deletingList {
                Button("Delete List", role: .destructive) { run { try $0.changeBoardList(.delete(list.id)) } }
            }
        }
        .confirmationDialog("Delete this card?", isPresented: presenting($deletingCard), titleVisibility: .visible) {
            if let card = deletingCard {
                Button("Delete Card", role: .destructive) { run { try $0.deleteBoardCard(card.id) } }
            }
        }
        .alert("Couldn\u{2019}t Update the Board", isPresented: presenting($failure)) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(failure ?? "")
        }
        .accessibilityIdentifier("space.board")
    }

    private func compactColumns(_ columns: [NotebookTaskBoard.Section]) -> some View {
        let visible = columns.first { $0.column == selected }
        return VStack(alignment: .leading, spacing: 8) {
            ScrollView(.horizontal) {
                HStack {
                    ForEach(columns, id: \.column) { section in
                        Button(section.title) { selected = section.column }
                            .buttonStyle(.bordered)
                            .tint(section.column == selected ? .accentColor : .secondary)
                            .accessibilityAddTraits(section.column == selected ? [.isSelected] : [])
                    }
                }
                .padding(.horizontal)
            }
            .scrollIndicators(.hidden)
            if let section = visible ?? columns.first {
                column(section).padding(.horizontal)
            }
        }
    }

    private func column(_ section: NotebookTaskBoard.Section) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(section.title).font(.headline)
                Text(section.tasks.count.formatted()).foregroundStyle(.secondary)
                Spacer()
                if let list = section.list {
                    Menu {
                        Button("Rename", systemImage: "pencil") { listEditor = ListEditor(list: list) }
                        Button("Move Left", systemImage: "arrow.left") { run { try $0.changeBoardList(.move(list.id, -1)) } }
                            .disabled(board?.lists.first?.id == list.id)
                        Button("Move Right", systemImage: "arrow.right") { run { try $0.changeBoardList(.move(list.id, 1)) } }
                            .disabled(board?.lists.last?.id == list.id)
                        Button("Delete List", systemImage: "trash", role: .destructive) { deletingList = list }
                    } label: {
                        Label("List Actions", systemImage: "ellipsis")
                            .labelStyle(.iconOnly)
                            .frame(width: MobileDesign.Metrics.minimumTouchTarget,
                                   height: MobileDesign.Metrics.minimumTouchTarget)
                            .contentShape(Rectangle())
                    }
                    // The header keeps its height, and the + its own touches.
                    .padding(.vertical, -13)
                    .padding(.trailing, 5)
                }
                if section.status != .done {
                    Button {
                        add(to: section.column)
                    } label: {
                        Label("Add Card", systemImage: "plus")
                            .labelStyle(.iconOnly)
                            .minimumTouchTarget(drawnAt: 18)
                    }
                }
            }
            .padding(.horizontal, 8)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 8) {
                    ForEach(section.tasks) { card in
                        cardRow(card, section: section)
                    }
                }
            }
            .refreshable { await reload() }
        }
        .padding(8)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 16))
        .accessibilityIdentifier("space.board.column.\(section.list?.id ?? section.status.rawValue)")
    }

    private func cardRow(_ card: NotebookTaskRecord, section: NotebookTaskBoard.Section) -> some View {
        let next = NotebookTaskBoard.next(for: card, inList: section.list != nil)
        let placed = NotebookTaskBoard.hasPlace(card) ? NotebookTaskBoard.splitPlace(card.notes) : (place: "", rest: card.notes)
        return HStack(alignment: .top) {
            Button {
                move(card, into: .status(next))
            } label: {
                Image(systemName: card.status.symbolName)
                    .frame(minWidth: 36, minHeight: 36)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("Move to \(next.title)")
            Button {
                editor = CardEditor(card: card, original: card)
            } label: {
                VStack(alignment: .leading, spacing: 4) {
                    MobileSpaceInlineText(markdown: card.title, options: referenceOptions)
                        .font(.body.weight(.medium))
                    if !placed.place.isEmpty {
                        Label(placed.place, systemImage: "mappin.and.ellipse")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .accessibilityLabel("Location: \(placed.place)")
                    }
                    if !placed.rest.isEmpty {
                        MobileSpaceInlineText(markdown: placed.rest, options: referenceOptions)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .lineLimit(3)
                    }
                    if let due = card.dueAt {
                        Text(due, format: .dateTime.month(.abbreviated).day())
                            .font(.caption)
                            .foregroundStyle(card.isOverdue ? Color.errorText : .secondary)
                    }
                }
                .padding(.vertical, 6)
                .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .tint(.primary)
            .contextMenu {
                Menu("Move to") {
                    ForEach(NotebookTaskBoard.sections([], lists: board?.lists ?? []), id: \.column) { target in
                        if target.column != section.column {
                            Button(target.title) { move(card, into: target.column) }
                        }
                    }
                }
                if let index = section.tasks.firstIndex(where: { $0.id == card.id }) {
                    if index > 0 {
                        Button("Move Up", systemImage: "arrow.up") { move(card, into: section.column, before: section.tasks[index - 1].id) }
                    }
                    if index + 1 < section.tasks.count {
                        Button("Move Down", systemImage: "arrow.down") {
                            let before = index + 2 < section.tasks.count ? section.tasks[index + 2].id : nil
                            move(card, into: section.column, before: before)
                        }
                    }
                }
                Button("Delete Card", systemImage: "trash", role: .destructive) { deletingCard = card }
            }
        }
        .padding(8)
        .background(Color(uiColor: .systemBackground), in: RoundedRectangle(cornerRadius: 12))
        .accessibilityIdentifier("space.board.card.\(card.id)")
    }

    /// Where the toolbar's + adds: the standing list under its own scope, else To do.
    private var newCardColumn: NotebookTaskBoard.Column {
        guard let standing = lens.standingList,
              board?.lists.contains(where: { $0.id == standing.rawValue }) == true else { return .status(.todo) }
        return .list(standing.rawValue)
    }

    private var newCardTitle: String {
        switch lens {
        case .all, .today: return "New Card"
        case .reachOut: return "New Person"
        case .wantToRead: return "New Title"
        case .conferences: return "New Conference"
        case .professors: return "New Professor"
        }
    }

    private func add(to target: NotebookTaskBoard.Column) {
        let listID: String?
        let status: NotebookTaskStatus
        switch target {
        case .status(let value):
            status = value
            listID = nil
        case .list(let id):
            status = .todo
            listID = id
        }
        let card = NotebookTaskRecord(notebookID: NotebookTaskBoard.notebookID, title: "", status: status,
                                      dueAt: lens == .today ? NotebookTaskBoard.dueDate(for: .today, now: Date()) : nil, listID: listID)
        editor = CardEditor(card: card)
    }

    private func move(_ card: NotebookTaskRecord, into target: NotebookTaskBoard.Column, before: String? = nil) {
        let dueToday = lens == .today
        run { try $0.moveBoardCard(card.id, into: target, before: before, dueToday: dueToday) }
    }

    private func reload() async {
        generation += 1
        let request = generation
        do {
            let latest = try await store.readBoard()
            guard request == generation, !Task.isCancelled else { return }
            if board != latest { board = latest }
            if latest.cards.contains(where: { $0.title.contains("foreverlm://") || $0.notes.contains("foreverlm://") }) {
                let options = try await store.boardLinkOptions()
                if request == generation, !Task.isCancelled { referenceOptions = options }
            }
        } catch {
            if request == generation, !Task.isCancelled { failure = error.localizedDescription }
        }
    }

    private func write(_ change: @escaping (inout MobileWrite) throws -> Void) async throws {
        writing = true
        defer { writing = false }
        let latest = try await store.writeBoard(change)
        generation += 1
        if board != latest { board = latest }
    }

    private func run(_ change: @escaping (inout MobileWrite) throws -> Void) {
        Task {
            do { try await write(change) }
            catch { failure = error.localizedDescription }
        }
    }

    private func presenting<Value>(_ value: Binding<Value?>) -> Binding<Bool> {
        Binding(get: { value.wrappedValue != nil }, set: { if !$0 { value.wrappedValue = nil } })
    }

    struct CardEditor: Identifiable {
        var card: NotebookTaskRecord
        var original: NotebookTaskRecord?
        var id: String { card.id }
    }

    struct ListEditor: Identifiable {
        let id = UUID()
        var list: NotebookTaskList?
    }
}

private struct MobileBoardCardSheet: View {
    let entry: MobileSpaceBoard.CardEditor
    let board: MobileBoardSnapshot
    let write: (@escaping (inout MobileWrite) throws -> Void) async throws -> Void

    @Environment(MobileSpaceStore.self) private var store
    @Environment(\.spaceNavigation) private var navigation
    @Environment(\.dismiss) private var dismiss
    @State private var draft: NotebookTaskRecord
    /// Where a conference or a professor is; the notes field leaves it out.
    @State private var place: String
    @State private var isEditing: Bool
    @State private var options: [MobileBoardLinkOption] = []
    @State private var picksLinks = false
    @State private var query = ""
    @State private var added = Set<NotebookTaskLink.Target>()
    @State private var removed = Set<NotebookTaskLink.Target>()
    @State private var error: String?
    @State private var saving = false

    init(entry: MobileSpaceBoard.CardEditor, board: MobileBoardSnapshot,
         write: @escaping (@escaping (inout MobileWrite) throws -> Void) async throws -> Void) {
        self.entry = entry
        self.board = board
        self.write = write
        var card = entry.card
        let placed = NotebookTaskBoard.hasPlace(card) ? NotebookTaskBoard.splitPlace(card.notes) : (place: "", rest: card.notes)
        card.notes = placed.rest
        _draft = State(initialValue: card)
        _place = State(initialValue: placed.place)
        _isEditing = State(initialValue: entry.original == nil)
    }

    private var isConference: Bool { draft.listID == NotebookTaskBoard.conferencesListID }
    private var dateTitle: String { isConference ? "Start date" : "Due date" }

    private var targets: [NotebookTaskLink.Target] {
        NotebookTaskBoard.linkedTargets(of: entry.card, links: board.links).filter { !removed.contains($0) } + added.sorted { $0.ref < $1.ref }
    }

    var body: some View {
        NavigationStack {
            Form {
                if isEditing {
                    TextField("Title", text: $draft.title, axis: .vertical)
                    if NotebookTaskBoard.hasPlace(draft) { TextField("Location", text: $place) }
                    TextField("Notes", text: $draft.notes, axis: .vertical)
                        .lineLimit(3...12)
                    Toggle(dateTitle, isOn: Binding(get: { draft.dueAt != nil }, set: { draft.dueAt = $0 ? NotebookTaskBoard.dueDate(for: .today, now: Date()) : nil }))
                    if let dueAt = draft.dueAt {
                        DatePicker(isConference ? "Starts" : "Due", selection: Binding(get: { draft.dueAt ?? dueAt }, set: { draft.dueAt = $0 }))
                    }
                } else {
                    Section {
                        MobileSpaceInlineText(markdown: draft.title, options: options).font(.headline)
                        if !place.isEmpty { Label(place, systemImage: "mappin.and.ellipse") }
                        if !draft.notes.isEmpty { MobileSpaceInlineText(markdown: draft.notes, options: options) }
                        if let due = draft.dueAt {
                            LabeledContent(dateTitle, value: due.formatted(date: .abbreviated, time: .shortened))
                        }
                    }
                }
                if !targets.isEmpty || isEditing {
                    Section("Links") {
                        ForEach(targets, id: \.self) { target in
                            let option = options.first { $0.target == target }
                            if isEditing {
                                LabeledContent {
                                    Button(role: .destructive) {
                                        if added.remove(target) == nil { removed.insert(target) }
                                    } label: {
                                        Label("Remove Link", systemImage: "minus.circle")
                                            .labelStyle(.iconOnly)
                                            .minimumTouchTarget(drawnAt: 20)
                                    }
                                } label: {
                                    Text(option?.title ?? MobileSpaceInlineText.missing(target))
                                }
                            } else if let option {
                                Button {
                                    dismiss()
                                    navigation.openRoute(option.route)
                                } label: { Label(option.title, systemImage: option.symbol) }
                            } else if !options.isEmpty {
                                Label(MobileSpaceInlineText.missing(target), systemImage: "link")
                                    .foregroundStyle(.secondary)
                            }
                        }
                        if isEditing {
                            Button("Add Link", systemImage: "link") { picksLinks = true }
                        }
                    }
                }
                if let error { Text(error).foregroundStyle(.errorText) }
            }
            .navigationTitle(entry.original == nil ? "New Card" : "Card")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(isEditing ? "Cancel" : "Done") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    if isEditing {
                        Button("Save", action: save).disabled(MobileSpaceListing.cleanedTitle(draft.title) == nil)
                    } else {
                        Button("Edit") { isEditing = true }
                    }
                }
            }
            .disabled(saving)
            .navigationDestination(isPresented: $picksLinks) {
                List(options.filter { !targets.contains($0.target) && (query.isEmpty || $0.title.localizedCaseInsensitiveContains(query)) }) { option in
                    Button {
                        if removed.remove(option.target) == nil { added.insert(option.target) }
                        picksLinks = false
                        query = ""
                    } label: { Label(option.title, systemImage: option.symbol) }
                }
                .navigationTitle("Add Link")
                .searchable(text: $query, prompt: "Search by title")
            }
        }
        .environment(\.openURL, OpenURLAction { url in
            guard let link = MobileDeepLink.parse(url) else { return .systemAction }
            let route: MobileShellRoute
            switch link {
            case .doc(let id): route = .page(id)
            case .source(let id): route = .source(id, notebookID: nil)
            case .notebook(let id): route = .notebook(id)
            case .chat(let id):
                route = .savedChat(sessionID: id, title: options.first { $0.target == .chat(id) }?.title ?? "Chat")
            case .today, .review: return .systemAction
            }
            store.notePart(of: link, from: url)
            dismiss()
            navigation.openRoute(route)
            return .handled
        })
        // A swipe never throws away what was typed; Cancel does.
        .interactiveDismissDisabled(saving || draft != entry.card || !added.isEmpty || !removed.isEmpty)
        .task {
            do { options = try await store.boardLinkOptions() }
            catch { self.error = error.localizedDescription }
        }
    }

    private func save() {
        var card = draft
        if NotebookTaskBoard.hasPlace(card) { card.notes = NotebookTaskBoard.joinPlace(place, card.notes) }
        let saved = card
        let original = entry.original
        let added = added
        let removed = removed
        Task {
            saving = true
            defer { saving = false }
            do {
                try await write { writer in
                    try writer.saveBoardCard(saved, editing: original)
                    for target in added { try writer.setBoardLink(target, cardID: saved.id, linked: true) }
                    for target in removed { try writer.setBoardLink(target, cardID: saved.id, linked: false) }
                }
                dismiss()
            } catch {
                self.error = error.localizedDescription
            }
        }
    }
}
