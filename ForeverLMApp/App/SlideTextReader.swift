import Foundation
import ImageIO
import OSLog
import SwiftUI
import Vision

private let slideTextLogger = Logger(subsystem: "com.foreverlm", category: "SlideText")

// MARK: - Reading the words on a canvas's slides
//
// What the canvas's find field searches on a slide (`KnowledgeMapSlideWords`):
// the words of its page, and where the slide is a picture (a page of a PDF, a
// talk's frame) those read from the picture on this Mac, with no AI service.
// Every slide on a canvas is read once, when the canvas is first shown or the
// slide is put on it, and again only when its picture changes.

/// Reads slides and remembers what pictures say.
actor SlideTextReader {
    static let shared = SlideTextReader(file: ForeverLMRuntimeIdentity.isTestHost ? nil : ForeverLMRuntimeIdentity.applicationSupportRootURL
        .appendingPathComponent("Caches", isDirectory: true)
        .appendingPathComponent("SlideText", isDirectory: true)
        .appendingPathComponent("pictures.json"))

    /// A slide to read. `version` changes when its page does.
    struct Wanted: Sendable {
        let ref: String
        let version: String
        let folder: URL
        let page: String
        let figureID: String
        /// A slide of its own, whose page holds nothing else.
        let isOwn: Bool
    }

    /// A slide as far as it is read: its page's words, and the pictures that hold the rest.
    struct Page: Sendable {
        let version: String
        let words: String
        let pictures: [Picture]
    }

    struct Picture: Hashable, Sendable {
        let file: URL
        /// Names what the file holds now.
        let key: String
    }

    /// A page with fewer letters than this is a picture, whatever made it.
    private static let fewLetters = 40
    /// The most pictures read of one slide.
    private static let mostPictures = 4
    /// Small print on a slide can still be read at this width.
    private static let pictureWidth = 2400

    private let file: URL?
    private var pages: [String: Page] = [:]
    private var kept: [String: String]?
    private var isChanged = false
    /// The pictures being read or waiting for it, by key: one that two windows ask for is read once.
    private var reading: [String: Task<String?, Never>] = [:]
    /// The newest of them. Each waits for the one before, so the app reads one picture at a time.
    private var lastReading: Task<String?, Never>?

    init(file: URL?) { self.file = file }

    /// The pages of `slides`, each read again only when it changed.
    func pages(of slides: [Wanted]) async -> [String: Page] {
        let new = slides.filter { pages[$0.ref]?.version != $0.version }
        if !new.isEmpty {
            let read = await Task.detached(priority: .utility) {
                new.compactMap { slide -> (String, Page)? in autoreleasepool { Self.page(of: slide).map { (slide.ref, $0) } } }
            }.value
            for (ref, page) in read { pages[ref] = page }
        }
        return slides.reduce(into: [:]) { $0[$1.ref] = pages[$1.ref] }
    }

    /// Nil while its page is not on this Mac.
    private static func page(of slide: Wanted) -> Page? {
        if !slide.isOwn, let data = try? Data(contentsOf: slide.folder.appendingPathComponent(ConceptStory.fileName)),
           let story = try? ConceptStory.decoded(data), let card = ConceptStoryMap(story)[slide.figureID]?.card {
            return Page(version: slide.version, words: card.words.joined(separator: "\n"), pictures: [])
        }
        guard let html = try? String(contentsOf: slide.folder.appendingPathComponent(slide.page), encoding: .utf8) else { return nil }
        let deckWords = DeckSlidePage.words(inHTML: html)
        let words = deckWords ?? SlideReviewDeck.words(ofElement: slide.figureID, inHTML: html)
        guard slide.isOwn, deckWords != nil || words.filter(\.isLetter).count < fewLetters else {
            return Page(version: slide.version, words: words, pictures: [])
        }
        return Page(version: slide.version, words: words, pictures: pictures(inHTML: html, folder: slide.folder))
    }

    /// The slide's own picture files that `html` shows.
    private static func pictures(inHTML html: String, folder: URL) -> [Picture] {
        guard let tags = try? NSRegularExpression(pattern: "<img\\b[^>]*>", options: .caseInsensitive) else { return [] }
        let text = html as NSString
        var found: [Picture] = []
        for tag in tags.matches(in: html, range: NSRange(location: 0, length: text.length)) {
            guard found.count < mostPictures else { break }
            guard let source = SiteRecallFigures.attribute("src", in: text.substring(with: tag.range)),
                  let path = SiteFilePath.normalize(source) else { continue }
            let file = folder.appendingPathComponent(path)
            guard let size = (try? FileManager.default.attributesOfItem(atPath: file.path))?[.size] as? NSNumber else { continue }
            let picture = Picture(file: file, key: "\(folder.deletingLastPathComponent().lastPathComponent)/\(path)|\(size.int64Value)")
            if !found.contains(picture) { found.append(picture) }
        }
        return found
    }

    /// What was read from a picture before; empty for one that says nothing.
    func text(of pictures: [Picture]) -> [Picture: String] {
        let known = remembered()
        return pictures.reduce(into: [:]) { $0[$1] = known[$1.key] }
    }

    /// Reads a picture and remembers it.
    func read(_ picture: Picture) async -> String {
        if let known = remembered()[picture.key] { return known }
        if let running = reading[picture.key] { return await running.value ?? "" }
        let before = lastReading
        let task = Task.detached(priority: .utility) { () -> String? in
            _ = await before?.value
            return autoreleasepool { Self.text(inPictureAt: picture.file) }
        }
        reading[picture.key] = task
        lastReading = task
        let text = await task.value
        reading[picture.key] = nil
        // One that could not be opened is tried again the next time the app runs.
        var all = remembered()
        kept = nil
        all[picture.key] = text ?? ""
        kept = all
        if text != nil { isChanged = true }
        return text ?? ""
    }

    private static func text(inPictureAt file: URL) -> String? {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: pictureWidth,
        ]
        guard let source = CGImageSourceCreateWithURL(file as CFURL, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        let request = PDFTextExtractor.textRecognitionRequest()
        // Vision leaves out what is lower than 1/32 of the picture; a slide's citations are.
        request.minimumTextHeight = 0.008
        do {
            try VNImageRequestHandler(cgImage: image, options: [:]).perform([request])
        } catch {
            slideTextLogger.error("A slide's picture could not be read: \(error.localizedDescription, privacy: .public)")
            return nil
        }
        return (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }.joined(separator: "\n")
    }

    private func remembered() -> [String: String] {
        if let kept { return kept }
        let read = file.flatMap { try? Data(contentsOf: $0) }.flatMap { try? JSONDecoder().decode([String: String].self, from: $0) } ?? [:]
        kept = read
        return read
    }

    func save() {
        guard isChanged, let file, let kept, let data = try? JSONEncoder().encode(kept) else { return }
        do {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: file, options: .atomic)
            isChanged = false
        } catch {
            slideTextLogger.error("The words of slides could not be kept: \(error.localizedDescription, privacy: .public)")
        }
    }
}

