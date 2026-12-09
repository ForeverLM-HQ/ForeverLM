// Reviewing a site as itself: figure schedules, the figures a page marks,
// and the pages Memory's Review lists (docs/animations-design.md).

import Testing
import Foundation
@testable import ForeverLM

struct SiteRecallTests {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }

    private func day(_ offset: Int, hour: Int = 10) -> Date {
        let start = Date(timeIntervalSince1970: 1_796_688_000) // 2026-12-08 00:00 UTC
        return start.addingTimeInterval(Double(offset) * 86_400 + Double(hour) * 3_600)
    }

    @Test("A figure never graded is due; Got it waits 3 days then 2.5 times longer, Partly a little longer, Missed comes back tomorrow")
    func scheduling() {
        let figure = SiteRecallFigure(page: "coral/index.html", id: "maskStrip", question: "Which positions are masked?")
        var state = SiteRecallState()
        #expect(state.isDue(figure, at: day(0), calendar: calendar))

        state = state.graded(figure, .got, at: day(0), calendar: calendar)
        #expect(state.entries[figure.key]?.intervalDays == 3)
        #expect(!state.isDue(figure, at: day(2, hour: 23), calendar: calendar))
        #expect(state.isDue(figure, at: day(3, hour: 0), calendar: calendar))
        #expect(state.nextDue(among: [figure], at: day(1), calendar: calendar) == calendar.startOfDay(for: day(3)))

        state = state.graded(figure, .got, at: day(3), calendar: calendar)
        #expect(state.entries[figure.key]?.intervalDays == 8)
        state = state.graded(figure, .partly, at: day(11), calendar: calendar)
        #expect(state.entries[figure.key]?.intervalDays == 10)
        state = state.graded(figure, .missed, at: day(21), calendar: calendar)
        let entry = state.entries[figure.key]
        #expect(entry?.intervalDays == 1)
        #expect(entry?.reviews == 4)
        #expect(entry?.lapses == 1)
        #expect(entry?.lastGrade == .missed)
        #expect(state.isDue(figure, at: day(22), calendar: calendar))

        #expect(SiteRecallState.nextInterval(after: nil, grade: .partly) == 1)
        #expect(SiteRecallState.nextInterval(after: 300, grade: .got) == 365)
    }

    @Test("The row round-trips with sorted keys, its absence is no grades, and an unreadable entry is left out")
    func storedRow() throws {
        let figure = SiteRecallFigure(page: "index.html", id: "hist", question: "")
        let state = SiteRecallState().graded(figure, .got, at: day(0), calendar: calendar)
        let text = try #require(state.storedValue)
        #expect(text.contains("\"index.html#hist\""))
        #expect(SiteRecallState(storedValue: text) == state)
        #expect(SiteRecallState().storedValue == nil)
        #expect(SiteRecallState(storedValue: nil).isEmpty)
        #expect(SiteRecallState(storedValue: "{\"index.html#x\": {\"grade\": \"maybe\"}}").isEmpty)
        #expect(SiteRecallState.key(artifactID: "a1") == "site.recall.a1")
        #expect(SiteRecallState.artifactID(fromKey: "site.recall.a1") == "a1")
        #expect(SiteRecallState.artifactID(fromKey: "site.recall.") == nil)
    }

    @Test("A page's figures are its elements with data-recall and a valid id, in page order, each once")
    func figuresOfAPage() {
        let html = """
        <figure id="hist" class="f" data-recall="What does the histogram look like after ln(1 + x)?">…</figure>
        <svg data-recall='Draw the &quot;mask&quot; strip' id='maskStrip'></svg>
        <div data-recall="" data-recall-id="embed"></div>
        <div data-recall="No id here"></div>
        <div id="bad id" data-recall="Invalid id"></div>
        <figure id="hist" data-recall="Twice"></figure>
        <p id="plain">Not a figure</p>
        """
        let figures = SiteRecallFigures.figures(inHTML: html, page: "coral/index.html")
        #expect(figures.map(\.id) == ["hist", "maskStrip", "embed"])
        #expect(figures[0].question == "What does the histogram look like after ln(1 + x)?")
        #expect(figures[1].question == "Draw the \"mask\" strip")
        #expect(figures[2].question == SiteRecallFigures.defaultQuestion)
        #expect(figures.allSatisfy { $0.page == "coral/index.html" })
    }

    @Test("The pages with figures due are read from the site folder, leaving out ForeverLM's own files and figures not yet due")
    func duePages() throws {
        let fm = FileManager.default
        let folder = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? fm.removeItem(at: folder) }
        try fm.createDirectory(at: folder.appendingPathComponent("coral"), withIntermediateDirectories: true)
        try fm.createDirectory(at: folder.appendingPathComponent("foreverlm"), withIntermediateDirectories: true)
        try Data("<p>Start</p>".utf8).write(to: folder.appendingPathComponent("index.html"))
        try Data("<div id=\"a\" data-recall=\"A?\"></div><div id=\"b\" data-recall=\"B?\"></div>".utf8)
            .write(to: folder.appendingPathComponent("coral/index.html"))
        try Data("<div id=\"c\" data-recall=\"C?\"></div>".utf8).write(to: folder.appendingPathComponent("foreverlm/cards.html"))

        let graded = SiteRecallState().graded(SiteRecallFigure(page: "coral/index.html", id: "a", question: ""), .got, at: day(0), calendar: calendar)
        let due = SiteRecallFigures.due(artifactID: "site-1", title: "Walkthroughs", siteDirectory: folder, state: graded, at: day(1), calendar: calendar)
        #expect(due == [SiteRecallDue(artifactID: "site-1", title: "Walkthroughs", page: "coral/index.html", figureIDs: ["b"], figureCount: 2)])
        #expect(MemoryPane.siteRecallDetail(due[0]) == "1 of 2 figures due · coral/index.html")

        let later = SiteRecallFigures.due(artifactID: "site-1", title: "Walkthroughs", siteDirectory: folder, state: graded, at: day(3), calendar: calendar)
        #expect(later.first?.figureIDs == ["a", "b"])
        #expect(MemoryPane.siteRecallDetail(later[0]) == "2 figures due · coral/index.html")
    }

    @Test("The recall address opens the page with the due figures named, and the bridge passes only valid grades")
    func recallAddress() throws {
        let url = try #require(SiteRecallFigures.recallURL(artifactID: "ABC-1", page: "coral/index.html", figureIDs: ["a", "b"]))
        #expect(url.absoluteString == "foreverlm-site://abc-1/coral/index.html?recall=a,b")
        #expect(LocalSiteServing.siteID(from: url) == "abc-1")
        #expect(LocalSiteServing.recallBridgeScript.contains("event.data.foreverlmRecall"))
        #expect(LocalSiteServing.recallBridgeScript.contains("window.webkit.messageHandlers.foreverlmRecall"))
        #expect(LocalSiteServing.recallBridgeScript.contains("['got', 'partly', 'missed']"))
    }
}
