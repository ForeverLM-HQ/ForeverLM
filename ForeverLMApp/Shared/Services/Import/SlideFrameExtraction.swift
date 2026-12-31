import AppKit
import AVFoundation
import Foundation
import OSLog
import Vision

/// Why a slide extraction stopped.
///
/// Shared by both extraction paths, so the reader and the MCP tools surface one vocabulary
/// of failures. The storyboard cases can only arise on the YouTube path, which is the only
/// one that has a storyboard to parse.
enum SlideExtractionError: LocalizedError, Equatable {
    case invalidURL
    case noStoryboardAvailable
    case invalidStoryboardSpec
    case noSlideFramesExtracted
    case unreadableRecording
    case recordingHasNoVideo
    case noVideoStream
    /// Slides were only wanted from a talk that has them, and this is not one.
    case videoShowsNoSlides
    case momentOutOfRange(seconds: Double, durationSeconds: Double)
    case momentUnreachable(seconds: Double)

    var errorDescription: String? {
        switch self {
        case .invalidURL:
            return "Invalid YouTube URL."
        case .noStoryboardAvailable:
            return "No YouTube storyboard images are available for this video."
        case .invalidStoryboardSpec:
            return "YouTube returned an unsupported storyboard format."
        case .noSlideFramesExtracted:
            return "No distinct slide frames could be extracted."
        case .unreadableRecording:
            return "This recording could not be opened for reading frames."
        case .recordingHasNoVideo:
            return "This recording is audio only, so it has no slides to show."
        case .noVideoStream:
            return "YouTube offered no video stream a frame could be read from."
        case .videoShowsNoSlides:
            return "This video does not show slides."
        case .momentOutOfRange(let seconds, let duration):
            return "\(SlideFrameExtraction.displayTime(seconds)) is past the end of the video, which runs \(SlideFrameExtraction.displayTime(duration))."
        case .momentUnreachable(let seconds):
            return "No frame could be read at \(SlideFrameExtraction.displayTime(seconds))."
        }
    }
}

/// The half of slide extraction that does not care where the frames came from.
///
/// Two services feed it. `YouTubeSlideExtractionService` finds slide changes in YouTube's
/// storyboard contact sheets and captures the representative frames from the video's
/// streams; `RecordingSlideExtractionService` does the same over a meeting recording already
/// on disk. Everything downstream of "here are frames on a time grid" is identical for
/// both — the perceptual hash, run detection, on-screen windows, deduplication, JPEG
/// storage, and the stored markdown block — so it lives here. That is what lets the reader
/// parse one format regardless of where a video came from, and what makes a fix to slide
/// detection land for every video at once instead of only for talks that happen to be on
/// YouTube.
enum SlideFrameExtraction {

    // MARK: - Types

    /// A stored slide image and where it sits in the video.
    ///
    /// No text. Slides are read by a vision model from the image itself, so running a
    /// separate on-device text-recognition pass over a downsampled frame would only produce a
    /// worse copy of what the model already sees.
    struct SlideFrame: Equatable, Sendable {
        let index: Int
        /// The second the stored image was taken at, near the end of the slide's run
        /// (`captureSeconds(for:scans:videoSeconds:)`).
        let timeSeconds: Double?
        /// Every stretch of the video during which this slide is on screen, from the sample
        /// runs it was detected in. A page the presenter cuts away from and back to collapses
        /// to one stored frame carrying one window per appearance. Empty when the sample grid
        /// carries no usable times.
        var windows: [SlideTimeWindow]
        let localImagePath: String
        /// The part of the captured frame the stored image is; nil for all of it.
        var cut: SlideCutout.Quad?
        /// False for a frame of people, or of a slide another frame shows: kept in the
        /// block, and not shown.
        var isShown = true
    }

    struct AppendResult: Sendable {
        let content: String
        let slideCount: Int
        let errorMessage: String?
    }

    /// Perceptual signature of one frame, as a 256-bit difference hash.
    struct PerceptualHash: Equatable, Sendable {
        let words: [UInt64]

        func distance(to other: PerceptualHash) -> Int {
            guard words.count == other.words.count else { return .max }
            return zip(words, other.words).reduce(0) { $0 + ($1.0 ^ $1.1).nonzeroBitCount }
        }
    }

    /// A stretch of consecutive samples showing the same slide.
    struct SlideRun: Equatable, Sendable {
        let startIndex: Int
        let endIndex: Int
        /// The sample nearest the moment the run's picture is taken
        /// (`captureSeconds(for:scans:videoSeconds:)`): its stand-in where no frame of the
        /// video can be had.
        let representativeIndex: Int
        let hash: PerceptualHash
    }

    /// One sample on the scan grid: a hashed low-resolution frame and the moment it is from.
    ///
    /// Named for the storyboard tile it started life as. A recording's samples are decoded
    /// from the file rather than cropped out of a contact sheet, but they play exactly the
    /// same role — a cheap, evenly spaced signature of the picture over time.
    struct TileScan: Equatable, Sendable {
        let tileIndex: Int
        let timeSeconds: Double?
        let hash: PerceptualHash
    }

    /// Accumulates the results of `generateCGImagesAsynchronously`, whose completion handler
    /// fires once per requested time on arbitrary threads.
    ///
    /// Generic in what it keeps, because the two passes want different things from the same
    /// mechanism. The capture pass keeps the images. The scan pass hashes each frame on
    /// arrival and keeps only the 32-byte signature: a two-hour recording samples in the
    /// hundreds of frames, and holding those as `CGImage` would cost hundreds of megabytes
    /// to answer a question already settled the moment each one is hashed.
    final class FrameCollector<Value>: @unchecked Sendable {
        private let lock = AppLock()
        private let transform: (CGImage) -> Value?
        private var values: [Int64: Value] = [:]
        private var remaining: Int
        private var finished = false

