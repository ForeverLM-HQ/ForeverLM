import Foundation

// MARK: - A canvas as a slide deck
//
// Export as PowerPoint: each card on the canvas is one slide, in an order read
// from where the cards are, with the cards under a card (its branches) right
// after it, to any depth. A card the learner hid under another is in its place
// all the same, as a hidden slide: PowerPoint passes over it when presenting
// and keeps it in the deck.
//
// `KnowledgeMapSlides.order` reads the order, `slides` puts the cards' words
// and pictures in it, and `package` writes the parts of a .pptx (Office Open
// XML, ECMA-376). Titles and words are the layout's own placeholders, so the
// deck is edited, restyled and outlined as one made in PowerPoint is.
// Foundation only and pure; the zip and the pictures are the caller's.
//
// Export as HTML Slides: the same deck as one HTML file (`htmlDeck`), where a
// slide stays the page it is, so what moves or can be clicked still does. The
// page that shows it is Web/KnowledgeMap/slide-deck.html.

/// One card as a slide.
struct KnowledgeMapSlide: Equatable, Sendable {
    struct Picture: Equatable, Sendable {
        var data: Data
        /// `png`, `jpeg` or `gif`.
        var format: String
        var width: Double
        var height: Double
    }

    /// A slide's own page and the files it is drawn from, for the HTML deck.
    struct Page: Equatable, Sendable {
        var files: [SiteFile]
        /// The page among them.
        var entry: String
        /// The element that is the slide; nil for the whole page.
        var figureID: String?
    }

    /// A link on a whole slide's picture, for PowerPoint: where it stands, as
    /// parts of the slide from its top left, and the web address it opens.
    struct Link: Equatable, Sendable {
        var box: CGRect
        var url: String
        var name = ""
    }

    var ref: String
    var title: String
    /// Paragraphs, top to bottom.
    var body: [String] = []
    /// Where it comes from: a paper's authors and year, a figure's page.
    var source: String?
    /// The web page of that source.
    var sourceURL: String?
    var picture: Picture?
    var links: [Link] = []
    /// What the speaker says with it (`SlideNotes`), for PowerPoint's own notes.
    var notes: String?
    var isHidden = false
    /// The picture is a slide already, its own title in it: it fills this one,
    /// and the title is kept off the slide, for the outline and VoiceOver.
    var isWhole = false
    var page: Page?
    /// Its picture small, as a JPEG, for the HTML deck's list of all slides.
    var thumbnail: Data?
}

enum KnowledgeMapSlides {
    /// A card's place in the deck.
    struct Place: Equatable, Sendable {
        var ref: String
        /// 1 for a card under no other.
        var level: Int
        var isHidden: Bool
    }

    // MARK: Order

    /// The placed cards the library holds, in the deck's order: rows from the
    /// top of the canvas, left to right within a row, and after each card the
    /// cards under it, top to bottom. A region's cards stay together, at the
    /// region's place. A card is hidden when one above it is closed or folded,
    /// or its region is folded up. A slide's box (the region that holds the
    /// smaller slides under it) comes right after the slide, a level down.
    static func order(
        layout: KnowledgeMapLayout,
        isKnown: (String) -> Bool,
        isSlide: (String) -> Bool,
        cardSize: (String) -> (w: Double, h: Double)
    ) -> [Place] {
        let refs = layout.placements.keys.filter(isKnown).sorted()
        let known = Set(refs)
        var children: [String: [String]] = [:]
        var parent: [String: String] = [:]
        for ref in refs {
            for child in layout.treeChildren(of: ref) where known.contains(child) && parent[child] == nil && child != ref {
                parent[child] = ref
                children[ref, default: []].append(child)
            }
        }

        // The smallest region holding a card's middle, and each region's own.
        var above: [String: String] = [:]
        let standing = KnowledgeMapMembership(layout, cardSize: cardSize)
        for id in layout.regions.keys { above[id] = standing.parent(of: id) }
        func home(of ref: String) -> String? { standing.home(of: ref) }
        func isFoldedUp(_ region: String?) -> Bool {
            var id = region
            var seen: Set<String> = []
            while let at = id, seen.insert(at).inserted {
                if layout.regions[at]?.isCollapsed == true { return true }
                id = above[at]
            }
            return false
        }

        // What stands in each region (nil: the plane itself): cards under no
        // other, and regions.
        var inside: [String?: [String]] = [:]
        for ref in refs where parent[ref] == nil { inside[home(of: ref), default: []].append(ref) }
        let boxes = slideBoxes(layout: layout, refs: refs.filter(isSlide), home: home(of:), above: above, cardSize: cardSize)
        let boxed = Set(boxes.values)
        for id in layout.regions.keys.sorted() where !boxed.contains(id) { inside[above[id], default: []].append(KnowledgeMap.regionRef(id)) }
        func position(_ key: String) -> (x: Double, y: Double) {
            if let id = KnowledgeMap.regionID(fromRef: key) { return layout.regions[id].map { ($0.x, $0.y) } ?? (0, 0) }
            return layout.placements[key].map { ($0.x, $0.y) } ?? (0, 0)
        }

        var out: [Place] = []
        var written: Set<String> = []
        func write(_ ref: String, level: Int, hidden: Bool) {
            guard written.insert(ref).inserted else { return }
            out.append(.init(ref: ref, level: level, isHidden: hidden))
            let spot = layout.placements[ref]
            let shut = hidden || spot?.isClosed == true || spot?.isFolded == true
            for child in children[ref] ?? [] { write(child, level: level + 1, hidden: shut) }
            if let box = boxes[ref] { write(region: box, level: level + 1) }
        }
        func write(region: String?, level: Int = 1) {
            let keys = KnowledgeMapMarkdown.readingOrder(inside[region] ?? [], position: position, rowHeight: KnowledgeMap.cardHeight / 2)
            for key in keys {
                if let id = KnowledgeMap.regionID(fromRef: key) { write(region: id, level: level) } else { write(key, level: level, hidden: isFoldedUp(region)) }
            }
        }
        write(region: nil)
        // A loop of branches has no first card.
        for ref in refs where !written.contains(ref) { write(ref, level: 1, hidden: isFoldedUp(home(of: ref))) }
        return out
    }

    /// The places of `order` that an export of the cards `chosen` takes, in the
    /// deck's order. A chosen card brings the cards under it, unless some of
    /// those are chosen too: then the learner picked which. A chosen card is
    /// never hidden; one that came along is when the canvas hides it.
    static func places(_ order: [Place], chosen: Set<String>) -> [Place] {
        var taken: [Place] = []
        var index = 0
        while index < order.count {
            var place = order[index]
            index += 1
            guard chosen.contains(place.ref) else { continue }
            place.isHidden = false
            taken.append(place)
            let under = order[index...].prefix { $0.level > place.level }
            guard !under.contains(where: { chosen.contains($0.ref) }) else { continue }
            taken += under
            index += under.count
        }
        return taken
    }

    /// Each slide's box, by the slide. A box says whose it is
    /// (`Region.slide`), wherever the two stand. A region that says nothing,
    /// set down by hand or by an assistant, is a slide's box when it stands
    /// right under the slide with smaller slides in it, or slides of any size
    /// when the slide is in a box itself: within half the slide's height of it,
    /// near its left edge, with nothing between. The canvas page reads it the
    /// same way (`slideBoxes` in knowledge-map.js); a region around slides of
    /// the usual size is a group.
    static func slideBoxes(
        layout: KnowledgeMapLayout,
        refs: [String],
        home: (String) -> String?,
        above: [String: String],
        cardSize: (String) -> (w: Double, h: Double)
    ) -> [String: String] {
        let homes = Dictionary(uniqueKeysWithValues: refs.map { ($0, home($0)) })
        var boxes: [String: String] = [:]
        var owned: Set<String> = []
        for (id, region) in layout.regions.sorted(by: { $0.key < $1.key }) {
            guard let slide = region.slide, homes[slide] != nil, boxes[slide] == nil else { continue }
            // A slide set down among its own small slides would be under itself.
            var around = homes[slide] ?? nil
            var seen: Set<String> = []
            while let at = around, at != id, seen.insert(at).inserted {
                around = layout.regions[at]?.slide.flatMap { homes[$0] ?? nil }
            }
            guard around != id else { continue }
            boxes[slide] = id
            owned.insert(id)
        }
        let regions = layout.regions.sorted { ($1.value.w * $1.value.h, $0.key) < ($0.value.w * $0.value.h, $1.key) }
        for (id, region) in regions where region.slide == nil && region.layout == nil && region.notebookID == nil {
            guard let widest = refs.filter({ homes[$0] == .some(.some(id)) }).map({ cardSize($0).w }).max() else { continue }
            let isInBox = above[id].map(owned.contains) ?? false
            let owner = refs.compactMap { ref -> (ref: String, gap: Double)? in
                guard homes[ref] == .some(above[id]), boxes[ref] == nil, let spot = layout.placements[ref] else { return nil }
                let size = cardSize(ref), gap = region.y - (spot.y + size.h)
                guard (-4...max(90, size.h / 2)).contains(gap), abs(region.x - spot.x) <= max(40, size.w / 4),
                      isInBox || widest <= size.w - 1 else { return nil }
                // Between is under the slide's middle: the end of a wide row
                // beside it is not, nor is a box, which has its own slide.
                func isBetween(x: Double, y: Double, w: Double) -> Bool {
                    y >= spot.y + size.h - 4 && y < region.y && x < spot.x + size.w / 2 && x + w > spot.x + size.w / 2
                }
                let slideBetween = refs.contains { other in
                    guard other != ref, homes[other] == .some(above[id]), let at = layout.placements[other] else { return false }
                    return isBetween(x: at.x, y: at.y, w: cardSize(other).w)
                }
                let regionBetween = layout.regions.contains { other, at in
                    other != id && at.slide == nil && !owned.contains(other)
                        && above[other] == above[id] && isBetween(x: at.x, y: at.y, w: at.w)
                }
                guard !slideBetween, !regionBetween else { return nil }
                return (ref, gap)
            }.min { ($0.gap, $0.ref) < ($1.gap, $1.ref) }
            guard let owner else { continue }
            boxes[owner.ref] = id
            owned.insert(id)
        }
        return boxes
    }

