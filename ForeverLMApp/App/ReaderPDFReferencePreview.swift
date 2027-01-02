import AppKit
import OSLog
import PDFKit
import SwiftUI

private let printedCitationLogger = Logger(subsystem: "com.foreverlm", category: "PrintedCitations")

/// Whether a card the pointer opened stays open, asked over and over while it shows. It stays
/// while the pointer is on the citation or on the card, and also while the pointer has not moved
/// since it last was: the card gets smaller when a stored title replaces an entry's words, and
/// can leave from under a pointer at rest.
struct ReaderCardHold {
    /// How long the card outlives the pointer leaving, so it can be reached and clicked.
    static let leaveGrace: TimeInterval = 0.3

    private var heldAt: CGPoint?
    private var outsideSince: TimeInterval?

    /// `isCovered`: another window lies over the reader where the pointer is.
    mutating func keeps(isOnCitationOrCard: Bool, pointer: CGPoint, isCovered: Bool, now: TimeInterval) -> Bool {
        if isOnCitationOrCard {
            heldAt = pointer
            outsideSince = nil
            return true
        }
        if !isCovered, let heldAt, abs(pointer.x - heldAt.x) < 1, abs(pointer.y - heldAt.y) < 1 {
            outsideSince = nil
            return true
        }
        let since = outsideSince ?? now
        outsideSince = since
        return now - since < Self.leaveGrace
    }
}

/// The popover a citation link shows under the pointer in the PDF reader, and
/// at once when the link is clicked: a click reads the reference where it is
/// cited rather than jumping to the reference list (product owner, 2026-09-25: "those
/// references can be shown inline as a popup; without scrolling all the way
/// down"). A link with no entry to show — one PDFKit cannot place, a page
/// link — still takes the reader to where it lands. The card's "Open" opens
/// the cited paper: from the library when it is there, otherwise after adding
/// it (product owner, 2026-09-23: "make clicking the popup open that paper in my
/// library"); a click on the entry's words selects them instead, so they can
/// be highlighted (product owner, 2026-11-04: "please give me the ability to
/// highlight the text of a reference in a popup"). A citation of a range or a
/// list ("5–7") shows every entry it names, one after another (product owner,
/// 2026-11-04: "when i click 5-7, it should show 5 6 and 7; not just 5 and 7").
@MainActor
final class ReaderPDFReferencePreview {
    /// Long enough that sweeping the pointer across a paragraph opens nothing.
    private static let hoverDelay: Duration = .milliseconds(350)
    /// How often an open card looks where the pointer is.
    private static let watchInterval: Duration = .milliseconds(100)

    private weak var pdfView: PDFView?
    /// The link under the pointer.
    private weak var hovered: PDFAnnotation?
    /// The link the open card is for.
    private weak var shownFor: PDFAnnotation?
    /// Where the citation the open card is for stands on its page. Kept apart from the link,
    /// which is laid again when the paper's reference list changes.
    private var shownBounds: [CGRect] = []
    /// The rest of the citation: what it prints between the links of a list, and its other lines.
    private var shownLines: [CGRect] = []
    private weak var shownPage: PDFPage?
    private var shownTexts: [String] = []
    /// A card opened by a click, or clicked into, stays until a click
    /// outside it and its citation, Escape, or a scroll that moves its citation. Only a card the
    /// pointer merely passed over closes when it leaves (product owner, 2026-09-25:
    /// "when i click it, it disappears super quickly").
    private var pinned = false
    private var pendingShow: Task<Void, Never>?
    private var watch: Task<Void, Never>?
    private var popover: NSPopover?
    /// Closes the popover when the page scrolls or zooms under it: it is
    /// anchored where the link was, and the pointer may not move to say so.
    private var scrollObserver: NSObjectProtocol?
    /// Clears the state above when the popover closes by itself.
    private var closeObserver: NSObjectProtocol?
    /// Close a pinned card at a click elsewhere, Escape, or another app coming forward. A
    /// transient popover did, but at every click outside it, its own citation included: a click
    /// between "95" and "96" closed the card, and it opened again (product owner, 2027-01-02:
    /// "it should just leave the popup up instead of collapsing and then showing again").
    private var eventMonitor: Any?
    private var resignObserver: NSObjectProtocol?
    /// The document the entries below were made for, and each file's
    /// entries by path ("" for `documentData`).
    private var entriesDocument: ObjectIdentifier?
    private var entriesByFile: [String: PDFReferenceEntries] = [:]
    /// The bytes behind a document opened from memory; see `source(ofPage:in:)`.
    var documentData: Data?
    /// The chapter files a document assembled in memory was copied from, by
    /// the pages each fills. Every local PDF opens that way, a lone paper as a
    /// book of one chapter, so this is where most papers' links are read.
    var chapterFiles: [BookPDFChapterRange] = []
    /// The library the card looks the cited paper up in and adds it to.
    weak var library: StudioViewModel?
    /// Opens a library source beside the one being read; true for one the card
    /// just added (`ReaderCitedSourceRoute`).
    var openSource: ((String, Bool) -> Void)?
    /// A link was followed inside the document, with the way back to the very
    /// place it was clicked at.
    var linkFollowed: ((@escaping () -> Bool) -> Void)?
    /// Saves the words selected on the card as a highlight of the same words
    /// on the PDF's page: the reader that owns this view makes it exactly as
    /// it makes a highlight of a selection (`configureHighlighting`). Nil
    /// leaves the card's words selectable but not highlightable.
    var saveHighlight: (@MainActor (PDFSelection, SourceHighlightColor) -> Void)?
    /// The source a page of the document belongs to, for a link seam that
    /// keeps its links by source. A book is one document of many sources.
    var sourceIDOfPage: ((Int) -> String?)?
    /// The seam through which a reference entry's stored record reaches the
    /// card: the entry of the paper's reference list read when the paper was
    /// added (`PaperReferenceLinkService`), one entry a reference, with its
    /// own link, title and authors. The card shows its link first, and its
    /// first author, year and title in place of the words the PDF prints;
    /// with nothing stored, the DOI or address the entry prints, then the
    /// paper Crossref matches it to.
    var referenceForEntry: (@MainActor (ReaderReferenceEntryRef) async -> PaperReference?)?
    /// What Crossref said an entry without a DOI names — a DOI address, or
    /// nil for nothing it could vouch for — so hovering it again asks nobody.
    private var identified: [String: String?] = [:]
    /// Each paper's stored reference list, once this reader has read it, so a
    /// citation card can show the DOI and Add to Library with the card.
    private var referenceIndexes: [String: PaperReferenceIndex] = [:]
    private var referenceIndexLoading: [String: Task<Void, Never>] = [:]
    /// Links laid over the citations a PDF prints but does not link, and the paper each names
    /// its stored entries from (`linkPrintedCitations`).
    private var printedCitations: [ObjectIdentifier: PrintedCitation] = [:]
    private var printedLinks: [(page: PDFPage, annotation: PDFAnnotation)] = []
    private var printedLinkedPages: Set<Int> = []
    /// What each paper's text cites, read once a document, off the main actor.
    private var printedReadings: [String: PrintedReading] = [:]
    private var printedLoading: [String: Task<Void, Never>] = [:]
    /// Papers opened without a reference list, whose list this reader has asked for. Once each:
    /// a paper that prints none would be read again at every change.
    private var listsAskedFor: Set<String> = []
    private var referencesObserver: NSObjectProtocol?
    private var visiblePagesObserver: NSObjectProtocol?

