import Combine
import Foundation
import OSLog
import WatchConnectivity

// The phone's half of the Apple Watch app (Watch/). The watch holds no library:
// this deals it today's cards as the phone's card review deals them, the
// narrated sources it can start, what is playing, and the bout's clock, and
// writes back what the watch answers.
//
// - Today's cards: `MobileCardReviewSession.Backend.live()`, over every
//   notebook, as the phone's own review opens. Each grade is decided and
//   written exactly as the phone's sitting writes a self-graded answer
//   (`MobileSelfGradedAnswer`, `MobileMemoryAttemptRecorder.recordSelfGraded`),
//   under one sitting key per day, so a grade delivered twice is written once.
// - Listen: a play, pause, resume or stop from the watch is the same command
//   Siri queues (`MobileSiriCommand`), handled by the same code.
// - The bout: the widget's snapshot (`MobileTodayWidgetSnapshotStore`), which
//   `MobileLearningBoutTimer` writes; End Break is the timer's own.
// - The Board and the plan: read from the Space (`MobileSpaceStore`) as the
//   phone's own Board and Plan places read them; a card moved or a
//   deliverable ticked on the watch is written through the same calls.

@MainActor
final class MobileWatchBridge: NSObject {
    static let shared = MobileWatchBridge()

    nonisolated private static let logger = Logger(subsystem: "com.foreverlm.mobile", category: "WatchBridge")
    /// More than a day's deal ever holds; the application context has a size
    /// limit, and a wrist does not get through more in one go.
    private static let cardLimit = 60
    private static let listenLimit = 25
    /// Cards sent per Board column; the rest are counted.
    private static let boardColumnLimit = 15

    private var started = false
    private var cancellables = Set<AnyCancellable>()
    private var pushWork: Task<Void, Never>?
    /// Grades are written one after another, in the order they arrived.
    private var gradeWrites: Task<Void, Never>?
    private var sittingDay = ""
    private var sittingKey = ""
    private var isStartingReview = false
    private var finishedReviewID: String?

    private var session: WCSession? {
        WCSession.isSupported() ? WCSession.default : nil
    }

    /// At launch, also a launch in the background that the watch woke.
    func start() {
        guard !started, let session else { return }
        started = true
        session.delegate = self
        session.activate()

        let vm = MobileAudioReviewViewModel.shared
        // What the watch draws changes when today's cards are dealt again, a
        // source starts or stops, or narration or the Schedule changes. The
        // elapsed time is not watched: the watch runs that clock by itself.
        Publishers.MergeMany(
            vm.$todayMemoryCards.map { _ in () }.eraseToAnyPublisher(),
            vm.$isPlaying.removeDuplicates().map { _ in () }.eraseToAnyPublisher(),
            vm.$currentItem.map { $0?.id }.removeDuplicates().map { _ in () }.eraseToAnyPublisher(),
            vm.$items.map(\.count).removeDuplicates().map { _ in () }.eraseToAnyPublisher(),
            vm.$scheduleItems.map { _ in () }.eraseToAnyPublisher(),
            // The Board and the plan Page, changed here or by sync.
            NotificationCenter.default.publisher(for: .mobileReplicaDidChange).map { _ in () }.eraseToAnyPublisher()
        )
        .sink { [weak self] in self?.scheduleRefresh() }
        .store(in: &cancellables)
    }

