import SwiftUI
import AppKit

// MARK: - What the agents came up with
//
// Tasks › Results (product owner, 2026-11-28: "a view for me; when i put
// agents to work; to look into what the agents came up with. linked to my
// goals; projects calendar etc", and "it should just be a place for me to
// dump my ideas"). One feed, newest first, of every scheduled task's runs
// that produced a chat: what the chat is called, the first lines of what it
// found, the Notebook it is filed under and when it ran. A click reads the
// chat; Add to Board turns a result into a card linked to it, where it can
// be planned onto the calendar like any idea. Nothing is stored here: the
// runs are the scheduled tasks' receipts and the results are their chats.

struct AgentResultsList: View {
    @Environment(StudioViewModel.self) private var vm
    let details: [ScheduledTaskDetail]

    /// How many results the feed lists.
    static let limit = 80

    struct Item: Identifiable, Equatable {
        let run: ScheduledTaskRun
        let taskTitle: String
        let notebookID: String?
        var id: String { run.id }
        var chatID: String { run.sessionID ?? "" }
        var finishedAt: Date { run.finishedAt ?? run.startedAt }
    }

    /// Every run that produced a chat, newest first. Pure, so it can be tested.
    static func items(_ details: [ScheduledTaskDetail], limit: Int = Self.limit) -> [Item] {
        details
            .flatMap { detail in
                detail.runs
                    .filter { $0.sessionID != nil && $0.status != .running }
                    .map { Item(run: $0, taskTitle: detail.task.title, notebookID: detail.task.notebookID) }
            }
            .sorted { $0.finishedAt > $1.finishedAt }
            .prefix(limit)
            .map { $0 }
    }

    var body: some View {
        let items = Self.items(details)
        if items.isEmpty {
            ContentUnavailableView {
                Label("No results yet", systemImage: "tray")
            } description: {
                Text("Each time a task runs, the chat it wrote shows here.")
            }
        } else {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                        if index == 0 || !Calendar.current.isDate(item.finishedAt, inSameDayAs: items[index - 1].finishedAt) {
                            dayHeading(item.finishedAt)
                        }
                        AgentResultRow(item: item)
                    }
                }
                .padding(16)
                .frame(maxWidth: 760, alignment: .leading)
                .frame(maxWidth: .infinity)
            }
            .accessibilityIdentifier("studio.tasks.results")
        }
    }

    private func dayHeading(_ date: Date) -> some View {
        Text(Self.dayText(date))
            .zoomedSystemFont(size: 11, weight: .semibold)
            .foregroundStyle(.secondary)
            .padding(.horizontal, 10)
            .padding(.top, 14)
            .padding(.bottom, 4)
    }

    /// "Today", "Yesterday", else "Thursday, Nov 26".
    static func dayText(_ date: Date, now: Date = Date()) -> String {
        let calendar = Calendar.current
        if calendar.isDate(date, inSameDayAs: now) { return "Today" }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now), calendar.isDate(date, inSameDayAs: yesterday) {
            return "Yesterday"
        }
        return date.formatted(.dateTime.weekday(.wide).month(.abbreviated).day())
    }
}

private struct AgentResultRow: View {
    @Environment(StudioViewModel.self) private var vm
    let item: AgentResultsList.Item
    @State private var hovering = false

    private var chat: ReviewSessionRecord? { vm.reviewSessionLinks.first { $0.id == item.chatID } }
    private var notebookTitle: String? { item.notebookID.flatMap { vm.notebook(id: $0)?.title } }
    private var onBoard: Bool {
        vm.tasks(for: vm.boardNotebookID).contains { $0.chatID == item.chatID }
    }

    var body: some View {
        Button {
            vm.requestResumeReviewSession(item.chatID)
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(chat?.title ?? item.taskTitle)
                        .zoomedSystemFont(size: 13, weight: .semibold)
                        .foregroundStyle(chat == nil ? Color.secondary : Color.primary)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                    Spacer(minLength: 8)
                    Text(item.finishedAt.formatted(date: .omitted, time: .shortened))
                        .zoomedSystemFont(size: 11)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
                if let summary = chat?.summary?.trimmingCharacters(in: .whitespacesAndNewlines), !summary.isEmpty {
                    Text(summary)
                        .zoomedSystemFont(size: 12)
                        .foregroundStyle(.secondary)
                        .lineLimit(3)
                        .multilineTextAlignment(.leading)
                }
                HStack(spacing: 6) {
                    Label(item.taskTitle.isEmpty ? "Task" : item.taskTitle, systemImage: "clock.arrow.circlepath")
                        .labelStyle(.titleAndIcon)
                    if let notebookTitle {
                        Text("·")
                        Text(notebookTitle)
                    }
                    if item.run.status == .failed {
                        Text("·")
                        Text(item.run.status.displayName).foregroundStyle(.errorText)
                    }
                    if onBoard {
                        Text("·")
                        Label("On the Board", systemImage: "checkmark")
                    }
                }
                .zoomedSystemFont(size: 11)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 9)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.hoverWash(cornerRadius: 8, inset: 0))
        .opensInOtherWindow(.chat(item.chatID))
        .contextMenu {
            Button("Open Chat", systemImage: "bubble.left") { vm.requestResumeReviewSession(item.chatID) }
            Button("Add to Board", systemImage: "rectangle.stack.badge.plus") { addToBoard() }
                .disabled(onBoard || vm.isActiveLibraryReadOnly)
        }
        .accessibilityIdentifier("studio.tasks.result")
    }

    private func addToBoard() {
        let title = chat?.title ?? item.taskTitle
        let notes = "From the task \u{201C}\(item.taskTitle)\u{201D}, \(item.finishedAt.formatted(date: .abbreviated, time: .shortened))."
        Task { await vm.addBoardCard(forChat: item.chatID, title: title, notes: notes) }
    }
}
