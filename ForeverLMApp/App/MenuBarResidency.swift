// ForeverLM in the menu bar: closing its windows, or ⌘Q, leaves it running
// there, so the MCP relay keeps serving assistants in other apps while
// nothing of ForeverLM is on screen.
import AppKit
import SwiftUI

/// Keeps ForeverLM running, with no Dock icon, once its last window is gone,
/// while "Keep ForeverLM in the menu bar" is on (`Prefs.MCP.keepInMenuBar`, this
/// Mac only). The MCP server and its relay live in this process, so a quit
/// would take the library away from every assistant until the next launch.
///
/// - The last ordinary window closing turns the app into an accessory: the
///   Dock icon goes, the menu bar icon stays.
/// - ⌘Q (the app menu's Quit, `QuitToMenuBarMenuItem`) hides the windows and
///   does the same, keeping them as they were for Open ForeverLM.
/// - Every other quit is real: the menu bar's Quit ForeverLM, ⌥⌘Q, a logout or
///   restart, an update relaunch and the app's own `NSApp.terminate` calls all
///   go straight to `terminate`, which this never intercepts.
/// - Any ordinary window coming forward (Open ForeverLM, a link, an MCP
///   `open_in_app`) brings the Dock icon back.
@MainActor
final class MenuBarResidency {
    static let shared = MenuBarResidency()

    static var isOn: Bool { Preferences.value(Prefs.MCP.keepInMenuBar) }

    /// Opens a new Studio window. Handed over by a SwiftUI menu that has
    /// `openWindow` (`adopt(_:)`), since AppKit cannot open a WindowGroup's window.
    private var openWindow: OpenWindowAction?
    private var observers: [NSObjectProtocol] = []
    private var pendingWindowCheck: Task<Void, Never>?

    private init() {}

    func adopt(_ action: OpenWindowAction) {
        openWindow = action
    }

    func start() {
        guard observers.isEmpty else { return }
        let center = NotificationCenter.default
        observers.append(center.addObserver(
            forName: NSWindow.willCloseNotification, object: nil, queue: .main
        ) { [weak self] note in
            let closing = note.object as? NSWindow
            MainActor.assumeIsolated { self?.windowWillClose(closing) }
        })
        observers.append(center.addObserver(
            forName: NSWindow.didBecomeKeyNotification, object: nil, queue: .main
        ) { [weak self] note in
            let window = note.object as? NSWindow
            MainActor.assumeIsolated { self?.windowCameForward(window) }
        })
        // Launched again from the Finder, Spotlight or the Dock while running
        // in the menu bar: there is no Dock icon to click, so activation is the ask.
        observers.append(center.addObserver(
            forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.appBecameActive() }
        })
    }

    // MARK: - Asks

    /// The app menu's Quit (⌘Q).
    func quitRequested() {
        guard Self.isOn else {
            NSApp.terminate(nil)
            return
        }
        NSApp.hide(nil)
        NSApp.setActivationPolicy(.accessory)
    }

    /// A real quit, whatever the setting says.
    func quitCompletely() {
        NSApp.terminate(nil)
    }

    /// The menu bar's Open ForeverLM: the windows as they were, or a new one.
    func openForeverLM() {
        NSApp.setActivationPolicy(.regular)
        NSApp.unhide(nil)
        NSApp.activate()
        scheduleWindowCheck(after: .milliseconds(150))
    }

    /// The switch was turned off: a ForeverLM with no Dock icon must get it back.
    func settingTurnedOff() {
        guard NSApp.activationPolicy() != .regular else { return }
        NSApp.setActivationPolicy(.regular)
    }

    // MARK: - Windows

    private func windowWillClose(_ closing: NSWindow?) {
        guard Self.isOn, let closing, Self.isOrdinary(closing) else { return }
        // The closing window is still visible here; count the others.
        guard !hasOrdinaryWindow(excluding: closing) else { return }
        NSApp.setActivationPolicy(.accessory)
    }

    private func windowCameForward(_ window: NSWindow?) {
        guard let window, Self.isOrdinary(window),
              NSApp.activationPolicy() != .regular else { return }
        NSApp.setActivationPolicy(.regular)
        NSApp.activate()
    }

    private func appBecameActive() {
        guard Self.isOn, NSApp.activationPolicy() != .regular else { return }
        // A link being opened may bring its own window; give it a moment.
        scheduleWindowCheck(after: .milliseconds(400))
    }

    private func scheduleWindowCheck(after delay: Duration) {
        pendingWindowCheck?.cancel()
        pendingWindowCheck = Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled, let self else { return }
            self.pendingWindowCheck = nil
            if NSApp.isHidden { NSApp.unhide(nil) }
            if !self.hasOrdinaryWindow(excluding: nil) {
                self.openWindow?(id: "studio")
            }
            NSApp.setActivationPolicy(.regular)
            NSApp.activate()
        }
    }

    private func hasOrdinaryWindow(excluding excluded: NSWindow?) -> Bool {
        NSApp.windows.contains { window in
            window !== excluded
                && Self.isOrdinary(window)
                && (window.isVisible || window.isMiniaturized)
        }
    }

    /// A window the learner works in: titled and able to be main. Not the
    /// quick assistant's panel, a menu, a popover or the menu bar item's own window.
    private static func isOrdinary(_ window: NSWindow) -> Bool {
        !(window is NSPanel)
            && window.styleMask.contains(.titled)
            && window.canBecomeMain
    }
}