    /// The region a card stands in (`KnowledgeMapMembership`). To ask for many
    /// cards, make one membership.
    static func home(of ref: String, in layout: KnowledgeMapLayout, cardSize: (String) -> (w: Double, h: Double)) -> String? {
        KnowledgeMapMembership(layout, cardSize: cardSize).home(of: ref)
    }

    /// The deck: `order`, with each card's words as Copy as Markdown reads
    /// them and its picture, when it has one. With `chosen`, only those cards
    /// and what is under them (`places(_:chosen:)`).
    static func slides(
        layout: KnowledgeMapLayout,
        nodes: [String: KnowledgeMapNode],
        cardSize: (String) -> (w: Double, h: Double),
        chosen: Set<String>? = nil,
        pictures: [String: KnowledgeMapSlide.Picture] = [:],
        notes: (String) -> String? = { _ in nil }
    ) -> [KnowledgeMapSlide] {
        let order = order(layout: layout, isKnown: { nodes[$0] != nil }, isSlide: { nodes[$0]?.slide == true }, cardSize: cardSize)
        return (chosen.map { places(order, chosen: $0) } ?? order).compactMap { place in
            guard let node = nodes[place.ref] else { return nil }
            let entry = KnowledgeMapMarkdown.entry(for: node, link: nil, placement: layout.placements[place.ref])
            var body = entry.quote.map { ["“\($0)”"] } ?? []
            for words in [entry.note, entry.annotation] {
                body += (words ?? "").split(whereSeparator: \.isNewline)
                    .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            }
            // A slide of a site stays the slide it is; its deck's name is not added.
            let isWhole = node.slide == true && pictures[place.ref] != nil
            return KnowledgeMapSlide(
                ref: place.ref, title: entry.title, body: body, source: isWhole ? nil : entry.detail,
                picture: pictures[place.ref], notes: notes(place.ref), isHidden: place.isHidden, isWhole: isWhole
            )
        }
    }

    // MARK: The file

    /// The deck's file name: the canvas's name, as Export as Image names its.
    static func fileName(for canvasName: String, fileExtension: String = "pptx") -> String {
        (CanvasExport.fileName(for: canvasName) as NSString).deletingPathExtension + "." + fileExtension
    }

    // MARK: One HTML file

    /// What stands in slide-deck.html where the deck goes.
    static let htmlDeckMark = "<!--DECK-->"

    /// The deck as one HTML file that needs no other and no network: `template`
    /// (slide-deck.html) with the slides as JSON, and each file they are drawn
    /// from once, however many slides share it. `focus` is the script that
    /// shows one element of a page alone (`LocalSiteServing.figureFocusScript`).
    static func htmlDeck(_ slides: [KnowledgeMapSlide], title: String, template: String, focus: String) throws -> Data {
        struct Entry: Encodable {
            var title: String
            var hidden: Bool
            var entry: String?
            var figure: String?
            var files: [String: Int]?
            var small: Int?
            var body: [String]
            var source: String?
            var sourceURL: String?
            var picture: Int?
            var pictureType: String?
            var whole: Bool
        }
        struct Deck: Encodable {
            var title: String
            var focus: String
            var slides: [Entry]
        }
        guard let mark = template.range(of: htmlDeckMark) else { throw CocoaError(.fileReadCorruptFile) }
        var files: [Data] = []
        var numbers: [String: Int] = [:]
        func number(_ data: Data) -> Int {
            let key = data.sha256Hex
            if let known = numbers[key] { return known }
            files.append(data)
            numbers[key] = files.count - 1
            return files.count - 1
        }
        let entries = slides.map { slide in
            // A slide with its page is that page; its picture is only in the list.
            let picture = slide.page == nil ? slide.picture : nil
            return Entry(
                title: slide.title, hidden: slide.isHidden, entry: slide.page?.entry, figure: slide.page?.figureID,
                files: slide.page.map { page in Dictionary(page.files.map { ($0.path, number($0.data)) }, uniquingKeysWith: { first, _ in first }) },
                small: slide.thumbnail.map(number), body: slide.body, source: slide.source, sourceURL: slide.sourceURL,
                picture: picture.map { number($0.data) }, pictureType: picture.map { "image/" + $0.format }, whole: slide.isWhole
            )
        }
        // "<" is only ever inside a string of the JSON, where this is the same letter.
        let json = String(decoding: try JSONEncoder().encode(Deck(title: title, focus: focus, slides: entries)), as: UTF8.self)
            .replacingOccurrences(of: "<", with: "\\u003c")
        var out = Data(template[..<mark.lowerBound].utf8)
        out.append(Data("<script type=\"application/json\" id=\"deck\">\(json)</script>".utf8))
        for (index, file) in files.enumerated() {
            out.append(Data("\n<script type=\"text/plain\" id=\"f\(index)\">".utf8))
            out.append(file.base64EncodedData())
            out.append(Data("</script>".utf8))
        }
        out.append(Data(template[mark.upperBound...].utf8))
        return out
    }

    /// The parts of the .pptx, by their path in the archive.
    static func package(_ slides: [KnowledgeMapSlide], title: String) -> [(name: String, data: Data)] {
        var parts: [(name: String, data: Data)] = []
        func add(_ name: String, _ xml: String) { parts.append((name, Data((declaration + xml).utf8))) }
        let numbers = slides.indices.map { $0 + 1 }
        // Notes hang from a master of their own, which only a deck with notes has.
        let noted = numbers.filter { slides[$0 - 1].notes?.isEmpty == false }
        let notesMasterID = "rId\(slides.count + 3)"

        add("[Content_Types].xml", """
        <Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">\
        <Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>\
        <Default Extension="xml" ContentType="application/xml"/>\
        <Default Extension="png" ContentType="image/png"/>\
        <Default Extension="jpeg" ContentType="image/jpeg"/>\
        <Default Extension="gif" ContentType="image/gif"/>\
        <Override PartName="/ppt/presentation.xml" ContentType="\(office)presentationml.presentation.main+xml"/>\
        <Override PartName="/ppt/slideMasters/slideMaster1.xml" ContentType="\(office)presentationml.slideMaster+xml"/>\
        \((1...Layout.allCases.count).map { "<Override PartName=\"/ppt/slideLayouts/slideLayout\($0).xml\" ContentType=\"\(office)presentationml.slideLayout+xml\"/>" }.joined())\
        \(numbers.map { "<Override PartName=\"/ppt/slides/slide\($0).xml\" ContentType=\"\(office)presentationml.slide+xml\"/>" }.joined())\
        <Override PartName="/ppt/theme/theme1.xml" ContentType="\(office)theme+xml"/>\
        \(noted.isEmpty ? "" : "<Override PartName=\"/ppt/theme/theme2.xml\" ContentType=\"\(office)theme+xml\"/><Override PartName=\"/ppt/notesMasters/notesMaster1.xml\" ContentType=\"\(office)presentationml.notesMaster+xml\"/>")\
        \(noted.map { "<Override PartName=\"/ppt/notesSlides/notesSlide\($0).xml\" ContentType=\"\(office)presentationml.notesSlide+xml\"/>" }.joined())\
        <Override PartName="/docProps/core.xml" ContentType="application/vnd.openxmlformats-package.core-properties+xml"/>\
        </Types>
        """)
        add("_rels/.rels", relationships([
            ("rId1", "\(relation)/officeDocument", "ppt/presentation.xml"),
            ("rId2", "http://schemas.openxmlformats.org/package/2006/relationships/metadata/core-properties", "docProps/core.xml"),
        ]))
        add("docProps/core.xml", """
        <cp:coreProperties xmlns:cp="http://schemas.openxmlformats.org/package/2006/metadata/core-properties" \
        xmlns:dc="http://purl.org/dc/elements/1.1/"><dc:title>\(escaped(title))</dc:title></cp:coreProperties>
        """)
        add("ppt/presentation.xml", """
        <p:presentation \(namespaces)><p:sldMasterIdLst><p:sldMasterId id="2147483648" r:id="rId1"/></p:sldMasterIdLst>\
        \(noted.isEmpty ? "" : "<p:notesMasterIdLst><p:notesMasterId r:id=\"\(notesMasterID)\"/></p:notesMasterIdLst>")\
        \(slides.isEmpty ? "" : "<p:sldIdLst>" + numbers.map { "<p:sldId id=\"\(255 + $0)\" r:id=\"rId\($0 + 2)\"/>" }.joined() + "</p:sldIdLst>")\
        <p:sldSz cx="\(width)" cy="\(height)"/><p:notesSz cx="\(height)" cy="\(width)"/></p:presentation>
        """)
        var held = [
            ("rId1", "\(relation)/slideMaster", "slideMasters/slideMaster1.xml"),
            ("rId2", "\(relation)/theme", "theme/theme1.xml"),
        ] + numbers.map { ("rId\($0 + 2)", "\(relation)/slide", "slides/slide\($0).xml") }
        if !noted.isEmpty { held.append((notesMasterID, "\(relation)/notesMaster", "notesMasters/notesMaster1.xml")) }
        add("ppt/_rels/presentation.xml.rels", relationships(held))
        add("ppt/theme/theme1.xml", theme)
        if !noted.isEmpty {
            add("ppt/theme/theme2.xml", theme)
            add("ppt/notesMasters/notesMaster1.xml", notesMaster)
            add("ppt/notesMasters/_rels/notesMaster1.xml.rels", relationships([("rId1", "\(relation)/theme", "../theme/theme2.xml")]))
        }
        add("ppt/slideMasters/slideMaster1.xml", master)
        add("ppt/slideMasters/_rels/slideMaster1.xml.rels", relationships(
            (1...Layout.allCases.count).map { ("rId\($0)", "\(relation)/slideLayout", "../slideLayouts/slideLayout\($0).xml") }
                + [("rId\(Layout.allCases.count + 1)", "\(relation)/theme", "../theme/theme1.xml")]
        ))
        for (index, layout) in Layout.allCases.enumerated() {
            add("ppt/slideLayouts/slideLayout\(index + 1).xml", layout.xml)
            add("ppt/slideLayouts/_rels/slideLayout\(index + 1).xml.rels", relationships([
                ("rId1", "\(relation)/slideMaster", "../slideMasters/slideMaster1.xml"),
            ]))
        }
        for (index, slide) in slides.enumerated() {
            let layout = Layout(for: slide)
            add("ppt/slides/slide\(index + 1).xml", xml(for: slide, layout: layout))
            var links = [("rId1", "\(relation)/slideLayout", "../slideLayouts/slideLayout\(layout.number).xml")]
            if let picture = slide.picture {
                links.append(("rId2", "\(relation)/image", "../media/image\(index + 1).\(picture.format)"))
                parts.append(("ppt/media/image\(index + 1).\(picture.format)", picture.data))
            }
            if let notes = slide.notes, !notes.isEmpty {
                links.append(("rId3", "\(relation)/notesSlide", "../notesSlides/notesSlide\(index + 1).xml"))
                add("ppt/notesSlides/notesSlide\(index + 1).xml", notesPage(notes))
                add("ppt/notesSlides/_rels/notesSlide\(index + 1).xml.rels", relationships([
                    ("rId1", "\(relation)/notesMaster", "../notesMasters/notesMaster1.xml"),
                    ("rId2", "\(relation)/slide", "../slides/slide\(index + 1).xml"),
                ]))
            }
            for (number, url) in outsideLinks(of: slide).enumerated() {
                links.append((linkID(number), "\(relation)/hyperlink", escaped(url)))
            }
            add("ppt/slides/_rels/slide\(index + 1).xml.rels", relationships(links))
        }
        return parts
    }

