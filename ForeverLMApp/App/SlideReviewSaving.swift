import AppKit
import SwiftUI

/// What the Mac lends a review of a story's cards (`SlideReview`): the chat's model, and the
/// learner's reviews, where it is kept as the Feynman Technique's chats are.
extension StudioViewModel {
    func slideReviewHost(card: ArtifactRecord) -> SlideReviewHost {
        var host = slideReviewHost(title: card.title, subjectID: card.id, subjectType: "concept_card")
        host.grade = { [weak self] item, grade in
            self?.recordSiteRecall(artifactID: card.id, page: SiteFilePath.entryFile, figureID: item.scheduleID, grade: grade)
        }
        host.address = { ConceptCardLink.address(card.id, part: $0.isEmpty ? nil : $0) }
        host.schedule = { SiteRecallState(storedValue: Preferences.value(Prefs.Families.siteRecall.key(card.id))) }
        return host
    }

    private func slideReviewHost(title: String, subjectID: String, subjectType: String) -> SlideReviewHost {
        let ai = aiService
        let keeper = SlideReviewKeeper(storage: storage)
        return SlideReviewHost(
            ask: { system, message, check in
                guard let config = KeychainService.resolveConfig(for: .chat) else { throw ExplainLaterError.noModel }
                return try await ai.call(
                    config: config, system: system, user: message, maxTokens: SlideReview.maxTokens,
                    allowsResponseCache: false, jsonMode: true, validateResponse: check,
                    sourceTitle: title, subjectID: subjectID, subjectType: subjectType
                )
            },
            save: { record in
                let config = KeychainService.resolveConfig(for: .chat)
                try await keeper.keep(record, provider: config?.provider.rawValue, model: config?.model)
            }
        )
    }

    // MARK: Slides on a canvas

    /// **Explain ▸** on a canvas's slides: one after another, or as one argument. One slide has the
    /// slides nested under it as its deeper ones, and is told with its own or its neighbours;
    /// several chosen are the argument themselves, in the canvas's order.
    func explainSlides(_ refs: [String], asLine: Bool, on model: KnowledgeMapModel) async {
        let order = KnowledgeMapSlides.order(
            layout: model.layout, isKnown: { model.nodesByRef[$0] != nil }, isSlide: { model.nodesByRef[$0]?.slide == true },
            cardSize: { ref in (model.layout.placements[ref]?.w ?? KnowledgeMap.cardWidth, model.cardHeight(of: ref)) }
        )
        let chosen = Set(refs)
        let isPicked = asLine && refs.count > 1
        let slides = order.compactMap { place -> (figure: KnowledgeMapFigureCard, level: Int)? in
            guard let figure = model.figureCards[place.ref], !isPicked || chosen.contains(place.ref) else { return nil }
            return (figure, isPicked ? 0 : place.level)
        }
        let deck = await slideDeck(title: canvasDisplayName(model.mapID), slides: slides)
        let cards = deck.map.order.filter { id in deck.figures[id].map { chosen.contains($0.ref) } ?? false }
        let items: [SlideReview.Item] = if isPicked {
            [SlideReview.Item(card: "", isLine: true)]
        } else if asLine {
            cards.first.flatMap { SlideReview.line(at: $0, in: deck.map) }.map { [$0] } ?? []
        } else {
            cards.map { SlideReview.Item(card: $0) }
        }
        guard !items.isEmpty else {
            showToast(asLine ? "This slide stands alone: there are no others to fit it to" : "These slides could not be read")
            return
        }
        model.slideReview = KnowledgeMapSlideReview(
            deck: deck, items: items, placeID: model.mapID, host: slideReviewHost(deck, subjectID: model.mapID)
        )
    }

    /// Slides explained before from a canvas, due again: over the window Memory's Review is in.
    func explainSlides(_ due: SiteRecallDue) async {
        guard let review = await slideReview(due) else { return }
        CanvasSheetPresenter.present(self, size: Self.slideSheetSize) { close in
            review.view { _ in close() }
        }
    }

