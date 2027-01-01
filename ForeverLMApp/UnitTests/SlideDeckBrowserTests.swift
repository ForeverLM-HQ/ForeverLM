import AppKit
import SwiftUI
import Testing
@testable import ForeverLM

#if os(macOS)

/// The deck a talk's slides open as, and the slides being there without asking.
@Suite("Slide deck")
@MainActor
struct SlideDeckBrowserTests {
    private static func slide(_ index: Int, _ windows: [SlideTimeWindow], image: String = "none.jpg") -> YouTubeSlideFrameContext {
        YouTubeSlideFrameContext(index: index, timeSeconds: windows.first?.start, windows: windows, imagePath: image, recognizedText: "")
    }

    private static func video(content: String) -> StudioArticle {
        var video = StudioArticle(url: "https://www.youtube.com/watch?v=abcdefghijk", title: "A talk", sourceType: .video)
        video.content = content
        video.state = .ready
        return video
    }

    @Test("It opens on the slide the video stands on")
    func opensWhereTheVideoIs() {
        let slides = [
            Self.slide(1, [SlideTimeWindow(start: 0, end: 60), SlideTimeWindow(start: 200, end: 260)]),
            Self.slide(2, [SlideTimeWindow(start: 60, end: 120)]),
            Self.slide(3, [SlideTimeWindow(start: 260, end: 300)]),
        ]
        #expect(SlideDeckPosition.index(at: nil, in: slides) == 0)
        #expect(SlideDeckPosition.index(at: 60, in: slides) == 1)
        // Between slides, the last one shown; back on the first slide, the first.
        #expect(SlideDeckPosition.index(at: 150, in: slides) == 1)
        #expect(SlideDeckPosition.index(at: 210, in: slides) == 0)
        #expect(SlideDeckPosition.index(at: 9_000, in: slides) == 2)
        #expect(SlideDeckPosition.index(at: 5, in: []) == 0)
    }

    @Test("Paging stops at both ends")
    func pagingStopsAtTheEnds() {
        #expect(SlideDeckPosition.moved(0, by: -1, count: 3) == 0)
        #expect(SlideDeckPosition.moved(1, by: 1, count: 3) == 2)
        #expect(SlideDeckPosition.moved(2, by: 1, count: 3) == 2)
        #expect(SlideDeckPosition.moved(4, by: 0, count: 2) == 1)
        #expect(SlideDeckPosition.moved(0, by: 1, count: 0) == 0)
    }

    @Test("The words follow the slide in a narrow pane and keep their room in a wide one")
    func sharesThePane() {
        // 420 wide: the slide is as tall as its width makes it.
        #expect(SlideDeckBrowser.slideHeight(in: CGSize(width: 420, height: 720)) == CGFloat(388) * 9 / 16)
        // Wide: the small slides stand beside it, and the slide stops where its words need 150 points.
        #expect(!SlideDeckBrowser.hasColumn(in: CGSize(width: 420, height: 720)))
        #expect(SlideDeckBrowser.hasColumn(in: CGSize(width: 1100, height: 720)))
        #expect(SlideDeckBrowser.slideHeight(in: CGSize(width: 1400, height: 720)) == CGFloat(720 - 44 - 150))
        #expect(SlideDeckBrowser.slideHeight(in: .zero) == 0)
        // Dragged: as asked, within what leaves both of them in sight.
        let pane = CGSize(width: 1400, height: 720)
        #expect(SlideDeckBrowser.slideHeight(300, in: pane) == 300)
        #expect(SlideDeckBrowser.slideHeight(20, in: pane) == 120)
        #expect(SlideDeckBrowser.slideHeight(900, in: pane) == CGFloat(720 - 44 - 60))
        // Down past the foot of a slide as wide as its pane, too.
        let tall = CGSize(width: 900, height: 1100), usual = SlideDeckBrowser.slideHeight(in: tall)
        #expect(SlideDeckBrowser.slideHeight(usual + 200, in: tall) == usual + 200)
        #expect(SlideDeckBrowser.slideHeight(5000, in: tall) == CGFloat(1100 - 44 - 60))
    }

    @Test("Videos are read one at a time, the one just opened first, none twice", .timeLimit(.minutes(1)))
    func readsOneAtATime() async {
        let capture = AutomaticSlideCapture()
        var read: [String] = []
        await withCheckedContinuation { done in
            let work: @MainActor (String) async -> Void = { id in
                #expect(capture.current == id)
                await Task.yield()
                read.append(id)
                if read.count == 4 { done.resume() }
            }
            for id in ["a", "b", "c", "b"] { capture.add(id, first: false, work: work) }
            capture.add("c", first: true, work: work)
            capture.add("d", first: true, work: work)
        }
        #expect(read == ["d", "c", "a", "b"])
        while capture.current != nil { await Task.yield() }
    }

