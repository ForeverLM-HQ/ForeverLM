import CoreGraphics
import CoreText
import Foundation
import Testing
@testable import ForeverLM

/// Finding the slide in the frames of a talk, on drawn frames. How well it does on real
/// talks cannot be told here; these hold the rules that keep a slide from losing a part.
@Suite("Slide Cutout")
struct SlideCutoutTests {

    // MARK: - Decks

    @Test("Cuts a slide out of the corner of a banner")
    func cutsSlideFromBanner() throws {
        let slide = CGRect(x: 660, y: 40, width: 1200, height: 675)
        let frames = (0..<5).map { number in
            Self.draw { context in
                Self.fillBanner(context)
                Self.fillSlide(context, in: slide, number: number)
            }
        }

        let verdicts = SlideCutout.judge(count: frames.count) { frames[$0] }

        #expect(verdicts.count == 5)
        for verdict in verdicts {
            guard case .cut(let quad) = verdict else {
                Issue.record("Not cut: \(verdict)")
                continue
            }
            #expect(SlideCutout.distance(quad, Self.quad(slide)) <= 0.01)
        }
    }

    @Test("Leaves a figure on a slide under its title")
    func leavesFigureOnSlide() {
        let titles = ["Mitochondria make most of the ATP", "Calcium enters through the uniporter", "Fission needs a ring of proteins",
                      "Heat escapes when protons leak", "Cristae hold the respiratory chain"]
        let frames = titles.indices.map { number in
            Self.draw { context in
                context.setFillColor(gray: 1, alpha: 1)
                context.fill(Self.frame)
                Self.write(titles[number], size: 64, at: CGPoint(x: 120, y: 110), in: context)
                Self.fillSlide(context, in: CGRect(x: 400, y: 260, width: 1120, height: 630), number: number)
            }
        }

        #expect(SlideCutout.judge(count: frames.count) { frames[$0] } == Array(repeating: .whole, count: 5))
    }

    @Test("Leaves a slide too small to read, and one that all but fills the frame", arguments: [
        CGRect(x: 1400, y: 60, width: 440, height: 248),
        CGRect(x: 30, y: 17, width: 1860, height: 1046),
    ])
    func leavesTooSmallAndNearlyFull(slide: CGRect) {
        let frames = (0..<5).map { number in
            Self.draw { context in
                Self.fillBanner(context)
                Self.fillSlide(context, in: slide, number: number)
            }
        }

        let verdicts = SlideCutout.judge(count: frames.count) { frames[$0] }

        #expect(verdicts == Array(repeating: .whole, count: 5))
    }

    @Test("Judges one frame alone")
    func judgesOneFrame() {
        let whole = Self.draw { Self.fillSlide($0, in: Self.frame, number: 1) }

        #expect(SlideCutout.judge(count: 1) { _ in whole } == [.whole])
        #expect(SlideCutout.judge(count: 0) { _ in nil } == [])
    }

    @Test("A frame that will not load stays whole")
    func keepsUnreadableFrames() {
        #expect(SlideCutout.judge(count: 3) { _ in nil } == [.whole, .whole, .whole])
    }

    // MARK: - Cutting

    @Test("Straightens a slide filmed from the side")
    func straightensTiltedSlide() throws {
        let corners = [CGPoint(x: 480, y: 160), CGPoint(x: 1440, y: 240), CGPoint(x: 1420, y: 800), CGPoint(x: 500, y: 760)]
        let image = Self.draw { context in
            context.setFillColor(CGColor(red: 0, green: 0, blue: 1, alpha: 1))
            context.fill(Self.frame)
            context.setFillColor(CGColor(red: 1, green: 0, blue: 0, alpha: 1))
            context.addLines(between: corners)
            context.fillPath()
        }
        let quad = SlideCutout.quad(corners.map { CGPoint(x: $0.x / 1920, y: $0.y / 1080) })

        let cut = try #require(SlideCutout.cut(image, to: quad))

        // About as wide as its longest side, and nothing of the room left in the corners.
        #expect(abs(cut.width - 963) <= 2)
        let pixels = try #require(SlideCutout.Pixels(cut, width: cut.width))
        for (x, y) in [(6, 6), (cut.width - 7, 6), (6, cut.height - 7), (cut.width - 7, cut.height - 7)] {
            let at = (y * pixels.width + x) * 4
            #expect(pixels.bytes[at] > 200 && pixels.bytes[at + 2] < 60)
        }
    }

