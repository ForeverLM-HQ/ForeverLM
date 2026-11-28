import Foundation

/// Review My Week (`WeekReview`): the week read off the store for the tutor.
extension StudioViewModel {
    /// Memory's Review My Week: a new library chat whose tutor has read the
    /// past week and asks first.
    func requestWeekReview() {
        closeNotebook(in: chatRequestOriginWindow ?? activeWindowState)
        reviewChatPanelMode = .chat
        isChatTabActive = true
        let targetWindowID = (chatRequestOriginWindow ?? activeWindowState).id
        Task { [weak self] in
            guard let self else { return }
            guard let request = await weekReviewRequest() else {
                showToast("Nothing read, heard, watched or discussed this past week to review yet.")
                return
            }
            pendingWeekReview = request
            reviewChatAutoStartRequestID = UUID()
            reviewChatTargetWindowID = targetWindowID
        }
    }

    /// The past `WeekReview.days` days, today included: the sources with the
    /// time on each and the passages marked, the chats with what the learner
    /// said in them, the Docs written, the cards answered, and the
    /// explanations earlier reviews judged. Nil when the week holds nothing.
    func weekReviewRequest(now: Date = Date()) async -> WeekReviewRequest? {
        let calendar = Calendar.current
        let today = DayPlan.dateString(for: now, calendar: calendar)
        guard let from = DayPlan.dateString(today, offsetBy: -(WeekReview.days - 1), calendar: calendar) else { return nil }
        let activities = ((try? await storage.loadDayPlans(from: from, to: today)) ?? []).flatMap(\.activities)
        let marks = await highlights(from: from, to: today)

        func span(_ activity: DayActivity) -> Int { max(0, activity.endMinute - activity.startMinute) }
        func eligible(_ id: String) -> Bool {
            guard !id.hasPrefix("external-reader:"), let article = articlesById[id] else { return false }
            return isSourceIncludedInKnowledge(article) && !TeachBack.isFrontOrBackMatter(article.title)
        }

        // Sources: time read, heard or watched, and the passages marked.
        var minutes: [String: Int] = [:]
        for activity in activities where [.reading, .listening, .watching].contains(activity.kind) {
            minutes[activity.targetID, default: 0] += span(activity)
        }
        let sourceIDs = Set(minutes.keys).union(marks.keys).filter(eligible)
        let sources = sourceIDs
            .map { id -> WeekReview.Source in
                WeekReview.Source(
                    sourceID: id,
                    title: articlesById[id].map(recentTeachBackTitle(for:)) ?? id,
                    minutes: minutes[id] ?? 0,
                    highlights: (marks[id] ?? []).map { (quote: $0.quote, note: $0.note) }
                )
            }
            .filter { $0.minutes >= WeekReview.sourceMinimumMinutes || !$0.highlights.isEmpty }
            .sorted { ($0.minutes + $0.highlights.count * TeachBack.recentMinutesPerHighlight, $0.sourceID)
                > ($1.minutes + $1.highlights.count * TeachBack.recentMinutesPerHighlight, $1.sourceID) }
        let listedSources = Array(sources.prefix(WeekReview.sourceLimit))

        // Chats, the most time first, with what the learner said in each.
        var chatMinutes: [String: Int] = [:]
        var chatTitle: [String: String] = [:]
        var chatDay: [String: String] = [:]
        for activity in activities where activity.kind == .chat {
            chatMinutes[activity.targetID, default: 0] += span(activity)
            chatTitle[activity.targetID] = activity.title
            if chatDay[activity.targetID] == nil { chatDay[activity.targetID] = activity.dayPlanID }
        }
        var chats: [WeekReview.Chat] = []
        var discussedSourceIDs: [String] = []
        for chatID in chatMinutes.keys.sorted(by: { (chatMinutes[$0] ?? 0, $0) > (chatMinutes[$1] ?? 0, $1) }) {
            // An earlier week review is the review, not the week.
            guard !WeekReview.isSessionID(chatID) else { continue }
            let exchanges = (try? await storage.loadReviewExchanges(sessionID: chatID)) ?? []
            let turns = exchanges.compactMap { exchange -> WeekReview.ChatTurn? in
                let learner = (exchange.userAnswer ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                guard !learner.isEmpty else { return nil }
                return WeekReview.ChatTurn(learner: learner, reply: exchange.evaluation ?? "")
            }
            guard !turns.isEmpty else { continue }
            chats.append(WeekReview.Chat(
                title: chatTitle[chatID] ?? "Chat",
                day: chatDay[chatID] ?? today,
                minutes: chatMinutes[chatID] ?? 0,
                turns: turns,
                isFeynman: TeachBack.isSessionID(chatID)
            ))
            discussedSourceIDs += ((try? await storage.chatDiscussedSourceIDs(sessionID: chatID)) ?? []).filter(eligible)
        }

        // Docs written, the most time first.
        var docMinutes: [String: Int] = [:]
        for activity in activities where activity.kind == .doc {
            docMinutes[activity.targetID, default: 0] += span(activity)
        }
        var docs: [WeekReview.Doc] = []
        for docID in docMinutes.keys.sorted(by: { (docMinutes[$0] ?? 0, $0) > (docMinutes[$1] ?? 0, $1) }).prefix(WeekReview.docLimit) {
            guard let snapshot = try? await artifactMarkdown(docID) else { continue }
            let body = snapshot.markdown.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !body.isEmpty else { continue }
            docs.append(WeekReview.Doc(title: snapshot.artifact.title, minutes: docMinutes[docID] ?? 0, markdown: body))
        }

        // Cards answered, and what earlier reviews asked and how it went.
        let weekStart = calendar.date(byAdding: .day, value: -(WeekReview.days - 1), to: calendar.startOfDay(for: now)) ?? now
        let historyStart = calendar.date(byAdding: .day, value: -WeekReview.historyDays, to: now) ?? now
        let cardAnswers = (try? await storage.cardAnswers(since: weekStart)) ?? []
        let explanations = ((try? await storage.judgedExplanations(since: historyStart)) ?? []).map { row in
            WeekReview.PastExplanation(
                at: row.at,
                sourceTitles: row.sourceIDs.compactMap { articlesById[$0].map(displayTitle(for:)) },
                question: row.question,
                answer: row.answer,
                score: row.score
            )
        }

        let week = WeekReview.Week(
            from: from,
            to: today,
            sources: listedSources,
            chats: chats,
            docs: docs,
            cardAnswers: cardAnswers,
            explanations: explanations
        )
        guard !week.isEmpty else { return nil }
        // The chat's sources: what was studied, then what the chats discussed,
        // so the tutor can open any of them and record explanations on them.
        var chatSourceIDs: [String] = []
        for id in listedSources.map(\.sourceID) + discussedSourceIDs where !chatSourceIDs.contains(id) {
            chatSourceIDs.append(id)
        }
        return WeekReviewRequest(
            sourceIDs: Array(chatSourceIDs.prefix(WeekReview.chatSourceLimit)),
            briefing: WeekReview.briefing(week, now: now, calendar: calendar)
        )
    }
}

struct WeekReviewRequest: Equatable {
    let sourceIDs: [String]
    /// The week as the tutor reads it (`WeekReview.briefing`).
    let briefing: String
}
