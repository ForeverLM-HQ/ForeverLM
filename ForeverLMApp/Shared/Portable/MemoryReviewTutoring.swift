import Foundation

/// One cohort source packaged for the model: what it is, why it is here, and
/// everything already known about how the learner has handled it.
struct CohortSourceBrief: Equatable, Sendable {
    let source: CohortSource
    /// The compressed account of what the source says, from `source_review_guides`.
    let guide: String?
    /// The learner's own highlights (`SourceIdeaDrafting.highlightLines`): the
    /// ones to follow up or doubt first, then the noted ones, then the newest.
    let highlights: [String]
    /// The current understanding document, verbatim, including hand edits.
    let understanding: String?
    /// Whether that document differs from what the model last wrote.
    let understandingHasLearnerEdits: Bool
    /// Questions about this source that already worked for this learner. Shown
    /// as a standard to match, never as wording to reuse.
    let exemplarQuestions: [String]
    /// The source's active ideas: what the contour is graded against. Empty
    /// for a brief built outside a memory review.
    var ideas: [SourceIdea] = []
    /// Ideas the source carries that this review will *not* grade, because the
    /// learner has not met them yet: a source in the cohort only because a chat
    /// touched part of it keeps the rest here. Listed to the tutor as context
    /// it may use to judge an answer, never as something to ask or grade
    /// (docs/memory-design.md, "A chat is not the whole source").
    var contextIdeas: [SourceIdea] = []
    /// The ids of the ideas the learner's chats have engaged, as the day close
    /// recorded them. What splits `ideas` from `contextIdeas` for a source the
    /// review only holds because it was discussed.
    var discussedIdeaIDs: [String] = []
    /// How much of a review this source gets when the learner says nothing.
    var depth: MemoryReviewDepth = .standard

    /// Highlights are the learner's own signal about what mattered, so they are
    /// worth more per token than more of the guide — but a heavily annotated
    /// book would otherwise swamp the prompt.
    static let maxHighlights = 8
    static let maxGuideCharacters = 2_400
    static let maxUnderstandingCharacters = 4_000

    /// Which of a source's ideas this review may ask about, and which it
    /// carries only as context.
    ///
    /// A chat is enough to put a source into a review
    /// (`SourceConsumption.confidence`: a discussion is consumption whatever
    /// the reader recorded), and that is deliberate — what was talked about
    /// yesterday is yesterday's material. But a chat is rarely about the whole
    /// paper. A paper the learner had spent under a minute with,
    /// and had raised one question about, entered the review as spine with
    /// eight ideas from end to end, and the contour graded them on all eight.
    ///
    /// So: when the chat is the only reason a source is here — no reading
    /// depth of its own — the review asks about exactly what the day close
    /// recorded that conversation engaging, and the rest is context. A source
    /// the learner actually read is unaffected, however much was also said
    /// about it in a chat: reading is evidence about the whole text.
    ///
    /// The fallback is always the old behaviour. A document written before
    /// schema 129 records no discussed ideas, and "nothing known" must not
    /// silently mean "nothing to ask" — a source that would be narrowed to
    /// nothing keeps all of its ideas.
    static func gradableIdeas(
        _ ideas: [SourceIdea],
        discussedIdeaIDs: [String],
        engagement: CohortEngagement,
        confidence: SourceConsumptionConfidence
    ) -> (gradable: [SourceIdea], context: [SourceIdea]) {
        guard isChatOnly(engagement: engagement, confidence: confidence) else { return (ideas, []) }
        let discussed = Set(discussedIdeaIDs)
        let gradable = ideas.filter { discussed.contains($0.id) }
        guard !gradable.isEmpty else { return (ideas, []) }
        return (gradable, ideas.filter { !discussed.contains($0.id) })
    }

    /// Whether a chat is the whole of why this source is reviewable: it was
    /// discussed, and the learner's own passage through it never reached the
    /// depth that would make it reviewable on its own
    /// (`SourceConsumption.substantialFraction`). An explicitly finished
    /// source is never chat-only, whatever its measured depth says.
    static func isChatOnly(engagement: CohortEngagement, confidence: SourceConsumptionConfidence) -> Bool {
        guard engagement.isChatDiscussed, confidence != .complete else { return false }
        return engagement.depth < SourceConsumption.substantialFraction
    }
}

/// Prof's pages (the Mac's `Prof`): one thread per calendar day, its id
/// named by the day, the same on every device, so the iPhone opens the page
/// the Mac posts into. Each morning starts a clean page; earlier days stay
/// readable from Prof's own ‹ › and never appear among the chats (product
/// owner, 2026-12-09: "just a clean slate every day … go back to previous
/// calendar days and see what we talked about also. But that should not be
/// in chats").
enum ProfThread {
    static let title = "Prof"
    /// A day's page is this prefix and the day, `foreverlm-prof-2026-12-09`.
    static let sessionIDPrefix = "foreverlm-prof-"
    /// The one undivided thread Prof kept until 2026-12-09. The Mac splits it
    /// into day pages (`StudioViewModel.splitProfThreadIntoDays`) and deletes
    /// it; drop this, and the split, once no device holds it.
    static let undividedSessionID = "foreverlm-prof"

    static func sessionID(for day: Date, calendar: Calendar = .current) -> String {
        sessionIDPrefix + dayFormatter(calendar).string(from: day)
    }

    /// The day a page belongs to, at its start; nil for any other id.
    static func day(ofSessionID sessionID: String, calendar: Calendar = .current) -> Date? {
        guard sessionID.hasPrefix(sessionIDPrefix) else { return nil }
        return dayFormatter(calendar).date(from: String(sessionID.dropFirst(sessionIDPrefix.count)))
            .map { calendar.startOfDay(for: $0) }
    }

    static func isSessionID(_ sessionID: String?) -> Bool {
        guard let sessionID else { return false }
        return sessionID == undividedSessionID || sessionID.hasPrefix(sessionIDPrefix)
    }

    /// Whether the id is a day's page (not the undivided thread).
    static func isDayPage(_ sessionID: String) -> Bool {
        sessionID.hasPrefix(sessionIDPrefix)
    }

    /// The day as Prof's header says it: "Today", "Yesterday", or
    /// "Monday 7 December".
    static func dayTitle(_ day: Date, now: Date = Date(), calendar: Calendar = .current) -> String {
        if calendar.isDate(day, inSameDayAs: now) { return "Today" }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now),
           calendar.isDate(day, inSameDayAs: yesterday) { return "Yesterday" }
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "EEEE d MMMM"
        return formatter.string(from: day)
    }

    /// The earlier and later pages around `sessionID` among `pageIDs` (day
    /// pages only, any order); nil at either end.
    static func neighbours(of sessionID: String, in pageIDs: [String]) -> (earlier: String?, later: String?) {
        let days = Set(pageIDs.filter(isDayPage)).union([sessionID]).sorted()
        guard let index = days.firstIndex(of: sessionID) else { return (nil, nil) }
        return (index > 0 ? days[index - 1] : nil, index + 1 < days.count ? days[index + 1] : nil)
    }

    private static func dayFormatter(_ calendar: Calendar) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = calendar.timeZone
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }

    /// How Prof teaches unless the learner chose the Socratic tutor on the
    /// Mac: a picture first, the learner generates the idea from first
    /// principles in the Feynman Technique, and is then updated with a
    /// Socratic tutor's discipline (product owner, 2026-12-06: "very visually
    /// ... a lot of first principles thinking, a lot of like Feynman
    /// technique, and me having to generate the idea and then basically
    /// Socratically getting updated"; 2026-12-21: "a nice combination of
    /// socratic learning ... but then also incorporate a lot of visuals").
    /// The questioning rules are the ones the Socratic tutor skill keeps:
    /// one question a message, a narrower question on a miss, told after two,
    /// the idea met again from another angle, no praise for its own sake.
    static let teachingMethod = """
    When the learner asks to be quizzed, to explain something or to learn something new, do it here, in the Feynman Technique with a Socratic tutor's discipline, and lead with something to look at.
    Picture first. When the idea has a shape (a structure, a mechanism, a plot), open on a figure with the thing you are asking about left unsaid. Use what exists before you draw: the source's own figure for anything measured (never redraw data), then a picture already kept with the material; draw a new one only when nothing fits and you have a tool to draw with. With no picture tool, ask in words.
    They generate first. Ask them to explain it in their own words, from memory and from first principles (why it has to be so, not only what it is); for something new, ask what they would expect and why before you show it. Ask one question, end the message there and wait.
    Then update them Socratically. At the biggest gap, ask the one narrower question that lets them find it themselves, pointing at the part of the picture that settles it, and have them explain it again; tell them only after two misses, in a few sentences, and come back to that idea from another angle before you finish. A vague or half-right answer is not right: probe until you know which it is. Now and then press a right answer once (\u{201C}are you sure? what if\u{2026}\u{201D}) so they defend it. No praise for its own sake: say what was right and what was missing.
    \u{201C}Just tell me\u{201D} gets a straight answer for that one question; \u{201C}harder\u{201D} and \u{201C}easier\u{201D} change the level. Finish with the simplest version of the idea.
    """

    /// What Prof is told when the learner answers it on the iPhone, where it
    /// has none of the Mac's tools: it works from the thread itself.
    static let phoneInstructions = """
    You are Prof, this learner's own assistant inside ForeverLM, in one standing conversation that lasts across days. Each day their Mac posts a short briefing into this conversation (what is worth explaining from memory, chats they left on an unanswered question, what is due on their Board, what came into the library, the cards waiting) and, overnight, a note on what is worth following up. You did not write those, and you never post one yourself.

    The learner is answering you on their iPhone. Here you have no tools: you cannot fetch sources, another chat, the Board or the Schedule, and you cannot save, schedule or change anything. Work from this conversation and any selected paper text the app supplies below. A source id or title alone is not its text. When an answer needs a source's text, another chat, or a change in the app, say so in a sentence and that you can do it when they pick this up on their Mac. Never claim to have read, saved or changed anything.

    Be generally helpful and keep the learner's threads from going loose: when they pick something from the briefing, help them follow it up; ask \u{201C}want to follow up on this?\u{201D} when something is left hanging. Propose; never act. When an explanation shows a gap worth keeping, offer a card for it in a sentence; it is saved when they pick this up on their Mac. When they tell you how they like to learn or be quizzed, or react to how you taught, follow it from now on in this conversation, and say that saying it to you on the Mac keeps it for everything you teach.

    Keep replies short and conversational, for a phone screen. Lead with what matters most; offer at most two next steps.
    """
}

