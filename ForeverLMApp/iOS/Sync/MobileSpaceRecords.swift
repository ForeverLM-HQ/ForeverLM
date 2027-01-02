import Foundation

// The Space's records (docs/cloudkit-schema-design.md §3.5.3, §3.5.15, §3.5.30;
// docs/docs-design.md, "The Space"): a page is an Artifact in the learner's `Library` (a team's in its
// space), its text the `body` satellite, and the learner's grouping of pages four kinds of account
// Setting the catalog leaves out (`pageSpace.`, `page.space.`, `page.pinned.`, `page.parent.`). Read
// from the replica's index with the pending patches laid over, and written as the web's
// writer writes them (`createArtifact`, `writeArtifact`, `renameArtifact`,
// `setArtifactArchived`, `deleteArtifact`), so every client makes the same records.

// MARK: - A page's body

/// A page's body as every client stores it (§3.5.15, the Mac's `ArtifactBody`): the `ArtifactBodyPackage`
/// bytes as they are, so the satellite's FileRef `hash` is the package's revision, the one a save
/// compares; a notebook's Notes Doc alone stores gzip Markdown.
enum MobileSpaceBody {
    static let role = "body"
    static let packageMime = "application/vnd.foreverlm.article"
    static let packageFormat = "markdownPackage"
    static let notesMime = "text/markdown"
    /// Lists' preview: the Markdown on one line, at most this many characters (`NotesDoc.previewLimit`).
    static let previewLimit = 280

    /// The text a body's bytes hold, checked against the FileRef's hash.
    static func decode(_ data: Data, file: FileRef) throws -> ArtifactBodyPackage.Decoded {
        if file.mime?.lowercased() == notesMime {
            return ArtifactBodyPackage.Decoded(markdown: String(decoding: data, as: UTF8.self), attachments: [], revision: file.hash)
        }
        return try ArtifactBodyPackage.decode(data, expectedRevision: file.hash)
    }

    /// A page's new package. What the held package carries besides its Markdown goes with it: each
    /// picture the new Markdown still names, and a site's files, so a save from the phone loses nothing
    /// the Mac put in the page. A picture the Markdown names that the page does not hold is refused.
    static func encode(_ markdown: String, carrying held: ArtifactBodyPackage.Decoded?) throws -> ArtifactBodyPackage.Encoded {
        let tokens = Set(try ArtifactBodyPackage.referencedAttachmentTokens(markdown))
        let carried = (held?.attachments ?? []).filter { tokens.contains($0.token) }
        guard !carried.isEmpty else {
            return try ArtifactBodyPackage.encode(markdown: markdown, attachmentDirectory: nil, siteFiles: held?.siteFiles)
        }
        let manager = FileManager.default
        let directory = manager.temporaryDirectory.appendingPathComponent("ForeverLMPageBody-\(UUID().uuidString)", isDirectory: true)
        try manager.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? manager.removeItem(at: directory) }
        for attachment in carried {
            try attachment.data.write(to: directory.appendingPathComponent(attachment.token, isDirectory: false))
        }
        return try ArtifactBodyPackage.encode(markdown: markdown, attachmentDirectory: directory, siteFiles: held?.siteFiles)
    }

    static func preview(_ markdown: String) -> SyncJSON {
        let line = markdown.split(whereSeparator: { $0.isWhitespace || $0.isNewline }).joined(separator: " ")
        return line.isEmpty ? .null : .string(String(line.prefix(previewLimit)))
    }
}

extension MobileSatellites {
    /// Keeps bytes this phone just uploaded in the satellite cache under their FileRef, so the page it
    /// saved opens again without fetching what it already has.
    nonisolated func hold(_ data: Data, as file: FileRef) {
        let url = disk.cacheURL(file)
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: url, options: .atomic)
    }
}

// MARK: - Reading the Space

extension MobileProjection {
    /// Every Setting whose key starts with one of `prefixes` (§3.5.3), by key, in `zoneKey` (the
    /// account's in `Library`). The index row of a Setting is laid over with its pending patch when the
    /// writer queues it (`MobileReplica.reindex`), so what this phone wrote and has not sent yet is read
    /// too: a space of pages made here with no page in it yet is listed. A cleared Setting is no row.
    func settings(withPrefixes prefixes: [String], zoneKey: String = libraryKey) async throws -> [String: SyncJSON] {
        try await replica.read { try Self.settings(withPrefixes: prefixes, zoneKey: zoneKey, in: $0.connection) }
    }

