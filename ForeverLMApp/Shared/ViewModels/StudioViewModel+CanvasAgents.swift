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

/// Who is calling a Canvas tool: a chat of the app, or an AI app.
struct CanvasAgentCaller: Sendable, Equatable {
    /// Whose desks and pointer these are: one chat, or one connected AI app.
    /// Not a conversation of that app, since some apps open a new MCP session
    /// for every call and nothing else tells their conversations apart.
    let key: String
    /// The MCP session of the call, which may last for only this one.
    let session: String
    let name: String
    /// Whether several conversations may be calling under this one key.
    let isShared: Bool
}

/// The Canvas tool an agent is running, carried by the call's task:
/// `StudioViewModel.activeWindowState` answers with its desk meanwhile. Nil for
/// what the learner does, speaking to the canvas included.
enum CanvasAgentScope {
    @TaskLocal static var current: CanvasAgentCall?
}

/// One call, at the desk of the canvas it works on: another once it opens another.
@MainActor
final class CanvasAgentCall {
    let caller: CanvasAgentCaller
    fileprivate(set) var agent: CanvasAgent

    init(caller: CanvasAgentCaller, agent: CanvasAgent) {
        self.caller = caller
        self.agent = agent
    }
}

/// An agent's desk for one canvas. It never turns to another, so two
/// conversations of one app on two canvases never move each other.
@MainActor
final class CanvasAgent {
    /// Names its pointer to the page; never shown.
    let id = UUID().uuidString
    let key: String
    let name: String
    let color: String
    let canvasID: String
    let window = StudioWindowState()
    /// What its cards were last read for (`knowledgeMapContentSignature`).
    var contentSignature: String?
    fileprivate(set) var lastUsed = Date()

    fileprivate init(key: String, name: String, color: String, canvasID: String) {
        self.key = key
        self.name = name
        self.color = color
        self.canvasID = canvasID
    }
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
    /// Whether the learner sees them: this Mac's choice, for every canvas.
    /// Hidden, an agent works on as before.
    var areShown = !KnowledgeMapRows.flag(Prefs.KnowledgeMap.hidesAgents) {
        didSet {
            guard areShown != oldValue else { return }
            KnowledgeMapRows.setFlag(!areShown, for: Prefs.KnowledgeMap.hidesAgents)
        }
    }
    /// What the pages draw.
    var shown: [CanvasAgentPresence] { areShown ? present : [] }
    @ObservationIgnored private var agents: [CanvasAgent] = []
    /// The canvas each session opened or named last.
    @ObservationIgnored private var choices: [String: (canvasID: String, at: Date)] = [:]
    @ObservationIgnored private var leaving: [String: Task<Void, Never>] = [:]
    @ObservationIgnored private var acts = 0

    /// How long a pointer stays after an agent's last edit.
    static let linger: Duration = .seconds(60)
    /// How long a desk is kept for an agent that has gone quiet, with its Undo.
    static let deskLife: TimeInterval = 4 * 3600
    /// Dark enough for the white name on them in light and dark (over 4.5 to
    /// 1), and none the blue of the learner's own selection.
    static let colors = ["#6B4FC8", "#0F766E", "#B4431F", "#A3286A", "#4D6B16"]

    var windows: [StudioWindowState] { agents.map(\.window) }

    func owns(_ window: StudioWindowState) -> Bool { agent(owning: window) != nil }

    func agent(owning window: StudioWindowState) -> CanvasAgent? {
        agents.first { $0.window === window }
    }

    /// `caller`'s desk for a canvas.
    func agent(for caller: CanvasAgentCaller, on canvasID: String) -> CanvasAgent {
        forgetOld()
        let own = agents.filter { $0.key == caller.key }
        if let known = own.first(where: { $0.canvasID == canvasID }) {
            known.lastUsed = Date()
            return known
        }
        // One name and color for a caller on every canvas. Two callers of one
        // name are told apart by a number, and each has the first free color.
        let names = Set(agents.map(\.name))
        var name = own.first?.name ?? caller.name, number = 2
        while own.isEmpty, names.contains(name) {
            name = "\(caller.name) \(number)"
            number += 1
        }
        let taken = Set(agents.map(\.color))
        let color = own.first?.color ?? Self.colors.first { !taken.contains($0) } ?? Self.colors[agents.count % Self.colors.count]
        let agent = CanvasAgent(key: caller.key, name: name, color: color, canvasID: canvasID)
        agents.append(agent)
        return agent
    }

    /// The canvas `caller`'s session opened or named last.
    func choice(of caller: CanvasAgentCaller) -> String? {
        forgetOld()
        return choices[caller.session]?.canvasID
    }

