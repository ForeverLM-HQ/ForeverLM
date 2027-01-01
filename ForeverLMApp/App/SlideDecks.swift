import AppKit
import ImageIO
import JavaScriptCore
import PDFKit

// MARK: - The slide decks in the library
//
// "where can i find the existing slide decks extracted from e.g. youtube videos
// or ingested as such", "add slides from existing slide decks also on the
// canvas" (product owner, 2026-12-29). A deck here is a
// source that has slides, a talk or recording whose slides were taken from the
// picture, or a PDF whose pages are slides. The Space's Slides and the
// canvas's Slides search both read them here. A deck's slide put on a canvas
// becomes a slide of the library (`Slide`) that leads back to its moment or page.
// The learner's own decks, such as a book's, are `LibraryDecks`; the Space's
// Slides lists both.

/// One slide of a deck, still only in its source.
struct DeckSlide: Identifiable, Equatable, Sendable {
    enum Place: Equatable, Sendable {
        /// A picture taken from a video or recording.
        case frame(YouTubeSlideFrameContext)
        /// A page of a PDF, counted from 1.
        case page(Int, path: String)
        /// A paper's figure, by its printed label, cut from its page.
        case figure(String, page: Int, crop: PaperFigureRect, path: String)
    }

    let sourceID: String
    /// Where it stands in its deck, counted from 1.
    let number: Int
    let place: Place
    /// What is written on it.
    let text: String
    let foldedText: String

    init(sourceID: String, number: Int, place: Place, text: String) {
        self.sourceID = sourceID
        self.number = number
        self.place = place
        self.text = text
        foldedText = KnowledgeMapSlideSearch.folded(text)
    }

    /// Names the slide for good, whatever its number becomes: a slide put on a
    /// canvas carries it, so choosing it again finds the same one.
    var key: String {
        switch place {
        case .frame(let frame): return Self.key(of: frame, in: sourceID)
        case .page(let page, _): return "\(sourceID)#page=\(page)"
        case .figure(let label, _, _, _): return "\(sourceID)#figure=\(label.lowercased())"
        }
    }

    /// The same for a talk's frame.
    static func key(of frame: YouTubeSlideFrameContext, in sourceID: String) -> String {
        frame.timeSeconds.map { "\(sourceID)#t=\(Int($0))" } ?? "\(sourceID)#slide=\(frame.index)"
    }

    var id: String { key }

    /// When it came up in the video.
    var seconds: Double? {
        if case .frame(let frame) = place { frame.timeSeconds } else { nil }
    }

    /// Its first line that reads as words, else its deck's title and its number;
    /// a figure's is the sentence its caption opens with.
    func title(inDeck deck: String) -> String {
        if case .figure(let label, _, _, _) = place {
            return PaperFigureCaptionTitle.title(from: text) ?? "\(label), \(deck)"
        }
        let line = text.split(whereSeparator: \.isNewline).lazy
            .map { $0.split(whereSeparator: \.isWhitespace).joined(separator: " ") }
            .first { line in
                let letters = line.filter(\.isLetter).count
                return line.count <= 90 && letters >= 6 && letters * 10 >= line.filter { !$0.isWhitespace }.count * 7
            }
        return line ?? "\(deck), slide \(number)"
    }
}

/// A source of the library with its slides.
struct SlideDeck: Identifiable, Equatable, Sendable {
    enum Kind: Equatable, Sendable { case video, recording, document }

    let sourceID: String
    let title: String
    let kind: Kind
    let added: Date
    let slides: [DeckSlide]
    /// Where a PDF that is no source of the library is on the web.
    var address: String?

    var id: String { sourceID }
    var count: String { slides.count == 1 ? "1 slide" : "\(slides.count) slides" }
}

enum SlideDeckSearch {
    /// The most slides listed at once.
    static let shown = 120

    /// The decks whose title holds every word of `query`, and the slides that do
    /// in what is written on them. Nothing typed lists every deck and no slide.
    static func matches(_ query: String, in decks: [SlideDeck]) -> (decks: [SlideDeck], slides: [DeckSlide]) {
        let words = KnowledgeMapSlideSearch.folded(query).split(whereSeparator: \.isWhitespace).map(String.init)
        guard !words.isEmpty else { return (decks, []) }
        return (
            decks.filter { deck in
                let title = KnowledgeMapSlideSearch.folded(deck.title)
                return words.allSatisfy { title.contains($0) }
            },
            decks.flatMap(\.slides).filter { slide in words.allSatisfy { slide.foldedText.contains($0) } }
        )
    }
}

// MARK: - A PDF of slides

enum SlidePDF {
    /// What stands for a source where a deck is read from a file that is none.
    static let filePrefix = "file:"

    /// A PDF on this Mac as a deck, whatever its shape: the learner said it is
    /// one. Nil when it can't be opened.
    static func deck(at url: URL, sourceID: String?, title: String, address: String?) -> SlideDeck? {
        guard let document = CGPDFDocument(url as CFURL), !document.isEncrypted || document.isUnlocked, document.numberOfPages > 0 else { return nil }
        let id = sourceID ?? filePrefix + url.lastPathComponent
        let slides = (1...document.numberOfPages).map { DeckSlide(sourceID: id, number: $0, place: .page($0, path: url.path), text: "") }
        return SlideDeck(sourceID: id, title: title, kind: .document, added: Date(), slides: slides, address: address)
    }

