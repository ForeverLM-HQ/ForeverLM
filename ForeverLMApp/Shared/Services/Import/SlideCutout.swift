import CoreGraphics
import CoreImage
import Foundation
import Vision

/// Finds the slide in the frames of a talk: the part of the picture that is the deck,
/// without the room, the banners and the webcams around it.
///
/// A frame alone rarely tells a slide window from a figure on a slide: both are
/// rectangles. The deck does. Around a slide window the picture stays the same while the
/// slides change; around a figure the title changes too. So the frames are judged
/// together, and a rectangle is cut only when what is lost is known to be no slide.
/// When in doubt the frame stays whole: a slide with a room around it can still be read,
/// a slide without its title cannot.
enum SlideCutout {
    /// Corners as fractions of the frame, origin top left.
    struct Quad: Codable, Equatable, Sendable {
        var topLeft, topRight, bottomRight, bottomLeft: CGPoint
    }

    enum Verdict: Equatable, Sendable {
        /// The frame is the slide, or there is no safe cut.
        case whole
        /// The slide is this part.
        case cut(Quad)
        /// Only people or a room.
        case notSlide
    }

    // MARK: - Judging a deck

    /// Judges a deck's frames together. `frame` is asked for one picture at a time.
    static func judge(count: Int, frame: (Int) -> CGImage?) -> [Verdict] {
        guard count > 0 else { return [] }
        var looks = (0..<count).map { index in autoreleasepool { frame(index).flatMap(look) } }
        followText(in: &looks)
        var windows = slideWindows(in: looks)
        windows = windows.map { refined($0, looks: looks, frame: frame) }
        let verdicts = looks.indices.map { index -> Verdict in
            guard let look = looks[index] else { return .whole }
            if let window = windows.first(where: { $0.frames.contains(index) }), Double(look.width) * bounds(window.quad).width >= smallestSlide {
                // Next to nothing around it is the edge of a shared window, not a room.
                return area(window.quad) > 0.92 ? .whole : .cut(window.quad)
            }
            return showsOnlyPeople(look) ? .notSlide : .whole
        }
        // The same person in the same place as in a frame with no slide is no slide either:
        // Vision is less sure of people in some frames of an interview than in others.
        let people = looks.indices.filter { verdicts[$0] == .notSlide }.compactMap { looks[$0] }
        return looks.indices.map { index in
            guard verdicts[index] == .whole, let look = looks[index] else { return verdicts[index] }
            return people.contains { isSameScene(look, $0) } ? .notSlide : .whole
        }
    }

    // MARK: - What a frame shows

    struct TextLine: Sendable {
        let text: String
        /// Fractions of the frame, origin top left.
        let box: CGRect
        let letters: Int
        let key: TextKey
        /// How many frames with another picture have the same words at the same height.
        var steady = 0
        /// Whether the words are on a wall or a banner behind people, not on a slide.
        var isScene = false

        init(text: String, box: CGRect) {
            self.text = text
            self.box = box
            letters = text.reduce(0) { $0 + ($1.isLetter ? 1 : 0) }
            key = TextKey(text)
        }

        var middle: CGPoint { SlideCutout.middle(box) }
    }

    /// What is kept of a frame once its picture is let go.
    struct Look {
        /// Of the full picture, in pixels.
        var width: Int
        var edges: EdgeMap
        var tiles: Tiles
        var text: [TextLine] = []
        var people: [CGRect] = []
        var faces: [CGRect] = []
        /// Vision's confidence that people are the subject, or that it is a document.
        var peopleScore: Float = 0
        var documentScore: Float = 0
        /// The blocks of `tiles` with someone in them.
        var peopleTiles = [Bool](repeating: false, count: Tiles.count)
        /// Quads whose sides are visible in this frame alone.
        var candidates: [Quad] = []
    }

    /// The width frames are measured at. The cut itself is refined on the full picture.
    static let measuringWidth = 640
    /// How many pixels wide a slide must be in the picture to be readable when cut out.
    static let smallestSlide = 470.0

    static func look(_ image: CGImage) -> Look? {
        guard let pixels = Pixels(image, width: measuringWidth) else { return nil }
        var look = Look(width: image.width, edges: EdgeMap(pixels), tiles: Tiles(pixels))
        look.candidates = quads(in: look.edges)

        let text = VNRecognizeTextRequest()
        text.recognitionLevel = .fast
        text.usesLanguageCorrection = false
        let bodies = VNDetectHumanRectanglesRequest()
        bodies.upperBodyOnly = true
        let faces = VNDetectFaceRectanglesRequest()
        let scene = VNClassifyImageRequest()
        let handler = VNImageRequestHandler(cgImage: image, options: [:])
        // One at a time: a request this Mac cannot run must not take the others with it.
        for request in [text, bodies, faces, scene] as [VNRequest] { try? handler.perform([request]) }

        look.text = (text.results ?? []).compactMap { line in
            line.topCandidates(1).first.flatMap { $0.confidence >= 0.4 ? TextLine(text: $0.string, box: fromTopLeft(line.boundingBox)) : nil }
        }
        look.people = (bodies.results ?? []).filter { $0.confidence >= 0.4 }.map { fromTopLeft($0.boundingBox) }
        look.faces = (faces.results ?? []).map { fromTopLeft($0.boundingBox) }
        for person in look.people + look.faces.map({ $0.insetBy(dx: -$0.width, dy: -$0.height) }) {
            for tile in Tiles.indices(in: person.insetBy(dx: -0.02, dy: -0.02)) { look.peopleTiles[tile] = true }
        }
        for label in scene.results ?? [] {
            switch label.identifier {
            case "people", "adult": look.peopleScore = max(look.peopleScore, label.confidence)
            case "screenshot", "chart", "diagram", "printed_page", "map": look.documentScore = max(look.documentScore, label.confidence)
            default: break
            }
        }
        return look
    }

    static func middle(_ box: CGRect) -> CGPoint { CGPoint(x: box.midX, y: box.midY) }

    private static func fromTopLeft(_ box: CGRect) -> CGRect {
        CGRect(x: box.minX, y: 1 - box.maxY, width: box.width, height: box.height)
    }

    // MARK: - People