    @Test("A talk opened while its stored transcript loads gets its slides", .timeLimit(.minutes(1)))
    func storedTranscriptGetsSlides() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("slides-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let service = StorageService(storeRoot: root)
        let video = Self.video(content: "[0:00] Hello.")
        try await service.saveSource(video)
        let vm = StudioViewModel(storageService: service, observeCloudKitChanges: false)
        vm.articles = [video]
        var read: [String] = []
        vm.automaticSlideCapture.readSlides = { video in
            read.append(video.id)
            return [SlideFrameExtraction.SlideFrame(index: 1, timeSeconds: 5, windows: [SlideTimeWindow(start: 0, end: 10)], localImagePath: "slide.jpg")]
        }

        // The reader asks while the transcript is being fetched: nothing starts yet.
        vm.youtubeTranscriptFetchInFlight.insert(video.id)
        vm.captureSlidesAutomatically(for: video.id, opened: true)
        #expect(vm.automaticSlideCapture.awaitingTranscript == [video.id: true])
        await Task.yield()
        #expect(read.isEmpty)

        // The fetch finds the text already stored, and its end brings the video back.
        vm.youtubeTranscriptFetchInFlight.remove(video.id)
        await vm.fetchYouTubeTranscript(for: video.id)
        while vm.articles[0].content?.contains(SlideFrameExtraction.slideSectionHeader) != true {
            try await Task.sleep(for: .milliseconds(10))
        }
        while vm.automaticSlideCapture.current != nil { await Task.yield() }
        #expect(read == [video.id])
        #expect(vm.automaticSlideCapture.awaitingTranscript.isEmpty)
        let stored = try #require(await service.loadSourceContent(video.id))
        #expect(stored.contains(SlideFrameExtraction.slideSectionHeader))
    }

    @Test("The library's talks get their slides unopened, and each video is read once", .timeLimit(.minutes(1)))
    func goesThroughTheLibrary() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("slides-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let service = StorageService(storeRoot: root)
        var stored: [String: StudioArticle] = [:]
        for name in ["talk", "interview", "refused", "hidden", "done"] {
            var video = StudioArticle(url: "https://www.youtube.com/watch?v=\(name)-\(UUID().uuidString.prefix(6))", title: name, sourceType: .video)
            video.content = "[0:00] Hello from \(name)."
            if name == "done" { video.content? += "\n\n\(SlideFrameExtraction.slideSectionHeader)\n" }
            video.state = .ready
            video.isHidden = name == "hidden"
            try await service.saveSource(video)
            // As the library lists it: without its text.
            video.content = nil
            stored[name] = video
        }
        let talk = try #require(stored["talk"])
        let without = Preferences.value(Prefs.Readers.videosWithoutSlides)
        let failures = Preferences.value(Prefs.Readers.slideCaptureFailures)
        defer {
            Preferences.set(without, for: Prefs.Readers.videosWithoutSlides)
            Preferences.set(failures, for: Prefs.Readers.slideCaptureFailures)
        }
        // Ideas already made from the talk stay the ones for its text.
        let oldHash = SourceIdeaDrafting.contentHash("[0:00] Hello from talk.")
        try await service.replaceSourceIdeas(sourceID: talk.id, contentHash: oldHash, ideas: [
            SourceIdea(id: SourceIdea.id(sourceID: talk.id, contentHash: oldHash, index: 0), sourceID: talk.id, statement: "It says hello.", recallNote: "Hello.", contentHash: oldHash, sortIndex: 0),
        ])

        let vm = StudioViewModel(storageService: service, observeCloudKitChanges: false)
        vm.articles = Array(stored.values)
        vm.hasCompletedInitialQueueLoad = true
        let capture = vm.automaticSlideCapture
        capture.pause = .zero
        capture.mayReadStoredTalks = { true }
        var read: [String] = []
        capture.readSlides = { video in
            read.append(video.title)
            switch video.title {
            case "talk":
                return [SlideFrameExtraction.SlideFrame(index: 1, timeSeconds: 5, windows: [SlideTimeWindow(start: 0, end: 10)], localImagePath: "slide.jpg")]
            case "interview":
                throw SlideExtractionError.videoShowsNoSlides
            default:
                throw SlideExtractionError.noVideoStream
            }
        }

        await vm.captureSlidesOfStoredTalks()
        #expect(read.sorted() == ["interview", "refused", "talk"])
        let text = try #require(await service.loadSourceContent(talk.id))
        #expect(text.hasPrefix("[0:00] Hello from talk."))
        #expect(text.contains(SlideFrameExtraction.slideSectionHeader))
        let listed = try #require(vm.articles.first(where: { $0.id == talk.id }))
        #expect(listed.content == nil)
        #expect(try await service.sourceIdeaContentHash(sourceID: talk.id) == SourceIdeaDrafting.contentHash(text))

        // Not again within the hour; after it, only the one that could not be
        // read, three times in all.
        await vm.captureSlidesOfStoredTalks()
        #expect(read.count == 3)
        for _ in 0..<3 {
            capture.nextSweep = .distantPast
            await vm.captureSlidesOfStoredTalks()
        }
        #expect(read.filter { $0 == "refused" }.count == 3)
        #expect(read.count == 5)
    }

