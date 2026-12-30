import Foundation

// MARK: - A slide
//
// "each object should have its own proper data type and class", "i think they
// should be separated" (product owner, 2026-12-29): slides were figures inside
// sites, so a deck was a site of up to 200 files, listed under Sites. A slide
// is now an item of its own: one 16:9 picture that stays HTML, so it can be
// clicked, with its title, its sources and the few files it is drawn from. It
// is on the canvases that hold it (`slide:<id>`) and found in their Slides
// search, never under Sites. On the wire it is an Artifact of kind `slide`.
//
// A card of a story (`ConceptStory`) is still part of its story: one source
// explained in many cards is one item. On a canvas and in a review its cards
// are slides like any other. Foundation only.

/// One slide of the library.
struct Slide: Identifiable, Equatable, Sendable {
    let id: String
    var title: String
    /// The library sources it is drawn from.
    var sourceIDs: [String]
    let createdAt: Date
    var updatedAt: Date
    /// A concept card in a deck: its page has words beside its picture, links to
    /// other cards and a quiz, so it is shown as a card is (`ConceptViewer`).
    var isCard = false

    static let kindName = "Slide"
    static let symbolName = "rectangle.on.rectangle"

    /// The slide a record holds; nil for a record of any other kind, one put
    /// away, and a team's.
    init?(_ record: ArtifactRecord) {
        guard record.kind == .slide, record.archivedAt == nil, record.teamID == nil else { return nil }
        id = record.id
        title = record.title
        sourceIDs = record.sourceIDs
        createdAt = record.createdAt
        updatedAt = record.updatedAt
    }

    /// A concept card as a deck holds it, its record unchanged: its links, its
    /// sources and what was graded go by its id (product owner, 2026-12-30:
    /// "concepts and slides also have to be merged"). Nil for one that is
    /// hidden, in Trash, a team's or a draft.
    init?(card record: ArtifactRecord) {
        guard record.kind == .animation, record.archivedAt == nil, !record.isHidden, record.teamID == nil,
              !TeamContentIdentity.isDraftArtifactID(record.id) else { return nil }
        id = record.id
        title = record.title
        sourceIDs = record.sourceIDs
        createdAt = record.createdAt
        updatedAt = record.updatedAt
        isCard = true
    }

    /// The record its page is opened by, as a site's page is.
    var record: ArtifactRecord {
        ArtifactRecord(
            id: id, title: title, homeNotebookID: nil, linkedNotebookIDs: [], isDraft: false,
            linkedURL: LinkedPage.localSiteURL(artifactID: id).absoluteString, teamID: nil,
            kind: .slide, sourceIDs: sourceIDs, createdAt: createdAt, updatedAt: updatedAt
        )
    }

    /// Its card on a canvas.
    var ref: String { isCard ? KnowledgeMap.ItemRef(kind: .doc, id: id).description : KnowledgeMap.slideRef(id) }
}

/// A slide's page, `index.html`: a whole page with one marked element, which is
/// the slide.
enum SlidePage {
    enum Problem: Error, Equatable, LocalizedError {
        case noSlide
        case severalSlides([String])
        case noPage(String)
        case notOnPage(String, page: String)
        case outsideFolder(page: String, file: String)

        var errorDescription: String? {
            switch self {
            case .noSlide:
                return "The page marks no slide: give its one 16:9 element an id and data-canvas=\"<title>\"."
            case .severalSlides(let ids):
                return "A slide's page holds one slide, and this one marks \(ids.count): \(ids.prefix(8).joined(separator: ", ")). Save each as a slide of its own."
            case .noPage(let page):
                return "There is no page \(page)."
            case .notOnPage(let id, let page):
                return "\(page) marks no slide \(id)."
            case .outsideFolder(let page, let file):
                return "\(page) uses \(file) from outside its own folder."
            }
        }
    }

    /// The slide a page marks.
    static func slide(inHTML html: String) throws -> SiteRecallFigure {
        let marked = SiteRecallFigures.figures(inHTML: html, page: SiteFilePath.entryFile, canvasMarks: true)
        guard let slide = marked.first else { throw Problem.noSlide }
        guard marked.count == 1 else { throw Problem.severalSlides(marked.map(\.id)) }
        return slide
    }

