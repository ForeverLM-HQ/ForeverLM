import Foundation

// The Board (docs-site/board.md): the learner's own columns of cards. Its
// cards are tasks of one Notebook, so everything here is the Notebook-task
// plumbing in `StudioViewModel+Teams.swift` pointed at that Notebook.
extension StudioViewModel {

    var boardNotebookID: String { TeamContentIdentity.personalBoardNotebookID }

    /// The Board's Notebook, once `loadBoard` has made or found it.
    var boardNotebook: LearningGoalRecord? { notebook(id: boardNotebookID) }

    /// Makes the Board's Notebook on first use, then reads its cards.
    func loadBoard() async {
        do {
            let board = try await storage.ensureBoardNotebook()
            if notebook(id: board.id) == nil { await loadLearningGoals() }
            await loadNotebookTasks(notebookID: board.id)
        } catch {
            logger.error("Opening the Board failed: \(error.localizedDescription)")
            showToast("Could not open the Board: \(error.localizedDescription)")
        }
    }

    /// Opens the Board with one of its standing lists, made on first use.
    /// False when that failed, which the learner has been told.
    @discardableResult
    func loadStandingList(_ standing: NotebookTaskBoard.StandingList) async -> Bool {
        do {
            _ = try await storage.ensureBoardNotebook()
            try await storage.ensureStandingList(standing)
            await loadBoard()
            return true
        } catch {
            logger.error("Opening the \(standing.title) list failed: \(error.localizedDescription)")
            showToast("Could not open the \(standing.title) list: \(error.localizedDescription)")
            return false
        }
    }

    /// **Want to Read** on sources in the Library: one card each at the foot
    /// of the Board's list, linked to its source. What is on it already stays.
    func addToWantToRead(sourceIDs: [String]) async {
        await addToWantToRead(sourceIDs.compactMap { id in
            articlesById[id].map { .init(title: displayTitle(for: $0), sourceID: id) }
        })
    }

    /// **Want to Read** on a book: one card for the whole book, opening it at
    /// its first chapter.
    func addBookToWantToRead(_ bookID: String) async {
        let chapters = sourceIDsForGroupInOrder(bookID)
        guard let first = chapters.first else { return }
        await addToWantToRead([
            .init(title: bookDisplayName(bookID), sourceID: first, memberIDs: Set(chapters))
        ])
    }

    private func addToWantToRead(_ candidates: [NotebookTaskBoard.ReadingCandidate]) async {
        guard !candidates.isEmpty, await loadStandingList(.wantToRead) else { return }
        let cards = NotebookTaskBoard.wantToReadCards(
            for: candidates, among: tasks(for: boardNotebookID), notebookID: boardNotebookID
        )
        guard !cards.isEmpty else {
            showToast("Already on Want to Read")
            return
        }
        for card in cards {
            // A failed save has shown its own message.
            guard await saveNotebookTask(card) != nil else { return }
        }
        showToast(cards.count == 1 ? "Added to Want to Read" : "Added \(cards.count) to Want to Read")
    }

    /// **Reached Out** on a person's card: logs today in its notes and sets
    /// when to reach out next (`NotebookTaskBoard.reachedOut`).
    func markReachedOut(_ task: NotebookTaskRecord, followUp: NotebookTaskBoard.FollowUp) async {
        await saveNotebookTask(NotebookTaskBoard.reachedOut(task, followUp: followUp, now: Date()))
    }

    /// **Chat About This** on a card (product owner, 2026-11-18: launch a chat
    /// from a Board card and keep the link): a card already taken into a chat
    /// this Mac holds opens it; otherwise a fresh chat opens with the card's
    /// words ready under the composer, and the chat links itself to the card
    /// when the first message is sent (`ReviewSessionManager.pendingNotebookTaskLink`).
    func requestBoardCardChat(_ task: NotebookTaskRecord) {
        if let chatID = task.chatID, reviewSessionLinks.contains(where: { $0.id == chatID }) {
            requestResumeReviewSession(chatID)
            return
        }
        pendingReviewChatNotebookID = nil
        pendingReviewChatDraft = Self.boardCardChatDraft(task)
        pendingReviewChatTaskID = task.id
        reviewChatPanelMode = .chat
        isChatTabActive = true
        reviewChatResetRequestID = UUID()
        reviewChatFocusRequestID = UUID()
    }

    /// A card as words for a chat: its title, then its notes. Pure, so it can be tested.
    nonisolated static func boardCardChatDraft(_ task: NotebookTaskRecord) -> String {
        let title = task.title.trimmingCharacters(in: .whitespacesAndNewlines)
        let notes = task.notes.trimmingCharacters(in: .whitespacesAndNewlines)
        var draft = "I had this idea: \u{201C}\(title)\u{201D}"
        if !notes.isEmpty { draft += "\n\n\(notes)" }
        draft += "\n\nHelp me think it through."
        return draft
    }