    /// Whether a frame shows people and no slide.
    static func showsOnlyPeople(_ look: Look) -> Bool {
        let tallest = max(look.people.map(\.height).max() ?? 0, 2.5 * (look.faces.map(\.height).max() ?? 0))
        guard look.peopleScore >= 0.6, tallest >= 0.35 || look.people.count >= 3 else { return false }
        // A slide on a plain page with a photo of someone is a slide.
        guard tallest >= 0.6 || look.tiles.plainShare < 0.2 else { return false }
        // So is one with its presenter standing on it.
        guard !isWrittenPage(look) else { return false }
        let writing = look.text.filter { $0.letters >= 3 && !isSceneText($0) }
        // Captions and name plates are a line or two, low in the frame.
        let captions = writing.filter { $0.box.midY > 0.74 }.map(\.letters).sorted(by: >).prefix(2).reduce(0, +)
        guard writing.reduce(0, { $0 + $1.letters }) - captions < 28 else { return false }
        // Nor is it only people when there is a screen in the room with something on it.
        return !look.candidates.contains { quad in
            !isFilledByPerson(quad, look) && look.edges.coverage(of: quad).allSatisfy { $0 >= 0.6 }
                && writing.contains { $0.letters >= 5 && $0.box.midY < 0.74 && contains(quad, $0.middle) }
        }
    }

    /// Whether a frame is a drawn page with writing on it, whoever stands before it. A
    /// slide's labels can come back on later slides as the words on a wall do, so all of
    /// the writing counts here. People are filmed before black curtains too, with a name
    /// and a logo, so a black page needs more different lines than those.
    static func isWrittenPage(_ look: Look) -> Bool {
        if look.tiles.isLightPage { return look.text.reduce(0) { $0 + $1.letters } >= 12 }
        guard look.tiles.isBlackPage else { return false }
        var lines: [TextLine] = []
        for line in look.text where line.letters >= 3 && !lines.contains(where: { isSameText($0.key, line.key) }) {
            lines.append(line)
        }
        return lines.count >= 5
    }

    static func isSceneText(_ line: TextLine) -> Bool { line.isScene }

    /// Whether words read in the frames `found` are on the scene, given all `frames` with
    /// people, both in order. A wall is there in much of a talk, or the camera comes back
    /// to it. A slide with its presenter on it can be taken several times too, but in a row.
    static func isOnScene(found: [Int], among frames: [Int]) -> Bool {
        guard found.count >= 3 else { return false }
        if 4 * found.count >= frames.count { return true }
        let places = found.compactMap { frames.firstIndex(of: $0) }
        return zip(places, places.dropFirst()).filter { $1 - $0 > 1 }.count >= 2
    }

    /// Whether `look` has someone in it, next to no writing, and around them what is also
    /// around the people in `people`, a frame known to show no slide.
    static func isSameScene(_ look: Look, _ people: Look) -> Bool {
        guard !look.people.isEmpty || !look.faces.isEmpty, !isWrittenPage(look),
              look.text.filter({ $0.letters >= 3 && !isSceneText($0) }).reduce(0, { $0 + $1.letters }) < 20 else { return false }
        let calm = look.tiles.mean.indices.filter { !look.peopleTiles[$0] && !people.peopleTiles[$0] }
        guard 4 * calm.count >= Tiles.count else { return false }
        let differing = calm.filter { look.tiles.differs(from: people.tiles, at: $0, shift: .zero) }.count
        return 20 * differing < calm.count
    }

    // MARK: - Text

    /// What is compared of a line of text: its letters and digits, and its pairs of them.
    struct TextKey: Equatable, Sendable {
        let letters: [UInt32]
        let pairs: [UInt64]

        init(_ text: String) {
            let letters = text.lowercased().unicodeScalars.filter { $0.properties.isAlphabetic || $0.properties.numericType != nil }.map(\.value)
            self.letters = letters
            pairs = zip(letters, letters.dropFirst()).map { UInt64($0) << 32 | UInt64($1) }.sorted()
        }
    }

    /// Whether two readings are of the same words: recognition differs by a letter or two.
    static func isSameText(_ a: String, _ b: String) -> Bool { isSameText(TextKey(a), TextKey(b)) }

    static func isSameText(_ a: TextKey, _ b: TextKey) -> Bool {
        guard !a.letters.isEmpty, !b.letters.isEmpty else { return false }
        if a.letters == b.letters { return true }
        guard min(a.letters.count, b.letters.count) >= 4 else { return false }
        // The share of letter pairs they have in common.
        var i = 0, j = 0, shared = 0
        while i < a.pairs.count, j < b.pairs.count {
            if a.pairs[i] == b.pairs[j] { shared += 1; i += 1; j += 1 } else if a.pairs[i] < b.pairs[j] { i += 1 } else { j += 1 }
        }
        return 5 * shared >= 3 * (a.pairs.count + b.pairs.count) / 2
    }

    /// Counts for every line in which other frames it is read as well.
    static func followText(in looks: inout [Look?]) {
        let withPeople = looks.indices.filter { (looks[$0]?.peopleScore ?? 0) >= 0.6 }
        for index in looks.indices {
            guard var look = looks[index] else { continue }
            let others = looks.indices.compactMap { other -> (index: Int, look: Look, isOther: Bool)? in
                guard let found = looks[other] else { return nil }
                return (other, found, other != index && look.tiles.differingShare(from: found.tiles) > 0.03)
            }
            for line in look.text.indices where look.text[line].letters >= 3 {
                let own = look.text[line]
                var behindPeople: [Int] = []
                for other in others where other.isOther || other.look.peopleScore >= 0.6 {
                    let same = other.look.text.filter { isSameText($0.key, own.key) }
                    if same.isEmpty { continue }
                    if other.look.peopleScore >= 0.6 { behindPeople.append(other.index) }
                    if other.isOther, same.contains(where: { abs($0.box.midY - own.box.midY) < 0.04 }) { look.text[line].steady += 1 }
                }
                look.text[line].isScene = isOnScene(found: behindPeople, among: withPeople)
            }
            looks[index] = look
        }
    }

    // MARK: - Slide windows

    /// A place on screen where slides are shown, and the frames that show one there.
    struct Window {
        var quad: Quad
        var frames: Set<Int>
        var score: Double
    }

    /// How far, as a share of the frame, corners may lie apart in one window.
    static let sameCorner = 0.014

