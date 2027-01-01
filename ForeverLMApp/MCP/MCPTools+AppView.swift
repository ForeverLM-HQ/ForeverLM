import AppKit
import Foundation

// MARK: - The learner's view, steered by an assistant
//
// `open_in_app` shows a thing, `steer_app` goes on from what shows, `open_quiz_slide` runs the quiz on
// slides, and `get_app_context` says what stands in each window: what the chat inside ForeverLM can do
// to the view, for one outside it (product owner, 2026-12-30: "please add ALL the same tools for this
// so that you can also steer the visuals").
//
// The learner is often typing in that other app. So a view changes where it stands, and ForeverLM
// comes to the front and takes the keyboard only when `bring_to_front` says so.

/// Which window a call acts in, and what stands there.
@MainActor
enum AppViewSteering {
    /// Every Studio window, the one used last first.
    static var windows: [StudioWindowState] {
        let registry = StudioWindowRegistry.shared
        let others = registry.states.filter { $0 !== registry.activeState }.sorted { $0.id.uuidString < $1.id.uuidString }
        return registry.states.filter { $0 === registry.activeState } + others
    }

    /// What a window is called to an assistant.
    static func id(of window: StudioWindowState) -> String { String(window.id.uuidString.prefix(8)).lowercased() }

    /// Whether any of the window can be seen: open, on this desktop, and not covered by other apps.
    static func isInView(_ state: StudioWindowState) -> Bool {
        guard StudioViewModel.isInView(state), let window = StudioWorkspaceWindowCoordinator.shared.window(for: state) else { return false }
        return window.occlusionState.contains(.visible)
    }

    /// The window named; else the one that shows the thing already, then the one used last, those in
    /// view first.
    static func window(named raw: String?, showing: (StudioWindowState) -> Bool = { _ in false }) throws -> StudioWindowState {
        let windows = windows
        guard let first = windows.first else { throw MCPError.invalidInput("ForeverLM has no Studio window open yet; open one and try again.") }
        guard let name = raw?.lowercased(), !name.isEmpty else {
            let inView = windows.filter { isInView($0) }
            return inView.first(where: showing) ?? inView.first ?? windows.first(where: showing) ?? first
        }
        if name == "other" {
            let others = Array(windows.dropFirst())
            guard let other = others.first(where: { isInView($0) }) ?? others.first else {
                throw MCPError.invalidInput("ForeverLM has one window open. Leave window out to use it.")
            }
            return other
        }
        guard let named = windows.first(where: { $0.id.uuidString.lowercased().hasPrefix(name) }) else {
            throw MCPError.invalidInput("No window \(name). Open now: \(windows.map { id(of: $0) }.joined(separator: ", ")). get_app_context says what each shows.")
        }
        return named
    }

    /// Whether what opens in `window` may take its keyboard: not from a learner typing there.
    static func takesKeys(in window: StudioWindowState) -> Bool {
        !(NSApp.isActive && StudioWorkspaceWindowCoordinator.shared.window(for: window)?.isKeyWindow == true)
    }

    /// To the front when asked. Else out from under other apps while ForeverLM is in use, behind the
    /// window the learner types in; and left where it is while they are in another app.
    static func present(_ state: StudioWindowState, toFront: Bool) {
        let windows = StudioWorkspaceWindowCoordinator.shared
        if toFront { return windows.bringActiveWindowForward(state) }
        guard NSApp.isActive, let key = NSApp.keyWindow, let window = windows.window(for: state), window !== key,
              window.isVisible, !window.isMiniaturized, window.isOnActiveSpace,
              !window.styleMask.contains(.fullScreen), !key.styleMask.contains(.fullScreen) else { return }
        window.order(.below, relativeTo: key.windowNumber)
    }

    /// Whether a window's Space pane shows a deck, and where the deck stands.
    struct DeckStanding {
        let deck: LibraryDeck
        let slides: [Slide]
        /// Nil until the deck's page has drawn a slide.
        let index: Int?

