import Foundation

/// The arithmetic behind a Notebook's task board, kept apart from the view so
/// it can be tested without one: how tasks group by status, which of them are
/// the signed-in member's, what "overdue" means at a given moment, and the
/// dates the due-date shortcuts stand for.
enum NotebookTaskBoard {
    /// A column of the board: one of the three statuses, or one of the
    /// Notebook's own lists.
    enum Column: Hashable {
        case status(NotebookTaskStatus)
        case list(String)

        /// Its key in the Notebook's `boardLists` map, which is also what a
        /// dragged column header carries: a list's own id, or a built-in
        /// column's status (`todo`, `doing`, `done`).
        var id: String {
            switch self {
            case .status(let status): return status.rawValue
            case .list(let listID): return listID
            }
        }

        init(id: String) {
            self = NotebookTaskStatus(rawValue: id).map(Column.status) ?? .list(id)
        }
    }

    /// A built-in column's new place, or a list's: the `boardLists` key it is
    /// saved under and the order key it takes.
    struct ColumnPlace: Equatable, Sendable {
        let id: String
        let orderKey: String
    }

    struct Section: Equatable {
        let column: Column
        /// The Notebook's list this column draws, when it draws one.
        var list: NotebookTaskList?
        let tasks: [NotebookTaskRecord]

        init(column: Column, list: NotebookTaskList? = nil, tasks: [NotebookTaskRecord]) {
            self.column = column
            self.list = list
            self.tasks = tasks
        }

        /// The status its cards hold: a list's cards are open (To do).
        var status: NotebookTaskStatus {
            if case .status(let status) = column { return status }
            return .todo
        }

        var title: String { list?.title ?? status.title }
    }

    /// The column a card is drawn in: its list while it is open and the list
    /// is still there, else its status's.
    static func column(of task: NotebookTaskRecord, listIDs: Set<String>) -> Column {
        if task.status != .done, let listID = task.listID, listIDs.contains(listID) { return .list(listID) }
        return .status(task.status)
    }

    /// The board's columns in the order the learner put them (product owner,
    /// 2026-12-03: reorder the Board's columns by dragging). Until a column
    /// has been dragged it is To do, In progress, the Notebook's lists in
    /// their order, then Done. A drag gives the three built-in columns places
    /// of their own in `boardLists` (`NotebookTaskList.isColumnPlace`), and
    /// from then on every column sorts by its key. The places count only when
    /// all three are there: a drag always writes the three together.
    static func columnOrder(lists: [NotebookTaskList]) -> [Column] {
        let byKey: (NotebookTaskList, NotebookTaskList) -> Bool = { ($0.orderKey, $0.id) < ($1.orderKey, $1.id) }
        let own = lists.filter { !$0.isColumnPlace }.sorted(by: byKey)
        let places = lists.filter(\.isColumnPlace)
        guard Set(places.map(\.id)) == Set(NotebookTaskStatus.allCases.map(\.rawValue)) else {
            return [.status(.todo), .status(.doing)] + own.map { .list($0.id) } + [.status(.done)]
        }
        return (own + places).sorted(by: byKey).map { Column(id: $0.id) }
    }

    /// The places that change when `column` is dragged in front of `target`
    /// (nil: to the end of the row). Usually only the dragged column takes a
    /// key, one between its new neighbours. The first drag, or neighbours
    /// that share a key (two lists added at once on two devices), give every
    /// column a fresh key in the new order, the built-in ones included, so
    /// the order is saved whole. A drop where the column already is changes
    /// nothing.
    static func placesAfterMoving(_ column: Column, before target: Column?, lists: [NotebookTaskList]) throws -> [ColumnPlace] {
        let order = columnOrder(lists: lists)
        guard let from = order.firstIndex(of: column), column != target else { return [] }
        var others = order
        others.remove(at: from)
        let to = target.flatMap { others.firstIndex(of: $0) } ?? others.count
        guard to != from else { return [] }

        let keys = Dictionary(lists.map { ($0.id, $0.orderKey) }, uniquingKeysWith: { first, _ in first })
        let placed = NotebookTaskStatus.allCases.allSatisfy { keys[$0.rawValue] != nil }
        let before = to > 0 ? keys[others[to - 1].id] : nil
        let after = to < others.count ? keys[others[to].id] : nil
        let bracketed = (to == 0 || before != nil) && (to == others.count || after != nil)
            && (before.flatMap { b in after.map { b < $0 } } ?? true)
        if placed, bracketed {
            return [ColumnPlace(id: column.id, orderKey: try FractionalIndex.key(between: before, and: after))]
        }
        var ordered = others
        ordered.insert(column, at: to)
        let fresh = try FractionalIndex.keys(between: nil, and: nil, count: ordered.count)
        return zip(ordered, fresh).compactMap { column, key in
            keys[column.id] == key ? nil : ColumnPlace(id: column.id, orderKey: key)
        }
    }

