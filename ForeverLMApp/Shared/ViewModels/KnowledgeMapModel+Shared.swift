import Foundation

// MARK: - A canvas shared with other people (docs-site/teams.md, "Share a canvas")

/// The pictures of a shared canvas's cards as this Mac holds them.
struct SharedCanvasPictures {
    /// Pictures other members gave, by ref (`page:<id>:<n>` for a page a paper's card shows).
    private(set) var data: [String: SharedCanvasPicture] = [:]
    /// The version and the giver of every picture the space holds, by ref.
    private(set) var given: [String: (version: String, by: String)] = [:]
    /// The server's version of each picture read so far (`SharedCanvases.pictures`).
    var stamps: [String: Data] = [:]

    /// Whether this Mac gives its picture of `ref`: nobody has, or its own earlier one is out of date.
    func wants(_ ref: String, version: String, from person: String) -> Bool {
        guard let held = given[ref] else { return true }
        return held.by == person && held.version != version
    }

    mutating func gave(_ ref: String, _ picture: SharedCanvasPicture) {
        given[ref] = (picture.version, picture.by)
    }

    /// Takes a member's picture; false when it is the one already held, or no picture.
    mutating func take(_ ref: String, _ picture: SharedCanvasPicture, me: String) -> Bool {
        guard picture.data.hasPrefix("data:image/"), picture.data.count <= SharedCanvasPicture.limit else { return false }
        given[ref] = (picture.version, picture.by)
        guard picture.by != me, data[ref]?.data != picture.data else { return false }
        data[ref] = picture
        return true
    }

    /// Takes a picture as the room passed it on: shown at once, until iCloud brings the same one with
    /// who gave it.
    mutating func takeLive(_ ref: String, data text: String) -> Bool {
        guard text.hasPrefix("data:image/"), text.utf8.count <= SharedCanvasPicture.limit, data[ref]?.data != text else { return false }
        data[ref] = SharedCanvasPicture(data: text, version: "live \(text.hashValue)", by: "")
        return true
    }
}

extension KnowledgeMapModel {
    /// Shared with this account to look at only: nothing here writes to it.
    var isReadOnly: Bool { shared?.canEdit == false }

    /// Someone else's canvas: this library's notebooks have no frames on it.
    var isSomeoneElses: Bool { shared?.isOwner == false }

    /// Whether `ref` is a card this library does not hold, drawn as another member wrote it.
    func isForeign(_ ref: String) -> Bool { foreignRefs.contains(ref) }

    /// Whether the picture under `ref` is a foreign card's: the card itself, or a page its paper shows.
    func drawsForeignPicture(_ ref: String) -> Bool {
        if foreignRefs.contains(ref) { return true }
        guard let parts = KnowledgeMap.ItemRef(ref)?.pageParts else { return false }
        return foreignRefs.contains(KnowledgeMap.ItemRef(kind: .source, id: parts.sourceID).description)
    }

    /// An Idea this person wrote and has archived since: it is not drawn for them again.
    func isArchivedHere(_ card: SharedCanvasCard) -> Bool {
        card.node.kind == "idea" && card.holder == shared?.personID
    }

    /// A card just placed by another member is built from what they wrote.
    func buildSharedCardsIfPlaced() {
        guard shared != nil, !sharedCards.isEmpty else { return }
        if layout.placements.keys.contains(where: { nodesByRef[$0] == nil && sharedCards[$0] != nil }) { sharedCardsRevision &+= 1 }
    }

    /// Joins, changes or ends the sharing of this canvas, with everything the space holds for it.
    func setSharing(
        _ state: SharedCanvasState?, room: SharedCanvasRoom?, cards: [String: SharedCanvasCard],
        pictures: [String: SharedCanvasPicture], stamps: [String: Data]
    ) {
        guard let state else {
            guard shared != nil else { return }
            shared = nil
            sharedRoom = nil
            sharedCards = [:]
            statedCards = [:]
            cardsForRoom = []
            sharedPictures = SharedCanvasPictures()
            people = []
            sharedRevision &+= 1
            sharedCardsRevision &+= 1
            return
        }
        let isNew = shared != state || sharedRoom != room
        shared = state
        sharedRoom = room
        sharedPictures.stamps = stamps
        var hasPictures = false
        for (ref, picture) in pictures where sharedPictures.take(ref, picture, me: state.personID) { hasPictures = true }
        takeSharedCards(cards.values)
        if isNew || hasPictures { sharedRevision &+= 1 }
    }

    /// Takes in what members' cards say, each where it is newer than what is held.
    func takeSharedCards(_ cards: some Sequence<SharedCanvasCard>) {
        var changed = false
        for var card in cards {
            let ref = card.node.ref
            guard KnowledgeMap.ItemRef(ref) != nil, sharedCards[ref].map({ $0.at < card.at }) ?? true else { continue }
            // Nothing a member writes is played or framed here.
            card.node.live = nil
            sharedCards[ref] = card
            changed = true
        }
        if changed { sharedCardsRevision &+= 1 }
    }

    func takeLivePicture(_ ref: String, data: String) {
        guard shared != nil, KnowledgeMap.ItemRef(ref) != nil, sharedPictures.takeLive(ref, data: data) else { return }
        sharedRevision &+= 1
    }

    /// What this person's cards say that the space does not have yet: each placed card of their own
    /// library that nobody has written, or that they wrote and has changed. `idea` and `address` read the
    /// library: an Idea's words with when they were written, and a source's address on the web.
    func cardsToShare(
        now: Double,
        idea: (String) -> (words: SharedCanvasCard.Words, at: Double)?,
        address: (String) -> String?
    ) -> [SharedCanvasCard] {
        guard let shared, shared.canEdit, content.partial != true, contentRevision > 0 else { return [] }
        return layout.placements.keys.sorted().compactMap { ref in
            guard !foreignRefs.contains(ref), let node = nodesByRef[ref], let item = KnowledgeMap.ItemRef(ref) else { return nil }
            let held = sharedCards[ref]
            let isOwn = held?.by == shared.personID
            let mine = item.kind == .idea ? idea(item.id) : nil
            var shown = node
            // What this Mac has not read of the paper yet, another Mac of this person's has.
            if isOwn {
                shown.pages = node.pages ?? held?.node.pages
                shown.aspect = node.aspect ?? held?.node.aspect
            }
            let aspect = (figureAspects[ref] ?? pictureAspects[ref]).flatMap { $0 > 0 ? $0 : nil }
            let card = SharedCanvasCard(
                node: shown, figure: figureCards[ref], aspect: aspect ?? (isOwn ? held?.aspect : nil), url: item.kind == .source ? address(item.id) : nil,
                idea: mine?.words, at: max(now, (held?.at ?? 0) + 0.001), by: shared.personID
            )
            // Said once, and again when it changes here: two Macs of one person that read a card
            // differently must not answer each other for ever.
            let isNews = statedCards[ref].map { !$0.saysTheSame(as: card) } ?? true
            statedCards[ref] = card
            guard let held else { return card }
            guard isNews, !card.saysTheSame(as: held) else { return nil }
            if isOwn { return card }
            // Another member's words for this person's Idea are taken into the Idea first
            // (`StudioViewModel.takeSharedIdeaEdits`); only a later edit of their own goes out.
            return mine.map { $0.at > held.at } == true ? card : nil
        }
    }
}
