import Foundation

// MARK: - A canvas shared with other people (docs-site/teams.md, "Share a canvas")

/// What a card of a shared canvas says, as its space keeps it (`canvas.card.<ref>`): a member whose
/// library does not hold the source, page or Idea behind the card draws it from this.
struct SharedCanvasCard: Codable, Equatable, Sendable {
    var node: KnowledgeMapNode
    /// A site's figure or slide: what its card and its details read.
    var figure: KnowledgeMapFigureCard?
    /// The picture's width over its height, for a figure or a picture.
    var aspect: Double?
    /// The source's address on the web, which opens for a member who does not hold it.
    var url: String?
    /// An Idea's own words, so an edit another member makes to it reaches the Idea itself.
    var idea: Words?
    /// When it was written, in seconds since 1970, and by whom (an iCloud user's record name).
    var at: Double
    var by: String
    /// The member whose library holds it. An Idea reworded by somebody else is still its holder's.
    var from: String?

    struct Words: Codable, Equatable, Sendable {
        var title: String
        var notes: String
    }

    /// `node` as the other members may see it: what the card itself shows, and nothing of the
    /// learner's own about it (their notebooks, chats, highlights and read marks).
    init(node: KnowledgeMapNode, figure: KnowledgeMapFigureCard? = nil, aspect: Double? = nil, url: String? = nil, idea: Words? = nil,
         at: Double, by: String, from: String? = nil) {
        var shown = node
        if node.kind != "idea" { shown.detail = [] }
        shown.shore = ""
        shown.group = nil
        shown.groupTitle = nil
        shown.read = nil
        shown.faces = nil
        shown.live = nil
        self.node = shown
        var card = figure
        card?.isDue = false
        self.figure = card
        self.aspect = aspect
        self.url = url
        self.idea = idea
        self.at = at
        self.by = by
        self.from = from ?? by
    }

    /// Who may be asked for it: the member it came from.
    var holder: String { from ?? by }

    /// Whether the two say the same, whoever wrote them and when.
    func saysTheSame(as other: SharedCanvasCard) -> Bool {
        node == other.node && figure == other.figure && aspect == other.aspect && url == other.url && idea == other.idea
    }
}

/// The picture a card of a shared canvas shows (`canvas.picture.<ref>`).
struct SharedCanvasPicture: Codable, Equatable, Sendable {
    /// A data URL (JPEG or PNG) of at most `limit` characters.
    var data: String
    /// What it is a picture of: it changes when the figure or page does.
    var version: String
    var by: String

    static let limit = 400_000
}

/// How a canvas is shared on this Mac (`StorageService.sharedCanvasStates`).
struct SharedCanvasState: Equatable, Sendable {
    let spaceID: String
    let zoneKey: String
    /// This account shares it; false for a canvas someone shared with this account.
    let isOwner: Bool
    /// False for a canvas shared with this account to look at only.
    let canEdit: Bool
    /// Who shares it, for a canvas shared with this account.
    let ownerName: String?
    /// This account's own iCloud user, whose cards are its own to rewrite.
    let personID: String
}

/// What a canvas's page needs to join its live room (`window.knowledgeMap.liveJoin`).
struct SharedCanvasRoom: Encodable, Equatable, Sendable {
    struct Person: Encodable, Equatable, Sendable {
        var id: String
        var name: String
    }

    var spaceKey: String
    var roomName: String
    var relayURL: String = ArtifactLivePage.relayURL
    var me: Person
}

/// Someone else who has the shared canvas open now, as its page reports them.
struct SharedCanvasPerson: Decodable, Identifiable, Equatable, Sendable {
    var id: String
    var name: String
    /// `#RRGGBB`: their pointer's color on the plane.
    var color: String
}

/// A canvas's space (kind `canvas`, `primaryID` the canvas): the layout every member edits, and what
/// its cards say and show.
///
/// The layout is the canvas's own row, `map.layout.<canvasID>`: while the canvas is shared its
/// `ck_identity` row names the space's zone and `canvas.layout`, so the feeder sends the row there and
/// not into `Library`, and an inbound one is merged into it entry by entry. A member keeps it under an
/// id of its own (`shared-<spaceID>`): the owner's canvas id, which every library may hold for a canvas
/// of its own (the first canvas), never names a row on another account's Mac. Trash and the notebook a
/// canvas is listed in are each member's own and stay out of the space.
///
/// Cards and pictures have no rows: they are read from the replica and written as patches.
enum SharedCanvases {
    static let spaceKind = "canvas"
    /// An invitation to a canvas was accepted here; the object is the canvas's id in this library.
    static let didAcceptInvitation = Notification.Name("foreverlm.sharedCanvas.didAcceptInvitation")
    static let layoutWireKey = "canvas.layout"
    static let cardPrefix = "canvas.card."
    static let picturePrefix = "canvas.picture."
    static let memberIDPrefix = "shared-"