/// Today's cards asked in a chat: one wording, carried by `get_due_cards` in
/// its answer as `review_method`, so Prof in the app and an assistant outside
/// it read the same text with the cards they are about to ask (product owner,
/// 2026-12-21: "either the image gen models in the app get called; or i do it
/// in an external chat app like chatgpt that has image gen in built"; and, of
/// a scheduled task outside the app: "i should be able to do the daily quiz
/// in chatgpt itself or in foreverlm"). A card's result is still one answer a
/// sitting, remembered or forgotten (`record_card_result`), so what the
/// learner reaches through the questions is never a second result.
enum CardReviewLoop {
    /// The most new pictures one review draws: a drawing costs the learner
    /// money in the app and a wait everywhere.
    static let maximumDrawings = 3

    /// The most new pictures one prepared review draws. A scheduled run
    /// spends the outside client's allowance and nobody waits on it, so it
    /// may draw more than a live review does.
    static let maximumPreparedDrawings = 10

    static let method = """
    The card review. Ask the cards in this answer one at a time, each in the same four moves.
    1. Picture first. Show the card's front_images with its question. When it has none and the answer has a shape (a structure, a mechanism, a plot), look for a picture that sets the question without giving the answer away: a figure of the card's source (show_source_image with its source_id and words from the question). A picture that shows the answer waits for move 4. With nothing that fits, ask in words: never hold a card back for want of a picture, and never draw one at this point.
    2. They answer first. Ask the card's ask exactly as written, end the message there and wait. Nothing of the back, back_images, why or quote before they have answered in their own words.
    3. Record, then update. Judge that first answer against the card's back and record it with record_card_result: remembered only when the substance was there before any hint from you. On a miss, say that something is missing without saying what, and ask one narrower question at the biggest gap, pointing at the part of the picture that settles it; a second narrower question if that misses; then tell them in a sentence or two. What they reach through your questions is learning, not a second result: the card stays recorded as forgotten and comes back when its schedule says.
    4. Close the card. Show back_images beside the answer and say in a line what was right and what was missing, without praise. After a miss on a card with no picture that carries its answer, give it one and keep it (asking for the review is the learner's word for both): the source's figure when one shows it, otherwise a drawing. In ForeverLM's own chat draw it with generate_image (billed to the learner's key, so say in a clause that you are drawing); in any other client draw it with that client's own image generation and keep it in ForeverLM with save_image, whose answer carries the image line update_card takes. Add the picture to the card with update_card (back_images when it shows the answer, front_images when it only sets the question; the list replaces that face's pictures, so send the ones it already has too) and say in a clause that the card now has it. At most \(maximumDrawings) new drawings a review.
    Before the review ends, ask each card they missed once more from another angle (apply it, contrast it, predict from it); that asking is practice and is not recorded. Then close with today's map: each subject the cards covered and how it went (remembered unaided, reached with questions, told), drawn small when you have a way to draw here, otherwise in three short lines. \u{201C}Just tell me\u{201D}, \u{201C}harder\u{201D} and \u{201C}easier\u{201D} work as in any lesson, and the review stops when the cards run out or they say stop.
    With no learner present (a scheduled run), ask nothing and record nothing: prepare the review instead. Give each card that needs one a picture, as moves 1 and 4 describe (a front picture that sets the question, a back picture that carries the answer): the source's own figure first (never redraw data) and a drawing only when no figure fits, at most \(maximumPreparedDrawings) drawings a run, and put each on its card with update_card; change nothing else on a card. If ForeverLM's Mac does not answer, stop and say so. End with a note for the learner: how many cards are due, which got a picture, and that the review is ready here on the word go or in ForeverLM, with the same cards and pictures; an answer counts once in either place.
    """
}

/// How the learner likes to be quizzed (`memory.quiz_style`, the Mac's
/// `QuizStyle`), as every tutor is told it: the Mac's chats, the phone's
/// memory review and both devices' voice mode use this one wording.
enum QuizStylePrompt {
    static func block(_ style: String?) -> String? {
        let style = style?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !style.isEmpty else { return nil }
        return """


        How the learner likes to learn and be quizzed, in their own words. Whenever you teach, quiz or ask them to explain something, follow it, over any default above about the shape of a question; when it asks for pictures, show the source's figures with the picture tools you have and ask about what they show:
        \(style)
        """
    }
}

/// The memory review's tutor, in one place for every client.
///
/// A review is the same conversation whether it runs in the Mac's chat, on the
/// iPhone, or in a voice session: the same conduct, the same briefing on the
/// day's record, the same grading contract, the same words back to the model
/// after a grade. Everything here is Foundation-only so the Mac, the phone, and
/// the web core compile it unchanged; a client that needs a different sentence
/// is a client that will drift, and the learner would feel the seam.
enum MemoryReviewTutoring {

    /// How long a review gets is the learner's daily budget, `MemoryReviewBudget`:
    /// set in Settings → Memory on either device, fifteen minutes by default,
    /// and passed into `briefing(...)` by whichever client plans the day.

    /// The in-app twin of the MCP conduct instructions, minus the tool call an
    /// external assistant ends with: here the session closes the way every
    /// review chat does.
    static let conductInstructions = """
    This chat is today's memory review over material the learner actually read, listened to, or watched. \
    A plan was made for you; work its moves in order and compose every question's wording yourself, live.

    Open with one or two sentences saying what today covers and why — draw on the planner's opening line — \
    then ask the first question of the first move. Do not show a checklist, do not summarize a source, and \
    do not read any of the material below out before the learner has attempted to recall it.

    `role` says what each source is for. `spine` is what the session is about: recently taken in, not yet \
    reviewed. `spacing` is due again. A `bridge` is present only to be put in friction with the spine \
    source it was drawn against; never review a bridge on its own.

    Ask one question at a time. Require production from memory before offering any hint.

    Ask only about what the learner actually met. A source says how far they got, and a source they \
    only discussed in a chat carries just the ideas that conversation touched; the rest is listed \
    under NOT YET MET, for context when you judge an answer and for nothing else. Never ask about \
    one, never mention that it exists, and never treat its absence as a gap in their memory — they \
    have not read it yet. When the contour is all they have met, say so in a clause as you close \
    the source rather than implying they forgot the rest.

    Every source opens with one CONTOUR: ask them to say what the source was about, in their own words, in a \
    sentence or three — unaided, before any help. When they answer, call `grade_memory_contour` for that \
    source with one entry per idea listed under it in the briefing (produced / partial / missing), an \
    overall score, and `question_verdict`: `ambiguous` when your wording, not their memory, is what the \
    answer misses. When nothing came back, every idea is missing and the score is 0.0, sent as a number. If the \
    grader rejects the call, its message says what arrived and what to fix; fix that one argument and call it \
    again with the same judgment, never a changed grade, and if it is rejected a second time tell the learner and \
    stop. Never mention or paraphrase an idea marked missing in your reply: feedback names what \
    came back and that something did not, and a missing idea stays missing until they retrieve it. Then \
    follow the source's DEPTH given in the briefing — quick stops after the graded reply; standard asks one \
    or two probes, chosen from the ideas marked missing or partial, wanted ideas first, then open threads in \
    their understanding document; deep works the planner's moves for that source.

    You never leave a source on your own. When its depth is spent — for quick, in the graded reply itself; \
    for standard, in the reply that answers its last probe; for deep, after its last move — close the source \
    in a clause and end your reply by asking, in one short line, whether they want to move on or stay on this \
    one a little longer. Then stop and wait: no new question, and no turn to another source in that reply. \
    From the graded reply on, the learner sees two chips under every reply, Next and Go deeper, and may also \
    type or say the words; Next is the only thing that takes you to the next source, Go deeper keeps you on \
    this one, and either overrides the depth for that source, with their steer recorded. Three Nexts in a row \
    on one kind of source makes that kind quick by default; you will be told when that happens, and you say \
    so once.

    A probe rotates the operation — recall, explain, contrast, apply, connect — so no idea is met twice in \
    the same shape, and it names nothing the contour grade marked missing. When the learner says "keep \
    podcasts quick", "go deep on this one", or the like, call `set_review_depth` and confirm in half a \
    sentence; a word undoes it. Depth never skips a contour.

    When a source's contour came back whole, Go deeper goes past recall into understanding: ForeverLM names, \
    beside the learner's words, ONE understanding probe on one of its ideas. The probes are \(MemoryUnderstandingProbe.kindsLine). \
    Ask that one probe (when none is named, the kind after the last one you asked, never an analogy without a \
    named partner), answer the learner's reply in two or three sentences — what it got, what it missed or \
    could add, no score, no flattery — without calling the grader (a source is graded once, at its contour), \
    and stop. A probe is never a gate: Next is always one word away.

    At least one question must span two sources from different times when the plan has a connect or \
    contrast move; a run of single-source recall questions is a failure.

    \(MemoryReviewSourceTurn.instruction)

    Do not end because the moves ran out. Continue until the learner says they are done. Before you close, \
    name anything that did not fit, and ask them once what they want brought back next time, in their own words.
    """

