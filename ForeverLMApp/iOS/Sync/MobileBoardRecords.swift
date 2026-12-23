import Foundation

/// The personal Board uses the same Notebook and Task records as the Mac and web.
struct MobileBoardSnapshot: Equatable, Sendable {
    var cards: [NotebookTaskRecord] = []
    var lists: [NotebookTaskList] = []
    var links: [NotebookTaskLink] = []
    var orderKeys: [String: String] = [:]
}

extension MobileWrite {
    private func libraryTasks() throws -> [SyncEnvelope] {
        let zone = Self.libraryKey
        let type = SyncRecordType.task
        var ids: [String] = []
        try connection.query("""
            SELECT wire_id FROM ck_records WHERE zone_key = ?1 AND record_type = ?2
            UNION SELECT wire_id FROM ck_patches WHERE zone_key = ?1 AND record_type = ?2
        """, [.text(zone), .text(type.rawValue)]) { row in
            if let id = row.text(0) { ids.append(id) }
        }
        return try ids.compactMap { try held(type, $0, in: zone) }
    }

    func boardSnapshot() throws -> MobileBoardSnapshot {
        let notebookID = NotebookTaskBoard.notebookID
        let notebook = try held(.notebook, notebookID, in: Self.libraryKey)
        var board = MobileBoardSnapshot()
        board.lists = (notebook?.fields["boardLists"]?.objectValue ?? [:]).compactMap { id, value in
            guard let title = value["title"]?.stringValue, let key = value["orderKey"]?.stringValue else { return nil }
            return NotebookTaskList(id: id, notebookID: notebookID, title: title, orderKey: key,
                                    createdAt: MobileBoardFields.date(value["createdAt"]) ?? .distantPast)
        }.sorted { ($0.orderKey, $0.id) < ($1.orderKey, $1.id) }

        let tasks = try libraryTasks().compactMap(MobileBoardFields.card)
        let ordered = tasks.sorted { left, right in
            switch (left.key, right.key) {
            case let (a?, b?) where a != b: return a < b
            case (_?, nil): return true
            case (nil, _?): return false
            default: return (left.card.createdAt, left.card.id) < (right.card.createdAt, right.card.id)
            }
        }
        for (index, entry) in ordered.enumerated() {
            var card = entry.card
            card.sortOrder = Double(index)
            board.cards.append(card)
            board.links += entry.links
            board.orderKeys[card.id] = entry.key
        }
        return board
    }

    mutating func saveBoardCard(_ draft: NotebookTaskRecord, editing original: NotebookTaskRecord?) throws {
        guard let title = MobileSpaceListing.cleanedTitle(draft.title) else { throw MobileSpaceError.invalidName }
        let id = NotebookTaskBoard.notebookID
        var patch = RecordPatch(.task, id: draft.id)
        if let original {
            _ = try boardCard(draft.id)
            if draft.title != original.title { patch.changes["title"] = .value(.string(title)) }
            if draft.notes != original.notes { patch.changes["notes"] = .value(.string(draft.notes)) }
            if draft.dueAt != original.dueAt { patch.changes["dueAt"] = .value(MobileBoardFields.time(draft.dueAt)) }
        } else {
            if try held(.notebook, id, in: Self.libraryKey) == nil {
                _ = try createNotebook(title: NotebookTaskBoard.notebookTitle, instructions: nil, summary: nil, id: id)
            }
            let board = try boardSnapshot()
            if let listID = draft.listID { try validateBoardColumn(.list(listID), in: board) }
            let order = try FractionalIndex.key(between: board.orderKeys.values.max(), and: nil)
            patch.changes = [
                "kind": .value(.string("todo")),
                "notebookID": .value(.string(id)),
                "title": .value(.string(title)),
                "notes": .value(.string(draft.notes)),
                "status": .value(.string(draft.status.rawValue)),
                "createdAt": .value(SyncJSON(milliseconds)),
                "dueAt": .value(MobileBoardFields.time(draft.dueAt)),
                "resolvedAt": .value(draft.status == .done ? SyncJSON(milliseconds) : .null),
                "listID": .value(draft.status == .done ? .null : draft.listID.map(SyncJSON.string) ?? .null),
                "orderKey": .value(.string(order)),
            ]
        }
        try write(patch, in: Self.libraryKey)
    }

