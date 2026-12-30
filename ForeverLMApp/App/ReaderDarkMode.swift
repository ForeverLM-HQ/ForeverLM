#if os(macOS)
import AppKit
import CoreImage
import PDFKit
import QuartzCore
import SwiftUI

/// The reader's dark page.
///
/// ForeverLM shows a paper, a journal page or a Substack post the way its
/// publisher drew it, and in Light Mode that means a light page. In Dark Mode it
/// means a dark one — including for source material that ships no dark design of
/// its own and cannot be asked for one. There is no setting: the reader follows
/// the Mac, the same as the rest of the app.
///
/// Two mechanisms, the faithful one first:
///
/// 1. **The source's own dark design.** Everything whose page ForeverLM composes
///    — archived articles, EPUB chapters, transcripts, plain text — already
///    carries dark tokens and picks them up from `prefers-color-scheme`
///    (`ReaderColorTheme.system`).
/// 2. **Inversion, for PDFs.** A PDF is a finished rendering — there is no
///    stylesheet to swap and no element to exempt — so the page is inverted at
///    the layer, figures and all. Text stays sharp enough to read but is a touch
///    softer than the original; that is the fidelity Dark Mode costs a paper.
///
/// Inversion invents a rendering the source never had, and that is the wrong
/// trade for a page whose colors are the content — a stained slide, a heat map,
/// a plate being read against a printed copy. `originalPageColorsKey` is the
/// opt-out, and it lives in the overflow menu of the reader showing the page
/// rather than in a settings pane, because that is where the page that provoked
/// it is.
///
/// Callers pass the current `ColorScheme` rather than reading a global, so a
/// reader repaints when the environment changes — including under
/// `preferredColorScheme`, which never reaches `NSApp.effectiveAppearance`.
enum ReaderDarkMode {
    // MARK: - The original page

    /// Show source material the way it was published rather than darkened. Off
    /// by default: Dark Mode still means a dark page.
    ///
    /// Deliberately undotted. `AppStorage` cross-view invalidation is KVO on the
    /// key, and `addObserver(forKeyPath: "reader.originalPageColors")` is parsed
    /// as a key path traversal rather than a literal key — a dotted key would
    /// leave the paper that is already open inverted until it was rebuilt, which
    /// is precisely the paper the reader just turned this off for. The other
    /// display toggles that must reach live views (`showReadStatus`,
    /// `uiZoomStep`) are undotted for the same reason. See `SyncedStorageObserver`.
    static let originalPageColorsKey = Prefs.Readers.originalPageColors.name
    /// Whether a reader rendering in `colorScheme` should darken a page that
    /// carries no dark design of its own.
    ///
    /// The preference is passed in rather than read here, so the view that holds
    /// it is the thing SwiftUI invalidates when it changes.
    static func darkensPage(in colorScheme: ColorScheme, originalPageColors: Bool) -> Bool {
        colorScheme == .dark && !originalPageColors
    }

    // MARK: - PDF

    /// Inverts a PDF's pages, and only its pages.
    ///
    /// Two things here are load-bearing. `layerUsesCoreImageFilters` is
    /// mandatory — AppKit silently ignores `layer.filters` on a view that has
    /// not opted into in-process rendering, which reads exactly like the filter
    /// not existing. And the filter is attached to the `PDFView` itself rather
    /// than to its document view so the offscreen buffer Core Animation needs
    /// stays the size of the viewport; hanging it on the document view would
    /// rasterize an entire 300-page paper at once.
    @MainActor
    static func apply(_ enabled: Bool, to pdfView: PDFView) {
        if defaultPDFBackground == nil {
            defaultPDFBackground = pdfView.backgroundColor
        }
        // `updateNSView` runs on every unrelated invalidation, and rebuilding
        // the filter chain each time would churn the layer for nothing.
        let isApplied = pdfView.layer?.filters?.isEmpty == false
        guard isApplied != enabled else { return }

        pdfView.wantsLayer = true
        if enabled {
            pdfView.layerUsesCoreImageFilters = true
            pdfView.layer?.filters = invertFilters()
        } else {
            pdfView.layer?.filters = nil
            pdfView.layerUsesCoreImageFilters = false
        }
        // A drop shadow survives inversion as a bright halo around every page.
        pdfView.pageShadowsEnabled = !enabled
        // The gutter around the page, pre-inversion: a light grey lands on the
        // soft near-black the rest of the app uses, where PDFKit's own grey
        // would come back as a muddy charcoal.
        pdfView.backgroundColor = enabled
            ? NSColor(white: 0.87, alpha: 1)
            : (defaultPDFBackground ?? pdfView.backgroundColor)
    }

    /// PDFKit's own gutter colour, captured from the first view we are handed
    /// and before we touch it, so turning the setting back off restores the
    /// stock appearance rather than a guess at it.
    @MainActor
    private static var defaultPDFBackground: NSColor?

    /// Invert, then rotate the hue a half turn. A straight inversion turns every
    /// figure into a photographic negative — blue plots come back orange; this
    /// pair swaps black for white and leaves hues where the author put them.
    private static func invertFilters() -> [CIFilter] {
        [
            CIFilter(name: "CIColorInvert"),
            CIFilter(name: "CIHueAdjust", parameters: [kCIInputAngleKey: Double.pi]),
        ].compactMap { $0 }
    }
}

/// The one-click way back to a paper's own light page, over the PDF itself.
///
/// The ⋯ menu's Original Page Colors does the same, but inversion turns a
/// figure's coloured panels around too, and a reader squinting at one wants the
/// fix where the figure is (product owner, 2026-11-19: "a quick button there to
/// change a paper pdf to the original light mode again"). Shown only in Dark
/// Mode, where there is something to undo; it flips the same preference, so a
/// press here and the menu item never disagree.
struct ReaderPageColorsButton: View {
    @Environment(\.colorScheme) private var colorScheme
    @PreferenceStorage(Prefs.Readers.originalPageColors) private var originalPageColors

    var body: some View {
        if colorScheme == .dark {
            Button {
                originalPageColors.toggle()
            } label: {
                Image(systemName: originalPageColors ? "moon" : "sun.max")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.secondary)
                    .frame(width: 26, height: 26)
                    .background(.regularMaterial, in: Circle())
                    .overlay(Circle().strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5))
                    .contentShape(Circle())
            }
            .buttonStyle(.hoverWash(in: Circle(), inset: 0))
            .help(originalPageColors ? "Darken this page" : "Show the original light page")
            .accessibilityLabel(originalPageColors ? "Darken Page" : "Original Light Page")
            .accessibilityIdentifier("reader.pageColorsButton")
            .padding(10)
        }
    }
}

extension View {
    /// Puts `ReaderPageColorsButton` in the top trailing corner of a PDF.
    func readerPageColorsButton() -> some View {
        overlay(alignment: .topTrailing) { ReaderPageColorsButton() }
    }
}
#endif
