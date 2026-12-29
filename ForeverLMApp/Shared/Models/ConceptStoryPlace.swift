import Foundation

/// Where this device left a story: the card open last, the cards seen, and how much detail its
/// reviews ask for (`SlideReview`, levels under the card reviewed; nil for the main points only).
struct ConceptStoryPlace: Codable, Equatable, Sendable {
    var card: String?
    var seen: Set<String> = []
    var depth: Int?

    private static func key(_ cardID: String) -> DeviceKey<String?> { Prefs.Families.conceptStoryPlace.key(cardID.lowercased()) }

    static func held(for cardID: String) -> ConceptStoryPlace {
        guard let text = Preferences.value(key(cardID)),
              let place = try? JSONDecoder().decode(ConceptStoryPlace.self, from: Data(text.utf8)) else { return ConceptStoryPlace() }
        return place
    }

    static func keepDepth(_ depth: Int, for cardID: String) {
        var place = held(for: cardID)
        place.depth = depth
        place.keep(for: cardID)
    }

    func keep(for cardID: String) {
        guard let data = try? JSONEncoder().encode(self) else { return }
        Preferences.set(String(decoding: data, as: UTF8.self), for: Self.key(cardID))
    }
}