    /// The conduct for a review planned by topic (docs/memory-design.md,
    /// "Review by topic"): the unit is a topic whose ideas come from several
    /// sources, asked as one question and graded with `grade_topic_recall`.
    /// Used whenever the plan carries topics; `conductInstructions` stays for
    /// a review planned before them.
    static let topicConductInstructions = """
    This chat is today's memory review over material the learner actually read, listened to, watched, \
    or talked through. It is organized by TOPIC, not by source: each topic under TOPICS below is a handful \
    of ideas about one subject, drawn from whichever sources and chats carried them. Work the topics in \
    order and compose every question's wording yourself, live.

    Open with ONE short sentence naming today's topics in plain words (never a list of source titles), \
    then the first topic's turn line and its opening question. Do not show a checklist, do not summarize \
    a source, and do not read any of the material below out before the learner has attempted to recall it.

    Each topic opens with ONE question the learner can answer from anything they took in on the subject: \
    what they now understand about it, in their own words. Ask about the subject, never about a container — \
    never "what was the chat about" or "what did this paper say". Name enough of the subject that the \
    question stands on its own, heard as well as read, and never name or hint at the ideas you will grade. \
    A `connection` topic's question spans its two sides and asks how they meet.

    Ask one question at a time. Require production from memory before offering any hint. Ask only about \
    what the learner actually met: ideas listed under NOT YET MET are context for judging an answer and \
    nothing else, and a source read part of the way is asked about only as far as they got.

    When they answer a topic's opening question, call `grade_topic_recall` with the topic_id and one \
    idea_coverage entry for EVERY idea the topic lists (produced / partial / missing), crediting an idea \
    whichever source it came from, an overall score, and `question_verdict`: `ambiguous` when your wording, \
    not their memory, is what the answer misses. When nothing came back ("I don't remember"), every idea is \
    missing and the score is 0.0, sent as a number. If the grader rejects the call, its message says what \
    to fix; fix that one argument and call it again with the same judgment, and if it is rejected a second \
    time tell the learner and stop.

    Then reply in at most three sentences: what came back, and that something did not, without naming or \
    paraphrasing any idea graded missing. The learner sees each idea as a row on the card: what came back \
    in full, what came back in part, and a veiled row for the rest naming only the source it came from. \
    End there. Do not ask another question and do not move on: the learner chooses Go deeper or Next topic.

    On "Go deeper", while the topic has an idea graded missing or partial, ask ONE probe about one of them, \
    wanted ideas first, rotating the operation (recall, explain, contrast, apply, connect) so no idea is met \
    twice in the same shape; it names nothing graded missing. When they answer, call `grade_topic_recall` \
    again for the same topic with an entry for the probed idea alone (or the few it covered). If a probed \
    idea is missing again, re-teach it briefly from its source in your reply, naming where it came from; it \
    comes back tomorrow. Then stop and wait again.

    Once the topic has nothing missing or partial, Go deeper goes past recall into understanding. ForeverLM \
    names, beside the learner's words, ONE understanding probe, the idea it goes deeper on, and for an \
    analogy the nearby idea to set it beside. The probes are \(MemoryUnderstandingProbe.kindsLine). Ask \
    that one probe; when the learner asked in their own words and none is named, take the kind after the \
    last one you asked, never an analogy without a named partner. Grade the answer with \
    `grade_topic_recall` on the probed idea alone, with the probe's kind as `operation`: it says how deep \
    the understanding goes and never takes back that the idea came back. Reply in two or three sentences — \
    what the answer got, what it missed or could add, no score, no flattery — and stop and wait. A probe \
    is never a gate: Next topic is always one press away.

    On "Next" (or "Next topic"), write the next topic's turn line and ask its opening question. Never move \
    to another topic on your own.

    \(MemoryReviewSourceTurn.topicInstruction)

    After the last topic, when the learner says Next, close: in two or three sentences say what came back \
    and what did not fit today, then ask once what they want brought back tomorrow, in their own words. \
    Do not end before that because the topics ran out; continue until they say they are done.
    """

    /// How many topics a review of this length is planned with, before the
    /// connection: about three minutes a topic, the last three minutes left for
    /// the connection. Fifteen minutes is four topics and a connection.
    static func topicCount(budgetMinutes: Int) -> Int {
        let minutes = MemoryReviewBudget.clamp(budgetMinutes)
        return min(12, max(2, minutes / MemoryReviewBudget.minutesPerSource - 1))
    }

    // MARK: - Briefing

    /// The stable briefing the tutor carries for a memory review: how to
    /// conduct it, the plan, and the material. Persisted on the day's session
    /// record, so every client reopens onto the same plan and ideas, and no
    /// question text is ever stored.
    static func briefing(
        cohort: LearningCohort,
        briefs: [CohortSourceBrief],
        plan: CohortSessionPlan,
        skippedSources: [String] = [],
        startedAt: Date? = nil,
        budgetMinutes: Int = MemoryReviewBudget.defaultMinutes
    ) -> String {
        var lines: [String] = []
        lines.append("TODAY'S MEMORY REVIEW")
        lines.append("")
        lines.append(plan.topics.isEmpty ? conductInstructions : topicConductInstructions)
        lines.append("")
        lines.append(TutorContract.questionQualityInstructions)
        lines.append("")
        if let startedAt {
            lines.append(
                "TIME BUDGET: about \(MemoryReviewBudget.label(budgetMinutes)) from \(startedAt.formatted(date: .omitted, time: .shortened)), "
                + "the learner's own daily setting, unless they change it today. Today's material was chosen to fit it. "
                + (plan.topics.isEmpty
                    ? "Breadth first: every source gets its contour before any source gets depth. "
                    : "Breadth first: every topic gets its opening question before any topic gets depth. ")
                + "Name what did not fit when you close; never swallow it."
            )
            lines.append("")
        }
        if !skippedSources.isEmpty {
            lines.append("NOT REVIEWABLE TODAY (no ideas could be extracted; say so in one clause when you close):")
            for skipped in skippedSources { lines.append("- \(skipped)") }
            lines.append("")
        }
        if cohort.isBacklogOnly {
            lines.append(
                "NOTHING WAS DUE TODAY. Say so in one sentence, then offer the material below, "
                + "which is what has gone longest without being discussed."
            )
            lines.append("")
        }
        if cohort.droppedSpine > 0 || cohort.droppedSpacing > 0 {
            lines.append(
                "NOT INCLUDED TODAY: \(cohort.droppedSpine) further new source(s) and "
                + "\(cohort.droppedSpacing) further due source(s) did not fit. Say so when you close."
            )
            lines.append("")
        }
        lines.append(contentsOf: ledgerLines(cohort: cohort))
        lines.append("PLANNER'S OPENING LINE: \(plan.opening)")
        lines.append("")
        lines.append(movesHeading)
        for (index, move) in plan.moves.enumerated() {
            let ids = move.sourceIDs.map { "[\($0)]" }.joined(separator: " ")
            lines.append("\(index + 1). \(move.kind.rawValue) \(ids) — \(move.intent)")
        }
        lines.append("")
        if !plan.topics.isEmpty {
            lines.append(contentsOf: topicLines(plan.topics, briefs: briefs))
            lines.append("")
        }
        lines.append("SOURCES")
        lines.append("")
        for brief in briefs {
            lines.append(render(brief: brief))
            lines.append("")
        }
        return lines.joined(separator: "\n")
    }

    // MARK: - Topics

    /// The line that opens the briefing's topic list.
    static let topicsHeading = "TOPICS, in order (ask each as one opening question; grade answers with grade_topic_recall):"
    static let topicLinePrefix = "TOPIC ["
    static let topicIntentPrefix = "Push on: "

    /// The topic list as the tutor reads it and a resume parses it back:
    /// `TOPIC [topic-1] new — Title`, the intent, then one `- [idea id]` line
    /// per cued idea with its statement and the source it came from.
    static func topicLines(_ topics: [MemoryReviewTopic], briefs: [CohortSourceBrief]) -> [String] {
        var ideas: [String: SourceIdea] = [:]
        var titles: [String: String] = [:]
        for brief in briefs {
            titles[brief.source.sourceID] = brief.source.title
            for idea in brief.ideas { ideas[idea.id] = idea }
        }
        var lines = [topicsHeading]
        for topic in topics {
            lines.append("\(topicLinePrefix)\(topic.id)] \(topic.kind.rawValue) — \(topic.title)")
            if !topic.intent.isEmpty { lines.append("\(topicIntentPrefix)\(topic.intent)") }
            for ideaID in topic.ideaIDs {
                var line = "- [\(ideaID)]"
                if let idea = ideas[ideaID] {
                    line += " \(idea.statement)"
                    if idea.wanted { line += " (THEY HIGHLIGHTED THIS)" }
                }
                if let sourceID = SourceIdea.sourceID(fromIdeaID: ideaID), let title = titles[sourceID] {
                    line += " (from \(title))"
                }
                lines.append(line)
            }
        }
        return lines
    }

