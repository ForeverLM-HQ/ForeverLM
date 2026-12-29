import Foundation
import Observation

// MARK: - Agents on a canvas (docs/knowledge-map-design.md, "Agents on a canvas")
//
// An assistant works on a canvas as another person on a shared document
// does: beside the learner, never through their hands (product owner,
// 2026-12-29: "almost like google docs collab"). Each has a desk of its own,
// a window's state that is no window: its own Canvas model, so its own
// canvas, Undo and lens. Both write the one stored row, entry by entry
// (`KnowledgeMapRows.update`), as two windows on one canvas do. What the
// learner sees of it is a pointer with its name (`CanvasAgentPresence`).

/// Who is calling a Canvas tool: one MCP session, or one chat of the app.
struct CanvasAgentCaller: Sendable, Equatable {
    let key: String
    let name: String
}

/// The agent a Canvas tool is running for, carried by the call's task:
/// `StudioViewModel.activeWindowState` answers with its desk meanwhile. Nil for
/// what the learner does, speaking to the canvas included.
enum CanvasAgentScope {
    @TaskLocal static var current: CanvasAgent?
}

/// One agent's desk.
@MainActor
final class CanvasAgent {
    /// Names its pointer to the page; never shown.
    let id = UUID().uuidString
    let name: String
    let color: String
    let window = StudioWindowState()
    /// Whether it opened a canvas itself. Until it does it works on the one
    /// the learner has open.
    fileprivate(set) var hasChosenCanvas = false
    /// What its cards were last read for (`knowledgeMapContentSignature`).
    var contentSignature: String?
    fileprivate(set) var lastUsed = Date()

    fileprivate init(name: String, color: String) {
        self.name = name
        self.color = color
    }

    var canvasID: String? { window.canvasIfMade?.mapID }
}

/// Where an agent is at work, as the page draws it.
struct CanvasAgentPresence: Equatable, Encodable, Identifiable {
    let id: String
    let name: String
    let color: String
    let canvasID: String
    /// The cards its last edit touched: its pointer is at the last of them.
    var refs: [String]
    /// Moves with each edit, so the same cards touched again are outlined again.
    var act: Int
}

/// The agents that worked on a canvas lately, each with its desk.
@MainActor
@Observable
final class CanvasAgents {
    /// Those whose pointers show now.
    private(set) var present: [CanvasAgentPresence] = []
    @ObservationIgnored private var agents: [String: CanvasAgent] = [:]
    @ObservationIgnored private var leaving: [String: Task<Void, Never>] = [:]
    @ObservationIgnored private var acts = 0

    /// How long a pointer stays after an agent's last edit.
    static let linger: Duration = .seconds(60)
    /// How long a desk is kept for an agent that has gone quiet, with its Undo.
    static let deskLife: TimeInterval = 4 * 3600
    /// Dark enough for the white name on them in light and dark (over 4.5 to
    /// 1), and none the blue of the learner's own selection.
    static let colors = ["#6B4FC8", "#0F766E", "#B4431F", "#A3286A", "#4D6B16"]

    var windows: [StudioWindowState] { agents.values.map(\.window) }

    func owns(_ window: StudioWindowState) -> Bool {
        agents.values.contains { $0.window === window }
    }

    func agent(owning window: StudioWindowState) -> CanvasAgent? {
        agents.values.first { $0.window === window }
    }

    func agent(for caller: CanvasAgentCaller) -> CanvasAgent {
        let now = Date()
        agents = agents.filter { $0.key == caller.key || now.timeIntervalSince($0.value.lastUsed) < Self.deskLife }
        if let known = agents[caller.key] {
            known.lastUsed = now
            return known
        }
        // Two of one name are told apart by a number, and each has the first free color.
        let names = Set(agents.values.map(\.name))
        var name = caller.name, number = 2
        while names.contains(name) {
            name = "\(caller.name) \(number)"
            number += 1
        }
        let taken = Set(agents.values.map(\.color))
        let color = Self.colors.first { !taken.contains($0) } ?? Self.colors[agents.count % Self.colors.count]
        let agent = CanvasAgent(name: name, color: color)
        agents[caller.key] = agent
        return agent
    }

    /// `agent` touched `refs` on its canvas: its pointer goes there.
    func touched(_ refs: [String], by agent: CanvasAgent) {
        guard !refs.isEmpty, let canvasID = agent.canvasID else { return }
        acts += 1
        let at = CanvasAgentPresence(id: agent.id, name: agent.name, color: agent.color, canvasID: canvasID, refs: Array(refs.suffix(200)), act: acts)
        if let index = present.firstIndex(where: { $0.id == agent.id }) { present[index] = at } else { present.append(at) }
        leaving[agent.id]?.cancel()
        leaving[agent.id] = Task { [weak self, id = agent.id] in
            try? await Task.sleep(for: Self.linger)
            guard !Task.isCancelled else { return }
            self?.present.removeAll { $0.id == id }
            self?.leaving[id] = nil
        }
    }

