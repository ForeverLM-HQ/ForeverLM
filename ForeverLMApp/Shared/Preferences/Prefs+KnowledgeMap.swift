import Foundation

// Generated for step 0 of the typed settings layer from the key census; kept by hand from here on.
// A name is the stored string and is frozen (`UnitTests/Fixtures/preference-keys.golden.json`).

extension Prefs {
    /// The canvas.
    enum KnowledgeMap {
        static let showsMinimap = DeviceKey<Bool?>("knowledgeMap.minimap.v1", reason: "view state of this Mac's canvas")
        static let openCanvasID = DeviceKey<String?>("knowledgeMap.openCanvasID", reason: "the canvas this Mac last had open")
        static let summaryCache = DeviceKey<Data?>("knowledgeMap.summaryCache.v1", reason: "cache of generated summaries, rebuilt on demand")
        static let writtenFacesEnabled = DeviceKey<Bool?>("knowledgeMap.writtenFaces.enabled", reason: "whether this Mac's canvas writes card faces; never listed as synced")
        static let memoryLayer = DeviceKey<Bool>("knowledgeMap.memoryLayer.v1", default: false, reason: "whether this Mac's canvas shows the Memory layer; a view choice")
        static let hidesAgents = DeviceKey<Bool?>("knowledgeMap.agents.hidden.v1", reason: "whether this Mac's canvas hides the assistants at work on it; a view choice")
        /// Which two displays the canvas runs across, for each set of displays
        /// connected: ids of this Mac's displays (`KnowledgeMapDisplays.key`).
        static let displayPairs = DeviceKey<[String: Any]?>("knowledgeMap.displayPairs.v1", coding: .dictionary, reason: "the displays connected to this Mac")
        /// The canvas that was across two displays when the app quit
        /// (`KnowledgeMapDisplays.Session`, as JSON). Nil when none was.
        static let extendedCanvas = DeviceKey<Data?>("knowledgeMap.extendedCanvas.v1", reason: "the canvas across this Mac's displays, brought back at the next launch")

        static let all: [AnyPreferenceKey] = [
            showsMinimap.erased,
            openCanvasID.erased,
            summaryCache.erased,
            writtenFacesEnabled.erased,
            memoryLayer.erased,
            hidesAgents.erased,
            displayPairs.erased,
            extendedCanvas.erased,
        ]
    }
}
