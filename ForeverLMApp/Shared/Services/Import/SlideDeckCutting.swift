import CoreGraphics
import CoreText
import Foundation
import ImageIO

/// Makes the frames taken from a talk look like the deck they show: the slide is cut
/// out of the room, the banners and the webcams around it, and frames that only show
/// people are left out (product owner, 2026-12-30: "cut out the actual slides wherever
/// possible; so it looks just like a powerpoint").
///
/// `SlideCutout` decides what the slide is; this applies it to the files. A frame that
/// is cut keeps its file name, since papers and clips are known by it, and the whole
/// frame stays beside it in `Whole`, so a cut can be made again or taken back.
enum SlideDeckCutting {
    /// Whether slides are cut out as they are captured. The frames `SlideCutout.judge` leaves
    /// out are hidden and keep their files, because it can take writing on a blackboard
    /// for a room (2026-12-30, 19 talks it had not seen: no slide dropped, no content lost).
    static let cutsNewTalks = true
    /// Whether the decks captured before are cut without anyone looking. They are cut by
    /// someone who checks them instead (`StudioViewModel.cutSlides(of:as:judged:)`).
    static let cutsStoredTalks = false

    /// In every slide block whose frames went through here. A block without it is an
    /// older one, which `StudioViewModel.cutOutSlidesOfStoredTalks()` still has to do.
    static let marker = "Slides cut out: 1"
    static let cutPrefix = "Cut: "
    /// In every slide block whose slides that build up went through `joined(_:)`. A block
    /// without it is an older one, which `StudioViewModel.joinSlideStepsOfStoredTalks()` does.
    static let stepsMarker = "Steps joined: 1"

    /// Posted on the main actor when the pictures of a source's slides changed under
    /// their names; `object` is the source id.
    static let picturesChanged = Notification.Name("ForeverLM.slidePicturesChanged")

    /// What was found out about one frame.
    struct Change: Equatable, Sendable {
        /// The part of the frame that is the slide; nil for the whole of it.
        var cut: SlideCutout.Quad?
        /// False for people, a room or an end screen.
        var isSlide = true
        /// The frame that shows the same slide and is kept in this one's place: a repeat, or
        /// the last step of a slide that builds up.
        var repeatOf: String?

        var isShown: Bool { isSlide && repeatOf == nil }
    }

    typealias Judge = @Sendable (Int, (Int) -> CGImage?) -> [SlideCutout.Verdict]
    static let judge: Judge = { count, frame in SlideCutout.judge(count: count, frame: frame) }

    /// Two cut slides this close are one. Stricter than `duplicateDistance`: a cut slide
    /// has no room around it that moves, and slides of one template differ by little.
    static let sameSlideDistance = 8

    // MARK: - Files

    /// Where the whole frame of a cut slide is kept.
    static func wholeFrameURL(for file: URL) -> URL {
        file.deletingLastPathComponent().appendingPathComponent("Whole", isDirectory: true).appendingPathComponent(file.lastPathComponent)
    }

