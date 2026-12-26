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

    @Test("Pictures of the map, where a folder is named for them", arguments: [NSAppearance.Name.aqua, .darkAqua])
    func drawsTheMap(appearance: NSAppearance.Name) async throws {
        guard let folder = ProcessInfo.processInfo.environment["FOREVERLM_PICTURES"], !folder.isEmpty else { return }
        let web = ConceptWeb([
            ConceptSet(id: "t", name: "How cells make voltage", cardIDs: ["t1", "t2", "t3", "t4", "t5"], position: 1),
            ConceptSet(id: "u", name: "How do we know channels are real, and what do they do?", cardIDs: ["u1", "u2"], position: 2, opensFrom: ["t1"]),
            ConceptSet(id: "v", name: "Is there another explanation?", cardIDs: ["v1"], position: 3, opensFrom: ["t1"]),
            ConceptSet(id: "w", name: "How one channel is measured", cardIDs: ["w1", "w2", "w3"], position: 4, opensFrom: ["u1"]),
            ConceptSet(id: "x", name: "Can you write in a new pattern?", cardIDs: ["x1", "x2"], position: 5, opensFrom: ["t3"]),
            ConceptSet(id: "y", name: "Why does the change last?", cardIDs: ["y1"], position: 6, opensFrom: ["t4", "x2"]),
        ])
        let titles = [
            "t1": "Where a cell\u{2019}s resting voltage comes from", "t2": "Voltage and cell division", "t3": "A scrambled face repairs itself",
            "t4": "How a planarian ends up with two heads", "t5": "Reading a tumour\u{2019}s voltage",
            "u1": "One channel opening and closing", "u2": "What a channel lets through", "v1": "Voltage without channels",
            "w1": "The patch pipette", "w2": "The current of a single channel", "w3": "What the steps in the trace mean",
            "x1": "Writing a second head", "x2": "The new pattern stays", "y1": "A memory in the voltage",
        ]
        let map = ConceptCardMap(cards: web.map(of: "t"), openCard: "t2", titles: titles, open: { _ in }, picture: { id in
            Color(hue: Double(abs(id.unicodeScalars.reduce(7) { $0 &* 31 &+ Int($1.value) }) % 100) / 100, saturation: 0.4, brightness: 0.7)
        }, rowMenu: { _ in EmptyView() })
        let size = CGSize(width: 1080, height: 680)
        let window = NSWindow(contentRect: CGRect(origin: .zero, size: size), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: appearance)
        let view = NSHostingView(rootView: map.background(Color(nsColor: .windowBackgroundColor)))
        window.contentView = view
        view.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .milliseconds(600))
        let bitmap = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: bitmap)
        try #require(bitmap.representation(using: .png, properties: [:]))
            .write(to: URL(fileURLWithPath: folder, isDirectory: true).appendingPathComponent("mac-map-\(appearance == .aqua ? "light" : "dark").png"))
        window.close()
    }
}
