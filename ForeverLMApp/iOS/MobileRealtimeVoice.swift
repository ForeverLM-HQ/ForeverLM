import AVFoundation
import Foundation
import OSLog
import os

/// Voice mode on the iPhone: talk about a source out loud, or be quizzed on
/// it, the way ChatGPT's voice mode talks (product owner, 2026-11-07). The
/// conversation is the shared `RealtimeVoiceController` on OpenAI Realtime over
/// WebRTC; this starts it from a source or as the assistant, shows it in the
/// shell's voice cover (`MobileVoiceSessionCover`), and saves what was said as
/// a voice chat, filed in the notebook it was started from, so the Mac lists it
/// with the source's other chats. CarPlay starts the assistant on connect; the
/// card review's Review by Voice starts a card review.
@MainActor
enum MobileRealtimeVoice {
    private static let logger = Logger(subsystem: "com.foreverlm.mobile", category: "RealtimeVoice")

    private static let platformAudio = MobileRealtimeVoicePlatformAudio()

    static let controller: RealtimeVoiceController = {
        let controller = RealtimeVoiceController(
            platformAudio: platformAudio,
            readVoice: { await MobileRealtimeVoicePick.read() },
            readQuizStyle: { await MobileQuizStyle.read() },
            readModels: { await MobileRealtimeVoicePick.readModels() }
        )
        controller.onFinished = { finished in
            await save(finished)
        }
        return controller
    }()

    /// The source on the voice screen, for its card (thumbnail, subtitle).
    private(set) static var currentSource: MobileCloudSource?
    private static var currentNotebookID: String?
    /// The running conversation was started from CarPlay: its chat is saved
    /// under a `carplay-live-` id, which `ReviewSessionOrigin` reads as
    /// CarPlay, and its summary says so. A conversation started on the phone
    /// and carried into the car stays the phone's.
    private static var startedInCar = false
    /// CarPlay is connected (`CarPlaySceneDelegate`). A narration voice mode
    /// started there that fails is the returning assistant's to say.
    static var isCarConnected = false

    /// True when the start was put aside for the voice sheet: the first
    /// conversation started on the phone's own screen, by someone who has
    /// not picked a voice on any device. Never in the car, where nothing may
    /// be asked on a screen.
    private static func offersVoiceChoice(then start: @escaping @MainActor () async -> Void) async -> Bool {
        guard !isCarConnected, !controller.isActive,
              !Preferences.value(Prefs.Mobile.hasOfferedVoiceModeVoiceChoice) else { return false }
        let stored = await MobileRealtimeVoicePick.read()
        guard MobileVoiceModeVoiceChoice.isFirstConversation(hasOffered: false, storedVoice: stored) else {
            Preferences.set(true, for: Prefs.Mobile.hasOfferedVoiceModeVoiceChoice)
            return false
        }
        MobileAudioReviewViewModel.shared.voiceModeVoiceChoice = MobileVoiceModeVoiceChoice(start: start)
        return true
    }

    /// The sheet's Start Talking: the voice is picked and saved, and the
    /// conversation that was asked for starts once the sheet has gone.
    static func confirmVoiceChoice(_ choice: MobileVoiceModeVoiceChoice) {
        Preferences.set(true, for: Prefs.Mobile.hasOfferedVoiceModeVoiceChoice)
        let player = MobileAudioReviewViewModel.shared
        player.voiceModeStartAfterChoice = choice.start
        player.voiceModeVoiceChoice = nil
    }

    /// Run when the voice sheet has left the screen. One swiped away starts
    /// nothing, and the next conversation offers again.
    static func continueAfterVoiceChoice() async {
        let player = MobileAudioReviewViewModel.shared
        guard let start = player.voiceModeStartAfterChoice else { return }
        player.voiceModeStartAfterChoice = nil
        await start()
    }

