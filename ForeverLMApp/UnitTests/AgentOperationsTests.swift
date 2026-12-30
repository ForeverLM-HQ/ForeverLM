import Foundation
import Testing
@testable import ForeverLM

#if os(macOS)

/// Whatever an agent can make in ForeverLM it can also read, change and
/// delete (product owner, 2026-12-29: "all these kinds of operations that an
/// agent can do should always be CRUD"). `things` lists every kind of thing;
/// a new tool that makes something fails `everyMakerIsAccountedFor` until its
/// kind is listed here with all four, or with the reason one is missing.
@Suite("Agents can create, read, update and delete everything")
struct AgentOperationsTests {
    /// How one of the four is done: by these tools, or why there is none.
    enum Operation {
        case toolNames([String])
        case none(String)

        static func by(_ names: String...) -> Operation { .toolNames(names) }

        var tools: [String] {
            if case .toolNames(let names) = self { return names }
            return []
        }
    }

    struct Thing {
        let name: String
        let create: Operation
        let read: Operation
        let update: Operation
        let delete: Operation

        init(_ name: String, create: Operation, read: Operation, update: Operation, delete: Operation) {
            self.name = name
            self.create = create
            self.read = read
            self.update = update
            self.delete = delete
        }

        var operations: [(String, Operation)] {
            [("create", create), ("read", read), ("update", update), ("delete", delete)]
        }
    }

