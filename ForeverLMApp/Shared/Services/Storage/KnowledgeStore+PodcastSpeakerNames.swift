// KnowledgeStore: the names of a podcast's numbered speakers.
import Foundation
import SQLite3

/// An episode whose speakers wait to be named (`PodcastSpeakerNamingService`).
struct PodcastSpeakerNamingCandidate: Sendable {
    let sourceID: String
    let title: String
    let showName: String
    let transcript: String
    /// Attempts that failed so far.
    let attemptCount: Int
}

/// An episode that still shows numbers for some of its speakers.
struct PodcastWithNumberedSpeakers: Sendable, Equatable {
    let sourceID: String
    let title: String
    let showName: String
    /// Waiting for ForeverLM to look for the names.
    let isQueued: Bool
}

extension KnowledgeStore {
    static let maximumPodcastSpeakerNamingAttempts = 4

    /// An hour, then 4 and 16.
    static func podcastSpeakerNamingRetryDelay(afterAttempt attempt: Int) -> TimeInterval {
        60 * 60 * pow(4, Double(max(0, attempt - 1)))
    }

    /// The stored text (`sc`) of a podcast shows a number where a name belongs.
    private static let podcastNumberedSpeakerSQL =
        "(instr(sc.content, '[SPEAKER_') > 0 OR instr(sc.content, '[Speaker ') > 0 OR instr(sc.content, '**Speaker ') > 0)"

    private static let podcastShowSQL = "COALESCE(NULLIF(p.show_name, ''), NULLIF(p.domain, ''), 'Podcast')"

    /// Queues an episode for its speakers to be named, afresh when it was
    /// queued before. Inside the caller's transaction when it has one.
    func enqueuePodcastSpeakerNaming(sourceID: String) throws {
        try execBind("""
            INSERT INTO podcast_speaker_naming_queue (source_id, enqueued_at, attempt_count, last_error, retry_after)
            SELECT s.id, ?, 0, NULL, NULL FROM sources s
            WHERE s.id = ? AND s.source_type = 'podcast'
            ON CONFLICT(source_id) DO UPDATE SET attempt_count = 0, last_error = NULL, retry_after = NULL
        """) { stmt in
            sqlite3_bind_double(stmt, 1, Date().timeIntervalSinceReferenceDate)
            bind(stmt, 2, sourceID)
        }
    }

    private static let podcastSpeakerNamingDueSQL = """
        FROM podcast_speaker_naming_queue q
        JOIN sources s ON s.id = q.source_id
        JOIN podcasts p ON p.source_id = q.source_id
        JOIN source_content sc ON sc.source_id = q.source_id
        WHERE s.status = 'active'
          AND q.attempt_count < \(maximumPodcastSpeakerNamingAttempts)
          AND (q.retry_after IS NULL OR q.retry_after <= ?)
          -- The formatting pass names speakers itself and replaces the text.
          AND NOT EXISTS (
              SELECT 1 FROM podcast_transcript_cleanup_queue c
              WHERE c.source_id = q.source_id AND c.format_input_sha256 IS NOT NULL
                AND c.attempt_count < \(maximumPodcastTranscriptCleanupAttempts)
          )
        """

    func podcastSpeakerNamingCandidates(limit: Int, now: Date = Date()) throws -> [PodcastSpeakerNamingCandidate] {
        var candidates: [PodcastSpeakerNamingCandidate] = []
        try queryBind("""
            SELECT q.source_id, COALESCE(NULLIF(p.title, ''), 'Untitled episode'), \(Self.podcastShowSQL),
                   sc.content, q.attempt_count
            \(Self.podcastSpeakerNamingDueSQL)
            ORDER BY q.attempt_count, q.enqueued_at, q.source_id
            LIMIT ?
        """, bind: { stmt in
            sqlite3_bind_double(stmt, 1, now.timeIntervalSinceReferenceDate)
            sqlite3_bind_int(stmt, 2, Int32(limit))
        }) { stmt in
            guard let sourceID = string(stmt, 0), let transcript = string(stmt, 3) else { return }
            candidates.append(PodcastSpeakerNamingCandidate(
                sourceID: sourceID,
                title: string(stmt, 1) ?? "Untitled episode",
                showName: string(stmt, 2) ?? "Podcast",
                transcript: transcript,
                attemptCount: Int(sqlite3_column_int64(stmt, 4))
            ))
        }
        return candidates
    }