        @MainActor
        init?(in window: StudioWindowState, vm: StudioViewModel) {
            guard let pane = window.centerTabGroups.groups.first(where: { $0.activeTab == .artifacts }),
                  !window.artifactsOnScreen.values.contains(where: { $0.pane == pane.id }),
                  let id = SpaceDestination(key: window.spaceDestinationKey).deckID,
                  let deck = vm.shownLibraryDeck(id), !deck.isTrashed else { return nil }
            let slides = vm.slides(ofDeck: deck).map(\.slide)
            let shown = window.deckSlideShown.flatMap { $0.deckID == deck.id ? $0.slideID.lowercased() : nil }
            self.deck = deck
            self.slides = slides
            index = shown.flatMap { id in slides.firstIndex { $0.id.lowercased() == id } }
        }
    }

    /// The library source a window's Reader shows.
    static func sourceShown(in window: StudioWindowState, vm: StudioViewModel) -> StudioArticle? {
        guard window.centerTabGroups.groups.contains(where: { $0.activeTab == .reader }), window.externalReaderPage == nil else { return nil }
        return window.readerSourceID(fallingBackTo: vm.selectedArticleId).flatMap { vm.articlesById[$0] }
    }

    /// What a call answers with: the facts, and whether the learner can see them.
    static func answer(_ facts: [String: Any], in window: StudioWindowState) async throws -> String {
        // The window server takes a moment to say what is covered.
        try? await Task.sleep(for: .milliseconds(200))
        var facts = facts
        facts["window"] = id(of: window)
        let inView = isInView(window)
        facts["in_view"] = inView
        if !inView, facts["note"] == nil {
            facts["note"] = "It changed there, but this window is behind other apps, minimized or on another desktop. Say so, or call again with bring_to_front true if they want to look now."
        }
        let data = try JSONSerialization.data(withJSONObject: facts, options: [.prettyPrinted, .sortedKeys])
        return String(data: data, encoding: .utf8) ?? "{}"
    }
}

extension StudioWindowState.TalkSlideShown {
    /// What an assistant is told after the talk's name.
    var positionLabel: String {
        "its slides open at slide \(number) of \(count)" + (seconds.map { ", from \(YouTubeTranscriptTime.display($0))" } ?? "")
    }
}

// MARK: - What a call asks for

/// `open_in_app`'s arguments.
struct AppViewOpening: Sendable {
    var kind: String
    var id: String
    var sideBySide = false
    /// Counted from 1.
    var slide: Int?
    var seconds: Double?
    var plays = false
    var page: Int?
    var figure: String?
    var passage: String?
    var card: String?
    var window: String?
    var toFront = false

    init(arguments: [String: Any]) throws {
        kind = Self.text(arguments["kind"])?.lowercased() ?? ""
        id = Self.text(arguments["id"]) ?? ""
        sideBySide = arguments["side_by_side"] as? Bool ?? false
        slide = Self.count(arguments["slide"])
        seconds = try Self.moment(arguments["at"])
        plays = arguments["play"] as? Bool ?? false
        page = Self.count(arguments["page"])
        figure = Self.text(arguments["figure"])
        passage = Self.text(arguments["passage"])
        card = Self.text(arguments["card"])
        window = Self.text(arguments["window"])
        toFront = arguments["bring_to_front"] as? Bool ?? false
    }

    static func text(_ value: Any?) -> String? {
        let text = (value as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return text.isEmpty ? nil : text
    }

    /// A number from 1, sent as a number or in digits.
    static func count(_ value: Any?) -> Int? {
        let number = (value as? NSNumber)?.doubleValue ?? text(value).flatMap(Double.init)
        guard let number, number >= 1, number < 1_000_000 else { return nil }
        return Int(number)
    }

    /// Seconds, or a time as a player shows it: 754, "12:34", "1h2m".
    static func moment(_ value: Any?) throws -> Double? {
        guard let value, !(value is NSNull) else { return nil }
        let seconds = (value as? NSNumber)?.doubleValue ?? SourceLinkTimeAnchor.seconds(from: value as? String)
        guard let seconds, seconds.isFinite, seconds >= 0 else {
            throw MCPError.invalidInput("A moment is seconds from the start, or a time such as 12:34 or 1:02:03.")
        }
        return seconds
    }
}

/// `steer_app`'s arguments.
struct AppViewStep: Sendable {
    enum Action: String, CaseIterable, Sendable {
        case nextSlide = "next_slide"
        case previousSlide = "previous_slide"
        case goToSlide = "go_to_slide"
        case play, pause, seek