    private static let setting = SyncRecordType.setting.rawValue

    static func layoutKey(_ canvasID: String) -> String { Prefs.Families.mapLayout.name(canvasID) }

    static func memberCanvasID(spaceID: String) -> String { memberIDPrefix + spaceID }

    /// The live room of a canvas: the same name for every member.
    static func roomName(spaceID: String) -> String { "canvas:" + spaceID }

    /// The id this Mac keeps the canvas of `zoneKey` under; nil when the zone is no canvas's space.
    static func canvasID(zoneKey: String, connection: SQLiteConnection) throws -> String? {
        let replica = ReplicaStore(connection: connection)
        guard case .space(let spaceID)? = ProjectionZones.zone(ofKey: zoneKey), let zone = try replica.zone(key: zoneKey),
              let root = try replica.record(zoneKey: zoneKey, recordName: SyncSchema.rootRecordName),
              let envelope = try? SyncEnvelope(storedPayload: root.payload), envelope.fields["kind"]?.stringValue == spaceKind
        else { return nil }
        guard zone.database == .private else { return memberCanvasID(spaceID: spaceID) }
        return envelope.fields["primaryID"]?.stringValue.flatMap { $0.isEmpty ? nil : $0 }
    }

    /// The zone the canvas's layout row is shared through, when it is.
    static func zoneKey(ofLayoutKey key: String, connection: SQLiteConnection) throws -> String? {
        try connection.scalarText(
            "SELECT zone_key FROM ck_identity WHERE record_type = ? AND local_id = ? AND wire_id = ? ORDER BY zone_key LIMIT 1",
            [.text(setting), .text(key), .text(layoutWireKey)]
        )
    }

    // MARK: The layout

    /// Files the owner's canvas in its space: from here its row is sent there.
    static func file(canvasID: String, zoneKey: String, at date: Date = Date(), store: KnowledgeStore) throws {
        try store.inDerivationTransaction { store in
            try store.recordIdentity(zoneKey: zoneKey, recordType: setting, wireID: layoutWireKey, localID: layoutKey(canvasID))
            try send(layoutKey: layoutKey(canvasID), at: date, connection: store)
        }
    }

    /// Hands the layout row to the outbox as it stands; the feeder sends it where its identity says,
    /// and nothing when the record there already says the same.
    static func send(layoutKey: String, at date: Date = Date(), connection: SQLiteConnection) throws {
        try connection.execute("""
            INSERT INTO ck_outbox_fields (source_table, local_key, column, dirty_at) VALUES ('user_preferences', ?, '__row', ?)
            ON CONFLICT(source_table, local_key, column) DO UPDATE SET dirty_at = excluded.dirty_at
        """, [.text(layoutKey), .real(date.timeIntervalSinceReferenceDate)])
    }

    /// An inbound `canvas.layout`, merged into the canvas's row. What this Mac holds and the record does
    /// not goes back to the space, from a member who may write.
    static func applyLayout(_ envelope: SyncEnvelope, zoneKey: String, connection: SQLiteConnection) throws {
        guard let canvasID = try canvasID(zoneKey: zoneKey, connection: connection) else { return }
        if (envelope.fields["value"] ?? .null).isNull {
            // Emptied by a Mac that lost its row: a member who still has the canvas puts it back.
            let key = layoutKey(canvasID)
            if try storedLayout(key, connection: connection) != nil, try DocSpaces.canWrite(zoneKey: zoneKey, connection: connection) {
                try send(layoutKey: key, connection: connection)
            }
            return
        }
        guard let value = SettingValueCodec.plist(envelope.fields["value"] ?? .null),
              let incoming = KnowledgeMapLayout(preferenceValue: value)?.withoutOwnMarks else { return }
        let key = layoutKey(canvasID)
        let merged = try merge(incoming, into: key, editedAt: envelope.fields["editedAt"], connection: connection)
        try connection.recordIdentity(zoneKey: zoneKey, recordType: setting, wireID: layoutWireKey, localID: key)
        // A removal old enough to be forgotten on one side is no difference worth sending.
        let now = Date().timeIntervalSince1970
        if merged.withoutOwnMarks.pruned(now: now) != incoming.pruned(now: now), try DocSpaces.canWrite(zoneKey: zoneKey, connection: connection) {
            try send(layoutKey: key, connection: connection)
        }
    }

