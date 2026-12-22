import Foundation
import Testing
@testable import ForeverLM

/// What the phone downloads that nobody is waiting for: on Wi-Fi only, asked before every file, and what the
/// learner is likely to open next.
@Suite("iPhone downloads on Wi-Fi", .serialized)
struct MobileWiFiDownloadsTests {
    typealias F = MobileReadModelFixture

    static let now = Date(timeIntervalSince1970: 1_790_000_000)

    /// A connection that allows the first `count` files, then none.
    actor Connection {
        private var left: Int
        init(allowing count: Int) { left = count }
        func allows() -> Bool {
            guard left > 0 else { return false }
            left -= 1
            return true
        }
    }

    @Test("Wi-Fi allows an unasked download; cellular never does, not even a 5G connection iOS calls inexpensive")
    func rule() {
        let wifi = MobileConnection(isConnected: true, usesCellular: false, isExpensive: false, isConstrained: false, isLowPower: false)
        #expect(wifi.allowsUnaskedDownloads)
        func changed(_ change: (inout MobileConnection) -> Void) -> Bool {
            var connection = wifi
            change(&connection)
            return connection.allowsUnaskedDownloads
        }
        #expect(!changed { $0.usesCellular = true }, "Allow More Data on 5G: cellular, not expensive")
        #expect(!changed { $0.isExpensive = true }, "a personal hotspot")
        #expect(!changed { $0.isConstrained = true }, "Low Data Mode")
        #expect(!changed { $0.isLowPower = true })
        #expect(!changed { $0.isConnected = false })
    }

