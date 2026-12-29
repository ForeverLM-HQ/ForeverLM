#if os(macOS)
import Foundation

// MARK: - Canvases in the Space over MCP
//
// The learner makes as many canvases as they like, each an item in their
// Space beside their pages and sites (docs/knowledge-map-design.md,
// "Canvases in the Space"). One is open on the Mac at a time, and it is the
// one get_knowledge_map reads and every other Canvas tool acts on; these
// tools list the canvases, make one, open one, and rename, file, pin, trash
// or delete one, each on the learner's word, as the Space's own menus do. A
// canvas is the learner's layout row, so they need the Mac.

extension MCPToolRegistry {
    static var canvasCatalogToolDefs: [MCPToolDef] {
        [
            MCPToolDef(
                name: "list_canvases",
                description: "List the learner's canvases: each a zoomable plane for what they think, an item in their Space beside their pages and sites, listed under Canvases. Returns each canvas's canvas_id, name, created_at, last_activity_at, the space it is filed in (space_id and name) if any, whether it is pinned in the Space sidebar, whether it is in Trash, and whether it is the one you have open; open_canvas, the canvas you have open, which get_knowledge_map reads and the Canvas edit tools act on (the learner's, until you open one yourself); and learner_canvas, the one the learner has open on the Mac, with on_screen when it shows. Each canvas that belongs to a notebook also has its notebook_id; pass notebook_id to list only that notebook's canvases. Pass include_trash to list the canvases in Trash too. Call it before open_canvas or update_canvas when the learner names a canvas.",
                inputSchema: [
                    "type": "object",
                    "properties": [
                        "include_trash": [
                            "type": "boolean",
                            "description": "Also list the canvases in Trash. Defaults to false.",
                        ],
                        "notebook_id": ["type": "string", "description": "List only the canvases of this notebook (list_notebooks)."],
                    ],
                    "required": [] as [String],
                ]
            ),
            MCPToolDef(
                name: "create_canvas",
                description: "Make a new canvas in the learner's Space, on their word (\"start a canvas for the PINK1 work\"): named as they say, filed in one of their spaces when they name one (space_id from list_spaces), and opened for you unless open is false, so the Canvas tools then act on it; pass its canvas_id in every call after this one too. The learner's window stays as it is unless show is true. Pass notebook_id (list_notebooks) to make it a canvas of that notebook: it is listed in the notebook's menu, and any note written on it by build_canvas is linked to the notebook; with frame_notebook true the notebook's sources are drawn on it in a frame, ready to arrange. It starts empty otherwise: nothing is placed on it until the learner places it, or asks you to (build_canvas lays out a whole picture in one call). Returns the canvas.",
                inputSchema: [
                    "type": "object",
                    "properties": [
                        "name": ["type": "string", "description": "The canvas's name. Defaults to Untitled canvas."],
                        "space_id": ["type": "string", "description": "Optional space ID from list_spaces to file the canvas in."],
                        "open": ["type": "boolean", "description": "Make it the canvas your Canvas tools act on. Defaults to true."],
                        "show": ["type": "boolean", "description": "Also show it to the learner, turning their window to it. Only when they asked to see it. Defaults to false."],
                        "notebook_id": ["type": "string", "description": "Optional notebook ID from list_notebooks: the canvas belongs to this notebook."],
                        "frame_notebook": ["type": "boolean", "description": "With notebook_id: draw the notebook's sources on the canvas in a frame. Defaults to false. Needs the canvas open."],
                    ],
                    "required": [] as [String],
                ]
            ),
            MCPToolDef(
                name: "open_canvas",
                description: "Open one of the learner's canvases for you to work on, by canvas_id from list_canvases: it becomes the canvas get_knowledge_map reads and your Canvas tools act on. Pass its canvas_id in every call after this one too. You work beside the learner, who sees you as a pointer with your name: what they have open, their view, selection and Undo stay theirs. Only when they ask to see the canvas (\"open the PINK1 canvas\") pass show true, which opens it on their Mac beside the chat. A canvas in Trash opens too, marked as in Trash.",
                inputSchema: [
                    "type": "object",
                    "properties": [
                        "canvas_id": ["type": "string", "description": "Canvas ID from list_canvases."],
                        "show": ["type": "boolean", "description": "Also show it to the learner, turning their window to it. Only when they asked to see it. Defaults to false."],
                    ],
                    "required": ["canvas_id"],
                ]
            ),
            MCPToolDef(
                name: "update_canvas",
                description: "Change one of the learner's canvases on their word, as its menu in the Space does: rename it (name), file it in one of their spaces (space_id from list_spaces) or take it out of every space (space_id \"\"), file it in a notebook (notebook_id) or take it out of its notebook (notebook_id \"\"), pin or unpin it in the Space sidebar (pinned), or move it to Trash or restore it (in_trash). Pass only what changes. Nothing placed on it moves. Returns the canvas as it is now.",
                inputSchema: [
                    "type": "object",
                    "properties": [
                        "canvas_id": ["type": "string", "description": "Canvas ID from list_canvases."],
                        "name": ["type": "string", "description": "Its new name."],
                        "space_id": ["type": "string", "description": "A space ID from list_spaces to move it into, or \"\" to take it out of every space."],
                        "notebook_id": ["type": "string", "description": "A notebook ID from list_notebooks to make it that notebook's canvas, or \"\" to take it out of its notebook."],
                        "pinned": ["type": "boolean", "description": "Pin it in the Space sidebar (true) or unpin it (false)."],
                        "in_trash": ["type": "boolean", "description": "Move it to Trash (true) or restore it from Trash (false)."],
                    ],
                    "required": ["canvas_id"],
                ]
            ),
            MCPToolDef(
                name: "delete_canvas",
                description: "Delete a canvas forever, on the learner's explicit word: what is placed on it, its regions and its arrows go, on every device, with its place in a space and its pin. Only a canvas already in Trash can be deleted (update_canvas with in_trash true first), as in the Space. The sources, Docs and Ideas that were on it are untouched. This cannot be undone.",
                inputSchema: [
                    "type": "object",
                    "properties": [
                        "canvas_id": ["type": "string", "description": "Canvas ID from list_canvases, of a canvas in Trash."],
                    ],
                    "required": ["canvas_id"],
                ]
            ),
        ] + canvasVersionToolDefs
    }

