import Foundation
import Testing
@testable import ForeverLM

/// Circle's shared half (`Shared/Models/ConceptBranchWriting.swift`), which the
/// Mac and the iPhone both draw a new card with, and the links that tie the new
/// card to the one it came from (`ConceptLinkGraph`).
@Suite("Concept card Circle and links")
struct ConceptBranchingTests {
    private let svg = """
    <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1600 900"><rect width="1600" height="900" fill="#FBF8F2"/>
    <g id="rotor" data-recall="What turns the rotor?"><circle cx="800" cy="450" r="200" fill="#F59E0B"/></g></svg>
    """

    @Test("The model's answer reads as a card, its scripts dropped")
    func answerReadsAsCard() throws {
        let answer = """
        **TITLE:** "Protons turn the rotor"
        IDEA: The proton gradient drives ATP synthase's rotor.
        QUIZ: What turns the rotor?
        ```svg
        <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1600 900"><rect width="1600" height="900" fill="#FBF8F2"/>
        <script>alert(1)</script><g id="rotor" data-recall="What turns the rotor?" onclick="steal()"><circle cx="800" cy="450" r="200"/>
        <text x="800" y="460" text-anchor="middle">rotor</text></g><a href="javascript:alert(2)"><text>x</text></a></svg>
        ```
        """
        let card = try ConceptBranchWriting.card(in: answer, fallbackTitle: "show the rotor")
        #expect(card.title == "Protons turn the rotor")
        #expect(card.idea == "The proton gradient drives ATP synthase's rotor.")
        #expect(card.quizIntro == "What turns the rotor?")
        #expect(!card.svg.contains("<script"))
        #expect(!card.svg.contains("onclick"))
        #expect(!card.svg.contains("javascript:"))
        #expect(ConceptBranchWriting.quizPartCount(card.svg) == 1)
        #expect(throws: (any Error).self) { try ConceptBranchWriting.card(in: "TITLE: x\nno picture") }
        // A stub of a picture is no card either.
        #expect(throws: (any Error).self) { try ConceptBranchWriting.card(in: "TITLE: x\n<svg viewBox=\"0 0 10 10\"><circle r=\"4\"/></svg>") }
    }

    @Test("A drawn card's page carries its quiz question on its body, as save_animation's would")
    func pageCarriesQuizIntro() {
        let card = ConceptBranchWriting.Card(title: "A <b> & \"c\"", idea: "", quizIntro: "  Why\n  \"this\"?  ", svg: svg)
        let page = ConceptBranchWriting.page(for: card)
        #expect(page.contains("<body data-recall-intro=\"Why &quot;this&quot;?\">"))
        #expect(page.contains("<title>A &lt;b&gt; &amp; &quot;c&quot;</title>"))

        let bare = ConceptBranchWriting.Card(title: "T", idea: "", quizIntro: "", svg: svg)
        #expect(ConceptBranchWriting.page(for: bare).contains("\n<body>\n"))
        // The page MCPDataStore.addingQuizIntro would have made from the bare one, made directly.
        let added = ConceptBranchWriting.page(for: bare).replacingOccurrences(of: "<body>", with: "<body data-recall-intro=\"Q?\">")
        #expect(added == ConceptBranchWriting.page(for: ConceptBranchWriting.Card(title: "T", idea: "", quizIntro: "Q?", svg: svg)))
    }

    @Test("A close-up is linked both ways round, with the parts circled")
    func closeUpLinkedBothWays() throws {
        var circle = ConceptCircle(payload: [
            "loops": NSNumber(value: 2),
            "parts": [["id": "rotor", "question": "What turns the rotor?", "text": "rotor"], ["id": "", "question": "", "text": ""]],
            "text": "rotor",
        ])
        #expect(circle.loopCount == 2)
        #expect(circle.parts.map(\.id) == ["rotor"])
        circle.picture = Data([1, 2, 3])

        let manifest = ConceptBranchWriting.manifest(from: "card-a", title: "ATP synthase", ask: "zoom in", circle: circle)
        #expect(manifest.links == [ConceptLink(to: "card-a", title: "ATP synthase", relation: .closeUpOf, why: nil)])
        #expect(manifest.branch == ConceptCardManifest.Branch(card: "card-a", ask: "zoom in", parts: ["rotor"]))
        #expect(ConceptBranchWriting.manifest(from: "card-a", title: "ATP synthase", ask: "zoom in", circle: nil).branch?.parts == nil)
        #expect(ConceptCardManifest.decoded(manifest.encoded()) == manifest)

        let titles = ["card-a": "ATP synthase", "card-b": "Protons turn the rotor"]
        let old = ConceptLinkGraph.neighbours(of: "card-a", manifests: ["card-b": manifest], titles: titles)
        let new = ConceptLinkGraph.neighbours(of: "card-b", manifests: ["card-b": manifest], titles: titles)
        #expect(old.map(\.id) == ["card-b"] && old.map(\.label) == ["Close-up"])
        #expect(new.map(\.id) == ["card-a"] && new.map(\.label) == ["Close-up of"])
    }