    /// Cuts the frames at `paths` (as a slide block names them), all of one deck, and
    /// says what became of each. A frame whose file is missing is left out of the answer.
    /// `joinsSteps` keeps only the last step of a slide that builds up.
    /// Reads and writes many files: keep it off the main actor.
    static func cutFrames(at paths: [String], joinsSteps: Bool = true, judge: Judge = judge) -> [String: Change] {
        let files = paths.compactMap { path -> (path: String, file: URL)? in
            StorageService.locateSourceFile(path).map { (path, URL(fileURLWithPath: $0)) }
        }
        guard !files.isEmpty else { return [:] }
        // Judged from the whole frames, so doing it again never cuts a cut slide.
        let verdicts = judge(files.count) { index in
            guard files.indices.contains(index) else { return nil }
            let whole = wholeFrameURL(for: files[index].file)
            return image(at: FileManager.default.fileExists(atPath: whole.path) ? whole : files[index].file)
        }

        var changes: [String: Change] = [:]
        var shown: [(path: String, picture: SlidePicture)] = []
        for (index, entry) in files.enumerated() {
            autoreleasepool {
                var change = Change()
                let whole = wholeFrameURL(for: entry.file)
                let hasWhole = FileManager.default.fileExists(atPath: whole.path)
                switch index < verdicts.count ? verdicts[index] : .whole {
                case .notSlide:
                    change.isSlide = false
                    changes[entry.path] = change
                    return
                case .cut(let quad):
                    if let full = image(at: hasWhole ? whole : entry.file), let slide = SlideCutout.cut(full, to: quad),
                       store(slide, at: entry.file, keepingWhole: hasWhole ? nil : whole) {
                        change.cut = quad
                    }
                case .whole:
                    // Cut once, and not any more.
                    if hasWhole, let data = try? Data(contentsOf: whole) { try? data.write(to: entry.file, options: .atomic) }
                }
                changes[entry.path] = change
                if let picture = image(at: entry.file) {
                    shown.append((entry.path, SlidePicture(picture, seesSteps: joinsSteps)))
                }
            }
        }

        func show(_ kept: String, for path: String) {
            for (other, change) in changes where change.repeatOf == path { changes[other]?.repeatOf = kept }
            changes[path]?.repeatOf = kept
        }
        // Before repeats: the last step can look like the first but for one line, and it is
        // the one to keep.
        for (step, last) in joined(shown.map { ($0.path, $0.picture.look) }) { show(last, for: step) }
        // The speaker walked, or the slide came up once alone and once in the
        // room: the frames differed, the slides do not. The larger or more finished one stays.
        var kept: [(path: String, hash: SlideFrameExtraction.PerceptualHash, picture: SlidePicture)] = []
        for entry in shown where changes[entry.path]?.repeatOf == nil {
            guard let hash = entry.picture.hash else { continue }
            guard let same = kept.firstIndex(where: { $0.hash.distance(to: hash) <= sameSlideDistance }) else {
                kept.append((entry.path, hash, entry.picture))
                continue
            }
            if entry.picture.isBetter(than: kept[same].picture) {
                show(entry.path, for: kept[same].path)
                kept[same] = (entry.path, hash, entry.picture)
            } else {
                show(kept[same].path, for: entry.path)
            }
        }
        return changes
    }

    // MARK: - Pictures taken again

    /// What became of a stored deck whose pictures were taken again.
    struct Retaken: Equatable, Sendable {
        /// The second each slide's picture now shows, by the path its block names. Those whose
        /// picture was finished already are here too: it looks the same at that second.
        var seconds: [String: Int] = [:]
        /// The slides that have a new picture.
        var replaced: Set<String> = []
        /// The slides that keep theirs because no new one had all of it.
        var different: Set<String> = []
    }

    /// Puts the finished picture of each of `slides` in place of the one stored, cut the same
    /// way and under the same name. Pictures from halfway through a slide lack what the speaker
    /// added after (`SlideFrameExtraction.captureSeconds(for:scans:videoSeconds:)`). A new one is
    /// taken only when everything on the old one is still there: one scan can take two slides
    /// for one, and a slide must not turn into another under its number.
    /// Reads and writes many files: keep it off the main actor.
    static func replacePictures(of slides: [YouTubeSlideFrameContext], with retakes: [SlideFrameExtraction.Retake]) throws -> Retaken {
        let byPath = Dictionary(grouping: retakes, by: \.imagePath)
        var result = Retaken()
        for slide in slides {
            try autoreleasepool {
                guard let takes = byPath[slide.imagePath], let file = StorageService.locateSourceFile(slide.imagePath),
                      let stored = picture(at: slide.imagePath, whole: false).map({ SlidePicture($0) }) else { return }
                var best: (take: SlideFrameExtraction.Retake, picture: SlidePicture)?, same: Double?
                for take in takes {
                    let picture = SlidePicture(slide.cut.flatMap { SlideCutout.cut(take.image, to: $0) } ?? take.image)
                    guard picture.hasAll(of: stored) else { continue }
                    if picture.isBetter(than: best?.picture ?? stored) { best = (take, picture) }
                    same = take.seconds
                }
                if let best {
                    try SlideFrameExtraction.storeRestoredFrame(best.take.image, for: .init(
                        relativePath: StorageService.relativeSourcePath(file), seconds: best.take.seconds, cut: slide.cut
                    ))
                    result.replaced.insert(slide.imagePath)
                } else if let same {
                    try SlideFrameExtraction.noteTaken(Int(same.rounded()), ofPictureAt: URL(fileURLWithPath: file))
                } else {
                    result.different.insert(slide.imagePath)
                    return
                }
                result.seconds[slide.imagePath] = Int((best?.take.seconds ?? same ?? 0).rounded())
            }
        }
        return result
    }

