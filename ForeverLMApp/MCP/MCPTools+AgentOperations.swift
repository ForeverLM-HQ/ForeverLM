#if os(macOS)
import Foundation

// MARK: - The operations that complete create, read, update and delete
//
// Whatever an assistant can make or read in ForeverLM, it can also change and
// delete (product owner, 2026-12-29: "all these kinds of operations that an
// agent can do should always be CRUD"). These are the ones that were missing
// beside tools that already made or read the same thing.
// `AgentOperationsTests` holds every kind of thing to it, so a new kind
// cannot ship with a gap. Each goes through the storage call the app's own
// menus make, so it syncs and the open window shows it.

extension MCPToolRegistry {
    static var agentOperationToolDefs: [MCPToolDef] {
        [
            MCPToolDef(
                name: "remove_notebook_sources",
                description: "Take sources out of a Notebook, as Remove from Notebook does in the app. The sources stay in the library, with their highlights, cards and chats; only their place in this Notebook goes. Pass the ids list_notebook_sources gives; for a team's Notebook the learner's own source ids work too. A source its followed course brought in stays out afterwards. Returns what was removed and what was not in the Notebook. To delete a source from the library use remove_source or delete_source.",
                inputSchema: [
                    "type": "object",
                    "properties": [
                        "notebook_id": ["type": "string", "description": "The Notebook, from list_notebooks."],
                        "source_ids": [
                            "type": "array",
                            "items": ["type": "string"],
                            "description": "The sources to take out, from list_notebook_sources.",
                        ] as [String: Any],
                    ] as [String: Any],
                    "required": ["notebook_id", "source_ids"],
                ]
            ),
            MCPToolDef(
                name: "remove_goal_sources",
                description: "Take sources off a Goal's pool. The sources stay in the library and in the Goal's Notebook; days they were already put on stay (unschedule_sources takes them off the Schedule). Returns what was removed and what was not on the Goal.",
                inputSchema: [
                    "type": "object",
                    "properties": [
                        "goal_id": ["type": "string", "description": "The Goal, from list_goals."],
                        "source_ids": [
                            "type": "array",
                            "items": ["type": "string"],
                            "description": "The sources to take off, from get_goal.",
                        ] as [String: Any],
                    ] as [String: Any],
                    "required": ["goal_id", "source_ids"],
                ]
            ),
            MCPToolDef(
                name: "delete_open_question",
                description: "Delete one of a Notebook's open questions for good, on the learner's word. A question they have answered is better kept: update_open_question with status resolved.",
                inputSchema: [
                    "type": "object",
                    "properties": [
                        "notebook_id": ["type": "string", "description": "The Notebook, from list_notebooks."],
                        "question_id": ["type": "string", "description": "The question, from list_open_questions."],
                    ] as [String: Any],
                    "required": ["notebook_id", "question_id"],
                ]
            ),
            MCPToolDef(
                name: "delete_notebook_file",
                description: "Move one file of a Notebook's workspace, of any format, to the Mac's Trash, where the learner can get it back. Pass the path exactly as list_notebook_files gives it. An archived Notebook's files are read-only.",
                inputSchema: [
                    "type": "object",
                    "properties": [
                        "notebook_id": ["type": "string", "description": "The Notebook, from list_notebooks."],
                        "path": ["type": "string", "description": "The file's path, from list_notebook_files."],
                    ] as [String: Any],
                    "required": ["notebook_id", "path"],
                ]
            ),
            MCPToolDef(
                name: "delete_course_lecture",
                description: "Delete one lecture of a course, with its list of materials. The sources themselves stay in the library. Get lecture_id from get_course. remove_course_lecture_item takes a single material off instead.",
                inputSchema: [
                    "type": "object",
                    "properties": [
                        "lecture_id": ["type": "string", "description": "The lecture, from get_course."],
                    ] as [String: Any],
                    "required": ["lecture_id"],
                ]
            ),
            MCPToolDef(
                name: "delete_practice",
                description: "Delete a study practice for good, on every device. To stop following one but keep its record, use decide_practice with retire. A practice ForeverLM's own rules proposed can be proposed again once deleted; dismiss it to keep it away.",
                inputSchema: [
                    "type": "object",
                    "properties": [
                        "practice_id": ["type": "string", "description": "The practice, from list_practices."],
                    ] as [String: Any],
                    "required": ["practice_id"],
                ]
            ),
            MCPToolDef(
                name: "create_meeting_action_item",
                description: "Add an action item to a meeting session by hand, after the ones read from its transcript. ForeverLM reads a transcript for action items only while its session has none, so wait for a new session's own items before adding to it. Returns the item with its item_id.",
                inputSchema: [
                    "type": "object",
                    "properties": [
                        "source_id": ["type": "string", "description": "The meeting session, from get_meeting_group."],
                        "text": ["type": "string", "description": "What is to be done, on one line."],
                        "owner": ["type": "string", "description": "Optional: who does it, as the meeting names them."],
                        "due": ["type": "string", "description": "Optional: when it is due, in the meeting's words, such as Friday."],
                    ] as [String: Any],
                    "required": ["source_id", "text"],
                ]
            ),
            MCPToolDef(
                name: "update_meeting_action_item",
                description: "Change a meeting action item's words, owner or due hint. Omit a field to keep it; pass an empty owner or due to clear it. set_meeting_action_item_done ticks it off.",
                inputSchema: [
                    "type": "object",
                    "properties": [
                        "item_id": ["type": "string", "description": "The item, from list_meeting_action_items."],
                        "text": ["type": "string", "description": "The new wording, on one line."],
                        "owner": ["type": "string", "description": "Who does it. Empty clears it."],
                        "due": ["type": "string", "description": "When it is due, such as Friday. Empty clears it."],
                    ] as [String: Any],
                    "required": ["item_id"],
                ]
            ),
            MCPToolDef(
                name: "delete_meeting_action_item",
                description: "Delete one meeting action item for good. Use set_meeting_action_item_done for one that is finished.",
                inputSchema: [
                    "type": "object",
                    "properties": [
                        "item_id": ["type": "string", "description": "The item, from list_meeting_action_items."],
                    ] as [String: Any],
                    "required": ["item_id"],
                ]
            ),
            MCPToolDef(
                name: "delete_learning_bout",
                description: "Delete a learning bout for good, its write-up with it, as if the clock had never run. Only on the learner's word, for a bout started by mistake: abandon_learning_bout lets one go and keeps its time, and write_up_learning_bout corrects a write-up.",
                inputSchema: [
                    "type": "object",
                    "properties": [
                        "bout_id": ["type": "string", "description": "From get_learning_bout."],
                    ] as [String: Any],
                    "required": ["bout_id"],
                ]
            ),
            MCPToolDef(
                name: "update_atlas",
                description: "Rename an Atlas: its topic line changes, its concepts stay as written, and nothing is written by a model. To write it again over the same scope use make_atlas with rebuild.",
                inputSchema: [
                    "type": "object",
                    "properties": [
                        "atlas_id": ["type": "string", "description": "The Atlas, from list_atlases."],
                        "topic": ["type": "string", "description": "The new topic, on one line."],
                    ] as [String: Any],
                    "required": ["atlas_id", "topic"],
                ]
            ),
            MCPToolDef(
                name: "delete_canvas_version",
                description: "Delete one of a canvas's versions kept on this Mac, as Delete in the canvas's Versions… does. The canvas itself does not change. It cannot be undone. Get version_id from list_canvas_versions. Defaults to the canvas open on the Mac; pass canvas_id (list_canvases) for another.",
                inputSchema: [
                    "type": "object",
                    "properties": [
                        "version_id": ["type": "string", "description": "Version ID from list_canvas_versions."],
                        "canvas_id": ["type": "string", "description": "Canvas ID from list_canvases. Pass it in every call. Without it, the one the learner has open, unless your app worked on another lately."],
                    ] as [String: Any],
                    "required": ["version_id"],
                ]
            ),
            MCPToolDef(
                name: "delete_source_audio",
                description: "Delete the text-to-speech audio made for sources, as Delete Cached Audio does in the app, on every device; one that is playing or being made stops first. The sources stay. Making the audio again with generate_source_audio can cost money, so delete it only on the learner's word. A podcast's, video's or meeting's own recording is never touched.",
                inputSchema: [
                    "type": "object",
                    "properties": [
                        "source_ids": [
                            "type": "array",
                            "items": ["type": "string"],
                            "description": "The sources whose audio to delete.",
                        ] as [String: Any],
                    ] as [String: Any],
                    "required": ["source_ids"],
                ]
            ),
            MCPToolDef(
                name: "delete_share_request",
                description: "Withdraw a request the learner made for a source to be shared into a team (request_share): it goes for every member. Another member's request is not the learner's to withdraw; decline_share_request closes it.",
                inputSchema: [
                    "type": "object",
                    "properties": [
                        "request_id": ["type": "string", "description": "The request, from list_share_requests."],
                    ] as [String: Any],
                    "required": ["request_id"],
                ]
            ),
            MCPToolDef(
                name: "get_source_review_guide",
                description: "Read a source's review guide: its key ideas, review questions with answer guides, and connection question, as save_source_review_guide or ForeverLM wrote it. has_guide is false when there is none for the source's current text.",
                inputSchema: [
                    "type": "object",
                    "properties": [
                        "source_id": ["type": "string", "description": "The source, from list_sources or a search."],
                    ] as [String: Any],
                    "required": ["source_id"],
                ]
            ),
            MCPToolDef(
                name: "delete_source_review_guide",
                description: "Delete a source's review guide. The source and its cards stay. ForeverLM writes no new one until the source's text changes; save_source_review_guide saves one at any time.",
                inputSchema: [
                    "type": "object",
                    "properties": [
                        "source_id": ["type": "string", "description": "The source, from list_sources or a search."],
                    ] as [String: Any],
                    "required": ["source_id"],
                ]
            ),
        ]
    }

