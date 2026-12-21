#if os(macOS)
import Foundation
import SwiftUI

/// **Explain This Later** (product owner, 2026-12-10): fire off an idea, or a source
/// half remembered, and come back to it drawn as a visual explainer.
///
/// One action does the whole round trip, so nothing depends on the learner
/// remembering to file it:
/// 1. The thought is kept at once, as an Idea (or the Idea it came from),
///    linked to its sources, and as a Board card in To review with a due
///    date. Prof's morning briefing lists Board cards due that day
///    (`profBoardLines`), so the card is how the learner gets back to it; an
///    undated card never comes up, which is why this one always has a date.
/// 2. The explainer is written on the learner's chat model — the learner
///    asked for it, so it runs on the model they chose to think with
///    (`chat-requested-work-uses-chat-model`) — and saved under Animations,
///    with the recall kit added (`VisualExplainerPage`).
/// 3. The page is linked to the Idea and set on the card, whose note then
///    says it is ready and how to finish it: a recall pass.
///
/// No chat is made: the work runs in the background like an explainer
/// being written, listed in the strip's work icon with a Cancel, and the
/// learner opens the result from the card or Animations when it is due.
@MainActor
final class ExplainLaterCoordinator: ObservableObject {
    static let shared = ExplainLaterCoordinator()

    /// One explainer being drawn, by its Board card's id.
    struct Drawing: Identifiable, Equatable {
        let id: String
        let title: String
    }

    /// What was filed for one request.
    struct Filing: Equatable, Sendable {
        let ideaID: String
        let taskID: String
        let dueAt: Date
        /// True when the explainer is being drawn now.
        let drawing: Bool
    }

    @Published private(set) var drawings: [Drawing] = []
    private var tasks: [String: Task<Void, Never>] = [:]

    func cancel(_ taskID: String) {
        tasks[taskID]?.cancel()
    }

    /// The default day to come back: tomorrow, as a calendar day.
    static func defaultDueDate(now: Date = Date(), calendar: Calendar = .current) -> Date {
        let today = calendar.startOfDay(for: now)
        return calendar.date(byAdding: .day, value: 1, to: today) ?? today
    }

    /// File the thought and, unless `animationID` names a page already made
    /// or `draw` is false, start drawing its explainer. Returns once the Idea
    /// and the card are saved; the drawing goes on in the background.
    func explainLater(
        topic rawTopic: String,
        notes: String? = nil,
        sourceIDs rawSourceIDs: [String] = [],
        ideaID existingIdeaID: String? = nil,
        dueAt: Date? = nil,
        animationID: String? = nil,
        draw: Bool = true,
        in vm: StudioViewModel
    ) async throws -> Filing {
        let topic = IdeaRecord.normalizedTitle(rawTopic)
        guard !topic.isEmpty else { throw ExplainLaterError.noTopic }
        var seen = Set<String>()
        let sourceIDs = rawSourceIDs
            .map { vm.canonicalSourceID($0.trimmingCharacters(in: .whitespacesAndNewlines)) }
            .filter { !$0.isEmpty && seen.insert($0).inserted }
        let due = dueAt ?? Self.defaultDueDate()

        // 1. The Idea: the one it came from, or a new one in the learner's words.
        let ideaID: String
        if let existingIdeaID, vm.ideas.contains(where: { $0.id == existingIdeaID }) {
            ideaID = existingIdeaID
            if !sourceIDs.isEmpty {
                _ = try await vm.storage.linkIdea(ideaID, kind: .source, targetIDs: sourceIDs)
            }
        } else {
            let idea = try await vm.storage.createIdea(
                title: topic,
                notes: notes,
                links: sourceIDs.map { IdeaLink(kind: .source, targetID: $0) }
            )
            ideaID = idea.id
        }
        await vm.loadIdeas()

        // 2. The card, in the Board's To review list when it has one.
        let board = try await vm.storage.ensureBoardNotebook()
        let lists = (try? await vm.storage.loadNotebookTaskLists(notebookID: board.id)) ?? []
        let reviewList = lists.first { $0.title.trimmingCharacters(in: .whitespaces).caseInsensitiveCompare("To review") == .orderedSame }
        let drawsNow = animationID == nil && draw
        var card = NotebookTaskRecord(
            notebookID: board.id,
            teamID: board.teamID,
            title: Self.cardTitle(topic),
            notes: animationID != nil ? Self.readyNote(title: topic)
                : drawsNow ? Self.drawingNote : Self.notDrawnNote,
            dueAt: due,
            sourceID: sourceIDs.first,
            artifactID: animationID
        )
        if let reviewList { card = NotebookTaskBoard.placing(card, in: .list(reviewList.id)) }
        let saved = try await vm.storage.saveNotebookTask(card)
        if vm.notebook(id: board.id) == nil { await vm.loadLearningGoals() }
        await vm.loadNotebookTasks(notebookID: board.id)
        if let animationID {
            _ = try? await vm.storage.linkIdea(ideaID, kind: .artifact, targetIDs: [animationID])
            await vm.loadIdeas()
        }

        let filing = Filing(ideaID: ideaID, taskID: saved.id, dueAt: due, drawing: drawsNow)
        if drawsNow {
            let task = Task { await self.draw(topic: topic, notes: notes, sourceIDs: sourceIDs, filing: filing, card: saved, in: vm) }
            tasks[saved.id] = task
            drawings.append(Drawing(id: saved.id, title: topic))
        }
        return filing
    }