    // MARK: - Slides that build up

    /// A picture of a slide, as two of the same slide are compared.
    struct SlidePicture: Sendable {
        let hash: SlideFrameExtraction.PerceptualHash?
        let area: Int
        let look: StepLook?

        init(_ picture: CGImage, seesSteps: Bool = true) {
            hash = SlideFrameExtraction.perceptualHash(picture)
            area = picture.width * picture.height
            look = seesSteps ? StepLook(picture) : nil
        }

        /// Whether this is the one to keep of a slide `kept` shows too: it is much larger, or,
        /// at about the same size, has more of the slide on it.
        func isBetter(than kept: SlidePicture) -> Bool {
            if 2 * area > 3 * kept.area { return true }
            guard 3 * area >= 2 * kept.area, let look, let other = kept.look else { return false }
            return look.showsMore(than: other)
        }

        /// Whether everything on `other` is on this one, at no less than about its size.
        func hasAll(of other: SlidePicture) -> Bool {
            guard 3 * area >= 2 * other.area, let look, let before = other.look else { return false }
            return before.isKept(on: look)
        }
    }

    /// What is drawn on a slide, small, to see whether a later one still has all of it.
    struct StepLook: Sendable {
        private static let cell = 8, columns = 50, rows = 28
        private static let width = columns * cell, height = rows * cell
        /// Brightness, row by row.
        private let light: [UInt8]

        init?(_ picture: CGImage) {
            var light = [UInt8](repeating: 0, count: Self.width * Self.height)
            let drew = light.withUnsafeMutableBytes { buffer -> Bool in
                guard let context = CGContext(
                    data: buffer.baseAddress, width: Self.width, height: Self.height, bitsPerComponent: 8, bytesPerRow: Self.width,
                    space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue
                ) else { return false }
                context.interpolationQuality = .high
                context.draw(picture, in: CGRect(x: 0, y: 0, width: Self.width, height: Self.height))
                return true
            }
            guard drew else { return nil }
            self.light = light
        }

        /// Whether everything on this slide is on `later` too, in the same place. A block may
        /// be off by a pixel, since a video moves that much. A few may be lost: a pointer, a
        /// face in a webcam, an arrow drawn over something. Tried on 7,200 pairs of slides that
        /// follow each other, from 200 talks (2026-12-31).
        func isKept(on later: StepLook) -> Bool {
            let (drawn, lost) = blocks(against: later)
            return Double(lost) <= max(Double(min(2, drawn / 4)), 0.035 * Double(drawn))
        }

        /// Whether there is more of the same slide here than on `other`. Two pictures of an
        /// unchanged slide each lack a few blocks of the other, about as many both ways; a
        /// label that came up is lacking on one side only. Tried on the slides of two talks,
        /// halfway through each and at its end (2026-12-31).
        func showsMore(than other: StepLook) -> Bool {
            let added = blocks(against: other).lost
            return added >= 5 && added >= 2 * other.blocks(against: self).lost
        }