    static let agentOperationToolNames: Set<String> = [
        "remove_notebook_sources", "remove_goal_sources", "delete_open_question",
        "delete_notebook_file", "delete_course_lecture", "delete_practice",
        "create_meeting_action_item", "update_meeting_action_item", "delete_meeting_action_item",
        "delete_learning_bout", "update_atlas", "delete_canvas_version",
        "delete_source_audio", "delete_share_request", "get_source_review_guide",
        "delete_source_review_guide",
    ]
}

extension MCPDataStore {
    func executeAgentOperationTool(name: String, arguments: [String: Any]) async throws -> String? {
        guard MCPToolRegistry.agentOperationToolNames.contains(name) else { return nil }
        /// A required id, or what to call to find it.
        func required(_ key: String, _ finder: String) throws -> String {
            guard let value = Self.trimmedOrNil(arguments[key] as? String) else {
                throw MCPError.invalidInput("\(key) is required. Use \(finder).")
            }
            return value
        }
        /// A one-line field: nil when it was not passed, empty when it was cleared.
        func line(_ key: String) -> String? {
            (arguments[key] as? String)?
                .components(separatedBy: .newlines).joined(separator: " ")
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }
        let sourceIDs = sanitizedSourceIDs(((arguments["source_ids"] as? [Any]) ?? []).compactMap { $0 as? String })

        do {
            switch name {
            case "remove_notebook_sources":
                let notebook = try resolveMCPNotebookGoal(notebookID: arguments["notebook_id"] as? String, store: try knowledgeStore())
                return try await removePoolSources(sourceIDs, from: notebook, idKey: "notebook_id")
            case "remove_goal_sources":
                let goal = try requireNotebookGoal(try required("goal_id", "list_goals"))
                return try await removePoolSources(sourceIDs, from: goal, idKey: "goal_id")
            case "delete_open_question":
                return try await deleteOpenQuestion(
                    notebookID: arguments["notebook_id"] as? String,
                    questionID: try required("question_id", "list_open_questions")
                )
            case "delete_notebook_file":
                let notebook = try resolveMCPNotebookGoal(notebookID: arguments["notebook_id"] as? String, store: try knowledgeStore())
                let record = try await notebookFileStorage.deleteNotebookFile(
                    notebookID: notebook.id, relativePath: try required("path", "list_notebook_files")
                )
                return try jsonString([
                    "deleted": true, "notebook_id": notebook.id, "path": record.notebookRelativePath,
                    "message": "Moved ‘\(record.name)’ from Notebook ‘\(notebook.title)’ to the Trash.",
                ] as [String: Any])
            case "delete_course_lecture":
                return try await deleteCourseLectureTool(lectureID: try required("lecture_id", "get_course"))
            case "delete_practice":
                let id = try required("practice_id", "list_practices")
                let store = try knowledgeStore()
                guard let practice = try store.loadPractice(id: id) else {
                    throw MCPError.notFound("No study practice has the id \(id). Use list_practices.")
                }
                try store.deletePractice(id: id)
                return try jsonString(["deleted": true, "practice_id": id, "title": practice.title] as [String: Any])
            case "create_meeting_action_item":
                return try await createMeetingActionItem(
                    sourceID: try required("source_id", "get_meeting_group"),
                    text: line("text") ?? "", owner: line("owner"), due: line("due")
                )
            case "update_meeting_action_item":
                return try await updateMeetingActionItem(
                    itemID: try required("item_id", "list_meeting_action_items"),
                    text: line("text"), owner: line("owner"), due: line("due")
                )
            case "delete_meeting_action_item":
                return try await deleteMeetingActionItem(itemID: try required("item_id", "list_meeting_action_items"))
            case "delete_learning_bout":
                let id = try required("bout_id", "get_learning_bout")
                guard let bout = try await notebookFileStorage.loadLearningBout(id) else {
                    throw MCPError.notFound("No learning bout has the id \(id). Use get_learning_bout.")
                }
                try await notebookFileStorage.deleteLearningBout(id)
                return try jsonString(["deleted": true, "bout_id": id, "title": bout.title] as [String: Any])
            case "update_atlas":
                let id = try required("atlas_id", "list_atlases")
                guard let topic = Self.trimmedOrNil(line("topic")) else {
                    throw MCPError.invalidInput("topic is required: the Atlas's new topic line.")
                }
                return try jsonString(try await Self.renameAtlas(id: id, topic: topic))
            case "delete_canvas_version":
                return try jsonString(try await Self.deleteCanvasVersion(
                    canvasID: Self.trimmedOrNil(arguments["canvas_id"] as? String),
                    versionID: try required("version_id", "list_canvas_versions")
                ))
            case "delete_source_audio":
                return try await deleteSourceAudio(sourceIDs)
            case "delete_share_request":
                return try await deleteShareRequestTool(requestID: try required("request_id", "list_share_requests"))
            case "get_source_review_guide":
                let source = try await requireSource(try required("source_id", "list_sources"))
                let guide = try await notebookFileStorage.loadSourceReviewGuide(source.id)
                var payload: [String: Any] = ["source_id": source.id, "title": source.title, "has_guide": guide != nil]
                if let guide {
                    payload["guide"] = guide.guide
                    payload["content_sha256"] = guide.sourceSHA256
                    payload["generated_at"] = KnowledgeStore.iso8601Formatter.string(from: guide.generatedAt)
                }
                return try jsonString(payload)
            case "delete_source_review_guide":
                let source = try await requireSource(try required("source_id", "list_sources"))
                guard try await notebookFileStorage.deleteSourceReviewGuide(source.id) else {
                    throw MCPError.notFound("‘\(source.title)’ has no review guide.")
                }
                return try jsonString(["deleted": true, "source_id": source.id, "title": source.title] as [String: Any])
            default:
                return nil
            }
        } catch let error as KnowledgeStoreError {
            throw MCPError.invalidInput(error.localizedDescription)
        } catch let error as PracticeError {
            throw MCPError.invalidInput(error.localizedDescription)
        } catch let error as AtlasRequestError {
            throw MCPError.notFound(error.localizedDescription)
        }
    }