extension StudioViewModel {
    /// The list is given what was read after this many pictures.
    private static let picturesPerRound = 40

    /// Reads the slides on `map` that are new or changed, so the find field
    /// finds them by what they say. Goes on when the canvas is left, and starts
    /// over when its slides change; what was read stays read.
    func readSlideWordsSoon(for map: KnowledgeMapModel) {
        guard !ForeverLMRuntimeIdentity.isTestHost else { return }
        let before = map.slideWordsTask
        before?.cancel()
        map.slideWordsTask = Task(priority: .utility) { [weak self, weak map] in
            await before?.value
            // A burst of edits is read once.
            guard (try? await Task.sleep(for: .milliseconds(500))) != nil, let self, let map else { return }
            await self.readSlideWords(for: map, with: .shared)
        }
    }

    private func readSlideWords(for map: KnowledgeMapModel, with reader: SlideTextReader) async {
        let root = URL(fileURLWithPath: StorageService.libraryRootPath, isDirectory: true)
        let figures = map.layout.placements.keys.sorted().compactMap { map.figureCards[$0] }.filter { !$0.isWholePage }
        guard !figures.isEmpty else { return map.setSlideWords([:], unread: 0) }
        let wanted = figures.map { figure in
            SlideTextReader.Wanted(
                ref: figure.ref, version: figure.version,
                folder: LocalSiteSchemeHandler.siteDirectory(artifactID: figure.siteID, contentRoot: root),
                page: figure.page, figureID: figure.figureID, isOwn: figure.own == true
            )
        }
        var said: [String: String] = [:], sources: [String: String] = [:]
        for figure in figures where figure.own == true {
            said[figure.ref] = slideNotes.text(ofCard: figure.ref)
            // The corner names a slide's source in short; its whole name finds the slide too.
            sources[figure.ref] = slide(id: figure.artifactID)?.sourceIDs.compactMap { articlesById[$0]?.title }.joined(separator: "\n")
        }
        let pages = await reader.pages(of: wanted)
        guard !Task.isCancelled else { return }
        var texts = await reader.text(of: pages.values.flatMap(\.pictures))

        func show(unread: Int) async {
            let (read, notes, names) = (texts, said, sources)
            // Thousands of slides are put together off the main actor.
            let words = await Task.detached(priority: .utility) {
                pages.reduce(into: [String: KnowledgeMapSlideWords]()) { words, entry in
                    let (ref, page) = entry
                    let printed = page.pictures.compactMap { read[$0] }.filter { !$0.isEmpty }
                    // The page of a picture holds the start of its words, until the picture itself is read.
                    words[ref] = KnowledgeMapSlideWords(
                        printed: (printed.isEmpty ? [page.words] : printed).joined(separator: "\n") + "\n" + (names[ref] ?? ""),
                        notes: notes[ref] ?? ""
                    )
                }
            }.value
            guard !Task.isCancelled else { return }
            map.setSlideWords(words, unread: unread)
        }

        let unread = wanted.flatMap { pages[$0.ref]?.pictures ?? [] }.filter { texts[$0] == nil }
        await show(unread: unread.count)
        guard !unread.isEmpty else { return }
        slideTextLogger.notice("Reading \(unread.count) picture(s) of slides")
        for start in stride(from: 0, to: unread.count, by: Self.picturesPerRound) {
            for picture in unread[start..<min(start + Self.picturesPerRound, unread.count)] {
                guard !Task.isCancelled else { return await reader.save() }
                texts[picture] = await reader.read(picture)
            }
            await reader.save()
            guard !Task.isCancelled else { return }
            await show(unread: max(0, unread.count - start - Self.picturesPerRound))
        }
        slideTextLogger.notice("The canvas's slides are read")
    }
}

/// Has what the slides of the canvas shown say read for its find field: when it
/// opens, when a slide is put on it or changed, and when a slide's notes are.
struct KnowledgeMapSlideReading: ViewModifier {
    @Environment(StudioViewModel.self) private var vm

    let map: KnowledgeMapModel
    let isShown: Bool

    func body(content: Content) -> some View {
        content
            .task(id: ShownKeyed(isShown, "\(map.mapID)|\(map.contentRevision)|\(map.layout.placements.count)")) {
                if isShown { vm.readSlideWordsSoon(for: map) }
            }
            .onChange(of: vm.slideNotes) {
                if isShown { vm.readSlideWordsSoon(for: map) }
            }
    }
}
