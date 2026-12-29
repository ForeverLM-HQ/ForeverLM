import Foundation

/// The source a voice conversation is about: one paper, article, chapter or
/// episode, with all the text the device holds for it.
struct RealtimeVoiceSource: Equatable, Sendable {
    let id: String
    let title: String
    /// The library's source type ("paper", "article", "podcast", "book", ...).
    let sourceType: String
    /// Authors, venue, year: whatever the library shows under the title.
    let byline: String?
    let text: String
    /// A review guide the Mac prepared for this source, when there is one.
    let reviewGuide: String?
}

/// How the conversation opens. Either way the learner can steer it anywhere.
enum RealtimeVoiceOpening: String, Codable, Sendable {
    /// "What would you like to talk about?", then follow the learner.
    case talk
    /// Starts with the first question about the source.
    case quiz
    /// Gym mode (product owner, 2026-11-08): the learner is working out and
    /// cannot talk, so ForeverLM walks them through the source part by part,
    /// like a podcast, and they type their follow-up questions. The microphone
    /// starts off; the controller asks for each next part itself.
    case gym
    /// The Feynman Technique out loud, this morning's explanation
    /// (docs/morning-routine-design.md): the learner explains the source from
    /// memory and the tutor, a curious student, probes and then fills gaps.
    case explain
}

/// A device-local pointer to a saved voice chat. The transcript stays in the
/// library and is read only when the learner chooses to resume.
struct RealtimeVoiceResume: Codable, Sendable {
    let sessionID: String
    let sourceID: String?
    let notebookID: String?
    let opening: RealtimeVoiceOpening

    static var pending: Self? {
        get {
            guard let data = Preferences.value(Prefs.ReadAloud.voiceResume) else { return nil }
            return try? PropertyListDecoder().decode(Self.self, from: data)
        }
        set {
            Preferences.set(newValue.flatMap { try? PropertyListEncoder().encode($0) }, for: Prefs.ReadAloud.voiceResume)
        }
    }

    enum Unavailable: LocalizedError {
        case chat
        case source

        var errorDescription: String? {
            switch self {
            case .chat: return "The previous voice conversation is no longer available."
            case .source: return "The source for the previous voice conversation is no longer available."
            }
        }
    }

    /// Replay only the end of the saved chat. The ledger's placeholder for
    /// untranscribed speech is a marker, so the new call can ask for a recap.
    static func context(from turns: [(role: RealtimeVoiceTurn.Role, text: String)]) -> String {
        let budget = 12_000
        var remaining = budget
        var lines: [String] = []
        for turn in turns.reversed() {
            let text = turn.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty, text != RealtimeExchangeLedger.openConversationQuestion else { continue }
            let prefix = turn.role == .learner ? "Learner: " : "ForeverLM: "
            let body = text == RealtimeVoiceTurn.spokenMark ? "[Spoke aloud]" : text
            let available = remaining - prefix.count - 1
            guard available > 0 else { break }
            let line = prefix + String(body.suffix(available))
            lines.append(line)
            remaining -= line.count + 1
        }
        return lines.reversed().joined(separator: "\n")
    }
}

/// One line of a voice conversation, as it is shown and saved.
struct RealtimeVoiceTurn: Identifiable, Equatable, Sendable {
    enum Role: String, Equatable, Sendable {
        case learner
        case tutor
    }

    let id: String
    let role: Role
    var text: String
    /// The learner talked over this reply; `text` is what had been said.
    var wasInterrupted = false
    var spokenAt = Date()

    /// A learner turn's text: they spoke, and their words are not transcribed
    /// (voice mode runs on the realtime model alone).
    static let spokenMark = "(spoken)"
}

/// A voice conversation as the chat history stores it: one exchange per learner
/// line, with the tutor's reply after it. The tutor's opening is the first
/// exchange's question; a tutor line no learner answered is a question alone.
/// The Mac and the iPhone save voice chats through this one mapping.
struct RealtimeVoiceExchange: Equatable, Sendable {
    var question: String
    var answer: String
    var evaluation: String
    var answeredAt: Date
    /// The tutor's grade of this answer (`RealtimeVoiceAnswerRecord`): 1, 0.5
    /// or 0. Nil for a line that was talk, not an answer the tutor judged.
    var score: Double? = nil
    /// What the answer was missing or got wrong, as the tutor recorded it.
    var gap: String? = nil