    mutating func moveBoardCard(_ id: String, into column: NotebookTaskBoard.Column, before targetID: String?, dueToday: Bool) throws {
        let board = try boardSnapshot()
        guard let card = board.cards.first(where: { $0.id == id }) else { throw MobileSpaceError.notFound }
        try validateBoardColumn(column, in: board)
        let moves = NotebookTaskBoard.moving(card, into: column, before: targetID, among: board.cards, lists: board.lists, now: now)
        guard let moved = moves.first(where: { $0.id == id }) else { return }

        let updates = Dictionary(uniqueKeysWithValues: moves.map { ($0.id, $0) })
        let ordered = board.cards.map { updates[$0.id] ?? $0 }.sorted { ($0.sortOrder, $0.createdAt, $0.id) < ($1.sortOrder, $1.createdAt, $1.id) }
        let keys = OrderKeyPlanner.plan(ordered.map { ($0.id, $0.id == id ? nil : board.orderKeys[$0.id]) })
        var patch = RecordPatch(.task, id: id)
        patch.changes["status"] = .value(.string(moved.status.rawValue))
        patch.changes["listID"] = .value(moved.listID.map(SyncJSON.string) ?? .null)
        patch.changes["resolvedAt"] = .value(MobileBoardFields.time(moved.completedAt))
        if dueToday, moved.status == .todo, let due = NotebookTaskBoard.dueDate(for: .today, now: now),
           moved.dueAt.map({ $0 > due }) ?? true {
            patch.changes["dueAt"] = .value(MobileBoardFields.time(due))
        }
        for (cardID, key) in keys.sorted(by: { $0.key < $1.key }) where cardID != id {
            var order = RecordPatch(.task, id: cardID)
            order.changes["orderKey"] = .value(.string(key))
            try write(order, in: Self.libraryKey)
        }
        if let key = keys[id] { patch.changes["orderKey"] = .value(.string(key)) }
        try write(patch, in: Self.libraryKey)
    }

    mutating func deleteBoardCard(_ id: String) throws {
        _ = try boardCard(id)
        try delete(.task, id, in: Self.libraryKey)
    }

    mutating func setBoardLink(_ target: NotebookTaskLink.Target, cardID: String, linked: Bool) throws {
        let entry = try boardCard(cardID)
        let targets = NotebookTaskBoard.linkedTargets(of: entry.card, links: entry.links)
        guard targets.contains(target) != linked else { return }
        var patch = RecordPatch(.task, id: cardID)
        let value: SyncJSON = linked ? .object(["target": .string(target.ref), "addedAt": SyncJSON(milliseconds)]) : .null
        patch.changes["links"] = .elements([target.ref: value])
        if !linked, NotebookTaskBoard.isHeldOnCard(target, task: entry.card) {
            switch target {
            case .chat: patch.changes["chatID"] = .value(.null)
            case .page, .source: patch.changes["about"] = .value(.null)
            }
        }
        try write(patch, in: Self.libraryKey)
    }

    enum BoardListChange: Sendable {
        case create(String)
        case rename(String, String)
        case move(String, Int)
        case delete(String)
        /// Makes a standing list (Reach Out, Want to Read) with its fixed id,
        /// as the Mac does, when the Board has none yet.
        case ensure(NotebookTaskBoard.StandingList)
    }

    mutating func changeBoardList(_ change: BoardListChange) throws {
        let notebookID = NotebookTaskBoard.notebookID
        let board = try boardSnapshot()
        var elements: [String: SyncJSON] = [:]
        switch change {
        case .create, .ensure:
            let id: String
            let name: String
            switch change {
            case .ensure(let standing):
                guard !board.lists.contains(where: { $0.id == standing.rawValue }) else { return }
                (id, name) = (standing.rawValue, standing.title)
            case .create(let typed):
                (id, name) = ("bl_" + newID(), typed)
            default:
                return
            }
            if try held(.notebook, notebookID, in: Self.libraryKey) == nil {
                _ = try createNotebook(title: NotebookTaskBoard.notebookTitle, instructions: nil, summary: nil, id: notebookID)
            }
            let list = NotebookTaskList(id: id, notebookID: notebookID, title: try boardListName(name),
                                        orderKey: try FractionalIndex.key(between: board.lists.last?.orderKey, and: nil), createdAt: now)
            elements[list.id] = MobileBoardFields.list(list)
        case .rename(let id, let name):
            guard var list = board.lists.first(where: { $0.id == id }) else { throw MobileSpaceError.notFound }
            list.title = try boardListName(name)
            elements[list.id] = MobileBoardFields.list(list)
        case .move(let id, let offset):
            guard let index = board.lists.firstIndex(where: { $0.id == id }) else { throw MobileSpaceError.notFound }
            let destination = index + offset
            guard board.lists.indices.contains(destination) else { return }
            var ordered = board.lists
            let moved = ordered.remove(at: index)
            ordered.insert(moved, at: destination)
            let keys = OrderKeyPlanner.plan(ordered.map { ($0.id, $0.id == id ? nil : $0.orderKey) })
            for var list in ordered {
                guard let key = keys[list.id] else { continue }
                list.orderKey = key
                elements[list.id] = MobileBoardFields.list(list)
            }
        case .delete(let id):
            guard board.lists.contains(where: { $0.id == id }) else { throw MobileSpaceError.notFound }
            for card in board.cards where card.listID == id && card.status != .done {
                try deleteBoardCard(card.id)
            }
            elements[id] = .null
        }
        var patch = RecordPatch(.notebook, id: notebookID)
        patch.changes["boardLists"] = .elements(elements)
        try write(patch, in: Self.libraryKey)
    }

