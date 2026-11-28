import Foundation
import Testing
@testable import ForeverLM

/// Review My Week (`WeekReview`): the tutor reads the whole past week
/// before it asks, and earlier explanations come back with the question
/// asked and when.
@Suite("Review My Week")
@MainActor
struct WeekReviewTests {

    @Test("A week review's id keeps the teach-back's tutor and names itself")
    func sessionID() {
        let id = WeekReview.sessionID()
        #expect(id.hasPrefix("teach-back-week-"))
        #expect(TeachBack.isSessionID(id))
        #expect(WeekReview.isSessionID(id))
        #expect(!WeekReview.isSessionID(TeachBack.sessionID()))
        #expect(!TeachBack.isMorningSessionID(id))
        #expect(ReviewSessionManager.startingPromptKind(fixedSessionID: id, mode: .review) == .teachBack)
    }

    @Test("The briefing carries the sources and marks, what the learner said in chats, Docs, cards and earlier explanations")
    func briefingSeesTheWeek() {
        let calendar = Calendar(identifier: .gregorian)
        let at = calendar.date(from: DateComponents(year: 2026, month: 11, day: 25, hour: 10))!
        let week = WeekReview.Week(
            from: "2026-11-22",
            to: "2026-11-28",
            sources: [
                .init(sourceID: "s1", title: "Mitonuclear match", minutes: 257, highlights: [
                    (quote: "a rise in free-radical leak is\nthe predicted outcome", note: "key"),
                ]),
            ],
            chats: [
                .init(title: "Electron Energy States", day: "2026-11-25", minutes: 11, turns: [
                    .init(learner: "how does the energy come from food exactly?", reply: "Not quite: the energy is in the electrons of NADH"),
                ]),
            ],
            docs: [.init(title: "Do mtDNA mutations drive aging?", minutes: 34, markdown: "Targeting mtDNA mutations will not move the needle")],
            cardAnswers: [.init(at: at, question: "What does Complex II do?", remembered: false)],
            explanations: [.init(at: at, sourceTitles: ["Mitonuclear match"], question: "Explain the threshold", answer: "Below it cells compensate", score: 0.5)]
        )
        let text = WeekReview.briefing(week, calendar: calendar)
        #expect(text.contains("2026-11-22 to 2026-11-28"))
        #expect(text.contains("“Mitonuclear match” [s1]: 4 h 17 min, 1 passages marked"))
        #expect(text.contains("a rise in free-radical leak is the predicted outcome"))
        #expect(text.contains("(their note: key)"))
        #expect(text.contains("Learner: how does the energy come from food exactly?"))
        #expect(text.contains("Reply began: Not quite"))
        #expect(text.contains("Targeting mtDNA mutations will not move the needle"))
        #expect(text.contains("2026-11-25: forgot — What does Complex II do?"))
        #expect(text.contains("2026-11-25 on “Mitonuclear match”: partial. Asked: Explain the threshold"))
        #expect(text.contains("They said: Below it cells compensate"))
    }

    @Test("Long chats are cut, so one chat cannot crowd out the week")
    func chatsAreBounded() {
        let long = String(repeating: "word ", count: 400)
        let turns = Array(repeating: WeekReview.ChatTurn(learner: long, reply: long), count: 50)
        let chats = (0..<30).map { WeekReview.Chat(title: "Chat \($0)", day: "2026-11-27", minutes: 10, turns: turns) }
        let text = WeekReview.briefing(.init(from: "a", to: "b", chats: chats))
        #expect(text.count < WeekReview.chatsCharacterLimit + 20_000)
        #expect(text.contains("(more turns not shown)"))
    }

    @Test("Judged explanations come back with their question, answer and score; card answers with their result")
    func storeReadsHistory() throws {
        let store = try KnowledgeStore(inMemory: true)
        let sessionID = TeachBack.sessionID()
        try store.createReviewSession(id: sessionID, topic: "Feynman", sourceIDs: [])
        let sequence = try store.addReviewExchange(sessionID: sessionID, question: "Explain the threshold", answer: "Below it cells compensate", evaluation: "Partly", score: nil, knowledgeNote: nil, sourceRefs: ["s1"])
        try store.recordTeachBackExplanation(sessionID: sessionID, sequence: sequence, operation: .explain, score: TeachBack.Verdict.partial.score)
        _ = try store.addReviewExchange(sessionID: sessionID, question: "Unjudged", answer: "x", evaluation: "", score: nil, knowledgeNote: nil, sourceRefs: [])
        let rows = try store.judgedExplanations(since: .distantPast)
        #expect(rows.count == 1)
        #expect(rows.first?.question == "Explain the threshold")
        #expect(rows.first?.answer == "Below it cells compensate")
        #expect(rows.first?.score == 0.5)
        #expect(rows.first?.sourceIDs == ["s1"])

        try store.exec("""
            INSERT INTO memory_attempts (id, memory_item_id, attempt_type, prompt, learner_answer, score, grade_state, attempted_at)
            VALUES ('a1', 'card:1', 'review', 'What does Complex II do?', 'no idea', 0, 'graded', \(Date().timeIntervalSinceReferenceDate))
        """)
        let answers = try store.cardAnswers(since: Date().addingTimeInterval(-60))
        #expect(answers.map(\.question) == ["What does Complex II do?"])
        #expect(answers.first?.remembered == false)
        #expect(try store.cardAnswers(since: Date().addingTimeInterval(60)).isEmpty)
    }
}
