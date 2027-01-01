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
        let (read, shown) = await readDeck(deck, chosen, inParts: asked == .story)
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
        presentSlideReview(map: read.map, pictures: pictures, items: items, start: asked == .story ? here : nil, placeID: deck.id,
                           host: slideReviewHost(read, subjectID: deck.id, deckID: deck.id, isWhole: asked == .story)) { id in
            if let slide = slides[id] { show(slide.id.lowercased()) }
        }
    }

    /// The same for the slides taken from a talk's picture, whose words are known to the second.
    func explainTalk(_ article: StudioArticle, slides frames: [YouTubeSlideFrameContext], said: [Int: String], asStory: Bool,
                     at index: Int, show: @escaping (Int) -> Void) {
        guard frames.indices.contains(index) else { return }
        let read = talkReview(article, slides: frames, said: said, asStory: asStory)
        let here = "s\(index + 1)"
        let items = asStory ? SlideReviewDeck.stories(in: read.map, from: here) : [SlideReview.Item(card: here)]
        guard !items.isEmpty else {
            showToast("One slide alone tells no story")
            return
        }
        presentSlideReview(map: read.map, pictures: read.pictures, items: items, start: here, placeID: article.id, host: read.host) { id in
            if let at = Int(id.dropFirst()), frames.indices.contains(at - 1) { show(at - 1) }
        }
    }

    /// A talk's slides as cards, `s1` for the first, with what it lends a review of them.
    private func talkReview(
        _ article: StudioArticle, slides frames: [YouTubeSlideFrameContext], said: [Int: String], asStory: Bool
    ) -> (map: ConceptStoryMap, pictures: SlideReviewPictures, host: SlideReviewHost) {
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
        let byID = Dictionary(uniqueKeysWithValues: zip(slides.map(\.id), frames))
        var host = slideReviewHost(title: title, subjectID: article.id, subjectType: "source")
        host.grade = { [weak self] item, grade in
            guard let token = item.isLine ? item.scheduleID : byID[item.card].map({ SlideSet.token(ofFrame: $0.timeSeconds, index: $0.index) }) else { return }
            self?.recordSiteRecall(artifactID: article.id, page: SiteFilePath.entryFile, figureID: token, grade: grade)
        }
        host.address = { byID[$0].flatMap { SlideTalks.address(ofSource: article.id, seconds: $0.timeSeconds) } }
        host.background = { [weak self] in
            var background = SlideReview.Background()
            let stays = Self.stays(on: frames, spoken: said)
            for (id, frame) in byID {
                background.said[id] = said[frame.index]
                background.stays[id] = stays[frame.index]
            }
            guard let self else { return background }
            var printed: [PrintedOnSlides] = []
            for paper in await self.loadCitedPapers(forSourceID: article.id) where paper.status != .dismissed {
                let printedOn = VideoCitedPaperWindow.slide(for: paper, in: frames)?.index
                let cards = slides.map(\.id).filter { byID[$0] != nil && byID[$0]?.index == printedOn }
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
        return (map, pictures, host)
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
    /// `papers` false leaves those out, which are asked for on the web.
    private func slideBackground(_ deck: KnowledgeMapSlideReview.Deck, deckID: String, papers readsPapers: Bool = true) async -> SlideReview.Background {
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
            let read = await Task.detached(priority: .userInitiated) { () -> (said: [String: String], points: [String: [SpokenPoint]], stays: [String: SlideReview.Stay], whole: String) in
                let parsed = YouTubeSlideContentParser.parse(content)
                let transcript = isMeeting ? TranscriptReaderView.normalizedMeetingTranscript(parsed.transcriptContent) : parsed.transcriptContent
                let frames = parsed.displaySlides
                let speech = SlideSpeech(slides: frames, transcript: transcript)
                let spoken = speech.words
                let stood = Self.stays(on: frames, spoken: spoken)
                let written = speech.points(parsed.points)
                var points: [String: [SpokenPoint]] = [:]
                var said: [String: String] = [:], stays: [String: SlideReview.Stay] = [:]
                for slide in exact {
                    if let frame = YouTubeSlideFrameContext.frame(at: slide.place, in: frames), let words = spoken[frame.index] {
                        said[slide.id] = words
                        points[slide.id] = written[frame.index]
                        stays[slide.id] = stood[frame.index]
                    }
                }
                let shown = SlideReviewDeck.matches(slides, frames: frames.map { (index: $0.index, text: $0.recognizedText) })
                for frame in frames {
                    guard let id = shown[frame.index], let words = spoken[frame.index] else { continue }
                    said[id] = said[id].map { $0 + " " + words } ?? words
                    points[id, default: []] += written[frame.index] ?? []
                    if let stay = stood[frame.index] { stays[id] = stays[id]?.adding(stay) ?? stay }
                }
                let whole = slides.isEmpty ? "" : YouTubeTranscriptDisplayParser.parse(transcript).segments.map(\.text).joined(separator: " ")
                return (said, points, stays, whole)
            }.value
            background.said.merge(read.said) { first, _ in first }
            background.points.merge(read.points) { first, _ in first }
            background.stays.merge(read.stays) { first, _ in first }
            if !read.whole.isEmpty { background.transcript += (background.transcript.isEmpty ? "" : "\n\n") + read.whole }
        }
        // What the speaker means to say stands in where no recording says it.
        for page in pages where background.said[page.id] == nil { background.said[page.id] = slideNotes.text(of: page.slideID) }

        guard readsPapers else { return background }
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

    /// How long the talk stayed on each frame, by its number; empty where nothing was said over any.
    private nonisolated static func stays(on frames: [YouTubeSlideFrameContext], spoken: [Int: String]) -> [Int: SlideReview.Stay] {
        let words = spoken.mapValues { $0.split(whereSeparator: \.isWhitespace).count }
        let ordered = frames.compactMap { words[$0.index] }.sorted()
        guard !ordered.isEmpty else { return [:] }
        let usual = ordered[ordered.count / 2], starts = frames.compactMap(\.timeSeconds).sorted()
        var stays: [Int: SlideReview.Stay] = [:]
        for frame in frames {
            var seconds = 0.0
            for window in frame.windows {
                let end = window.end ?? starts.first { $0 > window.start } ?? window.start
                seconds += max(0, end - window.start)
            }
            stays[frame.index] = SlideReview.Stay(seconds: seconds, words: words[frame.index] ?? 0, visits: max(1, frame.windows.count), usualWords: usual)
        }
        return stays
    }

    // MARK: A quiz in a chat, slide by slide

    /// **Slide by Slide in Chat**: a chat of its own that goes through the slides (`SlideQuiz`).
    func requestSlideQuiz(_ launch: SlideQuiz.Launch) {
        reviewChatPanelMode = .chat
        isChatTabActive = true
        readerSelectionExplanationRequest = ReaderSelectionExplanationRequest(slideQuiz: launch)
    }

    /// `open_quiz_slide`: keeps the score of the slide before, opens the next one alone in the
    /// learner's other window, or beside the chat when there is one window, and answers with what an
    /// explanation of it is judged by.
    func openQuizSlide(_ ask: SlideQuiz.Ask, chatWindow: StudioWindowState?, beside companion: StudioCenterTab) async -> ReviewSessionManager.AppToolResult {
        var ask = ask
        if ask.deckID == nil, ask.sourceID == nil {
            guard let shown = slidesOnScreen(chatWindow: chatWindow) else {
                return Self.quizFailure("No deck and no talk with slides is on screen. Find the one they mean with list_slide_decks, or the video with a library search, and pass its deck_id or source_id. If it is not clear which, ask.")
            }
            (ask.deckID, ask.sourceID) = (shown.deckID, shown.sourceID)
        }
        if let id = ask.deckID {
            guard let deck = shownLibraryDeck(id), !deck.isTrashed else { return Self.quizFailure("No deck has deck_id \(id); list_slide_decks lists them.") }
            return await openQuizSlide(ask, of: deck, chatWindow: chatWindow)
        }
        let id = ask.sourceID ?? ""
        guard let article = loadedArticle(forLinkToken: id) else { return Self.quizFailure("No source in the library has source_id \(id).") }
        return await openQuizSlide(ask, of: article, chatWindow: chatWindow, beside: companion)
    }

    private static func quizFailure(_ text: String) -> ReviewSessionManager.AppToolResult { .init(text: "Error: " + text, isError: true) }

    private func openQuizSlide(
        _ ask: SlideQuiz.Ask, of deck: LibraryDeck, chatWindow: StudioWindowState?
    ) async -> ReviewSessionManager.AppToolResult {
        let slides = self.slides(ofDeck: deck).map(\.slide)
        if let graded = ask.graded, let score = ask.score, slides.indices.contains(graded - 1),
           let figure = await LibraryDeckCard.figure(of: slides[graded - 1]) {
            var depth: SlideReview.Stay.Depth?
            if ask.comesBack == nil {
                let read = await slideDeck(title: deck.name, slides: [(figure: figure, level: 0)])
                depth = await slideBackground(read, deckID: deck.id, papers: false).stays.values.first?.depth
            }
            let grade = SlideQuiz.grade(score)
            recordSiteRecall(artifactID: figure.artifactID, page: figure.page, figureID: figure.figureID, grade: grade,
                             rests: SlideQuiz.rests(ask.comesBack, depth: depth, grade: grade))
        }
        guard let number = ask.number, number <= slides.count || ask.graded == nil else { return .init(text: SlideQuiz.finished, isError: false) }
        guard slides.indices.contains(number - 1) else { return Self.quizFailure("\u{201C}\(deck.name)\u{201D} has \(slides.count) slides.") }
        let slide = slides[number - 1]
        guard let figure = await LibraryDeckCard.figure(of: slide) else { return Self.quizFailure("Slide \(number) could not be read. Go on with slide \(number + 1).") }
        guard let window = quizWindow(besides: chatWindow, shows: { SpaceDestination(key: $0.spaceDestinationKey).deckID == deck.id }) else {
            return Self.quizFailure("No ForeverLM window is open to show the slide in.")
        }
        showSlide(slide.id, inDeck: deck.id, in: window, isQuiz: true)
        bringIntoView(window, behind: chatWindow)

        let read = await slideDeck(title: deck.name, slides: [(figure: figure, level: 0)])
        let background = await slideBackground(read, deckID: deck.id)
        let card = read.map.order.first ?? ""
        var material = SlideQuiz.Material(
            place: ("deck_id", deck.id), title: deck.name, number: number, count: slides.count,
            isInOtherWindow: window !== chatWindow, hasPicture: false
        )
        material.words = (read.map[card]?.card.words ?? []).joined(separator: " ")
        material.said = background.said[card]
        material.stay = background.stays[card]
        material.papers = background.papers
        if material.said == nil { material.unmatchedTalk = slideTalks.url(ofSlide: slide.id, inDeck: deck.id).flatMap { slideTalkSourceID($0) } }
        let picture = await LibraryDeckPictures.jpeg(of: slide)
        material.hasPicture = picture != nil
        return .init(text: SlideQuiz.message(material), isError: false, images: picture.map { [AIChatImage(data: $0, mediaType: "image/jpeg")] } ?? [])
    }

    private func openQuizSlide(
        _ ask: SlideQuiz.Ask, of article: StudioArticle, chatWindow: StudioWindowState?, beside companion: StudioCenterTab
    ) async -> ReviewSessionManager.AppToolResult {
        guard let read = await talkSlides(of: article) else {
            return Self.quizFailure("\u{201C}\(displayTitle(for: article))\u{201D} is no talk with slides. For a PDF of slides, make a deck of it first with save_slide_deck.")
        }
        guard !read.frames.isEmpty else { return Self.quizFailure("No slides were taken from \u{201C}\(displayTitle(for: article))\u{201D} yet. Take them with extract_video_slides, then call this again.") }
        if let graded = ask.graded, let score = ask.score, read.frames.indices.contains(graded - 1) {
            let frame = read.frames[graded - 1], grade = SlideQuiz.grade(score)
            recordSiteRecall(artifactID: article.id, page: SiteFilePath.entryFile, figureID: SlideSet.token(ofFrame: frame.timeSeconds, index: frame.index),
                             grade: grade, rests: SlideQuiz.rests(ask.comesBack, depth: read.stays[frame.index]?.depth, grade: grade))
        }
        guard let number = ask.number, number <= read.frames.count || ask.graded == nil else { return .init(text: SlideQuiz.finished, isError: false) }
        guard read.frames.indices.contains(number - 1) else { return Self.quizFailure("\u{201C}\(displayTitle(for: article))\u{201D} has \(read.frames.count) slides.") }
        let frame = read.frames[number - 1]
        guard let window = quizWindow(besides: chatWindow, shows: { $0.readerSourceID(fallingBackTo: self.selectedArticleId) == article.id }) else {
            return Self.quizFailure("No ForeverLM window is open to show the slide in.")
        }
        window.slideDeckToOpen = SlideDeckRequest(sourceID: article.id, seconds: frame.timeSeconds, isQuiz: true, number: number)
        if window === chatWindow {
            _ = await openSourceBesideChat(article.id, beside: companion, in: window)
        } else {
            await selectArticle(article.id, in: window, revealingReader: true)
        }
        bringIntoView(window, behind: chatWindow)

        var material = SlideQuiz.Material(
            place: ("source_id", article.id), title: displayTitle(for: article), number: number, count: read.frames.count,
            isInOtherWindow: window !== chatWindow, hasPicture: false
        )
        material.words = frame.recognizedText
        material.said = read.said[frame.index]
        material.stay = read.stays[frame.index]
        if material.said == nil { material.unmatchedTalk = article.id }
        material.papers = await papers(printedOn: frame, of: article.id)
        let picture = await Task.detached(priority: .userInitiated) { SourceImageCatalog.renderSlideFrame(frame, crop: nil) }.value
        material.hasPicture = picture != nil
        return .init(text: SlideQuiz.message(material), isError: false, images: picture.map { [AIChatImage(data: $0.data, mediaType: $0.mediaType)] } ?? [])
    }

    private struct TalkSlides: Sendable {
        let frames: [YouTubeSlideFrameContext]
        /// What was said over each, and how long the talk stayed on it, by the frame's number.
        let said: [Int: String]
        let stays: [Int: SlideReview.Stay]
    }

    /// The slides taken from a talk; nil for a source that can have none.
    private func talkSlides(of article: StudioArticle) async -> TalkSlides? {
        guard Self.supportsSlideExtraction(article), let content = await storage.loadSourceContent(article.id) else { return nil }
        let isMeeting = article.sourceType == .meeting
        return await Task.detached(priority: .userInitiated) { () -> TalkSlides in
            let parsed = YouTubeSlideContentParser.parse(content)
            let transcript = isMeeting ? TranscriptReaderView.normalizedMeetingTranscript(parsed.transcriptContent) : parsed.transcriptContent
            let said = SourceImageCatalog.spokenWords(during: parsed.displaySlides, transcript: transcript)
            return TalkSlides(frames: parsed.displaySlides, said: said, stays: Self.stays(on: parsed.displaySlides, spoken: said))
        }.value
    }

    /// The papers on a talk's slide: those recorded for the talk, and those its picture names, which
    /// a talk whose papers were never looked for has too. The learner waits, so a slow lookup is left.
    private func papers(printedOn frame: YouTubeSlideFrameContext, of sourceID: String) async -> [SlideReview.Background.Paper] {
        var printed = await loadCitedPapers(forSourceID: sourceID)
            .filter { $0.status != .dismissed && VideoCitedPaperWindow.slide(for: $0, in: [frame]) != nil }
            .map { PrintedOnSlides(doi: $0.doi, title: $0.title, cards: []) }
        let reading = Task { await SlidePaperLinker.shared.areas(onPictureAt: frame.imagePath) }
        let limit = Task {
            try? await Task.sleep(for: .seconds(6))
            reading.cancel()
        }
        let areas = await reading.value
        limit.cancel()
        var known = Set(printed.compactMap { $0.doi?.lowercased() })
        for area in areas where known.insert(area.link.doi.lowercased()).inserted {
            printed.append(PrintedOnSlides(doi: area.link.doi, title: area.link.title, cards: []))
        }
        return await papers(printed)
    }

    /// The deck or the talk in front of the learner, the chat's own window first.
    private func slidesOnScreen(chatWindow: StudioWindowState?) -> SlideQuiz.Ask? {
        let others = StudioWindowRegistry.shared.states.filter { $0 !== chatWindow }.sorted { $0.id.uuidString < $1.id.uuidString }
        for window in [chatWindow].compactMap({ $0 }) + others where window === chatWindow || Self.isInView(window) {
            let tabs = window.centerTabGroups.groups.map(\.activeTab)
            if tabs.contains(.artifacts), let id = SpaceDestination(key: window.spaceDestinationKey).deckID, shownLibraryDeck(id) != nil {
                return SlideQuiz.Ask(deckID: id)
            }
            if tabs.contains(.reader), window.externalReaderPage == nil, let id = window.readerSourceID(fallingBackTo: selectedArticleId),
               let article = articlesById[id], Self.supportsSlideExtraction(article) {
                return SlideQuiz.Ask(sourceID: id)
            }
        }
        return nil
    }

    /// Where the quiz's slides go: another window the learner can see, the one that shows these slides
    /// already first, so they stay in one place; else the chat's own. Asked by an assistant outside
    /// ForeverLM there is no chat window, and the window used last stands in for it.
    private func quizWindow(besides chatWindow: StudioWindowState?, shows: (StudioWindowState) -> Bool) -> StudioWindowState? {
        let others = StudioWindowRegistry.shared.states.filter { $0 !== chatWindow && Self.isInView($0) }.sorted { $0.id.uuidString < $1.id.uuidString }
        let usedLast = StudioWindowRegistry.shared.activeState
        guard chatWindow == nil else { return others.first(where: shows) ?? others.first ?? chatWindow }
        return others.first(where: shows) ?? others.first { $0 === usedLast } ?? others.first ?? usedLast
    }

    static func isInView(_ state: StudioWindowState) -> Bool {
        guard let window = StudioWorkspaceWindowCoordinator.shared.window(for: state) else { return false }
        return window.isVisible && !window.isMiniaturized && window.isOnActiveSpace
    }

    /// Out from under other apps, never over the chat, whose keyboard it leaves alone.
    private func bringIntoView(_ state: StudioWindowState, behind chatWindow: StudioWindowState?) {
        let windows = StudioWorkspaceWindowCoordinator.shared
        guard let chatWindow, state !== chatWindow, let chat = windows.window(for: chatWindow), let window = windows.window(for: state),
              chat.isKeyWindow, !window.styleMask.contains(.fullScreen) else { return }
        window.order(.below, relativeTo: chat.windowNumber)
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
            let source = paper.doi.flatMap { librarySourceID(forURL: "https://doi.org/\($0)") }
            if text.isEmpty, let source, let content = await storage.loadSourceContent(source) {
                let opening = String(content.prefix(8_000))
                let start = opening.range(of: "abstract", options: .caseInsensitive)?.lowerBound ?? opening.startIndex
                text = String(opening[start...].prefix(SlideReview.mostLettersOfPaper))
            }
            papers.append(.init(title: paper.title, text: text, cards: paper.cards, sourceID: source))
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
        if due.kind == .set { return await slideSetReview(due) }
        guard due.kind == .story else {
            guard let review = await slideReview(due) else { return nil }
            return SlideSittingView.Review(map: review.deck.map, pictures: review.pictures, items: review.items, placeID: review.placeID, host: review.host)
        }
        guard let card = artifacts.first(where: { $0.id == due.artifactID }), let site = await conceptStorySite(of: card) else { return nil }
        let host = slideReviewHost(card: card)
        return .story(site, items: due.figureIDs.compactMap { SlideReview.Item(scheduleID: $0, in: site.map) }, host: host)
    }

    // MARK: Decks and talks in the daily review

    /// The decks and talks the learner has begun to explain, with what waits in each (`SlideSet`).
    func slideSetsDue(at now: Date) async -> [SiteRecallDue] {
        var states: [String: SiteRecallState] = [:]
        for (id, value) in Prefs.Families.siteRecall.rows() {
            let state = SiteRecallState(storedValue: value)
            if !state.isEmpty { states[id.lowercased()] = state }
        }
        guard !states.isEmpty else { return [] }
        var result: [SiteRecallDue] = []
        for article in articles where Self.supportsSlideExtraction(article) {
            guard !Task.isCancelled else { return [] }
            guard let state = states[article.id.lowercased()], let read = await talkSlides(of: article), !read.frames.isEmpty else { continue }
            let title = displayTitle(for: article)
            let slides = read.frames.enumerated().map { offset, frame in
                let token = SlideSet.token(ofFrame: frame.timeSeconds, index: frame.index)
                let entry = state.entries[SiteRecallState.entryKey(page: SiteFilePath.entryFile, figureID: token)]
                return SlideSet.Slide(card: "s\(offset + 1)", token: token, depth: read.stays[frame.index]?.depth, isExplained: entry != nil, due: entry?.due)
            }
            let map = SlideReviewDeck.map(title: title, slides: SlideReviewDeck.parts(slides.map { .init(id: $0.card, level: 0, title: "", words: "") }))
            if let due = SlideSet.waiting(id: article.id, title: title, map: map, slides: slides, state: state, sourceID: article.id, at: now) { result.append(due) }
        }
        for deck in listedLibraryDecks where !deck.isTrashed {
            guard !Task.isCancelled else { return [] }
            // A concept card's own row holds its figures, not the card as a slide.
            let held = self.slides(ofDeck: deck)
            let explained = Set(held.filter { !$0.slide.isCard && states[$0.slide.id.lowercased()] != nil }.map { $0.slide.id.lowercased() })
            let state = states[deck.id.lowercased()]
            guard state != nil || !explained.isEmpty else { continue }
            let depths = await slideDepths(of: deck)
            var names: [String: String] = [:]
            let slides = held.enumerated().map { offset, entry -> SlideSet.Slide in
                let id = entry.slide.id.lowercased(), card = "s\(offset + 1)"
                if let name = deck.names[id] { names[card] = name }
                return SlideSet.Slide(card: card, token: SlideSet.token(ofSlide: id), depth: depths[id], isExplained: explained.contains(id))
            }
            let map = SlideReviewDeck.map(title: deck.name, slides: SlideReviewDeck.parts(
                zip(slides, held).map { .init(id: $0.card, level: $1.level, title: "", words: "") }, names: names
            ))
            let talk = slideTalks.url(of: deck.id).flatMap { slideTalkSourceID($0) }
            if let due = SlideSet.waiting(id: deck.id, title: deck.name, map: map, slides: slides, state: state ?? SiteRecallState(), sourceID: talk, at: now) {
                result.append(due)
            }
        }
        return result
    }

    private struct ReadDepths {
        let stamp: String
        let depths: [String: SlideReview.Stay.Depth]
    }

    /// Reading a deck and its talk takes a while, and Memory asks after every answer.
    private static var readDepths: [String: ReadDepths] = [:]

    /// How long the talk stayed on each slide of a deck, by the slide's id; empty without a recording.
    private func slideDepths(of deck: LibraryDeck) async -> [String: SlideReview.Stay.Depth] {
        let held = slides(ofDeck: deck)
        let latest = held.map(\.slide.updatedAt).max() ?? deck.updatedAt
        let stamp = "\(deck.updatedAt.timeIntervalSince1970)|\(latest.timeIntervalSince1970)|\(held.count)|\(slideTalks.url(of: deck.id)?.absoluteString ?? "")"
        if let known = Self.readDepths[deck.id], known.stamp == stamp { return known.depths }
        let whole = await readDeck(deck, held, inParts: true)
        let stays = await slideBackground(whole.read, deckID: deck.id, papers: false).stays
        var depths: [String: SlideReview.Stay.Depth] = [:]
        for (card, stay) in stays {
            if let id = whole.shown[card]?.id.lowercased() { depths[id] = stay.depth }
        }
        if !Task.isCancelled { Self.readDepths[deck.id] = ReadDepths(stamp: stamp, depths: depths) }
        return depths
    }

    /// Slides of a deck with their words, and the slide each card is; in parts, as the story of the
    /// whole deck is told.
    private func readDeck(
        _ deck: LibraryDeck, _ entries: [(slide: Slide, level: Int)], inParts: Bool
    ) async -> (read: KnowledgeMapSlideReview.Deck, shown: [String: Slide]) {
        var figures: [(figure: KnowledgeMapFigureCard, level: Int)] = [], names: [String: String] = [:], shown: [String: Slide] = [:]
        for entry in entries {
            guard let figure = await LibraryDeckCard.figure(of: entry.slide) else { continue }
            figures.append((figure, entry.level))
            let id = "s\(figures.count)"
            shown[id] = entry.slide
            if let name = deck.names[entry.slide.id.lowercased()] { names[id] = name }
        }
        let talk = slideTalks.url(of: deck.id).flatMap { slideTalkSourceID($0) }
        let source = figures.count > 1 ? talk.flatMap { id in articlesById[id].map { ConceptStory.Source(id: id, name: $0.title) } } : nil
        let read = await slideDeck(title: deck.name, slides: figures, source: source) { slides in
            inParts ? SlideReviewDeck.parts(slides, names: names) : slides
        }
        return (read, shown)
    }

    /// A deck's or a talk's stop in a memory session: the slides and stories `due` names.
    private func slideSetReview(_ due: SiteRecallDue) async -> SlideSittingView.Review? {
        if let deck = listedLibraryDecks.first(where: { $0.id == due.artifactID }) {
            let (read, shown) = await readDeck(deck, slides(ofDeck: deck), inParts: true)
            let cards = Dictionary(shown.map { (SlideSet.token(ofSlide: $0.value.id), $0.key) }, uniquingKeysWith: { first, _ in first })
            let pictures = SlideReviewPictures(still: { id in
                guard let slide = shown[id] else { return nil }
                return await LibraryDeckPictures.prepare(slide)?.cgImage(forProposedRect: nil, context: nil, hints: nil)
            })
            return SlideSittingView.Review(
                map: read.map, pictures: pictures, items: SlideSet.items(due.figureIDs, cards: cards, in: read.map), placeID: deck.id,
                host: slideReviewHost(read, subjectID: deck.id, deckID: deck.id, isWhole: true)
            )
        }
        guard let article = articlesById[due.artifactID], let read = await talkSlides(of: article), !read.frames.isEmpty else { return nil }
        let review = talkReview(article, slides: read.frames, said: read.said, asStory: true)
        let cards = Dictionary(read.frames.enumerated().map { (SlideSet.token(ofFrame: $1.timeSeconds, index: $1.index), "s\($0 + 1)") },
                               uniquingKeysWith: { first, _ in first })
        return SlideSittingView.Review(map: review.map, pictures: review.pictures, items: SlideSet.items(due.figureIDs, cards: cards, in: review.map),
                                       placeID: article.id, host: review.host)
    }

    /// What waits in one deck or talk, from Memory's list.
    func explainSlideSet(_ due: SiteRecallDue) {
        let stop = SlideSittingView.Stop(count: due.figureIDs.count) { [weak self] in await self?.slideSetReview(due) }
        CanvasSheetPresenter.present(self, size: Self.slideSheetSize) { [weak self] close in
            SlideSittingView(stops: [stop], cardsFollow: false) { _ in close() }
                .modifier(SlideSittingClock(storage: self?.storage))
        }
    }

    /// The slide a tile shows for something a deck or a talk asks; for a story, its first.
    func slideSetPicture(_ token: String, of due: SiteRecallDue) async -> CGImage? {
        guard let review = await slideSetReview(due.with(figureIDs: [token])), let item = review.items.first else { return nil }
        let card = item.isLine ? SlideReview.line(under: item.card, depth: 0, in: review.map).first : item.card
        guard let card else { return nil }
        return await review.pictures.still(card)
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
    func startProfMorning(
        slides: [ProfMorning.Shown], asked: String?, due: [SiteRecallDue], in windowState: StudioWindowState?, onEnd: @escaping () -> Void
    ) {
        let stops = due.map { due in
            SlideSittingView.Stop(count: due.figureIDs.count) { [weak self] in await self?.sittingReview(due) }
        }
        let shown = slides.filter { slide(id: $0.slideID) != nil }
        CanvasSheetPresenter.present(self, size: Self.slideSheetSize) { [weak self] close in
            let end = {
                close()
                onEnd()
            }
            ProfMorningSitting(slides: shown, asked: asked, explains: !stops.isEmpty, end: end) { shown, step in
                if let self, let slide = self.slide(id: shown.slideID) {
                    ProfMorningStage(slide: slide, deckID: shown.deckID, step: step) { [weak self] link in
                        guard let self else { return }
                        end()
                        SlideLinkOpening.open(link, beside: .chat, vm: self, in: windowState ?? self.activeWindowState)
                    }
                }
            } explain: {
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
        // The deck it is in names the talk it was shown in.
        let home = site.kind == .slide ? listedLibraryDecks.filter { $0.entries.contains { $0.slideID == site.id.lowercased() } } : []
        let deckID = (home.first { slideTalks.url(of: $0.id) != nil } ?? home.first)?.id ?? ""
        return KnowledgeMapSlideReview(
            deck: deck, items: deck.map.order.map { SlideReview.Item(card: $0) }, placeID: site.id,
            host: slideReviewHost(deck, subjectID: site.id, deckID: deckID)
        )
    }

    /// Each slide comes back on its site's own schedule, wherever it was explained, and the story of a
    /// whole deck on the deck's (`isWhole`, `SlideSet`). A line told on a canvas has none: it is the
    /// canvas's order, which no site holds.
    private func slideReviewHost(_ deck: KnowledgeMapSlideReview.Deck, subjectID: String, deckID: String = "", isWhole: Bool = false) -> SlideReviewHost {
        var host = slideReviewHost(title: deck.map.story.title, subjectID: subjectID, subjectType: "canvas")
        host.grade = { [weak self] item, grade in
            if item.isLine, isWhole {
                self?.recordSiteRecall(artifactID: deckID, page: SiteFilePath.entryFile, figureID: item.scheduleID, grade: grade)
            }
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
                // A slide of the library's own may ask something of its own; what it asks is not its title.
                let asked = figure.own == true ? (try? SlidePage.slide(inHTML: html)).flatMap { $0.recalls ? $0.question : nil } : nil
                let isNamed = asked == nil || figure.question != asked || figure.siteTitle == Slide.kindName
                return SlideReviewDeck.Slide(id: id, level: slide.level, title: isNamed ? figure.question : figure.siteTitle,
                                             words: DeckSlidePage.words(inHTML: html) ?? SlideReviewDeck.words(ofElement: figure.figureID, inHTML: html),
                                             question: asked.flatMap { SlideReviewDeck.question($0) })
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
