import SwiftUI
import UniformTypeIdentifiers

// MARK: - Board

/// A Notebook's task board: To do, In progress, the learner's own lists and
/// Done as columns of cards, each card a task row. A card is dragged to
/// another column, or to another place in its column, or moved from its
/// menu. A column is dragged by its header to another place in the row. A
/// card is added at the foot of any column but
/// Done, and New list at the end of the row adds a list. Past three columns
/// the board scrolls sideways. In a team Notebook the tasks can be handed to a
/// member; a read-only team shows the board with every editing control
/// disabled.
struct NotebookTasksBoardView: View {
    @Environment(StudioViewModel.self) private var vm
    let goal: LearningGoalRecord
    /// Which cards are drawn: all of them, or the day's plan.
    var lens: NotebookTaskBoard.Lens = .all
    /// The head's search, over the cards' titles and notes.
    var query = ""
    /// In a team Notebook, only the signed-in member's cards.
    var mineOnly = false
    /// Bumped to put the cursor in To do's add field (the head's New Card).
    var addFocusRequest = 0
    /// The space left and right of the columns, so the head's margin and the
    /// columns' line up while the columns still scroll to the pane's edge.
    var horizontalPadding: CGFloat = 0

    private static let minimumColumnWidth: CGFloat = 260
    private static let columnGap: CGFloat = 14
    private static let newListWidth: CGFloat = 180

    private var isReadOnly: Bool { vm.isActiveLibraryReadOnly }
    private var isTeamNotebook: Bool { goal.teamID != nil }

    private var members: [TeamMemberRecord] {
        guard let teamID = goal.teamID else { return [] }
        return vm.members(of: teamID).filter { $0.acceptanceStatus != "removed" }
    }

    private var currentMember: TeamMemberRecord? {
        goal.teamID.flatMap { vm.currentMember(of: $0) }
    }

    private var lists: [NotebookTaskList] { vm.taskLists(for: goal.id) }
    /// The lists with the built-in columns' places, which order the row.
    private var columnEntries: [NotebookTaskList] { vm.boardColumnEntries(for: goal.id) }

    private var sections: [NotebookTaskBoard.Section] {
        let shown = NotebookTaskBoard.filtered(
            vm.tasks(for: goal.id),
            mineOnly: mineOnly && isTeamNotebook,
            currentUserRecordName: currentMember?.userRecordName
        )
        return NotebookTaskBoard.sections(
            NotebookTaskBoard.matching(NotebookTaskBoard.lensed(shown, lens, now: Date()), query: query),
            lists: columnEntries
        )
    }

    var body: some View {
        GeometryReader { proxy in
            // Three columns and New list fill the width; a fourth column
            // scrolls the row sideways.
            let newListRoom = isReadOnly ? 0 : Self.newListWidth + Self.columnGap
            let gaps = Self.columnGap * 2
            let columnWidth = max(Self.minimumColumnWidth, (proxy.size.width - horizontalPadding * 2 - gaps - newListRoom) / 3)
            let sections = self.sections
            ScrollView(.horizontal) {
                HStack(alignment: .top, spacing: Self.columnGap) {
                    ForEach(Array(sections.enumerated()), id: \.element.column) { index, section in
                        NotebookTaskColumn(
                            section: section,
                            columnIndex: index,
                            nextColumn: index + 1 < sections.count ? sections[index + 1].column : nil,
                            columnCount: sections.count,
                            goal: goal,
                            lists: lists,
                            members: members,
                            isTeamNotebook: isTeamNotebook,
                            isReadOnly: isReadOnly,
                            lens: lens,
                            addFocusRequest: addFocusRequest,
                            cardWidth: columnWidth - NotebookTaskColumn.padding * 2,
                            add: { title in addTask(title, in: section.column) },
                            moveColumn: { column, target in
                                Task { await vm.moveNotebookBoardColumn(column, before: target, notebookID: goal.id) }
                            }
                        )
                        // Leading, so a column can never spill to its left
                        // past the scroll view's start, out of reach.
                        .frame(width: columnWidth, alignment: .topLeading)
                        .frame(maxHeight: .infinity, alignment: .top)
                    }
                    if !isReadOnly {
                        NotebookTaskNewListField(notebookID: goal.id)
                            .frame(width: Self.newListWidth)
                    }
                }
                .padding(.horizontal, horizontalPadding)
                .padding(.bottom, 24)
            }
            .scrollIndicators(.automatic)
        }
        .task(id: goal.id) {
            await vm.loadNotebookTasks(notebookID: goal.id)
        }
    }

