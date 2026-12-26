import AppKit
import SwiftUI
import Testing
@testable import ForeverLM

/// The app's own menu rows (`QuietMenuStyle`).
@MainActor
@Suite("The rows of a menu", .serialized)
struct QuietMenuStyleTests {
    private final class Watch: NSObject, NSMenuDelegate {
        var opened = false
        func menuWillOpen(_ menu: NSMenu) { opened = true }
    }

    /// A menu of two rows, the second opening a submenu.
    private static func menu(_ watch: Watch) -> NSMenu {
        let menu = NSMenu()
        menu.addItem(NSMenuItem(title: "Rename…", action: nil, keyEquivalent: ""))
        let parent = NSMenuItem(title: "Export", action: nil, keyEquivalent: "")
        parent.image = NSImage(systemSymbolName: "square.and.arrow.up", accessibilityDescription: nil)
        parent.submenu = NSMenu()
        parent.submenu?.addItem(NSMenuItem(title: "PowerPoint…", action: nil, keyEquivalent: ""))
        parent.submenu?.delegate = watch
        menu.addItem(parent)
        menu.autoenablesItems = false
        return menu
    }

    @Test("A row that opens a submenu is drawn as the others are: same height, same width, with a chevron")
    func submenuRow() throws {
        let menu = Self.menu(Watch())
        QuietMenuStyle.apply(to: menu)
        let rows = menu.items.compactMap { $0.view as? StudioMenuRowView }
        try #require(rows.count == 2)
        #expect(rows[0].frame.size == rows[1].frame.size)
        #expect(!rows[0].opensSubmenu && rows[1].opensSubmenu)
        #expect(menu.items[1].submenu?.items.first?.view is StudioMenuRowView)
    }

    @Test("Diagnostic: a view-backed row opens its submenu, by the keys and under the pointer")
    func submenuOpens() async throws {
        var lines: [String] = []
        for styled in [false, true] {
            for way in ["keys", "pointer"] {
                let watch = Watch()
                let menu = Self.menu(watch)
                if styled { QuietMenuStyle.apply(to: menu) }
                let height = NSScreen.main?.frame.height ?? 0
                let origin = NSPoint(x: 300, y: height - 200)
                func later(_ delay: Double, _ work: @escaping @MainActor () -> Void) {
                    let timer = Timer(timeInterval: delay, repeats: false) { _ in MainActor.assumeIsolated(work) }
                    RunLoop.main.add(timer, forMode: .common)
                    RunLoop.main.add(timer, forMode: .eventTracking)
                }
                func key(_ code: UInt16, _ scalar: Int) {
                    let text = String(UnicodeScalar(UInt32(scalar))!)
                    for type in [NSEvent.EventType.keyDown, .keyUp] {
                        if let event = NSEvent.keyEvent(with: type, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: 0, context: nil, characters: text, charactersIgnoringModifiers: text, isARepeat: false, keyCode: code) {
                            NSApp.postEvent(event, atStart: false)
                        }
                    }
                }
                var highlighted = "none"
                if way == "keys" {
                    later(0.5) { key(125, NSDownArrowFunctionKey) }
                    later(0.8) { key(125, NSDownArrowFunctionKey) }
                    later(1.1) { key(124, NSRightArrowFunctionKey) }
                } else {
                    for step in 0..<6 {
                        later(0.5 + Double(step) * 0.1) {
                            CGEvent(mouseEventSource: nil, mouseType: .mouseMoved, mouseCursorPosition: CGPoint(x: 350 + step * 4, y: 200 + (styled ? 52 : 42)), mouseButton: .left)?.post(tap: .cghidEventTap)
                        }
                    }
                }
                later(1.9) { highlighted = menu.highlightedItem?.title ?? "none" }
                later(2.2) { menu.cancelTrackingWithoutAnimation() }
                menu.popUp(positioning: nil, at: origin, in: nil)
                lines.append("styled \(styled) \(way): opened \(watch.opened), highlighted \(highlighted)")
            }
        }
        Issue.record(Comment(rawValue: "DIAG " + lines.joined(separator: " | ")))
    }