    static let things: [Thing] = [
        // The library
        Thing("source",
              create: .by("add_source", "add_sources", "import_paper_from_url", "import_local_pdf_as_paper", "import_local_file",
                          "import_connector_paper", "import_video_cited_paper", "import_video_overview", "import_gemini_notebook",
                          "generate_explainer", "generate_explainer_video", "explain_later"),
              read: .by("get_source_content", "list_sources", "filter_sources"),
              update: .by("update_source", "update_source_content", "move_source_type", "import_podcast_youtube_transcript",
                          "attach_pdf_to_paper", "attach_supplementary_pdf", "attach_text_file_to_source"),
              delete: .by("delete_source", "remove_source")),
        Thing("source audio",
              create: .by("generate_source_audio"), read: .by("get_source_audio_status"),
              update: .none("Audio is made again, not edited: generate_source_audio."),
              delete: .by("delete_source_audio")),
        Thing("source review guide",
              create: .by("save_source_review_guide"), read: .by("get_source_review_guide"),
              update: .by("save_source_review_guide"), delete: .by("delete_source_review_guide")),
        Thing("podcast's speaker names",
              create: .by("set_podcast_speakers", "identify_podcast_speakers"), read: .by("get_podcast_speakers"),
              update: .by("set_podcast_speakers"),
              delete: .none("A turn always has a label; set_podcast_speakers puts the number back.")),
        Thing("article reading view",
              create: .by("make_article_reading_view"), read: .by("get_article_reading_view"),
              update: .by("make_article_reading_view", "set_article_reading_view_shown"), delete: .by("clear_article_reading_view")),
        Thing("walkthrough",
              create: .by("generate_walkthrough", "save_walkthrough"), read: .by("get_walkthrough", "list_walkthroughs"),
              update: .by("save_walkthrough"), delete: .by("delete_walkthrough")),
        Thing("paper references",
              create: .by("save_paper_references"), read: .by("get_paper_references", "check_paper_citations"), update: .by("save_paper_references"),
              delete: .none("The paper's own printed list; save_paper_references with replace takes entries off.")),
        Thing("cited paper found in a video",
              create: .by("scan_video_for_cited_papers"), read: .by("list_video_cited_papers"),
              update: .by("update_video_cited_paper_status"), delete: .by("update_video_cited_paper_status")),
        Thing("highlight",
              create: .by("create_source_highlight"), read: .by("list_source_highlights"),
              update: .by("update_source_highlight"), delete: .by("delete_source_highlight")),
        Thing("picture",
              create: .by("generate_image", "save_image"), read: .by("get_image", "list_images"),
              update: .by("rename_image", "generate_image"), delete: .by("delete_image")),

        // Notebooks and Goals
        Thing("Notebook",
              create: .by("create_notebook"), read: .by("get_notebook", "list_notebooks"),
              update: .by("update_notebook", "update_notebook_notes", "append_notebook_notes"), delete: .by("delete_notebook")),
        Thing("Notebook's sources",
              create: .by("add_notebook_sources"), read: .by("list_notebook_sources"),
              update: .by("reorder_notebook_sources", "set_notebook_source_selection"), delete: .by("remove_notebook_sources")),
        Thing("Notebook file",
              create: .by("write_notebook_markdown_file"), read: .by("read_notebook_markdown_file", "list_notebook_files"),
              update: .by("write_notebook_markdown_file"), delete: .by("delete_notebook_file")),
        Thing("Notebook collection",
              create: .by("update_notebook_collection"), read: .by("list_notebook_collections"),
              update: .by("update_notebook_collection"), delete: .by("update_notebook_collection")),
        Thing("open question",
              create: .by("create_open_question"), read: .by("list_open_questions"),
              update: .by("update_open_question"), delete: .by("delete_open_question")),
        Thing("Goal",
              create: .by("create_learning_goal"), read: .by("get_goal", "list_goals"),
              update: .by("update_learning_goal", "reorder_goals"), delete: .by("delete_learning_goal")),
        Thing("Goal's sources",
              create: .by("add_goal_sources"), read: .by("get_goal"),
              update: .by("review_suggested_sources"), delete: .by("remove_goal_sources")),
        Thing("Idea",
              create: .by("create_idea"), read: .by("list_ideas"), update: .by("update_idea"), delete: .by("delete_idea")),
        Thing("Idea link",
              create: .by("link_idea"), read: .by("list_ideas"),
              update: .none("A link has nothing to change but its two ends."), delete: .by("unlink_idea")),
        Thing("direction",
              create: .by("propose_directions"), read: .by("list_directions"),
              update: .by("update_direction"), delete: .by("delete_direction")),
        Thing("list of goals and ideas",
              create: .by("create_space_list"), read: .by("list_space_lists"),
              update: .by("update_space_list"), delete: .by("delete_space_list")),
        Thing("space of pages",
              create: .by("update_space"), read: .by("list_spaces"), update: .by("update_space"), delete: .by("update_space")),
        Thing("working note",
              create: .by("save_working_note"), read: .by("list_working_notes"),
              update: .by("update_working_note"), delete: .by("forget_working_note")),

        // Pages, sites and concept cards
        Thing("page",
              create: .by("create_doc", "generate_report", "append_to_daily_note", "adopt_page"), read: .by("read_doc", "list_docs", "get_daily_note", "get_plan"),
              update: .by("edit_doc", "write_doc", "update_doc", "append_to_daily_note"), delete: .by("delete_doc")),
        Thing("page comment",
              create: .by("comment_on_doc"), read: .by("list_doc_comments"),
              update: .by("update_doc_comment"), delete: .by("delete_doc_comment")),
        Thing("page's published copy",
              create: .by("publish_doc"), read: .by("list_docs"), update: .by("publish_doc"), delete: .by("unpublish_doc")),
        Thing("linked page",
              create: .by("link_page", "link_google_doc"), read: .by("list_docs"),
              update: .by("update_doc"), delete: .by("unlink_page", "unlink_google_doc")),
        Thing("page passage's chat",
              create: .by("link_doc_passage_to_chat"), read: .by("list_doc_chats"),
              update: .none("A link has nothing to change but its two ends."), delete: .by("unlink_doc_chat")),
        Thing("audio overview",
              create: .by("generate_audio_overview"), read: .by("list_docs", "get_source_content"),
              update: .by("update_doc", "update_source_content"), delete: .by("delete_doc")),
        Thing("site",
              create: .by("save_site"), read: .by("read_site_file"),
              update: .by("edit_site_file", "replace_site_text", "save_site"), delete: .by("delete_doc")),
        Thing("slide",
              create: .by("save_slides", "move_site_slides"), read: .by("list_slides", "get_slide"),
              update: .by("save_slides", "edit_slide"), delete: .by("delete_slide")),
        Thing("deck of slides",
              create: .by("save_slide_deck"), read: .by("list_slide_decks", "get_slide_deck"),
              update: .by("save_slide_deck", "save_slides"), delete: .by("delete_slide_deck")),
        Thing("concept card or animation",
              create: .by("save_animation"), read: .by("list_animations", "read_site_file"),
              update: .by("save_animation", "edit_site_file", "reorder_concept_cards"), delete: .by("delete_animation")),
        Thing("concept card set",
              create: .by("save_concept_set", "edit_concept_web"), read: .by("get_concept_web"),
              update: .by("save_concept_set", "edit_concept_web"), delete: .by("edit_concept_web")),
        Thing("card inside a story",
              create: .by("edit_card_story"), read: .by("get_card_story"),
              update: .by("edit_card_story"), delete: .by("edit_card_story")),
        Thing("mnemonic reading",
              create: .by("generate_mnemonic_reading", "save_mnemonic_reading"), read: .by("get_mnemonic_reading"),
              update: .by("save_mnemonic_reading"), delete: .by("delete_doc")),

        // Canvases and Atlases
        Thing("canvas",
              create: .by("create_canvas"), read: .by("list_canvases", "get_knowledge_map"),
              update: .by("update_canvas"), delete: .by("delete_canvas")),
        Thing("canvas card",
              create: .by("place_on_canvas", "build_canvas"), read: .by("get_knowledge_map"),
              update: .by("update_canvas_card", "arrange_on_canvas"), delete: .by("take_off_canvas")),
        Thing("canvas region",
              create: .by("canvas_region"), read: .by("get_knowledge_map"), update: .by("canvas_region"), delete: .by("canvas_region")),
        Thing("canvas arrow",
              create: .by("canvas_arrow"), read: .by("get_knowledge_map"), update: .by("canvas_arrow"), delete: .by("canvas_arrow")),
        Thing("canvas version",
              create: .by("save_canvas_version"), read: .by("list_canvas_versions"),
              update: .none("A version is the canvas as it was; restore_canvas_version brings it back."),
              delete: .by("delete_canvas_version")),
        Thing("Atlas",
              create: .by("make_atlas"), read: .by("get_atlas", "list_atlases"), update: .by("update_atlas", "make_atlas"), delete: .by("delete_atlas")),

        // Memory and reviews
        Thing("card to check",
              create: .by("save_card_drafts", "draft_cards", "make_cards_from_canvas"), read: .by("list_cards"),
              update: .by("update_card", "set_card_details"), delete: .by("triage_cards")),
        Thing("Memory card",
              create: .by("triage_cards"), read: .by("list_cards", "get_due_cards"),
              update: .by("update_card", "move_card_to_slide"), delete: .by("update_card")),
        Thing("review or chat",
              create: .by("start_review_session", "import_review_chat"), read: .by("get_review_sessions", "get_review_session_transcript"),
              update: .by("update_review_session", "update_review_session_sources"), delete: .by("delete_review_session")),
        Thing("study practice",
              create: .by("set_practice"), read: .by("list_practices"),
              update: .by("set_practice", "decide_practice"), delete: .by("delete_practice")),

        // Courses
        Thing("course",
              create: .by("create_course", "generate_course", "import_youtube_playlist", "import_teachable_course"), read: .by("get_course", "list_courses"),
              update: .by("update_course"), delete: .by("delete_course")),
        Thing("lecture",
              create: .by("create_course_lecture"), read: .by("get_course"),
              update: .by("rename_course_lecture"), delete: .by("delete_course_lecture")),
        Thing("lecture material",
              create: .by("add_source_to_lecture", "add_paper_to_lecture", "add_textbook_to_course", "save_course_textbook_readings"),
              read: .by("get_course", "get_lecture_papers"),
              update: .by("add_source_to_lecture", "save_course_textbook_readings"), delete: .by("remove_course_lecture_item")),
        Thing("course quiz",
              create: .by("save_course_quiz", "generate_course_quizzes"), read: .by("get_course_quiz"),
              update: .by("save_course_quiz", "rename_course_quiz", "set_course_quiz_picture", "add_course_quiz_pictures"),
              delete: .by("delete_course_quiz")),

        // The day, tasks and meetings
        Thing("scheduled reading",
              create: .by("assign_sources_to_day"), read: .by("get_schedule"),
              update: .by("assign_sources_to_day", "set_source_completion"), delete: .by("unschedule_sources", "clear_schedule_day")),
        Thing("calendar event",
              create: .by("create_calendar_event"), read: .by("get_calendar_events"),
              update: .by("update_calendar_event"), delete: .by("delete_calendar_event")),
        Thing("learning bout",
              create: .by("start_learning_bout"), read: .by("get_learning_bout"),
              update: .by("end_learning_bout", "write_up_learning_bout", "set_learning_bout_break"), delete: .by("delete_learning_bout")),
        Thing("day's log",
              create: .none("ForeverLM writes down what it saw the learner do; nobody else may."),
              read: .by("get_day_activity"), update: .none("It is a record."), delete: .by("delete_day_activity")),
        Thing("task",
              create: .by("create_notebook_task"), read: .by("list_notebook_tasks"),
              update: .by("update_notebook_task"), delete: .by("delete_notebook_task")),
        Thing("scheduled task",
              create: .by("create_scheduled_task"), read: .by("get_scheduled_task", "list_scheduled_tasks"),
              update: .by("update_scheduled_task"), delete: .by("delete_scheduled_task")),
        Thing("meeting series",
              create: .by("import_meeting_transcript_files"), read: .by("get_meeting_group", "list_meeting_groups"),
              update: .by("rename_group", "set_meeting_schedule", "set_meeting_folder_image", "attach_meeting_artifact"), delete: .by("delete_meeting_group")),
        Thing("meeting action item",
              create: .by("create_meeting_action_item"), read: .by("list_meeting_action_items"),
              update: .by("update_meeting_action_item", "set_meeting_action_item_done"), delete: .by("delete_meeting_action_item")),

        // Teams and what ForeverLM follows
        Thing("team",
              create: .by("create_team"), read: .by("list_teams"), update: .by("rename_team"), delete: .by("delete_team", "leave_team")),
        Thing("team's copy",
              create: .by("share_with_team", "share_notebook"), read: .by("list_sources", "list_docs"),
              update: .by("update_source", "edit_doc"), delete: .by("delete_source", "delete_doc", "delete_notebook")),
        Thing("team assignment",
              create: .by("assign_to_member"), read: .by("list_assignments"),
              update: .by("update_notebook_task"), delete: .by("delete_notebook_task")),
        Thing("share request",
              create: .by("request_share"), read: .by("list_share_requests"),
              update: .none("A request is withdrawn and asked again; an editor answers it with fulfil or decline."),
              delete: .by("delete_share_request")),
        Thing("followed YouTube channel",
              create: .by("follow_youtube_channel", "follow_youtube_liked_videos", "follow_youtube_foreverlm_playlist"), read: .by("get_plugin_connections"),
              update: .none("A channel is followed or not."), delete: .by("unfollow_youtube_channel")),
    ]