    @Test("Slides join the text as it stands when they are done, once")
    func slidesJoinTheCurrentText() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("slides-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let service = StorageService(storeRoot: root)
        // The chapters arrived while the video was being read.
        let video = Self.video(content: "## Real chapter\n[0:00] Hello.")
        try await service.saveSource(video)
        let vm = StudioViewModel(storageService: service, observeCloudKitChanges: false)
        vm.articles = [video]
        let block = SlideFrameExtraction.formatSlideMarkdown([
            SlideFrameExtraction.SlideFrame(index: 1, timeSeconds: 5, windows: [SlideTimeWindow(start: 0, end: 10)], localImagePath: "Videos/x/Slides/slide_001_000005s.jpg"),
        ])

        await vm.saveSlides(block, for: video.id, over: "[0:00] Hello.")
        await vm.saveSlides(block, for: video.id, over: "[0:00] Hello.")

        let stored = try #require(await service.loadSourceContent(video.id))
        #expect(stored.hasPrefix("## Real chapter"))
        #expect(stored.components(separatedBy: SlideFrameExtraction.slideSectionHeader).count == 2)
        #expect(vm.articles[0].content == stored)
    }

    @Test("Pictures of the deck, where a folder is named for them", arguments: [NSAppearance.Name.aqua, .darkAqua], [1100, 420])
    func drawsPictures(appearance: NSAppearance.Name, width: Int) async throws {
        guard let folder = ProcessInfo.processInfo.environment["FOREVERLM_PICTURES"], !folder.isEmpty else { return }
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("deck-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let slides = try (1...14).map { number in
            let picture = NSImage(size: CGSize(width: 960, height: 540), flipped: false) { rect in
                NSColor(hue: CGFloat(number) / 14, saturation: 0.5, brightness: 0.45, alpha: 1).setFill()
                rect.fill()
                ("What slide \(number) shows" as NSString).draw(at: CGPoint(x: 60, y: 420), withAttributes: [
                    .font: NSFont.systemFont(ofSize: 48, weight: .semibold), .foregroundColor: NSColor.white,
                ])
                return true
            }
            let data = try #require(picture.tiffRepresentation.flatMap(NSBitmapImageRep.init(data:))?.representation(using: .png, properties: [:]))
            let file = root.appendingPathComponent("slide-\(number).png")
            try data.write(to: file)
            return Self.slide(number, [SlideTimeWindow(start: Double(number * 60), end: Double(number * 60 + 60))], image: file.path)
        }
        let transcript = (1...14).map { "[\($0):00] What was said over slide \($0), in a sentence or two that takes up some room. The speaker then moves on." }
            .joined(separator: "\n\n")
        let vm = StudioViewModel(storageService: StorageService(storeRoot: root), observeCloudKitChanges: false)
        let size = CGSize(width: width, height: 720)
        let window = NSWindow(contentRect: CGRect(origin: .zero, size: size), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: appearance)
        let view = NSHostingView(rootView: SlideDeckBrowser(
            article: Self.video(content: transcript), slides: slides, transcript: transcript,
            startSeconds: 8 * 60, playFrom: { _ in }, close: {}
        ).environment(vm))
        window.contentView = view
        view.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .seconds(1))
        let bitmap = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: bitmap)
        let name = "mac-slide-deck-\(width)-\(appearance == .aqua ? "light" : "dark").png"
        try #require(bitmap.representation(using: .png, properties: [:]))
            .write(to: URL(fileURLWithPath: folder, isDirectory: true).appendingPathComponent(name))
        window.close()
    }
}
#endif