    /// How many pages a PDF of slides has; nil for any other PDF. Slides are
    /// pages wider than tall, all of one shape: a paper or book stands upright,
    /// and a poster is a single page.
    static func pageCount(atPath path: String) -> Int? {
        guard let document = CGPDFDocument(URL(fileURLWithPath: path) as CFURL), !document.isEncrypted || document.isUnlocked else { return nil }
        let count = document.numberOfPages
        guard count >= 3 else { return nil }
        let shapes = [1, count / 2, count].compactMap { document.page(at: $0) }.map { page -> CGFloat in
            let box = page.getBoxRect(.cropBox)
            let turned = abs(page.rotationAngle) % 180 == 90
            let width = turned ? box.height : box.width, height = turned ? box.width : box.height
            return height > 0 ? width / height : 0
        }
        return isDeck(pageCount: count, shapes: shapes) ? count : nil
    }

    static func isDeck(pageCount: Int, shapes: [CGFloat]) -> Bool {
        guard (3...400).contains(pageCount), let first = shapes.first else { return false }
        return shapes.allSatisfy { (1.25...2.1).contains($0) && abs($0 - first) < 0.08 }
    }

    /// The decks found at these paths, by path. What a file turned out to be is
    /// kept in `cache`, so a library of papers is opened once. A file that is
    /// still in iCloud is left alone: looking at it would download it.
    static func pageCounts(atPaths paths: [String], cache: URL?) -> [String: Int] {
        struct Seen: Codable, Equatable { var modified: Double; var pages: Int }
        let kept = cache.flatMap { try? Data(contentsOf: $0) }.flatMap { try? JSONDecoder().decode([String: Seen].self, from: $0) } ?? [:]
        var seen: [String: Seen] = [:]
        for path in paths {
            guard !Task.isCancelled else { return [:] }
            autoreleasepool {
                let values = try? URL(fileURLWithPath: path).resourceValues(
                    forKeys: [.contentModificationDateKey, .isUbiquitousItemKey, .ubiquitousItemDownloadingStatusKey]
                )
                let modified = values?.contentModificationDate?.timeIntervalSince1970 ?? 0
                if let known = kept[path], known.modified == modified {
                    seen[path] = known
                } else if values?.isUbiquitousItem != true || values?.ubiquitousItemDownloadingStatus != .notDownloaded {
                    seen[path] = Seen(modified: modified, pages: pageCount(atPath: path) ?? 0)
                }
            }
        }
        if let cache, seen != kept, let data = try? JSONEncoder().encode(seen) {
            try? FileManager.default.createDirectory(at: cache.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? data.write(to: cache, options: .atomic)
        }
        return seen.compactMapValues { $0.pages > 0 ? $0.pages : nil }
    }

    /// What is written on every page, in order.
    static func texts(atPath path: String) -> [String] {
        guard let document = PDFDocument(url: URL(fileURLWithPath: path)) else { return [] }
        return (0..<document.pageCount).map { index in autoreleasepool { document.page(at: index)?.string ?? "" } }
    }
}

// MARK: - A paper's figures

/// A paper's figures as a deck, one a slide in the paper's order, each cut from
/// its page of the PDF. It costs nothing: the captions say where the figures
/// are, and no model looks at them. (Product owner, 2026-12-30, of a chat asked
/// to "throw in the figures" of a paper, which opened all ten one by one, found
/// no way to put them on slides and saved none.)
enum PaperFigureSlides {
    /// The figures `labels` name in that order, or all of them; `unknown` are the
    /// labels the paper prints no figure under, `uncut` the figures whose place
    /// on the page could not be found. Reads the PDF: call it off the main actor.
    static func deck(
        sourceID: String, title: String, path: String, figures: [PaperFigureRecord], labels: [String]?
    ) -> (deck: SlideDeck, unknown: [String], uncut: [String]) {
        let (chosen, unknown) = Self.chosen(labels, from: figures)
        var slides: [DeckSlide] = []
        var uncut: [String] = []
        for figure in chosen {
            autoreleasepool {
                guard let crop = MCPDataStore.structuralCrop(for: figure, in: figures, pdfPath: path).figure, crop.isValid else {
                    uncut.append(figure.figureLabel)
                    return
                }
                slides.append(DeckSlide(
                    sourceID: sourceID, number: slides.count + 1,
                    place: .figure(figure.figureLabel, page: figure.pageNumber, crop: crop, path: path),
                    text: caption(of: figure, in: figures)
                ))
            }
        }
        return (SlideDeck(sourceID: sourceID, title: title, kind: .document, added: Date(), slides: slides), unknown, uncut)
    }

    /// Each figure once: a caption that runs on to the next page repeats its
    /// label, and the figure is on the first of them.
    static func chosen(_ labels: [String]?, from figures: [PaperFigureRecord]) -> (figures: [PaperFigureRecord], unknown: [String]) {
        var seen: Set<String> = []
        guard let labels else { return (figures.filter { seen.insert($0.figureLabel.lowercased()).inserted }, []) }
        var chosen: [PaperFigureRecord] = []
        var unknown: [String] = []
        for label in labels {
            guard let name = SourceLinkFigureAnchor.label(from: label), let figure = PaperFigureIndexer.figure(labelled: name, in: figures) else {
                unknown.append(label)
                continue
            }
            if seen.insert(figure.figureLabel.lowercased()).inserted { chosen.append(figure) }
        }
        return (chosen, unknown)
    }