    private func addTask(_ title: String, in column: NotebookTaskBoard.Column) {
        guard !isReadOnly else { return }
        let listIDs = Set(lists.map(\.id))
        let listID: String? = if case .list(let id) = column { id } else { nil }
        var task = NotebookTaskRecord(
            notebookID: goal.id,
            teamID: goal.teamID,
            title: title,
            status: listID == nil ? (column == .status(.doing) ? .doing : .todo) : .todo,
            sortOrder: NotebookTaskBoard.nextSortOrder(
                after: vm.tasks(for: goal.id).filter { NotebookTaskBoard.column(of: $0, listIDs: listIDs) == column }
            ),
            listID: listID
        )
        // A card typed while the board shows only mine is mine, and one typed
        // in Today is due today; otherwise it would vanish from the board
        // the moment it was saved.
        if mineOnly, isTeamNotebook, let me = currentMember {
            task.assigneeRecordName = me.userRecordName
            task.assigneeDisplayName = me.displayName
        }
        if lens == .today, task.status == .todo {
            task.dueAt = NotebookTaskBoard.dueDate(for: .today, now: Date())
        }
        Task { await vm.saveNotebookTask(task) }
    }
}

/// One column of the board: its name and count over its cards, the field that
/// adds one, and the drop target a dragged card lands in. Its header drags the
/// column itself, and a header dropped on it lands on the side the pointer is.
private struct NotebookTaskColumn: View {
    @Environment(StudioViewModel.self) private var vm
    let section: NotebookTaskBoard.Section
    /// Its place in the row, and the column to its right (nil when last).
    let columnIndex: Int
    let nextColumn: NotebookTaskBoard.Column?
    let columnCount: Int
    let goal: LearningGoalRecord
    let lists: [NotebookTaskList]
    let members: [TeamMemberRecord]
    let isTeamNotebook: Bool
    let isReadOnly: Bool
    let lens: NotebookTaskBoard.Lens
    let addFocusRequest: Int
    /// The width every card is held to: the column's, less its padding.
    let cardWidth: CGFloat
    let add: (String) -> Void
    /// Puts a column in front of another (nil: at the end of the row).
    let moveColumn: (_ column: NotebookTaskBoard.Column, _ before: NotebookTaskBoard.Column?) -> Void

    static let padding: CGFloat = 10

    @State private var newTitle = ""
    @State private var frames: [String: CGRect] = [:]
    @State private var dropTarget: SpaceBoardDropTarget?
    /// Which side of this column a dragged column would land on: true for
    /// its left, false for its right, nil when no column hovers.
    @State private var columnDropsBefore: Bool?
    @State private var renaming = false
    @State private var listTitle = ""
    @State private var confirmsDelete = false
    @FocusState private var addFocused: Bool
    @FocusState private var renameFocused: Bool

    private static let coordinateSpaceName = "boardColumn"