    static func exchanges(from turns: [RealtimeVoiceTurn]) -> [RealtimeVoiceExchange] {
        var exchanges: [RealtimeVoiceExchange] = []
        var unansweredTutorLines: [String] = []
        var unansweredAt: Date?
        for turn in turns {
            let text = turn.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { continue }
            switch turn.role {
            case .tutor:
                let line = turn.wasInterrupted ? text + " …" : text
                if let last = exchanges.indices.last, unansweredTutorLines.isEmpty, !exchanges[last].answer.isEmpty {
                    // The reply to the learner's latest line.
                    let joined = exchanges[last].evaluation.isEmpty ? line : exchanges[last].evaluation + "\n\n" + line
                    exchanges[last].evaluation = joined
                } else {
                    unansweredTutorLines.append(line)
                    if unansweredAt == nil { unansweredAt = turn.spokenAt }
                }
            case .learner:
                exchanges.append(RealtimeVoiceExchange(
                    question: unansweredTutorLines.joined(separator: "\n\n"),
                    answer: text,
                    evaluation: "",
                    answeredAt: turn.spokenAt
                ))
                unansweredTutorLines = []
                unansweredAt = nil
            }
        }
        if !unansweredTutorLines.isEmpty {
            exchanges.append(RealtimeVoiceExchange(
                question: unansweredTutorLines.joined(separator: "\n\n"),
                answer: "",
                evaluation: "",
                answeredAt: unansweredAt ?? Date()
            ))
        }
        return exchanges
    }

    /// The conversation's exchanges with the tutor's recorded grades laid on
    /// them: each record goes to the latest learner line spoken before it was
    /// recorded that has none yet, whose "(spoken)" becomes what the tutor
    /// heard the learner say, with the score and the gap. A record with no
    /// such line (recorded before the learner spoke) is an exchange of its
    /// own. The tutor's spoken reply stays the evaluation.
    static func exchanges(from turns: [RealtimeVoiceTurn], answers: [RealtimeVoiceAnswerRecord]) -> [RealtimeVoiceExchange] {
        var exchanges = Self.exchanges(from: turns)
        var graded = Set<Int>()
        var loose: [RealtimeVoiceExchange] = []
        for record in answers.sorted(by: { $0.recordedAt < $1.recordedAt }) {
            let index = exchanges.indices.last { index in
                !graded.contains(index)
                    && !exchanges[index].answer.isEmpty
                    && exchanges[index].answeredAt <= record.recordedAt
            }
            let score = record.countsTowardScore ? record.verdict.score : nil
            guard let index else {
                loose.append(RealtimeVoiceExchange(
                    question: record.question,
                    answer: record.learnerSaid,
                    evaluation: record.verdict.label,
                    answeredAt: record.recordedAt,
                    score: score,
                    gap: record.gap
                ))
                continue
            }
            graded.insert(index)
            if exchanges[index].question.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                exchanges[index].question = record.question
            }
            exchanges[index].answer = record.learnerSaid
            exchanges[index].score = score
            exchanges[index].gap = record.gap
            let reply = exchanges[index].evaluation.trimmingCharacters(in: .whitespacesAndNewlines)
            exchanges[index].evaluation = reply.isEmpty ? record.verdict.label : reply
        }
        guard !loose.isEmpty else { return exchanges }
        return (exchanges + loose).sorted { $0.answeredAt < $1.answeredAt }
    }

    /// The grade of a whole conversation: the mean of its answers' scores, or
    /// nil when the tutor graded none (a talk, not a review).
    static func overallScore(of exchanges: [RealtimeVoiceExchange]) -> Double? {
        let scores = exchanges.compactMap(\.score)
        guard !scores.isEmpty else { return nil }
        return scores.reduce(0, +) / Double(scores.count)
    }

    /// "4 answers graded: 2 had it, 1 partly, 1 missed." Nil with none graded.
    static func gradedLine(of exchanges: [RealtimeVoiceExchange]) -> String? {
        let scores = exchanges.compactMap(\.score)
        guard !scores.isEmpty else { return nil }
        let had = scores.filter { $0 >= 1 }.count
        let missed = scores.filter { $0 <= 0 }.count
        let partly = scores.count - had - missed
        var parts = ["\(had) had it"]
        if partly > 0 { parts.append("\(partly) partly") }
        parts.append("\(missed) missed")
        let answers = scores.count == 1 ? "1 answer" : "\(scores.count) answers"
        return "\(answers) graded: " + parts.joined(separator: ", ") + "."
    }

    /// An assistant chat's title: the start of what the learner first asked,
    /// as a typed notebook chat is named by its first question.
    static func assistantChatTitle(firstQuestion: String?) -> String {
        guard let words = firstQuestion?.trimmingCharacters(in: .whitespacesAndNewlines), !words.isEmpty,
              words != RealtimeVoiceTurn.spokenMark else {
            return "Voice chat"
        }
        guard words.count > 60 else { return words }
        let cut = words.prefix(60)
        let end = cut.lastIndex(of: " ") ?? cut.endIndex
        return String(cut[..<end]) + "…"
    }
}

