import Foundation

/// Where a paper stands in having its reference list read (schema 174, `paper_reference_reads`).
struct PaperReferenceReadState: Equatable, Sendable {
    enum State: String, Sendable {
        /// Owed a read, or begun and not finished (a catalog that did not answer).
        case queued
        /// Read, whatever it found. An empty list is a read too: a scanned paper has none to find.
        case read
    }

    let sourceID: String
    let state: State
    /// The file the list was read from (or will be), as the source stores it.
    let pdfPath: String?
    let parserVersion: Int
    let attemptCount: Int
    let lastError: String?
    let readAt: Date?
    let entryCount: Int
    let linkedCount: Int
    /// "app" for a list the app read, "agent" for one an assistant saved.
    let authoredBy: String?
}

/// A paper whose list is owed a read.
struct PaperReferenceReadCandidate: Equatable, Sendable {
    let sourceID: String
    let attemptCount: Int
}

/// Persistence for papers' reference lists (schema 174).
///
/// Two local-only tables. `paper_references` holds each entry of a paper's list with the link
/// the entry resolved to; `paper_reference_reads` is both the durable queue of papers owed a
/// read and the record of what each read found. The tables are per Mac, and the list they hold
/// travels as one satellite of the paper's Source (`Source.derived.references`,
/// `SourceSatelliteRoles.referencesBody`): published when a read finishes or an assistant saves
/// entries, and merged on another Mac by the entries' words (`InboundSourceFiles.mergeReferences`).
/// A Mac that has read no list keeps the published one whole; one that has read its own takes a
/// link only for an entry it left without one. So a link an assistant found by hand, which no
/// free read of the PDF can remake, reaches every Mac. The queue (`paper_reference_reads`) stays
/// local. The iPhone, which does no ingestion, can read the satellite once it has a Reader for it.
extension KnowledgeStore {

    /// A paper whose catalogs did not answer this many reads in a row is left alone. Its row
    /// stays as the record of what was tried, and an assistant can still fill the list.
    static let maximumPaperReferenceReadAttempts = 5

    // MARK: Schema

    func createPaperReferenceTables() throws {
        try exec("""
            CREATE TABLE IF NOT EXISTS paper_references (
                source_id TEXT NOT NULL REFERENCES sources(id) ON DELETE CASCADE,
                ordinal INTEGER NOT NULL CHECK(ordinal >= 1),
                label TEXT NOT NULL,
                entry_text TEXT NOT NULL,
                title TEXT,
                authors TEXT,
                journal TEXT,
                year TEXT,
                doi TEXT,
                url TEXT,
                link_origin TEXT NOT NULL DEFAULT 'none',
                catalog_checked_at REAL,
                web_search_owed INTEGER NOT NULL DEFAULT 0,
                updated_at REAL NOT NULL,
                PRIMARY KEY (source_id, ordinal)
            ) WITHOUT ROWID
        """)
        try exec("""
            CREATE TABLE IF NOT EXISTS paper_reference_reads (
                source_id TEXT PRIMARY KEY REFERENCES sources(id) ON DELETE CASCADE,
                state TEXT NOT NULL,
                pdf_path TEXT,
                parser_version INTEGER NOT NULL DEFAULT 0,
                enqueued_at REAL NOT NULL,
                attempt_count INTEGER NOT NULL DEFAULT 0,
                last_error TEXT,
                read_at REAL,
                entry_count INTEGER NOT NULL DEFAULT 0,
                linked_count INTEGER NOT NULL DEFAULT 0,
                authored_by TEXT
            )
        """)
        try exec("""
            CREATE INDEX IF NOT EXISTS idx_paper_reference_reads_queue
            ON paper_reference_reads(state, attempt_count, enqueued_at)
        """)
    }

    // MARK: Queue