        init(expected: Int, transform: @escaping (CGImage) -> Value?) {
            self.remaining = expected
            self.transform = transform
        }

        /// Returns the collected values exactly once, on the final callback.
        func record(requestedTime: CMTime, image: CGImage?) -> [Int64: Value]? {
            let value = image.flatMap(transform)
            lock.lock()
            defer { lock.unlock() }
            guard !finished else { return nil }
            if let value {
                values[requestedTime.value] = value
            }
            remaining -= 1
            guard remaining <= 0 else { return nil }
            finished = true
            return values
        }
    }

    // MARK: - Tuning

    static let slideSectionHeader = StoredSlideFrames.header
    /// Upper bound on stored slides. Generous, because the count is now driven by how
    /// many distinct slides a talk actually has rather than by a sampling budget.
    static let maxStoredFrames = 120
    static let frameTimescale: CMTimeScale = 600
    /// How far a captured moment may sit from the second asked for. Tight on purpose; see
    /// `captureMomentFrame(asset:seconds:maximumSize:)`.
    static let momentToleranceSeconds: Double = 0.1

    /// dHash grid. 16 columns of comparisons across 16 rows gives a 256-bit signature.
    /// The previous 8x8 average hash could not tell apart two slides sharing a template
    /// but listing different papers, which is exactly the case that matters most here.
    static let hashGridSize = 16
    /// Distance above which consecutive samples are treated as a slide change.
    static let transitionDistance = 32
    /// Distance below which a stored frame is treated as a repeat of one already kept.
    /// Deliberately strict: only near-identical frames collapse, so template-similar slides
    /// survive. Applied to the captured frame, never to the scan sample — see `repeatIndex`.
    static let duplicateDistance = 12
    /// A run must hold still for at least this many consecutive samples. Filters out
    /// transition animations and handheld footage, which never stabilize.
    static let minimumStableTiles = 2
    /// …and for at least this long in wall-clock terms. Sample intervals vary widely by
    /// video — a 19-minute talk was observed at 10s per storyboard tile, where two tiles is
    /// already 20 seconds, while a denser grid can put two samples inside 4. Expressing the
    /// floor in seconds keeps the filter meaning the same thing at either density.
    static let minimumStableSeconds: Double = 8
    /// How long before the last sample of a run its picture is taken. The scan and the
    /// capture may each settle on a frame up to a second from the one asked for, so the last
    /// sample proves the slide was up only until a second before its time, and the capture
    /// can land a second late.
    static let captureLeadSeconds: Double = 2
    /// How far apart a slide is looked at after its last sample (`SlideEnding`).
    static let endingStepSeconds: Double = 2
    /// Frames held at a time while slides are looked at to their end: 1080p ones are 8 MB each.
    static let endingBatchFrames = 30

    // MARK: - Detection

    /// Splits a temporal hash sequence into stable runs, one per continuous stretch of
    /// unchanging picture.
    ///
    /// A run is not the same thing as a distinct slide, and trying to make it one here does
    /// not work. A cutaway to the presenter splits a single deck page into two runs, and a
    /// locked-off camera on the podium holds still enough to form a run of its own. Repeats
    /// are collapsed downstream against the captured frames, where the evidence is good
    /// enough to recognize them — see `repeatIndex`.
    static func detectSlideRuns(
        hashes: [PerceptualHash],
        tileIntervalSeconds: Double? = nil
    ) -> [SlideRun] {
        guard !hashes.isEmpty else { return [] }

        var stableTiles = minimumStableTiles
        if let tileIntervalSeconds, tileIntervalSeconds > 0 {
            stableTiles = max(stableTiles, Int((minimumStableSeconds / tileIntervalSeconds).rounded(.up)))
        }
        let requiredTiles = max(1, min(stableTiles, hashes.count))
        var runs: [SlideRun] = []
        var runStart = 0

        func closeRun(endingAt end: Int) {
            let length = end - runStart + 1
            guard length >= requiredTiles else { return }
            let lead = tileIntervalSeconds.map { $0 > 0 ? Int((captureLeadSeconds / $0).rounded()) : 0 } ?? 0
            let representative = max(runStart, end - lead)
            runs.append(SlideRun(
                startIndex: runStart,
                endIndex: end,
                representativeIndex: representative,
                hash: hashes[representative]
            ))
        }

        for index in 1..<max(1, hashes.count) where hashes[index].distance(to: hashes[index - 1]) > transitionDistance {
            closeRun(endingAt: index - 1)
            runStart = index
        }
        closeRun(endingAt: hashes.count - 1)
        return runs
    }

    /// When the picture of a run's slide is taken: just before the run ends, when everything
    /// the presenter adds to the slide is on it.
    ///
    /// A slide built up in small steps is one run, since no step reaches
    /// `transitionDistance`, so a frame from the middle of it lacks whatever came later. In
    /// one 53-run talk that was 15 slides, one of them a diagram whose arrows pointed at
    /// labels not there yet. One whole sample before the end is too early as well: samples
    /// are up to 10 seconds apart, and a conclusion is often up for less than two of them.
    ///
    /// The last storyboard sample of a video can be dated past its end, where there is no
    /// frame to take; `videoSeconds` is the video's length, when known.
    static func captureSeconds(for run: SlideRun, scans: [TileScan], videoSeconds: Double? = nil) -> Double? {
        guard run.startIndex >= 0,
              run.startIndex <= run.endIndex,
              run.endIndex < scans.count,
              let first = scans[run.startIndex].timeSeconds,
              let last = scans[run.endIndex].timeSeconds else { return nil }
        return max(first, min(last, videoSeconds ?? last) - captureLeadSeconds)
    }

