import Foundation
import SQLite3

/// What Review My Week reads back from earlier reviews
/// (`WeekReview.briefing`): the explanations a Feynman chat judged, with the
/// question asked and when, and the cards answered.
extension KnowledgeStore {
    /// Explanations judged with `record_explanation` since `since`, oldest
    /// first: the exchange's question (what the tutor asked), the learner's
    /// answer, the score and the sources, as `recordTeachBackExplanation`
    /// wrote them.
    func judgedExplanations(since: Date) throws -> [(at: Date, question: String, answer: String, score: Double, sourceIDs: [String])] {
        var rows: [(at: Date, question: String, answer: String, score: Double, sourceIDs: [String])] = []
        try queryBind("""
            SELECT COALESCE(answered_at, 0), question, COALESCE(user_answer, ''), COALESCE(score, 0), source_refs
            FROM review_exchanges
            WHERE operation IN ('explain', 'connect')
              AND question_verdict = 'sound'
              AND idea_coverage IS NULL
              AND COALESCE(answered_at, 0) >= ?
            ORDER BY answered_at ASC
        """, bind: { stmt in
            sqlite3_bind_double(stmt, 1, since.timeIntervalSinceReferenceDate)
        }) { stmt in
            rows.append((
                at: Date(timeIntervalSinceReferenceDate: sqlite3_column_double(stmt, 0)),
                question: self.string(stmt, 1) ?? "",
                answer: self.string(stmt, 2) ?? "",
                score: sqlite3_column_double(stmt, 3),
                sourceIDs: self.decodeStringArray(json: self.string(stmt, 4)) ?? []
            ))
        }
        return rows
    }

    /// Card answers since `since`, oldest first: the wording asked and
    /// whether it was remembered (a score of at least a half).
    func cardAnswers(since: Date) throws -> [WeekReview.CardAnswer] {
        var answers: [WeekReview.CardAnswer] = []
        try queryBind("""
            SELECT attempted_at, prompt, COALESCE(score, 0)
            FROM memory_attempts
            WHERE attempted_at >= ?
            ORDER BY attempted_at ASC
        """, bind: { stmt in
            sqlite3_bind_double(stmt, 1, since.timeIntervalSinceReferenceDate)
        }) { stmt in
            answers.append(WeekReview.CardAnswer(
                at: Date(timeIntervalSinceReferenceDate: sqlite3_column_double(stmt, 0)),
                question: self.string(stmt, 1) ?? "",
                remembered: sqlite3_column_double(stmt, 2) >= 0.5
            ))
        }
        return answers
    }
}
