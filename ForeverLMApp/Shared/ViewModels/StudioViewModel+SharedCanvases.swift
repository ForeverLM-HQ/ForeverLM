import AppKit
import Foundation
import OSLog

// MARK: - Canvases shared with other people (docs-site/teams.md, "Share a canvas")

extension StudioViewModel {
    /// What Remove does to a canvas: one someone shared with this account leaves this library alone.
    func trashTitle(forCanvas canvasID: String) -> String {
        sharedCanvases[canvasID]?.isOwner == false ? "Remove from My Library" : "Move to Trash"
    }

    /// Reads which canvases are shared, and gives every open one what its space holds now.
    func refreshSharedCanvases() async {
        guard let loaded = await storage.sharedCanvasStates() else {
            retrySharedCanvases()
            return
        }
        if loaded != sharedCanvases { sharedCanvases = loaded }
        for model in knowledgeMaps { await attachSharing(to: model) }
    }

    /// Opens a canvas whose invitation was just accepted, once its row is in this library.
    func openAcceptedCanvas(_ canvasID: String) async {
        for _ in 0..<40 where canvases.canvas(canvasID) == nil { try? await Task.sleep(for: .milliseconds(500)) }
        guard canvases.canvas(canvasID) != nil else { return }
        await refreshSharedCanvases()
        openCanvas(canvasID)
    }

    /// Sync starts a moment after the app, and a launch may have no network: asked again a few times.
    private func retrySharedCanvases() {
        guard sharedCanvasesRetry == nil else { return }
        sharedCanvasesRetry = Task { [weak self] in
            for seconds in [3, 10, 30, 90, 300] {
                try? await Task.sleep(for: .seconds(seconds))
                guard !Task.isCancelled, let self else { return }
                if let loaded = await self.storage.sharedCanvasStates() {
                    if loaded != self.sharedCanvases { self.sharedCanvases = loaded }
                    for model in self.knowledgeMaps { await self.attachSharing(to: model) }
                    break
                }
            }
            self?.sharedCanvasesRetry = nil
        }
    }

    /// Gives `model` its canvas's sharing: the room, the members' cards and their pictures.
    func attachSharing(to model: KnowledgeMapModel) async {
        guard let state = sharedCanvases[model.mapID] else {
            model.setSharing(nil, room: nil, cards: [:], pictures: [:], stamps: [:])
            return
        }
        do {
            let room = await storage.sharedCanvasRoom(state)
            let cards = try await storage.sharedCanvasCards(zoneKey: state.zoneKey)
            let known = model.sharedPictures.stamps
            let held = try await storage.sharedCanvasPictures(zoneKey: state.zoneKey, known: known)
            // Another refresh, or Stop Sharing, may have come first.
            guard sharedCanvases[model.mapID] == state else { return }
            model.setSharing(state, room: room, cards: cards, pictures: held.pictures, stamps: held.stamps)
            shareKnowledgeMapCards(of: model)
        } catch {
            logger.error("A shared canvas's cards could not be read: \(error.localizedDescription)")
        }
    }

    // MARK: The cards

