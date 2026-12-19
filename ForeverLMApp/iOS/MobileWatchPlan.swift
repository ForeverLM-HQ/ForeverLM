import Foundation

#if os(iOS)
extension MobileWatchBridge {
    func makePlan(now: Date) async throws -> WatchPlan {
        let store = MobileSpaceStore.shared
        let calendar = PlanQuarterWeeks.weekCalendar()
        guard let monday = calendar.dateInterval(of: .weekOfYear, for: now)?.start,
              let next = calendar.date(byAdding: .day, value: 7, to: monday) else {
            throw MobileSpaceError.refused("The plan's week could not be read.")
        }
        let quarter = PlanQuarter.containing(now, zone: calendar.timeZone)
        var weekQuarters: [PlanQuarter] = []
        for day in [monday, next] {
            guard let thursday = calendar.date(byAdding: .day, value: 3, to: day) else {
                throw MobileSpaceError.refused("The plan's quarter could not be read.")
            }
            weekQuarters.append(PlanQuarter.containing(thursday, zone: calendar.timeZone))
        }
        var bodies: [PlanQuarter: String] = [:]
        for period in Set([quarter] + weekQuarters) {
            do {
                bodies[period] = try await store.body(of: period.id).markdown
            } catch MobileSpaceError.notFound {
                // A quarter without a Page has not been planned yet.
                continue
            }
        }
        let vm = MobileAudioReviewViewModel.shared
        let sources = vm.allSources
        let notebooks = vm.notebooks
        let pages = store.pages
        // The quarter's goals, by deadline (`MobileSpaceStore.goals`).
        let goals = store.goals
            .filter { quarter.contains($0.deadline, zone: calendar.timeZone) }
            .sorted { $0.deadline < $1.deadline }
        let snapshot = bodies
        let periods = weekQuarters
        return try await Task.detached(priority: .utility) {
            var titles: [String: String] = [:]
            for source in sources { titles["source/" + source.id] = source.title }
            for notebook in notebooks { titles["notebook/" + notebook.id] = notebook.title }
            for page in pages { titles["doc/" + page.id] = page.title }
            let renderer = try WatchPlanText(titles: titles)
            let objectives = snapshot[quarter].map { PlanOutline.items(under: PlanQuarter.objectivesHeading, in: $0) } ?? []
            var weeks: [WatchPlanWeek] = []
            for (index, day) in [monday, next].enumerated() {
                let period = periods[index]
                let body = snapshot[period] ?? ""
                let names = PlanOutline.items(under: PlanQuarter.objectivesHeading, in: body).map(PlanQuarterWeeks.objectiveName)
                let items = PlanWeekDeliverables.deliverables(for: day, in: body, quarter: period, objectiveNames: names, calendar: calendar)
                weeks.append(WatchPlanWeek(monday: day, quarterID: period.id, label: index == 0 ? "This week" : "Next week",
                    heading: PlanWeekDeliverables.heading(for: day, calendar: calendar),
                    deliverables: items.map { WatchDeliverable(source: $0.source, text: renderer.plain($0.text), due: $0.due, isDone: $0.isDone) }))
            }
            if calendar.isDateInWeekend(now) { weeks.reverse() }
            return WatchPlan(quarterID: quarter.id, quarterTitle: quarter.title, exists: snapshot[quarter] != nil,
                             objectives: objectives.map { renderer.plain($0) },
                             goals: goals.map { WatchPlanGoal(id: $0.id, title: renderer.plain($0.title), deadline: $0.deadline, isDone: $0.isDone) },
                             weeks: weeks)
        }.value
    }
}
#endif

/// Use the card renderer for Markdown and math, then resolve bare app addresses
/// for a wrist that cannot open the linked source or Page.
struct WatchPlanText {
    let titles: [String: String]
    private let detector: NSDataDetector

    init(titles: [String: String]) throws {
        self.titles = titles
        detector = try NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue)
    }

    func plain(_ markdown: String) -> String {
        var text = markdown.cardPlainText()
        let matches = detector.matches(in: text, range: NSRange(text.startIndex..., in: text))
        for match in matches.reversed() {
            guard let url = match.url, url.scheme?.lowercased() == "foreverlm",
                  let kind = url.host?.lowercased(), let range = Range(match.range, in: text) else { continue }
            guard let id = url.pathComponents.dropFirst().first else {
                text.replaceSubrange(range, with: "Item unavailable")
                continue
            }
            let label: String
            switch kind {
            case "source": label = titles[kind + "/" + id] ?? "Source unavailable"
            case "doc": label = titles[kind + "/" + id] ?? "Page unavailable"
            case "notebook": label = titles[kind + "/" + id] ?? "Notebook unavailable"
            default: label = "Item unavailable"
            }
            text.replaceSubrange(range, with: label)
        }
        return text
    }
}