    /// Tools whose name starts like a maker's and that make nothing of the learner's.
    static let makesNothing: [String: String] = [
        "create_x_post": "Posts in public on X, where only X's own app changes or removes a post.",
    ]

    static let makingVerbs = [
        "add_", "adopt_", "append_to_", "assign_", "attach_", "build_", "comment_on_", "create_", "draft_", "follow_",
        "generate_", "import_", "link_", "make_", "place_", "propose_", "publish_", "request_", "save_", "share_", "start_",
    ]

    @Test("Every kind of thing has all four, or says why not, by tools that exist")
    func everyThingHasAllFour() {
        let registered = Set(MCPToolRegistry.shared.tools.map(\.name))
        #expect(Set(Self.things.map(\.name)).count == Self.things.count)
        for thing in Self.things {
            for (operation, how) in thing.operations {
                switch how {
                case .toolNames(let names):
                    #expect(!names.isEmpty, "Nothing can \(operation) a \(thing.name)")
                    let missing = names.filter { !registered.contains($0) }
                    #expect(missing.isEmpty, "\(operation) \(thing.name): not registered: \(missing)")
                case .none(let reason):
                    #expect(!reason.isEmpty, "\(operation) \(thing.name) is missing with no reason")
                }
            }
        }
    }

    @Test("A tool that makes something belongs to a kind of thing listed here")
    func everyMakerIsAccountedFor() {
        let listed = Set(Self.things.flatMap { $0.operations.flatMap { $0.1.tools } })
        let unlisted = MCPToolRegistry.shared.tools.map(\.name).filter { name in
            Self.makingVerbs.contains { name.hasPrefix($0) } && !listed.contains(name) && Self.makesNothing[name] == nil
        }
        #expect(unlisted.isEmpty, "Add each to AgentOperationsTests.things, with how it is read, changed and deleted: \(unlisted.sorted())")
    }

