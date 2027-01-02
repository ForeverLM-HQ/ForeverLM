#if os(macOS)
import AppKit
import ImageIO
import SwiftUI
import UniformTypeIdentifiers
import ZIPFoundation

// MARK: - What the canvas menu does with a canvas
//
// Export ▸, Copy as Markdown, Save Version…, Versions… and Publish…
// (docs/knowledge-map-design.md, "Versions, export and publishing"). A menu
// cannot hold a sheet, and the menu is drawn in places that have none to offer
// (a row's right-click, the chrome line's), so a name is asked and a sheet
// shown over the window in front, as `PageSpaceNamePrompt` asks for a space's.

extension StudioViewModel {
    /// **Export as Image…**: the open canvas drawn to a PNG at `scale` (2 is
    /// Retina) and saved where the learner chooses, Downloads first, named
    /// for the canvas.
    func exportCanvasImage(canvasID: String, scale: Double) {
        Task {
            do {
                let data = try await exportCanvasImageData(canvasID: canvasID, scale: scale)
                guard let url = await CanvasImageExport.chooseDestination(name: canvasDisplayName(canvasID)) else { return }
                try await PageExport.write(data, to: url)
                showToast("Exported \(url.lastPathComponent)")
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    /// **Export ▸ PowerPoint…** and **HTML Slides…**: the open canvas as a
    /// slide deck, a slide to a card (`KnowledgeMapSlides`), saved where the
    /// learner chooses. With `refs` (a card's right-click menu), those cards
    /// and the ones under them.
    func exportCanvasSlides(canvasID: String, refs: [String]? = nil, as format: CanvasSlideFormat = .powerPoint) {
        guard let model = knowledgeMapModel(showing: canvasID) else {
            errorMessage = CanvasExportError.notOpen(name: canvasDisplayName(canvasID)).localizedDescription
            return
        }
        Task {
            do {
                let canvasName = canvasDisplayName(canvasID)
                if model.content.nodes.isEmpty || model.content.partial == true { await refreshKnowledgeMapContent(for: model) }
                @MainActor func slides(_ pictures: [String: KnowledgeMapSlide.Picture] = [:]) -> [KnowledgeMapSlide] {
                    KnowledgeMapSlides.slides(
                        layout: model.layout,
                        nodes: model.nodesByRef,
                        cardSize: { ref in (model.layout.placements[ref]?.w ?? KnowledgeMap.cardWidth, model.cardHeight(of: ref)) },
                        chosen: refs.map(Set.init),
                        pictures: pictures,
                        notes: { self.slideNotes.text(ofCard: $0) }
                    )
                }
                let planned = slides()
                guard let first = planned.first else { throw CanvasExportError.nothingToDraw(name: canvasName) }
                // A part of a canvas is named for the slide it opens on.
                let name = refs == nil || first.title.isEmpty ? canvasName : first.title
                guard let url = await CanvasImageExport.chooseDestination(
                    fileName: KnowledgeMapSlides.fileName(for: name, fileExtension: format.fileExtension),
                    type: format.contentType,
                    message: Self.slideCount(planned)
                ) else { return }
                showToast("Making the slides…")
                let made = slides(await CanvasSlidePictures.pictures(in: model, of: Set(planned.map(\.ref))))
                let data = try await format.file(of: made, figures: made.map { model.figureCards[$0.ref] }, title: name, library: articles)
                try await PageExport.write(data, to: url)
                showToast("Exported \(url.lastPathComponent): \(Self.slideCount(made))")
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    /// **Export ▸** on a deck: its slides in their order, none hidden, saved
    /// where the learner chooses. With `slideID` (a slide's right-click menu),
    /// that slide and the ones under it.
    func exportLibraryDeck(_ deck: LibraryDeck, from slideID: String? = nil, as format: CanvasSlideFormat) {
        let chosen = slideID.map { Set(deck.block(of: $0).map(\.slideID)) }
        let slides = self.slides(ofDeck: deck).map { $0.slide }.filter { chosen?.contains($0.id.lowercased()) ?? true }
        let title = slideID == nil ? deck.name : slides.first.map(\.title).flatMap { $0.isEmpty ? nil : $0 } ?? deck.name
        exportSlides(count: slides.count, title: title, as: format) { progress in
            let drawn = await LibraryDeckPictures.drawn(slides, progress: progress)
            let made = zip(slides, drawn).map { slide, drawn in
                // Its picture is the slide, its own title in it.
                KnowledgeMapSlide(
                    ref: slide.ref, title: slide.title.isEmpty ? Slide.kindName : slide.title,
                    picture: drawn.picture.flatMap { CanvasSlidePictures.picture(from: $0) },
                    notes: self.slideNotes.text(of: slide.id), isWhole: drawn.picture != nil
                )
            }
            return (made, drawn.map { $0.figure })
        }
    }

    /// **Export ▸** on the slides of a talk, a recording or a PDF: `slides` of
    /// `deck`, each the picture it is. One whose picture is not on this Mac is
    /// left out.
    func exportDeckSlides(_ slides: [DeckSlide], of deck: SlideDeck, as format: CanvasSlideFormat) {
        let title = slides.count == 1 && deck.slides.count > 1 ? slides[0].title(inDeck: deck.title) : deck.title
        exportSlides(count: slides.count, title: title, as: format) { _ in
            let made = await Task.detached(priority: .userInitiated) {
                slides.compactMap { slide -> KnowledgeMapSlide? in
                    autoreleasepool { () -> KnowledgeMapSlide? in
                        DeckSlidePicture.file(of: slide).flatMap { CanvasSlidePictures.picture(from: $0.data) }.map {
                            KnowledgeMapSlide(ref: slide.key, title: slide.title(inDeck: deck.title), picture: $0, isWhole: true)
                        }
                    }
                }
            }.value
            return (made, made.map { _ in nil })
        }
    }

    /// Asks where `count` slides go, makes them and writes them there. `make`
    /// is told whom to tell how many are drawn.
    private func exportSlides(
        count: Int, title: String, as format: CanvasSlideFormat,
        make: @escaping @MainActor (_ progress: @escaping (Int) -> Void) async -> (slides: [KnowledgeMapSlide], figures: [KnowledgeMapFigureCard?])
    ) {
        guard count > 0 else {
            showToast("There are no slides to export")
            return
        }
        Task {
            guard let url = await CanvasImageExport.chooseDestination(
                fileName: KnowledgeMapSlides.fileName(for: title, fileExtension: format.fileExtension),
                type: format.contentType,
                message: count == 1 ? "1 slide" : "\(count) slides"
            ) else { return }
            showToast("Making the slides…")
            do {
                // A slide never looked at takes a second or two to draw.
                let made = await make { [weak self] done in
                    if done % 25 == 0, done < count { self?.showToast("Making the slides… \(done) of \(count)") }
                }
                guard !made.slides.isEmpty else {
                    showToast(count == 1 ? "This slide’s picture is not on this Mac" : "The pictures of these slides are not on this Mac")
                    return
                }
                try await PageExport.write(try await format.file(of: made.slides, figures: made.figures, title: title, library: articles), to: url)
                let missing = count - made.slides.count
                showToast("Exported \(url.lastPathComponent): \(Self.slideCount(made.slides))" + (missing > 0 ? ". \(missing) left out: not on this Mac" : ""))
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    /// "23 slides, 4 hidden".
    private static func slideCount(_ slides: [KnowledgeMapSlide]) -> String {
        let hidden = slides.filter(\.isHidden).count
        return "\(slides.count) slide\(slides.count == 1 ? "" : "s")" + (hidden > 0 ? ", \(hidden) hidden" : "")
    }

    /// **Copy as Markdown**: the open canvas, or `refs` of it, on the
    /// pasteboard as Markdown.
    func copyKnowledgeMapMarkdown(_ refs: [String]) {
        // The canvas of the window it was chosen in, taken before the task
        // starts: the menu's own scope is gone by then.
        task(in: activeWindowState) {
            let text = await self.canvasMarkdown(refs: refs)
            guard !text.isEmpty else {
                self.showToast(refs.isEmpty ? "Nothing on the canvas to copy" : "Nothing to copy")
                return
            }
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text, forType: .string)
            self.showToast("Copied as Markdown")
        }
    }

    /// **Save Version…**: asks for a name over the window in front, then
    /// keeps the canvas as it is now under it; `saved` runs once it is kept
    /// (the Versions list reloads).
    func promptSaveCanvasVersion(canvasID: String, saved: (() -> Void)? = nil) {
        CanvasVersionNamePrompt.ask(canvasName: canvasDisplayName(canvasID)) { [weak self] name in
            guard let self else { return }
            Task {
                do {
                    try await self.saveCanvasVersion(canvasID: canvasID, name: name)
                    saved?()
                } catch {
                    self.errorMessage = error.localizedDescription
                }
            }
        }
    }

    /// **Versions…**: the list of the canvas's versions, as a sheet.
    func showCanvasVersions(canvasID: String) {
        CanvasSheetPresenter.present(self, size: NSSize(width: 520, height: 460)) { close in
            CanvasVersionsSheet(canvasID: canvasID, onClose: close)
        }
    }
}

/// The files a deck of slides is exported as.
enum CanvasSlideFormat: CaseIterable {
    /// Each slide a picture, or words that can be edited.
    case powerPoint
    /// One file that opens in any browser, its slides live.
    case html

    var menuTitle: String {
        switch self {
        case .powerPoint: "PowerPoint…"
        case .html: "HTML Slides…"
        }
    }

    var symbolName: String {
        switch self {
        case .powerPoint: "play.rectangle"
        case .html: "globe"
        }
    }

    var fileExtension: String {
        switch self {
        case .powerPoint: "pptx"
        case .html: "html"
        }
    }

    var contentType: UTType {
        switch self {
        case .powerPoint: UTType(filenameExtension: "pptx") ?? .presentation
        case .html: .html
        }
    }

    /// `slides` as this kind of file, made off the main actor. `figures` are
    /// their pages, for the HTML deck and for where PowerPoint's links go; nil
    /// where a slide's picture is all it is. Links to sources of the `library`
    /// become web addresses: who gets the file has no ForeverLM.
    @MainActor
    func file(of slides: [KnowledgeMapSlide], figures: [KnowledgeMapFigureCard?], title: String, library: [StudioArticle]) async throws -> Data {
        let web = await Task.detached(priority: .userInitiated) { SlideWebLinks(library) }.value
        let sourced = slides.map { web.sourced($0) }
        switch self {
        case .powerPoint:
            let found = await CanvasSlideLinks.links(on: zip(slides, figures).map { slide, figure in slide.isWhole ? figure : nil })
            return try await Task.detached(priority: .userInitiated) {
                let linked = zip(sourced, found).map { slide, links in
                    var slide = slide
                    slide.links = links.compactMap { web.outside($0) }
                    return slide
                }
                return try CanvasSlidePictures.archive(KnowledgeMapSlides.package(linked, title: title))
            }.value
        case .html:
            guard let page = Bundle.main.url(forResource: "slide-deck", withExtension: "html", subdirectory: "KnowledgeMapResources") else {
                throw CocoaError(.fileNoSuchFile)
            }
            let root = URL(fileURLWithPath: StorageService.libraryRootPath, isDirectory: true)
            let folders = Dictionary(figures.compactMap { $0?.siteID }.map {
                ($0, LocalSiteSchemeHandler.siteDirectory(artifactID: $0, contentRoot: root))
            }, uniquingKeysWith: { first, _ in first })
            return try await Task.detached(priority: .userInitiated) {
                let pages = CanvasSlidePages.pages(of: figures, in: folders, web: web)
                let deck = zip(sourced, pages).map { slide, page in
                    var slide = slide
                    slide.page = page
                    slide.thumbnail = slide.picture.flatMap { CanvasSlidePictures.thumbnail($0.data) }
                    return slide
                }
                return try KnowledgeMapSlides.htmlDeck(
                    deck, title: title, template: try String(contentsOf: page, encoding: .utf8), focus: LocalSiteServing.figureFocusScript
                )
            }.value
        }
    }
}

/// **Export ▸** in the menu of a deck, of a slide in it, and of a talk's or a
/// PDF's slides: the two files a canvas is exported as.
struct SlideExportMenu: View {
    let export: (CanvasSlideFormat) -> Void

    var body: some View {
        Menu("Export", systemImage: "square.and.arrow.up") {
            ForEach(CanvasSlideFormat.allCases, id: \.self) { format in
                Button(format.menuTitle, systemImage: format.symbolName) { export(format) }
                    .accessibilityIdentifier("slides.export.\(format.fileExtension)")
            }
        }
    }
}

/// The save panel for Export as Image.
@MainActor
enum CanvasImageExport {
    /// Asks where the picture goes, Downloads first; nil when the learner
    /// cancels.
    static func chooseDestination(name: String) async -> URL? {
        await chooseDestination(fileName: CanvasExport.fileName(for: name), type: .png)
    }

    static func chooseDestination(fileName: String, type: UTType, message: String? = nil) async -> URL? {
        let panel = NSSavePanel()
        if let message { panel.message = message }
        panel.allowedContentTypes = [type]
        panel.canCreateDirectories = true
        panel.directoryURL = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
        panel.nameFieldStringValue = fileName
        return await withCheckedContinuation { continuation in
            panel.begin { response in
                continuation.resume(returning: response == .OK ? panel.url : nil)
            }
        }
    }
}

/// The pictures a deck's slides hold, and the deck as one file.
enum CanvasSlidePictures {
    /// Each placed card's own picture, as the canvas draws it: a picture of the
    /// Images library, a site's figure, a clip, a page of a PDF, and a paper
    /// shown as its page. Only of the cards in `wanted`: a slide not
    /// photographed yet takes a second or two.
    @MainActor
    static func pictures(in model: KnowledgeMapModel, of wanted: Set<String>) async -> [String: KnowledgeMapSlide.Picture] {
        var out: [String: KnowledgeMapSlide.Picture] = [:]
        let refs = model.layout.placements.keys.filter(wanted.contains).sorted()
        let figures = refs.compactMap { model.figureCards[$0] }
        let photographed = figures.isEmpty ? [:] : await KnowledgeMapFigurePictures.shared.pictures(for: figures)
        for ref in refs {
            guard let item = KnowledgeMap.ItemRef(ref) else { continue }
            var dataURL: String?
            switch item.kind {
            case .picture:
                if let origin = model.artworkOrigins[ref], let image = await SourceArtwork.thumbnail(for: origin, maxPixelSize: 2400) {
                    dataURL = SourceArtwork.jpegDataURL(from: image, quality: 0.9)
                }
            case .figure, .slide:
                dataURL = photographed[ref].flatMap { SourceArtwork.jpegDataURL(from: $0, quality: 0.9) }
            case .clip:
                if let clip = model.clips[item.id], !ReaderClip.isPassage(clip) { dataURL = await model.clipPicture?(clip) }
            case .page:
                if let parts = item.pageParts { dataURL = await model.pagePicture?(parts.sourceID, parts.page) }
            case .source:
                if let page = model.layout.placements[ref]?.page, let count = model.nodesByRef[ref]?.pages, count > 0 {
                    dataURL = await model.pagePicture?(item.id, min(max(page, 1), count))
                }
            case .doc, .idea, .canvas, .chat:
                break
            }
            if let dataURL, let made = slidePicture(from: dataURL) { out[ref] = made }
        }
        return out
    }

    /// A `data:` address as a slide's picture; what PowerPoint does not read
    /// is written again as PNG.
    private static func slidePicture(from dataURL: String) -> KnowledgeMapSlide.Picture? {
        guard let comma = dataURL.firstIndex(of: ","),
              let data = Data(base64Encoded: String(dataURL[dataURL.index(after: comma)...])),
              let bitmap = NSBitmapImageRep(data: data) else { return nil }
        let head = dataURL[..<comma]
        let width = Double(bitmap.pixelsWide), height = Double(bitmap.pixelsHigh)
        for format in ["png", "jpeg", "gif"] where head.contains("image/\(format)") {
            return .init(data: data, format: format, width: width, height: height)
        }
        return bitmap.representation(using: .png, properties: [:]).map { .init(data: $0, format: "png", width: width, height: height) }
    }

    /// A picture file as a slide's picture; one PowerPoint does not read is
    /// written again as JPEG. Nil for a file that is no picture.
    nonisolated static func picture(from data: Data) -> KnowledgeMapSlide.Picture? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil), CGImageSourceGetCount(source) > 0 else { return nil }
        let formats: [String: String] = [UTType.png.identifier: "png", UTType.jpeg.identifier: "jpeg", UTType.gif.identifier: "gif"]
        if let format = (CGImageSourceGetType(source) as String?).flatMap({ formats[$0] }),
           let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
           let width = properties[kCGImagePropertyPixelWidth] as? Double, let height = properties[kCGImagePropertyPixelHeight] as? Double {
            return .init(data: data, format: format, width: width, height: height)
        }
        guard let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
              let jpeg = NSBitmapImageRep(cgImage: image).representation(using: .jpeg, properties: [.compressionFactor: 0.9]) else { return nil }
        return .init(data: jpeg, format: "jpeg", width: Double(image.width), height: Double(image.height))
    }

    /// A slide's picture as small as the HTML deck's list draws it, on Retina.
    nonisolated static func thumbnail(_ picture: Data) -> Data? {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 560,
        ]
        guard let source = CGImageSourceCreateWithData(picture as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        return NSBitmapImageRep(cgImage: image).representation(using: .jpeg, properties: [.compressionFactor: 0.8])
    }

    nonisolated static func archive(_ parts: [(name: String, data: Data)]) throws -> Data {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).pptx")
        defer { try? FileManager.default.removeItem(at: url) }
        let archive = try Archive(url: url, accessMode: .create)
        for part in parts {
            let data = part.data
            try archive.addEntry(with: part.name, type: .file, uncompressedSize: Int64(data.count), compressionMethod: .deflate) { position, size in
                let start = Int(position)
                return data.subdata(in: start..<min(start + size, data.count))
            }
        }
        return try Data(contentsOf: url)
    }
}

/// The pages of a deck's slides, each with only the files it is drawn from.
enum CanvasSlidePages {
    /// The page of each of `figures`, nil for a card that has none or whose
    /// files are not on this Mac: its picture is the slide then. A site's files
    /// are read once, from its folder in `folders`. Call it off the main actor.
    nonisolated static func pages(of figures: [KnowledgeMapFigureCard?], in folders: [String: URL], web: SlideWebLinks = SlideWebLinks([])) -> [KnowledgeMapSlide.Page?] {
        var read: [String: [SiteFile]] = [:]
        var sites: [String: SlidePage.Site] = [:]
        return figures.map { figure in
            guard let figure, let folder = folders[figure.siteID] else { return nil }
            let id = figure.siteID
            if read[id] == nil {
                read[id] = SiteFilePath.paths(under: folder).compactMap { path in
                    (try? Data(contentsOf: folder.appendingPathComponent(path))).map { SiteFile(path: path, data: SlideSourcesDisplay.page(web.file($0, path: path), path: path)) }
                }
            }
            guard let files = read[id], files.contains(where: { $0.path == figure.page }) else { return nil }
            if figure.story == true {
                // Its page is drawn by a script the app serves beside its files.
                let script = SiteFile(path: ConceptStoryStage.scriptName, data: Data(ConceptStoryStage.script.utf8))
                return .init(files: files.filter { $0.path != script.path } + [script], entry: figure.page, figureID: figure.figureID)
            }
            if figure.own != true, !figure.isWholePage {
                // One slide of many on a site: without the others and their files.
                let site = sites[id] ?? SlidePage.Site(files: files)
                sites[id] = site
                if let taken = try? site.slide(figure.figureID, on: figure.page) {
                    return .init(files: taken.files, entry: SiteFilePath.entryFile, figureID: figure.figureID)
                }
            }
            return .init(files: files, entry: figure.page, figureID: figure.isWholePage ? nil : figure.figureID)
        }
    }
}

/// Where the links on slides stand, read from their pages as they are drawn.
enum CanvasSlideLinks {
    /// The links on each of `figures`, none for a slide without a page, a few
    /// pages at once.
    @MainActor
    static func links(on figures: [KnowledgeMapFigureCard?]) async -> [[KnowledgeMapSlide.Link]] {
        var out = [[KnowledgeMapSlide.Link]](repeating: [], count: figures.count)
        await withTaskGroup(of: (Int, [KnowledgeMapSlide.Link]).self) { group in
            let wanted: [(Int, KnowledgeMapFigureCard)] = figures.enumerated().compactMap { index, figure in figure.map { (index, $0) } }
            var next = 0
            func start() {
                guard next < wanted.count else { return }
                let (index, figure) = wanted[next]
                next += 1
                group.addTask { @MainActor in
                    guard let url = KnowledgeMapFigurePictures.address(of: [figure]) else { return (index, []) }
                    return (index, await ArtifactPagePhotographer.shared.links(url: url, elementID: figure.figureID))
                }
            }
            for _ in 0..<4 { start() }
            while let (index, links) = await group.next() {
                out[index] = links
                start()
            }
        }
        return out
    }
}

/// Save Version…'s one question, asked over the window in front: an alert with
/// one field, as New Space… asks a space's name. A name left empty is the
/// date.
@MainActor
enum CanvasVersionNamePrompt {
    static func ask(canvasName: String, then save: @escaping (String) -> Void) {
        let alert = NSAlert()
        alert.messageText = "Save Version"
        alert.informativeText = "Keeps ‘\(canvasName)’ as it is now on this Mac, to come back to from Versions…."
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 280, height: 24))
        field.placeholderString = "Name this version"
        alert.accessoryView = field
        alert.addButton(withTitle: "Save")
        alert.addButton(withTitle: "Cancel")
        alert.window.initialFirstResponder = field
        let finish: (NSApplication.ModalResponse) -> Void = { response in
            guard response == .alertFirstButtonReturn else { return }
            save(field.stringValue)
        }
        if let window = NSApp.keyWindow ?? NSApp.mainWindow {
            alert.beginSheetModal(for: window, completionHandler: finish)
        } else {
            AppModal.show(alert, then: finish)
        }
    }
}

/// Shows a SwiftUI view as a sheet over the window in front, closed by the
/// view's own `close`.
@MainActor
enum CanvasSheetPresenter {
    static func present<Content: View>(
        _ vm: StudioViewModel,
        size: NSSize,
        @ViewBuilder content: (@escaping () -> Void) -> Content
    ) {
        guard let parent = NSApp.keyWindow ?? NSApp.mainWindow else { return }
        let box = SheetBox()
        let close: () -> Void = { [box, weak parent] in
            guard let window = box.window else { return }
            parent?.endSheet(window)
            box.window = nil
        }
        let hosting = NSHostingController(rootView: content(close).environment(vm).frame(width: size.width, height: size.height))
        let window = NSWindow(contentViewController: hosting)
        window.styleMask = [.titled]
        box.window = window
        parent.beginSheet(window)
    }

    /// Holds the sheet's window until it is closed, so the close closure and
    /// the window do not keep each other alive.
    private final class SheetBox {
        var window: NSWindow?
    }
}
#endif