        var isAboutSlides: Bool { self == .nextSlide || self == .previousSlide || self == .goToSlide }
    }

    var action: Action
    var slide: Int?
    var seconds: Double?
    var window: String?
    var toFront = false

    init(arguments: [String: Any]) throws {
        guard let action = AppViewOpening.text(arguments["action"]).flatMap({ Action(rawValue: $0.lowercased()) }) else {
            throw MCPError.invalidInput("action takes one of: \(Action.allCases.map(\.rawValue).joined(separator: ", ")).")
        }
        self.action = action
        slide = AppViewOpening.count(arguments["slide"])
        seconds = try AppViewOpening.moment(arguments["at"])
        window = AppViewOpening.text(arguments["window"])
        toFront = arguments["bring_to_front"] as? Bool ?? false
        if action == .goToSlide, slide == nil { throw MCPError.invalidInput("Pass slide: the slide's number, counted from 1.") }
        if action == .seek, seconds == nil { throw MCPError.invalidInput("Pass at: the moment to go to, in seconds or as 12:34.") }
    }

    /// The slide a step leads to, from 0; nil past either end. With none shown yet, next is the first.
    func target(from index: Int?, count: Int) -> Int? {
        let target = switch action {
        case .nextSlide: index.map { $0 + 1 } ?? 0
        case .previousSlide: (index ?? 0) - 1
        default: (slide ?? 1) - 1
        }
        return target >= 0 && target < count ? target : nil
    }
}

// MARK: - Opening

extension StudioViewModel {
    /// `open_in_app`: what a click on the thing does, in the window it belongs in.
    func openForAssistant(_ ask: AppViewOpening) async throws -> String {
        guard MCPDataStore.openInAppKinds.contains(ask.kind) else {
            throw MCPError.invalidInput("kind takes one of: \(MCPDataStore.openInAppKinds.joined(separator: ", ")).")
        }
        if ask.kind != "space", ask.kind != "plugins", ask.id.isEmpty {
            throw MCPError.invalidInput("Pass id: the \(ask.kind)'s id from its list tool.")
        }
        switch ask.kind {
        case "source": return try await openSourceForAssistant(ask)
        case "deck", "slide": return try await openSlidesForAssistant(ask)
        default: break
        }

        var facts: [String: Any] = ["opened": ask.kind]
        if ask.kind != "space", !ask.id.isEmpty { facts["id"] = ask.id }
        var plugin: PluginPage?
        // What cannot be opened is refused before anything moves.
        switch ask.kind {
        case "plugins" where !ask.id.isEmpty:
            guard let page = PluginPage(rawValue: ask.id.lowercased()) else {
                throw MCPError.invalidInput("For plugins, id is omitted for the list or one of: \(PluginPage.allCases.map(\.rawValue).joined(separator: ", ")).")
            }
            plugin = page
            facts["id"] = page.rawValue
            facts["title"] = page.title
        case "notebook":
            guard let notebook = self.notebook(id: ask.id) else {
                throw MCPError.invalidInput("No notebook \(ask.id) in the open library. list_notebooks has the ids.")
            }
            facts["title"] = notebook.title
        case "doc":
            if let title = artifacts.first(where: { $0.id == ask.id })?.title { facts["title"] = title }
        case "canvas":
            refreshCanvasesFromRows()
            guard canvases.isInUse(ask.id) else {
                throw MCPError.invalidInput("No canvas \(ask.id) in the library. list_canvases has the ids.")
            }
            facts["title"] = canvasDisplayName(ask.id)
            if let card = ask.card {
                guard KnowledgeMapRows.layout(mapID: ask.id).placedRef(for: canonicalKnowledgeMapRef(card)) != nil else {
                    throw MCPError.invalidInput("No card \(card) on this canvas. get_knowledge_map lists its cards by item_id.")
                }
                facts["card"] = card
            }
        case "course":
            guard allCourseGroupNames.contains(ask.id) else {
                throw MCPError.invalidInput("No course \(ask.id) in the library. list_courses has the ids.")
            }
            facts["title"] = courseDisplayName(ask.id)
        default: break
        }

        let window = try AppViewSteering.window(named: ask.window) { state in
            switch ask.kind {
            case "canvas": state.canvasIfMade?.mapID == ask.id && state.centerTabGroups.groups.contains { $0.activeTab == .knowledgeMap }
            case "notebook": state.notebook?.notebookID == ask.id
            default: false
            }
        }
        await withWindow(window) { () async -> Void in
            switch ask.kind {
            case "space": showSpaceAll(in: window)
            case "plugins": openPluginsPlace(plugin, in: window)
            case "notebook": await open(.notebook(ask.id))
            case "doc" where ask.sideBySide: await openDocSideBySide(ask.id)
            case "doc": await open(.doc(ask.id))
            case "chat": await open(.chat(ask.id))
            case "quiz": await open(.quiz(ask.id))
            case "canvas": await open(.canvas(ask.id, card: ask.card))
            case "course": openCourse(ask.id, in: window)
            default: await open(.idea(ask.id))
            }
        }
        AppViewSteering.present(window, toFront: ask.toFront)
        return try await AppViewSteering.answer(facts, in: window)
    }

