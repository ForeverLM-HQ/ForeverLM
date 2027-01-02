import Foundation
import Testing
@testable import ForeverLM

/// Export as PowerPoint: the order of the slides, and the ones hidden.
@Suite("Map: a canvas as slides")
struct KnowledgeMapSlidesTests {
    /// Two loose cards in a row, a third under them; a › a2, a1 (closed) › a11.
    private static func deck() -> KnowledgeMapLayout {
        var layout = KnowledgeMapLayout()
        for (ref, x, y) in [("b", 400.0, 10.0), ("a", 0, 0), ("c", 0, 500), ("a2", 300, 200), ("a1", 300, 60), ("a11", 600, 60)] {
            layout.place("idea:" + ref, x: x, y: y, at: 1)
        }
        for (from, to) in [("a", "a2"), ("a", "a1"), ("a1", "a11")] {
            layout.setEdge(from + to, .init(from: "idea:" + from, to: "idea:" + to, label: "", at: 1, tree: true))
        }
        layout.placements["idea:a1"]?.closed = true
        return layout
    }

    @Test("A card's own cards follow it, rows read left to right, and what is hidden is in its place as a hidden slide")
    func order() {
        let places = KnowledgeMapSlides.order(layout: Self.deck(), isKnown: { _ in true }, isSlide: { _ in false }, cardSize: { _ in (240, 120) })
        #expect(places.map(\.ref) == ["a", "a1", "a11", "a2", "b", "c"].map { "idea:" + $0 })
        #expect(places.map(\.level) == [1, 2, 3, 2, 1, 1])
        #expect(places.filter(\.isHidden).map(\.ref) == ["idea:a11"])
    }

    @Test("The slides in the box under a slide come right after it, a level down, hidden while the box is folded; a group's do not")
    func slideBoxes() {
        var layout = KnowledgeMapLayout()
        var widths: [String: Double] = [:]
        for (ref, x, y, w) in [("a", 0.0, 0.0, 720.0), ("b", 750, 0, 720), ("a1", 50, 525, 295), ("a2", 375, 525, 295), ("a11", 100, 811, 295), ("c", 0, 1500, 720)] {
            layout.place(ref, x: x, y: y, at: 1)
            widths[ref] = w
        }
        layout.setRegion("box", .init(name: "Box", x: 0, y: 465, w: 720, h: 640, color: "#1D9E75", at: 1, collapsed: true))
        layout.setRegion("inner", .init(name: "Inner", x: 50, y: 751, w: 395, h: 276, color: "#1D9E75", at: 1))
        layout.setRegion("group", .init(name: "Methods", x: -20, y: 1440, w: 760, h: 500, color: "#378ADD", at: 1))
        let places = KnowledgeMapSlides.order(
            layout: layout, isKnown: { _ in true }, isSlide: { _ in true },
            cardSize: { ref in (widths[ref] ?? 0, (widths[ref] ?? 0) * 9 / 16) }
        )
        #expect(places.map(\.ref) == ["a", "a1", "a11", "a2", "b", "c"])
        #expect(places.map(\.level) == [1, 2, 3, 2, 1, 1])
        #expect(places.filter(\.isHidden).map(\.ref) == ["a1", "a11", "a2"])
    }

    @Test("A box set down a little lower or to the side is still its slide's; one far below, or past another slide or region, is not")
    func looseSlideBoxes() {
        func levels(boxY: Double, x: Double = 0, between: Bool = false) -> [Int] {
            var layout = KnowledgeMapLayout()
            layout.place("a", x: 0, y: 0, at: 1)
            layout.place("a1", x: x + 50, y: boxY + 60, at: 1)
            layout.setRegion("box", .init(name: "Box", x: x, y: boxY, w: 2345, h: 276, color: "#1D9E75", at: 1))
            if between { layout.setRegion("other", .init(name: "Methods", x: 0, y: 420, w: 720, h: 80, color: "#378ADD", at: 1)) }
            return KnowledgeMapSlides.order(
                layout: layout, isKnown: { _ in true }, isSlide: { _ in true },
                cardSize: { ref in ref == "a" ? (720, 405) : (295, 166) }
            ).map(\.level)
        }
        #expect(levels(boxY: 498) == [1, 2])
        #expect(levels(boxY: 600, x: 120) == [1, 2])
        #expect(levels(boxY: 700) == [1, 1])
        #expect(levels(boxY: 498, x: 300) == [1, 1])
        #expect(levels(boxY: 510, between: true) == [1, 1])
    }

    /// A slide 720 wide or, under another, 295; every card here is a slide.
    private static func size(in layout: KnowledgeMapLayout) -> (String) -> (w: Double, h: Double) {
        { ref in
            let w = layout.placements[ref]?.w ?? 720
            return (w, w * 9 / 16)
        }
    }

