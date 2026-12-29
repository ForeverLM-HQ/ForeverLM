import Combine
import Foundation
import OSLog

/// What a platform does around a voice call that WebRTC does not: ask for the
/// microphone, on the iPhone take the audio session from narration and other
/// players, and on the Mac say when the default speaker or microphone changes.
/// WebRTC captures, plays and cancels echo itself.
protocol RealtimeVoicePlatformAudio: AnyObject, Sendable {
    /// Throws a learner-readable error when the microphone cannot be used.
    /// `onPreempted` is called if something else takes the audio for good.
    /// `onDevicesChanged` is called when the call should move to other audio
    /// devices that WebRTC will not move it to itself.
    func prepare(
        usesMicrophone: Bool,
        onPreempted: @escaping @Sendable () -> Void,
        onDevicesChanged: @escaping @Sendable () -> Void
    ) async throws
    func finish() async
    /// ForeverLM's voice is coming out of a speaker the microphone can hear
    /// (the iPhone's own, the car's), not headphones. Read for every reply,
    /// since the route can change during a call.
    var microphoneHearsReplies: Bool { get }
}

extension RealtimeVoicePlatformAudio {
    var microphoneHearsReplies: Bool { false }
}

/// One voice conversation on OpenAI Realtime, over WebRTC
/// (`RealtimeVoiceSession`). Shared by the Mac and the iPhone; each passes its
/// platform audio and saves the conversation in `onFinished` the way its typed
/// chats are saved.
///
/// The server runs the conversation, as OpenAI's guide intends: it detects when
/// the learner starts and stops talking, answers on its own, and when the
/// learner talks over a reply it stops the reply and trims what was not heard.
/// On a speaker the microphone can hear, the learner interrupts with a tap
/// instead (`interrupt`): the microphone is held while a reply plays, because
/// what echo cancellation leaves of the reply counts as the learner talking
/// and cuts it off mid-sentence (product owner, 2026-12-29: "It almost never
/// finishes a sentence").
/// The controller only starts the call, answers tool calls, follows the
/// server's events for the status line, and keeps what ForeverLM said for the
/// saved chat. If the call drops (the network, OpenAI's hour limit), another is
/// opened with what ForeverLM had said so far; if that fails, Resume does it.
@MainActor
final class RealtimeVoiceController: ObservableObject {
    private static let logger = Logger(subsystem: "com.foreverlm", category: "RealtimeVoice")
    private static let recoveryDelays: [Double] = [0.5, 2, 5]

    enum Phase: Equatable {
        case idle
        case connecting
        case live
        case reconnecting
        case ending
        case failed
    }

    @Published private(set) var phase: Phase = .idle
    @Published private(set) var statusText = ""
    @Published private(set) var isMicrophoneMuted = false
    @Published private(set) var isTutorWorking = false
    /// What the conversation runs on, once loaded.
    @Published private(set) var brief: RealtimeVoiceBrief?
    /// The title from the moment the conversation is asked for.
    @Published private(set) var title: String?
    /// The one source a source conversation is about; nil for the assistant.
    var source: RealtimeVoiceSource? { brief?.source }
    @Published private(set) var opening: RealtimeVoiceOpening = .talk
    @Published private(set) var voice = RealtimeVoiceDefaults.voice
    @Published private(set) var isChangingVoice = false
    @Published var errorMessage: String?
    /// No OpenAI key yet: the one start failure the learner fixes in place, so
    /// the screen asks for the key instead of showing an error.
    @Published var needsOwnKey = false
    let microphoneLevel = VoiceMicrophoneLevel()

    /// What was said, for the saved chat: ForeverLM's words as the model gave
    /// them with its audio, and the learner's as GPT-Live heard them. On
    /// Realtime a mark stands for each time the learner spoke.
    private(set) var transcript: [RealtimeVoiceTurn] = [] {
        didSet { transcriptFeed.turns = transcript }
    }
    /// The same for the screen, on its own so that each new word redraws only
    /// the transcript and not every view that follows the conversation.
    let transcriptFeed = RealtimeVoiceTranscriptFeed()

    /// Which of OpenAI's voice APIs the call under way is on.
    @Published private(set) var engine: RealtimeVoiceEngine = .realtime
    private var isLive: Bool { engine == .live }
    /// The voices the call under way can speak in.
    var offeredVoices: [String] { RealtimeVoiceDefaults.voices(for: engine) }

    var isActive: Bool { phase != .idle }
    var startedAt: Date?

    /// A conversation that ended with something said in it.
    struct Finished {
        let title: String
        /// The source of a source conversation; nil for the assistant.
        let source: RealtimeVoiceSource?
        /// Every source the conversation read, the source conversation's first.
        let sourceIDs: [String]
        let turns: [RealtimeVoiceTurn]
        let startedAt: Date
        /// The answers the tutor graded (`record_answer`); empty for a talk.
        var answers: [RealtimeVoiceAnswerRecord] = []
        let offerResume: Bool
    }

    /// Called once per conversation in which ForeverLM said anything, after it ends.
    var onFinished: ((Finished) async -> Void)?

