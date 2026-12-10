#if os(macOS)
import Foundation

// MARK: - Explain This Later over MCP
//
// explain_later is the chat's way to the same round trip the Idea and source
// menus start (`ExplainLaterCoordinator`): keep the thought as an Idea, put a
// dated card on the Board's To review list so Prof brings it back, and have
// the visual explainer drawn. The in-app chat's request is drawn by the app
// on the learner's chat model, the model the chat runs on. Another client is
// told to write the page itself (the connector's rule: author in the client,
// save with ForeverLM's write tools) and to pass its animation_id, so no
// ForeverLM model is spent for it.

extension MCPToolRegistry {
    static var explainLaterToolDefs: [MCPToolDef] {
        [
            MCPToolDef(
                name: "explain_later",
                description: "Keep an idea, or a source the learner half remembers, to come back to later as a visual explainer: the learner's \"explain this later\", \"visualize this for me\", \"I want to see this drawn out\". One call keeps it as an Idea (or the Idea named by idea_id), linked to its sources, and puts a card on the learner's Board in the To review list with a due date (tomorrow unless due_date says otherwise); Prof's morning briefing brings up Board cards on the day they are due. The explainer is a page of working, animated figures with a recall mode, kept under Animations and opened from the card. Called from ForeverLM's own chat, the app draws the page in the background on the learner's chat model (one model call) and the card says when it is ready. From any other client nothing is drawn by ForeverLM: write the page yourself (one self-contained HTML document whose figures are <figure data-recall=\"question\"> elements), save it with save_animation, and pass its animation_id here, or, if you already called explain_later, link it with link_idea (kind artifact) and set it on the card with update_notebook_task (doc_id). Returns the idea_id, the task_id and the due date.",
                inputSchema: [
                    "type": "object",
                    "properties": [
                        "topic": ["type": "string", "description": "What to explain, in the learner's own words. It becomes the Idea's title and the page's title."],
                        "notes": ["type": "string", "description": "Optional: anything more the learner said about it: what confuses them, what they want to see."],
                        "source_ids": [
                            "type": "array",
                            "items": ["type": "string"],
                            "description": "Optional: library sources the explainer stands on, from search_sources_keyword, search_sources_semantic or list_sources. Without any, the page is written from general knowledge and says so.",
                        ],
                        "idea_id": ["type": "string", "description": "Optional: an existing Idea (list_ideas) to explain, instead of jotting a new one."],
                        "due_date": ["type": "string", "description": "Optional: the day to come back to it, YYYY-MM-DD, or today, tomorrow. Defaults to tomorrow."],
                        "animation_id": ["type": "string", "description": "Optional: a page you already saved with save_animation. It is set on the card and linked to the Idea, and nothing is drawn."],
                    ],
                    "required": ["topic"],
                ]
            ),
        ]
    }
}

extension MCPDataStore {
    func executeExplainLaterTool(name: String, arguments: [String: Any], access: MCPAccessContext) async throws -> String? {
        guard name == "explain_later" else { return nil }
        let topic = (arguments["topic"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !IdeaRecord.normalizedTitle(topic).isEmpty else {
            throw MCPError.invalidInput("topic is required: what to explain, in the learner's words.")
        }
        let notes = (arguments["notes"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let rawSources = ((arguments["source_ids"] as? [Any]) ?? []).compactMap { $0 as? String }
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        let ideaID = (arguments["idea_id"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
        let animationID = (arguments["animation_id"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
        let dueAt = try (arguments["due_date"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
            .map { try parseScheduleDate($0, calendar: .current, field: "due_date") }
        let inApp = access.clientID == MCPAccessContext.internalFullAccess.clientID

        if let animationID {
            guard let page = try await existingSiteArtifact(handle: animationID), page.isAnimation else {
                throw MCPError.invalidInput("No animation of yours is named \(animationID). Pass the animation_id save_animation returned.")
            }
        }

        let result = try await Self.fileExplainLater(
            topic: topic,
            notes: notes,
            rawSources: rawSources,
            ideaID: ideaID,
            dueAt: dueAt,
            animationID: animationID,
            draw: inApp
        )

        let filing = result.filing
        let day = ISO8601DateFormatter.dayString(filing.dueAt)
        var payload: [String: Any] = [
            "idea_id": filing.ideaID,
            "task_id": filing.taskID,
            "due_date": day,
            "drawing": filing.drawing,
        ]
        if !result.unresolved.isEmpty { payload["unresolved_sources"] = result.unresolved }
        if animationID != nil {
            payload["message"] = "Kept as an Idea with the page linked, and on the Board in To review for \(day), ready to open from the card."
        } else if filing.drawing {
            payload["message"] = "Kept as an Idea and on the Board in To review for \(day). The explainer is being drawn in the background on the learner's chat model; the card says when it is ready, and Prof brings it up on \(day). Tell the learner that, briefly; there is nothing to wait for."
        } else {
            payload["message"] = "Kept as an Idea and on the Board in To review for \(day). Nothing was drawn: write the explainer here, save it with save_animation (sources: the source_ids), then link_idea (idea_id, kind artifact) and update_notebook_task (task_id, doc_id = the animation_id)."
        }
        return try jsonString(payload)
    }
}

extension MCPDataStore {
    /// Resolve the sources and the Idea against the open library, then file
    /// (and, when asked, draw) through the coordinator the menus use.
    @MainActor
    static func fileExplainLater(
        topic: String,
        notes: String?,
        rawSources: [String],
        ideaID: String?,
        dueAt: Date?,
        animationID: String?,
        draw: Bool
    ) async throws -> (filing: ExplainLaterCoordinator.Filing, unresolved: [String]) {
        let studio = try AppModelBridge.requireStudio()
        var resolved: [String] = []
        var unresolved: [String] = []
        for token in rawSources {
            let id = studio.canonicalSourceID(token)
            if studio.articlesById[id] != nil { resolved.append(id) } else { unresolved.append(token) }
        }
        if !rawSources.isEmpty, resolved.isEmpty {
            throw MCPError.invalidInput("No library source answers to \(unresolved.joined(separator: ", ")). Pass ids from list_sources or a search, or leave source_ids out.")
        }
        if let ideaID, !studio.ideas.contains(where: { $0.id == ideaID }) {
            throw MCPError.notFound("Idea \(ideaID) was not found. Use list_ideas, or leave idea_id out to jot a new one.")
        }
        let filing = try await ExplainLaterCoordinator.shared.explainLater(
            topic: topic,
            notes: notes,
            sourceIDs: resolved,
            ideaID: ideaID,
            dueAt: dueAt,
            animationID: animationID,
            draw: draw,
            in: studio
        )
        return (filing, unresolved)
    }
}

private extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}

private extension ISO8601DateFormatter {
    static func dayString(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = .current
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: date)
    }
}
#endif
