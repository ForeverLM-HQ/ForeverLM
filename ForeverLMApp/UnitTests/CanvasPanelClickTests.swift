import AppKit
import SwiftUI
import Testing
import WebKit
@testable import ForeverLM

/// Diagnostic, never to be merged: presses the buttons of the canvas's details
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
        NSApp.sendEvent(down)
        while let left = NSApp.nextEvent(matching: [.leftMouseUp], until: Date(timeIntervalSinceNow: 0.02), inMode: .default, dequeue: true) { NSApp.sendEvent(left) }
        let taken = TitlebarBandHitSurfaceView.registeredSurface(at: point, in: window).map { " TAKEN BY " + String(describing: type(of: $0)) } ?? ""
        return (opened, String(meets.prefix(16)) + taken)
    }

    /// Presses down the four columns the panel's buttons are in, counted from
    /// the pane's right edge, the ones that change the window last.
    private static func pressPanel(_ vm: StudioViewModel, _ state: StudioWindowState, _ window: NSWindow, picture: String) async throws -> String {
        let map = vm.knowledgeMap(in: state), ref = "figure:x/index.html#a"
        func show() async throws {
            map.showsLibrary = false
            map.selection = [ref]
            map.showsDetails = true
            try await Task.sleep(for: .milliseconds(600))
        }
        try await show()
        try await show()
        if let folder = ProcessInfo.processInfo.environment["FOREVERLM_PICTURES"], let content = window.contentView,
           let image = content.bitmapImageRepForCachingDisplay(in: content.bounds) {
            content.cacheDisplay(in: content.bounds, to: image)
            try? image.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: folder).appendingPathComponent(picture + ".png"))
        }
        let right = window.contentView?.bounds.width ?? 0
        var found = ["library \(map.showsLibrary)"]
        for (name, inset) in [("dots", 40.0), ("askMenu", 138), ("askInChat", 250), ("open", 181)] {
            var met: [String] = []
            for y in stride(from: 56.0, through: 200, by: 8) {
                let ask = vm.reviewChatResetRequestID, toast = vm.toastMessage
                let result = press(window, right - inset, y)
                try await Task.sleep(for: .milliseconds(150))
                met.append("\(Int(y)) \(result.meets)")
                if result.menu { found.append("\(name) opened at \(Int(y))") }
                if vm.reviewChatResetRequestID != ask { found.append("\(name) asked at \(Int(y))"); break }
                if vm.toastMessage != toast { found.append("\(name) toast at \(Int(y))"); break }
                if map.selection != [ref] || !map.showsDetails || map.showsLibrary { found.append("\(name) lost at \(Int(y))"); try await show() }
            }
            found.append("[\(name) met " + met.joined(separator: ",") + "]")
        }
        return found.joined(separator: "; ")
    }

    private static func model() -> StudioViewModel {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("panel-\(UUID().uuidString)")
        return StudioViewModel(storageService: StorageService(storeRoot: root), observeCloudKitChanges: false)
    }

    private static func mainWindow(_ tabs: [StudioCenterTab], picture: String) async throws -> String {
        let vm = model(), state = StudioWindowState()
        StudioWindowRegistry.shared.register(state, makeActive: true)
        let view = StudioView()
            .environment(vm).environment(vm.articlesStore).environment(vm.readingProgressStore)
            .environment(ManagedAIAccountModel()).environment(state).environment(state.sidebarStore)
            .environmentObject(AppUpdateController()).environmentObject(CloudKitSyncStatusCenter.shared)
            .textSelection(.enabled)
        let window = NSWindow(contentRect: CGRect(x: 40, y: 40, width: 1400, height: 800), styleMask: [.titled, .closable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.contentView = NSHostingView(rootView: view)
        window.makeKeyAndOrderFront(nil)
        defer { window.close() }
        try await Task.sleep(for: .seconds(2))
        for tab in tabs {
            vm.activateCenterTab(tab, in: state)
            try await Task.sleep(for: .milliseconds(700))
        }
        vm.openKnowledgeMap(in: state)
        try await Task.sleep(for: .seconds(2))
        return try await pressPanel(vm, state, window, picture: picture)
    }

    @Test("The panel in the main window", .timeLimit(.minutes(2)))
    func alone() async throws {
        let result = try await Self.mainWindow([], picture: "main-alone")
        Issue.record(Comment(rawValue: "DIAG main window: " + result))
    }

    @Test("The panel in the main window, with other tabs behind the canvas", .timeLimit(.minutes(2)))
    func overTabs() async throws {
        let result = try await Self.mainWindow([.chat, .browser, .library, .artifacts], picture: "main-tabs")
        Issue.record(Comment(rawValue: "DIAG over tabs: " + result))
    }
}
