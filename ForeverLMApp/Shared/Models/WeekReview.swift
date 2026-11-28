import Foundation

/// Review My Week (docs/tutor-review-design.md): a Feynman chat whose tutor
/// has read the learner's whole past week before it says anything: what they
/// read, heard and watched and for how long, the passages they marked, what
/// they themselves said in their chats, the Docs they wrote, the cards they
/// answered, and what earlier explanations held. It plans the review itself
/// and asks first (product owner, 2026-11-28: "it's mostly just important
/// that the model actually SEES all the things I did last week; then it can
/// help quiz me … it can be flexible in how it decides to do that").
///
/// The tutor is the teach-back's (`Prompts.teachBackTutor` with
/// `record_explanation`), so every explanation it judges lands on that turn's
/// exchange with the question asked and the date: next week's briefing reads
/// those back as "explained before".
enum WeekReview {
    static let title = "Review My Week"
    /// Inside the teach-back's prefix, so the chat keeps the teach-back's
    /// tutor when reopened (`ReviewSessionManager.startingPromptKind`).
    static let sessionIDPrefix = TeachBack.sessionIDPrefix + "week-"
    static let days = 7
    /// How far back the earlier explanations reach.
    static let historyDays = 30

    static func sessionID(uuid: UUID = UUID()) -> String {
        sessionIDPrefix + uuid.uuidString
    }

    static func isSessionID(_ sessionID: String?) -> Bool {
        sessionID?.hasPrefix(sessionIDPrefix) == true
    }

    static func topic(now: Date = Date(), calendar: Calendar = .current) -> String {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.setLocalizedDateFormatFromTemplate("MMMd")
        return "\(title): week to \(formatter.string(from: now))"
    }

    // MARK: - What the week holds

    struct Source: Equatable, Sendable {
        var sourceID: String
        var title: String
        var minutes: Int
        var highlights: [(quote: String, note: String)] = []

        static func == (a: Source, b: Source) -> Bool {
            a.sourceID == b.sourceID && a.title == b.title && a.minutes == b.minutes
                && a.highlights.map(\.quote) == b.highlights.map(\.quote)
                && a.highlights.map(\.note) == b.highlights.map(\.note)
        }
    }

    /// One turn of a chat: what the learner wrote, and the start of the
    /// reply it got (where a correction shows).
    struct ChatTurn: Equatable, Sendable {
        var learner: String
        var reply: String
    }

    struct Chat: Equatable, Sendable {
        var title: String
        var day: String
        var minutes: Int
        var turns: [ChatTurn]
        /// An earlier Feynman chat: the explaining, not the studying.
        var isFeynman: Bool = false
    }

    struct Doc: Equatable, Sendable {
        var title: String
        var minutes: Int
        var markdown: String
    }

    struct CardAnswer: Equatable, Sendable {
        var at: Date
        var question: String
        var remembered: Bool
    }

    /// An explanation an earlier Feynman chat judged (`record_explanation`).
    struct PastExplanation: Equatable, Sendable {
        var at: Date
        var sourceTitles: [String]
        var question: String
        var answer: String
        var score: Double
    }

    struct Week: Equatable, Sendable {
        var from: String
        var to: String
        var sources: [Source] = []
        var chats: [Chat] = []
        var docs: [Doc] = []
        var cardAnswers: [CardAnswer] = []
        var explanations: [PastExplanation] = []

        var isEmpty: Bool { sources.isEmpty && chats.isEmpty && docs.isEmpty }
    }

    // MARK: - Limits

    /// Sources listed, most time first.
    static let sourceLimit = 25
    /// The chat's attached sources (a catalog, read on demand): the listed
    /// ones, then those the chats discussed.
    static let chatSourceLimit = 40
    /// A source needs this many minutes, a mark or a chat to be listed.
    static let sourceMinimumMinutes = 5
    static let highlightLimit = 120
    static let quoteLimit = 300
    static let learnerTurnLimit = 600
    static let replyLimit = 280
    static let chatCharacterLimit = 4_000
    static let chatsCharacterLimit = 50_000
    static let docCharacterLimit = 3_000
    static let docLimit = 8
    static let cardAnswerLimit = 60
    static let explanationLimit = 40
    static let explanationAnswerLimit = 300

    // MARK: - The briefing

