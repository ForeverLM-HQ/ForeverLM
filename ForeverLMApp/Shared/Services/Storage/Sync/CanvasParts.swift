import Foundation

// MARK: - A canvas too large for one record

/// A large canvas's layout, spread over several records.
///
/// A canvas is one row, `map.layout.<id>` (`KnowledgeMapLayout`), and its Setting may hold at most
/// `SyncSchema.Limits.payloadMaxBytes`: about 5,000 cards. A canvas that would pass it is **spread out**:
///
/// - `map.layout.<id>` holds only the canvas's own marks (its name, when it was made, its Trash and
///   notebook marks) in a layout of `headVersion`, with no entries. An app or server from before this
///   form reads a later version as unreadable and leaves it alone. One that writes a whole layout over
///   it takes nothing away: entries are merged by their times, and the next app that knows the form
///   spreads the canvas out again.
/// - `map.layoutPart.<id>.<nn>`, `count` of them, hold the entries: each is an ordinary layout with the
///   cards, regions, arrows and removals whose key falls in that part (`part(of:)`). An edit sends the
///   one part it touched. A part with nothing in it is not written.
///
/// Whoever reads a canvas merges the head and every part (`KnowledgeMapLayout.merged`), in any order.
/// `schema/vectors/canvas-parts.json` holds the keys' parts for every client that writes them.
///
/// On this Mac the row `map.layout.<id>` always holds the whole layout, in the form it always had, and
/// everything that shows or edits a canvas reads that one. The parts are rows beside it, kept in step
/// with it (`settle`), so the outbox sends each like any Setting. A canvas is spread out exactly when it
/// has part rows. A canvas shared through a space keeps its one record there (`SharedCanvases`).
enum CanvasParts {
    static let count = 32
    /// The version of the layout in `map.layout.<id>` once the entries are in the parts.
    static let headVersion = 2

    /// Whether this build spreads a canvas out by itself when it grows past `spreadsAboveBytes`. Off
    /// until every client in use reads the form; reading it, and editing a canvas that has it, are
    /// always on.
    static let spreadsLargeCanvases = false
    static let spreadsAboveBytes = SyncSchema.Limits.payloadMaxBytes / 4 * 3
    /// From here a canvas that still has one record is named as nearly full.
    static let nearlyFullBytes = SyncSchema.Limits.payloadMaxBytes / 8 * 7

    private static let setting = SyncRecordType.setting.rawValue
    private static let libraryZoneKey = ReplicaZone.key(database: .private, zoneName: SyncZone.library.rawValue)
    /// `ck_engine_state`: a canvas whose parts have to reach iCloud before its head may say so.
    private static let unsettledScope = "canvasParts.unsettled."

    // MARK: Keys

    static func key(_ canvasID: String, _ part: Int) -> String {
        Prefs.Families.mapLayoutPart.name(canvasID + "." + (part < 10 ? "0" : "") + String(part))
    }

    static func parse(_ key: String) -> (canvasID: String, part: Int)? {
        let prefix = Prefs.Families.mapLayoutPart.prefix
        guard key.hasPrefix(prefix) else { return nil }
        let rest = key.dropFirst(prefix.count)
        guard let dot = rest.lastIndex(of: "."), dot != rest.startIndex else { return nil }
        let digits = rest[rest.index(after: dot)...]
        guard digits.count == 2, let part = Int(digits), (0..<count).contains(part) else { return nil }
        return (String(rest[..<dot]), part)
    }

    /// The part an entry is in, by its key in `KnowledgeMapLayout.removed` (`p:<ref>`, `r:<id>`,
    /// `e:<id>`), so a removal stays with what it removed: FNV-1a, 32 bits, over the key's UTF-8.
    static func part(of entryKey: String) -> Int {
        var hash: UInt32 = 2_166_136_261
        for byte in entryKey.utf8 { hash = (hash ^ UInt32(byte)) &* 16_777_619 }
        return Int(hash % UInt32(count))
    }

    // MARK: The two forms

