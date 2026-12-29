import Foundation
import Testing
@testable import ForeverLM

// An assistant works on a canvas beside the learner, never through their
// window (docs/knowledge-map-design.md, "Agents on a canvas"): what it opens,
// selects and undoes is its own, and what it writes reaches the learner's
// canvas as another window's writes do.

@MainActor
@Suite("Agents on a canvas work at a desk of their own", .serialized)
struct CanvasAgentsTests {
    private static let claude = MCPAccessContext(clientID: "client-a", scope: .full, connectorLabel: "Connector", assistantName: "Claude")

    /// A view model on its own defaults and store, bound as the one the MCP
    /// tools answer from, with the learner in its window on a canvas "First".
    private func withLearner(
        _ body: (StudioViewModel, _ registry: MCPToolRegistry, _ first: String) async throws -> Void
    ) async throws {
        let suiteName = "CanvasAgentsTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("CanvasAgents_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let (store, path) = try TestStores.mcp()
        defer { try? FileManager.default.removeItem(atPath: path) }
        try await KnowledgeMapRows.$overrideDefaults.withValue(.init(defaults: defaults)) {
            try await PageSpaceRows.$overrideDefaults.withValue(.init(defaults: defaults)) {
                let vm = StudioViewModel(storageService: StorageService(storeRoot: root), observeCloudKitChanges: false)
                AppModelBridge.studio = vm
                defer { AppModelBridge.studio = nil }
                let first = vm.createCanvas(named: "First")
                vm.openCanvas(first.id, in: vm.keyWindowState)
                try await body(vm, MCPToolRegistry(store: store), first.id)
            }
        }
    }

    @discardableResult
    private func call(
        _ registry: MCPToolRegistry, _ name: String, _ arguments: [String: Any] = [:], session: String = "one"
    ) async throws -> [String: Any] {
        let outcome = await registry.callToolDetailed(name: name, arguments: arguments, access: Self.claude, callerSessionID: session)
        try #require(!outcome.isError, "\(name): \(outcome.text)")
        return try #require(JSONSerialization.jsonObject(with: Data(outcome.text.utf8)) as? [String: Any])
    }

    @Test("A canvas an agent opens is opened for it alone: the learner's window, selection, view and remembered canvas stay")
    func opensForItself() async throws {
        try await withLearner { vm, registry, first in
            let second = vm.createCanvas(named: "Second")
            let window = vm.keyWindowState
            let mine = vm.knowledgeMap
            mine.place([(ref: "idea:a", x: 0, y: 0)])
            mine.selection = ["idea:a"]
            mine.tool = "region"
            _ = mine.takeCommands(for: window.id)
            let history = window.canvasHistory.stack, remembered = KnowledgeMapOpenCanvas.storedID

            try await call(registry, "open_canvas", ["canvas_id": second.id])
            try await call(registry, "canvas_region", ["action": "create", "name": "Drawn by the agent"])

            #expect(vm.knowledgeMap === mine && mine.mapID == first)
            #expect(mine.selection == ["idea:a"] && mine.tool == "region")
            #expect(mine.takeCommands(for: window.id).isEmpty, "nothing was asked of the learner's page")
            #expect(window.canvasHistory.stack == history)
            #expect(KnowledgeMapOpenCanvas.storedID == remembered)
            #expect(mine.layout.regions.isEmpty)
            #expect(KnowledgeMapRows.layout(mapID: second.id).regions.values.map(\.name) == ["Drawn by the agent"])

            let list = try await call(registry, "list_canvases")
            #expect((list["open_canvas"] as? [String: Any])?["canvas_id"] as? String == second.id)
            #expect((list["learner_canvas"] as? [String: Any])?["canvas_id"] as? String == first)
        }
    }

    @Test("On one canvas each undoes only their own, and sees what the other did")
    func undoIsEachTheirOwn() async throws {
        try await withLearner { vm, registry, first in
            let mine = vm.knowledgeMap
            mine.place([(ref: "idea:a", x: 0, y: 0)])
            try await call(registry, "canvas_region", ["action": "create", "name": "Theirs"])
            #expect(mine.layout.regions.count == 1, "the learner's canvas has the agent's region")

            mine.undo()
            #expect(mine.layout.placements.isEmpty && mine.layout.regions.count == 1, "the learner's Undo leaves the agent's region")
            mine.redo()
            try await call(registry, "undo_canvas")
            #expect(mine.layout.regions.isEmpty && Set(mine.layout.placements.keys) == ["idea:a"])
            #expect(mine.canUndo, "the learner's own step is still theirs to undo")

            let again = await registry.callToolDetailed(name: "undo_canvas", arguments: [:], access: Self.claude, callerSessionID: "one")
            #expect(again.isError, "the agent has nothing left of its own, and never takes back the learner's")
            #expect(Set(KnowledgeMapRows.layout(mapID: first).placements.keys) == ["idea:a"])
        }
    }

    @Test("An edit's answer carries the link that opens the canvas at each card it put there")
    func answersWithLinks() async throws {
        try await withLearner { vm, registry, first in
            let made = try #require(await vm.createIdea(title: "Energy per heartbeat"))
            let ref = "idea:" + made.id
            let answer = try await call(registry, "place_on_canvas", ["item_ids": [ref]])
            let canvas = try #require(answer["canvas"] as? [String: Any])
            #expect(canvas["link"] as? String == "https://foreverlm.com/open/canvas/\(first)")
            #expect(canvas["card_link"] as? String == "https://foreverlm.com/open/canvas/\(first)#<item_id>")
            let placed = try #require((answer["placed"] as? [[String: Any]])?.first)
            #expect(placed["link"] as? String == CanvasCardLink.address(canvasID: first, card: ref))
            #expect((answer["give_the_learner"] as? String)?.contains(CanvasCardLink.address(canvasID: first, card: ref)) == true)
        }
    }