    static func settings(withPrefixes prefixes: [String], zoneKey: String = libraryKey, in connection: SQLiteConnection) throws -> [String: SyncJSON] {
        guard !prefixes.isEmpty else { return [:] }
        let matches = Array(repeating: "substr(key, 1, ?) = ?", count: prefixes.count).joined(separator: " OR ")
        var settings: [String: SyncJSON] = [:]
        try connection.query(
            "SELECT key, value_json FROM m_settings WHERE zone_key = ? AND (\(matches))",
            [.text(zoneKey)] + prefixes.flatMap { [SQLiteValue.integer(Int64($0.count)), .text($0)] }
        ) { row in
            guard let key = row.text(0), let text = row.text(1), let value = try? SyncJSON(parsing: Data(text.utf8)), value != .null else { return }
            settings[key] = value
        }
        return settings
    }
}

/// What the phone's Space shows (§3.5.15, D33): its pages from the index columns of
/// `m_artifacts`, with no payload decoded but each space's root, and the learner's grouping from the
/// four kinds of Setting. Unlike a notebook's Studio (`MobileReadModels.artifacts`), it keeps the pages
/// in Trash and every kind the Mac's Space lists (`MobileSpaceListing.isSpaceRecord`).
enum MobileSpaceReadModel {
    static let libraryKey = MobileProjection.libraryKey

    struct Snapshot: Equatable, Sendable {
        var pages: [MobileSpacePage] = []
        var organization = MobileSpaceOrganization()
        var teams: [MobileSpaceTeam] = []
        var lists = SpaceLists()
        var goals: [MobileSpaceGoal] = []
        var libraryItems: [MobileSpaceLibraryItem] = []
        /// The names of the sources concept cards are about, by source id: what Concepts' source
        /// filter and a card's row show. Only those, not the library's.
        var conceptSourceTitles: [String: String] = [:]
        /// The order chosen for a source's concept cards, by source (`ConceptOrder.Chosen`): what the
        /// Mac's drag or an assistant's `reorder_concept_cards` wrote.
        var conceptOrder: ConceptOrder.Chosen = [:]
        /// The sets of concept cards, in their order (`ConceptSets.listed`): what the Mac's Add to
        /// Set or an assistant's `save_concept_set` wrote.
        var conceptSets: [ConceptSet] = []
        /// The learner's decks of slides, and the slides in them this phone holds, by id.
        var decks = LibraryDecks()
        var slides: [String: MobileSpaceSlide] = [:]
        /// The talks decks and slides are from.
        var slideTalks = SlideTalks()
        /// The slides' speaker notes, to read beside a slide.
        var slideNotes = SlideNotes()
        /// The sets of cards that became decks, so links to them still open.
        var storyMoves = StoryMoves()
    }

    static func snapshot(in replica: MobileReplica) throws -> Snapshot {
        let structure = try MobileProjection.notebookStructure(in: replica)
        let deckRows = try deckRows(in: replica.connection)
        let decks = LibraryDecks(rows: deckRows)
        let pages = try pages(in: replica, spaces: structure.spaces, notebookIDs: Set(structure.notebooks.map(\.notebookID)))
        return Snapshot(pages: pages,
                        organization: try organization(in: replica.connection),
                        teams: teams(in: structure.spaces),
                        lists: try lists(in: replica.connection),
                        goals: try goals(in: replica.connection),
                        libraryItems: try libraryItems(in: replica.connection, structure: structure),
                        conceptSourceTitles: try conceptSourceTitles(for: pages, in: replica.connection),
                        conceptOrder: try conceptOrder(in: replica.connection),
                        conceptSets: try conceptSets(in: replica.connection),
                        decks: decks,
                        slides: try slides(of: decks, in: replica.connection),
                        slideTalks: SlideTalks(rows: deckRows),
                        slideNotes: SlideNotes(rows: deckRows),
                        storyMoves: StoryMoves(rows: deckRows))
    }

    /// The learner's decks of slides, from the account's `slideDeck.<deck id>` Settings.
    static func decks(in connection: SQLiteConnection) throws -> LibraryDecks {
        LibraryDecks(rows: try deckRows(in: connection))
    }

    private static func deckRows(in connection: SQLiteConnection) throws -> [String: Any] {
        try MobileProjection.settings(withPrefixes: [Prefs.Families.slideDeck.prefix], in: connection)
            .compactMapValues { MobileSettingValue.plist($0) }
    }

    /// The slides in `decks` that are in the learner's library, by lowercased id: their titles and
    /// the revision of their page. No other slide is read: a library has thousands, on canvases the
    /// phone does not show.
    static func slides(of decks: LibraryDecks, in connection: SQLiteConnection) throws -> [String: MobileSpaceSlide] {
        try slides(Set(decks.all.filter { !$0.isTrashed }.flatMap(\.slideIDs)), in: connection)
    }

