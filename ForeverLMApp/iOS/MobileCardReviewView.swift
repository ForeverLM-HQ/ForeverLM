import OSLog
import PDFKit
import SwiftUI
import UIKit

// The card review on the iPhone (docs/memory-design.md, "The card review on
// the iPhone"). The product owner, 2026-10-01: keep the ability to "make flashcards and
// recall based off of all notebooks that I have worked on"; 2026-09-30:
// Recall's review is "always in focus and clean". Today's cards, one at a
// time, across every notebook, as the Mac's card review
// deals them; and a notebook's Practice from its Studio. The sitting is the
// Mac's (`MemoryCardSitting`), the deal the Mac's (`MemoryCardDeal`), the
// wording the Mac's (`MemoryCardWording`), and each answer is written as the
// Mac's store writes a self-graded answer (`MobileSelfGradedAnswer`, through
// `MobileMemoryAttemptRecorder.recordSelfGraded`).

// MARK: - The sitting on the phone

/// One card review on the phone: what it deals, where the learner is in it,
/// and the answers it writes. Answers are written one at a time, in the order
/// they were given, each as soon as it is given, under the sitting's key, so
/// a card is written once per sitting whatever the screen does; each write
/// holds the app awake until it lands, so an answer given just before the
/// phone locks or the app goes to the background still reaches iCloud. A
/// write that fails is said under the card, and the review goes on. Opening
/// reads and writes nothing.
@MainActor
final class MobileCardReviewSession: ObservableObject {
    enum Mode: Hashable, Sendable {
        /// Today's cards, over every notebook, or the new cards today leaves
        /// out as practice: when today holds none and the learner asks, or
        /// when the sitting is opened as practice.
        case today
        /// A notebook's Practice: its kept cards, due, then new, then not
        /// yet due.
        case notebookPractice(notebookID: String)
    }

    enum Phase: Equatable {
        case loading
        /// Nothing to deal: today holds no card, or the notebook
        /// has no kept card.
        case empty
        case reviewing
    }

    /// One read of the cards for a sitting.
    struct Deal {
        var cards: [MemoryCardSitting.Card]
        /// The new cards outside today's deal, which the empty review
        /// offers to practice; 0 in a notebook's Practice.
        var practiceCount: Int
        /// The cards' sources by id, for each card's eyebrow and chip.
        var sourceTitles: [String: String]

        static let none = Deal(cards: [], practiceCount: 0, sourceTitles: [:])
    }

    /// Everything the sitting reads and writes, so a test names its own.
    struct Backend {
        /// The cards to deal: today's or the new ones it leaves out as practice
        /// (`kind`), or a notebook's Practice.
        var deal: @MainActor (_ mode: Mode, _ kind: MemoryCardSitting.Kind, _ now: Date) async -> Deal
        /// A card's item, whatever its status, and its whole history.
        var answerContext: @MainActor (_ itemID: String) async -> (item: MemoryItem, history: [MemoryAttempt])?
        /// Writes one decided answer.
        var write: @MainActor (_ attempt: MemoryAttempt, _ parentCurriculumFingerprint: String) async throws -> MemoryCardAnswerOutcome
        /// A saved answer, published in the catalog.
        var noteRecorded: @MainActor (_ attempt: MemoryAttempt) async -> Void
        /// Whether today's review chat from before cards holds an answer.
        var dayChatIsUnderway: @MainActor () async -> Bool
        /// Holds the app awake while a write runs; the closure it returns
        /// lets go.
        var keepAwake: @MainActor () -> () -> Void
        var now: @MainActor () -> Date = { Date() }
        /// "This asks something else" on a card asked in a rewording: the
        /// rewording taken out, and the failed attempt that says so.
        var askedSomethingElse: @MainActor (_ itemID: String, _ prompt: String, _ variantIndex: Int, _ sessionKey: String, _ at: Date) async throws -> Void = { _, _, _, _, _ in }
        /// "Always ask it this way" on a card, or off again.
        var setAlwaysAsk: @MainActor (_ itemID: String, _ on: Bool) async throws -> Void = { _, _ in }
        /// Check on an answer: the Card Answer Check task's verdict
        /// (docs/memory-design.md, "The answer is checked"). Nil checks
        /// nothing, and the learner grades alone (a test's backend).
        var checkAnswer: (@MainActor (_ request: MemoryCardAnswerCheck.Request, _ cardID: String, _ sourceTitle: String?) async throws
            -> MemoryCardAnswerCheck.Result)? = nil
    }

    @Published private(set) var mode: Mode
    @Published private(set) var phase: Phase = .loading
    @Published private(set) var sitting: MemoryCardSitting?
    @Published private(set) var sourceTitles: [String: String] = [:]
    @Published private(set) var practiceCount = 0
    /// Why the last answer was not saved; nil once one is.
    @Published private(set) var saveError: String?
    /// After a round of today's review: today's cards that this sitting has
    /// not dealt yet (Continue).
    @Published private(set) var waitingCards: [MemoryCardSitting.Card] = []
    @Published private(set) var isReadingFollowup = false
    /// Whether today's review chat from before cards can be continued.
    @Published private(set) var dayChatIsUnderway = false
    /// Counts the answers shown and given, for the haptics.
    @Published private(set) var revealCount = 0
    /// The learner's answer to the card on screen, as it is typed or
    /// dictated, before it is submitted.
    @Published var attemptDraft = ""
    @Published private(set) var answerCount = 0

    private let backend: Backend
    /// Whether opening deals the new cards outside today's deal as
    /// practice, rather than today's cards: the Memory screen's Practice N
    /// New Cards.
    private let opensAsPractice: Bool
    private var hasOpened = false
    /// Which read of the cards is the current one: a scope changed while a
    /// read was out discards that read.
    private var dealGeneration = 0
    private var writes: Task<Void, Never>?
    private var followupRead: Task<Void, Never>?
    /// The check of the answer on screen, while it runs.
    private var checkWork: Task<Void, Never>?
    private static let logger = Logger(subsystem: "com.foreverlm.mobile", category: "CardReview")

    init(mode: Mode, opensAsPractice: Bool = false, backend: Backend) {
        self.mode = mode
        self.opensAsPractice = opensAsPractice
        self.backend = backend
    }

    convenience init(mode: Mode, opensAsPractice: Bool = false) {
        self.init(mode: mode, opensAsPractice: opensAsPractice, backend: .live())
    }

    /// The notebook a card's Reader opens in: the one being practiced, or nil
    /// in today's review.
    var notebookInScope: String? {
        switch mode {
        case .today: return nil
        case .notebookPractice(let notebookID): return notebookID
        }
    }

    /// The source of the card on screen, by name.
    var currentSourceTitle: String? {
        sitting?.current?.sourceID.flatMap { sourceTitles[$0] }
    }

    // MARK: Opening

    /// Deals the cards, once: coming back from a card's Reader keeps the
    /// sitting where it was. Reads only.
    func open() async {
        guard !hasOpened else { return }
        hasOpened = true
        async let chat = backend.dayChatIsUnderway()
        await deal(kind: openingKind)
        dayChatIsUnderway = await chat
    }

    /// Practice when the sitting was opened as practice; otherwise the
    /// mode's own (today's cards, or a notebook's Practice).
    private var openingKind: MemoryCardSitting.Kind? {
        opensAsPractice ? .practice : nil
    }

    /// Deals today's cards again, after a card review by voice graded some of
    /// them while this sitting waited under it.
    func dealAgain() {
        guard hasOpened, case .today = mode else { return }
        Task { await deal(kind: nil) }
    }

    /// The empty review's Practice N New Cards: the new cards that
    /// today's deal leaves out — kept today, or past the day's allowance —
    /// as practice the learner started, whose first answers count.
    func startPractice() {
        guard case .today = mode, phase == .empty, practiceCount > 0 else { return }
        Task { await deal(kind: .practice) }
    }

    private func deal(kind requested: MemoryCardSitting.Kind?) async {
        dealGeneration += 1
        let generation = dealGeneration
        phase = .loading
        sitting = nil
        attemptDraft = ""
        waitingCards = []
        isReadingFollowup = false
        let kind: MemoryCardSitting.Kind
        switch mode {
        case .today: kind = requested ?? .today
        case .notebookPractice: kind = .practice
        }
        let now = backend.now()
        let deal = await backend.deal(mode, kind, now)
        guard generation == dealGeneration else { return }
        practiceCount = deal.practiceCount
        sourceTitles = deal.sourceTitles
        guard !deal.cards.isEmpty else {
            phase = .empty
            return
        }
        sitting = MemoryCardSitting(
            key: MemoryCardSitting.newKey(day: MemoryReviewGoal.dayKey(for: now)),
            kind: kind,
            cards: deal.cards
        )
        phase = .reviewing
    }