    private static func place(_ spots: [(String, Double, Double, Double)]) -> KnowledgeMapLayout {
        var layout = KnowledgeMapLayout()
        for (ref, x, y, w) in spots { layout.setPlacement(ref, .init(x: x, y: y, at: 1, w: w)) }
        return layout
    }

    /// The canvas the title showed on: the folded box of a slide on the left is
    /// so wide that it ends 5 points under the slide beside it.
    @Test("A box with the old title and color loses both and is its slide's, also beside the end of a wide folded box; no card moves")
    func oldBoxes() {
        var layout = Self.place([("left", 1730, 646, 720), ("k1", 1780, 1171, 295), ("why", 4070, 670, 720), ("w1", 4120, 1240, 295), ("far", 9000, 0, 720), ("f1", 9100, 1660, 295)])
        layout.setRegion("k", .init(name: "Deeper: left", x: 1730, y: 1111, w: 2345, h: 276, color: "#1D9E75", at: 1, collapsed: true))
        layout.setRegion("w", .init(name: "Deeper: right", x: 4070, y: 1145, w: 1300, h: 2792, color: "#D4537E", at: 1))
        layout.setRegion("f", .init(name: "Deeper", x: 9050, y: 1600, w: 720, h: 276, color: "#1D9E75", at: 1))
        layout.setRegion("mine", .init(name: "Methods", x: -900, y: 0, w: 400, h: 300, color: "#378ADD", at: 1))
        let cards = layout.placements
        let size = Self.size(in: layout)
        let cleaned = layout.tidySlideBoxes(isSlide: { _ in true }, cardSize: size, at: 2)
        #expect(cleaned)
        #expect(["k", "w", "f"].map { layout.regions[$0]?.slide } == ["left", "why", "far"])
        #expect(["k", "w", "f"].allSatisfy { layout.regions[$0]?.name == "" && layout.regions[$0]?.color == KnowledgeMapLayout.slideBoxColor })
        #expect(layout.regions["k"]?.isCollapsed == true)
        #expect(layout.regions["mine"]?.name == "Methods" && layout.regions["mine"]?.slide == nil)
        #expect(layout.placements == cards)
        // Nothing left to do, so nothing is written again.
        let again = layout.tidySlideBoxes(isSlide: { _ in true }, cardSize: size, at: 3)
        #expect(!again)
        // A name or a color written on it does not stay.
        layout.regions["w"]?.name = "Supporting slides"
        layout.regions["w"]?.color = "#D4537E"
        layout.tidySlideBoxes(isSlide: { _ in true }, cardSize: size, at: 4)
        #expect(layout.regions["w"]?.name == "" && layout.regions["w"]?.color == KnowledgeMapLayout.slideBoxColor)
        // An older build on another Mac drops the slide it does not know.
        layout.regions["w"]?.slide = nil
        layout.tidySlideBoxes(isSlide: { _ in true }, cardSize: size, at: 5)
        #expect(layout.regions["w"]?.slide == "why")
        // The slide off the canvas, its box goes and the slides in it stay.
        layout.unplace("why", at: 6)
        #expect(layout.regions["w"] == nil && layout.placements["w1"] != nil)
    }

    @Test("A box is its slide's wherever the two stand")
    func boxFarFromItsSlide() {
        var layout = Self.place([("a", 0, 0, 720), ("b", 800, 0, 720), ("a1", 850, 525, 295)])
        layout.setRegion("box", .init(name: "", x: 800, y: 465, w: 720, h: 276, color: "#888780", at: 1, slide: "a"))
        let places = KnowledgeMapSlides.order(layout: layout, isKnown: { _ in true }, isSlide: { _ in true }, cardSize: Self.size(in: layout))
        #expect(places.map(\.ref) == ["a", "a1", "b"])
        #expect(places.map(\.level) == [1, 2, 1])
        #expect(layout.regionTitle("box") { $0.uppercased() } == "Under “A”")
    }

    @Test("Slides put under a slide are small, in rows after the ones there, and what stood below moves down in its row")
    func putSlidesUnder() throws {
        var layout = Self.place([("a", 0, 0, 720), ("b", 750, 0, 720), ("c", 0, 500, 720), ("d", 750, 500, 720)])
        for ref in ["a1", "a2", "a3"] { layout.setPlacement(ref, .init(x: 5000, y: 0, at: 1, w: 720)) }
        var size = Self.size(in: layout)
        let first = layout.putSlides(["a1"], under: "a", cardSize: size, newID: { "new" }, at: 2)
        size = Self.size(in: layout)
        let second = layout.putSlides(["a2", "a3"], under: "a", cardSize: size, newID: { "other" }, at: 3)
        #expect(first == "new" && second == "new")
        size = Self.size(in: layout)
        let places = KnowledgeMapSlides.order(layout: layout, isKnown: { _ in true }, isSlide: { _ in true }, cardSize: size)
        #expect(places.map(\.ref) == ["a", "a1", "a2", "a3", "b", "c", "d"])
        #expect(["a1", "a2", "a3"].allSatisfy { layout.placements[$0]?.w == 295 })
        let box = try #require(layout.regions["new"])
        #expect(box.slide == "a" && box.name.isEmpty)
        #expect(layout.placements["c"].map { $0.y >= box.y + box.h } == true)
        #expect(layout.placements["c"]?.y == layout.placements["d"]?.y)
        #expect(layout.placements["b"]?.y == 0)
    }