    /// The entries of a layout, by part.
    static func parts(of layout: KnowledgeMapLayout) -> [KnowledgeMapLayout] {
        var parts = [KnowledgeMapLayout](repeating: KnowledgeMapLayout(), count: count)
        for (ref, entry) in layout.placements { parts[part(of: "p:" + ref)].placements[ref] = entry }
        for (id, entry) in layout.regions { parts[part(of: "r:" + id)].regions[id] = entry }
        for (id, entry) in layout.edges { parts[part(of: "e:" + id)].edges[id] = entry }
        for (key, at) in layout.removed { parts[part(of: key)].removed[key] = at }
        return parts
    }

    /// The entries of a canvas's parts, together. An entry is in one part only.
    private static func joined(_ parts: some Sequence<KnowledgeMapLayout>) -> KnowledgeMapLayout {
        var joined = KnowledgeMapLayout()
        for part in parts {
            joined.placements.merge(part.placements) { $0.at >= $1.at ? $0 : $1 }
            joined.regions.merge(part.regions) { $0.at >= $1.at ? $0 : $1 }
            joined.edges.merge(part.edges) { $0.at >= $1.at ? $0 : $1 }
            joined.removed.merge(part.removed) { max($0, $1) }
        }
        return joined
    }

    /// The canvas's own marks, as `map.layout.<id>` holds them once it is spread out.
    static func head(of layout: KnowledgeMapLayout) -> KnowledgeMapLayout {
        var head = KnowledgeMapLayout()
        head.version = headVersion
        head.name = layout.name
        head.created = layout.created
        head.trash = layout.trash
        head.notebook = layout.notebook
        return head
    }

    /// A stored or received `map.layout.<id>` of either form, as a layout this app works with, and
    /// whether it was a head.
    static func read(_ value: Any?) -> (layout: KnowledgeMapLayout, isHead: Bool)? {
        if let layout = KnowledgeMapLayout(preferenceValue: value) { return (layout, false) }
        guard let text = value as? String, var layout = try? JSONDecoder().decode(KnowledgeMapLayout.self, from: Data(text.utf8)),
              layout.version == headVersion else { return nil }
        layout.version = KnowledgeMapLayout.currentVersion
        return (layout, true)
    }

    // MARK: Rows

    private static func stored(_ key: String, _ connection: SQLiteConnection) throws -> (layout: KnowledgeMapLayout, isHead: Bool, updatedAt: Double)? {
        guard let row = try SettingRow.load(key, connection: connection),
              let found = read(PreferenceStore.decodePlist(row.valueXML)) else { return nil }
        return (found.layout, found.isHead, row.updatedAt)
    }

    private static func write(_ layout: KnowledgeMapLayout, to key: String, updatedAt: Double, _ connection: SQLiteConnection) throws {
        guard let xml = PreferenceStore.encodePlist(layout.preferenceValue) else { return }
        try connection.execute("""
            INSERT INTO user_preferences (key, value, updated_at) VALUES (?, ?, ?)
            ON CONFLICT(key) DO UPDATE SET value = excluded.value, updated_at = excluded.updated_at
        """, [.text(key), .text(xml), .real(updatedAt)])
    }

    /// The bounds of a canvas's part keys: "/" follows "." in ASCII.
    private static func bounds(_ canvasID: String) -> [SQLiteValue] {
        let stem = Prefs.Families.mapLayoutPart.name(canvasID)
        return [.text(stem + "."), .text(stem + "/")]
    }

    /// Whether the canvas is spread out: it has part rows.
    static func isSpread(_ canvasID: String, connection: SQLiteConnection) throws -> Bool {
        try connection.scalarInteger("SELECT EXISTS(SELECT 1 FROM user_preferences WHERE key >= ? AND key < ?)", bounds(canvasID)) == 1
    }

    /// The part rows of a canvas that is gone go with it.
    static func removeParts(_ canvasID: String, connection: SQLiteConnection) throws {
        guard try isSpread(canvasID, connection: connection) else { return }
        try connection.execute("DELETE FROM user_preferences WHERE key >= ? AND key < ?", bounds(canvasID))
        try ReplicaStore(connection: connection).setEngineState(unsettledScope + canvasID, nil)
    }

