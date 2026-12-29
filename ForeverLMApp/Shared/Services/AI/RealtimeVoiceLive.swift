import Foundation

// Voice mode on GPT-Live, the model family behind ChatGPT's own voice (product
// owner, 2026-12-29: "Just copy what ChatGPT app has", "Use the best model").
// The Live model listens while it talks and holds the conversation; a second
// model, with ForeverLM's tools, does the looking up (OpenAI calls this
// Responses delegation). The assistant on the iPhone and in the car runs on it;
// a source talk, a card review, Gym Mode and the Mac stay on Realtime.
//
// The rest of the app does not know the difference: `OpenAILiveConversation`
// turns Live's events into the ones `RealtimeVoiceController` already follows.
// Docs: developers.openai.com/api/docs/guides/live-conversations and
// /live-delegation.

/// Which of OpenAI's voice APIs a call is placed with.
enum RealtimeVoiceEngine: Equatable, Sendable {
    case realtime
    case live

    static func engine(forModel model: String) -> Self {
        model.lowercased().hasPrefix("gpt-live") ? .live : .realtime
    }
}

/// The models voice mode runs on, when the learner's account names others than
/// the defaults (`Prefs.ReadAloud.voiceModeModel`, `voiceModeToolModel`).
struct RealtimeVoiceModels: Equatable, Sendable {
    /// What is talked to.
    var voice: String
    /// What runs the tools behind a Live conversation.
    var tools: String

    init(voice: String? = nil, tools: String? = nil) {
        func named(_ value: String?, else fallback: String) -> String {
            let name = (value ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            return name.isEmpty ? fallback : name
        }
        self.voice = named(voice, else: AIModelDefaults.liveVoiceModel)
        self.tools = named(tools, else: AIModelDefaults.liveVoiceToolModel)
    }
}

/// What a conversation needs to run on GPT-Live, beside its Realtime brief:
/// the talking model's short instructions, and the tool model's full ones.
struct RealtimeVoiceLiveBrief: Equatable, Sendable {
    var instructions: String
    var toolInstructions: String

    /// OpenAI takes at most 16,384 tokens of instructions here. Characters
    /// stand in for tokens, low enough for languages that take more of them.
    static let instructionBudget = 36_000

    /// What is added always fits: a long picture of the learner gives way to
    /// it, and of a very long addition its end, the newest part, is kept.
    func adding(_ text: String) -> Self {
        let addition = "\n\n" + String(text.suffix(Self.instructionBudget / 3))
        return Self(
            instructions: String(instructions.prefix(Self.instructionBudget - addition.count)) + addition,
            toolInstructions: toolInstructions + "\n\n" + text
        )
    }
}

/// OpenAI would not open a Live session. The conversation opens on Realtime.
struct OpenAILiveRefusal: LocalizedError, Equatable {
    let status: Int
    let message: String?

    var errorDescription: String? {
        "OpenAI couldn't start a voice session (HTTP \(status))." + (message.map { " \($0)" } ?? "")
    }

    /// The key or the model is what was refused, so asking again is no use.
    var isLasting: Bool { [400, 401, 403, 404].contains(status) }
}

/// GPT-Live's payloads.
enum OpenAILiveWire {
    static let sessionsURL = URL(string: "https://api.openai.com/v1/live/sessions")!

    /// One appended instruction holds 500 tokens at most.
    static let appendBudget = 1_400
    /// Earlier turns a reopened call carries: OpenAI takes 128 messages and
    /// 8,192 tokens.
    static let historyMessages = 60
    static let historyCharacters = 18_000

    static func session(
        models: RealtimeVoiceModels,
        brief: RealtimeVoiceLiveBrief,
        voice: String,
        tools: [[String: Any]],
        history: [(role: String, text: String)],
        opening: String
    ) -> [String: Any] {
        [
            "model": models.voice,
            "instructions": String(brief.instructions.prefix(RealtimeVoiceLiveBrief.instructionBudget)),
            "input": input(history: history, opening: opening),
            "audio": ["output": ["voice": voice]],
            "delegation": [
                "type": "responses",
                "responses": [
                    "model": models.tools,
                    "instructions": brief.toolInstructions,
                    // Someone is waiting on the line for the answer.
                    "reasoning": ["effort": "low"],
                    "tools": tools,
                    "tool_choice": "auto",
                    "parallel_tool_calls": true,
                ] as [String: Any],
            ] as [String: Any],
        ]
    }

