import Foundation

// A Board card's sessions (docs-site/board.md): the blocks on the Mac's
// Calendar whose notes link the card (`foreverlm://card/<id>`). The calendar
// is the record of the time; no table holds it. A past session is time spent
// on the card, a coming one is time planned for it, and either shows in the
// Day pane and the Plan place's weeks like any block.
extension StudioViewModel {

    /// How far back a card's spent time is counted on the board.
    nonisolated static let boardSessionLookbackDays = 180

    /// The timed events on the calendars ForeverLM shows, between two
    /// dates, that link a Board card.
    private func boardSessionEvents(from start: Date, to end: Date) async throws -> [AppleCalendarEvent] {
        let scope = screenRecordScope
        return try await AppleCalendarService.shared.shownEvents(from: start, to: end)
            .filter { $0.holdsTime && !$0.cardIDs.isEmpty && (scope?.allowsCalendarEvent($0) ?? true) }
    }

    /// Reads the time each card's past sessions add up to.
    func loadBoardCardMinutes(now: Date = Date()) async {
        guard AppleCalendarService.shared.isConnected,
              let start = Calendar.current.date(byAdding: .day, value: -Self.boardSessionLookbackDays, to: now) else {
            boardCardMinutes = [:]
            return
        }
        do {
            boardCardMinutes = Self.spentMinutes(try await boardSessionEvents(from: start, to: now), now: now)
        } catch {
            logger.error("Reading the Board's sessions failed: \(error.localizedDescription)")
        }
    }

    /// Minutes spent per card: each session's stretch up to now. Pure, so it can be tested.
    nonisolated static func spentMinutes(_ events: [AppleCalendarEvent], now: Date) -> [String: Int] {
        var sums: [String: Int] = [:]
        for event in events {
            let minutes = Int(min(event.end, now).timeIntervalSince(event.start) / 60)
            guard minutes > 0 else { continue }
            for id in event.cardIDs { sums[id, default: 0] += minutes }
        }
        return sums
    }

    /// One card's sessions, from when it was made to three months ahead.
    func boardCardSessions(_ task: NotebookTaskRecord, now: Date = Date()) async throws -> [AppleCalendarEvent] {
        let calendar = Calendar.current
        guard AppleCalendarService.shared.isConnected,
              let start = calendar.date(byAdding: .day, value: -1, to: min(task.createdAt, now)),
              let end = calendar.date(byAdding: .day, value: 90, to: now) else { return [] }
        return try await boardSessionEvents(from: start, to: end)
            .filter { $0.cardIDs.contains(task.id) }
            .sorted { $0.start < $1.start }
    }

    /// Puts a session for a card on the calendar. Its notes link the card,
    /// and, when the card names one of the quarter's objectives, that
    /// objective and the quarter's plan, which is how the Plan place counts
    /// it toward the quarter and the block lands on its group's calendar.
    func planBoardSession(_ task: NotebookTaskRecord, start: Date, minutes: Int) async throws -> AppleCalendarEvent {
        let objective = await boardCardObjective(task, at: start)
        let notes = Self.boardSessionNotes(task, objective: objective)
        let event = try await AppleCalendarService.shared.createEvent(CalendarEventDraft(
            title: task.title,
            start: start,
            end: start.addingTimeInterval(TimeInterval(minutes * 60)),
            notes: notes
        ))
        await loadBoardCardMinutes()
        return event
    }

    /// The quarter objective a card's title or notes name, with the quarter.
    private func boardCardObjective(_ task: NotebookTaskRecord, at date: Date) async -> (name: String, quarter: PlanQuarter)? {
        let quarter = PlanQuarter.containing(date)
        guard (try? await storage.loadArtifact(quarter.id)) != nil,
              let markdown = try? await storage.artifactMarkdown(quarter.id).markdown else { return nil }
        let names = PlanOutline.items(under: PlanQuarter.objectivesHeading, in: markdown).map(PlanQuarterWeeks.objectiveName)
        guard let index = PlanQuarterWeeks.objectiveIndex(notes: task.title + "\n" + task.notes, names: names) else { return nil }
        return (names[index], quarter)
    }

    /// A session's notes. Pure, so it can be tested.
    nonisolated static func boardSessionNotes(_ task: NotebookTaskRecord, objective: (name: String, quarter: PlanQuarter)?) -> String {
        let title = task.title.replacingOccurrences(of: "]", with: ")").replacingOccurrences(of: "[", with: "(")
        var lines = ["Board card: [\(title)](\(CalendarEventLinks.cardLink(task.id)))"]
        if let objective {
            lines.append("Serves \(objective.name), in [\(objective.quarter.title)](\(StudioEntityLink.doc(objective.quarter.id).markdownDestination))")
        }
        return lines.joined(separator: "\n")
    }

    /// Opens a card a link asked for: the Board, with the card's detail.
    func openBoardCard(_ id: String) {
        showSpace(.board)
        pendingBoardCardID = id
    }
}