    private var status: NotebookTaskStatus { section.status }
    private var canAdd: Bool { section.column != .status(.done) && !isReadOnly }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            draggableHeader

            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(section.tasks) { task in
                        card(task)
                    }
                    if dropTarget != nil, dropTarget?.beforeID == nil, !section.tasks.isEmpty {
                        SpaceBoardInsertionBar()
                    }
                    if canAdd {
                        addField
                            .frame(width: max(0, cardWidth))
                    }
                }
                .frame(minWidth: 0, maxWidth: .infinity, alignment: .topLeading)
            }
            .scrollIndicators(.never)
        }
        .padding(Self.padding)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(
            Color.primary.opacity(dropTarget == nil ? 0.03 : 0.06),
            in: RoundedRectangle(cornerRadius: 12)
        )
        .contentShape(Rectangle())
        // One drop target for the whole column: SwiftUI hands a drag to the
        // outermost target on macOS, so a target on each card would never
        // fire. The card under the pointer is found from the cards' frames.
        .coordinateSpace(name: Self.coordinateSpaceName)
        // The same target takes a column dragged by its header: the
        // columns are siblings, so each one hears it.
        .onDrop(of: [.boardCard, .boardColumn], delegate: NotebookBoardColumnDropDelegate(
            cards: SpaceBoardDropDelegate(
                orderedIDs: section.tasks.map(\.id),
                frames: frames,
                isEnabled: !isReadOnly,
                target: $dropTarget,
                move: { taskID, beforeID in
                    dropTarget = nil
                    // In Today, a card dropped into To do is due today, so it
                    // stays in the view it was dropped in.
                    let dueTodayBy = lens == .today ? NotebookTaskBoard.dueDate(for: .today, now: Date()) : nil
                    Task {
                        await vm.moveNotebookTask(taskID, notebookID: goal.id, into: section.column, before: beforeID, dueTodayBy: dueTodayBy)
                    }
                }
            ),
            columnWidth: cardWidth + Self.padding * 2,
            isEnabled: !isReadOnly,
            dropsBefore: $columnDropsBefore,
            move: { columnID, before in
                columnDropsBefore = nil
                moveColumn(NotebookTaskBoard.Column(id: columnID), before ? section.column : nextColumn)
            }
        ))
        // The line between two columns where a dragged column will land.
        .overlay(alignment: columnDropsBefore == false ? .trailing : .leading) {
            if let before = columnDropsBefore {
                Capsule()
                    .fill(Color.accentColor)
                    .frame(width: 2)
                    .padding(.vertical, 4)
                    .offset(x: before ? -8 : 8)
                    .accessibilityHidden(true)
            }
        }
        .onChange(of: addFocusRequest) { _, _ in
            if section.column == .status(.todo), canAdd { addFocused = true }
        }
        .confirmationDialog(
            "Delete “\(section.title)” and its \(listCardCount == 1 ? "card" : "\(listCardCount) cards")?",
            isPresented: $confirmsDelete
        ) {
            Button("Delete List", role: .destructive) { deleteList() }
        }
        // A card arriving or leaving ends any drop line still drawn.
        .onChange(of: section.tasks.map(\.id)) { _, _ in
            dropTarget = nil
        }
    }

    /// The header, which drags the whole column unless the board is read-only
    /// or the list's name is being edited.
    @ViewBuilder
    private var draggableHeader: some View {
        if isReadOnly || renaming {
            header.padding(.leading, 4)
        } else {
            header
                .padding(.leading, 4)
                .contentShape(Rectangle())
                .onDrag {
                    NotebookBoardColumnDropDelegate.dragProvider(columnID: section.column.id)
                } preview: {
                    Text(section.title)
                        .zoomedSystemFont(size: 12, weight: .semibold)
                        .lineLimit(1)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .frame(width: 200, alignment: .leading)
                        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 10))
                }
        }
    }

    @ViewBuilder
    private var header: some View {
        HStack(spacing: 6) {
            if renaming, section.list != nil {
                TextField("List name", text: $listTitle)
                    .textFieldStyle(.plain)
                    .zoomedSystemFont(size: 12, weight: .semibold)
                    .focused($renameFocused)
                    .onSubmit(commitRename)
                    .onExitCommand { renaming = false }
                    .onChange(of: renameFocused) { wasFocused, isFocused in
                        if wasFocused, !isFocused { commitRename() }
                    }
            } else {
                Text(section.title)
                    .zoomedSystemFont(size: 12, weight: .semibold)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .onTapGesture(count: 2) { if section.list != nil, !isReadOnly { startRename() } }
                if !section.tasks.isEmpty {
                    Text("\(section.tasks.count)")
                        .zoomedSystemFont(size: 11, weight: .medium)
                        .foregroundStyle(.tertiary)
                }
            }
            Spacer(minLength: 0)
            if section.list != nil, !isReadOnly, !renaming {
                listMenu
            }
        }
        .frame(minHeight: 20)
    }

    /// A list's own menu: rename it, move it along the row, delete it.
    private var listMenu: some View {
        Menu {
            Button("Rename", systemImage: "pencil") { startRename() }
            Divider()
            Button("Move Left", systemImage: "arrow.left") { moveList(by: -1) }
                .disabled(columnIndex == 0)
            Button("Move Right", systemImage: "arrow.right") { moveList(by: 1) }
                .disabled(columnIndex >= columnCount - 1)
            Divider()
            Button("Delete List", systemImage: "trash", role: .destructive) {
                // A list that still holds cards asks first: its cards go with it.
                if listCardCount == 0 { deleteList() } else { confirmsDelete = true }
            }
        } label: {
            Image(systemName: "ellipsis")
                .zoomedSystemFont(size: 11, weight: .semibold)
                .foregroundStyle(.secondary)
                .frame(width: 20, height: 20)
                .contentShape(Rectangle())
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .hoverHighlight(cornerRadius: 6, inset: 0)
        .help("List")
    }

    /// Every card in the list, those the lens, the search or Mine hides included.
    private var listCardCount: Int {
        guard let list = section.list else { return 0 }
        return vm.tasks(for: goal.id).filter { $0.listID == list.id && $0.status != .done }.count
    }

    private func startRename() {
        listTitle = section.title
        renaming = true
        renameFocused = true
    }

    private func commitRename() {
        guard renaming, let list = section.list else { return }
        renaming = false
        let trimmed = listTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != list.title else { return }
        Task { await vm.renameNotebookTaskList(list.id, notebookID: goal.id, to: trimmed) }
    }

    private func moveList(by offset: Int) {
        guard let list = section.list else { return }
        Task { await vm.moveNotebookTaskList(list.id, notebookID: goal.id, by: offset) }
    }

    private func deleteList() {
        guard let list = section.list else { return }
        Task { await vm.deleteNotebookTaskList(list.id, notebookID: goal.id) }
    }

    private func card(_ task: NotebookTaskRecord) -> some View {
        NotebookTaskRow(
            task: task,
            goal: goal,
            lists: lists,
            members: members,
            isTeamNotebook: isTeamNotebook,
            isReadOnly: isReadOnly,
            save: { changed in Task { await vm.saveNotebookTask(changed) } },
            delete: { Task { await vm.deleteNotebookTask(task.id, notebookID: goal.id) } }
        )
        // A card is the column's width and no wider: whatever it holds (an
        // unbroken address in a title, a long link) wraps or is cut at the
        // card's edge. A card that grew pushed the whole column under its
        // neighbour and past the board's left edge, out of reach.
        .frame(width: max(0, cardWidth), alignment: .leading)
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(Self.coordinateSpaceName)) } action: { frame in
            frames[task.id] = frame
        }
        .overlay(alignment: .top) {
            if dropTarget?.beforeID == task.id {
                SpaceBoardInsertionBar().offset(y: -5)
            }
        }
        .onDrag {
            SpaceBoardDropDelegate.dragProvider(taskID: task.id)
        } preview: {
            Text(task.title)
                .zoomedSystemFont(size: 12, weight: .medium)
                .lineLimit(2)
                .padding(10)
                .frame(width: 220, alignment: .leading)
                .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 10))
        }
    }

    private var addField: some View {
        HStack(spacing: 8) {
            Image(systemName: "plus")
                .zoomedSystemFont(size: 11, weight: .semibold)
                .foregroundStyle(.secondary)
            TextField("Add a card", text: $newTitle)
                .textFieldStyle(.plain)
                .zoomedSystemFont(size: 12)
                .focused($addFocused)
                .onSubmit(commitNewCard)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .overlay {
            RoundedRectangle(cornerRadius: 10)
                .strokeBorder(Color.primary.opacity(addFocused ? 0.22 : 0.08), lineWidth: 1)
        }
    }

    private func commitNewCard() {
        let title = newTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return }
        newTitle = ""
        add(title)
        // Stay in the field, so a list of cards can be typed one after another.
        addFocused = true
    }
}