    /// Created in the PDF coordinator's stored-property initialiser, which is
    /// not on any actor; everything it does afterwards is.
    nonisolated init() {}

    func attach(to pdfView: FindablePDFView) {
        self.pdfView = pdfView
        pdfView.linkHoverChanged = { [weak self] annotation in
            MainActor.assumeIsolated { self?.linkHover(annotation) }
        }
        pdfView.linkClicked = { [weak self] annotation in
            MainActor.assumeIsolated { self?.linkClick(annotation) ?? false }
        }
        pdfView.clickedBesideLink = { [weak self] point in
            MainActor.assumeIsolated {
                guard let self, self.popover != nil, self.isOnCitation(point) else { return false }
                self.pin()
                return true
            }
        }
        visiblePagesObserver = NotificationCenter.default.addObserver(
            forName: .PDFViewVisiblePagesChanged,
            object: pdfView,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.linkPrintedCitations() }
        }
        // A paper opened before its reference list was read gets its links when it is.
        referencesObserver = NotificationCenter.default.addObserver(
            forName: .paperReferencesDidChange,
            object: nil,
            queue: .main
        ) { [weak self] note in
            let sourceID = note.object as? String
            MainActor.assumeIsolated { self?.referencesChanged(of: sourceID) }
        }
        linkPrintedCitations()
    }

    func detach() {
        (pdfView as? FindablePDFView)?.linkHoverChanged = nil
        (pdfView as? FindablePDFView)?.linkClicked = nil
        (pdfView as? FindablePDFView)?.clickedBesideLink = nil
        hovered = nil
        pendingShow?.cancel()
        close()
        if let visiblePagesObserver { NotificationCenter.default.removeObserver(visiblePagesObserver) }
        visiblePagesObserver = nil
        if let referencesObserver { NotificationCenter.default.removeObserver(referencesObserver) }
        referencesObserver = nil
        clearPrintedCitations()
        clearReferenceIndexes()
        pdfView = nil
    }

    func documentChanged() {
        hovered = nil
        pendingShow?.cancel()
        close()
        entriesDocument = nil
        entriesByFile = [:]
        clearPrintedCitations()
        clearReferenceIndexes()
        linkPrintedCitations()
    }

    // MARK: Showing and closing

    private func linkHover(_ annotation: PDFAnnotation?) {
        guard annotation !== hovered else { return }
        hovered = annotation
        pendingShow?.cancel()
        pendingShow = nil
        // Closing is not decided here: an open card looks for itself where the pointer is
        // (`watchPointer`).
        guard let annotation, annotation !== shownFor else { return }
        // On the way to a pinned card the pointer may cross other citations.
        guard !pinned else { return }
        // Another number of the citation the card already shows whole.
        guard !isShown(annotation) else { return }
        // A card open for a neighbouring citation stays until this one's is ready.
        if let printed = printedCitations[ObjectIdentifier(annotation)] {
            pendingShow = Task { [weak self] in
                try? await Task.sleep(for: Self.hoverDelay)
                guard !Task.isCancelled, let self else { return }
                self.pendingShow = nil
                guard self.hovered === annotation else { return }
                self.show(printed, for: annotation)
            }
            return
        }
        guard let pdfView, let document = pdfView.document, let page = annotation.page else { return }
        let pageIndex = document.index(for: page)
        guard pageIndex != NSNotFound, let source = source(ofPage: pageIndex, in: document) else { return }
        let link = PDFReferenceEntries.Link(pageIndex: pageIndex - source.firstPage, bounds: annotation.bounds)
        pendingShow = Task { [weak self] in
            try? await Task.sleep(for: Self.hoverDelay)
            guard !Task.isCancelled, let self else { return }
            let cited = await source.entries.entries(for: link)
            let whole = cited.count > 1 ? await source.entries.citationBounds(for: link) : nil
            guard !Task.isCancelled else { return }
            self.pendingShow = nil
            guard self.hovered === annotation else { return }
            if !cited.isEmpty {
                self.show(cited, firstPage: source.firstPage, whole: whole, for: annotation)
            } else if let printed = self.printedCitation(under: annotation) {
                self.show(printed, for: annotation)
            }
        }
    }

    /// A click on a link within the document. Takes every such link, so
    /// PDFKit never jumps first: the card shows without the hover delay, and
    /// a link with nothing to show goes to where it lands. A web link is
    /// left to PDFKit.
    private func linkClick(_ annotation: PDFAnnotation) -> Bool {
        if let printed = printedCitations[ObjectIdentifier(annotation)] {
            hovered = annotation
            pendingShow?.cancel()
            pendingShow = nil
            if annotation === shownFor || isShown(annotation) {
                pin()
            } else {
                show(printed, for: annotation)
                pin()
            }
            return true
        }
        guard annotation.url == nil, !(annotation.action is PDFActionURL),
              annotation.destination != nil || annotation.action is PDFActionGoTo else { return false }
        hovered = annotation
        pendingShow?.cancel()
        pendingShow = nil
        if annotation === shownFor || isShown(annotation) {
            pin()
            return true
        }
        // A card already open stays until this link's is read, and takes its place at once.
        guard let pdfView, let document = pdfView.document, let page = annotation.page else { return false }
        let pageIndex = document.index(for: page)
        guard pageIndex != NSNotFound else { return false }
        let source = source(ofPage: pageIndex, in: document)
        let link = PDFReferenceEntries.Link(pageIndex: pageIndex - (source?.firstPage ?? 0), bounds: annotation.bounds)
        pendingShow = Task { [weak self] in
            if let source {
                let cited = await source.entries.entries(for: link)
                let whole = cited.count > 1 ? await source.entries.citationBounds(for: link) : nil
                if !cited.isEmpty {
                    guard !Task.isCancelled, let self else { return }
                    self.pendingShow = nil
                    self.show(cited, firstPage: source.firstPage, whole: whole, for: annotation)
                    self.pin()
                    return
                }
            }
            // The PDF's link names no entry (it leads to a page, or to the list's top): what
            // the text cites there does.
            if !Task.isCancelled, let self, let printed = self.printedCitation(under: annotation) {
                self.pendingShow = nil
                self.show(printed, for: annotation)
                self.pin()
                return
            }
            // Read in the file's own page numbering; the document's is further on
            // by the pages of the chapters before it.
            let landing = await source?.entries.landing(for: link).map {
                PDFReferenceEntries.Landing(pageIndex: $0.pageIndex + (source?.firstPage ?? 0), point: $0.point)
            }
            guard !Task.isCancelled, let self else { return }
            self.pendingShow = nil
            self.close()
            self.go(to: landing, orFollow: annotation, in: document)
        }
        return true
    }

    /// Returns to where `pdfView` is scrolled now, to the point; false once it
    /// shows another document.
    static func wayBack(in pdfView: PDFView) -> (() -> Bool)? {
        guard let document = pdfView.document, let content = pdfView.documentView else { return nil }
        let origin = content.visibleRect.origin
        let scale = pdfView.scaleFactor
        return { [weak pdfView, weak document] in
            guard let pdfView, let document, pdfView.document === document,
                  let content = pdfView.documentView else { return false }
            // Zoomed since, the same place lies further along.
            let factor = scale > 0 ? pdfView.scaleFactor / scale : 1
            content.scroll(CGPoint(x: origin.x * factor, y: origin.y * factor))
            return true
        }
    }

    /// Where a link without an entry leads: the landing read from the file,
    /// else the destination PDFKit itself holds for the link.
    private func go(to landing: PDFReferenceEntries.Landing?, orFollow annotation: PDFAnnotation, in document: PDFDocument) {
        guard let pdfView, pdfView.document === document else { return }
        if let goBack = Self.wayBack(in: pdfView) { linkFollowed?(goBack) }
        if let landing, let page = document.page(at: landing.pageIndex) {
            pdfView.go(to: PDFDestination(page: page, at: landing.point))
        } else if let destination = annotation.destination ?? (annotation.action as? PDFActionGoTo)?.destination {
            pdfView.go(to: destination)
        }
    }

    /// Closes the open card once the pointer has left both it and its citation. It looks where
    /// the pointer really is instead of waiting to be told: a report that the pointer left can
    /// come while it rests, as when the card changes size, and the card then closed by itself
    /// (product owner, 2027-01-01: "even without my mouse moving away").
    private func watchPointer() {
        watch?.cancel()
        watch = Task { [weak self] in
            var hold = ReaderCardHold()
            while !Task.isCancelled {
                try? await Task.sleep(for: Self.watchInterval)
                guard !Task.isCancelled, let self, self.popover != nil, !self.pinned else { return }
                let isCovered = self.readerIsCoveredAtPointer
                let keeps = hold.keeps(
                    isOnCitationOrCard: self.pointerIsOverCard || (!isCovered && self.pointerIsOnCitation),
                    pointer: NSEvent.mouseLocation,
                    isCovered: isCovered,
                    now: ProcessInfo.processInfo.systemUptime
                )
                // The next citation's card is on its way, and takes this one's place.
                if !keeps, self.pendingShow == nil {
                    self.close()
                    return
                }
            }
        }
    }

    private var pointerIsOnCitation: Bool {
        guard let window = pdfView?.window else { return false }
        return isOnCitation(window.mouseLocationOutsideOfEventStream)
    }

    /// Whether a point of the reader's window is on the open card's citation, what it prints
    /// between its numbers included.
    private func isOnCitation(_ windowPoint: CGPoint) -> Bool {
        guard let pdfView, let shownPage else { return false }
        let point = pdfView.convert(windowPoint, from: nil)
        guard pdfView.visibleRect.contains(point) else { return false }
        return Self.citation(shownBounds + shownLines, holds: point) { pdfView.convert($0, from: shownPage) }
    }

    /// Whether `point` is on a citation made of `areas`, in the space `convert` takes them to. A
    /// raised number is a small target: a little is added around it.
    nonisolated static func citation(_ areas: [CGRect], holds point: CGPoint, convert: (CGRect) -> CGRect = { $0 }) -> Bool {
        areas.contains { convert($0).insetBy(dx: -4, dy: -4).contains(point) }
    }

    /// Whether the open card already shows what this link cites: it is one of the links of the
    /// citation the card is for.
    private func isShown(_ annotation: PDFAnnotation) -> Bool {
        guard popover != nil, let shownPage, annotation.page === shownPage else { return false }
        let middle = CGPoint(x: annotation.bounds.midX, y: annotation.bounds.midY)
        return shownBounds.contains { $0.insetBy(dx: -1, dy: -1).contains(middle) }
    }

    /// A press or a key while a card is pinned: closes it, unless the press is on the card or on
    /// its citation. True for the Escape that closed it, which goes no further.
    private func closesCard(at event: NSEvent) -> Bool {
        guard pinned, let popover else { return false }
        if event.type == .keyDown {
            let modifiers = event.modifierFlags.intersection([.command, .option, .control, .shift])
            guard event.keyCode == 53, modifiers.isEmpty else { return false }
            close()
            return true
        }
        guard let pressed = event.window else { return false }
        // On the card, or on a window the card opened.
        let card = popover.contentViewController?.view.window
        var window: NSWindow? = pressed
        while let current = window {
            if current === card { return false }
            window = current.parent
        }
        // On its citation the press is the page's (`linkClicked`, `clickedBesideLink`).
        if event.type == .leftMouseDown, pressed === pdfView?.window, isOnCitation(event.locationInWindow) { return false }
        close()
        return false
    }

    /// Whether the window under the pointer is neither the reader's nor the card's.
    private var readerIsCoveredAtPointer: Bool {
        let top = NSWindow.windowNumber(at: NSEvent.mouseLocation, belowWindowWithWindowNumber: 0)
        return top != pdfView?.window?.windowNumber && top != popover?.contentViewController?.view.window?.windowNumber
    }

    private var pointerIsOverCard: Bool {
        guard let window = popover?.contentViewController?.view.window else { return false }
        return window.frame.contains(NSEvent.mouseLocation)
    }

    /// Keeps the open card until a click elsewhere or Escape (`closesCard(at:)`).
    private func pin() {
        guard popover != nil else { return }
        pinned = true
        watch?.cancel()
        watch = nil
    }

    private func close() {
        popover?.performClose(nil)
        cardClosed()
    }

    private func cardClosed() {
        watch?.cancel()
        watch = nil
        popover = nil
        shownFor = nil
        shownBounds = []
        shownLines = []
        shownPage = nil
        shownTexts = []
        pinned = false
        if let scrollObserver { NotificationCenter.default.removeObserver(scrollObserver) }
        scrollObserver = nil
        if let closeObserver { NotificationCenter.default.removeObserver(closeObserver) }
        closeObserver = nil
        if let eventMonitor { NSEvent.removeMonitor(eventMonitor) }
        eventMonitor = nil
        if let resignObserver { NotificationCenter.default.removeObserver(resignObserver) }
        resignObserver = nil
    }

    /// The private copy a page's links are read from, and the document page
    /// that copy's first page is: the document's file when it has one; for a
    /// document assembled from chapter files, the chapter the page came from,
    /// numbered from the chapter's first page; otherwise the bytes the reader
    /// opened the document from. Never the live document's
    /// `dataRepresentation()`, which serialises every page on the main actor.
    /// (product owner, 2026-09-25: a Cell paper's citations showed no card, since
    /// every local PDF is assembled and this once read only a document's file.)
    private func source(ofPage pageIndex: Int, in document: PDFDocument) -> (entries: PDFReferenceEntries, firstPage: Int)? {
        let id = ObjectIdentifier(document)
        if entriesDocument != id {
            entriesDocument = id
            entriesByFile = [:]
        }
        let key: String
        let firstPage: Int
        let origin: PDFReferenceEntries.Origin
        if let url = document.documentURL {
            (key, firstPage, origin) = (url.path, 0, .file(url))
        } else if let chapter = Self.chapter(ofPage: pageIndex, in: chapterFiles, documentPageCount: document.pageCount) {
            (key, firstPage, origin) = (chapter.path, chapter.pageRange.lowerBound, .file(URL(fileURLWithPath: chapter.path)))
        } else if let documentData {
            (key, firstPage, origin) = ("", 0, .bytes(documentData))
        } else {
            return nil
        }
        if let made = entriesByFile[key] { return (made, firstPage) }
        let made = PDFReferenceEntries(origin)
        entriesByFile[key] = made
        return (made, firstPage)
    }

    /// The chapter file a page of an assembled document was copied from; nil
    /// when the chapters do not fill the document, being another document's.
    nonisolated static func chapter(
        ofPage pageIndex: Int,
        in chapterFiles: [BookPDFChapterRange],
        documentPageCount: Int
    ) -> BookPDFChapterRange? {
        guard chapterFiles.last?.pageRange.upperBound == documentPageCount else { return nil }
        return chapterFiles.first { $0.pageRange.contains(pageIndex) }
    }


    private func show(
        _ cited: [PDFReferenceEntries.CitedEntry],
        firstPage: Int,
        sourceID: String? = nil,
        stored: [PaperReference] = [],
        whole: CGRect? = nil,
        for annotation: PDFAnnotation
    ) {
        guard !cited.isEmpty, let pdfView, let page = annotation.page, pdfView.window != nil else { return }
        let anchor = pdfView.convert(annotation.bounds, from: page)
        guard pdfView.visibleRect.intersects(anchor) else { return }
        let texts = cited.map(\.text)
        if popover != nil {
            // Another link of the same citation: "112–114" can be a link on each number.
            if shownPage === page, shownTexts == texts {
                shownFor = annotation
                shownBounds.append(annotation.bounds)
                return
            }
            close()
        }
        let items = cited.enumerated().map { offset, entry in
            let item = makeItem(entry, firstPage: firstPage, sourceID: sourceID, in: pdfView.document)
            // The stored link and whether the library holds it, when this
            // reader already has them: the footer is on the card as it opens.
            let known = stored.indices.contains(offset) ? stored[offset] : cachedReference(for: item)
            settle(item, stored: known)
            return item
        }
        let card = ReaderReferenceCard(items: items)
        card.activate = { [weak self] item in self?.activate(item) }
        card.highlight = { [weak self] item, range, color in self?.highlight(range, of: item, color: color) }
        card.pressed = { [weak self] in self?.pin() }
        card.openLink = { url in WebLinkOpening.open(url) }
        let content = NSHostingController(rootView: ReaderReferencePreviewCard(card: card))
        // Sized before it is shown: a popover that learns its height from
        // SwiftUI afterwards grows away from the link it points at. A later
        // change, such as a Crossref match filling an empty footer, resizes
        // it in place.
        content.sizingOptions = .preferredContentSize
        let popover = NSPopover()
        popover.behavior = .applicationDefined
        popover.animates = false
        popover.contentSize = content.view.fittingSize
        popover.contentViewController = content
        popover.show(relativeTo: anchor, of: pdfView, preferredEdge: .maxY)
        self.popover = popover
        shownFor = annotation
        // Every link in these shows this same card: the citation's numbers, all of them on it.
        shownBounds = [annotation.bounds] + (whole.map { [$0] } ?? [])
        shownLines = printedLines(under: annotation)
        shownPage = page
        shownTexts = texts
        watchPointer()
        closeObserver = NotificationCenter.default.addObserver(
            forName: NSPopover.didCloseNotification,
            object: popover,
            queue: .main
        ) { [weak self, weak popover] _ in
            MainActor.assumeIsolated {
                guard let self, let popover, self.popover === popover else { return }
                self.cardClosed()
            }
        }
        eventMonitor = NSEvent.addLocalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown, .keyDown]
        ) { [weak self] event in
            let consumed = MainActor.assumeIsolated { self?.closesCard(at: event) ?? false }
            return consumed ? nil : event
        }
        resignObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didResignActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.pinned else { return }
                self.close()
            }
        }
        if let clipView = pdfView.enclosedScrollView?.contentView {
            clipView.postsBoundsChangedNotifications = true
            // Only a scroll or zoom that moves the citation: the clip view
            // also reports bounds that did not change.
            let bounds = annotation.bounds
            scrollObserver = NotificationCenter.default.addObserver(
                forName: NSView.boundsDidChangeNotification,
                object: clipView,
                queue: .main
            ) { [weak self, weak pdfView, weak page] _ in
                MainActor.assumeIsolated {
                    guard let self, let pdfView, let page else { return }
                    let now = pdfView.convert(bounds, from: page)
                    if abs(now.minX - anchor.minX) > 2 || abs(now.minY - anchor.minY) > 2 { self.close() }
                }
            }
        }
        for item in items {
            Task { [weak self] in await self?.identify(item) }
        }
        if let sourceID { warmReferenceIndex(sourceID) }
        for item in items { if let sourceID = item.sourceID { warmReferenceIndex(sourceID) } }
    }

    // MARK: Citations the PDF prints but does not link

    /// A citation the PDF prints, and the entries of the paper's stored reference list it names.
    private struct PrintedCitation {
        let sourceID: String
        let references: [PaperReference]
    }

    private struct PrintedReading {
        let references: [Int: PaperReference]
        /// By page of the paper's file.
        let pages: [Int: [PrintedCitationReader.Citation]]

        func citation(_ found: PrintedCitationReader.Citation, sourceID: String) -> PrintedCitation {
            PrintedCitation(sourceID: sourceID, references: found.ordinals.compactMap { references[$0] })
        }
    }

    static let printedCitationUserName = "foreverlm-printed-citation"

    /// Lays a link over each citation on the pages in view that the PDF itself does not link,
    /// in every style papers cite in ("[26]", "(26)", a raised "26", "(Yang et al., 2021)"),
    /// when the paper's stored reference list has what it names: an older paper's PDF, or an
    /// author manuscript's, carries no links at all, and its citations otherwise did nothing
    /// (product owner, 2026-11-24 and 2026-12-30). The links live on the in-memory pages, like
    /// the figure mentions' (`ReaderFigureMentionLinks`), and are never written to the file;
    /// the card shows the stored entries, read at ingest. The text is read on a copy of the
    /// file, off the main actor (`PrintedCitationReader`). Called again whenever the reader
    /// configures the card, since the pages' sources and the library arrive after `attach`.
    func linkPrintedCitations() {
        guard let pdfView, let document = pdfView.document, let sourceIDOfPage else { return }
        for page in pdfView.visiblePages {
            let index = document.index(for: page)
            guard index != NSNotFound,
                  let sourceID = sourceIDOfPage(index),
                  let source = source(ofPage: index, in: document) else { continue }
            warmReferenceIndex(sourceID)
            guard !printedLinkedPages.contains(index) else { continue }
            guard let reading = printedReadings[sourceID] else {
                readPrintedCitations(sourceID, from: source.entries.origin)
                continue
            }
            printedLinkedPages.insert(index)
            for found in reading.pages[index - source.firstPage] ?? [] where !found.isLinkedByFile {
                let printed = reading.citation(found, sourceID: sourceID)
                for bounds in found.lines { layLink(over: bounds, on: page, for: printed) }
            }
        }
    }

    private func readPrintedCitations(_ sourceID: String, from origin: PDFReferenceEntries.Origin) {
        guard printedLoading[sourceID] == nil, let library else { return }
        printedLoading[sourceID] = Task { [weak self, weak library] in
            guard let library else { return }
            let references = await library.paperReferenceIndex(forSource: sourceID).references
            guard !Task.isCancelled else { return }
            self?.remember(PaperReferenceIndex(sourceID: sourceID, references: references))
            var pages: [Int: [PrintedCitationReader.Citation]] = [:]
            if !references.isEmpty {
                let work = Task.detached(priority: .userInitiated) {
                    origin.document().map { PrintedCitationReader.read($0, references: references).pages } ?? [:]
                }
                pages = await withTaskCancellationHandler { await work.value } onCancel: { work.cancel() }
            }
            // Not when the document changed while the paper was read.
            guard !Task.isCancelled, let self else { return }
            self.printedLoading[sourceID] = nil
            self.printedReadings[sourceID] = PrintedReading(
                references: Dictionary(references.map { ($0.ordinal, $0) }, uniquingKeysWith: { first, _ in first }),
                pages: pages
            )
            self.linkPrintedCitations()
            if references.isEmpty { self.readReferenceList(of: sourceID, in: library) }
        }
    }

    /// The paper in front of the reader doesn't wait for its turn in the background queue
    /// (`PaperReferenceLinkService.drain`): its list is read now, and `paperReferencesDidChange`
    /// lays its links. Not cancelled when the reader closes; the list is owed to the paper.
    private func readReferenceList(of sourceID: String, in library: StudioViewModel) {
        guard listsAskedFor.insert(sourceID).inserted else { return }
        Task(priority: .utility) {
            do {
                try await library.resolveReferenceLinks(forSource: sourceID)
            } catch {
                printedCitationLogger.error(
                    "Could not read the references of \(sourceID, privacy: .public): \(error.localizedDescription, privacy: .public)"
                )
            }
        }
    }

    private func layLink(over bounds: CGRect, on page: PDFPage, for printed: PrintedCitation) {
        let annotation = PDFAnnotation(bounds: bounds, forType: .link, withProperties: nil)
        annotation.userName = Self.printedCitationUserName
        let border = PDFBorder()
        border.lineWidth = 0
        annotation.border = border
        annotation.shouldPrint = false
        page.addAnnotation(annotation)
        printedLinks.append((page, annotation))
        printedCitations[ObjectIdentifier(annotation)] = printed
    }

    /// What the text cites under a link of the PDF's own.
    private func printedCitation(under annotation: PDFAnnotation) -> PrintedCitation? {
        guard let found = citationRead(under: annotation) else { return nil }
        return found.reading.citation(found.citation, sourceID: found.sourceID)
    }

    /// Every line of the citation a link is in, as the text prints it: "95,96" whole, with the
    /// comma between, or the names and years of one in words.
    private func printedLines(under annotation: PDFAnnotation) -> [CGRect] {
        citationRead(under: annotation)?.citation.lines ?? []
    }

    private func citationRead(
        under annotation: PDFAnnotation
    ) -> (citation: PrintedCitationReader.Citation, reading: PrintedReading, sourceID: String)? {
        guard let document = pdfView?.document, let page = annotation.page else { return nil }
        let index = document.index(for: page)
        guard index != NSNotFound, let sourceID = sourceIDOfPage?(index),
              let source = source(ofPage: index, in: document), let reading = printedReadings[sourceID],
              let found = reading.pages[index - source.firstPage]?.first(where: { citation in
                  citation.lines.contains { $0.intersects(annotation.bounds) }
              }) else { return nil }
        return (found, reading, sourceID)
    }

    private func referencesChanged(of sourceID: String?) {
        guard let sourceID else { return }
        let known = referenceIndexes[sourceID] != nil || referenceIndexLoading[sourceID] != nil
            || printedReadings[sourceID] != nil || printedLoading[sourceID] != nil
        guard known else { return }
        referenceIndexes[sourceID] = nil
        referenceIndexLoading[sourceID]?.cancel()
        referenceIndexLoading[sourceID] = nil
        guard printedReadings[sourceID] != nil || printedLoading[sourceID] != nil else {
            warmReferenceIndex(sourceID)
            return
        }
        // An open card stays: it has its entries, and the citation stands where it stood.
        clearPrintedCitations()
        linkPrintedCitations()
    }

    private func clearPrintedCitations() {
        for (page, annotation) in printedLinks { page.removeAnnotation(annotation) }
        printedLinks = []
        printedCitations = [:]
        printedLinkedPages = []
        printedReadings = [:]
        for task in printedLoading.values { task.cancel() }
        printedLoading = [:]
    }

    private func show(_ printed: PrintedCitation, for annotation: PDFAnnotation) {
        if let reading = printedReadings[printed.sourceID] {
            remember(PaperReferenceIndex(
                sourceID: printed.sourceID,
                references: reading.references.values.sorted { $0.ordinal < $1.ordinal }
            ))
        }
        let cited = printed.references.map {
            PDFReferenceEntries.CitedEntry(number: $0.ordinal, text: $0.text, pieces: [])
        }
        show(cited, firstPage: 0, sourceID: printed.sourceID, stored: printed.references, for: annotation)
    }

    // MARK: The entry's words

    /// One entry of the card: its words, where on the file's pages they are
    /// read from, and the highlights already on them.
    private func makeItem(
        _ cited: PDFReferenceEntries.CitedEntry,
        firstPage: Int,
        sourceID ownSourceID: String? = nil,
        in document: PDFDocument?
    ) -> ReaderReferenceEntryItem {
        let sourceID = ownSourceID ?? cited.pieces.first.flatMap { sourceIDOfPage?(firstPage + $0.pageIndex) }
        let item = ReaderReferenceEntryItem(
            number: cited.number,
            text: cited.text,
            firstPage: firstPage,
            sourceID: sourceID
        )
        item.link = ReaderReferenceCardSeed.link(stored: nil, entryText: cited.text)
        // The short form at once from the words; the stored entry refines it (`identify`).
        item.summary = PaperReferenceSummary(entryText: cited.text, stored: nil)
        guard let document, !cited.pieces.isEmpty else { return item }
        // The words as the page's own text reads them, to line the card's up with.
        let pieces = cited.pieces.compactMap { piece -> (pageIndex: Int, range: NSRange, text: String)? in
            guard let text = document.page(at: firstPage + piece.pageIndex)?.string as NSString?,
                  piece.range.location >= 0, NSMaxRange(piece.range) <= text.length else { return nil }
            return (piece.pageIndex, piece.range, text.substring(with: piece.range))
        }
        let map = ReferenceTextMap(display: cited.text, pieces: pieces)
        guard map.isPlaced else { return item }
        item.map = map
        item.canHighlight = saveHighlight != nil
        item.marks = paintedMarks(on: item, map: map, pages: Set(pieces.map(\.pageIndex)), in: document)
        return item
    }

    /// The highlights painted on the pages the entry is read from, as the card
    /// shows them: a highlight made on the page's reference list shows on the
    /// card, and one made on the card is the page's.
    private func paintedMarks(
        on item: ReaderReferenceEntryItem,
        map: ReferenceTextMap,
        pages: Set<Int>,
        in document: PDFDocument
    ) -> [ReaderReferenceMark] {
        var painted: [(pageIndex: Int, range: NSRange, value: NSColor)] = []
        for pageIndex in pages {
            guard let page = document.page(at: item.firstPage + pageIndex) else { continue }
            for annotation in page.annotations
            where ReaderPDFHighlightSupport.isNoteAnnotation(annotation) && (annotation.type ?? "").lowercased().contains("highlight") {
                // The middle of the line box: one drawn a little tall reaches
                // into the lines above and below.
                let rect = annotation.bounds
                guard let selection = page.selection(for: rect.insetBy(dx: 0, dy: rect.height * 0.25)) else { continue }
                for index in 0..<selection.numberOfTextRanges(on: page) {
                    painted.append((pageIndex, selection.range(at: index, on: page), annotation.color))
                }
            }
        }
        return map.displayRanges(marking: painted, in: item.text).map {
            ReaderReferenceMark(range: $0.range, color: $0.value.withAlphaComponent(Self.markOpacity))
        }
    }

    /// How strongly a highlight tints the words, over the card's own ground.
    private static let markOpacity: CGFloat = 0.55

    /// Highlights the words selected on the card: the same words on the page,
    /// saved as the reader saves a selection, in the colour pressed.
    private func highlight(_ range: NSRange, of item: ReaderReferenceEntryItem, color: SourceHighlightColor) {
        guard let map = item.map, let saveHighlight, let document = pdfView?.document else { return }
        var selection: PDFSelection?
        for run in map.pageRuns(forDisplayRange: range) {
            guard let page = document.page(at: item.firstPage + run.pageIndex), let part = page.selection(for: run.range) else { continue }
            if let selection { selection.add(part) } else { selection = part }
        }
        guard let selection, !(selection.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        saveHighlight(selection, color)
        // Painted on the page once the highlight is stored; the card shows
        // it now.
        item.marks.append(ReaderReferenceMark(
            range: range,
            color: ReaderPDFHighlightSupport.color(for: color).withAlphaComponent(Self.markOpacity)
        ))
        item.selection = nil
        item.textHandle.clearSelection()
    }

    // MARK: The cited paper

    /// The stored list this reader already holds for the card's paper.
    private func cachedReference(for item: ReaderReferenceEntryItem) -> PaperReference? {
        guard let sourceID = item.sourceID else { return nil }
        if let reading = printedReadings[sourceID] {
            if let number = item.number, let byNumber = reading.references[number] { return byNumber }
            return PaperReferenceIndex(sourceID: sourceID, references: reading.references.values.sorted { $0.ordinal < $1.ordinal })
                .reference(matchingEntryText: item.text)
        }
        guard let index = referenceIndexes[sourceID] else { return nil }
        if let number = item.number, let byNumber = index.reference(forNumber: number) { return byNumber }
        return index.reference(matchingEntryText: item.text)
    }

    private func remember(_ index: PaperReferenceIndex) {
        if let existing = referenceIndexes[index.sourceID], existing.references.count > index.references.count {
            return
        }
        referenceIndexes[index.sourceID] = index
    }

    /// Reads a paper's stored list into memory before a citation is clicked.
    private func warmReferenceIndex(_ sourceID: String) {
        guard referenceIndexes[sourceID] == nil, referenceIndexLoading[sourceID] == nil, let library else { return }
        referenceIndexLoading[sourceID] = Task { [weak self, weak library] in
            guard let library else { return }
            let index = await library.paperReferenceIndex(forSource: sourceID)
            guard !Task.isCancelled, let self else { return }
            self.remember(index)
            self.referenceIndexLoading[sourceID] = nil
        }
    }

    private func clearReferenceIndexes() {
        referenceIndexes = [:]
        for task in referenceIndexLoading.values { task.cancel() }
        referenceIndexLoading = [:]
    }

    /// Puts on the card what is already known: the stored entry, the DOI the
    /// words print, and whether the library holds that paper.
    private func settle(_ item: ReaderReferenceEntryItem, stored: PaperReference?) {
        switch item.library {
        case .adding, .failed: return
        case .checking, .notAPaper, .inLibrary, .absent: break
        }
        // The stored entry is one reference, split from the list as the paper prints it, with
        // the link of that reference alone: it wins over an address read off the PDF's words.
        if let url = ReaderReferenceCardSeed.link(stored: stored, entryText: item.text) { item.link = url }
        // The card shows the cited reference, whole and alone (product owner, 2027-01-01: "this
        // is a bug; cut off text in the popup"): words read off the page that start in the entry
        // above, or stop short, give way to the stored entry's.
        if let whole = stored?.text, PaperReferenceIdentity.text(item.text, cutsOff: whole) { item.show(whole) }
        if stored != nil || item.summary == nil {
            item.summary = PaperReferenceSummary(entryText: stored?.text ?? item.text, stored: stored)
        }
        settleLibrary(item)
    }

    /// Open or Add to Library from the library in memory. An address the
    /// memory index misses is confirmed against storage afterwards
    /// (`confirmLibrary`).
    private func settleLibrary(_ item: ReaderReferenceEntryItem) {
        switch item.library {
        case .adding, .failed: return
        case .checking, .notAPaper, .inLibrary, .absent: break
        }
        guard let library else {
            item.library = .notAPaper
            return
        }
        guard let link = item.link else { return }
        if let id = library.savedPaperID(forLink: link, title: item.summary?.title) {
            item.library = .inLibrary(sourceID: id)
        } else {
            item.library = .absent(href: link.absoluteString)
        }
    }

    /// Which paper the card's entry is, and whether the library holds it. A
    /// DOI printed in the entry settles it; an entry without one is matched
    /// against the library's titles, and failing that, against Crossref.
    /// The card already shows what `settle` could know; this fills the rest.
    private func identify(_ item: ReaderReferenceEntryItem) async {
        switch item.library {
        case .adding, .failed: return
        case .checking, .notAPaper, .inLibrary, .absent: break
        }
        let stored: PaperReference?
        if let sourceID = item.sourceID, let loading = referenceIndexLoading[sourceID] {
            await loading.value
        }
        if let cached = cachedReference(for: item) {
            stored = cached
        } else {
            stored = await referenceForEntry?(ReaderReferenceEntryRef(sourceID: item.sourceID, number: item.number, text: item.text))
            if let sourceID = item.sourceID { warmReferenceIndex(sourceID) }
        }
        settle(item, stored: stored)
        if item.link != nil {
            await confirmLibrary(item)
            return
        }
        guard let library else {
            item.library = .notAPaper
            return
        }
        let text = item.text
        if let doi = PDFReferenceEntries.doi(inReferenceEntry: text) {
            item.link = URL(string: "https://doi.org/\(doi)")
            settleLibrary(item)
            await confirmLibrary(item)
            return
        }
        let titles = library.articles.map { (id: $0.id, title: $0.title) }
        let owned = await Task.detached(priority: .userInitiated) {
            titles
                .filter { SlideCitationService.referenceEntry(text, printsTitle: $0.title) }
                .max { $0.title.count < $1.title.count }?
                .id
        }.value
        if let owned {
            item.library = .inLibrary(sourceID: owned)
            return
        }
        let href: String?
        if let known = identified[text] {
            href = known
        } else {
            href = await SlideCitationService.bestMatch(forReferenceEntry: text).map { "https://doi.org/\($0.doi)" }
            identified[text] = href
        }
        guard let href else {
            item.library = .notAPaper
            return
        }
        // A paper Crossref matched is a link for an entry that prints none.
        if item.link == nil { item.link = URL(string: href) }
        settleLibrary(item)
        await confirmLibrary(item)
    }

    /// A paper the in-memory index missed, found by the storage lookup the
    /// other reference cards use.
    private func confirmLibrary(_ item: ReaderReferenceEntryItem) async {
        guard case .absent(let href) = item.library, let library else { return }
        if let id = await library.referenceLibraryStatuses(for: [href])[href]?.sourceID {
            guard case .absent = item.library else { return }
            item.library = .inLibrary(sourceID: id)
        }
    }

    /// "Open": the paper, adding it first when the library lacks it. The add
    /// carries on if the card closes meanwhile, and opens the paper in a new
    /// tab when it lands.
    private func activate(_ item: ReaderReferenceEntryItem) {
        pin()
        switch item.library {
        case .inLibrary(let sourceID):
            close()
            if let link = item.link, library?.isPaywalledWithoutPDF(sourceID) == true {
                WebLinkOpening.open(link, inLibrary: false)
            } else {
                openSource?(sourceID, false)
            }
        case .absent(let href):
            guard let library else { return }
            item.library = .adding
            Task { [weak self] in
                let status = await library.addReferenceToLibrary(href)
                if let sourceID = status.sourceID, status.state == .inLibrary {
                    item.library = .inLibrary(sourceID: sourceID)
                    self?.close()
                    self?.openSource?(sourceID, true)
                } else {
                    item.library = .failed(status.message ?? "The paper could not be added.")
                }
            }
        case .checking, .notAPaper, .adding, .failed:
            break
        }
    }
}

