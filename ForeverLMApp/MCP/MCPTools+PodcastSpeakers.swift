#if os(macOS)
import Foundation

// MARK: - Who speaks in a podcast
//
// Apple's transcripts number their speakers. ForeverLM puts names in their
// place when the episode makes them clear; these read who is still a number,
// name them, and ask ForeverLM to look again (product owner, 2026-12-30: "so
// that it doesn't say speaker 1 or 2").

extension MCPToolRegistry {
    static var podcastSpeakerToolDefs: [MCPToolDef] {
        [
            MCPToolDef(
                name: "get_podcast_speakers",
                description: "Without source_id: every podcast episode whose transcript still shows numbers (SPEAKER_1) for some of its speakers, newest first, in pages of 100, and whether ForeverLM is about to look for their names. With source_id: that episode's speakers in the order they are first heard, how many turns and words each has, and for the numbered ones evidence of who they are: their first turns, who spoke just before, and turns from the middle and the end. It also names who speaks in the show's other episodes, usually its hosts. Use it before set_podcast_speakers.",
                inputSchema: [
                    "type": "object",
                    "properties": [
                        "source_id": ["type": "string", "description": "The episode. Omit it to list the episodes with numbered speakers."],
                        "offset": ["type": "integer", "description": "Where to go on in the list, from next_offset."],
                    ] as [String: Any],
                    "required": [String](),
                ]
            ),
            MCPToolDef(
                name: "set_podcast_speakers",
                description: "Name the speakers of a podcast episode's transcript, or rename one. Each label is replaced over all of that speaker's turns, on every device; not a word of the transcript changes. Name a speaker only when it is clear who is talking, from get_podcast_speakers or the learner's word, and leave the others as numbers. Two numbers can be the same person. To undo a rename, name the new label back.",
                inputSchema: [
                    "type": "object",
                    "properties": [
                        "source_id": ["type": "string", "description": "The episode, from get_podcast_speakers, list_sources or a search."],
                        "names": [
                            "type": "object",
                            "description": "The label as get_podcast_speakers gives it, and the person's name: {\"SPEAKER_1\": \"Sam Harris\"}.",
                            "additionalProperties": ["type": "string"],
                        ] as [String: Any],
                    ] as [String: Any],
                    "required": ["source_id", "names"],
                ]
            ),
            MCPToolDef(
                name: "identify_podcast_speakers",
                description: "Have ForeverLM look for the names of episodes' numbered speakers in the background, on the model chosen for Podcast Speaker Identification and within the daily background limit. New episodes get this by themselves; use it for older ones, when the learner asks. Whoever isn't clear stays a number. Returns how many were queued; get_podcast_speakers shows what is left.",
                inputSchema: [
                    "type": "object",
                    "properties": [
                        "source_ids": [
                            "type": "array",
                            "items": ["type": "string"],
                            "description": "The episodes.",
                        ] as [String: Any],
                        "all": ["type": "boolean", "description": "true for every episode that shows numbers, instead of source_ids. One model request for each."],
                    ] as [String: Any],
                    "required": [String](),
                ]
            ),
        ]
    }
}

extension MCPDataStore {
    func executePodcastSpeakerTool(name: String, arguments: [String: Any]) async throws -> String? {
        let sourceID = Self.trimmedOrNil(arguments["source_id"] as? String)
        switch name {
        case "get_podcast_speakers":
            guard let sourceID else {
                return try await podcastsWithNumberedSpeakers(offset: max(0, (arguments["offset"] as? NSNumber)?.intValue ?? 0))
            }
            return try await podcastSpeakers(of: sourceID)
        case "set_podcast_speakers":
            guard let sourceID else { throw MCPError.invalidInput("source_id is required. Use get_podcast_speakers.") }
            return try await setPodcastSpeakers(of: sourceID, names: arguments["names"] as? [String: String] ?? [:])
        case "identify_podcast_speakers":
            var ids = sanitizedSourceIDs(((arguments["source_ids"] as? [Any]) ?? []).compactMap { $0 as? String })
            if arguments["all"] as? Bool == true {
                ids = try await notebookFileStorage.performStoreWork { try $0.podcastsWithNumberedSpeakers() }.map(\.sourceID)
            } else if ids.isEmpty {
                throw MCPError.invalidInput("Pass source_ids, or all: true for every episode that shows numbers.")
            }
            for id in ids where arguments["all"] as? Bool != true { _ = try await requirePodcast(id) }
            try await notebookFileStorage.queuePodcastSpeakerNaming(sourceIDs: ids)
            return try jsonString(["queued_count": ids.count])
        default:
            return nil
        }
    }

