import Foundation

// The Mac's part of the decks: a canvas's slides as a deck's. Apart from the
// rest because the phone has decks and no canvas.

extension LibraryDecks {
    /// A card of a canvas and everything under it; nothing when it is not there.
    static func places(under top: String, in order: [KnowledgeMapSlides.Place]) -> [KnowledgeMapSlides.Place] {
        guard let start = order.firstIndex(where: { $0.ref == top }) else { return [] }
        let end = order[(start + 1)...].firstIndex { $0.level <= order[start].level } ?? order.endIndex
        return Array(order[start..<end])
    }

    /// The slides of a canvas in the order a deck of them has
    /// (`KnowledgeMapSlides.order`), as deck entries. A card that is no slide of
    /// the library's own is left out, and what is under it moves up. `top` keeps
    /// only that slide and everything under it.
    static func entries(from order: [KnowledgeMapSlides.Place], top: String? = nil) -> [LibraryDeck.Entry] {
        let places = top.map { Self.places(under: $0, in: order) } ?? order
        // Read as a deck whose other cards are missing, so nesting closes up.
        let all = LibraryDeck(
            id: "", name: "", createdAt: .distantPast, updatedAt: .distantPast,
            entries: places.map { .init($0.ref, level: $0.level - (places.first?.level ?? 1)) }
        )
        return all.entries { slideID(of: $0) != nil }.compactMap { entry in
            slideID(of: entry.slideID).map { .init($0, level: entry.level) }
        }
    }

    /// The slide a card is, or an id or a link names; nil for another card.
    static func slideID(of ref: String) -> String? {
        guard let item = KnowledgeMap.ItemRef(ref), item.kind == .slide else { return nil }
        return item.id.lowercased()
    }
}

extension SlideNotes {
    /// The notes of a card on a canvas: of a slide, or of a concept card, which
    /// is a slide in its deck. Nil for any other card.
    func text(ofCard ref: String) -> String? {
        guard let item = KnowledgeMap.ItemRef(ref), item.kind == .slide || item.kind == .doc else { return nil }
        return text(of: item.id)
    }
}