    static func start(
        source: MobileCloudSource,
        notebook: MobileCloudNotebook?,
        opening: RealtimeVoiceOpening,
        inCar: Bool = false,
        resuming resume: RealtimeVoiceResume? = nil
    ) async {
        if resume == nil, await offersVoiceChoice(then: { await start(source: source, notebook: notebook, opening: opening) }) { return }
        guard prepareToTalk(inCar: inCar) else { return }
        currentSource = source
        currentNotebookID = resume?.notebookID ?? notebook?.id
        let id = source.id
        let title = source.title
        let sourceType = source.sourceType
        let byline = source.citationSubtitle
        let resumeContext: (@Sendable () async throws -> String)?
        if let resume {
            resumeContext = { try await loadResumeContext(resume) }
        } else {
            resumeContext = nil
        }
        await controller.start(title: title, opening: opening, resumeContext: resumeContext) {
            let text = try await MobileCloudSourceTextStore.shared.loadSourceText(sourceID: id)
            return RealtimeVoiceSource(
                id: id,
                title: title,
                sourceType: sourceType,
                byline: byline,
                text: text,
                reviewGuide: nil
            )
        }
    }

    /// The personal assistant (`MobileRealtimeAssistant`): no source, the
    /// learner's plans and recent work instead. CarPlay starts it on connect.
    ///
    /// `narration` is a narration started by voice (`listen_to_source`) that
    /// the learner comes back from: the assistant opens on it.
    static func startAssistant(
        setting: RealtimeVoiceAssistant.Setting,
        returningFrom narration: RealtimeVoiceAssistant.NarrationReturn? = nil,
        voiceChangedTo newVoice: String? = nil,
        resuming resume: RealtimeVoiceResume? = nil
    ) async {
        if setting == .phone, narration == nil, newVoice == nil, resume == nil,
           await offersVoiceChoice(then: { await startAssistant(setting: setting) }) { return }
        // Saved as CarPlay's only when CarPlay is on: a drive started from
        // Talk in the Car (a Tesla) is the phone's.
        guard prepareToTalk(inCar: setting == .car && isCarConnected) else { return }
        platformAudio.isInCar = setting == .car || isCarConnected
        currentSource = nil
        currentNotebookID = nil
        await controller.start(
            title: RealtimeVoiceAssistant.title,
            status: resume == nil ? "Getting your day together…" : "Picking up the conversation…"
        ) {
            let brief = await MobileRealtimeAssistant.brief(
                setting: setting,
                returningFrom: narration,
                voiceChangedTo: newVoice
            )
            guard let resume else { return brief }
            let context = try await loadResumeContext(resume)
            return try brief.resuming(with: context, opening: .talk)
        }
    }

    static func resume(_ resume: RealtimeVoiceResume) async {
        guard !controller.isActive else { return }
        guard let sourceID = resume.sourceID else {
            await startAssistant(setting: .phone, resuming: resume)
            return
        }
        let sources = await MobileCloudSourceCatalog.shared.currentSources(ids: [sourceID])
        if let source = sources.first {
            await start(source: source, notebook: nil, opening: resume.opening, resuming: resume)
        } else {
            guard prepareToTalk() else { return }
            currentSource = nil
            await controller.start(title: "Voice", status: "Picking up the conversation…") {
                throw RealtimeVoiceResume.Unavailable.source
            }
        }
    }

    private nonisolated static func loadResumeContext(_ resume: RealtimeVoiceResume) async throws -> String {
        // Voice chats are private. Read the saved row directly even if the
        // catalog's chat index has not yet caught up with the write.
        guard let turns = await MobileCloudSourceCatalog.shared.currentChatTranscriptTurns(
            sessionID: resume.sessionID, zoneKey: MobileProjection.libraryKey
        ) else {
            throw RealtimeVoiceResume.Unavailable.chat
        }
        return RealtimeVoiceResume.context(from: turns.map {
            ($0.role == .user ? .learner : .tutor, $0.content)
        })
    }

    /// Review by Voice: today's cards, asked and graded out loud
    /// (`MobileRealtimeCardReview`). The chat is filed in no notebook.
    static func startCardReview(inCar: Bool = false) async {
        if await offersVoiceChoice(then: { await startCardReview() }) { return }
        guard prepareToTalk(inCar: inCar) else { return }
        currentSource = nil
        currentNotebookID = nil
        await controller.start(
            title: RealtimeVoiceCardReview.title,
            status: "Dealing today's cards…"
        ) {
            try await MobileRealtimeCardReview.brief()
        }
    }

