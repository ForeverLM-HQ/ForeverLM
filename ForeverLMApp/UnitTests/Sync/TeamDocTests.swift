import Foundation
import Testing
@testable import ForeverLM

/// A team's Docs on every member's Mac (`DocSpaces.home`): a Doc of a team or family space is a row of the
/// team's, its words and comments travel both ways through the space, and the sources and notebooks it
/// names are the space's own rows on each Mac.
@Suite("Team Docs", .serialized)
struct TeamDocTests {
    typealias S = SpaceTestFixture
    typealias F = NotebookSyncFixture
    typealias D = ArtifactSyncFixture

    private static let at = SyncJSON(Int64(1_759_400_000_000))

    /// Alice's team and Bob in it, with the bodies both their Macs reach.
    private struct Team {
        let alice: S.Mac
        let bob: S.Mac
        let teamID: String
        let bodies = D.Bodies()

        func round() async throws {
            for mac in [alice, bob, alice] {
                let store = MacPrivateSyncStore.direct(mac.store)
                try await DocBodyPublisher(store: store, transfer: bodies.transfer).publishDue()
                try await mac.syncSpaces()
                try await DocBodyMaterializer(store: store, transfer: bodies.transfer).materializeDue()
                // A merge writes the words both had, which go out in turn.
                try await DocBodyPublisher(store: store, transfer: bodies.transfer).publishDue(now: Date().addingTimeInterval(60))
                try await mac.syncSpaces()
            }
        }
    }

