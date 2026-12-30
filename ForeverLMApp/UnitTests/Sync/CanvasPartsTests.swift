import Foundation
import Testing
@testable import ForeverLM

/// A canvas too large for one record (`CanvasParts`): its entries go out in parts beside a head that holds
/// its marks, every client that knows the form reads both, one that does not can take nothing away, and a
/// canvas that still has one record is named before it stops fitting.
@Suite("Canvas parts", .serialized)
struct CanvasPartsTests {
    typealias F = NotebookSyncFixture

    static let mainKey = "map.layout.main"

    /// A canvas of `cards` slides in a grid, each written at its own time, as a real one is. The ids look
    /// like real ones and are the same in every run, so which part a card is in never changes.
    static func canvas(_ cards: Int, name: String = "Plan") -> KnowledgeMapLayout {
        var layout = KnowledgeMapLayout()
        layout.name = .init(text: name, at: 5)
        layout.created = 1
        let start = Date().timeIntervalSince1970 - 100_000
        var seed: UInt64 = 7
        func word() -> String {
            seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            let hex = String(seed >> 32, radix: 16)
            return String(repeating: "0", count: 8 - hex.count) + hex
        }
        for index in 0..<cards {
            layout.place("slide:\(word())-\(word())-\(word())", x: Double(index % 60) * 270.5, y: Double(index / 60) * 180.25, at: start + Double(index) * 1.37)
        }
        layout.setRegion("r1", .init(name: "Methods", x: 0, y: 0, w: 900, h: 400, color: "#7F77DD", at: start))
        layout.setEdge("e1", .init(from: "source:a", to: "source:b", label: "leads to", at: start))
        return layout
    }

    static func layout(_ store: KnowledgeStore, _ key: String = mainKey) throws -> KnowledgeMapLayout? {
        try SettingRow.load(key, connection: store).flatMap { KnowledgeMapLayout(preferenceValue: PreferenceStore.decodePlist($0.valueXML)) }
    }