    /// A slide's picture, taken at `seconds`, and the moments after it at which the slide may
    /// have more on it.
    ///
    /// What a speaker adds last is often up for a few seconds only: it comes after the slide's
    /// last sample, or fills one sample alone, too short a stretch to be a run. In one 50-slide
    /// talk seven slides ended like that, and a whole part was missing from each.
    struct SlideEnding {
        let seconds: Double
        let later: [Double]
        /// Where the slide is in the frame, when that is known.
        var cut: SlideCutout.Quad?

        /// `last` is the slide's last sample, and `next` the first one of the slide after it.
        init(seconds: Double, last: Double, next: Double?, interval: Double, videoSeconds: Double?, cut: SlideCutout.Quad? = nil) {
            self.seconds = seconds
            self.cut = cut
            let end = min(next ?? .infinity, last + 3 * interval, videoSeconds ?? .infinity)
            later = interval > 0 ? Array(stride(from: max(last, seconds + endingStepSeconds), to: end, by: endingStepSeconds)) : []
        }
    }

    /// The endings of a scan's `runs`, whose pictures are taken at `moments`.
    static func endings(
        of runs: [SlideRun], at moments: [Double?], scans: [TileScan], interval: Double?, videoSeconds: Double?
    ) -> [SlideEnding] {
        guard let interval else { return [] }
        return runs.indices.compactMap { index in
            guard let seconds = moments[index], let last = scans[runs[index].endIndex].timeSeconds else { return nil }
            let next = runs.indices.contains(index + 1) ? scans[runs[index + 1].startIndex].timeSeconds : nil
            return SlideEnding(seconds: seconds, last: last, next: next, interval: interval, videoSeconds: videoSeconds)
        }
    }

    /// The slides that have more on them later than in `images`, their pictures so far, by the
    /// `frameTimeKey` of the moment those were taken: the last moment with more, and its picture.
    ///
    /// A slide is followed for as long as everything on it stays. A frame counts only when the
    /// one after it still has all of it, since one caught fading into the next slide has both on it.
    static func finished(
        _ endings: [SlideEnding], from images: [Int64: CGImage], capture: ([Double]) async -> [Int64: CGImage]
    ) async -> [Int64: (seconds: Double, image: CGImage)] {
        var result: [Int64: (seconds: Double, image: CGImage)] = [:]
        var waiting = endings.filter { $0.later.count > 1 && images[frameTimeKey($0.seconds)] != nil }[...]
        while !waiting.isEmpty, !Task.isCancelled {
            var batch: [SlideEnding] = [], count = 0
            while let ending = waiting.first, batch.isEmpty || count + ending.later.count <= endingBatchFrames {
                batch.append(ending)
                count += ending.later.count
                waiting.removeFirst()
            }
            let frames = await capture(batch.flatMap(\.later))
            for ending in batch {
                autoreleasepool {
                    func look(_ image: CGImage) -> SlideDeckCutting.SlidePicture {
                        .init(ending.cut.flatMap { SlideCutout.cut(image, to: $0) } ?? image)
                    }
                    guard let first = images[frameTimeKey(ending.seconds)] else { return }
                    let start = look(first)
                    var best = start, before: (seconds: Double, image: CGImage, look: SlideDeckCutting.SlidePicture)?
                    for seconds in ending.later {
                        guard let image = frames[frameTimeKey(seconds)] else { continue }
                        let now = look(image)
                        if let before, now.hasAll(of: before.look), before.look.isBetter(than: best) {
                            best = before.look
                            result[frameTimeKey(ending.seconds)] = (before.seconds, before.image)
                        }
                        // Against the start too, or a little lost each time would add up.
                        guard now.hasAll(of: best), now.hasAll(of: start) else { break }
                        before = (seconds, image, now)
                    }
                }
            }
        }
        return result
    }

    /// Which kept frame a frame about to be stored repeats, if any.
    ///
    /// This has to run on the captured frame, not on the low-resolution sample the frame was
    /// located by. At 160x90 a deck page shown twice hashes 32-36 bits apart — at or above
    /// the `transitionDistance` that means "different picture" — so at that size no
    /// threshold separates a repeat from a scene change, and deduplication collapsed
    /// nothing at all. The captured frames of those same moments are 0-9 apart, against a
    /// nearest genuinely-distinct pair of 20, which separates cleanly.
    ///
    /// Returns the index so the repeat's on-screen window can be merged into the frame it
    /// duplicates: dropping the frame must not drop the appearance.
    static func repeatIndex(_ hash: PerceptualHash, in kept: [PerceptualHash]) -> Int? {
        kept.firstIndex { $0.distance(to: hash) <= duplicateDistance }
    }

    static func isRepeat(_ hash: PerceptualHash, of kept: [PerceptualHash]) -> Bool {
        repeatIndex(hash, in: kept) != nil
    }

    /// The slides of a deck as its frames come in, one appearance at a time, each written to
    /// `directory`.
    ///
    /// One page reaches this more than once whenever the presenter cuts away and back, or a
    /// step of its build splits its run, so the frame being stored is what decides whether it
    /// is new (`repeatIndex`).
    struct SlideCollector {
        private(set) var frames: [SlideFrame] = []
        /// Appearances of a slide already kept.
        private(set) var repeatCount = 0
        private let directory: URL
        /// The picture each slide has now.
        private var pictures: [SlideDeckCutting.SlidePicture] = []
        /// Every state of a slide seen, so one that comes back unfinished is still known.
        private var seen: [(hash: PerceptualHash, frame: Int)] = []