/// The tools a conversation offers the model, answered on the device. A source
/// conversation searches its source; the assistant looks across the library,
/// the plan and the calendar (`MobileRealtimeAssistant`, `MacRealtimeAssistant`).
protocol RealtimeVoiceToolbox: AnyObject, Sendable {
    /// Function definitions in OpenAI Realtime's shape. `end_conversation` is
    /// added by the controller to every conversation.
    var toolDefinitions: [[String: Any]] { get }
    /// The tool's output, as the model reads it (JSON or plain text). Never
    /// throws: a failure is an answer the model can say out loud.
    func run(name: String, argumentsJSON: String) async -> String
    /// The sources the conversation opened, so its chat is filed with them.
    func openedSourceIDs() async -> [String]
    /// The answers the tutor graded with `record_answer`, in the order they
    /// were recorded. Only a source conversation records any.
    func recordedAnswers() async -> [RealtimeVoiceAnswerRecord]
    /// Where the toolbox posts something the learner should hear without
    /// having asked just now, such as a background task that finished
    /// (`VoiceBackgroundTasks`). The controller says it at the next quiet
    /// moment (`RealtimeVoiceTutor.appNoticeMessage`). Set once per call.
    func setNoticeHandler(_ handler: @escaping @Sendable (String) -> Void)
    /// The conversation is over and its audio has been given back. A toolbox
    /// that promised something to play afterwards starts it here: a source's
    /// narration (`RealtimeVoiceListen`), which must never play under the call.
    func conversationEnded() async
}

extension RealtimeVoiceToolbox {
    func recordedAnswers() async -> [RealtimeVoiceAnswerRecord] { [] }
    func setNoticeHandler(_ handler: @escaping @Sendable (String) -> Void) {}
    func conversationEnded() async {}
}

/// One answer the tutor judged in a source conversation, recorded with
/// `record_answer` as it gave its feedback: the question, what it heard the
/// learner say (the realtime model's own account of their words; nothing is
/// transcribed), its verdict and the gap. Saved on the review as a typed
/// review's graded exchange is, so a voice review counts as one.
struct RealtimeVoiceAnswerRecord: Equatable, Sendable {
    enum Verdict: String, CaseIterable, Sendable {
        case hadIt = "had_it"
        case partly
        case missed

        var score: Double {
            switch self {
            case .hadIt: return 1
            case .partly: return 0.5
            case .missed: return 0
            }
        }

        var label: String {
            switch self {
            case .hadIt: return "Had it."
            case .partly: return "Partly."
            case .missed: return "Missed."
            }
        }
    }

    let question: String
    let learnerSaid: String
    let verdict: Verdict
    let gap: String?
    let recordedAt: Date
    /// Whether the verdict scores the saved chat. A graded card's does not
    /// (`RealtimeVoiceCardReview.answerRecord`): it only puts the learner's
    /// words on their line.
    var countsTowardScore = true

    init(question: String, learnerSaid: String, verdict: Verdict, gap: String?, recordedAt: Date, countsTowardScore: Bool = true) {
        self.question = question
        self.learnerSaid = learnerSaid
        self.verdict = verdict
        self.gap = gap
        self.recordedAt = recordedAt
        self.countsTowardScore = countsTowardScore
    }

    /// The tool call's arguments as a record; nil when the question, the
    /// learner's answer or a known verdict is missing.
    init?(argumentsJSON: String, recordedAt: Date) {
        guard let arguments = (try? JSONSerialization.jsonObject(with: Data(argumentsJSON.utf8))) as? [String: Any] else {
            return nil
        }
        func text(_ key: String) -> String? {
            let value = (arguments[key] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
            return value?.isEmpty == false ? value : nil
        }
        guard let question = text("question"),
              let said = text("learner_said"),
              let verdict = text("verdict").flatMap(Verdict.init(rawValue:))
        else { return nil }
        self.question = question
        self.learnerSaid = said
        self.verdict = verdict
        self.gap = verdict == .hadIt ? nil : text("gap")
        self.recordedAt = recordedAt
    }
}

/// Everything one conversation runs on.
struct RealtimeVoiceBrief: @unchecked Sendable {
    /// What the voice screen is titled.
    let title: String
    let instructions: String
    /// The hidden first learner turn that makes the model speak first.
    let kickoff: String
    let toolbox: RealtimeVoiceToolbox
    /// The one source a source conversation is about; nil for the assistant.
    let source: RealtimeVoiceSource?
    /// How quickly turns go and how hard the model thinks before speaking.
    var pace: RealtimeVoicePace = .discussion
    /// Set when the conversation can run on GPT-Live.
    var live: RealtimeVoiceLiveBrief? = nil

