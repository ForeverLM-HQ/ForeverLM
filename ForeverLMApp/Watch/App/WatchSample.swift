#if DEBUG
import Foundation

// A sample day for screenshots and the Simulator, which has no iPhone to pair
// with: `-foreverlm-watch-sample` loads it instead of talking to the phone.
// `-foreverlm-watch-route cards|listen|board|plan` opens a screen, and
// `-foreverlm-watch-reveal` shows the first card's back. The sources are real
// public ones, as every product shot uses (never a learner's own library).

enum WatchSample {
    static var isOn: Bool { arguments.contains("-foreverlm-watch-sample") }
    static var revealsBack: Bool { arguments.contains("-foreverlm-watch-reveal") }

    static var route: WatchRoute? {
        guard let index = arguments.firstIndex(of: "-foreverlm-watch-route"), index + 1 < arguments.count else { return nil }
        switch arguments[index + 1] {
        case "cards": return .cards
        case "listen": return .listen
        case "board": return .board
        case "plan": return .plan
        default: return nil
        }
    }

    private static var arguments: [String] { ProcessInfo.processInfo.arguments }

    private static let cell = "Bioelectric signaling: reprogrammable circuits underlying embryogenesis, regeneration, and cancer"

    static func day(now: Date = Date()) -> WatchDay {
        WatchDay(
            dayKey: "sample",
            sittingKey: "cards-sample",
            cards: [
                WatchCard(
                    itemID: "sample-2",
                    prompt: "What is a resting potential?",
                    back: "The steady voltage across a cell's membrane, set by ion channels and pumps.",
                    why: [],
                    sourceTitle: "Levin · Cell, 2021",
                    isNew: false
                ),
                WatchCard(
                    itemID: "sample-1",
                    prompt: "What tells a cut planarian fragment which end should grow a head?",
                    back: "Its bioelectric pattern: the voltage across the tissue marks one end as head and the other as tail.",
                    why: ["Change the pattern and the same fragment grows two heads, with no change to its genes."],
                    sourceTitle: "Levin · Cell, 2021",
                    isNew: false
                ),
                WatchCard(
                    itemID: "sample-3",
                    prompt: "Why can a two-headed planarian stay two-headed after it is cut again?",
                    back: "The altered voltage pattern is stored and restored at each regeneration: a memory outside the genome.",
                    why: [],
                    sourceTitle: "Levin · J. Physiol., 2014",
                    isNew: true
                ),
                WatchCard(
                    itemID: "sample-4",
                    prompt: "What does a gap junction let neighbouring cells share?",
                    back: "Ions and small molecules, so cells can pool their voltage into a tissue-wide pattern.",
                    why: [],
                    sourceTitle: "Levin · Cell, 2021",
                    isNew: true
                ),
            ],
            bout: WatchBout(title: "Bioelectricity reading", endsAt: now.addingTimeInterval(18 * 60 + 24), isOnBreak: false, needsAttention: false),
            listen: [
                WatchListenItem(sourceID: "sample-cell", title: cell, subtitle: "Cell · 2021", isToday: true),
                WatchListenItem(
                    sourceID: "sample-jphys",
                    title: "Endogenous bioelectrical networks store non-genetic patterning information during development and regeneration",
                    subtitle: "The Journal of Physiology · 2014",
                    isToday: true
                ),
                WatchListenItem(sourceID: "sample-body", title: "The Body Electric", subtitle: "Robert O. Becker · Book", isToday: false),
            ],
            nowPlaying: WatchNowPlaying(sourceID: "sample-cell", title: cell, isPlaying: true, elapsed: 11 * 60 + 42, duration: 38 * 60 + 10, readAt: now),
            updatedAt: now,
            board: board(now: now),
            plan: plan(now: now)
        )
    }

