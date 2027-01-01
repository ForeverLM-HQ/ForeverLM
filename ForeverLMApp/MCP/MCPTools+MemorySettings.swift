import Foundation

// MARK: - Settings › Background › Memory review over MCP
//
// Every setting the pane holds is readable and writable from a chat
// (product owner, 2026-09-11: "setting any of the settings needs to be possible
// via MCP as well"), through the exact entry points the pane's own controls
// call, so the UI and MCP cannot accept different values:
//
// - `get_memory_review_settings` is Settings › Background › Memory review as JSON: the daily
//   budget, the day's new cards, background card drafting and its corner
//   card, review questions written ahead of time, the "Have today's review
//   ready" switch, this Mac's hour, and what this Mac last did about each.
// - `set_memory_review_settings` writes any of the seven.

extension MCPDataStore {

    private static let receiptFormatter = KnowledgeStore.iso8601Formatter

    @MainActor
    static func memoryReviewSettingsPayload() -> [String: Any] {
        let preparation = MemoryReviewPreparationRunner.shared
        let newCards = MemoryCardSettings.newCardsPerDay()
        var payload: [String: Any] = [
            "budget_minutes": MemoryReviewBudget.minutes,
            "new_cards_per_day": newCards,
            "auto_draft_cards": MemoryCardSettings.autoDraftsCards(),
            "draft_nudges": MemoryCardSettings.showsDraftNudges(),
            "morning_explanation": MemoryCardSettings.startsMorningWithExplanation(),
            "quiz_style": QuizStyle.current,
            "explainer_taste": ExplainerTaste.current,
            "prof_nightly": Preferences.value(Prefs.Memory.profNightly),
            "prof_drafts_cards": Preferences.value(Prefs.Memory.profDraftsCards),
            "prepare_daily": DailyReviewPreparation.isEnabled,
            "ready_by_hour": DailyReviewPreparation.hour,
            "scope": [
                "budget_minutes": "your account",
                "new_cards_per_day": "your account",
                "auto_draft_cards": "your account",
                "draft_nudges": "your account",
                "morning_explanation": "your account",
                "quiz_style": "your account",
                "explainer_taste": "your account",
                "prof_nightly": "your account",
                "prof_drafts_cards": "your account",
                "prepare_daily": "your account",
                "ready_by_hour": "this Mac",
            ],
            "automatic_drafting": automaticDraftingPayload(newCardsPerDay: newCards),
            "next_preparation_at": preparation.nextInstant.map(receiptFormatter.string(from:)) ?? NSNull(),
        ]
        if let attempt = preparation.lastAttempt {
            payload["last_preparation"] = [
                "day": attempt.day,
                "at": receiptFormatter.string(from: attempt.at),
                "succeeded": attempt.succeeded,
                "message": attempt.message ?? NSNull(),
                "kind": attempt.kind.rawValue,
                "cards": attempt.cardsLine ?? NSNull(),
                "session_id": attempt.sessionID ?? NSNull(),
            ] as [String: Any]
        } else {
            payload["last_preparation"] = NSNull()
        }
        return payload
    }

    /// What background drafting does with the settings, and what this Mac's
    /// last run did: the sources a day, the last run's cards and what it
    /// left waiting, and the sources that failed today (retried tomorrow).
    @MainActor
    static func automaticDraftingPayload(newCardsPerDay: Int, now: Date = Date()) -> [String: Any] {
        var payload: [String: Any] = [
            "sources_a_day": AutomaticCardDrafting.dailySourceLimit(newCardsPerDay: newCardsPerDay),
            "failed": AutomaticCardDraftingFailures.recent(now: now).map { failure in
                [
                    "source_id": failure.sourceID,
                    "title": failure.title,
                    "at": receiptFormatter.string(from: failure.failedAt),
                    "message": failure.message,
                ] as [String: Any]
            },
        ]
        if let run = AutomaticCardDraftingRun.last() {
            payload["last_run"] = [
                "at": receiptFormatter.string(from: run.at),
                "drafted_cards": run.draftedCards,
                "drafted_sources": run.draftedSources,
                "waiting": run.waiting(asOf: now),
            ] as [String: Any]
        } else {
            payload["last_run"] = NSNull()
        }
        return payload
    }

