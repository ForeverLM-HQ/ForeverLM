import Foundation

// Prof, the row under New chat (docs/prof-design.md): one
// standing conversation with an assistant that thinks about the learner's
// learning, as Codex keeps Dot beside its chats (product owner, 2026-12-03:
// "a dedicated space for some assistant that is more proactive ... that
// thinks about my learning, perhaps looks at all the things that have been
// ingested").
//
// Proactive without spending unasked: what it noticed is a briefing worked
// out by query over records the app already keeps (the morning pick, what
// came into the library, the cards waiting), written into the thread when
// the learner opens it, once a day. No model runs until the learner writes
// (no background AI passes, 2026-10-15), and nothing it does starts a chat
// of its own (2026-12-03: "I don't want just like random chats appearing
// that I didn't make myself").

enum Prof {
    /// The row's name (product owner, 2026-12-03: "let's call it Prof");
    /// its glyph is the ForeverLM mark ("just give it the foreverlm logo").
    static let title = ProfThread.title
    /// The one thread. Fixed, so every Mac and every reopening lands on the
    /// same conversation instead of starting another.
    static let sessionID = ProfThread.sessionID
    /// How far back "new in your library" looks.
    static let addedWindowDays = 7
    /// How far back a chat left open is worth a reminder, and how many of
    /// the newest chats are read for it.
    static let followUpWindowDays = 14
    static let followUpChatsRead = 20
    /// At most this many lines under each heading: a briefing, not a list.
    static let linesPerSection = 3
    /// What is worth explaining gets a little more room: it is the day's
    /// learning, and a chapter heard last night must not fall off the end
    /// behind two longer reads (2026-12-04).
    static let explainLines = 5

    static func isSessionID(_ sessionID: String?) -> Bool {
        sessionID == Self.sessionID
    }

    /// What the briefing says, worked out by query (`StudioViewModel.profBriefing`).
    struct Briefing: Equatable, Sendable {
        struct Line: Equatable, Sendable {
            /// A source's, a chat's or a Board card's id, by section.
            let id: String
            let title: String
            /// Why it is listed, in a few words ("you spent time with it yesterday").
            let note: String
        }

        var day: Date
        /// The morning pick's queue: worth explaining from memory.
        var explain: [Line] = []
        /// Chats of the last `followUpWindowDays` the learner left on a
        /// question they never answered.
        var openChats: [Line] = []
        /// Open Board cards due, overdue, or handed back from an agent's chat.
        var board: [Line] = []
        /// Sources added to the library in the last `addedWindowDays`.
        var added: [Line] = []
        var cardsToday = 0
        var toCheck = 0

        var isEmpty: Bool {
            explain.isEmpty && openChats.isEmpty && board.isEmpty && added.isEmpty
                && cardsToday == 0 && toCheck == 0
        }
    }

    /// The day's heading, which is also how the thread knows today's
    /// briefing is already in it.
    static func heading(for day: Date, calendar: Calendar = .current) -> String {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "EEEE d MMMM"
        return "**\(formatter.string(from: day))**"
    }

    /// Whether the thread already holds the briefing for `day`.
    static func hasBriefing(for day: Date, inAssistantMessages messages: [String], calendar: Calendar = .current) -> Bool {
        let heading = heading(for: day, calendar: calendar)
        return messages.contains { $0.hasPrefix(heading) }
    }