    /// An inbound `map.layout.<id>` of `Library` for a canvas this account shares (an edit made there
    /// before it was shared, or by a client that knows no shared canvases): merged into the row and sent
    /// on to the space. False when the canvas is not shared, and the caller applies it as any Setting.
    static func applyLibraryLayout(_ value: SyncJSON, key: String, editedAt: SyncJSON?, connection: SQLiteConnection) throws -> Bool {
        guard KnowledgeMap.mapID(fromLayoutKey: key) != nil, try zoneKey(ofLayoutKey: key, connection: connection) != nil else { return false }
        // The head of a canvas that was spread out before it was shared is read as well (`CanvasParts`).
        guard let plist = SettingValueCodec.plist(value), let incoming = CanvasParts.read(plist)?.layout else { return true }
        let before = try storedLayout(key, connection: connection)
        if try merge(incoming, into: key, editedAt: editedAt, connection: connection) != before {
            try send(layoutKey: key, connection: connection)
        }
        return true
    }

    private static func storedLayout(_ key: String, connection: SQLiteConnection) throws -> KnowledgeMapLayout? {
        try SettingRow.load(key, connection: connection).flatMap { KnowledgeMapLayout(preferenceValue: PreferenceStore.decodePlist($0.valueXML)) }
    }

    private static func merge(_ incoming: KnowledgeMapLayout, into key: String, editedAt: SyncJSON?, connection: SQLiteConnection) throws -> KnowledgeMapLayout {
        let held = try storedLayout(key, connection: connection)
        let merged = held?.merged(with: incoming) ?? incoming
        guard merged != held, let xml = PreferenceStore.encodePlist(merged.preferenceValue) else { return merged }
        let at = editedAt?.int64Value.map { SyncTime.cocoaSeconds(milliseconds: $0) } ?? Date().timeIntervalSinceReferenceDate
        try connection.execute("""
            INSERT INTO user_preferences (key, value, updated_at) VALUES (?, ?, ?)
            ON CONFLICT(key) DO UPDATE SET value = excluded.value, updated_at = excluded.updated_at
        """, [.text(key), .text(xml), .real(at)])
        return merged
    }

    /// The layout row as it is sent into the space: without what is this member's own, and dated by what
    /// is on the canvas, so putting it in Trash or in a notebook here sends nothing.
    static func outgoing(_ row: SettingRow) -> SettingRow? {
        guard let layout = KnowledgeMapLayout(preferenceValue: PreferenceStore.decodePlist(row.valueXML)),
              let xml = PreferenceStore.encodePlist(layout.withoutOwnMarks.preferenceValue) else { return nil }
        let written = layout.withoutOwnMarks.lastWrittenAt.map { Date(timeIntervalSince1970: $0).timeIntervalSinceReferenceDate }
        return SettingRow(key: layoutWireKey, valueXML: xml, updatedAt: written ?? row.updatedAt)
    }

    /// The space is going from this Mac. A canvas this account shares stays, its own again, and goes
    /// back to `Library`; one someone shared with this account goes with its space. Runs under the apply
    /// guard, before the space's identities are removed.
    static func forget(zoneKey: String, connection: SQLiteConnection) throws {
        guard let key = try connection.scalarText(
            "SELECT local_id FROM ck_identity WHERE zone_key = ? AND record_type = ? AND wire_id = ?",
            [.text(zoneKey), .text(setting), .text(layoutWireKey)]
        ) else { return }
        try connection.execute(
            "DELETE FROM ck_identity WHERE zone_key = ? AND record_type = ? AND wire_id = ?",
            [.text(zoneKey), .text(setting), .text(layoutWireKey)]
        )
        if try ReplicaStore(connection: connection).zone(key: zoneKey)?.database == .private {
            // Its parts, if it was spread out before it was shared, were not kept meanwhile.
            if let canvasID = KnowledgeMap.mapID(fromLayoutKey: key) { try CanvasParts.settle(canvasID, replacing: true, connection: connection) }
            try send(layoutKey: key, connection: connection)
        } else {
            try connection.execute("DELETE FROM user_preferences WHERE key = ?", [.text(key)])
            try connection.execute(
                "DELETE FROM ck_outbox_fields WHERE source_table = 'user_preferences' AND local_key = ?", [.text(key)]
            )
            InboundSettingRemovals.note(key)
        }
    }

