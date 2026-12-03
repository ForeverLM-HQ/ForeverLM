import Foundation
import Testing
@testable import ForeverLM

/// The Task projection (docs/cloudkit-schema-design.md §3.5.27, WP14): a notebook's to-dos and
/// assignments, a meeting's action items and a team's share requests, each from the table that stays its
/// local truth; board keys kept by the generation-2 write and applied from another device; a kind that
/// never changes after its first write; a team's tasks held for their space; a deleted task.
@Suite("Task projection")
struct TaskProjectionTests {
    typealias F = NotebookSyncFixture

    private static func store(_ name: String) throws -> (URL, KnowledgeStore) {
        let (root, store) = try F.makeStore("task-\(name)")
        try F.prepareReplica(store)
        try F.addNotebook(store, "nb-1")
        return (root, store)
    }

    private static func task(_ id: String, _ title: String, sortOrder: Double, status: NotebookTaskStatus = .todo,
                             assignee: String? = nil, sourceID: String? = nil) -> NotebookTaskRecord {
        NotebookTaskRecord(
            id: id, notebookID: "nb-1", title: title, notes: "Methods first", status: status, assigneeRecordName: assignee,
            assigneeDisplayName: assignee.map { _ in "Ana" }, dueAt: Date(timeIntervalSinceReferenceDate: 5_000), sourceID: sourceID,
            sortOrder: sortOrder, createdAt: Date(timeIntervalSinceReferenceDate: 1_000), updatedAt: Date(timeIntervalSinceReferenceDate: 1_000)
        )
    }

    @Test("A board task encodes every field the Mac holds, its kind first-writer and its key in board order")
    func boardTaskFields() throws {
        let (root, store) = try Self.store("fields")
        defer { try? FileManager.default.removeItem(at: root) }
        try store.saveNotebookTask(Self.task("task-1", "Read the methods", sortOrder: 0, sourceID: "src-1"))
        try store.saveNotebookTask(Self.task("task-2", "Write a summary", sortOrder: 1, status: .done, assignee: "_member2"))
        let pending = try F.pending(store)

        let first = try #require(F.savedFields(pending["Task:task-1"]))
        #expect(first["kind"] == .string("todo"))
        #expect(first["notebookID"] == .string("nb-1") && first["title"] == .string("Read the methods"))
        #expect(first["notes"] == .string("Methods first") && first["status"] == .string("todo"))
        #expect(first["about"] == .object(["ref": .string("src:src-1")]))
        #expect(first["dueAt"] == SyncJSON(SyncTime.milliseconds(cocoaSeconds: 5_000)))
        #expect(first["createdAt"] == SyncJSON(SyncTime.milliseconds(cocoaSeconds: 1_000)))
        #expect(first["resolvedAt"] == nil, "an open task has no resolution")
        let second = try #require(F.savedFields(pending["Task:task-2"]))
        #expect(second["kind"] == .string("assignment"))
        #expect(second["assignee"] == SyncPerson(user: "_member2", name: "Ana").value)
        #expect(second["status"] == .string("done") && second["resolvedAt"] != nil)
        #expect((first["orderKey"]?.stringValue ?? "") < (second["orderKey"]?.stringValue ?? ""), "the board's order")

        // Once sent, a later assignee does not turn the to-do into an assignment.
        try F.sendAll(store)
        try store.saveNotebookTask(Self.task("task-1", "Read the methods", sortOrder: 0, assignee: "_member3", sourceID: "src-1"))
        let after = try #require(F.savedFields(try F.pending(store)["Task:task-1"]))
        #expect(after["kind"] == .string("todo"))
        #expect(after["assignee"] == SyncPerson(user: "_member3", name: "Ana").value)
    }