        /// The blocks with something drawn on them here, and those of them `other` lacks.
        private func blocks(against other: StepLook) -> (drawn: Int, lost: Int) {
            var drawn = 0, lost = 0
            for row in 0..<Self.rows {
                for column in 0..<Self.columns {
                    switch isBlockKept(row: row, column: column, on: other) {
                    case nil: break
                    case true?: drawn += 1
                    case false?: drawn += 1; lost += 1
                    }
                }
            }
            return (drawn, lost)
        }

        /// Nil for a block with nothing drawn on it.
        private func isBlockKept(row: Int, column: Int, on later: StepLook) -> Bool? {
            let count = Self.cell * Self.cell, top = row * Self.cell, left = column * Self.cell
            var sum = 0, squares = 0
            for y in top..<top + Self.cell {
                for x in left..<left + Self.cell {
                    let value = Int(light[y * Self.width + x])
                    sum += value
                    squares += value * value
                }
            }
            let spread = Self.spread(sum: sum, squares: squares, count: count)
            guard spread > 5 else { return nil }
            for (down, right) in [(0, 0), (0, 1), (0, -1), (1, 0), (-1, 0), (1, 1), (1, -1), (-1, 1), (-1, -1)] {
                guard top + down >= 0, top + down + Self.cell <= Self.height, left + right >= 0, left + right + Self.cell <= Self.width else { continue }
                var otherSum = 0, otherSquares = 0, products = 0
                for y in top..<top + Self.cell {
                    for x in left..<left + Self.cell {
                        let value = Int(light[y * Self.width + x]), other = Int(later.light[(y + down) * Self.width + x + right])
                        otherSum += other
                        otherSquares += other * other
                        products += value * other
                    }
                }
                let together = Double(products) / Double(count) - Double(sum) * Double(otherSum) / Double(count * count)
                if together >= 0.45 * (spread * Self.spread(sum: otherSum, squares: otherSquares, count: count) + 4) { return true }
            }
            return false
        }

        private static func spread(sum: Int, squares: Int, count: Int) -> Double {
            let mean = Double(sum) / Double(count)
            return max(0, Double(squares) / Double(count) - mean * mean).squareRoot()
        }
    }

    /// The steps of slides that build up, each with the last step, which has all of them on it
    /// (product owner, 2026-12-31: "in case there are animations in the slides; let's just keep
    /// the last one"). `slides` are one deck's, in order; a slide that changes or drops what was
    /// there is a slide of its own.
    static func joined(_ slides: [(path: String, look: StepLook?)]) -> [String: String] {
        var steps: [String: String] = [:]
        var build: [(path: String, look: StepLook)] = []
        func close() {
            guard let last = build.last else { return }
            for step in build.dropLast() { steps[step.path] = last.path }
            build = []
        }
        for slide in slides {
            guard let look = slide.look else {
                close()
                continue
            }
            // Against every step so far, or a little lost each time would add up.
            if !build.allSatisfy({ $0.look.isKept(on: look) }) { close() }
            build.append((slide.path, look))
        }
        close()
        return steps
    }

    private static func store(_ slide: CGImage, at file: URL, keepingWhole whole: URL?) -> Bool {
        do {
            if let whole {
                try FileManager.default.createDirectory(at: whole.deletingLastPathComponent(), withIntermediateDirectories: true)
                try FileManager.default.copyItem(at: file, to: whole)
            }
            try SlideFrameExtraction.writeJPEG(slide, to: file)
            return true
        } catch {
            return false
        }
    }

