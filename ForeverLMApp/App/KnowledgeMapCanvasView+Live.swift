import AppKit
import ImageIO
import OSLog

// MARK: - A shared canvas, live (docs-site/teams.md, "Share a canvas")
//
// The page holds the room (`Web/KnowledgeMap/src/live-canvas.js`): it draws the others' pointers and
// drags itself. This side gives it what is written here and writes what comes in. iCloud brings the
// same to whoever is away (`SharedCanvases`).

/// What the room and the page have been given so far.
struct KnowledgeMapLiveState {
    var room: SharedCanvasRoom?
    /// The layout as the room has it: what is written here goes out as the difference.
    var sent = KnowledgeMapLayout()
    /// What the others answered since the room was joined, until the last of it is in.
    var received = KnowledgeMapLayout()
    /// The members' pictures the page draws, by ref, each named by what it is a picture of.
    var pictures: [String: String] = [:]
    /// This person's cards whose pictures were drawn before the canvas was shared, asked for again.
    var askedAgain: Set<String> = []
}

extension KnowledgeMapCanvasView.Coordinator {
    /// Joins or leaves the room, and gives it and the page what they lack.
    func syncLive() {
        sendMembersPictures()
        guard role == .pane else { return }
        if live.room != model.sharedRoom {
            live.room = model.sharedRoom
            live.sent = model.layout.withoutOwnMarks
            live.received = KnowledgeMapLayout()
            if let room = live.room {
                call("liveJoin", json(room))
            } else {
                call("liveLeave")
                if !model.people.isEmpty { model.people = [] }
            }
        }
        let cards = model.cardsForRoom
        model.cardsForRoom = []
        guard live.room != nil, !model.isReadOnly else { return }
        // The cards go first, so the others can draw what the layout places.
        if !cards.isEmpty { call("liveCards", json(cards)) }
        let layout = model.layout.withoutOwnMarks
        if let written = layout.changes(since: live.sent) { call("liveLayout", json(written), "false") }
        live.sent = layout
        drawPicturesAgain()
    }

    func leaveLive() {
        guard live.room != nil else { return }
        live = KnowledgeMapLiveState()
        call("liveLeave")
        let model = model
        Task { @MainActor in if !model.people.isEmpty { model.people = [] } }
    }

    /// A message of the room, from the page; false for any other.
    func handleLiveMessage(_ type: String, _ body: [String: Any]) -> Bool {
        switch type {
        case "liveLayout":
            guard live.room != nil, let layout: KnowledgeMapLayout = decoded(body["layout"]) else { return true }
            let incoming = layout.withoutOwnMarks
            live.received = live.received.merged(with: incoming)
            live.sent = live.sent.merged(with: incoming)
            model.receive(incoming)
            // All of the answer is in: what was written here while the others were away is news to them.
            if body["last"] as? Bool == true {
                if !model.isReadOnly, let missing = model.layout.withoutOwnMarks.changes(since: live.received) {
                    call("liveLayout", json(missing), "false")
                }
                live.received = KnowledgeMapLayout()
            }
        case "liveCards":
            guard live.room != nil, let cards: [SharedCanvasCard] = decoded(body["cards"]) else { return true }
            model.takeSharedCards(cards)
        case "livePicture":
            guard live.room != nil, let ref = body["ref"] as? String, let data = body["data"] as? String else { return true }
            model.takeLivePicture(ref, data: data)
        case "liveWanted":
            guard live.room != nil else { return true }
            call("liveCards", json(model.sharedCards.values.sorted { $0.node.ref < $1.node.ref }))
            call("liveLayout", json(model.layout.withoutOwnMarks), "true")
        case "liveStatus":
            if body["status"] as? String == "connecting" { live.received = KnowledgeMapLayout() }
            if let message = body["message"] as? String {
                Logger(subsystem: Bundle.main.bundleIdentifier ?? "ForeverLM", category: "SharedCanvases")
                    .error("A shared canvas is not live: \(message, privacy: .public)")
            }
        case "livePeers":
            let people = (body["peers"] as? [[String: Any]] ?? []).compactMap { peer -> SharedCanvasPerson? in
                guard let id = peer["id"] as? String, let name = peer["name"] as? String else { return nil }
                return SharedCanvasPerson(id: id, name: name, color: peer["color"] as? String ?? "")
            }
            if live.room != nil, people != model.people { model.people = people }
        default:
            return false
        }
        return true
    }

    private func decoded<Value: Decodable>(_ text: Any?) -> Value? {
        (text as? String).flatMap { try? JSONDecoder().decode(Value.self, from: Data($0.utf8)) }
    }

    // MARK: Pictures