    // MARK: The cards

    /// Submits a nonblank attempt to the checker without revealing the back.
    @discardableResult
    func showAnswer(attempt: String) -> Bool {
        guard var sitting, sitting.showAnswer(attempt: attempt) else { return false }
        self.sitting = sitting
        attemptDraft = ""
        startAnswerCheck()
        return true
    }

    /// Sends the answer on screen to the check (the Mac's
    /// `MemoryCardSessionModel` does the same): the verdict lands in the
    /// sitting only while its card still waits for it, and a check that
    /// fails is said on the card for the learner to grade themselves.
    private func startAnswerCheck() {
        guard let check = backend.checkAnswer, var sitting, let begun = sitting.beginAnswerCheck() else { return }
        self.sitting = sitting
        let sourceTitle = sitting.current?.sourceID.flatMap { sourceTitles[$0] }
        checkWork?.cancel()
        checkWork = Task { [weak self] in
            let outcome: MemoryCardSitting.AnswerCheck
            do {
                let result = try await check(begun.request, begun.itemID, sourceTitle)
                outcome = .judged(result)
            } catch {
                if error is CancellationError || Task.isCancelled { return }
                Self.logger.error("A card answer was not checked: \(error.localizedDescription, privacy: .public)")
                outcome = .failed(MemoryCardAnswerCheck.failureLine(error.localizedDescription))
            }
            guard !Task.isCancelled, let self, var current = self.sitting else { return }
            current.settleAnswerCheck(outcome, token: begun.token)
            self.sitting = current
        }
    }

    /// The verdict's grade, once it is in: the dark pill's.
    func confirmVerdict() {
        guard let remembered = sitting?.verdictRemembers else { return }
        answer(remembered: remembered)
    }

    /// The check of the answer on screen, for a test to wait on.
    func waitForAnswerCheck() async {
        await checkWork?.value
    }

    /// Reveals the back with or without a submitted attempt.
    func showAnswerUnanswered() {
        guard var sitting, !sitting.isBackVisible, sitting.current != nil else { return }
        sitting.showAnswerUnanswered()
        self.sitting = sitting
        attemptDraft = ""
        revealCount += 1
    }

    func retryAttempt() {
        guard var sitting, let previous = sitting.retryAttempt() else { return }
        self.sitting = sitting
        checkWork?.cancel()
        checkWork = nil
        attemptDraft = previous
    }

    /// Forgot or Remembered on the card on screen after checking or revealing.
    /// The first answer to a card in the sitting is written (when the Mac's
    /// rules say it counts); a repeat is shown and writes nothing.
    func answer(remembered: Bool) {
        guard var sitting, sitting.isAnswerShown else { return }
        // Graded before the verdict came: the learner's own grade stands.
        checkWork?.cancel()
        checkWork = nil
        let answeredAt = backend.now()
        let answer = sitting.answer(remembered: remembered)
        self.sitting = sitting
        answerCount += 1
        if let answer {
            record(answer, sessionKey: sitting.key, at: answeredAt)
        }
        if sitting.isRoundOver { readFollowup() }
    }

    // MARK: How a card is worded

    /// "This asks something else" on the card on screen, asked in one of its
    /// rewordings (docs/memory-design.md, "Variations"): the card is asked in
    /// its own words at once, its answer hidden, and the rewording is taken
    /// out on every device. The write waits for the answers before it.
    func reportAskedSomethingElse() {
        guard var sitting, let card = sitting.current, card.isVariant, let index = card.variantIndex else { return }
        sitting.askCurrentInOwnWords()
        self.sitting = sitting
        let key = sitting.key
        let at = backend.now()
        enqueue("That rewording was not taken out.") { backend in
            try await backend.askedSomethingElse(card.itemID, card.prompt, index, key, at)
        }
    }

    /// "Always Ask in Its Own Words" on the card on screen, or "Let Its
    /// Wording Vary": on, a card asked in a rewording is asked in its own
    /// words at once.
    func setAlwaysAsk(_ on: Bool) {
        guard var sitting, let card = sitting.current else { return }
        sitting.setCurrentAlwaysAsk(on)
        self.sitting = sitting
        enqueue("The card's wording was not saved.") { backend in
            try await backend.setAlwaysAsk(card.itemID, on)
        }
    }

    /// A write after those before it, holding the app awake until it lands;
    /// a failure is said under the card, after `failure`.
    private func enqueue(_ failure: String, _ body: @escaping @MainActor (Backend) async throws -> Void) {
        let previous = writes
        let backend = backend
        let letGo = backend.keepAwake()
        writes = Task { [weak self] in
            await previous?.value
            defer { letGo() }
            do {
                try await body(backend)
                self?.saveError = nil
            } catch {
                Self.logger.error("A card change was not saved: \(error.localizedDescription, privacy: .public)")
                self?.saveError = "\(failure) \(error.localizedDescription)"
            }
        }
    }

    /// The round's forgotten cards again. Nothing they answer is written.
    func reviewForgotten() {
        guard var sitting, sitting.reviewForgotten() else { return }
        self.sitting = sitting
        waitingCards = []
    }

    /// More of today's cards, once a round is over.
    func continueWithWaitingCards() {
        guard var sitting, sitting.dealMore(waitingCards) else { return }
        self.sitting = sitting
        waitingCards = []
    }

    /// The writes still on their way, for a caller that must see them land.
    func waitForWrites() async {
        await writes?.value
    }

    /// What follows the last round, once it has been read (a test's wait).
    func waitForFollowup() async {
        await followupRead?.value
    }

    // MARK: Writing

    /// One answer, after those before it: decided from the card's history
    /// as this phone holds it (`MobileSelfGradedAnswer`), at the moment it
    /// was given, and written only when it counts.
    private func record(_ answer: MemoryCardSitting.Answer, sessionKey: String, at answeredAt: Date) {
        let previous = writes
        let backend = backend
        let letGo = backend.keepAwake()
        writes = Task { [weak self] in
            await previous?.value
            defer { letGo() }
            do {
                guard let context = await backend.answerContext(answer.itemID) else {
                    throw MobileCardReviewError.cardGone
                }
                let decision = try MobileSelfGradedAnswer.decide(
                    item: context.item,
                    history: context.history,
                    prompt: answer.prompt,
                    remembered: answer.remembered,
                    sessionKey: sessionKey,
                    practice: answer.practice,
                    at: answeredAt
                )
                switch decision {
                case .write(let attempt):
                    _ = try await backend.write(attempt, MemoryTutorIdentity.immutableCurriculumFingerprint(context.item))
                    await backend.noteRecorded(attempt)
                case .skip(let outcome):
                    Self.logger.info("A card answer was not written: \(outcome.rawValue, privacy: .public)")
                }
                self?.saveError = nil
            } catch {
                Self.logger.error("A card answer was not saved: \(error.localizedDescription, privacy: .public)")
                self?.saveError = "Your answer to the last card was not saved. \(error.localizedDescription)"
            }
        }
    }

    // MARK: After a round

    /// Once the answers have landed: the cards today still holds in the
    /// scope that this sitting has not dealt (Continue). Practice deals
    /// nothing after it: today's cards are today's review's.
    private func readFollowup() {
        guard let sitting, sitting.kind == .today else { return }
        isReadingFollowup = true
        let previous = writes
        let backend = backend
        let mode = mode
        let key = sitting.key
        followupRead = Task { [weak self] in
            await previous?.value
            let next = await backend.deal(mode, .today, backend.now())
            guard let self, let current = self.sitting, current.key == key else { return }
            self.waitingCards = next.cards.filter { !current.recordedItemIDs.contains($0.itemID) }
            for (id, title) in next.sourceTitles where self.sourceTitles[id] == nil {
                self.sourceTitles[id] = title
            }
            self.isReadingFollowup = false
        }
    }
}