    /// The slides with these lowercased ids, in a deck or not: a link can name one that is only on a canvas.
    static func slides(_ wanted: Set<String>, in connection: SQLiteConnection) throws -> [String: MobileSpaceSlide] {
        guard !wanted.isEmpty else { return [:] }
        var slides: [String: MobileSpaceSlide] = [:]
        try connection.query("""
            SELECT id, title, body_hash, kind, source_ids_json FROM m_artifacts
            WHERE zone_key = ? AND kind IN ('slide', 'animation') AND COALESCE(status, '') != 'archived'
        """, [.text(libraryKey)]) { row in
            guard let id = row.text(0), wanted.contains(id.lowercased()) else { return }
            slides[id.lowercased()] = MobileSpaceSlide(
                id: id, title: row.text(1) ?? "", revision: row.text(2), isCard: row.text(3) == "animation",
                sourceIDs: MobileReadModels.members(row.text(4))
            )
        }
        return slides
    }

    /// When each thing the learner explained comes back, by its lowercased id: the account's
    /// `site.recall.<id>` Settings.
    static func recallStates(in connection: SQLiteConnection) throws -> [String: SiteRecallState] {
        let prefix = Prefs.Families.siteRecall.prefix
        var states: [String: SiteRecallState] = [:]
        for (key, value) in try MobileProjection.settings(withPrefixes: [prefix], in: connection) {
            let state = SiteRecallState(storedValue: MobileSettingValue.plist(value) as? String)
            if !state.isEmpty { states[String(key.dropFirst(prefix.count)).lowercased()] = state }
        }
        return states
    }

    /// The sets of concept cards, from the account's `concept.set.<set id>` Settings.
    static func conceptSets(in connection: SQLiteConnection) throws -> [ConceptSet] {
        let prefix = Prefs.Families.conceptSet.prefix
        let settings = try MobileProjection.settings(withPrefixes: [prefix], in: connection)
        var rows: [String: Any?] = [:]
        for (key, value) in settings { rows[String(key.dropFirst(prefix.count))] = MobileSettingValue.plist(value) }
        return ConceptSets.listed(rows: rows)
    }

    /// The chosen orders of concept cards, from the account's `concept.order.<source id>` Settings.
    static func conceptOrder(in connection: SQLiteConnection) throws -> ConceptOrder.Chosen {
        let prefix = Prefs.Families.conceptOrder.prefix
        let settings = try MobileProjection.settings(withPrefixes: [prefix], in: connection)
        var rows: [String: Any?] = [:]
        for (key, value) in settings { rows[String(key.dropFirst(prefix.count))] = MobileSettingValue.plist(value) }
        return ConceptOrder.chosen(rows: rows)
    }

    /// The name of every source a concept card in `pages` is about, by its id. A source held in
    /// several zones is named by the library's copy first.
    static func conceptSourceTitles(for pages: [MobileSpacePage], in connection: SQLiteConnection) throws -> [String: String] {
        let ids = Set(pages.filter(MobileSpaceListing.isConceptCard).flatMap(\.sourceIDs)).sorted()
        var titles: [String: String] = [:]
        // SQLite's default limit on bound values is far above this, but a library of cards grows.
        let chunk = 500
        for start in stride(from: 0, to: ids.count, by: chunk) {
            let part = Array(ids[start..<min(start + chunk, ids.count)])
            try connection.query("""
                SELECT id, title FROM m_sources WHERE id IN (\(Array(repeating: "?", count: part.count).joined(separator: ", ")))
                ORDER BY CASE zone_key WHEN ? THEN 0 ELSE 1 END, zone_key
            """, part.map { .text($0) } + [.text(libraryKey)]) { row in
                guard let id = row.text(0), let title = row.text(1), !title.isEmpty, titles[id] == nil else { return }
                titles[id] = title
            }
        }
        return titles
    }

    /// The teams this phone holds, by name: the spaces whose root is a team's or a family's (§2.4, the Mac's
    /// `Team`), not a notebook or a page shared on its own. A team with no name yet is listed as Team.
    static func teams(in spaces: [MobileProjection.Space]) -> [MobileSpaceTeam] {
        spaces
            .filter { $0.kind == "team" || $0.kind == "family" }
            .map { space in
                let name = space.name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                return MobileSpaceTeam(id: space.spaceID, name: name.isEmpty ? "Team" : name)
            }
            .sorted { lhs, rhs in
                let order = lhs.name.localizedStandardCompare(rhs.name)
                return order == .orderedSame ? lhs.id < rhs.id : order == .orderedAscending
            }
    }

    static func organization(in connection: SQLiteConnection) throws -> MobileSpaceOrganization {
        let settings = try MobileProjection.settings(withPrefixes: MobileSpaceOrganization.preferenceKeyPrefixes, in: connection)
        return MobileSpaceOrganization(rows: settings.compactMapValues { MobileSettingValue.plist($0) })
    }