    private func requireSource(_ id: String) async throws -> StudioArticle {
        guard let source = try await notebookFileStorage.loadSourceWithoutContent(id) else {
            throw MCPError.notFound("No source has the id \(id). Use list_sources or a search.")
        }
        return source
    }

    // MARK: Notebooks and Goals

    /// Sources out of a Notebook's or a Goal's pool. A team's pool holds the
    /// team's copies, so one of the learner's own ids stands for its copy.
    private func removePoolSources(_ ids: [String], from goal: LearningGoalRecord, idKey: String) async throws -> String {
        guard !ids.isEmpty else {
            throw MCPError.invalidInput("Provide at least one source_id to remove.")
        }
        let store = try knowledgeStore()
        if let teamID = goal.teamID {
            guard let team = try store.loadTeam(teamID) else {
                throw MCPError.invalidInput("‘\(goal.title)’ belongs to team \(teamID), which is not on this Mac, so nothing was removed. Call list_teams.")
            }
            guard team.canEdit else {
                throw MCPError.invalidInput(readOnlyRefusal(team, action: "remove sources from ‘\(goal.title)’") + " Nothing was removed.")
            }
        }
        let rejected = LearningGoalItemReviewState.rejected.rawValue
        let held = Set(goal.items.filter { $0.reviewState != rejected }.map(\.sourceID))
        var removing: [String] = []
        var absent: [String] = []
        for id in ids {
            var member: String? = held.contains(id) ? id : nil
            if member == nil, let teamID = goal.teamID, let own = try store.loadSourceWithoutContent(id) {
                let copy = try store.teamSourceCopyID(teamID: teamID, url: own.url)
                if held.contains(copy) { member = copy }
            }
            if let member {
                if !removing.contains(member) { removing.append(member) }
            } else {
                absent.append(id)
            }
        }
        if !removing.isEmpty {
            try await notebookFileStorage.removeCompanionSources(goalID: goal.id, sourceIDs: removing)
        }
        let refreshed = try store.loadLearningGoal(goal.id) ?? goal
        return try jsonString([
            idKey: goal.id,
            "title": goal.title,
            "removed": removing.count,
            "removed_source_ids": removing,
            "not_there": absent,
            "source_count": refreshed.approvedSourceIDs.count,
            "message": removing.isEmpty
                ? "None of these sources is in ‘\(goal.title)’, so nothing changed."
                : "Took \(removing.count) source\(removing.count == 1 ? "" : "s") out of ‘\(goal.title)’. They stay in the library.",
        ] as [String: Any])
    }