    /// A source, at the moment, slide, page, figure or passage asked for. One already drawn in a
    /// Reader is not opened a second time (product owner, 2026-10-16: the chat opened a paper another
    /// window already had open): the window that shows it moves to the place.
    private func openSourceForAssistant(_ ask: AppViewOpening) async throws -> String {
        let article = loadedArticle(forLinkToken: ask.id)
        let showing = article.map { ChatOpenPanes.windows(showing: $0.id, vm: self) } ?? []
        let window = try AppViewSteering.window(named: ask.window) { state in
            showing.contains { $0 === state }
        }
        let isShown = showing.contains { $0 === window }
        var page = ask.page
        if let number = ask.slide, let article {
            if Self.supportsSlideExtraction(article) {
                let frames = await talkSlides(of: article)
                return try await showTalkSlide(number, of: article, frames: frames, in: window, opened: "source", toFront: ask.toFront)
            }
            // A PDF of slides has a page for each.
            page = page ?? number
        }

        var opened = article?.id
        if !isShown || ask.passage != nil {
            opened = await withWindow(window) {
                await openLinkedSourceInReader(ask.id, passage: ask.passage, page: page, figure: ask.figure)
            }
        } else if let id = article?.id {
            if let page { requestReaderPassage(nil, page: page, for: id, in: window) }
            if let figure = ask.figure { await withWindow(window) { await outlineLinkedFigure(figure, of: id) } }
        }
        guard let opened, let shown = articlesById[opened] else {
            throw MCPError.invalidInput("No source \(ask.id) in the library. Find it with list_sources or a search.")
        }
        var facts: [String: Any] = ["opened": "source", "id": opened, "title": displayTitle(for: shown)]
        if isShown { facts["already_open"] = true }
        if let seconds = ask.seconds {
            requestReaderTime(seconds, for: opened, plays: ask.plays, in: window)
            facts["at"] = YouTubeTranscriptTime.display(seconds)
            facts["playing"] = ask.plays
        }
        if let page { facts["page"] = page }
        if let figure = ask.figure { facts["figure"] = figure }
        AppViewSteering.present(window, toFront: ask.toFront)
        return try await AppViewSteering.answer(facts, in: window)
    }