    /// What was said before, newest kept, then the app's own word on how to
    /// open.
    static func input(history: [(role: String, text: String)], opening: String) -> [[String: Any]] {
        var kept: [(role: String, text: String)] = []
        var characters = 0
        for item in history.suffix(historyMessages).reversed() {
            characters += item.text.count
            guard characters <= historyCharacters else { break }
            kept.append(item)
        }
        return kept.reversed().map { message(role: $0.role, text: $0.text) }
            + [message(role: "developer", text: opening)]
    }

    private static func message(role: String, text: String) -> [String: Any] {
        [
            "type": "message",
            "role": role,
            "content": [["type": role == "assistant" ? "output_text" : "input_text", "text": text]],
        ]
    }

    static func requestBody(sdp: String, session: [String: Any]) throws -> Data {
        try JSONSerialization.data(
            withJSONObject: ["session": session, "transport": ["type": "webrtc", "sdp": sdp]] as [String: Any],
            options: [.sortedKeys]
        )
    }

    /// The answer's SDP from the 201's body.
    static func answerSDP(from data: Data) -> String? {
        let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        return (object?["transport"] as? [String: Any])?["sdp"] as? String
    }

    /// Words for the talking model during a call (a typed question, a note
    /// from the app), cut into pieces it takes.
    static func instructionPayloads(_ text: String) -> [[String: Any]] {
        var rest = Substring(text)
        var payloads: [[String: Any]] = []
        while !rest.isEmpty {
            payloads.append([
                "type": "session.instructions.append",
                "delegation_id": NSNull(),
                "content": String(rest.prefix(appendBudget)),
            ])
            rest = rest.dropFirst(appendBudget)
        }
        return payloads
    }

    static func functionOutputPayload(callID: String, output: String) -> [String: Any] {
        [
            "type": "response.item.create",
            "item": ["type": "function_call_output", "call_id": callID, "output": output],
        ]
    }

    static let responseCreatePayload: [String: Any] = ["type": "response.create"]
    static let closePayload: [String: Any] = ["type": "session.close"]

    static let interruptInstruction = "The learner pressed Interrupt. Stop talking now, do not finish or repeat that reply, and listen."
}

/// Follows one Live call and says what happened in Realtime's terms. Live
/// sends no event for a reply starting or ending, or for its sound: turns are
/// read off the two transcripts, and speech off the level of the incoming
/// audio, given to `heard` ten times a second. Pure, so it is tested without
/// a call.
struct OpenAILiveConversation {
    typealias Event = RealtimeVoiceServerEvent
    typealias Instant = ContinuousClock.Instant

    /// Quieter than this is silence.
    static let audibleLevel: Float = 0.008
    /// A pause this long ends a reply. It is also how long the microphone
    /// stays off after one on a speaker, so it is kept short.
    static let endingPause: Duration = .milliseconds(700)
    /// Words that never turn into sound close their reply after this.
    static let unheardReplyWait: Duration = .seconds(3)
    /// After Interrupt the reply's sound is off until its words stop coming.
    static let interruptedGap: Duration = .seconds(1)
    static let longestInterruption: Duration = .seconds(8)

    private enum Speaker { case learner, tutor }

    private var speaker: Speaker?
    private var turn = 0
    private var itemID = ""

    private var isSpeaking = false
    private var lastAudible: Instant?
    /// Words of a reply came and its end has not been said.
    private var hasOpenReply = false
    private var lastWords: Instant?
    private var interruptedAt: Instant?

    /// The tool model is at work, so what is being said is not yet its answer.
    private(set) var isDelegating = false
    private var isResponseOpen = false
    private var hasUnsentResults = false
    private var pendingCalls: Set<String> = []

    /// The incoming sound is to stay off: the learner pressed Interrupt.
    var isInterrupted: Bool { interruptedAt != nil }

    // MARK: Events

    struct Step: Equatable {
        var events: [Event] = []
        /// Every result is in and the tool model waits for `response.create`.
        var continuesDelegation = false
    }