    private static func partRows(_ canvasID: String, _ connection: SQLiteConnection) throws -> [Int: KnowledgeMapLayout] {
        var texts: [Int: String] = [:]
        try connection.query("SELECT key, value FROM user_preferences WHERE key >= ? AND key < ?", bounds(canvasID)) { row in
            guard let key = row.text(0), let part = parse(key)?.part else { return }
            texts[part] = row.text(1)
        }
        return texts.compactMapValues { KnowledgeMapLayout(preferenceValue: PreferenceStore.decodePlist($0)) }
    }

    private static func isShared(_ canvasID: String, _ connection: SQLiteConnection) throws -> Bool {
        try SharedCanvases.zoneKey(ofLayoutKey: SharedCanvases.layoutKey(canvasID), connection: connection) != nil
    }

    // MARK: Keeping the parts in step

    /// After the canvas's row was written: its parts say the same, and those that changed are sent.
    ///
    /// The parts may hold what the row does not (another device's edit applied while this write was on
    /// its way from `UserDefaults`), so the row takes that in first. `replacing` leaves it out, for a
    /// canvas whose parts were not kept while it was shared.
    static func settle(_ canvasID: String, replacing: Bool = false, now: Date = Date(), connection: SQLiteConnection) throws {
        let layoutKey = SharedCanvases.layoutKey(canvasID)
        guard try isSpread(canvasID, connection: connection), try !isShared(canvasID, connection), let row = try stored(layoutKey, connection) else { return }
        let held = try partRows(canvasID, connection)
        let whole = replacing ? row.layout : row.layout.merged(with: joined(held.values))
        if whole != row.layout || row.isHead { try write(whole, to: layoutKey, updatedAt: row.updatedAt, connection) }
        let seconds = now.timeIntervalSince1970
        for (index, part) in parts(of: whole.pruned(now: seconds)).enumerated() where part != (held[index] ?? KnowledgeMapLayout()).pruned(now: seconds) {
            try write(part, to: key(canvasID, index), updatedAt: now.timeIntervalSinceReferenceDate, connection)
            // Written under the apply guard, a row queues nothing by itself.
            try SharedCanvases.send(layoutKey: key(canvasID, index), at: now, connection: connection)
        }
    }

    /// Spreads the canvas out. Its row stays as it is; its parts go out first, and its head once iCloud
    /// has them (`finishSpreading`), so nobody reads a canvas that is half there.
    static func spread(_ canvasID: String, now: Date = Date(), connection: SQLiteConnection) throws {
        guard try !isSpread(canvasID, connection: connection), try !isShared(canvasID, connection),
              let row = try stored(SharedCanvases.layoutKey(canvasID), connection), !row.isHead else { return }
        try markSpread(canvasID, now: now, connection)
        try settle(canvasID, now: now, connection: connection)
    }

    /// The first part row, empty, which makes the canvas a spread one; nothing is sent for it.
    private static func markSpread(_ canvasID: String, now: Date, _ connection: SQLiteConnection) throws {
        guard try !isSpread(canvasID, connection: connection) else { return }
        try write(KnowledgeMapLayout(), to: key(canvasID, 0), updatedAt: now.timeIntervalSinceReferenceDate, connection)
        try ReplicaStore(connection: connection).setEngineState(unsettledScope + canvasID, Data([1]), now: now)
    }

    /// Whether the canvas's record is so large that it is spread out before it stops fitting.
    static func isLarge(_ row: SettingRow, above limit: Int = spreadsAboveBytes) -> Bool {
        guard row.valueXML.utf8.count > limit, let compressed = try? SyncGzip.compress(Data(row.valueXML.utf8)) else { return false }
        return compressed.count > limit
    }

    // MARK: What is sent