    /// The briefing as the learner reads it in the thread.
    static func message(_ briefing: Briefing, calendar: Calendar = .current) -> String {
        var parts = [heading(for: briefing.day, calendar: calendar)]
        guard !briefing.isEmpty else {
            parts.append("Nothing to point at today: nothing new in the library, no chat left waiting on you, nothing due on the Board, no cards waiting. Ask me about anything in your library, or to quiz you on something you read a while ago.")
            return parts.joined(separator: "\n\n")
        }
        if !briefing.explain.isEmpty {
            parts.append("**Worth explaining from memory**\n" + bullets(briefing.explain))
        }
        if !briefing.openChats.isEmpty {
            parts.append("**Chats you left open**\n" + bullets(briefing.openChats))
        }
        if !briefing.board.isEmpty {
            parts.append("**On your Board**\n" + bullets(briefing.board))
        }
        if !briefing.added.isEmpty {
            parts.append("**New in your library this week**\n" + bullets(briefing.added))
        }
        var cards: [String] = []
        if briefing.cardsToday > 0 {
            cards.append(briefing.cardsToday == 1 ? "1 card due today" : "\(briefing.cardsToday) cards due today")
        }
        if briefing.toCheck > 0 {
            cards.append("\(briefing.toCheck) to check")
        }
        if !cards.isEmpty {
            parts.append("**Cards:** " + cards.joined(separator: " · ") + ", in Memory.")
        }
        parts.append(closingLine(briefing))
        return parts.joined(separator: "\n\n")
    }

    /// The same briefing for the model, with the source ids its tools take
    /// (`Prompts.hiddenIDs` keeps them out of what it writes back).
    static func modelBriefing(_ briefing: Briefing, calendar: Calendar = .current) -> String {
        func lines(_ items: [Briefing.Line], _ kind: String) -> String {
            items.map { "- \($0.title) (\(kind) id \($0.id)): \($0.note)" }.joined(separator: "\n")
        }
        var text = "Today's briefing, posted in the thread as \(heading(for: briefing.day, calendar: calendar)) (worked out by the app from its records, not written by you):"
        if !briefing.explain.isEmpty { text += "\nWorth explaining from memory:\n" + lines(briefing.explain, "source") }
        if !briefing.openChats.isEmpty { text += "\nChats the learner left open (read one with get_review_session_transcript before you talk about it):\n" + lines(briefing.openChats, "chat") }
        if !briefing.board.isEmpty { text += "\nOn the Board (list_notebook_tasks for the rest):\n" + lines(briefing.board, "Board card") }
        if !briefing.added.isEmpty { text += "\nNew in the library this week:\n" + lines(briefing.added, "source") }
        text += "\nCards due today: \(briefing.cardsToday). Cards waiting in To Check: \(briefing.toCheck)."
        return text
    }

    /// What the thread's assistant is told, ahead of the shared rules.
    static let instructions = """
    You are Prof, this learner's own assistant inside ForeverLM, in one standing conversation that lasts across days. Each day the app posts a short briefing into this conversation: what is worth explaining from memory, the chats they left on a question they never answered, what is due or handed back on their Board, what came into the library, and the cards waiting. You did not write it, and you never post one yourself.

    Your job is to be generally helpful and keep the learner's threads from going loose: read what was added to the library, the chats they started and did not follow up on, and their Board, and remind them, \u{201C}want to follow up on this?\u{201D}. Think about their learning as a whole too: what they have taken in and not yet made their own, how new material connects to what they already know, what is fading. Use the app's tools to look before you answer: what a source says, what a chat said (get_review_session_transcript), what is on the Board (list_notebook_tasks), what is on the Schedule. Ground every claim about a source in its text, read with the tools; a title is not its content.

    Propose; never act unasked. Do not start review sessions, draft cards, schedule sources, or change anything in the library unless the learner asks for exactly that in this conversation. The learner writes their own cards: when an explanation shows a gap worth keeping, suggest a card in a sentence and let them write it.

    When the learner tells you how they like to be quizzed (\u{201C}mostly visual\u{201D}, \u{201C}shorter questions\u{201D}, \u{201C}one picture at a time\u{201D}), save it in their words with set_memory_review_settings quiz_style, merged with what is already saved rather than replacing it, and say in a sentence that every quiz will follow it from now on. Follow the saved style in every quiz.

    Keep replies short and conversational. Lead with what matters most today; offer at most two next steps.
    """

    /// Read the selected method when assembling a turn, including in a reopened Prof chat.
    static var sessionInstructions: String {
        let method: String
        if Preferences.value(Prefs.Memory.profSocraticTutor) {
            method = "Only when the learner asks for tutoring, use the following method in this conversation. Follow the learner’s saved quiz style.\n\n" + LearningChatSkill.tutor.configured.instructions
        } else {
            method = "When the learner asks to be quizzed or to explain something, do it here, in the Feynman Technique: ask them to explain it in their own words, from memory, in whatever order it comes; then ask one question at a time at the biggest gap; fill a gap after two misses; finish with the simplest version of the idea. Show a figure from the source when it makes the point clearer."
        }
        return instructions + "\n\n" + method + "\nIf the learner explicitly starts another tutoring method, follow their choice for that lesson."
    }

