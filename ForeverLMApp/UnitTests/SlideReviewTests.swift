import AppKit
import SwiftUI
import Testing
import WebKit
@testable import ForeverLM

/// Explaining a story's cards back (`SlideReview`): where a question can go, what the tutor's reply
/// has to hold, and what is kept.
@MainActor
@Suite("Explaining the cards of a story", .serialized)
struct SlideReviewTests {
    private static func card(_ id: String, _ source: String? = nil, _ rows: [ConceptStory.Row]? = nil) -> ConceptStory.Card {
        ConceptStory.Card(id: id, title: id.uppercased(), words: ["The words of \(id)."], drawing: "d", source: source, rows: rows)
    }

    /// An overview, a card for each of two sources with deeper cards under the first, and older sources under one card.
    private static let map = ConceptStoryMap(ConceptStory(
        title: "Newest", sources: ["a": .init(id: "src_a", name: "A"), "b": .init(id: "src_b", name: "B"), "c": .init(id: "src_c", name: "C")],
        cards: [
            card("overview"),
            card("a", "a?page=1", [
                ConceptStory.Row(id: "r1", cards: [card("a1", "a?page=2", [ConceptStory.Row(id: "r2", cards: [card("a1x")])]), card("a2")]),
                ConceptStory.Row(id: "r3", cards: [card("a3", "a?figure=1")]),
            ]),
            card("b", "b"),
            card("earlier", nil, [ConceptStory.Row(id: "r4", cards: [card("c", "c")])]),
        ]
    ))

    @Test("A question goes to the card, those under it, back up to where the review began, and on in the row")
    func reach() {
        #expect(SlideReview.reachable(from: "a", began: "a", in: Self.map) == ["a", "a1", "a2", "a3"])
        #expect(SlideReview.reachable(from: "a1", began: "a", in: Self.map) == ["a1", "a1x", "a", "a2"])
        // Not above the card the review began on.
        #expect(SlideReview.reachable(from: "a1", began: "a1", in: Self.map) == ["a1", "a1x", "a2"])
        #expect(SlideReview.reachable(from: "a1x", began: "a1", in: Self.map) == ["a1x", "a1"])
        #expect(SlideReview.reachable(from: "none", began: "a", in: Self.map) == [])
    }

    @Test("Only the card that every other card of its source is under stands for the source")
    func sources() {
        #expect(SlideReview.sourceIDs(of: "a1x", in: Self.map) == ["src_a"])
        #expect(SlideReview.sourceIDs(of: "overview", in: Self.map) == [])
        #expect(["overview", "a", "a1", "b", "earlier", "c"].filter { SlideReview.standsForItsSource($0, in: Self.map) } == ["a", "b", "c"])
    }