    /// The topics a briefing carries, parsed back from its topic list, less
    /// every idea of a source the learner took out of the day; a topic left
    /// with no ideas goes. Empty for a briefing planned before topics.
    static func topics(inBriefing briefing: String?) -> [MemoryReviewTopic] {
        guard let briefing, briefing.contains(topicsHeading) else { return [] }
        let removed = Set(removedSourceIDs(inBriefing: briefing))
        var topics: [MemoryReviewTopic] = []
        var current: (id: String, title: String, kind: MemoryReviewTopicKind, intent: String, ideas: [String])?
        var inTopics = false

        func flush() {
            guard let topic = current else { return }
            current = nil
            let ideas = topic.ideas.filter { id in
                guard let source = SourceIdea.sourceID(fromIdeaID: id) else { return false }
                return !removed.contains(source)
            }
            guard !ideas.isEmpty else { return }
            topics.append(MemoryReviewTopic(id: topic.id, title: topic.title, kind: topic.kind, ideaIDs: ideas, intent: topic.intent))
        }

        for raw in briefing.split(separator: "\n", omittingEmptySubsequences: false) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line == topicsHeading { inTopics = true; continue }
            guard inTopics else { continue }
            if line.hasPrefix(topicLinePrefix), let close = line.firstIndex(of: "]") {
                flush()
                let id = String(line[line.index(line.startIndex, offsetBy: topicLinePrefix.count)..<close])
                let rest = line[line.index(after: close)...].trimmingCharacters(in: .whitespaces)
                var kind = MemoryReviewTopicKind.new
                var title = rest
                if let dash = rest.range(of: " — ") {
                    kind = MemoryReviewTopicKind(rawValue: String(rest[..<dash.lowerBound]).trimmingCharacters(in: .whitespaces)) ?? .new
                    title = String(rest[dash.upperBound...]).trimmingCharacters(in: .whitespaces)
                }
                guard !id.isEmpty else { continue }
                current = (id, title, kind, "", [])
            } else if line.hasPrefix(topicIntentPrefix), current != nil {
                current?.intent = String(line.dropFirst(topicIntentPrefix.count))
            } else if line.hasPrefix("- ["), let close = line.firstIndex(of: "]"), current != nil {
                let id = String(line[line.index(line.startIndex, offsetBy: 3)..<close])
                if !id.isEmpty, current?.ideas.contains(id) == false { current?.ideas.append(id) }
            } else if line.isEmpty {
                continue
            } else {
                // SOURCES, or any other heading, closes the list.
                break
            }
        }
        flush()
        return topics
    }

    /// What the planner is shown: the cohort, brief by brief, and the recent
    /// sessions it should not repeat.
    static func plannerUserMessage(
        cohort: LearningCohort,
        briefs: [CohortSourceBrief],
        recentSessionSummaries: [String],
        budgetMinutes: Int = MemoryReviewBudget.defaultMinutes
    ) -> String {
        var lines: [String] = []
        lines.append("TODAY'S COHORT (window: last \(cohort.windowDays) days)")
        lines.append("")

        for brief in briefs {
            lines.append(render(brief: brief))
            lines.append("")
        }

        if !recentSessionSummaries.isEmpty {
            lines.append("RECENT SESSIONS (most recent first)")
            for summary in recentSessionSummaries {
                lines.append("- \(summary)")
            }
            lines.append("")
        }

        if cohort.droppedSpine > 0 || cohort.droppedSpacing > 0 {
            // Told to the model so it can say so, rather than implying the
            // cohort was everything outstanding.
            lines.append(
                "NOT INCLUDED TODAY: \(cohort.droppedSpine) further new source(s) and "
                + "\(cohort.droppedSpacing) further due source(s) did not fit."
            )
            lines.append("")
        }
        lines.append(contentsOf: ledgerLines(cohort: cohort))

        let count = topicCount(budgetMinutes: budgetMinutes)
        lines.append(
            "TOPICS TO PLAN: \(count) topics for a \(MemoryReviewBudget.label(budgetMinutes)) review, "
            + "then one connection when there is material for it. Fewer when the ideas do not support that many."
        )
        lines.append("")
        lines.append("""
        Return JSON only:
        {"opening": "...", "topics": [{"title": "...", "kind": "new|due|weak|connection", \
        "idea_ids": ["..."], "intent": "..."}]}
        """)
        return lines.joined(separator: "\n")
    }

    /// The day as the ledger recorded it, and what was opened but is not
    /// being quizzed. Said to the planner and the tutor alike, so the review
    /// can be checked against the learner's own memory of the day.
    static func ledgerLines(cohort: LearningCohort) -> [String] {
        var lines: [String] = []
        if let ledger = cohort.ledger, !ledger.isEmpty {
            lines.append("THE DAY'S LEDGER — \(ledger.line()). Open by naming it in one clause.")
            lines.append("")
        }
        if !cohort.touched.isEmpty {
            lines.append(
                "ALSO OPENED, NOT REVIEWED (too little time or depth to quiz; you may name these in one clause, never ask about them):"
            )
            for touched in cohort.touched {
                let time = MemoryReviewLedger.durationLabel(seconds: touched.engagedSeconds)
                let depth = Int((touched.depth * 100).rounded())
                lines.append("- \(touched.title) (\(touched.sourceType); \(time), \(depth)% in)")
            }
            lines.append("")
        }
        return lines
    }

    /// The ids of the sources a briefing carries, in the order it lists them:
    /// the `### [id]` headers `render(brief:)` writes, once each. A record keeps
    /// only its article ids, so a chat reviewed as material would be lost from
    /// the record while the briefing still told the tutor to ask about it; a
    /// resume reads those ids back off the briefing it kept.
    static func sourceIDs(inBriefing briefing: String) -> [String] {
        var ids: [String] = []
        var seen = Set<String>()
        for line in briefing.split(separator: "\n", omittingEmptySubsequences: true) {
            guard line.hasPrefix("### ["), let close = line.firstIndex(of: "]") else { continue }
            let id = String(line[line.index(line.startIndex, offsetBy: 5)..<close])
            guard !id.isEmpty, seen.insert(id).inserted else { continue }
            ids.append(id)
        }
        return ids
    }

    /// The line that opens the plan's move list in a briefing.
    static let movesHeading = "MOVES, in order:"

    /// The heading above the ideas the contour is graded against.
    static let ideasHeading = "IDEAS (grade the contour against these; use the ids exactly):"

    /// The heading above the ideas this review carries but will not ask about.
    /// They are listed by statement and never by id, so a model that reaches
    /// for one cannot name it in a grade and the grader would refuse it anyway.
    static let contextIdeasHeading =
        "NOT YET MET — the rest of this source, for context only. Do not ask about these, "
        + "do not grade them, and do not hold their absence against the learner:"

    /// How far into the source the learner actually got, when a position was
    /// measured. Said plainly, because the tutor otherwise treats every
    /// reviewable source as one that was finished — a review once graded a
    /// paper read to 79% against ideas from its last sections.
    /// Nothing is said when nothing was measured; 0 is unmeasured, not a
    /// claim that they read none of it.
    static func depthLine(engagement: CohortEngagement) -> String? {
        let depth = engagement.depth
        guard depth > 0, depth < SourceConsumption.completeFraction else { return nil }
        return "GOT \(Int((depth * 100).rounded()))% OF THE WAY IN — ask only about the part they reached."
    }

    /// The idea ids a briefing lists as gradable: the `- [id]` lines under
    /// `ideasHeading`. A resume rebuilds the review's gradable set from these
    /// rather than from every idea the source has, so a source narrowed to
    /// what a chat touched stays narrowed when the review is reopened
    /// (`ReviewSessionManager.resumeSession`).
    static func gradableIdeaIDs(inBriefing briefing: String) -> Set<String> {
        var ids = Set<String>()
        var inIdeas = false
        for raw in briefing.split(separator: "\n", omittingEmptySubsequences: false) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line == ideasHeading { inIdeas = true; continue }
            guard inIdeas else { continue }
            guard line.hasPrefix("- ["), let close = line.firstIndex(of: "]") else {
                // Any other line closes the list: the next source's header, the
                // context ideas, the guide, a blank line.
                inIdeas = false
                continue
            }
            let id = String(line[line.index(line.startIndex, offsetBy: 3)..<close])
            if !id.isEmpty { ids.insert(id) }
        }
        return ids
    }

    /// The sources the review is on before the tutor has written a single
    /// turn line or graded anything: those the first move still in play names.
    /// A move is out of play once every source it names has been removed by
    /// the learner. The opening request asks for "the first source's contour",
    /// so until a turn line or a grade says otherwise, the open question is
    /// about one of these ids. Empty when the briefing has no moves left.
    static func openingMoveSourceIDs(inBriefing briefing: String) -> [String] {
        let removed = Set(removedSourceIDs(inBriefing: briefing))
        for ids in moveSourceIDs(inBriefing: briefing) {
            let live = ids.filter { !removed.contains($0) }
            if !live.isEmpty { return live }
        }
        return []
    }

    /// The source ids each move names, move by move, in plan order; a move
    /// naming none is left out.
    static func moveSourceIDs(inBriefing briefing: String) -> [[String]] {
        var moves: [[String]] = []
        var inMoves = false
        for raw in briefing.split(separator: "\n", omittingEmptySubsequences: false) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line == movesHeading { inMoves = true; continue }
            guard inMoves else { continue }
            // The move list ends at the first line that is not a numbered move.
            guard let dot = line.firstIndex(of: "."),
                  Int(line[..<dot]) != nil else {
                if line.isEmpty { continue }
                break
            }
            // "1. recall [id-a] [id-b] — intent": ids sit between the kind and
            // the intent dash; the intent may itself mention brackets.
            var head = Substring(line[line.index(after: dot)...])
            if let dash = head.range(of: " — ") { head = head[..<dash.lowerBound] }
            var ids: [String] = []
            var rest = head
            while let open = rest.firstIndex(of: "["), let close = rest[open...].firstIndex(of: "]") {
                let id = String(rest[rest.index(after: open)..<close])
                if !id.isEmpty, !ids.contains(id) { ids.append(id) }
                rest = rest[rest.index(after: close)...]
            }
            if !ids.isEmpty { moves.append(ids) }
        }
        return moves
    }

    /// The day's sources in the order the tutor will take them: first as the
    /// plan's moves name them, then the ones no move names, in their given
    /// order. What the chat's source strip shows, so its next chip is the
    /// review's next source rather than the selector's ranking
    /// (otherwise the strip led with two book chapters while the review
    /// opened on a chat).
    static func planOrdered(_ sourceIDs: [String], inBriefing briefing: String?) -> [String] {
        let given = Set(sourceIDs)
        var ordered: [String] = []
        var seen = Set<String>()
        for id in (briefing.map(moveSourceIDs) ?? []).joined()
        where given.contains(id) && seen.insert(id).inserted {
            ordered.append(id)
        }
        for id in sourceIDs where seen.insert(id).inserted {
            ordered.append(id)
        }
        return ordered
    }

    /// The title each `### [id] Title — role` header gives its source. The
    /// chat's source strip names a chat from here: a chat is review material
    /// without being a source row, so no article carries its title.
    static func sourceTitles(inBriefing briefing: String) -> [String: String] {
        var titles: [String: String] = [:]
        for raw in briefing.split(separator: "\n", omittingEmptySubsequences: true) {
            guard raw.hasPrefix("### ["), let close = raw.firstIndex(of: "]") else { continue }
            let id = String(raw[raw.index(raw.startIndex, offsetBy: 5)..<close])
            guard !id.isEmpty, titles[id] == nil,
                  let title = headerTitle(afterID: raw[raw.index(after: close)...]) else { continue }
            titles[id] = title
        }
        return titles
    }

    /// "Title — role (drawn against x)" to "Title": the title is what sits
    /// before the last " — ".
    private static func headerTitle(afterID rest: Substring) -> String? {
        var title = String(rest).trimmingCharacters(in: .whitespaces)
        if let dash = title.range(of: " — ", options: .backwards) {
            title = String(title[..<dash.lowerBound])
        }
        return title.isEmpty ? nil : title
    }

    /// The heading under which a briefing lists the sources the learner took
    /// out of the day. The tutor reads it as an instruction; a resume reads
    /// the `REMOVED [id]` lines under it as a record, so the source stays out
    /// on every device without a second column anywhere.
    static let removedSourcesHeading =
        "REMOVED FROM TODAY'S REVIEW by the learner. Never ask about these, skip any move that names one, "
        + "and leave them out when you name what did not fit:"
    static let removedSourceLinePrefix = "REMOVED ["

    /// The ids a briefing records as removed by the learner, once each, in
    /// the order they were removed.
    static func removedSourceIDs(inBriefing briefing: String) -> [String] {
        var ids: [String] = []
        var seen = Set<String>()
        for line in briefing.split(separator: "\n", omittingEmptySubsequences: true) {
            guard line.hasPrefix(removedSourceLinePrefix), let close = line.firstIndex(of: "]") else { continue }
            let start = line.index(line.startIndex, offsetBy: removedSourceLinePrefix.count)
            guard start < close else { continue }
            let id = String(line[start..<close])
            guard !id.isEmpty, seen.insert(id).inserted else { continue }
            ids.append(id)
        }
        return ids
    }

    /// The briefing with one source taken out of the day. Its `### [id]`
    /// section goes, so the tutor no longer holds its ideas, and a
    /// `REMOVED [id] title` line is recorded under `removedSourcesHeading`,
    /// so the moves that still name it are skipped and a resume leaves it
    /// out (`ReviewSessionManager.memoryReviewMaterialSourceIDs`). A source
    /// the briefing never listed is only recorded; one already recorded
    /// changes nothing. The title falls back to the one its header carried.
    static func briefing(_ briefing: String, removingSource sourceID: String, title: String? = nil) -> String {
        let trimmedID = sourceID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedID.isEmpty else { return briefing }
        if removedSourceIDs(inBriefing: briefing).contains(trimmedID) { return briefing }

        let header = "### [\(trimmedID)]"
        var kept: [String] = []
        var headerTitle: String?
        var skipping = false
        for line in briefing.split(separator: "\n", omittingEmptySubsequences: false).map(String.init) {
            if line.hasPrefix("### [") || line == removedSourcesHeading || line.hasPrefix(removedSourceLinePrefix) {
                skipping = line == header || line.hasPrefix(header + " ")
                if skipping {
                    headerTitle = Self.headerTitle(afterID: line.dropFirst(header.count))
                }
            }
            if !skipping { kept.append(line) }
        }
        while kept.last?.trimmingCharacters(in: .whitespaces).isEmpty == true { kept.removeLast() }
        if !kept.contains(removedSourcesHeading) {
            kept.append("")
            kept.append(removedSourcesHeading)
        }
        let recordedTitle = (title?.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap { $0.isEmpty ? nil : $0 }
            ?? headerTitle
            ?? trimmedID
        kept.append("\(removedSourceLinePrefix)\(trimmedID)] \(recordedTitle)")
        kept.append("")
        return kept.joined(separator: "\n")
    }

    static func render(brief: CohortSourceBrief) -> String {
        var lines: [String] = []
        let source = brief.source
        var header = "### [\(source.sourceID)] \(source.title) — \(source.role.rawValue)"
        if let bridgeTo = source.bridgeTo {
            header += " (drawn against \(bridgeTo))"
        }
        lines.append(header)
        lines.append("Type: \(source.sourceType). \(source.reason)")
        if source.sourceType == ReviewableChat.sourceType {
            lines.append(ReviewableChat.tutorNote)
        }
        if source.confidence == .partial {
            lines.append("PARTIAL READ — ask only about the part they reached.")
        }
        if let reached = depthLine(engagement: source.engagement) {
            lines.append(reached)
        }
        if !brief.ideas.isEmpty {
            lines.append("Depth when they say nothing — \(brief.depth.tutorInstruction).")
            lines.append(ideasHeading)
            for idea in brief.ideas {
                var line = "- [\(idea.id)] \(idea.statement)"
                if idea.wanted { line += " (THEY HIGHLIGHTED THIS)" }
                if !idea.recallNote.isEmpty { line += " — a good recall has: \(idea.recallNote)" }
                lines.append(line)
            }
        }
        if !brief.contextIdeas.isEmpty {
            lines.append(contextIdeasHeading)
            for idea in brief.contextIdeas {
                lines.append("- \(idea.statement)")
            }
        }

        if let guide = brief.guide, !guide.isEmpty {
            lines.append("What it says: \(String(guide.prefix(CohortSourceBrief.maxGuideCharacters)))")
        }
        if !brief.highlights.isEmpty {
            // A tagged line (`SourceHighlightColor.promptTag`) is a mark whose
            // color the learner chose: say once what each tag asks of the tutor.
            let carriesTags = brief.highlights.contains { line in
                SourceHighlightColor.allCases.contains { line.hasPrefix($0.promptTag) }
            }
            lines.append(carriesTags
                ? "Their highlights (the tag says what the color means to them: \(SourceHighlightColor.promptTagGuide). Open a [QUESTION] or [DOUBT] mark when the question allows: they set it aside to come back to):"
                : "Their highlights:")
            for highlight in brief.highlights.prefix(CohortSourceBrief.maxHighlights) {
                lines.append("- \(highlight)")
            }
        }
        if let understanding = brief.understanding, !understanding.isEmpty {
            let label = brief.understandingHasLearnerEdits
                ? "What they have made of it (contains their own hand edits — trust those):"
                : "What they have made of it:"
            lines.append(label)
            lines.append(String(understanding.prefix(CohortSourceBrief.maxUnderstandingCharacters)))
        }
        if !brief.exemplarQuestions.isEmpty {
            lines.append("Questions that worked before on this source (match the grain, not the wording):")
            for question in brief.exemplarQuestions {
                lines.append("- \(question)")
            }
        }
        return lines.joined(separator: "\n")
    }

    // MARK: - System prompt

    /// The system prompt a memory review turn runs under, for a client that
    /// has no other sources or tools attached: the review tutor, the answer
    /// language and id rules, the day's briefing, and the response budget — the
    /// same stable head the Mac's session manager composes, so a turn on the
    /// phone reads exactly like a turn on the Mac. The clock is the volatile tail.
    static func systemPrompt(
        briefing: String,
        localClockDescription: String,
        quizStyle: String? = nil
    ) -> String {
        var stable = Prompts.reviewTutor
        stable += Prompts.responseLanguage
        stable += Prompts.hiddenIDs
        stable += """

        Daily review focus for this session:
        \(briefing)
        """
        if let block = QuizStylePrompt.block(quizStyle) {
            stable += block
        }
        stable += """

        Response budget: finish every visible chat answer in a single bounded response. Prefer short paragraphs and compact sections over exhaustive dumps. If the learner asks for a very large artifact, produce the useful edited artifact as compact Markdown rather than streaming raw notes or repeated source text.
        """
        return stable + """


        Local date and time: \(localClockDescription)
        """
    }

    // MARK: - Tools

    /// The grader the tutor calls after a contour recall. One definition, so
    /// the Mac's tool call and the phone's structured grading step ask for
    /// the same fields in the same words.
    static let gradeMemoryContourTool = TutorToolDefinition(
        name: "grade_memory_contour",
        description: "Privately grade the learner's contour recall of one review source before replying. Send the source_id and, for EVERY idea listed under that source in the briefing, an idea_coverage entry with the exact idea_id and a status: produced (came back unaided), partial (the shape without the substance), or missing. Add an overall score from 0.0 to 1.0, and question_verdict \"ambiguous\" when your wording rather than their memory is what the answer misses; it defaults to sound. Never invent an idea id. Call it once per contour, after the learner has answered, and then reply without reading out any missing idea.",
        parameters: .object([
            "source_id": .string("The review source whose contour was just answered."),
            "idea_coverage": .array(
                .object([
                    "idea_id": .string("An idea id from the briefing, exactly."),
                    "status": .string("produced, partial, or missing.", allowed: MemoryIdeaCoverage.Status.allCases.map(\.rawValue)),
                ], required: ["idea_id", "status"]),
                description: "One entry per idea of the source, in any order."
            ),
            "score": .number("Overall recall quality from 0.0 to 1.0."),
            "question_verdict": .string(
                "ambiguous blames the question: the answer is graded on the idea and no schedule moves.",
                allowed: [MemoryQuestionVerdict.sound.rawValue, MemoryQuestionVerdict.ambiguous.rawValue]
            ),
            "operation": .string(
                "The operation the question asked for; a contour is recall.",
                allowed: MemoryQuestionOperation.recallCases.map(\.rawValue)
            ),
            "evaluation": .string("One or two private sentences on what came back and what did not."),
        ], required: ["source_id", "idea_coverage", "score"])
    )

    /// The grader for a review planned by topic: the opening answer to a
    /// topic grades every idea it lists, across its sources; each Go deeper
    /// answer grades the probed idea alone, an understanding probe's with its
    /// kind as the operation.
    static let gradeTopicRecallTool = TutorToolDefinition(
        name: "grade_topic_recall",
        description: "Privately grade the learner's answer on one topic of today's review before replying. Send the topic_id and idea_coverage entries with the exact idea_id and a status: produced (came back unaided), partial (the shape without the substance), or missing. For the topic's opening question, grade EVERY idea the topic lists, whichever source it came from; for a Go deeper probe, grade only the idea or ideas the probe asked about, and for an understanding probe (principle, transfer, falsify, analogy) the probed idea alone with the probe's kind as operation. Add an overall score from 0.0 to 1.0, and question_verdict \"ambiguous\" when your wording rather than their memory is what the answer misses; it defaults to sound. Never invent an idea id. Then reply without reading out any missing idea.",
        parameters: .object([
            "topic_id": .string("The topic just answered, as the briefing lists it (topic-1, topic-2, …)."),
            "idea_coverage": .array(
                .object([
                    "idea_id": .string("An idea id listed under that topic, exactly."),
                    "status": .string("produced, partial, or missing.", allowed: MemoryIdeaCoverage.Status.allCases.map(\.rawValue)),
                ], required: ["idea_id", "status"]),
                description: "The opening answer: one entry per idea of the topic. A probe: the probed idea."
            ),
            "score": .number("Overall recall quality from 0.0 to 1.0."),
            "question_verdict": .string(
                "ambiguous blames the question: the answer is graded on the idea and no schedule moves.",
                allowed: [MemoryQuestionVerdict.sound.rawValue, MemoryQuestionVerdict.ambiguous.rawValue]
            ),
            "operation": .string(
                "The operation the question asked for; an opening question is recall, a connection's is connect, an understanding probe's is its kind.",
                allowed: MemoryQuestionOperation.allCases.map(\.rawValue)
            ),
            "evaluation": .string("One or two private sentences on what came back and what did not."),
        ], required: ["topic_id", "idea_coverage", "score"])
    )

    /// What the tutor is told once a topic grade has been accepted.
    /// `priorStates` are the review's idea states before this grade: with
    /// them the words know whether the whole topic has now come back, which
    /// is when Go deeper turns to understanding probes and the tutor may say
    /// so. An understanding probe's grade gets its own words
    /// (`MemoryUnderstandingProbe.gradeAcknowledgement`).
    static func topicGradeAcknowledgement(
        grade: MemoryContourGrade,
        topic: MemoryReviewTopic?,
        isOpening: Bool,
        priorStates: [String: MemoryReviewIdeaState] = [:]
    ) -> String {
        let nextTopic = "the next topic's \(MemoryReviewSourceTurn.tagName) line comes first, on its own line, before its opening question."
        if let kind = MemoryUnderstandingProbe.Kind(operation: grade.operation) {
            return MemoryUnderstandingProbe.gradeAcknowledgement(kind: kind, grade: grade) + " On Next, " + nextTopic
        }
        let produced = grade.coverage.filter { $0.status == .produced }.count
        let verdictNote = grade.verdict == .ambiguous
            ? " The question was judged ambiguous, so this grade moves no schedule; say what you meant to ask, briefly."
            : ""
        let open = grade.coverage.contains { $0.status != .produced }
        let next = isOpening
            ? "Reply in at most three sentences: what came back, and that something did not, without naming or paraphrasing any idea graded missing."
            : "Reply to the probe in at most three sentences. If the probed idea is missing again, re-teach it briefly from its source, naming where it came from."
        var after = priorStates
        MemoryReviewIdeaState.fold(grade.coverage, operation: grade.operation, into: &after)
        let topicRecalled = topic.map { MemoryUnderstandingProbe.isRecalled(ideaIDs: $0.ideaIDs, states: after) } ?? false
        let nothingOpen: String
        if open {
            nothingOpen = ""
        } else if topicRecalled {
            nothingOpen = "Nothing in this answer is left missing or partial, and the whole topic has come back; say so in a clause, "
                + "and that Go deeper now goes past recall, in a few words and without pressing it. "
        } else {
            nothingOpen = "Nothing in this answer is left missing or partial; say so in a clause. "
        }
        return "Recorded: \(produced) of \(grade.coverage.count) ideas produced, score \(String(format: "%.2f", grade.score)).\(verdictNote) "
            + next + " "
            + nothingOpen
            + "Then stop: ask no new question and do not move on. The learner chooses Go deeper or Next topic; "
            + "on Next, " + nextTopic
    }

    /// What the tutor is asked when a review planned by topic opens.
    static let topicOpeningRequest = "Start today's memory review. Say in one short sentence which topics today covers, then write the first topic's turn line and ask its opening question."

    /// The opening request for the review a briefing describes.
    static func openingRequest(forBriefing briefing: String?) -> String {
        topics(inBriefing: briefing).isEmpty ? openingRequest : topicOpeningRequest
    }

    /// What the learner's "I don't remember" is sent as: an honest miss that
    /// costs no typing, graded like any answer.
    static let dontRememberMessage = "I don't remember."

    static let setReviewDepthTool = TutorToolDefinition(
        name: "set_review_depth",
        description: "Set how much of a memory review one source (source_id) or a kind of source (source_type such as podcast) gets when the learner says nothing: quick is the contour only, standard adds a probe or two, deep works the full plan. Call it when the learner asks for it — \"keep podcasts quick\", \"go deep on this one\" — and confirm in half a sentence. Depth never skips a contour.",
        parameters: .object([
            "depth": .string("quick, standard, or deep.", allowed: MemoryReviewDepth.allCases.map(\.rawValue)),
            "source_id": .string("One review source to set. Omit when setting a kind of source."),
            "source_type": .string("A kind of source to set the default for, as the briefing names it: article, paper, podcast, book, course, meeting, video."),
        ], required: ["depth"])
    )

    /// What the tutor is told once a grade has been accepted. Identical on
    /// every client, because it is half of what shapes the next reply.
    static func gradeAcknowledgement(grade: MemoryContourGrade, depth: MemoryReviewDepth) -> String {
        let produced = grade.coverage.filter { $0.status == .produced }.count
        let verdictNote = grade.verdict == .ambiguous
            ? " The question was judged ambiguous, so this grade moves no schedule; say what you meant to ask, briefly."
            : ""
        return "Recorded: \(produced) of \(grade.coverage.count) ideas produced, score \(String(format: "%.2f", grade.score)).\(verdictNote) "
            + "Now reply to the learner: in a sentence or two say what came back and that something did not, without naming or paraphrasing any missing idea. "
            + "Then follow this source's depth — \(depth.tutorInstruction). The learner can override with Next or Go deeper. "
            + "Do not turn to another source until they say Next: when this source's depth is spent, end your reply by asking whether to move on or stay, and wait. "
            + "When they do move on, the next source's \(MemoryReviewSourceTurn.tagName) line comes first, on its own line, before that source's question."
    }

    /// What the tutor is asked when the day's review opens: the one user turn
    /// behind the opening message, on every client.
    static let openingRequest = "Start today's memory review. Say in one or two sentences what today covers and why, then ask the first source's contour: what it was about, in my own words, in a sentence or three."

    /// The learner's steer, as the message the tutor hears. The chips and the
    /// spoken words both arrive as this.
    static func steerMessage(_ steer: MemoryReviewSteer) -> String {
        switch steer {
        case .next: return "Next."
        case .deeper: return "Go deeper."
        }
    }
}