    private func openSlidesForAssistant(_ ask: AppViewOpening) async throws -> String {
        refreshLibraryDecksFromRows()
        guard ask.kind == "deck" else {
            guard let slide = self.slide(id: ask.id) else {
                throw MCPError.invalidInput("No slide \(ask.id) in the library. list_slides and get_slide_deck have the ids.")
            }
            let id = slide.id.lowercased()
            let window = try AppViewSteering.window(named: ask.window) { state in
                AppViewSteering.DeckStanding(in: state, vm: self)?.deck.index(of: id) != nil
            }
            guard showSlideOrDeck(id, in: window, takesKeys: AppViewSteering.takesKeys(in: window)) else {
                throw MCPError.invalidInput("Slide \(ask.id) could not be shown.")
            }
            AppViewSteering.present(window, toFront: ask.toFront)
            return try await AppViewSteering.answer(["opened": "slide", "id": id, "title": slide.title], in: window)
        }
        guard let deck = shownLibraryDeck(ask.id), !deck.isTrashed else {
            throw MCPError.invalidInput("No deck \(ask.id) in the library. list_slide_decks has the ids.")
        }
        let window = try AppViewSteering.window(named: ask.window) { AppViewSteering.DeckStanding(in: $0, vm: self)?.deck.id == deck.id }
        let slides = self.slides(ofDeck: deck).map(\.slide)
        guard let number = ask.slide else {
            showSlideOrDeck(deck.id, in: window)
            AppViewSteering.present(window, toFront: ask.toFront)
            return try await AppViewSteering.answer(["opened": "deck", "id": deck.id, "title": deck.name, "slide_count": slides.count], in: window)
        }
        return try await showDeckSlide(number, of: deck, slides: slides, in: window, opened: "deck", toFront: ask.toFront)
    }

    private func showDeckSlide(
        _ number: Int, of deck: LibraryDeck, slides: [Slide], in window: StudioWindowState, opened: String, toFront: Bool
    ) async throws -> String {
        guard slides.indices.contains(number - 1) else {
            throw MCPError.invalidInput("\u{201C}\(deck.name)\u{201D} has \(slides.count) slides.")
        }
        let slide = slides[number - 1]
        showSlide(slide.id, inDeck: deck.id, in: window, takesKeys: AppViewSteering.takesKeys(in: window))
        AppViewSteering.present(window, toFront: toFront)
        return try await AppViewSteering.answer([
            "opened": opened, "id": deck.id, "title": deck.name, "slide": number, "slide_count": slides.count,
            "slide_id": slide.id, "slide_title": slide.title,
        ], in: window)
    }

    /// The slides taken from a talk's picture, in order.
    private func talkSlides(of article: StudioArticle) async -> [YouTubeSlideFrameContext] {
        guard let content = await storage.loadSourceContent(article.id) else { return [] }
        return await Task.detached(priority: .userInitiated) { YouTubeSlideContentParser.parse(content).displaySlides }.value
    }

    private func showTalkSlide(
        _ number: Int, of article: StudioArticle, frames: [YouTubeSlideFrameContext], in window: StudioWindowState, opened: String, toFront: Bool
    ) async throws -> String {
        let title = displayTitle(for: article)
        guard !frames.isEmpty else {
            throw MCPError.invalidInput("No slides were taken from \u{201C}\(title)\u{201D} yet. extract_video_slides takes them; or open it at a moment with at.")
        }
        guard frames.indices.contains(number - 1) else { throw MCPError.invalidInput("\u{201C}\(title)\u{201D} has \(frames.count) slides.") }
        let frame = frames[number - 1]
        window.slideDeckToOpen = SlideDeckRequest(
            sourceID: article.id, seconds: frame.timeSeconds, number: number, takesKeys: AppViewSteering.takesKeys(in: window)
        )
        if AppViewSteering.sourceShown(in: window, vm: self)?.id != article.id {
            await selectArticle(article.id, in: window, revealingReader: true)
        }
        AppViewSteering.present(window, toFront: toFront)
        var facts: [String: Any] = ["opened": opened, "id": article.id, "title": title, "slide": number, "slide_count": frames.count]
        if let seconds = frame.timeSeconds { facts["at"] = YouTubeTranscriptTime.display(seconds) }
        return try await AppViewSteering.answer(facts, in: window)
    }

    // MARK: Going on from what shows