    /// Check Cards by Voice: the cards waiting in To Check, asked, then kept,
    /// changed or skipped on the learner's word (`MobileRealtimeCardsToCheck`).
    static func startCardsToCheck(scope: MemoryReviewScope, scopeTitle: String) async {
        if await offersVoiceChoice(then: { await startCardsToCheck(scope: scope, scopeTitle: scopeTitle) }) { return }
        guard prepareToTalk() else { return }
        currentSource = nil
        if case .notebook(let notebookID) = scope {
            currentNotebookID = notebookID
        } else {
            currentNotebookID = nil
        }
        await controller.start(
            title: RealtimeVoiceCardsToCheck.title,
            status: "Dealing the cards to check…"
        ) {
            try await MobileRealtimeCardsToCheck.brief(scope: scope, scopeTitle: scopeTitle)
        }
    }

    /// Memory Check by Voice: today's cards, then today's memory review,
    /// out loud (`MobileRealtimeMemoryCheck`). The review half is saved on
    /// the day's review as it goes, so it is not filed again as a voice chat.
    static func startMemoryCheck() async {
        guard prepareToTalk() else { return }
        currentSource = nil
        currentNotebookID = nil
        await controller.start(
            title: RealtimeVoiceMemoryCheck.title,
            status: "Getting today's check ready…"
        ) {
            try await MobileRealtimeMemoryCheck.brief()
        }
    }

    /// This morning's explanation (docs/morning-routine-design.md): the
    /// Feynman Technique out loud on the morning's pick, saved as a voice chat
    /// whose graded turns mark the source explained. False, and nothing
    /// started, when there is nothing to explain this morning.
    @discardableResult
    static func startMorningExplanation() async -> Bool {
        guard let source = await MobileMorningPick.source() else { return false }
        await start(source: source, notebook: nil, opening: .explain)
        return true
    }

    /// The running Memory Check's tools, which save its last turn when it ends.
    static var memoryCheck: MobileRealtimeMemoryCheck.Toolbox?

    private static func prepareToTalk(inCar: Bool = false) -> Bool {
        guard controller.phase == .idle || controller.phase == .failed else { return false }
        // A narration playing under the conversation would talk over it.
        let player = MobileAudioReviewViewModel.shared
        if player.isPlaying { player.togglePlayback() }
        // A conversation takes the audio back from a narration voice started.
        player.voiceListen = nil
        startedInCar = inCar
        platformAudio.isInCar = inCar || isCarConnected
        RealtimeVoiceResume.pending = nil
        return true
    }

    static var contextItem: VoiceContextItem? {
        guard let source = currentSource else { return nil }
        return VoiceContextItem(
            id: source.id,
            title: source.title,
            subtitle: source.citationSubtitle,
            sourceType: source.sourceType,
            thumbnailURL: source.thumbnailURL
        )
    }