    /// One section per column in board order (`columnOrder`). Each is sorted by
    /// `sortOrder` with creation time breaking ties so two tasks added in a
    /// row keep the order they were typed in. Empty sections are kept: the
    /// board decides whether to draw them.
    static func sections(_ tasks: [NotebookTaskRecord], lists: [NotebookTaskList] = []) -> [Section] {
        let ordered = lists.filter { !$0.isColumnPlace }
        let listIDs = Set(ordered.map(\.id))
        func members(_ column: Column) -> [NotebookTaskRecord] {
            tasks
                .filter { self.column(of: $0, listIDs: listIDs) == column }
                .sorted {
                    if $0.sortOrder != $1.sortOrder { return $0.sortOrder < $1.sortOrder }
                    return $0.createdAt < $1.createdAt
                }
        }
        let byID = Dictionary(ordered.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return columnOrder(lists: lists).map { column in
            if case .list(let listID) = column {
                return Section(column: column, list: byID[listID], tasks: members(column))
            }
            return Section(column: column, tasks: members(column))
        }
    }

    /// The "Mine" filter. With no signed-in member to compare against (My
    /// Library, or a team whose roster has not arrived) nothing is mine, so
    /// the filter empties the board rather than quietly showing everything.
    static func filtered(
        _ tasks: [NotebookTaskRecord],
        mineOnly: Bool,
        currentUserRecordName: String?
    ) -> [NotebookTaskRecord] {
        guard mineOnly else { return tasks }
        guard let currentUserRecordName else { return [] }
        return tasks.filter { $0.assigneeRecordName == currentUserRecordName }
    }

    /// Overdue means a due date in the past on a task that is not done.
    /// `NotebookTaskRecord.isOverdue` reads the clock; this takes it as an
    /// argument so a test can stand at a chosen moment.
    static func isOverdue(_ task: NotebookTaskRecord, now: Date) -> Bool {
        guard task.status != .done, let dueAt = task.dueAt else { return false }
        return dueAt < now
    }

    /// The status a click on the row's status control moves to. Done wraps
    /// back to To do so a task ticked by mistake can be reopened with one more
    /// click instead of a menu trip.
    /// The status the circle moves a card to: a card in one of the lists,
    /// which sit just before Done, is done next.
    static func next(for task: NotebookTaskRecord, inList: Bool) -> NotebookTaskStatus {
        inList ? .done : next(after: task.status)
    }

    static func next(after status: NotebookTaskStatus) -> NotebookTaskStatus {
        switch status {
        case .todo: return .doing
        case .doing: return .done
        case .done: return .todo
        }
    }

    /// A copy of the task in the new status. Moving into Done stamps the
    /// completion time; moving out of it clears the stamp so a reopened task
    /// does not claim to have finished before it did.
    static func changing(_ task: NotebookTaskRecord, to status: NotebookTaskStatus, now: Date = Date()) -> NotebookTaskRecord {
        var changed = task
        changed.status = status
        changed.completedAt = status == .done ? (task.completedAt ?? now) : nil
        changed.listID = nil
        changed.updatedAt = now
        return changed
    }

    /// A copy of the task in `column`: a status column as `changing` makes
    /// it, a list as an open card in that list.
    static func placing(_ task: NotebookTaskRecord, in column: Column, now: Date = Date()) -> NotebookTaskRecord {
        switch column {
        case .status(let status):
            return changing(task, to: status, now: now)
        case .list(let listID):
            var changed = changing(task, to: .todo, now: now)
            changed.listID = listID
            return changed
        }
    }

    /// A new task lands at the bottom of its board.
    static func nextSortOrder(after tasks: [NotebookTaskRecord]) -> Double {
        (tasks.map(\.sortOrder).max() ?? 0) + 1
    }

    /// Where a card dropped into a column lands, as the tasks that change.
    /// `targetID` is the card it was dropped on and goes in front of it; nil
    /// puts it at the bottom of the column. A drop between two cards takes the
    /// midpoint of their `sortOrder`, so one card is saved; a column whose
    /// neighbours tie (or a drop that is already where the card is) is
    /// renumbered, or left alone, instead of guessing an order.
    static func moving(
        _ task: NotebookTaskRecord,
        to status: NotebookTaskStatus,
        before targetID: String?,
        among tasks: [NotebookTaskRecord],
        now: Date = Date()
    ) -> [NotebookTaskRecord] {
        moving(task, into: .status(status), before: targetID, among: tasks, lists: [], now: now)
    }

    static func moving(
        _ task: NotebookTaskRecord,
        into target: Column,
        before targetID: String?,
        among tasks: [NotebookTaskRecord],
        lists: [NotebookTaskList],
        now: Date = Date()
    ) -> [NotebookTaskRecord] {
        guard targetID != task.id else { return [] }
        let listIDs = Set(lists.map(\.id))
        let full = sections(tasks, lists: lists).first { $0.column == target }?.tasks ?? []
        let column = full.filter { $0.id != task.id }
        let insertIndex = targetID.flatMap { id in column.firstIndex { $0.id == id } } ?? column.count
        if Self.column(of: task, listIDs: listIDs) == target, full.firstIndex(where: { $0.id == task.id }) == insertIndex { return [] }

        var moved = placing(task, in: target, now: now)
        let previous = insertIndex > 0 ? column[insertIndex - 1].sortOrder : nil
        let next = insertIndex < column.count ? column[insertIndex].sortOrder : nil
        switch (previous, next) {
        case (nil, nil):
            moved.sortOrder = nextSortOrder(after: [])
            return [moved]
        case (let previous?, nil):
            moved.sortOrder = previous + 1
            return [moved]
        case (nil, let next?):
            moved.sortOrder = next - 1
            return [moved]
        case (let previous?, let next?) where previous < next:
            moved.sortOrder = (previous + next) / 2
            return [moved]
        default:
            var ordered = column
            ordered.insert(moved, at: insertIndex)
            var changed: [NotebookTaskRecord] = []
            for (index, card) in ordered.enumerated() {
                var renumbered = card
                renumbered.sortOrder = Double(index + 1)
                if card.id == moved.id || renumbered.sortOrder != card.sortOrder {
                    if card.id != moved.id { renumbered.updatedAt = now }
                    changed.append(renumbered)
                }
            }
            return changed
        }
    }

    /// Which cards the board draws.
    enum Lens: CaseIterable {
        case all
        /// The day's plan: what is already under way, what is due today or
        /// overdue, and what was finished today.
        case today

        var title: String {
            switch self {
            case .all: return "All"
            case .today: return "Today"
            }
        }
    }

    /// The cards a lens shows. Today keeps an open card that is in progress or
    /// due by the end of today (a past due date is still today's work), and a
    /// done card finished today, so the day's column of Done reads as progress.
    static func lensed(
        _ tasks: [NotebookTaskRecord],
        _ lens: Lens,
        now: Date,
        calendar: Calendar = .current
    ) -> [NotebookTaskRecord] {
        guard lens == .today else { return tasks }
        let startOfDay = calendar.startOfDay(for: now)
        guard let startOfTomorrow = calendar.date(byAdding: .day, value: 1, to: startOfDay) else { return tasks }
        return tasks.filter { task in
            switch task.status {
            case .done:
                guard let completedAt = task.completedAt else { return false }
                return completedAt >= startOfDay && completedAt < startOfTomorrow
            case .doing:
                return true
            case .todo:
                guard let dueAt = task.dueAt else { return false }
                return dueAt < startOfTomorrow
            }
        }
    }

    /// The cards whose title or notes hold every word of the search.
    static func matching(_ tasks: [NotebookTaskRecord], query: String) -> [NotebookTaskRecord] {
        let words = query.lowercased().split(whereSeparator: \.isWhitespace)
        guard !words.isEmpty else { return tasks }
        return tasks.filter { task in
            let text = (task.title + " " + task.notes).lowercased()
            return words.allSatisfy { text.contains($0) }
        }
    }

    /// What a task is about: one of the Notebook's sources or one of its Docs.
    /// A task points at one thing at most; the record keeps two columns so a
    /// source id and a Doc id never have to share a namespace.
    enum Link: Equatable {
        case source(String)
        case doc(String)
    }

    /// The task's link, reading the source first where a record somehow
    /// carries both.
    static func link(of task: NotebookTaskRecord) -> Link? {
        if let sourceID = task.sourceID { return .source(sourceID) }
        if let artifactID = task.artifactID { return .doc(artifactID) }
        return nil
    }

    /// A copy of the task pointing at `link`, or at nothing. Setting one side
    /// clears the other, so a task moved from a source to a Doc does not keep
    /// quietly pointing at the source too.
    static func linking(_ task: NotebookTaskRecord, to link: Link?, now: Date = Date()) -> NotebookTaskRecord {
        var changed = task
        switch link {
        case .source(let id):
            changed.sourceID = id
            changed.artifactID = nil
        case .doc(let id):
            changed.sourceID = nil
            changed.artifactID = id
        case nil:
            changed.sourceID = nil
            changed.artifactID = nil
        }
        changed.updatedAt = now
        return changed
    }

    enum DuePreset: CaseIterable {
        case today
        case tomorrow
        case nextWeek

        var title: String {
            switch self {
            case .today: return "Today"
            case .tomorrow: return "Tomorrow"
            case .nextWeek: return "Next week"
            }
        }
    }

    /// The moment a preset stands for: the last minute of that day, so a task
    /// due "Today" is not overdue the instant it is set.
    static func dueDate(for preset: DuePreset, now: Date, calendar: Calendar = .current) -> Date? {
        let offsetDays: Int
        switch preset {
        case .today: offsetDays = 0
        case .tomorrow: offsetDays = 1
        case .nextWeek: offsetDays = 7
        }
        guard let day = calendar.date(byAdding: .day, value: offsetDays, to: calendar.startOfDay(for: now)),
              let nextDay = calendar.date(byAdding: .day, value: 1, to: day) else { return nil }
        return nextDay.addingTimeInterval(-60)
    }
}

// MARK: - A card's links

/// One thing a Board card's work spans (product owner, 2026-11-28: link a card to "one or more chats
/// … different pages, chats, etc", as a Jira issue lists its links): a chat, a Page or a source, one
/// row of `notebook_task_links` and one element of the Task record's `links`, keyed by the target's
/// ItemRef.
struct NotebookTaskLink: Identifiable, Equatable, Hashable, Sendable {
    enum Target: Hashable, Sendable {
        case chat(String)
        case page(String)
        case source(String)