    /// Gives the other members what this person's cards on a shared canvas say, where they do not have
    /// it yet, and takes in what another member wrote in an Idea of this library.
    func shareKnowledgeMapCards(of map: KnowledgeMapModel) {
        guard map.shared?.canEdit == true, listsCanvases, screenRecordScope == nil else { return }
        takeSharedIdeaEdits(from: map)
        let ideasByID = Dictionary(ideas.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let addresses = Dictionary(articles.map { ($0.id, $0.url) }, uniquingKeysWith: { first, _ in first })
        writeSharedCards(map.cardsToShare(
            now: Date().timeIntervalSince1970,
            idea: { id in
                guard let idea = ideasByID[id] else { return nil }
                return (words: SharedCanvasCard.Words(title: idea.title, notes: idea.notes ?? ""), at: idea.updatedAt.timeIntervalSince1970)
            },
            address: { id in addresses[id].flatMap(Self.webAddress)?.absoluteString }
        ), on: map)
    }

    private func writeSharedCards(_ cards: [SharedCanvasCard], on map: KnowledgeMapModel) {
        guard !cards.isEmpty, let zoneKey = map.shared?.zoneKey else { return }
        for model in knowledgeMaps(showing: map.mapID) {
            for card in cards { model.sharedCards[card.node.ref] = card }
        }
        map.cardsForRoom += cards
        map.sharedRevision &+= 1
        Task { [storage, logger] in
            do {
                try await storage.shareCanvasCards(cards, zoneKey: zoneKey)
            } catch {
                logger.error("A shared canvas's cards could not be written: \(error.localizedDescription)")
            }
        }
    }

    /// An Idea of this library that another member reworded on the canvas is reworded here.
    private func takeSharedIdeaEdits(from map: KnowledgeMapModel) {
        guard let me = map.shared?.personID else { return }
        for card in map.sharedCards.values where card.node.kind == "idea" && card.by != me && card.holder == me {
            guard let words = card.idea, let id = KnowledgeMap.ItemRef(card.node.ref)?.id,
                  let idea = ideas.first(where: { $0.id == id }), idea.status == .open,
                  card.at > idea.updatedAt.timeIntervalSince1970,
                  words.title != idea.title || words.notes != idea.notes ?? "" else { continue }
            Task { await updateIdea(ideaID: id, title: words.title, notes: words.notes) }
        }
    }

    /// Rewords an Idea on a shared canvas that another member's library holds; false when no open
    /// canvas shows it.
    func updateSharedIdea(_ ideaID: String, title: String?, notes: String?) -> Bool {
        let ref = KnowledgeMap.ItemRef(kind: .idea, id: ideaID).description
        guard let map = knowledgeMaps.first(where: { $0.isForeign(ref) }), let held = map.sharedCards[ref], let me = map.shared?.personID else { return false }
        guard !map.isReadOnly else { return true }
        var words = held.idea ?? .init(title: held.node.title, notes: "")
        if let title {
            let cleaned = IdeaRecord.normalizedTitle(title)
            if !cleaned.isEmpty { words.title = cleaned }
        }
        if let notes { words.notes = notes.trimmingCharacters(in: .whitespacesAndNewlines) }
        guard words != held.idea else { return true }
        var card = held
        card.idea = words
        card.node.title = words.title
        card.node.sub = words.notes.isEmpty ? KnowledgeMapAddSearch.noteLessIdeaLine : words.notes
        card.at = max(Date().timeIntervalSince1970, held.at + 0.001)
        card.from = held.holder
        card.by = me
        writeSharedCards([card], on: map)
        for model in knowledgeMaps(showing: map.mapID) { model.sharedCardsRevision &+= 1 }
        return true
    }

    /// Gives the other members a picture of one of this person's cards.
    func shareKnowledgeMapPictures(_ pictures: [String: SharedCanvasPicture], of map: KnowledgeMapModel) {
        guard let zoneKey = map.shared?.zoneKey, screenRecordScope == nil else { return }
        for model in knowledgeMaps(showing: map.mapID) {
            for (ref, picture) in pictures { model.sharedPictures.gave(ref, picture) }
        }
        Task { [storage, logger] in
            do {
                try await storage.shareCanvasPictures(pictures, zoneKey: zoneKey)
            } catch {
                logger.error("A shared canvas's pictures could not be written: \(error.localizedDescription)")
            }
        }
    }

    /// Opens a card another member's library holds: at its address on the web when it has one. False
    /// for a card of this library, which opens as any other.
    func openForeignKnowledgeMapItem(_ ref: String, on map: KnowledgeMapModel) -> Bool {
        guard map.isForeign(ref) else { return false }
        let card = map.sharedCards[ref]
        let address = card?.url ?? card?.node.src.flatMap { map.sharedCards[$0]?.url }
        if let url = address.flatMap(Self.webAddress) {
            NSWorkspace.shared.open(url)
        } else {
            showToast("Only the person who added this can open it")
        }
        return true
    }

    nonisolated static func webAddress(_ text: String) -> URL? {
        guard let url = URL(string: text), let scheme = url.scheme?.lowercased(), scheme == "https" || scheme == "http", url.host != nil else { return nil }
        return url
    }

    // MARK: Sharing

    /// The canvas menus' last item: Trash, or for a canvas shared with this account, out of its library.
    func trashCanvas(_ canvasID: String) {
        if sharedCanvases[canvasID]?.isOwner == false {
            Task { await leaveSharedCanvas(canvasID) }
        } else {
            moveCanvasesToTrash([canvasID])
        }
    }

    /// **Share…**: Apple's sharing sheet for the canvas, and for one shared with this account who it is
    /// shared with.
    func presentCanvasSharing(_ canvasID: String) {
        let shared = sharedCanvases[canvasID]
        let title = canvases.canvas(canvasID)?.name ?? KnowledgeMap.unnamedCanvasName
        let present: @MainActor () -> Void = { [storage] in
            ArtifactSharingService.shared.presentCanvasShare(canvasID: canvasID, title: title, shared: shared, storage: storage)
        }
        if shared == nil { SharingRightsPrompt.shared.askIfNeeded(then: present) } else { present() }
    }

    /// **Stop Sharing** on a canvas this account shares: it stays here and leaves the library of
    /// everyone it was shared with.
    func stopSharingCanvas(_ canvasID: String) async {
        guard let state = sharedCanvases[canvasID], state.isOwner else { return }
        do {
            try await storage.stopSharingCanvas(state)
            await refreshSharedCanvases()
            showToast("Stopped sharing \(canvases.canvas(canvasID)?.name ?? KnowledgeMap.unnamedCanvasName)")
        } catch {
            logger.error("Stopping a canvas's sharing failed: \(error.localizedDescription)")
            errorMessage = error.localizedDescription
        }
    }

    /// **Remove from My Library** on a canvas someone shared with this account. Nobody else's changes.
    func leaveSharedCanvas(_ canvasID: String) async {
        guard let state = sharedCanvases[canvasID], !state.isOwner else { return }
        do {
            try await storage.leaveSharedCanvas(state)
            sharedCanvases[canvasID] = nil
            forgetCanvases([canvasID])
            await refreshSharedCanvases()
        } catch {
            logger.error("Leaving a shared canvas failed: \(error.localizedDescription)")
            errorMessage = error.localizedDescription
        }
    }

    /// Before Delete Forever: a canvas shared with this account is left, and one this account shares
    /// stops being shared, so that its row going takes nothing from anyone still in the space.
    func deleteSharedCanvasForever(_ canvasID: String) async {
        if sharedCanvases[canvasID]?.isOwner == true {
            await stopSharingCanvas(canvasID)
            guard sharedCanvases[canvasID] == nil else { return }
            deleteCanvasesForever([canvasID])
        } else {
            await leaveSharedCanvas(canvasID)
        }
    }
}