    @Test("An agent that opened no canvas works on the learner's; one that did stays on its own when the learner turns to another")
    func followsUntilItChooses() async throws {
        try await withLearner { vm, registry, first in
            let second = vm.createCanvas(named: "Second"), third = vm.createCanvas(named: "Third")
            func working(_ session: String) async throws -> String? {
                try await (call(registry, "list_canvases", session: session)["open_canvas"] as? [String: Any])?["canvas_id"] as? String
            }
            #expect(try await working("one") == first)
            try await call(registry, "lint_canvas", ["canvas_id": second.id], session: "two")
            vm.openCanvas(third.id, in: vm.keyWindowState)
            #expect(try await working("one") == third.id)
            #expect(try await working("two") == second.id)
        }
    }

    @Test("A canvas that is gone is refused, and nothing lands on another")
    func refusesADeletedCanvas() async throws {
        try await withLearner { vm, registry, first in
            let second = vm.createCanvas(named: "Second")
            try await call(registry, "open_canvas", ["canvas_id": second.id])
            vm.moveCanvasesToTrash([second.id])
            vm.deleteCanvasesForever([second.id])
            for arguments in [["action": "create", "name": "Lost"], ["action": "create", "name": "Lost", "canvas_id": "no-such-canvas"]] {
                let outcome = await registry.callToolDetailed(name: "canvas_region", arguments: arguments, access: Self.claude, callerSessionID: "one")
                #expect(outcome.isError && outcome.text.contains("list_canvases"))
            }
            #expect(KnowledgeMapRows.layout(mapID: first).regions.isEmpty)
        }
    }

    @Test("The learner's window turns to a canvas only when they asked to see it")
    func showsWhenAsked() async throws {
        try await withLearner { vm, registry, first in
            let second = vm.createCanvas(named: "Second")
            try await call(registry, "create_canvas", ["name": "Third"])
            #expect(vm.knowledgeMap.mapID == first)
            try await call(registry, "open_canvas", ["canvas_id": second.id, "show": true])
            #expect(vm.knowledgeMap.mapID == second.id)
        }
    }

    @Test("An agent's pointer is at the cards it touched, on its canvas, and goes when it turns to another")
    func presence() async throws {
        try await withLearner { vm, _, first in
            let second = vm.createCanvas(named: "Second")
            let agents = vm.canvasAgents
            let agent = agents.agent(for: CanvasAgentCaller(key: "mcp|a|1", name: "Claude"))
            try vm.seat(agent, onCanvas: nil)
            let mine = vm.knowledgeMap
            _ = mine.takeCommands(for: vm.keyWindowState.id)
            CanvasAgentScope.$current.withValue(agent) {
                #expect(vm.knowledgeMap !== mine && vm.knowledgeMap.mapID == first)
                vm.knowledgeMap.send(.mark(refs: ["idea:a", "idea:b"]))
            }
            #expect(agents.present.count == 1)
            #expect(agents.present.first?.canvasID == first && agents.present.first?.refs == ["idea:a", "idea:b"])
            #expect(agents.present.first?.name == "Claude")
            #expect(mine.takeCommands(for: vm.keyWindowState.id).isEmpty)

            try vm.seat(agent, onCanvas: second.id)
            #expect(agents.present.isEmpty)
        }
    }

    @Test("Each session of an app and each chat is an agent of its own; the app's own calls are the learner's")
    func callers() throws {
        func caller(_ host: String?, _ session: String?, _ access: MCPAccessContext) -> CanvasAgentCaller? {
            MCPToolRegistry.canvasCaller(hostSessionID: host, callerSessionID: session, access: access)
        }
        #expect(caller(nil, nil, .internalFullAccess) == nil, "a word spoken to the canvas is the learner's own act")
        #expect(caller("chat-1", nil, .internalFullAccess) != caller("chat-2", nil, .internalFullAccess))
        #expect(caller("chat-1", nil, .internalFullAccess)?.name == "ForeverLM")
        #expect(caller(nil, "one", Self.claude) != caller(nil, "two", Self.claude))
        #expect(caller(nil, "one", Self.claude)?.name == "Claude")

        let agents = CanvasAgents()
        let one = agents.agent(for: try #require(caller(nil, "one", Self.claude)))
        let two = agents.agent(for: try #require(caller(nil, "two", Self.claude)))
        #expect(one === agents.agent(for: try #require(caller(nil, "one", Self.claude))))
        #expect(one.name == "Claude" && two.name == "Claude 2" && one.color != two.color)
    }

    @Test("Every tool that works on the open canvas takes a canvas_id, and none that shows the learner something runs at a desk")
    func toolSets() throws {
        let tools = MCPToolRegistry().tools
        for name in MCPToolRegistry.canvasTargetToolNames {
            let tool = try #require(tools.first { $0.name == name }, "\(name)")
            #expect((tool.inputSchema["properties"] as? [String: Any])?["canvas_id"] != nil, "\(name)")
        }
        #expect(MCPToolRegistry.canvasDeskToolNames.isDisjoint(with: MCPToolRegistry.learnerCanvasToolNames))
        #expect(MCPToolRegistry.canvasDeskToolNames.isSuperset(of: ["place_on_canvas", "build_canvas", "screenshot_canvas", "undo_canvas", "open_canvas", "get_canvas_memory"]))
    }
}
