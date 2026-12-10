import Foundation
import Testing
@testable import ForeverLM

/// Explain This Later (`ExplainLaterCoordinator`, `VisualExplainerWriting`):
/// the pieces that decide what the learner gets back without a model call.
struct ExplainLaterTests {

    @Test func theRecallKitIsAddedOnceInItsThreePlaces() {
        let page = "<!DOCTYPE html><html><head><title>t</title></head><body class=\"x\"><figure data-recall=\"q\"><div class=\"fc\"></div></figure></body></html>"
        let assembled = VisualExplainerPage.assemble(page)
        let style = assembled.range(of: "id=\"flm-recall-kit\"")
        let headEnd = assembled.range(of: "</head>")
        let bar = assembled.range(of: "class=\"flm-bar\"")
        let bodyOpen = assembled.range(of: "<body class=\"x\">")
        let script = assembled.range(of: "id=\"flm-recall-kit-script\"")
        let bodyEnd = assembled.range(of: "</body>")
        #expect(style != nil && headEnd != nil && style!.lowerBound < headEnd!.lowerBound)
        #expect(bar != nil && bodyOpen != nil && bodyOpen!.upperBound <= bar!.lowerBound)
        #expect(script != nil && bodyEnd != nil && script!.lowerBound < bodyEnd!.lowerBound)
        #expect(assembled.components(separatedBy: "flm-recall-kit-script").count == 2)
    }

    @Test func aPageWithoutItsTagsStillGetsTheKit() {
        let assembled = VisualExplainerPage.assemble("<figure data-recall=\"q\"></figure>")
        #expect(assembled.hasPrefix(VisualExplainerPage.kitBar) || assembled.contains(VisualExplainerPage.kitBar))
        #expect(assembled.contains(VisualExplainerPage.kitStyle))
        #expect(assembled.hasSuffix(VisualExplainerPage.kitScript))
    }

    @Test func theBudgetGivesAShortSourceAllOfItAndCutsTheLongOne() {
        let short = String(repeating: "a", count: 1_000)
        let long = String(repeating: "b", count: VisualExplainerWriting.sourceCharacterBudget * 2)
        let texts = VisualExplainerWriting.budgeted([
            (id: "long", title: "Long", author: nil, sourceType: "paper", text: long),
            (id: "short", title: "Short", author: nil, sourceType: "article", text: short),
        ])
        #expect(texts.map(\.id) == ["long", "short"])
        #expect(texts[1].text.count == 1_000 && !texts[1].truncated)
        #expect(texts[0].truncated)
        #expect(texts[0].text.count + texts[1].text.count == VisualExplainerWriting.sourceCharacterBudget)
    }

    @Test func theWriterIsToldWhenNoSourceIsAttached() {
        let message = VisualExplainerWriting.userMessage(topic: "Cells as inference", notes: nil, sources: [])
        #expect(message.contains("general knowledge"))
        let grounded = VisualExplainerWriting.userMessage(
            topic: "Cells as inference",
            notes: "the crista part",
            sources: [.init(id: "src_1", title: "Cells as Inference", author: "A. Writer", sourceType: "article", text: "Body", truncated: true)]
        )
        #expect(grounded.contains("SOURCE id=src_1"))
        #expect(grounded.contains("foreverlm://source/<id>"))
        #expect(grounded.contains("the crista part"))
        #expect(grounded.contains("The text is cut here"))
    }

    @Test @MainActor func itComesBackTomorrowByDefault() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Amsterdam")!
        let now = calendar.date(from: DateComponents(year: 2026, month: 12, day: 10, hour: 23, minute: 30))!
        let due = ExplainLaterCoordinator.defaultDueDate(now: now, calendar: calendar)
        #expect(calendar.dateComponents([.year, .month, .day, .hour], from: due) == DateComponents(year: 2026, month: 12, day: 11, hour: 0))
    }

    @Test @MainActor func theSavedAnimationsIdIsReadFromSaveAnimationsAnswer() {
        #expect(ExplainLaterCoordinator.animationID(inSaveAnswer: "{\"animation_id\":\"abc\",\"status\":\"saved\"}") == "abc")
        #expect(ExplainLaterCoordinator.animationID(inSaveAnswer: "not json") == nil)
    }

    @Test func explainLaterIsAToolTheChatAndConnectorsSee() {
        let tool = MCPToolRegistry(store: MCPDataStore()).tools.first { $0.name == "explain_later" }
        #expect(tool != nil)
        #expect((tool?.inputSchema["required"] as? [String]) == ["topic"])
        #expect(!ReviewSessionManager.chatExcludedToolNames.contains("explain_later"))
    }
}
