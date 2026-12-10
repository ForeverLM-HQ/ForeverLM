import Foundation

/// Speech-only preparation contract for canonical paper and article content.
/// Visual text remains in the stored source so chat, search, and review can
/// reason about it; adaptation happens only in the derivative sent to speech.
enum PaperNarrationFilter {
    /// Written into paper audio manifests so cached audio made before a narration
    /// rule change is not replayed with stale content. The historical prefix is
    /// also the stable cross-device contract for prepared article derivatives.
    static let version = 6
    static let preparationContractPrefix = "paper-narration-v\(version):"
}
