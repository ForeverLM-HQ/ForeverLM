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

/// One card as a slide.
struct KnowledgeMapSlide: Equatable, Sendable {
    struct Picture: Equatable, Sendable {
        var data: Data
        /// `png`, `jpeg` or `gif`.
        var format: String
        var width: Double
        var height: Double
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
    /// or its region is folded up. A slide's box (the region right under it with
    /// the slides that go deeper) comes right after the slide, a level down.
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
        func home(of ref: String) -> String? {
            guard let spot = layout.placements[ref] else { return nil }
            let size = cardSize(ref)
            let x = spot.x + size.w / 2, y = spot.y + size.h / 2
            return layout.regions
                .filter { x >= $0.value.x && x <= $0.value.x + $0.value.w && y >= $0.value.y && y <= $0.value.y + $0.value.h }
                .min { ($0.value.w * $0.value.h, $0.key) < ($1.value.w * $1.value.h, $1.key) }?.key
        }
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

    /// Each slide's box, by the slide: the region standing right under it with
    /// smaller slides in it, or slides of any size when the slide is in a box
    /// itself. It stands within half the slide's height of it, near its left
    /// edge, with nothing between. The canvas page reads it the same way (`slideBoxes` in
    /// knowledge-map.js); a region around slides of the usual size is a group.
    private static func slideBoxes(
        layout: KnowledgeMapLayout,
        refs: [String],
        home: (String) -> String?,
        above: [String: String],
        cardSize: (String) -> (w: Double, h: Double)
    ) -> [String: String] {
        let homes = Dictionary(uniqueKeysWithValues: refs.map { ($0, home($0)) })
        var boxes: [String: String] = [:]
        var owned: Set<String> = []
        let regions = layout.regions.sorted { ($1.value.w * $1.value.h, $0.key) < ($0.value.w * $0.value.h, $1.key) }
        for (id, region) in regions where region.layout == nil && region.notebookID == nil {
            guard let widest = refs.filter({ homes[$0] == .some(.some(id)) }).map({ cardSize($0).w }).max() else { continue }
            let isDeeper = above[id].map(owned.contains) ?? false
            let owner = refs.compactMap { ref -> (ref: String, gap: Double)? in
                guard homes[ref] == .some(above[id]), boxes[ref] == nil, let spot = layout.placements[ref] else { return nil }
                let size = cardSize(ref), gap = region.y - (spot.y + size.h)
                guard (-4...max(90, size.h / 2)).contains(gap), abs(region.x - spot.x) <= max(40, size.w / 4),
                      isDeeper || widest <= size.w - 1 else { return nil }
                func isBetween(x: Double, y: Double, w: Double) -> Bool {
                    y >= spot.y + size.h - 4 && y < region.y && x < region.x + region.w && x + w > region.x
                }
                let slideBetween = refs.contains { other in
                    guard other != ref, homes[other] == .some(above[id]), let at = layout.placements[other] else { return false }
                    return isBetween(x: at.x, y: at.y, w: cardSize(other).w)
                }
                let regionBetween = layout.regions.contains { other, at in
                    other != id && above[other] == above[id] && isBetween(x: at.x, y: at.y, w: at.w)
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

    /// The deck: `order`, with each card's words as Copy as Markdown reads
    /// them and its picture, when it has one.
    static func slides(
        layout: KnowledgeMapLayout,
        nodes: [String: KnowledgeMapNode],
        cardSize: (String) -> (w: Double, h: Double),
        pictures: [String: KnowledgeMapSlide.Picture] = [:]
    ) -> [KnowledgeMapSlide] {
        order(layout: layout, isKnown: { nodes[$0] != nil }, isSlide: { nodes[$0]?.slide == true }, cardSize: cardSize).compactMap { place in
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
    static func fileName(for canvasName: String) -> String {
        (CanvasExport.fileName(for: canvasName) as NSString).deletingPathExtension + ".pptx"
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