    @Test("The app's own chat has them all too")
    func chatsReachAllFour() {
        // The chat draws and lists pictures with tools of its own.
        let twins: Set<String> = ["generate_image", "save_image", "get_image", "list_images"]
        let used = Set(Self.things.flatMap { $0.operations.flatMap { $0.1.tools } })
        #expect(used.intersection(ReviewSessionManager.chatExcludedToolNames).subtracting(twins).isEmpty)
        // A study chat is the review, and a mnemonic reading is answered in the reading.
        #expect(ReviewSessionManager.studyWithheldToolNames == ["start_review_session", "end_review_session", "answer_mnemonic_question"])
    }

    @Test("A study chat can load any tool by name, and is not sent what it did not ask for")
    @MainActor
    func studyChatsLoadTheRest() throws {
        func tool(_ name: String) -> ReviewSessionManager.AppToolDefinition {
            .init(name: name, description: "Does \(name)", inputSchemaJSON: "{\"type\":\"object\"}")
        }
        let specs = ReviewSessionManager.nativeToolSpecsForTesting(
            hasAttachedSource: false,
            appTools: ["list_sources", "update_course", "delete_open_question", "get_app_context", "end_review_session"].map(tool),
            hasSynthesisContext: false,
            mode: .deepRead
        )
        let names = specs.map(\.name)
        #expect(names.contains("list_sources"))
        #expect(!names.contains("update_course"))
        let loader = try #require(specs.first { $0.name == ReviewSessionManager.loadAppToolsName })
        #expect(loader.description.contains("update_course"))
        #expect(loader.description.contains("delete_open_question"))
        #expect(!loader.description.contains("get_app_context"))
        #expect(!loader.description.contains("end_review_session"))
    }