    static func slideWindows(in looks: [Look?]) -> [Window] {
        let groups = clustered(looks.map { $0?.candidates ?? [] })
        var windows = groups.compactMap { quad -> Window? in
            let frames = looks.indices.filter { index in looks[index].map { shows(quad, in: $0.edges) } ?? false }
            guard let score = windowScore(quad, frames: frames, looks: looks) else { return nil }
            return Window(quad: quad, frames: Set(frames), score: score)
        }
        // Each frame goes to its best window.
        windows.sort { $0.score > $1.score }
        var taken = Set<Int>()
        for index in windows.indices {
            windows[index].frames.subtract(taken)
            // Where the camera turned to the speaker there is no slide to cut.
            windows[index].frames = windows[index].frames.filter { frame in
                looks[frame].map { $0.peopleScore < 0.6 || !isFilledByPerson(windows[index].quad, $0) } ?? false
            }
            taken.formUnion(windows[index].frames)
        }
        windows = windows.filter { !$0.frames.isEmpty }
        // A dark slide on a dark background has no sides to see. When all that is around the
        // window is as it is with the other slides, the slide is where theirs is.
        for index in windows.indices where windows[index].frames.count >= 4 && windows[index].score > 5 {
            let mask = TileMask(windows[index].quad)
            let members = windows[index].frames.sorted().compactMap { looks[$0] }
            for frame in looks.indices where !taken.contains(frame) {
                guard let look = looks[frame], look.peopleScore < 0.6 || !isFilledByPerson(windows[index].quad, look) else { continue }
                let fits = members.filter { member in
                    let calm = mask.outside.filter { !look.peopleTiles[$0] && !member.peopleTiles[$0] }
                    let marks = calm.filter { member.tiles.spread[$0] > 6 }.count
                    return marks >= 3 && calm.count >= 60 && !calm.contains { look.tiles.differs(from: member.tiles, at: $0, shift: .zero) }
                }
                if 2 * fits.count > members.count {
                    windows[index].frames.insert(frame)
                    taken.insert(frame)
                }
            }
        }
        return windows
    }

    /// One quad for each place that quads of different frames share, the commonest first.
    static func clustered(_ quads: [[Quad]]) -> [Quad] {
        var groups: [(quads: [Quad], frames: Set<Int>)] = []
        for (frame, found) in quads.enumerated() {
            for quad in found {
                if let same = groups.firstIndex(where: { distance($0.quads[0], quad) <= sameCorner }) {
                    groups[same].quads.append(quad)
                    groups[same].frames.insert(frame)
                } else {
                    groups.append(([quad], [frame]))
                }
            }
        }
        return groups.sorted { $0.frames.count > $1.frames.count }.map { median($0.quads) }
    }

    /// Whether the sides of `quad` can be seen in a frame. A side may be lost where a
    /// slide has the colour of the wall, so one weak side is allowed.
    static func shows(_ quad: Quad, in edges: EdgeMap) -> Bool {
        let sides = edges.coverage(of: quad)
        if sides.count == 1 { return sides[0] >= 0.75 }
        guard sides.count >= 2 else { return false }
        let sorted = sides.sorted()
        return sorted.reduce(0, +) / Double(sides.count) >= 0.55 && sorted[0] >= 0.2 && sorted[1] >= 0.4
    }

    /// How sure it is that slides are shown in `quad` and nothing of them outside it; nil
    /// when a cut there is not safe.
    ///
    /// The best window is the tightest that holds all that changes from slide to slide.
    static func windowScore(_ quad: Quad, frames: [Int], looks: [Look?]) -> Double? {
        let shown = frames.compactMap { looks[$0] }
        guard !shown.isEmpty else { return nil }
        let mask = TileMask(quad)

        // Someone in a webcam window is no slide, and neither is a bare wall.
        guard 2 * shown.filter({ isFilledByPerson(quad, $0) }).count < shown.count,
              2 * shown.filter({ hasContent(quad, $0, mask: mask) }).count >= shown.count else { return nil }

        // One frame for each different slide.
        var distinct: [Look] = []
        for look in shown where !distinct.contains(where: { difference($0, look, mask: mask).inside < 0.06 }) {
            distinct.append(look)
        }
        guard distinct.count >= 3 else {
            guard shown.allSatisfy({ isSafeAlone(quad, $0, mask: mask) }) else { return nil }
            return 1 - area(quad)
        }

        // A block counts as changing when it does so between some of the slides.
        var changes = [Int](repeating: 0, count: Tiles.count), pairs = 0
        var insideChange = 0.0, outsideChange = 0.0
        for a in distinct.indices {
            for b in distinct.indices where b > a && b <= a + 4 {
                let difference = difference(distinct[a], distinct[b], mask: mask)
                for tile in difference.changed { changes[tile] += 1 }
                insideChange += difference.inside
                outsideChange += difference.outside
                pairs += 1
            }
        }
        insideChange /= Double(pairs)
        outsideChange /= Double(pairs)
        // A filmed room may move around the slide, when the slide was laid over it. Its
        // sides then hold still while all else moves, which nothing in a room does.
        let isOverlay = distinct.count >= 5 && isLaidOver(quad, shown)
        let hasSpeaker = 2 * distinct.filter { look in
            look.peopleScore >= 0.6 && (look.people + look.faces).contains { !contains(quad, middle($0)) }
        }.count >= distinct.count
        let isRoom = isOverlay || 10 * distinct.filter({ isInRoom(quad, $0, mask: mask) }).count >= 7 * distinct.count
        guard insideChange >= 0.1, isRoom || (outsideChange < 0.25 && outsideChange < 0.5 * insideChange) else { return nil }

        if shown[0].edges.coverage(of: quad).count == 1 { guard isRoom, area(quad) >= 0.5 else { return nil } }

        // Words outside that come and go with the slides are part of them.
        let losing = distinct.filter { look in
            lostText(outside: quad, look).filter { !isInPlace($0, of: look, in: distinct) }.reduce(0) { $0 + $1.letters } >= 4
        }.count
        // Where nothing else changes there, it is a name plate that was read differently.
        guard Double(losing) <= ((isRoom && (hasSpeaker || !isOverlay)) || outsideChange < 0.01 ? 0.4 : 0.2) * Double(distinct.count) else { return nil }
        // A lasting title over a figure looks like a banner, but the page around it is plain.
        let plain = distinct.map { $0.tiles.plainShare(in: mask.outside) }.reduce(0, +) / Double(distinct.count)
        if plain > 0.6, distinct.count < 6 {
            let titled = distinct.filter { !textOutside(quad, $0).isEmpty }.count
            guard 2 * titled < distinct.count else { return nil }
        }
        let often = max(1, pairs / 5)
        let held = mask.inside.filter { changes[$0] >= often }.count
        let still = mask.inside.count - held
        // A webcam beside the slide is always at the same place.
        let webcam = mask.inside.filter { tile in 2 * distinct.filter { $0.peopleTiles[tile] }.count > distinct.count }.count
        let missed = mask.outside.filter { changes[$0] >= often }.count
        let fit = (Double(held) - 0.6 * Double(still) - 2 * Double(webcam) - (isRoom ? 1 : 3) * Double(missed)) / Double(Tiles.count)
        let sides = shown.map { look -> Double in
            let sides = look.edges.coverage(of: quad)
            return sides.reduce(0, +) / Double(max(1, sides.count))
        }.reduce(0, +) / Double(shown.count)
        // A place where little changes but the people in it is a stage.
        guard fit > -0.3, sides >= 0.72, hasCorners(quad, shown) else { return nil }
        // The frame's own border is a weaker sign than an edge in the picture.
        let real = Double(shown[0].edges.coverage(of: quad).count)
        return 10 + 10 * fit + 30 * (real * sides + (4 - real) * 0.75) / 4 + 10 * Double(shown.count) / Double(looks.count)
    }