    /// The Space's pages, the newest made first: the learner's own in `Library`, then each space's (a
    /// record held in both is listed once, as theirs). With `ids`, only those. A page a member hid is
    /// kept, flagged; a mnemonic reading a notebook holds is listed there alone, unless it is in Trash
    /// (`isListedOnlyInItsNotebook`).
    static func pages(in replica: MobileReplica, ids: Set<String>? = nil, spaces: [MobileProjection.Space]? = nil,
                      notebookIDs: Set<String>? = nil) throws -> [MobileSpacePage] {
        if ids?.isEmpty == true { return [] }
        let connection = replica.connection
        let spaces = Dictionary(try (spaces ?? MobileProjection.spaces(in: replica)).map { ($0.zoneKey, $0) },
                                uniquingKeysWith: { first, _ in first })
        let keys = [libraryKey] + spaces.keys.sorted()
        let marks = try MobileReadModels.Marks(in: connection)
        var notebooks = notebookIDs ?? []
        if notebookIDs == nil {
            try connection.query("""
                SELECT id FROM m_notebooks
                WHERE (status IS NULL OR status NOT IN ('merged', 'moved')) AND COALESCE(merged_into, '') = '' AND COALESCE(moved_to, '') = ''
            """, []) { notebooks.insert($0.text(0) ?? "") }
        }

        var seen = Set<String>()
        var pages: [MobileSpacePage] = []
        let wanted = ids.map { $0.sorted() }
        func placeholders(_ count: Int) -> String { Array(repeating: "?", count: count).joined(separator: ", ") }
        try connection.query("""
            SELECT id, zone_key, kind, title, notebook_id, status, created_at, edited_at, linked_json, linked_url, body_hash, is_draft,
                   source_ids_json
            FROM m_artifacts WHERE zone_key IN (\(placeholders(keys.count)))\(wanted.map { " AND id IN (\(placeholders($0.count)))" } ?? "")
            ORDER BY CASE zone_key WHEN ? THEN 0 ELSE 1 END, zone_key, id
        """, keys.map { .text($0) } + (wanted ?? []).map { .text($0) } + [.text(libraryKey)]) { row in
            let id = row.text(0) ?? ""
            let zoneKey = row.text(1) ?? ""
            let kind = row.text(2) ?? "doc"
            guard MobileSpaceListing.isSpaceRecord(id: id, kind: kind), seen.insert(id).inserted else { return }
            // A Doc in the Doc space made for it (shared on its own, §9.1 `doc`, D5) is a page of this
            // library, the learner's own or one shared with them; any other space's page is its team's.
            let space = spaces[zoneKey]
            let inDocSpace = space?.isDocSpace(of: id) ?? false
            let teamID = zoneKey == libraryKey || inDocSpace ? nil : space?.spaceID
            let writable = space.map { $0.isOwned || $0.permission == "readWrite" } ?? true
            let trashed = row.text(5) == "archived"
            let home = row.text(4).flatMap { $0.isEmpty ? nil : $0 }
            let linked = MobileReadModels.members(row.text(8))
            if kind == MobileSpaceListing.readingKind, !trashed, ([home].compactMap { $0 } + linked).contains(where: notebooks.contains) { return }
            let linkedURL = row.text(9).flatMap { $0.isEmpty ? nil : $0 }
            let created = MobileReadModels.date(row.integer(6))
            let edited = MobileReadModels.date(row.integer(7))
            pages.append(MobileSpacePage(
                id: id, title: row.text(3) ?? "", kind: kind, notebookID: home, linkedNotebookIDs: linked,
                sourceIDs: MobileReadModels.members(row.text(12)), teamID: teamID,
                isDraft: row.integer(11) == 1, isTrashed: trashed, isHidden: marks.isHidden("art", id),
                createdAt: created ?? edited ?? .distantPast, editedAt: edited ?? created ?? .distantPast, bodyRevision: row.text(10),
                linkedURL: linkedURL, isDailyNote: teamID == nil && DailyNote.isDailyNoteID(id),
                isEditableMarkdown: writable && linkedURL == nil && kind != MobileSpaceListing.readingKind && kind != "animation" && kind != "picture"
            ))
        }
        return MobileSpaceListing.sorted(pages, by: .created)
    }

    private static func libraryItems(in connection: SQLiteConnection, structure: MobileProjection.LibraryStructure) throws -> [MobileSpaceLibraryItem] {
        let items = structure.notebooks.compactMap { notebook -> MobileSpaceLibraryItem? in
            guard !notebook.isArchived, !notebook.hidden, notebook.notebookID != NotebookTaskBoard.notebookID else { return nil }
            return MobileSpaceLibraryItem(id: "nb:" + notebook.id, route: .notebook(notebook.notebookID), title: notebook.title,
                                          symbol: "books.vertical", spaceID: notebook.space?.spaceID)
        }
        let spaces = Dictionary(uniqueKeysWithValues: structure.spaces.map { ($0.zoneKey, $0.spaceID) })
        var courses: [MobileSpaceLibraryItem] = []
        try connection.query("""
            SELECT id, zone_key, title FROM m_courses WHERE status IS NOT 'archived' ORDER BY zone_key, id
        """, []) { row in
            guard let id = row.text(0), let zone = row.text(1), let title = row.text(2),
                  zone == libraryKey || spaces[zone] != nil else { return }
            courses.append(MobileSpaceLibraryItem(id: "course:\(zone)/\(id)", route: .course(id), title: title,
                                                  symbol: "graduationcap", spaceID: spaces[zone]))
        }
        return (items + courses).sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
    }

}