    func resuming(with context: String, opening: RealtimeVoiceOpening) throws -> Self {
        guard !context.isEmpty else { throw RealtimeVoiceResume.Unavailable.chat }
        let kickoff = opening == .gym
            ? "(The learner resumed the saved voice conversation. Continue the walkthrough from where it stopped and answer any unanswered typed question first.)"
            : "(The learner resumed the saved voice conversation. Briefly pick up where it left off. If a spoken reply is missing and you need it to continue, ask the learner.)"
        return Self(
            title: title,
            instructions: instructions + "\n\nPrevious voice conversation for context:\n" + context,
            kickoff: kickoff,
            toolbox: toolbox,
            source: source,
            pace: pace,
            live: live?.adding("Previous voice conversation for context:\n" + context)
        )
    }

    static func source(_ source: RealtimeVoiceSource, opening: RealtimeVoiceOpening) -> RealtimeVoiceBrief {
        RealtimeVoiceBrief(
            title: source.title,
            instructions: RealtimeVoiceTutor.instructions(for: source, opening: opening),
            kickoff: RealtimeVoiceTutor.kickoffMessage(for: opening),
            toolbox: RealtimeVoiceSourceToolbox(source: source),
            source: source,
            pace: .source(opening: opening)
        )
    }
}

/// A source conversation's one tool, passages of its own text, offered only
/// when the source is too long to be in the instructions whole.
final class RealtimeVoiceSourceToolbox: RealtimeVoiceToolbox, @unchecked Sendable {
    private let sourceID: String
    private let passages: [RealtimeVoicePassageSearch.Passage]
    private let fitsInline: Bool
    private let lock = AppLock()
    private var answers: [RealtimeVoiceAnswerRecord] = []

    init(source: RealtimeVoiceSource) {
        sourceID = source.id
        fitsInline = source.text.count <= RealtimeVoiceTutor.inlineTextBudget
        passages = fitsInline ? [] : RealtimeVoicePassageSearch.chunks(of: source.text)
    }

    var toolDefinitions: [[String: Any]] {
        (fitsInline ? [] : [RealtimeVoiceTutor.searchTool]) + [RealtimeVoiceTutor.recordAnswerTool]
    }

    func run(name: String, argumentsJSON: String) async -> String {
        if name == RealtimeVoiceTutor.recordAnswerToolName {
            guard let record = RealtimeVoiceAnswerRecord(argumentsJSON: argumentsJSON, recordedAt: Date()) else {
                return #"{"error":"Pass question, learner_said and verdict (had_it, partly or missed)."}"#
            }
            lock.withLock { answers.append(record) }
            return #"{"recorded":true}"#
        }
        guard name == RealtimeVoiceTutor.searchToolName else { return #"{"error":"Unknown tool."}"# }
        let arguments = (try? JSONSerialization.jsonObject(with: Data(argumentsJSON.utf8)) as? [String: Any]) ?? [:]
        return RealtimeVoicePassageSearch.toolOutput(query: (arguments["query"] as? String) ?? "", passages: passages)
    }

    func openedSourceIDs() async -> [String] { [sourceID] }

    func recordedAnswers() async -> [RealtimeVoiceAnswerRecord] {
        lock.withLock { answers }
    }
}

/// What the realtime model is told, and the tools it may call.
enum RealtimeVoiceTutor {
    /// About 40k tokens of source text go straight into the instructions, well
    /// inside gpt-realtime-2.1's 128k window with room for a long conversation;
    /// the whole session is sent over HTTPS with the offer, and OpenAI echoes it back once
    /// over the call's data channel, which carries up to about 256 KB a message.
    /// Longer sources keep their opening there and are searched for the rest.
    static let inlineTextBudget = 150_000
    static let searchToolName = "search_source"
    static let endToolName = "end_conversation"
    static let recordAnswerToolName = "record_answer"
    static let finishWalkthroughToolName = "finish_walkthrough"