    /// Its caption, from the page after where its own only says so.
    private static func caption(of figure: PaperFigureRecord, in figures: [PaperFigureRecord]) -> String {
        guard PaperFigureCaptionTitle.isContinuedCaption(figure.caption) else { return figure.caption }
        return figures.first {
            $0.figureLabel.lowercased() == figure.figureLabel.lowercased() && !PaperFigureCaptionTitle.isContinuedCaption($0.caption)
        }?.caption ?? figure.caption
    }
}

// MARK: - A slide's picture

enum DeckSlidePicture {
    /// The slide drawn at most `maxPixel` wide or tall; nil when its file is not
    /// on this Mac. Reads the disk: call it off the main actor.
    static func image(of slide: DeckSlide, maxPixel: CGFloat) -> NSImage? {
        switch slide.place {
        case .frame(let frame):
            return SlideMarginThumb.loadThumbnail(path: frame.imagePath, maxPixel: maxPixel)
        case .page(let number, let path):
            guard let page = PDFDocument(url: URL(fileURLWithPath: path))?.page(at: number - 1) else { return nil }
            return page.thumbnail(of: CGSize(width: maxPixel, height: maxPixel), for: .cropBox)
        case .figure:
            return file(of: slide).flatMap { NSImage(data: $0.data) }
        }
    }

    /// The picture a slide on a canvas is drawn from: a video's frame as it was
    /// taken, a page drawn large.
    static func file(of slide: DeckSlide) -> SiteFile? {
        switch slide.place {
        case .frame(let frame):
            guard let path = StorageService.locateSourceFile(frame.imagePath),
                  let data = FileManager.default.contents(atPath: path) else { return nil }
            let suffix = (path as NSString).pathExtension.lowercased()
            return SiteFile(path: "slide." + (suffix.isEmpty ? "jpg" : suffix), data: data)
        case .page:
            // Sharp on a large display; a whole deck stays a fraction of its PDF.
            guard let image = image(of: slide, maxPixel: 2_000),
                  let bitmap = image.cgImage(forProposedRect: nil, context: nil, hints: nil),
                  let data = NSBitmapImageRep(cgImage: bitmap).representation(using: .jpeg, properties: [.compressionFactor: 0.82]) else { return nil }
            return SiteFile(path: "slide.jpg", data: data)
        case .figure(_, let page, let crop, let path):
            let reference = SourceImageReference(sourceID: slide.sourceID, location: .page(page), crop: crop)
            return SourceImageCatalog.render(reference, filePath: path, forSlide: true).map { SiteFile(path: "slide.jpg", data: $0.data) }
        }
    }
}

// MARK: - A deck's slide as a slide of the library

enum DeckSlidePage {
    static let marker = "data-deck-slide"

    /// The page of a slide taken from a deck: the picture, whole, and the one
    /// Sources icon in its corner, which leads back to where it is from.
    static func html(for slide: DeckSlide, title: String, deck: SlideDeck, picture: String) -> String {
        let source = slide.sourceID.addingPercentEncoding(withAllowedCharacters: .alphanumerics.union(CharacterSet(charactersIn: "-_."))) ?? slide.sourceID
        let place: (link: String, words: String)
        switch slide.place {
        case .frame(let frame):
            let seconds = frame.timeSeconds
            place = (seconds.map { "?t=\(Int($0))" } ?? "", seconds.map { "Play from \(YouTubeTranscriptTime.display($0))" } ?? "Open the source")
        case .page(let page, _):
            place = ("?page=\(page)", "Open page \(page)")
        case .figure(let label, _, _, _):
            let name = label.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? label
            place = ("?figure=\(name)", "Open \(escaped(label))")
        }
        // A file that is no source of the library leads to its page on the web.
        let link: String
        if let address = deck.address {
            let page = if case .page(let page, _) = slide.place { "#page=\(page)" } else { "" }
            link = "<a href=\"\(escaped(address + page))\">\(place.words)</a>"
        } else if slide.sourceID.hasPrefix(SlidePDF.filePrefix) {
            link = ""
        } else {
            link = "<a href=\"foreverlm://source/\(source)\(place.link)\">\(place.words)</a>"
        }
        return page(
            title: escaped(title), key: escaped(slide.key), picture: picture,
            words: escaped(slide.text.isEmpty ? title : String(slide.text.prefix(600))), deck: escaped(deck.title), link: link
        )
    }

