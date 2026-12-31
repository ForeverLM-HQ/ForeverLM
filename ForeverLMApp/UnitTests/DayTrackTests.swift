import Foundation
import Testing
@testable import ForeverLM

#if os(macOS)

/// `DayTrack` and `ReviewPlace`: today's plan against what got done, where a block moves, and the
/// links that open a review in another app.
@Suite("Day track")
struct DayTrackTests {
    private let midnight = DayPlan.startOfDay("2026-09-22")!

    private func at(_ minute: Int) -> Date { midnight.addingTimeInterval(TimeInterval(minute * 60)) }

    private func event(_ start: Int, _ end: Int, _ title: String, others: Bool = false, recurring: Bool = false) -> AppleCalendarEvent {
        AppleCalendarEvent(
            calendarID: "CAL", eventIdentifier: title, occurrenceDate: recurring ? at(start) : nil,
            title: title, start: at(start), end: at(end), isAllDay: false, isDeclined: false,
            isFree: false, isCancelled: false, isBirthday: false, location: nil, url: nil,
            hasOtherPeople: others
        )
    }

    @Test("Only the learner's own blocks are asked about, the last to end first, and a skipped one leaves the count")
    func standing() {
        let read = event(540, 600, "Read"), write = event(600, 660, "Write"), draw = event(900, 960, "Draw")
        let blocks = DayTrack.blocks([read, write, draw, event(480, 510, "Call", others: true), event(720, 780, "Lunch", recurring: true)], on: midnight)
        #expect(blocks.map(\.title) == ["Read", "Write", "Draw"])
        #expect(DayTrack.toCheck(blocks, answers: [:], now: at(700))?.title == "Write")
        #expect(DayTrack.toCheck(blocks, answers: [write.answerKey: .done, read.answerKey: .skipped], now: at(700)) == nil)

        func line(_ answers: [String: DayTrack.Answer], done: Int = 0, planned: Int = 0) -> String? {
            DayTrack.standing(blocks: blocks, answers: answers, sourcesDone: done, sourcesPlanned: planned, now: at(700)).line
        }
        #expect(line([:]) == "2 blocks to catch up on \u{00B7} 0 of 3 done")
        #expect(line([read.answerKey: .done, write.answerKey: .skipped], done: 1, planned: 2) == "On track \u{00B7} 2 of 4 done")
        #expect(DayTrack.Standing().line == nil)
    }

    @Test("A block moves to the first free stretch that holds it whole, on a quarter of an hour")
    func freeStart() {
        let block = event(540, 600, "Read")
        let busy = [block, event(675, 720, "Call"), event(750, 780, "Lunch")]
        #expect(DayTrack.freeStart(for: 3600, from: at(608), until: at(1200), among: [block], without: block) == at(615))
        #expect(DayTrack.freeStart(for: 3600, from: at(620), until: at(1200), among: busy, without: block) == at(780))
        #expect(DayTrack.freeStart(for: 3600, from: at(620), until: at(800), among: busy, without: block) == nil)
    }

    @Test("Answers read back for their own day only")
    func answers() {
        let answers: [String: DayTrack.Answer] = ["a@1": .done, "b@2": .skipped]
        let lines = DayTrack.lines(answers, on: "2026-09-22")
        #expect(DayTrack.answers(in: lines, on: "2026-09-22") == answers)
        #expect(DayTrack.answers(in: lines, on: "2026-09-23").isEmpty)
    }

    @Test("The prompt survives the link whole, and ForeverLM has no link")
    func links() throws {
        let prompt = ReviewPlace.sourcesPrompt([.init(id: "src_1", title: "Heat & work: 50% of it + more?")])
        #expect(prompt.contains("src_1"))
        for place in [ReviewPlace.claude, .chatGPT] {
            for address in place.addresses(prompt: prompt) {
                let items = URLComponents(url: address, resolvingAgainstBaseURL: false)?.queryItems
                #expect(items?.first?.value == prompt)
            }
            #expect(place.addresses(prompt: prompt).last?.scheme == "https")
        }
        #expect(ReviewPlace.foreverlm.addresses(prompt: prompt).isEmpty)
    }
}

#endif
