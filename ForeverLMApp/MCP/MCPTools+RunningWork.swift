#if os(macOS)
import Foundation

// MARK: - Stopping paid work started over MCP
//
// The product owner: "please make sure there are cancel tools for each process that gets
// triggered via the mcp that costs money". The case that prompted it: an
// assistant called `generate_course_quizzes`, its own call timed out, and the
// writer went on for minutes on the learner's key — holding the store gate the
// whole time, so every other tool waited behind it — with nothing that could
// stop it. Only text-to-speech audio had a cancel tool.
//
// Two tools cover every such process: `list_running_ai_work` shows it and
// `cancel_ai_work` stops it. They reach work wherever it lives:
//
// - A tool call. Every call runs as a task of its own in `MCPRunningWork`,
//   listed until it answers, so a writer whose caller gave up can still be
//   stopped. Cancelling it aborts the request in flight (`URLSession` and the
//   AI layer honour cancellation) and the generators start nothing further.
// - Work a tool leaves running after it answers, such as a Teachable course's
//   transcripts, registers in `MCPRunningWork` with `startBackground`.
// - Work with a home of its own is stopped through that home, exactly as its
//   own Cancel does: explainer videos (`ExplainerVideoGenerationCoordinator`),
//   mnemonic readings made in the app (`MnemonicReadingCoordinator`; an
//   assistant's is a registered background task already), the
//   text-to-speech queue (`SourceAudioGenerationQueue`), scheduled task runs
//   (`ScheduledTaskRunner.stop`), and bulk re-queues released with
//   `decide_background_ai_job` (`KnowledgeStore.stopBackgroundAIBulkJob`).
//
// Both tools are off the store gate: a stop that queued behind the writer it
// is meant to stop would be no stop at all.

/// A first-come line that lets at most `width` holders through at once, for
/// background work an assistant starts many of together. Each `enter` is
/// paired with one `leave`.
actor MCPWaitingLine {
    let width: Int
    private var inside = 0
    private var waiting: [CheckedContinuation<Void, Never>] = []

    init(width: Int) {
        self.width = width
    }

    func enter() async {
        if inside < width {
            inside += 1
            return
        }
        await withCheckedContinuation { waiting.append($0) }
    }

    /// Hands the place to the first one waiting, or frees it.
    func leave() {
        if waiting.isEmpty {
            inside = max(0, inside - 1)
        } else {
            waiting.removeFirst().resume()
        }
    }

    var waitingCount: Int { waiting.count }
}

/// Tool calls in flight and the background work tools leave running, each
/// with the handle that cancels it.
final class MCPRunningWork: @unchecked Sendable {
    static let shared = MCPRunningWork()
    /// Paid assistant work gets this much room without a separate learner
    /// decision. The ledger stops the task after the request that reaches the
    /// ceiling, before its loop can start another paid request.
    static let defaultSpendLimitUSD = 3.0

    struct Entry: Sendable {
        enum Kind: String, Sendable {
            case toolCall = "tool_call"
            case background
        }

        let id: String
        let kind: Kind
        let tool: String
        let about: String?
        let startedAt: Date
        /// The latest stage or numeric progress reported by the tool.
        var detail: String? = nil
        /// Durable ledger cost recorded while this operation has been running.
        var spentUSD: Double = 0
        /// Nil for work that does not call a paid model or media provider.
        let spendLimitUSD: Double?
        var stopRequestedAt: Date?
        var stoppedBy: Stopper?
        fileprivate let cancel: @Sendable () -> Void
    }

    /// Who asked for a stop, so the answer to the assistant can say so.
    enum Stopper: String, Sendable {
        /// `cancel_ai_work`, from an assistant.
        case assistant
        /// A Stop in ForeverLM itself.
        case learner
        /// The durable usage ledger reached the amount the learner approved
        /// for this one operation.
        case spendLimit = "spend_limit"

        var answerPhrase: String {
            switch self {
            case .assistant: return "by cancel_ai_work"
            case .learner: return "by the learner in ForeverLM"
            case .spendLimit: return "at the operation's approved spend limit"
            }
        }
    }

    /// The id of the registered work the current task belongs to: set around
    /// a tool call's body and a background task's, nil anywhere else. What an
    /// in-app progress banner reads to stop the call it shows.
    @TaskLocal static var currentCallID: String?

    private let lock = AppLock()
    private var entries: [String: Entry] = [:]
    private var lastCallEnded: Date?

    /// Whether new tool calls start, wait, or are turned away. See `drainCalls`.
    private enum Door {
        case open
        /// New calls wait for the ones running to finish.
        case holding
        /// The app is about to quit; a new call is told to come back.
        case restarting
    }

    private var door = Door.open
    /// Calls let in and not yet answered. Counted from the moment a call is let
    /// in, before its entry exists, so none slips past `drainCalls`.
    private var admittedCalls = 0
    private var heldCalls: [CheckedContinuation<Bool, Never>] = []
    /// Counts the drains, so an old one's safety net leaves a newer one alone.
    private var drainNumber = 0

    /// When a tool call last answered, whoever made it; nil before the first.
    /// An assistant between two calls is still at work.
    var lastCallEndedAt: Date? { lock.withLock { lastCallEnded } }