    @Test("Moving a task on the board rekeys only that task")
    func reorderMovesOneKey() throws {
        let (root, store) = try Self.store("reorder")
        defer { try? FileManager.default.removeItem(at: root) }
        for index in 0..<3 {
            try store.saveNotebookTask(Self.task("task-\(index)", "Task \(index)", sortOrder: Double(index)))
        }
        try F.sendAll(store)
        let keysBefore = try (0..<3).map { try F.text(store, "SELECT order_key FROM notebook_tasks WHERE id = 'task-\($0)'") }
        try store.saveNotebookTask(Self.task("task-0", "Task 0", sortOrder: 5))
        let pending = try F.pending(store)
        #expect(pending.keys.sorted() == ["Task:task-0"], "one record moves")
        let moved = try #require(F.savedFields(pending["Task:task-0"])?["orderKey"]?.stringValue)
        #expect(moved > (keysBefore[2] ?? ""), "after the last")
        #expect(try F.text(store, "SELECT order_key FROM notebook_tasks WHERE id = 'task-1'") == keysBefore[1])
    }

    @Test("A task from another device lands on the board in its key's place, and done records when")
    func inboundBoardTask() throws {
        let (root, store) = try Self.store("inbound")
        defer { try? FileManager.default.removeItem(at: root) }
        try store.saveNotebookTask(Self.task("task-1", "Ours", sortOrder: 0))
        try F.sendAll(store)
        let ours = try #require(try F.text(store, "SELECT order_key FROM notebook_tasks WHERE id = 'task-1'"))
        let before = try FractionalIndex.key(between: nil, and: ours)
        try F.apply(store, [try F.record(.task, "task-web", [
            "kind": .string("todo"), "notebookID": .string("nb-1"), "title": .string("From the web"), "notes": .string(""),
            "status": .string("done"), "orderKey": .string(before), "about": .object(["ref": .string("art:doc-1")]),
            "createdAt": SyncJSON(Int64(1_759_000_000_000)), "resolvedAt": SyncJSON(Int64(1_759_100_000_000)),
        ])])
        let web = try #require(try store.loadNotebookTask("task-web"))
        #expect(web.title == "From the web" && web.status == .done && web.artifactID == "doc-1")
        #expect(web.completedAt == SyncTime.date(milliseconds: 1_759_100_000_000))
        #expect(try store.loadNotebookTasks(notebookID: "nb-1").map(\.id) == ["task-web", "task-1"], "generation 1's board reads the key's order")
        #expect(try F.pending(store).isEmpty, "an applied record sends nothing back")
    }

    @Test("A meeting's action item is a Task of its series, with its owner and due hint as notes, both ways")
    func actionItems() throws {
        let (root, store) = try Self.store("action")
        defer { try? FileManager.default.removeItem(at: root) }
        let item = MeetingActionItem(groupID: "group-1", sourceID: "meeting-1", position: 2, text: "Send the slides", owner: "Ana",
                                     dueHint: "Friday", createdAt: Date(timeIntervalSinceReferenceDate: 1_000))
        try store.saveMeetingActionItems([item], groupID: "group-1", sourceID: "meeting-1")
        let fields = try #require(F.savedFields(try F.pending(store)["Task:meeting-1#2"]))
        #expect(fields["kind"] == .string("actionItem") && fields["title"] == .string("Send the slides"))
        #expect(fields["notes"] == .string("Owner: Ana\nDue: Friday"))
        #expect(fields["about"] == .object(["ref": .string("col:group-1")]))
        #expect(fields["meetingSourceID"] == .string("meeting-1") && fields["status"] == .string("todo"))
        #expect(fields["orderKey"] == SourceOrderKeys.key(forIndex: 2).map(SyncJSON.string))

        try F.apply(store, [try F.record(.task, "meeting-2#1", [
            "kind": .string("actionItem"), "title": .string("Book the room"), "notes": .string("Owner: Ben"),
            "about": .object(["ref": .string("col:group-1")]), "meetingSourceID": .string("meeting-2"),
            "status": .string("done"), "resolvedAt": SyncJSON(Int64(1_759_100_000_000)),
            "orderKey": SourceOrderKeys.key(forIndex: 1).map(SyncJSON.string) ?? .null, "createdAt": SyncJSON(Int64(1_759_000_000_000)),
        ])])
        let arrived = try #require(try store.loadMeetingActionItem("meeting-2#1"))
        #expect(arrived.groupID == "group-1" && arrived.sourceID == "meeting-2" && arrived.position == 1)
        #expect(arrived.owner == "Ben" && arrived.dueHint == nil && arrived.doneAt == SyncTime.date(milliseconds: 1_759_100_000_000))
    }