    // MARK: Layouts

    private struct Box { var x: Int, y: Int, w: Int, h: Int }

    /// In English Metric Units, 914,400 to an inch: 13.33 × 7.5 inches.
    private static let width = 12_192_000, height = 6_858_000
    private static let margin = 609_600
    /// Just above the slide, out of view.
    private static let offSlideBox = Box(x: margin, y: -1_219_200, w: width - margin * 2, h: 1_066_800)
    private static let titleBox = Box(x: margin, y: 381_000, w: width - margin * 2, h: 1_066_800)
    private static let sourceBox = Box(x: margin, y: 6_286_500, w: width - margin * 2, h: 342_900)
    private static let content = Box(x: margin, y: 1_600_200, w: width - margin * 2, h: 4_572_000)

    /// The three slides a card makes: its title alone, over its words, or
    /// over a picture with its words beside it.
    private enum Layout: CaseIterable {
        case titleOnly, words, pictureAndWords

        init(for slide: KnowledgeMapSlide) {
            if slide.picture != nil { self = slide.body.isEmpty ? .words : .pictureAndWords } else { self = slide.body.isEmpty ? .titleOnly : .words }
        }

        var number: Int { Layout.allCases.firstIndex(of: self)! + 1 }

        var title: Box {
            self == .titleOnly ? Box(x: margin, y: 2_057_400, w: width - margin * 2, h: 2_743_200) : titleBox
        }

        var body: Box? {
            switch self {
            case .titleOnly: nil
            case .words: content
            case .pictureAndWords: Box(x: 8_077_200, y: content.y, w: width - margin - 8_077_200, h: content.h)
            }
        }

        var xml: String {
            let name = switch self {
            case .titleOnly: "Title Only"
            case .words: "Title and Words"
            case .pictureAndWords: "Picture and Words"
            }
            var shapes = shape(2, "Title", placeholder: "type=\"title\"", box: title, anchor: self == .titleOnly ? "ctr" : nil, size: self == .titleOnly ? 4400 : nil, text: ["Title"])
            if let body { shapes += shape(3, "Words", placeholder: "type=\"body\" idx=\"1\"", box: body, size: self == .pictureAndWords ? 2000 : nil, text: ["Words"]) }
            return "<p:sldLayout \(namespaces) preserve=\"1\"><p:cSld name=\"\(name)\">\(tree(shapes))</p:cSld><p:clrMapOvr><a:masterClrMapping/></p:clrMapOvr></p:sldLayout>"
        }
    }

    /// The web addresses a slide links to, each with an id of its own after the
    /// layout's, the picture's and the notes'.
    private static func outsideLinks(of slide: KnowledgeMapSlide) -> [String] {
        slide.links.map(\.url) + (slide.sourceURL.map { [$0] } ?? [])
    }

    private static func linkID(_ number: Int) -> String { "rId\(number + 4)" }

