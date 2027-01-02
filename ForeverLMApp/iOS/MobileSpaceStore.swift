import Foundation
import Observation
import OSLog

// MARK: - The Space on the phone

/// The Space on the iPhone and iPad (docs/docs-design.md, "The Space"; the product owner, 2026-10-07: "yes build
/// the space on iphone too", "docs etc all has to work there too"): every page the learner holds, their
/// own spaces of pages, pins and subpages, read from the phone's replica and written through its
/// writer as the Mac and the web write them. The screens draw from `pages` and
/// `organization` with `MobileSpaceListing`'s rules; this store reads and writes, nothing more.
///
/// Until the phone has its replica (§13.6) the Space is unavailable (`isAvailable` false, every act
/// `.unavailable`).
///
/// The store reads the library again when the replica changes (`.mobileReplicaDidChange`, coalesced),
/// and publishes each of its own writes as soon as it is made, read back from the replica, so a list
/// never waits for a sync round. A read that started before one of its writes is dropped, never
/// published over it: the write's own change notice reads again.
///
/// A page's text is saved only over the revision the editor opened (`saveBody(_:of:expectedRevision:)`):
/// sync keeps the server's body when two devices wrote one, so a save over a body that moved meanwhile
/// is refused as `.conflict` with the text the page holds now, never written over it.
@MainActor
@Observable
final class MobileSpaceStore {
    /// What the store reads and writes with: the session's writer, and its satellites for page bodies.
    struct Backend: Sendable {
        let writer: MobileRecordWriter
        let satellites: MobileSatellites
    }

    /// The backend now; nil while the Space is unavailable (no session yet).
    typealias Connect = @Sendable () async -> Backend?

    static let shared = MobileSpaceStore()

