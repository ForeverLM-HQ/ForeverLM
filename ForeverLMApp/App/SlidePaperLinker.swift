import Foundation
import ImageIO
import OSLog
import Vision

private let slidePaperLogger = Logger(subsystem: "com.foreverlm", category: "SlidePapers")

/// Finds the papers that slides print and what each of them is, and remembers it,
/// so a slide is read once and a paper is looked up once. Reads pictures on this
/// Mac and asks Crossref, with no AI service.
actor SlidePaperLinker {
    static let shared = SlidePaperLinker(ledger: ForeverLMRuntimeIdentity.isTestHost ? nil : ForeverLMRuntimeIdentity.applicationSupportRootURL
        .appendingPathComponent("Caches", isDirectory: true)
        .appendingPathComponent("SlidePapers", isDirectory: true)
        .appendingPathComponent("papers.json"))

    typealias LookUp = @Sendable (PrintedPaper) async -> SlideCitationService.PrintedPaperAnswer

    /// What a slide's page becomes. `isOpen` when it prints a paper nobody knew.
    struct Page: Equatable, Sendable {
        let html: String
        let isOpen: Bool
    }

    private struct Ledger: Codable {
        struct Slide: Codable { var changed: Double; var isOpen: Bool; var read: Date }
        struct Paper: Codable { var link: SlidePaperLink?; var asked: Date }
        /// A talk's slide that a model was given, by its picture. `failures` is 0 once it was read.
        struct Scan: Codable { var failures: Int; var last: Date }
        struct Picture: Codable {
            var changed: Double
            var areas: [SlidePaperArea]
            var isOpen: Bool
            var read: Date
            /// Whether its words hint at a paper (`SlidePaperText.mayShowPapers`). Not in a file from before 1.7.44.
            var hints: Bool?
        }
        /// Whether a slide's own words name a paper, as the slide was at `changed`.
        struct Name: Codable { var changed: Double; var names: Bool }

        /// Raised when the lines are read in a new way: everything is read again.
        /// 2: under 1, a paper whose lookup was refused could be written down as unknown.
        static let currentRule = 2
        var rule = Ledger.currentRule
        /// Raised when more papers can be found from the same line: those nobody knew are
        /// asked for again, and only what names them is read again. 2 and 3: more journals' short names.
        static let currentLookup = 3
        var lookup: Int?
        var slides: [String: Slide] = [:]
        var papers: [String: Paper] = [:]
        var pictures: [String: Picture] = [:]
        /// Kept when the rule is raised: these cost model calls. Not in a file from before 1.7.42.
        var scans: [String: Scan]?
        var names: [String: Name]?

        /// What still holds under the rules of now.
        var current: Ledger {
            guard rule == Self.currentRule else { return Ledger(lookup: Self.currentLookup, scans: scans) }
            guard lookup != Self.currentLookup else { return self }
            var ledger = self
            ledger.lookup = Self.currentLookup
            ledger.papers = papers.filter { $0.value.link != nil }
            ledger.slides = slides.filter { !$0.value.isOpen }
            ledger.pictures = pictures.filter { !$0.value.isOpen }
            return ledger
        }
    }

    /// A slide no model could read this often waits as long as an unknown paper does.
    private static let triesPerScan = 3

    /// A paper that was not known is asked for again: a new one can take a while to be listed.
    private static let askAgain: TimeInterval = 30 * 86_400

    private let file: URL?
    private let lookUp: LookUp
    private var kept: Ledger?
    private var isChanged = false
    /// Papers that could not be looked up since the app started, so what names them is still to do.
    private(set) var unanswered = 0

    init(ledger file: URL?, lookUp: @escaping LookUp = SlidePaperLinker.crossref) {
        self.file = file
        self.lookUp = lookUp
    }

    static let crossref: LookUp = { paper in
        guard !ForeverLMRuntimeIdentity.isTestHost else { return .unanswered }
        return await SlideCitationService.paper(printedAs: paper)
    }

    // MARK: Slides of the library

    /// Those of `slides` that were not read since they last changed, in the same order.
    func unread(among slides: [Slide]) -> [Slide] {
        let ledger = remembered()
        return slides.filter { slide in
            guard let read = ledger.slides[slide.id], abs(read.changed - slide.updatedAt.timeIntervalSince1970) < 1 else { return true }
            return read.isOpen && Date().timeIntervalSince(read.read) > Self.askAgain
        }
    }

    func markRead(_ slideID: String, changed: Date, isOpen: Bool) {
        var ledger = remembered()
        ledger.slides[slideID] = Ledger.Slide(changed: changed.timeIntervalSince1970, isOpen: isOpen, read: Date())
        kept = ledger
        isChanged = true
    }

    /// `html` with a link to every paper it prints: over the picture it is made
    /// of, `picture`, or in its words. Nil when a paper could not be looked up now.
    func page(_ html: String, picture: Data?) async -> Page? {
        if let picture {
            guard let read = await Self.read(picture) else { return Page(html: html, isOpen: false) }
            guard let found = await areas(of: read.papers) else { return nil }
            return Page(html: SlidePaperBlock.set(found.areas, in: html, shape: read.shape), isOpen: found.isOpen)
        }
        var links: [String: SlidePaperLink] = [:], isOpen = false
        for paper in autoreleasepool(invoking: { SlidePaperPage.papers(in: html) }) {
            switch await answer(for: paper) {
            case .paper(let link): links[paper.key] = link
            case .noPaper: isOpen = true
            case .unanswered: return nil
            }
        }
        return Page(html: autoreleasepool { SlidePaperPage.linked(html, links: links) }, isOpen: isOpen)
    }

    /// Whether the words of `slide` name a paper; nil when it was not looked at since it last changed.
    func namesPapers(_ slide: Slide) -> Bool? {
        guard let known = remembered().names?[slide.id], abs(known.changed - slide.updatedAt.timeIntervalSince1970) < 1 else { return nil }
        return known.names
    }

    func note(_ slide: Slide, namesPapers names: Bool) {
        var ledger = remembered()
        kept = nil
        ledger.names = ledger.names ?? [:]
        ledger.names?[slide.id] = Ledger.Name(changed: slide.updatedAt.timeIntervalSince1970, names: names)
        kept = ledger
        isChanged = true
    }

    // MARK: Slides of a talk

    /// Whether the picture at `path` was read before, as far as this Mac remembers.
    func hasRead(pictureAt path: String) -> Bool { remembered().pictures[path] != nil }

    /// Whether the words read from the picture at `path` hint at a paper. False until it was read.
    func hintsAtPapers(pictureAt path: String) -> Bool {
        remembered().pictures[path].map { $0.hints ?? true } ?? false
    }

    /// The papers on a talk's slide, its picture at `path` as the talk's text names
    /// it. None when the picture is not on this Mac or a paper can't be looked up now.
    func areas(onPictureAt path: String) async -> [SlidePaperArea] {
        guard let place = StorageService.locateSourceFile(path) else { return [] }
        let changed = ((try? FileManager.default.attributesOfItem(atPath: place))?[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0
        if let known = remembered().pictures[path], known.changed == changed,
           !known.isOpen || Date().timeIntervalSince(known.read) < Self.askAgain {
            return known.areas
        }
        guard let data = FileManager.default.contents(atPath: place), let read = await Self.read(data),
              let found = await areas(of: read.papers) else { return [] }
        var ledger = remembered()
        ledger.pictures[path] = Ledger.Picture(changed: changed, areas: found.areas, isOpen: found.isOpen, read: Date(), hints: read.hints)
        kept = ledger
        isChanged = true
        return found.areas
    }

    /// The papers named in the words of a PDF whose pages are slides, in order.
    func papers(inPDFAt path: String) async -> [SlidePaperLink] {
        let changed = ((try? FileManager.default.attributesOfItem(atPath: path))?[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0
        let key = "pdf:" + path
        if let known = remembered().pictures[key], known.changed == changed,
           !known.isOpen || Date().timeIntervalSince(known.read) < Self.askAgain {
            return known.areas.map(\.link)
        }
        let named = await Task.detached(priority: .utility) {
            SlidePDF.texts(atPath: path).flatMap { page in
                // A page's text has a line break where the line wraps, or where another begins.
                SlidePaperText.papers(in: page).map { Found(paper: $0, boxes: [.zero]) }
            }
        }.value
        guard let found = await areas(of: named) else { return [] }
        var ledger = remembered()
        ledger.pictures[key] = Ledger.Picture(changed: changed, areas: found.areas, isOpen: found.isOpen, read: Date())
        kept = ledger
        isChanged = true
        return found.areas.map(\.link)
    }

    // MARK: A model's look at a talk

    /// Those of `frames` that no model has read yet and whose picture is on this Mac.
    /// `hintingAtPapers`: only those whose words, read here before, hint at a paper.
    func unscanned(among frames: [YouTubeSlideFrameContext], hintingAtPapers: Bool = false) -> [YouTubeSlideFrameContext] {
        let scans = remembered().scans ?? [:]
        return frames.filter { frame in
            if hintingAtPapers, !hintsAtPapers(pictureAt: frame.imagePath) { return false }
            if let scan = scans[frame.imagePath] {
                guard scan.failures > 0,
                      scan.failures < Self.triesPerScan || Date().timeIntervalSince(scan.last) > Self.askAgain else { return false }
            }
            return StorageService.locateSourceFile(frame.imagePath) != nil
        }
    }

    /// `unread` are those of `paths` to read again.
    func markScanned(_ paths: [String], unread: Set<String>) {
        var ledger = remembered()
        var scans = ledger.scans ?? [:]
        for path in paths {
            scans[path] = Ledger.Scan(failures: unread.contains(path) ? (scans[path]?.failures ?? 0) + 1 : 0, last: Date())
        }
        ledger.scans = scans
        kept = ledger
        isChanged = true
    }

    // MARK: Papers

    private enum Answer { case paper(SlidePaperLink), noPaper, unanswered }

    private func areas(of papers: [Found]) async -> (areas: [SlidePaperArea], isOpen: Bool)? {
        var areas: [SlidePaperArea] = [], isOpen = false
        for found in papers {
            switch await answer(for: found.paper) {
            case .paper(let link): areas += found.boxes.map { SlidePaperArea(box: $0, link: link) }
            case .noPaper: isOpen = true
            case .unanswered: return nil
            }
        }
        return (areas, isOpen)
    }

    private func answer(for paper: PrintedPaper) async -> Answer {
        let key = paper.key
        if let known = remembered().papers[key] {
            if let link = known.link { return .paper(link) }
            if Date().timeIntervalSince(known.asked) < Self.askAgain { return .noPaper }
        }
        let link: SlidePaperLink?
        switch await lookUp(paper) {
        case .paper(let record): link = SlidePaperLink(doi: record.doi, title: record.title, authors: record.authors, journal: record.journal, year: record.year)
        case .noPaper: link = nil
        case .unanswered:
            unanswered += 1
            return .unanswered
        }
        // Stopped halfway, a lookup fails and says nothing about the paper.
        guard link != nil || !Task.isCancelled else { return .unanswered }
        var ledger = remembered()
        ledger.papers[key] = Ledger.Paper(link: link, asked: Date())
        kept = ledger
        isChanged = true
        return link.map(Answer.paper) ?? .noPaper
    }

    // MARK: Reading a picture

    private struct Found: Sendable { let paper: PrintedPaper; let boxes: [CGRect] }

    /// The papers named on a picture, and its width for each part of its height.
    private static func read(_ data: Data) async -> (papers: [Found], shape: CGFloat, hints: Bool)? {
        await Task.detached(priority: .utility) {
            autoreleasepool { () -> (papers: [Found], shape: CGFloat, hints: Bool)? in
                guard let source = CGImageSourceCreateWithData(data as CFData, nil),
                      let image = CGImageSourceCreateImageAtIndex(source, 0, nil), image.height > 0 else { return nil }
                let printed = Self.lines(in: image)
                let papers = SlidePaperText.papers(on: printed).map { Found(paper: $0.paper, boxes: $0.boxes) }
                let hints = SlidePaperText.mayShowPapers(printed.map(\.text).joined(separator: "\n"))
                return (papers, CGFloat(image.width) / CGFloat(image.height), hints)
            }
        }.value
    }

    /// The lines of text on a picture with their places, read on this Mac.
    static func lines(in image: CGImage) -> [SlidePaperText.Line] {
        let request = PDFTextExtractor.textRecognitionRequest()
        do {
            try VNImageRequestHandler(cgImage: image, options: [:]).perform([request])
        } catch {
            slidePaperLogger.error("A slide's picture could not be read: \(error.localizedDescription, privacy: .public)")
            return []
        }
        func fromTop(_ box: CGRect) -> CGRect { CGRect(x: box.minX, y: 1 - box.maxY, width: box.width, height: box.height) }
        return (request.results ?? []).compactMap { line in
            guard let text = line.topCandidates(1).first else { return nil }
            return SlidePaperText.Line(text: text.string, box: fromTop(line.boundingBox)) { part in
                guard let range = Range(part, in: text.string), let box = try? text.boundingBox(for: range) else { return nil }
                return fromTop(box.boundingBox)
            }
        }
    }

    // MARK: What is remembered

    private func remembered() -> Ledger {
        if let kept { return kept }
        let read = file.flatMap { try? Data(contentsOf: $0) }.flatMap { try? JSONDecoder().decode(Ledger.self, from: $0) }
        let ledger = read?.current ?? Ledger(lookup: Ledger.currentLookup)
        kept = ledger
        return ledger
    }

    func save() {
        guard isChanged, let file, let kept, let data = try? JSONEncoder().encode(kept) else { return }
        do {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: file, options: .atomic)
            isChanged = false
        } catch {
            slidePaperLogger.error("What was found on slides could not be kept: \(error.localizedDescription, privacy: .public)")
        }
    }
}

// MARK: - Going through the library

/// The one pass over the library's slides that runs at a time.
@MainActor
final class SlidePaperPass {
    var task: Task<Void, Never>?
    /// The slides are being read again because of links this pass made.
    var isReloading = false
    /// When every talk was last gone through.
    var talksRead: Date?
    /// A model is reading talks. `scansAgain` when another talk came in meanwhile.
    var scan: Task<Void, Never>?
    var scansAgain = false
    /// Tells the readers, in a moment, that lists of papers changed.
    var note: Task<Void, Never>?
    /// When the Mac was last seen to have power. Asking is a call to another process.
    var hadPower: ContinuousClock.Instant?
}

extension StudioViewModel {
    /// Slides of the last day are read first, up to this many.
    private static let slidesReadAtOnce = 60
    /// Papers that could not be looked up, in a row, before the pass waits: then it is
    /// the network or Crossref, not the paper.
    private static let failuresBeforeWaiting = 5
    /// Between two rounds through all talks.
    private static let talksAgain: TimeInterval = 3_600

    /// Links the papers on slides that are new or were changed, a moment after the
    /// last of them came in, and on those that were there before. A pass under way
    /// starts over, so that what is new goes first; what it has read stays read.
    func linkPapersOnSlidesSoon() {
        guard !ForeverLMRuntimeIdentity.isTestHost, activeTeamID == nil else { return }
        let before = slidePaperPass.task
        before?.cancel()
        slidePaperPass.task = Task(priority: .utility) { [weak self] in
            await before?.value
            guard (try? await Task.sleep(for: .seconds(3))) != nil else { return }
            await self?.linkPapersOnSlides(with: .shared)
        }
    }

    func linkPapersOnSlides(with linker: SlidePaperLinker) async {
        guard hasCompletedInitialQueueLoad, activeTeamID == nil, screenRecordScope == nil, !ScreenRecordMode.isEffective else { return }
        let unread = await linker.unread(among: slides.filter { !$0.isCard }.sorted { $0.updatedAt > $1.updatedAt })
        if !unread.isEmpty { slidePaperLogger.notice("Looking for papers on \(unread.count) slide(s)") }
        let unansweredBefore = await linker.unanswered

        // What names a paper goes first: a library holds thousands of slides that name none.
        let new = unread.prefix(Self.slidesReadAtOnce).prefix { Date().timeIntervalSince($0.updatedAt) < 86_400 }
        guard await linkPapers(onAll: Array(new), with: linker, waitsForPower: false) else { return }
        let (naming, others) = await slidesByWhetherTheyNamePapers(unread.dropFirst(new.count), with: linker)
        guard !Task.isCancelled else { return }
        slidePaperLogger.notice("\(naming.count) of them name a paper in their words")
        guard await linkPapers(onAll: naming, with: linker, waitsForPower: false) else { return }
        if slidePaperPass.talksRead.map({ Date().timeIntervalSince($0) > Self.talksAgain }) ?? true {
            await readPapersOnTalks(with: linker)
            await linker.save()
            guard !Task.isCancelled else { return }
            if await linker.unanswered == unansweredBefore { slidePaperPass.talksRead = Date() }
            scanTalksForPapersSoon()
        }
        // The rest is read from the pictures alone, in case their words were taken down wrong.
        guard await linkPapers(onAll: others, with: linker, waitsForPower: true) else { return }
        let left = await linker.unanswered - unansweredBefore
        if !unread.isEmpty { slidePaperLogger.notice("Went through the slides; \(left) paper(s) could not be looked up") }
        guard left > 0, (try? await Task.sleep(for: AutomaticSlideCapture.waitForRoom)) != nil else { return }
        linkPapersOnSlidesSoon()
    }

    /// Those whose page has the words of a paper's line, a picture's description
    /// included, and the others, each in the same order.
    private func slidesByWhetherTheyNamePapers(_ slides: ArraySlice<Slide>, with linker: SlidePaperLinker) async -> (naming: [Slide], others: [Slide]) {
        var naming: [Slide] = [], others: [Slide] = []
        for slide in slides {
            guard !Task.isCancelled else { break }
            let names: Bool
            if let known = await linker.namesPapers(slide) {
                names = known
            } else if let data = try? await storage.readLocalSiteFile(artifactID: slide.id, path: SiteFilePath.entryFile) {
                names = await Task.detached(priority: .utility) {
                    // Thousands of pages in a row: what the search makes of each goes with it.
                    autoreleasepool { SlidePaperText.mayNamePapers(String(decoding: data, as: UTF8.self)) }
                }.value
                await linker.note(slide, namesPapers: names)
            } else {
                names = false
            }
            if names { naming.append(slide) } else { others.append(slide) }
        }
        await linker.save()
        return (naming, others)
    }

    /// Links the papers on each of `slides`. A slide whose paper can't be looked up now is
    /// left for the next pass, and the others go on. False once stopped.
    private func linkPapers(onAll slides: [Slide], with linker: SlidePaperLinker, waitsForPower: Bool) async -> Bool {
        var linked = 0, failures = 0
        for (index, slide) in slides.enumerated() {
            if waitsForPower {
                guard await hasPowerToReadSlides() else { break }
            }
            do {
                if let changed = try await linkPapers(on: slide, with: linker) {
                    failures = 0
                    if changed { linked += 1 }
                } else {
                    failures += 1
                }
            } catch {
                slidePaperLogger.error("Slide \(slide.id, privacy: .public) could not be linked: \(error.localizedDescription, privacy: .public)")
            }
            guard !Task.isCancelled else { break }
            if index % 25 == 24 { await linker.save() }
            // Seldom: every slide in the library is read again and drawn again.
            if linked >= 400 {
                linked = 0
                await showLinkedSlides()
            }
            if failures >= Self.failuresBeforeWaiting {
                failures = 0
                slidePaperLogger.notice("Papers can't be looked up now; waiting")
                guard (try? await Task.sleep(for: AutomaticSlideCapture.waitForRoom)) != nil else { break }
            }
        }
        if linked > 0 { await showLinkedSlides() }
        await linker.save()
        return !Task.isCancelled
    }

    /// Whether the slide's page was changed; nil when its papers can't be looked up now.
    private func linkPapers(on slide: Slide, with linker: SlidePaperLinker) async throws -> Bool? {
        // A page that has not come from iCloud yet is read once it has.
        guard let data = try await storage.readLocalSiteFile(artifactID: slide.id, path: SiteFilePath.entryFile) else { return false }
        // Off the main actor: a page can hold its pictures in itself.
        let (html, path) = await Task.detached(priority: .utility) {
            let html = String(decoding: data, as: UTF8.self)
            return (html, DeckSlidePage.picture(inHTML: html).flatMap(SiteFilePath.normalize))
        }.value
        var picture: Data?
        if let path {
            picture = try await storage.readLocalSiteFile(artifactID: slide.id, path: path)
            guard picture != nil else { return false }
        }
        guard let page = await linker.page(html, picture: picture) else { return nil }
        guard page.html != html else {
            await linker.markRead(slide.id, changed: slide.updatedAt, isOpen: page.isOpen)
            return false
        }
        guard let changed = try await storage.replaceSlidePage(slideID: slide.id, from: data, to: Data(page.html.utf8)) else { return false }
        await linker.markRead(slide.id, changed: changed, isOpen: page.isOpen)
        return true
    }

    private func showLinkedSlides() async {
        slidePaperPass.isReloading = true
        defer { slidePaperPass.isReloading = false }
        do {
            try await reloadSlides()
        } catch {
            slidePaperLogger.error("Slides could not be read again: \(error.localizedDescription, privacy: .public)")
        }
    }

    /// Reads every talk's slides and every PDF of slides that is a source of the library.
    private func readPapersOnTalks(with linker: SlidePaperLinker) async {
        for deck in await readSlideDecks() ?? [] {
            guard !Task.isCancelled else { return }
            switch deck.kind {
            case .video, .recording:
                let frames = deck.slides.compactMap { slide -> YouTubeSlideFrameContext? in
                    if case .frame(let frame) = slide.place { frame } else { nil }
                }
                await listPapers(on: frames, ofTalk: deck.sourceID, with: linker, waitsForPower: true)
            case .document:
                await listPapers(ofPDF: deck, with: linker)
            }
            await linker.save()
        }
    }

    /// A talk whose slides were just taken gets its papers at once.
    func listPapersOfNewTalk(_ sourceID: String, content: String) {
        guard !ForeverLMRuntimeIdentity.isTestHost else { return }
        Task(priority: .utility) {
            let frames = await Task.detached(priority: .utility) { YouTubeSlideContentParser.parse(content).displaySlides }.value
            await listPapers(on: frames, ofTalk: sourceID, with: .shared)
            await SlidePaperLinker.shared.save()
            scanTalksForPapersSoon()
        }
    }

    // MARK: A model's look at every talk

    private static let slidesPerScan = 4
    /// OpenRouter answers about twenty requests a minute on its free models, for everything
    /// in the app together. At this pace most slides are read there and few on the backup.
    private static let scanPace: Duration = .seconds(15)
    /// Rounds in a row that read nothing, before the rest waits for the next pass.
    private static let failedScansBeforeStopping = 3

    /// Has a model read the slides of every YouTube talk for papers that are printed without
    /// a journal or as a picture of their first page (product owner, 2026-12-30: "now just
    /// always do it", "it can use openrouters free model and the free anthropic api credits").
    func scanTalksForPapersSoon() {
        guard !ForeverLMRuntimeIdentity.isTestHost, PaidSourceCleanupPolicy.runsPaidCleanup else { return }
        guard slidePaperPass.scan == nil else {
            slidePaperPass.scansAgain = true
            return
        }
        slidePaperPass.scan = Task(priority: .utility) { [weak self] in
            repeat {
                self?.slidePaperPass.scansAgain = false
                await self?.scanTalksForPapers(with: .shared)
            } while self?.slidePaperPass.scansAgain == true
            self?.slidePaperPass.scan = nil
        }
    }

    /// The free models, then Claude for a learner who set a monthly limit for it, which it
    /// stays under (`ClaudeSpendGuard`). No other model that costs money, whatever the
    /// Background settings name. Reads the keychain: call off the main actor.
    nonisolated static func modelsForTalkScan() -> [AITaskConfig] {
        var routes: [AITaskModelRoute] = []
        if !AIDataPolicy.hidesTrainingModels {
            routes.append(AITaskModelRoute(provider: .openRouter, model: AIModelDefaults.openRouterFreeRouter))
        }
        let claude = ClaudeSpendGuard.shared.settings
        if !claude.limits.isEmpty, !claude.isPaused {
            routes.append(AITaskModelRoute(provider: .anthropic, model: "claude-haiku-5-5"))
        }
        return routes.compactMap { AIBackupModels.config(for: $0, task: .slideCitationExtraction) }
    }

    /// The newest talk first, a few slides at a time. Only slides whose words hint at a paper
    /// are sent, each once. A meeting's never are: free models may keep what they are given.
    private func scanTalksForPapers(with linker: SlidePaperLinker) async {
        let models = await Task.detached(priority: .utility) { Self.modelsForTalkScan() }.value
        guard !models.isEmpty, let decks = await readSlideDecks() else { return }
        var failuresInARow = 0
        for deck in decks.filter({ $0.kind == .video }).sorted(by: { $0.added > $1.added }) {
            guard let article = articlesById[deck.sourceID], article.teamID == nil,
                  article.sourceType != .meeting, YouTubeTranscriptService.isYouTubeURL(article.url) else { continue }
            let frames = await linker.unscanned(among: deck.slides.compactMap { slide -> YouTubeSlideFrameContext? in
                if case .frame(let frame) = slide.place { frame } else { nil }
            }, hintingAtPapers: true)
            for start in stride(from: 0, to: frames.count, by: Self.slidesPerScan) {
                guard !Task.isCancelled, activeTeamID == nil, screenRecordScope == nil, !ScreenRecordMode.isEffective,
                      await backgroundAISpendAllowed() else { return }
                let part = Array(frames[start..<min(start + Self.slidesPerScan, frames.count)])
                let next = ContinuousClock.now + Self.scanPace
                do {
                    let read = try await SlideCitationService.shared.papers(
                        on: part, source: AIUsageSource(source: article),
                        videoContext: slideCitationVideoContext(for: deck.sourceID), models: models, aiService: aiService
                    )
                    await listCitedPapers(read.papers, of: deck.sourceID)
                    await linker.markScanned(part.map(\.imagePath), unread: read.unread)
                    await linker.save()
                    failuresInARow = read.unread.count == part.count ? failuresInARow + 1 : 0
                } catch {
                    slidePaperLogger.error("Talks can't be read for papers now: \(error.localizedDescription, privacy: .public)")
                    return
                }
                guard failuresInARow < Self.failedScansBeforeStopping else {
                    slidePaperLogger.notice("Reading talks for papers waits: nothing could be read \(failuresInARow) times in a row")
                    return
                }
                guard (try? await Task.sleep(until: next, clock: .continuous)) != nil else { return }
            }
        }
        slidePaperLogger.notice("Every talk was read for papers")
    }

    /// Puts the papers printed on a talk's slides in its list of cited papers, each
    /// once, with the slide it is on. Every picture is read: a talk's text holds no words of its slides.
    func listPapers(on frames: [YouTubeSlideFrameContext], ofTalk sourceID: String, with linker: SlidePaperLinker, waitsForPower: Bool = false) async {
        var found: [VideoCitedPaper] = []
        for frame in frames {
            if waitsForPower, !(await linker.hasRead(pictureAt: frame.imagePath)) {
                guard await hasPowerToReadSlides() else { return }
            }
            guard !Task.isCancelled else { return }
            for area in await linker.areas(onPictureAt: frame.imagePath) {
                found.append(Self.citedPaper(area.link, in: sourceID, on: frame))
            }
        }
        await listCitedPapers(found, of: sourceID)
    }

    /// The same for a PDF of slides. One whose reference list was read has its papers from there.
    private func listPapers(ofPDF deck: SlideDeck, with linker: SlidePaperLinker) async {
        guard let article = articlesById[deck.sourceID], Self.supportsReferenceExtraction(article),
              case .page(_, let path)? = deck.slides.first?.place, await loadCitedPapers(forSourceID: deck.sourceID).isEmpty else { return }
        await listCitedPapers(await linker.papers(inPDFAt: path).map { Self.citedPaper($0, in: deck.sourceID, on: nil) }, of: deck.sourceID)
    }

    nonisolated static func citedPaper(_ link: SlidePaperLink, in sourceID: String, on frame: YouTubeSlideFrameContext?) -> VideoCitedPaper {
        VideoCitedPaper(
            sourceID: sourceID, title: link.title, authors: link.authors, year: link.year, journal: link.journal,
            doi: link.doi, url: "https://doi.org/\(link.doi)", slideTimeSeconds: frame?.timeSeconds, slideImagePath: frame?.imagePath
        )
    }

    /// Adds what is not in the source's list yet. A row it has stays as it is, a
    /// dismissed one too; one that a scan could not match becomes the paper it is.
    func listCitedPapers(_ found: [VideoCitedPaper], of sourceID: String) async {
        guard !found.isEmpty, !isActiveLibraryReadOnly else { return }
        do {
            var listed = try await storage.loadVideoCitedPapers(forSourceID: sourceID)
            var isChanged = false
            var keys = Set(listed.map(\.dedupKey))
            for paper in found where keys.insert(paper.dedupKey).inserted {
                var row = markingIfAlreadyInLibrary(paper)
                if let index = listed.firstIndex(where: { Self.isSameCitation($0, as: paper) }) {
                    row = Self.upgrading(listed[index], to: row)
                    row.slideTimeSeconds = listed[index].slideTimeSeconds
                    row.slideImagePath = listed[index].slideImagePath
                    listed[index] = row
                } else {
                    listed.append(row)
                }
                try await storage.saveVideoCitedPaper(row)
                isChanged = true
            }
            if isChanged { noteCitedPapersChangedSoon() }
        } catch {
            slidePaperLogger.error("Papers of \(sourceID, privacy: .public) could not be listed: \(error.localizedDescription, privacy: .public)")
        }
    }

    /// Every open reader is drawn again for it, and a pass changes one talk after the other.
    private func noteCitedPapersChangedSoon() {
        guard slidePaperPass.note == nil else { return }
        slidePaperPass.note = Task { [weak self] in
            try? await Task.sleep(for: .seconds(3))
            self?.slidePaperPass.note = nil
            self?.noteCitedPapersChanged()
        }
    }

    /// Whether `row`, which no record was found for, was read from the line that names `paper`.
    nonisolated static func isSameCitation(_ row: VideoCitedPaper, as paper: VideoCitedPaper) -> Bool {
        guard row.status == .unresolved, row.slideImagePath == paper.slideImagePath,
              let printed = SlideCitationService.firstAuthorSurname(row.authors),
              let author = SlideCitationService.firstAuthorSurname(paper.authors) else { return false }
        return SlideCitationService.surnamesMatch(printed, author) && row.year != nil && SlideCitationService.yearsAgree(row.year, paper.year)
    }

    /// Waits for power. It writes next to nothing, so it needs no room on the disk. False once stopped.
    private func hasPowerToReadSlides() async -> Bool {
        if let hadPower = slidePaperPass.hadPower, ContinuousClock.now - hadPower < .seconds(30) { return !Task.isCancelled }
        while !ScheduledTaskWakeKeeper.isOnPower || ProcessInfo.processInfo.isLowPowerModeEnabled {
            guard (try? await Task.sleep(for: AutomaticSlideCapture.waitForRoom)) != nil else { return false }
        }
        slidePaperPass.hadPower = ContinuousClock.now
        return !Task.isCancelled
    }
}
