import Foundation
import Testing
import WebKit
@testable import ForeverLM

@Suite("Linked Prof briefings")
struct ProfBriefingTests {
    @Test("A scripted briefing opens and reopens without a key or invented model metadata")
    @MainActor
    func keylessScriptedOpening() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("ProfBriefingTests-" + UUID().uuidString)
        let storage = StorageService(storeRoot: root)
        let manager = ReviewSessionManager(storage: storage)
        let page = Prof.sessionID(for: Date())
        await manager.startSession(topic: "Prof", mode: .assistant, fixedSessionID: page, scriptedOpening: "Today's saved briefing.")
        #expect(manager.errorMessage == nil)
        #expect(manager.currentSessionID == page)
        let record = try #require(try await storage.loadReviewSession(id: page))
        #expect(record.modelProvider == nil)
        #expect(record.modelID == nil)
        let exchanges = try await storage.loadReviewSessionExchanges(sessionID: page)
        #expect(exchanges.map(\.question) == ["Today's saved briefing."])
        let reopened = ReviewSessionManager(storage: storage)
        await reopened.startSession(topic: "Prof", mode: .assistant, fixedSessionID: page, scriptedOpening: "Another opening must not replace it.")
        #expect(reopened.errorMessage == nil)
        #expect(reopened.chatMessages.contains { $0.content == "Today's saved briefing." })
        #expect(!reopened.chatMessages.contains { $0.content == "Another opening must not replace it." })
    }

    @Test("Each calendar day is its own Prof page, kept out of the chats")
    func dayPages() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "America/Los_Angeles"))
        let morning = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 9, hour: 8)))
        let night = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 9, hour: 23, minute: 59)))
        let page = ProfThread.sessionID(for: morning, calendar: calendar)
        #expect(page == "foreverlm-prof-2026-12-09")
        #expect(ProfThread.sessionID(for: night, calendar: calendar) == page)
        #expect(ProfThread.day(ofSessionID: page, calendar: calendar) == calendar.startOfDay(for: morning))
        #expect(ProfThread.isSessionID(page) && ProfThread.isDayPage(page))
        #expect(ProfThread.isSessionID(ProfThread.undividedSessionID) && !ProfThread.isDayPage(ProfThread.undividedSessionID))
        #expect(!ProfThread.isSessionID("some-chat") && !ProfThread.isSessionID(nil))
        #expect(ProfThread.dayTitle(morning, now: night, calendar: calendar) == "Today")
        let pages = ["foreverlm-prof-2026-12-06", "foreverlm-prof-2026-12-08", "some-chat", "foreverlm-prof-2026-12-09"]
        let around = ProfThread.neighbours(of: "foreverlm-prof-2026-12-08", in: pages)
        #expect(around.earlier == "foreverlm-prof-2026-12-06")
        #expect(around.later == "foreverlm-prof-2026-12-09")
        #expect(ProfThread.neighbours(of: page, in: pages).later == nil)
    }

    @Test("The undivided thread's posts are dated by their headings")
    func headingDays() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "America/Los_Angeles"))
        let now = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 9, hour: 9)))
        let monday = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 7)))
        #expect(Prof.headingDay(of: "**Monday 7 December**\n\nNew in your library", now: now, calendar: calendar) == monday)
        #expect(Prof.headingDay(of: "[**Monday 7 December**](foreverlm://prof-briefing/1)\n\nToday", now: now, calendar: calendar) == monday)
        #expect(Prof.headingDay(of: "**Overnight: Monday 7 December**\n\n- Could", now: now, calendar: calendar) == monday)
        #expect(Prof.headingDay(of: "Plain reply with no heading", now: now, calendar: calendar) == nil)
    }

    @Test("Paper links preserve identity even with matching or Markdown titles")
    func paperIdentity() {
        var briefing = Prof.Briefing(day: Date(timeIntervalSince1970: 1_800_000_000))
        briefing.added = [
            .init(id: "paper-a", title: "A [cell] study", note: "added today"),
            .init(id: "paper-b", title: "A [cell] study", note: "added today")
        ]
        let text = Prof.message(briefing)
        #expect(text.contains("[A \\[cell\\] study](foreverlm://source/paper-a)"))
        #expect(text.contains("foreverlm://source/paper-b"))
        #expect(text.contains("foreverlm://prof-action/explain/paper-a"))
        #expect(Prof.hasBriefing(for: briefing.day, inAssistantMessages: [text]))
        #expect(Prof.hasInteractiveBriefing(for: briefing.day, inAssistantMessages: [text]))
        #expect(!Prof.hasInteractiveBriefing(for: briefing.day.addingTimeInterval(86_400), inAssistantMessages: [text]))
        #expect(!Prof.hasInteractiveBriefing(for: briefing.day, inAssistantMessages: [Prof.heading(for: briefing.day)]))
    }

    @Test("Source actions round-trip punctuation without changing the saved ID")
    func actionIdentity() throws {
        for id in ["paper-a", "a/b?c#d%", "cell space", "細胞"] {
            let action = ProfBriefingAction.explain(id)
            let url = try #require(URL(string: "foreverlm://prof-action/" + action.token))
            #expect(ProfBriefingAction(url: url) == action)
        }
        for bad in ["https://example.org/prof-action/begin", "foreverlm://prof-action/unknown", "foreverlm://prof-action/review?send=true"] {
            #expect(ProfBriefingAction(url: URL(string: bad)!) == nil)
        }
    }
    @MainActor
    private final class ActionRecorder: NSObject, WKScriptMessageHandler {
        var prompts: [String] = []
        func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
            if let body = message.body as? [String: Any], let prompt = body["prompt"] as? String { prompts.append(prompt) }
        }
    }

    @Test("Briefing widgets collapse long lists, keep paper links and only prepare an action after a click")
    @MainActor
    func widgets() async throws {
        let webView = try await ChatRobustnessTests.loadedRenderer()
        let recorder = ActionRecorder()
        webView.configuration.userContentController.add(recorder, name: "profAction")
        defer { webView.configuration.userContentController.removeScriptMessageHandler(forName: "profAction") }
        var briefing = Prof.Briefing(day: Date())
        briefing.explain = (1...5).map { .init(id: "paper-\($0)", title: "Cell study \($0)", note: "worth revisiting") }
        briefing.cardsToday = 4
        briefing.toCheck = 2
        let encoded = try #require(String(data: JSONEncoder().encode(Prof.message(briefing)), encoding: .utf8))
        _ = try await webView.evaluateJavaScript("window.setMarkdown(\(encoded));")
        #expect(recorder.prompts.isEmpty)
        let sections = try await webView.evaluateJavaScript("document.querySelectorAll('.prof-section').length") as? Int
        #expect(sections == 2)
        let rest = try await webView.evaluateJavaScript("document.querySelectorAll('.prof-section details li').length") as? Int
        #expect(rest == 2)
        let links = try await webView.evaluateJavaScript("Array.from(document.querySelectorAll('a[href^=\"foreverlm://source/\"]')).map(a => a.getAttribute('href'))") as? [String]
        #expect(Set(links ?? []) == Set((1...5).map { "foreverlm://source/paper-\($0)" }))
        _ = try await webView.evaluateJavaScript("document.querySelector('.prof-action').click();")
        for _ in 0..<20 where recorder.prompts.isEmpty { try await Task.sleep(for: .milliseconds(10)) }
        #expect(recorder.prompts == [ProfBriefingAction.explain("paper-1").prompt])
        let visible = try await webView.evaluateJavaScript("document.body.innerText") as? String
        #expect(visible?.contains("foreverlm://") == false)
    }

}
