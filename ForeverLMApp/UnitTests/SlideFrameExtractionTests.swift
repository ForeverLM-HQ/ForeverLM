import CoreGraphics
import Foundation
import Testing
@testable import ForeverLM

/// The source-neutral half of slide extraction: run detection over a hash sequence,
/// deduplication, on-screen windows, and the stored markdown block the reader parses back.
///
/// Exercised here once rather than per source, because `YouTubeSlideExtractionService` and
/// `RecordingSlideExtractionService` differ only in how they come by the frames.
@Suite("Slide Frame Extraction")
struct SlideFrameExtractionTests {

    @Test("Formats extracted slide frame markdown")
    func formatsSlideMarkdown() {
        let frames = [
            SlideFrameExtraction.SlideFrame(
                index: 1,
                timeSeconds: 125,
                windows: [SlideTimeWindow(start: 120, end: 190)],
                localImagePath: "Videos/src_1/Slides/slide_001_000125s.jpg"
            ),
            // A page the presenter came back to: one stored frame, two appearances.
            SlideFrameExtraction.SlideFrame(
                index: 2,
                timeSeconds: 205,
                windows: [
                    SlideTimeWindow(start: 200, end: 260),
                    SlideTimeWindow(start: 700, end: 3730),
                ],
                localImagePath: "Videos/src_1/Slides/slide_002_000205s.jpg"
            ),
            SlideFrameExtraction.SlideFrame(
                index: 3,
                timeSeconds: nil,
                windows: [],
                localImagePath: "Videos/src_1/Slides/slide_003.jpg"
            ),
        ]

        let markdown = SlideFrameExtraction.formatSlideMarkdown(frames)

        #expect(markdown.contains("## Extracted video slide frames"))
        #expect(markdown.contains("### Slide frame 1 [2:00–3:10]"))
        #expect(markdown.contains("Image: Videos/src_1/Slides/slide_001_000125s.jpg"))
        #expect(markdown.contains("### Slide frame 2 [3:20–4:20] [11:40–1:02:10]"))
        #expect(markdown.contains("### Slide frame 3\n"))
        // Slides carry no transcribed text: a vision model reads the image directly, so
        // nothing here should be recording a second-hand copy of it.
        #expect(!markdown.contains("Recognized slide text:"))
    }

