#if os(macOS)
import AppKit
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

    /// **Export as PowerPoint…**: the open canvas as a slide deck, a slide to
    /// a card (`KnowledgeMapSlides`), saved where the learner chooses.
    func exportCanvasSlides(canvasID: String) {
        guard let model = knowledgeMapModel(showing: canvasID) else {
            errorMessage = CanvasExportError.notOpen(name: canvasDisplayName(canvasID)).localizedDescription
            return
        }
        Task {
            do {
                let name = canvasDisplayName(canvasID)
                if model.content.nodes.isEmpty || model.content.partial == true { await refreshKnowledgeMapContent(for: model) }
                guard model.layout.placements.keys.contains(where: { model.nodesByRef[$0] != nil }) else {
                    throw CanvasExportError.nothingToDraw(name: name)
                }
                guard let url = await CanvasImageExport.chooseDestination(
                    fileName: KnowledgeMapSlides.fileName(for: name),
                    type: UTType(filenameExtension: "pptx") ?? .presentation
                ) else { return }
                showToast("Making the slides…")
                let slides = KnowledgeMapSlides.slides(
                    layout: model.layout,
                    nodes: model.nodesByRef,
                    cardSize: { ref in (model.layout.placements[ref]?.w ?? KnowledgeMap.cardWidth, model.cardHeight(of: ref)) },
                    pictures: await CanvasSlidePictures.pictures(in: model)
                )
                let data = try await Task.detached(priority: .userInitiated) {
                    try CanvasSlidePictures.archive(KnowledgeMapSlides.package(slides, title: name))
                }.value
                try await PageExport.write(data, to: url)
                let hidden = slides.filter(\.isHidden).count
                showToast("Exported \(url.lastPathComponent): \(slides.count) slide\(slides.count == 1 ? "" : "s")" + (hidden > 0 ? ", \(hidden) hidden" : ""))
            } catch {
                errorMessage = error.localizedDescription
            }
        }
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

/// The save panel for Export as Image.
@MainActor
enum CanvasImageExport {
    /// Asks where the picture goes, Downloads first; nil when the learner
    /// cancels.
    static func chooseDestination(name: String) async -> URL? {
        await chooseDestination(fileName: CanvasExport.fileName(for: name), type: .png)
    }

    static func chooseDestination(fileName: String, type: UTType) async -> URL? {
        let panel = NSSavePanel()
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
    /// shown as its page.
    @MainActor
    static func pictures(in model: KnowledgeMapModel) async -> [String: KnowledgeMapSlide.Picture] {
        var out: [String: KnowledgeMapSlide.Picture] = [:]
        let refs = model.layout.placements.keys.sorted()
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