    /// Its pointer goes at once, as when it turns to another canvas.
    func left(_ agent: CanvasAgent) {
        leaving[agent.id]?.cancel()
        leaving[agent.id] = nil
        if present.contains(where: { $0.id == agent.id }) { present.removeAll { $0.id == agent.id } }
    }

    func chose(_ agent: CanvasAgent) { agent.hasChosenCanvas = true }
}

extension StudioViewModel {
    /// The windows' own Canvas models, without the agents'.
    var windowKnowledgeMaps: [KnowledgeMapModel] {
        allWindowStates.compactMap(\.canvasIfMade)
    }

    /// The model the learner has `canvasID` open in, one on screen first.
    func learnerKnowledgeMap(showing canvasID: String) -> KnowledgeMapModel? {
        let open = windowKnowledgeMaps.filter { $0.mapID == canvasID }
        return open.first { knowledgeMapIsOnScreen($0) } ?? open.first
    }

    /// Puts `agent` at its desk before a call: on the canvas the call names
    /// (`canvasID`), else the one it opened, else the one the learner has open.
    /// Throws when there is no such canvas any more, so nothing lands on
    /// another; a call that only lists or opens canvases (`forWork` false) goes on.
    func seat(_ agent: CanvasAgent, onCanvas canvasID: String?, forWork: Bool = true) throws {
        if canvasID != nil || agent.hasChosenCanvas { refreshCanvasesFromRows() }
        if let canvasID {
            guard canvases.canvas(canvasID) != nil else {
                throw CanvasAgentError.noSuchCanvas(canvasID)
            }
            showCanvas(canvasID, in: agent.window)
        } else if agent.hasChosenCanvas {
            guard !forWork || agent.canvasID.map({ canvases.canvas($0) != nil }) == true else {
                throw CanvasAgentError.canvasGone
            }
        } else {
            let learners = knowledgeMap(in: keyWindowState).mapID
            if agent.canvasID != learners { turn(agent, to: learners) }
        }
        // What is set down in no place of its own lands where the learner is looking.
        guard let map = agent.window.canvasIfMade else { return }
        map.viewport = learnerKnowledgeMap(showing: map.mapID)?.viewport ?? KnowledgeMapViewport()
    }

    /// A model of `canvasID` at `agent`'s desk, with its Undo empty.
    private func turn(_ agent: CanvasAgent, to canvasID: String) {
        canvasAgents.left(agent)
        agent.contentSignature = nil
        setKnowledgeMap(KnowledgeMapModel(mapID: canvasID), in: agent.window)
    }

    /// `showCanvas` for an agent's window: nothing of it is remembered for the
    /// learner's windows. False when `window` is no agent's.
    func showCanvasAtDesk(_ canvasID: String, in window: StudioWindowState) -> Bool {
        guard let agent = canvasAgents.agent(owning: window) else { return false }
        canvasAgents.chose(agent)
        if agent.canvasID != canvasID { turn(agent, to: canvasID) }
        return true
    }

    /// What an agent's model asks of a page goes to no page but as its
    /// pointer: the view, the selection and the tools there are the learner's.
    /// A cover it just gave shows, also where the learner had one clicked off.
    func perform(_ action: KnowledgeMapCommand.Action, for agent: CanvasAgent) {
        switch action {
        case .mark(let refs), .focus(let refs, _), .select(let refs):
            canvasAgents.touched(refs, by: agent)
        case .coverOn:
            guard let canvasID = agent.canvasID else { return }
            for map in windowKnowledgeMaps where map.mapID == canvasID && knowledgeMapIsOnScreen(map) { map.send(action) }
        default:
            break
        }
    }

    /// Shows the learner a canvas because they asked: in the window they used
    /// last, beside the chat when it shows none.
    func showCanvasToLearner(_ canvasID: String) {
        let window = keyWindowState
        inWindow(window) {
            showCanvas(canvasID, in: window)
            if !knowledgeMapIsOnScreen { openCenterTabBeside(.knowledgeMap) }
        }
    }

    /// Reads the cards again at an agent's desk when the library has changed
    /// since: no pane does it for them.
    func refreshCards(of agent: CanvasAgent, on map: KnowledgeMapModel) async {
        // Whether a shared canvas may be edited is known before anything is written.
        if sharedCanvases[map.mapID] != nil, map.shared == nil { await attachSharing(to: map) }
        let signature = map.mapID + "|" + knowledgeMapContentSignature(for: map)
        guard map.content.nodes.isEmpty || agent.contentSignature != signature else { return }
        await refreshKnowledgeMapContent(for: map)
        agent.contentSignature = signature
    }
}

enum CanvasAgentError: LocalizedError {
    case noSuchCanvas(String)
    case canvasGone

    var errorDescription: String? {
        switch self {
        case .noSuchCanvas(let id): "No canvas has canvas_id \(id); list_canvases lists them."
        case .canvasGone: "The canvas you had open was deleted, so nothing was changed. list_canvases lists the others; open_canvas opens one."
        }
    }
}