    @Test("Off Wi-Fi the search index fetches no text, still indexes text already here, and catches up on Wi-Fi")
    func textWaits() async throws {
        let phone = try await MobileBlobOnDemandTests.Phone()
        defer { phone.cleanUp() }
        let here = try await phone.upload("Cristae remodel.", owner: "src-here", role: "text", mime: "text/plain", into: phone.personal)
        let away = try await phone.upload("Cardiolipin anchors.", owner: "src-away", role: "text", mime: "text/plain", into: phone.personal)
        try await MobileSyncFixture.apply([
            (F.catalog, try F.source("src-here", "Here", added: 1, ["files": .object(["text": here.value])])),
            (F.catalog, try F.source("src-away", "Away", added: 2, ["files": .object(["text": away.value])])),
        ], to: phone.device.replica)
        _ = try await phone.satellites.url(try #require(try await phone.satellites.source("src-here") { $0 == "text" }))
        let fetched = phone.fetches()
        let indexer = MobileTextIndexer(satellites: phone.satellites)
        let pinned: Set<String> = ["src-here", "src-away"]

        #expect(await indexer.refresh(pinned: pinned, wholeLibrary: false, now: Self.now, allowsDownload: { false }) == 1)
        #expect(phone.fetches() == fetched)
        #expect(try await indexer.search("cristae").map(\.sourceID) == ["src-here"])
        #expect(try await indexer.search("cardiolipin").isEmpty)

        #expect(await indexer.refresh(pinned: pinned, wholeLibrary: false, now: Self.now, allowsDownload: { true }) == 1)
        #expect(try await indexer.search("cardiolipin").map(\.sourceID) == ["src-away"])
    }

    @Test("A space's files wait for Wi-Fi, stop when it goes, and the next pass carries on")
    func spaceWaits() async throws {
        let phone = try await MobileBlobOnDemandTests.Phone()
        defer { phone.cleanUp() }
        let one = try await phone.upload("%PDF one", owner: "src-1", role: "pdf", into: phone.team)
        let two = try await phone.upload("%PDF two", owner: "src-2", role: "pdf", into: phone.team)
        let salt = MobileSyncFixture.spaceSalt
        try await MobileSyncFixture.apply([
            (F.space, try MobileSyncFixture.envelope(.source, "src-1", ["title": .string("One"), "status": .string("active"),
                                                                        "files": .object(["pdf": one.value])], salt: salt)),
            (F.space, try MobileSyncFixture.envelope(.source, "src-2", ["title": .string("Two"), "status": .string("active"),
                                                                        "files": .object(["pdf": two.value])], salt: salt)),
        ], to: phone.device.replica)

        #expect(await phone.satellites.downloadSpaces([F.space], allowsDownload: { false }) == 0)
        #expect(phone.fetches() == 0)
        // The pass itself asks once, then before each file.
        let leaving = Connection(allowing: 2)
        #expect(await phone.satellites.downloadSpaces([F.space], allowsDownload: { await leaving.allows() }) == 1)
        #expect(await phone.satellites.downloadSpaces([F.space], allowsDownload: { true }) == 1)
        #expect(phone.fetches() == 2)
    }

    @Test("What is fetched ahead: the Schedule through tomorrow and not done, then what was read this week, and this month's Pages")
    func plan() async throws {
        let phone = try await MobileBlobOnDemandTests.Phone()
        defer { phone.cleanUp() }
        let day: TimeInterval = 86_400
        func placement(_ source: String, daysFromNow: Double, _ extra: [String: SyncJSON] = [:]) throws -> SyncEnvelope {
            try MobileSyncFixture.envelope(.placement, "pl:\(source)", [
                "sourceID": .string(source), "state": .string("active"), "orderKey": .string("a"),
                "day": .string(MobilePlacementDay.day(Self.now.addingTimeInterval(daysFromNow * day))),
            ].merging(extra) { $1 })
        }
        func read(_ source: String, daysAgo: Double) throws -> SyncEnvelope {
            try MobileSyncFixture.envelope(.readingState, "rs:\(source)", [
                "targetKind": .string("source"), "targetID": .string(source),
                "lastReadAt": SyncJSON(Int64((Self.now.timeIntervalSince1970 - daysAgo * day) * 1_000)),
            ])
        }
        func page(_ id: String, daysAgo: Double, _ extra: [String: SyncJSON] = [:]) throws -> SyncEnvelope {
            try MobileSyncFixture.envelope(.artifact, id, [
                "kind": .string("animation"), "title": .string(id), "status": .string("active"),
                "editedAt": SyncJSON(Int64((Self.now.timeIntervalSince1970 - daysAgo * day) * 1_000)),
                "body": MobileSyncFixture.fileRef(owner: id, role: "body", bytes: Data(id.utf8)).value,
            ].merging(extra) { $1 })
        }
        try await MobileSyncFixture.apply([
            (F.library, try placement("src-today", daysFromNow: 0)),
            (F.library, try placement("src-tomorrow", daysFromNow: 1)),
            (F.library, try placement("src-later", daysFromNow: 3)),
            (F.library, try placement("src-done", daysFromNow: 0, ["completedAt": SyncJSON(Int64(1))])),
            (F.library, try read("src-read", daysAgo: 2)),
            (F.library, try read("src-today", daysAgo: 1)),
            (F.library, try read("src-old", daysAgo: 20)),
            (F.library, try page("new", daysAgo: 1)),
            (F.library, try page("older", daysAgo: 10)),
            (F.library, try page("ancient", daysAgo: 90)),
            (F.library, try page("trashed", daysAgo: 1, ["status": .string("archived")])),
        ], to: phone.device.replica)
        let wanted = try await phone.device.replica.read { try MobileFetchAheadPlan.wanted(now: Self.now, in: $0.connection) }
        #expect(wanted.sourceIDs == ["src-tomorrow", "src-today", "src-read"])
        #expect(wanted.pageIDs == ["new", "older"])
    }

    @Test("Fetching ahead reads nothing off Wi-Fi, and on Wi-Fi puts a planned source's files on the phone once")
    func fetchesAhead() async throws {
        let phone = try await MobileBlobOnDemandTests.Phone()
        defer { phone.cleanUp() }
        let pdf = try await phone.upload("%PDF planned", owner: "src-1", role: "pdf", into: phone.personal)
        let text = try await phone.upload("Planned text", owner: "src-1", role: "text", mime: "text/plain", into: phone.personal)
        let other = try await phone.upload("%PDF other", owner: "src-2", role: "pdf", into: phone.personal)
        try await MobileSyncFixture.apply([
            (F.catalog, try F.source("src-1", "Planned", added: 1, ["files": .object(["pdf": pdf.value, "text": text.value])])),
            (F.catalog, try F.source("src-2", "Not planned", added: 2, ["files": .object(["pdf": other.value])])),
            (F.library, try MobileSyncFixture.envelope(.placement, "pl:src-1", [
                "sourceID": .string("src-1"), "state": .string("active"), "day": .string(MobilePlacementDay.day(Self.now)), "orderKey": .string("a"),
            ])),
        ], to: phone.device.replica)
        let ahead = MobileFetchAhead(satellites: phone.satellites)
        #expect(await ahead.run(now: Self.now, allowsDownload: { false }) == 0)
        #expect(phone.fetches() == 0)
        #expect(await ahead.run(now: Self.now, allowsDownload: { true }) == 2, "a pass refused for the connection does not make the next one wait")
        #expect(await phone.satellites.localURL(try #require(try await phone.satellites.source("src-1") { $0 == "pdf" })) != nil)
        #expect(await phone.satellites.localURL(try #require(try await phone.satellites.source("src-2") { $0 == "pdf" })) == nil)
        #expect(await ahead.run(now: Self.now, allowsDownload: { true }) == 0)
        #expect(phone.fetches() == 2)
    }
}