    /// Episodes due now. One that waits for its retry time, or ran out of
    /// attempts, is not counted.
    func podcastSpeakerNamingQueueCount(now: Date = Date()) throws -> Int {
        var count = 0
        try queryBind("SELECT COUNT(*) \(Self.podcastSpeakerNamingDueSQL)", bind: { stmt in
            sqlite3_bind_double(stmt, 1, now.timeIntervalSinceReferenceDate)
        }) { stmt in
            count = Int(sqlite3_column_int64(stmt, 0))
        }
        return count
    }

    /// The episode was looked at; whoever is still a number stays one.
    func settlePodcastSpeakerNaming(sourceID: String) throws {
        try execBind("DELETE FROM podcast_speaker_naming_queue WHERE source_id = ?") { stmt in
            bind(stmt, 1, sourceID)
        }
    }

    func recordPodcastSpeakerNamingFailure(
        sourceID: String,
        message: String,
        consumesAttempt: Bool,
        retryAfter: Date
    ) throws {
        try execBind("""
            UPDATE podcast_speaker_naming_queue
            SET attempt_count = attempt_count + ?, last_error = ?, retry_after = ?
            WHERE source_id = ?
        """) { stmt in
            sqlite3_bind_int(stmt, 1, consumesAttempt ? 1 : 0)
            bind(stmt, 2, String(message.prefix(500)))
            sqlite3_bind_double(stmt, 3, retryAfter.timeIntervalSinceReferenceDate)
            bind(stmt, 4, sourceID)
        }
    }

    /// Who speaks in the show's other episodes, most often first: names that
    /// stand over turns in at least two of its 12 newest. One that nobody in them
    /// says, and no title, may still be a host who never gives their name, but
    /// not when it stands in another show too: that is how a wrong name looks
    /// that a model keeps answering with.
    func usualPodcastSpeakers(showName: String, excluding sourceID: String) throws -> [String] {
        var episodesByName: [String: Int] = [:]
        var said = [PodcastSpeakerNameInference.withoutSubscriber(showName)]
        try queryBind("""
            SELECT sc.content, COALESCE(p.title, '')
            FROM podcasts p
            JOIN sources s ON s.id = p.source_id
            JOIN source_content sc ON sc.source_id = p.source_id
            WHERE \(Self.podcastShowSQL) = ? AND p.source_id != ? AND s.status = 'active'
            ORDER BY s.date_added DESC
            LIMIT 12
        """, bind: { stmt in
            bind(stmt, 1, showName)
            bind(stmt, 2, sourceID)
        }) { stmt in
            guard let transcript = string(stmt, 0) else { return }
            said += [string(stmt, 1) ?? "", PodcastSpeakerNameInference.spokenText(of: transcript)]
            let names = Set(PodcastSpeakerNameInference.labelledTurns(in: transcript).map(\.speakerID))
            for name in names where PodcastSpeakerNameInference.isValidPersonName(name) {
                episodesByName[name, default: 0] += 1
            }
        }
        let repeated = try episodesByName.filter { $0.value >= 2 }.filter { name, _ in
            if said.contains(where: { PodcastSpeakerNameInference.isNamed(name, in: $0) }) { return true }
            return try !speaksInAnotherPodcast(name, than: showName)
        }
        return repeated
            .sorted { ($1.value, $0.key) < ($0.value, $1.key) }
            .prefix(8).map(\.key)
    }