    func getMemoryReviewSettings() async throws -> String {
        try jsonString(await Self.memoryReviewSettingsPayload())
    }

    func setMemoryReviewSettings(
        budgetMinutes: Int?,
        prepareDaily: Bool?,
        readyByHour: Int?,
        newCardsPerDay: Int? = nil,
        autoDraftCards: Bool? = nil,
        draftNudges: Bool? = nil,
        morningExplanation: Bool? = nil,
        quizStyle: String? = nil,
        explainerTaste: String? = nil,
        profNightly: Bool? = nil,
        profDraftsCards: Bool? = nil
    ) async throws -> String {
        let given: [Any?] = [
            budgetMinutes, prepareDaily, readyByHour, newCardsPerDay, autoDraftCards, draftNudges, morningExplanation, quizStyle,
            explainerTaste, profNightly, profDraftsCards,
        ]
        guard given.contains(where: { $0 != nil }) else {
            throw MCPError.invalidInput("Pass budget_minutes, new_cards_per_day, auto_draft_cards, draft_nudges, morning_explanation, quiz_style, explainer_taste, prof_nightly, prof_drafts_cards, prepare_daily, ready_by_hour, or several; nothing to change.")
        }
        if let quizStyle, quizStyle.trimmingCharacters(in: .whitespacesAndNewlines).count > QuizStyle.maximumLength {
            throw MCPError.invalidInput("quiz_style must be at most \(QuizStyle.maximumLength) characters.")
        }
        if let explainerTaste, explainerTaste.trimmingCharacters(in: .whitespacesAndNewlines).count > ExplainerTaste.maximumLength {
            throw MCPError.invalidInput("explainer_taste must be at most \(ExplainerTaste.maximumLength) characters.")
        }
        if let budgetMinutes, MemoryReviewBudget.clamp(budgetMinutes) != budgetMinutes {
            throw MCPError.invalidInput("budget_minutes must be between \(MemoryReviewBudget.minimumMinutes) and \(MemoryReviewBudget.maximumMinutes).")
        }
        if let newCardsPerDay, !MemoryCardQueue.newPerDayRange.contains(newCardsPerDay) {
            throw MCPError.invalidInput("new_cards_per_day must be between \(MemoryCardQueue.newPerDayRange.lowerBound) and \(MemoryCardQueue.newPerDayRange.upperBound).")
        }
        if let readyByHour, !(0...23).contains(readyByHour) {
            throw MCPError.invalidInput("ready_by_hour must be an hour from 0 to 23.")
        }

        let changed: [String] = await MainActor.run {
            var changed: [String] = []
            if let budgetMinutes, budgetMinutes != MemoryReviewBudget.minutes {
                MemoryReviewBudget.setMinutes(budgetMinutes)
                changed.append("budget_minutes")
            }
            if let newCardsPerDay, newCardsPerDay != MemoryCardSettings.newCardsPerDay() {
                MemoryCardSettings.setNewCardsPerDay(newCardsPerDay)
                // Today's new cards change at once in the rail and Memory.
                Task { await AppModelBridge.studio?.refreshMemoryCardCounts() }
                changed.append("new_cards_per_day")
            }
            if let autoDraftCards, autoDraftCards != MemoryCardSettings.autoDraftsCards() {
                MemoryCardSettings.setAutoDraftsCards(autoDraftCards)
                Task(priority: .utility) { await AppModelBridge.studio?.refreshCardsToCheckBanner() }
                changed.append("auto_draft_cards")
            }
            if let draftNudges, draftNudges != MemoryCardSettings.showsDraftNudges() {
                MemoryCardSettings.setShowsDraftNudges(draftNudges)
                Task(priority: .utility) { await AppModelBridge.studio?.refreshCardsToCheckBanner() }
                changed.append("draft_nudges")
            }
            if let morningExplanation, morningExplanation != MemoryCardSettings.startsMorningWithExplanation() {
                MemoryCardSettings.setStartsMorningWithExplanation(morningExplanation)
                Task { await MemoryReviewPreparationRunner.shared.refreshReminder() }
                changed.append("morning_explanation")
            }
            if let quizStyle, quizStyle.trimmingCharacters(in: .whitespacesAndNewlines) != QuizStyle.current {
                QuizStyle.set(quizStyle)
                changed.append("quiz_style")
            }
            if let explainerTaste {
                if explainerTaste.trimmingCharacters(in: .whitespacesAndNewlines) != ExplainerTaste.current {
                    ExplainerTaste.set(explainerTaste)
                    changed.append("explainer_taste")
                }
                // Read and weighed, even when the taste stays as it was.
                ExplainerFeedbackLedger.markFolded()
            }
            if let profNightly, profNightly != Preferences.value(Prefs.Memory.profNightly) {
                Preferences.set(profNightly, for: Prefs.Memory.profNightly)
                changed.append("prof_nightly")
            }
            if let profDraftsCards, profDraftsCards != Preferences.value(Prefs.Memory.profDraftsCards) {
                Preferences.set(profDraftsCards, for: Prefs.Memory.profDraftsCards)
                changed.append("prof_drafts_cards")
            }
            if let prepareDaily, prepareDaily != DailyReviewPreparation.isEnabled {
                // The switch's side effects, exactly as the pane's toggle has
                // them: the offer is answered, the reminder follows the switch,
                // and the runner re-reads its clock.
                DailyReviewPreparation.setEnabled(prepareDaily)
                DailyReviewPreparation.markOfferDecided()
                if prepareDaily {
                    Task {
                        _ = await CohortReviewNotifications.requestAuthorization()
                        // Scheduled only while the next morning holds a card.
                        await MemoryReviewPreparationRunner.shared.refreshReminder()
                    }
                } else {
                    CohortReviewNotifications.cancel()
                }
                changed.append("prepare_daily")
            }
            if let readyByHour, readyByHour != DailyReviewPreparation.hour {
                DailyReviewPreparation.hour = readyByHour
                Task { await MemoryReviewPreparationRunner.shared.refreshReminder() }
                changed.append("ready_by_hour")
            }
            if !changed.isEmpty {
                MemoryReviewPreparationRunner.shared.scheduleRefresh()
            }
            return changed
        }
        await PreferenceStore.flushPendingWrites()

        var payload = await Self.memoryReviewSettingsPayload()
        payload["changed"] = changed
        return try jsonString(payload)
    }
}