extension MobileProjection.Space {
    /// Whether this is the Doc space made for the page `id`: a page shared on its own lives in one, with
    /// its comments, and reads as part of the library (§9.1 `doc`, D5).
    func isDocSpace(of id: String) -> Bool {
        kind == "doc" && primaryID == id
    }
}

// MARK: - Writing the Space

/// A save found the page's body moved since the editor opened it: the revision the record holds now.
struct MobileSpaceBodyMoved: Error, Equatable {
    let currentRevision: String?
}

extension MobileWrite {
    /// Where the phone holds a page: the learner's `Library` first, then a space.
    func pageZoneKey(_ id: String) throws -> String? {
        let keys = try zoneKeys(holding: .artifact, id)
        return keys.first { $0 == Self.libraryKey } ?? keys.first
    }

    /// A page as the phone holds it, its pending patch laid over, with its zone; nil when it holds none.
    func heldPage(_ id: String) throws -> (zoneKey: String, envelope: SyncEnvelope)? {
        guard let zoneKey = try pageZoneKey(id), let envelope = try held(.artifact, id, in: zoneKey) else { return nil }
        return (zoneKey, envelope)
    }

    /// Trash is a status on the page and a delete takes its record: either would reach the owner of
    /// a page someone shared with this account, and everyone else it is shared with.
    private func refuseSharedWithMe(_ id: String, zoneKey: String) throws {
        guard try MobileProjection.spaces(in: replica).contains(where: {
            $0.zoneKey == zoneKey && !$0.isOwned && $0.isDocSpace(of: id)
        }) else { return }
        throw MobileSpaceError.refused("This page was shared with you, so only its owner can delete it. Remove it from your library on your Mac.")
    }

    private func requiredPage(_ id: String) throws -> (zoneKey: String, envelope: SyncEnvelope) {
        guard let page = try heldPage(id) else { throw MobileSpaceError.notFound }
        return page
    }

    /// A new page of the learner's own, a Markdown Doc in `Library` filed in no notebook, as the web's
    /// `createArtifact` makes one: its body uploaded first (`body`), then the record that names it. An
    /// empty page writes no preview, so a page the same id makes on two devices (a daily note) never
    /// clears the other's.
    mutating func createPage(_ id: String, title: String, body: FileRef, markdown: String) throws {
        var patch = RecordPatch(.artifact, id: id)
        patch.changes["kind"] = .value(.string("doc"))
        patch.changes["title"] = .value(.string(title))
        patch.changes["body"] = .value(body.value)
        patch.changes["bodyFormat"] = .value(.string(MobileSpaceBody.packageFormat))
        let preview = MobileSpaceBody.preview(markdown)
        if preview != .null { patch.changes["preview"] = .value(preview) }
        patch.changes["isDraft"] = .value(.bool(false))
        patch.changes["status"] = .value(.string("active"))
        patch.changes["madeBy"] = .value(MadeBy(route: "ios", device: deviceID, at: milliseconds).value)
        patch.changes["createdAt"] = .value(SyncJSON(milliseconds))
        try write(patch, in: Self.libraryKey)
    }

    /// A new concept card of the learner's own, as the Mac's `save_animation` keeps one: an animation
    /// whose site is its body package's files, served at `foreverlm-site://<id>/`, its text copy the
    /// package's Markdown, about `sourceIDs`. A Mac fetches the body and lays its files out as its own.
    mutating func createConceptCard(_ id: String, title: String, body: FileRef, markdown: String, sourceIDs: [String]) throws {
        var patch = RecordPatch(.artifact, id: id)
        patch.changes["kind"] = .value(.string("animation"))
        patch.changes["title"] = .value(.string(title))
        patch.changes["linkedURL"] = .value(.string("\(LocalSiteServing.scheme)://\(id.lowercased())/"))
        if !sourceIDs.isEmpty {
            patch.changes["sourceIDs"] = .elements(Dictionary(sourceIDs.map { ($0, SyncJSON.bool(true)) }, uniquingKeysWith: { first, _ in first }))
        }
        patch.changes["body"] = .value(body.value)
        patch.changes["bodyFormat"] = .value(.string(MobileSpaceBody.packageFormat))
        let preview = MobileSpaceBody.preview(markdown)
        if preview != .null { patch.changes["preview"] = .value(preview) }
        patch.changes["isDraft"] = .value(.bool(false))
        patch.changes["status"] = .value(.string("active"))
        patch.changes["madeBy"] = .value(MadeBy(route: "ios", device: deviceID, at: milliseconds).value)
        patch.changes["createdAt"] = .value(SyncJSON(milliseconds))
        try write(patch, in: Self.libraryKey)
    }