    @Test("A box three levels down makes every box over it longer, with the slides it moves down still in theirs")
    func putSlidesDeep() throws {
        var layout = Self.place([("a", 0, 0, 720), ("z", 0, 500, 720)])
        for (index, step) in [("a", ["a1", "a2", "a3"]), ("a1", ["b1", "b2"]), ("a2", ["c1"]), ("b1", ["d1", "d2"])].enumerated() {
            for ref in step.1 { layout.setPlacement(ref, .init(x: 9000, y: 0, at: 1, w: 720)) }
            _ = layout.putSlides(step.1, under: step.0, cardSize: Self.size(in: layout), newID: { "under-" + step.0 }, at: Double(index + 2))
        }
        let size = Self.size(in: layout)
        for (slide, below) in [("a", ["a1", "a2", "a3"]), ("a1", ["b1", "b2"]), ("a2", ["c1"]), ("b1", ["d1", "d2"])] {
            let box = try #require(layout.regions["under-" + slide])
            for ref in below {
                let spot = try #require(layout.placements[ref])
                #expect(spot.x >= box.x && spot.y >= box.y && spot.x + size(ref).w <= box.x + box.w && spot.y + size(ref).h <= box.y + box.h, "\(ref) under \(slide)")
                if let inner = layout.regions["under-" + ref] {
                    #expect(inner.y >= box.y && inner.y + inner.h <= box.y + box.h && inner.x + inner.w <= box.x + box.w, "the box under \(ref)")
                }
            }
        }
        let refs = layout.placements.keys.sorted()
        for (index, a) in refs.enumerated() {
            for b in refs[(index + 1)...] {
                let p = try #require(layout.placements[a]), q = try #require(layout.placements[b])
                #expect(p.x + size(a).w <= q.x || q.x + size(b).w <= p.x || p.y + size(a).h <= q.y || q.y + size(b).h <= p.y, "\(a) and \(b)")
            }
        }
        let first = try #require(layout.regions["under-a"]), last = try #require(layout.placements["z"])
        #expect(last.y >= first.y + first.h)
    }