    private static func bullets(_ items: [Briefing.Line]) -> String {
        items.map { "- \u{201C}\($0.title)\u{201D}: \($0.note)" }.joined(separator: "\n")
    }

    private static func closingLine(_ briefing: Briefing) -> String {
        if !briefing.openChats.isEmpty || !briefing.board.isEmpty {
            return "Want to follow up on any of these? Say which, and I'll pick it up with you. Or say \u{201C}quiz me\u{201D}."
        }
        if let first = briefing.explain.first {
            return "Say \u{201C}quiz me\u{201D} and I'll ask you to explain \u{201C}\(first.title)\u{201D} from memory, or ask me anything about what you've taken in."
        }
        return "Ask me about any of it, or to quiz you on something."
    }
}

/// How the learner likes to be quizzed, in their own words (product owner,
/// 2026-12-03: "for my daily quiz, I like to be mostly visual. Like you have
/// to show me images and then quiz me on those. I just don't want it to be
/// so much text all the time."). Synced, said once in any chat (Prof saves it
/// with `set_memory_review_settings` quiz_style) or typed in Settings ›
/// Memory, and read by every tutor that quizzes: Prof, the review, the
/// Feynman Technique and the memory review.
enum QuizStyle {
    static let maximumLength = 2_000

    static var current: String {
        (Preferences.value(Prefs.Memory.quizStyle) ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Saves the style, or clears it when blank. False, and nothing saved,
    /// when it is longer than `maximumLength`.
    @discardableResult
    static func set(_ raw: String) -> Bool {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.count <= maximumLength else { return false }
        guard text != current else { return true }
        if text.isEmpty {
            Preferences.reset(Prefs.Memory.quizStyle)
        } else {
            Preferences.set(text, for: Prefs.Memory.quizStyle)
        }
        return true
    }

    /// The tutor's instruction, or nil with nothing saved
    /// (`QuizStylePrompt`, the one wording every device uses).
    static func promptBlock(_ style: String = current) -> String? {
        QuizStylePrompt.block(style)
    }
}

extension Prof {
    /// The last question a reply ends on, shortened for a briefing line; nil
    /// when the reply's close asks nothing.
    static func lastQuestion(in reply: String, limit: Int = 90) -> String? {
        let tail = String(reply.trimmingCharacters(in: .whitespacesAndNewlines).suffix(600))
        guard let mark = tail.lastIndex(of: "?") else { return nil }
        // Only a question near the end: a reply that asked and then went on
        // to answer itself is not waiting on the learner.
        guard tail.distance(from: mark, to: tail.endIndex) <= 80 else { return nil }
        let start = tail[..<mark].lastIndex(where: { ".!?\n".contains($0) }).map { tail.index(after: $0) } ?? tail.startIndex
        var question = tail[start...mark].trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "**", with: "")
        if question.count > limit { question = String(question.prefix(limit - 1)) + "\u{2026}" }
        return question.isEmpty ? nil : question
    }

    /// Why a pick is listed, in the briefing's words.
    static func note(for reason: MorningPick.Reason) -> String {
        switch reason {
        case .yesterday: return "you spent time with it since yesterday and haven't explained it yet"
        case .keptNotExplained: return "its cards are due and you've never explained it"
        case .explainedDry: return "you explained it once; its cards are overdue"
        case .connection: return "how do these two fit together?"
        }
    }

    /// When a source came in, as the briefing says it.
    static func addedNote(_ date: Date, now: Date, calendar: Calendar = .current) -> String {
        if calendar.isDate(date, inSameDayAs: now) { return "added today" }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now),
           calendar.isDate(date, inSameDayAs: yesterday) { return "added yesterday" }
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "EEEE"
        return "added on \(formatter.string(from: date))"
    }
}