        init(directory: URL) {
            self.directory = directory
        }

        /// Stores `image` as a new slide, or as an appearance of one already kept. A repeat
        /// adds its window to the slide it repeats, so anything keyed to that slide (its
        /// cited papers) is current every time it is on screen, and it takes that slide's
        /// place, under the same number, when it shows more of it.
        ///
        /// A frame that will not hash is stored rather than dropped: keeping a possible
        /// duplicate beats silently losing a slide.
        mutating func add(_ image: CGImage, timeSeconds: Double?, window: SlideTimeWindow?) throws {
            let picture = SlideDeckCutting.SlidePicture(image)
            guard let hash = picture.hash,
                  let same = SlideFrameExtraction.repeatIndex(hash, in: seen.map(\.hash)).map({ seen[$0].frame })
            else {
                let windows = window.map { [$0] } ?? []
                frames.append(try stored(image, number: frames.count + 1, timeSeconds: timeSeconds, windows: windows))
                pictures.append(picture)
                if let hash = picture.hash { seen.append((hash, frames.count - 1)) }
                return
            }

            repeatCount += 1
            if let window { frames[same].windows.append(window) }
            guard picture.isBetter(than: pictures[same]) else { return }
            let old = frames[same].localImagePath
            frames[same] = try stored(image, number: frames[same].index, timeSeconds: timeSeconds, windows: frames[same].windows)
            pictures[same] = picture
            seen.append((hash, same))
            if old != frames[same].localImagePath {
                try? FileManager.default.removeItem(atPath: StorageService.absoluteSourcePath(old))
            }
        }

        private func stored(_ image: CGImage, number: Int, timeSeconds: Double?, windows: [SlideTimeWindow]) throws -> SlideFrame {
            let url = directory.appendingPathComponent(SlideFrameExtraction.imageFilename(index: number, timeSeconds: timeSeconds))
            try SlideFrameExtraction.writeJPEG(image, to: url)
            return SlideFrame(
                index: number, timeSeconds: timeSeconds, windows: windows, localImagePath: StorageService.relativeSourcePath(url.path)
            )
        }
    }

    /// Keeps the stored slide count sane on very long decks by thinning evenly across the
    /// talk rather than truncating the tail.
    static func boundedRuns(_ runs: [SlideRun]) -> [SlideRun] {
        guard runs.count > maxStoredFrames, maxStoredFrames > 1 else { return runs }
        return (0..<maxStoredFrames).map { index in
            let position = (Double(index) / Double(maxStoredFrames - 1)) * Double(runs.count - 1)
            return runs[Int(position.rounded())]
        }
    }

    /// The stretch of the video a run's slide is on screen, dated at the midpoints between
    /// adjacent samples rather than at the sample that first shows the change.
    ///
    /// A slide's transition happens somewhere between the last sample of the previous picture
    /// and the first sample of the new one; the sample index alone can only place it at the
    /// later end, which lags the truth by up to a full interval and biases every anchored
    /// slide late. Splitting the difference removes that bias, and because neighbouring runs
    /// share the same midpoint their windows stay contiguous. The first run has no earlier
    /// sample, so it opens at its first one; the last has no later run, so it closes one
    /// interval on.
    static func slideWindow(
        for run: SlideRun,
        scans: [TileScan],
        tileIntervalSeconds: Double?
    ) -> SlideTimeWindow? {
        guard run.startIndex >= 0,
              run.startIndex <= run.endIndex,
              run.endIndex < scans.count,
              let firstTileTime = scans[run.startIndex].timeSeconds,
              let lastTileTime = scans[run.endIndex].timeSeconds else {
            return nil
        }

        let start: Double
        if run.startIndex > 0, let previousTime = scans[run.startIndex - 1].timeSeconds {
            start = (previousTime + firstTileTime) / 2
        } else {
            start = firstTileTime
        }

        let end: Double
        if run.endIndex + 1 < scans.count, let nextTime = scans[run.endIndex + 1].timeSeconds {
            end = (lastTileTime + nextTime) / 2
        } else if let tileIntervalSeconds {
            end = lastTileTime + tileIntervalSeconds
        } else {
            end = lastTileTime
        }

        return SlideTimeWindow(start: start, end: max(start, end))
    }

    /// 256-bit difference hash.
    ///
    /// Downsampling through a grayscale context makes each cell an average of its region
    /// rather than one sampled pixel, so small text blocks still move the signature. Each
    /// bit records whether a cell is brighter than its right-hand neighbour, which keys on
    /// structure instead of absolute brightness.
    static func perceptualHash(_ image: CGImage) -> PerceptualHash? {
        let width = hashGridSize + 1
        let height = hashGridSize
        var pixels = [UInt8](repeating: 0, count: width * height)

        let drew = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let base = buffer.baseAddress,
                  let context = CGContext(
                      data: base,
                      width: width,
                      height: height,
                      bitsPerComponent: 8,
                      bytesPerRow: width,
                      space: CGColorSpaceCreateDeviceGray(),
                      bitmapInfo: CGImageAlphaInfo.none.rawValue
                  ) else { return false }
            context.interpolationQuality = .medium
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard drew else { return nil }

        let bitCount = hashGridSize * hashGridSize
        var words = [UInt64](repeating: 0, count: (bitCount + 63) / 64)
        var bit = 0
        for y in 0..<height {
            for x in 0..<hashGridSize {
                if pixels[y * width + x] > pixels[y * width + x + 1] {
                    words[bit / 64] |= UInt64(1) << UInt64(bit % 64)
                }
                bit += 1
            }
        }
        return PerceptualHash(words: words)
    }