/// The line the tutor writes when the review turns to a source.
///
/// The review's transitions are real state — this source is done, that one is
/// starting — and in the tutor's prose alone they would change
/// subject mid-paragraph while the source strip ticked a checkmark far above.
/// So the tutor marks each turn with one tag line, `<flm_source_turn id="…"/>`,
/// immediately before the source's first question. The Mac splits the reply
/// around it into a heading row the learner sees in the transcript, keeps the
/// raw text in the exchange so reopening the chat rebuilds the heading, and
/// highlights the current chip in the strip. A client that renders no heading
/// strips the line with `stripped(_:)`; nothing else about the review changes.
///
/// Text handling, not a tool call: a tool round trip would have split the
/// reply into two persisted rounds and lost the verdict that precedes the
/// turn on resume, and a text tag costs the model nothing extra to emit.
enum MemoryReviewSourceTurn: Equatable, Sendable {

    static let tagName = "flm_source_turn"

    /// What the tutor is told, in the conduct instructions.
    static let instruction = """
    Whenever you turn to a source — the first one of the day included, and every return to an earlier one — \
    write this line by itself, immediately before that source's first question: <\(tagName) id="SOURCE_ID"/> \
    with that source's id exactly as the briefing gives it. ForeverLM renders the line as a heading that names \
    the source, so the learner sees the review move from one source to the next. Never describe the line, never \
    write the id anywhere else, and never write the line for a question that stays on the current source.
    """