/// A reference entry, as the seam (`ReaderPDFReferencePreview.referenceForEntry`)
/// is asked about it: the source it was read from, when the reader knows it,
/// its number in the reference list when it is numbered, and its text.
struct ReaderReferenceEntryRef: Sendable, Equatable {
    let sourceID: String?
    let number: Int?
    let text: String
}

/// What a citation card shows and can do: the entries a citation names.
@MainActor
final class ReaderReferenceCard {
    let items: [ReaderReferenceEntryItem]
    var activate: (ReaderReferenceEntryItem) -> Void = { _ in }
    var highlight: (ReaderReferenceEntryItem, NSRange, SourceHighlightColor) -> Void = { _, _, _ in }
    /// A press on an entry's words: the card is being used, so it stays.
    var pressed: () -> Void = {}
    var openLink: (URL) -> Void = { _ in }

    init(items: [ReaderReferenceEntryItem]) {
        self.items = items
    }
}

/// One entry of a card.
@MainActor
@Observable
final class ReaderReferenceEntryItem: Identifiable {
    enum Library: Equatable {
        /// Still finding out which paper the entry is.
        case checking
        /// Nothing the card can open: an affiliation, a caption, a work no
        /// catalog vouches for.
        case notAPaper
        case inLibrary(sourceID: String)
        /// A paper the library lacks, by its DOI address.
        case absent(href: String)
        case adding
        case failed(String)
    }