    /// The page around these parts, each as it is written in it.
    private static func page(title: String, key: String, picture: String, words: String, deck: String, link: String) -> String {
        """
        <!DOCTYPE html>
        <html lang="en">
        <head>
        <meta charset="utf-8">
        <meta name="viewport" content="width=device-width, initial-scale=1">
        <title>\(title)</title>
        <style>
        body{margin:0;background:#fff;font-family:-apple-system,BlinkMacSystemFont,"Helvetica Neue",sans-serif}
        #slide{position:relative;box-sizing:border-box;width:100%;aspect-ratio:16/9;margin:0;overflow:hidden;background:#fff;container-type:inline-size}
        #slide>img{display:block;width:100%;height:100%;object-fit:contain}
        #sources{position:absolute;right:1cqw;bottom:1cqw;width:2.8cqw;height:2.8cqw;padding:.6cqw;box-sizing:border-box;border:0;border-radius:50%;background:rgba(255,255,255,.82);color:#333;cursor:pointer}
        #sources svg{display:block;width:100%;height:100%}
        #from{position:absolute;right:1cqw;bottom:4.6cqw;box-sizing:border-box;width:32cqw;padding:1.4cqw 1.6cqw;border-radius:1cqw;background:#fff;color:#1d1d1f;box-shadow:0 .4cqw 2.4cqw rgba(0,0,0,.28);font-size:1.5cqw;line-height:1.35}
        #from[hidden]{display:none}
        #from p{margin:0 0 .5cqw;font-weight:600}
        #from a{color:#0066cc;text-decoration:none}
        </style>
        </head>
        <body>
        <section id="slide" data-canvas="\(title)" \(marker)="\(key)">
        <img src="\(picture)" alt="\(words)">
        <button id="sources" type="button" aria-label="Sources" aria-haspopup="dialog" aria-expanded="false" aria-controls="from"><svg viewBox="0 0 16 16" fill="none" stroke="currentColor" stroke-width="1.6" stroke-linecap="round" aria-hidden="true"><path d="M6.6 9.4a2.8 2.8 0 0 0 4 0l2.3-2.3a2.8 2.8 0 0 0-4-4l-.9.9M9.4 6.6a2.8 2.8 0 0 0-4 0L3.1 8.9a2.8 2.8 0 0 0 4 4l.9-.9"/></svg></button>
        <div id="from" role="dialog" aria-label="Sources" hidden><p>\(deck)</p>\(link)</div>
        </section>
        <script>
        (function () {
          var button = document.getElementById('sources'), from = document.getElementById('from');
          function show(open) { from.hidden = !open; button.setAttribute('aria-expanded', open); }
          button.addEventListener('click', function () { show(from.hidden); });
          document.addEventListener('click', function (event) { if (!from.contains(event.target) && !button.contains(event.target)) show(false); });
          document.addEventListener('keydown', function (event) { if (event.key === 'Escape' && !from.hidden) { show(false); button.focus(); } });
        })();
        </script>
        </body>
        </html>
        """
    }

    /// The picture's path on such a page, when the page is still exactly as it
    /// was made; nil for one written on since, and for any other.
    /// The links to the papers it prints (`SlidePaperBlock`) are no change to it.
    static func picture(inHTML page: String) -> String? {
        let html = SlidePaperBlock.removed(from: page)
        func part(_ start: String, _ end: String) -> String? {
            guard let from = html.range(of: start),
                  let to = html.range(of: end, range: from.upperBound..<html.endIndex) else { return nil }
            return String(html[from.upperBound..<to.lowerBound])
        }
        guard html.contains(marker),
              let title = part("<title>", "</title>"),
              let key = part("\(marker)=\"", "\">"),
              let picture = part("<img src=\"", "\" alt=\""),
              let words = part("\" alt=\"", "\">"),
              let deck = part(" hidden><p>", "</p>"),
              let link = part("<p>\(deck)</p>", "</div>"),
              Self.page(title: title, key: key, picture: picture, words: words, deck: deck, link: link) == html else { return nil }
        return picture
    }

    /// The size its slide is photographed at, in points.
    static let drawnSize = CGSize(width: 1120, height: 630)

    /// The slide of such a page as a web view would draw it, at two pixels a
    /// point; nil for any other page. Reads the disk: call it off the main actor.
    static func drawing(inSite folder: URL) -> CGImage? {
        guard let html = try? String(contentsOf: folder.appendingPathComponent(SiteFilePath.entryFile), encoding: .utf8),
              let path = picture(inHTML: html).flatMap(SiteFilePath.normalize),
              let source = CGImageSourceCreateWithURL(folder.appendingPathComponent(path) as CFURL, nil) else { return nil }
        let width = drawnSize.width * 2, height = drawnSize.height * 2
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: width,
        ]
        guard let picture = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary),
              let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(
                  data: nil, width: Int(width), height: Int(height), bitsPerComponent: 8, bytesPerRow: 0,
                  space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
              ) else { return nil }
        context.setFillColor(red: 1, green: 1, blue: 1, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.interpolationQuality = .high
        let scale = min(width / CGFloat(picture.width), height / CGFloat(picture.height))
        let size = CGSize(width: CGFloat(picture.width) * scale, height: CGFloat(picture.height) * scale)
        context.draw(picture, in: CGRect(x: (width - size.width) / 2, y: (height - size.height) / 2, width: size.width, height: size.height))
        // The line under each paper, as the page draws it.
        context.setFillColor(red: 47 / 255, green: 142 / 255, blue: 244 / 255, alpha: 1)
        for box in SlidePaperBlock.boxes(in: html) {
            let line = width * 0.0016
            context.fill(CGRect(x: box.minX * width, y: height - box.maxY * height, width: box.width * width, height: line))
        }
        if let name = sourceName(inHTML: html) { drawSource(named: name, in: context, width: width) }
        return context.makeImage()
    }