// MARK: - Prof's morning over MCP
//
// `get_prof_morning` hands an outside assistant (Codex, Claude, ChatGPT)
// everything ForeverLM's own Prof starts the morning with, so the learner can
// run it there on that client's credits instead of ForeverLM's AI (product
// owner, 2026-12-06): Prof's instructions, method and the learner's saved
// style, today's briefing worked out by query, the week's sources still
// without cards, and which of the app's own night spends are on. It reads
// only; the cards, the plan and the review go through the tools it names.

extension MCPDataStore {

    func getProfMorning() async throws -> String {
        let studio = try await MainActor.run { try AppModelBridge.requireStudio() }
        let now = Date()
        let briefing = await studio.profBriefing(now: now)
        let candidates = (try? await studio.profDraftCandidates(now: now, skippingFailed: false)) ?? []
        return try jsonString(await Self.profMorningPayload(briefing: briefing, candidates: candidates))
    }

    @MainActor
    static func profMorningPayload(briefing: Prof.Briefing, candidates: [StudioViewModel.ProfDraftCandidate]) -> [String: Any] {
        let draftNow: [[String: Any]] = candidates.prefix(Prof.nightlyDraftSources).map { candidate in
            var entry: [String: Any] = [
                "source_id": candidate.row.id,
                "title": candidate.row.title,
                "source_type": candidate.row.sourceType.rawValue,
                "added_at": receiptFormatter.string(from: candidate.row.dateAdded),
            ]
            if let goal = candidate.goal { entry["goal"] = goal }
            return entry
        }
        return [
            "instructions": Prof.outsideInstructions,
            "briefing": Prof.message(briefing),
            "briefing_for_you": Prof.modelBriefing(briefing),
            "draft_now": draftNow,
            "quiz_style": QuizStyle.current,
            "cards_due_today": briefing.cardsToday,
            "cards_to_check": briefing.toCheck,
            "in_app_spend": [
                "prof_drafts_cards": Preferences.value(Prefs.Memory.profDraftsCards),
                "prof_nightly": Preferences.value(Prefs.Memory.profNightly),
                "note": "Each spends the learner's ForeverLM AI credit at 3:00, within the daily background limit: prof_drafts_cards drafts the night's cards, prof_nightly writes Prof's note. Turn either off with set_memory_review_settings to leave that work to this client.",
            ] as [String: Any],
        ]
    }
}