    // MARK: - Round trips, called as an agent calls them

    /// A tool's JSON answer; an error fails the test with its words.
    private func call(_ registry: MCPToolRegistry, _ name: String, _ arguments: [String: Any]) async throws -> [String: Any] {
        let answer = await registry.executeTool(name: name, arguments: arguments)
        try #require(!answer.hasPrefix("Error"), "\(name): \(answer)")
        return try #require(try JSONSerialization.jsonObject(with: Data(answer.utf8)) as? [String: Any], "\(name): \(answer)")
    }

    private func refusal(_ registry: MCPToolRegistry, _ name: String, _ arguments: [String: Any]) async -> String {
        let answer = await registry.executeTool(name: name, arguments: arguments)
        return answer.hasPrefix("Error") ? answer : "not refused: \(answer)"
    }

    private func notebook(_ store: KnowledgeStore, sources: [String]) throws -> LearningGoalRecord {
        try store.createCompanionGoal(
            title: "Example notebook", topic: "Example", startAt: Date(), endAt: LearningGoalRecord.openEndedEndAt,
            dailyTarget: 3, discoveryEnabled: false, seedSourceIDs: sources
        )
    }

    @Test("Sources leave a Notebook and a Goal, and stay in the library")
    func poolSources() async throws {
        let (mcp, store, root) = try TestStores.mcpWithKnowledge()
        defer { try? FileManager.default.removeItem(at: root) }
        let registry = MCPToolRegistry(store: mcp)
        for id in ["src-a", "src-b"] {
            _ = try MCPDataStoreTests.seedReadySource(store, id: id, url: "https://example.org/\(id)", title: id, sourceType: .article)
        }
        let notebook = try notebook(store, sources: ["src-a", "src-b"])
        let removed = try await call(registry, "remove_notebook_sources", ["notebook_id": notebook.id, "source_ids": ["src-a", "src-x"]])
        #expect(removed["removed_source_ids"] as? [String] == ["src-a"])
        #expect(removed["not_there"] as? [String] == ["src-x"])
        #expect(try store.loadLearningGoal(notebook.id)?.approvedSourceIDs == ["src-b"])
        #expect(try store.loadSourceWithoutContent("src-a")?.status == .active)

        let goal = try store.createCompanionGoal(
            title: "Example goal", topic: "Example", startAt: Date(), endAt: Date().addingTimeInterval(7 * 86_400),
            dailyTarget: 3, discoveryEnabled: false, seedSourceIDs: ["src-b"]
        )
        let off = try await call(registry, "remove_goal_sources", ["goal_id": goal.id, "source_ids": ["src-b"]])
        #expect(off["removed"] as? Int == 1)
        #expect(try store.loadLearningGoal(goal.id)?.approvedSourceIDs.isEmpty == true)
        #expect(try store.loadLearningGoal(notebook.id)?.approvedSourceIDs == ["src-b"], "the Notebook keeps it")
        #expect(await refusal(registry, "remove_goal_sources", ["goal_id": goal.id]).contains("at least one source_id"))
    }