    private func deleteOpenQuestion(notebookID: String?, questionID: String) async throws -> String {
        let store = try knowledgeStore()
        let goal = try resolveMCPNotebookGoal(notebookID: notebookID, store: store)
        guard let gap = try store.loadLearningGoalGaps(goalID: goal.id).first(where: { $0.id == questionID }) else {
            throw MCPError.notFound("Open question not found: \(questionID). Use list_open_questions first.")
        }
        try await notebookFileStorage.deleteLearningGoalGap(questionID, goalID: goal.id)
        return try jsonString([
            "deleted": true, "notebook_id": goal.id, "question_id": questionID, "summary": gap.summary,
        ] as [String: Any])
    }

    // MARK: Courses

    private func deleteCourseLectureTool(lectureID: String) async throws -> String {
        let store = try knowledgeStore()
        guard let lecture = try store.loadCourseLectures().first(where: { $0.id == lectureID }) else {
            throw MCPError.notFound("Lecture not found: \(lectureID). Use get_course.")
        }
        let materials = try store.loadCourseLectureItems().filter { $0.lectureId == lectureID }.count
        try await notebookFileStorage.deleteCourseLecture(lectureID)
        return try jsonString([
            "deleted": true,
            "lecture_id": lectureID,
            "course_id": lecture.courseName,
            "number": lecture.number,
            "title": lecture.title ?? NSNull(),
            "materials_taken_off": materials,
            "message": "Deleted lecture \(lecture.number). Its sources stay in the library.",
        ] as [String: Any])
    }