    /// Everything running, oldest first.
    var snapshot: [Entry] {
        lock.withLock { entries.values.sorted { ($0.startedAt, $0.id) < ($1.startedAt, $1.id) } }
    }

    /// Keeps `list_running_ai_work` in step with the in-app progress banner.
    func setDetail(_ id: String, _ detail: String?) {
        lock.withLock {
            guard var entry = entries[id] else { return }
            entry.detail = detail
            entries[id] = entry
        }
    }

    /// Adds one durable usage row's accounted cost to its operation. A single
    /// provider request cannot be interrupted retroactively, so the request
    /// that crosses the ceiling finishes and is kept; cancellation prevents
    /// the workflow from launching another request. Known-cost batches quote
    /// their maximum before their first request as well.
    func recordSpend(_ costUSD: Double, for id: String?) {
        guard let id, costUSD.isFinite, costUSD > 0 else { return }
        let shouldStop: Bool = lock.withLock {
            guard var entry = entries[id], let limit = entry.spendLimitUSD else { return false }
            entry.spentUSD += costUSD
            let reached = entry.spentUSD >= limit && entry.stopRequestedAt == nil
            entries[id] = entry
            return reached
        }
        if shouldStop { _ = stop(id, by: .spendLimit) }
    }

    // MARK: Making way for an update

    /// Lets one tool call in, after a wait while an update makes way for its
    /// restart. False when the app is about to quit: the call must not run.
    /// Every true is paired with one `callLeft`.
    func admitCall() async -> Bool {
        await withCheckedContinuation { (continuation: CheckedContinuation<Bool, Never>) in
            let answer: Bool? = lock.withLock {
                switch door {
                case .open:
                    admittedCalls += 1
                    return true
                case .holding:
                    heldCalls.append(continuation)
                    return nil
                case .restarting:
                    return false
                }
            }
            if let answer { continuation.resume(returning: answer) }
        }
    }

    func callLeft() {
        lock.withLock { admittedCalls = max(0, admittedCalls - 1) }
    }

    /// Makes way for a restart: new calls wait while the running ones finish,
    /// which cuts none of them off. True once none runs; the calls that waited
    /// have then been told to come back, and so is every later one until
    /// `reopen`. False when a call outlasted `limit`: everything goes on as if
    /// nothing had happened.
    ///
    /// `answerTime` is for the last answers to reach their callers before the
    /// app quits. A restart that never comes reopens by itself after
    /// `reopensAfter`.
    func drainCalls(
        within limit: TimeInterval,
        answerTime: Duration = .seconds(2),
        reopensAfter: Duration = .seconds(60)
    ) async -> Bool {
        let number: Int? = lock.withLock {
            guard door == .open else { return nil }
            door = .holding
            drainNumber += 1
            return drainNumber
        }
        guard let number else { return false }
        let deadline = Date().addingTimeInterval(limit)
        while true {
            let turnedAway: [CheckedContinuation<Bool, Never>]? = lock.withLock {
                guard admittedCalls == 0 else { return nil }
                door = .restarting
                defer { heldCalls = [] }
                return heldCalls
            }
            if let turnedAway {
                for call in turnedAway { call.resume(returning: false) }
                break
            }
            if Date() >= deadline {
                reopen()
                return false
            }
            try? await Task.sleep(for: .milliseconds(50))
        }
        try? await Task.sleep(for: answerTime)
        Task {
            try? await Task.sleep(for: reopensAfter)
            if self.lock.withLock({ self.drainNumber == number }) { self.reopen() }
        }
        return true
    }

    /// Lets calls in again, the ones that waited first.
    func reopen() {
        let waiting: [CheckedContinuation<Bool, Never>] = lock.withLock {
            door = .open
            admittedCalls += heldCalls.count
            defer { heldCalls = [] }
            return heldCalls
        }
        for call in waiting { call.resume(returning: true) }
    }

    /// Runs one tool call as a task of its own, listed until it returns.
    /// `stoppedBy` says who stopped it through `stop`; a cancelled caller (the
    /// in-app chat's Stop) cancels it too, without counting as a stop here.
    func run<T>(
        toolCall tool: String,
        about: String?,
        spendLimitUSD: Double? = nil,
        _ body: @escaping () async -> T
    ) async -> (value: T, stoppedBy: Stopper?) {
        let id = Self.newID("call")
        let result = ResultBox<T>()
        // Do not let a very fast model call record spend before its entry is
        // installed. The stream is a one-shot start gate, not a poll.
        let (start, startContinuation) = AsyncStream<Void>.makeStream()
        // Inherits the caller's priority and task-locals, among them the
        // chat's `AIUsageAttribution`, so the ledger still files its rows.
        let task = Task {
            var iterator = start.makeAsyncIterator()
            _ = await iterator.next()
            result.value = await MCPRunningWork.$currentCallID.withValue(id) { await body() }
        }
        lock.withLock {
            entries[id] = Entry(
                id: id,
                kind: .toolCall,
                tool: tool,
                about: about,
                startedAt: Date(),
                spendLimitUSD: spendLimitUSD,
                cancel: { task.cancel() }
            )
        }
        startContinuation.yield()
        startContinuation.finish()
        await withTaskCancellationHandler {
            await task.value
        } onCancel: {
            task.cancel()
        }
        let stoppedBy = lock.withLock {
            lastCallEnded = Date()
            return entries.removeValue(forKey: id)?.stoppedBy
        }
        // The task always sets the box before it ends.
        return (result.value!, stoppedBy)
    }