    /// The source in the corner as the page shows it (`SlideSourcesDisplay`), so
    /// the slide looks the same once its page takes over from the picture.
    private static func drawSource(named name: String, in context: CGContext, width: CGFloat) {
        let unit = width / 100, size = 1.1 * unit
        let text = NSAttributedString(string: name, attributes: [
            .font: NSFont.systemFont(ofSize: size),
            .foregroundColor: NSColor(srgbRed: 107 / 255, green: 117 / 255, blue: 123 / 255, alpha: 1),
        ])
        let line = CTLineCreateWithAttributedString(text)
        var ascent: CGFloat = 0, descent: CGFloat = 0
        let wide = CGFloat(CTLineGetTypographicBounds(line, &ascent, &descent, nil))
        let box = CGRect(x: width - 1.4 * unit - wide - 0.8 * size, y: 0.5 * unit, width: wide + 0.8 * size, height: 1.6 * size)
        context.setFillColor(red: 1, green: 1, blue: 1, alpha: 0.8)
        context.addPath(CGPath(roundedRect: box, cornerWidth: 0.4 * size, cornerHeight: 0.4 * size, transform: nil))
        context.fillPath()
        context.textMatrix = .identity
        context.textPosition = CGPoint(x: box.minX + 0.4 * size, y: box.midY - (ascent - descent) / 2)
        CTLineDraw(line, context)
    }

    /// What the page calls its deck: the same script's answer.
    static func sourceName(inHTML html: String) -> String? {
        guard let from = html.range(of: " hidden><p>"),
              let to = html.range(of: "</p>", range: from.upperBound..<html.endIndex),
              let context = JSContext() else { return nil }
        context.evaluateScript(SlideSourcesDisplay.names)
        let name = context.objectForKeyedSubscript("cite")?.call(withArguments: [unescaped(String(html[from.upperBound..<to.lowerBound]))])?.toString()
        return name.flatMap { $0.isEmpty || $0 == "undefined" ? nil : $0 }
    }

    /// The deck's slide a page was made from; nil for any other slide.
    static func key(inHTML html: String) -> String? {
        guard html.contains(marker),
              let tag = html.range(of: "<section[^>]*\\b\(marker)=[^>]*>", options: .regularExpression) else { return nil }
        return SiteRecallFigures.attribute(marker, in: String(html[tag])).map(unescaped)
    }

    /// What is written on such a slide, which its page holds beside the picture; nil for any other page.
    static func words(inHTML html: String) -> String? {
        guard html.contains(marker), let picture = html.range(of: "<img [^>]*>", options: .regularExpression) else { return nil }
        return SiteRecallFigures.attribute("alt", in: String(html[picture])).map(unescaped)
    }

    private static func escaped(_ text: String) -> String {
        text.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;").replacingOccurrences(of: "\"", with: "&quot;")
    }

    private static func unescaped(_ text: String) -> String {
        text.replacingOccurrences(of: "&quot;", with: "\"").replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&lt;", with: "<").replacingOccurrences(of: "&amp;", with: "&")
    }
}

// MARK: - Reading the decks

/// The decks as they were last read, so a list of them opens at once and is
/// then brought up to date.
@Observable
@MainActor
final class SlideDeckShelf {
    static let shared = SlideDeckShelf()

    /// Nil until they have been read once.
    private(set) var decks: [SlideDeck]?
    @ObservationIgnored private var libraryID: String?
    @ObservationIgnored private var pageTexts: [String: [String]] = [:]

    func refresh(from vm: StudioViewModel) async {
        let library = vm.activeTeamID ?? ""
        if libraryID != library {
            decks = nil
            pageTexts = [:]
            libraryID = library
        }
        let read = await vm.readSlideDecks(pageTexts: pageTexts)
        guard !Task.isCancelled, libraryID == library, let read else { return }
        if decks != read { decks = read }
    }

    /// Reads what is written on the pages of the PDF decks, once a search asks:
    /// a video's slides were read when they were taken.
    func readPages() async {
        for deck in decks ?? [] where deck.kind == .document && pageTexts[deck.sourceID] == nil {
            guard case .page(_, let path)? = deck.slides.first?.place else { continue }
            let texts = await Task.detached(priority: .userInitiated) { SlidePDF.texts(atPath: path) }.value
            guard !Task.isCancelled else { return }
            pageTexts[deck.sourceID] = texts
            decks = decks?.map { $0.sourceID == deck.sourceID ? $0.reading(texts) : $0 }
        }
    }
}

extension SlideDeck {
    /// The deck of a PDF with its pages' words.
    func reading(_ texts: [String]) -> SlideDeck {
        SlideDeck(sourceID: sourceID, title: title, kind: kind, added: added, slides: slides.map { slide in
            guard texts.indices.contains(slide.number - 1) else { return slide }
            return DeckSlide(sourceID: slide.sourceID, number: slide.number, place: slide.place, text: texts[slide.number - 1])
        })
    }
}