    private let platformAudio: RealtimeVoicePlatformAudio
    private let readVoice: @Sendable () async -> String?
    /// How the learner likes to be quizzed (`memory.quiz_style`), read at
    /// each start like the voice, so every call follows the latest.
    private let readQuizStyle: @Sendable () async -> String?
    /// The models the account names, read at each start like the voice.
    private let readModels: @Sendable () async -> RealtimeVoiceModels
    private var models = RealtimeVoiceModels()
    /// The learner's pick, whichever engine offers it; `voice` is what the
    /// call speaks in.
    private var pickedVoice: String?
    /// OpenAI refused this account GPT-Live, so it is not asked again until
    /// the app starts anew.
    private var isLiveRefused = false
    private var learnerQuietTask: Task<Void, Never>?
    /// Live's tool model is at work and its answer has not been spoken yet.
    private var isLookingUp = false
    private var quizStyleBlock = ""
    /// OpenAI fixes the voice for each call. Apply a new pick between turns
    /// by opening a new call with the existing conversation's context.
    private var pendingVoice: String?
    private var session: RealtimeVoiceSession?
    private var lifecycle = UUID()
    private var eventTask: Task<Void, Never>?
    private var recoveryTask: Task<Void, Never>?
    private var hasAudio = false
    /// The microphone and audio coming up while the brief is read
    /// (`startPreparingAudio`); nil once they are up or none were asked for.
    private var audioPreparation: Task<Void, Error>?
    /// The model the call was placed with; usage is recorded under it.
    private(set) var activeModel = RealtimeVoiceDefaults.model
    /// When each step of the call happened, for the log.
    private var timings = RealtimeVoiceTimings()
    /// The pace the live call runs at: the brief's, until a tool starts the
    /// learner recalling (`RealtimeVoicePace.recallToolNames`).
    private var livePace: RealtimeVoicePace = .discussion
    /// One AI Usage row per conversation: every reply's usage carries this.
    private var activityID = "voice-\(UUID().uuidString.lowercased())"

    // Per-call state.
    private var isSpeaking = false
    private var responseInFlight = false
    private var currentOutputItemID: String?
    private var endsAfterReply = false
    /// A tool handed the audio to something that plays by itself (a source's
    /// narration, `RealtimeVoiceListen`): the reply to its answer is the last
    /// thing said, and becomes `endsAfterReply` when that reply begins.
    private var endsAfterToolReply = false
    private var endFallbackTask: Task<Void, Never>?
    /// The audio devices changed while a call was opening; it reopens once live.
    private var devicesChangedWhileConnecting = false
    /// A tool's answer was sent and the reply it asked for has not begun.
    private var awaitingToolReply = false
    /// A reply has begun speaking and its audio has not finished playing.
    private var speechPending = false
    /// The microphone is off because a reply is playing on a speaker it hears.
    private var isHoldingMicrophone = false
    private var microphoneReleaseTask: Task<Void, Never>?
    /// How long after a reply's last word the microphone stays off: the sound
    /// still in the phone's buffer and the room.
    private static let echoTail: Duration = .milliseconds(600)
    /// How long a finished response may take to start playing before the
    /// microphone comes back anyway.
    private static let unplayedReplyWait: Duration = .seconds(3)

    // Typed-only Gym mode (`RealtimeVoiceOpening.gym`), for the whole conversation.
    /// Typed questions waiting for the part being spoken to finish.
    private var queuedQuestions: [String] = []
    /// How many typed questions wait, for the voice screen.
    @Published private(set) var waitingQuestionCount = 0

    /// Notes the toolbox posted (`RealtimeVoiceToolbox.setNoticeHandler`),
    /// waiting for a moment when neither side is talking.
    private var queuedNotices: [String] = []
    /// The learner is speaking: the server heard speech start and not stop.
    private var isLearnerSpeaking = false

    /// `readVoice` answers the learner's voice pick (the synced
    /// `Prefs.ReadAloud.voiceModeVoice`), read at each start so a
    /// change in Settings applies to the next conversation.
    init(
        platformAudio: RealtimeVoicePlatformAudio,
        readVoice: @escaping @Sendable () async -> String?,
        readQuizStyle: @escaping @Sendable () async -> String?,
        readModels: @escaping @Sendable () async -> RealtimeVoiceModels = { RealtimeVoiceModels() }
    ) {
        self.platformAudio = platformAudio
        self.readVoice = readVoice
        self.readQuizStyle = readQuizStyle
        self.readModels = readModels
    }

    // MARK: - Starting and ending