    /// A page's new body, written only while the record still holds the revision the editor opened
    /// (`expectedRevision`, nil for a page that had none), as the web's `writeArtifact` refuses a save
    /// over a body that changed meanwhile: the sync keeps the server's body on a conflict
    /// (`PrivateSyncEngine`), so a save over a moved body would lose one of the two texts unseen.
    mutating func writePageBody(_ id: String, body: FileRef, markdown: String, expectedRevision: String?) throws {
        let page = try requiredPage(id)
        // A team's Page is written in place by every member who may write the team, live together
        // (docs/teams-design.md, "Live team Pages"); one who may only read cannot save it.
        if page.zoneKey != Self.libraryKey, try spaceWriter(page.zoneKey)?.permission == .readOnly {
            throw MobileSpaceError.refused("You can read this team’s page but not change it.")
        }
        let current = page.envelope.fields["body"].flatMap(FileRef.init(json:))?.hash
        guard current == expectedRevision else { throw MobileSpaceBodyMoved(currentRevision: current) }
        var patch = RecordPatch(.artifact, id: id)
        patch.changes["body"] = .value(body.value)
        patch.changes["bodyFormat"] = .value(.string(MobileSpaceBody.packageFormat))
        patch.changes["preview"] = .value(MobileSpaceBody.preview(markdown))
        try write(patch, in: page.zoneKey)
    }

    mutating func renamePage(_ id: String, to title: String) throws {
        let page = try requiredPage(id)
        var patch = RecordPatch(.artifact, id: id)
        patch.changes["title"] = .value(.string(title))
        try write(patch, in: page.zoneKey)
    }

    /// Move to Trash and Restore: the page's `status` (`ArchiveStatus`), which the Mac reads as its
    /// archive date. The record stays whole; `editedAt` moves.
    mutating func setPageTrashed(_ id: String, _ trashed: Bool) throws {
        let page = try requiredPage(id)
        if trashed { try refuseSharedWithMe(id, zoneKey: page.zoneKey) }
        var patch = RecordPatch(.artifact, id: id)
        patch.changes["status"] = .value(.string(trashed ? "archived" : "active"))
        try write(patch, in: page.zoneKey)
    }

    /// Deletes a page for good and the comments on it (same zone, §5.1), as the web's `deleteArtifact`;
    /// in a space only its owner or maker may (`SpaceWriteGuard`).
    mutating func deletePage(_ id: String) throws {
        let page = try requiredPage(id)
        try refuseSharedWithMe(id, zoneKey: page.zoneKey)
        try delete(.artifact, id, in: page.zoneKey)
        for row in try rows("""
            SELECT wire_id FROM ck_records WHERE zone_key = ? AND record_type = ?
            UNION SELECT wire_id FROM ck_patches WHERE zone_key = ? AND record_type = ?
        """, [.text(page.zoneKey), .text(SyncRecordType.comment.rawValue), .text(page.zoneKey), .text(SyncRecordType.comment.rawValue)]) {
            guard try held(.comment, row[0], in: page.zoneKey)?.fields["artifactID"]?.stringValue == id else { continue }
            try delete(.comment, row[0], in: page.zoneKey)
        }
    }

    /// The learner's grouping as the phone holds it now, its pending writes included: what each act
    /// reads again before it writes, so a row another device wrote since the last load is kept.
    func pageOrganization() throws -> MobileSpaceOrganization {
        try MobileSpaceReadModel.organization(in: connection)
    }

    /// One row of the grouping, a Setting only its own writers set (`leftOut`); nil clears it. A row
    /// already holding the value writes nothing, and clearing one the phone never held writes nothing.
    mutating func writePageRow(_ key: String, _ value: String?) throws {
        guard try stringSetting(key) != value else { return }
        try writeLeftOutSetting(key, value)
    }
}

extension MobileRecordWriter {
    /// A page's body package uploaded as its `body` satellite, acknowledged before anything points at it
    /// (§3.5.30 rule 2): in the private `Content` zone, or, for a page that lives in a space (a Doc in
    /// its Doc space), in that space's own zone, where everyone it is shared with reads it.
    func uploadPageBody(_ package: Data, pageID: String, keeping existing: FileRef?, spaceZoneKey: String? = nil) async throws -> FileRef {
        let zoneKey = spaceZoneKey ?? PrivateSyncZones.key(PrivateSyncZones.content)
        guard let blobs,
              let zone = try await replica.perform({ try BlobZone.resolve(zoneKey: zoneKey, in: $0) })
        else { throw MobileSpaceError.unavailable }
        return try await blobs.upload(package, owner: pageID, ownerType: .artifact, role: MobileSpaceBody.role, mime: MobileSpaceBody.packageMime,
                                      encoding: .identity, into: zone, keeping: existing)
    }
}

// MARK: - Live team Pages (docs/teams-design.md, "Live team Pages")