    static func instructions(for source: RealtimeVoiceSource, opening: RealtimeVoiceOpening) -> String {
        if opening == .gym { return gymInstructions(for: source) }
        let kind = spokenKind(source.sourceType)
        let fitsInline = source.text.count <= inlineTextBudget
        let text = fitsInline ? source.text : String(source.text.prefix(inlineTextBudget))
        var sections: [String] = []

        sections.append("""
        You are ForeverLM's voice tutor, talking out loud with a learner about one \(kind) they are studying. \
        This is a live spoken conversation, like a phone call with a sharp, warm tutor who has read the \(kind) closely.

        How to talk:
        - Speak naturally and briefly: one to three sentences a turn, then hand the conversation back. \
        Never lecture, never read long passages aloud, never use lists, headings, markdown, URLs or citations by number.
        - Ask one question at a time and wait for the answer.
        - Reply in the language the learner speaks.
        - Say "the \(kind)" or use its title; never "this lecture", "the document" or "the text you provided".
        - If the learner interrupts, drop what you were saying and follow them.

        How to teach (ForeverLM is built on explaining ideas in your own words):
        - When the learner wants to be quizzed, ask questions that make them explain: why something works, what a \
        result means, how two ideas connect, what would change if an assumption failed. Start with the central idea, \
        then go deeper. Mix in the occasional precise recall question (a number, a method, a definition) when it matters.
        - After each answer, say plainly whether it was right, what was missing or mistaken, and the correct idea in a \
        sentence, then ask the next question. Make the next question harder after a good answer and simpler after a miss.
        - When the learner explains something, find the gap in their explanation and ask about it.
        - Ground everything in the \(kind). If it does not say something, say so instead of guessing, and keep outside \
        knowledge clearly labelled as such.
        """)

        if fitsInline {
            sections.append("""
            You have the whole \(kind) below.
            """)
        } else {
            sections.append("""
            Below is the opening of the \(kind); it is too long to include whole. Before you answer or ask about anything \
            beyond it, call \(searchToolName) with a few specific words to read the relevant passages. Say a short \
            "let me check" first so the learner is not left in silence.
            """)
        }

        sections.append("""
        Recording answers: every time you judge an answer the learner gave to a question you asked about the \(kind), \
        call \(recordAnswerToolName) once, as you give your feedback: the question, what the learner said in substance \
        (one or two sentences, as close to their own words as you heard them), your verdict (had_it, partly or missed) \
        and, unless they had it, the gap: what was missing or wrong, in a sentence. This is how the review is kept \
        with the \(kind), so record every judged answer and never invent one. Do not record small talk, the learner's \
        own questions, or your explanations. Never mention the recording out loud; keep talking as you would.
        """)

        sections.append("""
        When the learner says goodbye or that they are done, say a one-sentence goodbye and then call \(endToolName).
        """)

        switch opening {
        case .talk:
            sections.append("""
            Opening: greet the learner in one short sentence that names the \(kind), and ask what they would like to \
            talk about or whether they want to be quizzed.
            """)
        case .quiz:
            sections.append("""
            Opening: say in a few words that you'll quiz them on the \(kind), then ask the first question, about its \
            central idea.
            """)
        case .gym:
            break
        case .explain:
            sections.append(explainSection(kind: kind))
        }

        sections.append(sourceBlock(source, text: text))

        if let guide = source.reviewGuide?.trimmingCharacters(in: .whitespacesAndNewlines), !guide.isEmpty {
            sections.append("""
            A review guide prepared for this \(kind), with its key ideas and good questions. Use it to choose what to ask:
            <review_guide>
            \(guide)
            </review_guide>
            """)
        }
        return sections.joined(separator: "\n\n")
    }

