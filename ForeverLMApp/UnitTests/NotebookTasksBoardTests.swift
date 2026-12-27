import Foundation
import Testing
@testable import ForeverLM

/// The board logic behind a Notebook's Tasks page: grouping by status in a
/// stable order, the "Mine" filter, what counts as overdue at a chosen moment,
/// the status cycle and its completion stamp, and the due-date shortcuts.
@Suite("Notebook tasks board")
struct NotebookTasksBoardTests {
    private static let noon = Date(timeIntervalSince1970: 1_757_250_000) // 2025-09-07 12:20 UTC

    private static func task(
        _ title: String,
        status: NotebookTaskStatus = .todo,
        assignee: String? = nil,
        dueAt: Date? = nil,
        sortOrder: Double = 0,
        createdAt: Date = noon
    ) -> NotebookTaskRecord {
        NotebookTaskRecord(
            notebookID: "proj",
            title: title,
            status: status,
            assigneeRecordName: assignee,
            assigneeDisplayName: assignee,
            dueAt: dueAt,
            sortOrder: sortOrder,
            createdAt: createdAt,
            updatedAt: createdAt
        )
    }

    @Test("Sections follow board order and keep every status, empty or not")
    func sectionsInBoardOrder() {
        let tasks = [
            Self.task("done", status: .done),
            Self.task("todo"),
            Self.task("doing", status: .doing),
        ]
        let sections = NotebookTaskBoard.sections(tasks)
        #expect(sections.map(\.status) == [.todo, .doing, .done])
        #expect(sections.map { $0.tasks.map(\.title) } == [["todo"], ["doing"], ["done"]])

        let empty = NotebookTaskBoard.sections([])
        #expect(empty.map(\.status) == [.todo, .doing, .done])
        #expect(empty.allSatisfy { $0.tasks.isEmpty })
    }

    @Test("Within a section sortOrder wins and creation time breaks ties")
    func sectionOrdering() {
        let earlier = Self.noon.addingTimeInterval(-60)
        let tasks = [
            Self.task("third", sortOrder: 2),
            Self.task("second", sortOrder: 1, createdAt: Self.noon),
            Self.task("first", sortOrder: 1, createdAt: earlier),
        ]
        let todo = NotebookTaskBoard.sections(tasks).first { $0.status == .todo }
        #expect(todo?.tasks.map(\.title) == ["first", "second", "third"])
    }

    @Test("Mine keeps only the signed-in member's tasks, and nothing without a member")
    func mineFilter() {
        let tasks = [
            Self.task("mine", assignee: "me"),
            Self.task("theirs", assignee: "you"),
            Self.task("nobody's"),
        ]
        #expect(NotebookTaskBoard.filtered(tasks, mineOnly: false, currentUserRecordName: "me").count == 3)
        #expect(NotebookTaskBoard.filtered(tasks, mineOnly: true, currentUserRecordName: "me").map(\.title) == ["mine"])
        #expect(NotebookTaskBoard.filtered(tasks, mineOnly: true, currentUserRecordName: nil).isEmpty)
    }

    @Test("Overdue is a past due date on an unfinished task")
    func overdue() {
        let yesterday = Self.noon.addingTimeInterval(-86_400)
        let tomorrow = Self.noon.addingTimeInterval(86_400)
        #expect(NotebookTaskBoard.isOverdue(Self.task("late", dueAt: yesterday), now: Self.noon))
        #expect(!NotebookTaskBoard.isOverdue(Self.task("ahead", dueAt: tomorrow), now: Self.noon))
        #expect(!NotebookTaskBoard.isOverdue(Self.task("finished", status: .done, dueAt: yesterday), now: Self.noon))
        #expect(!NotebookTaskBoard.isOverdue(Self.task("undated"), now: Self.noon))
    }

    @Test("The status control cycles to do, in progress, done, and back")
    func statusCycle() {
        #expect(NotebookTaskBoard.next(after: .todo) == .doing)
        #expect(NotebookTaskBoard.next(after: .doing) == .done)
        #expect(NotebookTaskBoard.next(after: .done) == .todo)
    }

    @Test("Moving into Done stamps completion once; moving out clears it")
    func completionStamp() {
        let later = Self.noon.addingTimeInterval(600)
        let done = NotebookTaskBoard.changing(Self.task("t"), to: .done, now: Self.noon)
        #expect(done.status == .done)
        #expect(done.completedAt == Self.noon)

        let stillDone = NotebookTaskBoard.changing(done, to: .done, now: later)
        #expect(stillDone.completedAt == Self.noon)

        let reopened = NotebookTaskBoard.changing(done, to: .doing, now: later)
        #expect(reopened.status == .doing)
        #expect(reopened.completedAt == nil)
        #expect(reopened.updatedAt == later)
    }