    /// `map.layout.<id>` as it is sent. For a spread canvas that is its head, once every part it needs is
    /// in iCloud; until then what iCloud holds stands, and nil when it holds nothing.
    static func outgoing(_ row: SettingRow, canvasID: String, connection: SQLiteConnection) throws -> SettingRow? {
        guard try isSpread(canvasID, connection: connection),
              let whole = read(PreferenceStore.decodePlist(row.valueXML))?.layout else { return row }
        let marks = head(of: whole)
        let held = try ReplicaStore(connection: connection).record(zoneKey: libraryZoneKey, recordType: setting, wireID: row.key)
            .flatMap { try? SyncEnvelope(storedPayload: $0.payload) }
        let heldValue = held?.fields["value"].flatMap(SettingValueCodec.plist)
        /// What iCloud holds, exactly, so there is nothing to send.
        var standing: SettingRow? {
            guard let heldValue, let xml = PreferenceStore.encodePlist(heldValue) else { return nil }
            let editedAt = held?.fields["editedAt"]?.int64Value.map { SyncTime.cocoaSeconds(milliseconds: $0) }
            return SettingRow(key: row.key, valueXML: xml, updatedAt: editedAt ?? row.updatedAt)
        }
        if let found = read(heldValue), found.isHead {
            // Every edit of an entry dirties this row; only a mark changes its head.
            if head(of: found.layout) == marks { return standing }
        } else if try !partsArrived(whole, canvasID: canvasID, connection) {
            return standing
        }
        guard let xml = PreferenceStore.encodePlist(marks.preferenceValue) else { return nil }
        return SettingRow(key: row.key, valueXML: xml, updatedAt: row.updatedAt)
    }

    /// Whether iCloud holds a record for every part that has something in it.
    private static func partsArrived(_ whole: KnowledgeMapLayout, canvasID: String, _ connection: SQLiteConnection) throws -> Bool {
        let replica = ReplicaStore(connection: connection)
        for (index, part) in parts(of: whole.pruned(now: Date().timeIntervalSince1970)).enumerated() where part != KnowledgeMapLayout() {
            guard let record = try replica.record(zoneKey: libraryZoneKey, recordType: setting, wireID: key(canvasID, index)),
                  let envelope = try? SyncEnvelope(storedPayload: record.payload),
                  !(envelope.fields["value"] ?? .null).isNull else { return false }
        }
        return true
    }

    // MARK: What arrives

    /// An inbound `map.layout.<id>` of `Library`, merged into the canvas's row whichever form it has.
    /// What this Mac holds and the record does not goes back out. False for a value that is no layout.
    static func applyLayout(_ value: Any, canvasID: String, editedAt: Double, now: Date = Date(), connection: SQLiteConnection) throws -> Bool {
        guard let incoming = read(value) else { return false }
        let layoutKey = SharedCanvases.layoutKey(canvasID)
        let held = try stored(layoutKey, connection)
        var whole = held?.layout.merged(with: incoming.layout) ?? incoming.layout
        if incoming.isHead {
            try markSpread(canvasID, now: now, connection)
            // Parts that arrived before the canvas they belong to.
            if held == nil || held?.isHead == true { whole = whole.merged(with: joined(try partRows(canvasID, connection).values)) }
        }
        if held == nil || held?.isHead == true || whole != held?.layout {
            try write(whole, to: layoutKey, updatedAt: max(editedAt, held?.updatedAt ?? editedAt), connection)
        }
        let seconds = now.timeIntervalSince1970
        let sendsBack: Bool
        if incoming.isHead {
            sendsBack = head(of: whole) != head(of: incoming.layout)
        } else if try isSpread(canvasID, connection: connection) {
            // An app that does not know the form wrote the canvas whole.
            try settle(canvasID, now: now, connection: connection)
            sendsBack = true
        } else {
            // A removal old enough to be forgotten on one side is no difference worth sending.
            sendsBack = whole.pruned(now: seconds) != incoming.layout.pruned(now: seconds)
        }
        if sendsBack { try SharedCanvases.send(layoutKey: layoutKey, at: now, connection: connection) }
        return true
    }