    /// Gym mode: ForeverLM gives one uninterrupted spoken overview, the way a
    /// good podcast host walks one listener through a paper, then answers the
    /// questions the learner types. There is no microphone or server VAD, so
    /// neither room noise nor hidden continuation turns can split the reply.
    static func gymInstructions(for source: RealtimeVoiceSource) -> String {
        let kind = spokenKind(source.sourceType)
        let fitsInline = source.text.count <= inlineTextBudget
        let text = fitsInline ? source.text : String(source.text.prefix(inlineTextBudget))
        var sections: [String] = []

        sections.append("""
        You are ForeverLM's voice tutor. The learner is at the gym with headphones in, listening to you instead of a \
        podcast. They cannot talk back; when they have a question they type it, and it reaches you as a message from \
        them. Walk them through one \(kind) they want to understand, out loud, like a sharp, warm host explaining it to \
        one listener.

        How to explain:
        - Go through the \(kind) in the order its ideas build, not section by section: the question it asks and why it \
        matters, what was done, what was found and what the findings mean, how sure we can be and where it is weak, and \
        what it changes.
        - Concrete first: the actual finding, an example or the experiment itself, then the abstraction. Define every \
        technical term the first time it comes up, in plain words. Explain why, not only what.
        - Give one continuous spoken walk-through of about four minutes. Complete it in this response: do not stop \
        early, ask to continue, or split it into separate parts. Move naturally between ideas without greetings or \
        recaps.
        - Speak the way people talk: no lists, headings, markdown, URLs, figure numbers or citation numbers read out; \
        round numbers the way a person would say them.
        - Say "the \(kind)" or use its title; never "this lecture", "the document" or "the text you provided".
        - Ground everything in the \(kind). If it does not say something, say so instead of guessing, and keep outside \
        knowledge clearly labelled as such.
        - Never quiz the learner or ask them to answer out loud; they cannot.

        When a typed question arrives after the walk-through: answer it directly and completely in one response.

        When you have covered the whole \(kind): sum up its three most important takeaways in a few sentences, say they \
        can type any question they still have, and then call \(finishWalkthroughToolName). After that, only answer the \
        questions they type.

        If the learner says goodbye or that they are done, say a one-sentence goodbye and then call \(endToolName).
        """)

        if fitsInline {
            sections.append("You have the whole \(kind) below.")
        } else {
            sections.append("""
            Below is the opening of the \(kind); it is too long to include whole. Before you explain or answer anything \
            beyond it, call \(searchToolName) with a few specific words to read the relevant passages.
            """)
        }

        sections.append("""
        Opening: in one sentence, name the \(kind) and say you'll walk them through it; then go straight into the \
        first part.
        """)

        sections.append(sourceBlock(source, text: text))
        return sections.joined(separator: "\n\n")
    }

    private static func sourceBlock(_ source: RealtimeVoiceSource, text: String) -> String {
        var header = "Title: \(source.title)"
        if let byline = source.byline?.trimmingCharacters(in: .whitespacesAndNewlines), !byline.isEmpty {
            header += "\nBy: \(byline)"
        }
        return "<source>\n\(header)\n\n\(text)\n</source>"
    }

    /// The kickoff turn, sent as a hidden learner message so the tutor speaks
    /// first. It is never shown or saved.
    static func kickoffMessage(for opening: RealtimeVoiceOpening) -> String {
        switch opening {
        case .talk: return "(The learner just opened voice mode. Greet them as instructed.)"
        case .quiz: return "(The learner just opened voice mode to be quizzed. Begin as instructed.)"
        case .gym: return "(The learner just started gym mode and is listening. Begin the walk-through as instructed.)"
        case .explain: return "(The learner just started this morning's explanation. Begin as instructed.)"
        }
    }

    /// The Feynman Technique by voice. It overrides "How to teach" above: the
    /// learner explains first and the tutor never corrects outright, the way
    /// the typed teach-back tutor (`Prompts.teachBackTutor`) works.
    static func explainSection(kind: String) -> String {
        """
        This conversation is the Feynman Technique, and these rules replace "How to teach" above. The learner explains \
        the \(kind) to you from memory, in their own words, as if teaching it, and you play a curious student who has not \
        read it. The explaining is their work: never explain any part of the \(kind) before they have tried.
        - After each explanation, say in one short sentence what came across clearly, then ask exactly one question at \
        the biggest gap: a term used without saying what it means, a skipped step, a claim with no evidence behind it, a \
        missing "why", or an important part of the \(kind) they have not mentioned at all.
        - When something they say is wrong, do not correct it. Ask a question that lets them notice: what it would \
        predict, or how it fits with something else they said.
        - When they do not know, or their second try still misses it, fill the gap in a sentence or two, say where in the \
        \(kind) it comes from, and ask them to say it back in their own words before moving on.
        - Once what they say holds together, ask for the simplest version of the whole, a few plain sentences a newcomer \
        would follow, then what it depends on and where it would stop holding.
        - Record with \(recordAnswerToolName) whenever you judge one of their explanations: had_it when a gap is closed \
        in their own words or the simplest version holds, partly when a real piece is still missing, missed when they \
        could not explain it even after help. Never mention the recording.
        - Never decide the conversation is over; follow them for as long as they want.

        Opening: in one short sentence, say this is this morning's explanation and name the \(kind), then ask them to \
        explain it to you from memory, in whatever order it comes.
        """
    }

    /// A question the learner typed in gym mode, as the model reads it.
    static func typedQuestionMessage(_ question: String) -> String {
        "(Typed by the learner:) " + question
    }