    /// The id a slide written as a fragment is given.
    static let fragmentID = "slide"

    /// What an assistant wrote, as a whole page: a fragment (no `<html>` or
    /// `<body>`) that marks no slide becomes the one 16:9 element of a new page.
    static func page(from html: String, title: String) -> String {
        guard html.range(of: #"<(?:html|body)\b"#, options: [.regularExpression, .caseInsensitive]) == nil else { return html }
        let name = escaped(title)
        let marked = !SiteRecallFigures.figures(inHTML: html, page: SiteFilePath.entryFile, canvasMarks: true).isEmpty
        let slide = marked ? html : """
        <section id="\(fragmentID)" data-canvas="\(name)" style="position:relative;box-sizing:border-box;width:100%;aspect-ratio:16/9;margin:0;overflow:hidden">
        \(html)
        </section>
        """
        return """
        <!DOCTYPE html>
        <html lang="en">
        <head>
        <meta charset="utf-8">
        <meta name="viewport" content="width=device-width, initial-scale=1">
        <title>\(name)</title>
        <style>body{margin:0;background:#fff;font-family:-apple-system,BlinkMacSystemFont,"Helvetica Neue",sans-serif}</style>
        </head>
        <body>
        \(slide)
        </body>
        </html>
        """
    }

    private static func escaped(_ text: String) -> String {
        text.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;").replacingOccurrences(of: "\"", with: "&quot;")
    }

    // MARK: Taking a slide out of a site

    /// A slide of a site as files of its own.
    struct Taken: Equatable, Sendable {
        var files: [SiteFile]
        /// Its mark on the page, with the element id it keeps.
        var slide: SiteRecallFigure
        /// The site's other pages it links to, which it no longer has beside it.
        var linkedPages: [String]
        /// Files that nothing names in full, kept with the slide because one of
        /// its scripts may put their names together.
        var guessed: [String]

        var bytes: Int { files.reduce(0) { $0 + $1.data.count } }
    }

    /// One site read for taking slides out of it: which file names which is
    /// worked out once, however many slides are taken.
    struct Site: Sendable {
        private let files: [String: SiteFile]
        private let use: SiteFileUse
        private let unnamed: [String]

        init(files: [SiteFile]) {
            self.files = Dictionary(files.map { ($0.path, $0) }, uniquingKeysWith: { first, _ in first })
            use = SiteFileUse(files: files.map { ($0.path, $0.data) })
            unnamed = use.usedByNoPage.sorted()
        }

        /// The slide `figureID` of `page` with every file it is drawn from. The
        /// page keeps everything on it but the other slides; its element keeps
        /// its id, which its styles and scripts go by. The site is not changed.
        func slide(_ figureID: String, on page: String) throws -> Taken {
            guard let file = files[page], let html = String(data: file.data, encoding: .utf8) else { throw Problem.noPage(page) }
            let marked = SiteRecallFigures.figures(inHTML: html, page: page, canvasMarks: true)
            guard let slide = marked.first(where: { $0.id == figureID }) else { throw Problem.notOnPage(figureID, page: page) }
            let alone = SiteSourceEdit.removingElements(ids: marked.map(\.id).filter { $0 != figureID }, keeping: figureID, from: html)
            let left = SiteRecallFigures.figures(inHTML: alone, page: page, canvasMarks: true)
            guard left.count == 1 else { throw Problem.severalSlides(left.map(\.id)) }
            let text = Data(alone.utf8)
            let used = use.files(fromPage: page, holding: text)
            let folder = (page as NSString).deletingLastPathComponent
            let prefix = folder.isEmpty ? "" : folder + "/"
            let texts = [text] + used.compactMap { path in
                path != page && !SiteFile.looksBinary(files[path]?.data ?? Data()) ? files[path]?.data : nil
            }
            let guessed = unnamed.filter { (prefix.isEmpty || $0.hasPrefix(prefix)) && SiteFileUse.mayBuild(String($0.dropFirst(prefix.count)), in: texts) }
            var taken = [SiteFile(path: SiteFilePath.entryFile, data: text)]
            for path in used.union(guessed).sorted() where path != page {
                guard path.hasPrefix(prefix), let part = files[path] else { throw Problem.outsideFolder(page: page, file: path) }
                let own = String(path.dropFirst(prefix.count))
                guard own != SiteFilePath.entryFile else { throw Problem.outsideFolder(page: page, file: path) }
                taken.append(SiteFile(path: own, data: part.data))
            }
            return Taken(files: taken, slide: slide, linkedPages: use.pagesLinked(from: page, holding: text), guessed: guessed)
        }
    }