    private static let logger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "ForeverLM", category: "MobileSpaceStore")

    /// Every page the Space lists, those in Trash and those hidden included, the newest made first.
    private(set) var pages: [MobileSpacePage] = []
    /// The learner's spaces of pages, pins and subpages.
    private(set) var organization = MobileSpaceOrganization()
    /// The teams the phone holds, listed under Spaces after the learner's own.
    private(set) var teams: [MobileSpaceTeam] = []
    private(set) var lists = SpaceLists()
    private(set) var goals: [MobileSpaceGoal] = []
    private(set) var libraryItems: [MobileSpaceLibraryItem] = []
    /// The names of the sources concept cards are about, by source id (Concepts' source filter).
    private(set) var conceptSourceTitles: [String: String] = [:]
    /// The order chosen for a source's concept cards, by source, as the account's Settings hold it.
    private(set) var conceptOrder: ConceptOrder.Chosen = [:]
    /// The sets of concept cards, in their order: what Concepts lists under and steps through.
    private(set) var conceptSets: [ConceptSet] = []
    /// The learner's decks of slides, and the slides in them this phone holds, by lowercased id.
    private(set) var decks = LibraryDecks()
    /// The talks decks and slides are from.
    private(set) var slideTalks = SlideTalks()
    /// The slides' speaker notes. The Mac and assistants write them; the phone shows them.
    private(set) var slideNotes = SlideNotes()
    /// The sets of cards that became decks (`StoryMoves`): a link to one opens its deck.
    private(set) var storyMoves = StoryMoves()
    private(set) var slides: [String: MobileSpaceSlide] = [:]
    /// False until the phone's session runs.
    private(set) var isAvailable = false
    private(set) var isLoading = false
    /// The place inside a concept card a link asked for; the card's screen takes it and clears it.
    var conceptPart: ConceptPartRequest?
    /// The page the last followed link named, new each time: a deck already open at a slide shows that
    /// slide again when its link is tapped again.
    private(set) var followedPage: FollowedPage?

    struct FollowedPage: Equatable {
        let id: String
        private let token = UUID()
        init(id: String) { self.id = id }
    }

    @ObservationIgnored private let connect: Connect
    @ObservationIgnored private let now: @Sendable () -> Date
    @ObservationIgnored private let recents: MobileSpaceRecents?
    /// How many of its own writes the store has published: a read that started before one is dropped.
    @ObservationIgnored private var published = 0
    @ObservationIgnored private var loads = 0
    @ObservationIgnored private var reloads: MobileReloadCoalescer?
    @ObservationIgnored private var observer: NSObjectProtocol?

    /// The running session's writer and satellites.
    nonisolated static let sessionBackend: Connect = {
#if DEBUG
        if let preview = MobileAppHarness.backend { return Backend(writer: preview.writer, satellites: preview.satellites) }
#endif
        guard let session = await MobileSyncSession.startIfEnabled() else { return nil }
        return Backend(writer: session.writer, satellites: session.satellites)
    }

    /// `observesReplica` reads the library again whenever the replica changes; `recents` forgets a page
    /// deleted for good (the shared Recents when nil).
    init(connect: @escaping Connect = MobileSpaceStore.sessionBackend, now: @escaping @Sendable () -> Date = { Date() },
         recents: MobileSpaceRecents? = nil, observesReplica: Bool = true) {
        self.connect = connect
        self.now = now
        self.recents = recents
        guard observesReplica else { return }
        reloads = MobileReloadCoalescer { [weak self] in await self?.refresh() }
        observer = NotificationCenter.default.addObserver(forName: .mobileReplicaDidChange, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.reloads?.changed() }
        }
    }

    deinit {
        if let observer { NotificationCenter.default.removeObserver(observer) }
    }

    // MARK: Following a link

    /// Keeps the place inside a concept card that a followed link names (`ConceptCardLink.part`), for
    /// the card's screen; a link that names none leaves nothing for a later screen to take.
    func notePart(of link: MobileDeepLink, from url: URL) {
        conceptPart = nil
        guard case .doc(let id) = link else { return }
        followedPage = FollowedPage(id: id)
        guard let part = ConceptCardLink.part(from: url) ?? MobileDeepLink.canvasCard(url)?.part else { return }
        conceptPart = ConceptPartRequest(cardID: id, part: part)
    }

    // MARK: Reading

    /// The deck a link to a slide opens: one in use that holds it, once this phone holds the slide.
    func deckID(holdingSlide id: String) -> String? {
        slides[id.lowercased()] == nil ? nil : decks.holding(id).first?.id
    }

    /// A slide by its id, also one in no deck; nil for anything else and while the phone does not hold it.
    func slide(_ id: String) async -> MobileSpaceSlide? {
        guard let backend = await connect() else { return nil }
        return try? await backend.writer.replica.read {
            try MobileSpaceReadModel.slides([id.lowercased()], in: $0.connection)[id.lowercased()]
        }
    }

    /// When each thing the learner explained comes back, as the replica holds it now; nil where it
    /// cannot be read.
    func recallStates() async -> [String: SiteRecallState]? {
        guard let backend = await connect() else { return nil }
        return try? await backend.writer.replica.read { try MobileSpaceReadModel.recallStates(in: $0.connection) }
    }

    /// Reads the pages and the grouping again from the replica. A failed read leaves what was read last.
    func refresh() async {
        guard let backend = await connect() else {
            isAvailable = false
            if !pages.isEmpty { pages = [] }
            if organization != MobileSpaceOrganization() { organization = MobileSpaceOrganization() }
            if !teams.isEmpty { teams = [] }
            if lists != SpaceLists() { lists = SpaceLists() }
            if !goals.isEmpty { goals = [] }
            if !libraryItems.isEmpty { libraryItems = [] }
            if !conceptSourceTitles.isEmpty { conceptSourceTitles = [:] }
            if !conceptOrder.isEmpty { conceptOrder = [:] }
            if !conceptSets.isEmpty { conceptSets = [] }
            if decks != LibraryDecks() { decks = LibraryDecks() }
            if slideTalks != SlideTalks() { slideTalks = SlideTalks() }
            if slideNotes != SlideNotes() { slideNotes = SlideNotes() }
            if storyMoves != StoryMoves() { storyMoves = StoryMoves() }
            if !slides.isEmpty { slides = [:] }
            return
        }
        isAvailable = true
        let started = published
        loads += 1
        isLoading = true
        defer {
            loads -= 1
            isLoading = loads > 0
        }
        do {
            let snapshot = try await backend.writer.replica.read { try MobileSpaceReadModel.snapshot(in: $0) }
            // A write published since this read began: its change notice reads again.
            guard started == published else { return }
            if snapshot.pages != pages { pages = snapshot.pages }
            if snapshot.organization != organization { organization = snapshot.organization }
            if snapshot.teams != teams { teams = snapshot.teams }
            if snapshot.lists != lists { lists = snapshot.lists }
            if snapshot.goals != goals { goals = snapshot.goals }
            if snapshot.libraryItems != libraryItems { libraryItems = snapshot.libraryItems }
            if snapshot.conceptSourceTitles != conceptSourceTitles { conceptSourceTitles = snapshot.conceptSourceTitles }
            if snapshot.conceptOrder != conceptOrder { conceptOrder = snapshot.conceptOrder }
            if snapshot.conceptSets != conceptSets { conceptSets = snapshot.conceptSets }
            if snapshot.decks != decks { decks = snapshot.decks }
            if snapshot.slideTalks != slideTalks { slideTalks = snapshot.slideTalks }
            if snapshot.slideNotes != slideNotes { slideNotes = snapshot.slideNotes }
            if snapshot.storyMoves != storyMoves { storyMoves = snapshot.storyMoves }
            if snapshot.slides != slides { slides = snapshot.slides }
        } catch {
            Self.logger.error("The Space could not be read: \(String(describing: error), privacy: .public)")
        }
    }

    /// A page's Markdown, its revision (the hash a save names as `expectedRevision`) and its pictures, a
    /// `data:` URL per attachment token as the editor draws them. Its body is fetched the first time and
    /// kept on disk by hash after that. `.notArrived` while a Mac has not uploaded it yet.
    func body(of pageID: String) async throws -> (markdown: String, revision: String?, pictures: [String: String]) {
        try await act { backend in
            guard let held = try await backend.writer.read({ try $0.heldPage(pageID) }) else { throw MobileSpaceError.notFound }
            guard let file = held.envelope.fields["body"].flatMap(FileRef.init(json:)) else {
                if held.envelope.fields["linkedURL"]?.stringValue?.isEmpty == false {
                    throw MobileSpaceError.refused("No text copy of this page has reached iCloud yet.")
                }
                throw MobileSpaceError.notArrived
            }
            let decoded = try await Self.decodedBody(file, ownerZoneKey: held.zoneKey, satellites: backend.satellites)
            let pictures = Dictionary(decoded.attachments.map { ($0.token, "data:\($0.mimeType);base64,\($0.data.base64EncodedString())") },
                                      uniquingKeysWith: { first, _ in first })
            return (decoded.markdown, file.hash, pictures)
        }
    }

    // MARK: Live team Pages

    /// The live room of a team Page or a Page shared on its own (docs/teams-design.md, "Live team
    /// Pages"); nil for a page of the learner's own library, or while the Space is unavailable. A member
    /// who may write makes the space's key when it has none.
    func liveRoom(forPage pageID: String) async -> MobilePageLiveRoom? {
        try? await act { backend in
            try await backend.writer.transaction { write in try write.liveRoom(forPage: pageID) }
        }
    }

    // MARK: Writing a page

    /// Saves a page's Markdown over the revision the editor opened (`expectedRevision`, nil for a page
    /// that had no body) and returns the new revision; the same text writes nothing and returns the
    /// revision held. Throws `.conflict` with the page's text now when its revision moved, on this phone
    /// or by sync, before anything is written. The pictures the Markdown still names and a site's files
    /// stay in the page.
    @discardableResult
    func saveBody(_ markdown: String, of pageID: String, expectedRevision: String?) async throws -> String? {
        try await act { backend in
            let writer = backend.writer
            let (held, page) = try await writer.read { write -> ((zoneKey: String, envelope: SyncEnvelope)?, MobileSpacePage?) in
                let held = try write.heldPage(pageID)
                let page = try MobileSpaceReadModel.pages(in: write.replica, ids: [pageID]).first
                return (held, page)
            }
            guard let held else { throw MobileSpaceError.notFound }
            guard let page, page.isEditableMarkdown else { throw MobileSpaceError.refused("This page can’t be edited on this iPhone.") }
            let current = held.envelope.fields["body"].flatMap(FileRef.init(json:))
            guard current?.hash == expectedRevision else {
                throw try await Self.conflict(current, ownerZoneKey: held.zoneKey, satellites: backend.satellites)
            }
            var carried: ArtifactBodyPackage.Decoded?
            if let current { carried = try await Self.decodedBody(current, ownerZoneKey: held.zoneKey, satellites: backend.satellites) }
            let encoded: ArtifactBodyPackage.Encoded
            do {
                encoded = try MobileSpaceBody.encode(markdown, carrying: carried)
            } catch let error as ArtifactBodyPackageError {
                throw MobileSpaceError.refused(error.localizedDescription)
            }
            if encoded.revision == current?.hash { return current?.hash }
            let file = try await writer.uploadPageBody(encoded.data, pageID: pageID, keeping: current,
                                                       spaceZoneKey: held.zoneKey == MobileProjection.libraryKey ? nil : held.zoneKey)
            backend.satellites.hold(encoded.data, as: file)
            let saved: MobileSpacePage?
            do {
                saved = try await writer.transaction { write -> MobileSpacePage? in
                    try write.writePageBody(pageID, body: file, markdown: markdown, expectedRevision: expectedRevision)
                    return try MobileSpaceReadModel.pages(in: write.replica, ids: [pageID]).first
                }
            } catch is MobileSpaceBodyMoved {
                // Moved by sync while the new body uploaded.
                let moved = try await writer.read { try $0.heldPage(pageID)?.envelope.fields["body"].flatMap(FileRef.init(json:)) }
                throw try await Self.conflict(moved, ownerZoneKey: held.zoneKey, satellites: backend.satellites)
            }
            if let saved { publish(saved) }
            return file.hash
        }
    }

    /// A new page of the learner's own, its Markdown its body (a placeholder title when `title` is
    /// empty, as the Mac's New page): in `spaceID`, or under `parentID` and in that page's space, as the
    /// Mac's New Subpage files one. `id` is the id the editor gave a page it linked before it existed (a
    /// `/` Page row, `MobilePageCreationRequest`); a page the phone already holds under it is returned as
    /// it is, so a request made twice makes one page.
    func createPage(title: String, markdown: String, spaceID: String?, parentID: String?, id: String? = nil) async throws -> MobileSpacePage {
        let clean = MobileSpaceListing.cleanedTitle(title) ?? MobileSpaceListing.untitledTitle
        if let parentID {
            guard let parent = pages.first(where: { $0.id == parentID }), !parent.isTrashed, MobileSpaceListing.canNest(parent) else {
                throw MobileSpaceError.refused("A page can go only under one of your own pages.")
            }
        }
        let named = id?.trimmingCharacters(in: .whitespacesAndNewlines)
        if let named, !MobileSpaceListing.isSpaceRecord(id: named, kind: "doc") || DailyNote.isDailyNoteID(named)
            || PlanQuarter.isPlanID(named) {
            throw MobileSpaceError.refused("“\(named)” can’t name a page.")
        }
        let space = spaceID ?? parentID.flatMap { organization.spaceID(ofPage: $0) }
        return try await act { backend in
            let writer = backend.writer
            if let named {
                let held = try await writer.read { write -> (isHeld: Bool, page: MobileSpacePage?) in
                    guard try write.heldPage(named) != nil else { return (false, nil) }
                    return (true, try MobileSpaceReadModel.pages(in: write.replica, ids: [named]).first)
                }
                if held.isHeld {
                    guard let page = held.page else { throw MobileSpaceError.refused("“\(named)” can’t name a page.") }
                    publish(page)
                    return page
                }
            }
            let id = named ?? writer.newID()
            let encoded = try Self.encoded(markdown)
            let file = try await writer.uploadPageBody(encoded.data, pageID: id, keeping: nil)
            backend.satellites.hold(encoded.data, as: file)
            let made = try await writer.transaction { write -> (MobileSpacePage?, MobileSpaceOrganization) in
                let rows = try write.pageOrganization()
                if let spaceID, rows.space(spaceID) == nil { throw MobileSpaceError.notFound }
                try write.createPage(id, title: clean, body: file, markdown: markdown)
                if let space, rows.space(space) != nil { try write.writePageRow(PageSpaces.membershipKey(pageID: id), space) }
                if let parentID { try write.writePageRow(PageParents.key(pageID: id), parentID) }
                let page = try MobileSpaceReadModel.pages(in: write.replica, ids: [id]).first
                let organization = try write.pageOrganization()
                return (page, organization)
            }
            guard let page = made.0 else { throw MobileSpaceError.notFound }
            publish(page)
            publish(made.1)
            return page
        }
    }

    // MARK: Concept cards

    /// A concept card's text copy and the sources it is about, as the phone holds them: what a card
    /// drawn from it is written from (`MobileConceptBranchCoordinator`).
    func conceptCard(_ id: String) async throws -> (markdown: String, sourceIDs: [String]) {
        try await act { backend in
            guard let held = try await backend.writer.read({ try $0.heldPage(id) }) else { throw MobileSpaceError.notFound }
            let sourceIDs = (held.envelope.fields["sourceIDs"]?.objectValue ?? [:])
                .filter { $0.value.boolValue == true }
                .map(\.key)
                .sorted()
            guard let file = held.envelope.fields["body"].flatMap(FileRef.init(json:)) else { return ("", sourceIDs) }
            let decoded = try await Self.decodedBody(file, ownerZoneKey: held.zoneKey, satellites: backend.satellites)
            return (decoded.markdown, sourceIDs)
        }
    }

    /// A concept card the phone drew, kept as the Mac's `save_animation` keeps one: its site's files
    /// and its text copy in its body package, in My Library, about `sourceIDs`. Returns its row.
    func saveConceptCard(title: String, markdown: String, siteFiles: [SiteFile], sourceIDs: [String]) async throws -> MobileSpacePage {
        try await act { backend in
            let writer = backend.writer
            let id = writer.newID()
            let encoded: ArtifactBodyPackage.Encoded
            do {
                encoded = try ArtifactBodyPackage.encode(markdown: markdown, attachmentDirectory: nil, siteFiles: siteFiles)
            } catch let error as ArtifactBodyPackageError {
                throw MobileSpaceError.refused(error.localizedDescription)
            }
            let file = try await writer.uploadPageBody(encoded.data, pageID: id, keeping: nil)
            backend.satellites.hold(encoded.data, as: file)
            let page = try await writer.transaction { write -> MobileSpacePage? in
                try write.createConceptCard(id, title: title, body: file, markdown: markdown, sourceIDs: sourceIDs)
                return try MobileSpaceReadModel.pages(in: write.replica, ids: [id]).first
            }
            guard let page else { throw MobileSpaceError.notFound }
            publish(page)
            return page
        }
    }

    /// A concept card's page as the phone holds it, for Change (`MobileConceptBranchCoordinator`): its
    /// entry file, the paths of the site's other files, its text copy, the sources it is about, and the
    /// revision all of it was read at.
    func conceptCardPage(_ id: String) async throws
        -> (page: String, otherFiles: [String], markdown: String, sourceIDs: [String], revision: String) {
        try await act { backend in
            guard let held = try await backend.writer.read({ try $0.heldPage(id) }) else { throw MobileSpaceError.notFound }
            let sourceIDs = (held.envelope.fields["sourceIDs"]?.objectValue ?? [:])
                .filter { $0.value.boolValue == true }
                .map(\.key)
                .sorted()
            guard let file = held.envelope.fields["body"].flatMap(FileRef.init(json:)) else {
                throw MobileSpaceError.refused("This card has not reached this iPhone yet.")
            }
            let decoded = try await Self.decodedBody(file, ownerZoneKey: held.zoneKey, satellites: backend.satellites)
            let files = decoded.siteFiles ?? []
            guard let entry = files.first(where: { $0.path == SiteFilePath.entryFile }),
                  let page = String(data: entry.data, encoding: .utf8) else {
                throw MobileSpaceError.refused("This card has no page this iPhone can change.")
            }
            return (page, files.map(\.path).filter { $0 != SiteFilePath.entryFile }, decoded.markdown, sourceIDs, file.hash)
        }
    }

    /// Puts `page` in place of a concept card's entry file, its other files and its text copy as they
    /// were, only while the card still holds `expectedRevision`, and returns the new revision. Change
    /// writes the changed page this way, and its Undo the page as it was. A Mac lays the files out as its
    /// own when the body reaches it.
    func replaceConceptCardPage(_ id: String, with page: String, expectedRevision: String) async throws -> String {
        try await act { backend in
            let writer = backend.writer
            guard let held = try await writer.read({ try $0.heldPage(id) }) else { throw MobileSpaceError.notFound }
            let current = held.envelope.fields["body"].flatMap(FileRef.init(json:))
            guard let current, current.hash == expectedRevision else { throw Self.cardMoved }
            let decoded = try await Self.decodedBody(current, ownerZoneKey: held.zoneKey, satellites: backend.satellites)
            var files = decoded.siteFiles ?? []
            files.removeAll { $0.path == SiteFilePath.entryFile }
            files.append(SiteFile(path: SiteFilePath.entryFile, data: Data(page.utf8)))
            let encoded: ArtifactBodyPackage.Encoded
            do {
                encoded = try MobileSpaceBody.encode(decoded.markdown, carrying: ArtifactBodyPackage.Decoded(
                    markdown: decoded.markdown, attachments: decoded.attachments, revision: decoded.revision, siteFiles: files))
            } catch let error as ArtifactBodyPackageError {
                throw MobileSpaceError.refused(error.localizedDescription)
            }
            let file = try await writer.uploadPageBody(encoded.data, pageID: id, keeping: current,
                                                       spaceZoneKey: held.zoneKey == MobileProjection.libraryKey ? nil : held.zoneKey)
            backend.satellites.hold(encoded.data, as: file)
            let saved: MobileSpacePage?
            do {
                saved = try await writer.transaction { write -> MobileSpacePage? in
                    try write.writePageBody(id, body: file, markdown: decoded.markdown, expectedRevision: expectedRevision)
                    return try MobileSpaceReadModel.pages(in: write.replica, ids: [id]).first
                }
            } catch is MobileSpaceBodyMoved {
                throw Self.cardMoved
            }
            if let saved { publish(saved) }
            return file.hash
        }
    }

    /// A card changed on another device, or here, since it was read.
    private static let cardMoved = MobileSpaceError.refused("This card changed on another device meanwhile, so nothing was written. Try again on the card as it is now.")

    /// The daily note of a day (`DailyNote`, `YYYY-MM-DD`), made in My Library with the day's title and
    /// an empty body when the phone holds none. Its id is its day, so the same day made here and on a
    /// Mac is one record. An existing note is returned as it is, in Trash or not.
    func ensureDailyNote(dayKey: String) async throws -> MobileSpacePage {
        guard let title = DailyNote.title(forDayKey: dayKey) else {
            throw MobileSpaceError.refused("“\(dayKey)” is not a day; a day is written YYYY-MM-DD.")
        }
        let id = DailyNote.id(forDayKey: dayKey)
        return try await act { backend in
            let writer = backend.writer
            let existing = try await writer.read { write -> MobileSpacePage? in
                guard try write.heldPage(id) != nil else { return nil }
                return try MobileSpaceReadModel.pages(in: write.replica, ids: [id]).first
            }
            if let existing {
                publish(existing)
                return existing
            }
            let encoded = try Self.encoded("")
            let file = try await writer.uploadPageBody(encoded.data, pageID: id, keeping: nil)
            backend.satellites.hold(encoded.data, as: file)
            let page = try await writer.transaction { write -> MobileSpacePage? in
                // Made meanwhile, by sync bringing the same day from a Mac: that one stands.
                if try write.heldPage(id) == nil { try write.createPage(id, title: title, body: file, markdown: "") }
                return try MobileSpaceReadModel.pages(in: write.replica, ids: [id]).first
            }
            guard let page else { throw MobileSpaceError.notFound }
            publish(page)
            return page
        }
    }

    /// The plan Page of a quarter (`PlanQuarter`), made in My Library with its quarter's title and its
    /// template when the phone holds none, as the Mac's `ensurePlan`. Its id is its quarter, so the same
    /// quarter planned here and on a Mac is one record. An existing plan is returned as it is.
    func ensurePlan(_ period: PlanQuarter) async throws -> MobileSpacePage {
        let id = period.id
        let title = period.title
        let markdown = period.template
        return try await act { backend in
            let writer = backend.writer
            let existing = try await writer.read { write -> MobileSpacePage? in
                guard try write.heldPage(id) != nil else { return nil }
                return try MobileSpaceReadModel.pages(in: write.replica, ids: [id]).first
            }
            if let existing {
                publish(existing)
                return existing
            }
            let encoded = try Self.encoded(markdown)
            let file = try await writer.uploadPageBody(encoded.data, pageID: id, keeping: nil)
            backend.satellites.hold(encoded.data, as: file)
            let page = try await writer.transaction { write -> MobileSpacePage? in
                // Made meanwhile, by sync bringing the same plan from a Mac: that one stands.
                if try write.heldPage(id) == nil { try write.createPage(id, title: title, body: file, markdown: markdown) }
                return try MobileSpaceReadModel.pages(in: write.replica, ids: [id]).first
            }
            guard let page else { throw MobileSpaceError.notFound }
            publish(page)
            return page
        }
    }

    func rename(_ pageID: String, to title: String) async throws {
        guard let clean = MobileSpaceListing.cleanedTitle(title) else { throw MobileSpaceError.invalidName }
        try await writePage(pageID) { try $0.renamePage(pageID, to: clean) }
    }

    /// Move to Trash: the page is kept whole and listed in Trash, where it can be restored.
    func moveToTrash(_ pageID: String) async throws {
        try await writePage(pageID) { try $0.setPageTrashed(pageID, true) }
    }

    func restore(_ pageID: String) async throws {
        try await writePage(pageID) { try $0.setPageTrashed(pageID, false) }
    }

    /// Deletes a page for good, with its comments. It leaves its space, and the pages under it come out
    /// to the top (`forgetPageSpaces`, `forgetPageParents`).
    func deleteForever(_ pageID: String) async throws {
        try await act { backend in
            let organization = try await backend.writer.transaction { write -> MobileSpaceOrganization in
                try write.deletePage(pageID)
                let rows = try write.pageOrganization()
                if rows.spaceIDByPage[pageID] != nil { try write.writePageRow(PageSpaces.membershipKey(pageID: pageID), nil) }
                for row in rows.parents.rowsAfterForgetting([pageID]) {
                    try write.writePageRow(PageParents.key(pageID: row.pageID), nil)
                }
                return try write.pageOrganization()
            }
            published += 1
            pages.removeAll { $0.id == pageID }
            publish(organization)
            (recents ?? MobileSpaceRecents.shared).forget(pageID)
        }
    }

    // MARK: Organizing

    /// **Pin** and **Unpin**: only the learner's own pages pin; pinning again keeps the first moment.
    func setPinned(_ pageID: String, _ pinned: Bool) async throws {
        if pinned {
            guard let page = pages.first(where: { $0.id == pageID }) else { throw MobileSpaceError.notFound }
            guard MobileSpaceListing.canPin(page) else { throw MobileSpaceError.refused("Only your own pages can be pinned.") }
        }
        let value = PagePins.rowValue(at: now())
        try await writeRows { write, rows in
            guard rows.isPinned(pageID) != pinned else { return }
            try write.writePageRow(PagePins.key(pageID: pageID), pinned ? value : nil)
        }
    }

    /// **Move to Space ▸**: the page goes to the space, or out of every space (nil). A space deleted
    /// on another device since is `.notFound` and takes nothing.
    func move(_ pageID: String, toSpace spaceID: String?) async throws {
        guard let page = pages.first(where: { $0.id == pageID }) else { throw MobileSpaceError.notFound }
        guard MobileSpaceListing.canFileInSpace(page) else { throw MobileSpaceError.refused("Only your own pages go in a space.") }
        try await writeRows { write, rows in
            if let spaceID, rows.space(spaceID) == nil { throw MobileSpaceError.notFound }
            for row in rows.pageSpaces.membershipRowsAfterMoving([pageID], to: spaceID) {
                try write.writePageRow(PageSpaces.membershipKey(pageID: row.pageID), row.spaceID)
            }
        }
    }

    /// **Move to Page…** and **Remove from Parent** (nil): only the learner's own Markdown pages nest,
    /// under another of their own out of Trash, and never under themselves or a page under them.
    func setParent(of pageID: String, to parentID: String?) async throws {
        let snapshot = pages
        guard let page = snapshot.first(where: { $0.id == pageID }) else { throw MobileSpaceError.notFound }
        guard MobileSpaceListing.canNest(page) else { throw MobileSpaceError.refused("Only your own pages can be nested.") }
        let ordered = MobileSpaceListing.nestable(snapshot).map(\.id)
        try await writeRows { write, rows in
            guard rows.parents.tree(among: ordered).canSetParent(parentID, for: pageID) else {
                throw MobileSpaceError.refused("A page can’t go under itself or under a page inside it.")
            }
            for row in rows.parents.rowsAfterSettingParent(parentID, for: pageID, among: ordered) {
                try write.writePageRow(PageParents.key(pageID: row.pageID), row.parentID)
            }
        }
    }

    /// Makes a space of pages named `name` and returns its id.
    func createSpace(named name: String) async throws -> String {
        guard let cleaned = PageSpaces.cleanedName(name) else { throw MobileSpaceError.invalidName }
        let id = PageSpaces.newSpaceID()
        try await writeRows { write, _ in try write.writePageRow(PageSpaces.nameKey(spaceID: id), cleaned) }
        return id
    }

    /// Renames a space. One deleted on another device since is `.notFound` and leaves the phone, never
    /// brought back by a new name.
    func renameSpace(_ spaceID: String, to name: String) async throws {
        guard let cleaned = PageSpaces.cleanedName(name) else { throw MobileSpaceError.invalidName }
        try await writeRows { write, rows in
            guard rows.space(spaceID) != nil else { throw MobileSpaceError.notFound }
            try write.writePageRow(PageSpaces.nameKey(spaceID: spaceID), cleaned)
        }
    }

    /// Deletes a space: its name row, and every page row that names it. The pages stay, in All.
    func deleteSpace(_ spaceID: String) async throws {
        try await writeRows { write, rows in
            for row in rows.pageSpaces.membershipRowsAfterDeleting(spaceID) {
                try write.writePageRow(PageSpaces.membershipKey(pageID: row.pageID), nil)
            }
            try write.writePageRow(PageSpaces.nameKey(spaceID: spaceID), nil)
        }
    }

    // MARK: Helpers

    /// Runs an act with the backend, or refuses it while the Space is unavailable; the writer's
    /// refusals come back in the Space's words.
    private func act<T>(_ body: (Backend) async throws -> T) async throws -> T {
        guard let backend = await connect() else {
            isAvailable = false
            throw MobileSpaceError.unavailable
        }
        isAvailable = true
        do {
            return try await body(backend)
        } catch let error as MobileRecordWriterError {
            throw Self.spaceError(error)
        }
    }

    /// One page's record written, then published as the replica reads it back; a page the Space no
    /// longer lists (a reading restored into its notebook) leaves the list.
    private func writePage(_ pageID: String, _ change: @escaping (inout MobileWrite) throws -> Void) async throws {
        try await act { backend in
            let page = try await backend.writer.transaction { write -> MobileSpacePage? in
                try change(&write)
                return try MobileSpaceReadModel.pages(in: write.replica, ids: [pageID]).first
            }
            if let page {
                publish(page)
            } else {
                published += 1
                pages.removeAll { $0.id == pageID }
            }
        }
    }

    /// Rows of the grouping written over the rows as the phone holds them now (another device's since
    /// the last read included), then published as written. A space found gone is published gone.
    private func writeRows(_ change: @escaping (inout MobileWrite, MobileSpaceOrganization) throws -> Void) async throws {
        try await act { backend in
            do {
                let organization = try await backend.writer.transaction { write -> MobileSpaceOrganization in
                    try change(&write, try write.pageOrganization())
                    return try write.pageOrganization()
                }
                publish(organization)
            } catch MobileSpaceError.notFound {
                let organization = try await backend.writer.read { try $0.pageOrganization() }
                publish(organization)
                throw MobileSpaceError.notFound
            }
        }
    }

    private func publish(_ page: MobileSpacePage) {
        published += 1
        if let index = pages.firstIndex(where: { $0.id == page.id }) {
            pages[index] = page
        } else {
            pages = MobileSpaceListing.sorted(pages + [page], by: .created)
        }
    }

    private func publish(_ next: MobileSpaceOrganization) {
        published += 1
        if next != organization { organization = next }
    }

    /// A new page's package; a picture the Markdown names that no page holds is refused.
    private static func encoded(_ markdown: String) throws -> ArtifactBodyPackage.Encoded {
        do {
            return try MobileSpaceBody.encode(markdown, carrying: nil)
        } catch let error as ArtifactBodyPackageError {
            throw MobileSpaceError.refused(error.localizedDescription)
        }
    }

    private static func decodedBody(_ file: FileRef, ownerZoneKey: String, satellites: MobileSatellites) async throws -> ArtifactBodyPackage.Decoded {
        guard let satellite = try await satellites.satellite(file, ownerZoneKey: ownerZoneKey) else { throw MobileSpaceError.unavailable }
        return try MobileSpaceBody.decode(try await satellites.data(satellite), file: file)
    }

    /// The conflict a save meets: the page's text and revision as they are now.
    private static func conflict(_ current: FileRef?, ownerZoneKey: String, satellites: MobileSatellites) async throws -> MobileSpaceError {
        guard let current else { return .conflict(currentMarkdown: "", currentRevision: nil) }
        let decoded = try await decodedBody(current, ownerZoneKey: ownerZoneKey, satellites: satellites)
        return .conflict(currentMarkdown: decoded.markdown, currentRevision: current.hash)
    }

    static func spaceError(_ error: MobileRecordWriterError) -> Error {
        switch error {
        case .zoneNotHeld: return MobileSpaceError.unavailable
        case .emptyTitle: return MobileSpaceError.invalidName
        case .refused(let reason): return MobileSpaceError.refused(reason)
        default: return error
        }
    }
}

