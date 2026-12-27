#if os(macOS)
import AppKit
import SwiftUI

// MARK: - A card, opened
//
// A click on a Board card opens it, as a Trello card opens (product owner,
// 2026-11-28: "clicking a card should show more detail"). The Board stays a
// place to dump ideas, so the card holds only what a card already has —
// its words, its column, a due day, its links — and its sessions: the
// blocks on the Mac's Calendar that link it, which say how much time it has
// had and put more on the week (`StudioViewModel+BoardSessions.swift`).

struct BoardCardDetailView: View {
    @Environment(StudioViewModel.self) private var vm
    @Environment(\.dismiss) private var dismiss
    let taskID: String
    let notebookID: String
    let lists: [NotebookTaskList]
    let isReadOnly: Bool

    @State private var title: String
    /// Where a conference or a professor is; the notes field leaves it out.
    @State private var place: String
    @State private var notes: String
    @State private var editingNotes = false
    @State private var showsLinkPicker = false
    @State private var sessions: [AppleCalendarEvent] = []
    @State private var sessionsRead = false
    @State private var sessionError: String?
    @State private var planning = false
    @State private var planStart = BoardCardDetailView.nextHalfHour(after: Date())
    @State private var planMinutes = 60
    @State private var saving = false
    @FocusState private var notesFocused: Bool

    init(task: NotebookTaskRecord, lists: [NotebookTaskList], isReadOnly: Bool) {
        taskID = task.id
        notebookID = task.notebookID
        self.lists = lists
        self.isReadOnly = isReadOnly
        _title = State(initialValue: task.title)
        let placed = NotebookTaskBoard.hasPlace(task) ? NotebookTaskBoard.splitPlace(task.notes) : ("", task.notes)
        _place = State(initialValue: placed.0)
        _notes = State(initialValue: placed.1)
    }