    @Test("An open question and a Notebook's file are made, read, changed and deleted")
    func questionsAndFiles() async throws {
        let (mcp, store, root) = try TestStores.mcpWithKnowledge()
        defer { try? FileManager.default.removeItem(at: root) }
        let registry = MCPToolRegistry(store: mcp)
        let id = try notebook(store, sources: []).id

        let made = try await call(registry, "create_open_question", ["notebook_id": id, "summary": "Why fold?"])
        let question = try #require((made["open_question"] as? [String: Any])?["question_id"] as? String)
        _ = try await call(registry, "update_open_question", ["notebook_id": id, "question_id": question, "summary": "Why do they fold?"])
        let deleted = try await call(registry, "delete_open_question", ["notebook_id": id, "question_id": question])
        #expect(deleted["summary"] as? String == "Why do they fold?")
        let left = try await call(registry, "list_open_questions", ["notebook_id": id, "include_resolved": true])
        #expect((left["open_questions"] as? [Any])?.isEmpty == true)
        #expect(await refusal(registry, "delete_open_question", ["notebook_id": id, "question_id": question]).contains("not found"))

        _ = try await call(registry, "write_notebook_markdown_file", ["notebook_id": id, "path": "Example.md", "markdown": "# Example"])
        _ = try await call(registry, "delete_notebook_file", ["notebook_id": id, "path": "Example.md"])
        let files = try await call(registry, "list_notebook_files", ["notebook_id": id])
        #expect((files["files"] as? [Any])?.isEmpty == true)
        // A path outside the Notebook is no file of its.
        #expect(await refusal(registry, "delete_notebook_file", ["notebook_id": id, "path": "../knowledge.db"]).contains("no file at"))
        #expect(FileManager.default.fileExists(atPath: root.appendingPathComponent("knowledge.db").path))
    }

    @Test("A lecture goes with its materials, and its sources stay")
    func lectures() async throws {
        let (mcp, store, root) = try TestStores.mcpWithKnowledge()
        defer { try? FileManager.default.removeItem(at: root) }
        let registry = MCPToolRegistry(store: mcp)
        _ = try MCPDataStoreTests.seedReadySource(store, id: "src-a", url: "https://example.org/a", title: "A", sourceType: .article)
        let created = await registry.executeTool(name: "create_course", arguments: ["title": "Example course"])
        try #require(!created.hasPrefix("Error"), "\(created)")
        let lectureText = await registry.executeTool(name: "create_course_lecture", arguments: ["course_name": "Example course", "title": "Folds"])
        try #require(!lectureText.hasPrefix("Error"), "\(lectureText)")
        let lecture = try #require(try store.loadCourseLectures().first)
        let attached = await registry.executeTool(name: "add_source_to_lecture", arguments: ["lecture_id": lecture.id, "source_id": "src-a"])
        try #require(!attached.hasPrefix("Error"), "\(attached)")

        let gone = try await call(registry, "delete_course_lecture", ["lecture_id": lecture.id])
        #expect(gone["title"] as? String == "Folds")
        #expect(gone["materials_taken_off"] as? Int == 1)
        #expect(try store.loadCourseLectures().isEmpty)
        #expect(try store.loadCourseLectureItems().isEmpty)
        #expect(try store.loadSourceWithoutContent("src-a")?.status == .active)
    }