    /// Starts a conversation about one source. `load` reads its text (from disk
    /// or from sync) while the screen already says what is being opened; a
    /// failure to load is shown there like any other.
    func start(
        title: String,
        opening: RealtimeVoiceOpening,
        resumeContext: (@Sendable () async throws -> String)? = nil,
        load: @escaping @Sendable () async throws -> RealtimeVoiceSource
    ) async {
        await start(title: title, opening: opening, status: "Opening \u{201C}\(title)\u{201D}…") {
            let loaded = try await load()
            guard !loaded.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                throw RealtimeVoiceStartError.noText(title)
            }
            let brief = await Task.detached(priority: .userInitiated) {
                RealtimeVoiceBrief.source(loaded, opening: opening)
            }.value
            guard let resumeContext else { return brief }
            let context = try await resumeContext()
            return try brief.resuming(with: context, opening: opening)
        }
    }

    /// Starts any conversation: `load` builds its brief (a source's text, or the
    /// assistant's picture of the learner's day) while the screen says `status`.
    func start(
        title: String,
        opening: RealtimeVoiceOpening = .talk,
        status: String,
        load: @escaping @Sendable () async throws -> RealtimeVoiceBrief
    ) async {
        guard phase == .idle || phase == .failed else { return }
        if phase == .failed { await tearDown() }
        let id = UUID()
        lifecycle = id
        self.title = title
        self.opening = opening
        // Gym mode starts with the microphone off: the gym is loud and the
        // learner types instead. Every other conversation starts listening.
        isMicrophoneMuted = opening == .gym
        queuedQuestions = []
        waitingQuestionCount = 0
        queuedNotices = []
        pendingVoice = nil
        isChangingVoice = false
        isLearnerSpeaking = false
        brief = nil
        transcript = []
        errorMessage = nil
        needsOwnKey = false
        startedAt = Date()
        activityID = "voice-\(UUID().uuidString.lowercased())"
        timings = RealtimeVoiceTimings()
        phase = .connecting
        statusText = status
        // The microphone and audio come up while the brief is read, not after:
        // on the Mac a Bluetooth headset takes 0.7 to 3 seconds to settle in
        // its call mode (`MacCallMicrophoneHold`), and the brief reads the
        // library. With no key the screen asks for one first and nothing
        // opens yet.
        if await Self.hasOwnKey() { startPreparingAudio() }
        let loaded: RealtimeVoiceBrief
        do {
            loaded = try await load()
        } catch {
            guard lifecycle == id else { return }
            await settleAudioPreparation()
            fail(error.localizedDescription)
            return
        }
        timings.mark(.briefReady)
        // Together: each may wait a moment on iCloud.
        async let readingVoice = readVoice()
        async let readingQuizStyle = readQuizStyle()
        async let readingModels = readModels()
        let chosenVoice = await readingVoice
        let quizStyle = await readingQuizStyle
        let chosenModels = await readingModels
        guard lifecycle == id else { return }
        pickedVoice = chosenVoice
        models = chosenModels
        quizStyleBlock = QuizStylePrompt.block(quizStyle) ?? ""
        brief = loaded
        livePace = loaded.pace
        loaded.toolbox.setNoticeHandler { [weak self] notice in
            Task { @MainActor in self?.post(notice, lifecycle: id) }
        }
        await begin()
    }

    /// Resume after a failure: a fresh call that carries what ForeverLM said.
    func resume() async {
        guard phase == .failed, brief != nil else { return }
        await tearDown()
        await begin()
    }

    func resumeAfterKey() async {
        needsOwnKey = false
        guard brief != nil else { return }
        await begin()
    }

    func cancelKeyPrompt() {
        needsOwnKey = false
        brief = nil
        title = nil
    }

    /// Ends the conversation and hands what was said to `onFinished`.
    func end(offerResume: Bool = false) async {
        guard phase != .idle, phase != .ending else { return }
        phase = .ending
        statusText = "Ending…"
        if speechPending, let itemID = currentOutputItemID,
           let index = transcript.lastIndex(where: { $0.id == itemID }) {
            transcript[index].wasInterrupted = true
        }
        await tearDown()
        isTutorWorking = false
        microphoneLevel.set(0)
        let finishedBrief = brief
        if let finishedBrief, let startedAt,
           transcript.contains(where: { $0.role == .tutor && !$0.text.isEmpty }) {
            let sourceIDs = await finishedBrief.toolbox.openedSourceIDs()
            let answers = await finishedBrief.toolbox.recordedAnswers()
            await onFinished?(Finished(
                title: finishedBrief.title,
                source: finishedBrief.source,
                sourceIDs: sourceIDs,
                turns: transcript.filter { !$0.text.isEmpty },
                startedAt: startedAt,
                answers: answers,
                offerResume: offerResume
            ))
        }
        statusText = ""
        phase = .idle
        // A promised narration or replacement voice can take over once the
        // controller is idle and the ended conversation has been saved.
        await finishedBrief?.toolbox.conversationEnded()
    }

    /// A question or an answer the learner typed (the iPhone's typing field). It is asked at once when
    /// ForeverLM is quiet, or after the part it is saying ends, so a part is
    /// never cut off mid-sentence. It is saved in the chat as typed.
    func ask(_ question: String) {
        let text = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, phase == .live || phase == .connecting || phase == .reconnecting else { return }
        transcript.append(RealtimeVoiceTurn(
            id: "typed-\(UUID().uuidString)",
            role: .learner,
            text: text
        ))
        queuedQuestions.append(text)
        waitingQuestionCount = queuedQuestions.count
        advanceIfQuiet()
    }

    /// A note from the toolbox for the learner: said now if the call is
    /// quiet, or after what is being said. One from an earlier call is dropped.
    private func post(_ notice: String, lifecycle id: UUID) {
        let text = notice.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, lifecycle == id,
              phase == .live || phase == .connecting || phase == .reconnecting else { return }
        queuedNotices.append(text)
        advanceIfQuiet()
    }

    func toggleMicrophoneMuted() {
        // Gym mode negotiated no microphone track; keep that contract even if
        // a stale UI action reaches the controller.
        guard opening != .gym else { return }
        isMicrophoneMuted.toggle()
        applyMicrophone()
        if isMicrophoneMuted { microphoneLevel.set(0) }
        if phase == .live, !isSpeaking, !responseInFlight {
            statusText = isMicrophoneMuted ? "Muted" : "Listening"
        }
    }

    /// Stops what ForeverLM is saying, so the learner can talk: the tap that
    /// stands in for talking over it on a speaker.
    func interrupt() {
        guard phase == .live, isSpeaking, let session else { return }
        if let itemID = currentOutputItemID,
           let index = transcript.lastIndex(where: { $0.id == itemID }) {
            transcript[index].wasInterrupted = true
        }
        do {
            try session.interruptReply()
        } catch {
            Self.logger.error("Interrupting failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    // MARK: - The microphone during a reply

    private func applyMicrophone() {
        session?.setMicrophoneMuted(isMicrophoneMuted || isHoldingMicrophone)
    }

    private func holdMicrophone() {
        guard opening != .gym, platformAudio.microphoneHearsReplies else { return }
        microphoneReleaseTask?.cancel()
        microphoneReleaseTask = nil
        isHoldingMicrophone = true
        applyMicrophone()
    }

    private func releaseMicrophone(after delay: Duration) {
        guard isHoldingMicrophone else { return }
        microphoneReleaseTask?.cancel()
        microphoneReleaseTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled, let self else { return }
            self.microphoneReleaseTask = nil
            self.isHoldingMicrophone = false
            self.applyMicrophone()
        }
    }

    func changeVoice(to picked: String, save: (String) async throws -> Void) async {
        guard phase == .live, !isChangingVoice, picked != voice,
              offeredVoices.contains(picked) else { return }
        let conversation = activityID
        isChangingVoice = true
        do {
            try await save(picked)
        } catch {
            guard activityID == conversation else { return }
            isChangingVoice = false
            if isActive { errorMessage = "Couldn't save the voice. \(error.localizedDescription)" }
            return
        }
        guard activityID == conversation else { return }
        if phase == .failed {
            pickedVoice = picked
            voice = picked
            isChangingVoice = false
            return
        }
        guard phase == .live || phase == .reconnecting else {
            isChangingVoice = false
            return
        }
        pendingVoice = picked
        advanceIfQuiet()
    }

    private func begin() async {
        guard brief != nil else { return }
        let id = UUID()
        lifecycle = id
        errorMessage = nil
        needsOwnKey = false
        phase = .connecting
        statusText = "Connecting…"
        resetCallState()

        // Voice mode runs on the learner's own OpenAI key alone (product owner,
        // 2026-11-15), so with none the screen asks for it before anything else.
        let hasKey = await Self.hasOwnKey()
        guard lifecycle == id else { return }
        guard hasKey else {
            needsOwnKey = true
            phase = .idle
            statusText = ""
            return
        }

        do {
            if !hasAudio { startPreparingAudio() }
            try await waitForAudio()
            timings.mark(.audioReady)
            guard lifecycle == id else { return }
            devicesChangedWhileConnecting = false
            try await connect(isResume: !transcript.isEmpty, lifecycleID: id)
        } catch {
            guard lifecycle == id else { return }
            fail(Self.message(for: error))
            return
        }
        guard lifecycle == id else { return }
        phase = .live
        if statusText == "Connecting…" { statusText = "Listening" }
        timings.mark(.callOpen)
        Self.logger.info("Voice live: \(self.brief?.source?.id ?? "assistant", privacy: .public)")
        reopenIfDevicesChangedWhileConnecting()
    }

    /// Places the call with the whole session on it and starts the
    /// conversation: a fresh one with its kickoff, a resumed one with what
    /// ForeverLM had said.
    private func connect(isResume: Bool, voiceChanged: Bool = false, lifecycleID: UUID) async throws {
        guard let brief else { return }
        if let live = brief.live, !isLiveRefused, opening != .gym,
           RealtimeVoiceEngine.engine(forModel: models.voice) == .live {
            do {
                try await connectLive(live, isResume: isResume, voiceChanged: voiceChanged, lifecycleID: lifecycleID)
                return
            } catch let error where !(error is URLError) && !(error is CancellationError) {
                // Voice works all the same, on the model it ran on before.
                guard lifecycle == lifecycleID else { return }
                if let refusal = error as? OpenAILiveRefusal, refusal.isLasting { isLiveRefused = true }
                Self.logger.error("GPT-Live did not open, using Realtime: \(error.localizedDescription, privacy: .public)")
            }
        }
        engine = .realtime
        voice = RealtimeVoiceDefaults.resolvedVoice(pickedVoice)
        let instructions = brief.instructions + quizStyleBlock
        let configuration = OpenAIRealtimeWire.sessionConfiguration(
            instructions: instructions,
            tools: brief.toolbox.toolDefinitions + [RealtimeVoiceTutor.endTool]
                + (opening == .gym ? [RealtimeVoiceTutor.finishWalkthroughTool] : []),
            voice: voice,
            pace: livePace == .recall ? .recall : brief.pace,
            typedOnly: opening == .gym
        )
        let namedModel = RealtimeVoiceEngine.engine(forModel: models.voice) == .realtime ? models.voice : RealtimeVoiceDefaults.model
        let call = try ManagedAI.realtimeVoiceCall(model: namedModel)
        activeModel = call.model
        timings.instructionCharacters = instructions.count
        let session = makeSession()
        let stream = try await session.connect(
            call: call,
            session: ManagedAI.realtimeCallSession(model: call.model, session: configuration),
            includesMicrophone: opening != .gym,
            microphoneMuted: isMicrophoneMuted
        )
        guard lifecycle == lifecycleID else {
            session.close()
            return
        }
        self.session = session
        isLearnerSpeaking = false
        startEventLoop(stream, lifecycleID: lifecycleID)

        if isResume {
            for item in RealtimeVoiceTutor.resumeItems(from: transcript) {
                try session.createMessage(role: item.role, text: item.text)
            }
            // Questions typed while the call was down are in the replay above.
            queuedQuestions = []
            waitingQuestionCount = 0
            let note: String
            if voiceChanged {
                note = RealtimeVoiceTutor.voiceChangeResumeNote
            } else {
                note = opening == .gym ? RealtimeVoiceTutor.gymResumeNote : RealtimeVoiceTutor.resumeNote
            }
            try session.createMessage(role: "user", text: note)
        } else {
            try session.createMessage(role: "user", text: brief.kickoff)
        }
        try session.createResponse()
        timings.mark(.replyRequested)
    }

    private func makeSession() -> RealtimeVoiceSession {
        let level = microphoneLevel
        return RealtimeVoiceSession(onMicrophoneLevel: { [weak self] value in
            Task { @MainActor in
                guard let self else { return }
                level.set(self.isMicrophoneMuted ? 0 : value)
            }
        })
    }

    /// The same on GPT-Live, which takes what was said before and how to open
    /// with the call itself, and speaks first on its own.
    private func connectLive(
        _ live: RealtimeVoiceLiveBrief,
        isResume: Bool,
        voiceChanged: Bool,
        lifecycleID: UUID
    ) async throws {
        guard let brief else { return }
        let liveVoice = RealtimeVoiceDefaults.resolvedVoice(pickedVoice, among: RealtimeVoiceDefaults.liveVoices)
        let call = try ManagedAI.realtimeVoiceCall(model: models.voice)
        let opening: String
        if !isResume {
            opening = brief.kickoff
        } else {
            opening = voiceChanged ? RealtimeVoiceTutor.voiceChangeResumeNote : RealtimeVoiceTutor.liveResumeNote
        }
        let payload = OpenAILiveWire.session(
            models: models,
            brief: quizStyleBlock.isEmpty ? live : live.adding(quizStyleBlock),
            voice: liveVoice,
            tools: brief.toolbox.toolDefinitions + [RealtimeVoiceTutor.endTool],
            history: isResume ? RealtimeVoiceTutor.resumeItems(from: transcript, limit: OpenAILiveWire.historyMessages) : [],
            opening: opening
        )
        timings.instructionCharacters = live.instructions.count
        let session = makeSession()
        let stream = try await session.connect(
            call: call,
            engine: .live,
            session: payload,
            includesMicrophone: true,
            microphoneMuted: isMicrophoneMuted
        )
        guard lifecycle == lifecycleID else {
            session.close()
            return
        }
        self.session = session
        engine = .live
        voice = liveVoice
        activeModel = call.model
        isLearnerSpeaking = false
        if isResume {
            // Questions typed while the call was down went along above.
            queuedQuestions = []
            waitingQuestionCount = 0
        }
        startEventLoop(stream, lifecycleID: lifecycleID)
        timings.mark(.replyRequested)
    }

    private static func hasOwnKey() async -> Bool {
        await Task.detached(priority: .userInitiated) {
            ManagedAI.ownOpenAIVoiceKey != nil
        }.value
    }

    /// Brings the microphone and audio up in the background, once.
    private func startPreparingAudio() {
        guard !hasAudio, audioPreparation == nil else { return }
        let usesMicrophone = opening != .gym
        audioPreparation = Task { @MainActor [weak self] in
            guard let self else { return }
            try await self.platformAudio.prepare(
                usesMicrophone: usesMicrophone,
                onPreempted: { [weak self] in
                    Task { @MainActor in await self?.end() }
                },
                onDevicesChanged: { [weak self] in
                    Task { @MainActor in self?.audioDevicesChanged() }
                }
            )
            self.hasAudio = true
        }
    }

    /// Waits for audio coming up in the background; throws its failure (no
    /// microphone access).
    private func waitForAudio() async throws {
        guard let pending = audioPreparation else { return }
        defer { audioPreparation = nil }
        try await pending.value
    }

    /// Waits for audio coming up in the background, whatever came of it, so
    /// a conversation that ends first still lets go of what it brought up.
    private func settleAudioPreparation() async {
        try? await waitForAudio()
    }

    private func tearDown() async {
        lifecycle = UUID()
        recoveryTask?.cancel()
        recoveryTask = nil
        eventTask?.cancel()
        eventTask = nil
        endFallbackTask?.cancel()
        endFallbackTask = nil
        session?.close()
        session = nil
        await settleAudioPreparation()
        if hasAudio {
            hasAudio = false
            await platformAudio.finish()
        }
        resetCallState()
    }

    private func fail(_ message: String) {
        Self.logger.error("Voice failed: \(message, privacy: .public)")
        errorMessage = message
        phase = .failed
        statusText = ""
        isTutorWorking = false
        microphoneLevel.set(0)
        recoveryTask?.cancel()
        recoveryTask = nil
        eventTask?.cancel()
        eventTask = nil
        session?.close()
        session = nil
        if hasAudio {
            hasAudio = false
            let platformAudio = self.platformAudio
            Task { await platformAudio.finish() }
        }
    }

    private func resetCallState() {
        isSpeaking = false
        responseInFlight = false
        currentOutputItemID = nil
        endsAfterReply = false
        endsAfterToolReply = false
        endFallbackTask?.cancel()
        endFallbackTask = nil
        isTutorWorking = false
        awaitingToolReply = false
        speechPending = false
        microphoneReleaseTask?.cancel()
        microphoneReleaseTask = nil
        isHoldingMicrophone = false
        learnerQuietTask?.cancel()
        learnerQuietTask = nil
        isLookingUp = false
    }

    static func message(for error: Error) -> String {
        if let service = error as? ManagedAI.ServiceError {
            return service.message
        }
        if let urlError = error as? URLError {
            switch urlError.code {
            case .notConnectedToInternet, .networkConnectionLost, .dataNotAllowed:
                return "You're offline. Voice needs an internet connection."
            case .timedOut:
                return "The voice service took too long to answer. Try again."
            default:
                break
            }
        }
        return error.localizedDescription
    }

    // MARK: - Recovery

    private func scheduleRecovery(after message: String, status: String = "Reconnecting…") {
        guard phase == .live, recoveryTask == nil else { return }
        Self.logger.notice("Voice call reopening: \(message, privacy: .public)")
        if speechPending, let itemID = currentOutputItemID,
           let index = transcript.lastIndex(where: { $0.id == itemID }) {
            transcript[index].wasInterrupted = true
        }
        phase = .reconnecting
        statusText = status
        recoveryTask = Task { @MainActor [weak self] in
            await self?.recover()
        }
    }

    private func recover() async {
        let id = UUID()
        lifecycle = id
        var voiceChanged = false
        for (attempt, delay) in Self.recoveryDelays.enumerated() {
            eventTask?.cancel()
            eventTask = nil
            session?.close()
            session = nil
            resetCallState()
            if attempt > 0 { statusText = "Reconnecting (try \(attempt + 1))…" }
            try? await Task.sleep(for: .milliseconds(Int(delay * 1_000)))
            guard lifecycle == id, phase == .reconnecting else { return }
            if let pendingVoice {
                pickedVoice = pendingVoice
                self.pendingVoice = nil
                isChangingVoice = false
                voiceChanged = true
            }
            do {
                devicesChangedWhileConnecting = false
                try await connect(isResume: true, voiceChanged: voiceChanged, lifecycleID: id)
                guard lifecycle == id else { return }
                recoveryTask = nil
                phase = .live
                statusText = "Listening"
                errorMessage = nil
                reopenIfDevicesChangedWhileConnecting()
                return
            } catch {
                guard lifecycle == id else { return }
                if let service = error as? ManagedAI.ServiceError,
                   service.isInvalidSession || service.code == "realtime_daily_limit"
                    || service.code == "company_spend_cap_reached" || service.isAccountDisabled {
                    recoveryTask = nil
                    fail(service.message)
                    return
                }
                Self.logger.error("Voice reconnect attempt \(attempt + 1) failed: \(error.localizedDescription, privacy: .public)")
            }
        }
        recoveryTask = nil
        fail("The voice connection dropped and could not come back. Resume to keep going.")
    }

    /// The Mac's default speaker or microphone changed: AirPods put in, taken
    /// out, or switched over from the iPhone. WebRTC on the Mac plays and
    /// records on the devices that were the default when the call opened and
    /// never follows a change (its iPhone audio follows the route itself), so
    /// the call is reopened on the new ones, carrying what ForeverLM said, the
    /// way a dropped call is.
    private func audioDevicesChanged() {
        switch phase {
        case .live:
            scheduleRecovery(after: "the default audio devices changed", status: "Switching audio…")
        case .connecting, .reconnecting:
            devicesChangedWhileConnecting = true
        case .idle, .ending, .failed:
            break
        }
    }

    private func reopenIfDevicesChangedWhileConnecting() {
        guard devicesChangedWhileConnecting else { return }
        devicesChangedWhileConnecting = false
        audioDevicesChanged()
    }

    // MARK: - Server events

    private func startEventLoop(_ stream: AsyncStream<RealtimeVoiceServerEvent>, lifecycleID: UUID) {
        eventTask?.cancel()
        eventTask = Task { @MainActor [weak self] in
            var lastError: String?
            for await event in stream {
                guard let self, self.lifecycle == lifecycleID else { return }
                if case .serverError(let message) = event { lastError = message }
                await self.handle(event)
            }
            // The stream finished: the call is gone.
            guard let self, self.lifecycle == lifecycleID, !Task.isCancelled else { return }
            self.scheduleRecovery(after: lastError ?? "call ended")
        }
    }

    private func handle(_ event: RealtimeVoiceServerEvent) async {
        switch event {
        case .sessionReady, .ignored:
            break

        case .speechStarted:
            isLearnerSpeaking = true
            // Over WebRTC the server stops a reply the learner talks over and
            // trims what was not heard; the controller only follows along.
            if let itemID = currentOutputItemID, isSpeaking,
               let index = transcript.lastIndex(where: { $0.id == itemID }) {
                transcript[index].wasInterrupted = true
            }
            statusText = "Listening"

        case .speechStopped(let itemID):
            isLearnerSpeaking = false
            timings.learnerStopped()
            transcript.append(RealtimeVoiceTurn(
                id: itemID.isEmpty ? "learner-\(UUID().uuidString)" : itemID,
                role: .learner,
                text: RealtimeVoiceTurn.spokenMark
            ))
            isTutorWorking = true
            statusText = "Thinking"

        case .responseCreated:
            responseInFlight = true
            isLookingUp = false
            timings.mark(.replyCreated)
            // The reply that says a narration is starting has begun: the
            // conversation ends when it has played, as after a goodbye.
            if awaitingToolReply, endsAfterToolReply {
                endsAfterToolReply = false
                endsAfterReply = true
            }
            awaitingToolReply = false
            isTutorWorking = true
            if !isSpeaking { statusText = "Thinking" }

        case .outputItemAdded(let itemID):
            currentOutputItemID = itemID
            speechPending = true
            // Before its first sound. A learner already talking again is
            // heard out: the server stops this reply for them.
            if !isLearnerSpeaking { holdMicrophone() }
            if !transcript.contains(where: { $0.id == itemID }) {
                transcript.append(RealtimeVoiceTurn(id: itemID, role: .tutor, text: ""))
            }

        case .outputAudioStarted:
            isSpeaking = true
            holdMicrophone()
            isTutorWorking = false
            statusText = "Speaking"
            timings.mark(.replyAudible)
            if let line = timings.takeReport() {
                Self.logger.notice("\(line, privacy: .public)")
            }

        case .outputAudioStopped, .outputAudioCleared:
            isSpeaking = false
            speechPending = false
            // Live says a reply has ended only after a silence of its own.
            releaseMicrophone(after: isLive ? .milliseconds(100) : Self.echoTail)
            if responseInFlight || (isLookingUp && !endsAfterReply) {
                statusText = "Thinking"
                isTutorWorking = true
            } else {
                isTutorWorking = false
                statusText = isMicrophoneMuted ? "Muted" : "Listening"
                if endsAfterReply, isLive {
                    // A pause inside the goodbye looks the same as its end.
                    scheduleEndFallback(after: 1.5)
                } else if endsAfterReply {
                    await end()
                } else if event == .outputAudioStopped {
                    // A part played to its end (not cut off by the learner):
                    // Gym mode asks the oldest typed question. Its opening is
                    // one complete response, not a chain of hidden turns.
                    advanceIfQuiet()
                }
            }

        case .inputTranscriptDone(let itemID, let text):
            // Kept for the saved chat; the learner's words are never shown
            // while talking.
            let said = text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !said.isEmpty,
                  let index = transcript.lastIndex(where: { $0.id == itemID && $0.role == .learner }) else { return }
            transcript[index].text = said

        case .inputTranscriptDelta(let itemID, let delta):
            learnerSaid(delta, itemID: itemID)

        case .delegationStarted:
            isLookingUp = true
            isTutorWorking = true
            if !isSpeaking { statusText = "Thinking" }

        case .outputTranscriptDelta(let itemID, let delta):
            guard let index = transcript.lastIndex(where: { $0.id == itemID }) else { return }
            transcript[index].text += delta

        case .outputTranscriptDone(let itemID, let text):
            guard let index = transcript.lastIndex(where: { $0.id == itemID }) else { return }
            let final = text.trimmingCharacters(in: .whitespacesAndNewlines)
            if !final.isEmpty { transcript[index].text = final }

        case .functionCallDone(let callID, let name, let argumentsJSON):
            if isLive {
                // Live goes on talking and listening meanwhile, so its events
                // must not wait for the tool.
                Task { await runTool(callID: callID, name: name, argumentsJSON: argumentsJSON) }
            } else {
                await runTool(callID: callID, name: name, argumentsJSON: argumentsJSON)
            }

        case .responseDone(_, let status, let usage):
            responseInFlight = false
            if let usage {
                ManagedAI.reportRealtimeVoiceUsage(
                    usage,
                    model: activeModel,
                    sourceTitle: brief?.source?.title ?? title,
                    activityID: activityID
                )
            }
            if status == "failed" {
                errorMessage = "ForeverLM couldn't answer that. Say it again."
            }
            if !isSpeaking {
                isTutorWorking = false
                statusText = isMicrophoneMuted ? "Muted" : "Listening"
                // A reply that never plays must not leave the microphone off.
                if microphoneReleaseTask == nil {
                    releaseMicrophone(after: status == "completed" ? Self.unplayedReplyWait : Self.echoTail)
                }
            }
            if endsAfterReply {
                scheduleEndFallback(after: isSpeaking ? 10 : 2.5)
            } else if !speechPending {
                // Nothing left to play (a tool call alone, or audio that
                // already finished): move on now. Otherwise the audio's end
                // moves on.
                advanceIfQuiet()
            }

        case .serverError(let message):
            // A call-ending error arrives here too, just before the stream
            // finishes, and recovery takes it. Request-scoped ones are shown.
            guard phase == .live else { return }
            errorMessage = message
        }
    }

    /// The learner's words on a Live call. It says nothing when they stop, so
    /// they count as talking until no word has come for a moment.
    private func learnerSaid(_ words: String, itemID: String) {
        if let index = transcript.lastIndex(where: { $0.id == itemID }) {
            transcript[index].text += words
        } else {
            transcript.append(RealtimeVoiceTurn(id: itemID, role: .learner, text: words))
        }
        isLearnerSpeaking = true
        learnerQuietTask?.cancel()
        learnerQuietTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(1_200))
            guard !Task.isCancelled, let self else { return }
            self.isLearnerSpeaking = false
            self.timings.learnerStopped()
            self.advanceIfQuiet()
        }
    }

    /// The goodbye ends the conversation when its audio has played
    /// (`output_audio_buffer.stopped`). If that never comes, or came before
    /// the goodbye's response finished, the conversation still ends after `seconds`.
    private func scheduleEndFallback(after seconds: Double) {
        endFallbackTask?.cancel()
        endFallbackTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(Int(seconds * 1_000)))
            guard !Task.isCancelled, let self, self.endsAfterReply, !self.isSpeaking else { return }
            await self.end()
        }
    }

    /// When ForeverLM is quiet: the oldest typed question is asked (gym
    /// mode), else a note the toolbox posted is said once the learner is
    /// quiet too. Otherwise the conversation waits for the learner.
    private func advanceIfQuiet() {
        guard phase == .live, let session, !isSpeaking, !responseInFlight, !awaitingToolReply, !endsAfterReply else {
            return
        }
        if pendingVoice != nil, !speechPending, !isLearnerSpeaking, !isTutorWorking, !endsAfterToolReply {
            scheduleRecovery(after: "the learner picked a new voice", status: "Changing voice…")
            return
        }
        do {
            if !queuedQuestions.isEmpty {
                let question = queuedQuestions.removeFirst()
                waitingQuestionCount = queuedQuestions.count
                try session.createMessage(role: "user", text: RealtimeVoiceTutor.typedQuestionMessage(question))
            } else if !queuedNotices.isEmpty, !isLearnerSpeaking, !isTutorWorking {
                let notice = queuedNotices.removeFirst()
                try session.createMessage(role: "user", text: RealtimeVoiceTutor.appNoticeMessage(notice))
            } else {
                return
            }
            try session.createResponse()
            isTutorWorking = true
            statusText = "Thinking"
        } catch {
            Self.logger.error("Gym mode could not go on: \(error.localizedDescription, privacy: .public)")
        }
    }

    private func runTool(callID: String, name: String, argumentsJSON: String) async {
        let output: String
        var asksForReply = true
        guard let session else { return }
        if name == RealtimeVoiceTutor.endToolName {
            output = #"{"ok":true}"#
            asksForReply = false
            endsAfterReply = true
            // The goodbye may already have been said.
            if isLive { scheduleEndFallback(after: 2.5) }
        } else if name == RealtimeVoiceTutor.finishWalkthroughToolName {
            output = #"{"ok":true}"#
            asksForReply = false
        } else if let toolbox = brief?.toolbox {
            isTutorWorking = true
            let clock = ContinuousClock()
            let began = clock.now
            output = await toolbox.run(name: name, argumentsJSON: argumentsJSON)
            Self.logger.notice("Voice timing: tool \(name, privacy: .public) took \(RealtimeVoiceTimings.milliseconds(clock.now - began)) ms, \(output.utf8.count) bytes")
            timings.toolAnswered()
            if name == RealtimeVoiceListen.toolName, RealtimeVoiceListen.isStarting(output) {
                endsAfterToolReply = true
            }
            // A new voice is a new conversation: this one ends on the
            // sentence that says so.
            if name == RealtimeVoiceChange.toolName, RealtimeVoiceChange.isChanging(output) {
                endsAfterToolReply = true
            }
        } else {
            output = #"{"error":"Unknown tool."}"#
        }
        // The call may have been reopened while the tool ran; the new one
        // never asked for this.
        guard self.session === session else { return }
        if RealtimeVoicePace.recallToolNames.contains(name), livePace != .recall, opening != .gym {
            // The learner is about to recall answers: a pause to think must
            // not end their turn for the rest of this call (and a reopened one).
            livePace = .recall
            try? session.updatePace(.recall)
        }
        if asksForReply { awaitingToolReply = true }
        do {
            try session.createFunctionOutput(callID: callID, output: output)
            if asksForReply { try session.createResponse() }
        } catch {
            Self.logger.error("Tool output failed: \(error.localizedDescription, privacy: .public)")
            // An answer too large to send is answered with a short refusal, so
            // the model is never left waiting on its tool.
            try? session.createFunctionOutput(callID: callID, output: #"{"error":"That was too long to read out. Ask for something narrower."}"#)
            if asksForReply { try? session.createResponse() }
        }
    }
}

