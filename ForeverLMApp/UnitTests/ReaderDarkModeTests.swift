import AppKit
import Foundation
import SwiftUI
import Testing
@testable import ForeverLM

/// The contract the reader's dark page rests on. Readers follow the Mac, so what
/// these tests pin is that the theme every reader is handed really does
/// delegate, and that the one
/// preference left — the reader's opt-out from an invented page — only ever
/// subtracts from Dark Mode.
@Suite("Reader dark mode")
struct ReaderDarkModeTests {

    /// `.system` is what every reader is constructed with. It must delegate on
    /// all four channels — the composed readers key their CSS off the raw value
    /// and the `color-scheme` property, and the live web views off the
    /// appearance, which is what a publisher page's `prefers-color-scheme`
    /// resolves against.
    @Test("The reader theme follows the app on every channel")
    func systemThemeDelegates() {
        #expect(ReaderColorTheme.system.rawValue == "system")
        #expect(ReaderColorTheme.system.cssColorScheme == "light dark")
        #expect(ReaderColorTheme.system.colorSchemeOverride == nil)
        #expect(ReaderColorTheme.system.nsAppearanceOverride == nil)
        // A theme that follows the app needs no canvas of its own: the pane
        // behind the transparent page is already the right colour.
        #expect(ReaderColorTheme.system.opaqueReaderCanvas == nil)
    }

    /// The raw value is not cosmetic: it is the attribute
    /// `EPUBReaderStyles.css` selects on to swap in its dark tokens.
    @Test("The dark theme carries the values each reader reads")
    func darkThemeIsWiredThrough() throws {
        #expect(ReaderColorTheme.dark.rawValue == "dark")
        #expect(ReaderColorTheme.dark.cssColorScheme == "dark")
        #expect(ReaderColorTheme.dark.colorSchemeOverride == .dark)
        #expect(ReaderColorTheme.dark.nsAppearanceOverride?.name == .darkAqua)
        // A composed reader's page is transparent, so a page pinned dark has to
        // bring a canvas of its own; the themes that follow the app must not.
        #expect(ReaderColorTheme.dark.opaqueReaderCanvas != nil)
        #expect(ReaderColorTheme.light.opaqueReaderCanvas == nil)
    }

    /// The setting is gone, so nothing should be syncing its key any more — a
    /// stale entry would keep replicating a value no reader reads.
    @Test("The retired toggle no longer syncs")
    func retiredPreferenceIsNotSynced() {
        #expect(!SyncedPreferenceKeys.isSynced("extremeDarkMode"))
    }

    /// Dark Mode is still what a reader gets without touching anything, and that
    /// rests on the polarity of the stored flag: an unset `Bool` reads false, so
    /// the preference has to name the opt-out rather than the dark page.
    @Test("A reader darkens the page until the opt-out is set")
    func darkPageIsTheDefault() {
        let suite = "ReaderDarkModeTests.defaults"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        #expect(!defaults.bool(forKey: ReaderDarkMode.originalPageColorsKey))
        #expect(ReaderDarkMode.darkensPage(
            in: .dark,
            originalPageColors: defaults.bool(forKey: ReaderDarkMode.originalPageColorsKey)
        ))
    }

    /// The opt-out subtracts and never adds: it turns the dark page off in Dark
    /// Mode, and cannot conjure one in Light Mode.
    @Test("The opt-out only ever removes the invented page")
    func originalPageColorsOnlySubtracts() {
        #expect(!ReaderDarkMode.darkensPage(in: .dark, originalPageColors: true))
        #expect(!ReaderDarkMode.darkensPage(in: .light, originalPageColors: false))
        #expect(!ReaderDarkMode.darkensPage(in: .light, originalPageColors: true))
    }

    /// Undotted, or `AppStorage`'s KVO observation never fires and the paper on
    /// screen keeps its inverted page until the reader is rebuilt.
    @Test("The opt-out key is undotted and follows the account")
    func originalPageColorsKeySyncs() {
        #expect(!ReaderDarkMode.originalPageColorsKey.contains("."))
        #expect(SyncedPreferenceKeys.isSynced(ReaderDarkMode.originalPageColorsKey))
    }
}