    @Test("A team's task and share request wait for their space; a share request encodes its address, requester and status")
    func teamRowsWaitForTheirSpace() throws {
        let (root, store) = try Self.store("team")
        defer { try? FileManager.default.removeItem(at: root) }
        try store.execute("""
            INSERT INTO teams (id, name, role, permission, zone_scope, zone_name, created_at, joined_at, updated_at)
            VALUES ('team-1', 'Lab', 'owner', 'readWrite', 'private', 'Team-team-1', 1, 1, 1)
        """)
        try store.execute("UPDATE learning_goals SET team_id = 'team-1' WHERE id = 'nb-1'")
        try store.saveNotebookTask(Self.task("task-team", "Team task", sortOrder: 0))
        try store.saveShareRequest(ShareRequestRecord(
            id: "req-1", teamID: "team-1", url: "https://example.org/paper", title: nil, artifactID: "doc-1",
            requestedByRecordName: "_member2", requestedByDisplayName: "Ana", status: .open,
            createdAt: Date(timeIntervalSinceReferenceDate: 1_000), updatedAt: Date(timeIntervalSinceReferenceDate: 1_000)
        ))
        #expect(try F.count(store, "SELECT COUNT(*) FROM ck_identity WHERE zone_key = 'private/Space-team-1' AND record_type = 'Task'") == 2)
        #expect(try F.pending(store).keys.filter { $0.hasPrefix("Task:") }.isEmpty, "nothing of the team's goes into the personal library")

        let rows = try #require(try TaskProjection().loadRows(
            ProjectionRecordRef(zoneKey: "private/Space-team-1", zone: .library, type: .task, wireID: "req-1", localID: "req-1"),
            connection: store
        ))
        let fields = TaskProjection.encodeRows(rows)
        #expect(fields["kind"] == .string("shareRequest") && fields["status"] == .string("todo"))
        #expect(fields["title"] == .string("https://example.org/paper"))
        #expect(fields["about"] == .object(["url": .string("https://example.org/paper"), "ref": .string("art:doc-1")]))
        #expect(fields["requester"] == SyncPerson(user: "_member2", name: "Ana").value)
    }

    @Test("A task deleted here deletes its record; one deleted elsewhere leaves the board")
    func deletes() throws {
        let (root, store) = try Self.store("delete")
        defer { try? FileManager.default.removeItem(at: root) }
        try store.saveNotebookTask(Self.task("task-1", "Ours", sortOrder: 0))
        try store.saveNotebookTask(Self.task("task-2", "Theirs", sortOrder: 1))
        try F.sendAll(store)
        try store.deleteNotebookTask("task-1")
        let change = try #require(try F.pending(store)["Task:task-1"])
        #expect(change.action == .delete)

        try store.replica.apply { replica in
            let projections = ProjectionApply(store: store, registry: F.registry)
            let held = try #require(try replica.record(zoneKey: F.libraryZoneKey, recordType: "Task", wireID: "task-2"))
            try replica.deleteRecord(zoneKey: F.libraryZoneKey, recordName: held.recordName)
            try projections.projectDeletion(zoneKey: F.libraryZoneKey, recordName: held.recordName, type: .task, wireID: "task-2")
        }
        #expect(try store.loadNotebookTask("task-2") == nil)
        #expect(try F.pending(store)["Task:task-2"] == nil, "an inbound delete sends nothing back")
    }

    // MARK: The Board's own lists (schema 177)

    @Test("A notebook's lists ride on its record as a map, and a card in one sends its list; done sends none")
    func boardListsOutbound() throws {
        let (root, store) = try Self.store("lists-out")
        defer { try? FileManager.default.removeItem(at: root) }
        try F.sendAll(store)
        let reading = try store.addNotebookTaskList(notebookID: "nb-1", title: "Reading")
        let waiting = try store.addNotebookTaskList(notebookID: "nb-1", title: "Waiting")
        #expect(reading.orderKey < waiting.orderKey, "a new list goes at the end")
        var card = Self.task("task-1", "Read the methods", sortOrder: 0)
        card.listID = reading.id
        try store.saveNotebookTask(card)
        let pending = try F.pending(store)
        let lists = try #require(F.savedFields(pending["Notebook:nb-1"])?["boardLists"]?.objectValue)
        #expect(lists[reading.id]?["title"] == .string("Reading") && lists[reading.id]?["orderKey"] == .string(reading.orderKey))
        #expect(lists[waiting.id]?["title"] == .string("Waiting"))
        #expect(F.savedFields(pending["Task:task-1"])?["listID"] == .string(reading.id))
        try F.sendAll(store)

        card.status = .done
        try store.saveNotebookTask(card)
        #expect(try store.loadNotebookTask("task-1")?.listID == nil, "done takes a card out of its list")
        #expect(F.savedFields(try F.pending(store)["Task:task-1"])?["listID"] == .null)
    }

    @Test("Moving a list rekeys only it; deleting one takes its cards and leaves a removal in the map")
    func boardListsMoveAndDelete() throws {
        let (root, store) = try Self.store("lists-move")
        defer { try? FileManager.default.removeItem(at: root) }
        let first = try store.addNotebookTaskList(notebookID: "nb-1", title: "First")
        let second = try store.addNotebookTaskList(notebookID: "nb-1", title: "Second")
        let third = try store.addNotebookTaskList(notebookID: "nb-1", title: "Third")
        try store.moveNotebookTaskList(third.id, notebookID: "nb-1", by: -1)
        #expect(try store.loadNotebookTaskLists(notebookID: "nb-1").map(\.title) == ["First", "Third", "Second"])
        try store.moveNotebookTaskList(first.id, notebookID: "nb-1", by: -1)
        #expect(try store.loadNotebookTaskLists(notebookID: "nb-1").map(\.title) == ["First", "Third", "Second"], "the first stays first")
        try store.renameNotebookTaskList(second.id, notebookID: "nb-1", to: "  Later ")
        #expect(try store.loadNotebookTaskLists(notebookID: "nb-1").last?.title == "Later")

        var inList = Self.task("task-1", "In the list", sortOrder: 0)
        inList.listID = second.id
        try store.saveNotebookTask(inList)
        try store.saveNotebookTask(Self.task("task-2", "In To do", sortOrder: 1))
        try F.sendAll(store)
        try store.deleteNotebookTaskList(second.id, notebookID: "nb-1")
        #expect(try store.loadNotebookTaskLists(notebookID: "nb-1").map(\.id) == [first.id, third.id])
        #expect(try store.loadNotebookTasks(notebookID: "nb-1").map(\.id) == ["task-2"])
        let pending = try F.pending(store)
        #expect(F.savedFields(pending["Notebook:nb-1"])?["boardLists"]?[second.id] == .null)
        #expect(pending["Task:task-1"] != nil, "the card's removal is sent")
    }

    @Test("Lists and a card's list from another device land; a removed list goes and its card reads as To do")
    func boardListsInbound() throws {
        let (root, store) = try Self.store("lists-in")
        defer { try? FileManager.default.removeItem(at: root) }
        try F.apply(store, [
            try F.record(.notebook, "nb-1", ["boardLists": .object([
                "bl_web": .object(["title": .string("Blocked"), "orderKey": .string("a0"), "createdAt": SyncJSON(Int64(1_759_000_000_000))]),
            ])]),
            try F.record(.task, "task-web", [
                "kind": .string("todo"), "notebookID": .string("nb-1"), "title": .string("Waiting on Zara Holt"), "status": .string("todo"),
                "listID": .string("bl_web"), "createdAt": SyncJSON(Int64(1_759_000_000_000)),
            ]),
        ])
        let lists = try store.loadNotebookTaskLists(notebookID: "nb-1")
        #expect(lists.map(\.title) == ["Blocked"])
        let card = try #require(try store.loadNotebookTask("task-web"))
        #expect(card.listID == "bl_web")
        #expect(NotebookTaskBoard.sections([card], lists: lists).map(\.column) == [.status(.todo), .status(.doing), .list("bl_web"), .status(.done)])
        #expect(NotebookTaskBoard.sections([card], lists: lists)[2].tasks.map(\.id) == ["task-web"])
        #expect(try F.pending(store).isEmpty, "an applied record sends nothing back")

        try F.apply(store, [try F.record(.notebook, "nb-1", ["boardLists": .object(["bl_web": .null])], ms: 1_759_500_000_000)])
        #expect(try store.loadNotebookTaskLists(notebookID: "nb-1").isEmpty)
        let orphan = try #require(try store.loadNotebookTask("task-web"))
        #expect(NotebookTaskBoard.sections([orphan], lists: []).first?.tasks.map(\.id) == ["task-web"], "a card whose list went reads as To do")
    }

    @Test("A dragged column saves the built-in places on the record with no title; a list moves along the whole row")
    func boardColumnPlacesOutbound() throws {
        let (root, store) = try Self.store("columns-out")
        defer { try? FileManager.default.removeItem(at: root) }
        let reading = try store.addNotebookTaskList(notebookID: "nb-1", title: "Reading")
        try F.sendAll(store)
        try store.moveNotebookBoardColumn("done", before: "todo", notebookID: "nb-1")
        let rows = try store.loadNotebookTaskLists(notebookID: "nb-1")
        #expect(NotebookTaskBoard.columnOrder(lists: rows) == [.status(.done), .status(.todo), .status(.doing), .list(reading.id)])
        let lists = try #require(F.savedFields(try F.pending(store)["Notebook:nb-1"])?["boardLists"]?.objectValue)
        #expect(lists["done"]?["orderKey"]?.stringValue != nil && lists["done"]?["title"] == nil, "a place has no title")
        #expect(lists["todo"] != nil && lists["doing"] != nil)
        #expect(lists[reading.id]?["title"] == .string("Reading"))

        try store.moveNotebookTaskList(reading.id, notebookID: "nb-1", by: -1)
        try store.moveNotebookTaskList(reading.id, notebookID: "nb-1", by: -1)
        #expect(NotebookTaskBoard.columnOrder(lists: try store.loadNotebookTaskLists(notebookID: "nb-1"))
                == [.status(.done), .list(reading.id), .status(.todo), .status(.doing)], "Move Left passes the built-in columns")
        #expect(throws: KnowledgeStoreError.self) { try store.deleteNotebookTaskList("todo", notebookID: "nb-1") }
    }

    @Test("Built-in places from another device land with an empty title and order the row")
    func boardColumnPlacesInbound() throws {
        let (root, store) = try Self.store("columns-in")
        defer { try? FileManager.default.removeItem(at: root) }
        try F.apply(store, [
            try F.record(.notebook, "nb-1", ["boardLists": .object([
                "bl_web": .object(["title": .string("Blocked"), "orderKey": .string("a1")]),
                "todo": .object(["orderKey": .string("a2")]),
                "doing": .object(["orderKey": .string("a3")]),
                "done": .object(["orderKey": .string("a0")]),
            ])]),
        ])
        let rows = try store.loadNotebookTaskLists(notebookID: "nb-1")
        #expect(rows.filter(\.isColumnPlace).map(\.title) == ["", "", ""])
        #expect(NotebookTaskBoard.columnOrder(lists: rows) == [.status(.done), .list("bl_web"), .status(.todo), .status(.doing)])
        #expect(try F.pending(store).isEmpty, "an applied record sends nothing back")
    }

    // MARK: A card's links (schema 182)

    @Test("A card's links ride on its record as a map keyed by ItemRef; removing one leaves a removal")
    func cardLinksOutbound() throws {
        let (root, store) = try Self.store("links-out")
        defer { try? FileManager.default.removeItem(at: root) }
        try store.saveNotebookTask(Self.task("task-1", "Gather the transfer evidence", sortOrder: 0))
        try store.addNotebookTaskLink(taskID: "task-1", target: .chat("chat-1"), at: Date(timeIntervalSinceReferenceDate: 2_000))
        try store.addNotebookTaskLink(taskID: "task-1", target: .page("art-1"), at: Date(timeIntervalSinceReferenceDate: 3_000))
        let fields = try #require(F.savedFields(try F.pending(store)["Task:task-1"]))
        #expect(fields["links"] == .object([
            "cht:chat-1": .object(["target": .string("cht:chat-1"), "addedAt": SyncJSON(SyncTime.milliseconds(cocoaSeconds: 2_000))]),
            "art:art-1": .object(["target": .string("art:art-1"), "addedAt": SyncJSON(SyncTime.milliseconds(cocoaSeconds: 3_000))]),
        ]))
        #expect(try store.loadNotebookTaskLinks(notebookID: "nb-1").map(\.target) == [.chat("chat-1"), .page("art-1")])

        try F.sendAll(store)
        try store.removeNotebookTaskLink(taskID: "task-1", target: .chat("chat-1"))
        let after = try #require(F.savedFields(try F.pending(store)["Task:task-1"]))
        #expect(after["links"]?["art:art-1"] != nil)
        #expect(after["links"]?["cht:chat-1"] == nil || after["links"]?["cht:chat-1"] == .null, "the removed link is gone from the map")

        try store.deleteNotebookTask("task-1")
        #expect(try store.loadNotebookTaskLinks(notebookID: "nb-1").isEmpty, "a card's links go with it")
    }

    @Test("Links from another device land, a removed one goes, and a card shows its own chat once")
    func cardLinksInbound() throws {
        let (root, store) = try Self.store("links-in")
        defer { try? FileManager.default.removeItem(at: root) }
        try F.apply(store, [
            try F.record(.task, "task-web", [
                "kind": .string("todo"), "notebookID": .string("nb-1"), "title": .string("Review mitochondrial transfer"),
                "status": .string("todo"), "chatID": .string("chat-1"), "createdAt": SyncJSON(Int64(1_759_000_000_000)),
                "links": .object([
                    "cht:chat-1": .object(["target": .string("cht:chat-1"), "addedAt": SyncJSON(Int64(1_759_000_100_000))]),
                    "src:src-9": .object(["target": .string("src:src-9"), "addedAt": SyncJSON(Int64(1_759_000_200_000))]),
                ]),
            ]),
        ])
        let card = try #require(try store.loadNotebookTask("task-web"))
        let links = try store.loadNotebookTaskLinks(notebookID: "nb-1")
        #expect(links.map(\.target) == [.chat("chat-1"), .source("src-9")])
        #expect(NotebookTaskBoard.linkedTargets(of: card, links: links) == [.chat("chat-1"), .source("src-9")])
        #expect(try F.pending(store).isEmpty, "an applied record sends nothing back")

        try F.apply(store, [try F.record(.task, "task-web", ["links": .object(["src:src-9": .null])], ms: 1_759_500_000_000)])
        #expect(try store.loadNotebookTaskLinks(notebookID: "nb-1").map(\.target) == [.chat("chat-1")])
    }
}