    /// Starts work a tool leaves running after it answers, listed until it
    /// ends. Returns its work id for the tool's answer.
    @discardableResult
    func startBackground(
        tool: String,
        about: String?,
        spendLimitUSD: Double? = nil,
        _ body: @escaping @Sendable () async -> Void
    ) -> String {
        let id = Self.newID("task")
        // Held across the insert so the task cannot finish and remove an entry
        // that is not there yet.
        lock.lock()
        defer { lock.unlock() }
        let task = Task {
            await MCPRunningWork.$currentCallID.withValue(id) { await body() }
            self.finish(id)
        }
        let limit = spendLimitUSD ?? (MCPToolRegistry.paidWorkToolNames.contains(tool) ? Self.defaultSpendLimitUSD : nil)
        entries[id] = Entry(
            id: id,
            kind: .background,
            tool: tool,
            about: about,
            startedAt: Date(),
            spendLimitUSD: limit,
            cancel: { task.cancel() }
        )
        return id
    }

    /// Cancels the work with this id; the first to ask is who stopped it.
    /// Nil when nothing by that id is running.
    @discardableResult
    func stop(_ id: String, by stopper: Stopper) -> Entry? {
        let entry: Entry? = lock.withLock {
            guard var entry = entries[id] else { return nil }
            if entry.stopRequestedAt == nil {
                entry.stopRequestedAt = Date()
                entry.stoppedBy = stopper
                entries[id] = entry
            }
            return entry
        }
        // Outside the lock: cancelling runs the task's cancellation handlers
        // on this thread, and one of them may be another entry's.
        entry?.cancel()
        return entry
    }

    private func finish(_ id: String) {
        lock.withLock { _ = entries.removeValue(forKey: id) }
    }

    private static func newID(_ prefix: String) -> String {
        "\(prefix)-" + UUID().uuidString.prefix(8).lowercased()
    }

    /// What a call is about, from the arguments that name its subject: the
    /// first of these present, so a list of running calls reads as more than
    /// tool names.
    static func about(_ arguments: [String: Any]) -> String? {
        let keys = [
            "course_id", "lecture_id", "source_id", "notebook_id", "task_id", "session_id", "job_id",
            "topic", "concept", "url", "prompt", "title",
        ]
        for key in keys {
            if let text = (arguments[key] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty {
                return "\(key) \(text.count > 80 ? String(text.prefix(79)) + "…" : text)"
            }
        }
        for key in ["source_ids", "quiz_ids", "cited_paper_ids", "book_ids"] {
            if let ids = arguments[key] as? [String], !ids.isEmpty {
                return ids.count == 1 ? "\(key) \(ids[0])" : "\(ids.count) \(key)"
            }
        }
        return nil
    }

    private final class ResultBox<T>: @unchecked Sendable {
        var value: T?
    }
}

// MARK: - The same call made again while it runs
//
// An assistant's `scan_video_for_cited_papers` on an 87-minute talk outlasted
// the gateway's 60 s, which answered "still working, check the library before
// calling again". The scan saves its candidates only at the end, so the
// read-back found none, and the assistant called again: the Mac ran the same
// paid scan side by side, and the work chip showed it twice. A call made again
// with the same arguments while the first still runs now waits for that one's
// answer (`MCPToolRegistry.repeatedCallKey` says which calls count as the same).

/// Calls in flight by what they ask for, so a repeat of one waits for the run
/// already going instead of starting the work again.
///
/// Each caller stops only its own wait. The work itself is cancelled when the
/// last caller waiting for it is, exactly as a lone call's is, and that caller
/// gets the answer the stopped work gives.
final class MCPRepeatedCalls<Value>: @unchecked Sendable {
    private final class Run: @unchecked Sendable {
        var task: Task<Void, Never>?
        var value: Value?
        /// Callers waiting for the answer, the one that started the run included.
        var waiting = 0
        var continuations: [UUID: CheckedContinuation<Value?, Never>] = [:]
        /// Callers that stopped waiting before their continuation was stored.
        var gaveUp: Set<UUID> = []
    }

    private let lock = AppLock()
    private var runs: [String: Run] = [:]

    /// How many callers wait for the run a new caller under `key` would join;
    /// 0 when there is none.
    func callers(for key: String) -> Int {
        lock.withLock { runs[key]?.waiting ?? 0 }
    }

    /// The answer of `body`, run once for every caller asking under `key` while
    /// it runs. Nil when this caller was cancelled and others still wait.
    func value(for key: String, _ body: @escaping () async -> Value) async -> Value? {
        let caller = UUID()
        let run: Run = lock.withLock {
            if let run = runs[key] {
                run.waiting += 1
                return run
            }
            let run = Run()
            run.waiting = 1
            runs[key] = run
            // Inherits the first caller's priority and task-locals, among them
            // the chat's `AIUsageAttribution`, as `MCPRunningWork.run` does.
            run.task = Task {
                let value = await body()
                self.finish(run, key: key, value: value)
            }
            return run
        }
        return await withTaskCancellationHandler {
            await withCheckedContinuation { (continuation: CheckedContinuation<Value?, Never>) in
                let ready: Value?? = lock.withLock {
                    if let value = run.value { return .some(value) }
                    if run.gaveUp.remove(caller) != nil { return .some(nil) }
                    run.continuations[caller] = continuation
                    return nil
                }
                if let ready { continuation.resume(returning: ready) }
            }
        } onCancel: {
            leave(run, key: key, caller: caller)
        }
    }