    let id = UUID()
    let number: Int?
    private(set) var text: String
    /// The document page the file's first page is.
    let firstPage: Int
    let sourceID: String?
    var library: Library = .checking
    /// The entry's own address: the DOI or link it prints, what the stored
    /// entry holds, or the paper Crossref matched it to.
    var link: URL?
    /// The entry in a few words: first author, year, title. Read from the words
    /// when the card opens and from the stored entry once it is looked up; with
    /// no title to show, the card shows the words.
    var summary: PaperReferenceSummary?
    /// The highlights on its words.
    var marks: [ReaderReferenceMark] = []
    /// The words selected, with the box they fill.
    var selection: (range: NSRange, rect: CGRect)?
    /// Whether the words are placed on the page, so a highlight of them can be saved.
    var canHighlight = false
    @ObservationIgnored var map: ReferenceTextMap?
    @ObservationIgnored let textHandle = ReaderReferenceTextHandle()

    /// Whether there is anything under the words: an open or add, a state,
    /// or a link.
    var hasFooter: Bool {
        if link != nil { return true }
        switch library {
        case .checking, .notAPaper: return false
        default: return true
        }
    }

    init(number: Int?, text: String, firstPage: Int, sourceID: String?) {
        self.number = number
        self.text = text
        self.firstPage = firstPage
        self.sourceID = sourceID
    }