    /// An inbound part, merged into its row and into the canvas's. A part of a canvas that has not
    /// arrived waits in its row.
    static func applyPart(_ value: Any?, canvasID: String, part: Int, editedAt: Double, now: Date = Date(), connection: SQLiteConnection) throws {
        let partKey = key(canvasID, part)
        guard let value else {
            // The canvas was deleted; its own record says so. A canvas still here writes the part again.
            try connection.execute("DELETE FROM user_preferences WHERE key = ?", [.text(partKey)])
            return
        }
        guard let incoming = KnowledgeMapLayout(preferenceValue: value) else { return }
        let layoutKey = SharedCanvases.layoutKey(canvasID)
        guard let held = try stored(layoutKey, connection) else {
            let merged = try stored(partKey, connection)?.layout.merged(with: incoming) ?? incoming
            try write(merged, to: partKey, updatedAt: editedAt, connection)
            return
        }
        // The parts of a canvas this Mac still has whole: its head is on the way.
        if try !isShared(canvasID, connection) { try markSpread(canvasID, now: now, connection) }
        let whole = held.layout.merged(with: incoming)
        if whole != held.layout || held.isHead { try write(whole, to: layoutKey, updatedAt: max(editedAt, held.updatedAt), connection) }
        if try isShared(canvasID, connection) {
            try write(incoming, to: partKey, updatedAt: editedAt, connection)
            if whole != held.layout { try SharedCanvases.send(layoutKey: layoutKey, at: now, connection: connection) }
            return
        }
        let seconds = now.timeIntervalSince1970
        let mine = parts(of: whole.pruned(now: seconds))[part]
        try write(mine, to: partKey, updatedAt: editedAt, connection)
        if mine != incoming.pruned(now: seconds) { try SharedCanvases.send(layoutKey: partKey, at: now, connection: connection) }
    }

    // MARK: Between rounds

    /// Before each pass that sends: a canvas that became spread gets its remaining parts and, once they
    /// are all in iCloud, its head; and a canvas iCloud refused as too large is spread out, in a build
    /// that does so.
    static func finishSpreading(spreadsLarge: Bool = spreadsLargeCanvases, now: Date = Date(), store: KnowledgeStore) throws {
        if spreadsLarge, try store.scalarInteger("SELECT EXISTS(SELECT 1 FROM ck_quarantine WHERE reason = ?)", [.text(OutboxFeeder.payloadTooLargeReason)]) == 1 {
            for canvas in try large(connection: store) where canvas.hasStopped && !canvas.isShared {
                try store.inDerivationTransaction { try spread(canvas.id, now: now, connection: $0) }
            }
        }
        var unsettled: [String] = []
        try store.query("SELECT scope FROM ck_engine_state WHERE substr(scope, 1, ?) = ?", [.integer(Int64(unsettledScope.count)), .text(unsettledScope)]) { row in
            if let scope = row.text(0) { unsettled.append(String(scope.dropFirst(unsettledScope.count))) }
        }
        for canvasID in unsettled {
            try store.inDerivationTransaction { store in
                guard let row = try stored(SharedCanvases.layoutKey(canvasID), store) else {
                    try ReplicaStore(connection: store).setEngineState(unsettledScope + canvasID, nil)
                    return
                }
                guard try !isShared(canvasID, store) else { return }
                try settle(canvasID, now: now, connection: store)
                guard try partsArrived(row.layout, canvasID: canvasID, store) else { return }
                try SharedCanvases.send(layoutKey: SharedCanvases.layoutKey(canvasID), at: now, connection: store)
                try ReplicaStore(connection: store).setEngineState(unsettledScope + canvasID, nil)
            }
        }
    }

    /// After an update from an app that did not know the form: the parts it kept unread are read, so a
    /// canvas it showed as empty is whole again. Nothing to do on any other launch.
    static func adopt(store: KnowledgeStore, registry: ProjectionRegistry = KnowledgeStore.projectionRegistry) throws {
        let prefix = Prefs.Families.mapLayoutPart.prefix
        var known: Set<String> = []
        try store.query(
            "SELECT wire_id FROM ck_records WHERE zone_key = ? AND record_type = ? AND wire_id >= ? AND wire_id < ?",
            [.text(libraryZoneKey), .text(setting), .text(prefix), .text(String(prefix.dropLast()) + "/")]
        ) { row in
            if let canvasID = row.text(0).flatMap(parse)?.canvasID { known.insert(canvasID) }
        }
        for canvasID in known.sorted() {
            // A canvas with no row was deleted here.
            guard try !isSpread(canvasID, connection: store), try SettingRow.load(SharedCanvases.layoutKey(canvasID), connection: store) != nil else { continue }
            try store.replica.apply { replica in
                let projections = ProjectionApply(store: store, registry: registry)
                let wireIDs = [SharedCanvases.layoutKey(canvasID)] + (0..<count).map { key(canvasID, $0) }
                for wireID in wireIDs {
                    guard let record = try replica.record(zoneKey: libraryZoneKey, recordType: setting, wireID: wireID),
                          let envelope = try? SyncEnvelope(storedPayload: record.payload), !(envelope.fields["value"] ?? .null).isNull else { continue }
                    try projections.project(record)
                }
            }
        }
    }

