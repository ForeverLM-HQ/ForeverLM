import Foundation

// move_card_to_slide: a kept memory card's history carried over to the slide of a story that asks its
// point now (`SlideReview`). It reads by default; what it returns then is the card's backup.

extension MCPDataStore {
    func moveCardToSlide(cardID rawCardID: String?, animation: String?, slide: String?, apply rawApply: Any?) async throws -> String {
        guard let cardID = Self.trimmedOrNil(rawCardID), let animation = Self.trimmedOrNil(animation), let slide = Self.trimmedOrNil(slide) else {
            throw MCPError.invalidInput("card_id, animation and slide are required.")
        }
        let apply = try Self.strictBoolArgument(rawApply, "apply") ?? false
        let artifact = try await storyCard(animation)
        let map = ConceptStoryMap(try ConceptStory.decoded(ConceptStoryEdit.data(try await storyFile(of: artifact))))
        guard let id = map.card(named: slide), let place = map[id] else {
            throw MCPError.invalidInput("No card of ‘\(artifact.title)’ answers to \(slide). Call get_card_story for the outline, which names every card's id.")
        }
        guard LocalSiteServing.isFigureID(id) else {
            throw MCPError.invalidInput("The slide \(id) can't keep a schedule: its id must be at most 64 letters, digits, - and _.")
        }

        let store = try knowledgeStore()
        let (item, attempts, face) = try keptCard(cardID: cardID, itemID: nil, store: store)
        let schedule = MemoryTutorScheduler.schedule(item: item, attempts: attempts)
        let iso = KnowledgeStore.iso8601Formatter
        var cardSchedule: [String: Any] = [
            "new": schedule.isNew, "reviews": schedule.repetitionCount, "lapses": schedule.lapseCount, "next_due_at": iso.string(from: schedule.dueAt),
        ]
        if let last = schedule.lastAttemptAt { cardSchedule["last_reviewed_at"] = iso.string(from: last) }
        var payload: [String: Any] = [
            "card_id": face.cardID,
            "item_id": item.id,
            "front": face.front,
            "back": face.back,
            "why": face.why,
            "source_ids": item.sources.map(\.sourceID),
            "card_schedule": cardSchedule,
            "answers": attempts.sorted { $0.attemptedAt < $1.attemptedAt }.map { attempt -> [String: Any] in
                var answer: [String: Any] = [
                    "id": attempt.id, "at": iso.string(from: attempt.attemptedAt), "type": attempt.attemptType.rawValue,
                    "asked": attempt.prompt, "answer": attempt.learnerAnswer, "graded": attempt.gradeState.rawValue,
                ]
                answer["feedback"] = attempt.feedback
                answer["score"] = attempt.score
                answer["rating"] = attempt.scheduleRating?.rawValue
                answer["session_id"] = attempt.sessionID
                answer["evidence"] = attempt.evidenceJSON
                return answer
            },
            "animation_id": artifact.id,
            "slide": id,
            "slide_title": place.card.title,
        ]

        let key = Prefs.Families.siteRecall.key(artifact.id)
        let entryKey = SiteRecallState.entryKey(page: SiteFilePath.entryFile, figureID: id)
        let movedKey = SiteRecallState.movedKey(cardID: face.cardID, slideKey: entryKey)
        let held = SiteRecallState(storedValue: Preferences.value(key))
        let isMoved = held.entries[movedKey] != nil
        if apply, !schedule.isNew, !isMoved {
            let grade = Self.slideGrade(of: attempts)
            let next = held
                .carrying(schedule, lastGrade: grade, to: entryKey)
                .carrying(schedule, lastGrade: grade, to: movedKey)
            Preferences.set(next.storedValue, for: key)
            await PreferenceStore.flushPendingWrites()
        }
        let now = SiteRecallState(storedValue: Preferences.value(key))
        if let entry = now.entries[entryKey] {
            payload["slide_schedule"] = [
                "next_due_at": iso.string(from: entry.due), "interval_days": entry.intervalDays, "reviews": entry.reviews,
                "lapses": entry.lapses, "last_reviewed_at": iso.string(from: entry.lastReviewed), "last_grade": entry.lastGrade.rawValue,
            ] as [String: Any]
        }
        payload["moved"] = now.entries[movedKey] != nil
        payload["message"] = if schedule.isNew {
            "The card was never reviewed, so there is nothing to carry over."
        } else if isMoved {
            "The card's history was on this slide already."
        } else if apply {
            now.entries[movedKey] != nil
                ? "The slide has the card's schedule. The card and its answers are as they were."
                : "The schedule could not be written. Nothing changed."
        } else {
            "Nothing was changed. Keep this as the backup, then pass apply true."
        }
        return try jsonString(payload)
    }

    /// How the last graded answer went, in a slide's words.
    static func slideGrade(of attempts: [MemoryAttempt]) -> SiteRecallGrade {
        let last = attempts.filter { $0.scheduleRating != nil }.max { $0.attemptedAt < $1.attemptedAt }
        return switch last?.scheduleRating {
        case .good, .easy: .got
        case .hard: .partly
        case .again, nil: .missed
        }
    }
}