    // MARK: - Is it a slide deck

    /// Frames read for text to tell a talk with slides from an interview.
    static let deckSampleCount = 9

    /// `count` items spread evenly over `items`, each from the middle of its share.
    static func evenSample<Item>(_ items: [Item], count: Int) -> [Item] {
        guard items.count > count, count > 0 else { return items }
        return (0..<count).map { items[(2 * $0 + 1) * items.count / (2 * count)] }
    }

    /// Whether the lines of text read off a frame look like a slide's. A name
    /// under a speaker, a channel's logo or a subtitle is one to three short lines.
    static func looksLikeSlide(textLines: [String]) -> Bool {
        let lines = textLines.filter { $0.filter(\.isLetter).count >= 2 }
        return lines.count >= 4 && lines.reduce(0) { $0 + $1.count } >= 40
    }

    /// Whether a video whose sampled frames read as `frames` is a talk with
    /// slides: at least a third of them are slides. The rest may be the speaker,
    /// or slides that are one picture.
    static func looksLikeDeck(frames: [[String]]) -> Bool {
        guard !frames.isEmpty else { return false }
        return 3 * frames.filter(looksLikeSlide).count >= frames.count
    }

    /// Frames read as well when the first ones do not settle it.
    static let secondDeckSampleCount = 18
    /// Slides that must be among all the frames read, first and second, for a talk
    /// whose camera is mostly on the speaker.
    static let fewestSampledSlides = 3

    /// Whether a video is a filmed lecture that cuts between its speaker and its
    /// slides. Far more of its frames can be the speaker, since every new shot of
    /// them counts as a new picture, so a few slides among many frames are enough.
    static func cutsToSlides(frames: [[String]]) -> Bool {
        frames.filter(looksLikeSlide).count >= fewestSampledSlides
    }

    /// Whether a frame is a shot of a person rather than a slide: someone fills
    /// much of its height and there is no slide's worth of text.
    static func isShotOfPerson(_ image: CGImage) -> Bool {
        let request = VNDetectHumanRectanglesRequest()
        request.upperBodyOnly = true
        do {
            try VNImageRequestHandler(cgImage: image, options: [:]).perform([request])
        } catch {
            return false
        }
        guard (request.results ?? []).contains(where: { $0.confidence >= 0.5 && $0.boundingBox.height >= 0.4 }) else { return false }
        return !looksLikeSlide(textLines: textLines(in: image))
    }

    /// The lines of text on a frame, read on this Mac.
    static func textLines(in image: CGImage) -> [String] {
        let request = PDFTextExtractor.textRecognitionRequest()
        do {
            try VNImageRequestHandler(cgImage: image, options: [:]).perform([request])
        } catch {
            return []
        }
        return (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }
    }

    // MARK: - Frame capture

    /// Stable lookup key for a capture request. Derived from the same `CMTime` the generator
    /// echoes back, so the round trip never depends on float comparison.
    static func frameTimeKey(_ seconds: Double) -> Int64 {
        CMTime(seconds: seconds, preferredTimescale: frameTimescale).value
    }

    /// Captures every requested timestamp through a single generator, reducing each frame to
    /// `Value` as it arrives.
    ///
    /// Constructing an asset and generator per frame re-opens the media each time, which is
    /// what made high-resolution capture expensive enough to need a give-up latch. Here a
    /// frame that fails costs only that frame.
    static func captureFrames<Value>(
        generator: AVAssetImageGenerator,
        timesSeconds: [Double],
        transform: @escaping (CGImage) -> Value?
    ) async -> [Int64: Value] {
        // The generator reports once per requested time, and the collector finishes by
        // counting those reports down to zero. A repeated timestamp would leave it waiting
        // on a callback that never arrives, so collapse duplicates before requesting.
        var seenKeys = Set<Int64>()
        let times = timesSeconds.compactMap { seconds -> NSValue? in
            let time = CMTime(seconds: seconds, preferredTimescale: frameTimescale)
            guard seenKeys.insert(time.value).inserted else { return nil }
            return NSValue(time: time)
        }
        guard !times.isEmpty else { return [:] }
        let collector = FrameCollector(expected: times.count, transform: transform)

        return await withCheckedContinuation { continuation in
            generator.generateCGImagesAsynchronously(forTimes: times) { requestedTime, image, _, _, _ in
                if let finished = collector.record(requestedTime: requestedTime, image: image) {
                    continuation.resume(returning: finished)
                }
            }
        }
    }

    // MARK: - Storage

    static func prepareOutputDirectory(sourceID: String) throws -> URL {
        let directory = URL(fileURLWithPath: StorageService.libraryRootPath)
            .appendingPathComponent("Videos")
            .appendingPathComponent(sourceID)
            .appendingPathComponent("Slides")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }

    // MARK: - Moments

    /// Where the frame captured for one moment of a video lives, relative to
    /// the library's content root: beside the video's slides, so it syncs and
    /// is cleared with them, under a name that is the moment itself.
    static func momentFrameRelativePath(sourceID: String, seconds: Int) -> String {
        "Videos/\(sourceID)/Moments/" + String(format: "moment_%06ds.jpg", max(0, seconds))
    }

    /// The captured frame for a moment on this Mac, across every content root;
    /// nil when it was never captured here or has not synced down.
    static func existingMomentFramePath(sourceID: String, seconds: Int) -> String? {
        guard let path = StorageService.locateSourceFile(momentFrameRelativePath(sourceID: sourceID, seconds: seconds)),
              FileManager.default.fileExists(atPath: path) else { return nil }
        return path
    }