    @Test("Cuts an upright slide pixel for pixel")
    func cutsUprightSlide() throws {
        let image = Self.draw { Self.fillSlide($0, in: Self.frame, number: 0) }

        let cut = try #require(SlideCutout.cut(image, to: Self.quad(CGRect(x: 480, y: 270, width: 960, height: 540))))

        #expect(cut.width == 960 && cut.height == 540)
    }

    @Test("Refuses a quad with nothing in it")
    func refusesEmptyQuad() {
        let image = Self.draw { Self.fillBanner($0) }

        #expect(SlideCutout.cut(image, to: Self.quad(CGRect(x: 100, y: 100, width: 0, height: 0))) == nil)
    }

    // MARK: - Geometry and text

    @Test("Puts quads at one place together, the commonest first")
    func clustersQuads() {
        let place = CGRect(x: 600, y: 60, width: 1200, height: 675)
        let near = [place, place.offsetBy(dx: 6, dy: -4), place.offsetBy(dx: -5, dy: 5)].map { [Self.quad($0)] }
        let other = Self.quad(CGRect(x: 100, y: 500, width: 700, height: 400))

        let places = SlideCutout.clustered([[other]] + near)

        #expect(places.count == 2)
        #expect(places.first == Self.quad(place))
    }

    @Test("Tells inside from outside, and the area")
    func measuresQuad() {
        let quad = Self.quad(CGRect(x: 960, y: 0, width: 960, height: 540))

        #expect(SlideCutout.contains(quad, CGPoint(x: 0.75, y: 0.25)))
        #expect(!SlideCutout.contains(quad, CGPoint(x: 0.25, y: 0.25)))
        #expect(abs(SlideCutout.area(quad) - 0.25) < 0.0001)
    }

    @Test("Tells words on a wall from words on a slide with its presenter")
    func tellsSceneText() {
        let frames = Array(0..<32)
        // One slide, taken four times in a row.
        #expect(!SlideCutout.isOnScene(found: [4, 5, 6, 7], among: frames))
        // A banner the camera comes back to, and one that is always there.
        #expect(SlideCutout.isOnScene(found: [2, 9, 20], among: frames))
        #expect(SlideCutout.isOnScene(found: Array(0..<10), among: frames))
        #expect(!SlideCutout.isOnScene(found: [2, 9], among: [2, 9]))
    }

    @Test("Knows an interview's other frames by the room, and leaves a slide with writing")
    func knowsSameScene() throws {
        func look(_ writing: String?, slide: Bool = false) throws -> SlideCutout.Look {
            let image = Self.draw { context in
                Self.fillBanner(context)
                if slide { Self.fillSlide(context, in: CGRect(x: 40, y: 40, width: 1100, height: 620), number: 1) }
            }
            let pixels = try #require(SlideCutout.Pixels(image, width: SlideCutout.measuringWidth))
            var look = SlideCutout.Look(width: 1920, edges: .init(pixels), tiles: .init(pixels))
            let person = CGRect(x: 0.6, y: 0.2, width: 0.3, height: 0.8)
            look.people = [person]
            for tile in SlideCutout.Tiles.indices(in: person) { look.peopleTiles[tile] = true }
            if let writing { look.text = [.init(text: writing, box: CGRect(x: 0.1, y: 0.1, width: 0.4, height: 0.05))] }
            return look
        }

        let people = try look(nil)
        #expect(SlideCutout.isSameScene(try look(nil), people))
        #expect(!SlideCutout.isSameScene(try look("Mitochondria make most of the ATP"), people))
        #expect(!SlideCutout.isSameScene(try look(nil, slide: true), people))
    }

    @Test("Knows a black slide by its writing, and not a curtain with a name on it")
    func tellsWrittenPage() throws {
        let image = Self.draw { context in
            context.setFillColor(gray: 0, alpha: 1)
            context.fill(Self.frame)
        }
        let pixels = try #require(SlideCutout.Pixels(image, width: SlideCutout.measuringWidth))
        func isPage(_ words: [String]) -> Bool {
            var look = SlideCutout.Look(width: 1920, edges: .init(pixels), tiles: .init(pixels))
            look.text = words.enumerated().map { place, text in
                var line = SlideCutout.TextLine(text: text, box: CGRect(x: 0.1, y: 0.1 * Double(place), width: 0.3, height: 0.04))
                // As on slides that share their labels.
                line.isScene = true
                return line
            }
            return SlideCutout.isWrittenPage(look)
        }

        #expect(isPage(["Mitochondrial respiration", "The problem", "Matrix", "NADH", "Nuclear encoded"]))
        #expect(!isPage(["Jane Doe", "Professor of Biology", "The Science Show"]))
        #expect(!isPage(Array(repeating: "AGING MEETING", count: 8)))
    }