    /// Puts a chat on the Board as a card linked to it, at the top of To do:
    /// what an agent came up with becomes an idea to act on (Tasks › Results).
    func addBoardCard(forChat chatID: String, title: String, notes: String = "") async {
        await loadBoard()
        guard let board = boardNotebook else { return }
        let card = NotebookTaskRecord(
            notebookID: board.id,
            title: title,
            notes: notes,
            sortOrder: (tasks(for: board.id).map(\.sortOrder).min() ?? 1) - 1
        )
        guard let saved = await saveNotebookTask(card) else { return }
        do {
            _ = try await storage.linkNotebookTask(id: saved.id, toChat: chatID)
            await loadNotebookTasks(notebookID: board.id)
            showToast("Added to the Board")
        } catch {
            logger.error("Linking card \(saved.id) to chat \(chatID) failed: \(error.localizedDescription)")
            showToast("Could not link the card to the chat: \(error.localizedDescription)")
        }
    }

    /// Every card the Board and the notebooks have loaded, by id.
    func loadedNotebookTask(_ id: String) -> NotebookTaskRecord? {
        for tasks in notebookTasksByNotebookID.values {
            if let task = tasks.first(where: { $0.id == id }) { return task }
        }
        return nil
    }

    /// Drops a card into a column, in front of `targetID` or at the bottom.
    /// `dueTodayBy` is the Today view's end of day: a card moved into To do
    /// there with no date, or a later one, is due today, so it stays in the
    /// view it was just dropped in instead of vanishing.
    func moveNotebookTask(
        _ taskID: String,
        notebookID: String,
        to status: NotebookTaskStatus,
        before targetID: String?,
        dueTodayBy: Date? = nil
    ) async {
        await moveNotebookTask(taskID, notebookID: notebookID, into: .status(status), before: targetID, dueTodayBy: dueTodayBy)
    }

    /// Drops a card into a column, a status's or one of the board's lists.
    /// An open card dropped in Today's view is due today (`dueTodayBy`).
    func moveNotebookTask(
        _ taskID: String,
        notebookID: String,
        into column: NotebookTaskBoard.Column,
        before targetID: String?,
        dueTodayBy: Date? = nil
    ) async {
        let tasks = tasks(for: notebookID)
        guard let task = tasks.first(where: { $0.id == taskID }) else { return }
        let moves = NotebookTaskBoard.moving(task, into: column, before: targetID, among: tasks, lists: taskLists(for: notebookID))
        for var change in moves {
            if change.id == taskID, change.status == .todo, let dueTodayBy, change.dueAt.map({ $0 > dueTodayBy }) ?? true {
                change.dueAt = dueTodayBy
            }
            await saveNotebookTask(change)
        }
    }
}

// MARK: - A card's links

extension StudioViewModel {
    /// A notebook's card links, as last loaded.
    func taskLinks(for notebookID: String) -> [NotebookTaskLink] {
        notebookTaskLinksByNotebookID[notebookID] ?? []
    }

    /// Everything one card points at, in the card's order (`NotebookTaskBoard.linkedTargets`).
    func linkedTargets(of task: NotebookTaskRecord) -> [NotebookTaskLink.Target] {
        NotebookTaskBoard.linkedTargets(of: task, links: taskLinks(for: task.notebookID))
    }

    /// The title a linked target shows, or nil when this Mac does not hold it (a chat or Page deleted,
    /// a source not in this library).
    func title(ofLinked target: NotebookTaskLink.Target) -> String? {
        switch target {
        case .chat(let id): return reviewSessionLinks.first { $0.id == id }?.title
        case .page(let id): return artifacts.first { $0.id == id }?.title
        case .source(let id): return articlesById[id]?.title
        }
    }

    /// Opens a linked chat, Page or source where the learner is.
    func openLinked(_ target: NotebookTaskLink.Target) {
        switch target {
        case .chat(let id): requestResumeReviewSession(id)
        case .page(let id): revealArtifact(id)
        case .source(let id): Task { await revealSourceInReader(id) }
        }
    }

    /// Adds a link to a card. What the card already points at is left as it is.
    func addLink(_ target: NotebookTaskLink.Target, to task: NotebookTaskRecord) async {
        guard !linkedTargets(of: task).contains(target) else { return }
        do {
            try await storage.addNotebookTaskLink(taskID: task.id, target: target)
            await loadNotebookTasks(notebookID: task.notebookID)
        } catch {
            logger.error("Linking task \(task.id) failed: \(error.localizedDescription)")
            showToast("Could not add the link: \(error.localizedDescription)")
        }
    }

    /// Takes a link off a card: the card's own chat or what it is about is cleared on the card, an added
    /// link is removed.
    func removeLink(_ target: NotebookTaskLink.Target, from task: NotebookTaskRecord) async {
        do {
            if NotebookTaskBoard.isHeldOnCard(target, task: task) {
                if case .chat = target {
                    try await storage.linkNotebookTask(id: task.id, toChat: nil)
                } else {
                    try await storage.saveNotebookTask(NotebookTaskBoard.linking(task, to: nil))
                }
            }
            try await storage.removeNotebookTaskLink(taskID: task.id, target: target)
            await loadNotebookTasks(notebookID: task.notebookID)
        } catch {
            logger.error("Unlinking task \(task.id) failed: \(error.localizedDescription)")
            showToast("Could not remove the link: \(error.localizedDescription)")
        }
    }
}