    /// Writes the canvas as the app does.
    static func write(_ store: KnowledgeStore, _ layout: KnowledgeMapLayout, spreads: Bool = false) throws {
        try store.writePreference(key: mainKey, valuePlistXML: try #require(PreferenceStore.encodePlist(layout.preferenceValue)), spreadsLargeCanvases: spreads)
    }

    static func edit(_ store: KnowledgeStore, _ change: (inout KnowledgeMapLayout) -> Void) throws {
        var held = try #require(try layout(store))
        change(&held)
        try write(store, held)
    }

    static func setting(_ key: String, _ layout: KnowledgeMapLayout, ms: Int64 = 1_759_400_000_000) throws -> ReplicaRecord {
        try F.record(.setting, key, [
            "key": .string(key), "value": .object(["t": .string("string"), "v": .string(layout.preferenceValue)]), "editedAt": SyncJSON(ms),
        ], ms: ms)
    }

    /// The canvas as another device's parts and head.
    static func records(_ layout: KnowledgeMapLayout) throws -> [ReplicaRecord] {
        try CanvasParts.parts(of: layout).enumerated().filter { $0.element != KnowledgeMapLayout() }.map { try setting(CanvasParts.key("main", $0.offset), $0.element) }
            + [setting(mainKey, CanvasParts.head(of: layout))]
    }

    static func now() -> Double { Date().timeIntervalSince1970 }

    static func pendingKeys(_ store: KnowledgeStore) throws -> [String] {
        try F.pending(store).keys.filter { $0.hasPrefix("Setting:map.") }.map { String($0.dropFirst("Setting:".count)) }.sorted()
    }

    static func open(_ name: String) throws -> (root: URL, store: KnowledgeStore) {
        let made = try F.makeStore(name)
        try F.prepareReplica(made.store)
        return made
    }

    // MARK: The form

    @Test("The parts and the head hold the whole canvas, a removal stays with what it removed, and an app from before the form leaves the head alone")
    func form() throws {
        var layout = Self.canvas(500)
        let gone = try #require(layout.placements.keys.sorted().first)
        layout.unplace(gone, at: Self.now())
        let parts = CanvasParts.parts(of: layout)
        #expect(parts.count == 32 && parts.allSatisfy { $0.placements.count > 2 }, "the cards spread evenly")
        #expect(parts[CanvasParts.part(of: "p:" + gone)].removed["p:" + gone] != nil)
        let head = CanvasParts.head(of: layout)
        #expect(head.placements.isEmpty && head.name?.text == "Plan")
        #expect(KnowledgeMapLayout(preferenceValue: head.preferenceValue) == nil, "an earlier app reads nothing in it")
        let read = try #require(CanvasParts.read(head.preferenceValue))
        #expect(read.isHead && parts.reduce(read.layout) { $0.merged(with: $1) } == layout)
        #expect(KnowledgeMap.mapID(fromLayoutKey: CanvasParts.key("main", 3)) == nil, "a part is no canvas of its own")
        #expect(CanvasParts.parse("map.layoutPart.main.03")?.part == 3 && CanvasParts.parse("map.layoutPart.main.32") == nil && CanvasParts.parse(Self.mainKey) == nil)
        #expect(SyncedPreferenceKeys.isSetting(CanvasParts.key("main", 3)))
    }

    @Test("A canvas is spread out by itself once it is large, as it is written or when it was nearly full already, and a small one never is")
    func spreadsByItself() throws {
        let (root, store) = try Self.open("parts-itself")
        defer { try? FileManager.default.removeItem(at: root) }
        func save(_ layout: KnowledgeMapLayout) throws {
            try store.writePreference(key: Self.mainKey, valuePlistXML: try #require(PreferenceStore.encodePlist(layout.preferenceValue)))
        }
        try save(Self.canvas(500))
        try CanvasParts.finishSpreading(store: store)
        #expect(try !CanvasParts.isSpread("main", connection: store))
        #expect(try Self.pendingKeys(store) == [Self.mainKey])
        let sample = try Self.setting(Self.mainKey, Self.canvas(1_000)).payload.count
        let whole = Self.canvas(SyncSchema.Limits.payloadMaxBytes / 16 * 15 * 1_000 / sample)
        try save(whole)
        #expect(try CanvasParts.isSpread("main", connection: store))

        let (otherRoot, other) = try Self.open("parts-nearly")
        defer { try? FileManager.default.removeItem(at: otherRoot) }
        // As a build that does not spread left it.
        try Self.write(other, whole)
        try F.sendAll(other)
        #expect(try CanvasParts.large(connection: other).map(\.hasStopped) == [false])
        for _ in 0..<3 {
            try CanvasParts.finishSpreading(store: other)
            try F.sendAll(other)
        }
        #expect(try CanvasParts.isSpread("main", connection: other) && CanvasParts.large(connection: other).isEmpty)
        #expect(try Self.pendingKeys(other).isEmpty && Self.layout(other) == whole)
    }

    // MARK: Two Macs

    static func pair() async throws -> (a: EngineTestDevice, b: EngineTestDevice) {
        let server = EngineTestDriver.server()
        let a = try EngineTestDevice(server, name: "parts-a", deviceID: "macaaaaa", registry: KnowledgeStore.projectionRegistry)
        try await a.bootstrap()
        let b = try EngineTestDevice(server, name: "parts-b", deviceID: "macbbbbb", registry: KnowledgeStore.projectionRegistry)
        try await b.bootstrap(.macWithoutLibrary)
        return (a, b)
    }

    static func settle(_ a: EngineTestDevice, _ b: EngineTestDevice) async throws {
        for _ in 0..<3 {
            try await a.sync()
            try await b.sync()
            await EngineTestDriver.pause()
        }
    }

    @Test("A canvas past the limit of one record reaches the other Mac whole; an edit sends the one part it touched; and removals and marks follow")
    func large() async throws {
        let (a, b) = try await Self.pair()
        let whole = Self.canvas(8_000)
        try Self.write(a.store, whole, spreads: true)
        try await Self.settle(a, b)
        #expect(try Self.layout(b.store) == whole)
        #expect(try Self.layout(a.store) == whole, "the Mac's own row stays as it was")
        let head = try #require(try a.serverEnvelope(.setting, Self.mainKey))
        #expect(head.fields["value"].flatMap(SettingValueCodec.plist).flatMap(CanvasParts.read)?.isHead == true)
        #expect(try CanvasParts.large(connection: a.store).isEmpty)

        let card = try #require(whole.placements.keys.sorted().first)
        try Self.edit(b.store) { $0.place(card, x: -500, y: -500, at: Self.now()) }
        #expect(try Self.pendingKeys(b.store) == [CanvasParts.key("main", CanvasParts.part(of: "p:" + card))])
        try await Self.settle(b, a)
        #expect(try Self.layout(a.store)?.placements[card]?.x == -500)

        try Self.edit(a.store) { layout in
            layout.unplace(card, at: Self.now())
            layout.name = .init(text: "Plan B", at: Self.now())
        }
        try await Self.settle(a, b)
        let held = try #require(try Self.layout(b.store))
        #expect(held.placements[card] == nil && held.placements.count == 7_999 && held.name?.text == "Plan B")
        #expect(try Self.pendingKeys(a.store).isEmpty && Self.pendingKeys(b.store).isEmpty, "nothing left to say to each other")
    }

    @Test("Both Macs' edits of one part at once are kept, and so are both of a canvas in one record")
    func bothEdit() async throws {
        for spreads in [true, false] {
            let (a, b) = try await Self.pair()
            let whole = Self.canvas(200)
            try Self.write(a.store, whole)
            if spreads { try a.store.inDerivationTransaction { try CanvasParts.spread("main", connection: $0) } }
            try await Self.settle(a, b)
            #expect(try CanvasParts.isSpread("main", connection: b.store) == spreads)
            let together = Dictionary(grouping: whole.placements.keys.sorted()) { CanvasParts.part(of: "p:" + $0) }.values.first { $0.count > 1 }
            let cards = try #require(together)
            try Self.edit(a.store) { $0.place(cards[0], x: 11, y: 0, at: Self.now()) }
            await EngineTestDriver.pause()
            try Self.edit(b.store) { $0.place(cards[1], x: 22, y: 0, at: Self.now()) }
            try await a.sync()
            // The other Mac's edit is the later one, so it wins the record; the first is taken in before it goes.
            try await b.sync()
            let held = try #require(try Self.layout(b.store))
            #expect(held.placements[cards[0]]?.x == 11 && held.placements[cards[1]]?.x == 22, "spread: \(spreads)")
            try await Self.settle(b, a)
            #expect(try Self.layout(a.store) == Self.layout(b.store))
            #expect(try Self.layout(a.store)?.placements.count == 200)
        }
    }

    @Test("Deleting a spread canvas on one Mac takes its parts with it on both")
    func deletes() async throws {
        let (a, b) = try await Self.pair()
        try Self.write(a.store, Self.canvas(300))
        try a.store.inDerivationTransaction { try CanvasParts.spread("main", connection: $0) }
        try await Self.settle(a, b)
        try b.store.deletePreference(key: Self.mainKey)
        try await Self.settle(b, a)
        for store in [a.store, b.store] {
            #expect(try store.scalarInteger("SELECT COUNT(*) FROM user_preferences WHERE key LIKE 'map.%'") == 0)
        }
        #expect(try a.serverEnvelope(.setting, Self.mainKey)?.fields["value"] == .null)
        #expect(try a.serverEnvelope(.setting, CanvasParts.key("main", 5))?.fields["value"] == .null)
        try CanvasParts.adopt(store: a.store)
        #expect(try Self.layout(a.store) == nil, "a deleted canvas does not come back")
    }

    // MARK: One Mac

    @Test("The head waits until iCloud has every part")
    func headLast() throws {
        let (root, store) = try Self.open("parts-order")
        defer { try? FileManager.default.removeItem(at: root) }
        let whole = Self.canvas(300)
        try Self.write(store, whole)
        try F.sendAll(store)
        try store.inDerivationTransaction { try CanvasParts.spread("main", connection: $0) }
        #expect(try Self.pendingKeys(store).count == 32 && !Self.pendingKeys(store).contains(Self.mainKey))
        try CanvasParts.finishSpreading(store: store)
        #expect(try !Self.pendingKeys(store).contains(Self.mainKey))
        try F.sendAll(store)
        try CanvasParts.finishSpreading(store: store)
        #expect(try Self.pendingKeys(store) == [Self.mainKey])
        try F.sendAll(store)
        #expect(try F.held(store, .setting, Self.mainKey)?.fields["value"].flatMap(SettingValueCodec.plist).flatMap(CanvasParts.read)?.isHead == true)
        try CanvasParts.finishSpreading(store: store)
        #expect(try Self.pendingKeys(store).isEmpty)
    }

    @Test("Parts and head make the same canvas in any order, and answer nothing")
    func anyOrder() throws {
        let whole = Self.canvas(300)
        let records = try Self.records(whole)
        for (name, order) in [("last", records), ("first", records.reversed()), ("middle", Array(records[10...] + records[..<10]))] {
            let (root, store) = try Self.open("parts-\(name)")
            defer { try? FileManager.default.removeItem(at: root) }
            for record in order { try F.apply(store, [record]) }
            #expect(try Self.layout(store) == whole, "head \(name)")
            try CanvasParts.finishSpreading(store: store)
            #expect(try Self.pendingKeys(store).isEmpty, "head \(name)")
        }
    }

    @Test("An app from before the form that writes the canvas whole takes nothing away, and it is spread out again")
    func earlierAppWrites() throws {
        let (root, store) = try Self.open("parts-earlier")
        defer { try? FileManager.default.removeItem(at: root) }
        let whole = Self.canvas(300)
        try F.apply(store, try Self.records(whole))
        // It read the canvas as empty, and the learner put one card on it.
        var theirs = KnowledgeMapLayout()
        theirs.place("idea:new", x: 7, y: 7, at: Self.now())
        try F.apply(store, [try Self.setting(Self.mainKey, theirs, ms: 1_900_000_000_000)])
        let held = try #require(try Self.layout(store))
        #expect(held.placements.count == 301 && held.placements["idea:new"]?.x == 7 && held.name?.text == "Plan")
        #expect(try Self.pendingKeys(store) == [Self.mainKey, CanvasParts.key("main", CanvasParts.part(of: "p:idea:new"))].sorted())
    }

    @Test("A Mac updated from an app that kept the parts unread finds its canvas whole, with what was put on it meanwhile")
    func adopts() throws {
        for edited in [false, true] {
            let (root, store) = try Self.open("parts-adopt-\(edited)")
            defer { try? FileManager.default.removeItem(at: root) }
            let whole = Self.canvas(300)
            for record in try Self.records(whole) { try store.replica.upsertRecord(record) }
            var row = CanvasParts.head(of: whole)
            if edited {
                row = KnowledgeMapLayout()
                row.place("idea:new", x: 7, y: 7, at: Self.now())
            }
            try F.quietly(store) { try SpaceFollowTests.writePreference(store, Self.mainKey, row.preferenceValue) }
            try CanvasParts.adopt(store: store)
            let held = try #require(try Self.layout(store))
            #expect(held.placements.count == (edited ? 301 : 300) && held.regions.count == 1 && held.name?.text == "Plan")
            try CanvasParts.finishSpreading(store: store)
            #expect(try Self.pendingKeys(store).contains(CanvasParts.key("main", CanvasParts.part(of: "p:idea:new"))) == edited)
        }
    }

    @Test("A write that was on its way while another device's edit arrived keeps that edit")
    func writeCrossesAnApply() throws {
        let (root, store) = try Self.open("parts-cross")
        defer { try? FileManager.default.removeItem(at: root) }
        let whole = Self.canvas(100)
        try F.apply(store, try Self.records(whole))
        var part = KnowledgeMapLayout()
        part.place("idea:theirs", x: 1, y: 1, at: Self.now())
        let index = CanvasParts.part(of: "p:idea:theirs")
        try F.apply(store, [try Self.setting(CanvasParts.key("main", index), CanvasParts.parts(of: whole.merged(with: part))[index], ms: 1_900_000_000_000)])
        // Read before theirs arrived.
        var mine = whole
        mine.place("idea:mine", x: 2, y: 2, at: Self.now())
        try Self.write(store, mine)
        let held = try #require(try Self.layout(store))
        #expect(held.placements["idea:theirs"] != nil && held.placements["idea:mine"] != nil)
        #expect(try Self.pendingKeys(store) == [CanvasParts.key("main", CanvasParts.part(of: "p:idea:mine"))])
    }

    // MARK: The warning

    /// Counted on the main thread, where the center posts.
    private final class Posts: @unchecked Sendable {
        var value = 0
    }

    @Test("A canvas nearly full is named, one that no longer fits is named as stopped, and once it may be spread out it syncs again")
    func warns() throws {
        let (root, store) = try Self.open("parts-warn")
        defer { try? FileManager.default.removeItem(at: root) }
        /// The count of cards whose record is `bytes` large.
        func cards(_ bytes: Int) throws -> Int {
            let sample = try Self.setting(Self.mainKey, Self.canvas(1_000)).payload.count
            return bytes * 1_000 / sample
        }
        try Self.write(store, Self.canvas(100))
        try F.sendAll(store)
        #expect(try CanvasParts.large(connection: store).isEmpty)

        try Self.write(store, Self.canvas(try cards(SyncSchema.Limits.payloadMaxBytes / 16 * 15)))
        try F.sendAll(store)
        let nearly = try #require(try CanvasParts.large(connection: store).first)
        #expect(nearly.id == "main" && nearly.name == "Plan" && !nearly.hasStopped && !nearly.isShared)

        let whole = Self.canvas(try cards(SyncSchema.Limits.payloadMaxBytes / 4 * 5))
        try Self.write(store, whole)
        try F.sendAll(store)
        #expect(try CanvasParts.large(connection: store).map(\.hasStopped) == [true])

        for _ in 0..<3 {
            try CanvasParts.finishSpreading(spreadsLarge: true, store: store)
            try F.sendAll(store)
        }
        #expect(try CanvasParts.large(connection: store).isEmpty)
        #expect(try Self.pendingKeys(store).isEmpty)
        #expect(try Self.layout(store) == whole)
    }

    @Test("A canvas that stopped syncing is said once")
    @MainActor
    func saidOnce() {
        let center = CloudKitSyncStatusCenter(completionSettleDelay: .zero)
        let name = "Plan \(UUID().uuidString)"
        let posts = Posts()
        let observer = NotificationCenter.default.addObserver(forName: .cloudKitCanvasDidStopSyncing, object: nil, queue: nil) { note in
            if note.object as? String == name { posts.value += 1 }
        }
        defer { NotificationCenter.default.removeObserver(observer) }
        func large(_ stopped: Bool) -> CanvasParts.Large { .init(id: "main", name: name, hasStopped: stopped, isShared: false) }
        center.setLargeCanvases([large(false)])
        #expect(posts.value == 0, "nearly full is said in Settings alone")
        center.setLargeCanvases([large(true)])
        center.setLargeCanvases([large(true)])
        #expect(posts.value == 1 && center.largeCanvases.count == 1)
        center.setLargeCanvases([])
        #expect(center.largeCanvases.isEmpty)
    }
}