    /// The windows written at extraction must come back out of the transcript parser
    /// intact: they are what decides when a slide's papers are on screen.
    @Test("Round-trips slide windows through markdown")
    func roundTripsSlideWindows() throws {
        let frames = [
            SlideFrameExtraction.SlideFrame(
                index: 1,
                timeSeconds: 125,
                windows: [
                    SlideTimeWindow(start: 120, end: 190),
                    SlideTimeWindow(start: 700, end: 760),
                ],
                localImagePath: "Videos/src_1/Slides/slide_001_000125s.jpg"
            )
        ]
        let content = "Transcript body.\n\n" + SlideFrameExtraction.formatSlideMarkdown(frames)

        let slide = try #require(YouTubeSlideContentParser.parse(content).slides.first)

        #expect(slide.windows == [
            SlideTimeWindow(start: 120, end: 190),
            SlideTimeWindow(start: 700, end: 760),
        ])
        // The slide's headline time is its first appearance, which is where seeks land.
        #expect(slide.timeSeconds == 120)
    }

    /// A heading with a single timestamp parses as an open-ended window for the display
    /// layer to close at the next slide.
    @Test("Parses a single-timestamp heading as an open window")
    func parsesSingleTimestampSlideHeading() throws {
        let content = """
        Transcript body.

        ## Extracted video slide frames

        Representative slide screenshots extracted from YouTube video frames.

        ### Slide frame 1 [2:05]
        Image: Videos/src_1/Slides/slide_001_000125s.jpg
        """

        let slide = try #require(YouTubeSlideContentParser.parse(content).slides.first)

        #expect(slide.windows == [SlideTimeWindow(start: 125, end: nil)])
        #expect(slide.timeSeconds == 125)
    }
    // MARK: - Slide detection

    /// Builds a hash with the given bit positions set, so tests can dial an exact
    /// Hamming distance between frames.
    private func hash(bitsSet count: Int) -> SlideFrameExtraction.PerceptualHash {
        var words = [UInt64](repeating: 0, count: 4)
        for bit in 0..<count {
            words[bit / 64] |= UInt64(1) << UInt64(bit % 64)
        }
        return SlideFrameExtraction.PerceptualHash(words: words)
    }

    @Test("Hamming distance counts differing bits across words")
    func measuresHashDistance() {
        #expect(hash(bitsSet: 0).distance(to: hash(bitsSet: 80)) == 80)
        #expect(hash(bitsSet: 80).distance(to: hash(bitsSet: 80)) == 0)
        #expect(hash(bitsSet: 4).distance(to: hash(bitsSet: 0)) == 4)
    }

    @Test("Splits a steady deck into one run per slide")
    func detectsOneRunPerSlide() {
        let slideA = hash(bitsSet: 0)
        let slideB = hash(bitsSet: 80)
        let hashes = [slideA, slideA, slideA, slideB, slideB, slideB]

        let runs = SlideFrameExtraction.detectSlideRuns(hashes: hashes)

        #expect(runs.count == 2)
        #expect(runs[0].startIndex == 0)
        #expect(runs[0].endIndex == 2)
        #expect(runs[1].startIndex == 3)
        #expect(runs[1].endIndex == 5)
    }

    // MARK: - When a slide's picture is taken

    /// Samples every `interval` seconds from 0, with the runs found among them.
    private func scanned(
        _ hashes: [SlideFrameExtraction.PerceptualHash], every interval: Double
    ) -> (runs: [SlideFrameExtraction.SlideRun], scans: [SlideFrameExtraction.TileScan]) {
        let scans = hashes.enumerated().map {
            SlideFrameExtraction.TileScan(tileIndex: $0.offset, timeSeconds: Double($0.offset) * interval, hash: $0.element)
        }
        return (SlideFrameExtraction.detectSlideRuns(hashes: hashes, tileIntervalSeconds: interval), scans)
    }

    @Test("A slide that holds still is taken two seconds before its last sample")
    func capturesStaticRunNearItsEnd() {
        let (runs, scans) = scanned(Array(repeating: hash(bitsSet: 0), count: 6), every: 10)

        #expect(runs.count == 1)
        #expect(SlideFrameExtraction.captureSeconds(for: runs[0], scans: scans) == 48)
        #expect(runs[0].representativeIndex == 5)
    }

    /// Eighteen samples of one slide, 14 bits from first to last and never more than 32 at a
    /// step: the shape of the diagram that was stored without the gauge its arrows point at.
    @Test("A slide built up in small steps is one run, taken after the last of them")
    func capturesGradualBuildAfterItsLastStep() throws {
        let hashes = (0..<18).map { hash(bitsSet: $0 < 10 ? 0 : 20 * ($0 - 9)) }
        #expect(hashes[0].distance(to: hashes[17]) > SlideFrameExtraction.transitionDistance)
        let (runs, scans) = scanned(hashes, every: 10)

        #expect(runs.count == 1)
        let seconds = try #require(SlideFrameExtraction.captureSeconds(for: runs[0], scans: scans))
        #expect(seconds == 168)
        // After the last step but one, which the middle of the run (90 s) is before.
        #expect(seconds > 160)
    }

    @Test("A slide followed by another is taken clear of the change, and its window is as before")
    func capturesBeforeTransition() throws {
        let slideA = hash(bitsSet: 0), slideB = hash(bitsSet: 80)
        let (runs, scans) = scanned([slideA, slideA, slideA, slideA, slideB, slideB, slideB], every: 10)

        #expect(runs.count == 2)
        let seconds = try #require(SlideFrameExtraction.captureSeconds(for: runs[0], scans: scans))
        // The change is after the sample at 30 s. That sample may show a frame a second
        // earlier, and the capture may land a second later.
        #expect(seconds + 1 <= 30 - 1)
        #expect(SlideFrameExtraction.captureSeconds(for: runs[1], scans: scans) == 58)
        #expect(SlideFrameExtraction.slideWindow(for: runs[0], scans: scans, tileIntervalSeconds: 10) == SlideTimeWindow(start: 0, end: 35))
        #expect(SlideFrameExtraction.slideWindow(for: runs[1], scans: scans, tileIntervalSeconds: 10) == SlideTimeWindow(start: 35, end: 70))
    }

    @Test("The shortest run is taken after it starts, on every grid", arguments: [1.0, 2, 4, 5, 10, 12])
    func capturesShortRunInsideIt(interval: Double) throws {
        let length = max(2, Int((8 / interval).rounded(.up)))
        let hashes = Array(repeating: hash(bitsSet: 0), count: 3) + Array(repeating: hash(bitsSet: 80), count: length)
            + Array(repeating: hash(bitsSet: 160), count: 3)
        let (runs, scans) = scanned(hashes, every: interval)

        let run = try #require(runs.first { $0.startIndex == 3 })
        let seconds = try #require(SlideFrameExtraction.captureSeconds(for: run, scans: scans))
        #expect(seconds == Double(2 + length) * interval - 2)
        #expect(seconds >= 3 * interval + 1)
        // The sample that stands in for the picture is the one nearest to it.
        #expect(abs(Double(run.representativeIndex) * interval - seconds) <= max(interval / 2, 2))
        #expect((run.startIndex...run.endIndex).contains(run.representativeIndex))
    }

    /// A video of 16:35 whose storyboard's last tile is dated 16:40.
    @Test("The last slide is taken inside the video")
    func capturesLastRunInsideVideo() {
        let (runs, scans) = scanned(Array(repeating: hash(bitsSet: 0), count: 101), every: 10)

        #expect(SlideFrameExtraction.captureSeconds(for: runs[0], scans: scans) == 998)
        #expect(SlideFrameExtraction.captureSeconds(for: runs[0], scans: scans, videoSeconds: 995) == 993)
        // A length that is past the last sample changes nothing.
        #expect(SlideFrameExtraction.captureSeconds(for: runs[0], scans: scans, videoSeconds: 1_009) == 998)
    }

    @Test("Samples without times have no moment to take")
    func capturesNothingWithoutTimes() {
        let still = hash(bitsSet: 0)
        let scans = (0..<3).map { SlideFrameExtraction.TileScan(tileIndex: $0, timeSeconds: nil, hash: still) }
        let runs = SlideFrameExtraction.detectSlideRuns(hashes: scans.map(\.hash))

        #expect(runs.first?.representativeIndex == 2)
        #expect(SlideFrameExtraction.captureSeconds(for: runs[0], scans: scans) == nil)
    }

    @Test("Ignores footage that never settles")
    func skipsUnstableFootage() {
        let a = hash(bitsSet: 0)
        let b = hash(bitsSet: 80)
        let hashes = [a, b, a, b, a]

        let runs = SlideFrameExtraction.detectSlideRuns(hashes: hashes)

        #expect(runs.isEmpty)
    }

    /// Run detection deliberately does not collapse repeats. A cutaway splits one deck page
    /// into two runs, and both survive to the frame pass that can actually tell them apart.
    @Test("Keeps every stable run, including a repeat of an earlier slide")
    func keepsRepeatedSlideAsItsOwnRun() {
        let slideA = hash(bitsSet: 0)
        let slideB = hash(bitsSet: 80)
        let slideANearlyIdentical = hash(bitsSet: 4)
        let hashes = [
            slideA, slideA, slideA,
            slideB, slideB, slideB,
            slideANearlyIdentical, slideANearlyIdentical, slideANearlyIdentical,
        ]

        let runs = SlideFrameExtraction.detectSlideRuns(hashes: hashes)

        #expect(runs.count == 3)
    }

    // MARK: - Stored-frame deduplication

    @Test("Collapses a slide the presenter returns to")
    func collapsesRepeatedSlide() {
        let slideA = hash(bitsSet: 0)
        let slideB = hash(bitsSet: 80)
        let slideANearlyIdentical = hash(bitsSet: 4)

        #expect(SlideFrameExtraction.isRepeat(slideANearlyIdentical, of: [slideA, slideB]))
        #expect(!SlideFrameExtraction.isRepeat(slideB, of: [slideA]))
        #expect(!SlideFrameExtraction.isRepeat(slideA, of: []))
    }

    /// The repeat must name *which* kept frame it duplicates: its on-screen window is
    /// merged into that frame, so dropping the image never drops the appearance.
    @Test("Names the frame a repeat collapses into")
    func namesRepeatedFrame() {
        let slideA = hash(bitsSet: 0)
        let slideB = hash(bitsSet: 80)
        let slideBNearlyIdentical = hash(bitsSet: 84)

        #expect(SlideFrameExtraction.repeatIndex(slideBNearlyIdentical, in: [slideA, slideB]) == 1)
        #expect(SlideFrameExtraction.repeatIndex(slideA, in: [slideB]) == nil)
    }

    /// The regression this pass exists for, in the numbers measured off a real talk.
    ///
    /// Deduplication used to run on the 160x90 storyboard tiles, where a deck page shown
    /// twice hashes 32-36 bits apart — at or above the 32 that means "different picture", so
    /// no threshold could separate a repeat from a scene change and 26 detected runs
    /// deduplicated to 26. The captured frames of those same moments are 0-9 apart.
    @Test("Recognizes repeats at captured-frame distances but not at storyboard-tile ones")
    func separatesRepeatsOnlyAtFrameResolution() {
        let slide = hash(bitsSet: 0)

        // Distances between captured frames of one deck page seen twice.
        for measured in [0, 9] {
            #expect(SlideFrameExtraction.isRepeat(hash(bitsSet: measured), of: [slide]))
        }
        // The same pairs, as the storyboard tiles they were located by. Nothing collapses,
        // which is why the pass cannot live there.
        for measured in [32, 36] {
            #expect(!SlideFrameExtraction.isRepeat(hash(bitsSet: measured), of: [slide]))
        }
        // …and the nearest genuinely-distinct pair in that talk, which must survive.
        #expect(!SlideFrameExtraction.isRepeat(hash(bitsSet: 20), of: [slide]))
    }

    /// The regression that motivated the finer hash: consecutive slides sharing a template
    /// but listing different papers must both survive, or the citation-dense slides are the
    /// exact ones thrown away.
    @Test("Keeps distinct slides that share a template")
    func keepsTemplateSimilarSlides() {
        let firstSlide = hash(bitsSet: 0)
        let secondSlide = hash(bitsSet: 40)
        let hashes = [firstSlide, firstSlide, firstSlide, secondSlide, secondSlide, secondSlide]

        let runs = SlideFrameExtraction.detectSlideRuns(hashes: hashes)

        #expect(runs.count == 2)
    }

    /// Storyboard density varies a lot between videos. Two tiles means 20 seconds on a spec
    /// observed at 10s per tile but only 4 on a denser one, so the floor is expressed in
    /// seconds and converted.
    @Test("Scales the stability floor to the tile interval")
    func scalesStabilityFloorToInterval() {
        let slideA = hash(bitsSet: 0)
        let slideB = hash(bitsSet: 80)
        // Each slide held for two tiles.
        let hashes = [slideA, slideA, slideB, slideB]

        // At 10s per tile, two tiles is 20 seconds — comfortably stable.
        #expect(SlideFrameExtraction.detectSlideRuns(hashes: hashes, tileIntervalSeconds: 10).count == 2)
        // At 1s per tile, two tiles is 2 seconds — a transition, not a slide.
        #expect(SlideFrameExtraction.detectSlideRuns(hashes: hashes, tileIntervalSeconds: 1).isEmpty)
    }

    @Test("Leaves a normal-length deck unthinned")
    func keepsAllRunsUnderCap() {
        let runs = (0..<10).map { index in
            SlideFrameExtraction.SlideRun(
                startIndex: index * 3,
                endIndex: index * 3 + 2,
                representativeIndex: index * 3 + 1,
                hash: hash(bitsSet: 0)
            )
        }

        #expect(SlideFrameExtraction.boundedRuns(runs).count == 10)
    }

    // MARK: - Which picture of a slide is kept

    /// A white page with a heading, a figure and `labels` of the four labels that come up
    /// beside it one by one. `other` is a different page.
    private static func page(labels: Int, other: Bool = false, width: Int = 1280) throws -> CGImage {
        let height = width * 9 / 16
        let context = try #require(CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ))
        context.scaleBy(x: CGFloat(width) / 1280, y: CGFloat(width) / 1280)
        context.setFillColor(gray: 1, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: 1280, height: 720))
        context.setFillColor(gray: 0.1, alpha: 1)
        if other {
            for row in 0..<8 { context.fill(CGRect(x: 100 + row * 60, y: 60 + row * 80, width: 500, height: 40)) }
        } else {
            context.fill(CGRect(x: 80, y: 620, width: 700, height: 50))
            context.fillEllipse(in: CGRect(x: 80, y: 120, width: 420, height: 420))
        }
        for label in 0..<labels { context.fill(CGRect(x: 900, y: 480 - label * 110, width: 260, height: 40)) }
        return try #require(context.makeImage())
    }

    private static func collector() throws -> (collector: SlideFrameExtraction.SlideCollector, folder: URL) {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("slides-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return (SlideFrameExtraction.SlideCollector(directory: folder), folder)
    }

    private static func files(in folder: URL) throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted()
    }

    @Test("Labels coming up do not make a new slide, and the picture with more of them is the better one")
    func comparesPicturesOfOneSlide() throws {
        let pictures = try (0...4).map { SlideDeckCutting.SlidePicture(try Self.page(labels: $0)) }
        let early = try #require(pictures[1].hash), last = try #require(pictures[4].hash)
        #expect(SlideFrameExtraction.isRepeat(last, of: [early]))
        for (earlier, later) in zip(pictures, pictures.dropFirst()) {
            #expect(later.isBetter(than: earlier))
            #expect(!earlier.isBetter(than: later))
        }
        #expect(!pictures[2].isBetter(than: pictures[2]))
        // Another page has something new too, and lacks what was there.
        let other = SlideDeckCutting.SlidePicture(try Self.page(labels: 0, other: true))
        #expect(!other.isBetter(than: pictures[4]))
        // Four labels on a thumbnail do not replace a picture that can be read.
        let thumbnail = SlideDeckCutting.SlidePicture(try Self.page(labels: 4, width: 160))
        #expect(!thumbnail.isBetter(than: pictures[0]))
        #expect(pictures[0].isBetter(than: thumbnail))
    }

    @Test("A slide that comes back finished takes the unfinished one's place, under its number")
    func keepsFinishedRepeat() throws {
        var (slides, folder) = try Self.collector()
        defer { try? FileManager.default.removeItem(at: folder) }
        try slides.add(Self.page(labels: 1), timeSeconds: 48, window: SlideTimeWindow(start: 0, end: 55))
        try slides.add(Self.page(labels: 0, other: true), timeSeconds: 98, window: SlideTimeWindow(start: 55, end: 105))
        try slides.add(Self.page(labels: 4), timeSeconds: 148, window: SlideTimeWindow(start: 105, end: 155))

        #expect(slides.frames.map(\.index) == [1, 2])
        #expect(slides.frames.map(\.timeSeconds) == [148, 98])
        #expect(slides.frames[0].windows == [SlideTimeWindow(start: 0, end: 55), SlideTimeWindow(start: 105, end: 155)])
        #expect(slides.repeatCount == 1)
        #expect(try Self.files(in: folder) == ["slide_001_000148s.jpg", "slide_002_000098s.jpg"])

        // Started over from its first state, it is still that slide, and stays finished.
        try slides.add(Self.page(labels: 1), timeSeconds: 198, window: SlideTimeWindow(start: 155, end: 205))
        #expect(slides.frames.count == 2)
        #expect(slides.frames[0].timeSeconds == 148)
        #expect(slides.frames[0].windows.count == 3)
        #expect(try Self.files(in: folder) == ["slide_001_000148s.jpg", "slide_002_000098s.jpg"])
    }

    // MARK: - Slide window timing

    @Test("Dates a slide's window from the transition midpoints, not the lagging tile")
    func slideWindowUsesTransitionMidpoints() throws {
        // Tiles every 10s at 0,10,…,50. The run holds tiles 3 and 4 (30s and 40s).
        let scans = (0..<6).map { index in
            SlideFrameExtraction.TileScan(
                tileIndex: index, timeSeconds: Double(index) * 10, hash: hash(bitsSet: 0))
        }
        let run = SlideFrameExtraction.SlideRun(
            startIndex: 3, endIndex: 4, representativeIndex: 3, hash: hash(bitsSet: 0))

        let window = try #require(
            SlideFrameExtraction.slideWindow(for: run, scans: scans, tileIntervalSeconds: 10))

        // Start = midpoint(20, 30), end = midpoint(40, 50) — a half-interval earlier than the
        // tiles bounding the run (30 and 50), which is where the lag used to sit.
        #expect(window == SlideTimeWindow(start: 25, end: 45))
    }

    @Test("The first run opens at its first tile, since nothing precedes it")
    func slideWindowFirstRunClampsToStart() throws {
        let scans = (0..<4).map { index in
            SlideFrameExtraction.TileScan(
                tileIndex: index, timeSeconds: Double(index) * 10, hash: hash(bitsSet: 0))
        }
        let run = SlideFrameExtraction.SlideRun(
            startIndex: 0, endIndex: 1, representativeIndex: 0, hash: hash(bitsSet: 0))

        let window = try #require(
            SlideFrameExtraction.slideWindow(for: run, scans: scans, tileIntervalSeconds: 10))

        #expect(window.start == 0)     // no earlier tile to split the difference with
        #expect(window.end == 15)      // midpoint(10, 20)
    }

    @Test("The last run closes one interval past its final tile")
    func slideWindowLastRunExtendsByInterval() throws {
        let scans = (0..<4).map { index in
            SlideFrameExtraction.TileScan(
                tileIndex: index, timeSeconds: Double(index) * 10, hash: hash(bitsSet: 0))
        }
        let run = SlideFrameExtraction.SlideRun(
            startIndex: 2, endIndex: 3, representativeIndex: 3, hash: hash(bitsSet: 0))

        let window = try #require(
            SlideFrameExtraction.slideWindow(for: run, scans: scans, tileIntervalSeconds: 10))

        #expect(window.start == 15)    // midpoint(10, 20)
        #expect(window.end == 40)      // last tile 30 + one 10s interval
    }

    // MARK: - Frames this Mac lacks

    private func slide(_ imagePath: String, start: Double = 30, end: Double? = 90) -> YouTubeSlideFrameContext {
        YouTubeSlideFrameContext(
            index: 1,
            timeSeconds: start,
            windows: [SlideTimeWindow(start: start, end: end)],
            imagePath: imagePath,
            recognizedText: ""
        )
    }

    @Test("A frame is taken again at the second its file name records, not when the slide came on")
    func capturedSecondsReadsTheFileName() {
        // The name records the middle of the run (450), the window when the slide came on (420).
        #expect(SlideFrameExtraction.capturedSeconds(
            of: slide("Videos/src_1/Slides/slide_013_000450s.jpg", start: 420, end: 500)
        ) == 450)
        // A name without a second falls back to the middle of the first window.
        #expect(SlideFrameExtraction.capturedSeconds(of: slide("Videos/src_1/Slides/slide_013.jpg")) == 60)
        // And with no window end to take a middle of, the slide's own time.
        #expect(SlideFrameExtraction.capturedSeconds(of: slide("Videos/src_1/Slides/slide_013.jpg", end: nil)) == 30)
    }

    @Test("Only frames kept under the content root and absent from this Mac are listed to restore")
    func missingFramesListsOnlyRestorableAbsentFrames() {
        let absent = "Videos/src_test_\(UUID().uuidString)/Slides/slide_002_000042s.jpg"
        let missing = SlideFrameExtraction.missingFrames([
            slide(absent),
            // Neither can be put back where the block's readers look for it.
            slide("https://example.com/Videos/src_1/Slides/slide_001_000010s.jpg"),
            slide("/nonexistent-\(UUID().uuidString)/Videos/src_1/Slides/slide_001_000010s.jpg"),
        ])
        #expect(missing == [SlideFrameExtraction.StoredFrame(relativePath: absent, seconds: 42)])
    }

    /// The other Mac took the picture again: this one has the picture of the second in the name.
    @Test("A picture of another second than the deck names is taken again, once")
    func outdatedFrames() throws {
        let sourceID = "src_test_\(UUID().uuidString)"
        let folder = try SlideFrameExtraction.prepareOutputDirectory(sourceID: sourceID)
        defer { try? FileManager.default.removeItem(at: folder.deletingLastPathComponent()) }
        let path = "Videos/\(sourceID)/Slides/slide_002_000042s.jpg"
        let picture = try Self.page(labels: 1)
        try SlideFrameExtraction.writeJPEG(picture, to: folder.appendingPathComponent("slide_002_000042s.jpg"))
        func deck(_ taken: Int?) -> [YouTubeSlideFrameContext] {
            [YouTubeSlideFrameContext(
                index: 2, timeSeconds: 30, windows: [SlideTimeWindow(start: 30, end: 90)], imagePath: path, recognizedText: "", takenSeconds: taken
            )]
        }
        #expect(SlideFrameExtraction.missingFrames(deck(nil)).isEmpty)
        #expect(SlideFrameExtraction.missingFrames(deck(42)).isEmpty)
        let outdated = SlideFrameExtraction.missingFrames(deck(83))
        #expect(outdated == [SlideFrameExtraction.StoredFrame(relativePath: path, seconds: 83, isOutdated: true)])
        try SlideFrameExtraction.storeRestoredFrame(picture, for: #require(outdated.first))
        #expect(SlideFrameExtraction.missingFrames(deck(83)).isEmpty)
    }

    /// Samples every 10 seconds, three slides, the one at 0:50 too short to be one, and a
    /// video that ends at 1:32.
    @Test("A stored slide is taken again at the moments a new deck's is")
    func retakeMoments() throws {
        let scans = (0...9).map { SlideFrameExtraction.TileScan(tileIndex: $0, timeSeconds: Double($0 * 10), hash: .init(words: [0])) }
        let runs = [(0, 2), (3, 4), (6, 9)].map {
            SlideFrameExtraction.SlideRun(startIndex: $0.0, endIndex: $0.1, representativeIndex: $0.1, hash: .init(words: [0]))
        }
        let new = SlideFrameExtraction.endings(
            of: runs, at: runs.map { SlideFrameExtraction.captureSeconds(for: $0, scans: scans, videoSeconds: 92) },
            scans: scans, interval: 10, videoSeconds: 92
        )
        #expect(new.map(\.seconds) == [18, 38, 88])
        #expect(new.map(\.later) == [[20, 22, 24, 26, 28], [40, 42, 44, 46, 48, 50, 52, 54, 56, 58], [90]])

        let stored = runs.enumerated().map { index, run in
            let window = SlideFrameExtraction.slideWindow(for: run, scans: scans, tileIntervalSeconds: 10)
            return slide("slide_\(index)", start: window?.start ?? 0, end: window?.end)
        }
        let again = SlideFrameExtraction.retakes(of: stored, interval: 10, videoSeconds: 92)
        #expect(again.map(\.imagePath) == ["slide_0", "slide_1", "slide_2"])
        #expect(again.map(\.ending.seconds) == new.map(\.seconds))
        #expect(again.map(\.ending.later) == new.map(\.later))
        #expect(SlideFrameExtraction.retakes(of: [slide("a", end: nil)], interval: 10, videoSeconds: 92).isEmpty)
    }

    /// Of four slides: one gets two more labels after its last sample, one is finished, one
    /// gets a label only as it fades into the next slide, and one has no picture.
    @Test("A slide is followed until it leaves the screen, but not into the next one")
    func followsASlideToItsEnd() async throws {
        let one = try Self.page(labels: 1), two = try Self.page(labels: 2), three = try Self.page(labels: 3)
        let other = try Self.page(labels: 0, other: true)
        func ending(_ last: Double) -> SlideFrameExtraction.SlideEnding {
            .init(seconds: last - 2, last: last, next: last + 10, interval: 10, videoSeconds: nil)
        }
        let shown: [Double: CGImage] = [
            20: one, 22: two, 24: three, 26: three, 28: other,
            120: two, 122: two, 124: two, 126: other, 128: other,
            220: one, 222: one, 224: three, 226: other, 228: other,
        ]
        let key = SlideFrameExtraction.frameTimeKey, images = [key(18): one, key(118): two, key(218): one]
        var asked: [Double] = []
        let finished = await SlideFrameExtraction.finished([20, 120, 220, 320].map(ending), from: images) { times in
            asked += times
            return Dictionary(uniqueKeysWithValues: times.compactMap { time in shown[time].map { (key(time), $0) } })
        }
        #expect(asked == shown.keys.sorted())
        #expect(finished.mapValues(\.seconds) == [key(18): 24])
        #expect(finished[key(18)]?.image === three)
    }

    // MARK: Is it a slide deck

    @Test("A slide's text counts as one; a name, a logo and a subtitle do not")
    func tellsASlideFromASpeaker() {
        // Read off talks in the library.
        #expect(SlideFrameExtraction.looksLikeSlide(textLines: [
            "Synthetic bioelectrical circuits and oscillators", "Serpentine tracks", "Ring oscillators",
            "0.49 sec", "Zara Holt", "Holt et al., 2016", "5% ΔF/F", "1 s",
        ]))
        #expect(!SlideFrameExtraction.looksLikeSlide(textLines: ["MIC", "THE ACME", "PODCAST"]))
        #expect(!SlideFrameExtraction.looksLikeSlide(textLines: [
            "and that is the coolest science I have ever", "been associated with", "THE ACME PODCAST",
        ]))
        #expect(!SlideFrameExtraction.looksLikeSlide(textLines: ["1", "2", "3", "4", "5", "a label on a very plain drawing here"]))
        #expect(!SlideFrameExtraction.looksLikeSlide(textLines: []))
    }

    @Test("A talk that cuts to its speaker is still a deck; an interview is not")
    func tellsADeckFromAnInterview() {
        let slide = ["Pet life extension?", "GLP-1 drugs?", "Presbyopia treatment?", "Skin rejuvenation?"]
        let speaker = ["THE ACME", "PODCAST"]
        #expect(SlideFrameExtraction.looksLikeDeck(frames: [slide, speaker, speaker]))
        #expect(!SlideFrameExtraction.looksLikeDeck(frames: [slide, speaker, speaker, speaker]))
        #expect(!SlideFrameExtraction.looksLikeDeck(frames: []))
    }

    @Test("A lecture filmed mostly on its speaker has slides; one title card does not make a deck")
    func tellsAFilmedLecture() {
        let slide = ["Pet life extension?", "GLP-1 drugs?", "Presbyopia treatment?", "Skin rejuvenation?"]
        let speaker = Array(repeating: ["THE ACME"], count: 24)
        #expect(SlideFrameExtraction.cutsToSlides(frames: speaker + [slide, slide, slide]))
        #expect(!SlideFrameExtraction.cutsToSlides(frames: speaker + [slide]))
    }

    @Test("What the automatic look makes of real videos, where a list of addresses is given")
    func readsRealVideos() async throws {
        guard let list = ProcessInfo.processInfo.environment["FOREVERLM_DECK_VIDEOS"], !list.isEmpty else { return }
        for address in list.split(separator: ",").map(String.init) {
            let sourceID = "test-deck-\(UUID().uuidString)"
            do {
                let slides = try await YouTubeSlideExtractionService.shared.extractSlides(
                    from: address, sourceID: sourceID, videoTitle: nil, onlyIfTalkHasSlides: true)
                print("DECK \(address): \(slides.count) slides at \(slides.compactMap(\.timeSeconds).map { Int($0) })")
            } catch {
                print("DECK \(address): \(error.localizedDescription)")
            }
            if let folder = try? SlideFrameExtraction.prepareOutputDirectory(sourceID: sourceID) {
                try? FileManager.default.removeItem(at: folder.deletingLastPathComponent())
            }
        }
    }

    @Test("The frames looked at first are spread over the whole video")
    func samplesEvenly() {
        #expect(SlideFrameExtraction.evenSample(Array(0..<90), count: 9) == [5, 15, 25, 35, 45, 55, 65, 75, 85])
        #expect(SlideFrameExtraction.evenSample([1, 2, 3], count: 9) == [1, 2, 3])
    }
}