    /// A fresh day for the watch, soon: several changes in a row send one.
    func scheduleRefresh() {
        guard started else { return }
        pushWork?.cancel()
        pushWork = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(1_500))
            guard !Task.isCancelled else { return }
            await self?.push()
        }
    }

    private func push() async {
        guard let session, session.activationState == .activated,
              session.isPaired, session.isWatchAppInstalled, !isStartingReview else { return }
        let reviewStart = sentReviewStart
        let day = await makeDay(reviewStart: reviewStart)
        guard !Task.isCancelled, !isStartingReview, reviewStart == sentReviewStart else { return }
        do {
            try publish(day, on: session)
        } catch {
            Self.logger.error("The watch's day was not sent: \(error.localizedDescription, privacy: .public)")
        }
    }

    /// Queue the scoped deck for the next time ForeverLM opens on the Watch.
    func startReview(scope: MemoryReviewScope) async throws {
        guard let session, session.activationState == .activated,
              session.isPaired, session.isWatchAppInstalled else {
            throw WatchReviewError.unavailable
        }
        guard !isStartingReview else { return }
        isStartingReview = true
        defer { isStartingReview = false }
        pushWork?.cancel()
        let notebookID: String?
        switch scope {
        case .allNotebooks: notebookID = nil
        case .notebook(let id): notebookID = id
        }
        let start = WatchReviewStart(id: UUID(), dayKey: MemoryReviewGoal.dayKey(for: Date()), notebookID: notebookID)
        let day = await makeDay(reviewStart: start)
        let message = try publish(day, on: session)
        if session.isReachable {
            // Application context still delivers if the Watch closes before the live message arrives.
            session.sendMessage(message, replyHandler: nil, errorHandler: nil)
        }
    }

    private var sentReviewStart: WatchReviewStart? {
        guard let start = WatchBridge.decode(WatchDay.self, from: session?.applicationContext[WatchBridge.dayKey])?.reviewStart,
              start.id.uuidString != finishedReviewID else { return nil }
        return start
    }

    @discardableResult
    private func publish(_ day: WatchDay, on session: WCSession) throws -> [String: Any] {
        guard let data = WatchBridge.encode(day) else { throw WatchReviewError.encoding }
        let message = [WatchBridge.dayKey: data]
        try session.updateApplicationContext(message)
        return message
    }

    private enum WatchReviewError: LocalizedError {
        case unavailable, encoding

        var errorDescription: String? {
            switch self {
            case .unavailable: "Connect your paired Apple Watch and confirm ForeverLM is installed."
            case .encoding: "Couldn’t prepare this review for Apple Watch."
            }
        }
    }

    // MARK: The day

    private func makeDay(reviewStart: WatchReviewStart?) async -> WatchDay {
        let vm = MobileAudioReviewViewModel.shared
        // Woken by the watch with nothing read yet: read the library first, as
        // a Siri command does.
        if vm.allSources.isEmpty && vm.items.isEmpty {
            await vm.load()
        }
        let now = Date()
        let dayKey = MemoryReviewGoal.dayKey(for: now)
        if dayKey != sittingDay {
            sittingDay = dayKey
            sittingKey = MemoryCardSitting.newKey(day: dayKey)
        }

        let start = reviewStart.flatMap { $0.dayKey == dayKey ? $0 : nil }
        let scope = start?.notebookID.map(MemoryReviewScope.notebook) ?? .allNotebooks
        let key = sittingKey
        let deal = await MobileCardReviewSession.Backend.live().deal(.today(scope), .today, now)
        let cards = deal.cards.prefix(Self.cardLimit).map { card in
            WatchCard(
                itemID: card.itemID,
                prompt: CardVisualization.words(card.prompt).cardPlainText(),
                back: CardVisualization.words(card.back).cardPlainText(),
                why: card.why,
                sourceTitle: card.sourceID.flatMap { deal.sourceTitles[$0] },
                isNew: card.isNew,
                frontPictures: Self.pictures(card.occludedPicture.map { [$0] } ?? card.frontImages),
                backPictures: Self.pictures(card.occludedPicture == nil ? card.backImages : [])
            )
        }

        let widget = MobileTodayWidgetSnapshotStore.load()
        let bout = widget.boutTitle.map {
            WatchBout(title: $0, endsAt: widget.boutEndsAt, isOnBreak: widget.isOnBreak, needsAttention: widget.boutNeedsAttention)
        }

        let calendar = Calendar.autoupdatingCurrent
        let todayIDs = Set(vm.scheduleItems
            .filter { !$0.isAutomatic && !$0.isCompleted && calendar.isDateInToday($0.plannedAt) }
            .map(\.source.id))
        let narrated = vm.items.sorted { lhs, rhs in
            let lhsToday = todayIDs.contains(lhs.id), rhsToday = todayIDs.contains(rhs.id)
            if lhsToday != rhsToday { return lhsToday }
            return lhs.createdAt > rhs.createdAt
        }
        let listen = narrated.prefix(Self.listenLimit).map {
            WatchListenItem(sourceID: $0.id, title: $0.title, subtitle: $0.subtitle, isToday: todayIDs.contains($0.id))
        }

        let nowPlaying = vm.currentItem.map {
            WatchNowPlaying(
                sourceID: $0.id,
                title: $0.title,
                isPlaying: vm.isPlaying,
                elapsed: vm.currentTime,
                duration: vm.duration,
                readAt: now
            )
        }

        let plan: WatchPlan?
        let planError: String?
        do {
            plan = try await makePlan(now: now)
            planError = nil
        } catch {
            plan = nil
            planError = error.localizedDescription
        }
        return WatchDay(
            dayKey: dayKey,
            sittingKey: key,
            cards: Array(cards),
            bout: bout,
            listen: Array(listen),
            nowPlaying: nowPlaying,
            updatedAt: now,
            reviewStart: start,
            board: await makeBoard(now: now),
            plan: plan,
            planError: planError
        )
    }

    // MARK: The Board and the plan

    /// The personal Board, column by column, Done only for today.
    private func makeBoard(now: Date) async -> WatchBoard? {
        let snapshot: MobileBoardSnapshot
        do {
            snapshot = try await MobileSpaceStore.shared.readBoard()
        } catch {
            Self.logger.info("The Board was not read for the watch: \(error.localizedDescription, privacy: .public)")
            return nil
        }
        let startOfDay = Calendar.autoupdatingCurrent.startOfDay(for: now)
        let columns = NotebookTaskBoard.sections(snapshot.cards, lists: snapshot.lists).map { section in
            let isDone = section.list == nil && section.status == .done
            let tasks = isDone
                ? section.tasks
                    .filter { ($0.completedAt ?? .distantPast) >= startOfDay }
                    .sorted { ($0.completedAt ?? .distantPast) > ($1.completedAt ?? .distantPast) }
                : section.tasks
            let cards = tasks.prefix(Self.boardColumnLimit).map { task in
                let notes = task.notes.cardPlainText().trimmingCharacters(in: .whitespacesAndNewlines)
                return WatchBoardCard(
                    cardID: task.id,
                    title: task.title.cardPlainText(),
                    notes: notes.isEmpty ? nil : String(notes.prefix(300)),
                    status: WatchBoardCard.Status(rawValue: task.status.rawValue) ?? .todo,
                    dueAt: task.dueAt,
                    completedAt: task.completedAt,
                    inList: section.list != nil
                )
            }
            return WatchBoardColumn(
                id: section.list?.id ?? section.status.rawValue,
                title: isDone ? "Done Today" : section.title,
                cards: Array(cards),
                more: tasks.count - cards.count
            )
        }
        return WatchBoard(columns: columns)
    }

    private static func pictures(_ images: [MemoryCardImage]) -> [WatchCardPicture]? {
        let pictures = MemoryCardImage.split(images).pictures.map { image in
            WatchCardPicture(target: image.target, alt: image.alt, masks: image.masks.map {
                [$0.x, $0.y, $0.width, $0.height]
            })
        }
        return pictures.isEmpty ? nil : pictures
    }

    private func picture(_ request: WatchPictureRequest) async -> Data? {
        let backend = MobileCardReviewSession.Backend.live()
        let endBackgroundWork = backend.keepAwake()
        defer { endBackgroundWork() }
        guard let context = await backend.answerContext(request.itemID),
              let stored = MemoryCard.face(of: context.item, attempts: context.history) else { return nil }
        let records = await MobileAudioReviewViewModel.shared.cardRecords(itemIDs: [request.itemID])
        let state = stored.stateDeckID(in: context.item).flatMap { _ in records[request.itemID]?.state }
        let card = stored.applying(state)
        guard let image = (card.frontImages + card.backImages).first(where: { $0.target == request.target }),
              !image.isAnimation else { return nil }
        let anchor = context.item.sources.min {
            ($0.sortIndex, $0.id) < ($1.sortIndex, $1.id)
        }
        return await MobileMemoryCardImageRenderer.shared.watchThumbnail(
            for: image, sourceID: anchor?.sourceID, cardIDs: [request.itemID, card.cardID]
        )
    }

    /// Ticks a deliverable as the phone's Plan place does: over the revision
    /// read, read again once if sync moved the Page meanwhile.
    private func setDeliverable(quarterID: String, monday: Date, source: String, done: Bool) async throws {
        guard let quarter = PlanQuarter(id: quarterID) else { throw MobileSpaceError.notFound }
        let store = MobileSpaceStore.shared
        let calendar = PlanQuarterWeeks.weekCalendar()
        let line = PlanDeliverable(source: source, text: source, objective: nil, due: nil, isDone: !done)
        for attempt in 0..<2 {
            let body = try await store.body(of: quarter.id)
            let next = await Task.detached(priority: .utility) {
                PlanWeekDeliverables.setting(line, done: done, weekOf: monday, in: body.markdown,
                                             quarter: quarter, calendar: calendar)
            }.value
            guard let next else {
                throw MobileSpaceError.refused("This deliverable has changed in the plan.")
            }
            do {
                try await store.saveBody(next, of: quarter.id, expectedRevision: body.revision)
                return
            } catch MobileSpaceError.conflict where attempt == 0 {
                continue
            }
        }
    }

    // MARK: Grades

    /// One grade from the watch, after those before it, decided from the
    /// card's history as this phone holds it and written only when it counts.
    private func record(_ grade: WatchGrade) {
        let previous = gradeWrites
        let backend = MobileCardReviewSession.Backend.live()
        let letGo = backend.keepAwake()
        gradeWrites = Task { [weak self] in
            await previous?.value
            defer { letGo() }
            do {
                guard let context = await backend.answerContext(grade.itemID) else {
                    throw MobileCardReviewError.cardGone
                }
                let decision = try MobileSelfGradedAnswer.decide(
                    item: context.item,
                    history: context.history,
                    prompt: grade.prompt,
                    remembered: grade.remembered,
                    sessionKey: grade.sittingKey,
                    practice: false,
                    at: grade.answeredAt
                )
                switch decision {
                case .write(let attempt):
                    _ = try await backend.write(attempt, MemoryTutorIdentity.immutableCurriculumFingerprint(context.item))
                    await backend.noteRecorded(attempt)
                case .skip(let outcome):
                    Self.logger.info("A watch card answer was not written: \(outcome.rawValue, privacy: .public)")
                }
            } catch {
                Self.logger.error("A watch card answer was not saved: \(error.localizedDescription, privacy: .public)")
            }
            self?.scheduleRefresh()
        }
    }

    // MARK: Commands

    /// Does what the watch asked; why it could not, when it could not.
    private func perform(_ command: WatchCommand) async -> String? {
        let vm = MobileAudioReviewViewModel.shared
        switch command {
        case .refresh:
            return nil
        case .moveBoardCard(let cardID, let status):
            guard let status = NotebookTaskStatus(rawValue: status.rawValue) else { return nil }
            do {
                _ = try await MobileSpaceStore.shared.writeBoard {
                    try $0.moveBoardCard(cardID, into: .status(status), before: nil, dueToday: false)
                }
                return nil
            } catch {
                Self.logger.error("A Board card from the watch was not moved: \(error.localizedDescription, privacy: .public)")
                return error.localizedDescription
            }
        case .setDeliverable(let quarterID, let monday, let source, let done):
            do {
                try await setDeliverable(quarterID: quarterID, monday: monday, source: source, done: done)
                return nil
            } catch {
                Self.logger.error("A deliverable from the watch was not ticked: \(error.localizedDescription, privacy: .public)")
                return error.localizedDescription
            }
        case .play(let sourceID, let title):
            MobileSiriCommandCenter.shared.enqueue(.playSource(title, sourceID: sourceID))
        case .pause:
            MobileSiriCommandCenter.shared.enqueue(MobileSiriCommand(action: .pausePlayback))
        case .resume:
            MobileSiriCommandCenter.shared.enqueue(MobileSiriCommand(action: .resumePlayback))
        case .stop:
            MobileSiriCommandCenter.shared.enqueue(MobileSiriCommand(action: .stopPlayback))
        case .endBreak:
            await MobileLearningBoutTimer.shared.endBreak()
            return nil
        }
        // The app's window takes a queued command too; whichever comes first
        // takes it, and the other finds nothing waiting. Woken in the
        // background there may be no window, so the bridge does not wait.
        await vm.handlePendingSiriCommandIfNeeded()
        return nil
    }
}