extension MobileCardReviewSession.Backend {
    /// The phone's own: the synced catalog, the account's card state rows,
    /// CloudKit.
    @MainActor
    static func live() -> Self {
        let vm = MobileAudioReviewViewModel.shared
        return Self(
            deal: { mode, kind, now in
                switch mode {
                case .today:
                    let read = await vm.cardReviewRead(now: now)
                    let entries = kind == .practice ? read.practice : read.today.entries
                    let cards = await sittingCards(entries, attemptsByItemID: read.attemptsByItemID)
                    return MobileCardReviewSession.Deal(
                        cards: cards,
                        practiceCount: read.practice.count,
                        sourceTitles: titles(of: cards, in: vm)
                    )
                case .notebookPractice(let notebookID):
                    guard let practice = await vm.notebookPractice(notebookID: notebookID, now: now) else { return .none }
                    let cards = await sittingCards(practice.entries, attemptsByItemID: practice.attemptsByItemID)
                    return MobileCardReviewSession.Deal(cards: cards, practiceCount: 0, sourceTitles: titles(of: cards, in: vm))
                }
            },
            answerContext: { await vm.cardAnswerContext(memoryItemID: $0) },
            write: { attempt, fingerprint in
                try await MobileMemoryAttemptRecorder.shared.recordSelfGraded(attempt, parentCurriculumFingerprint: fingerprint)
            },
            noteRecorded: { await vm.noteRecordedCardAnswer($0) },
            dayChatIsUnderway: { await vm.dayReviewChatIsUnderway() },
            keepAwake: {
                let assertion = MobileBackgroundSaveAssertion(name: "memory-card-answer")
                return { assertion.end() }
            },
            askedSomethingElse: { itemID, prompt, index, key, at in
                try await vm.reportCardAskedSomethingElse(itemID: itemID, prompt: prompt, variantIndex: index, sessionKey: key, at: at)
            },
            setAlwaysAsk: { itemID, on in
                try await vm.setCardAlwaysAsk(on, itemID: itemID)
            },
            checkAnswer: { request, cardID, sourceTitle in
                try await MobileCardAnswerCheck.check(request, cardID: cardID, sourceTitle: sourceTitle)
            }
        )
    }

    /// The entries as cards, worded by their Cards (their rewording, the
    /// rewordings in rotation, "always ask it this way"). A card whose Card
    /// the phone cannot read is asked in its own words: the review still
    /// runs, and what was asked is what is recorded.
    private static func sittingCards(
        _ entries: [MemoryCardQueue.Entry],
        attemptsByItemID: [String: [MemoryAttempt]]
    ) async -> [MemoryCardSitting.Card] {
        let records = await MobileAudioReviewViewModel.shared.cardRecords(itemIDs: entries.map(\.id))
        let states = MobileCardRecords.deckStates(entries, attemptsByItemID: attemptsByItemID, records: records)
        return MobileCardReviewDealing.sittingCards(entries, attemptsByItemID: attemptsByItemID, states: states)
    }

    @MainActor
    private static func titles(of cards: [MemoryCardSitting.Card], in vm: MobileAudioReviewViewModel) -> [String: String] {
        var titles: [String: String] = [:]
        for case let sourceID? in cards.map(\.sourceID) where titles[sourceID] == nil {
            let title = vm.sourcesByID[sourceID]?.title.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if !title.isEmpty { titles[sourceID] = title }
        }
        return titles
    }
}

/// Check on the phone: the Card Answer Check task on the phone's route
/// (`MobileManagedTextCall`, as the course quiz's grader), sent the card and
/// the answer and nothing else. A reply with no readable verdict is asked
/// for once more; any other failure is thrown for the card to say.
enum MobileCardAnswerCheck {
    static func check(
        _ request: MemoryCardAnswerCheck.Request,
        cardID: String,
        sourceTitle: String?
    ) async throws -> MemoryCardAnswerCheck.Result {
        let usage = AIUsageSource(id: cardID, type: "memory_card", title: sourceTitle ?? "Memory card")
        return try await AIUsageAttribution.withSource(usage, activityID: "mobile-card-check-\(cardID)") { () async throws -> MemoryCardAnswerCheck.Result in
            var lastError: Error = MemoryCardAnswerCheck.ReplyError.unreadable
            for tryNumber in 1...2 {
                let reply = try await MobileManagedTextCall.complete(
                    task: .cardAnswerCheck,
                    system: Prompts.cardAnswerCheck,
                    messages: [(role: "user", content: MemoryCardAnswerCheck.message(request))],
                    maxTokens: MemoryCardAnswerCheck.maxTokens,
                    jsonMode: true,
                    operation: "mobile_card_answer_check"
                )
                do {
                    return try MemoryCardAnswerCheck.result(from: reply.text)
                } catch {
                    lastError = error
                    if tryNumber < 2 { try await Task.sleep(for: .seconds(1)) }
                }
            }
            throw lastError
        }
    }
}

/// The answer field of a card asked on the phone: the learner's answer, typed or dictated (the mic, on
/// device, as a course quiz's), and Check, which hands the answer over once there is one. The review's
/// own, and To Check's (product owner, 2026-10-15: even a card to check is asked before its back
/// shows); `identifierPrefix` keeps each screen's accessibility identifiers its own
/// (`<prefix>.attempt`, `.dictate`, `.check`).
struct MobileCardAttemptComposer: View {
    @Binding var text: String
    @ObservedObject var dictation: MobileComposerDictation
    var focus: FocusState<Bool>.Binding
    let identifierPrefix: String
    /// Check, pressed with an answer in the field.
    let check: () -> Void

    var body: some View {
        let isListening = dictation.state == .listening
        let canCheck = !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        return MobileComposerSurface {
            HStack(alignment: .bottom, spacing: MobileDesign.Spacing.xSmall) {
                TextField("Type or say your answer", text: attemptText, axis: .vertical)
                    .lineLimit(1...5)
                    .focused(focus)
                    .disabled(isListening)
                    .padding(.vertical, 7)
                    .accessibilityLabel("Your answer")
                    .accessibilityIdentifier("\(identifierPrefix).attempt")
                if dictation.isAvailable {
                    Button {
                        dictation.toggle { spoken in
                            let typed = text.trimmingCharacters(in: .whitespacesAndNewlines)
                            text = typed.isEmpty ? spoken : "\(typed) \(spoken)"
                        }
                    } label: {
                        Image(systemName: isListening ? "stop.fill" : "mic.fill")
                            .font(.body.weight(.semibold))
                            .foregroundStyle(isListening ? Color.stopRed : Color.secondary)
                            .frame(width: MobileDesign.Metrics.minimumTouchTarget, height: MobileDesign.Metrics.minimumTouchTarget)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(isListening ? "Stop dictation" : "Say your answer")
                    .accessibilityIdentifier("\(identifierPrefix).dictate")
                }
                Button {
                    focus.wrappedValue = false
                    check()
                } label: {
                    // The chat composers' disc, in the text's colour, not a blue
                    // send button.
                    MobileComposerDiscLabel(systemImage: "arrow.up")
                }
                .buttonStyle(.plain)
                .disabled(!canCheck || isListening)
                .accessibilityLabel("Check your answer")
                .accessibilityIdentifier("\(identifierPrefix).check")
            }
        }
    }

    /// The field shows the words as they are said, and takes no typing while the mic listens.
    private var attemptText: Binding<String> {
        Binding(
            get: { dictation.state == .listening ? dictation.partialText : text },
            set: { newValue in
                guard dictation.state != .listening else { return }
                text = newValue
            }
        )
    }
}

/// Holds the app awake while one answer is written: the write is a fetch
/// and a save, two round trips iOS could suspend the app between when it
/// goes to the background.
@MainActor
final class MobileBackgroundSaveAssertion {
    private var identifier: UIBackgroundTaskIdentifier = .invalid

    init(name: String) {
        identifier = UIApplication.shared.beginBackgroundTask(withName: name) { [weak self] in
            // iOS calls this on the main thread when the time is up; an
            // assertion left open then is a kill, so it ends here.
            MainActor.assumeIsolated { self?.end() }
        }
    }

