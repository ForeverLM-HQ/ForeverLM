#if os(macOS)
import SwiftUI

// MARK: - What is running in the background, and what it costs
//
// The product owner, clicking Listen and then looking away: "when i click away; what is
// happening? … whenever things are going on in the background that cost money,
// there should probably be an indicator in the bottom left that i can click to
// see progress." Narrations, explainer videos, mnemonic readings, scheduled
// task runs and paid assistant calls each kept their progress in a home of
// their own, and the only places that drew it were the screens that started
// them. This is the one place that lists them all, with a Stop on each. It
// reads the homes `list_running_ai_work` reads, and stops work through the
// same handles.

/// One piece of paid background work, as the popover draws it.
struct BackgroundWorkItem: Identifiable, Equatable {
    enum Kind: Equatable {
        case narration, video, reading, scheduledTask, assistantCall, modelCall

        var systemImage: String {
            switch self {
            case .narration: return "waveform"
            case .video: return "film"
            case .reading: return "brain.head.profile"
            case .scheduledTask: return "clock"
            case .assistantCall: return "sparkles"
            case .modelCall: return "text.append"
            }
        }
    }

    /// How Stop reaches it.
    enum Stop: Equatable {
        case narration(sourceID: String)
        /// Narrations waiting their turn in the queue, listed as one row so a
        /// book's three hundred chapters do not fill the list.
        case queuedNarrations(sourceIDs: [String])
        case video(jobID: String)
        case reading(id: String)
        case scheduledTask(id: String)
        case registry(id: String)
        /// A step of the app's own processing (Text-to-Speech Preparation,
        /// Paper Metadata), for every source it is running on.
        case modelStep(step: String)
        /// Automatic source audio's run (`AutomaticSourceAudioGenerationService`).
        case automaticAudio
    }

    let id: String
    let kind: Kind
    /// Nil for a narration the monitor knows only by source id; the view names
    /// it from the library.
    var title: String?
    var sourceID: String?
    var detail: String
    /// Share done, when the work reports one.
    var fraction: Double?
    var startedAt: Date?
    /// "$0.42 of $3.00" for an assistant call that has a ceiling.
    var spend: String?
    let stop: Stop
    /// The sources a model step is working on right now, for the row's
    /// "Show sources" list (product owner, 2026-10-24: "it would be nice if
    /// you could click to show the sources getting cleaned up").
    var sources: [Source] = []

    struct Source: Identifiable, Equatable {
        /// The library source, when the call named one; the list opens it.
        let sourceID: String?
        /// What the call called it, for a source the library no longer lists.
        let fallbackTitle: String
        var id: String { sourceID ?? "title-\(fallbackTitle)" }
    }
}

/// A narration that ended and has not been dismissed, shown beside the
/// running work (product owner, 2026-10-08: "it should be in the bottom left
/// as a status indicator").
struct FinishedNarration: Identifiable, Equatable {
    let id: String
    let title: String
    let outcome: String
    let detail: String?
    let isProblem: Bool
}

@MainActor
final class BackgroundWorkMonitor: ObservableObject {
    static let shared = BackgroundWorkMonitor()

    @Published private(set) var items: [BackgroundWorkItem] = []
    @Published private(set) var finished: [FinishedNarration] = []
    /// Steps the learner stopped that this Mac still lists, until they resume
    /// them or clear the row. A cleared row stays stopped; it is `dismissedHeld`.
    @Published private(set) var stopped: [AIInFlightCalls.StoppedStep] = []
    /// Stopped steps whose row this Mac has cleared. Resume is in the Stop menu.
    @Published private(set) var dismissedHeld: [AIInFlightCalls.StoppedStep] = []

    private var timer: Timer?
    /// Step ids hidden from the Stopped list on this Mac.
    private var dismissedStopped: Set<String> = []
    private var didLoadDismissals = false
    private var removalObserver: NSObjectProtocol?
    /// When each narration was first seen running, for how long it has taken
    /// and how long is left: the speech service records no start of its own
    /// for a run the learner began with Listen.
    private var firstSeen: [String: Date] = [:]

    private init() {}