extension MobileWrite {
    /// The space's live key (the Setting `pageLive.key` in its zone) as the phone holds it, its pending
    /// write included; nil while the space has none.
    func spaceLiveKey(in zoneKey: String) throws -> String? {
        guard let value = try held(.setting, MobilePageLiveRoom.settingKey, in: zoneKey)?.fields["value"],
              value["t"]?.stringValue == "string", let key = value["v"]?.stringValue, MobilePageLiveRoom.isKey(key) else { return nil }
        return key
    }

    /// The space's live key, made now when the space has none and this member may write it, as the
    /// Mac's `SpaceLiveKey.ensure`: the Setting's last writer wins, and an editor that hears the key
    /// change joins the new room.
    mutating func ensureSpaceLiveKey(in zoneKey: String) throws -> String? {
        if let key = try spaceLiveKey(in: zoneKey) { return key }
        guard try spaceWriter(zoneKey)?.permission == .readWrite, let key = MobilePageLiveRoom.makeKey() else { return nil }
        var patch = RecordPatch(.setting, id: MobilePageLiveRoom.settingKey)
        patch.changes["key"] = .value(.string(MobilePageLiveRoom.settingKey))
        patch.changes["value"] = .value(.object(["t": .string("string"), "v": .string(key)]))
        patch.changes["updatedBy"] = .value(.string(deviceID))
        try write(patch, in: zoneKey)
        return key
    }

    /// The editor's way into the live room of the page `id`; nil for a page of the learner's own library,
    /// or a space a reader holds before any writer has made its key. The name teammates see is the one
    /// the account goes by (`account.displayName`), else the one the learner's own spaces carry (their
    /// Mac's), else "Teammate".
    mutating func liveRoom(forPage id: String) throws -> MobilePageLiveRoom? {
        guard let zoneKey = try pageZoneKey(id), zoneKey != Self.libraryKey, let key = try ensureSpaceLiveKey(in: zoneKey) else { return nil }
        let chosen = try stringSetting(Prefs.Account.displayName.name)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let own = try MobileProjection.spaces(in: replica).lazy
            .filter(\.isOwned)
            .compactMap { $0.ownerName?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .first { !$0.isEmpty }
        let name = [chosen ?? "", own ?? ""].first { !$0.isEmpty } ?? "Teammate"
        return MobilePageLiveRoom(spaceKey: key, pageID: id, name: name)
    }
}

struct MobileSpaceIdea: Identifiable, Equatable, Sendable {
    let id: String
    var title: String
    var body: String
}

extension MobileSpaceReadModel {
    static func goals(in connection: SQLiteConnection) throws -> [MobileSpaceGoal] {
        var goals: [MobileSpaceGoal] = []
        try connection.query("""
            SELECT id, title, due_at, status FROM m_goals WHERE zone_key = ? AND status IS NOT 'archived'
            ORDER BY due_at, id
        """, [.text(libraryKey)]) { row in
            guard let id = row.text(0), let title = row.text(1), let deadline = MobileReadModels.date(row.integer(2)) else { return }
            goals.append(MobileSpaceGoal(id: id, title: title, deadline: deadline, isDone: row.text(3) == "done"))
        }
        return goals
    }

    static func lists(in connection: SQLiteConnection) throws -> SpaceLists {
        let prefixes = [Prefs.Families.spaceList.prefix, Prefs.Families.spaceListItem.prefix]
        let settings = try MobileProjection.settings(withPrefixes: prefixes, in: connection)
        return SpaceLists(rows: settings.compactMapValues { MobileSettingValue.plist($0) })
    }
}

extension MobileWrite {
    func ideas(in listID: String) throws -> [MobileSpaceIdea] {
        let lists = try MobileSpaceReadModel.lists(in: connection)
        guard lists.list(listID) != nil else { throw MobileSpaceError.notFound }
        let ids = lists.recordIDs(lists.memberships.keys.sorted(), in: listID)
        return try ids.compactMap { try held(.idea, $0, in: Self.libraryKey) }.sorted {
            ($0.fields["editedAt"]?.int64Value ?? 0, $0.id) > ($1.fields["editedAt"]?.int64Value ?? 0, $1.id)
        }.compactMap { record in
            guard let title = record.fields["title"]?.stringValue else { return nil }
            return MobileSpaceIdea(id: record.id, title: title, body: record.fields["body"]?.stringValue ?? "")
        }
    }

    mutating func makeIdeaList(name: String, spaceID: String?) throws -> String {
        guard let name = SpaceLists.cleanedName(name) else { throw MobileSpaceError.invalidName }
        let list = SpaceList(id: SpaceLists.newListID(), kind: .ideas, name: name, createdAt: now, updatedAt: now, trashedAt: nil)
        if let spaceID {
            guard try pageOrganization().space(spaceID) != nil else { throw MobileSpaceError.notFound }
            try writePageRow(PageSpaces.membershipKey(pageID: list.id), spaceID)
        }
        try writePageRow(SpaceLists.listKey(listID: list.id), SpaceLists.rowValue(list))
        return list.id
    }