    private func finish(_ run: Run, key: String, value: Value) {
        let waiting: [CheckedContinuation<Value?, Never>] = lock.withLock {
            run.value = value
            if runs[key] === run { runs[key] = nil }
            let waiting = Array(run.continuations.values)
            run.continuations = [:]
            return waiting
        }
        for continuation in waiting { continuation.resume(returning: value) }
    }

    private func leave(_ run: Run, key: String, caller: UUID) {
        let (released, stopping): (CheckedContinuation<Value?, Never>?, Task<Void, Never>?) = lock.withLock {
            guard run.value == nil else { return (nil, nil) }
            run.waiting -= 1
            if run.waiting == 0 {
                // Nobody else wants the answer: the work stops, and this caller
                // waits for what it says. A new call starts afresh.
                if runs[key] === run { runs[key] = nil }
                return (nil, run.task)
            }
            if let continuation = run.continuations.removeValue(forKey: caller) {
                return (continuation, nil)
            }
            run.gaveUp.insert(caller)
            return (nil, nil)
        }
        // Outside the lock: cancelling runs the task's cancellation handlers
        // on this thread.
        released?.resume(returning: nil)
        stopping?.cancel()
    }
}

extension MCPToolRegistry {
    /// What makes two calls the same call, or nil for a call that always runs
    /// on its own. Only the paid tools join: they are the long ones a caller
    /// gives up waiting for, and a second run bills the learner again. Not
    /// `generate_image`, where the same prompt drawn twice is two pictures.
    /// The caller's credential and chat are part of it, so no answer reaches a
    /// caller other than one that could have made the call itself.
    static func repeatedCallKey(
        name: String,
        arguments: [String: Any],
        hostSessionID: String?,
        access: MCPAccessContext
    ) -> String? {
        guard paidWorkToolNames.contains(name), name != "generate_image",
              JSONSerialization.isValidJSONObject(arguments),
              let data = try? JSONSerialization.data(withJSONObject: arguments, options: [.sortedKeys])
        else { return nil }
        return [
            name, access.clientID, access.scope.rawValue, hostSessionID ?? "",
            String(decoding: data, as: UTF8.self),
        ].joined(separator: "\u{1F}")
    }

    static var runningWorkToolDefs: [MCPToolDef] {
        [
            MCPToolDef(
                name: "list_running_ai_work",
                description: "List the ForeverLM work running right now, above all what is spending money, so the learner can stop what they no longer want: tool calls still running on this Mac (a course's quizzes being written, a course, a walkthrough, a transcription — including a call whose assistant timed out waiting for it), explainer videos being filmed, mnemonic readings whose questions are being written, the text-to-speech audio queue, Teachable transcripts made in the background, scheduled task runs generating on this Mac, bulk re-queues released with decide_background_ai_job that the background drains are still working through, the app's own paid requests (Text-to-Speech Preparation, Paper Metadata, a transcript's formatting, a Zoom recording's transcription, a notebook's cover, a PDF found by browsing: kind model_step, one entry a step with its requests and the sources it is on), and automatic source audio (kind automatic_audio). A chat the learner is typing in is not listed. stopped_steps lists the steps stopped until resume_ai_work or the learner's Resume. Each registered entry has its work_id for cancel_ai_work, its kind, the tool that started it, what it is about, when it started, spends_money, current recorded spend and approved ceiling, and progress when the tool reports a current stage or count. Answers at once, even while a long call is still writing to the library.",
                inputSchema: ["type": "object", "properties": [:] as [String: Any], "required": [] as [String]]
            ),
            MCPToolDef(
                name: "cancel_ai_work",
                description: "Stop work listed by list_running_ai_work: pass its work_ids, or all: true to stop everything it marks spends_money. The job_id generate_explainer_video returned is accepted as it is. A tool call aborts the model request in flight and starts nothing further; what it already saved stays, so generate_course_quizzes keeps the quizzes written so far and calling it again writes only the rest. An explainer video is discarded, though scenes already filmed were billed; a mnemonic reading keeps the questions of the sources already written, the rest waiting in it as pending; text-to-speech audio keeps its finished chunks; a scheduled task's chat keeps the reply so far and the run is recorded as stopped; a released bulk re-queue puts the sources the drain has not reached back on hold in get_background_ai_jobs, where skip drops them; a model step is stopped for every source, its requests aborted: one that runs on its own stays stopped on every Mac of the account until resume_ai_work or the learner's Resume, though what the learner asks for themselves still runs, while one the learner asked for runs again when asked; automatic audio stops mid-source and stays stopped the same way. Work running on another device is not reached. Returns what was stopped and what had already finished.",
                inputSchema: [
                    "type": "object",
                    "properties": [
                        "work_ids": [
                            "type": "array",
                            "items": ["type": "string"],
                            "description": "work_id values from list_running_ai_work.",
                        ],
                        "all": [
                            "type": "boolean",
                            "description": "Stop everything list_running_ai_work marks spends_money. Defaults to false.",
                        ],
                    ],
                    "required": [] as [String],
                ]
            ),
            MCPToolDef(
                name: "resume_ai_work",
                description: "Let a step stopped with cancel_ai_work or in ForeverLM's background-work list run again: pass its task values from list_running_ai_work's stopped_steps (automatic_audio is automatic source audio), or all: true for every stopped step. A stopped step that runs on its own stays stopped on every Mac of the account until it is resumed; its queue then picks up where it left off, at the next library event or at once for automatic audio. Returns the steps resumed and those that were not stopped.",
                inputSchema: [
                    "type": "object",
                    "properties": [
                        "steps": [
                            "type": "array",
                            "items": ["type": "string"],
                            "description": "task values from list_running_ai_work's stopped_steps.",
                        ],
                        "all": [
                            "type": "boolean",
                            "description": "Resume every stopped step. Defaults to false.",
                        ],
                    ],
                    "required": [] as [String],
                ]
            ),
        ]
    }