    private static func xml(for slide: KnowledgeMapSlide, layout: Layout) -> String {
        var shapes = shape(2, "Title", placeholder: "type=\"title\"", box: slide.isWhole ? offSlideBox : nil, text: [slide.title])
        if !slide.body.isEmpty { shapes += shape(3, "Words", placeholder: "type=\"body\" idx=\"1\"", text: slide.body) }
        if let picture = slide.picture {
            let room = layout == .pictureAndWords ? Box(x: content.x, y: content.y, w: 7_162_800, h: content.h)
                : slide.isWhole ? Box(x: 0, y: 0, w: width, h: height) : content
            let scale = min(Double(room.w) / max(picture.width, 1), Double(room.h) / max(picture.height, 1))
            let w = max(Int(picture.width * scale), 1), h = max(Int(picture.height * scale), 1)
            shapes += """
            <p:pic><p:nvPicPr><p:cNvPr id="4" name="Picture" descr="\(escaped(slide.title))"/>\
            <p:cNvPicPr><a:picLocks noChangeAspect="1"/></p:cNvPicPr><p:nvPr/></p:nvPicPr>\
            <p:blipFill><a:blip r:embed="rId2"/><a:stretch><a:fillRect/></a:stretch></p:blipFill>\
            <p:spPr><a:xfrm><a:off x="\(room.x + (room.w - w) / 2)" y="\(room.y + (room.h - h) / 2)"/><a:ext cx="\(w)" cy="\(h)"/></a:xfrm>\
            <a:prstGeom prst="rect"><a:avLst/></a:prstGeom></p:spPr></p:pic>
            """
            // The words are in the picture; over each link lies a clear box that opens it.
            for (number, link) in slide.links.enumerated() {
                func part(_ share: CGFloat, of whole: Int) -> Int { Int((Double(share) * Double(whole)).rounded()) }
                let box = Box(
                    x: room.x + (room.w - w) / 2 + part(link.box.minX, of: w), y: room.y + (room.h - h) / 2 + part(link.box.minY, of: h),
                    w: max(part(link.box.width, of: w), 1), h: max(part(link.box.height, of: h), 1)
                )
                shapes += """
                <p:sp><p:nvSpPr><p:cNvPr id="\(number + 6)" name="Link" descr="\(escaped(link.name))"><a:hlinkClick r:id="\(linkID(number))"/></p:cNvPr><p:cNvSpPr/><p:nvPr/></p:nvSpPr>\
                <p:spPr>\(frame(box))<a:prstGeom prst="rect"><a:avLst/></a:prstGeom>\
                <a:solidFill><a:srgbClr val="FFFFFF"><a:alpha val="0"/></a:srgbClr></a:solidFill><a:ln><a:noFill/></a:ln></p:spPr></p:sp>
                """
            }
        }
        if let source = slide.source, !source.isEmpty {
            let link = slide.sourceURL == nil ? "" : "<a:hlinkClick r:id=\"\(linkID(slide.links.count))\"/>"
            shapes += """
            <p:sp><p:nvSpPr><p:cNvPr id="5" name="Source"/><p:cNvSpPr txBox="1"/><p:nvPr/></p:nvSpPr>\
            <p:spPr>\(frame(sourceBox))<a:prstGeom prst="rect"><a:avLst/></a:prstGeom><a:noFill/></p:spPr>\
            <p:txBody><a:bodyPr wrap="square" anchor="b"><a:normAutofit/></a:bodyPr><a:lstStyle/>\
            <a:p><a:r><a:rPr lang="en-US" sz="1200"><a:solidFill><a:schemeClr val="tx2"/></a:solidFill>\(link)</a:rPr><a:t>\(escaped(source))</a:t></a:r></a:p></p:txBody></p:sp>
            """
        }
        return "<p:sld \(namespaces)\(slide.isHidden ? " show=\"0\"" : "")><p:cSld>\(tree(shapes))</p:cSld><p:clrMapOvr><a:masterClrMapping/></p:clrMapOvr></p:sld>"
    }

    /// A placeholder: on a slide only its words, on a layout or the master
    /// where it stands and how it is set as well.
    private static func shape(_ id: Int, _ name: String, placeholder: String, box: Box? = nil, anchor: String? = nil, size: Int? = nil, text: [String]) -> String {
        let style = size.map { "<a:lstStyle><a:lvl1pPr><a:defRPr sz=\"\($0)\"/></a:lvl1pPr></a:lstStyle>" } ?? "<a:lstStyle/>"
        let lines = text.map { "<a:p><a:r><a:rPr lang=\"en-US\"/><a:t>\(escaped($0))</a:t></a:r></a:p>" }.joined()
        return """
        <p:sp><p:nvSpPr><p:cNvPr id="\(id)" name="\(name)"/><p:cNvSpPr><a:spLocks noGrp="1"/></p:cNvSpPr><p:nvPr><p:ph \(placeholder)/></p:nvPr></p:nvSpPr>\
        <p:spPr>\(box.map(frame) ?? "")</p:spPr>\
        <p:txBody><a:bodyPr\(anchor.map { " anchor=\"\($0)\"" } ?? "")><a:normAutofit/></a:bodyPr>\(style)\(lines)</p:txBody></p:sp>
        """
    }

    private static func frame(_ box: Box) -> String {
        "<a:xfrm><a:off x=\"\(box.x)\" y=\"\(box.y)\"/><a:ext cx=\"\(box.w)\" cy=\"\(box.h)\"/></a:xfrm>"
    }

    private static func tree(_ shapes: String) -> String {
        """
        <p:spTree><p:nvGrpSpPr><p:cNvPr id="1" name=""/><p:cNvGrpSpPr/><p:nvPr/></p:nvGrpSpPr>\
        <p:grpSpPr><a:xfrm><a:off x="0" y="0"/><a:ext cx="0" cy="0"/><a:chOff x="0" y="0"/><a:chExt cx="0" cy="0"/></a:xfrm></p:grpSpPr>\(shapes)</p:spTree>
        """
    }

    private static var master: String {
        let titleStyle = "<a:lvl1pPr algn=\"l\"><a:lnSpc><a:spcPct val=\"95000\"/></a:lnSpc><a:defRPr sz=\"3200\" b=\"1\"><a:solidFill><a:schemeClr val=\"tx1\"/></a:solidFill><a:latin typeface=\"+mj-lt\"/></a:defRPr></a:lvl1pPr>"
        let bodyStyle = "<a:lvl1pPr marL=\"0\" indent=\"0\" algn=\"l\"><a:spcBef><a:spcPts val=\"900\"/></a:spcBef><a:buNone/><a:defRPr sz=\"2400\"><a:solidFill><a:schemeClr val=\"tx1\"/></a:solidFill><a:latin typeface=\"+mn-lt\"/></a:defRPr></a:lvl1pPr>"
        let count = Layout.allCases.count
        return """
        <p:sldMaster \(namespaces)><p:cSld><p:bg><p:bgPr><a:solidFill><a:schemeClr val="bg1"/></a:solidFill><a:effectLst/></p:bgPr></p:bg>\
        \(tree(shape(2, "Title", placeholder: "type=\"title\"", box: titleBox, anchor: "b", text: ["Title"]) + shape(3, "Words", placeholder: "type=\"body\" idx=\"1\"", box: content, text: ["Words"])))</p:cSld>\
        <p:clrMap bg1="lt1" tx1="dk1" bg2="lt2" tx2="dk2" accent1="accent1" accent2="accent2" accent3="accent3" accent4="accent4" accent5="accent5" accent6="accent6" hlink="hlink" folHlink="folHlink"/>\
        <p:sldLayoutIdLst>\((1...count).map { "<p:sldLayoutId id=\"\(2_147_483_648 + $0)\" r:id=\"rId\($0)\"/>" }.joined())</p:sldLayoutIdLst>\
        <p:txStyles><p:titleStyle>\(titleStyle)</p:titleStyle><p:bodyStyle>\(bodyStyle)</p:bodyStyle><p:otherStyle/></p:txStyles></p:sldMaster>
        """
    }

    // MARK: Speaker notes

    /// A notes page is a slide's page stood upright: the slide above, the words
    /// under it.
    private static let notesPictureBox = Box(x: 685_800, y: 1_143_000, w: 5_486_400, h: 3_086_100)
    private static let notesWordsBox = Box(x: 685_800, y: 4_400_550, w: 5_486_400, h: 7_000_000)

    private static func notesPicture(_ box: Box?) -> String {
        """
        <p:sp><p:nvSpPr><p:cNvPr id="2" name="Slide"/><p:cNvSpPr><a:spLocks noGrp="1" noRot="1" noChangeAspect="1"/></p:cNvSpPr>\
        <p:nvPr><p:ph type="sldImg"\(box == nil ? "" : " idx=\"2\"")/></p:nvPr></p:nvSpPr>\
        <p:spPr>\(box.map { frame($0) + "<a:prstGeom prst=\"rect\"><a:avLst/></a:prstGeom>" } ?? "")</p:spPr></p:sp>
        """
    }

    /// A slide's notes in PowerPoint's own notes field, a line a paragraph.
    private static func notesPage(_ notes: String) -> String {
        let lines = notes.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).map(String.init)
        return "<p:notes \(namespaces)><p:cSld>\(tree(notesPicture(nil) + shape(3, "Notes", placeholder: "type=\"body\" idx=\"1\"", text: lines)))</p:cSld><p:clrMapOvr><a:masterClrMapping/></p:clrMapOvr></p:notes>"
    }

    private static var notesMaster: String {
        """
        <p:notesMaster \(namespaces)><p:cSld><p:bg><p:bgPr><a:solidFill><a:schemeClr val="bg1"/></a:solidFill><a:effectLst/></p:bgPr></p:bg>\
        \(tree(notesPicture(notesPictureBox) + shape(3, "Notes", placeholder: "type=\"body\" sz=\"quarter\" idx=\"3\"", box: notesWordsBox, text: ["Notes"])))</p:cSld>\
        <p:clrMap bg1="lt1" tx1="dk1" bg2="lt2" tx2="dk2" accent1="accent1" accent2="accent2" accent3="accent3" accent4="accent4" accent5="accent5" accent6="accent6" hlink="hlink" folHlink="folHlink"/>\
        <p:notesStyle><a:lvl1pPr marL="0" algn="l"><a:defRPr sz="1200"><a:solidFill><a:schemeClr val="tx1"/></a:solidFill><a:latin typeface="+mn-lt"/></a:defRPr></a:lvl1pPr></p:notesStyle></p:notesMaster>
        """
    }

    private static var theme: String {
        func color(_ name: String, _ hex: String) -> String { "<a:\(name)><a:srgbClr val=\"\(hex)\"/></a:\(name)>" }
        let colors = [("dk1", "1D1D1F"), ("lt1", "FFFFFF"), ("dk2", "6E6E73"), ("lt2", "F5F5F7"), ("accent1", "378ADD"), ("accent2", "1D9E75"),
                      ("accent3", "7F77DD"), ("accent4", "D85A30"), ("accent5", "BA7517"), ("accent6", "D4537E"), ("hlink", "378ADD"), ("folHlink", "7F77DD")]
        let font = "<a:latin typeface=\"Arial\"/><a:ea typeface=\"\"/><a:cs typeface=\"\"/>"
        let fill = "<a:solidFill><a:schemeClr val=\"phClr\"/></a:solidFill>"
        let line = "<a:ln w=\"9525\">\(fill)</a:ln>", effect = "<a:effectStyle><a:effectLst/></a:effectStyle>"
        func three(_ part: String) -> String { String(repeating: part, count: 3) }
        return """
        <a:theme xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" name="ForeverLM"><a:themeElements>\
        <a:clrScheme name="ForeverLM">\(colors.map(color).joined())</a:clrScheme>\
        <a:fontScheme name="ForeverLM"><a:majorFont>\(font)</a:majorFont><a:minorFont>\(font)</a:minorFont></a:fontScheme>\
        <a:fmtScheme name="ForeverLM"><a:fillStyleLst>\(three(fill))</a:fillStyleLst><a:lnStyleLst>\(three(line))</a:lnStyleLst>\
        <a:effectStyleLst>\(three(effect))</a:effectStyleLst><a:bgFillStyleLst>\(three(fill))</a:bgFillStyleLst></a:fmtScheme></a:themeElements></a:theme>
        """
    }

    // MARK: XML

    private static let declaration = "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>\n"
    private static let office = "application/vnd.openxmlformats-officedocument."
    private static let relation = "http://schemas.openxmlformats.org/officeDocument/2006/relationships"
    private static let namespaces = "xmlns:a=\"http://schemas.openxmlformats.org/drawingml/2006/main\" xmlns:r=\"\(relation)\" xmlns:p=\"http://schemas.openxmlformats.org/presentationml/2006/main\""

    private static func relationships(_ links: [(id: String, type: String, target: String)]) -> String {
        "<Relationships xmlns=\"http://schemas.openxmlformats.org/package/2006/relationships\">"
            + links.map { "<Relationship Id=\"\($0.id)\" Type=\"\($0.type)\" Target=\"\($0.target)\"\($0.type.hasSuffix("/hyperlink") ? " TargetMode=\"External\"" : "")/>" }.joined()
            + "</Relationships>"
    }

    /// Text inside an element or an attribute, without the control characters
    /// XML cannot hold.
    private static func escaped(_ text: String) -> String {
        var out = ""
        for scalar in text.unicodeScalars {
            switch scalar {
            case "&": out += "&amp;"
            case "<": out += "&lt;"
            case ">": out += "&gt;"
            case "\"": out += "&quot;"
            case "\n", "\t": out += " "
            default: if scalar.value >= 0x20, scalar.value != 0xFFFE, scalar.value != 0xFFFF { out.unicodeScalars.append(scalar) }
            }
        }
        return out
    }
}

// MARK: - The rows under a slide

extension KnowledgeMapLayout {
    /// The color stored for a slide's box, which is never drawn in it.
    static let slideBoxColor = "#888780"

    /// Until build 403 a slide's box was a region with this title and a color,
    /// told from any other region only by where it stood: one a few points off
    /// was drawn as that region (product owner, 2026-12-28). Read here to clean
    /// the canvases that hold one, and nowhere else.
    private static let oldBoxTitle = "Deeper"

    private static func hasOldBoxTitle(_ region: Region) -> Bool {
        region.name == oldBoxTitle || region.name.hasPrefix(oldBoxTitle + ":")
    }

