import Foundation

/// Where a review is done: in ForeverLM, or in a new chat of Claude or ChatGPT opened with the
/// prompt filled in (product owner, 2026-12-31: "i should be able to choose; do i want to review
/// within foreverlm app; or within claude; or chatgpt"; "it should be able to open those external
/// apps with a prompt"). There the assistant reads and records through ForeverLM's tools, so an
/// answer moves the same schedule wherever it is given. Neither app sends the prompt by itself: the
/// learner sees it and presses Return.
enum ReviewPlace: String, CaseIterable, Identifiable, Sendable {
    case foreverlm
    case claude
    case chatGPT

    var id: String { rawValue }

    var title: String {
        switch self {
        case .foreverlm: return "ForeverLM"
        case .claude: return "Claude"
        case .chatGPT: return "ChatGPT"
        }
    }

    /// The choice, kept on this Mac: which of the apps it has is its own.
    static var chosen: ReviewPlace {
        Preferences.value(Prefs.Planner.reviewPlace).flatMap(ReviewPlace.init(rawValue:)) ?? .foreverlm
    }

    /// The addresses that open a new chat with `prompt` typed in, the Mac app's first and the
    /// website's after it. Claude documents `claude://claude.ai/new?q=`, ChatGPT's app
    /// `codex://threads/new?prompt=`.
    func addresses(prompt: String) -> [URL] {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        guard let text = prompt.addingPercentEncoding(withAllowedCharacters: allowed) else { return [] }
        let addresses: [String]
        switch self {
        case .foreverlm: addresses = []
        case .claude: addresses = ["claude://claude.ai/new?q=\(text)", "https://claude.ai/new?q=\(text)"]
        case .chatGPT: addresses = ["codex://threads/new?prompt=\(text)", "https://chatgpt.com/?q=\(text)"]
        }
        return addresses.compactMap(URL.init(string:))
    }

    // MARK: The prompts

    struct Source: Equatable, Sendable {
        let id: String
        let title: String
    }

    /// Today's cards, as Memory's Start Review asks them. The tool's own answer says how to ask and
    /// how to record, so the prompt says only which review this is.
    static let cardsPrompt = """
        Let's do today's ForeverLM review here, with my ForeverLM tools. Get today's cards with get_due_cards and follow its review_method: one card at a time, wait for my answer, and record each one with record_card_result and the sitting_id before the next, so that it counts in ForeverLM. Start with the first card.
        """

    /// Explaining these sources back, one after another.
    static func sourcesPrompt(_ sources: [Source]) -> String {
        let list = sources.map { "- \($0.title) (source id \($0.id))" }.joined(separator: "\n")
        return """
            Review \(sources.count == 1 ? "this source" : "these sources") with me, with my ForeverLM tools:
            \(list)

            Open a session with start_review_session for \(sources.count == 1 ? "it" : "all of them"), and read each with get_source_content before you ask about it. One source at a time: show me a figure from it, ask me to explain it in my own words, then one narrower question at the biggest gap. Wait for my answer each time. When I say we are done, save it with end_review_session, and mark each source we finished with set_source_completion.
            """
    }
}
