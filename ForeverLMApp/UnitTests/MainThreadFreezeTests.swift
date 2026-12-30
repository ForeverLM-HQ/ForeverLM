#if os(macOS)
import AppKit
import SwiftUI
import Testing
@testable import ForeverLM

/// Holds the app to "no beachballs can ever happen" (product owner,
/// 2026-12-30): a library of thousands of made-up slides, worked as the
/// freezes of that day were, may never hold up the main thread for as long as
/// `UIResponsivenessMonitor` calls a stall. Run before each beta. The longest
/// hold of each part is printed, also when it passes.
@MainActor
@Suite("No freezes in a large library", .serialized)
struct MainThreadFreezeTests {
    private static let limit: TimeInterval = 1.0

    /// Times how long the main run loop goes without turning, in every mode.
    @MainActor
    private final class Meter {
        private var timer: Timer?
        private var lastTurn = ProcessInfo.processInfo.systemUptime
        private(set) var longest: TimeInterval = 0

        init() {
            let timer = Timer(timeInterval: 0.01, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.turned() }
            }
            self.timer = timer
            RunLoop.main.add(timer, forMode: .common)
        }

        private func turned() {
            let now = ProcessInfo.processInfo.systemUptime
            longest = max(longest, now - lastTurn)
            lastTurn = now
        }

        /// Judges the longest hold since the last call, once the loop has turned.
        func check(_ part: String) async throws {
            try await Task.sleep(for: .milliseconds(100))
            let held = longest
            longest = 0
            print("MAIN_THREAD_HELD \(part) longest=\(String(format: "%.3f", held))s")
            #expect(held < MainThreadFreezeTests.limit, "\(part) held the main thread for \(held) s")
        }

        /// As `check`, for work begun by `work`; where it held the thread for
        /// half the limit or more, what the thread was doing is printed too.
        func check(_ part: String, within wait: Duration, of work: () throws -> Void) async throws {
            let (captures, capture) = AsyncStream.makeStream(of: MainThreadSampler.Capture.self)
            let sampler = MainThreadSampler.shared
            let samples = sampler?.begin(stalledFor: 0) {
                capture.yield($0)
                capture.finish()
            } ?? false
            try work()
            try await Task.sleep(for: wait)
            sampler?.end()
            let held = max(longest, ProcessInfo.processInfo.systemUptime - lastTurn)
            try await check(part)
            guard samples, held >= MainThreadFreezeTests.limit / 2 else { return }
            for await taken in captures {
                let lines = await Task.detached { Self.stacks(MainThreadStallReport(capture: taken).render()) }.value
                for line in lines { print("MAIN_THREAD_STACK \(line)") }
            }
        }

        /// The calls seen in at least 20 samples (0.1 s), each after its depth.
        private nonisolated static func stacks(_ report: String) -> [String] {
            report.split(separator: "\n").drop { !$0.hasPrefix("Call graph:") }.prefix { !$0.hasPrefix("Binary Images:") }
                .compactMap { line in
                    let indent = line.prefix { " +!:|".contains($0) }.count
                    let text = line.dropFirst(indent)
                    guard let first = text.split(separator: " ").first, let last = text.split(separator: " ").last,
                          (Int(first) ?? Int(last) ?? 0) >= 20 else { return nil }
                    return "\(indent / 2) \(text.prefix(220))"
                }
        }