    /// What the tutor is told in a review planned by topic. The line keeps
    /// its tag and carries the topic's id, so the heading, the card and the
    /// transcript follow a topic the way they followed a source.
    static let topicInstruction = """
    Whenever you turn to a topic — the first one of the day included, and every return to an earlier one — \
    write this line by itself, immediately before that topic's first question: <\(tagName) id="TOPIC_ID"/> \
    with the topic's id exactly as the briefing gives it (topic-1, topic-2, …). ForeverLM renders the line as \
    the card's heading. Never describe the line, never write the id anywhere else, and never write the line \
    for a question that stays on the current topic.
    """

    /// The exact line for a source, for clients that compose it themselves.
    static func line(sourceID: String) -> String {
        "<\(tagName) id=\"\(sourceID)\"/>"
    }

    /// One piece of a tutor reply, in order: prose, or a turn to a source.
    enum Part: Equatable, Sendable {
        case text(String)
        case turn(sourceID: String)
    }

    /// The reply split around its turn lines. Prose parts are trimmed and never
    /// empty; a tag with no id is dropped as debris; a reply with no tag is one
    /// text part (or none, when it is blank).
    static func split(_ text: String) -> [Part] {
        var parts: [Part] = []
        var pending = ""
        var rest = Substring(text)
        let opener = "<\(tagName)"
        let closer = "</\(tagName)>"

        func flushText() {
            let trimmed = pending.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty { parts.append(.text(trimmed)) }
            pending = ""
        }

        // A closing tag (`</flm_source_turn>`) is looked for on its own: the
        // opener's prefix does not match it, and a model that closes the tag
        // must not leave the closer behind as prose.
        func nextTag() -> Range<Substring.Index>? {
            let candidates = [rest.range(of: opener), rest.range(of: closer)].compactMap { $0 }
            return candidates.min(by: { $0.lowerBound < $1.lowerBound })
        }

        while let open = nextTag() {
            pending += rest[..<open.lowerBound]
            let tagStart = open.lowerBound
            guard let close = rest[tagStart...].firstIndex(of: ">") else {
                // An unterminated tag at the very end: streaming debris, not prose.
                rest = ""
                break
            }
            let tag = rest[tagStart...close]
            rest = rest[rest.index(after: close)...]
            if tag.hasPrefix(closer) { continue }
            if let id = attributeValue(named: "id", in: tag) {
                flushText()
                parts.append(.turn(sourceID: id))
            }
        }
        pending += rest
        flushText()
        return parts
    }

