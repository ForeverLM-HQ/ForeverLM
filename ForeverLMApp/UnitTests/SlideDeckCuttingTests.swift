import CoreGraphics
import Foundation
import Testing
@testable import ForeverLM

#if os(macOS)

/// What becomes of a talk's frames once `SlideCutout` has said where the slide is.
@Suite("Slide deck cutting")
@MainActor
struct SlideDeckCuttingTests {
    private nonisolated static let corner = SlideCutout.Quad(
        topLeft: CGPoint(x: 0.5, y: 0), topRight: CGPoint(x: 1, y: 0),
        bottomRight: CGPoint(x: 1, y: 0.5), bottomLeft: CGPoint(x: 0.5, y: 0.5)
    )

    /// A 640 × 360 frame of noise in large blocks, so two seeds never look alike.
    private static func picture(_ seed: UInt64) throws -> CGImage {
        let context = try #require(CGContext(
            data: nil, width: 640, height: 360, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ))
        var state = seed &* 0x9E37_79B9_7F4A_7C15 | 1
        for column in 0..<16 {
            for row in 0..<9 {
                state ^= state << 13; state ^= state >> 7; state ^= state << 17
                context.setFillColor(gray: CGFloat(state % 256) / 255, alpha: 1)
                context.fill(CGRect(x: column * 40, y: row * 40, width: 40, height: 40))
            }
        }
        return try #require(context.makeImage())
    }

    /// Frames 1 to `seeds.count` in a folder of their own.
    private static func frames(_ seeds: [UInt64], in folder: URL) throws -> [SlideFrameExtraction.SlideFrame] {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return try seeds.enumerated().map { offset, seed in
            let file = folder.appendingPathComponent("slide_\(offset + 1).jpg")
            try SlideFrameExtraction.writeJPEG(picture(seed), to: file)
            let start = Double(offset * 60)
            return SlideFrameExtraction.SlideFrame(
                index: offset + 1, timeSeconds: start, windows: [SlideTimeWindow(start: start, end: start + 60)], localImagePath: file.path
            )
        }
    }

    private static func temporaryFolder() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("cutting-\(UUID().uuidString)")
    }

    @Test("A cut is read back from its line, and nothing else is")
    func cutLine() throws {
        let line = SlideDeckCutting.line(for: Self.corner)
        #expect(line == "Cut: 0.5000,0.0000 1.0000,0.0000 1.0000,0.5000 0.5000,0.5000")
        #expect(SlideDeckCutting.quad(fromLine: line) == Self.corner)
        #expect(SlideDeckCutting.quad(fromLine: "Cut: the budget") == nil)
        #expect(SlideDeckCutting.quad(fromLine: "Cut: 1,2 3,4 5,6 7,8") == nil)
    }

    @Test("New frames: the slide is cut out, people and repeats are hidden")
    func newFrames() throws {
        let folder = Self.temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let frames = try Self.frames([1, 2, 3, 1], in: folder)
        let slides = SlideDeckCutting.slides(among: frames) { count, _ in
            #expect(count == 4)
            return [.whole, .notSlide, .cut(Self.corner), .whole]
        }
        #expect(slides.filter(\.isShown).map(\.index) == [1, 3])
        let parsed = YouTubeSlideContentParser.parse(SlideFrameExtraction.formatSlideMarkdown(slides))
        #expect(parsed.displaySlides.map(\.index) == [1, 3])
        #expect(parsed.slides.count == 4)
        #expect(slides.first?.windows == [SlideTimeWindow(start: 0, end: 60), SlideTimeWindow(start: 180, end: 240)])
        #expect(slides[2].cut == Self.corner)

        let files = FileManager.default
        #expect(files.fileExists(atPath: frames[0].localImagePath))
        // Left out, not thrown away.
        #expect(files.fileExists(atPath: frames[1].localImagePath))
        // The whole frame of a cut slide is kept, and cutting again starts from it.
        #expect(files.fileExists(atPath: SlideDeckCutting.wholeFrameURL(for: URL(fileURLWithPath: frames[2].localImagePath)).path))
        _ = SlideDeckCutting.cutFrames(at: [frames[2].localImagePath]) { _, frame in
            #expect(frame(0)?.width == 640)
            return [.whole]
        }
    }

    /// A white slide with a title of `seed`'s own and the first `steps` of its blocks.
    private static func build(_ seed: Int, steps: Int) throws -> CGImage {
        let context = try #require(CGContext(
            data: nil, width: 1280, height: 720, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ))
        context.setFillColor(gray: 1, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: 1280, height: 720))
        context.setFillColor(gray: 0.1, alpha: 1)
        for bar in 0..<20 where (seed >> (bar % 5)) & 1 == bar % 2 { context.fill(CGRect(x: 100 + bar * 50, y: 640, width: 30, height: 40)) }
        for step in 0..<steps {
            for bar in 0..<8 { context.fill(CGRect(x: 80 + step * 300 + bar * 30, y: 200, width: 14, height: 60 + (bar * 37 + step * 53) % 200)) }
        }
        return try #require(context.makeImage())
    }

    @Test("A slide that builds up is its last step; one that drops something is a slide of its own")
    func steps() throws {
        let looks = try [Self.build(1, steps: 1), Self.build(1, steps: 2), Self.build(1, steps: 3), Self.build(6, steps: 3), Self.build(6, steps: 1)]
            .map { try #require(SlideDeckCutting.StepLook($0)) }
        #expect(looks[0].isKept(on: looks[2]))
        #expect(!looks[2].isKept(on: looks[0]))
        #expect(!looks[2].isKept(on: looks[3]))
        let slides = zip(["a", "b", "c", "d", "e"], looks).map { (path: $0.0, look: Optional($0.1)) }
        #expect(SlideDeckCutting.joined(slides) == ["a": "c", "b": "c"])
        // A picture that is not here ends a build.
        #expect(SlideDeckCutting.joined([slides[0], (path: "x", look: nil), slides[2]]).isEmpty)
    }

    /// A slide with a label that comes up last, or without it yet.
    private static func labelled(_ isFinished: Bool) throws -> CGImage {
        let context = try #require(CGContext(
            data: nil, width: 1280, height: 720, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ))
        try context.draw(build(1, steps: 3), in: CGRect(x: 0, y: 0, width: 1280, height: 720))
        context.setFillColor(gray: 0.1, alpha: 1)
        if isFinished { context.fill(CGRect(x: 1000, y: 80, width: 180, height: 30)) }
        return try #require(context.makeImage())
    }

    /// Not steps of a build: another slide came between them.
    @Test("Of two frames of one slide, the finished one is shown, whichever came first", arguments: [0, 2])
    func finishedRepeat(unfinishedAt place: Int) throws {
        let folder = Self.temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let frames = try Self.frames([1, 2, 1], in: folder)
        for index in [0, 2] {
            try SlideFrameExtraction.writeJPEG(Self.labelled(index != place), to: URL(fileURLWithPath: frames[index].localImagePath))
        }
        let slides = SlideDeckCutting.slides(among: frames) { count, _ in Array(repeating: .whole, count: count) }

        let finished = 2 - place
        #expect(slides.filter(\.isShown).map(\.index) == [2, finished + 1].sorted())
        #expect(slides[finished].windows == [SlideTimeWindow(start: 0, end: 60), SlideTimeWindow(start: 120, end: 180)])
    }

    @Test("The steps of a stored slide become one, with their times and scores, and can be parted again")
    func storedSteps() async throws {
        let root = Self.temporaryFolder()
        defer { try? FileManager.default.removeItem(at: root) }
        let service = StorageService(storeRoot: root)
        var video = StudioArticle(url: "https://www.youtube.com/watch?v=steps-\(UUID().uuidString.prefix(6))", title: "Talk", sourceType: .video)
        let frames = try Self.frames([1, 2, 3, 4], in: root.appendingPathComponent("talk"))
        for (frame, picture) in zip(frames, try [Self.build(1, steps: 1), Self.build(1, steps: 2), Self.build(1, steps: 3), Self.build(6, steps: 2)]) {
            try SlideFrameExtraction.writeJPEG(picture, to: URL(fileURLWithPath: frame.localImagePath))
        }
        video.content = Self.storedText(frames).replacingOccurrences(of: SlideDeckCutting.stepsMarker + "\n", with: "")
        video.state = .ready
        try await service.saveSource(video)
        let vm = StudioViewModel(storageService: service, observeCloudKitChanges: false)
        vm.articles = [video]
        vm.hasCompletedInitialQueueLoad = true
        vm.automaticSlideCapture.mayJoinSteps = { true }
        vm.automaticSlideCapture.pauseBetweenDecks = .zero

        // Two steps and the next slide were scored two days ago.
        let key = Prefs.Families.siteRecall.key(video.id), day = Date(timeIntervalSinceNow: -2 * 86_400)
        defer { Preferences.set(nil, for: key) }
        for token in ["t60", "t120", "t180"] {
            SiteRecallState.record(artifactID: video.id, page: SiteFilePath.entryFile, figureID: token, grade: token == "t60" ? .missed : .got, at: day)
        }
        await vm.joinSlideStepsOfStoredTalks()
        let text = try #require(await service.loadSourceContent(video.id))
        #expect(text.contains(SlideDeckCutting.stepsMarker))
        var shown = YouTubeSlideContentParser.parse(text).displaySlides
        #expect(shown.map(\.index) == [3, 4])
        #expect(shown.first?.windows == [SlideTimeWindow(start: 0, end: 180)])
        #expect(YouTubeSlideFrameContext.frame(at: "t=60", in: shown)?.index == 3)
        let entries = SiteRecallState(storedValue: Preferences.value(key)).entries
        #expect(Set(entries.keys) == Set(["t0", "t180"].map { SiteRecallState.entryKey(page: SiteFilePath.entryFile, figureID: $0) }))
        #expect(entries[SiteRecallState.entryKey(page: SiteFilePath.entryFile, figureID: "t0")]?.reviews == 2)

        #expect(try await vm.cutSlides(of: video.id, as: [1: .whole]) == 3)
        shown = YouTubeSlideContentParser.parse(try #require(await service.loadSourceContent(video.id))).displaySlides
        #expect(shown.map(\.timeSeconds) == [0, 60, 180])
        #expect(try await vm.joinSlideSteps(of: video.id, named: [[1, 3]]) == 2)
    }

    /// The deck: 1 lacks its label, 2 is finished, 3 is cut out of its frame and lacks its label,
    /// 4 is hidden, 5 is followed by another slide in the same time, 6 can't be had any more.
    @Test("Pictures taken again replace those that lack something, and nothing else about the deck changes")
    func retakenDeck() async throws {
        let root = Self.temporaryFolder()
        defer { try? FileManager.default.removeItem(at: root) }
        let service = StorageService(storeRoot: root)
        var video = StudioArticle(url: "https://www.youtube.com/watch?v=again-\(UUID().uuidString.prefix(6))", title: "Talk", sourceType: .video)
        var frames = try Self.frames([1, 2, 3, 4, 5, 6], in: root.appendingPathComponent("talk"))
        func file(_ number: Int) -> URL { URL(fileURLWithPath: frames[number - 1].localImagePath) }
        for number in [1, 3] { try SlideFrameExtraction.writeJPEG(Self.labelled(false), to: file(number)) }
        try SlideFrameExtraction.writeJPEG(Self.labelled(true), to: file(2))
        let lowerHalf = SlideCutout.Quad(
            topLeft: CGPoint(x: 0, y: 0.5), topRight: CGPoint(x: 1, y: 0.5), bottomRight: CGPoint(x: 1, y: 1), bottomLeft: CGPoint(x: 0, y: 1)
        )
        _ = SlideDeckCutting.cutFrames(at: [frames[2].localImagePath]) { _, _ in [.cut(lowerHalf)] }
        frames[2].cut = lowerHalf
        frames[3].isShown = false
        video.content = "[0:00] Hello.\n\n" + SlideFrameExtraction.formatSlideMarkdown(frames)
        video.state = .ready
        try await service.saveSource(video)
        let vm = StudioViewModel(storageService: service, observeCloudKitChanges: false)
        vm.articles = [video]
        let finished = try Self.labelled(true), another = try Self.build(6, steps: 3)
        vm.automaticSlideCapture.retakes = { _, slides in
            #expect(slides.map(\.index) == [1, 2, 3, 5, 6])
            return slides.filter { $0.index != 6 }.map {
                .init(imagePath: $0.imagePath, seconds: Double($0.index * 60 - 7), image: $0.index == 5 ? another : finished)
            }
        }
        let before = try [1, 2, 4, 5, 6].map { try Data(contentsOf: file($0)) }

        let result = try await vm.retakeSlides(of: video.id)
        #expect(result == StudioViewModel.RetakenSlides(replaced: [1, 3], unchanged: [2], different: [5], missed: [6]))
        let after = try [1, 2, 4, 5, 6].map { try Data(contentsOf: file($0)) }
        #expect(zip(before, after).map { $0 == $1 } == [false, true, true, true, true])
        // The cut one is cut from its new frame, the same way.
        let cut = try #require(SlideDeckCutting.picture(at: file(3).path, whole: false))
        #expect(cut.height == 360)
        #expect(SlideDeckCutting.SlidePicture(cut).hasAll(of: SlideDeckCutting.SlidePicture(try #require(SlideCutout.cut(finished, to: lowerHalf)))))
        #expect(SlideDeckCutting.picture(at: file(3).path, whole: true)?.height == 720)

        let text = try #require(await service.loadSourceContent(video.id))
        let was = YouTubeSlideContentParser.parse(try #require(video.content)).slides, now = YouTubeSlideContentParser.parse(text).slides
        #expect(now.map(\.takenSeconds) == [53, 113, 173, nil, nil, nil])
        #expect(now.map(\.windows) == was.map(\.windows))
        #expect(now.map(\.imagePath) == was.map(\.imagePath))
        #expect(now.map(\.cut) == was.map(\.cut))
        #expect(now.map(\.isNonSlide) == was.map(\.isNonSlide))
        #expect(!SlideFrameExtraction.assistantFacingContent(text).contains("Taken: "))
        // Cutting the deck later keeps the line.
        let recut = try #require(SlideDeckCutting.applying([file(1).path: .init(cut: Self.corner)], to: text))
        #expect(YouTubeSlideContentParser.parse(recut).slides.first?.takenSeconds == 53)

        #expect(try await vm.retakeSlides(of: video.id).replaced.isEmpty)
        #expect(await service.loadSourceContent(video.id) == text)
    }

    @Test("Two people talking have no slides, and their frames are left alone")
    func onlyPeople() throws {
        let folder = Self.temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let frames = try Self.frames([1, 2], in: folder)
        #expect(SlideDeckCutting.slides(among: frames) { count, _ in Array(repeating: .notSlide, count: count) }.isEmpty)
        #expect(frames.allSatisfy { FileManager.default.fileExists(atPath: $0.localImagePath) })
    }

    /// A block as it was stored before slides were cut.
    private static func storedText(_ frames: [SlideFrameExtraction.SlideFrame]) -> String {
        "[0:00] Hello.\n\n" + SlideFrameExtraction.formatSlideMarkdown(frames).replacingOccurrences(of: SlideDeckCutting.marker + "\n", with: "")
    }

    @Test("A stored deck keeps its numbers, its cuts and the times of its repeats")
    func storedBlock() throws {
        let frames = (1...4).map {
            SlideFrameExtraction.SlideFrame(
                index: $0, timeSeconds: Double($0 * 60), windows: [SlideTimeWindow(start: Double($0 * 60), end: Double($0 * 60 + 60))], localImagePath: "Videos/x/Slides/\($0).jpg"
            )
        }
        let before = Self.storedText(frames)
        #expect(!before.contains(SlideDeckCutting.marker))
        let changes: [String: SlideDeckCutting.Change] = [
            "Videos/x/Slides/1.jpg": .init(cut: Self.corner),
            "Videos/x/Slides/2.jpg": .init(isSlide: false),
            "Videos/x/Slides/3.jpg": .init(),
            "Videos/x/Slides/4.jpg": .init(repeatOf: "Videos/x/Slides/1.jpg"),
        ]
        let after = try #require(SlideDeckCutting.applying(changes, to: before))
        #expect(after.hasPrefix("[0:00] Hello."))
        #expect(after.contains(SlideDeckCutting.marker))
        let shown = YouTubeSlideContentParser.parse(after).displaySlides
        #expect(shown.map(\.index) == [1, 3])
        #expect(shown.first?.cut == Self.corner)
        #expect(shown.first?.windows == [SlideTimeWindow(start: 60, end: 120), SlideTimeWindow(start: 240, end: 300)])
        #expect(shown.last?.cut == nil)
        // Written twice it is the same text.
        #expect(SlideDeckCutting.applying(changes, to: after) == after)

        let people = changes.mapValues { _ in SlideDeckCutting.Change(isSlide: false) }
        #expect(SlideDeckCutting.applying(people, to: before) == nil)
    }

    @Test("A talk's points are kept beside its slides, survive a cut, and each slide shows its own")
    func talkPoints() throws {
        let text = """
        [60-80] Seventy-four features were measured
        - from the HPA axis
        - and amino acids
          - in blood
        [130-170] Each defect changes the response in kind
        """
        let points = try TalkPoint.read(text)
        #expect(points.map(\.under.count) == [3, 0])
        #expect(points[0].under.map(\.level) == [1, 1, 2])
        #expect(TalkPoint.written(points) == text)
        #expect(throws: TalkPoint.Unreadable.self) { try TalkPoint.read("No time") }

        let frames = (1...2).map {
            SlideFrameExtraction.SlideFrame(
                index: $0, timeSeconds: Double($0 * 60), windows: [SlideTimeWindow(start: Double($0 * 60), end: Double($0 * 60 + 60))], localImagePath: "Videos/x/Slides/\($0).jpg"
            )
        }
        let before = Self.storedText(frames)
        #expect(TalkPoint.storing(points, in: "[0:00] Hello.") == nil)
        let stored = try #require(TalkPoint.storing(points, in: before))
        #expect(TalkPoint.storing(points, in: stored) == stored)
        #expect(!SlideFrameExtraction.assistantFacingContent(stored).contains("Seventy-four"))
        let cut = try #require(SlideDeckCutting.applying(["Videos/x/Slides/1.jpg": .init(cut: Self.corner)], to: stored))
        let parsed = YouTubeSlideContentParser.parse(cut)
        #expect(parsed.points == points)
        #expect(parsed.transcriptContent == "[0:00] Hello.")
        let shown = SlideSpeech(slides: parsed.displaySlides, transcript: parsed.transcriptContent).points(parsed.points)
        #expect(shown[1]?.map(\.text) == ["Seventy-four features were measured", "from the HPA axis", "and amino acids", "in blood"])
        #expect(shown[2]?.map(\.text) == ["Each defect changes the response in kind"])
        let removed = try #require(TalkPoint.storing([], in: stored))
        #expect(YouTubeSlideContentParser.parse(removed).points.isEmpty && !removed.contains(TalkPoint.linePrefix))
    }

    @Test("Decks taken before are cut once; an interview loses its slides")
    func storedTalks() async throws {
        let root = Self.temporaryFolder()
        defer { try? FileManager.default.removeItem(at: root) }
        let service = StorageService(storeRoot: root)
        let without = Preferences.value(Prefs.Readers.videosWithoutSlides)
        defer { Preferences.set(without, for: Prefs.Readers.videosWithoutSlides) }

        var stored: [String: StudioArticle] = [:]
        for name in ["talk", "interview"] {
            var video = StudioArticle(url: "https://www.youtube.com/watch?v=\(name)-\(UUID().uuidString.prefix(6))", title: name, sourceType: .video)
            video.content = Self.storedText(try Self.frames(name == "talk" ? [1, 2] : [3, 4, 5], in: root.appendingPathComponent(name)))
            video.state = .ready
            try await service.saveSource(video)
            // As the library lists it: without its text.
            video.content = nil
            stored[name] = video
        }
        let vm = StudioViewModel(storageService: service, observeCloudKitChanges: false)
        vm.articles = Array(stored.values)
        vm.hasCompletedInitialQueueLoad = true
        vm.automaticSlideCapture.mayReadStoredTalks = { true }
        vm.automaticSlideCapture.judge = { count, _ in
            Array(repeating: count == 2 ? .cut(Self.corner) : .notSlide, count: count)
        }

        await vm.cutOutSlidesOfStoredTalks()
        let talk = try #require(stored["talk"]), interview = try #require(stored["interview"])
        let cut = try #require(await service.loadSourceContent(talk.id))
        #expect(cut.contains(SlideDeckCutting.marker))
        #expect(YouTubeSlideContentParser.parse(cut).displaySlides.allSatisfy { $0.cut == Self.corner })
        let rest = try #require(await service.loadSourceContent(interview.id))
        #expect(rest.contains("Hello."))
        #expect(!SlideFrameExtraction.containsSlideSection(rest))
        #expect(Preferences.value(Prefs.Readers.videosWithoutSlides)?.contains(interview.id) == true)

        // Not a second time.
        vm.automaticSlideCapture.judge = { count, _ in
            Issue.record("A cut deck was judged again")
            return Array(repeating: .whole, count: count)
        }
        await vm.cutOutSlidesOfStoredTalks()
    }

    @Test("Cuts made by eye are read, applied to the slides they name, and taken back")
    func cutsByEye() async throws {
        let cuts = try MCPDataStore.slideCuts([
            ["slides": "1-2", "corners": [0.5, 0, 1, 0, 1, 0.5, 0.5, 0.5]], ["slides": "4", "no_slide": true],
        ] as [[String: Any]])
        #expect(cuts == [1: .cut(Self.corner), 2: .cut(Self.corner), 4: .notSlide])
        #expect(throws: (any Error).self) { try MCPDataStore.slideCuts([["slides": "1", "corners": [1, 0, 0, 0, 0, 1, 1, 1]]] as [[String: Any]]) }

        let root = Self.temporaryFolder()
        defer { try? FileManager.default.removeItem(at: root) }
        let service = StorageService(storeRoot: root)
        var video = StudioArticle(url: "https://www.youtube.com/watch?v=eye-\(UUID().uuidString.prefix(6))", title: "Talk", sourceType: .video)
        let frames = try Self.frames([1, 2, 3, 4], in: root.appendingPathComponent("talk"))
        video.content = Self.storedText(frames)
        video.state = .ready
        try await service.saveSource(video)
        let vm = StudioViewModel(storageService: service, observeCloudKitChanges: false)
        vm.articles = [video]
        vm.hasCompletedInitialQueueLoad = true

        #expect(try await vm.cutSlides(of: video.id, as: cuts) == 3)
        var parsed = YouTubeSlideContentParser.parse(try #require(await service.loadSourceContent(video.id)))
        #expect(parsed.displaySlides.map(\.index) == [1, 2, 3])
        #expect(parsed.displaySlides.map(\.cut) == [Self.corner, Self.corner, nil])
        #expect(SlideDeckCutting.picture(at: frames[0].localImagePath, whole: true)?.width == 640)
        #expect((SlideDeckCutting.picture(at: frames[0].localImagePath, whole: false)?.width ?? 640) < 640)

        #expect(try await vm.cutSlides(of: video.id, as: [1: .whole, 4: .whole]) == 4)
        parsed = YouTubeSlideContentParser.parse(try #require(await service.loadSourceContent(video.id)))
        #expect(parsed.displaySlides.map(\.cut) == [nil, Self.corner, nil, nil])
        #expect(SlideDeckCutting.picture(at: frames[0].localImagePath, whole: false)?.width == 640)
        // A first go by the app itself, but for what was looked at.
        vm.automaticSlideCapture.judge = { count, _ in Array(repeating: .notSlide, count: count) }
        #expect(try await vm.cutSlides(of: video.id, as: [2: .whole, 3: .whole], judged: true) == 2)
        await #expect(throws: (any Error).self) { try await vm.cutSlides(of: video.id, as: [9: .whole]) }
    }

    @Test("Beside the video, the slide it stands on is marked")
    func rail() {
        let slides = (1...3).map {
            YouTubeSlideFrameContext(index: $0, timeSeconds: Double($0 * 60), windows: [SlideTimeWindow(start: Double($0 * 60), end: Double($0 * 60 + 60))], imagePath: "\($0).jpg", recognizedText: "")
        }
        #expect(VideoSlideRail.current(at: nil, in: slides) == nil)
        #expect(VideoSlideRail.current(at: 10, in: slides) == nil)
        #expect(VideoSlideRail.current(at: 130, in: slides) == slides[1].id)
        #expect(VideoSlideRail.fits(slideCount: 3, paneWidth: 900, minVideo: 400))
        #expect(!VideoSlideRail.fits(slideCount: 1, paneWidth: 900, minVideo: 400))
        #expect(!VideoSlideRail.fits(slideCount: 3, paneWidth: 420, minVideo: 400))
    }
}

/// What a free model's answer has to hold before a talk shows it.
@Suite("Talk points from a model")
struct TalkPartTests {
    private static let said = [
        "We exercised the mice for two weeks and looked at the muscle afterwards.",
        "The mitochondria got longer, by about 30 percent, which surprised everybody.",
        "Fusion probably goes up because damaged proteins have to be shared around.",
        "Fission might also go down, although nobody measured that directly yet.",
        "Patients with mutated genomes show the opposite, namely fragmented networks.",
        "Their energy expenditure climbs and their capacity for exercise becomes lower.",
    ]

    private static var part: TalkPart {
        TalkPart(first: 0, sentences: said.enumerated().map { .init(text: $1, start: Double($0) * 5, end: Double($0) * 5 + 5) }, slideStarts: [2])
    }

    private static let answer = """
    1-2 Two weeks of exercise made the mitochondria in the muscle of mice longer
    - by about 30 percent, which surprised everybody
    [3-4] Why?
      - fusion probably goes up, because damaged proteins have to be shared
        - fission might go down, not measured directly yet
    5 Patients with mutated genomes show the opposite: fragmented networks
    """

    @Test("Points get the times of their sentences, and one passed over is added as it was said")
    func read() throws {
        let points = try Self.part.read(Self.answer)
        #expect(points.map(\.start) == [0, 10, 20, 25])
        #expect(points.map(\.end) == [10, 20, 25, 30])
        #expect(points[1].under.map(\.level) == [1, 2])
        #expect(points[3].text == Self.said[5])
        #expect(Self.part.request.contains("# new slide\n3 Fusion"))
    }

    @Test("An answer that sums up, leaves out or makes up is refused", arguments: [
        "1-6 Exercise is good for mitochondria",
        "1 We exercised the mice for two weeks",
        TalkPartTests.answer.replacingOccurrences(of: "30", with: "45"),
        "Here are the points:\n" + TalkPartTests.answer,
        TalkPartTests.answer.replacingOccurrences(of: "Patients with mutated genomes show the opposite: fragmented networks", with: "Customers of the bakery noticed cheaper bread behind lower shelves"),
    ])
    func refuses(answer: String) {
        #expect(throws: TalkPart.Unusable.self) { try Self.part.read(answer) }
    }

    @Test("Sentences keep the time they were said, across captions")
    func times() {
        let sentences = SpokenWords.timedSentences([(0, "Uh, this is the first sentence and it"), (10, "goes on over here. Then comes another one."), (20, "And a third one follows it.")])
        #expect(sentences.map(\.text) == ["This is the first sentence and it goes on over here.", "Then comes another one.", "And a third one follows it."])
        #expect(sentences[0].start == 0 && sentences[1].start > 10 && sentences[1].start < 20 && sentences[2].start == 20)
    }
}

/// How a cut comes out.
@Suite("Slide cutout shape")
struct SlideCutoutShapeTests {
    /// A dark 1600 × 900 room with a slide at `corners` (pixels from the top left), its
    /// left half red and its right half blue.
    private static func room(_ corners: [CGPoint]) throws -> CGImage {
        let context = try #require(CGContext(
            data: nil, width: 1600, height: 900, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ))
        context.translateBy(x: 0, y: 900)
        context.scaleBy(x: 1, y: -1)
        func middle(_ a: CGPoint, _ b: CGPoint) -> CGPoint { CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2) }
        let top = middle(corners[0], corners[1]), bottom = middle(corners[3], corners[2])
        context.setFillColor(red: 1, green: 0, blue: 0, alpha: 1)
        context.addLines(between: [corners[0], top, bottom, corners[3]])
        context.fillPath()
        context.setFillColor(red: 0, green: 0, blue: 1, alpha: 1)
        context.addLines(between: [top, corners[1], corners[2], bottom])
        context.fillPath()
        return try #require(context.makeImage())
    }

    private static func color(of image: CGImage, x: Double, y: Double) throws -> [UInt8] {
        let context = try #require(CGContext(
            data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ))
        let width = Double(image.width), height = Double(image.height)
        context.draw(image, in: CGRect(x: -x * width, y: -(1 - y) * height, width: width, height: height))
        let pixel = try #require(context.data).assumingMemoryBound(to: UInt8.self)
        return [pixel[0], pixel[1], pixel[2]]
    }

    @Test("A slide seen from the side comes out straight, whole and in a slide's shape", arguments: [
        [CGPoint(x: 91, y: 92), CGPoint(x: 1010, y: 50), CGPoint(x: 1004, y: 702), CGPoint(x: 82, y: 669)],
        [CGPoint(x: 281, y: 116), CGPoint(x: 916, y: 145), CGPoint(x: 929, y: 490), CGPoint(x: 299, y: 552)],
    ])
    func keystone(corners: [CGPoint]) throws {
        let part = corners.map { CGPoint(x: $0.x / 1600, y: $0.y / 900) }
        let slide = try #require(SlideCutout.cut(try Self.room(corners), to: .init(topLeft: part[0], topRight: part[1], bottomRight: part[2], bottomLeft: part[3])))
        #expect(abs(Double(slide.width) / Double(slide.height) - 16.0 / 9) < 0.01)
        for y in [0.03, 0.5, 0.97] {
            let left = try Self.color(of: slide, x: 0.03, y: y), right = try Self.color(of: slide, x: 0.97, y: y)
            #expect(left[0] > 180 && left[2] < 80)
            #expect(right[2] > 180 && right[0] < 80)
        }
    }

    @Test("A slide beside a webcam keeps its own pixels")
    func straight() throws {
        let slide = try #require(SlideCutout.cut(
            try Self.room([CGPoint(x: 0, y: 0), CGPoint(x: 1200, y: 0), CGPoint(x: 1200, y: 900), CGPoint(x: 0, y: 900)]),
            to: .init(topLeft: .zero, topRight: CGPoint(x: 0.75, y: 0), bottomRight: CGPoint(x: 0.75, y: 1), bottomLeft: CGPoint(x: 0, y: 1))
        ))
        #expect(slide.width == 1200 && slide.height == 900)
    }
}

#endif
