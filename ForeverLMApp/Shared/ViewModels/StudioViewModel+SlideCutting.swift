import Foundation
import OSLog

private let slideCuttingLogger = Logger(subsystem: "com.foreverlm", category: "SlideCutting")

/// Cuts the slides out of the talks whose frames were taken whole (before 2026-12-30),
/// so an old deck looks like a new one (product owner: "can you do that for all
/// applicable ones"). New ones are cut as they are taken (`SlideDeckCutting.slides(among:)`).
@MainActor
extension StudioViewModel {
    /// Goes through the decks already in the library, newest first, one at a time. Works
    /// from the pictures on this Mac, with no AI service. A deck that is done says so in
    /// its own text, so a quit loses at most the one in hand.
    func cutOutSlidesOfStoredTalks() async {
        let capture = automaticSlideCapture
        guard hasCompletedInitialQueueLoad, !capture.isCuttingStoredTalks else { return }
        capture.isCuttingStoredTalks = true
        defer { capture.isCuttingStoredTalks = false }

        let talks = articles.filter {
            $0.teamID == nil && $0.state == .ready && !capture.uncut.contains($0.id)
                && Self.supportsSlideExtraction($0) && !isSourceHidden($0)
        }.sorted { $0.dateAdded > $1.dateAdded }.map(\.id)
        guard !talks.isEmpty else { return }
        let left: [String]
        do {
            let withoutDeck = Set(try await storage.sourceIDs(talks, withTextLacking: SlideFrameExtraction.slideSectionHeader))
            left = try await storage.sourceIDs(talks, withTextLacking: SlideDeckCutting.marker).filter { !withoutDeck.contains($0) }
        } catch {
            slideCuttingLogger.error("Decks to cut could not be listed: \(error.localizedDescription, privacy: .public)")
            return
        }
        guard !left.isEmpty else { return }
        slideCuttingLogger.notice("Cutting the slides out of \(left.count) stored deck(s)")
        for id in left {
            while await !capture.mayReadStoredTalks() {
                guard (try? await Task.sleep(for: AutomaticSlideCapture.waitForRoom)) != nil else { return }
            }
            guard !Task.isCancelled else { return }
            await cutOutStoredSlides(of: id)
        }
        slideCuttingLogger.notice("Went through the stored decks")
    }

    /// Cuts one stored deck: its pictures, then its text. A video that turns out to show
    /// only people loses its slides, and is not looked at again by itself; Show Slides
    /// still takes its frames.
    func cutOutStoredSlides(of sourceID: String) async {
        let capture = automaticSlideCapture
        guard capture.cutting.insert(sourceID).inserted else { return }
        defer { capture.cutting.remove(sourceID) }
        guard let article = articles.first(where: { $0.id == sourceID }),
              let before = await storage.loadSourceContent(sourceID),
              SlideFrameExtraction.containsSlideSection(before), !before.contains(SlideDeckCutting.marker) else { return }
        let slides = YouTubeSlideContentParser.parse(before).displaySlides
        guard !slides.isEmpty else { return }
        await SlideFrameRestorer.shared.restore(slides, of: article, storage: storage)

        let judge = capture.judge
        let paths = slides.map(\.imagePath)
        let changes = await Task.detached(priority: .utility) { SlideDeckCutting.cutFrames(at: paths, judge: judge) }.value
        // Pictures this Mac could not get back say nothing about the talk.
        guard 2 * changes.count > slides.count else {
            capture.uncut.insert(sourceID)
            slideCuttingLogger.info("\(sourceID, privacy: .public) not cut: only \(changes.count) of \(slides.count) picture(s) are here")
            return
        }

        // The text can have changed meanwhile (its chapters, a paper scan).
        guard let current = await storage.loadSourceContent(sourceID),
              SlideFrameExtraction.containsSlideSection(current), !current.contains(SlideDeckCutting.marker),
              let index = articles.firstIndex(where: { $0.id == sourceID }) else { return }
        let applied = SlideDeckCutting.applying(changes, to: current)
        let text = applied ?? StoredSlideFrames.removed(from: current)
        var saved = articles[index]
        saved.content = text
        saved.wordCount = text.split(separator: " ").count
        do {
            try await storage.saveSourceKeepingDerivedData(saved)
        } catch {
            capture.uncut.insert(sourceID)
            slideCuttingLogger.error("The cut deck of \(sourceID, privacy: .public) could not be saved: \(error.localizedDescription, privacy: .public)")
            return
        }
        if applied == nil, YouTubeTranscriptService.isYouTubeURL(article.url) { Self.rememberVideoWithoutSlides(sourceID) }
        if let index = articles.firstIndex(where: { $0.id == sourceID }) {
            // A video nobody has open keeps its text on disk only.
            if articles[index].content != nil { articles[index].content = text }
            articles[index].wordCount = saved.wordCount
        }
        let cut = changes.filter { $0.value.cut != nil && $0.value.isShown }
        slideCuttingLogger.info("\(sourceID, privacy: .public): \(changes.count) frame(s), \(cut.count) cut out, \(changes.values.filter { !$0.isSlide }.count) without a slide, \(changes.values.filter { $0.repeatOf != nil }.count) repeated")
        guard !cut.isEmpty else { return }
        await updateCutPictures(of: slides.filter { cut[$0.imagePath] != nil }, sourceID: sourceID)
        NotificationCenter.default.post(name: SlideDeckCutting.picturesChanged, object: sourceID)
    }