    /// Makes every slide's box say whose it is and hold no name, color or
    /// layout of its own. An old one (`oldBoxTitle`) goes to the slide it
    /// stands under, else to the nearest one above it; with no slide above it,
    /// the region goes. No card moves. Returns whether anything changed.
    @discardableResult
    mutating func tidySlideBoxes(
        isSlide: (String) -> Bool,
        cardSize: (String) -> (w: Double, h: Double),
        at: Double
    ) -> Bool {
        var changed = false
        for (id, region) in regions {
            guard let slide = region.slide else { continue }
            if placements[slide] == nil {
                removeRegion(id, at: at)
                changed = true
            } else if !region.name.isEmpty || region.color != Self.slideBoxColor || region.layout != nil || region.notebookID != nil {
                setSlideBox(id, under: slide, at: at)
                changed = true
            }
        }
        // A box another Mac wrote with an older build has lost its slide.
        func isBlankBox(_ region: Region) -> Bool { region.name.isEmpty && region.color == Self.slideBoxColor && region.layout == nil }
        guard regions.values.contains(where: { $0.slide == nil && (Self.hasOldBoxTitle($0) || isBlankBox($0)) }) else { return changed }

        let slides = placements.keys.filter(isSlide).sorted()
        var homes: [String: String] = [:]
        let standing = KnowledgeMapMembership(self, cardSize: cardSize)
        for ref in placements.keys { homes[ref] = standing.home(of: ref) }
        var above: [String: String] = [:]
        for id in regions.keys { above[id] = standing.parent(of: id) }
        let boxes = KnowledgeMapSlides.slideBoxes(layout: self, refs: slides, home: { homes[$0] }, above: above, cardSize: cardSize)
        var owners = Dictionary(uniqueKeysWithValues: boxes.map { ($0.value, $0.key) })
        var taken = Set(boxes.keys)
        for (id, region) in regions.sorted(by: { ($0.value.y, $0.key) < ($1.value.y, $1.key) })
        where region.slide == nil && region.notebookID == nil && (Self.hasOldBoxTitle(region) || (isBlankBox(region) && owners[id] != nil)) {
            let held = placements.keys.filter { homes[$0] == id }
            // Only slides: a region of notes someone gave that name is theirs.
            guard !held.isEmpty, held.allSatisfy(isSlide) else { continue }
            if owners[id] == nil {
                let nearest = slides.compactMap { ref -> (ref: String, off: Double)? in
                    guard !taken.contains(ref), homes[ref] == above[id], let spot = placements[ref] else { return nil }
                    let size = cardSize(ref)
                    guard spot.y + size.h / 2 < region.y, spot.x < region.x + region.w, spot.x + size.w > region.x else { return nil }
                    return (ref, abs(region.y - spot.y - size.h) + abs(region.x - spot.x))
                }.min { ($0.off, $0.ref) < ($1.off, $1.ref) }
                owners[id] = nearest?.ref
                if let nearest { taken.insert(nearest.ref) }
            }
            if let slide = owners[id] { setSlideBox(id, under: slide, at: at) } else { removeRegion(id, at: at) }
            changed = true
        }
        return changed
    }

    private mutating func setSlideBox(_ id: String, under slide: String, at: Double) {
        guard var region = regions[id] else { return }
        region.slide = slide
        region.name = ""
        region.color = Self.slideBoxColor
        region.layout = nil
        region.notebookID = nil
        region.at = at
        setRegion(id, region)
    }

    /// Puts `refs` in the box under `slide`, small, in rows after the slides it
    /// holds, as dropping them on the slide does, and moves what stood below
    /// down to make room. A slide brings the slides under it. Returns the box's
    /// id; nil when the slide is not on the canvas.
    mutating func putSlides(
        _ refs: [String],
        under slide: String,
        cardSize: (String) -> (w: Double, h: Double),
        newID: () -> String,
        at: Double
    ) -> String? {
        guard let top = placements[slide] else { return nil }
        settleSlideBoxes()
        let standing = KnowledgeMapMembership(self, cardSize: cardSize)
        let owner = cardSize(slide)
        let inset = 50.0, gap = 30.0, under = 60.0
        let moving = Set(refs)
        let id = regions.filter { $0.value.slide == slide }.keys.min() ?? newID()
        let held = regions[id] == nil ? [] : placements.keys.filter {
            !moving.contains($0) && standing.home(of: $0) == id
        }
        var box = regions[id] ?? .init(
            name: "", x: top.x, y: top.y + owner.h + under, w: owner.w, h: 0,
            color: Self.slideBoxColor, at: at, slide: slide
        )
        box.collapsed = nil
        box.at = at
        let old = regions[id]
        let stacks = Stacks(self, standing, moving: moving, into: id, of: slide)
        let around = surroundings(of: slide, box: id, moving: moving, standing)

        // As wide as the slides beside them, else a share of the slide above.
        let width = held.map { cardSize($0).w }.max() ?? (owner.w > 360 ? max(160, (owner.w * 295 / 720).rounded()) : owner.w)
        var bottom = held.map { (placements[$0]?.y ?? box.y) + cardSize($0).h }.max() ?? box.y + under - gap
        // A slide's own box stands under it.
        for inner in regions.values where inner.slide.map(held.contains) == true { bottom = max(bottom, inner.y + inner.h) }
        box.w = max(box.w, owner.w, inset * 2 + width)
        var x = box.x + inset, y = bottom + gap, row = 0.0
        for ref in refs {
            let size = cardSize(ref), height = size.w > 0 ? width * size.h / size.w : width * 9 / 16
            // What is under it, as far as it reaches past the slide.
            let brought = placements[ref].flatMap { spot in stacks.under(ref, at: id, in: self).map { (from: spot, cards: $0.cards, regions: $0.regions) } }
            let inner = (brought?.regions ?? []).compactMap { regions[$0] }
            let from = brought?.from ?? Placement(x: x, y: y, at: at)
            let reach = inner.map { $0.x + $0.w - from.x }.max() ?? 0
            let depth = inner.map { $0.y + $0.h - from.y - size.h }.max() ?? 0
            let across = max(width, reach)
            if x > box.x + inset, x + across > box.x + box.w - inset + 0.5 {
                x = box.x + inset
                y += row + gap
                row = 0
            }
            if let brought {
                let dx = x - from.x, dy = y + height - from.y - size.h
                for card in brought.cards {
                    if let spot = placements[card] { place(card, x: spot.x + dx, y: spot.y + dy, at: at) }
                }
                for region in brought.regions {
                    guard var spot = regions[region] else { continue }
                    spot.x += dx
                    spot.y += dy
                    spot.at = at
                    setRegion(region, spot)
                }
            }
            var placement = placements[ref] ?? Placement(x: x, y: y, at: at)
            placement.x = x
            placement.y = y
            placement.w = width
            placement.h = height
            placement.box = id
            placement.at = at
            setPlacement(ref, placement)
            box.w = max(box.w, x + across + inset - box.x)
            row = max(row, height + max(depth, 0))
            x += across + gap
        }
        box.h = max(box.h, y + row + inset - box.y)

        setRegion(id, box)
        // The next row of slides starts closer under the slide than its box does.
        makeRoom(for: id, was: old, in: stacks, cardSize: cardSize, at: at)
        growRegions(around, over: id, in: stacks, cardSize: cardSize, at: at)
        return id
    }

    /// A region around a slide, with what it holds.
    private struct Surrounding {
        let id: String
        let cards: [String]
        let regions: Set<String>
    }

    /// The regions around `slide`, the innermost first: they grow with the box
    /// `box` under it. What each of them holds now stays in it, also where
    /// making room moves it down.
    private func surroundings(
        of slide: String,
        box id: String,
        moving: Set<String>,
        _ standing: KnowledgeMapMembership
    ) -> [Surrounding] {
        guard let home = standing.home(of: slide), home != id else { return [] }
        // Regions in regions go by the middle the renderer reads.
        let drawn = KnowledgeMapMembership(self)
        var nested: [String: [String]] = [:]
        for inner in regions.keys {
            if let around = drawn.parent(of: inner) { nested[around, default: []].append(inner) }
        }
        return ([home] + regionPath(of: home, drawn).reversed().filter { $0 != id }).map { outer in
            guard regions[outer] != nil else { return Surrounding(id: outer, cards: [], regions: []) }
            let cards = standing.cards(in: outer).filter { !moving.contains($0) }
            var inside: Set<String> = [], waiting = nested[outer] ?? []
            while let next = waiting.popLast() {
                if next != outer, inside.insert(next).inserted { waiting += nested[next] ?? [] }
            }
            return Surrounding(id: outer, cards: cards, regions: inside.union([id]))
        }
    }

    /// Grows the regions around a slide over the box `id` under it, and makes
    /// room for each.
    private mutating func growRegions(
        _ around: [Surrounding],
        over id: String,
        in stacks: Stacks,
        cardSize: (String) -> (w: Double, h: Double),
        at: Double
    ) {
        for held in around {
            let outer = held.id
            guard let was = regions[outer], let inner = regions[id] else { continue }
            var grown = was
            grown.x = min(was.x, inner.x - 50)
            let side = held.cards.compactMap { ref in placements[ref].map { $0.x + cardSize(ref).w } }.max() ?? was.x
            let sides = held.regions.compactMap { regions[$0].map { $0.x + $0.w } }.max() ?? was.x
            grown.w = max(was.x + was.w, max(side, sides) + 50) - grown.x
            let foot = held.cards.compactMap { ref in placements[ref].map { $0.y + cardSize(ref).h } }.max() ?? was.y
            let boxes = held.regions.compactMap { regions[$0].map { $0.y + $0.h } }.max() ?? was.y
            grown.h = max(was.y + was.h, max(foot, boxes) + 50) - was.y
            guard grown != was else { continue }
            grown.at = at
            setRegion(outer, grown)
            makeRoom(for: outer, was: was, in: stacks, cardSize: cardSize, at: at)
        }
    }

    /// A slide with the box under it, laid out from its own top left.
    private struct SlideBlock {
        struct Box {
            let id: String
            let w: Double, h: Double
            let below: [(x: Double, y: Double, block: SlideBlock)]
        }

        let ref: String
        let card: (w: Double, h: Double)
        let box: Box?

        var w: Double { max(card.w, box?.w ?? 0) }
        var h: Double { card.h + (box.map { 60 + $0.h } ?? 0) }
    }