    /// Presses at a point of `window` (from its top left); true when a menu opened.
    private static func press(_ window: NSWindow, _ x: CGFloat, _ y: CGFloat) -> Bool {
        var opened = false
        let token = NotificationCenter.default.addObserver(forName: NSMenu.didBeginTrackingNotification, object: nil, queue: nil) { note in
            guard let menu = note.object as? NSMenu else { return }
            opened = true
            let timer = Timer(timeInterval: 0.2, repeats: false) { _ in MainActor.assumeIsolated { menu.cancelTrackingWithoutAnimation() } }
            RunLoop.main.add(timer, forMode: .eventTracking)
        }
        defer { NotificationCenter.default.removeObserver(token) }
        let height = window.contentView?.bounds.height ?? 0
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            if let event = NSEvent.mouseEvent(with: type, location: NSPoint(x: x, y: height - y), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1) {
                window.sendEvent(event)
            }
        }
        return opened
    }

    private static func window(_ view: some View, _ size: CGSize) -> NSWindow {
        let window = NSWindow(contentRect: CGRect(origin: CGPoint(x: 100, y: 100), size: size), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: view)
        window.makeKeyAndOrderFront(nil)
        return window
    }

    @Test("Diagnostic: where a ⋯ answers a click")
    func ellipsis() async throws {
        func dots(_ framed: Bool) -> some View {
            Image(systemName: "ellipsis").font(.system(size: 12))
                .frame(width: framed ? 24 : nil, height: framed ? 20 : nil).contentShape(Rectangle())
        }
        let views: [(String, AnyView)] = [
            ("plain+highlight", AnyView(Menu { Button("A") {} } label: { Image(systemName: "ellipsis").font(.system(size: 12)) }.menuStyle(.button).buttonStyle(.plain).hoverHighlight().menuIndicator(.hidden).fixedSize())),
            ("hoverWash", AnyView(Menu { Button("A") {} } label: { Image(systemName: "ellipsis").font(.system(size: 12)) }.menuStyle(.button).buttonStyle(.hoverWash).menuIndicator(.hidden).fixedSize())),
            ("framed", AnyView(Menu { Button("A") {} } label: { dots(true) }.menuStyle(.button).buttonStyle(.hoverWash(cornerRadius: 6, inset: 0)).menuIndicator(.hidden).fixedSize())),
        ]
        var lines: [String] = []
        for (name, view) in views {
            let window = Self.window(view.frame(width: 100, height: 100), CGSize(width: 100, height: 100))
            defer { window.close() }
            try await Task.sleep(for: .milliseconds(400))
            var hits: [String] = []
            for dy in stride(from: -8, through: 8, by: 4) {
                if Self.press(window, 50, 50 + CGFloat(dy)) { hits.append("\(dy)") }
                try await Task.sleep(for: .milliseconds(60))
            }
            lines.append("\(name): opens at y \(hits.joined(separator: ","))")
        }
        Issue.record(Comment(rawValue: "DIAG " + lines.joined(separator: " | ")))
    }

    @Test("Diagnostic: the canvas's details panel answers its buttons")
    func panel() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("panel-\(UUID().uuidString)")
        let vm = StudioViewModel(storageService: StorageService(storeRoot: root), observeCloudKitChanges: false)
        let state = StudioWindowState()
        let map = vm.knowledgeMap(in: state)
        let view = KnowledgeMapPane().environment(vm).environment(state)
            .environment(\.studioCenterTabStripVisible, true).environment(\.studioPaneTabIsShown, true)
        let window = Self.window(view, CGSize(width: 1100, height: 700))
        defer { window.close() }
        try await Task.sleep(for: .seconds(2))
        map.showsLibrary = false
        map.selection = ["figure:x/index.html#a"]
        map.showsDetails = true
        try await Task.sleep(for: .seconds(1))
        var lines = ["shows \(map.showsDetails) \(map.selection.count)"]
        for y in stride(from: 76.0, through: 100, by: 6) {
            for x in stride(from: 806.0, through: 1080, by: 12) {
                let before = vm.reviewChatResetRequestID
                let menu = Self.press(window, x, y)
                try await Task.sleep(for: .milliseconds(15))
                if menu { lines.append("menu \(Int(x)),\(Int(y))") }
                if vm.reviewChatResetRequestID != before { lines.append("ask \(Int(x)),\(Int(y))") }
                if map.selection.isEmpty { map.selection = ["figure:x/index.html#a"]; map.showsDetails = true; lines.append("lost") }
            }
        }
        Issue.record(Comment(rawValue: "DIAG " + lines.joined(separator: " ")))
    }
}
