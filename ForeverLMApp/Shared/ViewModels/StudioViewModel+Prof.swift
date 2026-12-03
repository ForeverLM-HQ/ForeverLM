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
    static let title = "Prof"
    /// The one thread. Fixed, so every Mac and every reopening lands on the
    /// same conversation instead of starting another.
    static let sessionID = "foreverlm-prof"
    /// How far back "new in your library" looks.
    static let addedWindowDays = 7
    /// At most this many lines under each heading: a briefing, not a list.
    static let linesPerSection = 3

    static func isSessionID(_ sessionID: String?) -> Bool {
        sessionID == Self.sessionID
    }

    /// What the briefing says, worked out by query (`StudioViewModel.profBriefing`).
    struct Briefing: Equatable, Sendable {
        struct Line: Equatable, Sendable {
            let sourceID: String
            let title: String
            /// Why it is listed, in a few words ("you spent time with it yesterday").
            let note: String
        }

        var day: Date
        /// The morning pick's queue: worth explaining from memory.
        var explain: [Line] = []
        /// Sources added to the library in the last `addedWindowDays`.
        var added: [Line] = []
        var cardsToday = 0
        var toCheck = 0

        var isEmpty: Bool {
            explain.isEmpty && added.isEmpty && cardsToday == 0 && toCheck == 0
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
            parts.append("Nothing new to point at today: nothing taken in since yesterday, nothing fading, no cards waiting. Ask me about anything in your library, or to quiz you on something you read a while ago.")
            return parts.joined(separator: "\n\n")
        }
        if !briefing.explain.isEmpty {
            parts.append("**Worth explaining from memory**\n" + bullets(briefing.explain))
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
        func lines(_ items: [Briefing.Line]) -> String {
            items.map { "- \($0.title) (source id \($0.sourceID)): \($0.note)" }.joined(separator: "\n")
        }
        var text = "Today's briefing, posted in the thread as \(heading(for: briefing.day, calendar: calendar)) (worked out by the app from its records, not written by you):"
        if !briefing.explain.isEmpty { text += "\nWorth explaining from memory:\n" + lines(briefing.explain) }
        if !briefing.added.isEmpty { text += "\nNew in the library this week:\n" + lines(briefing.added) }
        text += "\nCards due today: \(briefing.cardsToday). Cards waiting in To Check: \(briefing.toCheck)."
        return text
    }

    /// What the thread's assistant is told, ahead of the shared rules.
    static let instructions = """
    You are Prof, ForeverLM's learning assistant for this learner, in one standing conversation that lasts across days. Each day the app posts a short briefing into this conversation: what is worth explaining from memory, what came into the library, and the cards waiting. You did not write it, and you never post one yourself.

    Your job is to think about the learner's learning as a whole and help them act on it: notice what they have taken in and not yet made their own, connect new material to what they already know, and point at what is fading. Use the library tools to look before you answer: what a source says, which chats and cards exist about it, what is on the Schedule. Ground every claim about a source in its text, read with the tools; a title is not its content.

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

    /// The tutor's instruction, or nil with nothing saved.
    static func promptBlock(_ style: String = current) -> String? {
        guard !style.isEmpty else { return nil }
        return """


        How the learner likes to be quizzed, in their own words. Follow it in every question you ask, over any default above about the shape of a question; when it asks for pictures, show the source's figures with the picture tools and ask about what they show:
        \(style)
        """
    }
}

extension Prof {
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
        briefing.explain = picks.prefix(Prof.linesPerSection).compactMap { pick in
            let titles = pick.sourceIDs.compactMap { articlesById[$0].map(displayTitle(for:)) }
            guard let first = pick.sourceIDs.first, titles.count == pick.sourceIDs.count else { return nil }
            return Prof.Briefing.Line(
                sourceID: first,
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
            .map { Prof.Briefing.Line(sourceID: $0.id, title: displayTitle(for: $0), note: Prof.addedNote($0.dateAdded, now: now)) }
        await refreshMemoryCardCounts()
        briefing.cardsToday = memoryCardCounts.today
        briefing.toCheck = memoryCardCounts.toCheck
        return briefing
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
        let posted = chatMessages.filter { $0.role == .assistant }.map(\.content)
        guard !Prof.hasBriefing(for: briefing.day, inAssistantMessages: posted),
              !isSearching, !isGenerating else { return }
        await openWithScriptedMessage(Prof.message(briefing))
    }
}