// MARK: - The daily visual explainers over MCP
//
// `get_explainer_digest` hands an assistant outside the app (a scheduled
// Codex task on the learner's ChatGPT plan, product owner 2026-12-17) what
// came in since yesterday, the explainers already made, the learner's taste
// and their feedback; `rate_explainer` records what the learner says about
// one. The explainers themselves are slides, saved with `save_slides`.

extension MCPDataStore {

    func getExplainerDigest(days rawDays: Int?, includeMeetings: Bool) async throws -> String {
        let days = rawDays ?? ExplainerDigest.defaultDays
        guard (0...ExplainerDigest.maximumDays).contains(days) else {
            throw MCPError.invalidInput("days must be from 0 to \(ExplainerDigest.maximumDays).")
        }
        let studio = try await MainActor.run { try AppModelBridge.requireStudio() }
        return try jsonString(await Self.explainerDigestPayload(studio: studio, now: Date(), days: days, includeMeetings: includeMeetings))
    }

    @MainActor
    static func explainerDigestPayload(studio: StudioViewModel, now: Date, days: Int, includeMeetings: Bool) -> [String: Any] {
        let sources = studio.explainerDigestSources(now: now, days: days, includeMeetings: includeMeetings)
        let feedback = ExplainerFeedbackLedger.entries
        let explainers = studio.explainers(about: Set(sources.map(\.id)))
        var toMake = 0
        let sourceEntries: [[String: Any]] = sources.map { source in
            let made = explainers.filter { $0.record.sourceIDs.contains(source.id) }
            if made.isEmpty { toMake += 1 }
            return [
                "source_id": source.id,
                "title": studio.displayTitle(for: source),
                "source_type": source.sourceType.rawValue,
                "added_at": receiptFormatter.string(from: source.dateAdded),
                "open_url": "https://foreverlm.com/open/source/" + StudioEntityLink.encode(source.id),
                "explainers": made.map { explainer -> [String: Any] in
                    let record = explainer.record
                    var entry: [String: Any] = [
                        "title": record.title,
                        "created_at": receiptFormatter.string(from: record.createdAt),
                        "open_url": StudioEntityLink.webAddress(kind: "site", id: record.id),
                        "rating": ExplainerFeedbackLedger.rating(of: record.id, in: feedback)?.rawValue ?? NSNull(),
                    ]
                    entry[record.isAnimation ? "animation_id" : "slide_id"] = record.id
                    if let deckID = explainer.deckID { entry["deck_id"] = deckID }
                    return entry
                },
                "needs_explainer": made.isEmpty,
            ]
        }
        let feedbackEntries: [[String: Any]] = feedback.prefix(ExplainerDigest.feedbackShown).map { entry in
            [
                "animation_id": entry.animationID,
                "title": entry.title,
                "sources": entry.sourceIDs.compactMap { id in studio.articlesById[id].map(studio.displayTitle(for:)) },
                "rating": entry.rating?.rawValue ?? NSNull(),
                "note": entry.note ?? NSNull(),
                "change": entry.change ?? NSNull(),
                "at": receiptFormatter.string(from: entry.at),
                "folded": entry.isFolded,
            ]
        }
        let requests = conceptRequestEntries(studio: studio)
        return [
            "instructions": ExplainerDigest.instructions,
            "change_requests": requests,
            "waiting_requests": requests.count,
            "taste": ExplainerTaste.current,
            "window": [
                "since": receiptFormatter.string(from: ExplainerDigest.windowStart(now: now, days: days)),
                "days": days,
                "include_meetings": includeMeetings,
            ] as [String: Any],
            "sources": sourceEntries,
            "to_make": toMake,
            "feedback": feedbackEntries,
            "unfolded_feedback": feedback.filter { !$0.isFolded }.count,
            "liked": feedback.reduce(into: Set<String>()) { ids, entry in
                if ExplainerFeedbackLedger.rating(of: entry.animationID, in: feedback) == .up { ids.insert(entry.animationID) }
            }.count,
            "disliked": feedback.reduce(into: Set<String>()) { ids, entry in
                if ExplainerFeedbackLedger.rating(of: entry.animationID, in: feedback) == .down { ids.insert(entry.animationID) }
            }.count,
        ]
    }

