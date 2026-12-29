import Foundation

// MARK: - What comes onto the Canvas from outside it
//
// The product owner, 2026-10-09: "please do it all", on the checklist against Heptabase's
// whiteboard (docs/heptabase-canvas-parity.md, "Getting things onto the plane"
// and "Nested whiteboards"). This is the Foundation-only half of that work, so
// the macOS unit tests read it as the Mac does: what a pasted line of text is,
// what a dropped file is, the first sentence of an answer, where a card added
// to a canvas that is not open goes, and what moves when a selection is moved
// from one canvas to another. The routes that import and write
// (`StudioViewModel+KnowledgeMapOutside`) and the views (`App/`) sit on it.

enum KnowledgeMapOutside {
    typealias Spot = KnowledgeMapArranging.Spot
    typealias Rect = KnowledgeMapArranging.Rect

    // MARK: A dropped file

    /// What the Canvas does with a file dropped from the Finder, by its
    /// extension.
    enum FileKind: Equatable, Sendable {
        /// A PDF: imported as a paper, then placed as its source card.
        case paper
        /// Markdown or plain text: imported as a text source, then placed.
        case textSource
        /// A picture: kept in the Images library, then placed as a picture card.
        case picture
        /// A Word document. ForeverLM has no importer for one, so it is said
        /// so rather than half-imported.
        case wordDocument
        /// A book (EPUB, Kindle): it comes in as chapters under a book, not as
        /// one card, so the Sources list takes it.
        case book
        case unsupported
    }

    static let pictureExtensions: Set<String> = [
        "png", "jpg", "jpeg", "gif", "heic", "heif", "tif", "tiff", "webp", "bmp",
    ]

    static func fileKind(forExtension raw: String) -> FileKind {
        let ext = raw.lowercased()
        switch ext {
        case "pdf": return .paper
        case "md", "markdown", "txt": return .textSource
        case "docx", "doc": return .wordDocument
        case "epub", "azw", "azw3", "mobi", "prc": return .book
        default: return pictureExtensions.contains(ext) ? .picture : .unsupported
        }
    }

    /// The largest picture the Images library keeps from a drop or a paste, in
    /// bytes (the limit `save_image` applies).
    static let maximumPictureBytes = 20 * 1024 * 1024

    /// What the user is told for a file the Canvas cannot place, one line,
    /// naming the file.
    static func refusal(forFileNamed name: String, kind: FileKind) -> String {
        switch kind {
        case .wordDocument:
            return "\(name): ForeverLM cannot read Word documents yet. Save it as PDF or Markdown and drop that."
        case .book:
            return "\(name): a book comes in as chapters. Add it from Sources, then place what you want."
        default:
            return "\(name): the Canvas takes PDFs, Markdown and text files, and pictures."
        }
    }

    // MARK: A line of text pasted on the Canvas

    /// A card named by an address: `foreverlm://source/<id>`, `doc`, `idea`,
    /// `canvas`, `chat` or `notebook`, as the app writes and reads them
    /// (`StudioEntityLink`, a chat's citation). The running build's own
    /// scheme (`foreverlm-dev`) names the same card.
    struct CardLink: Equatable, Sendable {
        /// `source`, `doc`, `idea`, `canvas`, `chat` or `notebook`, or the kind
        /// of any card a canvas link names.
        let kind: String
        let id: String

        static let kinds: Set<String> = ["source", "doc", "idea", "canvas", "chat", "notebook"]

        init(kind: String, id: String) {
            self.kind = kind
            self.id = id
        }