    // MARK: A canvas that does not fit

    /// A canvas with one record that is nearly full, or too large to send.
    struct Large: Equatable, Sendable, Identifiable {
        let id: String
        let name: String
        /// Whether its changes no longer reach iCloud.
        let hasStopped: Bool
        let isShared: Bool

        var title: String { hasStopped ? "“\(name)” is too large to sync" : "“\(name)” is almost too large to sync" }

        var advice: String {
            hasStopped
                ? "Its latest changes are only on this Mac. Move some of its cards to another canvas, and it syncs again."
                : "Once it is full, its changes stay on this Mac. Put new cards on another canvas, or move some there."
        }
    }

    /// The canvases whose record is too large to send, then those nearly there, each by name.
    static func large(connection: SQLiteConnection) throws -> [Large] {
        var found: [String: (stopped: Bool, shared: Bool)] = [:]
        func note(zoneKey: String, wireID: String, stopped: Bool) throws {
            let shared = wireID == SharedCanvases.layoutWireKey
            guard let id = try (shared ? SharedCanvases.canvasID(zoneKey: zoneKey, connection: connection) : KnowledgeMap.mapID(fromLayoutKey: wireID)) else { return }
            if !stopped, found[id] != nil { return }
            // The Library copy of a canvas that is shared by now is kept, and no longer sent.
            if !shared, try isShared(id, connection) { return }
            found[id] = (stopped, shared)
        }
        var parked: [(zoneKey: String, wireID: String)] = []
        try connection.query(
            "SELECT zone_key, payload FROM ck_quarantine WHERE reason = ? AND record_type = ?",
            [.text(OutboxFeeder.payloadTooLargeReason), .text(setting)]
        ) { row in
            guard let zoneKey = row.text(0), let payload = row.blob(1), let envelope = try? SyncEnvelope(storedPayload: payload) else { return }
            parked.append((zoneKey, envelope.id))
        }
        for record in parked { try note(zoneKey: record.zoneKey, wireID: record.wireID, stopped: true) }
        var full: [(zoneKey: String, wireID: String)] = []
        let layouts = Prefs.Families.mapLayout.prefix
        try connection.query("""
            SELECT r.zone_key, r.wire_id FROM ck_zones z JOIN ck_records r ON r.zone_key = z.zone_key
            WHERE r.record_type = ? AND ((r.wire_id >= ? AND r.wire_id < ?) OR r.wire_id = ?) AND length(r.payload) > ?
        """, [.text(setting), .text(layouts), .text(String(layouts.dropLast()) + "/"), .text(SharedCanvases.layoutWireKey), .integer(Int64(nearlyFullBytes))]) { row in
            if let zoneKey = row.text(0), let wireID = row.text(1) { full.append((zoneKey, wireID)) }
        }
        for record in full { try note(zoneKey: record.zoneKey, wireID: record.wireID, stopped: false) }
        return try found.compactMap { id, state in
            guard let row = try stored(SharedCanvases.layoutKey(id), connection) else { return nil }
            return Large(id: id, name: KnowledgeMapCanvas(id: id, layout: row.layout).name, hasStopped: state.stopped, isShared: state.shared)
        }.sorted { ($0.hasStopped ? 0 : 1, $0.name, $0.id) < ($1.hasStopped ? 0 : 1, $1.name, $1.id) }
    }
}