    // MARK: Cards and pictures

    /// The string value of every Setting of the space under `prefix`, by what follows it: the replica's,
    /// with what this Mac wrote and has not sent yet over it.
    private static func values(prefix: String, zoneKey: String, connection: SQLiteConnection) throws -> [String: String] {
        var found: [String: String] = [:]
        try connection.query(
            "SELECT wire_id, payload FROM ck_records WHERE zone_key = ? AND record_type = ? AND substr(wire_id, 1, ?) = ?",
            [.text(zoneKey), .text(setting), .integer(Int64(prefix.count)), .text(prefix)]
        ) { row in
            guard let wireID = row.text(0), let payload = row.blob(1), let envelope = try? SyncEnvelope(storedPayload: payload),
                  let value = envelope.fields["value"].flatMap(SettingValueCodec.plist) as? String else { return }
            found[String(wireID.dropFirst(prefix.count))] = value
        }
        var pending: [String] = []
        try connection.query(
            "SELECT wire_id FROM ck_patches WHERE zone_key = ? AND record_type = ? AND substr(wire_id, 1, ?) = ?",
            [.text(zoneKey), .text(setting), .integer(Int64(prefix.count)), .text(prefix)]
        ) { row in
            if let wireID = row.text(0) { pending.append(wireID) }
        }
        for wireID in pending {
            guard let patch = try PendingPatch.load(zoneKey: zoneKey, type: setting, wireID: wireID, in: connection),
                  let value = patch.changes["value"].flatMap(SettingValueCodec.plist) as? String else { continue }
            found[String(wireID.dropFirst(prefix.count))] = value
        }
        return found
    }

    static func cards(zoneKey: String, connection: SQLiteConnection) throws -> [String: SharedCanvasCard] {
        try values(prefix: cardPrefix, zoneKey: zoneKey, connection: connection).compactMapValues(decode)
    }

    /// The pictures the space holds and `known` does not: `known` is what an earlier call returned as
    /// `stamps`, each picture's server version, so an open canvas reads each picture once.
    static func pictures(zoneKey: String, known: [String: Data], connection: SQLiteConnection) throws -> (pictures: [String: SharedCanvasPicture], stamps: [String: Data]) {
        var stamps: [String: Data] = [:]
        try connection.query(
            "SELECT wire_id, system_fields FROM ck_records WHERE zone_key = ? AND record_type = ? AND substr(wire_id, 1, ?) = ?",
            [.text(zoneKey), .text(setting), .integer(Int64(picturePrefix.count)), .text(picturePrefix)]
        ) { row in
            if let wireID = row.text(0) { stamps[String(wireID.dropFirst(picturePrefix.count))] = row.blob(1) ?? Data() }
        }
        let replica = ReplicaStore(connection: connection)
        var pictures: [String: SharedCanvasPicture] = [:]
        for (ref, stamp) in stamps where known[ref] != stamp {
            guard let record = try replica.record(zoneKey: zoneKey, recordType: setting, wireID: picturePrefix + ref),
                  let envelope = try? SyncEnvelope(storedPayload: record.payload),
                  let text = envelope.fields["value"].flatMap(SettingValueCodec.plist) as? String else { continue }
            pictures[ref] = decode(text)
        }
        return (pictures, stamps)
    }

    static func writeCards(_ cards: [String: SharedCanvasCard], zoneKey: String, at date: Date = Date(), store: KnowledgeStore) throws {
        try write(cards.compactMapValues(encode), prefix: cardPrefix, zoneKey: zoneKey, at: date, store: store)
    }

    static func writePictures(_ pictures: [String: SharedCanvasPicture], zoneKey: String, at date: Date = Date(), store: KnowledgeStore) throws {
        let fitting = pictures.filter { $0.value.data.count <= SharedCanvasPicture.limit }
        try write(fitting.compactMapValues(encode), prefix: picturePrefix, zoneKey: zoneKey, at: date, store: store)
    }

    static func decode<Value: Decodable>(_ text: String) -> Value? {
        try? JSONDecoder().decode(Value.self, from: Data(text.utf8))
    }