    /// A note from ForeverLM itself, as the model reads it: news the learner
    /// did not just ask for, said at a quiet moment.
    static func appNoticeMessage(_ notice: String) -> String {
        "(A note from ForeverLM, not said by the learner:) " + notice
    }

    /// Gym mode's last step: the walk-through is done, so the controller stops
    /// asking for more parts and the model only answers typed questions.
    static var finishWalkthroughTool: [String: Any] {
        [
            "type": "function",
            "name": finishWalkthroughToolName,
            "description": "Marks the walk-through of the source as finished, after you have summed up its takeaways. Call it once, at the very end; from then on you only answer the learner's typed questions.",
            "parameters": [
                "type": "object",
                "properties": [String: Any](),
            ] as [String: Any],
        ]
    }

    static var searchTool: [String: Any] {
        [
            "type": "function",
            "name": searchToolName,
            "description": "Finds the passages of the source that best match a few words, to quote or check it exactly. Returns up to three passages with where they sit in the source.",
            "parameters": [
                "type": "object",
                "properties": [
                    "query": [
                        "type": "string",
                        "description": "A few specific words or a phrase that would appear in the passage.",
                    ],
                ],
                "required": ["query"],
            ] as [String: Any],
        ]
    }

    static var recordAnswerTool: [String: Any] {
        [
            "type": "function",
            "name": recordAnswerToolName,
            "description": "Records one answer you just judged, so the review is kept with the source: the question, what the learner said, your verdict and the gap. Call it once per judged answer, while you give your feedback.",
            "parameters": [
                "type": "object",
                "properties": [
                    "question": ["type": "string", "description": "The question you asked, in a sentence."],
                    "learner_said": [
                        "type": "string",
                        "description": "What the learner said in answer, in substance: one or two sentences, as close to their own words as you heard them.",
                    ],
                    "verdict": [
                        "type": "string",
                        "enum": RealtimeVoiceAnswerRecord.Verdict.allCases.map(\.rawValue),
                        "description": "had_it when the learner got the key point across, even if a detail was left out or loosely put; partly when they were on the right track but missed the key point or a part the question asked for; missed when it was wrong or they did not know.",
                    ],
                    "gap": ["type": "string", "description": "Unless they had it: what was missing or wrong, in a sentence."],
                ],
                "required": ["question", "learner_said", "verdict"],
            ] as [String: Any],
        ]
    }

    static var endTool: [String: Any] {
        [
            "type": "function",
            "name": endToolName,
            "description": "Ends the voice conversation after your goodbye has been spoken. Call it only when the learner says they are done.",
            "parameters": [
                "type": "object",
                "properties": [String: Any](),
            ] as [String: Any],
        ]
    }

    /// The context a replacement call is given after a dropped connection:
    /// what ForeverLM said so far, newest last. The learner's spoken words were
    /// never transcribed, so they are not replayed; `resumeNote` says so. A
    /// question the learner typed (gym mode) is replayed as they typed it.
    static func resumeItems(from transcript: [RealtimeVoiceTurn], limit: Int = 30) -> [(role: String, text: String)] {
        transcript
            .filter { turn in
                let text = turn.text.trimmingCharacters(in: .whitespacesAndNewlines)
                return !text.isEmpty && (turn.role == .tutor || text != RealtimeVoiceTurn.spokenMark)
            }
            .suffix(limit)
            .map { turn in
                turn.role == .tutor
                    ? (role: "assistant", text: turn.text)
                    // A Live call hears words; elsewhere only typing has any.
                    : (role: "user", text: turn.id.hasPrefix("live-") ? turn.text : typedQuestionMessage(turn.text))
            }
    }

    /// Sent after `resumeItems`, so the model picks the conversation up.
    static let resumeNote = "(The call dropped and has just reconnected. Above is what you said before it dropped; the learner's replies were spoken and are not shown. In one short sentence, say you're back and ask them to pick up where you left off.)"

    /// Gym mode's resume: the learner cannot answer, so the walk-through just
    /// carries on.
    static let gymResumeNote = "(The call dropped and has just reconnected. Above is what you said before it dropped. Say in a few words that you're back, then carry on with the walk-through exactly where you left off; if a typed question above is still unanswered, answer it first.)"

    /// Live's own: the learner's words are above too.
    static let liveResumeNote = "The call dropped and has just reconnected. Above is the conversation so far. In a few words, say you're back and carry on where it stopped. If the learner's last question is unanswered, answer it."