    static let runningWorkToolNames: Set<String> = ["list_running_ai_work", "cancel_ai_work", "resume_ai_work"]

    /// Tools whose call itself spends money: a model, speech-to-text, an image
    /// or a video on the learner's balance or key. `list_running_ai_work`
    /// marks a running call of one `spends_money`, and `cancel_ai_work`'s
    /// `all` stops those. Every other call is listed while it runs too, so a
    /// tool missing here can still be stopped by its work_id.
    static let paidWorkToolNames: Set<String> = [
        "generate_course", "generate_course_quizzes", "add_course_quiz_pictures", "add_textbook_to_course",
        "generate_walkthrough", "generate_explainer", "generate_audio_overview", "generate_report", "generate_explainer_video", "generate_image",
        "draft_cards", "generate_mnemonic_reading", "ask_canvas",
        // Writes a source's reading levels when asked to (write_if_missing).
        "get_source_levels",
        "make_cards_from_canvas",
        "generate_source_audio",
        "transcribe_meeting_recording", "fetch_video_transcript", "import_teachable_course",
        "find_podcast_on_youtube", "import_podcast_youtube_transcript",
        "find_lecture_papers", "ingest_lecture_papers",
        "scan_video_for_cited_papers", "scan_meeting_for_mentioned_papers", "scan_article_for_linked_sources",
        "make_article_reading_view",
        "discover_sources",
        "extract_paper_metadata", "extract_article_metadata", "inspect_paper_figure",
        "download_papers_needing_attention", "recheck_paywalled_papers",
        "import_paper_from_url", "import_local_pdf_as_paper", "import_connector_paper", "import_video_cited_paper",
        "import_local_file",
        "run_settings_action",
        // An Atlas's skeleton call, and one concept's deepening.
        "make_atlas", "get_atlas",
    ]

    /// How a stopped call's answer begins: stopped by `cancel_ai_work`, the
    /// learner, its spend ceiling, or its caller while waiting for the gate.
    static let stoppedResultPrefix = "Error: Stopped"
}

extension MCPDataStore {
    func executeRunningWorkTool(name: String, arguments: [String: Any]) async throws -> String? {
        switch name {
        case "list_running_ai_work":
            return try await listRunningAIWork()
        case "cancel_ai_work":
            return try await cancelAIWork(
                workIDs: arguments["work_ids"] as? [String] ?? [],
                all: arguments["all"] as? Bool ?? false
            )
        case "resume_ai_work":
            return try await resumeAIWork(
                steps: arguments["steps"] as? [String] ?? [],
                all: arguments["all"] as? Bool ?? false
            )
        default:
            return nil
        }
    }

    /// One piece of running work and how it is stopped.
    private struct RunningAIWork {
        enum Home {
            case registry
            case explainerVideo(jobID: String)
            case mnemonicReading(readingID: String)
            case textToSpeechAudio
            case scheduledTask(taskID: String)
            case backgroundQueue(jobID: String)
            /// A step of the app's own processing, for every source it runs on.
            case modelStep(step: String)
            /// Automatic source audio's run.
            case automaticAudio
        }

        let workID: String
        /// Other ids an assistant may hold for the same work: the job_id a
        /// tool returned.
        var aliases: Set<String> = []
        let home: Home
        let spendsMoney: Bool
        var payload: [String: Any]
    }

    /// What the main-actor homes are running, copied out as plain values.
    private struct MainActorHomes: Sendable {
        struct Video: Sendable {
            let id: String
            let concept: String
            let stage: String
            let model: String
            let startedAt: Date
            let estimatedCostUSD: Double?
        }

        struct Audio: Sendable {
            let generating: Int
            let queued: Int
            let titles: [String]
            let startedAt: Date
        }

        struct Reading: Sendable {
            let id: String
            let title: String
            let progress: String
            let startedAt: Date
        }

        struct AutomaticAudio: Sendable {
            let currentTitle: String?
            let completed: Int
            let total: Int
        }

        let videos: [Video]
        let readings: [Reading]
        let audio: Audio?
        let automaticAudio: AutomaticAudio?
        let scheduled: [(id: String, title: String)]

