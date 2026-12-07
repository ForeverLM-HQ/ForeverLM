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
        await manager.startSession(topic: "Prof", mode: .assistant, fixedSessionID: Prof.sessionID, scriptedOpening: "Today's saved briefing.")
        #expect(manager.errorMessage == nil)
        #expect(manager.currentSessionID == Prof.sessionID)
        let record = try #require(try await storage.loadReviewSession(id: Prof.sessionID))
        #expect(record.modelProvider == nil)
        #expect(record.modelID == nil)
        let exchanges = try await storage.loadReviewSessionExchanges(sessionID: Prof.sessionID)
        #expect(exchanges.map(\.question) == ["Today's saved briefing."])
        let reopened = ReviewSessionManager(storage: storage)
        await reopened.startSession(topic: "Prof", mode: .assistant, fixedSessionID: Prof.sessionID, scriptedOpening: "Another opening must not replace it.")
        #expect(reopened.errorMessage == nil)
        #expect(reopened.chatMessages.contains { $0.content == "Today's saved briefing." })
        #expect(!reopened.chatMessages.contains { $0.content == "Another opening must not replace it." })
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