    /// `steer_app`: the next slide, another moment, of the deck or the talk that shows.
    func steerForAssistant(_ step: AppViewStep) async throws -> String {
        let window = try AppViewSteering.window(named: step.window) { state in
            if step.action.isAboutSlides, AppViewSteering.DeckStanding(in: state, vm: self) != nil { return true }
            return AppViewSteering.sourceShown(in: state, vm: self).map { Self.supportsSlideExtraction($0) } ?? false
        }
        let article = AppViewSteering.sourceShown(in: window, vm: self)
        let talkSlide = window.talkSlideShown.flatMap { $0.sourceID == article?.id ? $0 : nil }
        guard step.action.isAboutSlides else { return try await steerPlayer(step, of: article, at: talkSlide?.seconds, in: window) }

        // Beside each other, the pane used last is meant.
        let pane = window.centerTabGroups.groups.first { $0.id == window.focusedGroupID }?.activeTab
        if let shown = AppViewSteering.DeckStanding(in: window, vm: self), talkSlide == nil || pane != .reader {
            guard let target = step.target(from: shown.index, count: shown.slides.count) else {
                return try await pastTheEnd(step, title: shown.deck.name, index: shown.index, count: shown.slides.count, in: window)
            }
            return try await showDeckSlide(target + 1, of: shown.deck, slides: shown.slides, in: window, opened: step.action.rawValue, toFront: step.toFront)
        }
        guard let article, Self.supportsSlideExtraction(article) else {
            throw MCPError.invalidInput("No deck and no talk with slides shows in this window. Open one with open_in_app (kind deck, or source with slide).")
        }
        let frames = await talkSlides(of: article)
        // With only the video showing, the slide it stands on counts as shown.
        let playhead = window.videoPlayheadsOnScreen[article.id]?.seconds
        let index = talkSlide.map { $0.number - 1 } ?? playhead.map { SlideDeckPosition.index(at: $0, in: frames) }
        guard frames.isEmpty || step.target(from: index, count: frames.count) != nil else {
            return try await pastTheEnd(step, title: displayTitle(for: article), index: index, count: frames.count, in: window)
        }
        let target = step.target(from: index, count: frames.count) ?? 0
        return try await showTalkSlide(target + 1, of: article, frames: frames, in: window, opened: step.action.rawValue, toFront: step.toFront)
    }

    private func pastTheEnd(_ step: AppViewStep, title: String, index: Int?, count: Int, in window: StudioWindowState) async throws -> String {
        guard step.action != .goToSlide else { throw MCPError.invalidInput("\u{201C}\(title)\u{201D} has \(count) slides.") }
        var facts: [String: Any] = ["title": title, "slide_count": count, "moved": false]
        if let index { facts["slide"] = index + 1 }
        facts["note"] = step.action == .nextSlide ? "This is the last slide." : "This is the first slide."
        return try await AppViewSteering.answer(facts, in: window)
    }

    private func steerPlayer(_ step: AppViewStep, of article: StudioArticle?, at slideSeconds: Double?, in window: StudioWindowState) async throws -> String {
        guard let article, Self.supportsSlideExtraction(article) else {
            throw MCPError.invalidInput("No video or recording shows in this window. Open one with open_in_app (kind source, at, play).")
        }
        let playhead = window.videoPlayheadsOnScreen[article.id]
        var facts: [String: Any] = ["did": step.action.rawValue, "id": article.id, "title": displayTitle(for: article)]
        if step.action == .pause {
            requestReaderVideoPause(for: article.id, in: window)
            if let playhead { facts["at"] = YouTubeTranscriptTime.display(playhead.seconds) }
        } else {
            guard let seconds = step.seconds ?? slideSeconds ?? playhead?.seconds else {
                throw MCPError.invalidInput("Pass at: where this recording stands is not known.")
            }
            let plays = step.action == .play || playhead?.isPlaying == true
            requestReaderTime(seconds, for: article.id, plays: plays, in: window)
            facts["at"] = YouTubeTranscriptTime.display(seconds)
            facts["playing"] = plays
        }
        AppViewSteering.present(window, toFront: step.toFront)
        return try await AppViewSteering.answer(facts, in: window)
    }

    // MARK: The quiz on slides