        /// The ItemRef the row and the record key it by: `cht:`, `art:` or `src:` and the id.
        var ref: String {
            switch self {
            case .chat(let id): return "cht:" + id
            case .page(let id): return "art:" + id
            case .source(let id): return "src:" + id
            }
        }

        /// The target an ItemRef names; nil for a kind a card does not link.
        init?(ref: String) {
            guard let colon = ref.firstIndex(of: ":") else { return nil }
            let id = String(ref[ref.index(after: colon)...])
            guard !id.isEmpty else { return nil }
            switch ref[..<colon] {
            case "cht": self = .chat(id)
            case "art": self = .page(id)
            case "src": self = .source(id)
            default: return nil
            }
        }
    }

    let taskID: String
    let target: Target
    let addedAt: Date

    var id: String { taskID + "|" + target.ref }
}

extension NotebookTaskBoard {
    /// Everything a card points at, in the order the card shows it: the chat it was taken into, what it
    /// is about, then the links added to it, oldest first. One entry per target, so a chat that is both
    /// the card's own and an added link shows once.
    static func linkedTargets(of task: NotebookTaskRecord, links: [NotebookTaskLink]) -> [NotebookTaskLink.Target] {
        var targets: [NotebookTaskLink.Target] = []
        if let chatID = task.chatID { targets.append(.chat(chatID)) }
        switch link(of: task) {
        case .source(let id)?: targets.append(.source(id))
        case .doc(let id)?: targets.append(.page(id))
        case nil: break
        }
        for link in links.filter({ $0.taskID == task.id }).sorted(by: { ($0.addedAt, $0.target.ref) < ($1.addedAt, $1.target.ref) }) {
            targets.append(link.target)
        }
        var seen = Set<NotebookTaskLink.Target>()
        return targets.filter { seen.insert($0).inserted }
    }

    /// Whether a target is the card's own chat or what it is about, held on the card's row rather than as
    /// one of its added links: removing it clears that field.
    static func isHeldOnCard(_ target: NotebookTaskLink.Target, task: NotebookTaskRecord) -> Bool {
        switch target {
        case .chat(let id): return task.chatID == id
        case .source(let id): return task.sourceID == id
        case .page(let id): return task.sourceID == nil && task.artifactID == id
        }
    }
}

extension NotebookTaskList {
    /// Whether this `boardLists` entry is a built-in column's place rather
    /// than a list: its key is a status (`todo`, `doing`, `done`) and it has
    /// no title (`NotebookTaskBoard.columnOrder`). A list's id is never one.
    var isColumnPlace: Bool { NotebookTaskStatus(rawValue: id) != nil }
}
