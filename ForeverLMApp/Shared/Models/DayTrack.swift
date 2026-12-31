import Foundation

/// Whether the day is on track: the blocks the learner planned on the Mac's Calendar and the
/// sources they put on today, against what they say got done (product owner, 2026-12-31: "a more
/// proactive assistant that looks at the planning for the day and sees if we're on track or not";
/// "we make the planning, and it surfaces the things to do nicely for me").
///
/// ForeverLM sees what is read and discussed in it, and nothing of a call or a draft written
/// elsewhere, so it never decides that a block was done: when one ends it asks, once
/// (`DayCheckInNotifications`), and the answer is the learner's. Everything here is worked out from
/// the day's events, the answers and the clock; `DayModel` holds them.
enum DayTrack {
    enum Answer: String, Sendable {
        case done
        /// Not today: neither done nor waiting any more.
        case skipped
    }

    // MARK: What was planned

    /// The learner's own blocks: what `PlanTheDay.isPlanned` counts as a plan. A meeting with other
    /// people happens without being ticked, and a recurring event is the routine around the plan.
    static func blocks(_ events: [AppleCalendarEvent], on day: Date, calendar: Calendar = .current) -> [AppleCalendarEvent] {
        DayNow.timedEvents(events, on: day, calendar: calendar).filter { !$0.hasOtherPeople && $0.occurrenceDate == nil }
    }

    /// The block to ask about: the one that ended last and has no answer yet.
    static func toCheck(_ blocks: [AppleCalendarEvent], answers: [String: Answer], now: Date) -> AppleCalendarEvent? {
        blocks.filter { $0.end <= now && answers[$0.answerKey] == nil }.max { $0.end < $1.end }
    }

    /// How long after a block's end a banner still asks about it. Later than that it waits in the
    /// bell: a Mac opened in the evening does not ask about the whole day at once.
    static let askWithin: TimeInterval = 45 * 60

    // MARK: On track or not

    struct Standing: Equatable, Sendable {
        var done = 0
        var total = 0
        /// Blocks whose time is over and that nobody has answered for.
        var behind = 0

        /// "On track · 2 of 4 done", "1 block to catch up on · 2 of 4 done". Nil with nothing planned.
        var line: String? {
            guard total > 0 else { return nil }
            if done == total { return total == 1 ? "Done for today" : "All \(total) done" }
            let count = "\(done) of \(total) done"
            guard behind > 0 else { return "On track \u{00B7} \(count)" }
            return "\(behind == 1 ? "1 block" : "\(behind) blocks") to catch up on \u{00B7} \(count)"
        }
    }

    /// The day's standing. A skipped block leaves the count; a source has no hour, so it is never behind.
    static func standing(
        blocks: [AppleCalendarEvent],
        answers: [String: Answer],
        sourcesDone: Int,
        sourcesPlanned: Int,
        now: Date
    ) -> Standing {
        var standing = Standing(done: sourcesDone, total: sourcesPlanned)
        for block in blocks {
            switch answers[block.answerKey] {
            case .skipped: continue
            case .done: standing.done += 1
            case nil: if block.end <= now { standing.behind += 1 }
            }
            standing.total += 1
        }
        return standing
    }

    // MARK: Moving a block

    /// Where a block goes when it is moved: the first free stretch from `from` until `until` that
    /// holds it whole, on a quarter of an hour. Nil when none does.
    static func freeStart(
        for length: TimeInterval,
        from: Date,
        until: Date,
        among events: [AppleCalendarEvent],
        without moved: AppleCalendarEvent
    ) -> Date? {
        func quarter(_ date: Date) -> Date {
            let step: TimeInterval = 15 * 60
            return Date(timeIntervalSinceReferenceDate: (date.timeIntervalSinceReferenceDate / step).rounded(.up) * step)
        }
        var start = quarter(from)
        let busy = events.filter { $0.holdsTime && $0.occurrenceKey != moved.occurrenceKey }.sorted { $0.start < $1.start }
        for event in busy where event.end > start {
            if event.start.timeIntervalSince(start) >= length { break }
            start = quarter(event.end)
        }
        return until.timeIntervalSince(start) >= length ? start : nil
    }

    // MARK: The answers, kept for the day

    /// Kept as lines of text, the day first and then an answer and its block a line; another day's
    /// lines are no answers for this one.
    static func answers(in lines: [String], on day: String) -> [String: Answer] {
        guard lines.first == day else { return [:] }
        var answers: [String: Answer] = [:]
        for line in lines.dropFirst() {
            let parts = line.split(separator: "\t", maxSplits: 1).map(String.init)
            guard parts.count == 2, let answer = Answer(rawValue: parts[0]) else { continue }
            answers[parts[1]] = answer
        }
        return answers
    }

    static func lines(_ answers: [String: Answer], on day: String) -> [String] {
        [day] + answers.sorted { $0.key < $1.key }.map { "\($0.value.rawValue)\t\($0.key)" }
    }

    // MARK: Settings

    /// Settings › Learning › Day: ask when a planned block ends. This Mac's.
    static var asks: Bool { Preferences.value(Prefs.Planner.checkInAfterBlocks) }

    static func setAsks(_ asks: Bool) { Preferences.set(asks, for: Prefs.Planner.checkInAfterBlocks) }
}

extension AppleCalendarEvent {
    /// What an answer is kept under: the block at this hour, so that one moved to later is asked
    /// about again when it ends there.
    var answerKey: String { "\(occurrenceKey)@\(Int(start.timeIntervalSince1970))" }
}