// MARK: - Dragging a column

/// A column's one drop target, for a card and for a column dragged by its
/// header. A card goes to the card delegate; a column lands in front of this
/// column when the pointer is over its left half, else after it.
private struct NotebookBoardColumnDropDelegate: DropDelegate {
    let cards: SpaceBoardDropDelegate
    let columnWidth: CGFloat
    let isEnabled: Bool
    @Binding var dropsBefore: Bool?
    let move: @MainActor @Sendable (_ columnID: String, _ before: Bool) -> Void

    /// What a header drags: its column's id, for this process only.
    static func dragProvider(columnID: String) -> NSItemProvider {
        let provider = NSItemProvider()
        let data = Data(columnID.utf8)
        provider.registerDataRepresentation(forTypeIdentifier: UTType.boardColumn.identifier, visibility: .ownProcess) { completion in
            completion(data, nil)
            return nil
        }
        return provider
    }

    private func carriesColumn(_ info: DropInfo) -> Bool { info.hasItemsConforming(to: [.boardColumn]) }
    private func isBefore(_ info: DropInfo) -> Bool { info.location.x < columnWidth / 2 }
    /// As for a card: a last update after the button came up draws no line.
    private var isDragLive: Bool { NSEvent.pressedMouseButtons & 1 != 0 }

    func validateDrop(info: DropInfo) -> Bool {
        carriesColumn(info) ? isEnabled : cards.validateDrop(info: info)
    }

    func dropEntered(info: DropInfo) {
        guard carriesColumn(info) else { return cards.dropEntered(info: info) }
        dropsBefore = isDragLive ? isBefore(info) : nil
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        guard carriesColumn(info) else { return cards.dropUpdated(info: info) }
        dropsBefore = isDragLive ? isBefore(info) : nil
        return DropProposal(operation: .move)
    }

    func dropExited(info: DropInfo) {
        dropsBefore = nil
        cards.dropExited(info: info)
    }

    func performDrop(info: DropInfo) -> Bool {
        guard carriesColumn(info) else { return cards.performDrop(info: info) }
        let before = isBefore(info)
        dropsBefore = nil
        guard let provider = info.itemProviders(for: [.boardColumn]).first else { return false }
        let move = move
        provider.loadDataRepresentation(forTypeIdentifier: UTType.boardColumn.identifier) { data, _ in
            guard let data, let columnID = String(data: data, encoding: .utf8) else { return }
            Task { @MainActor in move(columnID, before) }
        }
        return true
    }
}

// MARK: - Row

struct NotebookTaskRow: View {
    @Environment(StudioViewModel.self) private var vm
    let task: NotebookTaskRecord
    let goal: LearningGoalRecord
    /// The board's own lists, offered beside the statuses in the card's menu.
    let lists: [NotebookTaskList]
    let members: [TeamMemberRecord]
    let isTeamNotebook: Bool
    let isReadOnly: Bool
    let save: (NotebookTaskRecord) -> Void
    let delete: () -> Void