    /// Shows `whole` in place of the words read off the page. They are no longer the page's
    /// own characters, so a highlight can't be anchored to them.
    func show(_ whole: String) {
        selection = nil
        canHighlight = false
        map = nil
        marks = []
        text = whole
    }
}

/// What a citation card can put on its footer without waiting: the stored
/// entry's link, else the DOI or web address the words print.
enum ReaderReferenceCardSeed {
    static func link(stored: PaperReference?, entryText: String) -> URL? {
        stored?.linkURL ?? ReaderReferenceLink.printed(inReferenceEntry: entryText)
    }
}

/// Reading an address off a reference entry, and saying it in a few words.
enum ReaderReferenceLink {
    /// The address an entry prints: its DOI, else the first web address in it.
    static func printed(inReferenceEntry text: String) -> URL? {
        if let doi = PDFReferenceEntries.doi(inReferenceEntry: text) {
            return URL(string: "https://doi.org/\(doi)")
        }
        guard let range = text.range(of: #"https?://[^\s<>"]+"#, options: .regularExpression) else { return nil }
        var address = String(text[range])
        // The sentence's closing punctuation, and a parenthesis the address did
        // not open, are not the address's.
        while let last = address.last {
            if ".,;:".contains(last) {
                address.removeLast()
            } else if last == ")", address.filter({ $0 == ")" }).count > address.filter({ $0 == "(" }).count {
                address.removeLast()
            } else {
                break
            }
        }
        return URL(string: address)
    }

    /// The address without its scheme: "doi.org/10.1016/j.cell.2020.01.001".
    static func displayText(for url: URL) -> String {
        var text = url.absoluteString
        for prefix in ["https://", "http://"] where text.hasPrefix(prefix) {
            text.removeFirst(prefix.count)
        }
        if text.hasPrefix("www.") { text.removeFirst(4) }
        return text.hasSuffix("/") ? String(text.dropLast()) : text
    }
}

private struct ReaderReferencePreviewCard: View {
    let card: ReaderReferenceCard