    /// The card as last loaded; nil once it is deleted.
    private var task: NotebookTaskRecord? {
        vm.tasks(for: notebookID).first { $0.id == taskID }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let task {
                header(task)
                Divider()
                ScrollView {
                    VStack(alignment: .leading, spacing: 22) {
                        TextField("Card", text: $title, axis: .vertical)
                            .textFieldStyle(.plain)
                            .zoomedSystemFont(size: 18, weight: .semibold)
                            .lineLimit(1...5)
                            .onSubmit { commitTitle(task) }
                            .disabled(isReadOnly)
                        if NotebookTaskBoard.hasPlace(task) || !place.isEmpty { placeSection(task) }
                        notesSection(task)
                        linksSection(task)
                        timeSection(task)
                    }
                    .padding(24)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            } else {
                SpaceEmptyLine(systemImage: "rectangle.on.rectangle", text: "This card is gone")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(width: 560)
        .frame(minHeight: 460, idealHeight: 620)
        .task(id: taskID) { await readSessions() }
        .onDisappear { if let task { commitAll(task) } }
        .accessibilityIdentifier("space.board.cardDetail")
    }

    // MARK: Header

    private func header(_ task: NotebookTaskRecord) -> some View {
        let column = NotebookTaskBoard.column(of: task, listIDs: Set(lists.map(\.id)))
        return HStack(spacing: 10) {
            Menu {
                ForEach(NotebookTaskStatus.allCases, id: \.self) { status in
                    columnButton(task, .status(status), title: status.title, current: column)
                    if status == .doing {
                        ForEach(lists) { list in
                            columnButton(task, .list(list.id), title: list.title, current: column)
                        }
                    }
                }
            } label: {
                Text(columnTitle(column))
                    .zoomedSystemFont(size: 12, weight: .medium)
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .disabled(isReadOnly)
            .help("Move to another list")

            dueControl(task)

            if NotebookTaskBoard.isPerson(task), !isReadOnly {
                reachedOutControl(task)
            }

            Spacer(minLength: 8)

            Button {
                commitAll(task)
                vm.requestBoardCardChat(task)
                dismiss()
            } label: {
                Label(task.chatID == nil ? "Chat About This" : "Open Chat", systemImage: "bubble.left")
                    .zoomedSystemFont(size: 12, weight: .medium)
            }
            .buttonStyle(.hoverWash(cornerRadius: 6, inset: -4))

            Menu {
                Button("Delete Card", role: .destructive) {
                    Task { await vm.deleteNotebookTask(task.id, notebookID: notebookID) }
                    dismiss()
                }
            } label: {
                Image(systemName: "ellipsis")
            }
            .accessibilityLabel("Card Actions")
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .disabled(isReadOnly)

            Button {
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .zoomedSystemFont(size: 11, weight: .semibold)
                    .foregroundStyle(.secondary)
                    .frame(width: 22, height: 22)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.hoverWash(cornerRadius: 6, inset: 0))
            .keyboardShortcut(.cancelAction)
            .help("Close")
            .accessibilityLabel("Close")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    private func columnTitle(_ column: NotebookTaskBoard.Column) -> String {
        switch column {
        case .status(let status): return status.title
        case .list(let id): return lists.first { $0.id == id }?.title ?? NotebookTaskStatus.todo.title
        }
    }

    private func columnButton(_ task: NotebookTaskRecord, _ target: NotebookTaskBoard.Column, title: String, current: NotebookTaskBoard.Column) -> some View {
        Button {
            save(NotebookTaskBoard.placing(task, in: target))
        } label: {
            if target == current { Label(title, systemImage: "checkmark") } else { Text(title) }
        }
    }

    @ViewBuilder
    private func dueControl(_ task: NotebookTaskRecord) -> some View {
        Menu {
            ForEach(NotebookTaskBoard.DuePreset.allCases, id: \.self) { preset in
                Button(preset.title) { saveDue(task, NotebookTaskBoard.dueDate(for: preset, now: Date())) }
            }
            if task.dueAt != nil {
                Divider()
                Button("Clear Due Date", role: .destructive) { saveDue(task, nil) }
            }
        } label: {
            Label(
                task.dueAt.map {
                    NotebookTaskBoard.dateLabel(of: task) + " " + $0.formatted(date: .abbreviated, time: .omitted)
                } ?? (task.listID == NotebookTaskBoard.conferencesListID ? "Start Date" : "Due Date"),
                systemImage: "calendar"
            )
            .zoomedSystemFont(size: 12)
            .foregroundStyle(NotebookTaskBoard.isOverdue(task, now: Date()) ? Color.red : Color.secondary)
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .disabled(isReadOnly)
    }

    /// **Reached Out** on a person: today goes into the notes (the ones being
    /// typed included) and the next reach-out becomes the due date.
    private func reachedOutControl(_ task: NotebookTaskRecord) -> some View {
        Menu {
            ForEach(NotebookTaskBoard.FollowUp.allCases, id: \.self) { followUp in
                Button(followUp.title) {
                    var current = task
                    current.notes = NotebookTaskBoard.joinPlace(place, notes)
                    let changed = NotebookTaskBoard.reachedOut(current, followUp: followUp, now: Date())
                    notes = place.isEmpty ? changed.notes : NotebookTaskBoard.splitPlace(changed.notes).rest
                    save(changed)
                }
            }
        } label: {
            Label("Reached Out", systemImage: "checkmark.message")
                .zoomedSystemFont(size: 12)
                .foregroundStyle(.secondary)
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .help("Log today's contact and set when to reach out next")
    }

    // MARK: Location

    private func placeSection(_ task: NotebookTaskRecord) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionLabel("Location")
            TextField("City, or university and city", text: $place)
                .textFieldStyle(.plain)
                .zoomedSystemFont(size: 13)
                .onSubmit { commitAll(task) }
                .padding(10)
                .background(Color.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 8))
                .disabled(isReadOnly)
        }
    }

    // MARK: Notes

    private func notesSection(_ task: NotebookTaskRecord) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionLabel("Notes")
            if editingNotes || notes.isEmpty {
                TextField("Add more detail…", text: $notes, axis: .vertical)
                    .textFieldStyle(.plain)
                    .zoomedSystemFont(size: 13)
                    .lineLimit(3...20)
                    .focused($notesFocused)
                    .onChange(of: notesFocused) { wasFocused, isFocused in
                        if wasFocused, !isFocused {
                            commitNotes(task)
                            editingNotes = false
                        }
                    }
                    .padding(10)
                    .background(Color.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 8))
                    .disabled(isReadOnly)
            } else {
                // Read as text, a link as its title; a click beside a link edits.
                NotebookTaskRow.notesText(notes)
                    .zoomedSystemFont(size: 13)
                    .tint(Color.primary.opacity(0.8))
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(10)
                    .background(Color.primary.opacity(0.02), in: RoundedRectangle(cornerRadius: 8))
                    .contentShape(Rectangle())
                    .onTapGesture {
                        guard !isReadOnly else { return }
                        editingNotes = true
                        notesFocused = true
                    }
                    .textSelection(.enabled)
                    .accessibilityAction(named: Text("Edit Notes")) {
                        guard !isReadOnly else { return }
                        editingNotes = true
                        notesFocused = true
                    }
            }
        }
    }

    // MARK: Links

    private func linksSection(_ task: NotebookTaskRecord) -> some View {
        let targets = vm.linkedTargets(of: task)
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                sectionLabel("Links")
                Spacer()
                if !isReadOnly {
                    Button("Add Link…", systemImage: "plus") { showsLinkPicker = true }
                        .buttonStyle(.hoverWash)
                        .zoomedSystemFont(size: 12)
                        .popover(isPresented: $showsLinkPicker, arrowEdge: .bottom) {
                            NotebookTaskLinkPicker(task: task) { showsLinkPicker = false }
                        }
                }
            }
            if targets.isEmpty {
                Text("No chats, Pages or sources linked")
                    .zoomedSystemFont(size: 12.5)
                    .foregroundStyle(.secondary)
            } else {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(targets, id: \.self) { target in
                        linkRow(target, task: task)
                    }
                }
            }
        }
    }

    private func linkRow(_ target: NotebookTaskLink.Target, task: NotebookTaskRecord) -> some View {
        let title = vm.title(ofLinked: target)
        return Button {
            vm.openLinked(target)
            dismiss()
        } label: {
            HStack(spacing: 9) {
                Image(systemName: NotebookTaskRow.symbol(for: target))
                    .zoomedSystemFont(size: 12)
                    .foregroundStyle(.secondary)
                    .frame(width: 16)
                Text(title ?? "Missing")
                    .zoomedSystemFont(size: 13)
                    .foregroundStyle(title == nil ? Color.secondary : Color.primary)
                    .lineLimit(1)
                Spacer(minLength: 8)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .contentShape(Rectangle())
        }
        .buttonStyle(.hoverWash(cornerRadius: 6, inset: 0))
        .disabled(title == nil)
        .contextMenu {
            if !isReadOnly {
                Button("Remove Link", role: .destructive) {
                    Task { await vm.removeLink(target, from: task) }
                }
            }
        }
    }

    // MARK: Time

    private func timeSection(_ task: NotebookTaskRecord) -> some View {
        let now = Date()
        let spent = StudioViewModel.spentMinutes(sessions, now: now)[task.id] ?? 0
        let ahead = sessions.filter { $0.start > now }
        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                sectionLabel("Time")
                if spent > 0 || !ahead.isEmpty {
                    Text(timeSummary(spent: spent, ahead: ahead.count))
                        .zoomedSystemFont(size: 12)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
                Spacer()
                if !isReadOnly, AppleCalendarService.shared.isConnected, !planning {
                    Button("Plan a Session", systemImage: "calendar.badge.plus") {
                        planStart = Self.nextHalfHour(after: Date())
                        planning = true
                    }
                    .buttonStyle(.hoverWash)
                    .zoomedSystemFont(size: 12)
                    .accessibilityIdentifier("space.board.cardDetail.planSession")
                }
            }
            if planning { planRow(task) }
            if !AppleCalendarService.shared.isConnected {
                Text("Turn on the Mac's Calendar in Plugins to keep time on cards.")
                    .zoomedSystemFont(size: 12)
                    .foregroundStyle(.secondary)
            } else if sessions.isEmpty, sessionsRead, !planning {
                Text("No sessions yet. A block on your calendar whose notes link this card counts here.")
                    .zoomedSystemFont(size: 12.5)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(sessions, id: \.occurrenceKey) { event in
                        sessionRow(event, now: now)
                    }
                }
            }
            if let sessionError {
                Text(sessionError)
                    .zoomedSystemFont(size: 11.5)
                    .foregroundStyle(.errorText)
                    .textSelection(.enabled)
            }
        }
    }

    private func timeSummary(spent: Int, ahead: Int) -> String {
        var parts: [String] = []
        if spent > 0 { parts.append("\(PlanQuarterWeeks.hoursText(spent)) spent") }
        if ahead > 0 { parts.append("\(ahead) planned") }
        return parts.joined(separator: " · ")
    }

    private func sessionRow(_ event: AppleCalendarEvent, now: Date) -> some View {
        let isPast = event.end <= now
        let minutes = max(0, Int(event.end.timeIntervalSince(event.start) / 60))
        return Button {
            AppleCalendarService.openInCalendarApp(event)
        } label: {
            HStack(spacing: 10) {
                Circle()
                    .fill(event.calendarColor.map { Color(cgColor: $0.cgColor) } ?? Color.secondary)
                    .frame(width: 7, height: 7)
                Text(event.start.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()))
                    .zoomedSystemFont(size: 12.5, weight: .medium)
                    .frame(width: 92, alignment: .leading)
                Text("\(SpacePlanPage.timeText(event.start)) – \(SpacePlanPage.timeText(event.end))")
                    .zoomedSystemFont(size: 12.5)
                    .foregroundStyle(.secondary)
                Spacer(minLength: 8)
                Text(PlanQuarterWeeks.hoursText(minutes))
                    .zoomedSystemFont(size: 12)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .contentShape(Rectangle())
            .opacity(isPast ? 0.7 : 1)
        }
        .buttonStyle(.hoverWash(cornerRadius: 6, inset: 0))
        .help("Show in Calendar")
    }

    private func planRow(_ task: NotebookTaskRecord) -> some View {
        HStack(spacing: 10) {
            DatePicker("Start", selection: $planStart, displayedComponents: [.date, .hourAndMinute])
                .labelsHidden()
                .datePickerStyle(.compact)
            Picker("Length", selection: $planMinutes) {
                ForEach([30, 60, 90, 120, 180], id: \.self) { minutes in
                    Text(PlanQuarterWeeks.hoursText(minutes)).tag(minutes)
                }
            }
            .labelsHidden()
            .fixedSize()
            Spacer(minLength: 8)
            Button("Cancel") { planning = false }
                .buttonStyle(.hoverWash)
            Button("Add to Calendar") { plan(task) }
                .keyboardShortcut(.defaultAction)
                .disabled(saving)
        }
        .zoomedSystemFont(size: 12)
        .padding(10)
        .background(Color.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 8))
    }

    private func plan(_ task: NotebookTaskRecord) {
        saving = true
        Task {
            do {
                _ = try await vm.planBoardSession(task, start: planStart, minutes: planMinutes)
                sessionError = nil
                planning = false
                await readSessions()
            } catch {
                sessionError = "Could not add the session: \(error.localizedDescription)"
            }
            saving = false
        }
    }

    private func readSessions() async {
        guard let task else { return }
        do {
            sessions = try await vm.boardCardSessions(task)
            sessionError = nil
        } catch {
            sessionError = "Could not read the calendar: \(error.localizedDescription)"
        }
        sessionsRead = true
    }

    /// The next whole or half hour from now, where a planned session starts.
    static func nextHalfHour(after date: Date) -> Date {
        let calendar = Calendar.current
        let minute = calendar.component(.minute, from: date)
        let add = minute < 30 ? 30 - minute : 60 - minute
        let next = calendar.date(byAdding: .minute, value: add, to: date) ?? date
        return calendar.date(bySetting: .second, value: 0, of: next) ?? next
    }

    // MARK: Saving

    private func sectionLabel(_ text: String) -> some View {
        Text(text.uppercased())
            .zoomedSystemFont(size: 10.5, weight: .semibold)
            .foregroundStyle(.secondary)
            .tracking(0.4)
    }

    private func save(_ changed: NotebookTaskRecord) {
        Task { await vm.saveNotebookTask(changed) }
    }

    private func saveDue(_ task: NotebookTaskRecord, _ dueAt: Date?) {
        var changed = task
        changed.dueAt = dueAt
        changed.updatedAt = Date()
        save(changed)
    }

    private func commitAll(_ task: NotebookTaskRecord) {
        var changed = task
        let trimmedTitle = title.components(separatedBy: .newlines).joined(separator: " ").trimmingCharacters(in: .whitespaces)
        let trimmedNotes = NotebookTaskBoard.joinPlace(place, notes)
        if !trimmedTitle.isEmpty { changed.title = trimmedTitle }
        changed.notes = trimmedNotes
        guard changed.title != task.title || changed.notes != task.notes else { return }
        changed.updatedAt = Date()
        save(changed)
    }

    private func commitTitle(_ task: NotebookTaskRecord) { commitAll(task) }
    private func commitNotes(_ task: NotebookTaskRecord) { commitAll(task) }
}
#endif