    private func speaksInAnotherPodcast(_ name: String, than showName: String) throws -> Bool {
        var found = false
        try queryBind("""
            SELECT EXISTS (
                SELECT 1 FROM podcasts p
                JOIN sources s ON s.id = p.source_id
                JOIN source_content sc ON sc.source_id = p.source_id
                WHERE \(Self.podcastShowSQL) != ? AND s.status = 'active'
                  AND (instr(sc.content, ?) > 0 OR instr(sc.content, ?) > 0)
            )
        """, bind: { stmt in
            bind(stmt, 1, showName)
            bind(stmt, 2, "[\(name)]")
            bind(stmt, 3, "**\(name):**")
        }) { stmt in
            found = sqlite3_column_int(stmt, 0) == 1
        }
        return found
    }

    /// Writes `names` over the transcript's numbers, and what follows any
    /// changed text: its indexes and the copy other devices read. The words stay,
    /// so the ad pass already done on it stands.
    ///
    /// - Parameter expected: the text the names were found in; a transcript that
    ///   changed since is left alone.
    /// - Returns: whether the stored transcript changed.
    @discardableResult
    func namePodcastSpeakers(sourceID: String, names: [String: String], expected: String? = nil) throws -> Bool {
        try relabelPodcastTranscript(sourceID: sourceID, expected: expected) {
            names.isEmpty ? $0 : PodcastSpeakerNameInference.naming(names, in: $0)
        }
    }

    /// Episodes where formatting wrote "NEXT" as a speaker. One still waiting
    /// for its formatting gets a new text from that.
    func podcastsWithNextAsSpeaker() throws -> [String] {
        var ids: [String] = []
        try query("""
            SELECT s.id FROM sources s
            JOIN source_content sc ON sc.source_id = s.id
            WHERE s.source_type = 'podcast' AND s.status = 'active'
              AND (instr(sc.content, '**NEXT:**') > 0 OR instr(sc.content, '**Next:**') > 0)
              AND NOT EXISTS (
                  SELECT 1 FROM podcast_transcript_cleanup_queue c
                  WHERE c.source_id = s.id AND c.format_input_sha256 IS NOT NULL
                    AND c.attempt_count < \(Self.maximumPodcastTranscriptCleanupAttempts)
              )
            ORDER BY s.date_added DESC, s.id
        """) { stmt in
            if let id = string(stmt, 0) { ids.append(id) }
        }
        return ids
    }

    func removeNextAsSpeaker(sourceID: String) throws -> Bool {
        try relabelPodcastTranscript(
            sourceID: sourceID, expected: nil, PodcastSpeakerNameInference.withoutNextAsSpeaker
        )
    }

    /// Episodes with both kinds of label, a turn's own line and one inside the
    /// text; `withoutLabelsInsideTurns` finds those that contradict each other.
    func podcastsWithLabelsInsideTurns() throws -> [String] {
        var ids: [String] = []
        try query("""
            SELECT s.id FROM sources s
            JOIN source_content sc ON sc.source_id = s.id
            WHERE s.source_type = 'podcast' AND s.status = 'active'
              AND instr(sc.content, ':**') > 0 AND instr(sc.content, char(10) || '[') > 0
              AND NOT EXISTS (
                  SELECT 1 FROM podcast_transcript_cleanup_queue c
                  WHERE c.source_id = s.id AND c.format_input_sha256 IS NOT NULL
                    AND c.attempt_count < \(Self.maximumPodcastTranscriptCleanupAttempts)
              )
            ORDER BY s.date_added DESC, s.id
        """) { stmt in
            if let id = string(stmt, 0) { ids.append(id) }
        }
        return ids
    }

    func removeLabelsInsideTurns(sourceID: String) throws -> Bool {
        try relabelPodcastTranscript(
            sourceID: sourceID, expected: nil, PodcastSpeakerNameInference.withoutLabelsInsideTurns
        )
    }