    @Test("A reply needs a question about a card the review can go to")
    func replies() throws {
        let reachable = ["a", "a1"]
        let deeper = try SlideReview.reply(
            from: #"```json {"verdict":"partial","said":"The charge is there.","question":"What moves?","card":"[a1]","show_words":false} ```"#, reachable: reachable)
        #expect(deeper == SlideReview.Reply(verdict: .partial, said: "The charge is there.", question: "What moves?", card: "a1", showsWords: false))
        let asked = try SlideReview.reply(from: #"{"verdict":null,"said":"It is a pump.","question":"So what moves?"}"#, reachable: reachable)
        #expect(asked.verdict == nil && asked.card == "a")
        for unusable in ["", "What moves?", #"{"verdict":"held","said":"Yes."}"#, #"{"verdict":"held","question":"Why?","card":"b"}"#,
                         #"{"verdict":"great","question":"Why?","card":"a"}"#] {
            #expect(throws: SlideReview.ReplyError.unreadable) { try SlideReview.reply(from: unusable, reachable: reachable) }
        }
    }

    @Test("The tutor is told the card's words, the cards it can go to and how each has held")
    func message() {
        let turn = SlideReview.Turn(card: "a1", question: "Q1", answer: "A1", said: "S1", verdict: .missing, at: Date())
        let text = SlideReview.message(map: Self.map, card: "a", began: "a", turns: [turn], question: "Q2", answer: "A2")
        #expect(text.contains("The words of a."))
        #expect(text.contains("- [a1] under this card: A1. The words of a1. (so far: missing)"))
        #expect(!text.contains("[b]"))
        #expect(text.contains("You just asked: Q2"))
        #expect(text.hasSuffix("The learner's newest answer: A2"))
    }

    private final class Kept { var records: [SlideReview.Record] = [] }
    private struct Offline: LocalizedError { var errorDescription: String? { "Offline" } }

    private static func wait(_ until: () -> Bool) async throws {
        for _ in 0..<200 where !until() { try await Task.sleep(for: .milliseconds(10)) }
        #expect(until())
    }

    @Test("A gap takes the review to the card under it, and every answer is kept")
    func goesDeeper() async throws {
        var replies = [
            #"{"verdict":"partial","said":"S1","question":"What moves?","card":"a1","show_words":false}"#,
            #"{"verdict":"missing","said":"S2","question":"Say it back.","card":"a1","show_words":true}"#,
            #"{"verdict":"held","said":"S3","question":"And the whole?","card":"a","show_words":false}"#,
            #"{"verdict":"held","said":"S4","question":"Why?","card":"a","show_words":false}"#,
        ]
        let kept = Kept()
        let session = SlideReviewSession(map: Self.map, began: "a", host: SlideReviewHost(
            ask: { _, _, _ in replies.removeFirst() }, save: { kept.records.append($0) }))
        #expect(!session.canSend)
        var seen: [String] = []
        for number in 1...4 {
            session.draft = "answer \(number)"
            session.send()
            try await Self.wait { session.turns.count == number }
            seen.append("\(session.card) \(session.showsWords)")
        }
        // Words shown on the deeper card are covered again on the way back up.
        #expect(seen == ["a1 false", "a1 true", "a false", "a false"])
        #expect(session.outcome.held == ["a", "a1"] && session.outcome.shaky == [])
        try await Self.wait { kept.records.count == 4 }
        let record = try #require(kept.records.last)
        #expect(SlideReview.sessionIDPrefix.hasPrefix(TeachBack.sessionIDPrefix) && TeachBack.isSessionID(record.id))
        #expect(record.topic == "Explain: A (Newest)" && record.sourceIDs == ["src_a"] && record.summary == "Explained: A; A1.")
        #expect(record.exchanges.map(\.turn.question) == [SlideReview.opening, "What moves?", "Say it back.", "And the whole?"])
        #expect(record.exchanges.map(\.explainsSource) == [true, false, false, true])
    }

    @Test("An answer that got no reply stays in the box, and nothing is counted")
    func failure() async throws {
        let session = SlideReviewSession(map: Self.map, began: "a", host: SlideReviewHost(ask: { _, _, _ in throw Offline() }, save: { _ in }))
        session.draft = "my answer"
        session.send()
        try await Self.wait { session.failure != nil }
        #expect(session.draft == "my answer" && session.turns.isEmpty && session.phase == .answering && session.failure == "Offline")
    }

    @Test("Pictures of a review, where a folder is named for them", arguments: ["asked", "result"])
    func drawsPictures(_ moment: String) async throws {
        guard let folder = ProcessInfo.processInfo.environment["FOREVERLM_PICTURES"], !folder.isEmpty else { return }
        let id = "test-review-" + UUID().uuidString.lowercased()
        let root = URL(fileURLWithPath: StorageService.libraryRootPath, isDirectory: true)
        let directory = LocalSiteSchemeHandler.siteDirectory(artifactID: id, contentRoot: root)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory.deletingLastPathComponent()) }
        for file in ConceptStorySample.files { try Data(file.text.utf8).write(to: directory.appendingPathComponent(file.path)) }
        let address = try #require(URL(string: "foreverlm-site://\(id)/"))
        let site = try #require(await ConceptStorySite.read(cardID: id, address: address, directory: directory, revision: "1"))
        let reply = #"{"verdict":"partial","said":"You have the charge; what keeps it there is still missing.","question":"How would you find out how large that charge is?","card":"dyes","show_words":false}"#
        let session = SlideReviewSession(map: site.map, began: "voltage", host: SlideReviewHost(ask: { _, _, _ in reply }, save: { _ in }))
        session.draft = "The inside is negative."
        session.send()
        try await Self.wait { session.turns.count == 1 }
        if moment == "result" { session.finish() }

        let size = CGSize(width: 1100, height: 720)
        let window = NSWindow(contentRect: CGRect(origin: .zero, size: size), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: SlideReviewView(site: site, session: session))
        window.orderBack(nil)
        try await Task.sleep(for: .seconds(4))
        let view = try #require(window.contentView)
        let bitmap = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: bitmap)
        func page(in view: NSView) -> WKWebView? { view as? WKWebView ?? view.subviews.lazy.compactMap(page).first }
        let image = NSImage(size: size)
        image.addRepresentation(bitmap)
        // A web view draws in a process of its own, which the cache above does not hold.
        if let stage = page(in: view), let drawn = try? await stage.takeSnapshot(configuration: nil) {
            let frame = stage.convert(stage.bounds, to: view)
            image.lockFocus()
            drawn.draw(in: view.isFlipped ? CGRect(x: frame.minX, y: size.height - frame.maxY, width: frame.width, height: frame.height) : frame)
            image.unlockFocus()
        }
        let data = try #require(image.tiffRepresentation.flatMap(NSBitmapImageRep.init(data:))?.representation(using: .png, properties: [:]))
        try data.write(to: URL(fileURLWithPath: folder, isDirectory: true).appendingPathComponent("mac-review-\(moment).png"))
        window.close()
    }
}