    /// Past this many entries (a long range) the card scrolls instead of
    /// growing off the screen.
    private static let tallest: CGFloat = 400

    var body: some View {
        // As tall as its entries, scrolling only past `tallest`.
        ViewThatFits(in: .vertical) {
            entries
            ScrollView { entries }
        }
        .frame(width: 360)
        .frame(maxHeight: Self.tallest)
        .padding(.horizontal, 14)
        .padding(.vertical, 6)
    }

    private var entries: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(card.items.enumerated()), id: \.element.id) { index, item in
                if index > 0 { Divider().opacity(0.6) }
                ReaderReferenceEntryView(item: item, card: card)
                    .padding(.vertical, 10)
            }
        }
    }
}

private struct ReaderReferenceEntryView: View {
    let item: ReaderReferenceEntryItem
    let card: ReaderReferenceCard

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            if let summary = item.summary, let title = summary.title {
                VStack(alignment: .leading, spacing: 4) {
                    if let byline = summary.byline {
                        Text(byline)
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                    }
                    titleText(title)
                }
            } else {
                words(in: NSRange(location: 0, length: (item.text as NSString).length))
            }
            if item.hasFooter {
                footer
                    .font(.caption)
                    .textSelection(.disabled)
            }
        }
    }

    /// The title: the entry's own words on the page when it prints them, so they
    /// can be highlighted as before; a catalog's title it does not print, as text.
    @ViewBuilder
    private func titleText(_ title: String) -> some View {
        let printed = (item.text as NSString).range(of: title, options: [.caseInsensitive, .diacriticInsensitive])
        if printed.location != NSNotFound {
            words(in: printed, font: Self.titleFont)
        } else {
            Text(title)
                .font(.system(size: Self.titleFont.pointSize, weight: .semibold))
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    /// The entry's words in `range` of its text, selectable and highlightable: a
    /// selection and the marks are kept in the whole text's numbering.
    private static let titleFont = NSFont.systemFont(
        ofSize: NSFont.preferredFont(forTextStyle: .callout).pointSize, weight: .semibold)

    private func words(in range: NSRange, font: NSFont = .preferredFont(forTextStyle: .callout)) -> some View {
        let shown = (item.text as NSString).substring(with: range)
        let marks = item.marks.compactMap { mark -> ReaderReferenceMark? in
            let overlap = NSIntersectionRange(mark.range, range)
            guard overlap.length > 0 else { return nil }
            return ReaderReferenceMark(range: NSRange(location: overlap.location - range.location, length: overlap.length), color: mark.color)
        }
        return ZStack(alignment: .topLeading) {
            ReaderReferenceText(
                text: shown,
                marks: marks,
                font: font,
                selectionChanged: { selected in
                    item.selection = selected.map {
                        (range: NSRange(location: $0.0.location + range.location, length: $0.0.length), rect: $0.1)
                    }
                },
                pressed: card.pressed,
                handle: item.textHandle
            )
            .frame(maxWidth: .infinity, alignment: .leading)
            if item.canHighlight, let selection = item.selection {
                ReaderReferenceHighlightBar { color in
                    card.highlight(item, selection.range, color)
                }
                .offset(barOffset(over: selection.rect))
            }
        }
    }

    /// Over the selected words, or under them when they are the card's first
    /// line and there is no room above; kept inside the card's width.
    private func barOffset(over rect: CGRect) -> CGSize {
        let x = min(max(rect.midX - ReaderReferenceHighlightBar.width / 2, 0), 360 - ReaderReferenceHighlightBar.width)
        let above = rect.minY - ReaderReferenceHighlightBar.height - 4
        return CGSize(width: x, height: above >= -8 ? above : rect.maxY + 4)
    }

    private var footer: some View {
        HStack(spacing: 12) {
            action
            Spacer(minLength: 0)
            if let link = item.link {
                Button { card.openLink(link) } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "arrow.up.forward.square")
                            .imageScale(.small)
                        Text(ReaderReferenceLink.displayText(for: link))
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    .foregroundStyle(.secondary)
                }
                .buttonStyle(.hoverWash(cornerRadius: 6, inset: -4))
                .help("Open \(link.absoluteString)")
            }
        }
    }

    /// Add or Open: the entry's one action, a small tinted pill.
    private func pill(_ title: String, systemImage: String) -> some View {
        Button { card.activate(item) } label: {
            Label(title, systemImage: systemImage)
                .labelStyle(.titleAndIcon)
                .fontWeight(.medium)
                .foregroundStyle(Color.accentColor)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(Color.accentColor.opacity(0.14), in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .fixedSize()
    }

    @ViewBuilder
    private var action: some View {
        switch item.library {
        case .checking, .notAPaper:
            EmptyView()
        case .inLibrary:
            pill("Open", systemImage: "arrow.up.right")
        case .absent:
            pill("Add to Library", systemImage: "plus")
        case .adding:
            HStack(spacing: 6) {
                ProgressView().controlSize(.mini)
                Text("Adding…")
            }
            .foregroundStyle(.secondary)
            .fixedSize()
        case .failed(let message):
            Text(message)
                .foregroundStyle(.secondary)
        }
    }
}

private struct ReaderOpensCitedSourceKey: EnvironmentKey {
    static let defaultValue: ((String) -> Void)? = nil
}

extension EnvironmentValues {
    /// How a reader opens the paper a citation names, when not in a tab beside
    /// it: a Source Reader window opens another window.
    var readerOpensCitedSource: ((String) -> Void)? {
        get { self[ReaderOpensCitedSourceKey.self] }
        set { self[ReaderOpensCitedSourceKey.self] = newValue }
    }
}

/// The way from a citation to its paper, for every view in a reader that opens
/// one: a new tab beside what is being read, or what `readerOpensCitedSource`
/// says.
@propertyWrapper
struct ReaderCitedSourceRoute: DynamicProperty {
    @Environment(\.readerOpensCitedSource) private var opensCitedSource
    @Environment(StudioWindowState.self) private var windowState: StudioWindowState?
    @Environment(\.studioPaneGroupID) private var paneGroupID

    var wrappedValue: ReaderCitedSourceRoute { self }

    /// Opens a source by its id; true for one just added.
    @MainActor
    func opener(_ vm: StudioViewModel) -> (String, Bool) -> Void {
        if let opensCitedSource { return { sourceID, _ in opensCitedSource(sourceID) } }
        return { [weak vm, weak windowState = windowState, paneGroupID = paneGroupID] sourceID, justAdded in
            guard let vm else { return }
            let window = windowState ?? vm.activeWindowState
            Task { @MainActor in
                await vm.openCitedSourceInNewTab(sourceID, justAdded: justAdded, inPane: paneGroupID, in: window)
            }
        }
    }
}