    /// Lays out everything under the slide of the box `id` afresh, at every
    /// depth: rows in the order they are read now, each box about as wide as a
    /// screen for what it holds, and a slide with slides under it larger than
    /// one without. `putSlides` fills a box as wide as its slide from the top,
    /// so a book of hundreds of slides became a column a hundred screens tall.
    /// `collapsed` folds or opens every box in it. False, and nothing changes,
    /// when a box in it is locked or holds anything but slides.
    mutating func tidySlides(
        inBox id: String,
        collapsed: Bool?,
        isSlide: (String) -> Bool,
        cardSize: (String) -> (w: Double, h: Double),
        at: Double
    ) -> Bool {
        guard let old = regions[id], let slide = old.slide, let top = placements[slide] else { return false }
        settleSlideBoxes()
        let standing = KnowledgeMapMembership(self, cardSize: cardSize)
        var held: [String: [String]] = [:]
        for ref in placements.keys {
            if let home = standing.home(of: ref) { held[home, default: []].append(ref) }
        }
        var boxes: [String: String] = [:]
        for (box, region) in regions.sorted(by: { $0.key < $1.key }) {
            if let owner = region.slide, boxes[owner] == nil { boxes[owner] = box }
        }
        guard boxes[slide] == id else { return false }

        // The slides under each slide, as they are read now.
        var below: [String: [String]] = [:]
        var mine: Set<String> = [], waiting = [slide]
        while let ref = waiting.popLast() {
            guard let box = boxes[ref] else { continue }
            // A slide drawn over its own box, or two over each other's, is no stack.
            guard mine.insert(box).inserted, regions[box]?.isLocked != true else { return false }
            let refs = (held[box] ?? []).sorted {
                let a = placements[$0], b = placements[$1]
                return (a?.y ?? 0, a?.x ?? 0, $0) < (b?.y ?? 0, b?.x ?? 0, $1)
            }
            guard !refs.contains(slide), refs.allSatisfy(isSlide) else { return false }
            below[ref] = refs
            waiting += refs
        }
        guard !regionIDsInside(id).contains(where: { !mine.contains($0) }) else { return false }

        let stacks = Stacks(self, standing, moving: [], into: id, of: slide)
        let around = surroundings(of: slide, box: id, moving: Set(below.values.joined()), standing)
        let owner = cardSize(slide)
        let least = owner.w > 360 ? max(160, (owner.w * 295 / 720).rounded()) : owner.w

        /// How many levels of slides are under it.
        func levels(_ ref: String) -> Int { (below[ref] ?? []).map { levels($0) + 1 }.max() ?? 0 }

        func block(_ ref: String, card: (w: Double, h: Double)) -> SlideBlock {
            guard let box = boxes[ref], let refs = below[ref], !refs.isEmpty else { return SlideBlock(ref: ref, card: card, box: nil) }
            let step = min(max(levels(ref) - 1, 0), 2)
            let width = step == 0 ? least : min(max(least, 600), (least * (step == 1 ? 1.5 : 2.25)).rounded())
            let blocks = refs.map { inner -> SlideBlock in
                let size = cardSize(inner)
                return block(inner, card: (width, size.w > 0 ? width * size.h / size.w : width * 9 / 16))
            }
            let inset = 50.0, gap = 30.0, under = 60.0
            let narrow = max(blocks.map(\.w).max() ?? 0, card.w - inset * 2)
            let wide = max(narrow, blocks.reduce(-gap) { $0 + $1.w + gap })
            var best: (cost: Double, w: Double, h: Double, spots: [(x: Double, y: Double)])?
            for share in 0...40 {
                let limit = narrow + (wide - narrow) * Double(share) / 40
                var spots: [(x: Double, y: Double)] = []
                var x = 0.0, y = 0.0, row = 0.0, reach = 0.0
                for inner in blocks {
                    if x > 0, x + inner.w > limit + 0.5 {
                        x = 0
                        y += row + gap
                        row = 0
                    }
                    spots.append((x + inset, y + under))
                    reach = max(reach, x + inner.w)
                    row = max(row, inner.h)
                    x += inner.w + gap
                }
                let w = max(card.w, reach + inset * 2), h = under + y + row + inset
                let cost = max(w, (card.h + under + h) * 1.6)
                if cost < (best?.cost ?? .infinity) - 0.5 { best = (cost, w, h, spots) }
            }
            guard let best else { return SlideBlock(ref: ref, card: card, box: nil) }
            let placed = zip(best.spots, blocks).map { (x: $0.x, y: $0.y, block: $1) }
            return SlideBlock(ref: ref, card: card, box: .init(id: box, w: best.w, h: best.h, below: placed))
        }

        /// Sets the box of `block` down under its slide, whose top left is `x`, `y`.
        func setDown(_ block: SlideBlock, x: Double, y: Double, in layout: inout KnowledgeMapLayout) {
            guard let box = block.box, var region = layout.regions[box.id] else { return }
            region.x = x
            region.y = y + block.card.h + 60
            region.w = box.w
            region.h = box.h
            if let collapsed { region.collapsed = collapsed ? true : nil }
            region.at = at
            layout.setRegion(box.id, region)
            for inner in box.below {
                guard var spot = layout.placements[inner.block.ref] else { continue }
                spot.x = region.x + inner.x
                spot.y = region.y + inner.y
                spot.w = inner.block.card.w
                spot.h = inner.block.card.h
                spot.at = at
                layout.setPlacement(inner.block.ref, spot)
                setDown(inner.block, x: spot.x, y: spot.y, in: &layout)
            }
        }

        let whole = block(slide, card: owner)
        guard whole.box != nil else { return false }
        setDown(whole, x: top.x, y: top.y, in: &self)
        makeRoom(for: id, was: old, in: stacks, cardSize: cardSize, at: at)
        growRegions(around, over: id, in: stacks, cardSize: cardSize, at: at)
        return true
    }

    /// Makes room for the region `id`, which was `was` (nothing for a new one).
    /// What it now runs over below moves down with everything level with it or
    /// lower, so rows stay rows; beside it, the columns on the right move right.
    /// Where it stands on something further left, it moves clear by itself: the
    /// columns on its right once went along each time, and stacks added in a row
    /// next to a wide one pushed the rest half a million points away.
    /// What it ran over before stays. A slide moves with all the slides under it
    /// or not at all, and only among what stands in the same box: slides moved
    /// each by its own height left the stacks that start higher up and reach
    /// down past the region. The canvas page does the same for a drop
    /// (`clearAround` in knowledge-map.js).
    private mutating func makeRoom(
        for id: String,
        was: Region?,
        in stacks: Stacks,
        cardSize: (String) -> (w: Double, h: Double),
        at: Double
    ) {
        typealias Rect = KnowledgeMapArranging.Rect
        /// A stack moves whole, so it is read once and only how far it goes changes.
        struct Block {
            let item: Stacks.Item
            let top: Rect
            let cards: [String], regions: [String]
            let pieces: [Rect]
            let bounds: Rect
            var dx = 0.0, dy = 0.0

            var x: Double { top.x + dx }
            var y: Double { top.y + dy }

            /// The parts that lie on `region`, or within `gap` of it.
            func parts(on region: Region, gap: Double = 16) -> [Rect] {
                let x = region.x - dx, y = region.y - dy
                func isNear(_ part: Rect) -> Bool {
                    part.x < x + region.w + gap && part.x + part.w + gap > x && part.y < y + region.h + gap && part.y + part.h + gap > y
                }
                guard isNear(bounds) else { return [] }
                return pieces.filter(isNear).map { Rect(x: $0.x + dx, y: $0.y + dy, w: $0.w, h: $0.h) }
            }
        }
        func rect(_ item: Stacks.Item) -> Rect? {
            switch item {
            case .card(let ref):
                guard let spot = placements[ref] else { return nil }
                let size = cardSize(ref)
                return Rect(x: spot.x, y: spot.y, w: size.w, h: size.h)
            case .region(let other):
                return regions[other].map { Rect(x: $0.x, y: $0.y, w: $0.w, h: $0.h) }
            }
        }
        let own = stacks.stack(ofRegion: id)
        guard let start = regions[id] else { return }
        var blocks: [Block] = stacks.stacks(at: stacks.level(of: own)).compactMap { item, cards, boxes in
            let pieces = cards.compactMap { rect(.card($0)) } + boxes.compactMap { rect(.region($0)) }
            guard let top = rect(item), let first = pieces.first else { return nil }
            var low = (x: first.x, y: first.y), high = (x: first.x + first.w, y: first.y + first.h)
            for piece in pieces {
                low = (min(low.x, piece.x), min(low.y, piece.y))
                high = (max(high.x, piece.x + piece.w), max(high.y, piece.y + piece.h))
            }
            let bounds = Rect(x: low.x, y: low.y, w: high.x - low.x, h: high.y - low.y)
            return Block(item: item, top: top, cards: cards, regions: boxes, pieces: pieces, bounds: bounds)
        }
        guard let mine = blocks.firstIndex(where: { $0.item == own }) else { return }
        let known = Set(blocks.indices.filter { index in was.map { !blocks[index].parts(on: $0, gap: 0).isEmpty } ?? false })
        for _ in 0..<60 {
            var region = start
            region.x += blocks[mine].dx
            region.y += blocks[mine].dy
            var foot = blocks[mine].y + blocks[mine].top.h
            if case .region = own, let was { foot = was.y + was.h }
            let hits = blocks.indices
                .filter { $0 != mine && !known.contains($0) && !blocks[$0].parts(on: region).isEmpty }
                .sorted { (blocks[$0].y, blocks[$0].x) < (blocks[$1].y, blocks[$1].x) }
            guard let hit = hits.first else { break }
            var dx = 0.0, dy = 0.0
            let moved: [Int]
            if let low = hits.first(where: { blocks[$0].y >= foot - 1 }) {
                let from = blocks[low].y
                dy = region.y + region.h + 60 - from
                moved = blocks.indices.filter { $0 != mine && blocks[$0].y >= from - 1 }
            } else if blocks[hit].x > blocks[mine].x {
                let from = blocks[hit].x
                dx = region.x + region.w + 30 - (blocks[hit].parts(on: region).map(\.x).min() ?? from)
                moved = blocks.indices.filter { blocks[$0].x >= from - 1 }
            } else {
                dx = (blocks[hit].parts(on: region).map { $0.x + $0.w }.max() ?? region.x) + 30 - region.x
                moved = [mine]
            }
            guard dx > 0 || dy > 0 else { break }
            for index in moved {
                blocks[index].dx += dx
                blocks[index].dy += dy
            }
        }
        for block in blocks where block.dx != 0 || block.dy != 0 {
            for ref in block.cards {
                if let spot = placements[ref] { place(ref, x: spot.x + block.dx, y: spot.y + block.dy, at: at) }
            }
            for other in block.regions {
                guard var spot = regions[other] else { continue }
                spot.x += block.dx
                spot.y += block.dy
                spot.at = at
                setRegion(other, spot)
            }
        }
    }