    /// A paper saved with a file is owed a read when none was made from this file by this
    /// version of the parser. A row already read from the same file is left exactly as it is,
    /// so the save a reader makes on every page turn costs one indexed no-op.
    func enqueuePaperReferenceRead(sourceID: String, pdfPath: String) throws {
        try execute("""
            INSERT INTO paper_reference_reads (source_id, state, pdf_path, enqueued_at)
            VALUES (?, 'queued', ?, ?)
            ON CONFLICT(source_id) DO UPDATE SET
                state = 'queued',
                pdf_path = excluded.pdf_path,
                enqueued_at = excluded.enqueued_at,
                attempt_count = 0,
                last_error = NULL,
                entry_count = CASE
                    WHEN paper_reference_reads.pdf_path IS NOT excluded.pdf_path THEN 0
                    ELSE paper_reference_reads.entry_count
                END,
                linked_count = CASE
                    WHEN paper_reference_reads.pdf_path IS NOT excluded.pdf_path THEN 0
                    ELSE paper_reference_reads.linked_count
                END
            WHERE paper_reference_reads.pdf_path IS NOT excluded.pdf_path
               OR paper_reference_reads.parser_version < ?
               OR (paper_reference_reads.parser_version < ? AND paper_reference_reads.entry_count = 0)
        """, [
            .text(sourceID), .text(pdfPath), .real(Date().timeIntervalSinceReferenceDate),
            .integer(Int64(PaperReferenceParser.rereadsListsBefore)), .integer(Int64(PaperReferenceParser.version)),
        ])
    }

    /// Papers an older parser read, queued to be read again by this one: the list it found, or
    /// found none, is read afresh, and its entries a catalog left without a link are asked again
    /// (`replacePaperReferenceList`). A read the app made only (an assistant's saved list is its
    /// own), and only once per parser version: the read stamps the version it was made with.
    @discardableResult
    func requeueOlderPaperReferenceReads() throws -> Int {
        try execute("""
            UPDATE paper_reference_reads SET
                state = 'queued', attempt_count = 0, last_error = NULL, enqueued_at = ?
            WHERE state = 'read' AND (parser_version < ? OR (parser_version < ? AND (entry_count = 0 OR EXISTS (
                -- Attempts used up while a catalog did not answer: asked once more, the list kept.
                SELECT 1 FROM paper_references e
                WHERE e.source_id = paper_reference_reads.source_id
                  AND e.url IS NULL AND e.catalog_checked_at IS NULL AND e.link_origin != 'agent'
              ))))
              AND COALESCE(authored_by, 'app') = 'app'
        """, [
            .real(Date().timeIntervalSinceReferenceDate),
            .integer(Int64(PaperReferenceParser.rereadsListsBefore)), .integer(Int64(PaperReferenceParser.version)),
        ])
        return Int(try scalarInteger("SELECT changes()", []) ?? 0)
    }

    /// Papers whose first list still owes a web search, queued again so a failed search is
    /// retried. A library re-read never sets the flag, so this does not start a paid search
    /// for papers already in the library.
    @discardableResult
    func requeuePaperReferenceWebSearches() throws -> Int {
        try execute("""
            UPDATE paper_reference_reads SET
                state = 'queued', attempt_count = 0, last_error = NULL, enqueued_at = ?
            WHERE state = 'read' AND COALESCE(authored_by, 'app') = 'app'
              AND EXISTS (
                SELECT 1 FROM paper_references e
                WHERE e.source_id = paper_reference_reads.source_id
                  AND e.web_search_owed = 1 AND e.url IS NULL
              )
        """, [.real(Date().timeIntervalSinceReferenceDate)])
        return Int(try scalarInteger("SELECT changes()", []) ?? 0)
    }

    /// How many of a paper's entries still owe a web search.
    func paperReferenceWebSearchOwedCount(sourceID: String) throws -> Int {
        Int(try scalarInteger(
            "SELECT COUNT(*) FROM paper_references WHERE source_id = ? AND web_search_owed = 1 AND url IS NULL",
            [.text(sourceID)]
        ) ?? 0)
    }