    @Test("A new task lands after the last one")
    func nextSortOrder() {
        #expect(NotebookTaskBoard.nextSortOrder(after: []) == 1)
        #expect(NotebookTaskBoard.nextSortOrder(after: [Self.task("a", sortOrder: 3), Self.task("b", sortOrder: 7)]) == 8)
    }

    @Test("Due presets land in the last minute of their day")
    func duePresets() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let now = Self.noon
        let today = try #require(NotebookTaskBoard.dueDate(for: .today, now: now, calendar: calendar))
        let tomorrow = try #require(NotebookTaskBoard.dueDate(for: .tomorrow, now: now, calendar: calendar))
        let nextWeek = try #require(NotebookTaskBoard.dueDate(for: .nextWeek, now: now, calendar: calendar))

        #expect(calendar.isDate(today, inSameDayAs: now))
        #expect(today > now)
        #expect(calendar.component(.hour, from: today) == 23)
        #expect(calendar.component(.minute, from: today) == 59)
        #expect(calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: tomorrow)).day == 1)
        #expect(calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: nextWeek)).day == 7)
        // Setting "Today" must not produce a task that is already overdue.
        #expect(!NotebookTaskBoard.isOverdue(Self.task("today", dueAt: today), now: now))
    }

    @Test("A task links to one source or one Doc; the other side clears")
    func linking() {
        let bare = Self.task("bare")
        #expect(NotebookTaskBoard.link(of: bare) == nil)

        let later = Self.noon.addingTimeInterval(60)
        let onSource = NotebookTaskBoard.linking(bare, to: .source("src-1"), now: later)
        #expect(onSource.sourceID == "src-1")
        #expect(onSource.artifactID == nil)
        #expect(onSource.updatedAt == later)
        #expect(NotebookTaskBoard.link(of: onSource) == .source("src-1"))

        let onDoc = NotebookTaskBoard.linking(onSource, to: .doc("doc-1"), now: later)
        #expect(onDoc.sourceID == nil)
        #expect(onDoc.artifactID == "doc-1")
        #expect(NotebookTaskBoard.link(of: onDoc) == .doc("doc-1"))

        let cleared = NotebookTaskBoard.linking(onDoc, to: nil, now: later)
        #expect(cleared.sourceID == nil)
        #expect(cleared.artifactID == nil)
        #expect(NotebookTaskBoard.link(of: cleared) == nil)

        // A record that somehow carries both reads as its source.
        var both = bare
        both.sourceID = "src-2"
        both.artifactID = "doc-2"
        #expect(NotebookTaskBoard.link(of: both) == .source("src-2"))
    }

    // MARK: Moving a card

    private static func card(_ id: String, _ status: NotebookTaskStatus, order: Double) -> NotebookTaskRecord {
        NotebookTaskRecord(
            id: id, notebookID: "proj", title: id, status: status, sortOrder: order,
            // Distinct creation times, in id order, so a tie in `sortOrder` breaks the same way every run.
            createdAt: noon.addingTimeInterval(Double(id.unicodeScalars.first?.value ?? 0)), updatedAt: noon
        )
    }

    /// Applies the changes the way saving does, then reads a column back.
    private static func column(_ status: NotebookTaskStatus, after changes: [NotebookTaskRecord], of tasks: [NotebookTaskRecord]) -> [String] {
        var byID = Dictionary(uniqueKeysWithValues: tasks.map { ($0.id, $0) })
        for change in changes { byID[change.id] = change }
        return NotebookTaskBoard.sections(Array(byID.values)).first { $0.status == status }?.tasks.map(\.title) ?? []
    }

    @Test("A card dropped between two cards takes the midpoint and is the only one saved")
    func moveBetween() {
        let tasks = [Self.card("a", .todo, order: 1), Self.card("b", .todo, order: 2), Self.card("c", .doing, order: 1)]
        let changes = NotebookTaskBoard.moving(tasks[2], to: .todo, before: "b", among: tasks, now: Self.noon)
        #expect(changes.map(\.id) == ["c"])
        #expect(changes[0].sortOrder == 1.5)
        #expect(changes[0].status == .todo)
        #expect(Self.column(.todo, after: changes, of: tasks) == ["a", "c", "b"])
    }

    @Test("A card dropped on a column's head or foot goes before the first or after the last")
    func moveToEnds() {
        let tasks = [Self.card("a", .todo, order: 1), Self.card("b", .todo, order: 2), Self.card("c", .doing, order: 1)]
        let top = NotebookTaskBoard.moving(tasks[2], to: .todo, before: "a", among: tasks, now: Self.noon)
        #expect(Self.column(.todo, after: top, of: tasks) == ["c", "a", "b"])
        let bottom = NotebookTaskBoard.moving(tasks[2], to: .todo, before: nil, among: tasks, now: Self.noon)
        #expect(Self.column(.todo, after: bottom, of: tasks) == ["a", "b", "c"])
        let empty = NotebookTaskBoard.moving(tasks[0], to: .done, before: nil, among: tasks, now: Self.noon)
        #expect(empty.map(\.status) == [.done])
        #expect(empty[0].completedAt == Self.noon)
    }

    @Test("Reordering inside a column keeps its status, and dropping a card where it is changes nothing")
    func moveWithinColumn() {
        let tasks = [Self.card("a", .todo, order: 1), Self.card("b", .todo, order: 2), Self.card("c", .todo, order: 3)]
        let changes = NotebookTaskBoard.moving(tasks[2], to: .todo, before: "a", among: tasks, now: Self.noon)
        #expect(Self.column(.todo, after: changes, of: tasks) == ["c", "a", "b"])
        #expect(NotebookTaskBoard.moving(tasks[1], to: .todo, before: "c", among: tasks, now: Self.noon).isEmpty)
        #expect(NotebookTaskBoard.moving(tasks[1], to: .todo, before: "b", among: tasks, now: Self.noon).isEmpty)
        #expect(NotebookTaskBoard.moving(tasks[2], to: .todo, before: nil, among: tasks, now: Self.noon).isEmpty)
    }

    @Test("Tied neighbours renumber the column instead of guessing an order")
    func moveAmongTies() {
        let tasks = [
            Self.card("a", .todo, order: 1), Self.card("b", .todo, order: 1),
            Self.card("c", .todo, order: 1), Self.card("d", .doing, order: 1),
        ]
        let changes = NotebookTaskBoard.moving(tasks[3], to: .todo, before: "b", among: tasks, now: Self.noon)
        #expect(Self.column(.todo, after: changes, of: tasks) == ["a", "d", "b", "c"])
    }

    // MARK: The day's plan

    private static func finished(_ title: String, at completedAt: Date, dueAt: Date? = nil) -> NotebookTaskRecord {
        var task = Self.task(title, status: .done, dueAt: dueAt)
        task.completedAt = completedAt
        return task
    }

    @Test("Today keeps what is under way, what is due by tonight and what was finished today")
    func todayLens() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let startOfDay = calendar.startOfDay(for: Self.noon)
        let tonight = startOfDay.addingTimeInterval(86_400 - 60)
        let tasks = [
            Self.task("later", dueAt: tonight.addingTimeInterval(86_400)),
            Self.task("undated"),
            Self.task("due today", dueAt: tonight),
            Self.task("overdue", dueAt: startOfDay.addingTimeInterval(-86_400)),
            Self.task("doing", status: .doing),
            Self.finished("done today", at: Self.noon),
            Self.finished("done last week", at: startOfDay.addingTimeInterval(-7 * 86_400), dueAt: tonight),
            Self.task("done, never stamped", status: .done),
        ]
        let today = NotebookTaskBoard.lensed(tasks, .today, now: Self.noon, calendar: calendar)
        #expect(Set(today.map(\.title)) == ["due today", "overdue", "doing", "done today"])
        #expect(NotebookTaskBoard.lensed(tasks, .all, now: Self.noon, calendar: calendar).count == tasks.count)
    }

    @Test("Search keeps cards whose title or notes hold every word")
    func searching() {
        var notes = Self.task("Ship invoice export")
        notes.notes = "waiting on Zara Holt"
        let tasks = [notes, Self.task("Write release notes")]
        #expect(NotebookTaskBoard.matching(tasks, query: "").count == 2)
        #expect(NotebookTaskBoard.matching(tasks, query: "invoice").map(\.title) == ["Ship invoice export"])
        #expect(NotebookTaskBoard.matching(tasks, query: "zara export").map(\.title) == ["Ship invoice export"])
        #expect(NotebookTaskBoard.matching(tasks, query: "invoice release").isEmpty)
    }

    // MARK: The Board's own lists

    private static let lists = [
        NotebookTaskList(id: "bl_b", notebookID: "proj", title: "Waiting", orderKey: "a1"),
        NotebookTaskList(id: "bl_a", notebookID: "proj", title: "Reading", orderKey: "a0"),
    ]

    @Test("Lists sit between In progress and Done in key order, and only open cards of a list still there are in it")
    func listColumns() {
        var listed = Self.card("a", .todo, order: 1)
        listed.listID = "bl_a"
        var finished = Self.card("b", .done, order: 1)
        finished.listID = "bl_a"
        var orphan = Self.card("c", .todo, order: 2)
        orphan.listID = "bl_gone"
        let sections = NotebookTaskBoard.sections([listed, finished, orphan], lists: Self.lists)
        #expect(sections.map(\.title) == ["To do", "In progress", "Reading", "Waiting", "Done"])
        #expect(sections[2].tasks.map(\.id) == ["a"])
        #expect(sections[0].tasks.map(\.id) == ["c"])
        #expect(sections[4].tasks.map(\.id) == ["b"])
        #expect(sections[2].status == .todo, "a list is open")
    }

    @Test("A card dragged into a list is open in it; dragged out, it leaves the list; its circle finishes it")
    func movingIntoAndOutOfLists() {
        let tasks = [Self.card("a", .doing, order: 1), Self.card("b", .todo, order: 1)]
        let into = NotebookTaskBoard.moving(tasks[0], into: .list("bl_a"), before: nil, among: tasks, lists: Self.lists, now: Self.noon)
        #expect(into.count == 1 && into[0].listID == "bl_a" && into[0].status == .todo && into[0].completedAt == nil)
        let inList = into[0]
        let out = NotebookTaskBoard.moving(inList, into: .status(.todo), before: "b", among: [inList, tasks[1]], lists: Self.lists, now: Self.noon)
        #expect(out.count == 1 && out[0].listID == nil && out[0].status == .todo)
        #expect(NotebookTaskBoard.next(for: inList, inList: true) == .done)
        let done = NotebookTaskBoard.changing(inList, to: .done, now: Self.noon)
        #expect(done.listID == nil && done.status == .done)
        #expect(NotebookTaskBoard.moving(inList, into: .list("bl_a"), before: nil, among: [inList], lists: Self.lists, now: Self.noon).isEmpty,
                "dropped where it is")
    }

    @Test("A card taken into a chat reads as its title, its notes and a request")
    func boardCardChatDraftReadsAsTheCard() {
        let bare = Self.task("  Why do bats not get cancer?  ")
        #expect(StudioViewModel.boardCardChatDraft(bare)
            == "I had this idea: \u{201C}Why do bats not get cancer?\u{201D}\n\nHelp me think it through.")

        var noted = Self.task("Bats")
        noted.notes = "\n Long-lived, high metabolism. \n"
        #expect(StudioViewModel.boardCardChatDraft(noted)
            == "I had this idea: \u{201C}Bats\u{201D}\n\nLong-lived, high metabolism.\n\nHelp me think it through.")
    }

    @Test("A card carries the chat it was taken into")
    func cardCarriesItsChat() {
        var card = Self.task("Bats")
        #expect(card.chatID == nil)
        card.chatID = "chat-1"
        #expect(card.chatID == "chat-1")
    }

    @Test("A card lists its own chat, what it is about, then its added links oldest first, each once")
    func linkedTargetsOrder() {
        let card = NotebookTaskRecord(id: "t1", notebookID: "nb", title: "Packet", sourceID: "src-1", chatID: "chat-1")
        let links = [
            NotebookTaskLink(taskID: "t1", target: .page("art-2"), addedAt: Date(timeIntervalSinceReferenceDate: 20)),
            NotebookTaskLink(taskID: "t1", target: .chat("chat-1"), addedAt: Date(timeIntervalSinceReferenceDate: 5)),
            NotebookTaskLink(taskID: "t1", target: .chat("chat-3"), addedAt: Date(timeIntervalSinceReferenceDate: 10)),
            NotebookTaskLink(taskID: "t2", target: .chat("chat-9"), addedAt: Date(timeIntervalSinceReferenceDate: 1)),
        ]
        #expect(NotebookTaskBoard.linkedTargets(of: card, links: links) == [.chat("chat-1"), .source("src-1"), .chat("chat-3"), .page("art-2")])
        #expect(NotebookTaskBoard.isHeldOnCard(.chat("chat-1"), task: card))
        #expect(NotebookTaskBoard.isHeldOnCard(.source("src-1"), task: card))
        #expect(!NotebookTaskBoard.isHeldOnCard(.chat("chat-3"), task: card))
        #expect(NotebookTaskLink.Target(ref: "art:art-2") == .page("art-2"))
        #expect(NotebookTaskLink.Target(ref: "nb:x") == nil)
    }

    // MARK: Reach Out

    private static func person(_ name: String, dueAt: Date? = nil, status: NotebookTaskStatus = .todo, sortOrder: Double = 0) -> NotebookTaskRecord {
        var card = task(name, status: status, dueAt: dueAt, sortOrder: sortOrder)
        card.listID = NotebookTaskBoard.reachOutListID
        return card
    }

    @Test("Reach Out shows only the people on its list, soonest first, undated after")
    func reachOutLensOrdersByDate() {
        let reachOut = NotebookTaskList(id: NotebookTaskBoard.reachOutListID, notebookID: "proj", title: "Reach Out", orderKey: "a")
        let tasks = [
            Self.person("undated B", sortOrder: 2),
            Self.person("next month", dueAt: Self.noon.addingTimeInterval(30 * 86_400)),
            Self.person("undated A", sortOrder: 1),
            Self.person("overdue", dueAt: Self.noon.addingTimeInterval(-86_400)),
            Self.person("finished with", status: .done),
            Self.task("a plain card", dueAt: Self.noon),
        ]
        let shown = NotebookTaskBoard.lensed(tasks, .reachOut, now: Self.noon)
        #expect(Set(shown.map(\.title)) == ["undated B", "next month", "undated A", "overdue"])
        let sections = NotebookTaskBoard.sections(shown, lists: [reachOut], lens: .reachOut)
        #expect(sections.count == 1)
        #expect(sections.first?.title == "Reach Out")
        #expect(sections.first?.tasks.map(\.title) == ["overdue", "next month", "undated A", "undated B"])
        #expect(NotebookTaskBoard.sections(tasks, lists: [reachOut], lens: .all).count == 4)
        #expect(NotebookTaskBoard.reachOutDueCount(tasks, now: Self.noon) == 1)
    }

    @Test("Reached Out logs the day in the notes and sets the next reach-out at the end of that day")
    func reachedOutLogsAndReschedules() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        var card = Self.person("Ada", dueAt: Self.noon)
        card.notes = "Met at the conference.  "

        let inAWeek = NotebookTaskBoard.reachedOut(card, followUp: .week, now: Self.noon, calendar: calendar)
        let lines = inAWeek.notes.components(separatedBy: "\n")
        #expect(lines.count == 2)
        #expect(lines.first == "Met at the conference.")
        #expect(lines.last?.hasPrefix("Reached out ") == true)
        let due = try #require(inAWeek.dueAt)
        let weekDay = try #require(calendar.date(byAdding: .day, value: 7, to: calendar.startOfDay(for: Self.noon)))
        #expect(due == weekDay.addingTimeInterval(86_400 - 60))
        #expect(inAWeek.listID == NotebookTaskBoard.reachOutListID)
        #expect(inAWeek.status == .todo)

        let quarter = NotebookTaskBoard.reachedOut(card, followUp: .quarter, now: Self.noon, calendar: calendar)
        #expect(calendar.dateComponents([.month], from: calendar.startOfDay(for: Self.noon), to: quarter.dueAt!).month == 3)

        let none = NotebookTaskBoard.reachedOut(Self.person("Grace"), followUp: .none, now: Self.noon, calendar: calendar)
        #expect(none.dueAt == nil)
        #expect(none.notes.hasPrefix("Reached out "))
        #expect(!none.notes.contains("\n"))
    }

    // MARK: Want to Read

    @Test("Want to Read shows its own cards in the learner's order")
    func wantToReadLensKeepsOrder() {
        let list = NotebookTaskList(id: NotebookTaskBoard.wantToReadListID, notebookID: "proj", title: "Want to Read", orderKey: "a")
        func title(_ name: String, status: NotebookTaskStatus = .todo, dueAt: Date? = nil, sortOrder: Double) -> NotebookTaskRecord {
            var card = Self.task(name, status: status, dueAt: dueAt, sortOrder: sortOrder)
            card.listID = NotebookTaskBoard.wantToReadListID
            return card
        }
        let tasks = [
            title("second", dueAt: Self.noon, sortOrder: 2),
            title("first", sortOrder: 1),
            title("read already", status: .done, sortOrder: 0),
            Self.person("Ada"),
            Self.task("a plain card"),
        ]
        let shown = NotebookTaskBoard.lensed(tasks, .wantToRead, now: Self.noon)
        let sections = NotebookTaskBoard.sections(shown, lists: [list], lens: .wantToRead)
        #expect(sections.count == 1)
        #expect(sections.first?.tasks.map(\.title) == ["first", "second"])
    }

    @Test("Adding to Want to Read skips what is waiting, counts a book once, and takes a finished title again")
    func wantToReadCardsSkipDuplicates() {
        let book = NotebookTaskBoard.ReadingCandidate(title: "A Book", sourceID: "ch1", memberIDs: ["ch1", "ch2"])
        let paper = NotebookTaskBoard.ReadingCandidate(title: "A Paper", sourceID: "p1")
        let first = NotebookTaskBoard.wantToReadCards(for: [book, paper, paper], among: [], notebookID: "proj")
        #expect(first.map(\.title) == ["A Book", "A Paper"])
        #expect(first.map(\.sourceID) == ["ch1", "p1"])
        #expect(first.allSatisfy(NotebookTaskBoard.isWantToRead))
        #expect(first[0].sortOrder < first[1].sortOrder)
        #expect(NotebookTaskBoard.wantToReadCards(for: [book, paper], among: first, notebookID: "proj").isEmpty)

        var chapterCard = first[0]
        chapterCard.sourceID = "ch2"
        #expect(NotebookTaskBoard.wantToReadCards(for: [book], among: [chapterCard], notebookID: "proj").isEmpty)

        let finished = NotebookTaskBoard.placing(first[1], in: .status(.done))
        #expect(NotebookTaskBoard.wantToReadCards(for: [paper], among: [finished], notebookID: "proj").count == 1)
    }

    // MARK: Conferences and Professors

    private static func conference(_ name: String, day: Int?) -> NotebookTaskRecord {
        var card = task(name, dueAt: day.flatMap { Calendar.current.date(byAdding: .day, value: $0, to: noon) })
        card.listID = NotebookTaskBoard.conferencesListID
        return card
    }

    @Test("Conferences come next first, undated after, and a past one is last and never overdue")
    func conferencesOrder() {
        let list = NotebookTaskList(id: NotebookTaskBoard.conferencesListID, notebookID: "proj", title: "Conferences", orderKey: "a")
        let tasks = [
            Self.conference("long past", day: -40), Self.conference("undated", day: nil),
            Self.conference("later", day: 30), Self.conference("past", day: -2), Self.conference("today", day: 0),
        ]
        let sections = NotebookTaskBoard.sections(tasks, lists: [list], lens: .conferences, now: Self.noon)
        #expect(sections.first?.tasks.map(\.title) == ["today", "later", "undated", "past", "long past"])
        #expect(!NotebookTaskBoard.isOverdue(tasks[0], now: Self.noon))
        #expect(NotebookTaskBoard.lensed(tasks, .today, now: Self.noon).map(\.title) == ["today"])
    }

    @Test("A professor is a person to reach out to, on a list of their own")
    func professorsArePeople() {
        var card = Self.task("Zara Holt")
        card.listID = NotebookTaskBoard.professorsListID
        #expect(NotebookTaskBoard.isPerson(card))
        #expect(!NotebookTaskBoard.isReachOut(card))
        #expect(NotebookTaskBoard.lensed([card, Self.person("Ada")], .professors, now: Self.noon).map(\.title) == ["Zara Holt"])
        #expect(!NotebookTaskBoard.isPerson(NotebookTaskBoard.placing(card, in: .status(.done))))
    }

    @Test("The place is the notes' Location line, and goes back where it was read from")
    func placeRoundTrips() {
        let notes = "Location: Example University, Springfield\nWhy: metabolism\nPatents: [one](https://example.org)"
        let split = NotebookTaskBoard.splitPlace(notes)
        #expect(split.place == "Example University, Springfield")
        #expect(split.rest == "Why: metabolism\nPatents: [one](https://example.org)")
        #expect(NotebookTaskBoard.joinPlace(split.place, split.rest) == notes)
        #expect(NotebookTaskBoard.splitPlace("No place here").place.isEmpty)
        #expect(NotebookTaskBoard.joinPlace(" ", "Only notes") == "Only notes")
        #expect(NotebookTaskBoard.joinPlace("Springfield", "") == "Location: Springfield")
    }
}
