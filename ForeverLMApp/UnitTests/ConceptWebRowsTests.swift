import AppKit
import SwiftUI
import Testing
@testable import ForeverLM

/// The rows of cards over an open card (`ConceptWebRows`), laid out in a window that is never
/// shown. With `FOREVERLM_PICTURES` naming a folder (the Check workflow's), the rows are also
/// drawn there as pictures to look at.
@MainActor
@Suite("Rows of cards over an open card")
struct ConceptWebRowsTests {
    /// Eight cards on top, two sets under the first, and one set under each first card from there.
    private static let web: ConceptWeb = {
        func cards(_ prefix: String, _ count: Int) -> [String] { (1...count).map { "\(prefix)\($0)" } }
        return ConceptWeb([
            ConceptSet(id: "a", name: "How mitochondria make ATP", cardIDs: cards("a", 24), position: 1),
            ConceptSet(id: "b", name: "What pushes the protons", cardIDs: cards("b", 5), position: 2, opensFrom: ["a2"]),
            ConceptSet(id: "c", name: "How the ring turns", cardIDs: cards("c", 3), position: 3, opensFrom: ["a2"]),
            ConceptSet(id: "d", name: "Where the voltage comes from", cardIDs: cards("d", 4), position: 4, opensFrom: ["b1"]),
            ConceptSet(id: "e", name: "Measuring the voltage", cardIDs: cards("e", 2), position: 5, opensFrom: ["d1"]),
            ConceptSet(id: "f", name: "Dyes and their limits", cardIDs: cards("f", 2), position: 6, opensFrom: ["e1"]),
        ])
    }()

    private func rows(_ cardID: String, maxHeight: CGFloat) -> some View {
        ConceptWebRows(strips: Self.web.strips(of: cardID), maxHeight: maxHeight, titles: [:], showWeb: {}, open: { _, _ in }) { id, number in
            ZStack {
                Color(hue: Double(abs(id.unicodeScalars.reduce(0) { $0 &* 31 &+ Int($1.value) }) % 100) / 100, saturation: 0.45, brightness: 0.6)
                Text("\(number)").font(.system(size: 11, weight: .medium)).foregroundStyle(.white)
            }
        }
    }

    private func height(_ cardID: String, maxHeight: CGFloat) -> CGFloat {
        NSHostingView(rootView: rows(cardID, maxHeight: maxHeight).frame(width: 900)).fittingSize.height
    }

    @Test("The rows take what they need, and never more than their share")
    func rowsKeepToTheirShare() {
        let one = height("a1", maxHeight: 400)
        let three = height("a2", maxHeight: 400)
        #expect(one > 0)
        #expect(three > 2 * one)
        #expect(three < 400)
        // Five rows do not fit in 240 points: they scroll.
        #expect(height("f1", maxHeight: 240) == 240)
        // However short the window, one row still shows.
        #expect(height("f1", maxHeight: 10) == one)
        // A card in no set has none.
        #expect(height("loose", maxHeight: 400) == 0)
    }

    @Test("Pictures of the rows, where a folder is named for them", arguments: ["a2", "b1", "f1"], [NSAppearance.Name.aqua, .darkAqua])
    func drawsPictures(cardID: String, appearance: NSAppearance.Name) async throws {
        guard let folder = ProcessInfo.processInfo.environment["FOREVERLM_PICTURES"], !folder.isEmpty else { return }
        let size = CGSize(width: 1000, height: 640)
        let window = NSWindow(contentRect: CGRect(origin: .zero, size: size), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: appearance)
        let view = NSHostingView(rootView: VStack(spacing: 0) {
            rows(cardID, maxHeight: size.height * ConceptWebRowMetrics.share)
            Text("The card\u{2019}s page").frame(maxWidth: .infinity, maxHeight: .infinity).background(Color.primary.opacity(0.06))
        }.background(Color(nsColor: .textBackgroundColor)))
        window.contentView = view
        // The rows scroll to the open card once they are laid out.
        view.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .milliseconds(600))
        let bitmap = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: bitmap)
        let name = "mac-rows-\(cardID)-\(appearance == .aqua ? "light" : "dark").png"
        try #require(bitmap.representation(using: .png, properties: [:]))
            .write(to: URL(fileURLWithPath: folder, isDirectory: true).appendingPathComponent(name))
        window.close()
    }
}
