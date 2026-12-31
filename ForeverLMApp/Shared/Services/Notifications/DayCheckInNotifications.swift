import Foundation
import OSLog
import UserNotifications

/// "Did “Draft the methods” get done?", when a block the learner planned ends (`DayTrack`): once a
/// block, with Done, and Move for one that can go to a later hour. It is a banner whether or not
/// ForeverLM is in front, and the same question waits in the bell until it is answered. A click on
/// the banner only brings ForeverLM forward; nothing opens by itself.
@MainActor
final class DayCheckInNotifications {
    static let shared = DayCheckInNotifications()

    static let identifierPrefix = "com.foreverlm.dayCheckIn."
    static let doneActionIdentifier = "com.foreverlm.dayCheckIn.done"
    static let moveActionIdentifier = "com.foreverlm.dayCheckIn.move"
    private static let categoryIdentifier = "com.foreverlm.dayCheckIn"

    private let logger = Logger(subsystem: "ForeverLM", category: "DayTrack")

    private init() {}

    /// Asks about the block `key` names. `move` is where Move would put it, nil when it can't be moved.
    func ask(key: String, title: String, detail: String, move: String?) async {
        guard await allowed() else {
            logger.info("Notifications are refused on this Mac; only the bell asks about the block")
            return
        }
        // The Move button names its hour, so each hour is a category of its own.
        let category = Self.categoryIdentifier + "." + (move ?? "")
        await register(category, move: move)
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = detail
        content.sound = .default
        content.categoryIdentifier = category
        do {
            try await UNUserNotificationCenter.current().add(
                UNNotificationRequest(identifier: Self.identifierPrefix + key, content: content, trigger: nil)
            )
        } catch {
            logger.error("Could not ask about a block: \(error.localizedDescription)")
        }
    }

    /// Answered in the app: the banner has nothing more to ask.
    func withdraw(key: String) {
        UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: [Self.identifierPrefix + key])
    }

    private func register(_ identifier: String, move: String?) async {
        var actions = [UNNotificationAction(identifier: Self.doneActionIdentifier, title: "Done", options: [])]
        if let move { actions.append(UNNotificationAction(identifier: Self.moveActionIdentifier, title: move, options: [])) }
        let category = UNNotificationCategory(identifier: identifier, actions: actions, intentIdentifiers: [], options: [])
        let center = UNUserNotificationCenter.current()
        // One check-in at a time: the hour of the one before is dropped.
        var all = await center.notificationCategories().filter { !$0.identifier.hasPrefix(Self.categoryIdentifier) }
        all.insert(category)
        center.setNotificationCategories(all)
    }

    private func allowed() async -> Bool {
        let center = UNUserNotificationCenter.current()
        switch await center.notificationSettings().authorizationStatus {
        case .authorized, .provisional: return true
        case .notDetermined: return (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false
        default: return false
        }
    }
}