    // MARK: Meeting action items

    private func createMeetingActionItem(sourceID: String, text: String, owner: String?, due: String?) async throws -> String {
        guard !text.isEmpty else { throw MCPError.invalidInput("text is required: what is to be done.") }
        let session = try await requireSource(sourceID)
        guard session.sourceType == .meeting, let group = session.parentGroup else {
            throw MCPError.invalidInput("‘\(session.title)’ is not a session of a meeting series. get_meeting_group lists a series' sessions.")
        }
        let item = try await notebookFileStorage.addMeetingActionItem(
            groupID: try await notebookFileStorage.canonicalMeetingGroupID(group),
            sourceID: session.id, text: text, owner: Self.trimmedOrNil(owner), dueHint: Self.trimmedOrNil(due)
        )
        return try jsonString(["created": true, "action_item": meetingActionItemPayload(item)] as [String: Any])
    }

    private func requireMeetingActionItem(_ id: String) throws -> MeetingActionItem {
        guard let item = try knowledgeStore().loadMeetingActionItem(id) else {
            throw MCPError.notFound("Action item not found: \(id). Call list_meeting_action_items for current item_id values.")
        }
        return item
    }

    private func updateMeetingActionItem(itemID: String, text: String?, owner: String?, due: String?) async throws -> String {
        var item = try requireMeetingActionItem(itemID)
        guard text != nil || owner != nil || due != nil else {
            throw MCPError.invalidInput("Pass text, owner or due: what to change.")
        }
        if let text {
            guard !text.isEmpty else { throw MCPError.invalidInput("text cannot be empty. delete_meeting_action_item deletes the item.") }
            item.text = text
        }
        if let owner { item.owner = Self.trimmedOrNil(owner) }
        if let due { item.dueHint = Self.trimmedOrNil(due) }
        try await notebookFileStorage.updateMeetingActionItem(item)
        return try jsonString(["updated": true, "action_item": meetingActionItemPayload(try requireMeetingActionItem(itemID))] as [String: Any])
    }