        /// The card a text is the address of, or nil for any other text: the
        /// whole of the text must be the one address.
        init?(_ text: String, schemes: Set<String> = ["foreverlm"]) {
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, !trimmed.contains(where: \.isWhitespace),
                  let url = URL(string: trimmed) else { return nil }
            // What Copy Link gives a card: its place on a canvas. Pasted on
            // another canvas it is that card.
            if case .canvas(let canvasID, let card)? = StudioEntityLink.parse(url) {
                let item = card.flatMap(KnowledgeMap.ItemRef.init) ?? KnowledgeMap.ItemRef(kind: .canvas, id: canvasID)
                self.kind = item.kind.rawValue
                self.id = item.id
                return
            }
            guard let scheme = url.scheme?.lowercased(), schemes.contains(scheme),
                  let host = url.host?.lowercased() else { return nil }
            // `project` is the address a notebook had before the word changed.
            let kind = host == "project" ? "notebook" : host
            guard Self.kinds.contains(kind),
                  let raw = url.pathComponents.dropFirst().first,
                  let id = raw.removingPercentEncoding?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !id.isEmpty else { return nil }
            self.kind = kind
            self.id = id
        }
    }

    /// Words pasted on the Canvas that are written as one Idea, in words: up
    /// to this many a paste is the Idea's title as it stands; more, and the
    /// first sentence is its title and the whole text its note.
    static let wordsForATitle = 25