        @MainActor
        static func current() -> MainActorHomes {
            let videos = ExplainerVideoGenerationCoordinator.shared.jobs.map { job in
                Video(
                    id: job.id,
                    concept: job.concept,
                    stage: job.stage.label,
                    model: job.model.name,
                    startedAt: job.startedAt,
                    estimatedCostUSD: GeneratedExplainerVideo.estimatedCostUSD(length: job.length, model: job.model, resolution: job.resolution)
                )
            }
            let active = SourceAudioGenerationQueue.shared.items.filter { $0.status.isActive }
            // Narrations the learner started in the app (Listen, a source's
            // Generate Audio) are not queue entries, but they spend money and
            // can hang, so they are listed and stoppable too.
            let outsideQueue = ArticleSpeechService.shared.backgroundGenerationSourceIDs
                .subtracting(active.map(\.sourceID))
            var audio: Audio?
            if !active.isEmpty || !outsideQueue.isEmpty {
                let generating = active.filter { $0.status == .generating }
                var titles = (generating.isEmpty ? active : generating).prefix(3).map(\.title)
                if !outsideQueue.isEmpty {
                    titles.append("\(outsideQueue.count) started in the app")
                }
                audio = Audio(
                    generating: generating.count + outsideQueue.count,
                    queued: active.count - generating.count,
                    titles: titles,
                    startedAt: active.map(\.enqueuedAt).min() ?? Date()
                )
            }
            let runner = ScheduledTaskRunner.shared
            let titles = Dictionary(runner.details.map { ($0.task.id, $0.task.title) }, uniquingKeysWith: { first, _ in first })
            // A reading an assistant started is its background task's entry
            // already; only those made in the app are listed here.
            let readings = MnemonicReadingCoordinator.shared.runs.filter { $0.workID == nil }.map { run in
                Reading(id: run.id, title: run.title, progress: run.progress.label, startedAt: run.startedAt)
            }
            let automatic = AutomaticSourceAudioGenerationService.shared.progress.map {
                AutomaticAudio(currentTitle: $0.currentTitle, completed: $0.completedCount, total: $0.totalCount)
            }
            return MainActorHomes(
                videos: videos,
                readings: readings,
                audio: audio,
                automaticAudio: automatic,
                scheduled: runner.runningTaskIDs.sorted().map { ($0, titles[$0] ?? $0) }
            )
        }
    }

