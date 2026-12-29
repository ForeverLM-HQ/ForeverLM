import Foundation

/// What the iPhone lends a review of a story's cards (`SlideReview`): the chat's model, and the
/// learner's reviews, which the Mac shows too.
@MainActor
enum MobileSlideReview {
    static func host(cardID: String, title: String) -> SlideReviewHost {
        #if DEBUG
        if MobileSpaceHarness.isEnabled { return sampleHost }
        #endif
        let model = Model()
        return SlideReviewHost(
            ask: { system, message, check in
                let usage = AIUsageSource(id: cardID, type: "concept_card", title: title)
                return try await AIUsageAttribution.withSource(usage, activityID: "mobile-slide-review-\(cardID)") { () async throws -> String in
                    var lastError: Error = SlideReview.ReplyError.unreadable
                    // An unreadable reply is asked for once more; any other failure is said.
                    for tryNumber in 1...2 {
                        let reply = try await MobileManagedTextCall.complete(
                            task: .chat, system: system, messages: [(role: "user", content: message)],
                            maxTokens: SlideReview.maxTokens, jsonMode: true, operation: "mobile_slide_review"
                        )
                        model.route = reply.route
                        do {
                            try check(reply.text)
                            return reply.text
                        } catch {
                            lastError = error
                            if tryNumber < 2 { try await Task.sleep(for: .seconds(1)) }
                        }
                    }
                    throw lastError
                }
            },
            save: { record in
                try await MobileReviewSessionRecorder.shared.record(result(record, provider: model.route?.provider, model: model.route?.model))
            }
        )
    }

    /// The model that answered last.
    @MainActor
    private final class Model { var route: ResolvedAITextRoute? }

    static func result(_ record: SlideReview.Record, provider: String?, model: String?) -> MobileReviewResult {
        MobileReviewResult(
            sessionID: record.id, topic: record.topic, sourceID: record.sourceIDs.first, goalID: nil,
            startedAt: record.startedAt, endedAt: record.exchanges.last?.turn.at ?? record.startedAt,
            overallScore: nil, summary: record.summary,
            exchanges: record.exchanges.map { exchange in
                MobileReviewRecordedExchange(
                    question: exchange.turn.question, userAnswer: exchange.turn.answer, evaluation: exchange.turn.said,
                    score: exchange.turn.verdict?.score, answeredAt: exchange.turn.at,
                    grading: exchange.explainsSource ? MorningPickRule.explanationGrading(sourceCount: 1) : nil
                )
            },
            gaps: [], knowledgeNote: record.topic, modelProvider: provider ?? "", modelID: model ?? "",
            additionalSourceIDs: Array(record.sourceIDs.dropFirst()), kind: .review
        )
    }

    #if DEBUG
    /// For screenshots: a written answer in place of a model's, and nothing kept.
    private static let sampleHost = SlideReviewHost(
        ask: { _, _, _ in
            #"{"verdict":"partial","said":"You have the charge across the membrane; what makes it is still missing.","question":"What has to move, and which way, for the inside to end up negative?","card":"","show_words":false}"#
        },
        save: { _ in }
    )
    #endif
}