    /// Saved as a voice chat (`ChatKind.voice`; the `-live-` id is what the
    /// classifier reads as voice for records without a kind), under
    /// `carplay-live-` when CarPlay started it and `ios-live-` otherwise. The answers the
    /// tutor graded (`record_answer`) are saved as a hands-free review's are:
    /// each exchange with what the learner said and its score, the mean as
    /// the session's score, and each gap.
    private static func save(_ finished: RealtimeVoiceController.Finished) async {
        if let check = memoryCheck, finished.title == RealtimeVoiceMemoryCheck.title {
            memoryCheck = nil
            // Taken now: the next conversation starts a new transcript.
            let transcript = controller.transcript
            Task { await check.finish(transcript: transcript) }
            return
        }
        let exchanges = RealtimeVoiceExchange.exchanges(from: finished.turns, answers: finished.answers)
        guard !exchanges.isEmpty else { return }
        let gradedLine = RealtimeVoiceExchange.gradedLine(of: exchanges)
        let answered = exchanges.filter { !$0.answer.isEmpty }.count
        let turns = "\(answered) turn\(answered == 1 ? "" : "s")"
        // Where it was had: the id's prefix is the chat's origin, and the
        // summary says it in words.
        let inCar = startedInCar
        let place = inCar ? "in CarPlay" : "on iOS"
        // The assistant's chat is called by what the learner first asked; a
        // card review is called a card review.
        let isAssistant = finished.source == nil && finished.title == RealtimeVoiceAssistant.title
        let isExplanation = finished.source != nil && controller.opening == .explain
        let topic = finished.source?.title
            ?? (isAssistant
                ? RealtimeVoiceExchange.assistantChatTitle(firstQuestion: exchanges.first { !$0.answer.isEmpty }?.answer)
                : finished.title)
        var result = MobileReviewResult(
            sessionID: "\(inCar ? "carplay" : "ios")-live-\(UUID().uuidString.lowercased())",
            topic: topic,
            sourceID: finished.sourceIDs.first,
            goalID: isAssistant ? nil : currentNotebookID,
            startedAt: finished.startedAt,
            endedAt: Date(),
            // The mean of the answers the tutor graded, which the Mac reads as
            // the source's latest recall score; nil for a talk with none graded.
            overallScore: RealtimeVoiceExchange.overallScore(of: exchanges),
            summary: (finished.source.map { source in
                controller.opening == .gym
                    ? "Gym mode walk-through of \(source.title) \(place) — \(answered) typed question\(answered == 1 ? "" : "s")."
                    : "Voice conversation about \(source.title) \(place) — \(turns)."
            }
                ?? (isAssistant
                    ? "Voice conversation with the ForeverLM assistant \(place) — \(turns)."
                    : "Card review by voice \(place) — \(turns).")) + (gradedLine.map { " " + $0 } ?? ""),
            // The recorder keeps no gaps of its own, so a gap rides in its
            // exchange's evaluation, as the Mac saves it.
            exchanges: exchanges.map { exchange in
                let evaluation = exchange.gap.map { exchange.evaluation + "\n\nGap: " + $0 } ?? exchange.evaluation
                return MobileReviewRecordedExchange(
                    question: exchange.question,
                    userAnswer: exchange.answer,
                    evaluation: evaluation.isEmpty ? nil : evaluation,
                    score: exchange.score,
                    answeredAt: exchange.answeredAt,
                    // A graded turn of the Feynman Technique by voice is an
                    // explanation the morning's pick reads, on both devices.
                    grading: isExplanation && exchange.score != nil
                        ? MorningPickRule.explanationGrading(sourceCount: finished.sourceIDs.count)
                        : nil
                )
            },
            gaps: [],
            knowledgeNote: "Recorded from voice mode \(place).",
            modelProvider: "OpenAI",
            modelID: controller.activeModel
        )
        result.kind = .voice
        result.additionalSourceIDs = Array(finished.sourceIDs.dropFirst())
        // A graded voice review is a review of its sources, as a hands-free
        // one is: each is logged reviewed and its Schedule placement completed.
        let reviewed = result.overallScore == nil ? [] : finished.sourceIDs
        do {
            try await MobileReviewSessionRecorder.shared.record(result, reviewedSourceIDs: reviewed)
            let isSourceTalk = finished.source != nil && (controller.opening == .talk || controller.opening == .gym)
            if finished.offerResume, !inCar, isAssistant || isSourceTalk {
                RealtimeVoiceResume.pending = RealtimeVoiceResume(
                    sessionID: result.sessionID, sourceID: finished.source?.id,
                    notebookID: result.goalID, opening: controller.opening
                )
            }
        } catch {
            logger.error("Voice chat not saved: \(error.localizedDescription, privacy: .public)")
        }
    }
}

/// The learner's voice for voice mode, on the iPhone. The account row is the
/// truth (the Mac and the phone both set it), but a conversation must not wait
/// on iCloud to start, least of all in CarPlay: the row is read with a short
/// wait, and when it does not answer in time the last pick this phone saw is
/// used. A late answer still lands in that copy for the next conversation.
enum MobileRealtimeVoicePick {
    private static let key = Prefs.ReadAloud.voiceModeVoice
    private static let wait: Duration = .milliseconds(1500)

    /// The pick this phone last saw, kept beside the account row.
    static var lastSeen: String? {
        MobileAccountStringCopy.lastSeen(key)
    }

    static func save(_ voice: String) async throws {
        try await MobileModelPreferenceStore.shared.set(voice, for: key)
        remember(voice)
    }

    static func remember(_ voice: String?) {
        MobileAccountStringCopy.remember(voice, for: key)
    }

    static func read() async -> String? {
        await MobileAccountStringCopy.read(key, wait: wait)
    }

    static func readModels() async -> RealtimeVoiceModels {
        async let voice = MobileAccountStringCopy.read(Prefs.ReadAloud.voiceModeModel, wait: wait)
        async let tools = MobileAccountStringCopy.read(Prefs.ReadAloud.voiceModeToolModel, wait: wait)
        let voiceModel = await voice
        let toolModel = await tools
        return RealtimeVoiceModels(voice: voiceModel, tools: toolModel)
    }
}