extension MobileSpaceStore {
    func readBoard() async throws -> MobileBoardSnapshot {
        try await act { backend in try await backend.writer.read { try $0.boardSnapshot() } }
    }

    func writeBoard(_ change: @escaping (inout MobileWrite) throws -> Void) async throws -> MobileBoardSnapshot {
        try await act { backend in
            try await backend.writer.transaction { writer in
                try change(&writer)
                return try writer.boardSnapshot()
            }
        }
    }

    func boardLinkOptions() async throws -> [MobileBoardLinkOption] {
        try await act { backend in try await backend.writer.read { try $0.boardLinkOptions() } }
    }
}

extension MobileSpaceStore {
    func imageData(for id: String) async throws -> Data {
        try await act { backend in
            guard let held = try await backend.writer.read({ try $0.heldPage(id) }) else { throw MobileSpaceError.notFound }
            guard let file = held.envelope.fields["body"].flatMap(FileRef.init(json:)) else { throw MobileSpaceError.notArrived }
            if file.mime?.hasPrefix("image/") == true {
                guard let satellite = try await backend.satellites.satellite(file, ownerZoneKey: held.zoneKey) else {
                    throw MobileSpaceError.notArrived
                }
                return try await backend.satellites.data(satellite)
            }
            let package = try await Self.decodedBody(file, ownerZoneKey: held.zoneKey, satellites: backend.satellites)
            guard let image = package.attachments.first(where: { $0.mimeType.hasPrefix("image/") }) else {
                throw MobileSpaceError.refused("This page has no image attached.")
            }
            return image.data
        }
    }
}

extension MobileSpaceStore {
    func ideas(in id: String) async throws -> [MobileSpaceIdea] {
        try await act { backend in try await backend.writer.read { try $0.ideas(in: id) } }
    }

    func writeSpaceItems<T>(_ change: @escaping (inout MobileWrite) throws -> T) async throws -> T {
        let result = try await act { backend in try await backend.writer.transaction(change) }
        published += 1
        await refresh()
        return result
    }
}