    private func relabelPodcastTranscript(
        sourceID: String,
        expected: String?,
        _ relabel: (String) -> String
    ) throws -> Bool {
        try exec("BEGIN IMMEDIATE")
        do {
            guard let current = try loadSourceContent(sourceID), expected == nil || expected == current else {
                try exec("COMMIT")
                return false
            }
            let named = relabel(current)
            if named != current {
                try writeSourceContent(sourceID: sourceID, content: named)
                try writeStoredWordCount(sourceID: sourceID, text: named)
                try invalidateCanonicalContentIndexes(sourceID: sourceID)
                try retireSourceReviewGuidePreparation(sourceID: sourceID)
                noteStoreChanged()
            }
            try exec("COMMIT")
            return named != current
        } catch {
            try? exec("ROLLBACK")
            throw error
        }
    }

    /// Every episode the learner sees that shows a number for a speaker, newest first.
    func podcastsWithNumberedSpeakers() throws -> [PodcastWithNumberedSpeakers] {
        var episodes: [PodcastWithNumberedSpeakers] = []
        try query("""
            SELECT s.id, COALESCE(NULLIF(p.title, ''), 'Untitled episode'), \(Self.podcastShowSQL),
                   EXISTS (
                       SELECT 1 FROM podcast_speaker_naming_queue q
                       WHERE q.source_id = s.id AND q.attempt_count < \(Self.maximumPodcastSpeakerNamingAttempts)
                   )
            FROM sources s
            JOIN podcasts p ON p.source_id = s.id
            JOIN source_content sc ON sc.source_id = s.id
            WHERE s.source_type = 'podcast' AND s.status = 'active'
              AND \(Self.podcastNumberedSpeakerSQL)
              AND \(Self.podcastEpisodeVisibleSQL(source: "s", podcast: "p"))
            ORDER BY s.date_added DESC, s.id
        """) { stmt in
            guard let sourceID = string(stmt, 0) else { return }
            episodes.append(PodcastWithNumberedSpeakers(
                sourceID: sourceID,
                title: string(stmt, 1) ?? "Untitled episode",
                showName: string(stmt, 2) ?? "Podcast",
                isQueued: sqlite3_column_int(stmt, 3) == 1
            ))
        }
        return episodes
    }
}

extension StorageService {
    /// See `KnowledgeStore.namePodcastSpeakers`; the change is sent to the other devices.
    @discardableResult
    func namePodcastSpeakers(sourceID: String, names: [String: String], expected: String? = nil) throws -> Bool {
        try ensureStoreExists()
        let changed = try knowledgeStore().namePodcastSpeakers(sourceID: sourceID, names: names, expected: expected)
        if changed {
            removeFromSearchIndexes(sourceID)
            scheduleCloudKitSync(.coalesced)
        }
        return changed
    }

    /// See `KnowledgeStore.podcastsWithNextAsSpeaker`; the change is sent to the other devices.
    func removeNextAsSpeaker(sourceID: String) throws -> Bool {
        try ensureStoreExists()
        let changed = try knowledgeStore().removeNextAsSpeaker(sourceID: sourceID)
        if changed {
            removeFromSearchIndexes(sourceID)
            scheduleCloudKitSync(.coalesced)
        }
        return changed
    }

    /// See `KnowledgeStore.podcastsWithLabelsInsideTurns`; the change is sent to the other devices.
    func removeLabelsInsideTurns(sourceID: String) throws -> Bool {
        try ensureStoreExists()
        let changed = try knowledgeStore().removeLabelsInsideTurns(sourceID: sourceID)
        if changed {
            removeFromSearchIndexes(sourceID)
            scheduleCloudKitSync(.coalesced)
        }
        return changed
    }

    /// Queues episodes for ForeverLM to name their speakers, and starts on them.
    func queuePodcastSpeakerNaming(sourceIDs: [String]) throws {
        try ensureStoreExists()
        let store = try knowledgeStore()
        for sourceID in sourceIDs { try store.enqueuePodcastSpeakerNaming(sourceID: sourceID) }
        NotificationCenter.default.post(name: .derivedSourceWorkNeeded, object: nil)
    }
}