    /// Writes a captured moment where `existingMomentFramePath` finds it.
    @discardableResult
    static func storeMomentFrame(_ image: CGImage, sourceID: String, seconds: Int) throws -> String {
        let url = URL(fileURLWithPath: StorageService.absoluteSourcePath(
            momentFrameRelativePath(sourceID: sourceID, seconds: seconds)
        ))
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try writeJPEG(image, to: url)
        return url.path
    }

    // MARK: - Frames this Mac lacks

    /// A slide frame the stored block names: where it is kept, relative to the
    /// content root, and the second of the video it shows.
    struct StoredFrame: Hashable, Sendable {
        let relativePath: String
        let seconds: Double
        /// The slide in the frame, where only that is kept.
        var cut: SlideCutout.Quad?
        /// This Mac has a picture here, but of another second than the deck now shows.
        var isOutdated = false

        // Written out: a CGPoint hashes only from macOS 15 on.
        func hash(into hasher: inout Hasher) {
            hasher.combine(relativePath)
            hasher.combine(seconds)
        }
    }

    /// The frames of `slides` this Mac does not hold, with the second each
    /// was captured at. A block names frames by a path under the content
    /// root, and that root is local to each Mac, so a deck captured on the
    /// other Mac arrives here as a listing of files that are not on disk. A
    /// picture the other Mac took again (`takenSeconds`) is missing here too
    /// while this Mac still has the one from before.
    /// Stats the filesystem: keep it off the main actor.
    static func missingFrames(_ slides: [YouTubeSlideFrameContext]) -> [StoredFrame] {
        slides.compactMap { slide in
            let relativePath = StorageService.relativeSourcePath(slide.imagePath)
            // Only a frame kept under the content root can be put back where
            // every reader of the block looks for it.
            guard !relativePath.hasPrefix("/"), !relativePath.contains("://"),
                  let seconds = capturedSeconds(of: slide) else { return nil }
            guard let file = StorageService.locateSourceFile(slide.imagePath) else {
                return StoredFrame(relativePath: relativePath, seconds: seconds, cut: slide.cut)
            }
            guard let taken = slide.takenSeconds, takenSeconds(ofPictureAt: URL(fileURLWithPath: file)) != taken else { return nil }
            return StoredFrame(relativePath: relativePath, seconds: seconds, cut: slide.cut, isOutdated: true)
        }
    }

    /// The second a slide's frame was taken at: the one its block names, when
    /// it was taken again, or else the one its file name records
    /// (`slide_013_000450s.jpg` → 450), which is near the end of the run the
    /// slide was found in, or its middle in a deck taken before 2027, not the
    /// moment it came on screen. A name without one falls back to the middle
    /// of the slide's first window.
    static func capturedSeconds(of slide: YouTubeSlideFrameContext) -> Double? {
        if let seconds = slide.takenSeconds { return Double(seconds) }
        if let seconds = SourceImageReference.SlideFramePath(pathOrURL: slide.imagePath)?.fileNameSeconds {
            return Double(seconds)
        }
        if let window = slide.windows.first, let end = window.end, end > window.start {
            return (window.start + end) / 2
        }
        return slide.timeSeconds
    }

    /// Writes a frame captured again where the stored block says it is.
    static func storeRestoredFrame(_ image: CGImage, for frame: StoredFrame) throws {
        let url = URL(fileURLWithPath: StorageService.absoluteSourcePath(frame.relativePath))
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let slide = frame.cut.flatMap { SlideCutout.cut(image, to: $0) }
        let whole = SlideDeckCutting.wholeFrameURL(for: url)
        // Also where a cut was taken back: the next one is made from the whole frame.
        if slide != nil || FileManager.default.fileExists(atPath: whole.path) {
            try FileManager.default.createDirectory(at: whole.deletingLastPathComponent(), withIntermediateDirectories: true)
            try writeJPEG(image, to: whole)
        }
        try writeJPEG(slide ?? image, to: url)
        try noteTaken(Int(frame.seconds.rounded()), ofPictureAt: url)
    }

    // MARK: - Frames taken again

    /// Beside a deck's pictures: the second each was taken at, by file name, where its name
    /// says another. Like the pictures it is this Mac's own.
    private static func takenSecondsFile(besidePictureAt file: URL) -> URL {
        file.deletingLastPathComponent().appendingPathComponent("taken.json")
    }

    private static func takenSeconds(besidePictureAt file: URL) -> [String: Int] {
        guard let data = try? Data(contentsOf: takenSecondsFile(besidePictureAt: file)) else { return [:] }
        return (try? JSONDecoder().decode([String: Int].self, from: data)) ?? [:]
    }

    /// The second of the video that the picture this Mac has at `file` shows.
    static func takenSeconds(ofPictureAt file: URL) -> Int? {
        takenSeconds(besidePictureAt: file)[file.lastPathComponent]
            ?? SourceImageReference.SlideFramePath(pathOrURL: file.path)?.fileNameSeconds
    }

    static func noteTaken(_ seconds: Int, ofPictureAt file: URL) throws {
        guard takenSeconds(ofPictureAt: file) != seconds else { return }
        var taken = takenSeconds(besidePictureAt: file)
        taken[file.lastPathComponent] = seconds
        try JSONEncoder().encode(taken).write(to: takenSecondsFile(besidePictureAt: file), options: .atomic)
    }