    /// Starts the one-second refresh. The registry and the scheduled-task
    /// runner do not publish, so a quiet poll is the simplest way to see them;
    /// it publishes only when the list changed.
    func start() {
        guard timer == nil else { return }
        removalObserver = NotificationCenter.default.addObserver(
            forName: .libraryItemsRemoved, object: nil, queue: .main
        ) { note in
            let ids = Set(note.userInfo?["ids"] as? [String] ?? [])
            Task { @MainActor in BackgroundWorkMonitor.shared.stopWork(forRemoved: ids) }
        }
        refresh()
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
        timer.tolerance = 0.3
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func refresh() {
        loadDismissalsIfNeeded()
        // A stop made on another Mac refuses what starts here next; what was
        // already running here is cancelled now.
        AIInFlightCalls.shared.cancelInFlightOfStoppedSteps()
        let current = collect()
        if current != items { items = current }
        let ended = Self.collectFinished()
        if ended != finished { finished = ended }
        let held = AIInFlightCalls.shared.stoppedSteps
        let retained = Self.retainedDismissals(dismissedStopped, held: Set(held.map(\.step)))
        if retained != dismissedStopped {
            dismissedStopped = retained
            persistDismissals()
        }
        let visible = Self.shownStopped(held, dismissed: dismissedStopped)
        if visible != stopped { stopped = visible }
        let hidden = held.filter { dismissedStopped.contains($0.step) }
        if hidden != dismissedHeld { dismissedHeld = hidden }
    }

    /// Rows still shown under Stopped. A dismissal hides the row on this Mac;
    /// the step stays stopped until Resume.
    nonisolated static func shownStopped(
        _ held: [AIInFlightCalls.StoppedStep],
        dismissed: Set<String>
    ) -> [AIInFlightCalls.StoppedStep] {
        held.filter { !dismissed.contains($0.step) }
    }

    /// Dismissals for steps that are no longer stopped are dropped, so the
    /// next stop of that step shows a row again.
    nonisolated static func retainedDismissals(_ dismissed: Set<String>, held: Set<String>) -> Set<String> {
        dismissed.intersection(held)
    }

    private func loadDismissalsIfNeeded() {
        guard !didLoadDismissals else { return }
        didLoadDismissals = true
        dismissedStopped = Set(Preferences.value(Prefs.Spend.dismissedStoppedSteps) ?? [])
    }

    private func persistDismissals() {
        if dismissedStopped.isEmpty {
            Preferences.reset(Prefs.Spend.dismissedStoppedSteps)
        } else {
            Preferences.set(dismissedStopped.sorted(), for: Prefs.Spend.dismissedStoppedSteps)
        }
    }

    /// Hides a stopped row. The step stays stopped on every Mac until Resume.
    func dismiss(_ step: AIInFlightCalls.StoppedStep) {
        loadDismissalsIfNeeded()
        guard !dismissedStopped.contains(step.step) else { return }
        dismissedStopped.insert(step.step)
        persistDismissals()
        refresh()
    }

    /// Holds a step that runs on its own, whether or not it is running now
    /// (product owner, 2026-12-03: "also need the ability to stop stuff when
    /// needed"): a step only lists while a request is in flight, so between
    /// requests its row and its Stop are not there to press.
    func stop(step: String) {
        // A stop the learner just made shows its row, even if an older one was cleared.
        loadDismissalsIfNeeded()
        if dismissedStopped.remove(step) != nil { persistDismissals() }
        if step == AutomaticAudioStep.step {
            AutomaticSourceAudioGenerationService.shared.stopFromBackgroundWork()
        } else {
            AIInFlightCalls.shared.stop(step: step)
        }
        refresh()
    }

    /// Steps that run on their own and are not held now, by name, for the Stop menu.
    var stoppableSteps: [AIInFlightCalls.StoppedStep] {
        let held = Set(stopped.map(\.step)).union(dismissedHeld.map(\.step))
        return AIInFlightCalls.backgroundSteps
            .filter { !held.contains($0) }
            .map { AIInFlightCalls.StoppedStep(step: $0) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    /// Stops everything running now and holds every step that runs on its own,
    /// until the learner resumes them.
    func stopEverything() {
        for item in items { stop(item) }
        for step in stoppableSteps { stop(step: step.step) }
        refresh()
    }

    func resumeAll() {
        for step in stopped { resume(step) }
    }

    func resume(_ step: AIInFlightCalls.StoppedStep) {
        if step.step == AutomaticAudioStep.step {
            AutomaticSourceAudioGenerationService.shared.resumeAfterStop()
        } else {
            AIInFlightCalls.shared.resume(step: step.step)
        }
        refresh()
    }

    func dismissFinished() {
        SourceAudioGenerationQueue.shared.dismissFinished()
        refresh()
    }

    /// Narrations that ended since the learner last dismissed the list: the
    /// ones that need a word (failed, skipped) one by one, the rest counted.
    private static func collectFinished() -> [FinishedNarration] {
        let queue = SourceAudioGenerationQueue.shared
        let ended = queue.items.filter { !$0.status.isActive && ($0.endedAt ?? .distantPast) > queue.panelDismissedAt }
        var result: [FinishedNarration] = []
        for item in ended where item.status != .ready && item.status != .cancelled {
            result.append(FinishedNarration(
                id: "finished-\(item.sourceID)",
                title: item.title,
                outcome: item.status.label.capitalized,
                detail: item.status.detail,
                isProblem: true
            ))
        }
        let ready = ended.filter { $0.status == .ready }.count
        if ready > 0 {
            result.append(FinishedNarration(
                id: "finished-ready",
                title: ready == 1 ? "1 narration is ready" : "\(ready) narrations are ready",
                outcome: "Ready",
                detail: nil,
                isProblem: false
            ))
        }
        return result
    }

    func stop(_ item: BackgroundWorkItem) {
        switch item.stop {
        case .narration(let sourceID):
            ArticleSpeechService.shared.stopMakingNarration(sourceID: sourceID)
        case .queuedNarrations(let sourceIDs):
            _ = SourceAudioGenerationQueue.shared.cancel(sourceIDs: Set(sourceIDs))
        case .video(let jobID):
            ExplainerVideoGenerationCoordinator.shared.cancel(jobID)
        case .reading(let id):
            MnemonicReadingCoordinator.shared.cancel(id)
        case .scheduledTask(let id):
            _ = ScheduledTaskRunner.shared.stop(taskID: id)
        case .registry(let id):
            _ = MCPRunningWork.shared.stop(id, by: .learner)
        case .modelStep(let step):
            AIInFlightCalls.shared.stop(step: step)
        case .automaticAudio:
            AutomaticSourceAudioGenerationService.shared.stopFromBackgroundWork()
        }
        refresh()
    }

    /// The work the app runs for one source stops when the source leaves the
    /// library (`KnowledgeStore.stopWorkForRemovedSources`, which cancels its
    /// AI requests): its narration, a video made about it, and a mnemonic
    /// reading that reads nothing else. Nothing is left stopped to resume.
    func stopWork(forRemoved ids: Set<String>) {
        guard !ids.isEmpty else { return }
        let speech = ArticleSpeechService.shared
        for id in ids where speech.isMakingNarration(id) {
            speech.stopMakingNarration(sourceID: id)
        }
        let queued = ids.intersection(SourceAudioGenerationQueue.shared.activeSourceIDs)
        if !queued.isEmpty {
            _ = SourceAudioGenerationQueue.shared.cancel(sourceIDs: queued)
        }
        let videos = ExplainerVideoGenerationCoordinator.shared
        for job in videos.jobs where job.sourceID.map({ ids.contains($0) }) == true {
            videos.cancel(job.id)
        }
        let readings = MnemonicReadingCoordinator.shared
        for run in readings.runs where !run.sourceIDs.isEmpty && run.sourceIDs.allSatisfy({ ids.contains($0) }) {
            readings.cancel(run.id)
        }
        refresh()
    }

    private func collect() -> [BackgroundWorkItem] {
        var items: [BackgroundWorkItem] = []

        // Narrations: Listen's, Generate Audio's and the assistants' queue,
        // each source once. Listen's request counts from the click, so the
        // price question and the preparation show before a first part lands.
        let speech = ArticleSpeechService.shared
        let queue = SourceAudioGenerationQueue.shared
        let queued = queue.items.filter { $0.status.isActive }
        var narrationIDs = Set(queued.map(\.sourceID))
        narrationIDs.formUnion(speech.narrationRequests.sourceIDs)
        narrationIDs.formUnion(speech.backgroundGenerationSourceIDs)
        var waiting: [SourceAudioGenerationItem] = []
        for sourceID in narrationIDs.sorted() {
            let item = queued.first { $0.sourceID == sourceID }
            if item?.status == .queued, speech.backgroundGenerationProgress[sourceID] == nil {
                waiting.append(item!)
                continue
            }
            let progress = speech.backgroundGenerationProgress[sourceID]
            let started = firstSeen[sourceID] ?? Date()
            firstSeen[sourceID] = started
            let detail: String
            if let progress {
                var line = "\(progress.completedChunks) of \(progress.totalChunks) parts made"
                if progress.failedChunks > 0 {
                    line += " · \(progress.failedChunks) failed, retrying"
                }
                // The time left, once enough has landed to say: the parts are
                // made in parallel, so the average so far is a fair guide.
                if progress.completedChunks >= 5, progress.completedChunks < progress.totalChunks {
                    let perPart = Date().timeIntervalSince(started) / Double(progress.completedChunks)
                    let left = Int(perPart * Double(progress.totalChunks - progress.completedChunks))
                    line += " · about \(left >= 90 ? "\((left + 30) / 60) min" : "\(max(left, 5)) s") left"
                }
                detail = line
            } else {
                detail = speech.narrationStages[sourceID] ?? "Getting started"
            }
            items.append(BackgroundWorkItem(
                id: "narration-\(sourceID)",
                kind: .narration,
                title: item?.title,
                sourceID: sourceID,
                detail: detail,
                fraction: progress?.fractionCompleted,
                startedAt: item?.enqueuedAt ?? started,
                spend: nil,
                stop: .narration(sourceID: sourceID)
            ))
        }

        firstSeen = firstSeen.filter { narrationIDs.contains($0.key) }
        if !waiting.isEmpty {
            items.append(BackgroundWorkItem(
                id: "narration-waiting",
                kind: .narration,
                title: waiting.count == 1 ? waiting[0].title : "\(waiting.count) narrations",
                sourceID: nil,
                detail: "Waiting their turn",
                fraction: nil,
                startedAt: waiting.map(\.enqueuedAt).min(),
                spend: nil,
                stop: .queuedNarrations(sourceIDs: waiting.map(\.sourceID))
            ))
        }

        // Automatic source audio makes narrations of its own, one source after
        // another, with nothing else showing them.
        if let progress = AutomaticSourceAudioGenerationService.shared.progress {
            var detail = "\(progress.completedCount) of \(progress.totalCount) made"
            if let current = progress.currentTitle { detail = "\(current) · " + detail }
            items.append(BackgroundWorkItem(
                id: "automatic-audio",
                kind: .narration,
                title: AIInFlightCalls.stepName(AutomaticAudioStep.step),
                sourceID: nil,
                detail: detail,
                fraction: progress.fractionCompleted,
                startedAt: nil,
                spend: nil,
                stop: .automaticAudio
            ))
        }

        for job in ExplainerVideoGenerationCoordinator.shared.jobs {
            var fraction: Double?
            if case .drawingScenes(let done, let total) = job.stage, total > 0 {
                fraction = Double(done) / Double(total)
            }
            items.append(BackgroundWorkItem(
                id: "video-\(job.id)",
                kind: .video,
                title: job.concept,
                sourceID: nil,
                detail: job.stage.label,
                fraction: fraction,
                startedAt: job.startedAt,
                spend: nil,
                stop: .video(jobID: job.id)
            ))
        }

        // A reading an assistant started is its registry entry below.
        for run in MnemonicReadingCoordinator.shared.runs where run.workID == nil {
            items.append(BackgroundWorkItem(
                id: "reading-\(run.id)",
                kind: .reading,
                title: run.title,
                sourceID: nil,
                detail: run.progress.label,
                fraction: nil,
                startedAt: run.startedAt,
                spend: nil,
                stop: .reading(id: run.id)
            ))
        }

        let runner = ScheduledTaskRunner.shared
        for taskID in runner.runningTaskIDs.sorted() {
            let title = runner.details.first { $0.task.id == taskID }?.task.title ?? "A scheduled task"
            items.append(BackgroundWorkItem(
                id: "task-\(taskID)",
                kind: .scheduledTask,
                title: title,
                sourceID: nil,
                detail: "Running",
                fraction: nil,
                startedAt: nil,
                spend: nil,
                stop: .scheduledTask(id: taskID)
            ))
        }

        // Paid assistant calls and what tools leave running. Calls with no
        // ceiling are not paid work, and a text-to-speech call is the
        // narration row above.
        for entry in MCPRunningWork.shared.snapshot
        where entry.spendLimitUSD != nil && entry.stopRequestedAt == nil && entry.tool != "generate_source_audio" {
            var spend: String?
            // The ceiling still stops the call, but the row never shows it, and a
            // job that rounds to $0.00 (free models) shows no spend at all.
            if entry.spentUSD >= 0.005 {
                spend = String(format: "$%.2f", entry.spentUSD)
            }
            items.append(BackgroundWorkItem(
                id: "registry-\(entry.id)",
                kind: .assistantCall,
                title: entry.tool.replacingOccurrences(of: "_", with: " ").capitalized,
                sourceID: nil,
                detail: entry.detail ?? entry.about ?? "Asked by an assistant",
                fraction: nil,
                startedAt: entry.startedAt,
                spend: spend,
                stop: .registry(id: entry.id)
            ))
        }

        // Model calls the app makes for the library on its own: reading a
        // paper's first page, cleaning its text for Listen, formatting a
        // transcript. A call must have run a second before it is listed, so a
        // quick one does not flash the spinner. One row per step, since Stop
        // stops the step wherever it runs: a queue would only move a stopped
        // source's spend on to the next source.
        let now = Date()
        var steps: [String: [AIInFlightCalls.Entry]] = [:]
        for entry in AIInFlightCalls.shared.snapshot where now.timeIntervalSince(entry.startedAt) >= 1 {
            steps[entry.step, default: []].append(entry)
        }
        let earliest = steps.mapValues { $0.map(\.startedAt).min() ?? now }
        for step in steps.keys.sorted(by: { (earliest[$0]!, $0) < (earliest[$1]!, $1) }) {
            let entries = steps[step]!
            // What it is working on: the source, or how many.
            let subjects = Set(entries.map { $0.subjectID ?? $0.sourceTitle ?? "" })
            var detail: [String] = []
            if subjects.count > 1 {
                detail.append("\(subjects.count) sources")
            } else if let title = entries.lazy.compactMap(\.sourceTitle).first {
                detail.append(title)
            }
            // The model each request is with, as the model picker names it.
            var models: [String] = []
            for entry in entries {
                guard let provider = entry.provider, let id = entry.model else { continue }
                let name = AIModelCatalog.pickerName(provider: provider, modelID: id)
                if !models.contains(name) { models.append(name) }
            }
            if !models.isEmpty { detail.append(models.sorted().joined(separator: ", ")) }
            if entries.count > 1 { detail.append("\(entries.count) requests") }
            var sources: [BackgroundWorkItem.Source] = []
            for entry in entries {
                let source = BackgroundWorkItem.Source(sourceID: entry.subjectID, fallbackTitle: entry.sourceTitle ?? "")
                if (source.sourceID != nil || !source.fallbackTitle.isEmpty), !sources.contains(where: { $0.id == source.id }) {
                    sources.append(source)
                }
            }
            items.append(BackgroundWorkItem(
                id: "model-\(step)",
                kind: .modelCall,
                title: AIInFlightCalls.stepName(step),
                sourceID: nil,
                detail: detail.joined(separator: " · "),
                fraction: nil,
                startedAt: earliest[step],
                spend: nil,
                stop: .modelStep(step: step),
                sources: sources
            ))
        }
        return items
    }
}

/// The rail's OpenRouter button: always there, still and grey (a ring, when
/// one thing reports its share), and it opens the AI panel — what runs now,
/// what has run, the key and its limits (`AIUsagePanel`).
struct BackgroundWorkButton: View {
    @ObservedObject var monitor: BackgroundWorkMonitor
    /// Opens a Settings pane from a row in the panel.
    let onOpenSettings: (SettingsPane) -> Void
    @Environment(StudioViewModel.self) private var vm
    /// The window this button is in. Absent outside a Studio window.
    @Environment(StudioWindowState.self) private var windowState: StudioWindowState?
    @State private var isShown = false

    var body: some View {
        Button { isShown.toggle() } label: {
            indicator
                .frame(width: 36, height: 30)
                .contentShape(Rectangle())
        }
        .buttonStyle(.hoverWash(cornerRadius: 7, inset: 0))
        .railTooltip(helpText)
        .accessibilityLabel("AI Usage")
        .accessibilityValue(accessibilityState)
        .accessibilityIdentifier("rail.backgroundWork")
        .popover(isPresented: $isShown, arrowEdge: .trailing) {
            AIUsagePanel(
                monitor: monitor,
                title: title(for:),
                sourceTitle: sourceTitle(for:),
                onOpenSource: { sourceID in
                    isShown = false
                    Task { await vm.revealSourceInReader(sourceID) }
                },
                onOpenSettings: { pane in
                    isShown = false
                    onOpenSettings(pane)
                },
                onClose: { isShown = false }
            )
        }
        // Anything that asks for AI Usage (a missing key, a refused call)
        // lands here: Settings has no pane for it.
        .onChange(of: vm.aiUsageOpenRequest) { _, _ in
            if vm.isRequestTarget(vm.aiUsageOpenWindowID, windowState) { isShown = true }
        }
    }

    private var accessibilityState: String {
        if !monitor.items.isEmpty { return "\(monitor.items.count) running" }
        if !monitor.finished.isEmpty { return "Finished" }
        return monitor.stopped.isEmpty ? "Idle" : "Stopped"
    }

    private var helpText: String {
        switch monitor.items.count {
        case 0 where !monitor.finished.isEmpty: return "Audio finished — click to see how it went"
        case 0 where !monitor.stopped.isEmpty: return "Stopped work — click to resume it"
        case 0: return "AI Usage — what is running, what has run, your key"
        case 1: return "1 thing is running in the background — click to see it"
        default: return "\(monitor.items.count) things are running in the background — click to see them"
        }
    }

    @ViewBuilder
    private var indicator: some View {
        if monitor.items.isEmpty && !monitor.finished.isEmpty {
            let hasProblem = monitor.finished.contains { $0.isProblem }
            Image(systemName: hasProblem ? "exclamationmark.circle" : "checkmark.circle")
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(hasProblem ? Color.orange : Color.secondary)
        } else if monitor.items.isEmpty && !monitor.stopped.isEmpty {
            // Only stopped steps are left: a pause, until they are resumed.
            Image(systemName: "pause.circle")
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(Color.secondary)
        } else if monitor.items.count == 1, let fraction = monitor.items[0].fraction {
            ZStack {
                Circle().stroke(Color.primary.opacity(0.15), lineWidth: 2)
                Circle()
                    .trim(from: 0, to: max(0.04, fraction))
                    .stroke(Color.accentColor, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                    .rotationEffect(.degrees(-90))
            }
            .frame(width: 16, height: 16)
        } else {
            // Still and grey: a spinning wheel in the rail is a distraction
            // (product owner, 2026-10-11: "not spinning because that's
            // distraction"). The popover says what is running.
            Image("OpenRouterIcon")
                .renderingMode(.template)
                .resizable()
                .scaledToFit()
                .frame(width: 18, height: 18)
                .foregroundStyle(Color.secondary)
        }
    }

    private func sourceTitle(for source: BackgroundWorkItem.Source) -> String {
        if let id = source.sourceID, let title = vm.articlesById[id]?.title, !title.isEmpty { return title }
        return source.fallbackTitle.isEmpty ? "A source" : source.fallbackTitle
    }

    private func title(for item: BackgroundWorkItem) -> String {
        if let title = item.title, !title.isEmpty { return title }
        if let sourceID = item.sourceID,
           let title = vm.articles.first(where: { $0.id == sourceID })?.title {
            return title
        }
        return "Narration"
    }
}

/// The rows of what runs, ended and is stopped, for the AI panel's
/// "Running now" section (`AIUsagePanel`).
struct BackgroundWorkList: View {
    @ObservedObject var monitor: BackgroundWorkMonitor
    let title: (BackgroundWorkItem) -> String
    /// Opens a Settings pane, for a row's Change Model link.
    let onOpenSettings: (SettingsPane) -> Void
    /// A listed source's name, from the library when it still lists it.
    let sourceTitle: (BackgroundWorkItem.Source) -> String
    /// Opens a listed source in the Reader.
    let onOpenSource: (String) -> Void

    /// Rows whose sources are listed.
    @State private var expanded: Set<String> = []

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if monitor.items.isEmpty {
                Text("Nothing is running.")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }
            ForEach(monitor.items) { item in
                row(item)
            }
            if !monitor.finished.isEmpty {
                Divider()
                Text("Finished")
                    .font(.system(size: 12.5, weight: .semibold))
                ForEach(monitor.finished) { done in
                    finishedRow(done)
                }
                Button("Dismiss") { monitor.dismissFinished() }
                    .controlSize(.small)
                    .accessibilityIdentifier("rail.backgroundWork.dismiss")
            }
            if !monitor.stopped.isEmpty {
                Divider()
                HStack {
                    Text("Stopped")
                        .font(.system(size: 12.5, weight: .semibold))
                    Spacer(minLength: 0)
                    if monitor.stopped.count > 1 {
                        Button { monitor.resumeAll() } label: {
                            Text("Resume All")
                                .font(.system(size: 11.5, weight: .medium))
                                .padding(.horizontal, 6)
                                .frame(height: 20)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.hoverWash(cornerRadius: 5, inset: 0))
                        .help("Let every stopped task run again")
                        .accessibilityIdentifier("rail.backgroundWork.resumeAll")
                    }
                }
                ForEach(monitor.stopped) { step in
                    stoppedRow(step)
                }
            }
            Divider()
            stopMenu
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Stop for any task that runs on its own, running or not, and for all of
    /// it at once. A stopped task waits under Stopped until it is resumed.
    private var stopMenu: some View {
        Menu {
            Button("Stop Everything") { monitor.stopEverything() }
                .help("Stop what is running and hold every background task until you resume it")
            Divider()
            ForEach(monitor.stoppableSteps) { step in
                Button(step.name) { monitor.stop(step: step.step) }
            }
            if !monitor.dismissedHeld.isEmpty {
                Divider()
                ForEach(monitor.dismissedHeld) { step in
                    Button("Resume \(step.name)") { monitor.resume(step) }
                }
            }
        } label: {
            Text("Stop a Background Task")
                .font(.system(size: 11.5, weight: .medium))
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.visible)
        .fixedSize()
        .help("Hold a task that runs on its own, or resume one cleared from this list")
        .accessibilityIdentifier("rail.backgroundWork.stopMenu")
    }

    /// What Stop does, where it does more than stop the row.
    private func stopHelp(_ item: BackgroundWorkItem) -> String {
        switch item.stop {
        case .modelStep(let step) where AIInFlightCalls.staysStopped(step):
            return "Stop \(title(item)) for every source until you resume it"
        case .modelStep:
            return "Stop \(title(item)) for every source"
        case .automaticAudio:
            return "Stop automatic audio until you resume it"
        default:
            return "Stop"
        }
    }

    /// A step the learner stopped: it waits, on every Mac of the account,
    /// until they resume it. ✕ clears the row on this Mac and leaves the stop.
    private func stoppedRow(_ step: AIInFlightCalls.StoppedStep) -> some View {
        HStack(alignment: .center, spacing: 8) {
            Image(systemName: "pause.circle")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .frame(width: 16)
            Text(step.name)
                .font(.system(size: 12.5, weight: .medium))
                .lineLimit(2)
            Spacer(minLength: 0)
            Button { monitor.resume(step) } label: {
                Text("Resume")
                    .font(.system(size: 11.5, weight: .medium))
                    .padding(.horizontal, 6)
                    .frame(height: 20)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.hoverWash(cornerRadius: 5, inset: 0))
            .help("Let \(step.name) run again")
            .accessibilityLabel("Resume \(step.name)")
            .accessibilityIdentifier("rail.backgroundWork.resume")
            Button { monitor.dismiss(step) } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 20, height: 20)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.hoverWash(cornerRadius: 5, inset: 0))
            .help("Clear \(step.name) from this list. It stays stopped until you resume it")
            .accessibilityLabel("Dismiss \(step.name)")
            .accessibilityIdentifier("rail.backgroundWork.dismissStopped")
        }
    }

    private func finishedRow(_ done: FinishedNarration) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: done.isProblem ? "exclamationmark.triangle" : "checkmark.circle")
                .font(.system(size: 12))
                .foregroundStyle(done.isProblem ? Color.orange : Color.secondary)
                .frame(width: 16)
            VStack(alignment: .leading, spacing: 2) {
                Text(done.title)
                    .font(.system(size: 12.5, weight: .medium))
                    .lineLimit(2)
                if done.isProblem {
                    Text([done.outcome, done.detail].compactMap { $0 }.joined(separator: " — "))
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    /// Where the model behind a running step is set: its ledger task is the
    /// step's name, the same key the Activity list links from.
    private func modelSetting(of item: BackgroundWorkItem) -> AIModelSetting? {
        guard case .modelStep(let step) = item.stop else { return nil }
        return AIModelSetting(task: step)
    }

    private func sourceList(_ sources: [BackgroundWorkItem.Source]) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 2) {
                ForEach(sources) { source in
                    let name = sourceTitle(source)
                    if let id = source.sourceID {
                        Button { onOpenSource(id) } label: {
                            Text(name)
                                .font(.system(size: 11.5))
                                .lineLimit(2)
                                .multilineTextAlignment(.leading)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.link)
                        .help("Open \(name)")
                    } else {
                        Text(name)
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    }
                }
            }
        }
        .frame(maxHeight: 140)
        .fixedSize(horizontal: false, vertical: sources.count <= 6)
    }