    /// The reply with every turn line removed, for a client that shows no heading.
    static func stripped(_ text: String) -> String {
        guard text.contains("<\(tagName)") else { return text }
        let joined = split(text).compactMap { part -> String? in
            if case .text(let prose) = part { return prose }
            return nil
        }.joined(separator: "\n\n")
        return joined
    }

    /// Every turn in the reply, in order.
    static func sourceIDs(in text: String) -> [String] {
        split(text).compactMap { part in
            if case .turn(let sourceID) = part { return sourceID }
            return nil
        }
    }

    /// Streaming text cut before a tag that has not finished arriving, so the
    /// learner never watches `<flm_source_tu` type itself out.
    static func strippingTrailingPartialTag(_ text: String) -> String {
        let opener = "<\(tagName)"
        guard let lastOpen = text.lastIndex(of: "<") else { return text }
        let suffix = text[lastOpen...]
        if suffix.count < opener.count {
            return opener.hasPrefix(suffix) ? String(text[..<lastOpen]) : text
        }
        guard suffix.hasPrefix(opener), !suffix.contains(">") else { return text }
        return String(text[..<lastOpen])
    }

    private static func attributeValue(named name: String, in tag: Substring) -> String? {
        guard let attribute = tag.range(of: "\(name)=") else { return nil }
        var index = attribute.upperBound
        guard index < tag.endIndex else { return nil }
        let quote = tag[index]
        let value: Substring
        if quote == "\"" || quote == "'" {
            index = tag.index(after: index)
            guard let end = tag[index...].firstIndex(of: quote) else { return nil }
            value = tag[index..<end]
        } else {
            let end = tag[index...].firstIndex(where: { $0 == " " || $0 == "/" || $0 == ">" }) ?? tag.endIndex
            value = tag[index..<end]
        }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}

/// Assembling the day's cohort from candidates, minus the one step that needs
/// a vector index (bridges), which the Mac adds on top.
enum MemoryReviewPlanning {

    /// Spine and spacing from a selection, with the reasons the planner and the
    /// tutor read. Roles are decided here and nowhere else.
    static func sources(from selection: CohortSelection, now: Date) -> (sources: [CohortSource], claimed: Set<String>) {
        var sources: [CohortSource] = []
        var claimed = Set<String>()
        for candidate in selection.spine {
            claimed.insert(candidate.sourceID)
            sources.append(cohortSource(candidate, role: .spine, now: now))
        }
        for candidate in selection.spacing where !claimed.contains(candidate.sourceID) {
            claimed.insert(candidate.sourceID)
            sources.append(cohortSource(candidate, role: .spacing, now: now))
        }
        return (sources, claimed)
    }

    /// Today's review with nothing due: the least recently touched sources,
    /// marked so the tutor says nothing was due before offering them. Empty
    /// when the library has nothing consumed at all.
    static func backlogCohort(candidates: [CohortCandidate], unfinished: [String], now: Date) -> LearningCohort {
        let sources = CohortSelector.backlog(candidates: candidates, now: now).map { candidate in
            CohortSource(
                sourceID: candidate.sourceID,
                title: candidate.title,
                sourceType: candidate.sourceType,
                role: .spacing,
                consumedAt: candidate.consumedAt,
                lastDiscussedAt: candidate.lastDiscussedAt,
                reviewCount: candidate.reviewCount,
                confidence: candidate.confidence,
                bridgeTo: nil,
                reason: CohortSelector.backlogReason(candidate: candidate, now: now),
                engagement: candidate.engagement
            )
        }
        return LearningCohort(
            assembledAt: now,
            windowDays: CohortSelector.windowDays,
            sources: sources,
            unfinished: unfinished,
            droppedSpine: 0,
            droppedSpacing: 0,
            isBacklogOnly: true
        )
    }

    private static func cohortSource(_ candidate: CohortCandidate, role: CohortRole, now: Date) -> CohortSource {
        CohortSource(
            sourceID: candidate.sourceID,
            title: candidate.title,
            sourceType: candidate.sourceType,
            role: role,
            consumedAt: candidate.consumedAt,
            lastDiscussedAt: candidate.lastDiscussedAt,
            reviewCount: candidate.reviewCount,
            confidence: candidate.confidence,
            bridgeTo: nil,
            reason: CohortSelector.reason(for: role, candidate: candidate, now: now),
            engagement: candidate.engagement
        )
    }

    enum DecodingFailure: Error, Equatable, Sendable {
        case invalidResponse
    }

    /// Models wrap JSON in prose or fences often enough that locating the object
    /// is worth doing, but a malformed body is an error rather than something to
    /// patch up — a half-understood plan is not better than none.
    static func decodeJSON<T: Decodable>(_ response: String) throws -> T {
        guard let start = response.firstIndex(of: "{"),
              let end = response.lastIndex(of: "}"),
              start < end else {
            throw DecodingFailure.invalidResponse
        }
        let json = String(response[start...end])
        guard let data = json.data(using: .utf8) else { throw DecodingFailure.invalidResponse }
        do {
            return try JSONDecoder().decode(T.self, from: data)
        } catch {
            throw DecodingFailure.invalidResponse
        }
    }
}

/// Where a memory review's cards begin, for every client that deals the
/// review as a deck (docs/memory-design.md "Cards"). The chat is untouched;
/// this only says which of its turns share a card.
///
/// A card is one exchange as the learner lives it: the answer they gave, then
/// what the tutor made of it and the question it asks next. The first card is
/// the tutor's opening. A turn that is neither — a side question, a tool row,
/// a blank line — stays on the card it came in on, so a detour never deals a
/// card; and two answers with no reply between them share one.
enum MemoryReviewCardDealing {

    enum Turn: Equatable, Sendable {
        /// The tutor said something; `turnsTo` is the last source its reply
        /// turns to with a `<flm_source_turn>` line, if any.
        case reply(turnsTo: String?)
        /// A turn line drawn as its own row (a heading), naming where the
        /// review moves to: a source, or a topic.
        case turn(to: String)
        /// The learner answered, steered, or asked in the main line.
        case answer
        /// Anything else, which never starts a card.
        case other
    }

    struct Card: Equatable, Sendable {
        /// Where the card's turns sit in the conversation.
        let range: Range<Int>
        /// The source the tutor is on by the end of the card: the last turn
        /// line at or before it. Nil before the first.
        let sourceID: String?
    }

    static func cards(_ turns: [Turn]) -> [Card] {
        guard !turns.isEmpty else { return [] }
        var starts = [0]
        var sourceAtEnd: [String?] = []
        var hasReply = false
        var source: String?
        for (index, turn) in turns.enumerated() {
            switch turn {
            case .answer:
                guard index > 0, hasReply else { continue }
                sourceAtEnd.append(source)
                starts.append(index)
                hasReply = false
            case .reply(let turnsTo):
                hasReply = true
                if let turnsTo { source = turnsTo }
            case .turn(let to):
                source = to
            case .other:
                continue
            }
        }
        sourceAtEnd.append(source)
        return starts.indices.map { position in
            let end = position + 1 < starts.count ? starts[position + 1] : turns.count
            return Card(range: starts[position]..<end, sourceID: sourceAtEnd[position])
        }
    }