extension StudioViewModel {
    /// Every deck in the library, newest added first; nil when it could not be read.
    func readSlideDecks(pageTexts: [String: [String]] = [:]) async -> [SlideDeck]? {
        let listed = articles.filter { $0.status == .active && !isSourceHidden($0) }
        let talks = listed.filter { YouTubeTranscriptService.isYouTubeURL($0.url) || $0.sourceType == .meeting || $0.sourceType == .video }
        var sections: [String: String] = [:]
        do {
            // A few at a time, so nothing else waits long for the library.
            for start in stride(from: 0, to: talks.count, by: 50) {
                let ids = talks[start..<min(start + 50, talks.count)].map(\.id)
                sections.merge(try await storage.slideSections(ofSources: ids)) { first, _ in first }
                guard !Task.isCancelled else { return nil }
            }
        } catch {
            logger.error("Reading the slide decks failed: \(error.localizedDescription, privacy: .public)")
            return nil
        }
        let documents = listed.filter { $0.isPDF && $0.sourceType != .book }
        let titles = Dictionary(listed.map { ($0.id, displayTitle(for: $0)) }, uniquingKeysWith: { first, _ in first })
        let cache = ForeverLMRuntimeIdentity.isTestHost ? nil : ForeverLMRuntimeIdentity.applicationSupportRootURL
            .appendingPathComponent("Caches", isDirectory: true)
            .appendingPathComponent("SlideDecks", isDirectory: true)
            .appendingPathComponent("pages.json")
        let found = sections
        return await Task.detached(priority: .userInitiated) {
            var decks: [SlideDeck] = talks.compactMap { talk in
                guard let section = found[talk.id] else { return nil }
                let frames = YouTubeSlideContentParser.parse(section).displaySlides
                guard !frames.isEmpty else { return nil }
                return SlideDeck(
                    sourceID: talk.id, title: titles[talk.id] ?? talk.title,
                    kind: talk.sourceType == .meeting ? .recording : .video, added: talk.dateAdded,
                    slides: frames.enumerated().map { index, frame in
                        DeckSlide(sourceID: talk.id, number: index + 1, place: .frame(frame), text: frame.recognizedText)
                    }
                )
            }
            let paths: [(StudioArticle, String)] = documents.compactMap { document in document.resolvedPDFPath.map { (document, $0) } }
            let counts = SlidePDF.pageCounts(atPaths: paths.map { $0.1 }, cache: cache)
            for (document, path) in paths {
                guard let count = counts[path] else { continue }
                let texts = pageTexts[document.id] ?? []
                decks.append(SlideDeck(
                    sourceID: document.id, title: titles[document.id] ?? document.title, kind: .document, added: document.dateAdded,
                    slides: (1...count).map { page in
                        DeckSlide(
                            sourceID: document.id, number: page, place: .page(page, path: path),
                            text: texts.indices.contains(page - 1) ? texts[page - 1] : ""
                        )
                    }
                ))
            }
            return decks.sorted { $0.added != $1.added ? $0.added > $1.added : $0.sourceID < $1.sourceID }
        }.value
    }

    /// Opens a deck where it is read: a talk's or recording's slides over its
    /// player, a PDF in the Reader. At `slide` when one was chosen.
    func openSlideDeck(_ deck: SlideDeck, at slide: DeckSlide? = nil, in windowState: StudioWindowState) async {
        switch deck.kind {
        case .video, .recording:
            windowState.slideDeckToOpen = SlideDeckRequest(sourceID: canonicalSourceID(deck.sourceID), seconds: slide?.seconds)
            await selectArticle(deck.sourceID, in: windowState, revealingReader: true)
        case .document:
            if let slide, slide.number > 1 {
                await openLinkedSourceInReader(deck.sourceID, page: slide.number, beside: .library)
            } else {
                await selectArticle(deck.sourceID, in: windowState, revealingReader: true)
            }
        }
    }

    /// What a deck, or one slide of it, opens as where it is dropped: the same
    /// place `openSlideDeck` opens it in.
    func dragDestination(of deck: SlideDeck, at slide: DeckSlide? = nil) -> StudioWindowDestination {
        let request = SlideDeckRequest(sourceID: canonicalSourceID(deck.sourceID), seconds: slide?.seconds)
        guard deck.kind == .document else { return .sourceSlides(request, page: nil) }
        guard let slide, slide.number > 1 else { return .source(deck.sourceID) }
        return .sourceSlides(request, page: slide.number)
    }

    // MARK: On a canvas

    /// **Put on Canvas ▸ <canvas>**: opens that canvas in the window and sets
    /// the slides down on it.
    func putDeckSlides(_ slides: [DeckSlide], of deck: SlideDeck, onCanvas canvasID: String, in windowState: StudioWindowState?) async {
        guard listsCanvases, !isActiveLibraryReadOnly else { return }
        let window = windowState ?? activeWindowState
        openCanvas(canvasID, in: window)
        await putDeckSlides(slides.map { (slide: $0, deck: deck) }, on: knowledgeMap(in: window))
    }

    /// Sets slides of decks down on `map` in the middle of the view, in the
    /// order given, as one step of Undo. Each becomes a slide of the library,
    /// once: chosen again it is the same slide, and one already on this canvas
    /// stays where it is.
    func putDeckSlides(_ chosen: [(slide: DeckSlide, deck: SlideDeck)], on map: KnowledgeMapModel) async {
        guard !chosen.isEmpty else { return }
        guard !map.isReadOnly, !isActiveLibraryReadOnly, activeTeamID == nil else {
            showToast("This canvas can only be looked at")
            return
        }
        if chosen.count > 10 { showToast("Adding \(chosen.count) slides\u{2026}") }
        let refs: [String]
        do {
            refs = try await slidesOfLibrary(for: chosen)
            try await reloadSlides()
        } catch {
            logger.error("Putting a deck's slides on a canvas failed: \(error.localizedDescription, privacy: .public)")
            showToast("Could not add the slides: \(error.localizedDescription)")
            return
        }
        // Known to every window on the canvas before the canvas names them, so
        // none draws a card it has no slide for.
        await refreshKnowledgeMapContent(for: map)
        for other in knowledgeMaps(showing: map.mapID) where other !== map { await refreshKnowledgeMapContent(for: other) }
        let drawable = refs.filter { map.nodesByRef[$0] != nil }
        if refs.count < chosen.count || drawable.count < refs.count {
            let missing = chosen.count - drawable.count
            showToast(missing == 1 ? "One slide\u{2019}s picture is not on this Mac" : "The pictures of \(missing) slides are not on this Mac")
        }
        guard !drawable.isEmpty else { return }
        let joins = map.isEditGroupOpen
        if !joins { map.beginEditGroup() }
        defer { if !joins { map.endEditGroup() } }
        let fresh = drawable.filter { map.layout.placements[$0] == nil }
        if !fresh.isEmpty {
            map.placeBlock(fresh, near: map.arrivalCenter(), style: KnowledgeMapCardStyle(w: KnowledgeMap.cardWidthRange.upperBound))
        }
        map.send(.focus(refs: drawable, regionID: nil))
    }