    func end() {
        guard identifier != .invalid else { return }
        let ending = identifier
        identifier = .invalid
        UIApplication.shared.endBackgroundTask(ending)
    }
}

// MARK: - The screen

/// Today's card review, or a notebook's Practice: one card at a time, the
/// wording large, the learner's answer typed or dictated at the foot and
/// Check, then their answer over the back, why it holds and its source, and
/// Forgot or Remembered; Show Answer, or a tap on the card, turns it with
/// nothing typed and the learner grades themselves (the Mac's
/// `MemoryCardSessionView`, on a phone).
/// Today's review is every notebook's cards, never narrowed to one (product
/// owner, 2026-12-21). Its menu reviews today's cards by voice (`MobileRealtimeVoice.startCardReview`,
/// on OpenAI Realtime), runs the whole memory check by voice — the cards, then
/// today's review (`MobileRealtimeVoice.startMemoryCheck`) — and, when today's
/// review chat from before cards holds an answer, continues it. A card's source opens in the
/// Reader, pushed over the review, which waits where it was.
///
/// It is drawn as the Mac's deck (docs/memory-design.md, "How
/// a card looks"; `Shared/Views/MemoryCardDeck.swift`): over the card, the
/// source it is from and its place in the round, with a strip a segment a
/// card; the card an index card with the question set in the middle until the
/// answer opens under a fold; under it the edges of the cards still to come.
/// An answered card is tossed off toward its answer's side (Forgot to the
/// left, Remembered to the right), or fades with Reduce Motion, and the next
/// comes up off the deck. Remembered, Done and Practice are the
/// Space's dark pill (light in dark mode), Forgot and the round's other
/// buttons a pale one. It lays out by size classes: a card inset and answer
/// bar sized for regular width, a shorter card at compact height.
struct MobileCardReviewScreen: View {
    @StateObject private var session: MobileCardReviewSession
    @EnvironmentObject private var vm: MobileAudioReviewViewModel
    @ObservedObject private var goal = MobileMemoryGoalModel.shared
    /// Review by Voice (`MobileRealtimeVoice.startCardReview`).
    @ObservedObject private var realtime = MobileRealtimeVoice.controller
    /// A card review by voice was started here: its grades move cards, so the
    /// deck is dealt again once it ends.
    @State private var startedVoiceReview = false
    @State private var startedWatchReview = false
    @State private var startingWatchReview = false
    @State private var watchReviewMessage = ""
    @State private var showsWatchReviewMessage = false
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var showsDayChat = false
    /// Tap-to-talk for the answer field, on device, as a course quiz's.
    @StateObject private var dictation = MobileComposerDictation()
    @FocusState private var isAttemptFocused: Bool
    /// The side the card in front leaves to once it is answered: set before
    /// the answer, so the card goes the way its answer points.
    @State private var exitEdge: HorizontalEdge = .trailing
    /// The height of the row over a question (its kind, the wording menu),
    /// which the question clears whatever the text size.
    @State private var topRowHeight = MobileDesign.Metrics.minimumTouchTarget
    /// The question and the answer in the Mac's sizes, scaled with the
    /// reader's text size.
    @ScaledMetric(relativeTo: .title2) private var frontSize = MemoryCardMetrics.frontSize
    @ScaledMetric(relativeTo: .body) private var backSize = MemoryCardMetrics.backSize
    /// Where VoiceOver goes next: the back once it is shown, the next card's
    /// wording once an answer moves on.
    @AccessibilityFocusState private var spoken: SpokenPart?

    private enum SpokenPart: Hashable {
        case prompt
        case back
    }

    /// The review's column on an iPad or a phone held sideways.
    private static let columnWidth: CGFloat = 600
    /// The answer bar's width at regular width, the Mac's two pills' width.
    private static let regularBarWidth: CGFloat = 420
    /// A card's least height at compact height, where the question and the
    /// answer bar share a short screen.
    private static let compactHeightCardMinimum: CGFloat = 170
    /// How far the row over a question sits inside the card's top.
    private static let topRowInset: CGFloat = 6
    private static let topID = "memory.cards.top"
    private static let answerID = "memory.cards.answer"
    /// How far a card's leading picture sits inside the card's edge: closer
    /// than the words, so the picture has nearly the card's whole width.
    private static let pictureInset: CGFloat = 12
    private static let dealAnimation = Animation.spring(response: 0.38, dampingFraction: 0.86)

    init(mode: MobileCardReviewSession.Mode, opensAsPractice: Bool = false) {
        _session = StateObject(wrappedValue: MobileCardReviewSession(mode: mode, opensAsPractice: opensAsPractice))
    }