    @State private var showsDatePicker = false
    @State private var showsLinkPicker = false
    @State private var showsDetail = false
    @State private var hovering = false

    init(
        task: NotebookTaskRecord,
        goal: LearningGoalRecord,
        lists: [NotebookTaskList] = [],
        members: [TeamMemberRecord],
        isTeamNotebook: Bool,
        isReadOnly: Bool,
        save: @escaping (NotebookTaskRecord) -> Void,
        delete: @escaping () -> Void
    ) {
        self.task = task
        self.goal = goal
        self.lists = lists
        self.members = members
        self.isTeamNotebook = isTeamNotebook
        self.isReadOnly = isReadOnly
        self.save = save
        self.delete = delete
    }

    private var isDone: Bool { task.status == .done }
    private var column: NotebookTaskBoard.Column { NotebookTaskBoard.column(of: task, listIDs: Set(lists.map(\.id))) }
    private var isOverdue: Bool { NotebookTaskBoard.isOverdue(task, now: Date()) }
    /// The chats, Pages and sources the card points at, in the card's order.
    private var linkedTargets: [NotebookTaskLink.Target] { vm.linkedTargets(of: task) }

    /// The time the card's past calendar sessions add up to (`loadBoardCardMinutes`).
    private var spentMinutes: Int { vm.boardCardMinutes[task.id] ?? 0 }

    private var hasDetails: Bool {
        task.dueAt != nil || !linkedTargets.isEmpty || (isTeamNotebook && task.assigneeRecordName != nil) || spentMinutes > 0
    }

    /// The chat this card was taken into, when this Mac holds it.
    private var chatSession: ReviewSessionRecord? {
        guard let chatID = task.chatID else { return nil }
        return vm.reviewSessionLinks.first { $0.id == chatID }
    }