    private func deleteMeetingActionItem(itemID: String) async throws -> String {
        let item = try requireMeetingActionItem(itemID)
        try await notebookFileStorage.deleteMeetingActionItem(itemID)
        if try await !notebookFileStorage.hasMeetingActionItems(sourceID: item.sourceID) {
            await MeetingActionItemExtractor.shared.noteItemsCleared(sourceID: item.sourceID)
        }
        return try jsonString(["deleted": true, "item_id": itemID, "text": item.text] as [String: Any])
    }

    // MARK: Atlases and canvas versions

    @MainActor
    private static func renameAtlas(id: String, topic: String) async throws -> [String: Any] {
        let studio = try AppModelBridge.requireStudio()
        let atlas = try await studio.renameAtlas(id: id, topic: AtlasText.capped(topic, characters: AtlasLimits.nameCharacters))
        return ["updated": true, "atlas_id": atlas.id, "topic": atlas.topic]
    }

    @MainActor
    private static func deleteCanvasVersion(canvasID: String?, versionID: String) async throws -> [String: Any] {
        let studio = try AppModelBridge.requireStudio()
        let canvas = try versionedCanvas(canvasID, in: studio)
        guard let version = try await studio.canvasVersions(of: canvas.id).first(where: { $0.id == versionID }) else {
            throw MCPError.notFound("Version not found: \(versionID). list_canvas_versions lists the versions of ‘\(canvas.name)’ this Mac keeps.")
        }
        try await studio.deleteCanvasVersion(version, canvasID: canvas.id)
        return [
            "deleted": true,
            "canvas": ["canvas_id": canvas.id, "name": canvas.name],
            "version_id": versionID,
            "name": version.name,
        ]
    }

    // MARK: Audio

    private func deleteSourceAudio(_ ids: [String]) async throws -> String {
        guard !ids.isEmpty else {
            throw MCPError.invalidInput("Provide at least one source_id whose audio to delete.")
        }
        var sources: [StudioArticle] = []
        for id in ids { sources.append(try await requireSource(id)) }
        var deleted: [[String: Any]] = []
        var without: [String] = []
        for source in sources {
            let stopped = await MainActor.run {
                !SourceAudioGenerationQueue.shared.cancel(sourceIDs: [source.id]).cancelled.isEmpty
            }
            guard stopped || ArticleSpeechAudioCache.hasCachedAudio(sourceID: source.id) else {
                without.append(source.id)
                continue
            }
            await ArticleSpeechCacheDeletion.delete(sourceID: source.id, speech: .shared)
            deleted.append(["source_id": source.id, "title": source.title])
        }
        return try jsonString([
            "deleted": deleted,
            "deleted_count": deleted.count,
            "had_no_audio": without,
        ] as [String: Any])
    }

    // MARK: Teams

    private func deleteShareRequestTool(requestID: String) async throws -> String {
        guard let request = try await notebookFileStorage.loadShareRequest(requestID) else {
            throw MCPError.notFound("No share request with id \(requestID). Use list_share_requests.")
        }
        let team = try await requireTeamRecord(request.teamID)
        guard team.canEdit else {
            throw MCPError.invalidInput(readOnlyRefusal(team, action: "withdraw a request"))
        }
        let me = try await notebookFileStorage.loadTeamMembers(teamID: request.teamID).first(where: { $0.isCurrentUser })
        if let asker = request.requestedByRecordName, asker != me?.userRecordName {
            throw MCPError.invalidInput("\(request.requestedByDisplayName ?? "Another member") made this request, so it is theirs to withdraw. decline_share_request closes it for everyone.")
        }
        try await notebookFileStorage.deleteShareRequest(requestID)
        return try jsonString([
            "deleted": true,
            "request_id": requestID,
            "message": "Withdrew the request for \(request.title ?? request.url).",
        ] as [String: Any])
    }
}
#endif