    @Test("A drawn card's description and text copy")
    func descriptionAndTextCopy() {
        let card = ConceptBranchWriting.Card(title: "Protons turn the rotor", idea: "The gradient turns it.", quizIntro: "", svg: svg)
        let bare = ConceptBranchWriting.Card(title: "Protons turn the rotor", idea: "", quizIntro: "", svg: svg)
        #expect(ConceptBranchWriting.description(of: card, from: "ATP synthase", ask: "zoom in") == "The gradient turns it.")
        #expect(ConceptBranchWriting.description(of: bare, from: "ATP synthase", ask: "zoom in") == "A close-up of \u{201C}ATP synthase\u{201D}: zoom in")
        #expect(ConceptBranchWriting.textCopy(description: "The gradient turns it.", card: card, sourceTitles: ["Mitchell 1961", " "])
            == "The gradient turns it.\n\nProtons turn the rotor\n\nAbout: Mitchell 1961")
    }

    @Test("Only a refusal of the picture asks again with the words alone")
    func pictureRefusal() {
        #expect(ConceptBranchWriting.refusesPicture(status: 404, body: #"{"error":{"message":"No endpoints found that support image input","code":404}}"#))
        #expect(!ConceptBranchWriting.refusesPicture(status: 404, body: #"{"error":{"message":"No endpoints found matching your data policy"}}"#))
        #expect(!ConceptBranchWriting.refusesPicture(status: 429, body: "image input rate limited"))
        #expect(!ConceptBranchWriting.refusesPicture(status: 500, body: "image input"))
    }

    @Test("The loop script posts to the handler it is given and keeps the finger on the page")
    func loopScript() {
        let script = ConceptCircleScript.source(messageName: "foreverlmConceptCircle")
        #expect(script.hasPrefix("(function () {"))
        #expect(script.contains("window.webkit.messageHandlers.foreverlmConceptCircle.postMessage(message)"))
        #expect(script.contains("touch-action:none") && script.contains("-webkit-touch-callout:none"))
        #expect(!script.contains("\\#("))
    }

    @Test("The phone sends the circled card after the words")
    func requestCarriesPicture() throws {
        func lastContent(model: String, picture: Data?) throws -> Any? {
            let request = try MobileOpenRouterChat.request(
                route: ResolvedAITextRoute(task: .chat, provider: "OpenRouter", model: model),
                system: "instructions",
                messages: [(role: "user", content: "draw it")],
                maxTokens: 100,
                stream: true,
                imageJPEGData: picture
            )
            let body = try #require(request.httpBody)
            let payload = try #require(JSONSerialization.jsonObject(with: body) as? [String: Any])
            let messages = try #require(payload["messages"] as? [[String: Any]])
            return messages.last?["content"]
        }
        #expect(try lastContent(model: "openai/gpt-4o-mini", picture: nil) as? String == "draw it")

        let parts = try #require(try lastContent(model: "openai/gpt-4o-mini", picture: Data([0xFF, 0xD8])) as? [[String: Any]])
        #expect(parts.count == 2)
        #expect(parts[0]["type"] as? String == "text" && parts[0]["text"] as? String == "draw it")
        #expect((parts[1]["image_url"] as? [String: Any])?["url"] as? String == "data:image/jpeg;base64,/9g=")

        // A model cached by breakpoints keeps its mark on the words; the picture follows them.
        let cached = try #require(try lastContent(model: "anthropic/claude-opus-4.8", picture: Data([0xFF, 0xD8])) as? [[String: Any]])
        #expect(cached.count == 2)
        #expect(cached[0]["cache_control"] != nil)
        #expect(cached[1]["type"] as? String == "image_url")
    }
}