    /// The pictures of the cards other members brought, a few to a push.
    private func sendMembersPictures() {
        guard model.shared != nil else { return }
        let fresh = model.sharedPictures.data.filter { ref, picture in
            live.pictures[ref] != picture.name && model.drawsForeignPicture(ref)
        }.sorted { $0.key < $1.key }
        guard !fresh.isEmpty else { return }
        for (ref, picture) in fresh { live.pictures[ref] = picture.name }
        for start in stride(from: 0, to: fresh.count, by: 6) {
            let batch = fresh[start..<min(start + 6, fresh.count)]
            call("setThumbnails", json(Dictionary(uniqueKeysWithValues: batch.map { ($0.key, $0.value.data) })))
        }
    }

    /// Gives the other members the pictures just drawn of this person's own placed cards, where they
    /// have none, or this person's earlier one.
    func givePictures(_ batch: [String: String]) {
        guard role == .pane, let shared = model.shared, shared.canEdit, let vm = actions?.vm else { return }
        let given = batch.compactMap { ref, data -> (ref: String, data: String, version: String)? in
            let version = pictureVersion(of: ref)
            guard isPlacedPicture(ref), !model.drawsForeignPicture(ref),
                  model.sharedPictures.wants(ref, version: version, from: shared.personID) else { return nil }
            return (ref, data, version)
        }
        guard !given.isEmpty else { return }
        Task { [weak self] in
            var pictures: [String: SharedCanvasPicture] = [:]
            for picture in given {
                guard let data = await SharedCanvasPicture.fitting(picture.data) else { continue }
                pictures[picture.ref] = SharedCanvasPicture(data: data, version: picture.version, by: shared.personID)
            }
            guard let self, self.model.shared == shared, !pictures.isEmpty else { return }
            vm.shareKnowledgeMapPictures(pictures, of: self.model)
            guard self.live.room != nil else { return }
            for (ref, picture) in pictures { self.call("livePicture", self.json(ref), self.json(picture.data)) }
        }
    }

    /// Whether the other members have no picture of this card as it is now.
    func needsGiving(_ ref: String) -> Bool {
        guard role == .pane, let shared = model.shared, shared.canEdit, isPlacedPicture(ref), !model.drawsForeignPicture(ref) else { return false }
        return model.sharedPictures.wants(ref, version: pictureVersion(of: ref), from: shared.personID)
    }

    /// The pictures drawn before the canvas was shared, or before their card was placed, are drawn
    /// again once: what the page was given is not kept here.
    private func drawPicturesAgain() {
        var wanted: Set<String> = []
        for (ref, placement) in model.layout.placements {
            guard !model.isForeign(ref), let node = model.nodesByRef[ref] else { continue }
            var pictures = [ref]
            if let page = placement.page, let count = node.pages, count > 0, let item = KnowledgeMap.ItemRef(ref) {
                pictures.append(KnowledgeMap.pageRef(sourceID: item.id, page: min(max(page, 1), count)))
            }
            for picture in pictures where model.sharedPictures.given[picture] == nil && !live.askedAgain.contains(picture) && wasSent(picture) {
                wanted.insert(picture)
            }
        }
        guard !wanted.isEmpty else { return }
        live.askedAgain.formUnion(wanted)
        sendAgain(wanted)
    }

    private func isPlacedPicture(_ ref: String) -> Bool {
        if model.layout.placements[ref] != nil { return true }
        guard let parts = KnowledgeMap.ItemRef(ref)?.pageParts else { return false }
        return model.layout.placements[KnowledgeMap.ItemRef(kind: .source, id: parts.sourceID).description]?.page != nil
    }

    /// What a picture is of: a figure's page as it was photographed, a picture's file, and for a card
    /// whose picture never changes the same for ever.
    private func pictureVersion(of ref: String) -> String {
        if let figure = model.figureCards[ref] { return KnowledgeMapFigurePictures.cacheKey(figure) }
        if case .file(let path)? = model.artworkOrigins[ref], ref.hasPrefix("picture:") { return (path as NSString).lastPathComponent }
        return "1"
    }
}

extension SharedCanvasPicture {
    /// Tells one picture of a card from another without comparing them whole.
    fileprivate var name: String { "\(by)|\(version)|\(data.utf8.count)" }

    /// The picture, drawn smaller when it is more than a record takes; nil when it cannot be read.
    static func fitting(_ dataURL: String) async -> String? {
        guard dataURL.utf8.count > limit else { return dataURL }
        return await Task.detached(priority: .utility) { () -> String? in
            guard let comma = dataURL.firstIndex(of: ","), let data = Data(base64Encoded: String(dataURL[dataURL.index(after: comma)...])),
                  let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
            for size in [1600, 1200, 900, 600] {
                let options: [CFString: Any] = [
                    kCGImageSourceCreateThumbnailFromImageAlways: true,
                    kCGImageSourceCreateThumbnailWithTransform: true,
                    kCGImageSourceThumbnailMaxPixelSize: size,
                ]
                guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
                let smaller = SourceArtwork.jpegDataURL(from: NSImage(cgImage: image, size: .zero), quality: 0.8)
                if let smaller, smaller.utf8.count <= limit { return smaller }
            }
            return nil
        }.value
    }
}
