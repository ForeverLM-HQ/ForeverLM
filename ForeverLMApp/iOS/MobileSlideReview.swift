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
            },
            grade: { item, grade in
                try await MobileModelPreferenceStore.shared.recordConceptGrade(MobileConceptGrade(
                    artifactID: cardID, page: SiteFilePath.entryFile, figureID: item.scheduleID, grade: grade, at: Date()
                ))
                NotificationCenter.default.post(name: graded, object: nil)
            },
            address: { ConceptCardLink.address(cardID, part: $0.isEmpty ? nil : $0) },
            schedule: { await schedule(cardID) }
        )
    }

    private static func schedule(_ cardID: String) async -> SiteRecallState? {
        // Unreadable is not the same as never reviewed: everything would be asked again.
        do {
            return SiteRecallState(storedValue: try await MobileModelPreferenceStore.shared.string(forKey: Prefs.Families.siteRecall.key(cardID).name))
        } catch {
            return nil
        }
    }

    // MARK: What is due, for the Memory screen

    /// Posted once a slide's next review is saved.
    static let graded = Notification.Name("MobileSlideReview.graded")

    /// A story's stop in a memory session.
    static func stop(_ due: SiteRecallDue) -> SlideSittingView.Stop {
        SlideSittingView.Stop(count: due.figureIDs.count) {
            guard let card = MobileSpaceStore.shared.pages.first(where: { $0.id == due.artifactID }),
                  let page = try? await MobileAnimationSiteStore.shared.page(forArtifactID: card.id, isAnimation: true),
                  let site = await page.story(cardID: card.id, revision: card.bodyRevision) else { return nil }
            let items = due.figureIDs.compactMap { SlideReview.Item(scheduleID: $0, in: site.map) }
            return .story(site, items: items, host: host(cardID: card.id, title: due.title))
        }
    }

    /// The story Memory opened for what is due in it; its screen takes it once.
    static var asked: String?

    static func takeAsked(_ cardID: String) -> Bool {
        guard asked == cardID else { return false }
        asked = nil
        return true
    }

    /// How many stories never opened here are fetched to see what they ask: those about the newest sources.
    private static let mostFetched = 6

    /// Today's slides: of the stories this phone holds, those reviewed before on any device, and the
    /// few newest others. The rest are asked once they are opened here, or on the Mac.
    static func today(among pages: [MobileSpacePage], minutes: Int, added: [String: Date], at now: Date = Date()) async -> SlideReview.Today {
        var waiting: [SiteRecallDue] = [], unknown: [MobileSpacePage] = []
        func read(_ card: MobileSpacePage, _ state: SiteRecallState) async {
            guard let page = try? await MobileAnimationSiteStore.shared.page(forArtifactID: card.id, isAnimation: true),
                  let story = await page.story(cardID: card.id, revision: card.bodyRevision),
                  let due = SlideReview.waiting(in: story.map, artifactID: card.id, title: MobileSpacePageTitle.display(card), state: state, at: now) else { return }
            waiting.append(due)
        }
        for card in pages where card.spaceKind == .animation && !card.isTrashed && !card.isHidden {
            guard !Task.isCancelled else { return SlideReview.Today() }
            guard let state = await schedule(card.id) else { continue }
            let file = MobileAnimationSiteStore.siteDirectory(artifactID: card.id).appendingPathComponent(ConceptStory.fileName)
            if !state.isEmpty || FileManager.default.fileExists(atPath: file.path) { await read(card, state) } else { unknown.append(card) }
        }
        let newest = unknown.map { card in (card: card, added: card.sourceIDs.compactMap { added[$0] }.max() ?? .distantPast) }
            .sorted { $0.added > $1.added }.prefix(mostFetched)
        for entry in newest where !Task.isCancelled { await read(entry.card, SiteRecallState()) }
        return SlideReview.today(waiting, minutes: minutes, added: added)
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
                    grading: exchange.explainsSource ? MorningPickRule.explanationGrading(sourceCount: 1) : nil,
                    note: exchange.note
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