    @Test("A meeting's action item is added, changed, cleared and deleted")
    func meetingActionItems() async throws {
        let (mcp, store, root) = try TestStores.mcpWithKnowledge()
        defer { try? FileManager.default.removeItem(at: root) }
        let registry = MCPToolRegistry(store: mcp)
        try store.saveMeetingGroup(name: "Example series", metadata: MeetingMetadata())
        var session = StudioArticle(
            url: "meeting://example/one", title: "Session one", sourceType: .meeting,
            discoveryOrigin: .manual, parentGroup: "Example series", id: "meet-1"
        )
        session.content = "# Session one\n\n## Transcript\n\nHello."
        session.state = .ready
        try store.saveSource(session)

        let made = try await call(registry, "create_meeting_action_item", [
            "source_id": "meet-1", "text": "Send the\nexample plot", "owner": "Zara", "due": "Friday",
        ])
        let itemID = try #require((made["action_item"] as? [String: Any])?["item_id"] as? String)
        var item = try #require(try store.loadMeetingActionItem(itemID))
        #expect(item.text == "Send the example plot")
        #expect(item.owner == "Zara")

        _ = try await call(registry, "update_meeting_action_item", ["item_id": itemID, "text": "Send both plots", "due": ""])
        item = try #require(try store.loadMeetingActionItem(itemID))
        #expect(item.text == "Send both plots")
        #expect(item.owner == "Zara", "a field left out is kept")
        #expect(item.dueHint == nil, "an empty one is cleared")
        #expect(await refusal(registry, "update_meeting_action_item", ["item_id": itemID, "text": " "]).contains("cannot be empty"))

        _ = try await call(registry, "delete_meeting_action_item", ["item_id": itemID])
        #expect(try store.loadMeetingActionItem(itemID) == nil)
    }

    @Test("A practice, a learning bout and a review guide are made, read and deleted")
    func practicesBoutsAndGuides() async throws {
        let (mcp, store, root) = try TestStores.mcpWithKnowledge()
        defer { try? FileManager.default.removeItem(at: root) }
        let registry = MCPToolRegistry(store: mcp)

        // Practices are records of the new iCloud sync, which every shipped Mac has activated.
        try store.execForTesting("INSERT INTO ck_activation (id, activated_at) VALUES (1, 1) ON CONFLICT(id) DO UPDATE SET activated_at = 1")
        _ = try await call(registry, "set_practice", ["title": "Walk after reading", "suggested": true])
        let listed = await registry.executeTool(name: "list_practices", arguments: [:])
        #expect(listed.contains("Walk after reading"))
        let practice = try #require(try store.loadPractices().first { $0.title == "Walk after reading" })
        _ = try await call(registry, "delete_practice", ["practice_id": practice.id])
        #expect(try store.loadPractice(id: practice.id) == nil)

        let bout = try store.startLearningBout(LearningBout(dayPlanID: DayPlan.dateString(for: Date()), title: "Example bout", plannedMinutes: 25))
        _ = try await call(registry, "delete_learning_bout", ["bout_id": bout.id])
        #expect(try store.loadLearningBout(bout.id) == nil)

        let source = try MCPDataStoreTests.seedReadySource(store, id: "src-a", url: "https://example.org/a", title: "A", sourceType: .article)
        let revision = PaperContentPreparationService.sha256(try #require(source.content))
        let saved = await registry.executeTool(name: "save_source_review_guide", arguments: [
            "source_id": "src-a", "content_sha256": revision, "guide": "Key ideas: one.",
        ])
        try #require(!saved.hasPrefix("Error"), "\(saved)")
        let guide = try await call(registry, "get_source_review_guide", ["source_id": "src-a"])
        #expect(guide["guide"] as? String == "Key ideas: one.")
        _ = try await call(registry, "delete_source_review_guide", ["source_id": "src-a"])
        let after = try await call(registry, "get_source_review_guide", ["source_id": "src-a"])
        #expect(after["has_guide"] as? Bool == false)
    }
}

#endif
