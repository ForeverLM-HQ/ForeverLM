import Foundation
import OSLog
import UserNotifications
import WatchConnectivity
import WatchKit
import WidgetKit

/// The watch's whole state: the last day the phone sent, the cards answered
/// here since, and the link to the phone (`MobileWatchBridge` on its side).
///
/// A grade is kept on the watch at once and sent with `transferUserInfo`,
/// which the system holds until the phone takes it, so cards can be answered
/// with the phone out of reach. Listen, End Break, moving a Board card and
/// ticking a deliverable need the phone in reach.
@MainActor
final class WatchStore: NSObject, ObservableObject {
    static let shared = WatchStore()

    @Published private(set) var day: WatchDay
    /// Cards answered on the watch today, by item id.
    @Published private(set) var answered: Set<String>
    /// Why the last command did not reach the phone; nil once one does.
    @Published private(set) var commandError: String?
    @Published private(set) var gradeError: String?
    @Published private(set) var isSending = false

    private static let logger = Logger(subsystem: "com.foreverlm.watch", category: "WatchStore")
    private static let dayKey = "watch.day"
    private static let answeredKey = "watch.answered"
    private static let answeredDayKey = "watch.answered.day"
    private static let openedReviewKey = "watch.review.opened"
    private static let boutAlertID = "com.foreverlm.watch.bout.end"

    private let defaults = UserDefaults(suiteName: WatchGlanceStore.suiteName) ?? .standard
    private var closedReviewID: UUID?

    private var session: WCSession? {
        WCSession.isSupported() ? WCSession.default : nil
    }

    override private init() {
        let defaults = UserDefaults(suiteName: WatchGlanceStore.suiteName) ?? .standard
        let day = defaults.data(forKey: Self.dayKey)
            .flatMap { try? PropertyListDecoder().decode(WatchDay.self, from: $0) } ?? .empty
        self.day = day
        let answeredDay = defaults.string(forKey: Self.answeredDayKey)
        self.answered = answeredDay == day.dayKey ? Set(defaults.stringArray(forKey: Self.answeredKey) ?? []) : []
        super.init()
    }

    func start() {
        #if DEBUG
        if WatchSample.isOn {
            day = WatchSample.day()
            answered = []
            return
        }
        #endif
        guard let session, session.delegate == nil else { return }
        session.delegate = self
        session.activate()
    }

    // MARK: What the screens read

    /// Today's cards still to answer, in order.
    var cardsLeft: [WatchCard] {
        day.cards.filter { !answered.contains($0.itemID) }
    }

    var hasHeardFromPhone: Bool { day.updatedAt > .distantPast }

    var glance: WatchGlance {
        let left = cardsLeft
        let newLeft = left.filter(\.isNew).count
        return WatchGlance(
            dueLeft: left.count - newLeft,
            newLeft: newLeft,
            bout: day.bout,
            nowPlayingTitle: day.nowPlaying?.title,
            updatedAt: day.updatedAt
        )
    }

    // MARK: Cards

    func takeReviewStart() -> UUID? {
        guard let start = day.reviewStart,
              Calendar.current.isDateInToday(day.updatedAt),
              defaults.string(forKey: Self.openedReviewKey) != start.id.uuidString else { return nil }
        defaults.set(start.id.uuidString, forKey: Self.openedReviewKey)
        return start.id
    }

    func finishReview(_ id: UUID) {
        guard day.reviewStart?.id == id, closedReviewID != id,
              let session, session.activationState == .activated else { return }
        session.transferUserInfo([WatchBridge.finishedReviewKey: id.uuidString])
        closedReviewID = id
    }

    func picture(for picture: WatchCardPicture, itemID: String) async throws -> Data {
        guard let session, session.activationState == .activated, session.isReachable else {
            throw PictureError.phoneUnreachable
        }
        let request = WatchPictureRequest(itemID: itemID, target: picture.target)
        guard let data = WatchBridge.encode(request) else { throw PictureError.unavailable }
        return try await withCheckedThrowingContinuation { continuation in
            session.sendMessage([WatchBridge.pictureKey: data]) { reply in
                if let data = reply[WatchBridge.pictureKey] as? Data {
                    continuation.resume(returning: data)
                } else {
                    continuation.resume(throwing: PictureError.unavailable)
                }
            } errorHandler: { _ in
                continuation.resume(throwing: PictureError.phoneUnreachable)
            }
        }
    }

    enum PictureError: LocalizedError {
        case phoneUnreachable, unavailable

        var errorDescription: String? {
            switch self {
            case .phoneUnreachable: "Connect to your iPhone to load this picture."
            case .unavailable: "Picture unavailable."
            }
        }
    }