    /// What stands in what on a canvas: a card in the smallest region that holds
    /// its middle, a slide's box with its slide, any other region in the one
    /// around it. Read once, before slides are put under one: a box that has just
    /// grown lies over what is still to move out of its way.
    private struct Stacks {
        enum Item: Hashable {
            case card(String)
            case region(String)
        }

        private var homes: [String: String] = [:]
        private var owners: [String: String] = [:]
        private var parents: [String: String] = [:]
        /// The regions a slide has under it, and what stands right in each region.
        private var owned: [String: [String]] = [:]
        private var within: [String?: [Item]] = [:]

        init(
            _ layout: KnowledgeMapLayout,
            _ standing: KnowledgeMapMembership,
            moving: Set<String>,
            into box: String,
            of slide: String
        ) {
            for ref in layout.placements.keys { homes[ref] = standing.home(of: ref) }
            for (id, region) in layout.regions {
                if let owner = region.slide, layout.placements[owner] != nil { owners[id] = owner } else { parents[id] = standing.parent(of: id) }
            }
            owners[box] = slide
            for ref in moving { homes[ref] = box }
            for (id, owner) in owners { owned[owner, default: []].append(id) }
            for ref in moving.union(layout.placements.keys) { within[homes[ref], default: []].append(.card(ref)) }
            for id in layout.regions.keys where owners[id] == nil { within[parents[id], default: []].append(.region(id)) }
        }

        /// What stands in `level`, each with every card and region in it at any
        /// depth, itself among them.
        func stacks(at level: String?) -> [(item: Item, cards: [String], regions: [String])] {
            var seen: Set<Item> = []
            return (within[level] ?? []).map { item in
                var cards: [String] = [], regions: [String] = [], waiting = [item]
                while let next = waiting.popLast() {
                    guard seen.insert(next).inserted else { continue }
                    switch next {
                    case .card(let ref):
                        cards.append(ref)
                        for box in owned[ref] ?? [] {
                            regions.append(box)
                            // A slide in its own box is a stack in it, not all that is there.
                            if box != level { waiting += within[box] ?? [] }
                        }
                    case .region(let id):
                        regions.append(id)
                        waiting += within[id] ?? []
                    }
                }
                return (item, cards, regions)
            }
        }

        /// The region an item stands in; nil on the canvas itself.
        func level(of item: Item) -> String? {
            switch item {
            case .card(let ref): homes[ref]
            case .region(let id): owners[id].map { homes[$0] } ?? parents[id]
            }
        }

        /// The slide whose box a region is, else the region itself.
        func stack(ofRegion id: String) -> Item { owners[id].map(Item.card) ?? .region(id) }

        /// The slides and boxes under a slide that stands in `level`, at any
        /// depth; nil when it has none.
        func under(_ ref: String, at level: String, in layout: KnowledgeMapLayout) -> (cards: [String], regions: [String])? {
            let regions = layout.regions.keys.filter { stack(holding: .region($0), at: level) == .card(ref) }
            guard !regions.isEmpty else { return nil }
            return (layout.placements.keys.filter { $0 != ref && stack(holding: .card($0), at: level) == .card(ref) }, regions)
        }

        /// What stands in `level` and holds `item`, or is it; nil when `item`
        /// stands nowhere in it.
        func stack(holding item: Item, at level: String?) -> Item? {
            var item = item
            if case .region(let id) = item, let owner = owners[id] { item = .card(owner) }
            var seen: Set<Item> = []
            while seen.insert(item).inserted {
                let around = self.level(of: item)
                if around == level { return item }
                guard let around else { return nil }
                item = owners[around].map(Item.card) ?? .region(around)
            }
            return nil
        }
    }
}

private extension KnowledgeMapLayout.Region {
    func holds(x px: Double, y py: Double) -> Bool { px >= x && px <= x + w && py >= y && py <= y + h }
}

// MARK: - A canvas's picture in the Space

/// What stands for a canvas in the Space's grid: its first cards that are
/// pictures, or, where it has none, a small drawing of how its cards lie.
/// Read from the layout alone, so a canvas need not be open. Pure; the
/// pictures are the caller's.
struct KnowledgeMapCover: Equatable, Sendable {
    /// A card that can be shown as a picture.
    struct Card: Equatable, Sendable {
        var ref: String
        /// The image that lies over the slide, by its image id.
        var cover: String?
    }

    struct Block: Equatable, Sendable {
        var rect: CGRect
        var isIdea: Bool
    }

    struct Line: Equatable, Sendable {
        var from: CGPoint
        var to: CGPoint
    }

    /// The pictures one cover holds: this many, or the first alone.
    static let pictureCount = 4
    /// How many are tried: one may be missing from this Mac.
    private static let cardLimit = 12

    /// In the canvas's reading order, and none that is under another card: a
    /// book's canvas starts with the book's own slide.
    let cards: [Card]
    /// Every card and arrow, for a canvas with no picture to show.
    let blocks: [Block]
    let lines: [Line]

    /// `clips` are the ids of those cut out as pictures: the layout does not
    /// tell a figure cut from a paper from a passage marked in it.
    init(_ layout: KnowledgeMapLayout, clips: Set<String> = []) {
        let pictured = layout.placements.keys.filter { ref in
            guard let item = KnowledgeMap.ItemRef(ref) else { return false }
            switch item.kind {
            case .slide, .picture, .figure, .page: return true
            case .clip: return clips.contains(item.id)
            default: return false
            }
        }
        let branches = Set(layout.edges.values.filter { $0.isTree && layout.placements[$0.from] != nil }.map(\.to))
        let standing = KnowledgeMapMembership(layout)
        func isUnderSlide(_ ref: String) -> Bool {
            var next = standing.home(of: ref)
            var seen: Set<String> = []
            while let id = next, seen.insert(id).inserted {
                if let slide = layout.regions[id]?.slide, layout.placements[slide] != nil { return true }
                next = standing.parent(of: id)
            }
            return false
        }
        let top = pictured.filter { !branches.contains($0) && !isUnderSlide($0) }
        cards = KnowledgeMapMarkdown.readingOrder(
            top.isEmpty ? Array(pictured) : top,
            position: { ref in layout.placements[ref].map { ($0.x, $0.y) } ?? (0, 0) },
            rowHeight: KnowledgeMap.cardHeight / 2
        )
        .prefix(Self.cardLimit)
        .map { Card(ref: $0, cover: layout.placements[$0]?.cover) }

        let rects = layout.placements.mapValues { spot in
            CGRect(
                x: spot.x, y: spot.y, width: spot.w ?? KnowledgeMap.cardWidth,
                height: spot.isFolded ? KnowledgeMap.foldedCardHeight : spot.h ?? KnowledgeMap.cardHeight
            )
        }
        blocks = rects.sorted { $0.key < $1.key }.map { Block(rect: $0.value, isIdea: KnowledgeMap.ItemRef($0.key)?.kind == .idea) }
        lines = layout.edges.sorted { $0.key < $1.key }.compactMap { _, edge in
            guard let from = rects[edge.from], let to = rects[edge.to] else { return nil }
            return Line(from: CGPoint(x: from.midX, y: from.midY), to: CGPoint(x: to.midX, y: to.midY))
        }
    }

    /// The pictures shown of those there are: four, or one. Two or three would
    /// leave a hole.
    static func shown<Picture>(_ pictures: [Picture]) -> [Picture] {
        pictures.count >= pictureCount ? Array(pictures.prefix(pictureCount)) : Array(pictures.prefix(1))
    }
}

// MARK: - What stands in what

/// Which region each card stands in. What is under a slide says so itself
/// (`Placement.box`, `Region.box`), so a stack keeps its own slides wherever it
/// is dropped: a folded one still covers all the room it takes when open, and
/// going by place alone it took in the slides it was let go over, and lost its
/// own to an open stack there (product owner, 2026-12-29). Everything else goes
/// by place: a card stands in the smallest region that holds its middle. So do
/// the slides in a box none of whose cards says so, one from before `box`.
/// The canvas page reads it the same way (`standing` in knowledge-map.js).
///
/// Read once for a layout; make another after a change.
final class KnowledgeMapMembership {
    private let layout: KnowledgeMapLayout
    private let middles: [String: (x: Double, y: Double)]
    /// The boxes whose cards say they stand in them.
    private let filled: Set<String>
    /// The other regions, by the box they stand in (nil: the plane), the
    /// smallest first.
    private let loose: [String?: [(id: String, region: KnowledgeMapLayout.Region)]]
    private var parents: [String: String?] = [:]

    /// `middle` says where a card's middle is; left out, or nil for a card,
    /// it is the point the renderer goes by.
    init(_ layout: KnowledgeMapLayout, middle: (String) -> (x: Double, y: Double)? = { _ in nil }) {
        self.layout = layout
        var middles: [String: (x: Double, y: Double)] = [:]
        middles.reserveCapacity(layout.placements.count)
        for (ref, spot) in layout.placements { middles[ref] = middle(ref) ?? KnowledgeMapModel.regionMiddle(of: spot) }
        self.middles = middles
        let filled = Set(layout.placements.values.compactMap { KnowledgeMapMembership.box($0.box, in: layout) })
        self.filled = filled
        var loose: [String?: [(id: String, region: KnowledgeMapLayout.Region)]] = [:]
        for (id, region) in layout.regions where !filled.contains(id) {
            loose[KnowledgeMapMembership.box(ofRegion: region, in: layout), default: []].append((id: id, region: region))
        }
        self.loose = loose.mapValues { $0.sorted { ($0.region.w * $0.region.h, $0.id) < ($1.region.w * $1.region.h, $1.id) } }
    }