    /// The library's slides for these slides of decks, as cards, in the same
    /// order: the one made before, else a new one. A slide whose picture is not
    /// on this Mac is left out.
    func slidesOfLibrary(for chosen: [(slide: DeckSlide, deck: SlideDeck)]) async throws -> [String] {
        try await slidesOfLibrary(for: chosen, among: [], newAtMost: .max).refs
    }

    /// The same, looking for slides made before `among` these as well, and
    /// making no more than `newAtMost`; `reached` is how many of `chosen` it
    /// came to.
    func slidesOfLibrary(
        for chosen: [(slide: DeckSlide, deck: SlideDeck)], among known: Set<String>, newAtMost: Int
    ) async throws -> (refs: [String], reached: Int) {
        try await reloadSlides()
        let sources = Set(chosen.map { $0.slide.sourceID })
        let candidates = slides.filter { !sources.isDisjoint(with: $0.sourceIDs) || known.contains($0.id.lowercased()) }.map(\.id)
        var made = Dictionary(await slidesFromDecks(among: candidates).map { ($0.key, $0.id) }, uniquingKeysWith: { _, last in last })

        // Frames taken on another Mac are captured again before they are used.
        let fresh = chosen.map { $0.slide }.filter { made[$0.key] == nil }
        for (sourceID, group) in Dictionary(grouping: fresh, by: \.sourceID) {
            let frames = group.compactMap { slide -> YouTubeSlideFrameContext? in
                if case .frame(let frame) = slide.place { frame } else { nil }
            }
            guard !frames.isEmpty, let article = articles.first(where: { $0.id == sourceID }) else { continue }
            await SlideFrameRestorer.shared.restore(frames, of: article, storage: storage)
        }

        var refs: [String] = []
        var new = 0
        var said: [String: [String: String]] = [:]
        for (index, (slide, deck)) in chosen.enumerated() {
            if let id = made[slide.key] {
                refs.append(KnowledgeMap.slideRef(id))
                continue
            }
            guard new < newAtMost else { return (refs, index) }
            new += 1
            let read = await Task.detached(priority: .userInitiated) { () -> (slide: DeckSlide, picture: SiteFile)? in
                guard let picture = DeckSlidePicture.file(of: slide) else { return nil }
                guard slide.text.isEmpty, case .page(let page, let path) = slide.place else { return (slide, picture) }
                let text = PDFDocument(url: URL(fileURLWithPath: path))?.page(at: page - 1)?.string ?? ""
                return (DeckSlide(sourceID: slide.sourceID, number: slide.number, place: slide.place, text: text), picture)
            }.value
            guard let read else { continue }
            let title = read.slide.title(inDeck: deck.title)
            let html = DeckSlidePage.html(for: read.slide, title: title, deck: deck, picture: read.picture.path)
            let record = try await storage.saveLocalSite(
                artifactID: nil, title: title,
                files: [SiteFile(path: SiteFilePath.entryFile, data: Data(html.utf8)), read.picture],
                textCopy: read.slide.text.isEmpty ? title : read.slide.text, kind: .slide, sourceIDs: slide.sourceID.hasPrefix(SlidePDF.filePrefix) ? [] : [slide.sourceID]
            )
            made[slide.key] = record.id
            refs.append(KnowledgeMap.slideRef(record.id))
            if case .frame = slide.place {
                if said[slide.sourceID] == nil { said[slide.sourceID] = await spokenNotes(ofTalk: slide.sourceID) }
                if let text = said[slide.sourceID]?[slide.key], slideNotes.text(of: record.id) == nil { setSlideNotes(text, of: record.id) }
            }
        }
        return (refs, chosen.count)
    }

    /// Those of `ids` that were made from a slide of a talk, recording or PDF, each with that slide's key.
    private func slidesFromDecks(among ids: [String]) async -> [(key: String, id: String)] {
        let root = URL(fileURLWithPath: StorageService.libraryRootPath, isDirectory: true)
        return await Task.detached(priority: .userInitiated) {
            ids.compactMap { id -> (key: String, id: String)? in
                let page = root
                    .appendingPathComponent("Artifacts", isDirectory: true)
                    .appendingPathComponent(id, isDirectory: true)
                    .appendingPathComponent(KnowledgeStore.localSiteFolderName, isDirectory: true)
                    .appendingPathComponent(SiteFilePath.entryFile)
                guard let html = try? String(contentsOf: page, encoding: .utf8), let key = DeckSlidePage.key(inHTML: html) else { return nil }
                return (key, id)
            }
        }.value
    }
}

// MARK: - What was said over a talk's slide, as its speaker notes