    var body: some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Self.surface.ignoresSafeArea())
            .navigationTitle(navigationTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { toolbar }
            .task { await session.open() }
            .onChange(of: realtime.isActive) { _, active in
                guard !active, startedVoiceReview else { return }
                startedVoiceReview = false
                session.dealAgain()
            }
            // The day's goal clock runs while the review is on screen and the
            // app is in front; a tap keeps it running.
            .onAppear {
                goal.setSceneActive(scenePhase == .active)
                goal.present()
            }
            .onDisappear {
                goal.dismiss()
                Task { await dictation.cancel() }
            }
            .task { await dictation.refreshAvailability() }
            // The round's pictures come down as it opens, so the next card's
            // is on the phone before the card is, whatever the signal is
            // between two sets in a gym.
            .task(id: session.sitting?.key) {
                guard let sitting = session.sitting else { return }
                await MobileMemoryCardImageRenderer.shared.fetchAhead(Array(sitting.cards.dropFirst(sitting.position)))
            }
            .onChange(of: scenePhase) { _, phase in
                goal.setSceneActive(phase == .active)
                if phase == .active, startedWatchReview {
                    startedWatchReview = false
                    session.dealAgain()
                }
            }
            .alert("Review on Apple Watch", isPresented: $showsWatchReviewMessage) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(watchReviewMessage)
            }
            .simultaneousGesture(TapGesture().onEnded { goal.noteActivity() })
            .sensoryFeedback(.selection, trigger: session.revealCount)
            .sensoryFeedback(.impact(weight: .light), trigger: session.answerCount)
            .onChange(of: session.revealCount) { _, _ in spoken = .back }
            .onChange(of: session.answerCount) { _, _ in spoken = .prompt }
            .overlay {
                if let celebration = goal.celebration {
                    MemoryGoalCelebrationView(goalMinutes: celebration.goalMinutes, streak: celebration.streak) {
                        goal.acknowledgeCelebration(celebration.id)
                    }
                    .transition(.opacity)
                    .accessibilityIdentifier("memory.goalCelebration")
                }
            }
            .navigationDestination(isPresented: $showsDayChat) {
                MobileMemoryReviewChatScreen()
            }
            .accessibilityIdentifier("memory.cards")
    }

    /// What the deck lies on: grey under white paper in light mode, black
    /// under raised grey in dark.
    private static let surface = Color(uiColor: .systemGroupedBackground)

    @ViewBuilder
    private var content: some View {
        switch session.phase {
        case .loading:
            ProgressView()
                .accessibilityLabel("Dealing cards")
        case .empty:
            emptyState
        case .reviewing:
            if let sitting = session.sitting {
                reviewing(sitting)
            }
        }
    }

    // MARK: Size classes

    /// The card's inner margin: the Mac's at regular width, a phone's at
    /// compact.
    private var cardInset: CGFloat {
        horizontalSizeClass == .regular ? 34 : 24
    }

    /// A card is never shorter than this, so a short question sits in the
    /// middle of a card; at compact height it gives way to the answer bar.
    private var cardMinimumHeight: CGFloat {
        verticalSizeClass == .compact ? Self.compactHeightCardMinimum : MemoryCardMetrics.cardMinimumHeight
    }

    /// The column's top margin: more of an iPad's room above the round.
    private var columnTopPadding: CGFloat {
        horizontalSizeClass == .regular && verticalSizeClass == .regular ? MobileDesign.Spacing.xxLarge : MobileDesign.Spacing.medium
    }

    private func startWatchReview() {
        startingWatchReview = true
        Task {
            defer { startingWatchReview = false }
            do {
                try await MobileWatchBridge.shared.startReview()
                startedWatchReview = true
                watchReviewMessage = "Open ForeverLM on your Apple Watch to begin."
            } catch {
                watchReviewMessage = error.localizedDescription
            }
            showsWatchReviewMessage = true
        }
    }

    // MARK: Title and menu

    private var navigationTitle: String {
        switch session.mode {
        case .today: return session.sitting?.kind == .practice ? "Practice" : "Today's Cards"
        case .notebookPractice(let notebookID):
            let title = vm.notebooks.first { $0.id == notebookID }?.title ?? ""
            return title.isEmpty ? "Practice" : "\(title) · Practice"
        }
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        if case .today = session.mode {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button {
                        startedVoiceReview = true
                        Task { await MobileRealtimeVoice.startCardReview() }
                    } label: {
                        Label("Review by Voice", systemImage: "waveform")
                    }
                    .disabled(realtime.isActive || session.phase != .reviewing)
                    Button {
                        startWatchReview()
                    } label: {
                        Label("Review on Apple Watch", systemImage: "applewatch")
                    }
                    .disabled(realtime.isActive || startingWatchReview || session.phase != .reviewing)
                    Button {
                        startedVoiceReview = true
                        Task { await MobileRealtimeVoice.startMemoryCheck() }
                    } label: {
                        Label("Memory Check by Voice", systemImage: "brain.head.profile")
                    }
                    .disabled(realtime.isActive)
                    if session.dayChatIsUnderway {
                        Button {
                            showsDayChat = true
                        } label: {
                            Label("Continue Today's Review Chat", systemImage: "text.bubble")
                        }
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .accessibilityLabel("More")
                .accessibilityIdentifier("memory.cards.more")
            }
        }
    }

    // MARK: Reviewing

    private func reviewing(_ sitting: MemoryCardSitting) -> some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Color.clear.frame(height: 0).id(Self.topID)
                    if sitting.isRoundOver {
                        endCard(sitting)
                    } else if let card = sitting.current {
                        roundHeader(sitting)
                        deck(card, sitting: sitting)
                    }
                    if let error = session.saveError {
                        Label(error, systemImage: "exclamationmark.triangle.fill")
                            .font(.footnote)
                            .foregroundStyle(.warningText)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityIdentifier("memory.cards.saveError")
                    }
                }
                .frame(maxWidth: Self.columnWidth, alignment: .leading)
                .padding(.horizontal, MobileDesign.Spacing.large)
                .padding(.top, columnTopPadding)
                .padding(.bottom, MobileDesign.Spacing.large)
                .frame(maxWidth: .infinity)
            }
            .scrollBounceBehavior(.basedOnSize)
            // Each card starts at its top.
            .onChange(of: sitting.current?.itemID) { _, _ in
                proxy.scrollTo(Self.topID, anchor: .top)
            }
            // A turned card brings its answer up: under a large picture the
            // back would open below the screen. A card that fits stays put.
            .onChange(of: sitting.isAnswerShown) { _, shown in
                guard shown else { return }
                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.22)) {
                    proxy.scrollTo(Self.answerID, anchor: .top)
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if !sitting.isRoundOver {
                    answerBar(sitting)
                }
            }
        }
    }

    /// Over the card: the source it is from, its place in the round, and
    /// the round a segment a card. VoiceOver hears the source, the place and
    /// how the round stands.
    private func roundHeader(_ sitting: MemoryCardSitting) -> some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: MobileDesign.Spacing.xSmall))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: MobileDesign.Spacing.medium))
        return VStack(alignment: .leading, spacing: 10) {
            layout {
                Text(headerTitle)
                    .fontWeight(.medium)
                    .lineLimit(dynamicTypeSize.isAccessibilitySize ? 3 : 1)
                    .truncationMode(.tail)
                    .accessibilityLabel(session.currentSourceTitle.map { "From \($0)" } ?? headerTitle)
                if !dynamicTypeSize.isAccessibilitySize {
                    Spacer(minLength: MobileDesign.Spacing.medium)
                }
                Text(Self.placeLine(sitting))
                    .monospacedDigit()
                    .lineLimit(1)
                    .fixedSize()
                    .layoutPriority(1)
            }
            .font(.subheadline)
            .foregroundStyle(.secondary)
            MemoryRoundStrip(marks: MemoryRoundStrip.marks(of: sitting))
        }
        .accessibilityElement(children: .combine)
        .accessibilityValue(sitting.results.isEmpty ? "" : "\(sitting.rememberedCount) remembered, \(sitting.forgottenCount) forgot")
        .accessibilityIdentifier("memory.cards.progress")
    }

    /// The card's source, or what the review is over when the phone does not
    /// name it.
    private var headerTitle: String {
        if let title = session.currentSourceTitle { return title }
        return navigationTitle.isEmpty ? "Memory" : navigationTitle
    }

    /// "3 of 18", with "Practice" or "Again" before it when the round is one.
    private static func placeLine(_ sitting: MemoryCardSitting) -> String {
        let place = "\(sitting.cardNumber) of \(sitting.cardCount)"
        if sitting.isRepeat { return "Again · " + place }
        if sitting.kind == .practice { return "Practice · " + place }
        return place
    }

    // MARK: The card

    /// The card in front, the edges of those still to come under it, and
    /// the toss and the deal between them.
    private func deck(_ card: MemoryCardSitting.Card, sitting: MemoryCardSitting) -> some View {
        let remaining = max(0, sitting.cardCount - sitting.position - 1)
        return ZStack {
            cardView(card, sitting: sitting)
                .id("\(sitting.isRepeat)-\(sitting.position)-\(card.itemID)")
                .transition(.memoryCard(leavingTo: exitEdge, reduceMotion: reduceMotion))
        }
        .background(alignment: .bottom) {
            MemoryDeckEdges(remaining: remaining)
        }
        .padding(.bottom, MemoryDeckEdges.depth)
    }

    private func cardView(_ card: MemoryCardSitting.Card, sitting: MemoryCardSitting) -> some View {
        let shown = sitting.isAnswerShown
        let tags = Self.tags(of: card)
        let showsWordingMenu = card.isVariant || card.alwaysAsk
        let hasTopRow = !tags.isEmpty || showsWordingMenu
        // A card with a picture on its front leads with it: the picture is
        // read first, at arm's length, and the words sit under it.
        let leadsWithPicture = card.occludedPicture == nil && !card.frontImages.isEmpty
        return VStack(alignment: .leading, spacing: 0) {
            if let image = card.occludedPicture {
                MobileMemoryCardImageTile(
                    image: image, sourceID: card.sourceID, cardIDs: [card.itemID, card.cardID],
                    revealedAll: shown, textFace: (card.prompt, card.back), revealFinished: showAnswerUnanswered
                )
                .id(image)
            } else {
                let front = CardVisualization.split(card.prompt)
                if leadsWithPicture {
                    MobileMemoryCardImageGrid(
                        images: card.frontImages, sourceID: card.sourceID, cardIDs: [card.itemID, card.cardID],
                        loneHeight: MobileMemoryCardImageTile.leadingHeight
                    )
                        .padding(.horizontal, Self.pictureInset - cardInset)
                        .padding(.bottom, MobileDesign.Spacing.large)
                }
                Text(front.words.cardFaceText())
                    .font(.system(size: frontSize, weight: .regular))
                    .foregroundStyle(shown ? Color.secondary : Color.primary)
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityFocused($spoken, equals: .prompt)
                    .accessibilityIdentifier("memory.cards.prompt")
                if let html = front.html {
                    MemoryCardVisualizationView(html: html)
                        .padding(.top, MobileDesign.Spacing.large)
                }
                if card.isFirstVariedServe, !sitting.isRepeat {
                    Text("Worded differently on purpose — same answer.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 10)
                        .accessibilityIdentifier("memory.cards.varied")
                }
                if shown, let attempt = sitting.attempt {
                    yourAnswer(attempt)
                        .padding(.top, MobileDesign.Spacing.large)
                }
                if shown {
                    answerFace(card, sitting: sitting)
                        .id(Self.answerID)
                        .transition(.opacity)
                }
            }
        }
        .padding(.horizontal, cardInset)
        .padding(.top, hasTopRow
            ? Self.topRowInset + topRowHeight + MobileDesign.Spacing.small
            : (leadsWithPicture ? Self.pictureInset : cardInset))
        .padding(.bottom, cardInset)
        // Until the answer opens, the question sits in the middle of the
        // card; then it rises to make room under the fold.
        .frame(maxWidth: .infinity, minHeight: cardMinimumHeight, alignment: shown ? .topLeading : .leading)
        .overlay(alignment: .top) {
            if hasTopRow {
                HStack(spacing: MobileDesign.Spacing.small) {
                    MemoryCardTagLine(tags: tags)
                        .accessibilityLabel(Self.heardTags(of: card))
                    Spacer(minLength: 0)
                    if showsWordingMenu { wordingMenu(card) }
                }
                .frame(minHeight: MobileDesign.Metrics.minimumTouchTarget)
                .padding(.leading, cardInset)
                .padding(.trailing, Self.topRowInset)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { topRowHeight = $0 }
                .padding(.top, Self.topRowInset)
            }
        }
        .memoryCardSurface()
        // A tap on the question turns the card, as a paper flashcard; the
        // buttons and pictures on it keep their own taps (a picture opens
        // full screen).
        .contentShape(Rectangle())
        .onTapGesture {
            if !shown, card.occludedPicture == nil { showAnswerUnanswered() }
        }
        .animation(.easeOut(duration: 0.22), value: shown)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("memory.cards.card")
    }

    /// Once checked, what the learner answered, over the fold, to grade
    /// against the back under it.
    private func yourAnswer(_ attempt: String) -> some View {
        VStack(alignment: .leading, spacing: MobileDesign.Spacing.xSmall) {
            MemoryCardTagLine(tags: ["Your answer"])
            Text(attempt)
                .font(.system(size: backSize))
                .lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Your answer: \(attempt)")
        .accessibilityIdentifier("memory.cards.yourAnswer")
    }

    /// Under the fold: the answer, its pictures, why it holds, and the
    /// source it quotes.
    private func answerFace(_ card: MemoryCardSitting.Card, sitting: MemoryCardSitting) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            MemoryCardFold()
                .padding(.vertical, 20)
            if let check = sitting.answerCheck {
                MemoryCardVerdictLine(check: check, showsNote: sitting.isBackVisible)
            }
            if sitting.isBackVisible {
                revealedBack(card)
                    .padding(.top, sitting.answerCheck == nil ? 0 : 14)
            }
        }
    }

    private func revealedBack(_ card: MemoryCardSitting.Card) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            let back = CardVisualization.split(card.back)
            CardFaceText(back.words)
                .font(.system(size: backSize))
                .lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityLabel("Answer: \(back.words.cardPlainText())")
                .accessibilityFocused($spoken, equals: .back)
                .accessibilityIdentifier("memory.cards.back")
            if let html = back.html {
                MemoryCardVisualizationView(html: html)
                    .padding(.top, MobileDesign.Spacing.large)
            }
            if !card.backImages.isEmpty {
                MobileMemoryCardImageGrid(images: card.backImages, sourceID: card.sourceID, cardIDs: [card.itemID, card.cardID])
                    .padding(.top, MobileDesign.Spacing.large)
            }
            if !card.why.isEmpty {
                MemoryCardWhyLine(why: card.why)
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("memory.cards.why")
                    .padding(.top, 14)
            }
            if let sourceID = card.sourceID {
                sourceLink(sourceID: sourceID)
                    .padding(.top, 14)
            }
        }
    }

    /// "NEW · MEDIUM": what kind of card this is, in its ink.
    private static func tags(of card: MemoryCardSitting.Card) -> [String] {
        var tags: [String] = []
        if card.isDraft { tags.append("To check") }
        if card.isNew { tags.append("New") }
        return tags
    }

    /// The tags as VoiceOver says them.
    private static func heardTags(of card: MemoryCardSitting.Card) -> String {
        var heard: [String] = []
        if card.isDraft { heard.append("To check") }
        if card.isNew { heard.append("New card") }
        return heard.joined(separator: ", ")
    }

    /// How a card is worded, on a card asked in a rewording or one held to
    /// its own words, the Mac's card ⋯: "This Asks Something Else" takes the
    /// rewording out and asks the card in its own words; "Always Ask in Its
    /// Own Words" turns rewording off for the card, and "Let Its Wording
    /// Vary" on again (docs/memory-design.md, "Variations"). All Cards' menu
    /// carries the switch for any card.
    private func wordingMenu(_ card: MemoryCardSitting.Card) -> some View {
        Menu {
            if card.isVariant {
                Button("This Asks Something Else", systemImage: "arrow.uturn.backward") {
                    session.reportAskedSomethingElse()
                }
            }
            if card.alwaysAsk {
                Button("Let Its Wording Vary", systemImage: "shuffle") { session.setAlwaysAsk(false) }
            } else {
                Button("Always Ask in Its Own Words", systemImage: "text.quote") { session.setAlwaysAsk(true) }
            }
        } label: {
            Image(systemName: "ellipsis")
                .font(.body.weight(.semibold))
                .foregroundStyle(.secondary)
                .frame(minWidth: MobileDesign.Metrics.minimumTouchTarget, minHeight: MobileDesign.Metrics.minimumTouchTarget)
                .contentShape(Rectangle())
        }
        // Quiet ink, never the accent a menu's label takes by default.
        .tint(.secondary)
        .accessibilityLabel("Wording")
        .accessibilityHint("How this card is worded")
        .accessibilityIdentifier("memory.cards.wording")
    }

    /// The card's source at the card's foot, a quiet line as the Mac draws
    /// it: its picture, its title, a chevron. It opens the Reader over the
    /// review, in the notebook being practiced, if one is.
    private func sourceLink(sourceID: String) -> some View {
        let title = session.sourceTitles[sourceID] ?? "Source"
        return NavigationLink(value: MobileShellRoute.source(sourceID, notebookID: session.notebookInScope)) {
            HStack(spacing: 10) {
                // The picture the sources list draws for it, else a plain
                // document for a source the phone has not synced.
                if let source = vm.sourcesByID[sourceID] {
                    MobileSourceRowThumbnail(source: source)
                        .accessibilityHidden(true)
                } else {
                    Image(systemName: "doc.text")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .frame(width: 28, height: 28)
                        .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                        .accessibilityHidden(true)
                }
                Text(title)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                Image(systemName: "chevron.right")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
            .frame(minHeight: MobileDesign.Metrics.minimumTouchTarget)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        // A pointer on an iPad lights it up like the buttons around it.
        .hoverEffect(.highlight)
        .accessibilityLabel("Source: \(title)")
        .accessibilityHint("Opens it in the Reader")
        .accessibilityIdentifier("memory.cards.source")
    }

    // MARK: Answers

    /// At the foot of the screen: the answer field with its mic and Check,
    /// and Show Answer under it, the dark pill where Remembered then comes, so
    /// a round goes by with one thumb; then Forgot and Remembered side by
    /// side, stacked at the accessibility text sizes.
    private func answerBar(_ sitting: MemoryCardSitting) -> some View {
        Group {
            if sitting.isAnswerShown {
                // The check's verdict fills its grade's pill; the other is
                // the override. While it checks both are pale; with no
                // verdict, the learner's own grade as before.
                let verdict = sitting.verdictRemembers
                let checking = sitting.answerCheck == .checking
                let layout = dynamicTypeSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(spacing: MobileDesign.Spacing.medium))
                    : AnyLayout(HStackLayout(spacing: MobileDesign.Spacing.medium))
                VStack(spacing: MobileDesign.Spacing.xSmall) {
                    gradeButtons(verdict: verdict, checking: checking, layout: layout)
                    if !sitting.isBackVisible {
                        layout {
                            if sitting.canRetryAttempt {
                                Button {
                                    session.retryAttempt()
                                    isAttemptFocused = true
                                } label: {
                                    Text("Try Again")
                                        .frame(maxWidth: .infinity)
                                }
                                .buttonStyle(MobileMemoryPillStyle(kind: .secondary))
                                .accessibilityIdentifier("memory.cards.retry")
                            }
                            showAnswerButton(leads: false)
                        }
                    }
                }
            } else if sitting.current?.occludedPicture == nil {
                VStack(spacing: MobileDesign.Spacing.medium) {
                    attemptComposer
                    showAnswerButton(leads: !isAnswering)
                }
            }
        }
        .frame(maxWidth: horizontalSizeClass == .regular ? Self.regularBarWidth : Self.columnWidth)
        .padding(.horizontal, MobileDesign.Spacing.large)
        .padding(.top, MobileDesign.Spacing.small)
        .padding(.bottom, MobileDesign.Spacing.medium)
        .frame(maxWidth: .infinity)
        // The deck's own surface, so the pills lie on it rather than on a
        // bar; the card scrolls away under a short fade.
        .background {
            Self.surface
                .ignoresSafeArea(edges: .bottom)
                .overlay(alignment: .top) {
                    LinearGradient(colors: [Self.surface.opacity(0), Self.surface], startPoint: .top, endPoint: .bottom)
                        .frame(height: MobileDesign.Spacing.large)
                        .offset(y: -MobileDesign.Spacing.large)
                        .allowsHitTesting(false)
                }
        }
    }

    private func gradeButtons(verdict: Bool?, checking: Bool, layout: AnyLayout) -> some View {
        layout {
            Button {
                answer(remembered: false)
            } label: {
                Text(verdict == true ? "I Was Wrong" : "Forgot")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(MobileMemoryPillStyle(kind: verdict == false ? .primary : .secondary))
            .accessibilityHint(verdict == true ? "The check was wrong: counts the card as forgot" : "")
            .accessibilityIdentifier("memory.cards.forgot")
            Button {
                answer(remembered: true)
            } label: {
                Text(verdict == false ? "I Was Right" : "Remembered")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(MobileMemoryPillStyle(kind: verdict == true || (verdict == nil && !checking) ? .primary : .secondary))
            .accessibilityHint(verdict == false ? "The check was wrong: counts the card as remembered" : "")
            .accessibilityIdentifier("memory.cards.remembered")
        }
    }

    /// An answer is being typed or said, so Check leads, not Show Answer.
    private var isAnswering: Bool {
        isAttemptFocused || dictation.state == .listening
            || !session.attemptDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func showAnswerButton(leads: Bool) -> some View {
        Button {
            showAnswerUnanswered()
        } label: {
            Text("Show Answer")
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(leads
            ? MobileMemoryPillStyle(kind: .primary)
            : MobileMemoryPillStyle(kind: .quiet, height: MobileDesign.Metrics.minimumTouchTarget))
        .disabled(dictation.state == .listening)
        .accessibilityIdentifier("memory.cards.showAnswer")
    }

    /// The learner's answer, typed or dictated, and Check, which turns the
    /// card once there is one (`MobileCardAttemptComposer`, which To Check
    /// asks its cards with too).
    private var attemptComposer: some View {
        MobileCardAttemptComposer(
            text: $session.attemptDraft,
            dictation: dictation,
            focus: $isAttemptFocused,
            identifierPrefix: "memory.cards"
        ) {
            session.showAnswer(attempt: session.attemptDraft)
        }
    }

    /// Put away the keyboard and mic when revealing the back.
    private func showAnswerUnanswered() {
        guard dictation.state != .listening else { return }
        isAttemptFocused = false
        Task { await dictation.cancel() }
        session.showAnswerUnanswered()
    }

    /// Answers the card in front, tossing it toward its answer's side. The
    /// side is set a turn before the answer, so the leaving card has it when
    /// the deal removes it.
    private func answer(remembered: Bool) {
        guard session.sitting?.isAnswerShown == true else { return }
        exitEdge = remembered ? .trailing : .leading
        DispatchQueue.main.async {
            withAnimation(Self.dealAnimation) { session.answer(remembered: remembered) }
        }
    }

    // MARK: The end of a round

    /// How the round went: a line, the round's strip with every answer in
    /// it, and what comes next.
    private func endCard(_ sitting: MemoryCardSitting) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(sitting.isRepeat ? "Forgotten cards, again" : "That's the round")
                .font(.system(.title))
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            Text(MobileCardReviewCopy.roundSummary(
                cardCount: sitting.cardCount,
                remembered: sitting.rememberedCount,
                forgot: sitting.forgottenCount
            ))
            .font(.callout)
            .foregroundStyle(.secondary)
            .monospacedDigit()
            .padding(.top, 6)
            MemoryRoundStrip(marks: MemoryRoundStrip.marks(of: sitting), height: 6)
                .padding(.top, 22)
            // The Mac's row when it fits; else a pill a line, Done last.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) {
                    endButtons(sitting, fill: false)
                }
                VStack(spacing: MobileDesign.Spacing.medium) {
                    endButtons(sitting, fill: true)
                }
            }
            .padding(.top, 28)
        }
        .padding(cardInset)
        .frame(maxWidth: .infinity, alignment: .leading)
        .memoryCardSurface()
        .transition(.opacity)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("memory.cards.end")
    }

    /// Review Forgotten and Continue, pale, and Done, dark. `fill` stretches
    /// each across the card, a line apiece.
    @ViewBuilder
    private func endButtons(_ sitting: MemoryCardSitting, fill: Bool) -> some View {
        let forgotten = sitting.forgottenCount
        let waiting = session.waitingCards.count
        if forgotten > 0 {
            Button {
                withAnimation(Self.dealAnimation) { session.reviewForgotten() }
            } label: {
                Text("Review Forgotten (\(forgotten))")
                    .frame(maxWidth: fill ? .infinity : nil)
            }
            .buttonStyle(MobileMemoryPillStyle(kind: .secondary))
            .accessibilityHint("Asks them again; your first answers stand")
            .accessibilityIdentifier("memory.cards.reviewForgotten")
        }
        if session.isReadingFollowup {
            ProgressView()
                .frame(minWidth: MobileDesign.Metrics.minimumTouchTarget, minHeight: MobileDesign.Metrics.minimumTouchTarget)
        } else if waiting > 0 {
            Button {
                withAnimation(Self.dealAnimation) { session.continueWithWaitingCards() }
            } label: {
                Text("Continue (\(waiting) more)")
                    .frame(maxWidth: fill ? .infinity : nil)
            }
            .buttonStyle(MobileMemoryPillStyle(kind: .secondary))
            .accessibilityIdentifier("memory.cards.continue")
        }
        if !fill {
            Spacer(minLength: 0)
        }
        Button {
            dismiss()
        } label: {
            Text("Done")
                .frame(minWidth: fill ? nil : 64)
                .frame(maxWidth: fill ? .infinity : nil)
        }
        .buttonStyle(MobileMemoryPillStyle(kind: .primary))
        .accessibilityIdentifier("memory.cards.done")
    }

    // MARK: Nothing to deal

    /// One card saying so, and Practice N New Cards under it when the
    /// scope's new cards wait outside today's deal.
    private var emptyState: some View {
        GeometryReader { geo in
            ScrollView {
                VStack(spacing: MobileDesign.Spacing.xLarge) {
                    VStack(spacing: MobileDesign.Spacing.small) {
                        Text(emptyTitle)
                            .font(.system(.title2))
                            .accessibilityAddTraits(.isHeader)
                        Text(emptyDescription)
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, cardInset)
                    .padding(.vertical, MobileDesign.Spacing.xxLarge)
                    .frame(maxWidth: .infinity, minHeight: Self.compactHeightCardMinimum)
                    .memoryCardSurface()
                    if session.practiceCount > 0 {
                        Button(MobileCardReviewCopy.practiceNewCards(session.practiceCount)) {
                            session.startPractice()
                        }
                        .buttonStyle(MobileMemoryPillStyle(kind: .primary))
                        .accessibilityIdentifier("memory.cards.practiceNew")
                    }
                }
                .frame(maxWidth: 440)
                .padding(MobileDesign.Spacing.large)
                .frame(maxWidth: .infinity, minHeight: geo.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("memory.cards.empty")
    }

    private var emptyTitle: String {
        switch session.mode {
        case .today: return "Nothing Due Today"
        case .notebookPractice: return "No Cards to Practice"
        }
    }

    private var emptyDescription: String {
        switch session.mode {
        case .today:
            return "Cards you keep come back here on the day they're due."
        case .notebookPractice:
            return "Cards kept from this notebook's sources on your Mac are practiced here."
        }
    }
}

// MARK: - The deck's buttons

/// The deck's buttons on the phone: the Mac's `MemoryReviewButton` drawn
/// for a finger. `primary` is the Space's dark pill (light in dark mode), for
/// the one that moves on (Show Answer, Remembered, Done); `secondary` a pale
/// pill beside it (Forgot, Review Forgotten, Continue); `tinted` the accent's
/// pale pill for a list card's Keep, as the Mac's To Check draws it; `quiet`
/// a bare word (Skip, Edit). A pill may be drawn shorter than 44 points; its
/// tap target never is. A pointer on an iPad lights the pill.
struct MobileMemoryPillStyle: ButtonStyle {
    enum Kind {
        case primary
        case secondary
        case tinted
        case quiet
    }

    let kind: Kind
    /// The pill's drawn height; the answer bar's by default.
    var height: CGFloat = 50

    func makeBody(configuration: Configuration) -> some View {
        MobileMemoryPill(label: configuration.label, isPressed: configuration.isPressed, kind: kind, height: height)
    }
}

private struct MobileMemoryPill<Label: View>: View {
    let label: Label
    let isPressed: Bool
    let kind: MobileMemoryPillStyle.Kind
    let height: CGFloat

    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        let target = MobileDesign.Metrics.minimumTouchTarget
        label
            .font(kind == .primary || kind == .secondary ? .body.weight(.medium) : .callout.weight(.medium))
            .multilineTextAlignment(.center)
            .foregroundStyle(foreground)
            .padding(.horizontal, kind == .quiet ? MobileDesign.Spacing.medium : 20)
            .padding(.vertical, MobileDesign.Spacing.xSmall)
            .frame(minHeight: height)
            .background(Capsule().fill(fill).overlay(Capsule().fill(Color.primary.opacity(pressTint))))
            .overlay {
                if kind == .secondary {
                    Capsule().strokeBorder(Color.primary.opacity(0.14), lineWidth: 1)
                }
            }
            .opacity(isEnabled ? 1 : 0.45)
            .contentShape(.hoverEffect, Capsule())
            .hoverEffect(.highlight)
            // The tap target, never under 44 points, around a shorter pill.
            .padding(.vertical, max(0, (target - height) / 2))
            .contentShape(Rectangle())
            .animation(.easeOut(duration: 0.12), value: isPressed)
    }

    private var foreground: Color {
        switch kind {
        case .primary: return Color(uiColor: .systemBackground)
        case .secondary: return .primary
        case .tinted: return .accentColor
        case .quiet: return .secondary
        }
    }

    private var fill: Color {
        switch kind {
        case .primary: return Color.primary.opacity(isPressed ? 0.72 : 0.9)
        case .secondary: return .memoryCardPaper
        case .tinted: return Color.accentColor.opacity(isPressed ? 0.2 : 0.12)
        case .quiet: return .clear
        }
    }

    /// A touch of ink while a pale pill or a bare word is pressed; the dark
    /// and tinted pills deepen their own fill.
    private var pressTint: Double {
        guard isPressed else { return 0 }
        return kind == .secondary || kind == .quiet ? 0.07 : 0
    }
}

// MARK: - Card pictures

struct MobileMemoryCardImageGrid: View {
    let images: [MemoryCardImage]
    /// The card's source, whose Source record carries the pictures drawn for
    /// its walk (`MobileSourceFileStore.walkthroughPicture`).
    let sourceID: String?
    /// The records the card may be: the Card record a Mac hangs the pictures
    /// this phone cannot draw on (`CardPictureKey`).
    var cardIDs: [String] = []
    /// The tallest a face's only picture is drawn.
    var loneHeight = MobileMemoryCardImageTile.loneHeight
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    /// A face's only picture takes the room it needs, so a square drawing
    /// fills the card's width; pictures side by side, and any picture on a
    /// phone held sideways, keep the shorter tile.
    private func tileHeight(for count: Int) -> CGFloat {
        count == 1 && verticalSizeClass != .compact
            ? loneHeight : MobileMemoryCardImageTile.sharedHeight
    }

    /// The pictures two to a row; one alone has the width.
    private func rows(of pictures: [MemoryCardImage]) -> [[MemoryCardImage]] {
        stride(from: 0, to: pictures.count, by: 2).map { Array(pictures[$0..<min($0 + 2, pictures.count)]) }
    }

    var body: some View {
        let split = MemoryCardImage.split(images)
        VStack(alignment: .leading, spacing: MobileDesign.Spacing.small) {
            if !split.pictures.isEmpty {
                // Not a lazy grid: that keeps the height it gave a tile's
                // spinner, and the picture then spills out of the card.
                Grid(alignment: .top, horizontalSpacing: MobileDesign.Spacing.small, verticalSpacing: MobileDesign.Spacing.small) {
                    ForEach(rows(of: split.pictures), id: \.self) { row in
                        GridRow {
                            ForEach(row, id: \.self) { image in
                                MobileMemoryCardImageTile(
                                    image: image, sourceID: sourceID, cardIDs: cardIDs,
                                    maximumHeight: tileHeight(for: split.pictures.count)
                                )
                            }
                            if row.count == 1, split.pictures.count > 1 {
                                Color.clear.frame(maxWidth: .infinity, maxHeight: 0)
                            }
                        }
                    }
                }
                .accessibilityIdentifier("memory.cards.images")
            }
            // The face's one animation, below its pictures. The grid is drawn
            // where its side is shown, so an answer's animation is fetched
            // only once the back shows.
            if let animation = split.animation {
                MobileCardAnimationView(image: animation)
            }
        }
        .accessibilityElement(children: .contain)
    }
}

struct MobileMemoryCardImageTile: View {
    let image: MemoryCardImage
    let sourceID: String?
    let cardIDs: [String]
    /// The tallest a plain picture is drawn: `sharedHeight` beside another,
    /// `loneHeight` when it is its face's only one, `leadingHeight` when a
    /// question under it has to stay on the screen with it.
    var maximumHeight: CGFloat = MobileMemoryCardImageTile.sharedHeight

    static let sharedHeight: CGFloat = 260
    static let loneHeight: CGFloat = 440
    static let leadingHeight: CGFloat = 300

    var editingMasks: Binding<[PaperFigureRect]>? = nil
    var revealedAll = false
    var textFace: (front: String, back: String)? = nil
    var revealFinished: (() -> Void)? = nil

    @State private var rendered: UIImage?
    @State private var didResolve = false
    /// The picture at full screen, pinched and double-tapped to zoom.
    @State private var enlarged: MobileEnlargedPicture?

    var body: some View {
        Group {
            if let rendered, editingMasks != nil || revealFinished != nil {
                MemoryCardMaskedPicture(
                    picture: Image(uiImage: rendered), size: rendered.size, image: image,
                    editing: editingMasks, revealedAll: revealedAll, revealFinished: revealFinished
                )
            } else if let rendered {
                // A plain picture opens full screen on a tap: a figure's
                // labels are smaller than a card's width can show.
                Button {
                    enlarged = MobileEnlargedPicture(image: rendered, title: "")
                } label: {
                    Image(uiImage: rendered)
                        .resizable()
                        .scaledToFit()
                        .frame(maxWidth: .infinity, maxHeight: maximumHeight)
                        .background(Color.white)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(image.alt)
                .accessibilityAddTraits(.isImage)
                .accessibilityHint("Opens the picture full screen")
            } else if didResolve, let revealFinished, let textFace {
                MemoryCardMissingMaskedPicture(shown: revealedAll, face: textFace, revealFinished: revealFinished)
            } else if didResolve {
                Label("Picture unavailable", systemImage: "photo.badge.exclamationmark")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 90)
            } else {
                ProgressView()
                    .frame(maxWidth: .infinity, minHeight: 90)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.primary.opacity(0.08)))
        .task(id: "\(sourceID ?? "")#\(image.target)") {
            rendered = await MobileMemoryCardImageRenderer.shared.picture(for: image, sourceID: sourceID, cardIDs: cardIDs)
            didResolve = true
        }
        .fullScreenCover(item: $enlarged) { picture in
            MobilePictureViewer(picture: picture)
        }
    }
}

actor MobileMemoryCardImageRenderer {
    static let shared = MobileMemoryCardImageRenderer()

    /// A drawn picture comes from the walkthrough, a PDF page from the source,
    /// and published pictures from the Card record that carries their JPEG.
    func picture(for image: MemoryCardImage, sourceID: String?, cardIDs: [String]) async -> UIImage? {
        if let generated = GeneratedImageReference(urlString: image.target), let sourceID {
            if let drawn = await MobileSourceFileStore.shared.walkthroughPicture(sourceID: sourceID, imageID: generated.id) {
                return drawn
            }
        } else if !CardPictureKey.isPublished(image), let pdf = await pdfPicture(for: image) {
            return pdf
        }
        guard CardPictureKey.isPublished(image) || !image.masks.isEmpty, !cardIDs.isEmpty,
              let satellites = await MobileSatellites.current() else { return nil }
        return await satellites.cardPicture(cardIDs: cardIDs, target: image.target).flatMap(UIImage.init(data:))
    }

    /// Brings the pictures of `cards` onto the phone in the order they are
    /// asked, one at a time so the card on screen is never kept waiting by the
    /// rest. What is drawn here is let go: the files behind it stay cached,
    /// and each tile draws its own when its card comes up.
    func fetchAhead(_ cards: [MemoryCardSitting.Card]) async {
        for card in cards {
            for image in card.frontImages + card.backImages where !image.isAnimation {
                guard !Task.isCancelled else { return }
                _ = await picture(for: image, sourceID: card.sourceID, cardIDs: [card.itemID, card.cardID])
            }
        }
    }

    /// Keep each interactive reply small enough to send over WatchConnectivity.
    func watchThumbnail(for image: MemoryCardImage, sourceID: String?, cardIDs: [String]) async -> Data? {
        guard let picture = await picture(for: image, sourceID: sourceID, cardIDs: cardIDs),
              max(picture.size.width, picture.size.height) > 0 else { return nil }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        for edge: CGFloat in [480, 320, 200] {
            let scale = min(1, edge / max(picture.size.width, picture.size.height))
            let size = CGSize(width: max(1, picture.size.width * scale), height: max(1, picture.size.height * scale))
            let rect = CGRect(origin: .zero, size: size)
            let thumbnail = UIGraphicsImageRenderer(size: size, format: format).jpegData(withCompressionQuality: 0.7) { context in
                context.cgContext.setFillColor(UIColor.white.cgColor)
                context.cgContext.fill(rect)
                picture.draw(in: rect)
            }
            if thumbnail.count <= 48_000 { return thumbnail }
        }
        return nil
    }

    private func pdfPicture(for image: MemoryCardImage) async -> UIImage? {
        guard let reference = SourceImageReference(urlString: image.target),
              case .page(let pageNumber) = reference.location,
              let pdf = try? await MobileSourceFileStore.shared.fetchPDF(sourceID: reference.sourceID, relativePath: nil),
              // A book chapter's page number counts from the chapter's first page.
              let document = try? pdf.document(),
              let page = document.page(at: pageNumber - 1) else { return nil }
        return Self.render(page: page, crop: reference.crop)
    }

    private static func render(page: PDFPage, crop: PaperFigureRect?) -> UIImage {
        guard let crop, crop.isValid else {
            return page.thumbnail(of: CGSize(width: 1_600, height: 2_100), for: .mediaBox)
        }
        let box = page.bounds(for: .mediaBox)
        let region = CGRect(
            x: box.minX + crop.x * box.width,
            y: box.maxY - (crop.y + crop.height) * box.height,
            width: crop.width * box.width,
            height: crop.height * box.height
        )
        let scale = min(8, 1_600 / max(1, region.width))
        let size = CGSize(width: region.width * scale, height: region.height * scale)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            UIColor.white.setFill()
            context.fill(CGRect(origin: .zero, size: size))
            let cg = context.cgContext
            cg.translateBy(x: -region.minX * scale, y: (region.maxY * scale))
            cg.scaleBy(x: scale, y: -scale)
            page.draw(with: .mediaBox, to: cg)
        }
    }
}
