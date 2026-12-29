import Foundation
import Observation
import SwiftUI

// MARK: - Agents at work on the canvas (docs/knowledge-map-design.md, "Agents on a canvas")

extension KnowledgeMapCanvasView.Coordinator {
    /// Gives the page the agents at work on its canvas, and follows them for
    /// as long as the canvas lives: straight to the page, so an agent's step
    /// draws no view of the window again.
    func followAgents() {
        guard role != .agent, isReady, let agents = actions?.vm.canvasAgents else { return }
        let here = agents.shown.filter { $0.canvasID == model.mapID }
        if here != pushedAgents {
            pushedAgents = here
            call("setAgents", json(here))
        }
        guard !observingAgents else { return }
        observingAgents = true
        withObservationTracking {
            _ = agents.shown
        } onChange: { [weak self] in
            Task { @MainActor in
                guard let self, self.webView != nil else { return }
                self.observingAgents = false
                self.followAgents()
            }
        }
    }
}

/// **Assistants' Pointers**, in the View menu and in the canvas's own under
/// Show: whether assistants at work show on any canvas.
struct CanvasAgentsToggle: View {
    @Bindable var agents: CanvasAgents

    var body: some View {
        Toggle("Assistants' Pointers", systemImage: "cursorarrow.rays", isOn: $agents.areShown)
            .accessibilityIdentifier("knowledgeMap.show.agents")
    }
}
