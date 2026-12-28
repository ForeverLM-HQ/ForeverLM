import Foundation
import Testing
@testable import ForeverLM

/// A canvas shared through a space of its own (`SharedCanvases`): the layout every member edits is the
/// canvas's own row, merged entry by entry on every Mac, and what its cards say and show travels with it.
@Suite("Shared canvas")
struct SharedCanvasTests {
    typealias S = SpaceTestFixture
    typealias F = NotebookSyncFixture

    static func layout(_ store: KnowledgeStore, _ canvasID: String) throws -> KnowledgeMapLayout? {
        try SettingRow.load(SharedCanvases.layoutKey(canvasID), connection: store)
            .flatMap { KnowledgeMapLayout(preferenceValue: PreferenceStore.decodePlist($0.valueXML)) }
    }

    /// Writes a canvas's row as the app does: over what is stored now.
    static func edit(_ store: KnowledgeStore, _ canvasID: String, _ change: (inout KnowledgeMapLayout) -> Void) throws {
        var held = try layout(store, canvasID) ?? KnowledgeMapLayout()
        change(&held)
        try SpaceFollowTests.writePreference(store, SharedCanvases.layoutKey(canvasID), held.preferenceValue)
    }

    static func card(_ ref: String, _ title: String, by person: String, at: Double = 1) -> SharedCanvasCard {
        SharedCanvasCard(node: KnowledgeMapNode(ref: ref, kind: "source", type: "paper", title: title, sub: "Rivera · 2026", detail: [], shore: ""),
                         url: "https://example.org/a", at: at, by: person)
    }