    /// Whether `quad` was laid over a moving picture: it is upright, and its sides are
    /// whole and in the same place while the rest of the frame changes.
    static func isLaidOver(_ quad: Quad, _ shown: [Look]) -> Bool {
        let points = corners(quad)
        let isUpright = (0..<4).allSatisfy { side in
            let a = points[side], b = points[(side + 1) % 4]
            return min(abs(a.x - b.x), abs(a.y - b.y)) < 0.006
        }
        guard isUpright, hasCorners(quad, shown) else { return false }
        let strong = shown.filter { $0.edges.coverage(of: quad).allSatisfy { $0 >= 0.85 } }.count
        return 10 * strong >= 7 * shown.count
    }

    /// Whether the words of `line` are at their place in most of the other frames too, as
    /// those on a banner or a name plate are. They may be read differently each time.
    static func isInPlace(_ line: TextLine, of look: Look, in looks: [Look]) -> Bool {
        let tiles = Tiles.indices(in: line.box)
        guard !tiles.isEmpty else { return false }
        let same = looks.filter { other in
            // Titles of different slides are not all of one length.
            if other.text.contains(where: { $0.box.insetBy(dx: -0.01, dy: -0.01).contains(line.box) }) { return true }
            let differing = tiles.filter { look.tiles.differs(from: other.tiles, at: $0, shift: .zero) }.count
            return 4 * differing <= tiles.count && other.text.contains { $0.box.intersects(line.box) }
        }
        return same.count >= 3 && 2 * same.count > looks.count
    }

    /// Whether the sides of `quad` reach its corners. Those of a figure do not reach up to
    /// the title above it.
    static func hasCorners(_ quad: Quad, _ shown: [Look]) -> Bool {
        let points = corners(quad)
        return (0..<4).allSatisfy { side in
            let a = points[side], b = points[(side + 1) % 4]
            if isBorder(a, b) { return true }
            return [(0.02, 0.2), (0.8, 0.98)].allSatisfy { from, to in
                let start = CGPoint(x: a.x + (b.x - a.x) * from, y: a.y + (b.y - a.y) * from)
                let end = CGPoint(x: a.x + (b.x - a.x) * to, y: a.y + (b.y - a.y) * to)
                let seen = shown.map { $0.edges.coverage(from: start, to: end, level: side % 2 == 0) }.sorted()
                return seen[seen.count / 2] >= 0.35
            }
        }
    }

    /// Whether `quad` is a screen in a filmed room: someone is beside it, and what is
    /// around it is no plain page.
    static func isInRoom(_ quad: Quad, _ look: Look, mask: TileMask) -> Bool {
        let beside = (look.people + look.faces).filter { !contains(quad, middle($0)) }
        guard look.peopleScore >= 0.6, !beside.isEmpty, !look.tiles.isLightPage else { return false }
        // A speaker filmed large before a black curtain.
        if look.peopleScore >= 0.85, look.documentScore < 0.3, beside.contains(where: { $0.height >= 0.45 }) { return true }
        return look.tiles.plainShare(in: mask.outside.filter { !look.peopleTiles[$0] }) < 0.5
    }

    /// Where two frames differ, apart from the people in them.
    static func difference(_ a: Look, _ b: Look, mask: TileMask) -> (inside: Double, outside: Double, changed: [Int]) {
        // The camera sets its exposure anew when a bright slide comes up, so what most
        // of the surroundings do is no change.
        let calm = mask.outside.filter { !a.peopleTiles[$0] && !b.peopleTiles[$0] }
        let shift = calm.count < 40 ? .zero : a.tiles.commonShift(to: b.tiles, in: calm)
        let shown = mask.inside.filter { !a.peopleTiles[$0] && !b.peopleTiles[$0] }
        let inside = shown.filter { a.tiles.differs(from: b.tiles, at: $0, shift: .zero) }
        let outside = calm.filter { a.tiles.differs(from: b.tiles, at: $0, shift: shift) }
        return (Double(inside.count) / Double(max(1, shown.count, mask.inside.count / 3)), Double(outside.count) / Double(max(1, calm.count)), inside + outside)
    }

    /// Whether there is writing or a drawing in `quad`, and not a bare wall or a table.
    static func hasContent(_ quad: Quad, _ look: Look, mask: TileMask) -> Bool {
        let inside = look.text.filter { $0.letters >= 3 && contains(quad, $0.middle) }
        if inside.reduce(0, { $0 + $1.letters }) >= 6 { return true }
        let busy = mask.inside.filter { look.tiles.spread[$0] > 8 && !look.peopleTiles[$0] }.count
        return Double(busy) > 0.2 * Double(mask.inside.count)
    }

    /// Whether one frame, without others to compare it to, shows enough to cut it.
    static func isSafeAlone(_ quad: Quad, _ look: Look, mask: TileMask) -> Bool {
        let sides = look.edges.coverage(of: quad)
        guard sides.count >= 2, sides.allSatisfy({ $0 >= 0.7 }) else { return false }
        let isRoom = isInRoom(quad, look, mask: mask)
        let lost = textOutside(quad, look).filter { !isSceneText($0) && !isRepeated($0, inside: quad, look) }
        guard lost.reduce(0, { $0 + $1.letters }) < (isRoom ? 6 : 1) else { return false }
        if isRoom {
            let inside = look.text.filter { contains(quad, $0.middle) }
            let own = inside.filter { !isSceneText($0) }.reduce(0) { $0 + $1.letters }
            return own >= 3 && 2 * own > inside.reduce(0) { $0 + $1.letters } && hasCorners(quad, [look])
        }
        // A slide on an empty dark background.
        let around = mask.outside.filter { !look.peopleTiles[$0] }
        guard hasCorners(quad, [look]) else { return false }
        return sides.count == 4 && area(quad) > 0.2 && look.tiles.isDark(in: around) && !around.contains { look.tiles.spread[$0] > 5 }
    }

    /// Whether a person, and no slide, is what `quad` shows.
    static func isFilledByPerson(_ quad: Quad, _ look: Look) -> Bool {
        let box = bounds(quad)
        let person = look.people.contains { contains(quad, middle($0)) && $0.height >= 0.55 * box.height }
            || look.faces.contains { contains(quad, middle($0)) && $0.height >= 0.25 * box.height }
        guard person else { return false }
        let letters = look.text.filter { contains(quad, $0.middle) && !isSceneText($0) }.reduce(0) { $0 + $1.letters }
        return letters < 25
    }

