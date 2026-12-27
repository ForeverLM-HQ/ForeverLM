import Foundation

enum NotebookTaskStatus: String, Codable, CaseIterable, Sendable, Equatable {
    case todo
    case doing
    case done

    var title: String {
        switch self {
        case .todo: return "To do"
        case .doing: return "In progress"
        case .done: return "Done"
        }
    }

    var symbolName: String {
        switch self {
        case .todo: return "circle"
        case .doing: return "circle.lefthalf.filled"
        case .done: return "checkmark.circle.fill"
        }
    }
}

/// A list a learner added to a Notebook's task Board, beside To do, In
/// progress and Done (product owner, 2026-11-14: make a new list as well). It
/// is an open list: its cards are not done, and the Board draws it between In
/// progress and Done, in `orderKey` order. The lists travel on the Notebook's
/// record (`boardLists`), so every member of a team sees the same columns.
struct NotebookTaskList: Identifiable, Codable, Equatable, Sendable {
    let id: String
    let notebookID: String
    var title: String
    /// Fractional key (`FractionalIndex`): the lists' order on the Board.
    var orderKey: String
    let createdAt: Date

    init(
        id: String = "bl_" + UUID().uuidString.lowercased(),
        notebookID: String,
        title: String,
        orderKey: String,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.notebookID = notebookID
        self.title = title
        self.orderKey = orderKey
        self.createdAt = createdAt
    }
}

/// One unit of work inside a Notebook. Tasks exist on every Notebook; in a team
/// Notebook they can be assigned to a member, and they travel in the Notebook's
/// zone so every member sees the same board.
struct NotebookTaskRecord: Identifiable, Codable, Equatable, Sendable {
    let id: String
    let notebookID: String
    var teamID: String?
    var title: String
    var notes: String
    var status: NotebookTaskStatus
    /// The assignee's CloudKit user record name, matching `TeamMemberRecord`.
    var assigneeRecordName: String?
    /// Kept beside the record name so a task still reads well after a member
    /// left and dropped out of the roster.
    var assigneeDisplayName: String?
    var dueAt: Date?
    /// A source or Doc the task is about, when it is about one.
    var sourceID: String?
    var artifactID: String?
    var sortOrder: Double
    var createdByRecordName: String?
    var createdByDisplayName: String?
    let createdAt: Date
    var updatedAt: Date
    var completedAt: Date?
    /// One of the Notebook's own Board lists (`NotebookTaskList`), when the
    /// card sits in one: an open card, drawn in that list instead of its
    /// status's column. A list the Notebook no longer holds reads as none.
    var listID: String?
    /// The chat this card was taken into (product owner, 2026-11-18: launch a
    /// chat from a Board card and keep the link), by its review session id.
    /// A chat that is not in this library reads as none.
    var chatID: String?

    init(
        id: String = UUID().uuidString.lowercased(),
        notebookID: String,
        teamID: String? = nil,
        title: String,
        notes: String = "",
        status: NotebookTaskStatus = .todo,
        assigneeRecordName: String? = nil,
        assigneeDisplayName: String? = nil,
        dueAt: Date? = nil,
        sourceID: String? = nil,
        artifactID: String? = nil,
        sortOrder: Double = 0,
        createdByRecordName: String? = nil,
        createdByDisplayName: String? = nil,
        createdAt: Date = Date(),
        updatedAt: Date = Date(),
        completedAt: Date? = nil,
        listID: String? = nil,
        chatID: String? = nil
    ) {
        self.id = id
        self.notebookID = notebookID
        self.teamID = teamID
        self.title = title
        self.notes = notes
        self.status = status
        self.assigneeRecordName = assigneeRecordName
        self.assigneeDisplayName = assigneeDisplayName
        self.dueAt = dueAt
        self.sourceID = sourceID
        self.artifactID = artifactID
        self.sortOrder = sortOrder
        self.createdByRecordName = createdByRecordName
        self.createdByDisplayName = createdByDisplayName
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.completedAt = completedAt
        self.listID = listID
        self.chatID = chatID
    }

    var isOverdue: Bool { NotebookTaskBoard.isOverdue(self, now: Date()) }
}


/// The arithmetic behind a Notebook's task board, kept apart from the view so
/// it can be tested without one: how tasks group by status, which of them are
/// the signed-in member's, what "overdue" means at a given moment, and the
/// dates the due-date shortcuts stand for.
enum NotebookTaskBoard {
    static let notebookID = "proj_" + "personal:board:v1".sha256Hex
    static let notebookTitle = "Board"