    mutating func receive(_ json: [String: Any], at now: Instant) -> Step {
        switch json["type"] as? String {
        case "session.started":
            return Step(events: [.sessionReady])
        case "session.input_transcript.delta":
            guard let delta = json["delta"] as? String, !delta.isEmpty else { return Step() }
            if speaker != .learner { begin(.learner) }
            return Step(events: [.inputTranscriptDelta(itemID: itemID, delta: delta)])
        case "session.output_transcript.delta":
            guard let delta = json["delta"] as? String, !delta.isEmpty else { return Step() }
            lastWords = now
            // Words of the reply that was just stopped are not a new one.
            guard interruptedAt == nil else { return Step() }
            var events: [Event] = []
            if speaker != .tutor {
                begin(.tutor)
                if !isDelegating { events.append(.responseCreated(responseID: itemID)) }
                events.append(.outputItemAdded(itemID: itemID))
            }
            hasOpenReply = true
            events.append(.outputTranscriptDelta(itemID: itemID, delta: delta))
            return Step(events: events)
        case "response.event":
            return receiveDelegated((json["event"] as? [String: Any]) ?? [:])
        case "error":
            let error = json["error"] as? [String: Any]
            return Step(events: [.serverError(
                message: (error?["message"] as? String) ?? "The voice service reported an error."
            )])
        case let type?:
            return Step(events: [.ignored(type: type)])
        case nil:
            return Step()
        }
    }

    private mutating func begin(_ next: Speaker) {
        speaker = next
        turn += 1
        itemID = "live-\(turn)"
    }

    private mutating func receiveDelegated(_ event: [String: Any]) -> Step {
        switch event["type"] as? String {
        case "response.created":
            isResponseOpen = true
            guard !isDelegating else { return Step() }
            isDelegating = true
            return Step(events: [.delegationStarted])
        case "response.output_item.done":
            guard let item = event["item"] as? [String: Any],
                  (item["type"] as? String) == "function_call",
                  let callID = item["call_id"] as? String,
                  let name = item["name"] as? String,
                  pendingCalls.insert(callID).inserted else { return Step() }
            hasUnsentResults = true
            return Step(events: [.functionCallDone(
                callID: callID,
                name: name,
                argumentsJSON: (item["arguments"] as? String) ?? "{}"
            )])
        case "response.completed", "response.failed", "response.incomplete", "response.cancelled":
            isResponseOpen = false
            if hasUnsentResults { return Step(continuesDelegation: takeContinuation()) }
            isDelegating = false
            // Its answer may be on the way in a sentence already being said.
            return Step(events: isSpeaking ? [.responseCreated(responseID: itemID)] : [])
        default:
            return Step()
        }
    }

    /// One tool's result was sent. True when the tool model can go on.
    mutating func answered(_ callID: String) -> Bool {
        pendingCalls.remove(callID)
        return takeContinuation()
    }

    private mutating func takeContinuation() -> Bool {
        guard hasUnsentResults, !isResponseOpen, pendingCalls.isEmpty else { return false }
        hasUnsentResults = false
        return true
    }

    // MARK: Sound

    mutating func heard(level: Float, at now: Instant) -> [Event] {
        if let since = interruptedAt {
            let quietFor = now - max(lastWords ?? since, since)
            if quietFor >= Self.interruptedGap || now - since >= Self.longestInterruption {
                interruptedAt = nil
                speaker = nil
            }
            return []
        }
        if level > Self.audibleLevel {
            lastAudible = now
            guard !isSpeaking else { return [] }
            isSpeaking = true
            return isDelegating
                ? [.outputAudioStarted]
                : [.responseCreated(responseID: itemID), .outputAudioStarted]
        }
        if isSpeaking {
            guard let lastAudible, now - lastAudible >= Self.endingPause else { return [] }
            return endReply(.outputAudioStopped)
        }
        if hasOpenReply, let lastWords, now - lastWords >= Self.unheardReplyWait {
            return endReply(.outputAudioStopped)
        }
        return []
    }

    /// The learner pressed Interrupt.
    mutating func interrupt(at now: Instant) -> [Event] {
        guard isSpeaking || hasOpenReply else { return [] }
        interruptedAt = now
        return endReply(.outputAudioCleared)
    }

    private mutating func endReply(_ ending: Event) -> [Event] {
        isSpeaking = false
        hasOpenReply = false
        return [.responseDone(responseID: itemID, status: "completed", usage: nil), ending]
    }
}