    static let canvasCatalogToolNames: Set<String> = [
        "list_canvases", "create_canvas", "open_canvas", "update_canvas", "delete_canvas",
        "list_canvas_versions",
    ]
}

extension MCPDataStore {
    func executeCanvasCatalogTool(name: String, arguments: [String: Any]) async throws -> String? {
        switch name {
        case "list_canvases":
            return try jsonString(try await Self.listCanvases(
                includeTrash: arguments["include_trash"] as? Bool ?? false,
                notebookID: Self.nilIfBlank(arguments["notebook_id"] as? String ?? "")
            ))
        case "create_canvas":
            return try jsonString(try await Self.createCanvas(
                name: Self.nilIfBlank(arguments["name"] as? String ?? ""),
                spaceID: Self.nilIfBlank(arguments["space_id"] as? String ?? ""),
                open: arguments["open"] as? Bool ?? true,
                show: arguments["show"] as? Bool ?? false,
                notebookID: Self.nilIfBlank(arguments["notebook_id"] as? String ?? ""),
                frameNotebook: arguments["frame_notebook"] as? Bool ?? false
            ))
        case "open_canvas":
            return try jsonString(try await Self.openCanvas(id: try Self.canvasID(arguments), show: arguments["show"] as? Bool ?? false))
        case "update_canvas":
            return try jsonString(try await Self.updateCanvas(id: try Self.canvasID(arguments), arguments: arguments))
        case "delete_canvas":
            return try jsonString(try await Self.deleteCanvas(id: try Self.canvasID(arguments)))
        default:
            return nil
        }
    }

    private static func canvasID(_ arguments: [String: Any]) throws -> String {
        guard let id = nilIfBlank(arguments["canvas_id"] as? String ?? "") else {
            throw MCPError.invalidInput("canvas_id is required: list_canvases gives each canvas's id.")
        }
        return id
    }

    // MARK: Links