    /// A frame of a stored slide taken again.
    struct Retake: Sendable {
        /// The slide, as its block names it.
        let imagePath: String
        let seconds: Double
        let image: CGImage
    }

    /// When to take the pictures of stored `slides` again, by image path: just before the end of
    /// each time one was on screen, as for a new deck (`captureSeconds(for:scans:videoSeconds:)`),
    /// and after that until the next slide (`SlideEnding`). A stored time ends halfway between two
    /// samples of the scan, which are `interval` seconds apart, and the last one of a video a
    /// whole `interval` after its last sample (`slideWindow(for:scans:tileIntervalSeconds:)`).
    static func retakes(
        of slides: [YouTubeSlideFrameContext], interval: Double, videoSeconds: Double?
    ) -> [(imagePath: String, ending: SlideEnding)] {
        let starts = slides.flatMap { $0.windows.map(\.start) }.sorted(), length = videoSeconds ?? .infinity
        return slides.flatMap { slide in
            slide.windows.compactMap { window in
                guard let end = window.end else { return nil }
                let last = min(end >= length ? end - interval : end - interval / 2, length)
                return (slide.imagePath, SlideEnding(
                    seconds: max(window.start, last - captureLeadSeconds),
                    last: last,
                    next: starts.first { $0 >= end }.map { $0 + interval / 2 },
                    interval: interval,
                    videoSeconds: videoSeconds,
                    cut: slide.cut
                ))
            }
        }
    }

    /// Decodes the one frame at `seconds`. The tolerance is tight on purpose:
    /// slide capture settles for a nearby keyframe because any frame of a run
    /// shows the same slide, but a moment is the instant the learner named —
    /// an animation step, a pointer on a diagram, a line being drawn.
    static func captureMomentFrame(asset: AVAsset, seconds: Double, maximumSize: CGSize) async throws -> CGImage {
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        let tolerance = CMTime(seconds: momentToleranceSeconds, preferredTimescale: frameTimescale)
        generator.requestedTimeToleranceBefore = tolerance
        generator.requestedTimeToleranceAfter = tolerance
        generator.maximumSize = maximumSize
        let frames = await captureFrames(generator: generator, timesSeconds: [seconds], transform: { $0 })
        guard let frame = frames.values.first else { throw SlideExtractionError.momentUnreachable(seconds: seconds) }
        return frame
    }

    static func writeJPEG(_ image: CGImage, to url: URL) throws {
        let rep = NSBitmapImageRep(cgImage: image)
        guard let data = rep.representation(using: .jpeg, properties: [.compressionFactor: 0.86]) else {
            throw SlideExtractionError.noSlideFramesExtracted
        }
        try data.write(to: url, options: .atomic)
    }

    static func imageFilename(index: Int, timeSeconds: Double?) -> String {
        if let timeSeconds {
            return String(format: "slide_%03d_%06ds.jpg", index, Int(timeSeconds.rounded()))
        }
        return String(format: "slide_%03d.jpg", index)
    }

    // MARK: - Stored markdown

    static func containsSlideSection(_ content: String) -> Bool {
        content.contains(slideSectionHeader)
    }

    /// The stored content as the assistant reads it: the slide block with each
    /// frame's file path replaced by the tool call that shows the slide.
    ///
    /// The paths are this device's, and a Markdown image written from one draws
    /// nothing in a chat — which is what a model does when handed them.
    /// The model needs the slide numbers and their on-screen windows to choose a
    /// slide, and `show_source_image` to display it; the file names it never needs.
    static func assistantFacingContent(_ content: String) -> String {
        guard containsSlideSection(content) else { return content }
        var inSlideSection = false
        var currentIndex: Int?
        let lines = content
            .split(separator: "\n", omittingEmptySubsequences: false)
            .compactMap { rawLine -> String? in
                let line = String(rawLine)
                if line == slideSectionHeader {
                    inSlideSection = true
                    return line
                }
                guard inSlideSection else { return line }
                if line.hasPrefix("### Slide frame ") {
                    currentIndex = Int(line.dropFirst("### Slide frame ".count).prefix { $0.isNumber })
                    return line
                }
                // How the pictures were cut is for this app only.
                if line == SlideDeckCutting.marker || line == SlideDeckCutting.stepsMarker || line.hasPrefix(SlideDeckCutting.cutPrefix)
                    || SlideDeckCutting.takenSeconds(fromLine: line) != nil { return nil }
                // The transcript above says the same in full.
                if line.hasPrefix(TalkPoint.linePrefix) { return nil }
                if line.hasPrefix("Representative slide screenshots") {
                    return "Representative slides captured from this video's frames, numbered as show_source_image expects them. Each bracketed range is a stretch of the video during which the slide is on screen."
                }
                if line.hasPrefix("Image:") {
                    if let currentIndex {
                        return "Show: call show_source_image with this source_id and slide \(currentIndex) to show this slide in the reply. Its file is not addressable from a reply."
                    }
                    return "Show: call show_source_image with this source_id to show this slide in the reply."
                }
                return line
            }
        return lines.joined(separator: "\n")
    }