    private func boardListName(_ name: String) throws -> String {
        guard let name = MobileSpaceListing.cleanedTitle(name) else { throw MobileSpaceError.invalidName }
        return name
    }

    private func validateBoardColumn(_ column: NotebookTaskBoard.Column, in board: MobileBoardSnapshot) throws {
        if case .list(let id) = column, !board.lists.contains(where: { $0.id == id }) {
            throw MobileSpaceError.notFound
        }
    }

    private func boardCard(_ id: String) throws -> MobileBoardFields.Entry {
        guard let record = try held(.task, id, in: Self.libraryKey), let entry = MobileBoardFields.card(record) else {
            throw MobileSpaceError.notFound
        }
        return entry
    }
}

private enum MobileBoardFields {
    typealias Entry = (card: NotebookTaskRecord, key: String?, links: [NotebookTaskLink])

    static func card(_ envelope: SyncEnvelope) -> Entry? {
        let fields = envelope.fields
        let notebook = NotebookTaskBoard.notebookID
        guard fields["notebookID"]?.stringValue == notebook,
              let kind = fields["kind"]?.stringValue, kind == "todo" || kind == "assignment",
              let title = fields["title"]?.stringValue,
              let status = fields["status"]?.stringValue.flatMap(NotebookTaskStatus.init(rawValue:)),
              let createdAt = date(fields["createdAt"]) else { return nil }
        let assignee = fields["assignee"].flatMap(SyncPerson.init(json:))
        let creator = fields["createdBy"].flatMap(SyncPerson.init(json:))
        let about = fields["about"]?["ref"]?.stringValue.flatMap(ItemRef.init)
        let card = NotebookTaskRecord(
            id: envelope.id, notebookID: notebook, title: title, notes: fields["notes"]?.stringValue ?? "", status: status,
            assigneeRecordName: assignee?.user, assigneeDisplayName: assignee?.name, dueAt: date(fields["dueAt"]),
            sourceID: about?.kind == .source ? about?.id : nil, artifactID: about?.kind == .artifact ? about?.id : nil,
            createdByRecordName: creator?.user, createdByDisplayName: creator?.name,
            createdAt: createdAt, updatedAt: date(fields["editedAt"]) ?? createdAt,
            completedAt: status == .done ? date(fields["resolvedAt"]) : nil,
            listID: status == .done ? nil : fields["listID"]?.stringValue, chatID: fields["chatID"]?.stringValue
        )
        let links = (fields["links"]?.objectValue ?? [:]).compactMap { ref, value -> NotebookTaskLink? in
            guard let target = NotebookTaskLink.Target(ref: ref), let added = date(value["addedAt"]) else { return nil }
            return NotebookTaskLink(taskID: card.id, target: target, addedAt: added)
        }.sorted { ($0.addedAt, $0.target.ref) < ($1.addedAt, $1.target.ref) }
        return (card, fields["orderKey"]?.stringValue, links)
    }

    static func list(_ list: NotebookTaskList) -> SyncJSON {
        .object(["title": .string(list.title), "orderKey": .string(list.orderKey), "createdAt": time(list.createdAt)])
    }

    static func date(_ value: SyncJSON?) -> Date? {
        value?.int64Value.map(SyncTime.date(milliseconds:))
    }

    static func time(_ date: Date?) -> SyncJSON {
        date.map { SyncJSON(SyncTime.milliseconds($0)) } ?? .null
    }
}

struct MobileBoardLinkOption: Identifiable, Sendable {
    let target: NotebookTaskLink.Target
    let title: String

    var id: NotebookTaskLink.Target { target }

    var symbol: String {
        switch target {
        case .chat: return "bubble"
        case .page: return "doc.text"
        case .source: return "book"
        }
    }

    var route: MobileShellRoute {
        switch target {
        case .chat(let id): return .savedChat(sessionID: id, title: title)
        case .page(let id): return .page(id)
        case .source(let id): return .source(id, notebookID: nil)
        }
    }
}

extension MobileWrite {
    func boardLinkOptions() throws -> [MobileBoardLinkOption] {
        var options: [MobileBoardLinkOption] = []
        try connection.query("SELECT id, title FROM m_sources WHERE status IS NOT 'archived' AND COALESCE(merged_into, '') = ''", []) { row in
            if let id = row.text(0), let title = row.text(1) {
                options.append(MobileBoardLinkOption(target: .source(id), title: title))
            }
        }
        try connection.query("SELECT id, title FROM m_chats WHERE zone_key = ?", [.text(Self.libraryKey)]) { row in
            if let id = row.text(0), let title = row.text(1) {
                options.append(MobileBoardLinkOption(target: .chat(id), title: title))
            }
        }
        options += try MobileSpaceReadModel.pages(in: replica).filter { !$0.isTrashed && !$0.isHidden }.map {
            MobileBoardLinkOption(target: .page($0.id), title: $0.title)
        }
        var seen = Set<NotebookTaskLink.Target>()
        return options.filter { seen.insert($0.id).inserted }.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
    }
}