    private static func image(at file: URL) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(file as CFURL, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, nil)
    }

    // MARK: - Looking over a deck

    static let framesPerSheet = 20
    private static let sheetColumns = 4
    private static let thumbnail = CGSize(width: 400, height: 225)

    /// Twenty frames in one picture, each with its number in the top left corner, so
    /// whoever cuts a talk by eye sees a camera shot at a glance. JPEG.
    static func sheet(of frames: [(number: Int, path: String)], whole: Bool) -> Data? {
        let rows = (frames.count + sheetColumns - 1) / sheetColumns
        guard rows > 0, let context = CGContext(
            data: nil, width: sheetColumns * Int(thumbnail.width), height: rows * Int(thumbnail.height), bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ) else { return nil }
        context.interpolationQuality = .high
        let font = CTFontCreateWithName("Helvetica-Bold" as CFString, 20, nil)
        for (place, frame) in frames.enumerated() {
            let cell = CGRect(
                x: CGFloat(place % sheetColumns) * thumbnail.width, y: CGFloat(rows - 1 - place / sheetColumns) * thumbnail.height,
                width: thumbnail.width, height: thumbnail.height
            )
            if let picture = picture(at: frame.path, whole: whole) {
                let scale = min(cell.width / CGFloat(picture.width), cell.height / CGFloat(picture.height))
                let size = CGSize(width: CGFloat(picture.width) * scale, height: CGFloat(picture.height) * scale)
                context.draw(picture, in: CGRect(x: cell.minX, y: cell.maxY - size.height, width: size.width, height: size.height))
            }
            let line = CTLineCreateWithAttributedString(NSAttributedString(string: "\(frame.number)", attributes: [
                NSAttributedString.Key(kCTFontAttributeName as String): font,
                NSAttributedString.Key(kCTForegroundColorAttributeName as String): CGColor(red: 1, green: 1, blue: 1, alpha: 1),
            ]))
            let width = CTLineGetTypographicBounds(line, nil, nil, nil)
            context.setFillColor(red: 0.8, green: 0, blue: 0, alpha: 1)
            context.fill(CGRect(x: cell.minX, y: cell.maxY - 26, width: width + 10, height: 26))
            context.textPosition = CGPoint(x: cell.minX + 5, y: cell.maxY - 20)
            CTLineDraw(line, context)
        }
        return context.makeImage().flatMap { jpeg($0) }
    }

    /// The frame as the camera took it (`whole`), or as the deck shows it.
    static func picture(at path: String, whole: Bool) -> CGImage? {
        guard let stored = StorageService.locateSourceFile(path) else { return nil }
        let file = URL(fileURLWithPath: stored), wholeFile = wholeFrameURL(for: file)
        return image(at: whole && FileManager.default.fileExists(atPath: wholeFile.path) ? wholeFile : file)
    }

    static func jpeg(_ image: CGImage) -> Data? {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, "public.jpeg" as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: 0.8] as CFDictionary)
        return CGImageDestinationFinalize(destination) ? data as Data : nil
    }

    // MARK: - A deck just taken

    /// `frames` with the slides cut out, each on screen whenever one of its repeats was, and
    /// the others marked. Empty when none of them is a slide.
    static func slides(among frames: [SlideFrameExtraction.SlideFrame], judge: Judge = judge) -> [SlideFrameExtraction.SlideFrame] {
        for frame in frames {
            // Left by an earlier capture of the same video, under the same names.
            if let file = StorageService.locateSourceFile(frame.localImagePath) {
                try? FileManager.default.removeItem(at: wholeFrameURL(for: URL(fileURLWithPath: file)))
            }
        }
        let changes = cutFrames(at: frames.map(\.localImagePath), judge: judge)
        let windows = shownWindows(changes, windows: Dictionary(frames.map { ($0.localImagePath, $0.windows) }, uniquingKeysWith: +))
        let slides = frames.map { frame in
            let change = changes[frame.localImagePath] ?? Change()
            var slide = frame
            slide.cut = change.cut
            slide.isShown = change.isShown
            slide.windows = windows[frame.localImagePath] ?? frame.windows
            return slide
        }
        return slides.contains(where: \.isShown) ? slides : []
    }

    /// When each kept slide is on screen, with the times of its repeats.
    static func shownWindows(_ changes: [String: Change], windows: [String: [SlideTimeWindow]]) -> [String: [SlideTimeWindow]] {
        var shown = windows.filter { changes[$0.key]?.isShown ?? true }
        for (path, change) in changes {
            guard change.isSlide, let kept = change.repeatOf else { continue }
            shown[kept, default: []] += windows[path] ?? []
        }
        return shown.mapValues(united)
    }

    /// `times` in order, those that touch or overlap as one: the steps of a slide follow each
    /// other, and written once more a deck already holds the times of its repeats.
    static func united(_ times: [SlideTimeWindow]) -> [SlideTimeWindow] {
        times.sorted { ($0.start, $0.end ?? .infinity) < ($1.start, $1.end ?? .infinity) }.reduce(into: []) { united, time in
            if let last = united.last, last == time { return }
            if let last = united.last, let end = last.end, let nextEnd = time.end, time.start <= end + 1 {
                united[united.count - 1] = SlideTimeWindow(start: last.start, end: max(end, nextEnd))
            } else {
                united.append(time)
            }
        }
    }

    /// `times` without `others`: a slide shown again by itself has its own times back.
    static func times(_ times: [SlideTimeWindow], without others: [SlideTimeWindow]) -> [SlideTimeWindow] {
        others.reduce(times) { left, other in
            guard let from = other.end else { return left }
            return left.flatMap { time -> [SlideTimeWindow] in
                guard let end = time.end, other.start < end, from > time.start else { return [time] }
                return [SlideTimeWindow(start: time.start, end: other.start), SlideTimeWindow(start: from, end: end)]
                    .filter { ($0.end ?? 0) - $0.start >= 1 }
            }
        }
    }

    // MARK: - The stored block

    /// A cut as the block keeps it: the four corners from the top left, clockwise, in
    /// fractions of the frame. A frame taken again (`SlideFrameRestorer`) is cut by it.
    static func line(for quad: SlideCutout.Quad) -> String {
        cutPrefix + [quad.topLeft, quad.topRight, quad.bottomRight, quad.bottomLeft]
            .map { String(format: "%.4f,%.4f", locale: Locale(identifier: "en_US_POSIX"), Double($0.x), Double($0.y)) }
            .joined(separator: " ")
    }

    static func quad(fromLine line: String) -> SlideCutout.Quad? {
        guard line.hasPrefix(cutPrefix) else { return nil }
        let corners = line.dropFirst(cutPrefix.count).split(separator: " ").compactMap { pair -> CGPoint? in
            let numbers = pair.split(separator: ",").compactMap { Double($0) }
            guard numbers.count == 2, numbers.allSatisfy({ (-0.5...1.5).contains($0) }) else { return nil }
            return CGPoint(x: numbers[0], y: numbers[1])
        }
        guard corners.count == 4 else { return nil }
        return SlideCutout.Quad(topLeft: corners[0], topRight: corners[1], bottomRight: corners[2], bottomLeft: corners[3])
    }

    /// The second a picture taken again shows, as the block keeps it. The other Mac takes its
    /// own copy from the video at that second (`SlideFrameRestorer`).
    private static let takenPrefix = "Taken: "

    static func takenSeconds(fromLine line: String) -> Int? {
        guard line.hasPrefix(takenPrefix), let seconds = Int(line.dropFirst(takenPrefix.count)), seconds >= 0 else { return nil }
        return seconds
    }

    /// `content` with the second each slide's picture now shows, by the path its block names.
    static func noting(taken: [String: Int], in content: String) -> String {
        guard let header = content.range(of: StoredSlideFrames.header) else { return content }
        let separator = "\n### Slide frame "
        let parts = String(content[header.lowerBound...]).components(separatedBy: separator)
        let blocks = parts.dropFirst().map { block -> String in
            var lines = block.components(separatedBy: "\n")
            guard let imageLine = lines.firstIndex(where: { $0.hasPrefix("Image:") }),
                  let seconds = taken[lines[imageLine].dropFirst("Image:".count).trimmingCharacters(in: .whitespaces)] else { return block }
            lines.removeAll { takenSeconds(fromLine: $0) != nil }
            lines.insert(takenPrefix + String(seconds), at: imageLine + 1)
            return lines.joined(separator: "\n")
        }
        return String(content[..<header.lowerBound]) + ([parts[0]] + blocks).joined(separator: separator)
    }

    /// `content` with `changes` written into its slide block: the cuts, the frames that
    /// are hidden (`YouTubeSlideContentParser.nonSlideMarker`), and when each slide is on
    /// screen. Nil when no slide is left to show. Frames keep their numbers, so a clip
    /// or a link to one still finds it. A frame hidden before stays hidden, unless it is
    /// among `shownAgain`. `stepsJoined` says that slides that build up were looked for.
    static func applying(_ changes: [String: Change], to content: String, shownAgain: Set<String> = [], stepsJoined: Bool = false) -> String? {
        guard let header = content.range(of: StoredSlideFrames.header) else { return content }
        let separator = "\n### Slide frame "
        let parts = String(content[header.lowerBound...]).components(separatedBy: separator)
        let slides = YouTubeSlideContentParser.parse(content).slides
        var windows = shownWindows(changes, windows: Dictionary(slides.map { ($0.imagePath, $0.windows) }, uniquingKeysWith: { first, _ in first }))
        var retimed = Set(changes.values.compactMap(\.repeatOf))
        for back in slides where back.isNonSlide && shownAgain.contains(back.imagePath) && changes[back.imagePath]?.isShown == true {
            for slide in slides where !slide.isNonSlide && slide.imagePath != back.imagePath {
                guard let held = windows[slide.imagePath] else { continue }
                let left = times(held, without: back.windows)
                if left != held, !left.isEmpty {
                    windows[slide.imagePath] = left
                    retimed.insert(slide.imagePath)
                }
            }
        }
        guard slides.contains(where: { (!$0.isNonSlide || shownAgain.contains($0.imagePath)) && (changes[$0.imagePath]?.isShown ?? true) }) else { return nil }

        var preamble = parts[0].components(separatedBy: "\n")
        let stepsWereJoined = preamble.contains(stepsMarker)
        preamble.removeAll { $0.hasPrefix("Slides cut out: ") || $0.hasPrefix("Steps joined: ") }
        while preamble.last?.isEmpty == true { preamble.removeLast() }
        preamble += stepsJoined || stepsWereJoined ? [marker, stepsMarker, ""] : [marker, ""]

        let blocks = parts.dropFirst().map { block -> String in
            var lines = block.components(separatedBy: "\n")
            guard let imageLine = lines.firstIndex(where: { $0.hasPrefix("Image:") }) else { return block }
            let path = lines[imageLine].dropFirst("Image:".count).trimmingCharacters(in: .whitespaces)
            if changes[path]?.isShown ?? true, retimed.contains(path), let shown = windows[path], !shown.isEmpty {
                lines[0] = String(lines[0].prefix { $0.isNumber }) + shown.map(SlideFrameExtraction.windowLabel).joined()
            }
            guard let change = changes[path] else { return lines.joined(separator: "\n") }
            if change.isShown, shownAgain.contains(path) {
                lines.removeAll { $0.trimmingCharacters(in: .whitespaces) == YouTubeSlideContentParser.nonSlideMarker }
            }
            var added: [String] = []
            if let cut = change.cut { added.append(line(for: cut)) }
            let isMarked = lines.contains { $0.trimmingCharacters(in: .whitespaces) == YouTubeSlideContentParser.nonSlideMarker }
            if !change.isShown, !isMarked { added.append(YouTubeSlideContentParser.nonSlideMarker) }
            lines.removeAll { quad(fromLine: $0) != nil }
            let image = lines.firstIndex { $0.hasPrefix("Image:") } ?? imageLine
            lines.insert(contentsOf: added, at: image + 1)
            return lines.joined(separator: "\n")
        }
        return String(content[..<header.lowerBound]) + ([preamble.joined(separator: "\n")] + blocks).joined(separator: separator)
    }
}