    /// A column of the board: one of the three statuses, or one of the
    /// Notebook's own lists.
    enum Column: Hashable {
        case status(NotebookTaskStatus)
        case list(String)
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

    /// One section per column in board order: To do, In progress, the
    /// Notebook's lists in their order, then Done. Each is sorted by
    /// `sortOrder` with creation time breaking ties so two tasks added in a
    /// row keep the order they were typed in. Empty sections are kept: the
    /// board decides whether to draw them.
    static func sections(_ tasks: [NotebookTaskRecord], lists: [NotebookTaskList] = []) -> [Section] {
        let ordered = lists.sorted { ($0.orderKey, $0.id) < ($1.orderKey, $1.id) }
        let listIDs = Set(ordered.map(\.id))
        func members(_ column: Column) -> [NotebookTaskRecord] {
            tasks
                .filter { self.column(of: $0, listIDs: listIDs) == column }
                .sorted {
                    if $0.sortOrder != $1.sortOrder { return $0.sortOrder < $1.sortOrder }
                    return $0.createdAt < $1.createdAt
                }
        }
        var sections = [NotebookTaskStatus.todo, .doing].map { Section(column: .status($0), tasks: members(.status($0))) }
        sections += ordered.map { Section(column: .list($0.id), list: $0, tasks: members(.list($0.id))) }
        sections.append(Section(column: .status(.done), tasks: members(.status(.done))))
        return sections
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
    /// argument so a test can stand at a chosen moment. A conference's date is
    /// when it starts, so one that has passed is over, not overdue.
    static func isOverdue(_ task: NotebookTaskRecord, now: Date) -> Bool {
        guard task.status != .done, task.listID != conferencesListID, let dueAt = task.dueAt else { return false }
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
        /// The people to get in touch with: the Reach Out list alone, the
        /// soonest first.
        case reachOut
        /// What the learner wants to read: the Want to Read list alone, in the
        /// order they keep it.
        case wantToRead
        /// The conferences coming up: the Conferences list alone, the next first.
        case conferences
        /// The professors to talk to: the Professors list alone, ordered as
        /// Reach Out is.
        case professors

        /// The one list this lens shows, when it shows one alone.
        var standingList: StandingList? {
            switch self {
            case .all, .today: return nil
            case .reachOut: return .reachOut
            case .wantToRead: return .wantToRead
            case .conferences: return .conferences
            case .professors: return .professors
            }
        }

        var title: String {
            switch self {
            case .all: return "All"
            case .today: return "Today"
            case .reachOut: return StandingList.reachOut.title
            case .wantToRead: return StandingList.wantToRead.title
            case .conferences: return StandingList.conferences.title
            case .professors: return StandingList.professors.title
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
        switch lens {
        case .all: return tasks
        case .reachOut: return tasks.filter(isReachOut)
        case .wantToRead: return tasks.filter(isWantToRead)
        case .conferences: return tasks.filter { $0.listID == conferencesListID && $0.status != .done }
        case .professors: return tasks.filter { $0.listID == professorsListID && $0.status != .done }
        case .today: break
        }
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
                // A conference is today's on the day it starts, not ever after.
                if task.listID == conferencesListID, dueAt < startOfDay { return false }
                return dueAt < startOfTomorrow
            }
        }
    }

    /// The columns a lens draws: every column, or under a standing list's lens
    /// that one list alone. Reach Out and Professors are ordered by who is due
    /// first (`reachOutOrder`) and Conferences by which comes next
    /// (`conferenceOrder`); Want to Read keeps the learner's own order.
    static func sections(
        _ tasks: [NotebookTaskRecord],
        lists: [NotebookTaskList],
        lens: Lens,
        now: Date = Date()
    ) -> [Section] {
        let all = sections(tasks, lists: lists)
        guard let standing = lens.standingList else { return all }
        return all
            .filter { $0.column == .list(standing.rawValue) }
            .map { section in
                let ordered: [NotebookTaskRecord]
                switch standing {
                case .reachOut, .professors: ordered = reachOutOrder(section.tasks)
                case .conferences: ordered = conferenceOrder(section.tasks, now: now)
                case .wantToRead: ordered = section.tasks
                }
                return Section(column: section.column, list: section.list, tasks: ordered)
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

// MARK: - Standing lists

/// The Board lists ForeverLM knows by name, each with a scope of its own
/// beside All and Today. Each is an ordinary Board list with a fixed id, made
/// on first use like the Board's Notebook, so it needs no table or sync work
/// of its own and a second device's creation is the same list.
extension NotebookTaskBoard {
    enum StandingList: String, CaseIterable, Sendable {
        case reachOut = "bl_reach_out"
        case wantToRead = "bl_want_to_read"
        case conferences = "bl_conferences"
        case professors = "bl_professors"

        /// The name it is made with; the learner can rename the list.
        var title: String {
            switch self {
            case .reachOut: return "Reach Out"
            case .wantToRead: return "Want to Read"
            case .conferences: return "Conferences"
            case .professors: return "Professors"
            }
        }

        /// Whether its lens orders the cards by date, so that a card dropped
        /// between two others has no place to keep.
        var isOrderedByDate: Bool { self != .wantToRead }

        /// Whether its cards say where they are (`NotebookTaskBoard.place`).
        var hasPlaces: Bool { self == .conferences || self == .professors }
    }
}

// MARK: - Want to Read

/// The Board's list of what the learner wants to read (product owner,
/// 2026-12-23: "a want to read list"). A card is a book, paper or article: its
/// title, and why in the notes. It need not be in the library, which is what
/// sets this list apart from Home's To read; one that is carries the source,
/// so its chip opens the Reader. Done takes a title off the list.
extension NotebookTaskBoard {
    static let wantToReadListID = StandingList.wantToRead.rawValue

    /// A title still on the Want to Read list.
    static func isWantToRead(_ task: NotebookTaskRecord) -> Bool {
        task.listID == wantToReadListID && task.status != .done
    }

    /// Something in the library to put on the list. A book is one title over
    /// all of its chapters: the card opens `sourceID`, and a card on any of
    /// `memberIDs` is already this title.
    struct ReadingCandidate: Equatable, Sendable {
        let title: String
        let sourceID: String
        let memberIDs: Set<String>

        init(title: String, sourceID: String, memberIDs: Set<String> = []) {
            self.title = title
            self.sourceID = sourceID
            self.memberIDs = memberIDs.union([sourceID])
        }
    }

    /// The new cards that put `candidates` at the foot of the list, in order,
    /// leaving out what the list already holds.
    static func wantToReadCards(
        for candidates: [ReadingCandidate],
        among tasks: [NotebookTaskRecord],
        notebookID: String
    ) -> [NotebookTaskRecord] {
        let waiting = tasks.filter(isWantToRead)
        var held = Set(waiting.compactMap(\.sourceID))
        var order = nextSortOrder(after: waiting)
        var cards: [NotebookTaskRecord] = []
        for candidate in candidates where held.isDisjoint(with: candidate.memberIDs) {
            cards.append(NotebookTaskRecord(
                notebookID: notebookID,
                title: candidate.title,
                sourceID: candidate.sourceID,
                sortOrder: order,
                listID: wantToReadListID
            ))
            held.formUnion(candidate.memberIDs)
            order += 1
        }
        return cards
    }
}

// MARK: - Conferences and Professors

/// The Board's lists of conferences coming up and of professors to talk to,
/// each with where it is (product owner, 2026-12-27: "conferences coming up
/// and ... professors I should talk to (with their locations)"). A conference's
/// due date is the day it starts. A professor is a person as on Reach Out, and
/// the notes link their companies and patents and say how their technology
/// could be licensed. The place is a `Location:` line in the notes, so it needs
/// no field of its own in the store or in sync, and search finds it.
extension NotebookTaskBoard {
    static let conferencesListID = StandingList.conferences.rawValue
    static let professorsListID = StandingList.professors.rawValue

    private static let placeLabel = "Location:"

    /// Whether the card is on a list whose cards say where they are.
    static func hasPlace(_ task: NotebookTaskRecord) -> Bool {
        task.listID.flatMap(StandingList.init(rawValue:))?.hasPlaces ?? false
    }

    /// A card's notes as its place and the rest. Only the first `Location:`
    /// line is the place.
    static func splitPlace(_ notes: String) -> (place: String, rest: String) {
        var lines = notes.components(separatedBy: "\n")
        guard let index = lines.firstIndex(where: {
            $0.trimmingCharacters(in: .whitespaces).lowercased().hasPrefix(placeLabel.lowercased())
        }) else { return ("", notes) }
        let line = lines.remove(at: index).trimmingCharacters(in: .whitespaces)
        return (
            String(line.dropFirst(placeLabel.count)).trimmingCharacters(in: .whitespaces),
            lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        )
    }

    /// The notes that hold a place and the rest: the inverse of `splitPlace`.
    static func joinPlace(_ place: String, _ rest: String) -> String {
        let place = place.components(separatedBy: .newlines).joined(separator: " ").trimmingCharacters(in: .whitespaces)
        let rest = rest.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !place.isEmpty else { return rest }
        return rest.isEmpty ? "\(placeLabel) \(place)" : "\(placeLabel) \(place)\n\(rest)"
    }

    /// The next conference first, then those with no date yet, then those that
    /// have started before today, the latest first.
    static func conferenceOrder(
        _ tasks: [NotebookTaskRecord],
        now: Date,
        calendar: Calendar = .current
    ) -> [NotebookTaskRecord] {
        let today = calendar.startOfDay(for: now)
        let ordered = reachOutOrder(tasks)
        let isPast = { (task: NotebookTaskRecord) in task.dueAt.map { $0 < today } ?? false }
        return ordered.filter { !isPast($0) } + ordered.filter(isPast).reversed()
    }
}

// MARK: - Reach Out

/// The Board's list of people to get in touch with (product owner,
/// 2026-12-17: "a list of people I should reach out to ... a feature on the
/// board ... keep track and schedule stuff"). A card is a person: its title
/// the name, its notes why and what was said, its due date when to reach out
/// next. **Reached Out** logs the day in the notes and sets the next date, so
/// the card stays on the list as the record of that person.
extension NotebookTaskBoard {
    static let reachOutListID = StandingList.reachOut.rawValue

    /// A person still on the Reach Out list (Done takes them off it).
    static func isReachOut(_ task: NotebookTaskRecord) -> Bool {
        task.listID == reachOutListID && task.status != .done
    }

    /// A person to get in touch with, on Reach Out or Professors: the due date
    /// is when to reach out next, and the card offers **Reached Out**.
    static func isPerson(_ task: NotebookTaskRecord) -> Bool {
        isReachOut(task) || (task.listID == professorsListID && task.status != .done)
    }

    /// What a card's date is, in the words of the list it is on.
    static func dateLabel(of task: NotebookTaskRecord) -> String {
        if task.listID == conferencesListID { return "Starts" }
        return isPerson(task) ? "Reach out by" : "Due"
    }

    /// Who to reach out to first: dated people soonest first (overdue at the
    /// top), then the undated ones in the order they were added.
    static func reachOutOrder(_ tasks: [NotebookTaskRecord]) -> [NotebookTaskRecord] {
        tasks.sorted { a, b in
            switch (a.dueAt, b.dueAt) {
            case let (x?, y?) where x != y: return x < y
            case (_?, nil): return true
            case (nil, _?): return false
            default:
                if a.sortOrder != b.sortOrder { return a.sortOrder < b.sortOrder }
                return a.createdAt < b.createdAt
            }
        }
    }

    /// The people due by the end of today, overdue included: the Reach Out
    /// scope's count.
    static func reachOutDueCount(_ tasks: [NotebookTaskRecord], now: Date, calendar: Calendar = .current) -> Int {
        guard let endOfToday = dueDate(for: .today, now: now, calendar: calendar) else { return 0 }
        return tasks.filter { isReachOut($0) && ($0.dueAt.map { $0 <= endOfToday } ?? false) }.count
    }

    /// When to reach out next, chosen as a person is marked reached out.
    enum FollowUp: CaseIterable {
        case week
        case month
        case quarter
        case none

        var title: String {
            switch self {
            case .week: return "Follow Up in a Week"
            case .month: return "Follow Up in a Month"
            case .quarter: return "Follow Up in 3 Months"
            case .none: return "No Follow-Up"
            }
        }

        fileprivate var offset: DateComponents? {
            switch self {
            case .week: return DateComponents(day: 7)
            case .month: return DateComponents(month: 1)
            case .quarter: return DateComponents(month: 3)
            case .none: return nil
            }
        }
    }

    /// The person reached out to today: a dated line at the foot of the
    /// notes, and the next reach-out due at the end of the follow-up's day,
    /// or no date at all. The card stays where it is.
    static func reachedOut(
        _ task: NotebookTaskRecord,
        followUp: FollowUp,
        now: Date,
        calendar: Calendar = .current
    ) -> NotebookTaskRecord {
        var changed = task
        var style = Date.FormatStyle(date: .abbreviated, time: .omitted)
        style.timeZone = calendar.timeZone
        let line = "Reached out \(now.formatted(style))."
        let notes = task.notes.trimmingCharacters(in: .whitespacesAndNewlines)
        changed.notes = notes.isEmpty ? line : notes + "\n" + line
        changed.dueAt = followUp.offset.flatMap { offset -> Date? in
            guard let day = calendar.date(byAdding: offset, to: calendar.startOfDay(for: now)),
                  let nextDay = calendar.date(byAdding: .day, value: 1, to: day) else { return nil }
            return nextDay.addingTimeInterval(-60)
        }
        changed.updatedAt = now
        return changed
    }
}