    private func runningAIWork() async throws -> [RunningAIWork] {
        let now = Date()
        let formatter = KnowledgeStore.iso8601Formatter
        func seconds(since date: Date) -> Int { max(0, Int(now.timeIntervalSince(date))) }

        var work: [RunningAIWork] = MCPRunningWork.shared.snapshot.map { entry -> RunningAIWork in
            let spends = entry.kind == .background || MCPToolRegistry.paidWorkToolNames.contains(entry.tool)
            var payload: [String: Any] = [
                "work_id": entry.id,
                "kind": entry.kind.rawValue,
                "tool": entry.tool,
                "started_at": formatter.string(from: entry.startedAt),
                "running_seconds": seconds(since: entry.startedAt),
                "spends_money": spends,
            ]
            if let about = entry.about { payload["about"] = about }
            if let detail = entry.detail { payload["progress"] = detail }
            if entry.spentUSD > 0 { payload["recorded_spend_usd"] = entry.spentUSD }
            if let limit = entry.spendLimitUSD { payload["approved_spend_usd"] = limit }
            if let requested = entry.stopRequestedAt {
                payload["stop_requested_at"] = formatter.string(from: requested)
            }
            if let stopper = entry.stoppedBy { payload["stopped_by"] = stopper.rawValue }
            return RunningAIWork(workID: entry.id, home: .registry, spendsMoney: spends, payload: payload)
        }

        // The app's own model steps (Text-to-Speech Preparation, Paper
        // Metadata, a transcript's formatting), one entry a step as the
        // background-work list shows them. A stop is by step: a queue would
        // only move a stopped source's spend on to the next source.
        let calls = AIInFlightCalls.current.snapshot
        for step in Set(calls.map(\.step)).sorted() {
            let entries = calls.filter { $0.step == step }
            let startedAt = entries.map(\.startedAt).min() ?? now
            let subjects = Set(entries.map { $0.subjectID ?? $0.sourceTitle ?? "" })
            var titles: [String] = []
            for title in entries.compactMap(\.sourceTitle) where !titles.contains(title) { titles.append(title) }
            let workID = "model-\(step)"
            var payload: [String: Any] = [
                "work_id": workID,
                "kind": "model_step",
                "step": AIInFlightCalls.stepName(step),
                "requests": entries.count,
                "started_at": formatter.string(from: startedAt),
                "running_seconds": seconds(since: startedAt),
                "spends_money": true,
            ]
            if !step.isEmpty { payload["task"] = step }
            if !titles.isEmpty {
                payload["about"] = subjects.count > 1
                    ? "\(subjects.count) sources: \(titles.prefix(3).joined(separator: "; "))"
                    : titles[0]
            }
            work.append(RunningAIWork(workID: workID, home: .modelStep(step: step), spendsMoney: true, payload: payload))
        }

        let homes = await MainActor.run { MainActorHomes.current() }

        for job in homes.videos {
            var payload: [String: Any] = [
                "work_id": "video-\(job.id)",
                "kind": "explainer_video",
                "tool": "generate_explainer_video",
                "about": job.concept,
                "stage": job.stage,
                "started_at": formatter.string(from: job.startedAt),
                "running_seconds": seconds(since: job.startedAt),
                "spends_money": true,
                "model": job.model,
            ]
            if let cost = job.estimatedCostUSD { payload["estimated_cost_usd"] = cost }
            work.append(RunningAIWork(workID: "video-\(job.id)", aliases: [job.id], home: .explainerVideo(jobID: job.id), spendsMoney: true, payload: payload))
        }

        for reading in homes.readings {
            let workID = "reading-\(reading.id)"
            work.append(RunningAIWork(workID: workID, aliases: [reading.id], home: .mnemonicReading(readingID: reading.id), spendsMoney: true, payload: [
                "work_id": workID,
                "kind": "mnemonic_reading",
                "tool": "generate_mnemonic_reading",
                "about": reading.title,
                "reading_id": reading.id,
                "progress": reading.progress,
                "started_at": formatter.string(from: reading.startedAt),
                "running_seconds": seconds(since: reading.startedAt),
                "spends_money": true,
            ]))
        }

        if let audio = homes.audio {
            work.append(RunningAIWork(workID: "audio", home: .textToSpeechAudio, spendsMoney: true, payload: [
                "work_id": "audio",
                "kind": "read_aloud_audio",
                "tool": "generate_source_audio",
                "about": "\(audio.generating) generating, \(audio.queued) queued: \(audio.titles.joined(separator: "; "))",
                "started_at": formatter.string(from: audio.startedAt),
                "running_seconds": seconds(since: audio.startedAt),
                "spends_money": true,
                "detail": "get_source_audio_status lists every source; cancel_source_audio_generation stops single ones.",
            ]))
        }

        if let automatic = homes.automaticAudio {
            var payload: [String: Any] = [
                "work_id": "automatic-audio",
                "kind": "automatic_audio",
                "task": AutomaticAudioStep.step,
                "progress": "\(automatic.completed) of \(automatic.total) sources made",
                "spends_money": true,
            ]
            if let title = automatic.currentTitle { payload["about"] = title }
            work.append(RunningAIWork(workID: "automatic-audio", home: .automaticAudio, spendsMoney: true, payload: payload))
        }

        for task in homes.scheduled {
            let workID = "scheduled-\(task.id)"
            work.append(RunningAIWork(workID: workID, aliases: [task.id], home: .scheduledTask(taskID: task.id), spendsMoney: true, payload: [
                "work_id": workID,
                "kind": "scheduled_task_run",
                "tool": "run_scheduled_task_now",
                "about": task.title,
                "task_id": task.id,
                "spends_money": true,
            ]))
        }

        for job in try await notebookFileStorage.runningBackgroundAIBulkJobs() {
            let workID = "queue-\(job.id)"
            var payload: [String: Any] = [
                "work_id": workID,
                "kind": "background_queue",
                "tool": "decide_background_ai_job",
                "about": "\(job.queue.displayName): \(job.remainingSourceCount.formatted()) source\(job.remainingSourceCount == 1 ? "" : "s") left (\(job.decision.rawValue)); \(job.reason)",
                "job_id": job.id,
                "queue": job.queue.rawValue,
                "remaining_source_count": job.remainingSourceCount,
                "spends_money": true,
            ]
            if let decidedAt = job.decidedAt {
                payload["started_at"] = formatter.string(from: decidedAt)
                payload["running_seconds"] = seconds(since: decidedAt)
            }
            work.append(RunningAIWork(workID: workID, aliases: [job.id], home: .backgroundQueue(jobID: job.id), spendsMoney: true, payload: payload))
        }
        return work
    }

    private func listRunningAIWork() async throws -> String {
        let work = try await runningAIWork()
        var payload: [String: Any] = [
            "generated_at": KnowledgeStore.iso8601Formatter.string(from: Date()),
            "work": work.map(\.payload),
            "spending_count": work.filter(\.spendsMoney).count,
        ]
        let stopped = AIInFlightCalls.current.stoppedSteps
        if !stopped.isEmpty {
            payload["stopped_steps"] = stopped.map { ["step": $0.name, "task": $0.step] }
        }
        if work.isEmpty { payload["message"] = "Nothing is running." }
        return try jsonString(payload)
    }