    /// `open_quiz_slide` for an assistant outside ForeverLM, as its own chat has it.
    func quizForAssistant(_ ask: SlideQuiz.Ask) async -> MCPDataStore.MediaToolResult {
        let result = await openQuizSlide(ask, chatWindow: nil, beside: .chat)
        guard !result.isError else { return .failure(result.text) }
        var text = result.text
        if !AppViewSteering.windows.contains(where: { AppViewSteering.isInView($0) }) {
            text += "\n\nThe ForeverLM window is behind other apps or on another desktop, so they cannot see the slide yet: ask them to bring it into view beside this chat."
        }
        return .init(text: text, images: result.images.map { MCPToolImage(data: $0.data, mimeType: $0.mediaType) }, isError: false)
    }
}

// MARK: - The tools

extension MCPDataStore {
    static let openInAppKinds = ["notebook", "doc", "chat", "source", "quiz", "idea", "space", "plugins", "deck", "slide", "canvas", "course"]

    func openInApp(arguments: [String: Any]) async throws -> String {
        let ask = try AppViewOpening(arguments: arguments)
        let studio = try await MainActor.run { try AppModelBridge.requireStudio() }
        return try await studio.openForAssistant(ask)
    }

    func steerApp(arguments: [String: Any]) async throws -> String {
        let step = try AppViewStep(arguments: arguments)
        let studio = try await MainActor.run { try AppModelBridge.requireStudio() }
        return try await studio.steerForAssistant(step)
    }

    func openQuizSlide(arguments: [String: Any]) async -> MediaToolResult {
        let ask = SlideQuiz.Ask(arguments: arguments)
        do {
            let studio = try await MainActor.run { try AppModelBridge.requireStudio() }
            return await studio.quizForAssistant(ask)
        } catch {
            return .failure(error.localizedDescription)
        }
    }

    /// `get_app_context` with what each window shows after its notebooks.
    func getAppContextWithView() async throws -> String {
        let base = try await getAppContextWithOpenPages()
        let shown = await MainActor.run { AppModelBridge.studio.map { ChatOpenPanes.outside(vm: $0).outsideText } ?? "" }
        guard !shown.isEmpty else { return base }
        return base + "\n\nOn screen now. open_in_app and steer_app take a window's id:\n" + shown
    }
}

extension MCPToolRegistry {
    /// Tools that move the view and change nothing in the library, which is not read again after them.
    static let viewOnlyToolNames: Set<String> = ["open_in_app", "steer_app", SlideQuiz.toolName]

    private static let windowArgument: [String: Any] = [
        "type": "string",
        "description": "Which ForeverLM window: an id from get_app_context, or other for the one not used last. Left out, the window that shows it already, else the one used last.",
    ]
    private static let frontArgument: [String: Any] = [
        "type": "boolean",
        "description": "Bring ForeverLM to the front with the keyboard. Only when they ask to go to it, or cannot see its window: they may be typing here. Defaults to false.",
    ]
    private static let onlyWhenAsked = "Change their view only when they ask for it in this conversation, never as a side effect of other work."

