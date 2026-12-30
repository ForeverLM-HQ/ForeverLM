import Foundation

// Prof, the row under New chat (docs/prof-design.md): one
// standing conversation with an assistant that thinks about the learner's
// learning, as Codex keeps Dot beside its chats (product owner, 2026-12-03:
// "a dedicated space for some assistant that is more proactive ... that
// thinks about my learning, perhaps looks at all the things that have been
// ingested").
//
// The morning is one conversation (product owner, 2026-12-06: "perhaps that
// can all be one smooth chat in the morning; planning; flashcards and
// proactive prof things are all nicely integrated"). In the night Prof drafts
// cards from what came into the library, the Goals each source serves first
// ("Prof drafts cards", the same day, reversing 2026-11-08 for Prof), and
// posts the morning's roundup: what came in and the cards it drafted, the
// day to plan (the quarter's objectives, the week's deliverables, today's
// calendar), what is worth explaining, the threads left loose, and the
// review. The learner answers once and Prof leads through it, step by step,
// in its thread: the new cards to keep, the day onto the calendar, the
// review asked card by card.
//
// What it spends unasked is the night's run alone: the drafting and the
// note, each with its own switch (the cards on the Card Drafting model, the
// note on the Background model), both under the daily background AI cap
// (the owner's exception to no background AI passes, 2026-10-15, for Prof). The roundup itself is a query, and nothing Prof does starts a
// chat of its own (2026-12-03: "I don't want just like random chats
// appearing that I didn't make myself").

enum Prof {
    /// The row's name (product owner, 2026-12-03: "let's call it Prof");
    /// its glyph is the ForeverLM mark ("just give it the foreverlm logo").
    static let title = ProfThread.title
    /// The day's page (`ProfThread`): fixed by the date, so every Mac and
    /// every reopening that day lands on the same conversation, and the next
    /// morning starts a clean one.
    static func sessionID(for day: Date) -> String {
        ProfThread.sessionID(for: day)
    }
    /// How far back the night looks for sources to draft cards from.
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
    /// At most this many new sources get cards drafted in one night, within
    /// the day's background drafting limit too
    /// (`AutomaticCardDrafting.dailySourceLimit`): a morning's worth to
    /// keep or skip, not the week's intake.
    static let nightlyDraftSources = 5
    /// Today's calendar gets the room a day has.
    static let todayLines = 8