    private func cancelAIWork(workIDs: [String], all: Bool) async throws -> String {
        let requested = workIDs.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        guard all || !requested.isEmpty else {
            throw MCPError.invalidInput("Pass work_ids from list_running_ai_work, or all: true to stop everything that is spending money.")
        }
        let running = try await runningAIWork()
        var targets: [RunningAIWork] = []
        var notRunning: [String] = []
        if all {
            targets = running.filter(\.spendsMoney)
        }
        for id in requested {
            if let match = running.first(where: { $0.workID == id || $0.aliases.contains(id) }) {
                if !targets.contains(where: { $0.workID == match.workID }) { targets.append(match) }
            } else {
                notRunning.append(id)
            }
        }

        var results: [[String: Any]] = []
        for target in targets {
            var result: [String: Any] = [
                "work_id": target.workID,
                "kind": target.payload["kind"] ?? NSNull(),
                "tool": target.payload["tool"] ?? NSNull(),
            ]
            switch target.home {
            case .registry:
                if MCPRunningWork.shared.stop(target.workID, by: .assistant) != nil {
                    result["status"] = "stopping"
                    result["message"] = "The request in flight is aborted and nothing further is started. What it already saved stays."
                } else {
                    result["status"] = "already_finished"
                }
            case .explainerVideo(let jobID):
                await MainActor.run { ExplainerVideoGenerationCoordinator.shared.cancel(jobID) }
                result["status"] = "stopping"
                result["message"] = "The video is discarded. Scenes already filmed were billed."
            case .mnemonicReading(let readingID):
                await MainActor.run { MnemonicReadingCoordinator.shared.cancel(readingID) }
                result["status"] = "stopping"
                result["message"] = "The sources written before the stop keep their questions; the rest wait in the reading, pending."
            case .textToSpeechAudio:
                let stopped = await MainActor.run { SourceAudioGenerationQueue.shared.cancel(sourceIDs: nil) }
                result["status"] = stopped.cancelled.isEmpty ? "already_finished" : "stopped"
                result["cancelled_source_ids"] = stopped.cancelled.sorted()
                result["message"] = "Finished audio chunks stay cached, so generating these sources again later costs nothing for those parts."
            case .scheduledTask(let taskID):
                let stopped = await MainActor.run { ScheduledTaskRunner.shared.stop(taskID: taskID) }
                result["status"] = stopped ? "stopped" : "not_stoppable_now"
                result["message"] = stopped
                    ? "The chat keeps the reply so far; the run is recorded as stopped."
                    : "The run is between turns or has just finished; list again and retry if it is still running."
            case .backgroundQueue(let jobID):
                do {
                    let outcome = try await notebookFileStorage.stopBackgroundAIBulkJob(id: jobID)
                    result["status"] = outcome.heldSourceCount > 0 ? "stopped" : "already_finished"
                    result["held_source_count"] = outcome.heldSourceCount
                    if let held = outcome.heldJobID {
                        result["held_job_id"] = held
                        result["message"] = "\(outcome.heldSourceCount.formatted()) source\(outcome.heldSourceCount == 1 ? "" : "s") the drain had not reached wait again in get_background_ai_jobs (job \(held)): decide_background_ai_job with skip drops them, run_all runs them. A source the drain had already picked up finishes."
                    }
                } catch KnowledgeStoreError.invalidData(let message) {
                    result["status"] = "already_finished"
                    result["message"] = message
                }
            case .modelStep(let step):
                let cancelled = AIInFlightCalls.current.stop(step: step)
                result["status"] = "stopped"
                result["cancelled_requests"] = cancelled
                result["message"] = AIInFlightCalls.staysStopped(step)
                    ? "\(AIInFlightCalls.stepName(step)) is stopped for every source: its requests in flight are aborted, and it does not run again, on any Mac of the account, until resume_ai_work or the learner's Resume under Running in the background. What the learner asks for themselves still runs."
                    : "\(AIInFlightCalls.stepName(step))'s requests in flight are aborted. The learner asked for this work, so asking again runs it."
            case .automaticAudio:
                let generated = await MainActor.run { () -> Int in
                    let generated = AutomaticSourceAudioGenerationService.shared.progress?.completedCount ?? 0
                    AutomaticSourceAudioGenerationService.shared.stopFromBackgroundWork()
                    return generated
                }
                result["status"] = "stopped"
                result["sources_made"] = generated
                result["message"] = "Automatic audio is stopped mid-source; the sources already made keep their audio. It does not start again, on any Mac of the account, until resume_ai_work with automatic_audio or the learner's Resume. Its switches stay as they are."
            }
            results.append(result)
        }

        var payload: [String: Any] = [
            "stopped": results,
            "stopped_count": results.filter { ["stopping", "stopped"].contains($0["status"] as? String ?? "") }.count,
        ]
        if !notRunning.isEmpty {
            payload["not_running"] = notRunning
            payload["note"] = "Not running on this Mac: finished already, never started, or running on another device."
        }
        if targets.isEmpty { payload["message"] = "Nothing matching was running." }
        return try jsonString(payload)
    }

    private func resumeAIWork(steps requested: [String], all: Bool) async throws -> String {
        let steps = requested.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        guard all || !steps.isEmpty else {
            throw MCPError.invalidInput("Pass steps from list_running_ai_work's stopped_steps (their task values), or all: true.")
        }
        let stopped = Set(AIInFlightCalls.current.stoppedSteps.map(\.step))
        let targets = all ? stopped.sorted() : steps.filter { stopped.contains($0) }
        for step in targets {
            if step == AutomaticAudioStep.step {
                await MainActor.run { AutomaticSourceAudioGenerationService.shared.resumeAfterStop() }
            } else {
                AIInFlightCalls.current.resume(step: step)
            }
        }
        var payload: [String: Any] = [
            "resumed": targets.map { ["step": AIInFlightCalls.stepName($0), "task": $0] },
        ]
        let notStopped = all ? [] : steps.filter { !stopped.contains($0) }
        if !notStopped.isEmpty { payload["not_stopped"] = notStopped }
        if targets.isEmpty { payload["message"] = "Nothing matching was stopped." }
        return try jsonString(payload)
    }
}
#endif