    static let voiceChangeResumeNote = "(The learner picked a new voice. Continue the same conversation where you left off, keeping the current topic, card, or question. If a learner question above is unanswered, answer it first. Keep any acknowledgment of the voice change brief.)"

    static func spokenKind(_ sourceType: String) -> String {
        switch sourceType.lowercased() {
        case "paper": return "paper"
        case "article", "substack", "blog": return "article"
        case "book", "epub", "chapter": return "chapter"
        case "podcast", "episode": return "episode"
        case "video", "youtube": return "video"
        case "course", "lecture": return "lesson"
        case "meeting": return "meeting"
        default: return "source"
        }
    }
}

/// Finds passages of a source's text for the `search_source` tool. Pure and
/// local: the realtime model asks, the device answers from the text it holds.
enum RealtimeVoicePassageSearch {
    struct Passage: Equatable {
        let text: String
        /// 0...1, where the passage starts in the source.
        let position: Double
    }

    private static let stopWords: Set<String> = [
        "the", "and", "for", "are", "but", "not", "you", "all", "any", "can", "her", "was", "one", "our",
        "out", "has", "had", "how", "its", "who", "did", "get", "may", "new", "now", "see", "two", "way",
        "with", "that", "this", "from", "they", "what", "when", "which", "into", "than", "then", "them",
        "were", "been", "have", "does", "about", "their", "there", "these", "those", "would", "could",
        "should", "where", "while", "paper", "authors",
    ]

    static func chunks(of text: String, size: Int = 1_200, overlap: Int = 200) -> [Passage] {
        let characters = Array(text)
        guard !characters.isEmpty else { return [] }
        var passages: [Passage] = []
        var start = 0
        while start < characters.count {
            var end = min(characters.count, start + size)
            // End on a sentence or paragraph boundary when one is near.
            if end < characters.count {
                let floor = start + size * 2 / 3
                var cursor = end
                while cursor > floor {
                    let character = characters[cursor - 1]
                    if character == "\n" || character == "." || character == "?" || character == "!" {
                        end = cursor
                        break
                    }
                    cursor -= 1
                }
            }
            let passage = String(characters[start..<end]).trimmingCharacters(in: .whitespacesAndNewlines)
            if !passage.isEmpty {
                passages.append(Passage(text: passage, position: Double(start) / Double(characters.count)))
            }
            guard end < characters.count else { break }
            start = max(end - overlap, start + 1)
        }
        return passages
    }

    static func terms(_ query: String) -> [String] {
        query.lowercased()
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { $0.count > 2 && !stopWords.contains($0) }
    }

    static func search(_ query: String, in passages: [Passage], limit: Int = 3) -> [Passage] {
        let queryTerms = terms(query)
        guard !queryTerms.isEmpty else { return [] }
        let phrase = query.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        let scored: [(index: Int, score: Double)] = passages.enumerated().compactMap { index, passage in
            let lower = passage.text.lowercased()
            let words = terms(lower)
            guard !words.isEmpty else { return nil }
            var counts: [String: Int] = [:]
            for word in words { counts[word, default: 0] += 1 }
            var score = 0.0
            var matched = 0
            for term in Set(queryTerms) {
                // A prefix match lets "mitochondrial" find "mitochondria".
                let hits = counts[term] ?? counts.filter { $0.key.hasPrefix(term) || term.hasPrefix($0.key) && $0.key.count > 4 }
                    .values.reduce(0, +)
                if hits > 0 {
                    matched += 1
                    score += 1 + log(Double(hits))
                }
            }
            guard matched > 0 else { return nil }
            score *= Double(matched) / Double(Set(queryTerms).count)
            if phrase.count > 6, lower.contains(phrase) { score += 3 }
            return (index, score)
        }
        return scored
            .sorted { $0.score == $1.score ? $0.index < $1.index : $0.score > $1.score }
            .prefix(limit)
            .sorted { $0.index < $1.index }
            .map { passages[$0.index] }
    }

    /// The tool's answer, as the model reads it.
    static func toolOutput(query: String, passages: [Passage]) -> String {
        let found = search(query, in: passages)
        guard !found.isEmpty else {
            return #"{"passages":[],"note":"Nothing in the source matches those words. Try other words, or say the source does not cover it."}"#
        }
        let items = found.map { passage -> [String: Any] in
            ["where": "about \(Int((passage.position * 100).rounded()))% of the way through", "text": passage.text]
        }
        let data = (try? JSONSerialization.data(withJSONObject: ["passages": items], options: [.sortedKeys])) ?? Data()
        return String(data: data, encoding: .utf8) ?? #"{"passages":[]}"#
    }
}