    static func textOutside(_ quad: Quad, _ look: Look) -> [TextLine] {
        look.text.filter { $0.letters >= 3 && !contains(quad, $0.middle) }
    }

    /// Text outside `quad` that a cut would lose: not there with other slides, nor inside.
    static func lostText(outside quad: Quad, _ look: Look) -> [TextLine] {
        textOutside(quad, look).filter { $0.steady < 2 && !isRepeated($0, inside: quad, look) }
    }

    /// A second screen in the room shows what the first one does.
    private static func isRepeated(_ line: TextLine, inside quad: Quad, _ look: Look) -> Bool {
        look.text.contains { contains(quad, $0.middle) && isSameText($0.key, line.key) }
    }

    // MARK: - Geometry

    static func corners(_ quad: Quad) -> [CGPoint] { [quad.topLeft, quad.topRight, quad.bottomRight, quad.bottomLeft] }

    static func quad(_ corners: [CGPoint]) -> Quad {
        Quad(topLeft: corners[0], topRight: corners[1], bottomRight: corners[2], bottomLeft: corners[3])
    }

    /// The furthest any corner of one lies from the same corner of the other.
    static func distance(_ a: Quad, _ b: Quad) -> Double {
        zip(corners(a), corners(b)).map { max(abs($0.x - $1.x), abs($0.y - $1.y)) }.max().map(Double.init) ?? 0
    }

    static func median(_ quads: [Quad]) -> Quad {
        let all = quads.map(corners)
        return quad((0..<4).map { corner in
            let x = all.map { $0[corner].x }.sorted(), y = all.map { $0[corner].y }.sorted()
            return CGPoint(x: x[x.count / 2], y: y[y.count / 2])
        })
    }

    static func area(_ quad: Quad) -> Double {
        let points = corners(quad)
        var sum = 0.0
        for index in 0..<4 {
            let a = points[index], b = points[(index + 1) % 4]
            sum += Double(a.x * b.y - b.x * a.y)
        }
        return abs(sum) / 2
    }

    static func bounds(_ quad: Quad) -> CGRect {
        let points = corners(quad)
        let x = points.map(\.x), y = points.map(\.y)
        return CGRect(x: x.min()!, y: y.min()!, width: x.max()! - x.min()!, height: y.max()! - y.min()!)
    }

    static func contains(_ quad: Quad, _ point: CGPoint) -> Bool {
        let points = corners(quad)
        return (0..<4).allSatisfy { index in
            let a = points[index], b = points[(index + 1) % 4]
            return (b.x - a.x) * (point.y - a.y) - (b.y - a.y) * (point.x - a.x) >= 0
        }
    }

    // MARK: - Pixels

    /// A frame scaled down to be measured, as RGBA bytes.
    struct Pixels {
        let width, height: Int
        let bytes: [UInt8]

        init?(_ image: CGImage, width wanted: Int) {
            guard image.width > 1, image.height > 1 else { return nil }
            let width = min(wanted, image.width)
            let height = max(2, Int((Double(image.height) * Double(width) / Double(image.width)).rounded()))
            var bytes = [UInt8](repeating: 0, count: width * height * 4)
            let drew = bytes.withUnsafeMutableBytes { buffer -> Bool in
                guard let context = CGContext(
                    data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                    space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
                ) else { return false }
                context.interpolationQuality = .medium
                context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
                return true
            }
            guard drew else { return nil }
            self.width = width
            self.height = height
            self.bytes = bytes
        }
    }

    /// The frame in blocks, to see where two frames differ and where one is plain.
    struct Tiles {
        static let columns = 48, rows = 27
        static let count = columns * rows
        var mean: [SIMD3<Float>]
        /// The spread of brightness in each block.
        var spread: [Float]

        init(_ pixels: Pixels) {
            var sum = [SIMD3<Float>](repeating: .zero, count: Self.columns * Self.rows)
            var squares = [Float](repeating: 0, count: sum.count), counts = squares
            pixels.bytes.withUnsafeBufferPointer { bytes in
                for y in 0..<pixels.height {
                    let row = y * Self.rows / pixels.height
                    for x in 0..<pixels.width {
                        let tile = row * Self.columns + x * Self.columns / pixels.width
                        let at = (y * pixels.width + x) * 4
                        let colour = SIMD3<Float>(Float(bytes[at]), Float(bytes[at + 1]), Float(bytes[at + 2]))
                        sum[tile] += colour
                        let light = (colour.x + colour.y + colour.z) / 3
                        squares[tile] += light * light
                        counts[tile] += 1
                    }
                }
            }
            mean = sum
            spread = squares
            for tile in sum.indices where counts[tile] > 0 {
                mean[tile] = sum[tile] / counts[tile]
                let light = (mean[tile].x + mean[tile].y + mean[tile].z) / 3
                spread[tile] = max(0, squares[tile] / counts[tile] - light * light).squareRoot()
            }
        }

        static func indices(in box: CGRect) -> [Int] {
            let left = max(0, Int(box.minX * CGFloat(columns))), right = min(columns - 1, Int(box.maxX * CGFloat(columns)))
            let top = max(0, Int(box.minY * CGFloat(rows))), bottom = min(rows - 1, Int(box.maxY * CGFloat(rows)))
            guard left <= right, top <= bottom else { return [] }
            return (top...bottom).flatMap { row in (left...right).map { row * columns + $0 } }
        }

        /// The change of colour that most of `tiles` have in common.
        func commonShift(to other: Tiles, in tiles: [Int]) -> SIMD3<Float> {
            func middle(_ channel: Int) -> Float {
                let values = tiles.map { mean[$0][channel] - other.mean[$0][channel] }.sorted()
                return values[values.count / 2]
            }
            return SIMD3(middle(0), middle(1), middle(2))
        }

        func differs(from other: Tiles, at tile: Int, shift: SIMD3<Float>) -> Bool {
            let apart = mean[tile] - other.mean[tile] - shift
            return max(abs(apart.x), abs(apart.y), abs(apart.z)) > 16 || abs(spread[tile] - other.spread[tile]) > 10
        }

        /// How much of the whole frame looks different in `other`.
        func differingShare(from other: Tiles) -> Double {
            Double(mean.indices.reduce(0) { $0 + (differs(from: other, at: $1, shift: .zero) ? 1 : 0) }) / Double(mean.count)
        }

        /// The share of `tiles` with nothing on them.
        func plainShare(in tiles: [Int]) -> Double {
            guard !tiles.isEmpty else { return 1 }
            return Double(tiles.reduce(0) { $0 + (spread[$1] < 2 ? 1 : 0) }) / Double(tiles.count)
        }

