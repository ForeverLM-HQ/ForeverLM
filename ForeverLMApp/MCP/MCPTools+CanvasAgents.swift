#if os(macOS)
import Foundation

// MARK: - Each caller at a desk of its own (docs/knowledge-map-design.md, "Agents on a canvas")

extension MCPToolRegistry {
    /// Tools that show the learner something on their own Canvas or change
    /// how it shows, so they run on it: a flight, a lens, proposals, the
    /// display switches.
    static let learnerCanvasToolNames: Set<String> = [
        "focus_map", "apply_map_lens", "clear_map_lens", "keep_map_lens", "set_canvas_display", "ask_canvas",
    ]

    /// Every tool that runs at the caller's desk.
    static let canvasDeskToolNames: Set<String> = knowledgeMapToolNames
        .union(canvasCatalogToolNames)
        .union(canvasVersionToolNames)
        .union(canvasMemoryToolNames)
        .union(canvasSlideToolNames)
        .subtracting(learnerCanvasToolNames)

    /// Tools that work on the open canvas and take another's canvas_id, which
    /// opens it for the caller first. build_canvas and the versions had one of
    /// their own already.
    static let canvasTargetToolNames: Set<String> = canvasDeskToolNames
        .subtracting(canvasCatalogToolNames)
        .subtracting(canvasVersionToolNames)
        .subtracting(["build_canvas"])

    /// Tools that write only the canvas's own row, which every window open on
    /// it is told of as it is written: the library is not read again for them.
    static let canvasRowToolNames: Set<String> = [
        "place_on_canvas", "take_off_canvas", "canvas_region", "canvas_arrow", "undo_canvas",
        "update_canvas_card", "arrange_on_canvas", "keep_map_lens", "set_canvas_display",
        "save_canvas_version", "restore_canvas_version", "open_canvas",
    ]

    static func addCanvasArgument(to tool: MCPToolDef) -> MCPToolDef {
        guard canvasTargetToolNames.contains(tool.name) || tool.name == "focus_map",
              var properties = tool.inputSchema["properties"] as? [String: Any] else { return tool }
        properties["canvas_id"] = [
            "type": "string",
            "description": tool.name == "focus_map"
                ? "The canvas to show, from list_canvases: the learner's window turns to it first. Defaults to the one they have open."
                : "The canvas to work on, from list_canvases. Pass it in every call. Without it a call works on the one the learner has open, and is refused when your app worked on another lately.",
        ]
        var schema = tool.inputSchema
        schema["properties"] = properties
        return MCPToolDef(name: tool.name, description: tool.description, inputSchema: schema)
    }

    /// Who a call is from, when that is an agent: an AI app, or a chat of this
    /// one. Nil for the app's other calls, which are the learner's own acts
    /// (speaking to ForeverLM, a page's button).
    static func canvasCaller(hostSessionID: String?, callerSessionID: String?, access: MCPAccessContext) -> CanvasAgentCaller? {
        if access.clientID == MCPAccessContext.internalFullAccess.clientID {
            return hostSessionID.map { CanvasAgentCaller(key: "chat|" + $0, session: "chat|" + $0, name: "ForeverLM", isShared: false) }
        }
        let given = (access.assistantName ?? access.connectorLabel).trimmingCharacters(in: .whitespacesAndNewlines)
        let name = given.isEmpty ? "Assistant" : String(given.prefix(40))
        let key = "mcp|\(access.clientID)|\(name)"
        return CanvasAgentCaller(key: key, session: key + "|" + (callerSessionID ?? ""), name: name, isShared: true)
    }

    /// The desk a Canvas tool runs at, or why it can't run. Nil for any other
    /// tool, and for a call that is no agent's.
    @MainActor
    static func canvasDesk(for tool: String, canvasID: String?, caller: CanvasAgentCaller?) throws -> CanvasAgentCall? {
        guard canvasDeskToolNames.contains(tool) || learnerCanvasToolNames.contains(tool),
              let studio = AppModelBridge.studio else { return nil }
        // open_canvas and the others that list or file canvases read theirs themselves.
        let named = canvasCatalogToolNames.contains(tool) ? nil : canvasID?.trimmingCharacters(in: .whitespacesAndNewlines)
        let target = named?.isEmpty == false ? named : nil
        guard let caller else {
            if let target, target != studio.knowledgeMap.mapID, canvasTargetToolNames.contains(tool) || tool == "focus_map" {
                throw MCPError.invalidInput("Another canvas is open; open_canvas with canvas_id \(target) first.")
            }
            return nil
        }
        if learnerCanvasToolNames.contains(tool) {
            guard let open = target ?? studio.canvasAgents.choice(of: caller), open != studio.knowledgeMap.mapID else { return nil }
            switch tool {
            case "focus_map":
                studio.refreshCanvasesFromRows()
                guard studio.canvases.canvas(open) != nil else {
                    throw MCPError.invalidInput("No canvas has canvas_id \(open); list_canvases lists them.")
                }
                studio.showCanvasToLearner(open)
            case "apply_map_lens", "ask_canvas":
                throw MCPError.invalidInput("The learner has another canvas open than the one you are working on, and \(tool) draws on theirs. If they asked to see this one, call open_canvas with show true first.")
            default:
                break
            }
            return nil
        }
        do {
            return try studio.seat(caller, onCanvas: target, forWork: !canvasCatalogToolNames.contains(tool))
        } catch {
            throw MCPError.invalidInput(error.localizedDescription)
        }
    }
}
#endif