    var body: some View {
        // No status circle: the column a card sits in already says its
        // status (product owner, 2026-11-28: "no need on the board for these
        // circles"). A card moves by dragging or from its menu.
        HStack(alignment: .top, spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                // The title reads as text; a click on the card opens it to
                // edit (`BoardCardDetailView`), as a Trello card opens.
                Text(task.title)
                    .zoomedSystemFont(size: 12, weight: .medium)
                    .lineLimit(6)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
                    .foregroundStyle(isDone ? Color.secondary : Color.primary)

                // Only what is set shows here; an empty due date, assignee,
                // link or note is added from the card's context menu, so a
                // plain card carries no row of small icons.
                if hasDetails {
                    // Wraps onto more lines rather than widening the card: a card
                    // can link any number of chats, Pages and sources.
                    FlowLayout(spacing: 4) {
                        if task.dueAt != nil { dueMenu }
                        if spentMinutes > 0 { timeChip }
                        if isTeamNotebook, task.assigneeRecordName != nil { assigneeMenu }
                        ForEach(linkedTargets, id: \.self) { target in
                            linkChip(target)
                        }
                    }
                    .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
                }

                if !task.notes.isEmpty {
                    // A preview; the card's detail edits the notes.
                    Self.notesText(task.notes)
                        .zoomedSystemFont(size: 11)
                        .foregroundStyle(.secondary)
                        .tint(Color.primary.opacity(0.75))
                        .lineLimit(4)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
                        .padding(.top, 2)
                }
            }
            .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
            .layoutPriority(1)

            // Take the card into a chat: a hover button that opens the linked
            // chat when there is one. Its width is always held, so the title
            // does not reflow as the pointer passes over the card.
            Button {
                vm.requestBoardCardChat(task)
            } label: {
                Image(systemName: chatSession == nil ? "bubble.left" : "bubble.left.fill")
                    .zoomedSystemFont(size: 12, weight: .medium)
                    .foregroundStyle(.secondary)
                    .frame(width: 22, height: 22)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.hoverWash(cornerRadius: 6, inset: -2))
            .opacity(hovering ? 1 : 0)
            .allowsHitTesting(hovering)
            .help(chatSession == nil ? "Chat about this" : "Open the chat")
            .accessibilityLabel(chatSession == nil ? "Chat about this" : "Open the chat")
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            Color.primary.opacity(hovering ? 0.045 : 0.025),
            in: RoundedRectangle(cornerRadius: 10)
        )
        .contentShape(RoundedRectangle(cornerRadius: 10))
        .onTapGesture { showsDetail = true }
        .onHover { hovering = $0 }
        .sheet(isPresented: $showsDetail) {
            BoardCardDetailView(task: task, lists: lists, isReadOnly: isReadOnly)
                .environment(vm)
        }
        // A `foreverlm://card/<id>` link (a calendar session's notes) opens this card.
        .onChange(of: vm.pendingBoardCardID, initial: true) { _, id in
            guard id == task.id else { return }
            vm.pendingBoardCardID = nil
            showsDetail = true
        }
        .overlay(alignment: .bottomLeading) { datePickerPopover }
        .overlay(alignment: .bottomTrailing) {
            Color.clear.frame(width: 0, height: 0).popover(isPresented: $showsLinkPicker, arrowEdge: .bottom) {
                NotebookTaskLinkPicker(task: task) { showsLinkPicker = false }
            }
        }
        .contextMenu {
            Button("Open Card", systemImage: "rectangle.portrait.and.arrow.forward") { showsDetail = true }
            Button(chatSession == nil ? "Chat About This" : "Open Chat", systemImage: "bubble.left") {
                vm.requestBoardCardChat(task)
            }
            Divider()
            ForEach(NotebookTaskStatus.allCases, id: \.self) { status in
                columnItem(.status(status), title: status.title, symbol: status.symbolName)
                if status == .doing {
                    ForEach(lists) { list in
                        columnItem(.list(list.id), title: list.title, symbol: "list.bullet")
                    }
                }
            }
            if !isReadOnly {
                Divider()
                Menu("Due Date", systemImage: "calendar") { dueChoices }
                if isTeamNotebook {
                    Menu("Assign", systemImage: "person.crop.circle.badge.plus") { assigneeChoices }
                }
                Button("Add Link…", systemImage: "link") { showsLinkPicker = true }
                Divider()
                Button(role: .destructive, action: delete) {
                    Label("Delete Task", systemImage: "trash")
                }
            }
        }
    }

    /// A card's notes as inline markdown: a `[title](foreverlm://source/…)`
    /// link draws as its title and opens the source through the window's
    /// `openURL`.
    static func notesText(_ notes: String) -> Text {
        if let attributed = try? AttributedString(
            markdown: notes,
            options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        ) {
            return Text(attributed)
        }
        return Text(notes)
    }

    /// The card's menu item for one column: a checkmark on the one it is in.
    private func columnItem(_ target: NotebookTaskBoard.Column, title: String, symbol: String) -> some View {
        Button {
            save(NotebookTaskBoard.placing(task, in: target))
        } label: {
            Label(title, systemImage: target == column ? "checkmark" : symbol)
        }
        .disabled(isReadOnly || target == column)
    }

    @ViewBuilder
    private var dueChoices: some View {
        ForEach(NotebookTaskBoard.DuePreset.allCases, id: \.self) { preset in
            Button(preset.title) {
                saveDue(NotebookTaskBoard.dueDate(for: preset, now: Date()))
            }
        }
        Button("Pick a Date…") { showsDatePicker = true }
        if task.dueAt != nil {
            Divider()
            Button("Clear Due Date", role: .destructive) { saveDue(nil) }
        }
    }

    private var dueMenu: some View {
        Menu {
            dueChoices
        } label: {
            HStack(spacing: 4) {
                Image(systemName: isOverdue ? "calendar.badge.exclamationmark" : "calendar")
                    .zoomedSystemFont(size: 10, weight: .medium)
                if let dueAt = task.dueAt {
                    Text(dueAt.formatted(date: .abbreviated, time: .omitted))
                        .zoomedSystemFont(size: 10, weight: .medium)
                }
            }
            .foregroundStyle(isOverdue ? Color.red : (task.dueAt == nil ? Color.secondary : Color.primary.opacity(0.75)))
            .padding(.horizontal, task.dueAt == nil ? 0 : 5)
            .frame(minWidth: 20, minHeight: 20)
            .contentShape(Rectangle())
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .hoverHighlight(cornerRadius: 6, inset: 0)
        .disabled(isReadOnly)
        .help(task.dueAt == nil ? "Set a due date" : (isOverdue ? "Overdue" : "Due date"))
    }

    /// The date picker hangs off the card, so "Pick a Date…" from the context
    /// menu opens it when no due-date chip exists yet.
    private var datePickerPopover: some View {
        Color.clear.frame(width: 0, height: 0).popover(isPresented: $showsDatePicker, arrowEdge: .bottom) {
            DatePicker(
                "Due",
                selection: Binding(
                    get: { task.dueAt ?? NotebookTaskBoard.dueDate(for: .today, now: Date()) ?? Date() },
                    set: { picked in
                        // Same end-of-day rule as the presets: the day is the
                        // promise, not the minute the picker happened to hold.
                        let calendar = Calendar.current
                        let end = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: picked))?
                            .addingTimeInterval(-60)
                        saveDue(end ?? picked)
                    }
                ),
                displayedComponents: .date
            )
            .datePickerStyle(.graphical)
            .labelsHidden()
            .padding(12)
        }
    }

    @ViewBuilder
    private var assigneeChoices: some View {
        Button {
            saveAssignee(nil)
        } label: {
            if task.assigneeRecordName == nil {
                Label("Unassigned", systemImage: "checkmark")
            } else {
                Text("Unassigned")
            }
        }
        if !members.isEmpty { Divider() }
        ForEach(members) { member in
            Button {
                saveAssignee(member)
            } label: {
                if member.userRecordName == task.assigneeRecordName {
                    Label(member.displayName, systemImage: "checkmark")
                } else {
                    Text(member.displayName)
                }
            }
        }
    }

    private var assigneeMenu: some View {
        Menu {
            assigneeChoices
        } label: {
            HStack(spacing: 4) {
                if let name = task.assigneeDisplayName, task.assigneeRecordName != nil {
                    TeamMemberAvatar(initials: TeamMemberRecord.initials(for: name), size: 16)
                    Text(name)
                        .zoomedSystemFont(size: 10, weight: .medium)
                        .foregroundStyle(Color.primary.opacity(0.75))
                        .lineLimit(1)
                } else {
                    Image(systemName: "person.crop.circle.badge.plus")
                        .zoomedSystemFont(size: 10, weight: .medium)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, task.assigneeRecordName == nil ? 0 : 5)
            .frame(minWidth: 20, minHeight: 20)
            .contentShape(Rectangle())
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .hoverHighlight(cornerRadius: 6, inset: 0)
        .disabled(isReadOnly)
        .help(task.assigneeDisplayName.map { "Assigned to \($0)" } ?? "Assign")
    }

    /// The time spent on the card, from its calendar sessions; a click opens the card.
    private var timeChip: some View {
        Button {
            showsDetail = true
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "clock")
                    .zoomedSystemFont(size: 10, weight: .medium)
                Text(PlanQuarterWeeks.hoursText(spentMinutes))
                    .zoomedSystemFont(size: 10, weight: .medium)
                    .monospacedDigit()
            }
            .foregroundStyle(Color.primary.opacity(0.75))
            .padding(.horizontal, 5)
            .frame(minHeight: 20)
            .contentShape(Rectangle())
        }
        .buttonStyle(.hoverWash(cornerRadius: 6, inset: 0))
        .help("Time spent, from your calendar")
    }

    // MARK: Links

    /// One chip a linked chat, Page or source: a click opens it, its menu
    /// opens it or takes it off the card. One the library no longer holds
    /// reads "Missing" and can still be removed.
    private func linkChip(_ target: NotebookTaskLink.Target) -> some View {
        let title = vm.title(ofLinked: target)
        return Menu {
            Button("Open", systemImage: Self.symbol(for: target)) { vm.openLinked(target) }
                .disabled(title == nil)
            if case .source(let id) = target { OtherWindowSourceMenuItem(sourceID: id) }
            if case .page(let id) = target { OtherWindowMenuItem(.doc(id)) }
            if !isReadOnly {
                Divider()
                Button("Remove Link", role: .destructive) {
                    Task { await vm.removeLink(target, from: task) }
                }
            }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: Self.symbol(for: target))
                    .zoomedSystemFont(size: 10, weight: .medium)
                Text(title ?? "Missing")
                    .zoomedSystemFont(size: 10, weight: .medium)
                    .lineLimit(1)
                    .frame(maxWidth: 180, alignment: .leading)
            }
            .foregroundStyle(title == nil ? Color.secondary : Color.primary.opacity(0.75))
            .padding(.horizontal, 5)
            .frame(minHeight: 20)
            .contentShape(Rectangle())
        } primaryAction: {
            if title != nil { vm.openLinked(target) }
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .hoverHighlight(cornerRadius: 6, inset: 0)
        .help(title.map { "Open \u{201C}\($0)\u{201D}" } ?? "No longer in this library")
    }

    static func symbol(for target: NotebookTaskLink.Target) -> String {
        switch target {
        case .chat: return "bubble.left"
        case .page: return "doc.text"
        case .source: return "book"
        }
    }

    private func saveDue(_ dueAt: Date?) {
        var changed = task
        changed.dueAt = dueAt
        changed.updatedAt = Date()
        save(changed)
    }

    private func saveAssignee(_ member: TeamMemberRecord?) {
        var changed = task
        changed.assigneeRecordName = member?.userRecordName
        changed.assigneeDisplayName = member?.displayName
        changed.updatedAt = Date()
        save(changed)
    }
}