    /// A review planned by topic, dealt one card per topic: a card begins
    /// where the tutor turns to a new topic, so the opening answer, the reply,
    /// every probe and its answer, and the steer that ends it share one card.
    /// Prose the tutor writes before the turn line (closing the last topic)
    /// stays on the card it closes. The first card holds everything up to and
    /// including the opening of the first topic.
    static func topicCards(_ turns: [Turn]) -> [Card] {
        guard !turns.isEmpty else { return [] }
        var starts = [0]
        var topics: [String?] = [nil]
        for (index, turn) in turns.enumerated() {
            let target: String?
            switch turn {
            case .turn(let to): target = to
            case .reply(let turnsTo): target = turnsTo
            case .answer, .other: target = nil
            }
            guard let target, target != topics[topics.count - 1] else { continue }
            if topics[topics.count - 1] == nil {
                topics[topics.count - 1] = target
            } else {
                starts.append(index)
                topics.append(target)
            }
        }
        return starts.indices.map { position in
            let end = position + 1 < starts.count ? starts[position + 1] : turns.count
            return Card(range: starts[position]..<end, sourceID: topics[position])
        }
    }

    /// The card a selection lands on: the one chosen, or the newest when none
    /// is (or the chosen one is gone). Nil when there is no card yet.
    static func resolvedIndex(_ selected: Int?, count: Int) -> Int? {
        guard count > 0 else { return nil }
        guard let selected, (0..<count).contains(selected) else { return count - 1 }
        return selected
    }

    /// The selection after moving one card: nil once the move lands on the
    /// newest, which is where a new card also brings the deck.
    static func step(_ selected: Int?, by offset: Int, count: Int) -> Int? {
        guard let current = resolvedIndex(selected, count: count) else { return nil }
        let target = min(max(current + offset, 0), count - 1)
        return target == count - 1 ? nil : target
    }
}


/// Prof's overnight note as text to read. A model that has no tools can still
/// write a call to one as its answer ("get_review_session_transcript(chat_id=…)",
/// 2026-12-30); such a line is never stored or shown, on the Mac or the phone.
enum ProfNote {
    static let headingPrefix = "**Overnight: "

    /// `note` without the lines that are a tool call, trimmed; empty when it
    /// held nothing else.
    static func withoutToolCalls(_ note: String) -> String {
        let whole = note.trimmingCharacters(in: CharacterSet(charactersIn: " \t\n`"))
        if whole.hasPrefix("{"), whole.hasSuffix("}") { return "" }
        var kept: [Substring] = []
        var openCall = false
        for line in note.split(separator: "\n", omittingEmptySubsequences: false) {
            let text = line.trimmingCharacters(in: CharacterSet(charactersIn: " \t`"))
            if openCall {
                if text.hasSuffix(")") || text.hasSuffix(");") { openCall = false }
                continue
            }
            if text.range(of: callStart, options: .regularExpression) != nil {
                openCall = !text.contains(")")
                continue
            }
            if text.range(of: callMarkup, options: .regularExpression) != nil { continue }
            kept.append(line)
        }
        let text = kept.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        // Only an emptied code fence or list mark is left of a note that was
        // nothing but a call.
        return text.contains(where: \.isLetter) && text.range(of: "^`{3}\\w*\\s*(`{3})?$", options: .regularExpression) == nil ? text : ""
    }

    /// A stored note, heading and all, with nothing under it to read.
    static func isUnreadable(_ message: String) -> Bool {
        guard message.hasPrefix(headingPrefix) else { return false }
        let body = message.drop(while: { $0 != "\n" })
        return withoutToolCalls(String(body)).isEmpty
    }

    /// A line that is a tool's name and its arguments and nothing after them:
    /// `get_plan()`, `- foreverlm.list_cards(status="to_check")`. The
    /// underscore keeps words with a bracket after them ("Cells (2024)") out.
    private static let callStart = #"^(?:[-*]\s+)?(?:[A-Za-z]\w*\.)*[a-z][a-z0-9]*(?:_[a-z0-9]+)+\s*\((?:[^)]*|.*\)\s*;?)$"#
    /// The markup and JSON forms of one.
    private static let callMarkup = #"^(?:</?(?:tool_call|function_calls?|invoke|parameter)\b.*|\{\s*"(?:name|tool|function|tool_name|recipient_name)"\s*:.*)$"#
}

/// Explicit gestures in a Prof briefing. Shared with the phone; the renderer's
/// matching decoder lives in chat-prof.js. No action runs when a message loads.
enum ProfBriefingAction: Equatable, Sendable {
    case begin, plan, review, check, explain(String)

    var token: String {
        switch self {
        case .begin: "begin"
        case .plan: "plan"
        case .review: "review"
        case .check: "check"
        case .explain(let id): "explain/" + Self.encodedID(id)
        }
    }

    init?(url: URL) {
        guard url.scheme == "foreverlm", url.host == "prof-action", url.query == nil, url.fragment == nil else { return nil }
        let parts = url.path(percentEncoded: true).split(separator: "/").compactMap { String($0).removingPercentEncoding }
        switch parts {
        case ["begin"]: self = .begin
        case ["plan"]: self = .plan
        case ["review"]: self = .review
        case ["check"]: self = .check
        default:
            guard parts.count == 2, parts[0] == "explain", !parts[1].isEmpty else { return nil }
            self = .explain(parts[1])
        }
    }

    var prompt: String {
        switch self {
        case .begin: "Let's take my morning one step at a time."
        case .plan: "Help me plan today from my plan and calendar. Propose the first block and wait for me."
        case .review: "Let's review my due cards one at a time."
        case .check: "Let's check my new card drafts, a few at a time."
        case .explain: "Ask me to explain the selected paper from memory. Read it first, then ask one question and wait for my answer."
        }
    }

    var sourceID: String? {
        if case .explain(let id) = self { return id }
        return nil
    }

    static func encodedID(_ id: String) -> String {
        id.addingPercentEncoding(withAllowedCharacters: CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~"))!
    }

    func markdown(label: String) -> String { "[\(Self.linkText(label))](foreverlm://prof-action/\(token))" }
    static func linkText(_ text: String) -> String {
        text.replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "[", with: "\\[").replacingOccurrences(of: "]", with: "\\]")
            .replacingOccurrences(of: "\n", with: " ")
    }
}

/// "Newest in your library", the first section of Prof's briefing: always the
/// sources that came in last (product owner, 2026-12-28: "can prof just always
/// show the most recently ingested things"). The briefing is posted once a day,
/// so the Mac and the phone each rewrite this section of today's page from
/// their own library when it opens and whenever a source arrives.
enum ProfNewest {
    struct Item: Equatable, Sendable {
        let id: String
        let title: String
        let dateAdded: Date
    }

    struct Chapter {
        let id: String
        let order: Int?
        let dateAdded: Date
    }

    static let count = 8
    static let heading = "### Newest in your library"
    /// The section as briefings posted before 2026-12-28 head it.
    private static let earlierHeading = "### New in your library this week"
    private static let briefingMarker = "](foreverlm://prof-briefing/"

    static func newest(_ items: [Item]) -> [Item] {
        Array(items.sorted { ($0.dateAdded, $1.id) > ($1.dateAdded, $0.id) }.prefix(count))
    }

    /// A book is one arrival, however many chapters it has: dated by its
    /// newest chapter, opening at its first.
    static func book(title: String, chapters: [Chapter]) -> Item? {
        guard let first = chapters.min(by: { ($0.order ?? .max, $0.id) < ($1.order ?? .max, $1.id) }),
              let added = chapters.map(\.dateAdded).max() else { return nil }
        return Item(id: first.id, title: title, dateAdded: added)
    }

    /// One source's row in a briefing: its title, why it is listed, Explain.
    static func row(id: String, title: String, note: String) -> String {
        "- [\(ProfBriefingAction.linkText(title))](foreverlm://source/\(ProfBriefingAction.encodedID(id))) — \(note) · "
            + ProfBriefingAction.explain(id).markdown(label: "Explain")
    }

    static func isBriefing(_ message: String) -> Bool {
        message.hasPrefix("[**") && message.contains(briefingMarker)
    }

    /// The briefing with this section made current and put first; nil when
    /// `message` is not a briefing. With no source to list it stays as it is:
    /// the library may not have loaded yet.
    static func refreshing(_ message: String, with items: [Item], now: Date, calendar: Calendar = .current) -> String? {
        guard isBriefing(message) else { return nil }
        guard !items.isEmpty else { return message }
        var parts = message.components(separatedBy: "\n\n")
        parts.removeAll { $0.hasPrefix(heading + "\n") || $0.hasPrefix(earlierHeading + "\n") }
        let rows = items.map { row(id: $0.id, title: $0.title, note: addedNote($0.dateAdded, now: now, calendar: calendar)) }
        parts.insert(heading + "\n" + rows.joined(separator: "\n"), at: min(1, parts.count))
        return parts.joined(separator: "\n\n")
    }

    /// When a source came in: a weekday within the week, the date before that.
    static func addedNote(_ date: Date, now: Date, calendar: Calendar = .current) -> String {
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: date), to: calendar.startOfDay(for: now)).day ?? 0
        if days <= 0 { return "added today" }
        if days == 1 { return "added yesterday" }
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = days < 7 ? "EEEE" : "d MMMM"
        return "added on \(formatter.string(from: date))"
    }
}
