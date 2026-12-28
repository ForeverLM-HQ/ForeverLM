import Foundation
import OSLog

// MARK: - Canvases shared with other people (docs-site/teams.md, "Share a canvas")

extension StorageService {
    private static let sharedCanvasLogger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "ForeverLM", category: "SharedCanvases")

    /// Every canvas this Mac holds a shared space for, by the canvas's id here: the ones this account
    /// shares and the ones shared with it. Nil when they could not be read, or sync is not running yet.
    func sharedCanvasStates() async -> [String: SharedCanvasState]? {
        guard let coordinator = SyncCoordinator.current else { return nil }
        do {
            let spaces = try await SpaceService(coordinator: coordinator).list()
                .filter { $0.gone == nil && $0.kind == SharedCanvases.spaceKind && $0.isShared }
            guard !spaces.isEmpty else { return [:] }
            let person = try await coordinator.transport.userRecordName()
            let store = try notebookFilesKnowledgeStore()
            var states: [String: SharedCanvasState] = [:]
            for space in spaces {
                guard let canvasID = try SharedCanvases.canvasID(zoneKey: space.zone.zoneKey, connection: store) else { continue }
                states[canvasID] = SharedCanvasState(
                    spaceID: space.spaceID, zoneKey: space.zone.zoneKey, isOwner: space.isOwned,
                    canEdit: space.isOwned || space.permission == .readWrite, ownerName: space.ownerName, personID: person
                )
            }
            return states
        } catch {
            Self.sharedCanvasLogger.error("Listing the shared canvases failed: \(error.localizedDescription, privacy: .public)")
            return nil
        }
    }

    /// The live room of a shared canvas; nil until a member who may write has made the space's key.
    func sharedCanvasRoom(_ state: SharedCanvasState) -> SharedCanvasRoom? {
        do {
            guard let key = try SpaceLiveKey.ensure(spaceID: state.spaceID, store: try notebookFilesKnowledgeStore()) else { return nil }
            return SharedCanvasRoom(
                spaceKey: key, roomName: SharedCanvases.roomName(spaceID: state.spaceID),
                me: .init(id: state.personID, name: nameForTeammates)
            )
        } catch {
            Self.sharedCanvasLogger.error("A shared canvas's live room could not be opened: \(error.localizedDescription, privacy: .public)")
            return nil
        }
    }

    func sharedCanvasCards(zoneKey: String) throws -> [String: SharedCanvasCard] {
        try SharedCanvases.cards(zoneKey: zoneKey, connection: try notebookFilesKnowledgeStore())
    }

    func sharedCanvasPictures(zoneKey: String, known: [String: Data]) throws -> (pictures: [String: SharedCanvasPicture], stamps: [String: Data]) {
        try SharedCanvases.pictures(zoneKey: zoneKey, known: known, connection: try notebookFilesKnowledgeStore())
    }

    func shareCanvasCards(_ cards: [SharedCanvasCard], zoneKey: String) throws {
        guard !cards.isEmpty else { return }
        let byRef = Dictionary(cards.map { ($0.node.ref, $0) }, uniquingKeysWith: { _, last in last })
        try SharedCanvases.writeCards(byRef, zoneKey: zoneKey, store: try notebookFilesKnowledgeStore())
        scheduleSoonCloudKitSyncForSharedCanvases()
    }

    func shareCanvasPictures(_ pictures: [String: SharedCanvasPicture], zoneKey: String) throws {
        guard !pictures.isEmpty else { return }
        try SharedCanvases.writePictures(pictures, zoneKey: zoneKey, store: try notebookFilesKnowledgeStore())
        scheduleSoonCloudKitSyncForSharedCanvases()
    }

    /// Share: the canvas's space, made and shared, with the canvas filed in it, before the sheet has its
    /// share, so whoever joins finds the canvas there.
    func shareCanvas(_ canvasID: String, title: String, coordinator: SyncCoordinator) async throws -> SpaceSummary {
        // The row is written behind `UserDefaults`; it has to be there to be sent.
        await PreferenceStore.flushPendingWrites()
        let owner = SyncPerson(user: try await coordinator.transport.userRecordName(), name: coordinator.shares.accountName ?? "")
        let service = SpaceService(coordinator: coordinator)
        let space = try await service.canvasSpace(forCanvas: canvasID, title: title, owner: owner)
        try await service.ensureShared(spaceID: space.spaceID, title: title)
        let store = try notebookFilesKnowledgeStore()
        try SharedCanvases.file(canvasID: canvasID, zoneKey: space.zone.zoneKey, store: store)
        _ = try SpaceLiveKey.ensure(spaceID: space.spaceID, store: store)
        scheduleSoonCloudKitSyncForSharedCanvases()
        NotificationCenter.default.post(name: .cloudKitSyncStoreDidChange, object: nil)
        return space
    }

    /// Stop Sharing, for the owner: the space goes, and with it the canvas from everyone else's library.
    /// The canvas stays here as it is.
    func stopSharingCanvas(_ state: SharedCanvasState) async throws {
        // Every member's last changes are in the row before the space that brought them is gone.
        await PreferenceStore.flushPendingWrites()
        let service = try SpaceService.current()
        guard let space = try await service.list().first(where: { $0.isOwned && $0.gone == nil && $0.spaceID == state.spaceID }) else { return }
        try await service.delete(space)
        scheduleSoonCloudKitSyncForSharedCanvases()
        NotificationCenter.default.post(name: .cloudKitSyncStoreDidChange, object: nil)
    }

    /// Remove from My Library, for a member: this account leaves the share. Nobody else's canvas changes.
    func leaveSharedCanvas(_ state: SharedCanvasState) async throws {
        let service = try SpaceService.current()
        guard let space = try await service.list().first(where: { !$0.isOwned && $0.gone == nil && $0.spaceID == state.spaceID }) else { return }
        try await service.shares.leave(space.zone)
        NotificationCenter.default.post(name: .cloudKitSyncStoreDidChange, object: nil)
    }
}