    private static var slideSheetSize: NSSize { NSSize(width: 1000, height: 680) }

    /// Memory's Start Review: the slides due, one after another, then today's cards.
    func startSlideSitting(_ due: [SiteRecallDue], cardsFollow: Bool, scope: MemoryReviewScope, in window: StudioWindowState) {
        let stops = due.map { due in
            SlideSittingView.Stop(count: due.figureIDs.count) { [weak self] in await self?.sittingReview(due) }
        }
        CanvasSheetPresenter.present(self, size: Self.slideSheetSize) { [weak self] close in
            SlideSittingView(stops: stops, cardsFollow: cardsFollow) { toCards in
                close()
                guard toCards, let self else { return }
                self.inWindow(window) { self.startCardReview(scope: scope) }
            }
            .modifier(SlideSittingClock(storage: self?.storage))
        }
    }

    private func sittingReview(_ due: SiteRecallDue) async -> SlideSittingView.Review? {
        guard due.kind == .story else {
            guard let review = await slideReview(due) else { return nil }
            return SlideSittingView.Review(map: review.deck.map, pictures: review.pictures, items: review.items, placeID: review.placeID, host: review.host)
        }
        guard let card = artifacts.first(where: { $0.id == due.artifactID }), let site = await conceptStorySite(of: card) else { return nil }
        let host = slideReviewHost(card: card)
        return .story(site, items: due.figureIDs.compactMap { SlideReview.Item(scheduleID: $0, in: site.map) }, host: host)
    }

    /// The story a concept card's files hold; nil for a card that is a page.
    func conceptStorySite(of card: ArtifactRecord) async -> ConceptStorySite? {
        guard let siteID = LinkedPage.localSiteID(fromURLString: card.linkedURL),
              let address = card.linkedURL.flatMap(URL.init(string:)) else { return nil }
        let folder = LocalSiteSchemeHandler.siteDirectory(
            artifactID: siteID, contentRoot: URL(fileURLWithPath: StorageService.libraryRootPath, isDirectory: true)
        )
        return await ConceptStorySite.read(cardID: card.id, address: address, directory: folder, revision: "\(card.updatedAt.timeIntervalSince1970)")
    }

    /// Prof's morning over the window: the new slides, then those to explain. No card follows.
    func startProfMorning(stories: [ConceptStorySite], asked: (story: String, card: String)?, due: [SiteRecallDue], onEnd: @escaping () -> Void) {
        let stops = due.map { due in
            SlideSittingView.Stop(count: due.figureIDs.count) { [weak self] in await self?.sittingReview(due) }
        }
        CanvasSheetPresenter.present(self, size: Self.slideSheetSize) { [weak self] close in
            let end = {
                close()
                onEnd()
            }
            ProfMorningSitting(stories: stories, asked: asked, explains: !stops.isEmpty, openLink: { link in
                end()
                self?.openStoryLink(link)
            }, end: end) {
                SlideSittingView(stops: stops, cardsFollow: false) { _ in end() }
                    .modifier(SlideSittingClock(storage: self?.storage))
            }
        }
    }

    private func slideReview(_ due: SiteRecallDue) async -> KnowledgeMapSlideReview? {
        guard let site = pageRecord(id: due.artifactID),
              let siteID = LinkedPage.localSiteID(fromURLString: site.linkedURL) else { return nil }
        let folder = LocalSiteSchemeHandler.siteDirectory(
            artifactID: siteID, contentRoot: URL(fileURLWithPath: StorageService.libraryRootPath, isDirectory: true)
        )
        let marked = await Task.detached(priority: .userInitiated) {
            SiteRecallFigures.figuresByPage(inSite: folder, canvasMarks: true).first { $0.page == due.page }?.figures ?? []
        }.value
        let wanted = Set(due.figureIDs)
        let slides = marked.filter { wanted.contains($0.id) }.map { figure in
            (figure: KnowledgeMapFigureCard(
                artifactID: site.id, siteID: siteID, siteTitle: site.title, revision: Int(site.updatedAt.timeIntervalSince1970),
                page: due.page, figureID: figure.id, question: figure.question, recalls: figure.recalls
            ), level: 0)
        }
        guard !slides.isEmpty else { return nil }
        let deck = await slideDeck(title: site.title, slides: slides)
        return KnowledgeMapSlideReview(
            deck: deck, items: deck.map.order.map { SlideReview.Item(card: $0) }, placeID: site.id, host: slideReviewHost(deck, subjectID: site.id)
        )
    }