/// What has been said, for the voice screen to show as it is said.
@MainActor
final class RealtimeVoiceTranscriptFeed: ObservableObject {
    @Published fileprivate(set) var turns: [RealtimeVoiceTurn] = []

    /// The turns with words in them.
    var shown: [RealtimeVoiceTurn] {
        turns.filter { !$0.text.isEmpty && $0.text != RealtimeVoiceTurn.spokenMark }
    }
}

enum RealtimeVoiceStartError: LocalizedError {
    case noText(String)

    var errorDescription: String? {
        switch self {
        case .noText(let title):
            return "\u{201C}\(title)\u{201D} has no text on this device yet, so there is nothing to talk about."
        }
    }
}

/// When each step of a voice call happened, written to the unified log as
/// "Voice timing: …" lines (`log show --predicate 'category == "RealtimeVoice"'`),
/// so the next slow call says where its time went instead of being guessed:
/// for a start, reading the brief, bringing the audio up, placing the call,
/// and the first word; for each turn, from the learner's last word to the
/// reply being made and to it being heard.
struct RealtimeVoiceTimings {
    enum Step: Equatable {
        case briefReady
        case audioReady
        case callOpen
        case replyRequested
        case replyCreated
        case replyAudible
    }

    private let clock = ContinuousClock()
    private let started: ContinuousClock.Instant
    private var marks: [Step: ContinuousClock.Instant] = [:]
    /// The opening's report has been written; reports after it are turns.
    private var reportedStart = false
    private var learnerStoppedAt: ContinuousClock.Instant?
    private var toolsInTurn = 0
    /// The size of the instructions the call opened with.
    var instructionCharacters = 0