    @Test("Knows the same words read twice")
    func matchesReadings() {
        #expect(SlideCutout.isSameText("DRUG DISCOVERY MEETING", "DRUG DISC0VERY MEETlNG"))
        #expect(!SlideCutout.isSameText("The Central Problem", "Regulatory Strategy"))
        #expect(!SlideCutout.isSameText("—", "—"))
    }

    // MARK: - Drawing

    private static let frame = CGRect(x: 0, y: 0, width: 1920, height: 1080)

    private static func quad(_ rect: CGRect) -> SlideCutout.Quad {
        SlideCutout.quad([(rect.minX, rect.minY), (rect.maxX, rect.minY), (rect.maxX, rect.maxY), (rect.minX, rect.maxY)]
            .map { CGPoint(x: $0.0 / frame.width, y: $0.1 / frame.height) })
    }

    /// A 1920 by 1080 picture, drawn from the top left.
    private static func draw(_ body: (CGContext) -> Void) -> CGImage {
        let context = CGContext(
            data: nil, width: 1920, height: 1080, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        )!
        context.translateBy(x: 0, y: 1080)
        context.scaleBy(x: 1, y: -1)
        body(context)
        return context.makeImage()!
    }

    /// Slanted stripes and the name of the meeting, the same behind every slide.
    private static func fillBanner(_ context: CGContext) {
        context.setFillColor(CGColor(red: 0.75, green: 0.15, blue: 0.4, alpha: 1))
        context.fill(frame)
        context.setStrokeColor(CGColor(red: 0.45, green: 0.1, blue: 0.5, alpha: 1))
        context.setLineWidth(26)
        for x in stride(from: -1000, to: 1920, by: 110) {
            context.move(to: CGPoint(x: x, y: 1080))
            context.addLine(to: CGPoint(x: x + 900, y: 0))
        }
        context.strokePath()
        write("AGING MEETING", size: 60, at: CGPoint(x: 60, y: 930), in: context, gray: 1)
    }

    /// A page with a heading, some lines and a chart, all of them other for each `number`.
    private static func fillSlide(_ context: CGContext, in rect: CGRect, number: Int) {
        let words = ["Energy", "Calcium", "Fission", "Protons", "Cristae"]
        context.setFillColor(CGColor(red: 1, green: 1, blue: 0.93, alpha: 1))
        context.fill(rect)
        write("\(words[number % 5]) in the living cell", size: rect.height / 12, at: CGPoint(x: rect.minX + 40, y: rect.minY + rect.height / 8), in: context)
        for line in 0..<4 {
            write("\(words[(number + line) % 5]) rises with \(words[(2 * number + line + 1) % 5].lowercased())", size: rect.height / 22,
                  at: CGPoint(x: rect.minX + 40, y: rect.minY + rect.height * (0.3 + 0.12 * CGFloat(line))), in: context)
        }
        let colours = [CGColor(red: 0.1, green: 0.4, blue: 0.8, alpha: 1), CGColor(red: 0.8, green: 0.3, blue: 0.1, alpha: 1), CGColor(red: 0.1, green: 0.6, blue: 0.3, alpha: 1)]
        for bar in 0..<6 {
            context.setFillColor(colours[(bar + number) % 3])
            let high = rect.height * CGFloat(1 + (bar * 3 + number * 5) % 7) / 10
            context.fill(CGRect(x: rect.midX + CGFloat(bar) * rect.width / 13, y: rect.maxY - rect.height / 10 - high, width: rect.width / 16, height: high))
        }
    }

    private static func write(_ text: String, size: CGFloat, at point: CGPoint, in context: CGContext, gray: CGFloat = 0) {
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [
            NSAttributedString.Key(kCTFontAttributeName as String): CTFontCreateWithName("Helvetica-Bold" as CFString, size, nil),
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): CGColor(gray: gray, alpha: 1),
        ]))
        context.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
        context.textPosition = point
        CTLineDraw(line, context)
    }
}