// MARK: - New list

/// The end of the board's row of columns: New list, which opens into a field
/// that names a list and adds it. The field stays open after a list is added,
/// so several can be typed one after another; Escape or an empty field
/// leaving focus closes it.
private struct NotebookTaskNewListField: View {
    @Environment(StudioViewModel.self) private var vm
    let notebookID: String

    @State private var editing = false
    @State private var title = ""
    @FocusState private var focused: Bool

    var body: some View {
        Group {
            if editing {
                TextField("List name", text: $title)
                    .textFieldStyle(.plain)
                    .zoomedSystemFont(size: 12, weight: .semibold)
                    .focused($focused)
                    .onSubmit(commit)
                    .onExitCommand(perform: close)
                    .onChange(of: focused) { wasFocused, isFocused in
                        if wasFocused, !isFocused, title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { close() }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                    .background(Color.primary.opacity(0.03), in: RoundedRectangle(cornerRadius: 12))
                    .overlay {
                        RoundedRectangle(cornerRadius: 12)
                            .strokeBorder(Color.primary.opacity(focused ? 0.22 : 0.08), lineWidth: 1)
                    }
            } else {
                Button {
                    editing = true
                    focused = true
                } label: {
                    Label("New list", systemImage: "plus")
                        .zoomedSystemFont(size: 12, weight: .medium)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 10)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.hoverWash(cornerRadius: 12, inset: 0))
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }

    private func commit() {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            close()
            return
        }
        title = ""
        focused = true
        Task { await vm.addNotebookTaskList(notebookID: notebookID, title: trimmed) }
    }

    private func close() {
        title = ""
        editing = false
    }
}

// MARK: - Add Link

/// What a card's Add Link… opens: one search over the library's chats, Pages
/// and sources, as a Jira issue's "Link" dialog searches issues. A row the card
/// already links shows a checkmark; any other row links on a click, and the
/// picker stays open so a packet of work can be gathered in one go.
struct NotebookTaskLinkPicker: View {
    @Environment(StudioViewModel.self) private var vm
    let task: NotebookTaskRecord
    let close: () -> Void