    static func encode(_ value: some Encodable) -> String? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return (try? encoder.encode(value)).map { String(decoding: $0, as: UTF8.self) }
    }

    /// Queues the Settings as patches (`MacPatchOutbox` sends them), each stamped later than what this
    /// Mac holds. Nothing for a member who may only look, a space that went, or before this Mac has a clock.
    private static func write(_ values: [String: String], prefix: String, zoneKey: String, at date: Date, store: KnowledgeStore) throws {
        guard !values.isEmpty, try DocSpaces.canWrite(zoneKey: zoneKey, connection: store),
              try ReplicaStore(connection: store).engineState(SpaceSync.StateScope.gone(zoneKey)) == nil else { return }
        try store.inDerivationTransaction { store in
            guard var clock = try store.loadStampClock() else { return }
            let now = SyncTime.milliseconds(date)
            let replica = ReplicaStore(connection: store)
            for (ref, text) in values.sorted(by: { $0.key < $1.key }) {
                let wireID = prefix + ref
                let held = try replica.record(zoneKey: zoneKey, recordType: setting, wireID: wireID).flatMap { try? SyncEnvelope(storedPayload: $0.payload) }
                var patch = try PendingPatch.load(zoneKey: zoneKey, type: setting, wireID: wireID, in: store)
                    ?? PendingPatch(changes: [:], stamps: [:], zoneKey: zoneKey, type: setting, wireID: wireID)
                var fields: [(name: String, policy: SyncPolicy, value: SyncJSON)] = [
                    ("value", .lastWriter, .object(["t": .string("string"), "v": .string(text)])),
                    ("editedAt", .maximum, SyncJSON(now)),
                ]
                if held?.fields["key"] == nil { fields.append(("key", .serverFirst, .string(wireID))) }
                for field in fields {
                    var seen: SyncStamp?
                    if case .value(let stamp)? = patch.stamps[field.name] ?? held?.stamps[field.name] { seen = stamp }
                    guard let stamp = clock.mint(field.policy, eventTime: now, seen: seen, now: now) else { return }
                    patch.changes[field.name] = field.value
                    patch.stamps[field.name] = .value(stamp)
                }
                try patch.save(in: store, now: date)
            }
            try store.saveStampClock(clock, now: date)
        }
    }
}

extension KnowledgeMapLayout {
    /// The layout without what is one member's own: whether the canvas is in their Trash, and the
    /// notebook they list it in.
    var withoutOwnMarks: KnowledgeMapLayout {
        var layout = self
        layout.trash = nil
        layout.notebook = nil
        return layout
    }

    func pruned(now: Double) -> KnowledgeMapLayout {
        var layout = self
        layout.pruneTombstones(now: now)
        return layout
    }

    /// Dates every entry written or removed since `before` later than the write it replaces. Another
    /// person's Mac may run ahead of this one, and a change made here after theirs has to win the merge.
    mutating func dateAfter(_ before: KnowledgeMapLayout) {
        let step = 0.001
        for (ref, entry) in placements where before.placements[ref] != entry {
            let last = max(before.placements[ref]?.at ?? 0, before.removed["p:" + ref] ?? 0)
            if entry.at <= last { placements[ref]?.at = last + step }
        }
        for (id, entry) in regions where before.regions[id] != entry {
            let last = max(before.regions[id]?.at ?? 0, before.removed["r:" + id] ?? 0)
            if entry.at <= last { regions[id]?.at = last + step }
        }
        for (id, entry) in edges where before.edges[id] != entry {
            let last = max(before.edges[id]?.at ?? 0, before.removed["e:" + id] ?? 0)
            if entry.at <= last { edges[id]?.at = last + step }
        }
        for (key, at) in removed where before.removed[key] != at {
            let id = String(key.dropFirst(2))
            let last: Double
            switch key.prefix(2) {
            case "p:": last = before.placements[id]?.at ?? 0
            case "r:": last = before.regions[id]?.at ?? 0
            default: last = before.edges[id]?.at ?? 0
            }
            if at <= last { removed[key] = last + step }
        }
    }

    /// The entries of this layout that `other` lacks or holds an older write of, and the removals it has
    /// not made: what sending to a copy that holds `other` takes. Nil when there is nothing.
    func changes(since other: KnowledgeMapLayout) -> KnowledgeMapLayout? {
        var delta = KnowledgeMapLayout()
        delta.version = version
        delta.placements = placements.filter { other.placements[$0.key] != $0.value }
        delta.regions = regions.filter { other.regions[$0.key] != $0.value }
        delta.edges = edges.filter { other.edges[$0.key] != $0.value }
        delta.removed = removed.filter { other.removed[$0.key] != $0.value }
        if name != other.name { delta.name = name }
        guard !delta.placements.isEmpty || !delta.regions.isEmpty || !delta.edges.isEmpty || !delta.removed.isEmpty || delta.name != nil
        else { return nil }
        return delta
    }
}