extension MobileWatchBridge: WCSessionDelegate {
    nonisolated func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
        if let error {
            Self.logger.error("The watch session did not activate: \(error.localizedDescription, privacy: .public)")
        }
        Task { @MainActor in self.scheduleRefresh() }
    }

    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {}

    /// A switch to another watch: activate again for the new one.
    nonisolated func sessionDidDeactivate(_ session: WCSession) {
        session.activate()
    }

    nonisolated func sessionWatchStateDidChange(_ session: WCSession) {
        Task { @MainActor in self.scheduleRefresh() }
    }

    nonisolated func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any] = [:]) {
        if let finishedID = userInfo[WatchBridge.finishedReviewKey] as? String {
            Task { @MainActor in
                guard self.sentReviewStart?.id.uuidString == finishedID else { return }
                self.finishedReviewID = finishedID
                self.scheduleRefresh()
            }
            return
        }
        guard let grade = WatchBridge.decode(WatchGrade.self, from: userInfo[WatchBridge.gradeKey]) else { return }
        Task { @MainActor in self.record(grade) }
    }

    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any], replyHandler: @escaping ([String: Any]) -> Void) {
        if let request = WatchBridge.decode(WatchPictureRequest.self, from: message[WatchBridge.pictureKey]) {
            Task { @MainActor in
                let data = await self.picture(request)
                replyHandler(data.map { [WatchBridge.pictureKey: $0] } ?? [:])
            }
            return
        }
        guard let command = WatchBridge.decode(WatchCommand.self, from: message[WatchBridge.commandKey]) else {
            replyHandler([:])
            return
        }
        Task { @MainActor in
            let failure = await self.perform(command)
            // Let a play or pause land before the day is read back.
            if command != .refresh {
                try? await Task.sleep(for: .milliseconds(400))
            }
            let start = self.sentReviewStart
            let day = await self.makeDay(reviewStart: start)
            var reply: [String: Any]
            if start == self.sentReviewStart {
                reply = WatchBridge.encode(day).map { [WatchBridge.dayKey: $0] } ?? [:]
            } else {
                reply = session.applicationContext
            }
            if let failure { reply[WatchBridge.errorKey] = failure }
            replyHandler(reply)
        }
    }
}