        func stop() { timer?.invalidate() }
    }

    /// Slides with real pages on disk, each a picture as a PDF's slides are.
    @MainActor
    private struct Library {
        let slides: [Slide]

        static func make(_ count: Int) async throws -> Library {
            let prefix = "freeze-\(UUID().uuidString.prefix(8).lowercased())"
            let picture = try #require(png())
            let deck = SlideDeck(sourceID: "freeze-talk", title: "A talk", kind: .document, added: Date(timeIntervalSince1970: 0), slides: [])
            let ids = (0..<count).map { "\(prefix)-\($0)" }
            let pages = ids.enumerated().map { index, id in
                let slide = DeckSlide(sourceID: "freeze-talk", number: index + 1, place: .page(index + 1, path: "none.pdf"), text: "")
                return (id: id, html: DeckSlidePage.html(for: slide, title: "Slide \(index)", deck: deck, picture: "slide.png"))
            }
            let root = URL(fileURLWithPath: StorageService.libraryRootPath, isDirectory: true)
            let folders = pages.map { LocalSiteSchemeHandler.siteDirectory(artifactID: $0.id, contentRoot: root) }
            try await Task.detached {
                for (page, folder) in zip(pages, folders) {
                    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                    try Data(page.html.utf8).write(to: folder.appendingPathComponent(SiteFilePath.entryFile))
                    try picture.write(to: folder.appendingPathComponent("slide.png"))
                }
            }.value
            return Library(slides: ids.enumerated().compactMap { index, id in MainThreadFreezeTests.slide(id, "Slide \(index)") })
        }

        func remove() {
            let root = URL(fileURLWithPath: StorageService.libraryRootPath, isDirectory: true)
            for slide in slides {
                try? FileManager.default.removeItem(
                    at: LocalSiteSchemeHandler.siteDirectory(artifactID: slide.id, contentRoot: root).deletingLastPathComponent()
                )
            }
        }

        private static func png() -> Data? {
            guard let bitmap = NSBitmapImageRep(
                bitmapDataPlanes: nil, pixelsWide: 960, pixelsHigh: 540, bitsPerSample: 8, samplesPerPixel: 4,
                hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
            ) else { return nil }
            return bitmap.representation(using: .png, properties: [:])
        }
    }

    private static func slide(_ id: String, _ title: String, updated: Double = 1_000) -> Slide? {
        Slide(ArtifactRecord(
            id: id, title: title, homeNotebookID: nil, linkedNotebookIDs: [],
            linkedURL: LinkedPage.localSiteURL(artifactID: id).absoluteString, kind: .slide,
            createdAt: Date(timeIntervalSince1970: 1_000), updatedAt: Date(timeIntervalSince1970: updated)
        ))
    }

    private static func viewModel() -> (vm: StudioViewModel, root: URL) {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("freeze-\(UUID().uuidString)")
        let vm = StudioViewModel(storageService: StorageService(storeRoot: root), observeCloudKitChanges: false)
        vm.hasLoadedArtifactsOnce = true
        return (vm, root)
    }

    @Test("A canvas of thousands of cards, while slides are saved and its cards are edited", .timeLimit(.minutes(4)))
    func canvas() async throws {
        let suite = "freeze-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let library = try await Library.make(1_500)
        defer { library.remove() }
        let (vm, root) = Self.viewModel()
        defer { try? FileManager.default.removeItem(at: root) }

        try await KnowledgeMapRows.$overrideDefaults.withValue(KnowledgeMapRows.DefaultsOverride(defaults: defaults)) {
            let articles = (0..<4_000).map {
                StudioArticle(url: "https://example.com/\($0)", title: "Source \($0)", sourceType: .article, id: "freeze-source-\($0)")
            }
            vm.articles = articles
            vm.slides = library.slides
            let map = KnowledgeMapModel(mapID: "freeze-check")
            let refs = library.slides.map(\.ref) + articles.map { KnowledgeMap.ItemRef(kind: .source, id: $0.id).description }
            map.place(refs.enumerated().map { (ref: $1, x: Double($0 % 80) * 400, y: Double($0 / 80) * 300) })
            let meter = Meter()
            defer { meter.stop() }

            await vm.refreshKnowledgeMapContent(for: map)
            #expect(map.nodesByRef.count >= refs.count, "the cards are made")
            try await meter.check("canvas read")

            // Each save changes a slide and asks for a read nobody waits for.
            var reads: [Task<Void, Never>] = []
            for save in 0..<30 {
                let old = library.slides[save]
                vm.slides[save] = try #require(Self.slide(old.id, "Saved \(save)", updated: 2_000 + Double(save)))
                reads.append(Task { await vm.refreshKnowledgeMapContent(for: map) })
                try await Task.sleep(for: .milliseconds(100))
            }
            for read in reads { await read.value }
            try await meter.check("canvas while slides are saved")

            for step in 0..<10 {
                map.place([(ref: refs[step], x: Double(step) * 400, y: -900)])
                try await Task.sleep(for: .milliseconds(20))
            }
            for _ in 0..<10 {
                map.undo()
                try await Task.sleep(for: .milliseconds(20))
            }
            try await meter.check("canvas edits and undo")
        }
    }

    /// The list of all decks, or one deck, as the Space holds it.
    private struct Host: View {
        let destination: SpaceDestination
        let deck: LibraryDeck?
        @State private var search = ""

        var body: some View {
            if let deck {
                LibraryDeckPage(deck: deck, showDecks: {})
            } else {
                SpaceBrowseView(
                    destination: destination, showsPlaceMenu: false, searchText: $search, searchFocusRequest: 0,
                    onSelectPlace: { _ in }, onOpen: { _ in }, onNewPage: {}, onLink: { _ in }, onNewSpace: {}
                )
            }
        }
    }

    private static func tallestScrollView(in view: NSView) -> NSScrollView? {
        var views = [view], found: [NSScrollView] = []
        while let next = views.popLast() {
            views += next.subviews
            if let scroll = next as? NSScrollView { found.append(scroll) }
        }
        return found.max { ($0.documentView?.frame.height ?? 0) < ($1.documentView?.frame.height ?? 0) }
    }

    @Test("Scrolling all the decks, and one deck of two thousand slides", .timeLimit(.minutes(4)), arguments: [false, true])
    func slides(oneDeck: Bool) async throws {
        let library = try await Library.make(2_000)
        defer { library.remove() }
        let (vm, root) = Self.viewModel()
        defer { try? FileManager.default.removeItem(at: root) }
        let day = Date(timeIntervalSince1970: 1_000)
        let whole = LibraryDeck(id: "deck-freeze-whole", name: "Whole", createdAt: day, updatedAt: day, entries: library.slides.map { .init($0.id) })
        let parts = (0..<200).map { part in
            LibraryDeck(
                id: "deck-freeze-\(part)", name: "Deck \(part)", createdAt: day, updatedAt: day,
                entries: library.slides[(part * 10)..<(part * 10 + 10)].map { .init($0.id) }
            )
        }
        vm.slides = library.slides
        vm.libraryDecks = LibraryDecks(decks: Dictionary(uniqueKeysWithValues: ([whole] + parts).map { ($0.id, $0) }))
        let part = oneDeck ? "one deck" : "all decks"
        let meter = Meter()
        defer { meter.stop() }

        let state = vm.activeWindowState
        let window = NSWindow(contentRect: CGRect(x: -20_000, y: -20_000, width: 1_100, height: 760), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer {
            window.orderOut(nil)
            window.contentView = nil
        }
        func open(_ deck: LibraryDeck?) {
            window.contentView = NSHostingView(rootView: Host(destination: .slides, deck: deck).environment(vm).environment(state))
            window.orderFrontRegardless()
        }
        // What the first deck opened costs whatever its size, and what the size adds.
        if oneDeck { try await meter.check("a deck of ten slides, opened", within: .seconds(2)) { open(parts[0]) } }
        try await meter.check("\(part), opened", within: .seconds(2)) { open(oneDeck ? whole : nil) }

        let content = try #require(window.contentView)
        let scroll = try #require(Self.tallestScrollView(in: content))
        let height = scroll.documentView?.frame.height ?? 0
        try #require(height > 3 * scroll.contentView.bounds.height, "there is something to scroll: \(height)")
        for step in Array(0...60) + Array((0..<60).reversed()) {
            scroll.contentView.scroll(to: NSPoint(x: 0, y: (height - scroll.contentView.bounds.height) * CGFloat(step) / 60))
            scroll.reflectScrolledClipView(scroll.contentView)
            window.displayIfNeeded()
            // A slide saved meanwhile, as an assistant does.
            if step % 20 == 10 {
                let old = library.slides[step]
                vm.slides[step] = try #require(Self.slide(old.id, "Saved \(step)", updated: 2_000 + Double(step)))
            }
            try await Task.sleep(for: .milliseconds(30))
        }
        try await meter.check("\(part), scrolled")
    }
}
#endif