    /// The tutor's view of the week, in the system prompt and never shown.
    /// Pure, so the tests read exactly what the tutor will.
    static func briefing(_ week: Week, now: Date = Date(), calendar: Calendar = .current) -> String {
        var parts: [String] = [instructions(from: week.from, to: week.to)]

        if !week.sources.isEmpty {
            var lines: [String] = []
            var marksLeft = highlightLimit
            for source in week.sources.prefix(sourceLimit) {
                var line = "- “\(source.title)” [\(source.sourceID)]: \(TeachBack.recentDuration(minutes: source.minutes))"
                if !source.highlights.isEmpty { line += ", \(source.highlights.count) passages marked" }
                lines.append(line)
                for mark in source.highlights.prefix(marksLeft) {
                    let quote = cut(plain(mark.quote), quoteLimit)
                    guard !quote.isEmpty else { continue }
                    let note = plain(mark.note)
                    lines.append("    · “\(quote)”" + (note.isEmpty ? "" : " (their note: \(note))"))
                    marksLeft -= 1
                }
            }
            parts.append("WHAT THEY READ, HEARD AND WATCHED (most time first; ids are for retrieve_sources and record_explanation):\n" + lines.joined(separator: "\n"))
        }

        if !week.chats.isEmpty {
            var sections: [String] = []
            var budget = chatsCharacterLimit
            for chat in week.chats where budget > 0 {
                var body: [String] = []
                var used = 0
                for turn in chat.turns {
                    let learner = cut(plain(turn.learner), learnerTurnLimit)
                    guard !learner.isEmpty else { continue }
                    var text = "  Learner: \(learner)"
                    let reply = cut(plain(turn.reply), replyLimit)
                    if !reply.isEmpty { text += "\n  Reply began: \(reply)" }
                    guard used + text.count <= min(chatCharacterLimit, budget) else {
                        body.append("  (more turns not shown)")
                        break
                    }
                    body.append(text)
                    used += text.count
                }
                guard !body.isEmpty else { continue }
                let kind = chat.isFeynman ? " — an earlier Feynman chat" : ""
                sections.append("“\(chat.title)” (\(chat.day), \(TeachBack.recentDuration(minutes: max(1, chat.minutes)))\(kind)):\n" + body.joined(separator: "\n"))
                budget -= used
            }
            if !sections.isEmpty {
                parts.append("THEIR CHATS (what they asked and said is where their gaps and confusions show; a reply that corrects them marks a misconception to test):\n\n" + sections.joined(separator: "\n\n"))
            }
        }

        if !week.docs.isEmpty {
            let sections = week.docs.prefix(docLimit).map { doc in
                "“\(doc.title)” (\(TeachBack.recentDuration(minutes: max(1, doc.minutes))) writing):\n" + cut(doc.markdown.trimmingCharacters(in: .whitespacesAndNewlines), docCharacterLimit)
            }
            parts.append("DOCS THEY WROTE (their own position; claims they mark unsure are good to test):\n\n" + sections.joined(separator: "\n\n"))
        }

        if !week.cardAnswers.isEmpty {
            let lines = week.cardAnswers.suffix(cardAnswerLimit).map {
                "- \(day($0.at, calendar)): \($0.remembered ? "remembered" : "forgot") — \(cut(plain($0.question), 200))"
            }
            parts.append("CARDS THEY ANSWERED THIS WEEK:\n" + lines.joined(separator: "\n"))
        }

        if !week.explanations.isEmpty {
            let lines = week.explanations.suffix(explanationLimit).map { past -> String in
                let verdict = past.score >= TeachBack.Verdict.held.score ? "held"
                    : past.score >= TeachBack.Verdict.partial.score ? "partial" : "missing"
                let about = past.sourceTitles.isEmpty ? "" : " on " + past.sourceTitles.map { "“\($0)”" }.joined(separator: " + ")
                var line = "- \(day(past.at, calendar))\(about): \(verdict). Asked: \(cut(plain(past.question), 200))"
                let answer = cut(plain(past.answer), explanationAnswerLimit)
                if !answer.isEmpty { line += "\n    They said: \(answer)" }
                return line
            }
            parts.append("WHAT EARLIER REVIEWS ASKED, AND HOW IT WENT (last \(historyDays) days):\n" + lines.joined(separator: "\n"))
        }

        return parts.joined(separator: "\n\n")
    }

    static func instructions(from: String, to: String) -> String {
        """
        THIS IS A REVIEW OF THE LEARNER'S WEEK (\(from) to \(to)). Below is everything ForeverLM saw them do: the sources and the time on each, the passages they marked, what they said in their chats, the Docs they wrote, the cards they answered, and what earlier reviews asked. None of it is shown to them. You have read it; they have not seen you read it.

        Your job is to help them understand and remember this week's material, in the Feynman Technique: they explain, you judge, you close the gaps. Decide the review yourself, flexibly, from what you see:
        - Find the few ideas that mattered most this week (where the time, the marks, the chats and the Docs point), and the places they were confused or corrected in their chats. A misconception from a chat, or an idea an earlier review marked partial or missing, comes back first.
        - Group by idea, not by source: one question can draw on several sources. A tension between two sources they read is a good question.
        - Open with one short line on what the week was mostly about, then your first question. Do not list everything, and do not ask them to choose.
        - One question at a time. Ask them to explain in their own words, from memory. Where a source has a figure that carries the idea, show it (show_source_image or inspect_paper_figure) and ask what it shows.
        - After each answer: in a line or two, what was right, what was missing or wrong, with the source's own words when it settles it, and what the source shows versus only proposes. Then probe the gap once or twice, or move on. Ask now and then for the two-sentence version for someone new to the field.
        - Keep replies short. Stay on the review: park a tangent in a line and carry on.
        - Take the time they have; if they say stop, stop, and name in a line what is left for next time.
        - When a gap closes in their words, suggest a card for it, written by them.
        Record every explanation you judge with record_explanation, naming the sources it was about, as the tutor's instructions say.
        """
    }

    // MARK: - Helpers

    static func plain(_ text: String) -> String {
        text.replacingOccurrences(of: "-\n", with: "")
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }

    static func cut(_ text: String, _ limit: Int) -> String {
        text.count > limit ? String(text.prefix(limit)) + "…" : text
    }

    static func day(_ date: Date, _ calendar: Calendar) -> String {
        DayPlan.dateString(for: date, calendar: calendar)
    }
}