    func rateExplainer(animation rawHandle: String, rating rawRating: String?, note: String?, change: String?) async throws -> String {
        guard let handle = Self.trimmedOrNil(rawHandle) else {
            throw MCPError.invalidInput("Pass animation: the slide's id from list_slides, get_slide_deck or get_explainer_digest.")
        }
        let rating: ExplainerFeedback.Rating?
        switch rawRating?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case nil, "": rating = nil
        case "up": rating = .up
        case "down": rating = .down
        case "clear", "cleared", "none": rating = .cleared
        case let other?: throw MCPError.invalidInput("rating is up, down or clear, not \(other).")
        }
        let words = [note, change].compactMap(Self.trimmedOrNil)
        guard rating != nil || !words.isEmpty else {
            throw MCPError.invalidInput("Pass rating (up, down or clear), note or change: nothing to record.")
        }
        guard let artifact = try await existingSiteArtifact(handle: handle), artifact.isAnimation || artifact.kind == .slide else {
            throw MCPError.invalidInput("No slide of yours is named \(handle). Pass its id from list_slides, get_slide_deck or get_explainer_digest.")
        }
        let standing: ExplainerFeedback.Rating? = await MainActor.run {
            ExplainerFeedbackLedger.record(ExplainerFeedback(
                animationID: artifact.id,
                title: artifact.title,
                sourceIDs: artifact.sourceIDs,
                rating: rating,
                note: note,
                change: change,
                at: Date()
            ))
            return ExplainerFeedbackLedger.rating(of: artifact.id)
        }
        await PreferenceStore.flushPendingWrites()
        return try jsonString([
            "recorded": true,
            "animation_id": artifact.id,
            "title": artifact.title,
            "rating": standing?.rawValue ?? NSNull(),
            "message": "Recorded. The next get_explainer_digest hands it over with the rest of the feedback, to be folded into explainer_taste.",
        ] as [String: Any])
    }

    /// The changes the learner asked for that still wait
    /// (`ConceptChangeRequest`), the oldest first, each with their words and
    /// the cards it is about as an assistant needs them: the card's id, its
    /// name, its link and the sources it explains. A request written on one
    /// source's cards also carries that source and its cards in the order
    /// they are listed now.
    @MainActor
    static func conceptRequestEntries(studio: StudioViewModel) -> [[String: Any]] {
        let store = ConceptRequestStore.shared
        store.reload()
        let waiting = ConceptChangeRequest.queue(store.requests)
        guard !waiting.isEmpty else { return [] }
        var cards: [String: ArtifactRecord] = [:]
        for artifact in studio.artifacts where artifact.isAnimation && artifact.teamID == nil {
            cards[artifact.id.lowercased()] = artifact
        }
        func entry(_ card: ArtifactRecord) -> [String: Any] {
            [
                "animation_id": card.id,
                "title": card.title,
                "open_url": ConceptCardLink.address(card.id),
                "sources": card.sourceIDs.map { id -> [String: Any] in
                    ["source_id": id, "title": studio.conceptSourceTitle(id) ?? NSNull()]
                },
            ]
        }
        let refs = ConceptReview.refs(in: studio.artifacts)
        let chosen = ConceptOrderStore.stored()
        return waiting.map { request -> [String: Any] in
            var row: [String: Any] = [
                "request_id": request.id,
                "text": request.text,
                "asked_at": receiptFormatter.string(from: request.at),
                "cards": request.cardIDs.compactMap { cards[$0.lowercased()].map(entry) },
            ]
            let missing = request.cardIDs.filter { cards[$0.lowercased()] == nil }
            if !missing.isEmpty { row["missing_cards"] = missing }
            if let sourceID = request.sourceID {
                row["source"] = [
                    "source_id": sourceID,
                    "title": studio.conceptSourceTitle(sourceID) ?? NSNull(),
                    "cards_in_order": ConceptOrder.sequence(about: sourceID, in: refs, chosen: chosen).map { ref -> [String: Any] in
                        ["animation_id": ref.id, "title": ref.title]
                    },
                ] as [String: Any]
            }
            return row
        }
    }

    /// `finish_concept_request`: a request the learner left is done, with
    /// what was done in a sentence. The learner reads it where they wrote
    /// the request.
    func finishConceptRequest(request rawID: String, outcome rawOutcome: String?) async throws -> String {
        guard let id = Self.trimmedOrNil(rawID) else {
            throw MCPError.invalidInput("Pass request: the request_id from get_explainer_digest's change_requests.")
        }
        guard let outcome = Self.trimmedOrNil(rawOutcome) else {
            throw MCPError.invalidInput("Pass outcome: one or two sentences on what you changed, which the learner reads beside their request.")
        }
        let result: (finished: ConceptChangeRequest?, wasWaiting: Bool, waiting: Int) = await MainActor.run {
            let store = ConceptRequestStore.shared
            store.reload()
            let wasWaiting = store.requests.first { $0.id == id }?.isPending ?? false
            let finished = store.finish(id, outcome: outcome)
            return (finished, wasWaiting, store.waiting.count)
        }
        guard let finished = result.finished else {
            throw MCPError.invalidInput("No request of the learner's is named \(id). get_explainer_digest lists the ones that wait under change_requests.")
        }
        await PreferenceStore.flushPendingWrites()
        return try jsonString([
            "finished": true,
            "request_id": finished.id,
            "text": finished.text,
            "outcome": finished.outcome ?? NSNull(),
            "already_finished": !result.wasWaiting,
            "waiting_requests": result.waiting,
        ] as [String: Any])
    }

    /// A change the learner asked for, made through save_animation: kept as
    /// feedback on the explainer, so the next ones start with it.
    func recordExplainerChange(_ change: String?, on artifact: ArtifactRecord) async {
        guard artifact.isAnimation, let change = Self.trimmedOrNil(change) else { return }
        await MainActor.run {
            ExplainerFeedbackLedger.record(ExplainerFeedback(
                animationID: artifact.id,
                title: artifact.title,
                sourceIDs: artifact.sourceIDs,
                rating: nil,
                note: nil,
                change: change,
                at: Date()
            ))
        }
        await PreferenceStore.flushPendingWrites()
    }
}