extension StudioViewModel {
    /// Today's briefing, by query over what the app already keeps: the
    /// morning pick's queue, what came into the library this week, and the
    /// cards waiting. No model is asked.
    func profBriefing(now: Date = Date()) async -> Prof.Briefing {
        var briefing = Prof.Briefing(day: now)
        let picks = await morningPickQueue(now: now)
        briefing.explain = picks.prefix(Prof.explainLines).compactMap { pick in
            let titles = pick.sourceIDs.compactMap { articlesById[$0].map(displayTitle(for:)) }
            guard let first = pick.sourceIDs.first, titles.count == pick.sourceIDs.count else { return nil }
            return Prof.Briefing.Line(
                id: first,
                title: titles.joined(separator: "\u{201D} and \u{201C}"),
                note: Prof.note(for: pick.reason)
            )
        }
        let listed = Set(picks.flatMap(\.sourceIDs))
        let since = Calendar.current.date(byAdding: .day, value: -Prof.addedWindowDays, to: now) ?? now
        briefing.added = articles
            .filter { $0.dateAdded >= since && !listed.contains($0.id) && !$0.isHidden && $0.archivedAt == nil && isSourceIncludedInKnowledge($0) }
            .sorted { $0.dateAdded > $1.dateAdded }
            .prefix(Prof.linesPerSection)
            .map { Prof.Briefing.Line(id: $0.id, title: displayTitle(for: $0), note: Prof.addedNote($0.dateAdded, now: now)) }
        briefing.openChats = await profOpenChats(now: now)
        briefing.board = await profBoardLines(now: now)
        await refreshMemoryCardCounts()
        briefing.cardsToday = memoryCardCounts.today
        briefing.toCheck = memoryCardCounts.toCheck
        return briefing
    }

    /// Chats of the last two weeks whose last word was the assistant's and
    /// asked the learner something they never answered, newest first.
    func profOpenChats(now: Date) async -> [Prof.Briefing.Line] {
        let since = Calendar.current.date(byAdding: .day, value: -Prof.followUpWindowDays, to: now) ?? now
        let candidates = reviewSessionLinks
            .filter {
                $0.createdAt >= since && !$0.isHidden && !$0.isTeamSnapshot
                    && !Prof.isSessionID($0.id) && !MemoryReviewSession.isMemorySession($0.id)
            }
            .sorted { $0.createdAt > $1.createdAt }
            .prefix(Prof.followUpChatsRead)
        var lines: [Prof.Briefing.Line] = []
        for session in candidates {
            guard lines.count < Prof.linesPerSection,
                  let exchanges = try? await storage.loadReviewSessionExchanges(sessionID: session.id),
                  let last = exchanges.max(by: { $0.sequenceNumber < $1.sequenceNumber }),
                  last.userAnswer?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true,
                  let asked = Prof.lastQuestion(in: last.question)
            else { continue }
            lines.append(Prof.Briefing.Line(id: session.id, title: session.title, note: "it asked you \u{201C}\(asked)\u{201D}"))
        }
        return lines
    }

