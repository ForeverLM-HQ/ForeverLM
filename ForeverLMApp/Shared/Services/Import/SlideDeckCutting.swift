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
    /// Whether `SlideCutout.judge` cuts without anyone looking: new captures, and the decks
    /// stored before. Off until it is good enough on talks it has not seen; until then it
    /// only proposes, to someone who checks (`StudioViewModel.cutSlides(of:as:judged:)`).
    static let isAutomatic = false

    /// In every slide block whose frames went through here. A block without it is an
    /// older one, which `StudioViewModel.cutOutSlidesOfStoredTalks()` still has to do.
    static let marker = "Slides cut out: 1"
    static let cutPrefix = "Cut: "

    /// Posted on the main actor when the pictures of a source's slides changed under
    /// their names; `object` is the source id.
    static let picturesChanged = Notification.Name("ForeverLM.slidePicturesChanged")

    /// What was found out about one frame.
    struct Change: Equatable, Sendable {
        /// The part of the frame that is the slide; nil for the whole of it.
        var cut: SlideCutout.Quad?
        /// False for people, a room or an end screen.
        var isSlide = true
        /// The frame that shows the same slide and is kept in this one's place.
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
    /// Reads and writes many files: keep it off the main actor.
    static func cutFrames(at paths: [String], judge: Judge = judge) -> [String: Change] {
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
        var kept: [(path: String, hash: SlideFrameExtraction.PerceptualHash, area: Int)] = []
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
                // The speaker walked, or the slide came up once alone and once in the
                // room: the frames differed, the slides do not. The larger one stays.
                if let shown = image(at: entry.file), let hash = SlideFrameExtraction.perceptualHash(shown) {
                    let area = shown.width * shown.height
                    if let same = kept.firstIndex(where: { $0.hash.distance(to: hash) <= sameSlideDistance }) {
                        if 2 * area > 3 * kept[same].area {
                            let smaller = kept[same].path
                            for (path, other) in changes where other.repeatOf == smaller { changes[path]?.repeatOf = entry.path }
                            changes[smaller]?.repeatOf = entry.path
                            kept[same] = (entry.path, hash, area)
                        } else {
                            change.repeatOf = kept[same].path
                        }
                    } else {
                        kept.append((entry.path, hash, area))
                    }
                }
                changes[entry.path] = change
            }
        }
        return changes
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

    /// The slides among `frames`, cut out, each on screen whenever one of its repeats
    /// was. Empty when none of them is a slide; the files are then as they were.
    static func slides(among frames: [SlideFrameExtraction.SlideFrame], judge: Judge = judge) -> [SlideFrameExtraction.SlideFrame] {
        for frame in frames {
            // Left by an earlier capture of the same video, under the same names.
            if let file = StorageService.locateSourceFile(frame.localImagePath) {
                try? FileManager.default.removeItem(at: wholeFrameURL(for: URL(fileURLWithPath: file)))
            }
        }
        let changes = cutFrames(at: frames.map(\.localImagePath), judge: judge)
        let windows = shownWindows(changes, windows: Dictionary(frames.map { ($0.localImagePath, $0.windows) }, uniquingKeysWith: +))
        let slides = frames.compactMap { frame -> SlideFrameExtraction.SlideFrame? in
            let change = changes[frame.localImagePath] ?? Change()
            guard change.isShown else { return nil }
            var slide = frame
            slide.cut = change.cut
            slide.windows = windows[frame.localImagePath] ?? frame.windows
            return slide
        }
        guard !slides.isEmpty else { return [] }
        let paths = Set(slides.map(\.localImagePath))
        for frame in frames where !paths.contains(frame.localImagePath) {
            guard let path = StorageService.locateSourceFile(frame.localImagePath) else { continue }
            let file = URL(fileURLWithPath: path)
            try? FileManager.default.removeItem(at: file)
            try? FileManager.default.removeItem(at: wholeFrameURL(for: file))
        }
        return slides.sorted { ($0.windows.first?.start ?? $0.timeSeconds ?? 0, $0.index) < ($1.windows.first?.start ?? $1.timeSeconds ?? 0, $1.index) }
    }

    /// When each kept slide is on screen, with the times of its repeats.
    static func shownWindows(_ changes: [String: Change], windows: [String: [SlideTimeWindow]]) -> [String: [SlideTimeWindow]] {
        var shown = windows.filter { changes[$0.key]?.isShown ?? true }
        for (path, change) in changes {
            guard change.isSlide, let kept = change.repeatOf else { continue }
            shown[kept, default: []] += windows[path] ?? []
        }
        // Written once more, a deck already holds the times of its repeats.
        return shown.mapValues { times in
            times.sorted { $0.start < $1.start }.reduce(into: []) { if $0.last != $1 { $0.append($1) } }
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

    /// `content` with `changes` written into its slide block: the cuts, the frames that
    /// are hidden (`YouTubeSlideContentParser.nonSlideMarker`), and when each slide is on
    /// screen. Nil when no slide is left to show. Frames keep their numbers, so a clip
    /// or a link to one still finds it. A frame hidden before stays hidden, unless it is
    /// among `shownAgain`.
    static func applying(_ changes: [String: Change], to content: String, shownAgain: Set<String> = []) -> String? {
        guard let header = content.range(of: StoredSlideFrames.header) else { return content }
        let separator = "\n### Slide frame "
        let parts = String(content[header.lowerBound...]).components(separatedBy: separator)
        let slides = YouTubeSlideContentParser.parse(content).slides
        let windows = shownWindows(changes, windows: Dictionary(slides.map { ($0.imagePath, $0.windows) }, uniquingKeysWith: { first, _ in first }))
        guard slides.contains(where: { (!$0.isNonSlide || shownAgain.contains($0.imagePath)) && (changes[$0.imagePath]?.isShown ?? true) }) else { return nil }

        var preamble = parts[0].components(separatedBy: "\n").filter { !$0.hasPrefix("Slides cut out: ") }
        while preamble.last?.isEmpty == true { preamble.removeLast() }
        preamble += [marker, ""]

        let blocks = parts.dropFirst().map { block -> String in
            var lines = block.components(separatedBy: "\n")
            guard let imageLine = lines.firstIndex(where: { $0.hasPrefix("Image:") }) else { return block }
            let path = lines[imageLine].dropFirst("Image:".count).trimmingCharacters(in: .whitespaces)
            guard let change = changes[path] else { return block }
            if change.isShown, changes.values.contains(where: { $0.repeatOf == path }), let shown = windows[path], !shown.isEmpty {
                lines[0] = String(lines[0].prefix { $0.isNumber }) + shown.map(SlideFrameExtraction.windowLabel).joined()
            }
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
