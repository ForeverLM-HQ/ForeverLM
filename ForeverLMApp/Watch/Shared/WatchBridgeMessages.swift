import Foundation

// What the iPhone and the Apple Watch say to each other over WatchConnectivity.
// The watch holds no library of its own: the phone deals today's cards, says
// what can be listened to and what is playing, passes on the bout's clock, and
// shows the Board and the quarter's plan. The watch answers with grades, with
// commands for the phone's player, and with a card moved or a deliverable ticked.
//
// Compiled into the iPhone app and the watch app, so it uses plain values
// only: no model types of either side.

/// Everything the watch draws, as the phone last saw it.
struct WatchDay: Codable, Equatable, Sendable {
    /// The day the cards were dealt for (`MemoryReviewGoal.dayKey`). A new day
    /// clears what the watch remembers having answered.
    let dayKey: String
    /// The phone's card sitting key for the watch. Every grade carries it back,
    /// so an answer is written once per card whatever the transfer does.
    let sittingKey: String
    /// Today's cards, in the order they are asked.
    let cards: [WatchCard]
    let bout: WatchBout?
    /// Narrated sources the phone can play at once, today's first.
    let listen: [WatchListenItem]
    let nowPlaying: WatchNowPlaying?
    let updatedAt: Date
    var reviewStart: WatchReviewStart? = nil
    /// The personal Board; nil while the phone cannot read it (no iCloud sync yet).
    var board: WatchBoard? = nil
    /// The quarter's plan and the week's deliverables; nil while the phone cannot read them.
    var plan: WatchPlan? = nil
    /// Why the plan could not be read, when it could not.
    var planError: String? = nil

    static let empty = WatchDay(dayKey: "", sittingKey: "", cards: [], bout: nil, listen: [], nowPlaying: nil, updatedAt: .distantPast)
}

/// One card, as the watch shows it: the wording asked, then the back.
struct WatchCard: Codable, Equatable, Identifiable, Sendable {
    let itemID: String
    /// The wording asked: what the grade is recorded against.
    let prompt: String
    let back: String
    let why: [String]
    let sourceTitle: String?
    let isNew: Bool
    var frontPictures: [WatchCardPicture]? = nil
    var backPictures: [WatchCardPicture]? = nil

    var id: String { itemID }
}

struct WatchReviewStart: Codable, Equatable, Sendable {
    let id: UUID
    let dayKey: String
    let notebookID: String?
}

struct WatchCardPicture: Codable, Hashable, Sendable {
    let target: String
    let alt: String
    // Normalized rectangles in top-left image coordinates.
    let masks: [[Double]]
}

struct WatchPictureRequest: Codable, Sendable {
    let itemID: String
    let target: String
}

/// The learning bout's clock, as the phone's widget draws it.
struct WatchBout: Codable, Equatable, Sendable {
    let title: String
    /// When the clock runs out: the bout's own timer while learning, the
    /// break's while resting. Nil while the bout waits on its write-up.
    let endsAt: Date?
    let isOnBreak: Bool
    /// A write-up is owed, or a break was earned and not taken.
    let needsAttention: Bool
}

/// A source the phone has narration for.
struct WatchListenItem: Codable, Equatable, Identifiable, Sendable {
    let sourceID: String
    let title: String
    let subtitle: String?
    /// Placed on today's Schedule and not finished.
    let isToday: Bool

    var id: String { sourceID }
}

/// What the phone is playing.
struct WatchNowPlaying: Codable, Equatable, Sendable {
    let sourceID: String
    let title: String
    let isPlaying: Bool
    let elapsed: TimeInterval
    let duration: TimeInterval
    /// When `elapsed` was read, so the watch can run the clock on by itself.
    let readAt: Date
}

// MARK: The Board

/// The personal Board (`NotebookTaskBoard`), column by column as the iPhone
/// draws it: To do, In progress, the learner's own lists, then Done. Done holds
/// only what was finished today, so the wrist sees the day's progress.
struct WatchBoard: Codable, Equatable, Sendable {
    let columns: [WatchBoardColumn]

    var cards: [WatchBoardCard] { columns.flatMap(\.cards) }