    /// Marks every unlinked catalog-answered entry of a paper's first list as owing a web search.
    func markPaperReferenceWebSearchOwed(sourceID: String) throws {
        try execute("""
            UPDATE paper_references SET web_search_owed = 1, updated_at = ?
            WHERE source_id = ? AND url IS NULL AND link_origin != 'agent'
              AND catalog_checked_at IS NOT NULL
        """, [.real(Date().timeIntervalSinceReferenceDate), .text(sourceID)])
    }

    /// A source that is no longer a paper has no list.
    func dropPaperReferences(sourceID: String) throws {
        try execute("DELETE FROM paper_references WHERE source_id = ?", [.text(sourceID)])
        try execute("DELETE FROM paper_reference_reads WHERE source_id = ?", [.text(sourceID)])
    }

    /// The next papers to read: least tried first, then a paper with no list yet, whose citations
    /// open nothing, before one that only has its list read again by a newer parser (that queues
    /// the whole library at once, as the newest), then the newest queued.
    func paperReferenceReadCandidates(limit: Int) throws -> [PaperReferenceReadCandidate] {
        guard limit > 0 else { return [] }
        var candidates: [PaperReferenceReadCandidate] = []
        try query("""
            SELECT r.source_id, r.attempt_count
            FROM paper_reference_reads r
            JOIN papers p ON p.source_id = r.source_id
            JOIN sources s ON s.id = r.source_id
            WHERE r.state = 'queued' AND r.attempt_count < ? AND s.status = 'active'
            ORDER BY r.attempt_count ASC, r.entry_count > 0 ASC, r.enqueued_at DESC, r.source_id ASC
            LIMIT ?
        """, [.integer(Int64(Self.maximumPaperReferenceReadAttempts)), .integer(Int64(limit))]) { row in
            guard let sourceID = row.text(0) else { return }
            candidates.append(PaperReferenceReadCandidate(sourceID: sourceID, attemptCount: Int(row.integer(1) ?? 0)))
        }
        return candidates
    }

    /// Every paper in the library, in an order that holds from one call to the next.
    func activePaperIDs() throws -> [String] {
        var ids: [String] = []
        try query("""
            SELECT p.source_id FROM papers p JOIN sources s ON s.id = p.source_id
            WHERE s.status = 'active' ORDER BY p.source_id ASC
        """, []) { row in
            if let id = row.text(0) { ids.append(id) }
        }
        return ids
    }

    func paperReferenceReadQueueCount() throws -> Int {
        Int(try scalarInteger(
            "SELECT COUNT(*) FROM paper_reference_reads WHERE state = 'queued' AND attempt_count < ?",
            [.integer(Int64(Self.maximumPaperReferenceReadAttempts))]
        ) ?? 0)
    }

    func paperReferenceReadState(sourceID: String) throws -> PaperReferenceReadState? {
        var found: PaperReferenceReadState?
        try query("""
            SELECT state, pdf_path, parser_version, attempt_count, last_error, read_at,
                   entry_count, linked_count, authored_by
            FROM paper_reference_reads WHERE source_id = ?
        """, [.text(sourceID)]) { row in
            guard let state = row.text(0).flatMap(PaperReferenceReadState.State.init(rawValue:)) else { return }
            found = PaperReferenceReadState(
                sourceID: sourceID,
                state: state,
                pdfPath: row.text(1),
                parserVersion: Int(row.integer(2) ?? 0),
                attemptCount: Int(row.integer(3) ?? 0),
                lastError: row.text(4),
                readAt: row.real(5).map(Date.init(timeIntervalSinceReferenceDate:)),
                entryCount: Int(row.integer(6) ?? 0),
                linkedCount: Int(row.integer(7) ?? 0),
                authoredBy: row.text(8)
            )
        }
        return found
    }