    /// The menus' **Explain This Later**: file and draw, and say so.
    func request(topic: String, notes: String? = nil, sourceIDs: [String] = [], ideaID: String? = nil, in vm: StudioViewModel) {
        Task {
            do {
                let filing = try await explainLater(topic: topic, notes: notes, sourceIDs: sourceIDs, ideaID: ideaID, in: vm)
                vm.showToast("Drawing an explainer of \(IdeaRecord.normalizedTitle(topic)). It'll be on your Board for \(Self.dayName(filing.dueAt)).")
            } catch {
                vm.showToast("Could not keep it: \(error.localizedDescription)")
            }
        }
    }

    /// Whether a card's explainer is being drawn now.
    func isDrawing(taskID: String) -> Bool { tasks[taskID] != nil }

    // MARK: Drawing

    private func draw(
        topic: String,
        notes: String?,
        sourceIDs: [String],
        filing: Filing,
        card: NotebookTaskRecord,
        in vm: StudioViewModel
    ) async {
        defer {
            tasks[filing.taskID] = nil
            drawings.removeAll { $0.id == filing.taskID }
        }
        do {
            guard let config = KeychainService.resolveConfig(for: .chat) else {
                throw ExplainLaterError.noModel
            }
            let sources = await Self.sourceTexts(sourceIDs, storage: vm.storage)
            let html = try await AIUsageAttribution.withWorkflow {
                try await AIService().writeVisualExplainer(topic: topic, notes: notes, sources: sources, config: config)
            }
            try Task.checkCancellation()
            let page = VisualExplainerPage.assemble(html)
            let answer = try await MCPDataStore().saveAnimation(
                animation: nil,
                title: topic,
                description: "A visual explainer of \(topic), drawn on request with Explain This Later. Each figure works; recall mode hides them to be rebuilt from memory.",
                html: page,
                files: nil,
                sources: sources.map(\.id),
                homeNotebookID: nil,
                notebookIDs: [],
                importsLinkedPapers: true
            )
            guard let animationID = Self.animationID(inSaveAnswer: answer) else {
                throw ExplainLaterError.notSaved
            }
            _ = try await vm.storage.linkIdea(filing.ideaID, kind: .artifact, targetIDs: [animationID])
            var ready = card
            ready.artifactID = animationID
            ready.notes = Self.readyNote(title: topic)
            ready.updatedAt = Date()
            _ = try await vm.storage.saveNotebookTask(ready)
            await vm.loadArtifacts()
            await vm.loadIdeas()
            await vm.loadNotebookTasks(notebookID: card.notebookID)
            vm.showToast("Explainer of \(topic) is ready. It's on your Board for \(Self.dayName(filing.dueAt)).")
        } catch {
            let stopped = error is CancellationError || Task.isCancelled
            var failed = card
            failed.notes = stopped
                ? "You stopped drawing this explainer. The idea is kept; use Explain This Later on it to draw it again."
                : "Drawing the explainer failed: \(error.localizedDescription) The idea is kept; use Explain This Later on it to try again."
            failed.updatedAt = Date()
            _ = try? await vm.storage.saveNotebookTask(failed)
            await vm.loadNotebookTasks(notebookID: card.notebookID)
            vm.showToast(stopped ? "Stopped drawing the explainer of \(topic)" : "Could not draw the explainer of \(topic): \(error.localizedDescription)")
        }
    }

    /// The text of each source, cut to the writing call's budget.
    static func sourceTexts(_ sourceIDs: [String], storage: StorageService) async -> [VisualExplainerWriting.SourceText] {
        var raw: [(id: String, title: String, author: String?, sourceType: String, text: String)] = []
        for id in sourceIDs {
            guard let source = try? await storage.loadSourceWithoutContent(id),
                  let text = await storage.loadSourceContent(id)?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !text.isEmpty else { continue }
            raw.append((id: source.id, title: source.title, author: source.author, sourceType: source.sourceType.rawValue, text: text))
        }
        return VisualExplainerWriting.budgeted(raw)
    }

    static func animationID(inSaveAnswer answer: String) -> String? {
        guard let data = answer.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        return (object["animation_id"] as? String) ?? (object["site_id"] as? String)
    }

    // MARK: Words

    static func cardTitle(_ topic: String) -> String { "Look at the explainer: \(topic)" }

    static let drawingNote = "Being drawn in ForeverLM. When it is ready it opens from this card and under Animations."
    static let notDrawnNote = "Not drawn yet. Write the explainer, save it under Animations, and set it on this card."

    static func readyNote(title: String) -> String {
        "Ready: \u{201C}\(title)\u{201D} under Animations, and from this card. Read it once, then turn on Recall mode and grade yourself. Done when you can redraw most figures; ask Prof to make cards of the ones you missed."
    }

    static func dayName(_ date: Date, now: Date = Date(), calendar: Calendar = .current) -> String {
        if calendar.isDateInToday(date) { return "today" }
        if calendar.isDateInTomorrow(date) { return "tomorrow" }
        return date.formatted(.dateTime.weekday(.wide).month(.abbreviated).day())
    }
}

enum ExplainLaterError: LocalizedError {
    case noTopic, noModel, notSaved

    var errorDescription: String? {
        switch self {
        case .noTopic: return "Say what to explain."
        case .noModel: return "No chat model is set up; choose one in Settings › AI."
        case .notSaved: return "The page was written but could not be saved."
        }
    }
}
#endif
