import AppKit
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

    /// Opens `menu`, walks to its second row with the arrow keys and presses →.
    /// Returns once the menu is closed again, by itself after two seconds.
    private static func walkIntoSubmenu(_ menu: NSMenu) {
        func later(_ delay: Double, _ work: @escaping @MainActor () -> Void) {
            let timer = Timer(timeInterval: delay, repeats: false) { _ in MainActor.assumeIsolated(work) }
            RunLoop.main.add(timer, forMode: .common)
            RunLoop.main.add(timer, forMode: .eventTracking)
        }
        func key(_ code: UInt16, _ scalar: Int) {
            guard let character = UnicodeScalar(UInt32(scalar)) else { return }
            let text = String(Character(character))
            for type in [NSEvent.EventType.keyDown, .keyUp] {
                if let event = NSEvent.keyEvent(
                    with: type, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                    windowNumber: 0, context: nil, characters: text, charactersIgnoringModifiers: text,
                    isARepeat: false, keyCode: code
                ) { NSApp.postEvent(event, atStart: false) }
            }
        }
        later(0.5) { key(125, NSDownArrowFunctionKey) }
        later(0.8) { key(125, NSDownArrowFunctionKey) }
        later(1.1) { key(124, NSRightArrowFunctionKey) }
        for close in [2.0, 3.0, 4.0] { later(close) { menu.cancelTrackingWithoutAnimation() } }
        menu.popUp(positioning: nil, at: NSPoint(x: 300, y: 500), in: nil)
    }

    @Test("A row drawn by the app still opens its submenu, as the system's own row does")
    func submenuOpens() {
        let system = Watch(), drawn = Watch()
        Self.walkIntoSubmenu(Self.menu(system))
        let menu = Self.menu(drawn)
        QuietMenuStyle.apply(to: menu)
        Self.walkIntoSubmenu(menu)
        #expect(system.opened, "the keys did not reach the menu here, so this says nothing about the drawn row")
        #expect(drawn.opened)
    }
}
