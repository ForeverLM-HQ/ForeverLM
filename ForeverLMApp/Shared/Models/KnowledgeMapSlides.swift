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

    var ref: String
    var title: String
    /// Paragraphs, top to bottom.
    var body: [String] = []
    /// Where it comes from: a paper's authors and year, a figure's page.
    var source: String?
    var picture: Picture?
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
        for id in layout.regions.keys { above[id] = layout.parentRegionID(of: id) }
        func home(of ref: String) -> String? { Self.home(of: ref, in: layout, cardSize: cardSize) }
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

    /// The smallest region holding a card's middle.
    static func home(of ref: String, in layout: KnowledgeMapLayout, cardSize: (String) -> (w: Double, h: Double)) -> String? {
        guard let spot = layout.placements[ref] else { return nil }
        let size = cardSize(ref)
        let x = spot.x + size.w / 2, y = spot.y + size.h / 2
        return layout.regions
            .filter { x >= $0.value.x && x <= $0.value.x + $0.value.w && y >= $0.value.y && y <= $0.value.y + $0.value.h }
            .min { ($0.value.w * $0.value.h, $0.key) < ($1.value.w * $1.value.h, $1.key) }?.key
    }

    /// The deck: `order`, with each card's words as Copy as Markdown reads
    /// them and its picture, when it has one. With `chosen`, only those cards
    /// and what is under them (`places(_:chosen:)`).
    static func slides(
        layout: KnowledgeMapLayout,
        nodes: [String: KnowledgeMapNode],
        cardSize: (String) -> (w: Double, h: Double),
        chosen: Set<String>? = nil,
        pictures: [String: KnowledgeMapSlide.Picture] = [:]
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
                picture: pictures[place.ref], isHidden: place.isHidden, isWhole: isWhole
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
                small: slide.thumbnail.map(number), body: slide.body, source: slide.source,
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
        \(slides.isEmpty ? "" : "<p:sldIdLst>" + numbers.map { "<p:sldId id=\"\(255 + $0)\" r:id=\"rId\($0 + 2)\"/>" }.joined() + "</p:sldIdLst>")\
        <p:sldSz cx="\(width)" cy="\(height)"/><p:notesSz cx="\(height)" cy="\(width)"/></p:presentation>
        """)
        add("ppt/_rels/presentation.xml.rels", relationships([
            ("rId1", "\(relation)/slideMaster", "slideMasters/slideMaster1.xml"),
            ("rId2", "\(relation)/theme", "theme/theme1.xml"),
        ] + numbers.map { ("rId\($0 + 2)", "\(relation)/slide", "slides/slide\($0).xml") }))
        add("ppt/theme/theme1.xml", theme)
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
        }
        if let source = slide.source, !source.isEmpty {
            shapes += """
            <p:sp><p:nvSpPr><p:cNvPr id="5" name="Source"/><p:cNvSpPr txBox="1"/><p:nvPr/></p:nvSpPr>\
            <p:spPr>\(frame(sourceBox))<a:prstGeom prst="rect"><a:avLst/></a:prstGeom><a:noFill/></p:spPr>\
            <p:txBody><a:bodyPr wrap="square" anchor="b"><a:normAutofit/></a:bodyPr><a:lstStyle/>\
            <a:p><a:r><a:rPr lang="en-US" sz="1200"><a:solidFill><a:schemeClr val="tx2"/></a:solidFill></a:rPr><a:t>\(escaped(source))</a:t></a:r></a:p></p:txBody></p:sp>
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
            + links.map { "<Relationship Id=\"\($0.id)\" Type=\"\($0.type)\" Target=\"\($0.target)\"/>" }.joined()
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
        for ref in placements.keys { homes[ref] = KnowledgeMapSlides.home(of: ref, in: self, cardSize: cardSize) }
        var above: [String: String] = [:]
        for id in regions.keys { above[id] = parentRegionID(of: id) }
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
        let owner = cardSize(slide)
        let inset = 50.0, gap = 30.0, under = 60.0
        let moving = Set(refs)
        let id = regions.filter { $0.value.slide == slide }.keys.min() ?? newID()
        let held = regions[id] == nil ? [] : placements.keys.filter {
            !moving.contains($0) && KnowledgeMapSlides.home(of: $0, in: self, cardSize: cardSize) == id
        }
        var box = regions[id] ?? .init(
            name: "", x: top.x, y: top.y + owner.h + under, w: owner.w, h: 0,
            color: Self.slideBoxColor, at: at, slide: slide
        )
        box.collapsed = nil
        box.at = at
        let old = regions[id]
        let stacks = Stacks(self, moving: moving, into: id, of: slide, cardSize: cardSize)
        let around = surroundings(of: slide, box: id, moving: moving, cardSize: cardSize)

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
        cardSize: (String) -> (w: Double, h: Double)
    ) -> [Surrounding] {
        guard let home = KnowledgeMapSlides.home(of: slide, in: self, cardSize: cardSize), home != id else { return [] }
        return ([home] + regionPath(of: home).reversed().filter { $0 != id }).map { outer in
            guard let region = regions[outer] else { return Surrounding(id: outer, cards: [], regions: []) }
            let cards = placements.filter { ref, spot in
                let size = cardSize(ref)
                return !moving.contains(ref) && region.holds(x: spot.x + size.w / 2, y: spot.y + size.h / 2)
            }.map(\.key)
            return Surrounding(id: outer, cards: cards, regions: Set(regionIDsInside(outer) + [id]))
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
        var held: [String: [String]] = [:]
        for ref in placements.keys {
            if let home = KnowledgeMapSlides.home(of: ref, in: self, cardSize: cardSize) { held[home, default: []].append(ref) }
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

        let stacks = Stacks(self, moving: [], into: id, of: slide, cardSize: cardSize)
        let around = surroundings(of: slide, box: id, moving: Set(below.values.joined()), cardSize: cardSize)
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
        let own = stacks.stack(ofRegion: id)
        let level = stacks.level(of: own)
        var cards: [Stacks.Item: [String]] = [:], boxes: [Stacks.Item: [String]] = [:]
        for ref in placements.keys {
            if let stack = stacks.stack(holding: .card(ref), at: level) { cards[stack, default: []].append(ref) }
        }
        for other in regions.keys {
            if let stack = stacks.stack(holding: .region(other), at: level) { boxes[stack, default: []].append(other) }
        }
        func rect(_ item: Stacks.Item) -> KnowledgeMapArranging.Rect? {
            switch item {
            case .card(let ref): placements[ref].map { KnowledgeMapArranging.Rect(x: $0.x, y: $0.y, w: cardSize(ref).w, h: cardSize(ref).h) }
            case .region(let other): regions[other].map { KnowledgeMapArranging.Rect(x: $0.x, y: $0.y, w: $0.w, h: $0.h) }
            }
        }
        /// The parts of a stack that lie on `region`, or within `gap` of it.
        func parts(of stack: Stacks.Item, on region: Region, gap: Double = 16) -> [KnowledgeMapArranging.Rect] {
            ((cards[stack] ?? []).map(Stacks.Item.card) + (boxes[stack] ?? []).map(Stacks.Item.region)).compactMap { rect($0) }.filter {
                $0.x < region.x + region.w + gap && $0.x + $0.w + gap > region.x
                    && $0.y < region.y + region.h + gap && $0.y + $0.h + gap > region.y
            }
        }
        let all = Set(cards.keys).union(boxes.keys)
        let known = was.map { was in all.filter { !parts(of: $0, on: was, gap: 0).isEmpty } } ?? []
        for _ in 0..<60 {
            guard let region = regions[id], let mine = rect(own) else { return }
            var foot = mine.y + mine.h
            if case .region = own, let was { foot = was.y + was.h }
            let hits = all.subtracting(known).subtracting([own])
                .compactMap { stack in rect(stack).map { (stack: stack, at: $0) } }
                .filter { !parts(of: $0.stack, on: region).isEmpty }
                .sorted { ($0.at.y, $0.at.x) < ($1.at.y, $1.at.x) }
            guard let hit = hits.first else { return }
            var dx = 0.0, dy = 0.0
            let moved: Set<Stacks.Item>
            if let low = hits.first(where: { $0.at.y >= foot - 1 }) {
                dy = region.y + region.h + 60 - low.at.y
                moved = all.filter { $0 != own && (rect($0)?.y ?? -.infinity) >= low.at.y - 1 }
            } else if hit.at.x > mine.x {
                dx = region.x + region.w + 30 - (parts(of: hit.stack, on: region).map(\.x).min() ?? hit.at.x)
                moved = all.filter { (rect($0)?.x ?? -.infinity) >= hit.at.x - 1 }
            } else {
                dx = (parts(of: hit.stack, on: region).map { $0.x + $0.w }.max() ?? region.x) + 30 - region.x
                moved = all.filter { $0 != hit.stack && (rect($0)?.x ?? -.infinity) >= mine.x - 1 }
            }
            guard dx > 0 || dy > 0 else { return }
            for ref in moved.flatMap({ cards[$0] ?? [] }) {
                if let spot = placements[ref] { place(ref, x: spot.x + dx, y: spot.y + dy, at: at) }
            }
            for other in moved.flatMap({ boxes[$0] ?? [] }) {
                guard var spot = regions[other] else { continue }
                spot.x += dx
                spot.y += dy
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

        init(
            _ layout: KnowledgeMapLayout,
            moving: Set<String>,
            into box: String,
            of slide: String,
            cardSize: (String) -> (w: Double, h: Double)
        ) {
            for ref in layout.placements.keys {
                homes[ref] = KnowledgeMapSlides.home(of: ref, in: layout, cardSize: cardSize)
            }
            for (id, region) in layout.regions {
                if let owner = region.slide, layout.placements[owner] != nil { owners[id] = owner } else { parents[id] = layout.parentRegionID(of: id) }
            }
            owners[box] = slide
            for ref in moving { homes[ref] = box }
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