    /// The slides of this talk that were put on canvases or in decks before it was cut
    /// hold their own copy of the picture, and a clip its shape.
    private func updateCutPictures(of frames: [YouTubeSlideFrameContext], sourceID: String) async {
        do {
            let made = try await storage.loadSlides().filter { $0.sourceIDs.contains(sourceID) }
            let byKey = Dictionary(frames.enumerated().map { offset, frame in
                (DeckSlide(sourceID: sourceID, number: offset + 1, place: .frame(frame), text: "").key, frame)
            }, uniquingKeysWith: { first, _ in first })
            var changed = false
            for slide in made {
                guard let page = try await storage.readLocalSiteFile(artifactID: slide.id, path: SiteFilePath.entryFile),
                      let key = DeckSlidePage.key(inHTML: String(decoding: page, as: UTF8.self)), let frame = byKey[key] else { continue }
                let deckSlide = DeckSlide(sourceID: sourceID, number: 1, place: .frame(frame), text: "")
                guard let picture = await Task.detached(priority: .utility, operation: { DeckSlidePicture.file(of: deckSlide) }).value else { continue }
                try await storage.replaceSlidePicture(slideID: slide.id, path: picture.path, data: picture.data)
                changed = true
            }
            if changed { try await reloadSlides() }

            await loadReaderHighlightsIfNeeded(for: sourceID)
            let byIndex = Dictionary(frames.map { ($0.index, $0) }, uniquingKeysWith: { first, _ in first })
            var reshaped = false
            for clip in readerHighlights[sourceID] ?? [] {
                guard let number = ReaderClip.slide(of: clip), let frame = byIndex[number], let anchor = clip.imageAnchors.first else { continue }
                let size = await Self.slideFrameSize(frame.imagePath)
                guard size.width != anchor.width || size.height != anchor.height else { continue }
                var resized = clip
                resized.imageAnchors = [ReaderImageAnchor(src: anchor.src, alt: anchor.alt, width: size.width, height: size.height)]
                resized.updatedAt = Date()
                applyLocally(resized)
                try await storage.saveSourceHighlight(resized)
                reshaped = true
            }
            if reshaped { knowledgeMapClipRevision &+= 1 }
        } catch {
            slideCuttingLogger.error("Slides made from \(sourceID, privacy: .public) keep their old pictures: \(error.localizedDescription, privacy: .public)")
        }
    }
}