/// A slide taken from a talk starts with what the speaker said over it as its
/// notes ("for some of those talks we should have the speaker notes from the
/// YouTube recordings", product owner, 2027-01-01): under the talk's name and
/// time, its points where the talk has them, else its sentences. Only YouTube
/// talks: what was said in a meeting does not go into a deck that is shown or
/// exported. Notes somebody wrote are never changed.
enum TalkSlideNotes {
    /// The notes of each slide a talk shows, by the slide's key in `DeckSlide`.
    static func notes(inContent content: String, talkID: String, title: String) -> [String: String] {
        let read = YouTubeSlideContentParser.parse(content)
        let slides = read.displaySlides
        guard !slides.isEmpty else { return [:] }
        let speech = SlideSpeech(slides: slides, transcript: read.transcriptContent)
        let points = speech.points(read.points)
        var notes: [String: String] = [:]
        for slide in slides {
            let said = points[slide.index] ?? SpokenWords.points(in: speech.words[slide.index] ?? "").map { SpokenPoint(level: 0, text: $0) }
            let start = speech.stretches.first { $0.slide == slide.index }?.start ?? slide.timeSeconds
            notes[DeckSlide.key(of: slide, in: talkID)] = text(said, talk: title, at: start)
        }
        return notes
    }

    /// Plain text, as notes are: a point a line, what supports it set in under it.
    static func text(_ said: [SpokenPoint], talk: String, at seconds: Double?) -> String? {
        guard !said.isEmpty else { return nil }
        let lines = said.map { point in
            point.level == 0 ? "\u{2022} " + point.text : String(repeating: "    ", count: point.level) + "\u{2013} " + point.text
        }
        let time = seconds.map { ", at " + VideoQuizPlanning.timestamp($0) } ?? ""
        return SlideNotes.cleaned("From the talk \u{201C}\(talk)\u{201D}\(time):\n\n" + lines.joined(separator: "\n"))
    }

    @MainActor fileprivate static var pass: Task<Void, Never>?
}

extension StudioViewModel {
    /// What was said over each slide of a YouTube talk, by the slide's key; none for any other source.
    private func spokenNotes(ofTalk sourceID: String, content: String? = nil) async -> [String: String] {
        guard let article = articles.first(where: { $0.id == sourceID }), article.sourceType != .meeting,
              YouTubeTranscriptService.isYouTubeURL(article.url) else { return [:] }
        var text = content
        if text == nil { text = await storage.loadSourceContent(sourceID) }
        guard let text else { return [:] }
        let title = displayTitle(for: article)
        return await Task.detached(priority: .utility) {
            TalkSlideNotes.notes(inContent: text, talkID: sourceID, title: title)
        }.value
    }

    /// A talk was written as points: its slides in the library get them in place of
    /// what the app wrote before. Notes that say anything else stay.
    func updateSpokenNotes(ofTalk sourceID: String, from before: String, to after: String) async {
        guard activeTeamID == nil, (try? await reloadSlides()) != nil else { return }
        let made = await slidesFromDecks(among: slides.filter { $0.sourceIDs.contains(sourceID) }.map(\.id))
        guard !made.isEmpty else { return }
        let old = await spokenNotes(ofTalk: sourceID, content: before), new = await spokenNotes(ofTalk: sourceID, content: after)
        refreshLibraryDecksFromRows()
        for (key, id) in made {
            if let text = new[key], slideNotes.text(of: id) == old[key] { setSlideNotes(text, of: id) }
        }
    }

    /// Once: the slides taken from talks before the app wrote their notes get them,
    /// where they have none.
    func writeSpokenNotesSoon() {
        guard !ForeverLMRuntimeIdentity.isTestHost, TalkSlideNotes.pass == nil, !LibraryDeckRows.wroteSpokenNotes else { return }
        TalkSlideNotes.pass = Task(priority: .utility) { [weak self] in
            while !Task.isCancelled {
                guard let self, await !self.writeSpokenNotes() else { return }
                guard (try? await Task.sleep(for: .seconds(60))) != nil else { return }
            }
        }
    }

    /// False when the library is not all here yet, to try again later.
    private func writeSpokenNotes() async -> Bool {
        guard activeTeamID == nil, screenRecordScope == nil, !ScreenRecordMode.isEffective, hasCompletedInitialQueueLoad else { return false }
        // Notes written on another device have to be here before a slide counts as having none.
        if let session = MacSyncSession.current {
            let phase = await session.snapshot().phase
            guard phase == .upToDate || phase == .noAccount else { return false }
        }
        guard !LibraryDeckRows.wroteSpokenNotes else { return true }
        guard (try? await reloadSlides()) != nil else { return false }
        let talks = Set(articles.filter { $0.sourceType != .meeting && YouTubeTranscriptService.isYouTubeURL($0.url) }.map(\.id))
        let bySource = Dictionary(grouping: slides.filter { $0.sourceIDs.count == 1 && talks.contains($0.sourceIDs[0]) }, by: { $0.sourceIDs[0] })
        for (sourceID, slides) in bySource {
            let made = await slidesFromDecks(among: slides.map(\.id))
            guard !made.isEmpty else { continue }
            let said = await spokenNotes(ofTalk: sourceID)
            refreshLibraryDecksFromRows()
            for (key, id) in made {
                if let text = said[key], slideNotes.text(of: id) == nil { setSlideNotes(text, of: id) }
            }
        }
        LibraryDeckRows.wroteSpokenNotes = true
        return true
    }
}