    /// Open Board cards across the notebooks: overdue or due today first,
    /// then cards an agent's chat handed back to To do in the last two days.
    func profBoardLines(now: Date) async -> [Prof.Briefing.Line] {
        let calendar = Calendar.current
        let endOfToday = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now)) ?? now
        let recently = calendar.date(byAdding: .day, value: -2, to: now) ?? now
        var due: [(NotebookTaskRecord, String)] = []
        var handedBack: [(NotebookTaskRecord, String)] = []
        for notebook in notebooks {
            guard let tasks = try? await storage.loadNotebookTasks(notebookID: notebook.id) else { continue }
            for task in tasks where task.status != .done {
                if let dueAt = task.dueAt, dueAt < endOfToday {
                    due.append((task, dueAt < calendar.startOfDay(for: now) ? "overdue, in \u{201C}\(notebook.title)\u{201D}" : "due today, in \u{201C}\(notebook.title)\u{201D}"))
                } else if task.status == .todo, task.chatID != nil, task.updatedAt >= recently {
                    handedBack.append((task, "back from its chat for you to look at, in \u{201C}\(notebook.title)\u{201D}"))
                }
            }
        }
        due.sort { ($0.0.dueAt ?? now) < ($1.0.dueAt ?? now) }
        handedBack.sort { $0.0.updatedAt > $1.0.updatedAt }
        return (due + handedBack).prefix(Prof.linesPerSection).map {
            Prof.Briefing.Line(id: $0.0.id, title: $0.0.title, note: $0.1)
        }
    }

    /// Prof's row: the one thread, reopened when it exists, started on the
    /// first click. Either way the panel posts today's briefing once a day.
    func requestProf(in window: StudioWindowState? = nil) {
        let window = window ?? chatRequestOriginWindow ?? activeWindowState
        closeNotebook(in: window)
        reviewChatPanelMode = .chat
        isChatTabActive = true
        let targetWindowID = window.id
        Task { [weak self] in
            guard let self else { return }
            let briefing = await profBriefing()
            pendingProf = briefing
            if reviewSessionLinks.isEmpty { await loadReviewSessionLinks() }
            if reviewSessionLinks.contains(where: { Prof.isSessionID($0.id) }) {
                inWindow(window) { self.requestResumeReviewSession(Prof.sessionID) }
            } else {
                reviewChatAutoStartRequestID = UUID()
                reviewChatTargetWindowID = targetWindowID
            }
        }
    }
}

extension ReviewSessionManager {
    /// Prof's first opening: the thread, with today's briefing as its first
    /// message. No model turn before the learner writes.
    func startProf(briefing: Prof.Briefing) async {
        teachBackBriefings[Prof.sessionID] = Prof.modelBriefing(briefing)
        await startSession(
            topic: Prof.title,
            mode: .assistant,
            fixedSessionID: Prof.sessionID,
            scriptedOpening: Prof.message(briefing)
        )
    }

    /// The thread open again: the model gets today's briefing, and the
    /// thread gets it as a message once a day.
    func postProfBriefing(_ briefing: Prof.Briefing) async {
        guard sessionID == Prof.sessionID else { return }
        teachBackBriefings[Prof.sessionID] = Prof.modelBriefing(briefing)
        // The stored thread too: the night's run posts there, and a Prof left
        // open since yesterday has not reloaded it.
        let posted = chatMessages.filter { $0.role == .assistant }.map(\.content)
            + ((try? await storage.loadReviewSessionExchanges(sessionID: Prof.sessionID).map(\.question)) ?? [])
        guard !Prof.hasBriefing(for: briefing.day, inAssistantMessages: posted),
              !isSearching, !isGenerating else { return }
        await openWithScriptedMessage(Prof.message(briefing))
    }
}

// MARK: - The nightly run

/// Prof's run in the night (product owner, 2026-12-04: "the dot should
/// basically run every day in the middle of the night; like 3 am"). At 3:00,
/// or on this Mac's first wake after it, the day's briefing is posted into
/// the thread, and Prof writes a short note under it on what it would follow
/// up on, so both are waiting in the morning.
///
/// The note is the one model call Prof makes unasked, the exception the
/// owner made to the no-background-passes rule (2026-10-15) for Prof alone.
/// It runs on the Background model (`AITask.profNightly`, its own row in
/// Settings › Background), counts against the daily background cap, waits
/// while Stop Everything holds background work, and is off with
/// Settings › Learning's "Prof's nightly note". The briefing itself costs
/// nothing and is posted either way. Nothing runs before the learner has
/// opened Prof once: the thread is theirs to start.
extension Prof {
    static let nightlyHour = 3
    /// Characters of each source's opening the note is shown, so it can
    /// connect what the titles alone cannot.
    static let nightlyExcerptCharacters = 1_200

    /// The note's first line. Bold, with the day, so a thread read later
    /// shows which morning it was for, and a second run finds it.
    static func noteHeading(for day: Date, calendar: Calendar = .current) -> String {
        "**Overnight: " + heading(for: day, calendar: calendar).replacingOccurrences(of: "**", with: "") + "**"
    }