    /// How many cards of an answer carry their link, so a long one stays short.
    private static let maxLinkedCards = 20

    /// A canvas as an answer names it: with the link that opens it, and the
    /// form of the link that opens it at one card (`CanvasCardLink`).
    static func canvasNamed(_ id: String, _ name: String?) -> [String: String] {
        let link = CanvasCardLink.address(canvasID: id)
        var entry = ["canvas_id": id, "link": link, "card_link": link + "#<item_id>"]
        if let name { entry["name"] = name }
        return entry
    }

    /// An edit's answer with the canvas it changed, and with a link on each
    /// card it put there or changed.
    static func linked(_ answer: [String: Any], on canvas: [String: String]) -> [String: Any] {
        var answer = answer
        if answer["canvas"] == nil { answer["canvas"] = canvas }
        guard let id = canvas["canvas_id"] else { return answer }
        for key in ["placed", "cards"] {
            guard let rows = answer[key] as? [[String: Any]] else { continue }
            answer[key] = rows.enumerated().map { index, row -> [String: Any] in
                guard index < maxLinkedCards, row["rect"] != nil, let ref = row["item_id"] as? String else { return row }
                return row.merging(["link": CanvasCardLink.address(canvasID: id, card: ref)]) { _, new in new }
            }
        }
        if let first = ((answer["placed"] ?? answer["cards"]) as? [[String: Any]])?.first?["link"] as? String {
            answer["give_the_learner"] = learnerLink(first)
        }
        return answer
    }

    /// The words that ask an assistant to end with a link to the first card it
    /// put on a canvas. Said in the answer itself: a site or slide saved just
    /// before said to give its own link, and an app may keep old instructions.
    static func learnerLink(_ link: String) -> String {
        "End your reply with this link, which opens the canvas at the first of these cards: \(link). Give it instead of any site's or slide's own link (foreverlm.com/open/site/…), which opens the page away from the canvas."
    }

    /// What a save of a site's files adds to its answer when canvases show
    /// slides or figures of it: those canvases with links to the cards from
    /// the pages it changed, and the words that ask for those links. An
    /// assistant that changed a slide on a canvas otherwise hands out the
    /// site's link, which opens the page away from its canvas.
    func canvasLinks(for saved: SiteSave) async -> (fields: [String: Any], sentence: String) {
        let changed = Set(saved.files.map(\.path)).subtracting(saved.kept)
        let canvases = await Self.canvases(showing: saved.artifact.id, changed: changed)
        guard !canvases.isEmpty else { return ([:], "") }
        return (["canvases": canvases], " Slides of it are on a canvas (canvases): give the learner the link there of the card you changed, or of the canvas, not the site's own link, so they see it in its place.")
    }

    @MainActor
    private static func canvases(showing siteID: String, changed: Set<String>) -> [[String: Any]] {
        guard let studio = AppModelBridge.studio, studio.listsCanvases else { return [] }
        studio.refreshCanvasesFromRows()
        return studio.canvases.inUse.sorted { $0.updatedAt > $1.updatedAt }.compactMap { canvas in
            let cards = KnowledgeMapRows.layout(mapID: canvas.id).placements.keys.sorted().compactMap { ref -> (ref: String, page: String)? in
                guard let parts = KnowledgeMap.ItemRef(ref)?.figureParts, parts.artifactID == siteID else { return nil }
                return (ref, parts.page)
            }
            guard !cards.isEmpty else { return nil }
            // A shared style or script changes every slide: then any of them.
            let touched = cards.filter { changed.contains($0.page) }
            var entry: [String: Any] = canvasNamed(canvas.id, canvas.name)
            entry["card_count"] = cards.count
            entry["cards"] = (touched.isEmpty ? cards : touched).prefix(maxLinkedCards).map {
                ["item_id": $0.ref, "link": CanvasCardLink.address(canvasID: canvas.id, card: $0.ref)]
            }
            return entry
        }
    }

