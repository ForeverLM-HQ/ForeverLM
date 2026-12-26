import AppKit
import SwiftUI
import Testing
import WebKit
@testable import ForeverLM

/// A story's player over real files in the library folder: the page its pictures are drawn on, the
/// small pictures of its rows, and its own page with the quiz. With `FOREVERLM_PICTURES` naming a
/// folder (the Check workflow's), the player is also drawn there as pictures to look at.
@MainActor
@Suite("The player of a story made of cards", .serialized)
struct ConceptStoryViewTests {
    /// The sample story under an id of its own, removed when `body` is done.
    private func withSample(_ body: (ConceptStorySite) async throws -> Void) async throws {
        let id = "test-story-" + UUID().uuidString.lowercased()
        let root = URL(fileURLWithPath: StorageService.libraryRootPath, isDirectory: true)
        let directory = LocalSiteSchemeHandler.siteDirectory(artifactID: id, contentRoot: root)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory.deletingLastPathComponent()) }
        for file in ConceptStorySample.files {
            try Data(file.text.utf8).write(to: directory.appendingPathComponent(file.path))
        }
        let address = try #require(URL(string: "foreverlm-site://\(id)/"))
        try await body(try #require(await ConceptStorySite.read(cardID: id, address: address, directory: directory, revision: "1")))
    }

    @Test("The sample story has no fault")
    func sampleIsSound() {
        let files = Dictionary(uniqueKeysWithValues: ConceptStorySample.files.map { ($0.path, $0.text) })
        #expect(ConceptStorySample.story.problems(files: Set(files.keys), scripts: ["drawings.js": files["drawings.js"] ?? ""]) == [])
    }

    @Test("The rows' small pictures are drawn, drawings and figures alike")
    func smallPictures() async throws {
        try await withSample { site in
            let pictures = ConceptStoryPictures(site: site, ground: "#05143b")
            defer { pictures.close() }
            async let wheel = pictures.picture("chapter-1")
            async let figure = pictures.picture("fig-1")
            let (drawn, photographed) = (try #require(await wheel), try #require(await figure))
            #expect(drawn.width >= 150 && drawn.height >= 100)
            // The figure is on white, the drawing on the story's ground.
            #expect(Self.brightness(photographed) > Self.brightness(drawn) + 0.2)
            #expect(pictures.held("fig-1") != nil)
        }
    }

    @Test("A story's own page holds every card's words, and draws its picture over them")
    func ownPage() async throws {
        try await withSample { site in
            let configuration = WKWebViewConfiguration()
            configuration.websiteDataStore = .nonPersistent()
            LocalSiteSchemeHandler.install(on: configuration)
            let page = WKWebView(frame: CGRect(x: 0, y: 0, width: 800, height: 600), configuration: configuration)
            let directory = LocalSiteSchemeHandler.siteDirectory(
                artifactID: site.cardID, contentRoot: URL(fileURLWithPath: StorageService.libraryRootPath, isDirectory: true))
            try Data(ConceptStoryStage.page(site.map.story).utf8).write(to: directory.appendingPathComponent("index.html"))
            page.load(URLRequest(url: site.address))
            var cards = 0
            for _ in 0..<50 where cards == 0 {
                try await Task.sleep(for: .milliseconds(100))
                cards = (try? await page.evaluateJavaScript("document.querySelectorAll('figure > svg, figure > img').length") as? Int) ?? 0
            }
            // The pictures of the first cards at least; the others are drawn when scrolled to.
            #expect(cards > 3)
            #expect(try await page.evaluateJavaScript("document.querySelectorAll('figure').length") as? Int == site.map.order.count)
        }
    }

    private static func brightness(_ image: CGImage) -> Double {
        var pixel: [UInt8] = [0, 0, 0, 0]
        let context = CGContext(data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        context?.interpolationQuality = .medium
        context?.draw(image, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        return Double(Int(pixel[0]) + Int(pixel[1]) + Int(pixel[2])) / 765
    }

    @Test("Pictures of the player, where a folder is named for them", arguments: ["chapter-1", "voltage", "fig-1", "quench", "map"])
    func drawsPictures(cardID: String) async throws {
        guard let folder = ProcessInfo.processInfo.environment["FOREVERLM_PICTURES"], !folder.isEmpty else { return }
        try await withSample { site in
            let size = CGSize(width: 1100, height: 720)
            let window = NSWindow(contentRect: CGRect(origin: .zero, size: size), styleMask: [.borderless], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.contentView = NSHostingView(rootView: ConceptStoryView(
                site: site, asked: cardID == "map" ? "voltage" : cardID, startsAtMap: cardID == "map", openLink: { _ in }))
            window.orderBack(nil)
            try await Task.sleep(for: .seconds(4))
            let view = try #require(window.contentView)
            let bitmap = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
            view.cacheDisplay(in: view.bounds, to: bitmap)
            // A web view draws in a process of its own, which the cache above does not hold.
            func page(in view: NSView) -> WKWebView? { view as? WKWebView ?? view.subviews.lazy.compactMap(page).first }
            let image = NSImage(size: size)
            image.addRepresentation(bitmap)
            if cardID != "map", let stage = page(in: view), let drawn = try? await stage.takeSnapshot(configuration: nil) {
                let frame = stage.convert(stage.bounds, to: view)
                image.lockFocus()
                drawn.draw(in: view.isFlipped ? CGRect(x: frame.minX, y: size.height - frame.maxY, width: frame.width, height: frame.height) : frame)
                image.unlockFocus()
            }
            let data = try #require(image.tiffRepresentation.flatMap(NSBitmapImageRep.init(data:))?.representation(using: .png, properties: [:]))
            try data.write(to: URL(fileURLWithPath: folder, isDirectory: true).appendingPathComponent("mac-story-\(cardID).png"))
            window.close()
        }
    }
}