    /// Each slide comes back on its site's own schedule, wherever it was explained. A line told on a
    /// canvas has none: it is the canvas's order, which no site holds.
    private func slideReviewHost(_ deck: KnowledgeMapSlideReview.Deck, subjectID: String) -> SlideReviewHost {
        var host = slideReviewHost(title: deck.map.story.title, subjectID: subjectID, subjectType: "canvas")
        host.grade = { [weak self] item, grade in
            guard !item.isLine, let figure = deck.figures[item.card] else { return }
            self?.recordSiteRecall(artifactID: figure.artifactID, page: figure.page, figureID: figure.figureID, grade: grade)
        }
        host.address = { deck.figures[$0].map { ConceptCardLink.address($0.artifactID, part: $0.figureID) } }
        return host
    }

    /// The slides with their words, read from the pages they are on; one that shows a story's card
    /// has that card's own title and words.
    private func slideDeck(title: String, slides: [(figure: KnowledgeMapFigureCard, level: Int)]) async -> KnowledgeMapSlideReview.Deck {
        let root = URL(fileURLWithPath: StorageService.libraryRootPath, isDirectory: true)
        var folders: [String: URL] = [:]
        for slide in slides { folders[slide.figure.siteID] = LocalSiteSchemeHandler.siteDirectory(artifactID: slide.figure.siteID, contentRoot: root) }
        let sites = folders
        let read = await Task.detached(priority: .userInitiated) { () -> [SlideReviewDeck.Slide] in
            var pages: [String: String] = [:]
            var stories: [String: ConceptStoryMap] = [:]
            for (site, folder) in sites {
                if let data = try? Data(contentsOf: folder.appendingPathComponent(ConceptStory.fileName)), let story = try? ConceptStory.decoded(data) {
                    stories[site] = ConceptStoryMap(story)
                }
            }
            return slides.enumerated().map { index, slide in
                let figure = slide.figure, id = "s\(index + 1)"
                if let card = stories[figure.siteID]?[figure.figureID]?.card {
                    return SlideReviewDeck.Slide(id: id, level: slide.level, title: card.title, words: card.words.joined(separator: " "))
                }
                let key = figure.siteID + "/" + figure.page
                if pages[key] == nil, let folder = sites[figure.siteID] {
                    pages[key] = (try? String(contentsOf: folder.appendingPathComponent(figure.page), encoding: .utf8)) ?? ""
                }
                return SlideReviewDeck.Slide(id: id, level: slide.level, title: figure.question,
                                             words: SlideReviewDeck.words(ofElement: figure.figureID, inHTML: pages[key] ?? ""))
            }
        }.value
        let figures = Dictionary(uniqueKeysWithValues: slides.enumerated().map { ("s\($0.offset + 1)", $0.element.figure) })
        return KnowledgeMapSlideReview.Deck(map: SlideReviewDeck.map(title: title, slides: read), figures: figures)
    }
}

/// A review of slides that are photographs of their pages, on a canvas or in a sheet.
struct KnowledgeMapSlideReview: Identifiable {
    struct Deck {
        let map: ConceptStoryMap
        /// Each card's slide, by the card's id in `map`.
        let figures: [String: KnowledgeMapFigureCard]
    }

    let id = UUID()
    let deck: Deck
    let items: [SlideReview.Item]
    /// Whose choice of detail it keeps: the canvas's, or the site's.
    let placeID: String
    let host: SlideReviewHost