    /// The day's cards, as the Board's Today lens picks them: under way, due
    /// today or overdue, and done today.
    func today(now: Date = Date(), calendar: Calendar = .current) -> [WatchBoardCard] {
        let startOfDay = calendar.startOfDay(for: now)
        guard let tomorrow = calendar.date(byAdding: .day, value: 1, to: startOfDay) else { return [] }
        return cards.filter { card in
            switch card.status {
            case .done: return (card.completedAt ?? .distantPast) >= startOfDay
            case .doing: return true
            case .todo: return card.dueAt.map { $0 < tomorrow } ?? false
            }
        }
    }
}

struct WatchBoardColumn: Codable, Equatable, Identifiable, Sendable {
    /// The status's name (`todo`, `doing`, `done`) or the list's id.
    let id: String
    let title: String
    let cards: [WatchBoardCard]
    /// Cards the column holds beyond those sent.
    let more: Int
}

struct WatchBoardCard: Codable, Equatable, Identifiable, Sendable {
    enum Status: String, Codable, Sendable { case todo, doing, done }

    let cardID: String
    /// Plain words: links read as their titles.
    let title: String
    let notes: String?
    let status: Status
    let dueAt: Date?
    let completedAt: Date?
    /// In one of the learner's lists, which sit just before Done.
    let inList: Bool

    var id: String { cardID }

    func isOverdue(now: Date = Date()) -> Bool {
        status != .done && (dueAt.map { $0 < now } ?? false)
    }
}

// MARK: The plan

/// The quarter's plan Page (`PlanQuarter`) as the wrist reads it: the
/// quarter's objectives and goals, and what this week and the next are to
/// deliver (`PlanWeekDeliverables`, the task lines under the Page's Weeks).
struct WatchPlan: Codable, Equatable, Sendable {
    /// `plan-2026-q4`.
    let quarterID: String
    /// "Q4 2026".
    let quarterTitle: String
    /// The quarter's plan Page has been made.
    let exists: Bool
    let objectives: [String]
    let goals: [WatchPlanGoal]
    /// The week to look at first, then the other: this week, or next week once
    /// the weekend has come.
    let weeks: [WatchPlanWeek]
}

struct WatchPlanGoal: Codable, Equatable, Identifiable, Sendable {
    let id: String
    let title: String
    let deadline: Date
    let isDone: Bool
}

struct WatchPlanWeek: Codable, Equatable, Identifiable, Sendable {
    /// The week's Monday, as the plan's weeks are read (`PlanQuarterWeeks.weekCalendar`).
    let monday: Date
    /// The quarter whose Page holds the week, which its Thursday decides.
    let quarterID: String
    /// "This week" or "Next week".
    let label: String
    /// "Week of December 7".
    let heading: String
    let deliverables: [WatchDeliverable]

    var id: Date { monday }
}

struct WatchDeliverable: Codable, Equatable, Identifiable, Sendable {
    /// The line's own text after its task box, which is how a tick finds it.
    let source: String
    /// Plain words.
    let text: String
    /// "Thu", when the line names a day.
    let due: String?
    let isDone: Bool

    var id: String { source }
}

/// Forgot or Remembered on the watch. Sent with `transferUserInfo`, which the
/// system keeps until the phone takes it, so a card answered with the phone
/// out of reach is still written.
struct WatchGrade: Codable, Equatable, Sendable {
    let itemID: String
    let prompt: String
    let remembered: Bool
    let sittingKey: String
    let answeredAt: Date
}

/// What the watch asks the phone to do now. Sent with `sendMessage`, which
/// needs the phone in reach; the reply is the fresh `WatchDay`.
enum WatchCommand: Codable, Equatable, Sendable {
    case refresh
    case play(sourceID: String, title: String)
    case pause
    case resume
    case stop
    case endBreak
    /// Move a Board card to a status: a card in a list leaves it.
    case moveBoardCard(cardID: String, status: WatchBoardCard.Status)
    /// Tick or untick a week's deliverable in the quarter's plan Page.
    case setDeliverable(quarterID: String, monday: Date, source: String, done: Bool)
}

enum WatchBridge {
    static let dayKey = "day"
    static let gradeKey = "grade"
    static let commandKey = "command"
    static let pictureKey = "picture"
    static let finishedReviewKey = "finishedReview"
    /// In a command's reply: why the phone could not do it.
    static let errorKey = "error"

    static func encode<T: Encodable>(_ value: T) -> Data? {
        try? PropertyListEncoder().encode(value)
    }

    static func decode<T: Decodable>(_ type: T.Type, from value: Any?) -> T? {
        guard let data = value as? Data else { return nil }
        return try? PropertyListDecoder().decode(type, from: data)
    }
}