        /// The flat colour most of the frame has, and its share, as a drawn page has one
        /// and a filmed room has not.
        private var page: (light: Float, share: Double) {
            var shades: [Int: Int] = [:]
            for tile in mean.indices where spread[tile] < 1.2 {
                let m = mean[tile]
                shades[Int(m.x / 8) << 12 | Int(m.y / 8) << 6 | Int(m.z / 8), default: 0] += 1
            }
            guard let most = shades.max(by: { ($0.value, $0.key) < ($1.value, $1.key) }) else { return (0, 0) }
            return (Float(most.key >> 6 & 63) * 8, Double(most.value) / Double(mean.count))
        }

        var plainShare: Double { page.share }
        var isLightPage: Bool { page.share >= 0.2 && page.light >= 190 }
        var isBlackPage: Bool { page.share >= 0.2 && page.light < 24 }

        func isDark(in tiles: [Int]) -> Bool {
            guard !tiles.isEmpty else { return false }
            return Double(tiles.reduce(0) { $0 + (mean[$1].max() < 30 ? 1 : 0) }) > 0.9 * Double(tiles.count)
        }
    }

    /// Which blocks lie well inside a quad, and which well outside it.
    struct TileMask {
        var inside: [Int] = [], outside: [Int] = []

        init(_ quad: Quad) {
            let columns = Tiles.columns, rows = Tiles.rows
            let within = (0...rows).map { row in
                (0...columns).map { contains(quad, CGPoint(x: CGFloat($0) / CGFloat(columns), y: CGFloat(row) / CGFloat(rows))) }
            }
            for row in 0..<rows {
                for column in 0..<columns {
                    let corners = [within[row][column], within[row][column + 1], within[row + 1][column], within[row + 1][column + 1]]
                    if corners.allSatisfy({ $0 }) { inside.append(row * columns + column) }
                    if corners.allSatisfy({ !$0 }) { outside.append(row * columns + column) }
                }
            }
        }
    }

    // MARK: - Edges

    /// The long straight edges of a frame. Writing makes edges too, but short ones, and
    /// those are dropped.
    struct EdgeMap {
        let width, height: Int
        /// Whether a pixel lies on a level or an upright edge.
        var level: [Bool], upright: [Bool]
        static let shortest = 10

        init(_ pixels: Pixels) {
            let width = pixels.width, height = pixels.height
            self.width = width
            self.height = height
            var across = [Int16](repeating: 0, count: width * height), down = across
            pixels.bytes.withUnsafeBufferPointer { bytes in
                for y in 1..<(height - 1) {
                    for x in 1..<(width - 1) {
                        let at = y * width + x
                        var dx: Int16 = 0, dy: Int16 = 0
                        for channel in 0..<3 {
                            dx = max(dx, abs(Int16(bytes[(at + 1) * 4 + channel]) - Int16(bytes[(at - 1) * 4 + channel])))
                            dy = max(dy, abs(Int16(bytes[(at + width) * 4 + channel]) - Int16(bytes[(at - width) * 4 + channel])))
                        }
                        across[at] = dx
                        down[at] = dy
                    }
                }
            }
            level = Self.longEdges(strong: down, weak: across, width: width, height: height, step: width, along: 1)
            upright = Self.longEdges(strong: across, weak: down, width: width, height: height, step: 1, along: width)
        }

        /// Pixels where `strong` peaks across the edge, in runs of at least `shortest`
        /// that may drift sideways one pixel at a time.
        private static func longEdges(strong: [Int16], weak: [Int16], width: Int, height: Int, step: Int, along: Int) -> [Bool] {
            var peak = [Bool](repeating: false, count: width * height)
            for y in 2..<max(2, height - 2) {
                for x in 2..<max(2, width - 2) {
                    let at = y * width + x
                    let value = strong[at]
                    peak[at] = value >= 9 && 2 * value > 3 * weak[at] && value >= strong[at - step] && value >= strong[at + step]
                }
            }
            // The length of the run that ends at, and that starts from, each pixel.
            var before = [Int16](repeating: 0, count: width * height), after = before
            let order = along == 1 ? (outer: 2..<(width - 2), inner: 2..<(height - 2)) : (outer: 2..<(height - 2), inner: 2..<(width - 2))
            guard !order.outer.isEmpty, !order.inner.isEmpty else { return peak }
            func at(_ outer: Int, _ inner: Int) -> Int { along == 1 ? inner * width + outer : outer * width + inner }
            for outer in order.outer {
                for inner in order.inner {
                    let here = at(outer, inner)
                    if peak[here] { before[here] = 1 + max(before[here - along], before[here - along - step], before[here - along + step]) }
                }
            }
            for outer in order.outer.reversed() {
                for inner in order.inner {
                    let here = at(outer, inner)
                    if peak[here] { after[here] = 1 + max(after[here + along], after[here + along - step], after[here + along + step]) }
                }
            }
            return peak.indices.map { peak[$0] && Int(before[$0] + after[$0]) > shortest }
        }

        /// How much of each side of `quad` lies on an edge. A side that is the frame's own
        /// border says nothing and is left out.
        func coverage(of quad: Quad) -> [Double] {
            let points = corners(quad)
            return (0..<4).compactMap { side in
                let a = points[side], b = points[(side + 1) % 4]
                if SlideCutout.isBorder(a, b) { return nil }
                return coverage(from: a, to: b, level: side % 2 == 0)
            }
        }

        func coverage(from a: CGPoint, to b: CGPoint, level isLevel: Bool) -> Double {
            let x0 = Double(a.x) * Double(width), y0 = Double(a.y) * Double(height)
            let x1 = Double(b.x) * Double(width), y1 = Double(b.y) * Double(height)
            let steps = max(1, Int(max(abs(x1 - x0), abs(y1 - y0))))
            var hits = 0, seen = 0
            for step in 0...steps {
                let t = Double(step) / Double(steps)
                let x = Int(x0 + (x1 - x0) * t), y = Int(y0 + (y1 - y0) * t)
                guard x >= 0, y >= 0, x < width, y < height else { continue }
                seen += 1
                for off in -3...3 {
                    let px = isLevel ? x : x + off, py = isLevel ? y + off : y
                    guard px >= 0, py >= 0, px < width, py < height else { continue }
                    if isLevel ? level[py * width + px] : upright[py * width + px] { hits += 1; break }
                }
            }
            return seen == 0 ? 0 : Double(hits) / Double(seen)
        }
    }

    /// Whether a side runs along the border of the frame.
    static func isBorder(_ a: CGPoint, _ b: CGPoint) -> Bool {
        let near = 0.008
        return (a.x < near && b.x < near) || (a.x > 1 - near && b.x > 1 - near) || (a.y < near && b.y < near) || (a.y > 1 - near && b.y > 1 - near)
    }