    @MainActor
    var pictures: SlideReviewPictures {
        let deck = deck
        return SlideReviewPictures(still: { id in
            guard let figure = deck.figures[id] else { return nil }
            return await KnowledgeMapFigurePictures.shared.pictures(for: [figure])[figure.ref]?
                .cgImage(forProposedRect: nil, context: nil, hints: nil)
        })
    }

    /// `close` is given the ref of the slide the review was left at.
    @MainActor
    func view(close: @escaping (String) -> Void) -> some View {
        let deck = deck, placeID = placeID
        return SlideReviewView(
            map: deck.map,
            pictures: pictures,
            items: items, depth: ConceptStoryPlace.held(for: placeID).depth ?? 0, host: host,
            onDepth: { ConceptStoryPlace.keepDepth($0, for: placeID) }
        ) { id in
            close(deck.figures[id]?.ref ?? deck.map.order.first.flatMap { deck.figures[$0]?.ref } ?? "")
        }
    }
}

/// Slides explained in a memory session count toward the day's minutes, as cards do.
private struct SlideSittingClock: ViewModifier {
    private final class Owner {}
    let storage: StorageService?
    @State private var owner = Owner()
    @State private var panel = UUID()

    private var sittingID: String { "slides-\(panel.uuidString)" }

    func body(content: Content) -> some View {
        content
            .onAppear {
                guard let storage else { return }
                MemoryReviewEngagementTracker.shared.present(owner: owner, panel: panel, sessionID: sittingID, storage: storage)
            }
            .onDisappear {
                let tracker = MemoryReviewEngagementTracker.shared
                tracker.dismiss(panel: panel)
                // The deck says the day is done; the cards after it do not say it again.
                if let celebration = tracker.celebration, celebration.sessionID == sittingID { tracker.acknowledgeCelebration(celebration.id) }
            }
    }
}

/// Writes a review's answers as they come. Each save holds all of them; those already written are
/// not written again, and one that failed is written with the next.
actor SlideReviewKeeper {
    private let storage: StorageService
    private var written: [String: Int] = [:]
    private var sources: [String: [String]] = [:]

    init(storage: StorageService) { self.storage = storage }

    func keep(_ record: SlideReview.Record, provider: String?, model: String?) async throws {
        if written[record.id] == nil {
            try await storage.createReviewSession(
                id: record.id, topic: record.topic, sourceIDs: record.sourceIDs, startedAt: record.startedAt,
                modelProvider: provider, modelID: model, scheduleActivityAt: record.startedAt, kind: .review, chatKind: .review
            )
            written[record.id] = 0
            sources[record.id] = record.sourceIDs
        } else if sources[record.id] != record.sourceIDs {
            // The review went on to a card about another source.
            try await storage.updateReviewSessionSources(sessionID: record.id, sourceIDs: record.sourceIDs)
            sources[record.id] = record.sourceIDs
        }
        for exchange in record.exchanges.dropFirst(written[record.id] ?? 0) {
            let turn = exchange.turn
            let sequence = try await storage.addReviewExchange(
                sessionID: record.id, question: turn.question, answer: turn.answer, evaluation: turn.said,
                score: turn.verdict?.score, knowledgeNote: exchange.note, sourceRefs: exchange.sourceIDs, answeredAt: turn.at
            )
            written[record.id, default: 0] += 1
            if exchange.explainsSource, let verdict = turn.verdict.flatMap({ TeachBack.Verdict(rawValue: $0.rawValue) }) {
                try await storage.recordTeachBackExplanation(
                    sessionID: record.id, sequence: sequence,
                    explanation: TeachBack.Explanation(sourceIDs: exchange.sourceIDs, verdict: verdict)
                )
            }
        }
        try await storage.completeReviewSession(
            sessionID: record.id, summary: record.summary, endedAt: record.exchanges.last?.turn.at ?? record.startedAt
        )
    }
}