    /// Queue the grade before advancing, even if the paired iPhone is out of reach.
    func grade(_ card: WatchCard, remembered: Bool) {
        guard cardsLeft.first?.itemID == card.itemID else { return }
        #if DEBUG
        if WatchSample.isOn {
            answered.insert(card.itemID)
            return
        }
        #endif
        let grade = WatchGrade(
            itemID: card.itemID,
            prompt: card.prompt,
            remembered: remembered,
            sittingKey: day.sittingKey,
            answeredAt: Date()
        )
        guard let session, session.activationState == .activated else {
            gradeError = "Still connecting to your iPhone. Try again in a moment."
            return
        }
        guard let data = WatchBridge.encode(grade) else {
            gradeError = "Couldn’t save this grade. Try again."
            return
        }
        session.transferUserInfo([WatchBridge.gradeKey: data])
        gradeError = nil
        answered.insert(card.itemID)
        saveAnswered()
        publishGlance()
        WKInterfaceDevice.current().play(remembered ? .success : .click)
    }

    // MARK: Commands

    func refresh() {
        send(.refresh)
    }

    func send(_ command: WatchCommand) {
        #if DEBUG
        if WatchSample.isOn {
            day = WatchSample.applying(command, to: day)
            return
        }
        #endif
        guard let session, session.activationState == .activated else {
            if command != .refresh { commandError = "Your iPhone is not connected yet." }
            return
        }
        guard session.isReachable else {
            if command != .refresh {
                commandError = "Your iPhone is out of reach."
            }
            return
        }
        guard let data = WatchBridge.encode(command) else { return }
        isSending = true
        session.sendMessage([WatchBridge.commandKey: data]) { reply in
            let day = WatchBridge.decode(WatchDay.self, from: reply[WatchBridge.dayKey])
            let failure = (reply[WatchBridge.errorKey] as? String)
                ?? (day == nil ? "Your iPhone returned an unreadable update. Update ForeverLM on your iPhone." : nil)
            Task { @MainActor in
                self.isSending = false
                self.commandError = failure
                if let day { self.apply(day) }
                if command != .refresh { WKInterfaceDevice.current().play(failure == nil ? .click : .failure) }
            }
        } errorHandler: { error in
            Task { @MainActor in
                self.isSending = false
                if command != .refresh {
                    self.commandError = "Your iPhone did not answer. \(error.localizedDescription)"
                }
            }
        }
    }

    // MARK: Taking a day

    private func apply(_ newDay: WatchDay) {
        guard newDay.updatedAt >= day.updatedAt else { return }
        if newDay.dayKey != day.dayKey {
            answered = []
        }
        // Keep locally queued grades even when the iPhone switches notebook scopes.
        day = newDay
        if let data = try? PropertyListEncoder().encode(newDay) {
            defaults.set(data, forKey: Self.dayKey)
        }
        saveAnswered()
        publishGlance()
        Task { await scheduleBoutAlert(newDay.bout) }
    }

    private func saveAnswered() {
        defaults.set(Array(answered), forKey: Self.answeredKey)
        defaults.set(day.dayKey, forKey: Self.answeredDayKey)
    }

    private func publishGlance() {
        WatchGlanceStore.save(glance)
        WidgetCenter.shared.reloadAllTimelines()
    }

    /// A tap on the wrist when the learning part of a bout runs out. The
    /// break's end is the phone's own alarm, which reaches the watch when the
    /// phone is locked, so the watch does not add a second one.
    private func scheduleBoutAlert(_ bout: WatchBout?) async {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [Self.boutAlertID])
        guard let bout, !bout.isOnBreak, let endsAt = bout.endsAt, endsAt > Date() else { return }
        let granted = (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false
        guard granted else { return }
        let content = UNMutableNotificationContent()
        content.title = "Time for a break"
        content.body = bout.title
        content.sound = .default
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: endsAt.timeIntervalSinceNow, repeats: false)
        do {
            try await center.add(UNNotificationRequest(identifier: Self.boutAlertID, content: content, trigger: trigger))
        } catch {
            Self.logger.error("The bout alert was not scheduled: \(error.localizedDescription, privacy: .public)")
        }
    }
}

extension WatchStore: WCSessionDelegate {
    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        guard let day = WatchBridge.decode(WatchDay.self, from: message[WatchBridge.dayKey]) else { return }
        Task { @MainActor in self.apply(day) }
    }

    nonisolated func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
        let context = session.receivedApplicationContext
        let day = WatchBridge.decode(WatchDay.self, from: context[WatchBridge.dayKey])
        Task { @MainActor in
            if let day { self.apply(day) }
            self.refresh()
        }
    }

    nonisolated func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        guard let day = WatchBridge.decode(WatchDay.self, from: applicationContext[WatchBridge.dayKey]) else { return }
        Task { @MainActor in self.apply(day) }
    }

    nonisolated func sessionReachabilityDidChange(_ session: WCSession) {
        guard session.isReachable else { return }
        Task { @MainActor in self.refresh() }
    }
}