    static var appViewToolDefs: [MCPToolDef] {
        [
            MCPToolDef(
                name: "open_in_app",
                description: "Show one of the learner's things in the ForeverLM window on this Mac, as a click on it would. A deck opens at the slide you name; a slide by its slide_id; a source in the Reader, at a moment (at), at one of its slides (slide), or at a page, figure or passage; a canvas at one of its cards; a notebook in its workspace; a doc in Docs; a chat in the chat panel; a course on its page; a course quiz is taken; an idea opens; space shows the Space's All list; plugins the Plugins place, at one plugin's page when id names it (x, youtube, google_drive, apple_calendar, slack, github, notion, build_your_own_plugin). Use it whenever they ask to open, show, go to or switch to something: listing or loading it for yourself changes nothing on screen. A source already open in a window moves there and is not opened again. Then steer_app goes on to the next slide or plays. \(onlyWhenAsked) Answers with the window, what shows, and in_view: whether they can see it. Writes nothing to the library. Needs a Studio window open.",
                inputSchema: [
                    "type": "object",
                    "properties": [
                        "kind": ["type": "string", "enum": MCPDataStore.openInAppKinds, "description": "What to open."],
                        "id": ["type": "string", "description": "Its id from the list tools or the call that created it (deck_id, slide_id, source_id, canvas_id, notebook, doc, chat, course, quiz or idea id), or a plugin's id. Omit for space, and for plugins to show every plugin."],
                        "slide": ["type": "integer", "description": "With kind deck or source: the slide's number, counted from 1. In a talk, the slides taken from its picture; in a PDF, its page."],
                        "at": ["type": "string", "description": "With kind source: the moment of a video, recording or podcast, in seconds or as 12:34."],
                        "play": ["type": "boolean", "description": "With at: play from there. Defaults to false, which holds a video still at that moment."],
                        "page": ["type": "integer", "description": "With kind source: a PDF's page, counted from 1 within the source."],
                        "figure": ["type": "string", "description": "With kind source: a figure of a paper to outline, such as Figure 2b."],
                        "passage": ["type": "string", "description": "With kind source: words copied from its text, to scroll to and mark."],
                        "card": ["type": "string", "description": "With kind canvas: the card to go to, by item_id as get_knowledge_map gives it."],
                        "side_by_side": ["type": "boolean", "description": "Only with kind doc: true opens the Page beside what the learner is reading or watching, so the video or paper stays on screen on the left and the Page is on the right. Use it when they ask for notes next to the source they have open."],
                        "window": windowArgument,
                        "bring_to_front": frontArgument,
                    ] as [String: Any],
                    "required": ["kind"],
                ]
            ),
            MCPToolDef(
                name: "steer_app",
                description: "Go on from what the ForeverLM window shows: the next or previous slide, or one by number, of the deck or talk on screen (with only a video showing, its slides open at the one it stands on); or play, pause or move the video or recording in the Reader. Playing from a talk's slide closes the slides and plays from that moment. Open something first with open_in_app; get_app_context says what shows. \(onlyWhenAsked) Answers with the slide or moment now showing, the window, and in_view: whether they can see it. To quiz them slide by slide use open_quiz_slide.",
                inputSchema: [
                    "type": "object",
                    "properties": [
                        "action": ["type": "string", "enum": AppViewStep.Action.allCases.map(\.rawValue), "description": "What to do."],
                        "slide": ["type": "integer", "description": "With go_to_slide: its number, counted from 1."],
                        "at": ["type": "string", "description": "With seek, or play from another place: the moment, in seconds or as 12:34."],
                        "window": windowArgument,
                        "bring_to_front": frontArgument,
                    ] as [String: Any],
                    "required": ["action"],
                ]
            ),
            MCPToolDef(
                name: SlideQuiz.toolName,
                description: "Quiz the learner on the slides of a deck or a talk, one slide at a time: opens one slide alone in their ForeverLM window and gives you its picture, its words, what the speaker said over it and for how long, and the papers printed on it, with the rules for asking and grading. Call it at once when they want to be quizzed on slides, a deck or a talk, or to go through slides and explain them (\"quiz me on this deck\", \"let's walk through each slide\"), and again for every next slide. Without deck_id and source_id it takes the deck or talk on screen in ForeverLM. It brings all you need for a slide: write no plan first, and do not read the transcript or open the source yourself. A score is kept on the slide's review schedule.",
                inputSchema: [
                    "type": "object",
                    "properties": [
                        "deck_id": ["type": "string", "description": "A deck, from list_slide_decks. Leave out both ids for what is on screen."],
                        "source_id": ["type": "string", "description": "Or a video or recording with slides in the library."],
                        "slide": ["type": "integer", "description": "Which slide to open, counted from 1 as the slides' page counts them. Defaults to 1. Leave it out with graded_slide to end the quiz."],
                        "graded_slide": ["type": "integer", "description": "The slide you have just graded."],
                        "score": ["type": "number", "description": "Its final score out of 10."],
                        "comes_back": ["type": "boolean", "description": "Whether the graded slide comes back in their daily review: true for one the argument rests on or whose point they missed, false for one shown in passing."],
                    ] as [String: Any],
                    "required": [] as [String],
                ]
            ),
        ]
    }
}