    /// One canvas as the tools answer it.
    @MainActor
    static func canvasEntry(_ canvas: KnowledgeMapCanvas, in studio: StudioViewModel) -> [String: Any] {
        var entry: [String: Any] = [
            "canvas_id": canvas.id,
            "name": canvas.name,
            "link": CanvasCardLink.address(canvasID: canvas.id),
            "created_at": iso8601String(canvas.createdAt),
            "last_activity_at": iso8601String(canvas.updatedAt),
            "in_trash": canvas.isTrashed,
            "pinned": studio.isPagePinned(canvas.id),
            "open": studio.knowledgeMap.mapID == canvas.id,
        ]
        if let notebookID = canvas.notebookID {
            entry["notebook_id"] = notebookID
            if let notebook = studio.notebook(id: notebookID) { entry["notebook"] = NotebookTitle(notebook.title).text }
        }
        if let space = studio.pageSpace(ofPage: canvas.id) {
            entry["space"] = ["space_id": space.id, "name": space.name]
        }
        if let shared = studio.sharedCanvases[canvas.id] {
            var state: [String: Any] = ["shared_by_learner": shared.isOwner, "can_edit": shared.canEdit]
            if let owner = shared.ownerName { state["shared_by"] = owner }
            entry["shared"] = state
        }
        return entry
    }

    /// A canvas the rows hold, read fresh, or why not.
    @MainActor
    private static func existingCanvas(_ id: String, in studio: StudioViewModel) throws -> KnowledgeMapCanvas {
        studio.refreshCanvasesFromRows()
        guard let canvas = studio.canvases.canvas(id) else {
            throw MCPError.notFound("No canvas has canvas_id \(id); list_canvases lists them.")
        }
        return canvas
    }

    @MainActor
    static func listCanvases(includeTrash: Bool, notebookID: String?) async throws -> [String: Any] {
        let studio = try AppModelBridge.requireStudio()
        studio.refreshCanvasesFromRows()
        let canvases = studio.canvases.all.filter { (includeTrash || !$0.isTrashed) && (notebookID == nil || $0.notebookID == notebookID) }
        return [
            "canvases": canvases.map { canvasEntry($0, in: studio) },
            "count": canvases.count,
            // The canvas the Canvas tools act on, named even before anything
            // is written to it.
            "open_canvas": ["canvas_id": studio.knowledgeMap.mapID, "name": studio.openCanvasName],
            // The one the learner has open, which may be another than an agent's.
            "learner_canvas": learnerCanvas(in: studio),
        ]
    }

    @MainActor
    private static func learnerCanvas(in studio: StudioViewModel) -> [String: Any] {
        let map = studio.knowledgeMap(in: studio.keyWindowState)
        return ["canvas_id": map.mapID, "name": studio.canvasName(of: map), "on_screen": studio.knowledgeMapIsOnScreen(map)]
    }

    @MainActor
    static func createCanvas(name: String?, spaceID: String?, open: Bool, show: Bool = false, notebookID: String?, frameNotebook: Bool) async throws -> [String: Any] {
        let studio = try AppModelBridge.requireStudio()
        if frameNotebook, notebookID == nil {
            throw MCPError.invalidInput("frame_notebook draws a notebook's sources in a frame, so it needs the notebook_id.")
        }
        if let notebookID {
            guard let notebook = studio.notebook(id: notebookID), notebook.isNotebook else {
                throw MCPError.notFound("No Notebook has the id \(notebookID); list_notebooks gives them.")
            }
        }
        if let spaceID {
            studio.refreshPageSpacesFromRows()
            guard studio.pageSpaces.space(spaceID) != nil else {
                throw MCPError.notFound("No space has space_id \(spaceID); list_spaces lists them.")
            }
        }
        let canvas = studio.createCanvas(named: name ?? KnowledgeMap.newCanvasName, inPageSpace: spaceID, notebookID: notebookID)
        if open || show { showCanvasBesideChat(canvas.id, show: show, in: studio) }
        var note = open || show ? passItOn : nil
        if frameNotebook, let notebookID {
            if open || show {
                _ = try await editCanvas("canvas_region", arguments: ["action": "create", "notebook_id": notebookID])
            } else {
                note = "frame_notebook needs the canvas open; open_canvas it and canvas_region (action create) with notebook_id."
            }
        }
        if let note {
            return ["canvas": canvasEntry(studio.canvases.canvas(canvas.id) ?? canvas, in: studio), "note": note]
        }
        return ["canvas": canvasEntry(studio.canvases.canvas(canvas.id) ?? canvas, in: studio)]
    }