    init() {
        started = clock.now
    }

    mutating func mark(_ step: Step) {
        if step == .replyCreated, marks[.replyCreated] != nil { return }
        marks[step] = clock.now
    }

    mutating func learnerStopped() {
        learnerStoppedAt = clock.now
        marks[.replyCreated] = nil
        toolsInTurn = 0
    }

    mutating func toolAnswered() {
        toolsInTurn += 1
    }

    /// The line for the reply that just became audible, once: the opening's
    /// (from the tap) the first time, then each turn's (from the learner's
    /// last word). Nil for a reply no learner turn asked for (a tool's
    /// follow-up whose turn was already reported, a notice).
    mutating func takeReport() -> String? {
        guard let audible = marks[.replyAudible] else { return nil }
        defer {
            marks[.replyAudible] = nil
            marks[.replyCreated] = nil
        }
        func ms(_ from: ContinuousClock.Instant?, _ to: ContinuousClock.Instant?) -> String {
            guard let from, let to else { return "?" }
            return "\(Self.milliseconds(to - from))"
        }
        if !reportedStart {
            reportedStart = true
            return "Voice timing: start \(ms(started, audible)) ms to the first word"
                + " (brief \(ms(started, marks[.briefReady])), audio \(ms(started, marks[.audioReady])),"
                + " call open \(ms(started, marks[.callOpen])), reply made \(ms(marks[.replyRequested], marks[.replyCreated])),"
                + " heard \(ms(marks[.replyRequested], audible)) after asking; instructions \(instructionCharacters) chars)"
        }
        guard let stopped = learnerStoppedAt else { return nil }
        learnerStoppedAt = nil
        let tools = toolsInTurn == 0 ? "" : ", \(toolsInTurn) tool call\(toolsInTurn == 1 ? "" : "s")"
        return "Voice timing: turn \(ms(stopped, audible)) ms from the learner's last word to the reply heard"
            + " (reply made \(ms(stopped, marks[.replyCreated]))\(tools))"
    }

    static func milliseconds(_ duration: Duration) -> Int {
        let parts = duration.components
        return Int(parts.seconds * 1_000 + parts.attoseconds / 1_000_000_000_000_000)
    }
}
