import Foundation

/// What the Mac lends a review of a story's cards (`SlideReview`): the chat's model, and the
/// learner's reviews, where it is kept as the Feynman Technique's chats are.
extension StudioViewModel {
    func slideReviewHost(card: ArtifactRecord) -> SlideReviewHost {
        let ai = aiService
        let keeper = SlideReviewKeeper(storage: storage)
        return SlideReviewHost(
            ask: { system, message, check in
                guard let config = KeychainService.resolveConfig(for: .chat) else { throw ExplainLaterError.noModel }
                return try await ai.call(
                    config: config, system: system, user: message, maxTokens: SlideReview.maxTokens,
                    allowsResponseCache: false, jsonMode: true, validateResponse: check,
                    sourceTitle: card.title, subjectID: card.id, subjectType: "concept_card"
                )
            },
            save: { record in
                let config = KeychainService.resolveConfig(for: .chat)
                try await keeper.keep(record, provider: config?.provider.rawValue, model: config?.model)
            }
        )
    }
}

/// Writes a review's answers as they come. Each save holds all of them; those already written are
/// not written again, and one that failed is written with the next.
actor SlideReviewKeeper {
    private let storage: StorageService
    private var written: [String: Int] = [:]
    private var sources: [String: [String]] = [:]

    init(storage: StorageService) { self.storage = storage }

    func keep(_ record: SlideReview.Record, provider: String?, model: String?) async throws {
        if written[record.id] == nil {
            try await storage.createReviewSession(
                id: record.id, topic: record.topic, sourceIDs: record.sourceIDs, startedAt: record.startedAt,
                modelProvider: provider, modelID: model, scheduleActivityAt: record.startedAt, kind: .review, chatKind: .review
            )
            written[record.id] = 0
            sources[record.id] = record.sourceIDs
        } else if sources[record.id] != record.sourceIDs {
            // The review went on to a card about another source.
            try await storage.updateReviewSessionSources(sessionID: record.id, sourceIDs: record.sourceIDs)
            sources[record.id] = record.sourceIDs
        }
        for exchange in record.exchanges.dropFirst(written[record.id] ?? 0) {
            let turn = exchange.turn
            let sequence = try await storage.addReviewExchange(
                sessionID: record.id, question: turn.question, answer: turn.answer, evaluation: turn.said,
                score: turn.verdict?.score, knowledgeNote: exchange.note, sourceRefs: exchange.sourceIDs, answeredAt: turn.at
            )
            written[record.id, default: 0] += 1
            if exchange.explainsSource, let verdict = turn.verdict.flatMap({ TeachBack.Verdict(rawValue: $0.rawValue) }) {
                try await storage.recordTeachBackExplanation(
                    sessionID: record.id, sequence: sequence,
                    explanation: TeachBack.Explanation(sourceIDs: exchange.sourceIDs, verdict: verdict)
                )
            }
        }
        try await storage.completeReviewSession(
            sessionID: record.id, summary: record.summary, endedAt: record.exchanges.last?.turn.at ?? record.startedAt
        )
    }
}