    mutating func updateIdeaList(_ id: String, name: String? = nil, trashed: Bool? = nil) throws {
        guard let list = try MobileSpaceReadModel.lists(in: connection).list(id) else { throw MobileSpaceError.notFound }
        let name = name ?? list.name
        guard let cleaned = SpaceLists.cleanedName(name) else { throw MobileSpaceError.invalidName }
        let trashedAt: Date? = if let trashed { trashed ? now : nil } else { list.trashedAt }
        guard cleaned != list.name || trashedAt != list.trashedAt else { return }
        let updated = SpaceList(id: id, kind: list.kind, name: cleaned, createdAt: list.createdAt, updatedAt: now, trashedAt: trashedAt)
        try writePageRow(SpaceLists.listKey(listID: id), SpaceLists.rowValue(updated))
    }

    mutating func deleteIdeaList(_ id: String) throws {
        let lists = try MobileSpaceReadModel.lists(in: connection)
        guard lists.list(id)?.isTrashed == true else { throw MobileSpaceError.notFound }
        for membership in lists.itemRowsAfterDeleting(id) {
            try writePageRow(SpaceLists.itemKey(recordID: membership.recordID), nil)
        }
        try writePageRow(PageSpaces.membershipKey(pageID: id), nil)
        try writePageRow(PagePins.key(pageID: id), nil)
        try writePageRow(SpaceLists.listKey(listID: id), nil)
    }

    mutating func saveIdea(_ draft: MobileSpaceIdea, original: MobileSpaceIdea?, listID: String) throws {
        let lists = try MobileSpaceReadModel.lists(in: connection)
        guard lists.list(listID)?.isTrashed == false else { throw MobileSpaceError.notFound }
        guard let title = MobileSpaceListing.cleanedTitle(draft.title) else { throw MobileSpaceError.invalidName }
        guard draft.body.utf8.count <= 16 * 1024 else { throw MobileSpaceError.refused("Idea notes can be at most 16 KB.") }
        var patch = RecordPatch(.idea, id: draft.id)
        if let original {
            guard try held(.idea, draft.id, in: Self.libraryKey) != nil else { throw MobileSpaceError.notFound }
            if draft.title != original.title { patch.changes["title"] = .value(.string(title)) }
            if draft.body != original.body { patch.changes["body"] = .value(draft.body.isEmpty ? .null : .string(draft.body)) }
        } else {
            patch.changes = [
                "kind": .value(.string("idea")),
                "title": .value(.string(title)),
                "body": .value(draft.body.isEmpty ? .null : .string(draft.body)),
                "status": .value(.string("open")),
                "createdAt": .value(SyncJSON(milliseconds)),
                "madeBy": .value(.object(["route": .string("user")])),
            ]
            try writePageRow(SpaceLists.itemKey(recordID: draft.id), listID)
        }
        try write(patch, in: Self.libraryKey)
    }
}

struct MobileSpaceGoal: Identifiable, Equatable, Sendable {
    let id: String
    var title: String
    var deadline: Date
    var isDone: Bool
}

extension MobileWrite {
    mutating func savePlanGoal(_ draft: MobileSpaceGoal, original: MobileSpaceGoal?) throws {
        guard let title = MobileSpaceListing.cleanedTitle(draft.title) else { throw MobileSpaceError.invalidName }
        let calendar = PlanQuarter.gregorian()
        let deadline = calendar.startOfDay(for: draft.deadline)
        var patch = RecordPatch(.goal, id: draft.id)
        if let original {
            guard let held = try held(.goal, draft.id, in: Self.libraryKey), held.fields["status"]?.stringValue != "archived" else {
                throw MobileSpaceError.notFound
            }
            if draft.title != original.title { patch.changes["title"] = .value(.string(title)) }
            if draft.isDone != original.isDone { patch.changes["status"] = .value(.string(draft.isDone ? "done" : "active")) }
        } else {
            patch.changes["title"] = .value(.string(title))
            patch.changes["status"] = .value(.string("active"))
            patch.changes["createdAt"] = .value(SyncJSON(milliseconds))
            patch.changes["startAt"] = .value(SyncJSON(SyncTime.milliseconds(calendar.startOfDay(for: now))))
        }
        if original?.deadline != draft.deadline {
            guard deadline > calendar.startOfDay(for: now) else { throw MobileSpaceError.refused("Choose a future deadline.") }
            patch.changes["dueAt"] = .value(SyncJSON(SyncTime.milliseconds(deadline)))
        }
        try write(patch, in: Self.libraryKey)
    }
}


struct MobileSpaceLibraryItem: Identifiable, Equatable, Sendable {
    let id: String
    let route: MobileShellRoute
    let title: String
    let symbol: String
    let spaceID: String?

}
