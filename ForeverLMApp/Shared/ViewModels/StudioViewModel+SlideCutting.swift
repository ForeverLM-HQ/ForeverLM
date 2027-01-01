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
              SlideFrameExtraction.containsSlideSection(current), !current.contains(SlideDeckCutting.marker) else { return }
        do {
            try await saveCutDeck(changes, of: slides, sourceID: sourceID, content: current, stepsJoined: true)
        } catch {
            capture.uncut.insert(sourceID)
            slideCuttingLogger.error("The cut deck of \(sourceID, privacy: .public) could not be saved: \(error.localizedDescription, privacy: .public)")
        }
    }

    enum SlideCuttingError: LocalizedError {
        case noSlides, busy, notYouTube, unknownFrames([Int]), missingPictures([Int])

        var errorDescription: String? {
            switch self {
            case .noSlides: "This source has no captured slides."
            case .busy: "The slides of this source are being cut right now. Try again in a minute."
            case .notYouTube: "Only the slides of a YouTube video can be taken again."
            case .unknownFrames(let numbers): "Nothing was changed: there are no slides numbered \(numbers.map(String.init).joined(separator: ", "))."
            case .missingPictures(let numbers): "Nothing was changed: the pictures of slides \(numbers.map(String.init).joined(separator: ", ")) are not on this Mac and could not be fetched again."
            }
        }
    }

    /// Cuts a stored deck as someone who looked at it says, by slide number; a slide not
    /// named stays as it is. Cut from the whole frames, so a cut can be corrected or taken
    /// back. With `judged`, `SlideCutout.judge` decides for the slides not named, as a first
    /// go for someone who then looks. Returns the slides the deck shows now: none when no frame is a slide, and the
    /// video then loses its slides.
    func cutSlides(of sourceID: String, as named: [Int: SlideCutout.Verdict], judged: Bool = false) async throws -> Int {
        var verdicts = named
        let capture = automaticSlideCapture
        guard capture.cutting.insert(sourceID).inserted else { throw SlideCuttingError.busy }
        defer { capture.cutting.remove(sourceID) }
        guard let article = articles.first(where: { $0.id == sourceID }),
              let content = await storage.loadSourceContent(sourceID),
              SlideFrameExtraction.containsSlideSection(content) else { throw SlideCuttingError.noSlides }
        let frames = YouTubeSlideContentParser.parse(content).slides
        let unknown = Set(verdicts.keys).subtracting(frames.map(\.index))
        guard unknown.isEmpty else { throw SlideCuttingError.unknownFrames(unknown.sorted()) }
        await SlideFrameRestorer.shared.restore(frames.filter { verdicts[$0.index] != .notSlide }, of: article, storage: storage)

        let (here, missing) = frames.reduce(into: ([YouTubeSlideFrameContext](), [Int]())) { found, frame in
            if StorageService.locateSourceFile(frame.imagePath) != nil {
                found.0.append(frame)
            } else if let verdict = verdicts[frame.index], verdict != .notSlide {
                found.1.append(frame.index)
            }
        }
        guard missing.isEmpty else { throw SlideCuttingError.missingPictures(missing) }
        if judged {
            let judge = capture.judge, wholeOnes = here.map(\.imagePath)
            let proposed = await Task.detached(priority: .utility) {
                judge(wholeOnes.count) { SlideDeckCutting.picture(at: wholeOnes[$0], whole: true) }
            }.value
            for (frame, verdict) in zip(here, proposed) where verdicts[frame.index] == nil { verdicts[frame.index] = verdict }
        }
        let decided = here.map { frame -> SlideCutout.Verdict in
            verdicts[frame.index] ?? (frame.isNonSlide ? .notSlide : frame.cut.map { .cut($0) } ?? .whole)
        }
        let paths = here.map(\.imagePath)
        var changes = await Task.detached(priority: .userInitiated) {
            SlideDeckCutting.cutFrames(at: paths, joinsSteps: judged) { _, _ in decided }
        }.value
        for frame in frames where changes[frame.imagePath] == nil && verdicts[frame.index] == .notSlide {
            changes[frame.imagePath] = SlideDeckCutting.Change(isSlide: false)
        }
        let shownAgain = Set(frames.filter { frame in verdicts[frame.index].map { $0 != .notSlide } ?? false }.map(\.imagePath))
        // What was read before the pictures were cut must still be what is stored.
        guard let current = await storage.loadSourceContent(sourceID), SlideFrameExtraction.containsSlideSection(current) else {
            throw SlideCuttingError.noSlides
        }
        let text = try await saveCutDeck(changes, of: frames, sourceID: sourceID, content: current, shownAgain: shownAgain, stepsJoined: judged)
        return SlideFrameExtraction.containsSlideSection(text) ? YouTubeSlideContentParser.parse(text).displaySlides.count : 0
    }

    /// Keeps `points` as what was said in a talk, in place of those it has; none takes them
    /// away. Returns the numbers of the slides shown that no point falls on.
    func saveTalkPoints(_ points: [TalkPoint], of sourceID: String) async throws -> [Int] {
        let capture = automaticSlideCapture
        guard capture.cutting.insert(sourceID).inserted else { throw SlideCuttingError.busy }
        defer { capture.cutting.remove(sourceID) }
        guard let content = await storage.loadSourceContent(sourceID),
              let text = TalkPoint.storing(points, in: content) else { throw SlideCuttingError.noSlides }
        if text != content {
            try await saveDeckText(text, of: sourceID)
            await updateSpokenNotes(ofTalk: sourceID, from: content, to: text)
        }
        let parsed = YouTubeSlideContentParser.parse(text)
        let slides = parsed.displaySlides
        let shown = SlideSpeech(slides: slides, transcript: parsed.transcriptContent).points(points)
        return slides.map(\.index).filter { shown[$0]?.isEmpty ?? true }
    }

    // MARK: Slides that build up

    /// Goes through the decks already in the library, newest first, and keeps only the last
    /// step of each slide that builds up (`SlideDeckCutting.joined`). Works from the pictures
    /// on this Mac. A deck that is done says so in its own text.
    func joinSlideStepsOfStoredTalks() async {
        let capture = automaticSlideCapture
        guard hasCompletedInitialQueueLoad, !capture.isJoiningSteps else { return }
        capture.isJoiningSteps = true
        defer { capture.isJoiningSteps = false }

        let talks = articles.filter {
            $0.teamID == nil && $0.state == .ready && !capture.unjoined.contains($0.id)
                && Self.supportsSlideExtraction($0) && !isSourceHidden($0)
        }.sorted { $0.dateAdded > $1.dateAdded }.map(\.id)
        guard !talks.isEmpty else { return }
        let left: [String]
        do {
            let withoutDeck = Set(try await storage.sourceIDs(talks, withTextLacking: SlideFrameExtraction.slideSectionHeader))
            left = try await storage.sourceIDs(talks, withTextLacking: SlideDeckCutting.stepsMarker).filter { !withoutDeck.contains($0) }
        } catch {
            slideCuttingLogger.error("Decks to join steps in could not be listed: \(error.localizedDescription, privacy: .public)")
            return
        }
        guard !left.isEmpty else { return }
        slideCuttingLogger.notice("Looking for slides that build up in \(left.count) stored deck(s)")
        for id in left {
            while !capture.mayJoinSteps() {
                guard (try? await Task.sleep(for: AutomaticSlideCapture.waitForRoom)) != nil else { return }
            }
            // A quiz under way in a chat names slides by number: that deck waits.
            let state = SiteRecallState(storedValue: Preferences.value(Prefs.Families.siteRecall.key(id)))
            if state.entries.values.contains(where: { $0.lastReviewed > Date(timeIntervalSinceNow: -7_200) }) { continue }
            do {
                _ = try await joinSlideSteps(of: id)
            } catch {
                capture.unjoined.insert(id)
                slideCuttingLogger.info("\(id, privacy: .public) keeps its steps: \(error.localizedDescription, privacy: .public)")
            }
            // The library is saved and synced once a deck; not all in one go.
            guard (try? await Task.sleep(for: capture.pauseBetweenDecks)) != nil else { return }
        }
        slideCuttingLogger.notice("Went through the stored decks for slides that build up")
    }

    /// Makes each slide of a stored deck that builds up one slide, its last step, on screen
    /// as long as all its steps were. `named` are the steps as someone who looked says, by
    /// slide number; without it they are found. Quiz scores and links of the steps lead to
    /// the slide that stays. Returns the slides the deck shows now.
    func joinSlideSteps(of sourceID: String, named: [[Int]]? = nil) async throws -> Int {
        let capture = automaticSlideCapture
        guard capture.cutting.insert(sourceID).inserted else { throw SlideCuttingError.busy }
        defer { capture.cutting.remove(sourceID) }
        guard let content = await storage.loadSourceContent(sourceID), SlideFrameExtraction.containsSlideSection(content) else {
            throw SlideCuttingError.noSlides
        }
        let slides = YouTubeSlideContentParser.parse(content).slides.filter { !$0.isNonSlide }
        let steps: [String: String]
        if let named {
            let byNumber = Dictionary(slides.map { ($0.index, $0.imagePath) }, uniquingKeysWith: { first, _ in first })
            let unknown = Set(named.joined()).subtracting(byNumber.keys)
            guard unknown.isEmpty else { throw SlideCuttingError.unknownFrames(unknown.sorted()) }
            steps = named.reduce(into: [:]) { steps, numbers in
                guard let last = numbers.max().flatMap({ byNumber[$0] }) else { return }
                for path in numbers.compactMap({ byNumber[$0] }) where path != last { steps[path] = last }
            }
        } else {
            let paths = slides.map(\.imagePath)
            let looks = await Task.detached(priority: .utility) {
                paths.map { path in
                    autoreleasepool { SlideDeckCutting.picture(at: path, whole: false).flatMap(SlideDeckCutting.StepLook.init) }
                }
            }.value
            // Pictures this Mac does not have say nothing about the talk.
            guard 2 * looks.filter({ $0 != nil }).count > slides.count else {
                throw SlideCuttingError.missingPictures(zip(slides, looks).filter { $1 == nil }.map { slide, _ in slide.index })
            }
            steps = await Task.detached(priority: .utility) { SlideDeckCutting.joined(Array(zip(paths, looks)).map { (path: $0.0, look: $0.1) }) }.value
        }
        let cuts = Dictionary(slides.map { ($0.imagePath, $0.cut) }, uniquingKeysWith: { first, _ in first })
        var changes: [String: SlideDeckCutting.Change] = [:]
        for (step, last) in steps {
            changes[step] = .init(cut: cuts[step] ?? nil, repeatOf: last)
            changes[last] = .init(cut: cuts[last] ?? nil)
        }
        // The text can have changed meanwhile (its chapters, a paper scan).
        guard let current = await storage.loadSourceContent(sourceID), SlideFrameExtraction.containsSlideSection(current) else {
            throw SlideCuttingError.noSlides
        }
        let text = try await saveCutDeck(changes, of: slides, sourceID: sourceID, content: current, stepsJoined: true, redraws: false)
        return YouTubeSlideContentParser.parse(text).displaySlides.count
    }

    /// The scores of a talk's slides are kept by the second each came up. A slide that now
    /// stands for others, or came up earlier with them, takes their scores along.
    private func moveScores(of sourceID: String, _ changes: [String: SlideDeckCutting.Change], from before: String, to after: String) {
        let key = Prefs.Families.siteRecall.key(sourceID)
        let state = SiteRecallState(storedValue: Preferences.value(key))
        guard !state.isEmpty else { return }
        let now = Dictionary(YouTubeSlideContentParser.parse(after).slides.map { ($0.imagePath, $0) }, uniquingKeysWith: { first, _ in first })
        func entryKey(_ slide: YouTubeSlideFrameContext) -> String {
            SiteRecallState.entryKey(page: SiteFilePath.entryFile, figureID: SlideSet.token(ofFrame: slide.timeSeconds, index: slide.index))
        }
        var moved: [String: String] = [:]
        for slide in YouTubeSlideContentParser.parse(before).slides where !slide.isNonSlide {
            guard let kept = now[changes[slide.imagePath]?.repeatOf ?? slide.imagePath] else { continue }
            if entryKey(kept) != entryKey(slide) { moved[entryKey(slide)] = entryKey(kept) }
        }
        let next = state.moving(moved)
        guard next != state else { return }
        Preferences.set(next.storedValue, for: key)
        siteRecallGeneration += 1
    }

    /// Writes what became of a deck's frames into its text, and brings along what was
    /// made of them. `redraws` is false where no picture changed. Returns the new text.
    @discardableResult
    private func saveCutDeck(
        _ changes: [String: SlideDeckCutting.Change],
        of slides: [YouTubeSlideFrameContext],
        sourceID: String,
        content: String,
        shownAgain: Set<String> = [],
        stepsJoined: Bool = false,
        redraws: Bool = true
    ) async throws -> String {
        let applied = SlideDeckCutting.applying(changes, to: content, shownAgain: shownAgain, stepsJoined: stepsJoined)
        let text = applied ?? StoredSlideFrames.removed(from: content)
        let url = try await saveDeckText(text, of: sourceID)
        moveScores(of: sourceID, changes, from: content, to: text)
        if applied == nil, YouTubeTranscriptService.isYouTubeURL(url) { Self.rememberVideoWithoutSlides(sourceID) }
        let before = Dictionary(slides.map { ($0.imagePath, $0.cut) }, uniquingKeysWith: { first, _ in first })
        let redrawn = slides.filter { slide in
            guard redraws, let change = changes[slide.imagePath], change.isShown else { return false }
            return change.cut != nil || before[slide.imagePath] != .some(nil)
        }
        slideCuttingLogger.info("\(sourceID, privacy: .public): \(changes.count) frame(s), \(redrawn.count) redrawn, \(changes.values.filter { !$0.isSlide }.count) without a slide, \(changes.values.filter { $0.repeatOf != nil }.count) repeated")
        if !redrawn.isEmpty {
            await updateCutPictures(of: redrawn, sourceID: sourceID)
            NotificationCenter.default.post(name: SlideDeckCutting.picturesChanged, object: sourceID)
        }
        return text
    }

    /// Saves the text of a talk whose slide block was rewritten. Returns the talk's address.
    @discardableResult
    private func saveDeckText(_ text: String, of sourceID: String) async throws -> String {
        guard var saved = articles.first(where: { $0.id == sourceID }) else { throw SlideCuttingError.noSlides }
        saved.content = text
        saved.wordCount = text.split(separator: " ").count
        try await storage.saveSourceKeepingDerivedData(saved)
        if let index = articles.firstIndex(where: { $0.id == sourceID }) {
            // A video nobody has open keeps its text on disk only.
            if articles[index].content != nil { articles[index].content = text }
            articles[index].wordCount = saved.wordCount
        }
        return saved.url
    }

    // MARK: Pictures taken again

    /// What became of a deck, by slide number.
    struct RetakenSlides: Equatable {
        var replaced: [Int] = []
        /// Finished already.
        var unchanged: [Int] = []
        /// Something on the slide is gone at the end of its time on screen.
        var different: [Int] = []
        /// No frame of the video could be had.
        var missed: [Int] = []
    }

    /// Takes the pictures of a stored deck again, near the end of each slide's time on screen:
    /// before 2027 they were taken halfway, when a slide that builds up in small steps was not
    /// finished. Numbers, times, cuts, hidden slides and scores stay as they are.
    func retakeSlides(of sourceID: String) async throws -> RetakenSlides {
        let capture = automaticSlideCapture
        guard capture.cutting.insert(sourceID).inserted else { throw SlideCuttingError.busy }
        defer { capture.cutting.remove(sourceID) }
        guard let article = articles.first(where: { $0.id == sourceID }),
              let content = await storage.loadSourceContent(sourceID),
              SlideFrameExtraction.containsSlideSection(content) else { throw SlideCuttingError.noSlides }
        guard YouTubeTranscriptService.isYouTubeURL(article.url) else { throw SlideCuttingError.notYouTube }
        let slides = YouTubeSlideContentParser.parse(content).displaySlides
        await SlideFrameRestorer.shared.restore(slides, of: article, storage: storage)
        let retakes = try await capture.retakes(article, slides)
        let retaken = try await Task.detached(priority: .userInitiated) {
            try SlideDeckCutting.replacePictures(of: slides, with: retakes)
        }.value

        // The text can have changed meanwhile (its chapters, a paper scan).
        guard let current = await storage.loadSourceContent(sourceID), SlideFrameExtraction.containsSlideSection(current) else {
            throw SlideCuttingError.noSlides
        }
        let text = SlideDeckCutting.noting(taken: retaken.seconds, in: current)
        if text != current { try await saveDeckText(text, of: sourceID) }
        if !retaken.replaced.isEmpty {
            let replaced = YouTubeSlideContentParser.parse(text).slides.filter { retaken.replaced.contains($0.imagePath) }
            await updateCutPictures(of: replaced, sourceID: sourceID)
            NotificationCenter.default.post(name: SlideDeckCutting.picturesChanged, object: sourceID)
        }
        slideCuttingLogger.notice("\(sourceID, privacy: .public): \(retaken.replaced.count) of \(slides.count) slide(s) have a finished picture now, \(retaken.different.count) differ at their end")
        var result = RetakenSlides()
        for slide in slides {
            if retaken.replaced.contains(slide.imagePath) {
                result.replaced.append(slide.index)
            } else if retaken.different.contains(slide.imagePath) {
                result.different.append(slide.index)
            } else if retaken.seconds[slide.imagePath] != nil {
                result.unchanged.append(slide.index)
            } else {
                result.missed.append(slide.index)
            }
        }
        return result
    }

    /// The slides of this talk that were put on canvases or in decks before it was cut
    /// hold their own copy of the picture, and a clip its shape.
    private func updateCutPictures(of frames: [YouTubeSlideFrameContext], sourceID: String) async {
        do {
            let made = try await storage.loadSlides().filter { $0.sourceIDs.contains(sourceID) }
            var changed = false
            for slide in made {
                guard let page = try await storage.readLocalSiteFile(artifactID: slide.id, path: SiteFilePath.entryFile),
                      let key = DeckSlidePage.key(inHTML: String(decoding: page, as: UTF8.self)), key.hasPrefix(sourceID + "#"),
                      let frame = YouTubeSlideFrameContext.frame(at: String(key.dropFirst(sourceID.count + 1)), in: frames) else { continue }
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