    /// The Idea a pasted text makes: its title and, when the text is longer
    /// than a few words, the whole text as its note.
    static func idea(fromPasted text: String) -> (title: String, notes: String?)? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let words = trimmed.split(whereSeparator: \.isWhitespace).count
        if words <= wordsForATitle { return (trimmed, nil) }
        return (firstSentence(of: trimmed, limit: titleLimit), trimmed)
    }

    /// What a text pasted on the Canvas is: addresses to import, cards named
    /// by `foreverlm://` addresses, or words.
    enum Pasted: Equatable, Sendable {
        case links([String])
        case cards([CardLink])
        case words(String)
    }

    /// Reads a pasted text. Every whitespace-separated piece an address to
    /// import (`importableLink`: a web address or a DOI, answering the address
    /// to fetch) makes it `.links`; every piece a card's address, `.cards`;
    /// anything else is `.words`. Nil for no text at all.
    static func classify(
        pasted text: String,
        schemes: Set<String> = ["foreverlm"],
        importableLink: (String) -> String?
    ) -> Pasted? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let pieces = trimmed.split(whereSeparator: \.isWhitespace).map(String.init)
        let cards = pieces.compactMap { CardLink($0, schemes: schemes) }
        if cards.count == pieces.count { return .cards(cards) }
        let links = pieces.compactMap { importableLink($0) }
        if links.count == pieces.count { return .links(links) }
        return .words(trimmed)
    }

    // MARK: The first sentence of an answer

    /// The longest an Idea's title is made from an answer's first sentence.
    static let titleLimit = 120

    /// The first sentence of `markdown` as plain words, at most `limit`
    /// characters: the first line with words in it, without its heading, list
    /// or quote mark, emphasis, links (their text stays) and pictures, up to
    /// the end of its first sentence, cut at a word with "…" when still too
    /// long. Empty when the text has no words.
    static func firstSentence(of markdown: String, limit: Int = titleLimit) -> String {
        for rawLine in markdown.split(whereSeparator: \.isNewline) {
            let line = plainWords(of: String(rawLine))
            guard !line.isEmpty else { continue }
            let sentence = endOfFirstSentence(in: line)
            return cut(sentence, limit: limit)
        }
        return ""
    }

    private static func plainWords(of line: String) -> String {
        var text = line.trimmingCharacters(in: .whitespaces)
        // A fence or a rule is no sentence.
        if text.hasPrefix("```") || text.hasPrefix("~~~") { return "" }
        if text.allSatisfy({ "-*_=# ".contains($0) }) { return "" }
        // Heading, quote and list marks, an ordered list's number.
        while let first = text.first, first == ">" || first == "#" {
            text.removeFirst()
            text = text.trimmingCharacters(in: .whitespaces)
        }
        for mark in ["- ", "* ", "+ "] where text.hasPrefix(mark) {
            text = String(text.dropFirst(mark.count)).trimmingCharacters(in: .whitespaces)
            break
        }
        if let digits = text.firstIndex(where: { !$0.isNumber }), digits > text.startIndex,
           text[digits...].hasPrefix(". ") || text[digits...].hasPrefix(") ") {
            text = String(text[text.index(digits, offsetBy: 2)...]).trimmingCharacters(in: .whitespaces)
        }
        // Pictures vanish, a link keeps its words.
        text = text.replacingOccurrences(of: #"!\[[^\]]*\]\([^)]*\)"#, with: "", options: .regularExpression)
        text = text.replacingOccurrences(of: #"\[([^\]]*)\]\([^)]*\)"#, with: "$1", options: .regularExpression)
        text = text.replacingOccurrences(of: #"\[\^?\d+\]"#, with: "", options: .regularExpression)
        for mark in ["**", "__", "~~", "`", "*"] {
            text = text.replacingOccurrences(of: mark, with: "")
        }
        return text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    /// Up to and including the first full stop, question or exclamation mark
    /// that ends a word and is followed by a space or the line's end. A stop
    /// inside a number or an abbreviation of one letter ("e.g.", "3.5") is not
    /// the end.
    private static func endOfFirstSentence(in line: String) -> String {
        let characters = Array(line)
        for (index, character) in characters.enumerated() where ".?!".contains(character) {
            let next = index + 1 < characters.count ? characters[index + 1] : nil
            guard next == nil || next == " " || next == "\"" || next == "\u{201D}" else { continue }
            if character == ".", index >= 1, index + 1 < characters.count {
                // "e.g. ", "i.e. ", "Fig. 2": a short word before the stop.
                let before = characters[..<index].reversed().prefix { $0.isLetter }
                if before.count == 1 { continue }
                let word = String(before.reversed()).lowercased()
                if ["fig", "figs", "eq", "al", "vs", "etc", "cf", "ca", "no", "dr", "mr", "mrs", "ms", "prof"].contains(word) { continue }
            }
            var end = index + 1
            if end < characters.count, characters[end] == "\"" || characters[end] == "\u{201D}" { end += 1 }
            return String(characters[..<end])
        }
        return line
    }

    private static func cut(_ sentence: String, limit: Int) -> String {
        guard sentence.count > limit else { return sentence }
        let head = sentence.prefix(limit)
        let atWord = sentence[head.endIndex] == " "
            ? Substring(head)
            : head.lastIndex(of: " ").map { head[..<$0] } ?? Substring(head)
        let trimmed = atWord.trimmingCharacters(in: CharacterSet(charactersIn: " ,;:-"))
        return trimmed + "…"
    }

    // MARK: Where cards go on a canvas that is not open

    /// What a layout holds, as rects: the placed cards, each as tall as it is
    /// drawn (`height`), and the regions. Cards in `excluding` are left out.
    static func occupied(in layout: KnowledgeMapLayout, height: (String) -> Double, excluding: Set<String> = []) -> [Rect] {
        layout.placements.filter { !excluding.contains($0.key) }.map {
            Rect(x: $0.value.x, y: $0.value.y, w: KnowledgeMap.cardWidth, h: height($0.key))
        } + layout.regions.values.map { Rect(x: $0.x, y: $0.y, w: $0.w, h: $0.h) }
    }

    /// The bounds of what a layout holds; nil for an empty canvas.
    static func bounds(of rects: [Rect]) -> Rect? {
        guard let minX = rects.map(\.x).min(), let minY = rects.map(\.y).min(),
              let maxX = rects.map({ $0.x + $0.w }).max(), let maxY = rects.map({ $0.y + $0.h }).max() else { return nil }
        return Rect(x: minX, y: minY, w: maxX - minX, h: maxY - minY)
    }

    /// The size of the block `heights` make when laid out as a drop lays them
    /// (`KnowledgeMapArranging.block`), without the margin a region would add.
    static func blockSize(heights: [Double]) -> (w: Double, h: Double) {
        let laid = KnowledgeMapArranging.block(heights: heights, origin: Spot(x: 0, y: 0))
        return (w: laid.frame.w - KnowledgeMapArranging.insetX * 2, h: laid.frame.h - KnowledgeMapArranging.insetY - KnowledgeMapArranging.insetX)
    }

    /// The spots for `refs` set down on `layout` as one block at a free place:
    /// as near `center` as it can be (the middle of the view, when the canvas
    /// is open and showing), else, with no `center` given, just right of what
    /// the canvas holds and level with its top (an empty canvas starts at the
    /// origin), where a later arrival lands beside this one rather than on it.
    /// A ref already placed on the layout is left where it is and not returned:
    /// a canvas holds one card per source.
    static func arrival(
        of refs: [String],
        on layout: KnowledgeMapLayout,
        height: (String) -> Double,
        near center: Spot? = nil
    ) -> [(ref: String, x: Double, y: Double)] {
        var seen: Set<String> = []
        let fresh = refs.filter { layout.placements[$0] == nil && seen.insert($0).inserted }
        guard !fresh.isEmpty else { return [] }
        let heights = fresh.map(height)
        let size = blockSize(heights: heights)
        let taken = occupied(in: layout, height: height)
        let middle: Spot
        if let center {
            middle = center
        } else if let content = bounds(of: taken) {
            middle = Spot(
                x: content.x + content.w + 120 + size.w / 2,
                y: content.y + size.h / 2
            )
        } else {
            middle = Spot(x: size.w / 2, y: size.h / 2)
        }
        let origin = KnowledgeMapArranging.freeOrigin(size: size, near: middle, occupied: taken)
        let laid = KnowledgeMapArranging.block(heights: heights, origin: origin)
        return zip(fresh, laid.spots).map { (ref: $0, x: $1.x, y: $1.y) }
    }

    // MARK: Copying cards (⌘C, ⌘X, ⌘V)

    /// Cards as they were copied off a canvas: where each stood and how it
    /// looked, with everything under a slide, whether it was open or folded.
    /// Pasted, it is all set down as it stood (`paste`).
    struct Copied: Codable, Equatable, Sendable {
        /// What the cards took up on their canvas.
        struct Frame: Codable, Equatable, Sendable {
            var x: Double
            var y: Double
            var w: Double
            var h: Double
        }

        var canvasID: String
        /// The cards that were chosen, without what came along under them.
        var refs: [String]
        /// Only the cards, regions and arrows that were copied.
        var layout: KnowledgeMapLayout
        var frame: Frame
    }

    /// What copying `refs`, or region `regionID` with what is in it, takes off
    /// `layout`: the cards, all slides under them at any depth, the cards a
    /// closed branch hides, a region whose cards all come and that lies among
    /// them, and the arrows between two things that come. Nil when none of it
    /// is on the canvas.
    static func copying(
        _ refs: [String],
        regionID: String? = nil,
        from layout: KnowledgeMapLayout,
        canvasID: String,
        cardSize: (String) -> (w: Double, h: Double)
    ) -> Copied? {
        let standing = KnowledgeMapMembership(layout, cardSize: cardSize)
        var cardsIn: [String: [String]] = [:]
        for ref in layout.placements.keys {
            if let home = standing.home(of: ref) { cardsIn[home, default: []].append(ref) }
        }
        var regionsIn: [String: [String]] = [:]
        var boxes: [String: [String]] = [:]
        for (id, region) in layout.regions {
            if let parent = standing.parent(of: id) { regionsIn[parent, default: []].append(id) }
            if let slide = region.slide { boxes[slide, default: []].append(id) }
        }
        var branches: [String: [String]] = [:]
        for edge in layout.edges.values where edge.isTree { branches[edge.from, default: []].append(edge.to) }

        var cards: Set<String> = [], regions: Set<String> = []
        var nextCards: [String] = [], nextRegions: [String] = []
        func follow() {
            while true {
                if let ref = nextCards.popLast() {
                    guard let placement = layout.placements[ref], cards.insert(ref).inserted else { continue }
                    nextRegions += boxes[ref] ?? []
                    if placement.isClosed || placement.isFolded { nextCards += branches[ref] ?? [] }
                } else if let id = nextRegions.popLast() {
                    guard layout.regions[id] != nil, regions.insert(id).inserted else { continue }
                    nextCards += cardsIn[id] ?? []
                    nextRegions += regionsIn[id] ?? []
                } else {
                    return
                }
            }
        }
        var seen: Set<String> = []
        var chosen = refs.filter { layout.placements[$0] != nil && seen.insert($0).inserted }
        if let regionID, layout.regions[regionID] != nil {
            chosen += (cardsIn[regionID] ?? []).sorted().filter { seen.insert($0).inserted }
            nextRegions.append(regionID)
        }
        nextCards += chosen
        follow()

        func rect(ofCard ref: String) -> Rect {
            let spot = layout.placements[ref]!, size = cardSize(ref)
            return Rect(x: spot.x, y: spot.y, w: size.w, h: size.h)
        }
        func rect(ofRegion id: String) -> Rect {
            let region = layout.regions[id]!
            return Rect(x: region.x, y: region.y, w: region.w, h: region.h)
        }
        func isWhole(_ id: String) -> Bool {
            (cardsIn[id] ?? []).allSatisfy(cards.contains) && (regionsIn[id] ?? []).allSatisfy(isWhole)
        }
        if let around = bounds(of: cards.map(rect(ofCard:)) + regions.map(rect(ofRegion:))) {
            for (id, region) in layout.regions where region.slide == nil && !regions.contains(id) && cardsIn[id] != nil {
                let inside = region.x >= around.x && region.y >= around.y
                    && region.x + region.w <= around.x + around.w && region.y + region.h <= around.y + around.h
                if inside, isWhole(id) { regions.insert(id) }
            }
        }
        guard let frame = bounds(of: cards.map(rect(ofCard:)) + regions.map(rect(ofRegion:))) else { return nil }

        var taken = KnowledgeMapLayout()
        taken.placements = layout.placements.filter { cards.contains($0.key) }
        taken.regions = layout.regions.filter { regions.contains($0.key) }
        let ends = cards.union(regions.map(KnowledgeMap.regionRef))
        taken.edges = layout.edges.filter { ends.contains($0.value.from) && ends.contains($0.value.to) }
        return Copied(canvasID: canvasID, refs: chosen, layout: taken, frame: .init(x: frame.x, y: frame.y, w: frame.w, h: frame.h))
    }

    /// Sets copied cards down on `destination` with their top left at `origin`,
    /// each where it stood beside the others and looking as it did. `names`
    /// gives each card its ref there: its own, or that of a new copy of the
    /// slide; one with no name is left out. The regions and arrows are new
    /// ones, and a pasted region is not locked.
    static func paste(
        _ copied: Copied,
        as names: [String: String],
        into destination: inout KnowledgeMapLayout,
        at origin: Spot,
        newID: (String) -> String,
        stamp: Double
    ) {
        let dx = origin.x - copied.frame.x, dy = origin.y - copied.frame.y
        var ends: [String: String] = [:], boxes: [String: String] = [:], placed: [String] = []
        for (ref, was) in copied.layout.placements {
            guard let name = names[ref], destination.placements[name] == nil else { continue }
            var placement = was
            placement.x += dx
            placement.y += dy
            placement.at = stamp
            // Links given out for the first one go on finding that one.
            if name != ref { placement.was = nil }
            destination.setPlacement(name, placement)
            ends[ref] = name
            placed.append(name)
        }
        guard !ends.isEmpty else { return }
        for (id, was) in copied.layout.regions {
            var region = was
            if let slide = region.slide {
                guard let name = ends[slide] else { continue }
                region.slide = name
            }
            // A notebook has one frame on a canvas.
            if let notebook = region.notebookID, destination.regions.values.contains(where: { $0.notebookID == notebook }) {
                region.notebookID = nil
            }
            region.x += dx
            region.y += dy
            region.at = stamp
            region.locked = nil
            let new = newID("r")
            destination.setRegion(new, region)
            ends[KnowledgeMap.regionRef(id)] = KnowledgeMap.regionRef(new)
            boxes[id] = new
        }
        // What was in a slide's box is in the pasted box; one whose box did not
        // come stands wherever it was set down.
        for name in placed {
            let was = destination.placements[name]?.box
            destination.placements[name]?.box = was.flatMap { boxes[$0] }
        }
        for id in boxes.values {
            let was = destination.regions[id]?.box
            destination.regions[id]?.box = was.flatMap { boxes[$0] }
        }
        for edge in copied.layout.edges.values {
            guard let from = ends[edge.from], let to = ends[edge.to] else { continue }
            var edge = edge
            edge.from = from
            edge.to = to
            edge.at = stamp
            destination.setEdge(newID("e"), edge)
        }
    }

    // MARK: Moving a selection to another canvas

    /// What a move takes with it: the placed cards asked for, the regions
    /// fully inside the bounds of those cards (and the regions nested in
    /// them), and the arrows between two things that move.
    struct Moved: Equatable, Sendable {
        var refs: [String] = []
        var regionIDs: [String] = []
        var edgeIDs: [String] = []

        var isEmpty: Bool { refs.isEmpty }
    }

    /// What moving `refs` off `layout` takes along. Cards that are not placed
    /// there are ignored, as is a card named twice.
    static func moving(_ refs: [String], from layout: KnowledgeMapLayout, height: (String) -> Double) -> Moved {
        var seen: Set<String> = []
        let placed = refs.filter { layout.placements[$0] != nil && seen.insert($0).inserted }
        guard !placed.isEmpty else { return Moved() }
        let cards = placed.map { ref -> Rect in
            let spot = layout.placements[ref]!
            return Rect(x: spot.x, y: spot.y, w: KnowledgeMap.cardWidth, h: height(ref))
        }
        let box = bounds(of: cards)!
        let slack = 0.5
        var regionIDs = Set(layout.regions.filter { _, region in
            region.x >= box.x - slack && region.y >= box.y - slack
                && region.x + region.w <= box.x + box.w + slack && region.y + region.h <= box.y + box.h + slack
        }.keys)
        // A region inside a region that moves moves with it.
        var queue = Array(regionIDs)
        while let next = queue.popLast() {
            for nested in layout.nestedRegionIDs(in: next) where regionIDs.insert(nested).inserted { queue.append(nested) }
        }
        let ends = Set(placed).union(regionIDs.map { "region:" + $0 })
        let edgeIDs = layout.edges.filter { _, edge in ends.contains(edge.from) && ends.contains(edge.to) }.keys.sorted()
        return Moved(refs: placed, regionIDs: regionIDs.sorted(), edgeIDs: edgeIDs)
    }

    /// Writes what `moved` is into `destination`, keeping the cards, regions
    /// and arrows where they are relative to each other, with their top left
    /// at a free place there (the same spot as on the source when the
    /// destination is empty). A card the destination holds already stays where
    /// it is there, and an arrow it already has between the same two ends is
    /// not drawn twice. Every entry is written at `stamp`, so it wins a merge.
    /// Returns the refs now on the destination, the moved ones included.
    @discardableResult
    static func write(
        _ moved: Moved,
        from source: KnowledgeMapLayout,
        into destination: inout KnowledgeMapLayout,
        height: (String) -> Double,
        at stamp: Double
    ) -> [String] {
        guard !moved.isEmpty else { return [] }
        let cards = moved.refs.map { ref -> Rect in
            let spot = source.placements[ref]!
            return Rect(x: spot.x, y: spot.y, w: KnowledgeMap.cardWidth, h: height(ref))
        }
        let regions = moved.regionIDs.compactMap { source.regions[$0] }.map { Rect(x: $0.x, y: $0.y, w: $0.w, h: $0.h) }
        let box = bounds(of: cards + regions)!
        let taken = occupied(in: destination, height: height)
        var dx = 0.0, dy = 0.0
        if let content = bounds(of: taken) {
            let middle = Spot(x: content.x + content.w + 120 + box.w / 2, y: content.y + box.h / 2)
            let origin = KnowledgeMapArranging.freeOrigin(size: (box.w, box.h), near: middle, occupied: taken)
            dx = origin.x - box.x
            dy = origin.y - box.y
        }
        for ref in moved.refs where destination.placements[ref] == nil {
            var placement = source.placements[ref]!
            placement.x += dx
            placement.y += dy
            placement.at = stamp
            destination.placements[ref] = placement
            destination.removed.removeValue(forKey: "p:" + ref)
        }
        for id in moved.regionIDs {
            guard var region = source.regions[id] else { continue }
            region.x += dx
            region.y += dy
            region.at = stamp
            destination.setRegion(id, region)
        }
        for id in moved.edgeIDs {
            guard var edge = source.edges[id] else { continue }
            let drawn = destination.edges.values.contains { $0.from == edge.from && $0.to == edge.to }
            guard !drawn else { continue }
            edge.at = stamp
            destination.setEdge(id, edge)
        }
        return moved.refs
    }

    /// The canvases of `layouts` (by id) that hold `ref`.
    static func canvasIDs(holding ref: String, in layouts: [String: KnowledgeMapLayout]) -> [String] {
        layouts.filter { $0.value.placements[ref] != nil }.map(\.key).sorted()
    }
}

// MARK: - A drop or a paste, as the Canvas's web view reads it

/// What came onto the Canvas from outside it, besides the app's own cards: the
/// Finder's files, pictures (raw, or promised by an app such as Screenshots),
/// chats dragged from a list, addresses and words pasted. The web view
/// (`KnowledgeMapWebView`) fills it from the pasteboard and
/// `StudioViewModel.knowledgeMapOutsideRefs` makes cards of it.
struct KnowledgeMapOutsideDrop: Equatable, Sendable {
    /// A picture as bytes, from the pasteboard or a promised file, with the
    /// name it should be kept under.
    struct Picture: Equatable, Sendable {
        var data: Data
        var name: String
    }

    var fileURLs: [URL] = []
    var pictures: [Picture] = []
    /// Review sessions (chats) dragged from a list: `chat:<id>` cards.
    var chatIDs: [String] = []
    /// Web addresses and DOIs, each imported as a source.
    var links: [String] = []
    /// Cards named by a `foreverlm://` address that the drop fields above do
    /// not already carry (an Idea, a canvas or a chat), as item refs.
    var cardRefs: [String] = []
    /// Words pasted: written as an Idea at the middle of the view.
    var text: String?
    /// A folder the web view had promised files delivered into; removed when
    /// the import is done.
    var stagingDirectory: URL?

    var isEmpty: Bool {
        fileURLs.isEmpty && pictures.isEmpty && chatIDs.isEmpty && links.isEmpty && cardRefs.isEmpty
            && (text?.isEmpty ?? true)
    }

    /// Takes the notebooks out of `cardRefs` (`notebook:<id>`) and returns
    /// their ids: a notebook is set down by the drop the app's own notebook
    /// drags use (its sources and what it made inside a frame), not as a card.
    mutating func takeNotebookIDs() -> [String] {
        let prefix = "notebook:"
        let ids = cardRefs.filter { $0.hasPrefix(prefix) }.map { String($0.dropFirst(prefix.count)) }
        cardRefs.removeAll { $0.hasPrefix(prefix) }
        return ids
    }

    /// What a pasted text adds: the addresses to import, the cards it names,
    /// or the words as an Idea. `schemes` are the URL schemes the running
    /// build reads as its own.
    mutating func add(pastedText text: String, schemes: Set<String>, importableLink: (String) -> String?) {
        switch KnowledgeMapOutside.classify(pasted: text, schemes: schemes, importableLink: importableLink) {
        case .links(let addresses): links.append(contentsOf: addresses)
        case .cards(let named): cardRefs.append(contentsOf: named.map { "\($0.kind):\($0.id)" })
        case .words(let words): self.text = words
        case nil: break
        }
    }
}