    @Test("Tidying a large stack makes it about as wide as it is tall, keeps every slide in its box and in its order, and folds every level")
    func tidySlides() throws {
        var layout = Self.place([("a", 0, 0, 720), ("z", 0, 500, 720)])
        var at = 2.0
        func put(_ refs: [String], under slide: String) {
            for ref in refs { layout.setPlacement(ref, .init(x: 90000, y: 0, at: 1, w: 720)) }
            _ = layout.putSlides(refs, under: slide, cardSize: Self.size(in: layout), newID: { "under-" + slide }, at: at)
            at += 1
        }
        var below = ["a": (10...21).map { "a\($0)" }]
        put(below["a"] ?? [], under: "a")
        for slide in below["a"] ?? [] {
            below[slide] = (10...19).map { "\(slide)-\($0)" }
            put(below[slide] ?? [], under: slide)
        }
        let before = try #require(layout.regions["under-a"])
        #expect(before.h > before.w * 5)
        let tidied = layout.tidySlides(inBox: "under-a", collapsed: true, isSlide: { _ in true }, cardSize: Self.size(in: layout), at: at)
        #expect(tidied)
        let box = try #require(layout.regions["under-a"]), size = Self.size(in: layout)
        #expect(box.w < box.h * 3 && box.h < box.w * 3)
        for (slide, refs) in below {
            let region = try #require(layout.regions["under-" + slide])
            #expect(region.isCollapsed)
            #expect(refs.allSatisfy { KnowledgeMapSlides.home(of: $0, in: layout, cardSize: size) == "under-" + slide }, "\(slide)")
            let read = try refs.map { ref in (ref, try #require(layout.placements[ref])) }.sorted { ($0.1.y, $0.1.x) < ($1.1.y, $1.1.x) }.map(\.0)
            #expect(read == refs, "\(slide)")
        }
        #expect(layout.placements["a"]?.x == 0 && layout.placements["a"]?.y == 0)
        let last = try #require(layout.placements["z"])
        #expect(last.y >= box.y + box.h || last.x >= box.x + box.w)
        // A locked box in it, or a card that is no slide, and nothing changes.
        let tidy = layout
        let withOther = layout.tidySlides(inBox: "under-a", collapsed: nil, isSlide: { $0 != "a10" }, cardSize: size, at: at + 1)
        #expect(!withOther)
        layout.regions["under-a10"]?.locked = true
        let withLocked = layout.tidySlides(inBox: "under-a", collapsed: nil, isSlide: { _ in true }, cardSize: size, at: at + 1)
        #expect(!withLocked)
        #expect(layout.placements == tidy.placements)
    }

    @Test("Making room under one slide leaves every other stack whole, in its rows")
    func putSlidesBesideTallStacks() throws {
        // Two stacks side by side, each a slide with slides under it that have
        // slides of their own, and a third slide with others below it.
        var layout = Self.place([("a", 0, 0, 720), ("b", 2000, 0, 720), ("c", 4000, 300, 720), ("d", 4000, 900, 720)])
        func put(_ refs: [String], under slide: String, at: Double) {
            for ref in refs { layout.setPlacement(ref, .init(x: 9000, y: 0, at: 1, w: 720)) }
            _ = layout.putSlides(refs, under: slide, cardSize: Self.size(in: layout), newID: { "under-" + slide }, at: at)
        }
        var at = 2.0
        for top in ["a", "b"] {
            put((1...3).map { "\(top)\($0)" }, under: top, at: at)
            for index in 1...3 { put((1...8).map { "\(top)\(index)-\($0)" }, under: "\(top)\(index)", at: at + 1) }
            at += 2
        }
        func shape(_ top: String) -> [String: [Double]] {
            let origin = layout.placements[top]!
            var out: [String: [Double]] = [:]
            for (ref, spot) in layout.placements where ref.hasPrefix(top) { out[ref] = [spot.x - origin.x, spot.y - origin.y] }
            for (id, box) in layout.regions where id.hasPrefix("under-" + top) { out[id] = [box.x - origin.x, box.y - origin.y, box.w, box.h] }
            return out
        }
        let stacks = (shape("a"), shape("b"))
        let foot = try #require(layout.placements["d"]).y
        for index in 1...12 { put(["c\(index)"], under: "c", at: at + Double(index)) }
        #expect(shape("a") == stacks.0)
        #expect(shape("b") == stacks.1)
        // What stood below it did make room.
        let box = try #require(layout.regions["under-c"]), last = try #require(layout.placements["d"])
        #expect(last.y > foot && last.y >= box.y + box.h)
        let size = Self.size(in: layout)
        for (id, region) in layout.regions {
            let slide = try #require(region.slide)
            for ref in layout.placements.keys where ref.hasPrefix(slide + (slide.count == 1 ? "" : "-")) && ref != slide {
                let spot = try #require(layout.placements[ref])
                #expect(spot.y >= region.y && spot.y + size(ref).h <= region.y + region.h, "\(ref) in \(id)")
            }
        }
    }

    @Test("Stacks added in a row beside a wide one take the next free place, and push nothing away")
    func stacksBesideWideOne() throws {
        // A wide folded stack just under the row, and a stack far to its right.
        var layout = Self.place([("w", 0, 135, 720), ("far", 40000, 0, 720)])
        layout.setRegion("under-w", .init(name: "", x: 0, y: 600, w: 20000, h: 3000, color: "#888780", at: 1, collapsed: true, slide: "w"))
        for index in 0..<8 {
            layout.setPlacement("n\(index)", .init(x: 1000, y: 0, at: 2, w: 720))
            layout.setPlacement("n\(index)-1", .init(x: 1000, y: 9000, at: 2, w: 720))
            _ = layout.putSlides(["n\(index)-1"], under: "n\(index)", cardSize: Self.size(in: layout), newID: { "under-n\(index)" }, at: Double(index + 3))
        }
        #expect(layout.placements["w"]?.x == 0)
        #expect(layout.placements["far"]?.x == 40000)
        let spots = (0..<8).compactMap { layout.placements["n\($0)"]?.x }.sorted()
        #expect(spots.count == 8 && spots.allSatisfy { $0 >= 20000 && $0 < 40000 })
        #expect(zip(spots, spots.dropFirst()).allSatisfy { $1 - $0 >= 720 })
    }

    @Test("A slide put under another brings the slides under it, and the slides beside it stand clear of them")
    func putStackUnder() throws {
        var layout = Self.place([("a", 0, 0, 720), ("b", 3000, 0, 720), ("z", 0, 600, 720)])
        func put(_ refs: [String], under slide: String, at: Double) {
            for ref in refs where layout.placements[ref] == nil { layout.setPlacement(ref, .init(x: 9000, y: 0, at: 1, w: 720)) }
            _ = layout.putSlides(refs, under: slide, cardSize: Self.size(in: layout), newID: { "under-" + slide }, at: at)
        }
        put(["b1", "b2", "b3"], under: "b", at: 2)
        put(["c1"], under: "b1", at: 3)
        put(["b", "d"], under: "a", at: 4)
        let size = Self.size(in: layout)
        for (slide, below) in [("a", ["b", "d"]), ("b", ["b1", "b2", "b3"]), ("b1", ["c1"])] {
            let box = try #require(layout.regions["under-" + slide]), over = try #require(layout.placements[slide])
            #expect(abs(box.y - over.y - size(slide).h - 60) < 0.01 && abs(box.x - over.x) < 0.01, "the box under \(slide)")
            for ref in below { #expect(KnowledgeMapSlides.home(of: ref, in: layout, cardSize: size) == "under-" + slide, "\(ref)") }
        }
        let refs = layout.placements.keys.sorted()
        for (index, a) in refs.enumerated() {
            for b in refs[(index + 1)...] {
                let p = try #require(layout.placements[a]), q = try #require(layout.placements[b])
                #expect(p.x + size(a).w <= q.x || q.x + size(b).w <= p.x || p.y + size(a).h <= q.y || q.y + size(b).h <= p.y, "\(a) and \(b)")
            }
        }
        let foot = try #require(layout.regions["under-a"]), last = try #require(layout.placements["z"])
        #expect(last.y >= foot.y + foot.h)
    }

    /// An open stack under `a` and a folded one under `b`, whose room when open is far wider, and a slide of its own.
    private static func twoStacks() -> KnowledgeMapLayout {
        var layout = place([("a", 0, 0, 720), ("a1", 50, 525, 295), ("a2", 375, 525, 295), ("b", 6000, 0, 720), ("b1", 6050, 525, 295), ("b2", 8000, 525, 295), ("c1", 6100, 811, 295), ("free", 2600, 900, 720)])
        layout.setRegion("under-a", .init(name: "", x: 0, y: 465, w: 1400, h: 700, color: "#888780", at: 1, slide: "a"))
        layout.setRegion("under-b", .init(name: "", x: 6000, y: 465, w: 3000, h: 1600, color: "#888780", at: 1, collapsed: true, slide: "b"))
        layout.setRegion("under-b1", .init(name: "", x: 6050, y: 751, w: 450, h: 1000, color: "#888780", at: 1, collapsed: true, slide: "b1"))
        return layout
    }

    @Test("A folded stack put down over an open one takes none of its slides and loses none of its own")
    func foldedStackOverAnother() throws {
        var layout = Self.twoStacks()
        layout.settleSlideBoxes()
        #expect(["a1", "a2", "b1", "b2", "c1"].map { layout.placements[$0]?.box } == ["under-a", "under-a", "under-b", "under-b", "under-b1"])
        #expect(["a", "b", "free"].allSatisfy { layout.placements[$0]?.box == nil })

        let before = layout
        let stack = ["b", "b1", "b2", "c1"], boxes = ["under-b", "under-b1"]
        var move = KnowledgeMapBranchMove()
        move.spots = stack.compactMap { ref in before.placements[ref].map { KnowledgeMapBranchMove.Spot(ref: ref, x: $0.x - 7000, y: $0.y + 300) } }
        move.frames = boxes.compactMap { id in before.regions[id].map { KnowledgeMapBranchMove.Frame(id: id, x: $0.x - 7000, y: $0.y + 300, w: $0.w, h: $0.h) } }
        let moved = move.apply(to: &layout, at: 2)
        #expect(moved)
        layout.settleSlideBoxes(since: before, at: 2)
        for ref in before.placements.keys { #expect(layout.placements[ref]?.box == before.placements[ref]?.box, "\(ref)") }

        let standing = KnowledgeMapMembership(layout)
        #expect(standing.home(of: "a1") == "under-a" && standing.home(of: "b2") == "under-b" && standing.home(of: "c1") == "under-b1" && standing.home(of: "free") == nil)
        #expect(standing.parent(of: "under-a") == nil && standing.parent(of: "under-b1") == "under-b")
        #expect(before.placements.keys.filter { standing.isFoldedAway($0) }.sorted() == ["b1", "b2", "c1"])
        #expect(before.placements.keys.filter { standing.region("under-b", holds: $0) }.sorted() == ["b1", "b2", "c1"])
        #expect(before.placements.keys.filter { standing.region("under-a", holds: $0) }.sorted() == ["a1", "a2"])
        // All of a card's regions at once are those asked for one by one, also with a plain region around some.
        var framed = layout
        framed.setRegion("frame", .init(name: "Frame", x: -200, y: -200, w: 2400, h: 2000, color: "#7F77DD", at: 3))
        for plane in [layout, framed, Self.twoStacks()] {
            let within = KnowledgeMapMembership(plane)
            for ref in plane.placements.keys {
                let oneByOne = Set(plane.regions.keys.filter { within.region($0, holds: ref) })
                #expect(within.regions(holding: ref) == oneByOne, "\(ref)")
            }
        }
        let places = KnowledgeMapSlides.order(layout: layout, isKnown: { _ in true }, isSlide: { _ in true }, cardSize: Self.size(in: layout))
        let read = Dictionary(uniqueKeysWithValues: places.map { ($0.ref, "\($0.level)\($0.isHidden ? " hidden" : "")") })
        #expect(read == ["a": "1", "a1": "2", "a2": "2", "b": "1", "b1": "2 hidden", "b2": "2 hidden", "c1": "3 hidden", "free": "1"])
    }

    @Test("A slide moved out of its stack is under it no more, one set down in an open stack is in it, and a folded stack takes none")
    func slidesInAndOutOfStacks() {
        var layout = Self.twoStacks()
        layout.settleSlideBoxes()
        let before = layout
        layout.place("a2", x: 3000, y: 3000, at: 2)
        layout.place("free", x: 700, y: 700, at: 2)
        layout.setPlacement("new", .init(x: 7000, y: 1500, at: 2, w: 295))
        layout.settleSlideBoxes(since: before, at: 2)
        #expect(layout.placements["a2"]?.box == nil)
        #expect(layout.placements["free"]?.box == "under-a")
        #expect(layout.placements["new"]?.box == nil)
        #expect(layout.placements["a1"] == before.placements["a1"])

        // With the slide off the canvas, what was under it is in the stack around it.
        let next = layout
        layout.unplace("b1", at: 3)
        layout.settleSlideBoxes(since: next, at: 3)
        #expect(layout.regions["under-b1"] == nil && layout.placements["c1"]?.box == "under-b")
    }

    @Test("The file marks a hidden slide as hidden, and holds the words escaped and the picture")
    func package() throws {
        let parts = KnowledgeMapSlides.package([
            .init(ref: "idea:a", title: "NAD+ < 10 & falling", body: ["One", "Two"]),
            .init(ref: "picture:p", title: "Figure", picture: .init(data: Data([1, 2]), format: "png", width: 100, height: 50), isHidden: true),
        ], title: "Norn")
        let text = Dictionary(uniqueKeysWithValues: parts.map { ($0.name, String(decoding: $0.data, as: UTF8.self)) })
        let first = try #require(text["ppt/slides/slide1.xml"]), second = try #require(text["ppt/slides/slide2.xml"])
        #expect(first.contains("NAD+ &lt; 10 &amp; falling") && !first.contains("show=\"0\""))
        #expect(second.contains("show=\"0\"") && second.contains("r:embed=\"rId2\""))
        #expect(parts.first { $0.name == "ppt/media/image2.png" }?.data == Data([1, 2]))
        for part in parts where part.name.hasSuffix(".xml") || part.name.hasSuffix(".rels") {
            #expect(XMLParser(data: part.data).parse(), "\(part.name)")
        }
    }

    @Test("In a file for others, links into the library are web addresses, and one to something only the library has opens nothing")
    func webLinks() throws {
        func source(_ id: String, _ type: StudioSourceType, url: String, doi: String? = nil) -> StudioArticle {
            var made = StudioArticle(url: url, title: id, sourceType: type, id: id)
            made.doi = doi
            return made
        }
        let web = SlideWebLinks([
            source("src_paper", .paper, url: "/Papers/a.pdf", doi: "10.1000/a"),
            source("src_talk", .video, url: "https://www.youtube.com/watch?v=abc"),
            source("src_call", .meeting, url: "/Recordings/call.m4a"),
        ])
        #expect(web.text("['A','foreverlm://source/src_paper?figure=3'],[\"B\",\"https:\\/\\/foreverlm.com\\/open\\/source\\/src_talk?t=95\"]")
            == "['A','https://doi.org/10.1000/a'],[\"B\",\"https://www.youtube.com/watch?v=abc&t=95s\"]")
        #expect(web.text("<a href=\"foreverlm://source/src_call\">").contains("href=\"foreverlm:unlinked/"))
        let same = "href.startsWith('https://foreverlm.com/open/') || 'foreverlm://image/generated/x' || 'https://example.com/a.pdf#page=7'"
        #expect(web.text(same) == same)

        let box = CGRect(x: 0.75, y: 0.9, width: 0.2, height: 0.05)
        let links = ["https://foreverlm.com/open/source/src_paper", "foreverlm://source/src_call"].compactMap { web.outside(.init(box: box, url: $0)) }
        #expect(links.map(\.url) == ["https://doi.org/10.1000/a"])
        let slides: [KnowledgeMapSlide] = [
            .init(ref: "slide:a", title: "A", picture: .init(data: Data([1]), format: "jpeg", width: 1600, height: 900), links: links, notes: "Say.", isWhole: true),
            web.sourced(.init(ref: "source:src_talk", title: "Talk", source: "Someone 2024")),
        ]
        let parts = KnowledgeMapSlides.package(slides, title: "Talk")
        let text = Dictionary(uniqueKeysWithValues: parts.map { ($0.name, String(decoding: $0.data, as: UTF8.self)) })
        #expect(text["ppt/slides/_rels/slide1.xml.rels"]?.contains("Id=\"rId4\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/hyperlink\" Target=\"https://doi.org/10.1000/a\" TargetMode=\"External\"") == true)
        #expect(text["ppt/slides/slide1.xml"]?.contains("<a:off x=\"9144000\" y=\"6172200\"/>") == true)
        #expect(text["ppt/slides/_rels/slide2.xml.rels"]?.contains("watch?v=abc") == true && text["ppt/slides/slide2.xml"]?.contains("<a:hlinkClick r:id=\"rId4\"/>") == true)
        for part in parts where part.name.hasSuffix(".xml") || part.name.hasSuffix(".rels") {
            #expect(XMLParser(data: part.data).parse(), "\(part.name)")
        }
    }

    @Test("Speaker notes go into PowerPoint's own notes, a line a paragraph, and a deck without any has no notes parts")
    func speakerNotes() throws {
        let slides: [KnowledgeMapSlide] = [
            .init(ref: "slide:a", title: "First"),
            .init(ref: "slide:b", title: "Second", notes: "Say A & B.\n\nThen wait."),
        ]
        let parts = KnowledgeMapSlides.package(slides, title: "Talk")
        let text = Dictionary(uniqueKeysWithValues: parts.map { ($0.name, String(decoding: $0.data, as: UTF8.self)) })
        let notes = try #require(text["ppt/notesSlides/notesSlide2.xml"])
        #expect(notes.contains("<a:t>Say A &amp; B.</a:t>") && notes.contains("<a:t>Then wait.</a:t>"))
        #expect(notes.components(separatedBy: "<a:p>").count == 4)
        #expect(text["ppt/notesSlides/notesSlide1.xml"] == nil && text["ppt/slides/slide2.xml"]?.contains("Say A") == false)
        #expect(text["ppt/slides/_rels/slide2.xml.rels"]?.contains("../notesSlides/notesSlide2.xml") == true)
        #expect(text["ppt/slides/_rels/slide1.xml.rels"]?.contains("notesSlide") == false)
        #expect(text["ppt/presentation.xml"]?.contains("<p:notesMasterId r:id=\"rId5\"/>") == true)
        #expect(text["ppt/_rels/presentation.xml.rels"]?.contains("notesMasters/notesMaster1.xml") == true)
        // Every part the file names is in it, and every one is well formed.
        for part in parts where part.name.hasSuffix(".xml") || part.name.hasSuffix(".rels") {
            #expect(XMLParser(data: part.data).parse(), "\(part.name)")
        }
        let types = try #require(text["[Content_Types].xml"])
        for name in types.components(separatedBy: "PartName=\"/").dropFirst().compactMap({ $0.components(separatedBy: "\"").first }) {
            #expect(text[name] != nil, "\(name)")
        }
        #expect(!KnowledgeMapSlides.package([slides[0]], title: "Talk").contains { $0.name.contains("notes") || $0.name.contains("theme2") })
    }

    @Test("A site's slide fills its slide, with its title off it and no deck name")
    func wholeSlide() throws {
        let ref = "figure:s/index.html#why"
        var layout = KnowledgeMapLayout()
        layout.place(ref, x: 0, y: 0, at: 1)
        let node = KnowledgeMapNode(ref: ref, kind: "figure", type: "figure", title: "Why age?", sub: "Norn · Slides", detail: [], shore: "", slide: true)
        let slides = KnowledgeMapSlides.slides(
            layout: layout, nodes: [ref: node], cardSize: { _ in (240, 135) },
            pictures: [ref: .init(data: Data([1]), format: "jpeg", width: 1600, height: 900)]
        )
        let xml = try #require(KnowledgeMapSlides.package(slides, title: "Norn").first { $0.name == "ppt/slides/slide1.xml" }.map { String(decoding: $0.data, as: UTF8.self) })
        #expect(xml.contains("<a:off x=\"0\" y=\"0\"/><a:ext cx=\"12192000\" cy=\"6858000\"/>"))
        #expect(xml.contains("Why age?") && xml.contains("y=\"-1219200\""))
        #expect(!xml.contains("Norn · Slides"))
    }

    @Test("Chosen cards bring the ones under them, unless some of those are chosen; a chosen card is never hidden")
    func chosen() {
        let order = KnowledgeMapSlides.order(layout: Self.deck(), isKnown: { _ in true }, isSlide: { _ in false }, cardSize: { _ in (240, 120) })
        func taken(_ refs: String...) -> [String] {
            KnowledgeMapSlides.places(order, chosen: Set(refs.map { "idea:" + $0 })).map { String($0.ref.dropFirst(5)) + ($0.isHidden ? " hidden" : "") }
        }
        #expect(taken("a") == ["a", "a1", "a11 hidden", "a2"])
        #expect(taken("c", "a", "a2") == ["a", "a2", "c"])
        #expect(taken("a11", "b") == ["a11", "b"])
        #expect(taken("a1") == ["a1", "a11 hidden"])
    }

    @Test("The HTML deck holds a file two slides share once, and nothing in it ends its script early")
    func htmlDeck() throws {
        let shared = SiteFile(path: "look.css", data: Data("p{}".utf8))
        func slide(_ id: String) -> KnowledgeMapSlide {
            let page = SiteFile(path: "index.html", data: Data("<p id=\"\(id)\"></p>".utf8))
            return .init(ref: "slide:" + id, title: "</script>" + id, isWhole: true, page: .init(files: [page, shared], entry: "index.html", figureID: id))
        }
        let paper = KnowledgeMapSlide(ref: "source:p", title: "Paper", body: ["One"], picture: .init(data: Data([1, 2]), format: "png", width: 1, height: 1), isHidden: true)
        let html = String(decoding: try KnowledgeMapSlides.htmlDeck(
            [slide("a"), slide("b"), paper], title: "Talk", template: "<head>" + KnowledgeMapSlides.htmlDeckMark + "</body>", focus: "x < y"
        ), as: UTF8.self)
        #expect(html.hasPrefix("<head><script") && html.hasSuffix("</script></body>"))
        #expect(html.components(separatedBy: "</script>").count == 6)
        let json = try #require(html.components(separatedBy: "id=\"deck\">").last?.components(separatedBy: "</script>").first)
        let deck = try #require(try JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any])
        let slides = try #require(deck["slides"] as? [[String: Any]])
        #expect(deck["focus"] as? String == "x < y" && slides.map { $0["title"] as? String } == ["</script>a", "</script>b", "Paper"])
        let files = slides.compactMap { $0["files"] as? [String: Int] }
        #expect(files.count == 2 && files[0]["look.css"] == files[1]["look.css"] && files[0]["index.html"] != files[1]["index.html"])
        #expect(slides[2]["hidden"] as? Bool == true && slides[2]["pictureType"] as? String == "image/png")
        #expect(html.contains("id=\"f1\">" + shared.data.base64EncodedString()) || html.contains("id=\"f0\">" + shared.data.base64EncodedString()))
    }

    @Test("A slide's page comes with the files it needs: a site's slide without the others, a story's with the script that draws it")
    func pages() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        func write(_ id: String, _ files: [String: String]) throws {
            let folder = root.appendingPathComponent(id)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            for (path, text) in files { try Data(text.utf8).write(to: folder.appendingPathComponent(path)) }
        }
        try write("site", ["index.html": "<link href=\"a.css\"><figure id=\"one\" data-canvas=\"One\"></figure><figure id=\"two\" data-canvas=\"Two\"></figure>", "a.css": "p{}", "other.html": "<img src=\"b.png\">", "b.png": "b"])
        try write("story", ["index.html": "<main></main>", "story.json": "{}"])
        func figure(_ site: String, _ id: String, story: Bool? = nil) -> KnowledgeMapFigureCard {
            var card = KnowledgeMapFigureCard(artifactID: site, siteID: site, siteTitle: "", revision: 1, page: "index.html", figureID: id, question: "")
            card.story = story
            return card
        }
        let pages = CanvasSlidePages.pages(of: [figure("site", "one"), nil, figure("story", "s", story: true), figure("gone", "x")], in: Dictionary(uniqueKeysWithValues: ["site", "story", "gone"].map { ($0, root.appendingPathComponent($0)) }))
        let one = try #require(pages[0]), story = try #require(pages[2])
        #expect(one.files.map(\.path) == ["index.html", "a.css"] && one.figureID == "one")
        #expect(!String(decoding: one.files[0].data, as: UTF8.self).contains("two"))
        #expect(Set(story.files.map(\.path)) == ["index.html", "story.json", ConceptStoryStage.scriptName])
        #expect(pages[1] == nil && pages[3] == nil)
    }
}