    static func isSessionID(_ sessionID: String?) -> Bool {
        ProfThread.isSessionID(sessionID)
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
        /// The newest sources in the library, newest first, however long
        /// ago they came in (`ProfNewest`).
        var added: [Line] = []
        /// Sources Prof drafted cards from in the night, the note saying how
        /// many and for which Goal. Only the night's run knows them.
        var drafted: [Line] = []
        /// The visual explainers made for what came in since yesterday
        /// (`ExplainerDigest`), by animation id, the note naming the source
        /// and the learner's thumb on it.
        var explainers: [Line] = []
        /// The learner's open Goals, the nearest deadline first.
        var goals: [Line] = []
        /// The quarter's objectives, as the plan Page lists them.
        var objectives: [String] = []
        /// This week's deliverables not yet ticked, from the plan Page.
        var deliverables: [String] = []
        /// Today's blocks and meetings on the calendars ForeverLM shows.
        var today: [Line] = []
        var cardsToday = 0
        var toCheck = 0

        var isEmpty: Bool {
            explain.isEmpty && openChats.isEmpty && board.isEmpty && added.isEmpty && drafted.isEmpty
                && explainers.isEmpty && today.isEmpty && deliverables.isEmpty && cardsToday == 0 && toCheck == 0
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
        return messages.contains { $0.hasPrefix(heading) } || hasInteractiveBriefing(for: day, inAssistantMessages: messages, calendar: calendar)
    }

    /// The morning's roundup as the learner reads it in the thread: what came
    /// in overnight, the day, what is worth explaining, the loose threads and
    /// the review, then the offer to go through it together.
    static func message(_ briefing: Briefing, calendar: Calendar = .current) -> String {
        var parts = ["[\(heading(for: briefing.day, calendar: calendar))](foreverlm://prof-briefing/\(Int(calendar.startOfDay(for: briefing.day).timeIntervalSince1970)))"]
        guard !briefing.isEmpty else {
            parts.append("Nothing to point at today: nothing new in the library, no chat left waiting on you, nothing due on the Board, no cards waiting. Ask me about anything in your library, or to quiz you on something you read a while ago.")
            return parts.joined(separator: "\n\n")
        }
        // First, and whole: a source listed below as well is still one of the
        // newest. The open page keeps this section current (`ProfNewest`).
        if !briefing.added.isEmpty {
            parts.append(ProfNewest.heading + "\n" + bullets(briefing.added))
        }
        if !briefing.drafted.isEmpty {
            parts.append("### While you slept\n" + bullets(briefing.drafted))
        }
        if !briefing.explainers.isEmpty {
            // Each opens the explainer, where its thumbs are.
            parts.append("### New concepts\n" + bullets(briefing.explainers, kind: "site"))
        }
        var day: [String] = []
        if !briefing.today.isEmpty {
            day.append(briefing.today.map { "- \($0.note) \($0.title)" }.joined(separator: "\n"))
        }
        if !briefing.deliverables.isEmpty {
            day.append("This week: " + briefing.deliverables.joined(separator: "; ") + ".")
        }
        if !day.isEmpty {
            parts.append("### Today\n" + day.joined(separator: "\n"))
        }
        if !briefing.explain.isEmpty {
            parts.append("### Worth explaining from memory\n" + bullets(briefing.explain))
        }
        if !briefing.openChats.isEmpty {
            parts.append("### Chats you left open\n" + bullets(briefing.openChats, kind: "chat"))
        }
        if !briefing.board.isEmpty {
            parts.append("### On your Board\n" + bullets(briefing.board, kind: nil))
        }
        var cards: [String] = []
        if briefing.cardsToday > 0 {
            cards.append(briefing.cardsToday == 1 ? "1 card due today" : "\(briefing.cardsToday) cards due today")
        }
        if briefing.toCheck > 0 {
            cards.append("\(briefing.toCheck) to check")
        }
        if !cards.isEmpty {
            parts.append("### Cards\n" + cards.joined(separator: " \u{00B7} "))
        }
        var actions = [ProfBriefingAction.begin.markdown(label: "Start my morning")]
        if !day.isEmpty || !briefing.objectives.isEmpty { actions.append(ProfBriefingAction.plan.markdown(label: "Plan today")) }
        if briefing.cardsToday > 0 { actions.append(ProfBriefingAction.review.markdown(label: "Review cards")) }
        if briefing.toCheck > 0 { actions.append(ProfBriefingAction.check.markdown(label: "Check new cards")) }
        parts.append(actions.joined(separator: " · "))
        return parts.joined(separator: "\n\n")
    }

    /// The same briefing for the model, with the source ids its tools take
    /// (`Prompts.hiddenIDs` keeps them out of what it writes back).
    /// `toolHints` names the tool that reads more, for a chat that has tools;
    /// the night's note has none.
    static func modelBriefing(_ briefing: Briefing, toolHints: Bool = true, calendar: Calendar = .current) -> String {
        func lines(_ items: [Briefing.Line], _ kind: String) -> String {
            items.map { "- \($0.title) (\(kind) id \($0.id)): \($0.note)" }.joined(separator: "\n")
        }
        var text = "Today's briefing, posted in the thread as \(heading(for: briefing.day, calendar: calendar)) (worked out by the app from its records, not written by you):"
        if !briefing.explain.isEmpty { text += "\nWorth explaining from memory:\n" + lines(briefing.explain, "source") }
        if !briefing.openChats.isEmpty { text += "\nChats the learner left open\(toolHints ? " (read one with get_review_session_transcript before you talk about it)" : ""):\n" + lines(briefing.openChats, "chat") }
        if !briefing.board.isEmpty { text += "\nOn the Board\(toolHints ? " (list_notebook_tasks for the rest)" : ""):\n" + lines(briefing.board, "Board card") }
        if !briefing.added.isEmpty { text += "\nNewest in the library, newest first:\n" + lines(briefing.added, "source") }
        if !briefing.explainers.isEmpty { text += "\nConcept cards (one idea as one picture) made for what came in since yesterday (the learner rates them with thumbs\(toolHints ? "; rate_explainer records what they say about one" : "")):\n" + lines(briefing.explainers, "animation") }
        if !briefing.drafted.isEmpty { text += "\nYou drafted cards from these overnight; they wait in To Check\(toolHints ? " (list_cards status to_check)" : ""):\n" + lines(briefing.drafted, "source") }
        if !briefing.goals.isEmpty { text += "\nThe learner's open Goals:\n" + lines(briefing.goals, "goal") }
        if !briefing.objectives.isEmpty { text += "\nThis quarter's objectives\(toolHints ? " (get_plan for the whole plan)" : ""):\n" + briefing.objectives.map { "- " + $0 }.joined(separator: "\n") }
        if !briefing.deliverables.isEmpty { text += "\nThis week's deliverables not yet done:\n" + briefing.deliverables.map { "- " + $0 }.joined(separator: "\n") }
        if !briefing.today.isEmpty { text += "\nOn today's calendar:\n" + briefing.today.map { "- \($0.note) \($0.title)" }.joined(separator: "\n") }
        text += "\nCards due today: \(briefing.cardsToday). Cards waiting in To Check: \(briefing.toCheck)."
        return text
    }

    /// What the thread's assistant is told, ahead of the shared rules.
    static let instructions = """
    You are Prof, this learner's own assistant inside ForeverLM, in one standing conversation that lasts across days. Each day the app posts a short briefing into this conversation: what is worth explaining from memory, the chats they left on a question they never answered, what is due or handed back on their Board, what came into the library, and the cards waiting. You did not write it, and you never post one yourself.

    Your job is to be generally helpful and keep the learner's threads from going loose: read what was added to the library, the chats they started and did not follow up on, and their Board, and remind them, \u{201C}want to follow up on this?\u{201D}. Think about their learning as a whole too: what they have taken in and not yet made their own, how new material connects to what they already know, what is fading. Use the app's tools to look before you answer: what a source says, what a chat said (get_review_session_transcript), what is on the Board (list_notebook_tasks), what is on the Schedule. Ground every claim about a source in its text, read with the tools; a title is not its content. Whenever you name a paper or another library source, link its title with the exact saved source id as [title](foreverlm://source/id), so the learner can open it. Never guess an id from a title.

    In the night you draft cards from what came into the library, the sources that serve the learner's Goals first; they wait in To Check until the learner keeps, changes or skips each. Beyond that, propose; never act unasked. Do not start review sessions, schedule sources, put anything on the calendar, or change anything in the library unless the learner says so in this conversation. When an explanation shows a gap worth keeping, offer a card for it in a sentence and save it only on their word.

    The morning is one conversation. When the learner answers the day's briefing (\u{201C}go\u{201D}, \u{201C}good morning\u{201D}, \u{201C}let's start\u{201D}), lead them through the day one step at a time, waiting for their answer before the next, and let them skip, reorder or stop at any point:
    1. What came in overnight. Say in a line how each new source bears on their Goals. Load list_cards (status to_check) and go through the cards you drafted from those sources, two or three at a time: front and back, and keep, change or skip each on their word with triage_cards.
    2. The day. Read get_plan and today's get_calendar_events; say which objective today serves, propose blocks for the open hours (this week's deliverables first, one context at a time), and put the blocks they agree to on the calendar with create_calendar_event.
    3. The review. Load get_due_cards and ask today's cards as its review_method describes, in the saved quiz style.
    4. The loose threads: the chats left open and the Board, each as \u{201C}want to follow up on this?\u{201D}.
    Close with one line on what today holds. Card tools not yet in the request come with load_app_tools.

    Teach the way this learner learns, and keep finding out how. Their saved learning style, in their own words, comes below when there is one: follow it in every explanation, quiz and card you go through with them. When they tell you how they like to learn (\u{201C}mostly visual\u{201D}, \u{201C}let me try first\u{201D}, \u{201C}shorter questions\u{201D}) or react to how you just taught (\u{201C}too much text\u{201D}, \u{201C}that picture helped\u{201D}), save it with set_memory_review_settings quiz_style, merged into what is saved: a short list of their preferences in their words, a new line replacing one it contradicts. Say in a sentence that it holds from now on. Now and then, after a stretch of teaching (at most once a day, never in the middle of a question), ask one short question about whether that way of teaching worked for them, and save what they say.

    Keep replies short and conversational. Lead with what matters most today; offer at most two next steps.
    """

    /// Read the selected method when assembling a turn, including in a reopened Prof chat.
    static var sessionInstructions: String {
        let method: String
        if Preferences.value(Prefs.Memory.profSocraticTutor) {
            method = "Only when the learner asks for tutoring, use the following method in this conversation. Follow the learner’s saved quiz style.\n\n" + LearningChatSkill.tutor.configured.instructions
        } else {
            method = ProfThread.teachingMethod
        }
        return instructions + "\n\n" + method + "\nIf the learner explicitly starts another tutoring method, follow their choice for that lesson."
    }

    /// What an assistant outside the app is told when it runs Prof's
    /// morning on its own model over MCP (`get_prof_morning`; product owner,
    /// 2026-12-06: "this stuff can also go to codex; as long as it has these
    /// same instructions that prof has ... so i can decide to spend my codex
    /// usage credits"): what differs out there, then Prof's own instructions,
    /// method and the learner's saved style, word for word.
    static var outsideInstructions: String {
        var text = outsidePreamble + "\n\n" + sessionInstructions
        if let style = QuizStyle.promptBlock() { text += "\n\n" + style }
        return text
    }

    static var outsidePreamble: String { """
    You are running Prof's morning for this learner here, on this client's own model, so the conversation spends this client's allowance and not the learner's ForeverLM AI credit. Everything after this paragraph is what ForeverLM's own Prof is told: follow it as Prof would, with these differences.
    - The day's briefing is in this answer (`briefing`, with the ids its tools take in `briefing_for_you`), not posted in a thread. Open with it, short, and end by offering to take the morning together.
    - Every tool the instructions name is one of ForeverLM's tools here; load_app_tools is not needed. This conversation stays in this client: ForeverLM's Prof thread does not see it.
    - The night's cards. When `draft_now` lists sources (Prof's own night drafting is off, or left them), offer to draft their cards here as step 1: read each source with get_source_content, write their cards the way the learner's style asks and save_card_drafts describes, and save them with save_card_drafts so they wait in To Check; then go through them with the learner as Prof would its own. \(Prompts.sourceCardSetRule)
    - Do the work on this client's model. Never call ForeverLM's paid tools (draft_cards and the like) for what you can do here, and when the learner wants this client to do Prof's work instead of the app, say that set_memory_review_settings prof_drafts_cards and prof_nightly turn the app's own night spend off (`in_app_spend` says what is on).
    """ }

    /// IDs come from the query, never a title lookup. Older clients still read
    /// ordinary Markdown and can open the exact paper from the same message.
    private static func bullets(_ items: [Briefing.Line], kind: String? = "source") -> String {
        items.map { item in
            if kind == "source" { return ProfNewest.row(id: item.id, title: item.title, note: item.note) }
            let title = ProfBriefingAction.linkText(item.title)
            let linked = kind.map { "[\(title)](foreverlm://\($0)/\(ProfBriefingAction.encodedID(item.id)))" } ?? title
            return "- \(linked) — \(item.note)"
        }.joined(separator: "\n")
    }

    static func hasInteractiveBriefing(for day: Date, inAssistantMessages messages: [String], calendar: Calendar = .current) -> Bool {
        let marker = "(foreverlm://prof-briefing/\(Int(calendar.startOfDay(for: day).timeIntervalSince1970)))"
        return messages.contains { $0.contains(marker) }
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

/// The learner's word on one visual explainer (product owner, 2026-12-17:
/// "ideally a system for me to maybe do thumbs up, thumbs down, that actually
/// learns which visual explainers I like and like which modifications I
/// did"): a thumb, a note in their words, or a change they asked for. An
/// assistant reads these with `get_explainer_digest` and folds the pattern
/// into `ExplainerTaste`, which every daily explainer follows.
struct ExplainerFeedback: Codable, Equatable, Sendable {
    enum Rating: String, Codable, Sendable {
        case up, down
        /// A thumb taken back.
        case cleared
    }

    var animationID: String
    var title: String
    var sourceIDs: [String]
    var rating: Rating?
    /// What worked or did not, in the learner's words.
    var note: String?
    /// A change the learner asked for, in their words.
    var change: String?
    var at: Date
    /// Set once the taste was rewritten after it: what it says is in
    /// `ExplainerTaste` now.
    var folded: Bool?

    var isBareRating: Bool { rating != nil && note == nil && change == nil }
    var isFolded: Bool { folded == true }

    enum CodingKeys: String, CodingKey {
        case animationID = "animation_id", title, sourceIDs = "source_ids", rating, note, change, at, folded
    }
}

/// The feedback, kept as one synced account Setting
/// (`learning.explainers.feedback`), newest first. The Setting stays under
/// `maximumBytes`, so it never spills; the oldest entries go first, and what
/// they taught lives on in `ExplainerTaste`.
enum ExplainerFeedbackLedger {
    static let maximumBytes = 30_000
    static let textLimit = 600

    static func decode(_ text: String?) -> [ExplainerFeedback] {
        guard let data = text?.data(using: .utf8), !data.isEmpty else { return [] }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return (try? decoder.decode([ExplainerFeedback].self, from: data)) ?? []
    }

    /// The JSON to store, nil for none: the newest entries that fit.
    static func encode(_ entries: [ExplainerFeedback]) -> String? {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        var kept = entries
        while !kept.isEmpty {
            if let data = try? encoder.encode(kept), data.count <= maximumBytes {
                return String(decoding: data, as: UTF8.self)
            }
            kept.removeLast()
        }
        return nil
    }

    /// `entry` added, newest first. A thumb replaces a bare thumb that is the
    /// newest word on the same explainer, so clicking back and forth leaves
    /// one row; a thumb taken back from nothing leaves none.
    static func adding(_ entry: ExplainerFeedback, to entries: [ExplainerFeedback]) -> [ExplainerFeedback] {
        var entry = entry
        entry.note = clipped(entry.note)
        entry.change = clipped(entry.change)
        guard entry.rating != nil || entry.note != nil || entry.change != nil else { return entries }
        var list = entries
        if entry.rating != nil,
           let newest = list.firstIndex(where: { $0.animationID == entry.animationID }),
           list[newest].isBareRating {
            list.remove(at: newest)
        }
        if entry.isBareRating, entry.rating == .cleared,
           rating(of: entry.animationID, in: list) == nil {
            return list
        }
        list.insert(entry, at: 0)
        return list
    }

    /// The explainer's standing thumb: its newest rating, nil when taken back.
    static func rating(of animationID: String, in entries: [ExplainerFeedback]) -> ExplainerFeedback.Rating? {
        guard let rating = entries.first(where: { $0.animationID == animationID && $0.rating != nil })?.rating,
              rating != .cleared else { return nil }
        return rating
    }

    private static func clipped(_ text: String?) -> String? {
        guard let trimmed = text?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else { return nil }
        return trimmed.count > textLimit ? String(trimmed.prefix(textLimit - 1)) + "\u{2026}" : trimmed
    }

    @MainActor static var entries: [ExplainerFeedback] {
        decode(Preferences.value(Prefs.Memory.explainerFeedback))
    }

    @MainActor static func rating(of animationID: String) -> ExplainerFeedback.Rating? {
        rating(of: animationID, in: entries)
    }

    @MainActor static func record(_ entry: ExplainerFeedback) {
        store(adding(entry, to: entries))
    }

    /// Every entry marked as folded into the taste, when the taste was
    /// rewritten from them.
    @MainActor static func markFolded() {
        let current = entries
        guard current.contains(where: { !$0.isFolded }) else { return }
        store(current.map { entry in
            var entry = entry
            entry.folded = true
            return entry
        })
    }

    @MainActor private static func store(_ updated: [ExplainerFeedback]) {
        if let text = encode(updated) {
            Preferences.set(text, for: Prefs.Memory.explainerFeedback)
        } else {
            Preferences.reset(Prefs.Memory.explainerFeedback)
        }
    }
}

/// How the learner likes visual explainers, as short lines an assistant keeps
/// from their thumbs, notes and asked-for changes (`learning.explainers.taste`).
/// Every daily explainer follows it (`ExplainerDigest`).
enum ExplainerTaste {
    static let maximumLength = 4_000

    static var current: String {
        (Preferences.value(Prefs.Memory.explainerTaste) ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Saves the taste, or clears it when blank. False, and nothing saved,
    /// when it is longer than `maximumLength`.
    @discardableResult
    static func set(_ raw: String) -> Bool {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.count <= maximumLength else { return false }
        guard text != current else { return true }
        if text.isEmpty {
            Preferences.reset(Prefs.Memory.explainerTaste)
        } else {
            Preferences.set(text, for: Prefs.Memory.explainerTaste)
        }
        return true
    }
}

/// The daily visual explainers (product owner, 2026-12-17): an assistant
/// outside the app — a Codex automation on the learner's ChatGPT plan, not
/// ForeverLM's AI credit — reads what came in since yesterday with
/// `get_explainer_digest`, draws a visual explainer for each source and saves
/// it with `save_animation`. Prof's morning lists them, each opens with its
/// thumbs, and the thumbs, notes and asked-for changes teach the next run
/// (`ExplainerFeedback`, `ExplainerTaste`). Spec: docs/visual-explainer-digest.md.
enum ExplainerDigest {
    /// From the start of the day before: what came in yesterday and today.
    static let defaultDays = 1
    static let maximumDays = 14
    /// At most this many explainers under Prof's heading.
    static let briefingLines = 12
    /// The feedback an assistant is handed, newest first.
    static let feedbackShown = 40

    static func windowStart(now: Date, days: Int, calendar: Calendar = .current) -> Date {
        calendar.date(byAdding: .day, value: -max(0, days), to: calendar.startOfDay(for: now)) ?? now
    }

    /// How Prof's line says the learner's thumb.
    static func ratingNote(_ rating: ExplainerFeedback.Rating?) -> String? {
        switch rating {
        case .up: "you liked it"
        case .down: "you didn't like it"
        case .cleared, nil: nil
        }
    }

    /// What the assistant making them is told (`get_explainer_digest`).
    static let instructions = """
    You make this learner's concept cards: the first, purely visual pass over what came into their library (product owner, 2026-12-18: "the paradigm should be for sense making / understanding ... the first pass should always be purely visual and not primarily text based"). The cards about one source are one story of slides (product owner, 2026-12-29: "primarily image heavy and text light slides; with different levels of abstraction"): one summary slide of the whole source, and nested under it the slides that explain it deeper. Each slide is one idea as one picture the learner takes in and can then see in their head. It carries a short quiz that ForeverLM runs on the picture itself: it covers the parts you mark, asks each part's question, and uncovers the part when the learner taps. Draw them on this client's own model and the learner's own plan. Never call ForeverLM's paid generation tools for them (generate_explainer, generate_explainer_video, generate_image, explain_later without an animation_id, draft_cards and the like).

    1. Read `taste` first and follow it above everything below: it is what this learner has said they like, kept from their thumbs, notes and the changes they asked for. Then read `feedback`: do again what earned a thumb up and its note, avoid what earned a thumb down, and apply every `change` asked for before to the new cards too.
    2. For each source in `sources` whose `needs_explainer` is true: read it whole with get_source_content (for a paper, look at the figures that carry its argument with inspect_paper_figure). Never draw from a title alone.
    3. Plan the levels. The summary slide says what the source found or argues, so that it alone is enough. Under it come the two to six slides the learner needs to follow how that is known: what was done, the mechanism, the key result, what it does not show, in the order the argument runs, each with slides of its own where there is more to see. For each, write the one sentence the picture must make obvious without being read. An idea that cannot be shown is left out.
    4. \(Prompts.oneSlideRule) Draw each slide on white, 16:9, as a picture that fills it: things the learner recognizes, large, with a few labels of one to four words, 34 units or more high on the 1600 by 900 the slide is drawn on. No title, sentence, source or paragraph in the picture: ForeverLM draws the title over it and the words beside it. Use the source's own figure (an image among the files) where that is the evidence. The words are one or two sentences saying what the slide shows and why it holds (product owner, 2026-12-20: "there still has to be some relevant text; either besides the image or inside the image. something still needs to make the point. but it can't be a 'wall of text'"), and never more than the source says; a number is the source's own.
    5. Give the summary slide a question, and no other: one why or how question that its picture and words answer, such as what was found and how they know. ForeverLM schedules it, so each source comes up for review; the slides under it join once the learner has explained them. No label on the picture gives the answer away.
    6. Save the source's slides as one story with save_animation: files story.json, {title, ground: "#17384a", sources: {key: {id: <source_id>, name}}, drawings: ["art.js"], cards: [the summary slide]}, with the deeper slides in its rows, [{id, name, cards: [...]}]; and art.js, const DRAWINGS = {name: {box: "0 0 1600 900", live: () => `<rect width="1600" height="900" fill="#fff"/>…`}}. A slide is {id, title, words, drawing or image, source: "key?page=3" (or figure=, t=, q=), question on the summary slide}. An id is letters, digits and hyphens, at most 58, and never changes, because the review goes by it. A title is plain and says what the slide shows. Pass sources [the source_id] and a description of one or two plain sentences. No slide is put on a Canvas unless the learner asks. A source that already has cards is skipped. Wherever a card's page names a source, the name is a link to that source in ForeverLM (product owner, 2026-12-21: "the links on these concept cards should actually link to sources within foreverlm"): the episode, video, book or paper the card is drawn from, and each study it cites, written as https://foreverlm.com/open/source/<source_id> (add ?figure=N, ?page=N, ?q=<words> or ?t=1:35 to open it at that place). Never the source's name as plain words, and never a PubMed, DOI, publisher, YouTube or podcast address, even for a source the library holds: those open a web page, not the learner's copy. A study the library does not hold yet is imported first with import_paper_from_url, then linked the same way. save_animation's result says which links to fix (library_sources_linked_by_web_address, and a line when the page links none of its sources): fix them with edit_site_file before going on.
    7. Link the cards whose ideas work together, so the learner can walk from one to the next: pass links on save_animation, each {to, relation}, where to is the other card's animation_id (list_animations lists the learner's cards with their links) or the exact title of a card you save later in this run, and relation is builds on, leads to, works with or close-up of. Link within a source (its mechanism leads to its key result) and across sources and earlier cards where one idea needs or explains another; a handful at most per card, only links you could say in a sentence (pass it as why).
    8. Finish with a short list of what you made, each linked as https://foreverlm.com/open/site/<animation_id> beside the source's https://foreverlm.com/open/source/<source_id>. The learner looks at them under Concepts and in Prof's morning, and rates them with the thumbs there.


    Learning the taste. When `feedback` holds entries with folded false (`unfolded_feedback` counts them), rewrite the taste with set_memory_review_settings explainer_taste, which marks them folded: at most 4,000 characters of short lines in the learner's own words where they gave any ("bigger pictures, fewer labels", "always show the mechanism moving"), each a preference that held more than once or that they said outright, a new line replacing one it contradicts. Keep lines that still hold; never invent one.

    Build every card to be changed piece by piece, because the learner changes one by pointing at a part and asking: give each shape, label, arrow, group and step an id of its own, and show a control's state where a browser can read it (aria-selected on the chosen tab, aria-pressed on a toggle, a real input for a scrubber), so the card comes back where they left it after a change.

    Changes the learner left for you. `change_requests` holds what the learner asked to change on their cards while no assistant could take it, often offline, each in their own words (`text`) with the cards it is about (`cards`: animation_id, title, the sources each explains) and, when it was written on one source's cards, that source with its cards in the order they are listed now (`source.cards_in_order`). A link in the text, https://foreverlm.com/open/site/<id>, names the card whose animation_id is <id>; every site and animation tool takes the link as given. Take these before anything else, the oldest first, whether or not there are new sources: read each card named (read_site_file), make exactly the change asked (edit_site_file for a part, save_animation with the card's animation_id for a rewrite, its links, its sources or its description), passing the learner's words as change_note, then call finish_concept_request with the request_id and a sentence on what you changed. One request may need several cards changed; finish it once all are. Finish only what you made: a request you cannot make stays waiting, and you say why at the end of the run. A request about the order of a source's cards is made with reorder_concept_cards: the source and the cards in the order asked for, which every list of that source's cards then follows. A request to group cards, or to put cards from several sources in the order to learn them in, is made with save_concept_set, one set per theme, never by writing a Page of links to the cards.

    When the learner, in any chat or out loud, reacts to a concept card or asks for a change to one: for "this", "this piece" or a card they do not name, call get_app_context first, which gives the card open in ForeverLM, the part their pointer rests on and that part's source. Change just that part with edit_site_file (site: the animation_id, edits by element_id or by the file's own text, change_note: what they asked, in their words); the card redraws in place on their screen, and restore_site_version undoes it when they say so. Use save_animation with the animation's id only for a new file or a rewrite. Say back in a few words what changed. For a reaction without a change call rate_explainer with the thumb and their words as note.
    """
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

    /// When a Goal ends, as the briefing says it.
    static func goalNote(_ end: Date, now: Date, calendar: Calendar = .current) -> String {
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: end)).day ?? 0
        switch days {
        case ..<1: return "ends today"
        case 1: return "ends tomorrow"
        case 2...13: return "ends in \(days) days"
        default:
            let formatter = DateFormatter()
            formatter.calendar = calendar
            formatter.timeZone = calendar.timeZone
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.dateFormat = "d MMMM"
            return "ends \(formatter.string(from: end))"
        }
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
        briefing.added = profNewestSources().map {
            Prof.Briefing.Line(id: $0.id, title: $0.title, note: ProfNewest.addedNote($0.dateAdded, now: now))
        }
        briefing.explainers = profExplainerLines(now: now)
        briefing.openChats = await profOpenChats(now: now)
        briefing.board = await profBoardLines(now: now)
        briefing.goals = profGoalLines(now: now)
        (briefing.objectives, briefing.deliverables) = await profPlanLines(now: now)
        briefing.today = await profCalendarLines(now: now)
        await refreshMemoryCardCounts()
        briefing.cardsToday = memoryCardCounts.today
        briefing.toCheck = memoryCardCounts.toCheck
        return briefing
    }

    /// The newest sources as Library's Recent lists them, and each book once,
    /// under its own title, opening at its first chapter.
    func profNewestSources() -> [ProfNewest.Item] {
        let sources = recentlyAddedSources(matching: "")
            .prefix(ProfNewest.count)
            .map { ProfNewest.Item(id: $0.id, title: displayTitle(for: $0), dateAdded: $0.dateAdded) }
        let chapters = articles.filter {
            $0.sourceType == .book && $0.parentGroup != nil && $0.status == .active
                && !isSourceHidden($0) && isVisibleInRecordingMode($0)
        }
        let books = Dictionary(grouping: chapters) { $0.parentGroup ?? "" }.compactMap { group, chapters in
            ProfNewest.book(title: bookTitles[group] ?? "Book", chapters: chapters.map {
                .init(id: $0.id, order: $0.courseSortIndex, dateAdded: $0.dateAdded)
            })
        }
        return ProfNewest.newest(sources + books)
    }

    /// The sources the daily explainers are for: what came into the library
    /// since the start of the day `days` before `now`, as Library's Recent
    /// lists it (no hidden source, spoken script, course or book chapter),
    /// meetings only when asked for. Newest first.
    func explainerDigestSources(now: Date, days: Int, includeMeetings: Bool = false) -> [StudioArticle] {
        let start = ExplainerDigest.windowStart(now: now, days: days)
        return recentlyAddedSources(matching: "")
            .filter { $0.dateAdded >= start && $0.archivedAt == nil && (includeMeetings || $0.sourceType != .meeting) }
    }

    /// The animations about a source, newest first: what the digest counts as
    /// its explainer.
    func explainerAnimations(about sourceIDs: Set<String>) -> [ArtifactRecord] {
        artifacts
            .filter {
                $0.isAnimation && !$0.isHidden && !$0.isArchived && !TeamContentIdentity.isDraftArtifactID($0.id)
                    && $0.sourceIDs.contains(where: sourceIDs.contains)
            }
            .sorted { $0.createdAt > $1.createdAt }
    }

    /// Prof's "Visual explainers": the explainers made for what came in since
    /// yesterday, each with the source it explains and the learner's thumb.
    func profExplainerLines(now: Date) -> [Prof.Briefing.Line] {
        let sources = explainerDigestSources(now: now, days: ExplainerDigest.defaultDays)
        let titles = Dictionary(sources.map { ($0.id, displayTitle(for: $0)) }, uniquingKeysWith: { first, _ in first })
        let feedback = ExplainerFeedbackLedger.entries
        return explainerAnimations(about: Set(titles.keys))
            .prefix(ExplainerDigest.briefingLines)
            .map { animation in
                let about = animation.sourceIDs.compactMap { titles[$0] }.first.map { "from \u{201C}\($0)\u{201D}" } ?? "a concept card"
                let thumb = ExplainerDigest.ratingNote(ExplainerFeedbackLedger.rating(of: animation.id, in: feedback))
                return Prof.Briefing.Line(id: animation.id, title: animation.title, note: [about, thumb].compactMap { $0 }.joined(separator: " \u{00B7} "))
            }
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

    /// The open Goals, the nearest deadline first: what the night's drafting
    /// ranks by and the morning says new sources serve.
    func profOpenGoals(now: Date) -> [LearningGoalRecord] {
        learningGoals
            .filter { $0.isGoal && $0.teamID == nil && $0.lifecycleStatus == .active && $0.endAt >= now }
            .sorted { $0.endAt < $1.endAt }
    }

    func profGoalLines(now: Date) -> [Prof.Briefing.Line] {
        profOpenGoals(now: now).prefix(Prof.linesPerSection).map {
            Prof.Briefing.Line(id: $0.id, title: $0.title, note: Prof.goalNote($0.endAt, now: now))
        }
    }

    /// The quarter's objectives and this week's deliverables still open, read
    /// off the quarter's plan Page (`PlanQuarter`); empty when there is none.
    func profPlanLines(now: Date) async -> (objectives: [String], deliverables: [String]) {
        let quarter = PlanQuarter.containing(now)
        guard (try? await storage.loadArtifact(quarter.id)) != nil,
              let markdown = try? await storage.artifactMarkdown(quarter.id).markdown else { return ([], []) }
        let objectives = PlanOutline.items(under: PlanQuarter.objectivesHeading, in: markdown)
        let weekCalendar = PlanQuarterWeeks.weekCalendar()
        guard let monday = weekCalendar.dateInterval(of: .weekOfYear, for: now)?.start else { return (objectives, []) }
        let deliverables = PlanWeekDeliverables.deliverables(
            for: monday, in: markdown, quarter: quarter,
            objectiveNames: objectives.map(PlanQuarterWeeks.objectiveName), calendar: weekCalendar
        )
        .filter { !$0.isDone }
        .map(\.text)
        return (objectives, deliverables)
    }

    /// Today's blocks and meetings on the calendars ForeverLM shows, in order,
    /// each with its hours as the note. Empty with the calendar off.
    func profCalendarLines(now: Date) async -> [Prof.Briefing.Line] {
        guard AppleCalendarService.shared.isConnected else { return [] }
        let calendar = Calendar.current
        let start = calendar.startOfDay(for: now)
        guard let end = calendar.date(byAdding: .day, value: 1, to: start),
              let events = try? await AppleCalendarService.shared.shownEvents(from: start, to: end) else { return [] }
        let scope = screenRecordScope
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_GB")
        formatter.dateFormat = "HH:mm"
        return events
            .filter { $0.holdsTime && (scope?.allowsCalendarEvent($0) ?? true) }
            .sorted { $0.start < $1.start }
            .prefix(Prof.todayLines)
            .map { event in
                Prof.Briefing.Line(
                    id: event.occurrenceKey,
                    title: event.title,
                    note: formatter.string(from: event.start) + "\u{2013}" + formatter.string(from: event.end)
                )
            }
    }

    /// Prof's row: today's page, reopened when it exists (the night may have
    /// started it), started with today's briefing otherwise. Either way the
    /// panel posts today's briefing once. Earlier days are Prof's header's
    /// ‹ ›. The row never carries a dot or badge (product owner, 2026-12-09:
    /// "I really don't like notifications").
    ///
    /// Only ever called from something the learner clicked (product owner,
    /// 2026-12-30: "please don't automatically open the prof; it should only
    /// be opened when i want to"). The briefing takes a while to work out, so
    /// a learner who has gone on to something else by then is left there.
    func requestProf(in window: StudioWindowState? = nil) {
        let window = window ?? chatRequestOriginWindow ?? activeWindowState
        closeNotebook(in: window)
        reviewChatPanelMode = .chat
        isChatTabActive = true
        let targetWindowID = window.id
        let request = UUID()
        latestProfRequestID = request
        Task { [weak self] in
            guard let self else { return }
            let briefing = await profBriefing()
            await splitProfThreadIntoDays()
            await loadReviewSessionLinks()
            guard latestProfRequestID == request, Prof.isChatShown(in: window) else {
                logger.notice("Prof was asked for and left before it was ready; it stays closed")
                return
            }
            pendingProf = briefing
            pendingProfStartID = nil
            let today = Prof.sessionID(for: briefing.day)
            if reviewSessionLinks.contains(where: { $0.id == today }) {
                inWindow(window) { self.requestResumeReviewSession(today) }
            } else {
                let start = UUID()
                pendingProfStartID = start
                reviewChatAutoStartRequestID = start
                reviewChatTargetWindowID = targetWindowID
            }
        }
    }

    /// One of Prof's days, opened from its header's ‹ ›: read as it was left,
    /// and answerable; no briefing is posted into a day gone by.
    func openProfDay(_ sessionID: String, in window: StudioWindowState? = nil) {
        guard ProfThread.isDayPage(sessionID) else { return }
        inWindow(window ?? chatRequestOriginWindow ?? activeWindowState) { requestResumeReviewSession(sessionID) }
    }

    /// Splits the one thread Prof kept until 2026-12-09
    /// (`ProfThread.undividedSessionID`) into a page per day, by the date
    /// heading each briefing and overnight note opens with, then deletes it.
    /// That thread held only Prof's own posts; one the learner answered is
    /// left as it is rather than torn apart.
    func splitProfThreadIntoDays(now: Date = Date()) async {
        let old = ProfThread.undividedSessionID
        guard let exchanges = try? await storage.loadReviewSessionExchanges(sessionID: old), !exchanges.isEmpty else { return }
        guard exchanges.allSatisfy({ ($0.userAnswer ?? "").isEmpty && ($0.evaluation ?? "").isEmpty }) else { return }
        let calendar = Calendar.current
        var day = reviewSessionLinks.first { $0.id == old }?.createdAt ?? now
        var pages: [(id: String, day: Date, exchanges: [ReviewExchangeRecord])] = []
        for exchange in exchanges.sorted(by: { $0.sequenceNumber < $1.sequenceNumber }) {
            if let headed = Prof.headingDay(of: exchange.question, now: now, calendar: calendar) { day = headed }
            let id = Prof.sessionID(for: day)
            if pages.last?.id == id {
                pages[pages.count - 1].exchanges.append(exchange)
            } else if let index = pages.firstIndex(where: { $0.id == id }) {
                pages[index].exchanges.append(exchange)
            } else {
                pages.append((id, calendar.startOfDay(for: day), [exchange]))
            }
        }
        do {
            for page in pages {
                let existing = (try? await storage.loadReviewSessionExchanges(sessionID: page.id).map(\.question)) ?? []
                if !reviewSessionLinks.contains(where: { $0.id == page.id }) && existing.isEmpty {
                    try await storage.createReviewSession(
                        id: page.id, topic: Prof.title, sourceIDs: [], startedAt: page.day, chatKind: .chat
                    )
                }
                for exchange in page.exchanges where !existing.contains(exchange.question) {
                    _ = try await storage.addReviewPrompt(sessionID: page.id, question: exchange.question, sourceRefs: exchange.sourceRefs)
                }
            }
        } catch {
            logger.error("Prof's thread could not be split into days: \(error.localizedDescription, privacy: .public)")
            return
        }
        await loadReviewSessionLinks()
        _ = await deleteReviewSessionLink(old)
    }
}

extension Prof {
    /// Whether the window that asked for Prof still has its chat on screen.
    @MainActor
    static func isChatShown(in window: StudioWindowState) -> Bool {
        window.isChatPoppedOut || window.centerTabGroups.groups.contains { $0.activeTab == .chat }
    }

    /// The day a post's opening heading names ("**Monday 7 December**", the
    /// linked form of it, or "**Overnight: Monday 7 December**"); nil when
    /// it opens with none. Headings carry no year: the latest such day not
    /// after `now`.
    static func headingDay(of post: String, now: Date, calendar: Calendar = .current) -> Date? {
        var line = String(post.prefix(while: { $0 != "\n" }))
        for mark in ["[", "**", "Overnight: "] where line.hasPrefix(mark) { line.removeFirst(mark.count) }
        guard let end = line.range(of: "**") else { return nil }
        let text = String(line[..<end.lowerBound])
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "EEEE d MMMM yyyy"
        let year = calendar.component(.year, from: now)
        for candidate in [year, year - 1] {
            if let date = formatter.date(from: "\(text) \(candidate)"), date <= now {
                return calendar.startOfDay(for: date)
            }
        }
        return nil
    }
}

extension ReviewSessionManager {
    /// Prof's first opening of the day: the day's page, with its briefing as
    /// the first message. No model turn before the learner writes.
    func startProf(briefing: Prof.Briefing) async {
        let page = Prof.sessionID(for: briefing.day)
        teachBackBriefings[page] = Prof.modelBriefing(briefing)
        await startSession(
            topic: Prof.title,
            mode: .assistant,
            fixedSessionID: page,
            scriptedOpening: Prof.message(briefing)
        )
    }

    /// Today's page open again: the model gets today's briefing, and the page
    /// gets it as a message once.
    func postProfBriefing(_ briefing: Prof.Briefing) async {
        let page = Prof.sessionID(for: briefing.day)
        guard sessionID == page else { return }
        teachBackBriefings[page] = Prof.modelBriefing(briefing)
        // The stored page too: the night's run posts there, and a Prof left
        // open since the night has not reloaded it.
        let posted = chatMessages.filter { $0.role == .assistant }.map(\.content)
            + ((try? await storage.loadReviewSessionExchanges(sessionID: page).map(\.question)) ?? [])
        guard !Prof.hasInteractiveBriefing(for: briefing.day, inAssistantMessages: posted),
              !isSearching, !isGenerating else { return }
        await openWithScriptedMessage(Prof.message(briefing))
    }
}

extension ReviewSessionManager {
    /// Keeps the newest sources in today's briefing current while its page is
    /// open: the briefing was posted in the morning, and the library grows all
    /// day. Only what is shown changes; the stored page stays as posted, and an
    /// earlier day's page keeps what was new then.
    func showNewestInProf(_ items: [ProfNewest.Item], now: Date = Date()) {
        guard sessionID == Prof.sessionID(for: now) else { return }
        for index in chatMessages.indices where chatMessages[index].role == .assistant {
            guard let updated = ProfNewest.refreshing(chatMessages[index].content, with: items, now: now) else { continue }
            if updated != chatMessages[index].content { chatMessages[index].content = updated }
            return
        }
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
        return messages.contains { $0.hasPrefix(heading) && !ProfNote.isUnreadable($0) }
    }

    /// The instruction for the night's note: the briefing with its ids, the
    /// opening of each source in it, and what to write.
    static func nightlyRequest(_ briefing: Briefing, excerpts: [String: String], calendar: Calendar = .current) -> String {
        var parts = [modelBriefing(briefing, toolHints: false, calendar: calendar)]
        var seen = Set<String>()
        let titled = (briefing.drafted + briefing.added + briefing.explain).filter { seen.insert($0.id).inserted }.compactMap { line -> String? in
            guard let text = excerpts[line.id]?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return nil }
            return "\u{201C}\(line.title)\u{201D} (source id \(line.id)), its opening:\n\(text.prefix(nightlyExcerptCharacters))"
        }
        if !titled.isEmpty {
            parts.append("The sources above, as they begin:\n\n" + titled.joined(separator: "\n\n"))
        }
        parts.append("""
        It is the middle of the night; the learner is asleep and will read this in the morning, under the briefing. Write your note for them: at most three things worth following up today, most important first, each in one or two sentences that say what it is and why now. Lead with how what came into the library bears on their Goals and this quarter's objectives, naming the Goal; then threads they left loose (a chat left on a question, a Board card due or handed back) and links between what they took in and what they already have. Propose; do not start anything. No heading, no preamble, no sign-off; plain sentences or a short list. Name a chat, a source or a concept card by its title, as the link that opens it: [Title](foreverlm://chat/CHAT_ID), [Title](foreverlm://source/SOURCE_ID), [Title](foreverlm://site/ANIMATION_ID), [Title](foreverlm://card/BOARD_CARD_ID).
        """)
        return parts.joined(separator: "\n\n")
    }

    /// What the night's note is written under. The id rule every chat carries
    /// has to be here too: the note is not a chat, and the briefing it reads
    /// is full of ids (one opened "Chat left open (F3DFECD0-…)", 2026-12-28).
    ///
    /// Not `sessionInstructions`: those tell Prof to look with its tools
    /// before it answers, and the note is one plain call that has none, so the
    /// model wrote the tool call out as its note
    /// ("get_review_session_transcript(chat_id=…)", 2026-12-30).
    static var nightlySystem: String {
        """
        You are Prof, this learner's own assistant inside ForeverLM. You write one short note that the learner reads in the morning. This is not a conversation, and you have no tools: everything you may use is in the message below, and nothing can be looked up. Never write a tool call, a command, code or JSON. Say only what the message below supports: of a chat you know its title and the question it ended on, of a source its title and the opening shown to you. When there is nothing worth following up, say so in one plain sentence.
        """ + "\n" + Prompts.hiddenIDs + (QuizStyle.promptBlock() ?? "")
    }

    /// The note with each id it printed all the same as a link to what the
    /// briefing listed under it, so it is stored as it should read everywhere.
    /// An id the briefing did not list is left for the display to look up.
    static func linkingIDs(in note: String, briefing: Briefing) -> String {
        var names: [String: ChatRecordName] = [:]
        var sourceTitles: [String: String] = [:]
        func add(_ lines: [Briefing.Line], _ kind: String?) {
            for line in lines {
                names[line.id.lowercased()] = kind.map { ChatRecordName(title: line.title, kind: $0, id: line.id) }
                    ?? ChatRecordName(title: line.title, destination: nil)
            }
        }
        add(briefing.goals, nil)
        add(briefing.explainers, "doc")
        add(briefing.board, "card")
        add(briefing.openChats, "chat")
        for lines in [briefing.explain, briefing.added, briefing.drafted] {
            add(lines, "source")
            for line in lines { sourceTitles[line.id] = line.title }
        }
        let cited = ChatSourceIDCitations.linking(note, titleByID: sourceTitles)
        guard ChatRecordIDLinks.ids(in: cited).allSatisfy({ names[$0.lowercased()] != nil }) else { return cited }
        return ChatRecordIDLinks.linking(cited) { names[$0.lowercased()] }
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

    /// The night's run: the day's page, started when the night is first,
    /// with the briefing when it is not there yet, then the note. Reads and
    /// writes the stored page, so it runs with no window open on Prof; an
    /// open Prof shows both when next opened.
    func runProfNightly(now: Date = Date()) async -> ProfNightlyOutcome {
        await loadReviewSessionLinks()
        guard reviewSessionLinks.contains(where: { Prof.isSessionID($0.id) }) else { return .notStarted }
        await splitProfThreadIntoDays(now: now)
        let page = Prof.sessionID(for: now)
        let posted: [String]
        do {
            if reviewSessionLinks.contains(where: { $0.id == page }) {
                posted = try await storage.loadReviewSessionExchanges(sessionID: page).map(\.question)
            } else {
                try await storage.createReviewSession(
                    id: page, topic: Prof.title, sourceIDs: [], startedAt: now, chatKind: .chat
                )
                await loadReviewSessionLinks()
                posted = []
            }
        } catch {
            return .failed
        }
        guard !Prof.hasNote(for: now, inAssistantMessages: posted) else { return .alreadyDone }

        // Cards first, so the morning's roundup can name them.
        let drafted = await profDraftNightlyCards(now: now)
        var briefing = await profBriefing(now: now)
        briefing.drafted = drafted
        do {
            if !Prof.hasBriefing(for: now, inAssistantMessages: posted) {
                _ = try await storage.addReviewPrompt(sessionID: page, question: Prof.message(briefing), sourceRefs: drafted.map(\.id))
            }
        } catch {
            return .failed
        }

        guard Preferences.value(Prefs.Memory.profNightly),
              await backgroundAIBudget.check(now: now).allowsBackgroundSpend,
              let config = KeychainService.resolveConfig(for: .profNightly) else { return .briefingOnly }
        let ids = Array(Set((briefing.explain + briefing.added + briefing.drafted).map(\.id)))
        let excerpts = await storage.loadSourceContents(for: ids)
        let request = Prof.nightlyRequest(briefing, excerpts: excerpts)
        let system = Prof.nightlySystem
        do {
            let note = try await AIUsageAttribution.$sessionID.withValue(page) {
                try await aiService.call(config: config, system: system, user: request, maxTokens: 900, allowsResponseCache: false)
            }
            let trimmed = ProfNote.withoutToolCalls(note)
            guard !trimmed.isEmpty else {
                logger.error("Prof's nightly note held no sentence to read; it was not posted")
                return .briefingOnly
            }
            let linked = Prof.linkingIDs(in: trimmed, briefing: briefing)
            _ = try await storage.addReviewPrompt(sessionID: page, question: Prof.noteMessage(linked, day: now), sourceRefs: ids)
            return .done
        } catch {
            return .briefingOnly
        }
    }
}

extension StudioViewModel {
    /// A source Prof would draft cards from, with the Goal it serves.
    struct ProfDraftCandidate: Sendable {
        let row: SourceCardRow
        let goal: String?
    }

    /// The sources that came in this week and have no cards yet, the ones
    /// serving a Goal first (the nearest deadline names it), then the newest:
    /// what the night drafts from, and what an outside assistant running
    /// Prof's morning on its own model is offered (`get_prof_morning`).
    func profDraftCandidates(now: Date, skippingFailed: Bool) async throws -> [ProfDraftCandidate] {
        let coverage = try await storage.sourceCardCoverage()
        var goalBySource: [String: String] = [:]
        for goal in profOpenGoals(now: now).reversed() {
            var ids = Set(goal.approvedSourceIDs)
            if let parent = goal.parentNotebookID, let scope = memoryCardScope(for: .notebook(parent)) {
                ids.formUnion(scope.sourceIDs)
            }
            for id in ids { goalBySource[id] = goal.title }
        }
        let since = Calendar.current.date(byAdding: .day, value: -Prof.addedWindowDays, to: now) ?? now
        let failed = skippingFailed ? Set(AutomaticCardDraftingFailures.recent(now: now).map(\.sourceID)) : []
        var candidates: [ProfDraftCandidate] = []
        for row in coverage.withoutCards where row.dateAdded >= since && !failed.contains(row.id) {
            guard let article = articlesById[row.id], !isSourceHidden(article), article.archivedAt == nil,
                  !CardDraftingCoordinator.shared.isDrafting(row.id) else { continue }
            if await CardDraftingService.shared.isDrafting(row.id) { continue }
            candidates.append(ProfDraftCandidate(row: row, goal: goalBySource[row.id]))
        }
        candidates.sort { lhs, rhs in
            if (lhs.goal != nil) != (rhs.goal != nil) { return lhs.goal != nil }
            return lhs.row.dateAdded > rhs.row.dateAdded
        }
        return candidates
    }

    /// The night's cards (product owner, 2026-12-06: "Prof drafts cards"):
    /// sources that came into the library in the last `Prof.addedWindowDays`
    /// with no card yet, those an open Goal draws on first (a Goal's approved
    /// sources and its Notebook's), then the newest. Each is drafted on its
    /// own with the Goal it serves as the cards' focus, on the learner's Card
    /// Drafting route, into To Check (`.automatic`: never kept unasked). At
    /// most `Prof.nightlyDraftSources`, within the day's background drafting
    /// limit, and nothing once the daily background AI cap says no. A source
    /// that could not be drafted waits a day, as background drafting's do
    /// (`AutomaticCardDraftingFailures`). Off with Settings › Learning ›
    /// Chat skills › "Prof drafts cards at night".
    func profDraftNightlyCards(now: Date = Date()) async -> [Prof.Briefing.Line] {
        guard Preferences.value(Prefs.Memory.profDraftsCards),
              let route = CardDraftingRoute.current(),
              await backgroundAISpendAllowed() else { return [] }
        let candidates: [ProfDraftCandidate]
        do {
            candidates = try await profDraftCandidates(now: now, skippingFailed: true)
        } catch {
            logger.error("Prof could not read the sources without cards: \(error.localizedDescription, privacy: .public)")
            return []
        }
        let limit = min(
            Prof.nightlyDraftSources,
            AutomaticCardDrafting.dailySourceLimit(newCardsPerDay: MemoryCardSettings.newCardsPerDay())
        )
        let spendAllowed: @Sendable () async -> Bool = { [weak self] in
            await self?.backgroundAISpendAllowed() ?? false
        }
        var lines: [Prof.Briefing.Line] = []
        for candidate in candidates.prefix(limit) {
            guard await spendAllowed() else { break }
            let row = candidate.row
            let goal = candidate.goal
            let request = CardDraftingRequest(
                notebookID: nil,
                sourceIDs: [row.id],
                count: .auto,
                focus: goal,
                trigger: .automatic
            )
            let result: CardDraftingResult
            do {
                result = try await AIUsageAttribution.$sessionID.withValue(Prof.sessionID(for: now)) {
                    try await CardDraftingService.shared.draft(request, storage: storage, route: route, gate: .background(spendAllowed))
                }
            } catch is CancellationError {
                break
            } catch {
                AutomaticCardDraftingFailures.record(sourceID: row.id, title: row.title, message: error.localizedDescription, now: now)
                logger.error("Prof could not draft cards for a source: \(error.localizedDescription, privacy: .public)")
                continue
            }
            for outcome in result.sources {
                if !outcome.added.isEmpty {
                    AutomaticCardDraftingFailures.clear(sourceID: outcome.sourceID)
                    lines.append(Prof.Briefing.Line(
                        id: outcome.sourceID,
                        title: outcome.title,
                        note: Prof.draftedNote(cards: outcome.added.count, goal: goal)
                    ))
                } else if !outcome.waitsForSpend {
                    AutomaticCardDraftingFailures.record(
                        sourceID: outcome.sourceID, title: outcome.title,
                        message: outcome.failure ?? "None of the cards drafted from it could be kept.", now: now
                    )
                }
            }
            for skip in result.skipped {
                AutomaticCardDraftingFailures.record(sourceID: skip.sourceID, title: skip.title, message: skip.reason, now: now)
            }
        }
        if !lines.isEmpty { await automaticDraftsDidChange() }
        return lines
    }
}

extension Prof {
    /// A drafted source's note in the roundup.
    static func draftedNote(cards: Int, goal: String?) -> String {
        let count = cards == 1 ? "1 card" : "\(cards) cards"
        guard let goal else { return count }
        return count + ", for your Goal \u{201C}" + goal + "\u{201D}"
    }
}