    func chose(_ canvasID: String, by caller: CanvasAgentCaller) {
        choices[caller.session] = (canvasID, Date())
    }

    /// Whether `caller` lately worked on a canvas other than `canvasID`.
    func worked(_ caller: CanvasAgentCaller, elsewhereThan canvasID: String) -> Bool {
        forgetOld()
        return agents.contains { $0.key == caller.key && $0.canvasID != canvasID }
    }

    private func forgetOld() {
        let now = Date()
        agents.removeAll { now.timeIntervalSince($0.lastUsed) >= Self.deskLife }
        choices = choices.filter { now.timeIntervalSince($0.value.at) < Self.deskLife }
    }

    /// `agent` touched `refs` on its canvas: its pointer goes there.
    func touched(_ refs: [String], by agent: CanvasAgent) {
        guard !refs.isEmpty else { return }
        acts += 1
        let at = CanvasAgentPresence(id: agent.id, name: agent.name, color: agent.color, canvasID: agent.canvasID, refs: Array(refs.suffix(200)), act: acts)
        if let index = present.firstIndex(where: { $0.id == agent.id }) { present[index] = at } else { present.append(at) }
        leaving[agent.id]?.cancel()
        leaving[agent.id] = Task { [weak self, id = agent.id] in
            try? await Task.sleep(for: Self.linger)
            guard !Task.isCancelled else { return }
            self?.present.removeAll { $0.id == id }
            self?.leaving[id] = nil
        }
    }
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

    /// Puts a call at its desk: for the canvas it names (`canvasID`), else the
    /// one its session opened, else the one the learner has open. Throws when
    /// that canvas is gone, and when an app that worked on another canvas
    /// lately names none: it may be that conversation, whose session did not
    /// last, and its edit would land on the learner's canvas instead. A call
    /// that only lists or opens canvases (`forWork` false) goes on.
    func seat(_ caller: CanvasAgentCaller, onCanvas canvasID: String?, forWork: Bool = true) throws -> CanvasAgentCall {
        let choice = canvasAgents.choice(of: caller)
        let learners = knowledgeMap(in: keyWindowState).mapID
        if canvasID != nil || choice != nil { refreshCanvasesFromRows() }
        if let canvasID {
            guard canvases.canvas(canvasID) != nil else { throw CanvasAgentError.noSuchCanvas(canvasID) }
            canvasAgents.chose(canvasID, by: caller)
        } else if let choice {
            guard !forWork || canvases.canvas(choice) != nil else { throw CanvasAgentError.canvasGone }
        } else if forWork, caller.isShared, canvasAgents.worked(caller, elsewhereThan: learners) {
            throw CanvasAgentError.whichCanvas(learners: learners, name: canvasDisplayName(learners))
        }
        let agent = desk(of: caller, on: canvasID ?? choice ?? learners)
        // What is set down in no place of its own lands where the learner is looking.
        knowledgeMap(in: agent.window).viewport = learnerKnowledgeMap(showing: agent.canvasID)?.viewport ?? KnowledgeMapViewport()
        return CanvasAgentCall(caller: caller, agent: agent)
    }

    private func desk(of caller: CanvasAgentCaller, on canvasID: String) -> CanvasAgent {
        let agent = canvasAgents.agent(for: caller, on: canvasID)
        if agent.window.canvasIfMade?.mapID != canvasID {
            setKnowledgeMap(KnowledgeMapModel(mapID: canvasID), in: agent.window)
        }
        return agent
    }

    /// `showCanvas` for an agent's window: its call moves to the canvas's
    /// desk, and nothing is remembered for the learner's windows. False when
    /// `window` is no agent's.
    func showCanvasAtDesk(_ canvasID: String, in window: StudioWindowState) -> Bool {
        guard canvasAgents.owns(window) else { return false }
        if let call = CanvasAgentScope.current, call.agent.window === window {
            canvasAgents.chose(canvasID, by: call.caller)
            call.agent = desk(of: call.caller, on: canvasID)
        }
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
            for map in windowKnowledgeMaps where map.mapID == agent.canvasID && knowledgeMapIsOnScreen(map) { map.send(action) }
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
    case whichCanvas(learners: String, name: String)

    var errorDescription: String? {
        switch self {
        case .noSuchCanvas(let id): "No canvas has canvas_id \(id); list_canvases lists them."
        case .canvasGone: "The canvas you had open was deleted, so nothing was changed. list_canvases lists the others; pass one's canvas_id."
        case .whichCanvas(let id, let name): "Nothing was done: this call names no canvas, and your app worked on another one lately than the learner has open. Pass canvas_id, in this call and every one after it. The learner has ‘\(name)’ open (canvas_id \(id)); list_canvases lists the others."
        }
    }
}