    /// Ends a read: `failure` nil finishes it; a failure (a catalog that did not answer) counts
    /// an attempt and leaves the paper queued until it has had its attempts. The counts are
    /// taken from the entries as stored. Without `countsAttempt` a failure costs no attempt: the
    /// catalog has no searches left today.
    func finishPaperReferenceRead(
        sourceID: String, pdfPath: String?, failure: String?, authoredBy: String, keepQueued: Bool = false, countsAttempt: Bool = true
    ) throws {
        try execute("""
            INSERT INTO paper_reference_reads (source_id, state, enqueued_at)
            VALUES (?, 'queued', ?)
            ON CONFLICT(source_id) DO NOTHING
        """, [.text(sourceID), .real(Date().timeIntervalSinceReferenceDate)])
        let attempts = Int(try scalarInteger(
            "SELECT attempt_count FROM paper_reference_reads WHERE source_id = ?", [.text(sourceID)]
        ) ?? 0)
        let nextAttempts = failure == nil ? 0 : attempts + (countsAttempt ? 1 : 0)
        let finished = failure == nil
            ? !keepQueued
            : nextAttempts >= Self.maximumPaperReferenceReadAttempts
        try execute("""
            UPDATE paper_reference_reads SET
                state = ?,
                pdf_path = COALESCE(?, pdf_path),
                parser_version = ?,
                attempt_count = ?,
                last_error = ?,
                read_at = ?,
                entry_count = (SELECT COUNT(*) FROM paper_references WHERE source_id = ?),
                linked_count = (SELECT COUNT(*) FROM paper_references WHERE source_id = ? AND url IS NOT NULL),
                authored_by = ?
            WHERE source_id = ?
        """, [
            .text(finished ? PaperReferenceReadState.State.read.rawValue : PaperReferenceReadState.State.queued.rawValue),
            .text(pdfPath),
            .integer(Int64(PaperReferenceParser.version)),
            .integer(Int64(nextAttempts)),
            .text(failure.map { String($0.prefix(500)) }),
            .real(Date().timeIntervalSinceReferenceDate),
            .text(sourceID), .text(sourceID),
            .text(authoredBy),
            .text(sourceID),
        ])
        // A finished read, or entries an assistant saved, are what the other Macs lack: queue the paper to be
        // published again (the plan is empty for a source that is not the learner's own).
        if finished { try queueSourceFilesRefresh(sourceID: sourceID) }
    }

    // MARK: Entries

    func loadPaperReferences(sourceID: String) throws -> [PaperReference] {
        var references: [PaperReference] = []
        try query("""
            SELECT ordinal, label, entry_text, title, authors, journal, year, doi, url,
                   link_origin, catalog_checked_at, web_search_owed, updated_at
            FROM paper_references WHERE source_id = ? ORDER BY ordinal
        """, [.text(sourceID)]) { row in
            references.append(PaperReference(
                sourceID: sourceID,
                ordinal: Int(row.integer(0) ?? 0),
                label: row.text(1) ?? "",
                text: row.text(2) ?? "",
                title: row.text(3),
                authors: row.text(4),
                journal: row.text(5),
                year: row.text(6),
                doi: row.text(7),
                url: row.text(8),
                origin: row.text(9).flatMap(PaperReference.LinkOrigin.init(rawValue:)) ?? .none,
                catalogCheckedAt: row.real(10).map(Date.init(timeIntervalSinceReferenceDate:)),
                webSearchOwed: (row.integer(11) ?? 0) != 0,
                updatedAt: Date(timeIntervalSinceReferenceDate: row.real(12) ?? 0)
            ))
        }
        return references
    }