    @MainActor
    static func openCanvas(id: String, show: Bool = false) async throws -> [String: Any] {
        let studio = try AppModelBridge.requireStudio()
        let canvas = try existingCanvas(id, in: studio)
        showCanvasBesideChat(canvas.id, show: show, in: studio)
        var answer: [String: Any] = ["canvas": canvasEntry(canvas, in: studio)]
        if let passItOn { answer["note"] = passItOn }
        return answer
    }

    /// Said to an agent that opened a canvas: an app that opens a session for
    /// each call is not known again in the next one.
    private static var passItOn: String? {
        CanvasAgentScope.current == nil ? nil : "Pass this canvas_id in every Canvas call after this one, so each works on this canvas."
    }

    /// Makes the canvas the open one: at an agent's own desk, and in the
    /// learner's window too only when they asked to see it (`show`). For the
    /// learner's own calls it shows beside the chat when no window shows the
    /// Canvas, as a lens does.
    @MainActor
    private static func showCanvasBesideChat(_ id: String, show: Bool, in studio: StudioViewModel) {
        studio.showCanvas(id)
        if CanvasAgentScope.current != nil {
            if show { studio.showCanvasToLearner(id) }
            return
        }
        if !studio.knowledgeMapIsOnScreen {
            studio.openCenterTabBeside(.knowledgeMap)
        }
    }

    @MainActor
    static func updateCanvas(id: String, arguments: [String: Any]) async throws -> [String: Any] {
        let studio = try AppModelBridge.requireStudio()
        _ = try existingCanvas(id, in: studio)
        let name = (arguments["name"] as? String).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        if let name, KnowledgeMapCanvases.cleanedName(name) == nil {
            throw MCPError.invalidInput("name has nothing in it.")
        }
        if name != nil, studio.sharedCanvases[id]?.canEdit == false {
            throw MCPError.invalidInput("This canvas is shared with the learner to look at only; they cannot rename it.")
        }
        let spaceID = (arguments["space_id"] as? String).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        if let spaceID, !spaceID.isEmpty {
            studio.refreshPageSpacesFromRows()
            guard studio.pageSpaces.space(spaceID) != nil else {
                throw MCPError.notFound("No space has space_id \(spaceID); list_spaces lists them.")
            }
        }
        // Everything named is looked up before anything changes.
        var notebookID: String??
        if let raw = (arguments["notebook_id"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) {
            if raw.isEmpty {
                notebookID = .some(nil)
            } else {
                guard let notebook = studio.notebook(id: raw), notebook.isNotebook else {
                    throw MCPError.notFound("No Notebook has the id \(raw); list_notebooks gives them.")
                }
                notebookID = .some(notebook.id)
            }
        }
        if let inTrash = arguments["in_trash"] as? Bool {
            if inTrash { studio.moveCanvasesToTrash([id]) } else { studio.restoreCanvases([id]) }
        }
        if let notebookID { studio.setCanvasNotebook(id, to: notebookID) }
        if let name { studio.renameCanvas(id, to: name) }
        if let spaceID { studio.filePages([id], inPageSpace: spaceID.isEmpty ? nil : spaceID) }
        if let pinned = arguments["pinned"] as? Bool { studio.setPagePinned(id, pinned: pinned) }
        return ["canvas": canvasEntry(try existingCanvas(id, in: studio), in: studio)]
    }

    @MainActor
    static func deleteCanvas(id: String) async throws -> [String: Any] {
        let studio = try AppModelBridge.requireStudio()
        let canvas = try existingCanvas(id, in: studio)
        guard canvas.isTrashed else {
            throw MCPError.invalidInput("\(canvas.name) is not in Trash. Move it there first (update_canvas with in_trash true); only a canvas in Trash is deleted forever.")
        }
        studio.deleteCanvasesForever([id])
        return ["deleted": true, "canvas_id": id, "name": canvas.name]
    }
}
#endif