    // MARK: - Lines and quads

    /// A nearly level line `y = offset + slope * (x - middle)`, or the same with x and y
    /// exchanged for an upright one, in pixels of the edge map.
    struct Line {
        var offset, slope: Double
        /// Where along the line there is an edge, summed up from the start.
        var sums: [Int] = []
        var isBorder = false

        func share(from start: Double, to end: Double) -> Double {
            if isBorder { return 1 }
            let first = min(max(0, Int(start)), sums.count - 1), last = min(max(0, Int(end)), sums.count - 1)
            guard last > first else { return 0 }
            return Double(sums[last] - sums[first]) / Double(last - first)
        }
    }

    static func lines(in map: [Bool], length: Int, breadth: Int, at index: (Int, Int) -> Int) -> [Line] {
        let slopes = stride(from: -0.2, through: 0.2, by: 0.01).map { $0 }
        let bins = breadth / 2 + 1
        var votes = [Int32](repeating: 0, count: slopes.count * bins)
        let middle = Double(length) / 2
        for along in 0..<length {
            for across in 0..<breadth where map[index(along, across)] {
                for (number, slope) in slopes.enumerated() {
                    let offset = Int(Double(across) - slope * (Double(along) - middle)) / 2
                    if offset >= 0, offset < bins { votes[number * bins + offset] += 1 }
                }
            }
        }
        // A line falls between two bins as often as into one.
        var peaks: [(votes: Int32, slope: Int, bin: Int)] = []
        for number in slopes.indices {
            for bin in 0..<(bins - 1) {
                let sum = votes[number * bins + bin] + votes[number * bins + bin + 1]
                if Double(sum) >= 0.16 * Double(length) { peaks.append((sum, number, bin)) }
            }
        }
        peaks.sort { $0.votes > $1.votes }
        // A long edge also shows up as many lines that cross it at a slant. Each pixel
        // counts for one line only, so those have nothing left.
        var free = map
        let least = max(8, 4 * length / 25)
        var chosen: [Line] = []
        for peak in peaks {
            var line = Line(offset: Double(2 * peak.bin + 2), slope: slopes[peak.slope])
            var own: [Int] = [], sum = 0
            line.sums = (0..<length).map { along in
                let across = Int((line.offset + line.slope * (Double(along) - middle)).rounded())
                var isHit = false
                for near in (across - 2)...(across + 2) where near >= 0 && near < breadth {
                    let pixel = index(along, near)
                    if map[pixel] { isHit = true }
                    if free[pixel] { own.append(pixel) }
                }
                if isHit { sum += 1 }
                return sum
            }
            guard own.count >= least else { continue }
            for pixel in own { free[pixel] = false }
            chosen.append(line)
            if chosen.count == 26 { break }
        }
        return chosen
    }

    /// Every rectangle, seen straight on or a little from the side, whose sides are long
    /// edges of the frame. At most two sides may be the frame's own,
    /// or three where a column is split off.
    static func quads(in edges: EdgeMap) -> [Quad] {
        let width = Double(edges.width), height = Double(edges.height)
        guard edges.width > 40, edges.height > 40 else { return [] }
        let border = { (offset: Double) in Line(offset: offset, slope: 0, isBorder: true) }
        let level = lines(in: edges.level, length: edges.width, breadth: edges.height) { $1 * edges.width + $0 } + [border(0), border(height)]
        let upright = lines(in: edges.upright, length: edges.height, breadth: edges.width) { $0 * edges.width + $1 } + [border(0), border(width)]

        func meet(_ h: Line, _ v: Line) -> CGPoint {
            // y = a + s (x - w/2) and x = b + r (y - h/2)
            let y = (h.offset + h.slope * (v.offset - v.slope * height / 2 - width / 2)) / (1 - h.slope * v.slope)
            return CGPoint(x: v.offset + v.slope * (y - height / 2), y: y)
        }

        var found: [(quad: Quad, score: Double)] = []
        for top in level {
            for bottom in level where bottom.offset - top.offset > 0.25 * height {
                let from = max(0, top.offset), to = min(height, bottom.offset)
                let sides = upright.filter { $0.share(from: from + 3, to: to - 3) >= 0.5 }
                for left in sides {
                    for right in sides where right.offset - left.offset > 0.25 * width {
                        let borders = [top, bottom, left, right].filter(\.isBorder).count
                        // A slide beside a column with the speaker has one side of its own.
                        let isColumn = borders == 3 && top.isBorder && bottom.isBorder
                        guard borders <= 2 || isColumn else { continue }
                        let a = meet(top, left), b = meet(top, right), c = meet(bottom, right), d = meet(bottom, left)
                        let shares = [
                            top.share(from: Double(a.x) + 3, to: Double(b.x) - 3), bottom.share(from: Double(d.x) + 3, to: Double(c.x) - 3),
                            left.share(from: Double(a.y) + 3, to: Double(d.y) - 3), right.share(from: Double(b.y) + 3, to: Double(c.y) - 3),
                        ]
                        guard shares.allSatisfy({ $0 >= 0.5 }), shares.reduce(0, +) >= (isColumn ? 3.8 : 2.8) else { continue }
                        let wide = Double(b.x - a.x + c.x - d.x) / 2, high = Double(d.y - a.y + c.y - b.y) / 2
                        guard (borders == 0 ? 1.15...2.0 : 0.95...2.6).contains(wide / high) else { continue }
                        let quad = quad([a, b, c, d].map {
                            CGPoint(x: min(1, max(0, $0.x / width)), y: min(1, max(0, $0.y / height)))
                        })
                        guard area(quad) >= 0.07, area(quad) <= 0.96 else { continue }
                        found.append((quad, shares.reduce(0, +) - 0.15 * Double(borders)))
                    }
                }
            }
        }
        found.sort { $0.score > $1.score }
        var kept: [Quad] = []
        for item in found where !kept.contains(where: { distance($0, item.quad) < 0.012 }) {
            kept.append(item.quad)
            if kept.count == 40 { break }
        }
        return kept
    }

    // MARK: - The exact edge

    /// `window` with its sides laid on the real edges, measured on the full pictures of
    /// a few of its frames.
    static func refined(_ window: Window, looks: [Look?], frame: (Int) -> CGImage?) -> Window {
        let frames = window.frames.sorted()
        let sample = frames.count <= 5 ? frames : (0..<5).map { frames[(2 * $0 + 1) * frames.count / 10] }
        let measured = sample.compactMap { index in
            autoreleasepool { frame(index).flatMap { Pixels($0, width: 1920) }.map { refined(window.quad, on: $0) } }
        }
        guard !measured.isEmpty else { return window }
        var window = window
        window.quad = median(measured)
        return window
    }

