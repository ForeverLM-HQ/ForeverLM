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
        struct Picture: Codable { var changed: Double; var areas: [SlidePaperArea]; var isOpen: Bool; var read: Date }

        /// Raised when the lines are read in a new way: everything is read again.
        static let currentRule = 1
        var rule = Ledger.currentRule
        var slides: [String: Slide] = [:]
        var papers: [String: Paper] = [:]
        var pictures: [String: Picture] = [:]
    }

    /// A paper that was not known is asked for again: a new one can take a while to be listed.
    private static let askAgain: TimeInterval = 30 * 86_400

    private let file: URL?
    private let lookUp: LookUp
    private var kept: Ledger?
    private var isChanged = false

    init(ledger file: URL?, lookUp: @escaping LookUp = SlidePaperLinker.crossref) {
        self.file = file
        self.lookUp = lookUp
    }

    static let crossref: LookUp = { paper in
        guard !ForeverLMRuntimeIdentity.isTestHost else { return .unanswered }
        // An easy pace for a service that is free to all.
        try? await Task.sleep(for: .milliseconds(250))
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
        for paper in SlidePaperPage.papers(in: html) {
            switch await answer(for: paper) {
            case .paper(let link): links[paper.key] = link
            case .noPaper: isOpen = true
            case .unanswered: return nil
            }
        }
        return Page(html: SlidePaperPage.linked(html, links: links), isOpen: isOpen)
    }

    // MARK: Slides of a talk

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
        ledger.pictures[path] = Ledger.Picture(changed: changed, areas: found.areas, isOpen: found.isOpen, read: Date())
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
        case .unanswered: return .unanswered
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
    private static func read(_ data: Data) async -> (papers: [Found], shape: CGFloat)? {
        await Task.detached(priority: .utility) {
            autoreleasepool { () -> (papers: [Found], shape: CGFloat)? in
                guard let source = CGImageSourceCreateWithData(data as CFData, nil),
                      let image = CGImageSourceCreateImageAtIndex(source, 0, nil), image.height > 0 else { return nil }
                let papers = SlidePaperText.papers(on: lines(in: image)).map { Found(paper: $0.paper, boxes: $0.boxes) }
                return (papers, CGFloat(image.width) / CGFloat(image.height))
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
        let ledger = read.flatMap { $0.rule == Ledger.currentRule ? $0 : nil } ?? Ledger()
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
}

extension StudioViewModel {
    /// Slides of the last day are read at once, up to this many; the rest wait
    /// until the Mac is plugged in and has room.
    private static let slidesReadAtOnce = 60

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
        var linked = 0
        if !unread.isEmpty { slidePaperLogger.notice("Looking for papers on \(unread.count) slide(s)") }
        for (index, slide) in unread.enumerated() {
            let isNew = index < Self.slidesReadAtOnce && Date().timeIntervalSince(slide.updatedAt) < 86_400
            if !isNew {
                guard await hasRoomToReadSlides() else { break }
            }
            do {
                guard let changed = try await linkPapers(on: slide, with: linker) else { break }
                if changed { linked += 1 }
            } catch {
                slidePaperLogger.error("Slide \(slide.id, privacy: .public) could not be linked: \(error.localizedDescription, privacy: .public)")
            }
            guard !Task.isCancelled else { break }
            if index % 25 == 24 { await linker.save() }
            if linked >= 50 {
                linked = 0
                await showLinkedSlides()
            }
        }
        if linked > 0 { await showLinkedSlides() }
        await linker.save()
        guard !Task.isCancelled, await hasRoomToReadSlides() else { return }
        await readPapersOnTalks(with: linker)
        await linker.save()
    }

    /// Whether the slide's page was changed; nil when its papers can't be looked up now.
    private func linkPapers(on slide: Slide, with linker: SlidePaperLinker) async throws -> Bool? {
        // A page that has not come from iCloud yet is read once it has.
        guard let data = try await storage.readLocalSiteFile(artifactID: slide.id, path: SiteFilePath.entryFile) else { return false }
        let html = String(decoding: data, as: UTF8.self)
        var picture: Data?
        if let path = DeckSlidePage.picture(inHTML: html).flatMap(SiteFilePath.normalize) {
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
                await listPapers(on: frames, ofTalk: deck.sourceID, with: linker)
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
        }
    }

    /// Puts the papers printed on a talk's slides in its list of cited papers, each
    /// once, with the slide it is on.
    func listPapers(on frames: [YouTubeSlideFrameContext], ofTalk sourceID: String, with linker: SlidePaperLinker) async {
        var found: [VideoCitedPaper] = []
        for frame in frames where SlidePaperText.mayNamePapers(frame.recognizedText) {
            guard !Task.isCancelled else { return }
            for area in await linker.areas(onPictureAt: frame.imagePath) {
                found.append(Self.citedPaper(area.link, in: sourceID, on: frame))
            }
        }
        await listCitedPapers(found, of: sourceID)
    }

    /// The same for a PDF of slides. One whose reference list was read has its papers from there.
    private func listPapers(ofPDF deck: SlideDeck, with linker: SlidePaperLinker) async {
        guard let article = articles.first(where: { $0.id == deck.sourceID }), Self.supportsReferenceExtraction(article),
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
            for paper in found where !listed.contains(where: { $0.dedupKey == paper.dedupKey }) {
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
            if isChanged { noteCitedPapersChanged() }
        } catch {
            slidePaperLogger.error("Papers of \(sourceID, privacy: .public) could not be listed: \(error.localizedDescription, privacy: .public)")
        }
    }

    /// Whether `row`, which no record was found for, was read from the line that names `paper`.
    nonisolated static func isSameCitation(_ row: VideoCitedPaper, as paper: VideoCitedPaper) -> Bool {
        guard row.status == .unresolved, row.slideImagePath == paper.slideImagePath,
              let printed = SlideCitationService.firstAuthorSurname(row.authors),
              let author = SlideCitationService.firstAuthorSurname(paper.authors) else { return false }
        return SlideCitationService.surnamesMatch(printed, author) && row.year != nil && SlideCitationService.yearsAgree(row.year, paper.year)
    }

    /// Waits for power, an open network and room on the disk. False once stopped.
    private func hasRoomToReadSlides() async -> Bool {
        while await !automaticSlideCapture.mayReadStoredTalks() {
            guard (try? await Task.sleep(for: AutomaticSlideCapture.waitForRoom)) != nil else { return false }
        }
        return !Task.isCancelled
    }
}
