import Foundation

/// Where this device left a story: the card open last, and the cards seen.
struct ConceptStoryPlace: Codable, Equatable, Sendable {
    var card: String?
    var seen: Set<String> = []

    private static func key(_ cardID: String) -> DeviceKey<String?> { Prefs.Families.conceptStoryPlace.key(cardID.lowercased()) }

    static func held(for cardID: String) -> ConceptStoryPlace {
        guard let text = Preferences.value(key(cardID)),
              let place = try? JSONDecoder().decode(ConceptStoryPlace.self, from: Data(text.utf8)) else { return ConceptStoryPlace() }
        return place
    }

    func keep(for cardID: String) {
        guard let data = try? JSONEncoder().encode(self) else { return }
        Preferences.set(String(decoding: data, as: UTF8.self), for: Self.key(cardID))
    }
}
