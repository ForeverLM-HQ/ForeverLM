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

    @Test("An open briefing always lists the newest sources, first and once, and nothing else in it changes")
    func newestStaysCurrent() throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let day: TimeInterval = 86_400
        var briefing = Prof.Briefing(day: now)
        briefing.added = [.init(id: "old", title: "Old paper", note: "added yesterday")]
        briefing.drafted = [.init(id: "old", title: "Old paper", note: "2 cards")]
        briefing.cardsToday = 4
        let posted = Prof.message(briefing)
        let items = ProfNewest.newest((0..<12).map {
            .init(id: "s\($0)", title: "Paper \($0)", dateAdded: now.addingTimeInterval(-Double($0) * day))
        })
        #expect(items.map(\.id) == (0..<8).map { "s\($0)" })

        let updated = try #require(ProfNewest.refreshing(posted, with: items, now: now))
        let parts = updated.components(separatedBy: "\n\n")
        #expect(parts[0] == posted.components(separatedBy: "\n\n")[0])
        #expect(parts[1].hasPrefix(ProfNewest.heading + "\n- [Paper 0](foreverlm://source/s0) — added today · [Explain]"))
        #expect(parts[2...].elementsEqual(posted.components(separatedBy: "\n\n")[2...]))
        #expect(ProfNewest.refreshing(updated, with: items, now: now) == updated)
        #expect(Prof.hasInteractiveBriefing(for: now, inAssistantMessages: [updated]))

        // This morning's page, posted by the build before this one.
        let earlier = posted.replacingOccurrences(of: ProfNewest.heading, with: "### New in your library this week")
        #expect(ProfNewest.refreshing(earlier, with: items, now: now) == updated)
        // A library that has not loaded empties nothing; a reply is no briefing.
        #expect(ProfNewest.refreshing(posted, with: [], now: now) == posted)
        #expect(ProfNewest.refreshing("What did you learn?", with: items, now: now) == nil)
    }

    @Test("A book is one arrival, dated by its newest chapter and opening at its first")
    func newestBook() {
        let at = Date(timeIntervalSince1970: 1_800_000_000)
        let book = ProfNewest.book(title: "Cells", chapters: [
            .init(id: "two", order: 2, dateAdded: at), .init(id: "one", order: 1, dateAdded: at.addingTimeInterval(-60))
        ])
        #expect(book == .init(id: "one", title: "Cells", dateAdded: at))
        #expect(ProfNewest.book(title: "Empty", chapters: []) == nil)
    }

    @Test("Only today's open page follows the library")
    @MainActor
    func openPageFollowsLibrary() async {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("ProfBriefingTests-" + UUID().uuidString)
        let now = Date()
        let items = [ProfNewest.Item(id: "new", title: "New paper", dateAdded: now)]
        for (offset, follows) in [(0.0, true), (-86_400.0, false)] {
            let day = now.addingTimeInterval(offset)
            let manager = ReviewSessionManager(storage: StorageService(storeRoot: root))
            var briefing = Prof.Briefing(day: day)
            briefing.explain = [.init(id: "old", title: "Old paper", note: "worth revisiting")]
            await manager.startProf(briefing: briefing)
            manager.showNewestInProf(items, now: now)
            #expect(manager.chatMessages.contains { $0.content.contains("foreverlm://source/new") } == follows)
        }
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
        // The cards due are not in it.
        #expect(sections == 1)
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

    @Test("Thumbs on an explainer leave one row as they flip, a note keeps its thumb, and a taken-back thumb from nothing leaves none")
    func explainerThumbs() {
        let at = Date(timeIntervalSince1970: 1_797_000_000)
        func thumb(_ rating: ExplainerFeedback.Rating?, note: String? = nil, change: String? = nil, on id: String = "a1") -> ExplainerFeedback {
            ExplainerFeedback(animationID: id, title: "Electrons in motion", sourceIDs: ["s1"], rating: rating, note: note, change: change, at: at)
        }
        var ledger = ExplainerFeedbackLedger.adding(thumb(.up), to: [])
        ledger = ExplainerFeedbackLedger.adding(thumb(.down), to: ledger)
        #expect(ledger.count == 1)
        #expect(ExplainerFeedbackLedger.rating(of: "a1", in: ledger) == .down)
        ledger = ExplainerFeedbackLedger.adding(thumb(.down, note: "too much text"), to: ledger)
        #expect(ledger.count == 1)
        #expect(ledger[0].note == "too much text")
        ledger = ExplainerFeedbackLedger.adding(thumb(nil, change: "  bigger labels  "), to: ledger)
        #expect(ledger.count == 2)
        #expect(ledger[0].change == "bigger labels")
        #expect(ExplainerFeedbackLedger.rating(of: "a1", in: ledger) == .down)
        ledger = ExplainerFeedbackLedger.adding(thumb(.cleared), to: ledger)
        #expect(ExplainerFeedbackLedger.rating(of: "a1", in: ledger) == nil)
        #expect(ExplainerFeedbackLedger.adding(thumb(.cleared, on: "a2"), to: []).isEmpty)
        #expect(ExplainerFeedbackLedger.adding(thumb(nil, note: "   "), to: []).isEmpty)
    }

    @Test("The explainer ledger round-trips and keeps its newest entries under the byte limit")
    func explainerLedgerFits() throws {
        let long = String(repeating: "x", count: ExplainerFeedbackLedger.textLimit * 2)
        let entries = (0..<200).map { index in
            ExplainerFeedback(animationID: "a\(index)", title: "Explainer \(index)", sourceIDs: ["s\(index)"], rating: .up, note: long, change: nil, at: Date(timeIntervalSince1970: TimeInterval(1_797_000_000 + index)))
        }
        let clipped = entries.reduce([ExplainerFeedback]()) { ledger, entry in ExplainerFeedbackLedger.adding(entry, to: ledger) }
        #expect(clipped.first?.note?.count == ExplainerFeedbackLedger.textLimit)
        let text = try #require(ExplainerFeedbackLedger.encode(clipped))
        #expect(text.utf8.count <= ExplainerFeedbackLedger.maximumBytes)
        let decoded = ExplainerFeedbackLedger.decode(text)
        #expect(!decoded.isEmpty && decoded.count < clipped.count)
        #expect(decoded.first == clipped.first)
        #expect(ExplainerFeedbackLedger.encode([]) == nil)
        #expect(ExplainerFeedbackLedger.decode("not json").isEmpty)
    }

    @Test("Prof's morning lists the new concept cards as page links under their own heading")
    func briefingListsExplainers() {
        var briefing = Prof.Briefing(day: Date(timeIntervalSince1970: 1_797_000_000))
        briefing.explainers = [.init(id: "anim-1", title: "How the pump moves protons", note: "from \u{201C}ATP synthase\u{201D} \u{00B7} you liked it")]
        #expect(!briefing.isEmpty)
        let message = Prof.message(briefing)
        #expect(message.contains("### New concepts\n- [How the pump moves protons](foreverlm://site/anim-1) — from"))
        #expect(StudioEntityLink.parse(destination: "foreverlm://site/anim-1") == .doc("anim-1"))
        #expect(Prof.modelBriefing(briefing).contains("animation id anim-1"))
    }

    @Test("The night's note is told to hide ids, and one it prints anyway is stored as the chat's link")
    func overnightNoteNamesTheChat() {
        let id = "F3DFECD0-2F70-4678-9FEF-418046DDADED"
        var briefing = Prof.Briefing(day: Date(timeIntervalSince1970: 1_797_000_000))
        briefing.openChats = [.init(id: id, title: "Aging clocks", note: "ended on \u{201C}what if\u{201D}")]
        briefing.board = [.init(id: "0A1B2C3D-0000-4000-8000-00000000000A", title: "Email Zara Holt", note: "due today")]
        #expect(Prof.nightlySystem.contains(Prompts.hiddenIDs))

        let note = Prof.linkingIDs(in: "Chat thread left open (\(id)): it ended mid-question. Then 0a1b2c3d-0000-4000-8000-00000000000a.", briefing: briefing)
        #expect(note == "Chat thread left open ([Aging clocks](foreverlm://chat/\(id))): it ended mid-question. "
            + "Then [Email Zara Holt](foreverlm://card/0A1B2C3D-0000-4000-8000-00000000000A).")
        // One the briefing did not list waits for the display's own lookup.
        let other = "See 11111111-2222-4333-8444-555555555555."
        #expect(Prof.linkingIDs(in: other, briefing: briefing) == other)
    }

    @Test("A tool call written out as the overnight note is neither stored nor shown")
    @MainActor
    func overnightNoteIsNeverACommand() {
        let call = "get_review_session_transcript(chat_id=\u{201C}F3DFECD0-2F70-4678-9FEF-418046DDADED\u{201D})"
        let day = Date(timeIntervalSince1970: 1_797_000_000)
        for text in [call, "`\(call)`", "```\n\(call)\n```", "- \(call)", "functions.list_cards()", "list_cards(\n  status=\"to_check\"\n)",
                     "{\"name\": \"get_plan\", \"arguments\": {}}", "<tool_call>\n{\"name\": \"get_plan\"}\n</tool_call>"] {
            #expect(ProfNote.withoutToolCalls(text).isEmpty, "\(text)")
            #expect(ProfNote.isUnreadable(Prof.noteMessage(text, day: day)), "\(text)")
        }
        let note = "Aging clocks ended on a question (why do they agree?).\n\n- [Cells](foreverlm://source/a_b) (2024) is new."
        #expect(ProfNote.withoutToolCalls(note) == note)
        #expect(ProfNote.withoutToolCalls("\(call)\n\n\(note)") == note)
        #expect(!ProfNote.isUnreadable(Prof.noteMessage(note, day: day)))
        // Only the overnight note is judged, not a chat about code.
        #expect(!ProfNote.isUnreadable(call))
        // Such a note does not count as the day's.
        #expect(!Prof.hasNote(for: day, inAssistantMessages: [Prof.noteMessage(call, day: day)]))

        var briefing = Prof.Briefing(day: day)
        briefing.openChats = [.init(id: "chat-1", title: "Aging clocks", note: "it asked you \u{201C}why?\u{201D}")]
        briefing.toCheck = 3
        for text in [Prof.nightlySystem, Prof.nightlyRequest(briefing, excerpts: [:])] {
            for tool in ["get_review_session_transcript", "list_notebook_tasks", "list_cards", "get_plan"] {
                #expect(!text.contains(tool), "\(tool)")
            }
        }
        #expect(Prof.modelBriefing(briefing).contains("get_review_session_transcript"))
    }

    @Test("A click on Prof gives way to a chat asked for after it")
    @MainActor
    func laterChatWins() {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("ProfBriefingTests-" + UUID().uuidString)
        let studio = StudioViewModel(storageService: StorageService(storeRoot: root), observeCloudKitChanges: false)
        studio.latestProfRequestID = UUID()
        studio.reviewChatResetRequestID = UUID()
        #expect(studio.latestProfRequestID == nil)
    }

    @Test("A printed UUID reads as the title of what it names, linked; one nothing knows is gone")
    func printedRecordIDs() {
        let id = "F3DFECD0-2F70-4678-9FEF-418046DDADED"
        let unknown = "11111111-2222-4333-8444-555555555555"
        let link = "[Aging clocks](foreverlm://chat/\(id))"
        func shown(_ text: String) -> String {
            ChatRecordIDLinks.linking(text) { $0.uppercased() == id ? ChatRecordName(title: "Aging clocks", kind: "chat", id: id) : nil }
        }
        #expect(shown("Left open (\(id)): why") == "Left open (\(link)): why")
        #expect(shown("Left open (chat id: `\(id.lowercased())`).") == "Left open (\(link)).")
        #expect(shown("See chat id \(id).") == "See chat \(link).")
        #expect(shown("\u{201C}Aging clocks\u{201D} (\(id)) ended") == "\u{201C}\(link)\u{201D} ended")
        #expect(shown("**Aging clocks** (ID: \(id))") == "**\(link)**")
        #expect(shown("\(link) (\(id)) ended") == "\(link) ended")
        #expect(shown("[\(id)](foreverlm://chat/\(id))") == link)
        #expect(shown("[that chat](\(id))") == "[that chat](foreverlm://chat/\(id))")
        #expect(shown("Open foreverlm://chat/\(id).") == "Open \(link).")
        #expect(shown("Open (https://foreverlm.com/open/chat/\(id))") == "Open ([Aging clocks](https://foreverlm.com/open/chat/\(id)))")
        #expect(shown("Open foreverlm://doc/\(unknown)") == "Open [Page](foreverlm://doc/\(unknown))")
        #expect(shown("The card (\(unknown)) is due") == "The card is due")
        #expect(shown("Card \(unknown) is due") == "Card is due")
        #expect(shown("Both (\(id), \(unknown))") == "Both (\(link))")
        for untouched in [
            link,
            "[a page](https://example.org/a/\(unknown)?id=\(unknown))",
            "https://example.org/files/\(unknown).pdf",
            "<flm_source_turn id=\"\(unknown)\"/>",
            "```\nlet id = \(unknown)\n```",
            "Born 1990-01-01, call 12345678-1234.",
        ] {
            #expect(shown(untouched) == untouched)
        }
    }

    @Test("A reply streaming as plain text shows a link's words, never its address")
    func streamingLinksShowWords() {
        #expect(ChatRecordIDLinks.withoutAddresses("See [Aging clocks](foreverlm://chat/F3DF) and [Cells](foreverlm://sour") == "See Aging clocks and Cells")
        #expect(ChatRecordIDLinks.withoutAddresses("[web](https://example.org) stays") == "[web](https://example.org) stays")
    }
}