    /// `quad` with each side moved to the strongest edge near it.
    static func refined(_ quad: Quad, on pixels: Pixels) -> Quad {
        let width = Double(pixels.width), height = Double(pixels.height)
        let points = corners(quad).map { (x: Double($0.x) * width, y: Double($0.y) * height) }
        let reach = max(3, Int(width * 0.008))

        func light(_ x: Int, _ y: Int) -> SIMD3<Float> {
            let at = (min(max(0, y), pixels.height - 1) * pixels.width + min(max(0, x), pixels.width - 1)) * 4
            return SIMD3(Float(pixels.bytes[at]), Float(pixels.bytes[at + 1]), Float(pixels.bytes[at + 2]))
        }

        // Each side as two points; moved across itself at both ends.
        let sides = (0..<4).map { side -> (x0: Double, y0: Double, x1: Double, y1: Double) in
            let a = points[side], b = points[(side + 1) % 4]
            if isBorder(corners(quad)[side], corners(quad)[(side + 1) % 4]) { return (a.x, a.y, b.x, b.y) }
            let isLevel = side % 2 == 0
            var offsets: [(t: Double, offset: Double)] = []
            for step in 0..<80 {
                let t = 0.04 + 0.92 * Double(step) / 79
                let x = a.x + (b.x - a.x) * t, y = a.y + (b.y - a.y) * t
                var best: Float = 14, at: Double?
                for offset in -reach...reach {
                    let px = Int(x.rounded()) + (isLevel ? 0 : offset), py = Int(y.rounded()) + (isLevel ? offset : 0)
                    let apart = isLevel ? light(px, py) - light(px, py - 1) : light(px, py) - light(px - 1, py)
                    let strength = max(abs(apart.x), abs(apart.y), abs(apart.z))
                    if strength > best { best = strength; at = Double(offset) + (isLevel ? y.rounded() - y : x.rounded() - x) }
                }
                if let at { offsets.append((t, at)) }
            }
            guard offsets.count >= 20 else { return (a.x, a.y, b.x, b.y) }
            let (start, end) = steadyLine(offsets)
            return isLevel ? (a.x, a.y + start, b.x, b.y + end) : (a.x + start, a.y, b.x + end, b.y)
        }
        let moved = (0..<4).map { corner -> CGPoint in
            let p = sides[(corner + 3) % 4], q = sides[corner]
            let d = (p.x1 - p.x0) * (q.y1 - q.y0) - (p.y1 - p.y0) * (q.x1 - q.x0)
            guard abs(d) > 1e-6 else { return corners(quad)[corner] }
            let t = ((q.x0 - p.x0) * (q.y1 - q.y0) - (q.y0 - p.y0) * (q.x1 - q.x0)) / d
            return CGPoint(x: min(1, max(0, (p.x0 + t * (p.x1 - p.x0)) / width)), y: min(1, max(0, (p.y0 + t * (p.y1 - p.y0)) / height)))
        }
        return SlideCutout.quad(moved)
    }

    /// The line most of the points agree on, as its values at 0 and at 1.
    static func steadyLine(_ points: [(t: Double, offset: Double)]) -> (start: Double, end: Double) {
        var best = (count: 0, start: 0.0, end: 0.0)
        for i in stride(from: 0, to: points.count, by: 3) {
            for j in stride(from: i + points.count / 3, to: points.count, by: 3) {
                let slope = (points[j].offset - points[i].offset) / (points[j].t - points[i].t)
                let start = points[i].offset - slope * points[i].t
                let count = points.reduce(0) { $0 + (abs(start + slope * $1.t - $1.offset) <= 1 ? 1 : 0) }
                if count > best.count { best = (count, start, start + slope) }
            }
        }
        return 3 * best.count >= points.count ? (best.start, best.end) : (0, 0)
    }

    // MARK: - Cutting

    private static let context = CIContext(options: [.cacheIntermediates: false])

    /// The slide straightened (perspective corrected) at its natural size; nil if it
    /// can't be cut.
    static func cut(_ image: CGImage, to quad: Quad) -> CGImage? {
        let width = CGFloat(image.width), height = CGFloat(image.height)
        let points = corners(quad).map { CGPoint(x: $0.x * width, y: $0.y * height) }
        guard points.allSatisfy({ $0.x.isFinite && $0.y.isFinite }), area(quad) > 0.01 else { return nil }
        let box = CGRect(x: 0, y: 0, width: width, height: height)

        // Seen straight on: the pixels as they are.
        let lean = max(abs(points[0].y - points[1].y), abs(points[3].y - points[2].y), abs(points[0].x - points[3].x), abs(points[1].x - points[2].x))
        if lean <= max(2, 0.003 * width) {
            let left = max(points[0].x, points[3].x).rounded(.up), right = min(points[1].x, points[2].x).rounded(.down)
            let top = max(points[0].y, points[1].y).rounded(.up), bottom = min(points[2].y, points[3].y).rounded(.down)
            let rect = CGRect(x: left, y: top, width: right - left, height: bottom - top).intersection(box)
            guard rect.width >= 16, rect.height >= 16 else { return nil }
            return image.cropping(to: rect)
        }

        func length(_ a: CGPoint, _ b: CGPoint) -> CGFloat { hypot(a.x - b.x, a.y - b.y) }
        let wide = max(length(points[0], points[1]), length(points[3], points[2])).rounded()
        var high = max(length(points[0], points[3]), length(points[1], points[2])).rounded()
        guard wide >= 16, high >= 16 else { return nil }
        // Seen from the side a screen looks narrower than it is, so what comes out is given
        // the shape slides are made in.
        let seen = (length(points[0], points[1]) + length(points[3], points[2])) / (length(points[0], points[3]) + length(points[1], points[2]))
        switch seen {
        case 1.2..<1.45: high = (wide * 3 / 4).rounded()
        case 1.45..<2: high = (wide * 9 / 16).rounded()
        default: break
        }
        let flipped = points.map { CIVector(x: $0.x, y: height - $0.y) }
        let straight = CIImage(cgImage: image).applyingFilter("CIPerspectiveCorrection", parameters: [
            "inputTopLeft": flipped[0], "inputTopRight": flipped[1], "inputBottomRight": flipped[2], "inputBottomLeft": flipped[3],
        ])
        let extent = straight.extent
        guard extent.width >= 1, extent.height >= 1, !extent.isInfinite else { return nil }
        let sized = straight
            .transformed(by: CGAffineTransform(translationX: -extent.minX, y: -extent.minY))
            .transformed(by: CGAffineTransform(scaleX: wide / extent.width, y: high / extent.height))
        return context.createCGImage(sized, from: CGRect(x: 0, y: 0, width: wide, height: high))
    }
}
