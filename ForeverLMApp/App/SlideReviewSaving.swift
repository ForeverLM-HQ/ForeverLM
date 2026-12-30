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

    // MARK: The slides of a deck

    /// **Explain ▸** on a deck's page, at the slide shown there.
    enum DeckExplaining {
        /// What the one slide shows.
        case slide
        /// The story of the slides under it.
        case under
        /// The story of the whole deck, a long one in parts, from the part that slide is in.
        case story
    }

    /// `show` is given the slide the review was left at.
    func explainDeck(_ deck: LibraryDeck, _ asked: DeckExplaining, at slideID: String, show: @escaping (String) -> Void) async {
        let all = slides(ofDeck: deck)
        guard let at = all.firstIndex(where: { $0.slide.id.lowercased() == slideID.lowercased() }) else { return }
        let end = all[(at + 1)...].firstIndex { $0.level <= all[at].level } ?? all.count
        let chosen = asked == .story ? Array(all) : Array(all[at..<end])
        var figures: [(figure: KnowledgeMapFigureCard, level: Int)] = [], names: [String: String] = [:], shown: [String: Slide] = [:]
        for entry in chosen {
            guard let figure = await LibraryDeckCard.figure(of: entry.slide) else { continue }
            figures.append((figure, entry.level))
            let id = "s\(figures.count)"
            shown[id] = entry.slide
            if let name = deck.names[entry.slide.id.lowercased()] { names[id] = name }
        }
        let talk = slideTalks.url(of: deck.id).flatMap { slideTalkSourceID($0) }
        let source = figures.count > 1 ? talk.flatMap { id in articlesById[id].map { ConceptStory.Source(id: id, name: $0.title) } } : nil
        let isStory = asked == .story
        let read = await slideDeck(title: deck.name, slides: figures, source: source) { slides in
            isStory ? SlideReviewDeck.parts(slides, names: names) : slides
        }
        let here = shown.first { $0.value.id.lowercased() == slideID.lowercased() }?.key
        let items: [SlideReview.Item] = switch asked {
        case .slide: here.map { [SlideReview.Item(card: $0)] } ?? []
        case .under: here.map { [SlideReview.Item(card: $0, isLine: true)] } ?? []
        case .story: SlideReviewDeck.stories(in: read.map, from: here)
        }
        guard !items.isEmpty else {
            showToast("These slides could not be read")
            return
        }
        let slides = shown
        let pictures = SlideReviewPictures(still: { id in
            guard let slide = slides[id] else { return nil }
            return await LibraryDeckPictures.prepare(slide)?.cgImage(forProposedRect: nil, context: nil, hints: nil)
        })
        presentSlideReview(map: read.map, pictures: pictures, items: items, start: asked == .story ? here : nil, placeID: deck.id, host: slideReviewHost(read, subjectID: deck.id, deckID: deck.id)) { id in
            if let slide = slides[id] { show(slide.id.lowercased()) }
        }
    }

    /// The same for the slides taken from a talk's picture, whose words are known to the second.
    func explainTalk(_ article: StudioArticle, slides frames: [YouTubeSlideFrameContext], said: [Int: String], asStory: Bool,
                     at index: Int, show: @escaping (Int) -> Void) {
        guard frames.indices.contains(index) else { return }
        let title = displayTitle(for: article)
        let slides = frames.enumerated().map { offset, frame in
            SlideReviewDeck.Slide(
                id: "s\(offset + 1)", level: 0,
                title: DeckSlide(sourceID: article.id, number: offset + 1, place: .frame(frame), text: frame.recognizedText).title(inDeck: title),
                words: frame.recognizedText
            )
        }
        let map = SlideReviewDeck.map(
            title: title, slides: asStory ? SlideReviewDeck.parts(slides) : slides,
            source: frames.count > 1 ? ConceptStory.Source(id: article.id, name: title) : nil
        )
        let here = "s\(index + 1)"
        let items = asStory ? SlideReviewDeck.stories(in: map, from: here) : [SlideReview.Item(card: here)]
        guard !items.isEmpty else {
            showToast("One slide alone tells no story")
            return
        }
        let byID = Dictionary(uniqueKeysWithValues: zip(slides.map(\.id), frames))
        var host = slideReviewHost(title: title, subjectID: article.id, subjectType: "source")
        host.address = { byID[$0].flatMap { SlideTalks.address(ofSource: article.id, seconds: $0.timeSeconds) } }
        host.background = { [weak self] in
            var background = SlideReview.Background()
            for (id, frame) in byID { background.said[id] = said[frame.index] }
            guard let self else { return background }
            var printed: [PrintedOnSlides] = []
            for paper in await self.loadCitedPapers(forSourceID: article.id) where paper.status != .dismissed {
                let cards = slides.map(\.id).filter { byID[$0]?.imagePath == paper.slideImagePath }
                if !cards.isEmpty { printed.append(PrintedOnSlides(doi: paper.doi, title: paper.title, cards: cards)) }
            }
            background.papers = await self.papers(printed)
            return background
        }
        let pictures = SlideReviewPictures(still: { id in
            guard let path = byID[id]?.imagePath else { return nil }
            return await Task.detached(priority: .userInitiated) {
                SlideMarginThumb.loadThumbnail(path: path, maxPixel: 1_600)?.cgImage(forProposedRect: nil, context: nil, hints: nil)
            }.value
        })
        presentSlideReview(map: map, pictures: pictures, items: items, start: here, placeID: article.id, host: host) { id in
            if let at = slides.firstIndex(where: { $0.id == id }) { show(at) }
        }
    }

    /// One slide in a sheet; a story over the whole window, with room to write (`SlideStoryView`).
    private func presentSlideReview(map: ConceptStoryMap, pictures: SlideReviewPictures, items: [SlideReview.Item], start: String?, placeID: String,
                                    host: SlideReviewHost, close: @escaping (String) -> Void) {
        let depth = ConceptStoryPlace.held(for: placeID).depth ?? 0
        guard items.first?.isLine != true else {
            let window = (NSApp.keyWindow ?? NSApp.mainWindow)?.contentLayoutRect.size ?? Self.slideSheetSize
            let size = NSSize(width: max(Self.slideSheetSize.width, window.width), height: max(Self.slideSheetSize.height, window.height))
            CanvasSheetPresenter.present(self, size: size) { end in
                SlideStoryView(map: map, pictures: pictures, items: items, start: start, placeID: placeID, depth: depth, host: host,
                               onDepth: { ConceptStoryPlace.keepDepth($0, for: placeID) }) { id in
                    end()
                    close(id)
                }
            }
            return
        }
        CanvasSheetPresenter.present(self, size: Self.slideSheetSize) { end in
            SlideReviewView(map: map, pictures: pictures, items: items, depth: depth, host: host,
                            onDepth: { ConceptStoryPlace.keepDepth($0, for: placeID) }) { id in
                end()
                close(id)
            }
        }
    }

    // MARK: What the slides are from

    /// A paper named on slides, before anything of it was read.
    private struct PrintedOnSlides {
        let doi: String?
        let title: String
        let cards: [String]
    }

    /// The talk and the papers behind slides of the library: the words said over the moment a slide
    /// was taken from, or over the frames of its linked talk that show it, and the papers it links.
    private func slideBackground(_ deck: KnowledgeMapSlideReview.Deck, deckID: String) async -> SlideReview.Background {
        struct Page: Sendable {
            let id: String
            let slideID: String
            let text: String
            /// `<source>#t=<seconds>` for a slide taken from a video (`DeckSlide.key`).
            let key: String?
            let papers: [DeckPaper]
        }
        let root = URL(fileURLWithPath: StorageService.libraryRootPath, isDirectory: true)
        let asked = deck.map.order.compactMap { id -> (id: String, slideID: String, page: URL, text: String)? in
            guard let figure = deck.figures[id], figure.own == true else { return nil }
            let page = LocalSiteSchemeHandler.siteDirectory(artifactID: figure.siteID, contentRoot: root).appendingPathComponent(figure.page)
            return (id, figure.artifactID, page, (deck.map[id]?.card.words ?? []).joined(separator: " "))
        }
        let pages = await Task.detached(priority: .userInitiated) {
            asked.map { slide -> Page in
                let html = (try? String(contentsOf: slide.page, encoding: .utf8)) ?? ""
                return Page(id: slide.id, slideID: slide.slideID, text: slide.text, key: DeckSlidePage.key(inHTML: html),
                            papers: DeckPaper.papers(on: [(slideID: slide.slideID, html: html)]))
            }
        }.value

        var background = SlideReview.Background()
        // A slide's own moment is certain; the others are looked for in the talk they are linked to.
        var moments: [String: [(id: String, place: String)]] = [:], linked: [String: [Page]] = [:]
        for page in pages {
            let parts = (page.key ?? "").split(separator: "#", maxSplits: 1).map(String.init)
            if parts.count == 2, !parts[1].hasPrefix("page=") {
                moments[canonicalSourceID(parts[0]), default: []].append((page.id, parts[1]))
            } else if let url = slideTalks.url(ofSlide: page.slideID, inDeck: deckID), let talk = slideTalkSourceID(url) {
                linked[talk, default: []].append(page)
            }
        }
        for talk in Set(moments.keys).union(linked.keys) {
            guard let content = await storage.loadSourceContent(talk) else { continue }
            let isMeeting = articlesById[talk]?.sourceType == .meeting
            let slides = (linked[talk] ?? []).map { (id: $0.id, text: $0.text) }, exact = moments[talk] ?? []
            let read = await Task.detached(priority: .userInitiated) { () -> (said: [String: String], whole: String) in
                let parsed = YouTubeSlideContentParser.parse(content)
                let transcript = isMeeting ? TranscriptReaderView.normalizedMeetingTranscript(parsed.transcriptContent) : parsed.transcriptContent
                let frames = parsed.displaySlides
                let spoken = SourceImageCatalog.spokenWords(during: frames, transcript: transcript)
                var said: [String: String] = [:]
                for slide in exact {
                    let frame = frames.first { frame in
                        frame.timeSeconds.map { slide.place == "t=\(Int($0))" } ?? (slide.place == "slide=\(frame.index)")
                    }
                    if let words = frame.flatMap({ spoken[$0.index] }) { said[slide.id] = words }
                }
                let shown = SlideReviewDeck.matches(slides, frames: frames.map { (index: $0.index, text: $0.recognizedText) })
                for frame in frames {
                    guard let id = shown[frame.index], let words = spoken[frame.index] else { continue }
                    said[id] = said[id].map { $0 + " " + words } ?? words
                }
                let whole = slides.isEmpty ? "" : YouTubeTranscriptDisplayParser.parse(transcript).segments.map(\.text).joined(separator: " ")
                return (said, whole)
            }.value
            background.said.merge(read.said) { first, _ in first }
            if !read.whole.isEmpty { background.transcript += (background.transcript.isEmpty ? "" : "\n\n") + read.whole }
        }
        // What the speaker means to say stands in where no recording says it.
        for page in pages where background.said[page.id] == nil { background.said[page.id] = slideNotes.text(of: page.slideID) }

        var order: [String] = [], printed: [String: PrintedOnSlides] = [:]
        for page in pages {
            for paper in page.papers {
                if printed[paper.id] == nil { order.append(paper.id) }
                let before = printed[paper.id]?.cards ?? []
                let doi = paper.url.absoluteString.replacingOccurrences(of: "https://doi.org/", with: "")
                printed[paper.id] = PrintedOnSlides(doi: doi.removingPercentEncoding ?? doi, title: paper.title, cards: before + [page.id])
            }
        }
        background.papers = await papers(order.compactMap { printed[$0] })
        return background
    }

    /// The papers with their abstracts from PubMed; for one it has none of, how the library's copy
    /// begins. Without a connection the titles and the library have to do.
    private func papers(_ printed: [PrintedOnSlides]) async -> [SlideReview.Background.Paper] {
        let dois = Array(Set(printed.compactMap { $0.doi?.lowercased() }).sorted().prefix(100))
        var abstracts: [String: String] = [:]
        if !dois.isEmpty {
            do {
                abstracts = try await LiteratureSearch.abstracts(dois: dois)
            } catch {
                logger.error("The abstracts of the papers on slides could not be read: \(error.localizedDescription, privacy: .public)")
            }
        }
        var papers: [SlideReview.Background.Paper] = []
        for paper in printed {
            var text = paper.doi.flatMap { abstracts[$0.lowercased()] } ?? ""
            if text.isEmpty, let doi = paper.doi, let source = librarySourceID(forURL: "https://doi.org/\(doi)"),
               let content = await storage.loadSourceContent(source) {
                let opening = String(content.prefix(8_000))
                let start = opening.range(of: "abstract", options: .caseInsensitive)?.lowerBound ?? opening.startIndex
                text = String(opening[start...].prefix(SlideReview.mostLettersOfPaper))
            }
            papers.append(.init(title: paper.title, text: text, cards: paper.cards))
        }
        return papers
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
                page: due.page, figureID: figure.id, question: figure.question, recalls: figure.recalls,
                own: site.kind == .slide ? true : nil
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
    private func slideReviewHost(_ deck: KnowledgeMapSlideReview.Deck, subjectID: String, deckID: String = "") -> SlideReviewHost {
        var host = slideReviewHost(title: deck.map.story.title, subjectID: subjectID, subjectType: "canvas")
        host.grade = { [weak self] item, grade in
            guard !item.isLine, let figure = deck.figures[item.card] else { return }
            self?.recordSiteRecall(artifactID: figure.artifactID, page: figure.page, figureID: figure.figureID, grade: grade)
        }
        host.address = { deck.figures[$0].map { ConceptCardLink.address($0.artifactID, part: $0.figureID) } }
        host.background = { [weak self] in
            // Figures of a site say what they are about on their own page.
            guard deck.figures.values.contains(where: { $0.own == true }) else { return nil }
            return await self?.slideBackground(deck, deckID: deckID)
        }
        return host
    }

    /// The slides with their words, read from the pages they are on; one that shows a story's card
    /// has that card's own title and words.
    private func slideDeck(
        title: String, slides: [(figure: KnowledgeMapFigureCard, level: Int)], source: ConceptStory.Source? = nil,
        arranged: ([SlideReviewDeck.Slide]) -> [SlideReviewDeck.Slide] = { $0 }
    ) async -> KnowledgeMapSlideReview.Deck {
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
                let html = pages[key] ?? ""
                return SlideReviewDeck.Slide(id: id, level: slide.level, title: figure.question,
                                             words: DeckSlidePage.words(inHTML: html) ?? SlideReviewDeck.words(ofElement: figure.figureID, inHTML: html))
            }
        }.value
        let figures = Dictionary(uniqueKeysWithValues: slides.enumerated().map { ("s\($0.offset + 1)", $0.element.figure) })
        return KnowledgeMapSlideReview.Deck(map: SlideReviewDeck.map(title: title, slides: arranged(read), source: source), figures: figures)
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