    enum Scope: String, CaseIterable, Identifiable {
        case all = "All"
        case chats = "Chats"
        case pages = "Pages"
        case sources = "Sources"
        var id: String { rawValue }
    }

    struct Candidate: Identifiable, Equatable {
        let target: NotebookTaskLink.Target
        let title: String
        var id: String { target.ref }
    }

    @State private var query = ""
    @State private var scope: Scope = .all
    @FocusState private var searchFocused: Bool

    private static let limit = 60

    private var linked: Set<NotebookTaskLink.Target> { Set(vm.linkedTargets(of: task)) }

    /// The newest chats first; Pages and sources in the library's own order.
    private var candidates: [Candidate] {
        let words = query.trimmingCharacters(in: .whitespacesAndNewlines)
        func matches(_ title: String) -> Bool { words.isEmpty || title.localizedCaseInsensitiveContains(words) }
        var found: [Candidate] = []
        if scope == .all || scope == .chats {
            for chat in vm.reviewSessionLinks.sorted(by: { $0.createdAt > $1.createdAt }) where matches(chat.title) {
                found.append(Candidate(target: .chat(chat.id), title: chat.title))
                if found.count >= Self.limit { return found }
            }
        }
        if scope == .all || scope == .pages {
            for page in vm.artifacts where matches(page.title) && !vm.isAudioOverview(page) {
                found.append(Candidate(target: .page(page.id), title: page.title))
                if found.count >= Self.limit * 2 { return found }
            }
        }
        if scope == .all || scope == .sources {
            for source in vm.articles where matches(source.title) {
                found.append(Candidate(target: .source(source.id), title: source.title))
                if found.count >= Self.limit * 3 { return found }
            }
        }
        return found
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                TextField("Search chats, Pages and sources", text: $query)
                    .textFieldStyle(.plain)
                    .focused($searchFocused)
                    .onExitCommand(perform: close)
            }
            .zoomedSystemFont(size: 12)
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(Color.primary.opacity(0.05), in: Capsule())

            Picker("Kind", selection: $scope) {
                ForEach(Scope.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            let rows = candidates
            if rows.isEmpty {
                Text(query.isEmpty ? "Nothing to link yet" : "No matches")
                    .zoomedSystemFont(size: 12)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 80)
            } else {
                ScrollView(.vertical) {
                    LazyVStack(alignment: .leading, spacing: 2) {
                        ForEach(rows) { row in
                            candidateRow(row)
                        }
                    }
                }
                .frame(height: 300)
            }
        }
        .padding(12)
        .frame(width: 360)
        .onAppear { searchFocused = true }
    }

    private func candidateRow(_ row: Candidate) -> some View {
        let isLinked = linked.contains(row.target)
        return Button {
            guard !isLinked else { return }
            Task { await vm.addLink(row.target, to: task) }
        } label: {
            HStack(spacing: 8) {
                Image(systemName: NotebookTaskRow.symbol(for: row.target))
                    .zoomedSystemFont(size: 11, weight: .medium)
                    .foregroundStyle(.secondary)
                    .frame(width: 16)
                Text(row.title.isEmpty ? "Untitled" : row.title)
                    .zoomedSystemFont(size: 12)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if isLinked {
                    Image(systemName: "checkmark")
                        .zoomedSystemFont(size: 11, weight: .semibold)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .contentShape(Rectangle())
        }
        .buttonStyle(.hoverWash(cornerRadius: 6, inset: 0))
        .disabled(isLinked)
        .help(isLinked ? "Already linked" : "Link to this card")
    }
}
