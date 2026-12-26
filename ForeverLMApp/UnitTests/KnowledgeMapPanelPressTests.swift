import AppKit
import SwiftUI
import Testing
@testable import ForeverLM

/// Real presses on the Canvas's details panel, with the pane in a window.
@MainActor
@Suite("Presses on the Canvas's details panel", .serialized)
struct KnowledgeMapPanelPressTests {
    /// Presses at a point from the window's top left; true when a menu opened,
    /// which is closed again. The mouse-up waits in the queue before the
    /// mouse-down goes out, for a control that tracks the mouse itself.
    private static func press(_ window: NSWindow, _ x: CGFloat, _ y: CGFloat) -> Bool {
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
        let point = NSPoint(x: x, y: (window.contentView?.bounds.height ?? 0) - y)
        func event(_ type: NSEvent.EventType) -> NSEvent? {
            NSEvent.mouseEvent(
                with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1,
                pressure: type == .leftMouseDown ? 1 : 0
            )
        }
        guard let down = event(.leftMouseDown), let up = event(.leftMouseUp) else { return false }
        NSApp.postEvent(up, atStart: false)
        NSApp.sendEvent(down)
        while let left = NSApp.nextEvent(matching: [.leftMouseUp], until: Date(timeIntervalSinceNow: 0.02), inMode: .default, dequeue: true) { NSApp.sendEvent(left) }
        return opened
    }

    /// The window's text fields, in points from its top left, highest first.
    private static func textFields(in window: NSWindow) -> [CGRect] {
        guard let content = window.contentView else { return [] }
        var views = [content], found: [CGRect] = []
        while let view = views.popLast() {
            views += view.subviews
            guard view is NSTextField, !view.isHiddenOrHasHiddenAncestor else { continue }
            let frame = view.convert(view.bounds, to: nil)
            found.append(CGRect(x: frame.minX, y: content.bounds.height - frame.maxY, width: frame.width, height: frame.height))
        }
        return found.sorted { $0.minY < $1.minY }
    }

    @Test("Its margins keep it open, its note takes the click, its ⋯ opens off the dots, and Ask in Chat asks", .timeLimit(.minutes(1)))
    func presses() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("panel-\(UUID().uuidString)")
        let vm = StudioViewModel(storageService: StorageService(storeRoot: root), observeCloudKitChanges: false)
        let state = StudioWindowState()
        let map = vm.knowledgeMap(in: state)
        let window = NSWindow(contentRect: CGRect(x: 100, y: 100, width: 1100, height: 700), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: KnowledgeMapPane().environment(vm).environment(state))
        window.makeKeyAndOrderFront(nil)
        defer { window.close() }
        try await Task.sleep(for: .seconds(2))
        // A card the library holds: the pane rebuilds its cards from there.
        // Not an Idea, which is offered no note.
        vm.articles = [StudioArticle(url: "https://example.com/a", title: "How do we measure it?", sourceType: .article, id: "panel-press")]
        let ref = KnowledgeMap.ItemRef(kind: .source, id: "panel-press").description
        map.place([(ref: ref, x: 0, y: 0)])
        defer { map.unplace([ref]) }
        await vm.refreshKnowledgeMapContent(for: map)
        // A blank canvas opens the side panel beside it: closed, the details
        // panel hangs from the window's right edge.
        map.showsLibrary = false
        map.selection = [ref]
        map.showsDetails = true
        try await Task.sleep(for: .seconds(1))
        try #require(!map.showsLibrary && map.nodesByRef[ref] != nil)
        let content = try #require(window.contentView)
        if let folder = ProcessInfo.processInfo.environment["FOREVERLM_PICTURES"],
           let image = content.bitmapImageRepForCachingDisplay(in: content.bounds) {
            content.cacheDisplay(in: content.bounds, to: image)
            try? image.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: folder).appendingPathComponent("details-panel.png"))
        }
        // The find field is above the panel.
        let fields = Self.textFields(in: window)
        let note = try #require(fields.first { $0.minY > 150 }, "no note among the text fields \(fields)")
        let right = content.bounds.width - 14

        // Down the panel's left margin, from its buttons to its note.
        for y in stride(from: 130, through: note.maxY, by: 12) {
            _ = Self.press(window, right - 284, y)
            try await Task.sleep(for: .milliseconds(120))
            try #require(map.selection == [ref] && map.showsDetails, "a press at \(y) went through to the plane; the note is at \(note)")
        }
        _ = Self.press(window, note.midX, note.midY)
        try await Task.sleep(for: .milliseconds(200))
        #expect(window.firstResponder is NSTextView, "the note is at \(note)")
        #expect(map.selection == [ref])
        // Six points above the dots, inside the square that lights up.
        #expect(Self.press(window, right - 26, 136))
        try await Task.sleep(for: .milliseconds(200))
        let asked = vm.reviewChatResetRequestID
        _ = Self.press(window, right - 236, 140)
        try await Task.sleep(for: .milliseconds(200))
        #expect(vm.reviewChatResetRequestID != asked)
    }
}