    private func requirePodcast(_ id: String) async throws -> (article: StudioArticle, transcript: String) {
        guard let source = try await notebookFileStorage.loadSourceWithoutContent(id) else {
            throw MCPError.notFound("No source has the id \(id). Use get_podcast_speakers, list_sources or a search.")
        }
        guard source.sourceType == .podcast else {
            throw MCPError.invalidInput("‘\(source.title)’ is not a podcast episode.")
        }
        guard let transcript = try await notebookFileStorage.performStoreWork({ try $0.loadSourceContent(id) }), !transcript.isEmpty else {
            throw MCPError.invalidInput("‘\(source.title)’ has no transcript yet.")
        }
        return (source, transcript)
    }

    private func podcastsWithNumberedSpeakers(offset: Int) async throws -> String {
        let episodes = try await notebookFileStorage.performStoreWork { try $0.podcastsWithNumberedSpeakers() }
        let page = episodes.dropFirst(offset).prefix(100)
        var payload: [String: Any] = [
            "episode_count": episodes.count,
            "queued_count": episodes.count { $0.isQueued },
            "episodes": page.map {
                ["source_id": $0.sourceID, "title": $0.title, "show": $0.showName, "queued": $0.isQueued] as [String: Any]
            },
        ]
        if offset + page.count < episodes.count { payload["next_offset"] = offset + page.count }
        return try jsonString(payload)
    }

    private func podcastSpeakers(of sourceID: String) async throws -> String {
        let (article, transcript) = try await requirePodcast(sourceID)
        let show = article.domain
        let usual = try await notebookFileStorage.performStoreWork {
            try $0.usualPodcastSpeakers(showName: show, excluding: sourceID)
        }
        let turns = PodcastSpeakerNameInference.labelledTurns(in: transcript)
        var order: [String] = []
        var counts: [String: (turns: Int, words: Int)] = [:]
        for turn in turns {
            if counts[turn.speakerID] == nil { order.append(turn.speakerID) }
            let words = turn.text.split(separator: " ").count
            counts[turn.speakerID, default: (0, 0)].turns += 1
            counts[turn.speakerID, default: (0, 0)].words += words
        }
        let numbered = PodcastSpeakerNameInference.numberedSpeakers(in: transcript)
        var payload: [String: Any] = [
            "source_id": sourceID,
            "title": article.title,
            "show": show,
            "speakers": order.map { label in
                ["label": label, "turns": counts[label]?.turns ?? 0, "words": counts[label]?.words ?? 0] as [String: Any]
            },
            "speakers_in_other_episodes": usual,
        ]
        if !numbered.isEmpty {
            payload["evidence"] = PodcastSpeakerNameInference.evidenceSummary(from: transcript, speakerIDs: Set(numbered))
        }
        return try jsonString(payload)
    }

    private func setPodcastSpeakers(of sourceID: String, names: [String: String]) async throws -> String {
        let (article, transcript) = try await requirePodcast(sourceID)
        let labels = Set(PodcastSpeakerNameInference.labelledTurns(in: transcript).map(\.speakerID))
        var clean: [String: String] = [:]
        for (label, name) in names {
            let label = PodcastSpeakerNameInference.canonicalLabel(label)
            let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard labels.contains(label) else {
                throw MCPError.invalidInput("No turn is labelled ‘\(label)’. The labels are: \(labels.sorted().joined(separator: ", ")).")
            }
            guard name.count <= 80, !name.contains(where: { "[]*:".contains($0) || $0.isNewline }), !name.isEmpty else {
                throw MCPError.invalidInput("‘\(name)’ can't stand as a name.")
            }
            clean[label] = PodcastSpeakerNameInference.canonicalLabel(name)
        }
        guard !clean.isEmpty else {
            throw MCPError.invalidInput("Pass names, such as {\"SPEAKER_1\": \"Sam Harris\"}.")
        }
        let changed = try await notebookFileStorage.namePodcastSpeakers(sourceID: sourceID, names: clean, expected: transcript)
        guard changed else {
            throw MCPError.invalidInput("The transcript changed meanwhile, or already has these names. Read it again with get_podcast_speakers.")
        }
        return try jsonString([
            "source_id": sourceID, "title": article.title, "names": clean,
            "still_numbered": PodcastSpeakerNameInference.numberedSpeakers(
                in: PodcastSpeakerNameInference.naming(clean, in: transcript)
            ),
        ] as [String: Any])
    }
}
#endif