    static func formatSlideMarkdown(_ frames: [SlideFrame]) -> String {
        guard !frames.isEmpty else { return "" }
        var lines = [slideSectionHeader]
        lines.append("")
        lines.append("Representative slide screenshots extracted from this video's frames. Each bracketed range is a stretch of the video during which the slide is on screen. Image paths are relative to the ForeverLM content root.")
        if SlideDeckCutting.cutsNewTalks { lines += [SlideDeckCutting.marker, SlideDeckCutting.stepsMarker] }

        for frame in frames {
            // Windows are the on-screen truth; the representative capture time stands in
            // only when the sample grid carried no times to derive them from.
            let windowLabels = frame.windows.map(windowLabel).joined()
            let timestamp = windowLabels.isEmpty
                ? frame.timeSeconds.map { " [\(displayTime($0))]" } ?? ""
                : windowLabels
            lines.append("")
            lines.append("### Slide frame \(frame.index)\(timestamp)")
            lines.append("Image: \(frame.localImagePath)")
            if let cut = frame.cut { lines.append(SlideDeckCutting.line(for: cut)) }
            if !frame.isShown { lines.append(YouTubeSlideContentParser.nonSlideMarker) }
        }

        return lines.joined(separator: "\n")
    }

    /// One stretch on screen, as a slide's heading carries it.
    static func windowLabel(_ window: SlideTimeWindow) -> String {
        guard let end = window.end else { return " [\(displayTime(window.start))]" }
        return " [\(displayTime(window.start))–\(displayTime(end))]"
    }

    /// Appends a freshly extracted deck to a video's stored content, or returns the content
    /// untouched when the extraction found nothing.
    static func appending(frames: [SlideFrame], to content: String) -> AppendResult {
        let markdown = formatSlideMarkdown(frames)
        guard !markdown.isEmpty else {
            return AppendResult(content: content, slideCount: 0, errorMessage: nil)
        }
        let merged = [content.trimmingCharacters(in: .whitespacesAndNewlines), markdown]
            .filter { !$0.isEmpty }
            .joined(separator: "\n\n")
        return AppendResult(content: merged, slideCount: frames.filter(\.isShown).count, errorMessage: nil)
    }

    static func displayTime(_ seconds: Double) -> String {
        MediaClock.reading(seconds)
    }
}

/// Captures again the slide frames a stored block names but this Mac does not hold.
///
/// A deck's listing is part of its source's text and syncs with it; the frames
/// are JPEGs in the content root, which is local to each Mac, and no record
/// carries them. So a deck captured on one Mac arrived on the other as a list
/// of missing files, and the transcript margin drew an empty frame for every
/// slide, for every deck captured on the other Mac. Each frame is the video at the second its
/// file name records, so it is taken again from the same video and written
/// under the same path, where every reader of the block already looks.
actor SlideFrameRestorer {
    static let shared = SlideFrameRestorer()

    /// Posted on the main actor when frames of a source were written;
    /// `object` is the source id. A thumb that found no file reads again.
    static let framesRestored = Notification.Name("ForeverLM.slideFramesRestored")

    private let logger = Logger(subsystem: "com.foreverlm", category: "SlideFrameRestore")
    /// One capture per source at a time, so the reader opening and a chat
    /// drawing the same deck do not both fetch the video.
    private var running: [String: (token: UUID, task: Task<Bool, Never>)] = [:]
    /// Frames already asked for this launch. A video YouTube no longer serves,
    /// or a recording no longer reachable, is not asked again on every open.
    private var attempted: Set<SlideFrameExtraction.StoredFrame> = []

    /// Restores whichever of `slides` this Mac lacks, from the YouTube video
    /// or, given `storage` to find it through, the meeting's recording. True
    /// when any frame was written. Free when every frame is on disk: that
    /// costs one stat per frame, and a small read for one taken again.
    @discardableResult
    func restore(_ slides: [YouTubeSlideFrameContext], of article: StudioArticle, storage: StorageService?) async -> Bool {
        let isYouTube = YouTubeTranscriptService.isYouTubeURL(article.url)
        guard isYouTube || (article.sourceType == .meeting && storage != nil) else { return false }
        var restoredAny = false
        while true {
            if let current = running[article.id] {
                restoredAny = await current.task.value || restoredAny
                if running[article.id]?.token == current.token { running[article.id] = nil }
                continue
            }
            let missing = await Task.detached(priority: .utility) {
                SlideFrameExtraction.missingFrames(slides)
            }.value.filter { !attempted.contains($0) }
            // The stat let another call in; if it started a capture, wait on that.
            if running[article.id] != nil { continue }
            guard !missing.isEmpty else { return restoredAny }
            attempted.formUnion(missing)

            let token = UUID()
            let logger = logger
            let task = Task<Bool, Never> {
                do {
                    let written = try await Self.capture(missing, of: article, isYouTube: isYouTube, storage: storage)
                    guard written > 0 else { return false }
                    await MainActor.run {
                        NotificationCenter.default.post(name: Self.framesRestored, object: article.id)
                        if missing.contains(where: \.isOutdated) {
                            NotificationCenter.default.post(name: SlideDeckCutting.picturesChanged, object: article.id)
                        }
                    }
                    return true
                } catch {
                    logger.warning("Could not restore \(missing.count) slide frame(s) of \(article.id, privacy: .public): \(error.localizedDescription, privacy: .public)")
                    return false
                }
            }
            running[article.id] = (token, task)
            restoredAny = await task.value || restoredAny
            if running[article.id]?.token == token { running[article.id] = nil }
            return restoredAny
        }
    }

    private static func capture(
        _ frames: [SlideFrameExtraction.StoredFrame],
        of article: StudioArticle,
        isYouTube: Bool,
        storage: StorageService?
    ) async throws -> Int {
        if isYouTube {
            return try await YouTubeSlideExtractionService.shared.restoreFrames(frames, videoURL: article.url)
        }
        guard let storage else { return 0 }
        let mediaURL = try await ReviewSessionManager.meetingRecordingURL(for: article.id, storage: storage)
        return try await RecordingSlideExtractionService.shared.restoreFrames(frames, mediaURL: mediaURL)
    }
}