    convenience init(_ layout: KnowledgeMapLayout, cardSize: (String) -> (w: Double, h: Double)) {
        self.init(layout, middle: { ref in
            let size = cardSize(ref)
            return layout.placements[ref].map { (x: $0.x + size.w / 2, y: $0.y + size.h / 2) }
        })
    }

    /// `id`, when it is the box of a slide on the canvas.
    private static func box(_ id: String?, in layout: KnowledgeMapLayout) -> String? {
        guard let id, let slide = layout.regions[id]?.slide, layout.placements[slide] != nil else { return nil }
        return id
    }

    private static func box(ofRegion region: KnowledgeMapLayout.Region, in layout: KnowledgeMapLayout) -> String? {
        region.slide == nil ? box(region.box, in: layout) : nil
    }

    /// The box a card says it stands in.
    func box(of ref: String) -> String? { Self.box(layout.placements[ref]?.box, in: layout) }

    /// Whether a box's cards say they stand in it.
    func isFilled(_ id: String) -> Bool { filled.contains(id) }

    /// The region a card stands in, or nil on the plane itself.
    func home(of ref: String) -> String? {
        guard let at = middles[ref] else { return nil }
        let box = self.box(of: ref)
        return loose[box]?.first { $0.region.holds(x: at.x, y: at.y) }?.id ?? box
    }

    /// The region another stands in, or nil: a slide's box where its slide is.
    func parent(of id: String) -> String? {
        if let known = parents[id] { return known }
        let found = findParent(of: id)
        parents[id] = .some(found)
        return found
    }

    private func findParent(of id: String) -> String? {
        guard let region = layout.regions[id] else { return nil }
        if filled.contains(id), let slide = region.slide {
            // A slide among its own small slides would be in its own box.
            return isUnder(slide, box: id) ? nil : home(of: slide)
        }
        let box = Self.box(ofRegion: region, in: layout)
        return loose[box]?.first { $0.id != id && KnowledgeMapLayout.rect(region, isInside: $0.region) }?.id ?? box
    }

    /// The card, the slide whose box it is in, the slide whose box that one is
    /// in, and so on up.
    private func above(_ ref: String) -> [(ref: String, box: String?)] {
        var out: [(ref: String, box: String?)] = [], seen: Set<String> = [], next: String? = ref
        while let card = next, seen.insert(card).inserted {
            let box = self.box(of: card)
            out.append((ref: card, box: box))
            next = box.flatMap { layout.regions[$0]?.slide }
        }
        return out
    }

    /// Whether a card is in a box, or in one under it.
    func isUnder(_ ref: String, box: String) -> Bool { above(ref).contains { $0.box == box } }

    /// Whether a region holds a card, itself or in what stands in it.
    func region(_ id: String, holds ref: String) -> Bool {
        guard let region = layout.regions[id] else { return false }
        let around = Self.box(ofRegion: region, in: layout), isLoose = !filled.contains(id)
        return above(ref).contains { step in
            if step.box == id { return true }
            guard isLoose, step.box == around, let at = middles[step.ref] else { return false }
            return region.holds(x: at.x, y: at.y)
        }
    }

    /// Every region that holds a card, itself or in what stands in it: those
    /// `region(_:holds:)` says yes for, found in one walk rather than asked
    /// one by one, which on a canvas of thousands of slides took seconds.
    func regions(holding ref: String) -> Set<String> {
        var out: Set<String> = []
        for step in above(ref) {
            if let box = step.box { out.insert(box) }
            guard let at = middles[step.ref] else { continue }
            for one in loose[step.box] ?? [] where one.region.holds(x: at.x, y: at.y) { out.insert(one.id) }
        }
        return out
    }

    /// The cards a region holds (`region(_:holds:)`).
    func cards(in id: String) -> [String] {
        guard layout.regions[id] != nil else { return [] }
        guard filled.contains(id) else { return layout.placements.keys.filter { region(id, holds: $0) } }
        // A box holds what says it stands in it, or in one under it.
        var under: [String: Bool] = [id: true]
        return layout.placements.keys.filter { ref in
            guard let box = box(of: ref) else { return false }
            if let known = under[box] { return known }
            let found = isUnder(ref, box: id)
            under[box] = found
            return found
        }
    }

    /// Whether a card is not drawn, for a folded region that holds it.
    func isFoldedAway(_ ref: String) -> Bool {
        above(ref).contains { step in
            if let box = step.box, layout.regions[box]?.isCollapsed == true { return true }
            guard let at = middles[step.ref] else { return false }
            return loose[step.box]?.contains { $0.region.isCollapsed && $0.region.holds(x: at.x, y: at.y) } == true
        }
    }

    /// The smallest region that `takes` something set down, but no box that is
    /// folded, or folded away.
    func openRegion(where takes: (String, KnowledgeMapLayout.Region) -> Bool) -> String? {
        layout.regions.filter { id, region in
            guard takes(id, region) else { return false }
            return region.slide == nil ? Self.box(ofRegion: region, in: layout).map(isOpen) ?? true : isOpen(id)
        }.min { ($0.value.w * $0.value.h, $0.key) < ($1.value.w * $1.value.h, $1.key) }?.key
    }

    private func isOpen(_ box: String) -> Bool {
        guard let region = layout.regions[box], !region.isCollapsed else { return false }
        return region.slide.map { !isFoldedAway($0) } ?? true
    }
}

extension KnowledgeMapLayout {
    /// Writes down which slide's box each card and region stands in, where it
    /// does not say so yet: everything in a box none of whose cards says it,
    /// and, after a write (`before` is the canvas before it), what that write
    /// moved out of its box or set down in an open one. What the write did not
    /// move stays in its box, whatever was put over it.
    mutating func settleSlideBoxes(since before: KnowledgeMapLayout? = nil, at: Double? = nil) {
        guard regions.values.contains(where: { $0.slide != nil }) else { return }
        fillSlideBoxes(at: at)
        guard let before else { return }

        var standing = KnowledgeMapMembership(self)
        /// The box that a region just set down stands in, itself or in a region in it.
        func boxAt(_ id: String?) -> String? {
            guard let id, let region = regions[id] else { return nil }
            return region.slide != nil ? id : region.box
        }
        func boxOfRegion(_ id: String, _ region: Region) -> String? {
            boxAt(standing.openRegion { $0 != id && Self.rect(region, isInside: $1) })
        }
        func boxOfCard(_ spot: Placement) -> String? {
            let middle = KnowledgeMapModel.regionMiddle(of: spot)
            return boxAt(standing.openRegion { $1.holds(x: middle.x, y: middle.y) })
        }
        /// The box around the box `gone` was, when its slide is off the canvas.
        func outer(_ gone: String) -> String? {
            guard let slide = before.regions[gone]?.slide, let around = before.placements[slide]?.box, regions[around]?.slide != nil else { return nil }
            return around
        }

        for (id, region) in regions where region.slide == nil {
            let was = before.regions[id]
            var found: String?
            if let said = region.box, regions[said]?.slide == nil {
                found = outer(said) ?? boxOfRegion(id, region)
            } else if was == nil || was?.box == region.box, was.map({ ($0.x, $0.y, $0.w, $0.h) != (region.x, region.y, region.w, region.h) }) ?? true {
                if let said = region.box, regions[said]?.holds(x: region.x + region.w / 2, y: region.y + region.h / 2) == true { continue }
                found = boxOfRegion(id, region)
            } else {
                continue
            }
            guard found != region.box else { continue }
            regions[id]?.box = found
            if let at { regions[id]?.at = at }
        }
        standing = KnowledgeMapMembership(self)

        for (ref, spot) in placements {
            let was = before.placements[ref]
            var found: String?
            if let said = spot.box, regions[said]?.slide == nil {
                found = outer(said) ?? boxOfCard(spot)
            } else if was == nil || was?.box == spot.box, was.map({ ($0.x, $0.y) != (spot.x, spot.y) }) ?? true {
                let middle = KnowledgeMapModel.regionMiddle(of: spot)
                if let said = spot.box, regions[said]?.holds(x: middle.x, y: middle.y) == true { continue }
                found = boxOfCard(spot)
            } else {
                continue
            }
            // Never in a box that is under the card itself.
            if let box = found, let slide = regions[box]?.slide, isUnder(slide, ref) { found = nil }
            guard found != spot.box else { continue }
            placements[ref]?.box = found
            if let at { placements[ref]?.at = at }
        }
    }

    /// Everything in a box none of whose cards says it stands there.
    private mutating func fillSlideBoxes(at: Double?) {
        let standing = KnowledgeMapMembership(self)
        let empty = Set(regions.filter { id, region in region.slide.map { placements[$0] != nil } == true && !standing.isFilled(id) }.keys)
        guard !empty.isEmpty else { return }
        var cards: [String: String] = [:], within: [String: String] = [:]
        for ref in placements.keys where standing.box(of: ref) == nil {
            var home = standing.home(of: ref)
            // In a region that stands in the box: the card is in the box too.
            var seen: Set<String> = []
            while let id = home, !empty.contains(id), seen.insert(id).inserted { home = standing.parent(of: id) }
            if let home, empty.contains(home) { cards[ref] = home }
        }
        for (id, region) in regions where region.slide == nil && region.box == nil {
            var home = standing.parent(of: id)
            var seen: Set<String> = []
            while let up = home, !empty.contains(up), seen.insert(up).inserted { home = standing.parent(of: up) }
            if let home, empty.contains(home) { within[id] = home }
        }
        for (ref, box) in cards.sorted(by: { $0.key < $1.key }) {
            guard let slide = regions[box]?.slide, !isUnder(slide, ref) else { continue }
            placements[ref]?.box = box
            if let at { placements[ref]?.at = at }
        }
        for (id, box) in within {
            regions[id]?.box = box
            if let at { regions[id]?.at = at }
        }
    }

    /// Whether a card is `top`, or in a box under it at any depth.
    private func isUnder(_ ref: String, _ top: String) -> Bool {
        var next: String? = ref, seen: Set<String> = []
        while let card = next, seen.insert(card).inserted {
            if card == top { return true }
            next = placements[card]?.box.flatMap { regions[$0]?.slide }
        }
        return false
    }
}