    private func row(_ item: BackgroundWorkItem) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: item.kind.systemImage)
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .frame(width: 16)
            VStack(alignment: .leading, spacing: 3) {
                Text(title(item))
                    .font(.system(size: 12.5, weight: .medium))
                    .lineLimit(2)
                Text(item.detail)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                // A bar only for work that reports its share; the rail's
                // spinner already says the rest is running (product owner, 2026-10-10).
                if let fraction = item.fraction {
                    ProgressView(value: fraction).controlSize(.small)
                }
                HStack(spacing: 6) {
                    if let startedAt = item.startedAt {
                        Text(startedAt, style: .relative)
                    }
                    if let spend = item.spend { Text("· \(spend)") }
                }
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                HStack(spacing: 12) {
                    if !item.sources.isEmpty {
                        Button(expanded.contains(item.id) ? "Hide Sources" : "Show Sources") {
                            if !expanded.insert(item.id).inserted { expanded.remove(item.id) }
                        }
                        .buttonStyle(.link)
                        .font(.system(size: 11))
                        .help("The sources \(title(item)) is working on")
                        .accessibilityIdentifier("rail.backgroundWork.showSources")
                    }
                    if let setting = modelSetting(of: item) {
                        Button("Change Model…") { setting.open(onOpenSettings) }
                            .buttonStyle(.link)
                            .font(.system(size: 11))
                            .help(setting.help)
                    }
                }
                if expanded.contains(item.id) {
                    sourceList(item.sources)
                }
            }
            Spacer(minLength: 0)
            Button { monitor.stop(item) } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 20, height: 20)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.hoverWash(cornerRadius: 5, inset: 0))
            .help(stopHelp(item))
            .accessibilityLabel("Stop \(title(item))")
        }
    }
}
#endif