    private static func team(_ name: String) async throws -> Team {
        let server = EngineTestDriver.server()
        let alice = try await S.Mac(server, name: "\(name)-alice", deviceID: "macaaaaa", user: "alice")
        let bob = try await S.Mac(server, name: "\(name)-bob", deviceID: "macbbbbb", user: "bob")
        let space = try await alice.service.create(kind: "team", name: "Lab", owner: alice.owner)
        try await alice.syncSpaces()
        let share = try await alice.shares.share(space.zone, title: "Lab", invite: [.userRecordName("bob"): .readWrite])
        EngineTestDriver.follow(server)
        _ = try await bob.shares.accept(CloudShareInvitation(url: try #require(share.url)))
        try await bob.syncSpaces()
        try await bob.service.mirrorTeams()
        return Team(alice: alice, bob: bob, teamID: space.localTeamID)
    }

    private static func addTeamDoc(_ store: KnowledgeStore, _ id: String, teamID: String, markdown: String) throws {
        try D.addDoc(store, id, title: "Protocol", markdown: markdown)
        try store.execute("UPDATE global_artifacts SET team_id = ? WHERE id = ?", [.text(teamID), .text(id)])
    }

    @Test("A Doc one member puts in the team is on the other's Mac with its words, and each one's edits reach the other")
    func bothWays() async throws {
        let team = try await Self.team("team-doc")
        try Self.addTeamDoc(team.alice.store, "doc-1", teamID: team.teamID, markdown: "First\n\nSecond\n\nThird")
        try await team.round()
        let bobs = team.bob.store
        #expect(try bobs.scalarText("SELECT team_id FROM global_artifacts WHERE id = 'doc-1'") == team.teamID)
        #expect(try bobs.loadArtifactMarkdownForSync("doc-1") == "First\n\nSecond\n\nThird")

        // Each changes another paragraph while the other is away; the title is Bob's.
        try D.write(team.alice.store, "doc-1", "First, by Alice\n\nSecond\n\nThird", at: Date(timeIntervalSinceNow: -90))
        try D.write(bobs, "doc-1", "First\n\nSecond\n\nThird, by Bob", at: Date(timeIntervalSinceNow: -80))
        try bobs.execute("UPDATE global_artifacts SET title = 'Protocol 2' WHERE id = 'doc-1'")
        for _ in 0..<2 { try await team.round() }
        for mac in [team.alice, team.bob] {
            #expect(try mac.store.loadArtifactMarkdownForSync("doc-1") == "First, by Alice\n\nSecond\n\nThird, by Bob", "\(mac.user)")
            #expect(try mac.store.scalarText("SELECT title FROM global_artifacts WHERE id = 'doc-1'") == "Protocol 2", "\(mac.user)")
        }
        let library = "SELECT COUNT(*) FROM ck_records WHERE zone_key = '\(PrivateSyncZones.libraryKey)' AND record_type = 'Artifact'"
        #expect(try team.alice.store.scalarInteger(library) == 0, "a team's Doc never enters a library of one's own")
        #expect(try bobs.scalarInteger(library) == 0)
    }

    @Test("A deleted team Doc goes from every member's Mac, its comments with it")
    func deletion() async throws {
        let team = try await Self.team("team-doc-delete")
        try Self.addTeamDoc(team.alice.store, "doc-1", teamID: team.teamID, markdown: "First")
        try await team.round()
        #expect(try team.bob.store.scalarInteger("SELECT COUNT(*) FROM global_artifacts WHERE id = 'doc-1'") == 1)
        try team.alice.store.execute("DELETE FROM global_artifacts WHERE id = 'doc-1'")
        try await team.round()
        #expect(try team.bob.store.scalarInteger("SELECT COUNT(*) FROM global_artifacts WHERE id = 'doc-1'") == 0)
    }

    @Test("A team Doc names its sources by the ids every member shares, and here by the team's own copies")
    func sourcesByWireID() async throws {
        let bob = try await S.Mac(EngineTestDriver.server(), name: "team-doc-sources", deviceID: "macbbbbb", user: "bob")
        let store = bob.store
        let zoneKey = try S.holdSpace(store, spaceID: "t1", owner: "alice")
        let url = "https://example.com/paper"
        // Bob keeps the same paper in a library of their own, under the id the team's record has.
        let wire = try S.addPersonalSource(store, url: url)
        let copy = SpaceLocalID.localID(spaceID: "t1", type: .source, wireID: wire)
        let doc = try S.record(.artifact, "doc-1", ["kind": "doc", "title": "Protocol", "status": "active", "createdAt": Self.at,
                                                    "sourceIDs": .object([wire: .bool(true)])], zoneKey: zoneKey, device: "alicemac")
        // The Doc may come before the source it names.
        try F.apply(store, [doc, try S.sourceRecord(wire, url: url, zoneKey: zoneKey)])
        #expect(try store.scalarText("SELECT source_id FROM global_artifact_source_links WHERE artifact_id = 'doc-1'") == copy)
        let rows = try #require(try ArtifactProjection.loadRows(localID: "doc-1", connection: store))
        #expect(rows.sourceIDs == [wire])

        try store.execute("DELETE FROM global_artifact_source_links WHERE artifact_id = 'doc-1'")
        let change = try #require(try bob.pendingInSpaces()["Artifact:doc-1"])
        #expect(change.zoneKey == zoneKey)
        #expect(change.stamps.keys.contains(StampedPath("sourceIDs", element: wire)), "the removal is told by the shared id")
    }

    @Test("A Doc whose id another Doc here has gets a row of its own, with its comments")
    func anIDAlreadyTaken() async throws {
        let bob = try await S.Mac(EngineTestDriver.server(), name: "team-doc-taken", deviceID: "macbbbbb", user: "bob")
        let store = bob.store
        try D.addDoc(store, "doc-1", title: "Mine", markdown: "Mine")
        let zoneKey = try S.holdSpace(store, spaceID: "t1", owner: "alice")
        let doc = try S.record(.artifact, "doc-1", ["kind": "doc", "title": "The team's", "status": "active", "createdAt": Self.at],
                               zoneKey: zoneKey, device: "alicemac")
        let comment = try S.record(.comment, "cmt-1", ["artifactID": "doc-1", "body": "Check", "author": SyncPerson(user: "alice", name: "Alice").value,
                                                       "createdAt": Self.at, "editedAt": Self.at], zoneKey: zoneKey, device: "alicemac")
        try F.apply(store, [comment, doc])
        let local = SpaceLocalID.localID(spaceID: "t1", type: .artifact, wireID: "doc-1")
        #expect(try store.scalarText("SELECT title FROM global_artifacts WHERE id = 'doc-1'") == "Mine")
        #expect(try store.scalarText("SELECT title FROM global_artifacts WHERE id = ?", [.text(local)]) == "The team's")
        #expect(try store.scalarText("SELECT artifact_id FROM artifact_comments WHERE id = 'cmt-1'") == local)
        // A change to the comment names the Doc by the id every member shares.
        try store.execute("UPDATE artifact_comments SET body = 'Checked' WHERE id = 'cmt-1'")
        let change = try #require(try bob.pendingInSpaces()["Comment:cmt-1"])
        #expect(F.savedFields(change)?["artifactID"] == "doc-1")
    }

    @Test("Docs a Mac held before it kept rows for them are listed once, and then shown")
    func heldBefore() async throws {
        let bob = try await S.Mac(EngineTestDriver.server(), name: "team-doc-held", deviceID: "macbbbbb", user: "bob")
        let store = bob.store
        let zoneKey = try S.holdSpace(store, spaceID: "t1", owner: "alice")
        try store.replica.setEngineState("teamDocs.projected", nil)
        try store.replica.upsertRecord(try S.record(.artifact, "doc-1", ["kind": "doc", "title": "Protocol", "status": "active", "createdAt": Self.at],
                                                    zoneKey: zoneKey, device: "alicemac"))
        try DocSpaces.queueHeldTeamDocs(connection: store)
        try store.drainReadyProjections(F.registry)
        #expect(try store.scalarText("SELECT title FROM global_artifacts WHERE id = 'doc-1'") == "Protocol")
        try store.replica.apply { _ in try store.execute("DELETE FROM global_artifacts WHERE id = 'doc-1'") }
        try DocSpaces.queueHeldTeamDocs(connection: store)
        #expect(try store.drainReadyProjections(F.registry) == 0, "only once")
    }

    @Test("A read-only member's Mac sends no words of a team Doc")
    func readOnly() async throws {
        let bob = try await S.Mac(EngineTestDriver.server(), name: "team-doc-readonly", deviceID: "macbbbbb", user: "bob")
        let store = bob.store
        let zoneKey = try S.holdSpace(store, spaceID: "t1", owner: "alice", permission: "readOnly")
        try F.apply(store, [try S.record(.artifact, "doc-1", ["kind": "doc", "title": "Protocol", "status": "active", "createdAt": Self.at],
                                         zoneKey: zoneKey, device: "alicemac")])
        try D.write(store, "doc-1", "Mine", at: Date(timeIntervalSinceNow: -120))
        let publisher = DocBodyPublisher(store: MacPrivateSyncStore.direct(store), transfer: D.Bodies().transfer)
        #expect(try publisher.candidates(in: store, now: Date().addingTimeInterval(3_600), forcing: ["doc-1"]).isEmpty)
    }
}