    /// A Board move or a tick, made on the sample day as the phone would make it.
    static func applying(_ command: WatchCommand, to day: WatchDay) -> WatchDay {
        var day = day
        switch command {
        case .moveBoardCard(let cardID, let status):
            guard let board = day.board, let card = board.cards.first(where: { $0.cardID == cardID }) else { return day }
            let moved = WatchBoardCard(cardID: card.cardID, title: card.title, notes: card.notes, status: status,
                                       dueAt: card.dueAt, completedAt: status == .done ? Date() : nil, inList: false)
            day.board = WatchBoard(columns: board.columns.map { column in
                var cards = column.cards.filter { $0.cardID != cardID }
                if column.id == status.rawValue { cards.append(moved) }
                return WatchBoardColumn(id: column.id, title: column.title, cards: cards, more: column.more)
            })
        case .setDeliverable(_, let monday, let source, let done):
            guard let plan = day.plan else { return day }
            day.plan = WatchPlan(
                quarterID: plan.quarterID, quarterTitle: plan.quarterTitle, exists: plan.exists,
                objectives: plan.objectives, goals: plan.goals,
                weeks: plan.weeks.map { week in
                    guard week.monday == monday else { return week }
                    return WatchPlanWeek(monday: week.monday, quarterID: week.quarterID, label: week.label, heading: week.heading,
                                         deliverables: week.deliverables.map {
                                             $0.source == source ? WatchDeliverable(source: $0.source, text: $0.text, due: $0.due, isDone: done) : $0
                                         })
                }
            )
        default:
            break
        }
        return day
    }

    private static func board(now: Date) -> WatchBoard {
        func card(_ id: String, _ title: String, _ status: WatchBoardCard.Status, due: Date? = nil, notes: String? = nil) -> WatchBoardCard {
            WatchBoardCard(cardID: id, title: title, notes: notes, status: status, dueAt: due,
                           completedAt: status == .done ? now : nil, inList: false)
        }
        return WatchBoard(columns: [
            WatchBoardColumn(id: "todo", title: "To do", cards: [
                card("b1", "Read the gap junction review", .todo, due: now, notes: "Sections 2 and 3, for the bioelectricity notebook."),
                card("b2", "Draft questions for the planarian talk", .todo, due: now.addingTimeInterval(3 * 86_400)),
                card("b3", "Order the voltage dye", .todo),
            ], more: 0),
            WatchBoardColumn(id: "doing", title: "In progress", cards: [
                card("b4", "Write up the regeneration notes", .doing),
            ], more: 0),
            WatchBoardColumn(id: "done", title: "Done Today", cards: [
                card("b5", "Review today's cards", .done),
            ], more: 0),
        ])
    }

    private static func plan(now: Date) -> WatchPlan {
        var calendar = Calendar(identifier: .gregorian)
        calendar.firstWeekday = 2
        let monday = calendar.dateInterval(of: .weekOfYear, for: now)?.start ?? now
        let next = monday.addingTimeInterval(7 * 86_400)
        return WatchPlan(
            quarterID: "plan-sample",
            quarterTitle: "Q4 2026",
            exists: true,
            objectives: [
                "Bioelectricity: understand how voltage patterns steer regeneration",
                "Talk: a 20-minute talk on planarian memory",
            ],
            goals: [
                WatchPlanGoal(id: "g1", title: "Talk given at the reading group", deadline: now.addingTimeInterval(14 * 86_400), isDone: false),
            ],
            weeks: [
                WatchPlanWeek(monday: monday, quarterID: "plan-sample", label: "This week", heading: "Week of this Monday", deliverables: [
                    WatchDeliverable(source: "d1", text: "Bioelectricity: notes on the Cell review written", due: "Wed", isDone: true),
                    WatchDeliverable(source: "d2", text: "Talk: outline shared with the group", due: "Fri", isDone: false),
                ]),
                WatchPlanWeek(monday: next, quarterID: "plan-sample", label: "Next week", heading: "Week of next Monday", deliverables: []),
            ]
        )
    }

}
#endif