    /// Stores the list a read made, keeping what an earlier read already learned. An entry the
    /// stored list has under the same number and the same words keeps its link, its record and
    /// the date a catalog answered about it; one an assistant authored (`.agent`) is never
    /// replaced by a read; an entry the new read no longer finds is removed. One transaction:
    /// a quit half-way leaves the list as it was.
    func replacePaperReferenceList(sourceID: String, entries: [PaperReference]) throws {
        try exec("BEGIN IMMEDIATE")
        do {
            let existing = Dictionary(
                try loadPaperReferences(sourceID: sourceID).map { ($0.ordinal, $0) },
                uniquingKeysWith: { first, _ in first }
            )
            let incoming = Set(entries.map(\.ordinal))
            for (ordinal, stored) in existing where !incoming.contains(ordinal) && stored.origin != .agent {
                try execute(
                    "DELETE FROM paper_references WHERE source_id = ? AND ordinal = ?",
                    [.text(sourceID), .integer(Int64(ordinal))]
                )
            }
            for entry in entries {
                if let stored = existing[entry.ordinal] {
                    if stored.origin == .agent { continue }
                    if PaperReferenceIdentity.leadKey(of: stored.text) == PaperReferenceIdentity.leadKey(of: entry.text) {
                        // The same entry: a link it found is kept, under the label this read
                        // gives it; one it did not is asked of the catalogs again, since a
                        // new read is a new parser or a catalog that was down.
                        var kept = stored
                        kept.label = entry.label
                        if !stored.isLinked {
                            kept.text = entry.text
                            kept.catalogCheckedAt = nil
                        }
                        if kept != stored {
                            kept.updatedAt = entry.updatedAt
                            try upsertPaperReference(kept)
                        }
                        continue
                    }
                }
                try upsertPaperReference(entry)
            }
            try exec("COMMIT")
        } catch {
            try? exec("ROLLBACK")
            throw error
        }
    }

    /// Saves one entry, replacing whatever the list held under its number.
    func savePaperReference(_ reference: PaperReference) throws {
        try upsertPaperReference(reference)
    }

    /// The entries an assistant authored: each replaces the entry under its number, and with
    /// `replacing` the whole stored list goes first (a list read wrongly, rewritten). One
    /// transaction; the read record is marked finished and agent-authored.
    func savePaperReferencesAuthoredByAgent(
        sourceID: String,
        references: [PaperReference],
        replacing: Bool
    ) throws {
        try exec("BEGIN IMMEDIATE")
        do {
            if replacing {
                try execute("DELETE FROM paper_references WHERE source_id = ?", [.text(sourceID)])
            }
            for reference in references { try upsertPaperReference(reference) }
            try finishPaperReferenceRead(sourceID: sourceID, pdfPath: nil, failure: nil, authoredBy: "agent")
            try exec("COMMIT")
        } catch {
            try? exec("ROLLBACK")
            throw error
        }
    }

    private func upsertPaperReference(_ reference: PaperReference) throws {
        try execute("""
            INSERT INTO paper_references
                (source_id, ordinal, label, entry_text, title, authors, journal, year, doi, url,
                 link_origin, catalog_checked_at, web_search_owed, updated_at)
            VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
            ON CONFLICT(source_id, ordinal) DO UPDATE SET
                label = excluded.label,
                entry_text = excluded.entry_text,
                title = excluded.title,
                authors = excluded.authors,
                journal = excluded.journal,
                year = excluded.year,
                doi = excluded.doi,
                url = excluded.url,
                link_origin = excluded.link_origin,
                catalog_checked_at = excluded.catalog_checked_at,
                web_search_owed = excluded.web_search_owed,
                updated_at = excluded.updated_at
        """, [
            .text(reference.sourceID),
            .integer(Int64(reference.ordinal)),
            .text(reference.label),
            .text(reference.text),
            .text(reference.title),
            .text(reference.authors),
            .text(reference.journal),
            .text(reference.year),
            .text(reference.doi),
            .text(reference.url),
            .text(reference.origin.rawValue),
            .real(reference.catalogCheckedAt?.timeIntervalSinceReferenceDate),
            .integer(reference.webSearchOwed ? 1 : 0),
            .real(reference.updatedAt.timeIntervalSinceReferenceDate),
        ])
    }
}