// MARK: - The menu bar item

/// What the menu bar icon opens: one quiet line saying whether MCP is on,
/// with a coloured dot, then Open ForeverLM and a real Quit.
struct ForeverLMMenuBarMenu: View {
    @Environment(\.openWindow) private var openWindow
    private var launcher: MCPServerLauncher { MCPServerLauncher.shared }

    var body: some View {
        let _ = MenuBarResidency.shared.adopt(openWindow)
        let status = self.status
        Label {
            Text(status.text)
        } icon: {
            Image(nsImage: Self.dot(status.color))
        }
        Divider()
        Button("Open ForeverLM") { MenuBarResidency.shared.openForeverLM() }
        Button("Quit ForeverLM") { MenuBarResidency.shared.quitCompletely() }
            .keyboardShortcut("q")
    }

    private var status: (text: String, color: NSColor) {
        switch launcher.state {
        case .running: return ("MCP active", .systemGreen)
        case .servedElsewhere: return ("MCP active on your other Mac", .systemGreen)
        case .starting, .settingUp: return ("MCP connecting…", .systemOrange)
        case .failed: return ("MCP not connected", .systemRed)
        case .idle: return ("MCP off", .systemGray)
        }
    }

    /// A small filled circle, not a template, so the menu keeps its colour.
    private static func dot(_ color: NSColor) -> NSImage {
        let image = NSImage(size: NSSize(width: 8, height: 8), flipped: false) { rect in
            color.setFill()
            NSBezierPath(ovalIn: rect).fill()
            return true
        }
        image.isTemplate = false
        return image
    }
}

/// The menu bar icon. The infinity of ForeverLM, drawn as a template so it
/// follows the menu bar's light and dark.
struct ForeverLMMenuBarLabel: View {
    var body: some View {
        Image(systemName: "infinity")
            .accessibilityLabel("ForeverLM")
    }
}

// MARK: - The app menu's Quit

/// Replaces the app menu's Quit. With the menu bar switch on, ⌘Q leaves
/// ForeverLM running there and ⌥⌘Q quits it; with it off, ⌘Q quits.
struct QuitToMenuBarMenuItem: View {
    @Environment(\.openWindow) private var openWindow
    @PreferenceStorage(Prefs.MCP.keepInMenuBar) private var keepsInMenuBar: Bool

    var body: some View {
        let _ = MenuBarResidency.shared.adopt(openWindow)
        Button("Quit ForeverLM") { MenuBarResidency.shared.quitRequested() }
            .keyboardShortcut("q")
        if keepsInMenuBar {
            Button("Quit ForeverLM Completely") { MenuBarResidency.shared.quitCompletely() }
                .keyboardShortcut("q", modifiers: [.command, .option])
        }
    }
}