/// A text account row read on the phone without waiting on iCloud: the row
/// is asked with a short wait, and when it does not answer in time the copy
/// this phone last saw is used; a late answer still lands in that copy for
/// next time. The copy sits under the row's own name in this phone's
/// defaults, the one place here that reaches them by name.
enum MobileAccountStringCopy {
    static func lastSeen(_ key: AccountKey<String?>) -> String? {
        UserDefaults.standard.string(forKey: key.name)
    }

    static func remember(_ value: String?, for key: AccountKey<String?>) {
        if let value {
            UserDefaults.standard.set(value, forKey: key.name)
        } else {
            UserDefaults.standard.removeObject(forKey: key.name)
        }
    }

    static func read(_ key: AccountKey<String?>, wait: Duration) async -> String? {
        let once = OSAllocatedUnfairLock(initialState: false)
        let claim: @Sendable () -> Bool = {
            once.withLock { claimed in
                defer { claimed = true }
                return !claimed
            }
        }
        return await withCheckedContinuation { (continuation: CheckedContinuation<String?, Never>) in
            Task.detached {
                do {
                    let value = try await MobileModelPreferenceStore.shared.valueOrDefault(for: key)
                    remember(value, for: key)
                    if claim() { continuation.resume(returning: value) }
                } catch {
                    if claim() { continuation.resume(returning: lastSeen(key)) }
                }
            }
            Task.detached {
                try? await Task.sleep(for: wait)
                if claim() { continuation.resume(returning: lastSeen(key)) }
            }
        }
    }
}

/// How the learner likes to be quizzed (`Prefs.Memory.quizStyle`), for the
/// phone's tutors: the memory review, the reading chat, the hands-free review
/// and voice mode. Read like the voice pick: a tutor never waits on iCloud to
/// start, so after a short wait the copy this phone last saw is used.
enum MobileQuizStyle {
    private static let key = Prefs.Memory.quizStyle
    private static let wait: Duration = .milliseconds(1500)

    static func read() async -> String? {
        await MobileAccountStringCopy.read(key, wait: wait)
    }

    /// The tutor's instruction, with its leading blank lines, or "".
    static func promptBlock() async -> String {
        QuizStylePrompt.block(await read()) ?? ""
    }
}

/// The iPhone's part of a voice call: the microphone permission, and the audio
/// session taken from narration and other players under the arbiter's
/// `.conversation` lease, in the voice chat mode WebRTC runs in. WebRTC
/// captures, plays, follows route changes (AirPods, CarPlay) and cancels echo,
/// so a route change never needs the call reopened.
final class MobileRealtimeVoicePlatformAudio: RealtimeVoicePlatformAudio, @unchecked Sendable {
    func prepare(
        usesMicrophone: Bool,
        onPreempted: @escaping @Sendable () -> Void,
        onDevicesChanged: @escaping @Sendable () -> Void
    ) async throws {
        if usesMicrophone, !(await AVAudioApplication.requestRecordPermission()) {
            throw MobileRealtimeVoiceAudioError.microphoneDenied
        }
        let arbiter = MobileAudioSessionArbiter.shared
        await arbiter.register(.realtimeVoice) { onPreempted() }
        try await arbiter.acquire(.realtimeVoice, for: .conversation)
    }

    func finish() async {
        await MobileAudioSessionArbiter.shared.release(.realtimeVoice)
    }

    private let inCar = OSAllocatedUnfairLock(initialState: false)
    /// Talking in a car. One connected by Bluetooth alone reads as a headset,
    /// but plays through the car's speakers.
    var isInCar: Bool {
        get { inCar.withLock { $0 } }
        set { inCar.withLock { $0 = newValue } }
    }

    /// Everything but headphones and the earpiece plays into the room.
    private static let privatePorts: Set<AVAudioSession.Port> = [
        .headphones, .bluetoothHFP, .bluetoothA2DP, .bluetoothLE, .builtInReceiver,
    ]

    var microphoneHearsReplies: Bool {
        if isInCar { return true }
        return AVAudioSession.sharedInstance().currentRoute.outputs
            .contains { !Self.privatePorts.contains($0.portType) }
    }
}

enum MobileRealtimeVoiceAudioError: LocalizedError {
    case microphoneDenied

    var errorDescription: String? {
        switch self {
        case .microphoneDenied:
            return "Microphone access is off for ForeverLM. Turn it on in Settings › Privacy & Security › Microphone."
        }
    }
}