    /// Alice's canvas `main`, shared with Bob, who has joined and synced.
    static func shared(_ name: String, permission: CloudShare.Permission = .readWrite) async throws -> (alice: S.Mac, bob: S.Mac, space: SpaceSummary, bobs: String) {
        let server = EngineTestDriver.server()
        let alice = try await S.Mac(server, name: "\(name)-alice", deviceID: "macaaaaa", user: "alice")
        let bob = try await S.Mac(server, name: "\(name)-bob", deviceID: "macbbbbb", user: "bob")
        try edit(alice.store, "main") { row in
            row.name = .init(text: "Plan", at: 5)
            row.notebook = .init(id: "nb-1", at: 5)
            row.place("source:a", x: 0, y: 0, at: 10)
            row.place("source:b", x: 300, y: 0, at: 10)
        }
        let space = try await alice.service.canvasSpace(forCanvas: "main", title: "Plan", owner: alice.owner)
        try SharedCanvases.file(canvasID: "main", zoneKey: space.zone.zoneKey, store: alice.store)
        try SharedCanvases.writeCards(["source:a": card("source:a", "Paper A", by: "alice")], zoneKey: space.zone.zoneKey, store: alice.store)
        try await alice.syncSpaces()
        try await alice.syncSpaces()
        let share = try await alice.shares.share(space.zone, title: "Plan", invite: [.userRecordName("bob"): permission])
        EngineTestDriver.follow(server)
        _ = try await bob.shares.accept(CloudShareInvitation(url: try #require(share.url)))
        try await bob.syncSpaces()
        return (alice, bob, space, SharedCanvases.memberCanvasID(spaceID: space.spaceID))
    }

    @Test("A member gets the canvas with its cards, under an id of their own and without the owner's notebook")
    func arrives() async throws {
        let (alice, bob, space, id) = try await Self.shared("canvas-arrives")
        #expect(space.kind == SharedCanvases.spaceKind && space.primaryID == "main")
        let held = try #require(try Self.layout(bob.store, id))
        #expect(Set(held.placements.keys) == ["source:a", "source:b"] && held.name?.text == "Plan")
        #expect(held.notebook == nil, "the notebook is the owner's own")
        #expect(try Self.layout(alice.store, "main")?.notebook?.id == "nb-1", "who keeps it")
        let zone = try #require(try await bob.service.list().first { $0.spaceID == space.spaceID }?.zone.zoneKey)
        #expect(try SharedCanvases.canvasID(zoneKey: zone, connection: bob.store) == id)
        #expect(try SharedCanvases.cards(zoneKey: zone, connection: bob.store)["source:a"]?.node.title == "Paper A")
    }

    @Test("Two people who move different cards both keep both moves, and a card one takes off is gone for the other")
    func bothEdit() async throws {
        let (alice, bob, _, id) = try await Self.shared("canvas-both")
        try Self.edit(alice.store, "main") { $0.place("source:a", x: 40, y: 0, at: 20) }
        try Self.edit(bob.store, id) { row in
            row.place("source:b", x: 700, y: 0, at: 21)
            row.place("idea:n", x: 0, y: 500, at: 21)
        }
        for _ in 0..<3 {
            try await alice.syncSpaces()
            try await bob.syncSpaces()
        }
        for held in [try #require(try Self.layout(alice.store, "main")), try #require(try Self.layout(bob.store, id))] {
            #expect(held.placements["source:a"]?.x == 40 && held.placements["source:b"]?.x == 700 && held.placements["idea:n"]?.y == 500)
        }
        try Self.edit(bob.store, id) { $0.unplace("source:a", at: 30) }
        try await bob.syncSpaces()
        try await alice.syncSpaces()
        #expect(try Self.layout(alice.store, "main")?.placements["source:a"] == nil)
        #expect(try alice.pendingInSpaces().isEmpty && bob.pendingInSpaces().isEmpty, "nothing left to say to each other")
    }

    @Test("Trash is each member's own: it is not sent to the others")
    func trashIsOwn() async throws {
        let (alice, bob, _, id) = try await Self.shared("canvas-trash")
        try Self.edit(bob.store, id) { $0.trash = .init(since: 40, at: 40) }
        try await bob.syncSpaces()
        try await alice.syncSpaces()
        #expect(try Self.layout(alice.store, "main")?.trash?.since == nil)
        #expect(try Self.layout(bob.store, id)?.trash?.since == 40)
    }

    @Test("Someone who may only look writes no card and sends no layout")
    func readOnly() async throws {
        let (alice, bob, space, id) = try await Self.shared("canvas-look", permission: .readOnly)
        let zone = try #require(try await bob.service.list().first { $0.spaceID == space.spaceID }?.zone.zoneKey)
        try SharedCanvases.writeCards(["idea:n": Self.card("idea:n", "Mine", by: "bob")], zoneKey: zone, store: bob.store)
        #expect(try SharedCanvases.cards(zoneKey: zone, connection: bob.store)["idea:n"] == nil)
        try Self.edit(bob.store, id) { $0.place("source:b", x: 900, y: 0, at: 50) }
        try? await bob.syncSpaces()
        try await alice.syncSpaces()
        #expect(try Self.layout(alice.store, "main")?.placements["source:b"]?.x == 300)
    }

    @Test("Leaving takes the canvas out of the member's library; the owner who stops sharing keeps it, its own again")
    func ends() async throws {
        let (alice, bob, space, id) = try await Self.shared("canvas-ends")
        let joined = try #require(try await bob.service.list().first { $0.spaceID == space.spaceID }?.zone)
        try await bob.shares.leave(joined)
        #expect(try Self.layout(bob.store, id) == nil)
        try await alice.service.delete(try #require(try await alice.service.list().first { $0.spaceID == space.spaceID }))
        #expect(try Self.layout(alice.store, "main")?.placements.count == 2)
        #expect(try SharedCanvases.zoneKey(ofLayoutKey: SharedCanvases.layoutKey("main"), connection: alice.store) == nil)
    }

    @Test("A picture is read once: an open canvas asks only for those it has not seen")
    func picturesOnce() async throws {
        let (alice, bob, space, _) = try await Self.shared("canvas-pictures")
        try SharedCanvases.writePictures([
            "source:a": SharedCanvasPicture(data: "data:image/jpeg;base64,AAAA", version: "1", by: "alice"),
            "source:b": SharedCanvasPicture(data: "data:image/jpeg;base64," + String(repeating: "A", count: SharedCanvasPicture.limit), version: "1", by: "alice"),
        ], zoneKey: space.zone.zoneKey, store: alice.store)
        try await alice.syncSpaces()
        try await bob.syncSpaces()
        let zone = try #require(try await bob.service.list().first { $0.spaceID == space.spaceID }?.zone.zoneKey)
        let first = try SharedCanvases.pictures(zoneKey: zone, known: [:], connection: bob.store)
        #expect(Set(first.pictures.keys) == ["source:a"], "one too large for a record is not sent")
        #expect(try SharedCanvases.pictures(zoneKey: zone, known: first.stamps, connection: bob.store).pictures.isEmpty)
    }
}

/// A canvas's model while the canvas is shared (KnowledgeMapModel+Shared.swift).
@Suite("Shared canvas: the open canvas")
@MainActor
struct SharedCanvasModelTests {
    private func suite() -> UserDefaults { UserDefaults(suiteName: "shared-canvas-\(UUID().uuidString)")! }

    private func state(owner: Bool = true, canEdit: Bool = true) -> SharedCanvasState {
        SharedCanvasState(spaceID: "s1", zoneKey: "private/Space-s1", isOwner: owner, canEdit: canEdit, ownerName: owner ? nil : "Ann", personID: "me")
    }

    private func share(_ model: KnowledgeMapModel, _ state: SharedCanvasState, cards: [SharedCanvasCard] = []) {
        model.setSharing(state, room: nil, cards: Dictionary(uniqueKeysWithValues: cards.map { ($0.node.ref, $0) }), pictures: [:], stamps: [:])
    }

    private func build(_ model: KnowledgeMapModel, ideas: [IdeaRecord] = []) {
        model.rebuildContent(articles: [], ideas: ideas, notebooks: [], chats: [], artifacts: [], firstHighlights: [:])
    }

    @Test("A card this library does not hold is drawn as its member wrote it, and only while it is placed")
    func foreignCards() {
        KnowledgeMapRows.$overrideDefaults.withValue(.init(defaults: suite())) {
            let model = KnowledgeMapModel(mapID: "shared-s1")
            share(model, state(owner: false), cards: [
                SharedCanvasTests.card("source:a", "Paper A", by: "ann"), SharedCanvasTests.card("source:b", "Paper B", by: "ann"),
            ])
            var theirs = KnowledgeMapLayout()
            theirs.place("source:a", x: 1, y: 2, at: 10)
            model.receive(theirs)
            build(model)
            #expect(model.nodesByRef["source:a"]?.title == "Paper A" && model.isForeign("source:a"))
            #expect(model.nodesByRef["source:b"] == nil)
            #expect(model.cardsToShare(now: 5, idea: { _ in nil }, address: { _ in nil }).isEmpty, "another member's card is not said again")
        }
    }

    @Test("A person's own card is said once, again when it changes, and never in answer to another Mac of theirs")
    func ownCards() {
        KnowledgeMapRows.$overrideDefaults.withValue(.init(defaults: suite())) {
            let model = KnowledgeMapModel(mapID: "main")
            share(model, state())
            model.place([("idea:i", 0, 0)])
            build(model, ideas: [IdeaRecord(id: "i", title: "First")])
            let said = model.cardsToShare(now: 5, idea: { _ in nil }, address: { _ in nil })
            #expect(said.map(\.node.title) == ["First"] && said.first?.by == "me")
            model.takeSharedCards(said)
            #expect(model.cardsToShare(now: 6, idea: { _ in nil }, address: { _ in nil }).isEmpty)
            var other = said[0]
            other.node.title = "As the other Mac reads it"
            other.at = 7
            model.takeSharedCards([other])
            #expect(model.cardsToShare(now: 8, idea: { _ in nil }, address: { _ in nil }).isEmpty)
            build(model, ideas: [IdeaRecord(id: "i", title: "Second")])
            #expect(model.cardsToShare(now: 9, idea: { _ in nil }, address: { _ in nil }).map(\.node.title) == ["Second"])
        }
    }

    @Test("A shared canvas to look at only takes no edit, and still follows the others")
    func readOnly() {
        KnowledgeMapRows.$overrideDefaults.withValue(.init(defaults: suite())) {
            let model = KnowledgeMapModel(mapID: "shared-s1")
            share(model, state(owner: false, canEdit: false))
            let told = model.layoutRevision
            model.place([("source:a", 5, 5)])
            #expect(model.layout.placements.isEmpty && model.layoutRevision > told, "the page is told the canvas again")
            var theirs = KnowledgeMapLayout()
            theirs.place("source:a", x: 9, y: 9, at: 10)
            model.receive(theirs)
            #expect(model.layout.placements["source:a"]?.x == 9)
            #expect(KnowledgeMapRows.layout(mapID: "shared-s1").placements.isEmpty)
        }
    }

    @Test("An edit made after another person's wins, though their Mac's clock runs ahead, and is no part of their Undo")
    func clocksAhead() {
        KnowledgeMapRows.$overrideDefaults.withValue(.init(defaults: suite())) {
            let model = KnowledgeMapModel(mapID: "main")
            share(model, state())
            let ahead = Date().timeIntervalSince1970 + 3600
            var theirs = KnowledgeMapLayout()
            theirs.place("source:a", x: 9, y: 9, at: ahead)
            model.receive(theirs)
            #expect(!model.canUndo)
            model.place([("source:a", 50, 50)])
            #expect(theirs.merged(with: model.layout).placements["source:a"]?.x == 50)
            model.unplace(["source:a"])
            #expect(theirs.merged(with: model.layout).placements["source:a"] == nil)
        }
    }

    @Test("What is sent to the room is what changed since, and merging it makes the two the same")
    func changes() {
        var before = KnowledgeMapLayout()
        before.place("source:a", x: 0, y: 0, at: 1)
        before.place("source:b", x: 0, y: 0, at: 1)
        var after = before
        after.place("source:a", x: 5, y: 5, at: 2)
        after.unplace("source:b", at: 3)
        let delta = after.changes(since: before)
        #expect(delta.map { Set($0.placements.keys) } == ["source:a"])
        #expect(delta.map { before.merged(with: $0) } == after)
        #expect(after.changes(since: after) == nil)
    }

    @Test("A picture is given by whoever has none to see, and given again only by the same person when it changes")
    func pictures() {
        var pictures = SharedCanvasPictures()
        #expect(pictures.wants("source:a", version: "1", from: "me"))
        pictures.gave("source:a", SharedCanvasPicture(data: "data:image/png;base64,A", version: "1", by: "me"))
        #expect(!pictures.wants("source:a", version: "1", from: "me") && pictures.wants("source:a", version: "2", from: "me"))
        #expect(!pictures.wants("source:a", version: "2", from: "ann"))
        let first = pictures.take("source:b", SharedCanvasPicture(data: "https://example.org/x.png", version: "1", by: "ann"), me: "me")
        #expect(!first, "only a picture itself")
        let taken = pictures.take("source:b", SharedCanvasPicture(data: "data:image/png;base64,B", version: "1", by: "ann"), me: "me")
        #expect(taken)
    }

    @Test("Only a web address opens")
    func addresses() {
        #expect(StudioViewModel.webAddress("https://example.org/a") != nil)
        for text in ["file:///etc/hosts", "javascript:alert(1)", "foreverlm://open", "", "https://"] {
            #expect(StudioViewModel.webAddress(text) == nil, "\(text)")
        }
    }
}