    static func hasNote(for day: Date, inAssistantMessages messages: [String], calendar: Calendar = .current) -> Bool {
        let heading = noteHeading(for: day, calendar: calendar)
        return messages.contains { $0.hasPrefix(heading) }
    }

    /// The instruction for the night's note: the briefing with its ids, the
    /// opening of each source in it, and what to write.
    static func nightlyRequest(_ briefing: Briefing, excerpts: [String: String], calendar: Calendar = .current) -> String {
        var parts = [modelBriefing(briefing, calendar: calendar)]
        let titled = (briefing.explain + briefing.added).compactMap { line -> String? in
            guard let text = excerpts[line.id]?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return nil }
            return "\u{201C}\(line.title)\u{201D} (source id \(line.id)), its opening:\n\(text.prefix(nightlyExcerptCharacters))"
        }
        if !titled.isEmpty {
            parts.append("The sources above, as they begin:\n\n" + titled.joined(separator: "\n\n"))
        }
        parts.append("""
        It is the middle of the night; the learner is asleep and will read this in the morning, under the briefing. Write your note for them: at most three things worth following up today, most important first, each in one or two sentences that say what it is and why now. Prefer threads they left loose (a chat left on a question, a Board card due or handed back) and links between what they took in and what they already have. Propose; do not start anything. No heading, no preamble, no sign-off; plain sentences or a short list.
        """)
        return parts.joined(separator: "\n\n")
    }

    static func noteMessage(_ note: String, day: Date, calendar: Calendar = .current) -> String {
        noteHeading(for: day, calendar: calendar) + "\n\n" + note.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

extension StudioViewModel {
    /// What a night's run did, for the runner's log.
    enum ProfNightlyOutcome: String {
        case notStarted = "Prof has not been opened yet"
        case alreadyDone = "today's note is already in the thread"
        case briefingOnly = "posted the briefing; the note was not written"
        case done = "posted the briefing and the note"
        case failed = "the thread could not be read or written"
    }

    /// The night's run: the briefing when today's is not in the thread yet,
    /// then the note. Reads and writes the stored thread, so it runs with
    /// no window open on Prof; an open Prof shows both when next opened.
    func runProfNightly(now: Date = Date()) async -> ProfNightlyOutcome {
        if reviewSessionLinks.isEmpty { await loadReviewSessionLinks() }
        guard reviewSessionLinks.contains(where: { Prof.isSessionID($0.id) }) else { return .notStarted }
        let posted: [String]
        do {
            posted = try await storage.loadReviewSessionExchanges(sessionID: Prof.sessionID).map(\.question)
        } catch {
            return .failed
        }
        guard !Prof.hasNote(for: now, inAssistantMessages: posted) else { return .alreadyDone }

        let briefing = await profBriefing(now: now)
        do {
            if !Prof.hasBriefing(for: now, inAssistantMessages: posted) {
                _ = try await storage.addReviewPrompt(sessionID: Prof.sessionID, question: Prof.message(briefing), sourceRefs: [])
            }
        } catch {
            return .failed
        }

        guard Preferences.value(Prefs.Memory.profNightly),
              await backgroundAIBudget.check(now: now).allowsBackgroundSpend,
              let config = KeychainService.resolveConfig(for: .profNightly) else { return .briefingOnly }
        let ids = Array(Set((briefing.explain + briefing.added).map(\.id)))
        let excerpts = await storage.loadSourceContents(for: ids)
        let request = Prof.nightlyRequest(briefing, excerpts: excerpts)
        let system = Prof.sessionInstructions + (QuizStyle.promptBlock() ?? "")
        do {
            let note = try await AIUsageAttribution.$sessionID.withValue(Prof.sessionID) {
                try await aiService.call(config: config, system: system, user: request, maxTokens: 900, allowsResponseCache: false)
            }
            let trimmed = note.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return .briefingOnly }
            _ = try await storage.addReviewPrompt(sessionID: Prof.sessionID, question: Prof.noteMessage(trimmed, day: now), sourceRefs: ids)
            return .done
        } catch {
            return .briefingOnly
        }
    }
}
