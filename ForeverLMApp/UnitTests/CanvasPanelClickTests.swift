import AppKit
import SwiftUI
import Testing
import WebKit
@testable import ForeverLM

/// Diagnostic, not to be merged: presses the buttons of the canvas's details
/// panel in a real window and says which answer, and what each press meets.
@MainActor
@Suite("Diagnostic: presses on the canvas's details panel", .serialized)
struct CanvasPanelClickTests {
    @Observable final class Count { var n = 0 }

    private struct Web: NSViewRepresentable {
        func makeNSView(context: Context) -> WKWebView { WKWebView() }
        func updateNSView(_ view: WKWebView, context: Context) {}
    }

    private static func window(_ view: some View, _ size: CGSize) -> NSWindow {
        let window = NSWindow(contentRect: CGRect(origin: CGPoint(x: 100, y: 100), size: size), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: view)
        window.makeKeyAndOrderFront(nil)
        return window
    }

    /// Presses at a point from the window's top left. The mouse-up waits in
    /// the queue before the mouse-down goes out, for a control that tracks.
    private static func press(_ window: NSWindow, _ x: CGFloat, _ y: CGFloat) -> (menu: Bool, meets: String) {
        var opened = false
        let token = NotificationCenter.default.addObserver(forName: NSMenu.didBeginTrackingNotification, object: nil, queue: nil) { note in
            opened = true
            guard let menu = note.object as? NSMenu else { return }
            for delay in [0.1, 0.3, 0.6] {
                let timer = Timer(timeInterval: delay, repeats: false) { _ in MainActor.assumeIsolated { menu.cancelTrackingWithoutAnimation() } }
                RunLoop.main.add(timer, forMode: .common)
                RunLoop.main.add(timer, forMode: .eventTracking)
            }
        }
        defer { NotificationCenter.default.removeObserver(token) }
        guard let content = window.contentView else { return (false, "no content") }
        let point = NSPoint(x: x, y: content.bounds.height - y)
        let meets = content.superview.flatMap { frame in content.hitTest(frame.convert(point, from: nil)) }.map { String(describing: type(of: $0)) } ?? "nothing"
        func event(_ type: NSEvent.EventType) -> NSEvent? {
            NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: type == .leftMouseDown ? 1 : 0)
        }
        guard let down = event(.leftMouseDown), let up = event(.leftMouseUp) else { return (false, meets) }
        NSApp.postEvent(up, atStart: false)
        window.sendEvent(down)
        while let left = NSApp.nextEvent(matching: [.leftMouseUp], until: Date(timeIntervalSinceNow: 0.02), inMode: .default, dequeue: true) { window.sendEvent(left) }
        return (opened, String(meets.prefix(60)))
    }

    @Test("Variants", .timeLimit(.minutes(1)))
    func variants() async throws {
        var lines: [String] = []
        for (name, scrolls, web) in [("bare", false, false), ("scroll", true, false), ("web", false, true), ("scroll+web", true, true)] {
            let count = Count()
            let row = Button("Ask in Chat") { count.n += 1 }.buttonStyle(.hoverWash(cornerRadius: 6, inset: -4)).padding(14).frame(width: 290, alignment: .leading)
            let window = Self.window(ZStack(alignment: .topLeading) {
                if web { Web() } else { Color.gray }
                if scrolls { ScrollView { row }.frame(width: 290, height: 60) } else { row }
            }, CGSize(width: 400, height: 300))
            try await Task.sleep(for: .milliseconds(500))
            let result = Self.press(window, 45, 22)
            try await Task.sleep(for: .milliseconds(60))
            lines.append("\(name): pressed \(count.n), meets \(result.meets)")
            window.close()
        }
        Issue.record(Comment(rawValue: "DIAG " + lines.joined(separator: " | ")))
    }

    @Test("The panel itself", .timeLimit(.minutes(1)))
    func panel() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("panel-\(UUID().uuidString)")
        let vm = StudioViewModel(storageService: StorageService(storeRoot: root), observeCloudKitChanges: false)
        let state = StudioWindowState()
        let map = vm.knowledgeMap(in: state)
        let window = Self.window(KnowledgeMapPane().environment(vm).environment(state), CGSize(width: 1100, height: 700))
        defer { window.close() }
        try await Task.sleep(for: .seconds(2))
        map.showsLibrary = false
        let ref = "figure:x/index.html#a"
        map.selection = [ref]
        map.showsDetails = true
        try await Task.sleep(for: .seconds(1))
        var lines: [String] = [], meets: [String: Int] = [:]
        for y in stride(from: 70.0, through: 150, by: 8) {
            for x in stride(from: 806.0, through: 1080, by: 14) {
                let before = vm.reviewChatResetRequestID
                let result = Self.press(window, x, y)
                try await Task.sleep(for: .milliseconds(10))
                meets[result.meets, default: 0] += 1
                if result.menu { lines.append("menu \(Int(x)),\(Int(y))") }
                if vm.reviewChatResetRequestID != before { lines.append("ask \(Int(x)),\(Int(y))") }
                if map.selection != [ref] || !map.showsDetails {
                    lines.append("lost \(Int(x)),\(Int(y))")
                    map.selection = [ref]; map.showsDetails = true
                    try await Task.sleep(for: .milliseconds(300))
                }
            }
        }
        Issue.record(Comment(rawValue: "DIAG panel: " + lines.joined(separator: " ") + " || meets \(meets)"))
    }
}