    // MARK: Moving what was learned

    /// A figure's schedule as the slide's own: the grades given to it on its
    /// site hold for the slide. Nil when it was never graded.
    static func schedule(of figure: SiteRecallFigure, from site: SiteRecallState) -> SiteRecallState? {
        site.entries[figure.key].map {
            SiteRecallState(entries: [SiteRecallState.entryKey(page: SiteFilePath.entryFile, figureID: figure.id): $0])
        }
    }
}

extension KnowledgeMapFigureCard {
    /// A slide's card. `mark` is the slide on its page; nil while its files are
    /// not on this Mac.
    init(_ slide: Slide, mark: SiteRecallFigure?) {
        self.init(
            artifactID: slide.id, siteID: slide.id.lowercased(), siteTitle: Slide.kindName,
            revision: Int(slide.updatedAt.timeIntervalSince1970), page: SiteFilePath.entryFile,
            figureID: mark?.id ?? SlidePage.fragmentID, question: slide.title, recalls: mark?.recalls ?? false, own: true
        )
    }
}

/// The one slide each slide's page marks, read again only when its file
/// changed: a canvas asks for every slide of the library, thousands, each
/// time one is saved.
final class SlideMarkCache: @unchecked Sendable {
    static let shared = SlideMarkCache()

    private let lock = AppLock()
    private var pages: [String: (state: String, mark: SiteRecallFigure?)] = [:]

    /// Nil when there is no page, or it marks no slide or several.
    func mark(ofPage page: URL) -> SiteRecallFigure? {
        let path = page.path
        // Looked at before it is read: a save meanwhile shows next time.
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: path) else { return nil }
        let size = (attributes[.size] as? NSNumber)?.int64Value ?? 0
        let saved = (attributes[.modificationDate] as? Date)?.timeIntervalSinceReferenceDate ?? 0
        let number = (attributes[.systemFileNumber] as? NSNumber)?.uint64Value ?? 0
        let state = "\(size):\(saved):\(number)"
        lock.lock()
        let known = pages[path]
        lock.unlock()
        if let known, known.state == state { return known.mark }
        // A page that cannot be read now is asked for again.
        guard let html = FileManager.default.contents(atPath: path).flatMap({ String(data: $0, encoding: .utf8) }) else { return nil }
        let mark = try? SlidePage.slide(inHTML: html)
        lock.lock()
        pages[path] = (state, mark)
        lock.unlock()
        return mark
    }
}

extension KnowledgeMapLayout {
    /// Gives cards new refs where they are: each keeps its place, size, fold,
    /// colour, words and cover, the slides under it and its arrows. What a
    /// card's old ref had is removed with tombstones, so another Mac follows. A
    /// new ref already on the canvas is left alone, and so is its old card.
    /// Returns the old refs that were changed.
    @discardableResult
    mutating func rename(_ refs: [String: String], at: Double) -> [String] {
        let renamed = refs.filter { $0.key != $0.value && placements[$0.key] != nil && placements[$0.value] == nil }
        guard !renamed.isEmpty else { return [] }
        for (old, new) in renamed {
            guard var placement = placements[old] else { continue }
            placement.at = at
            placement.was = old
            setPlacement(new, placement)
        }
        for (id, region) in regions {
            guard let new = region.slide.flatMap({ renamed[$0] }) else { continue }
            var region = region
            region.slide = new
            region.at = at
            setRegion(id, region)
        }
        for (id, edge) in edges where renamed[edge.from] != nil || renamed[edge.to] != nil {
            var edge = edge
            edge.from = renamed[edge.from] ?? edge.from
            edge.to = renamed[edge.to] ?? edge.to
            edge.at = at
            setEdge(id, edge)
        }
        // Last: nothing names the old refs now, so nothing goes with them.
        for old in renamed.keys { unplace(old, at: at) }
        return renamed.keys.sorted()
    }
}
