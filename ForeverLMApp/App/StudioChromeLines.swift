// The window chrome view, chrome line dividers and the pane environment keys.

import SwiftUI
import WebKit
import AppKit

/// Applies the chrome as soon as the view lands in a window, keeps the traffic
/// lights centered in the visual top bar, and stays out of hit testing so the
/// band above the panels keeps dragging the window.
final class StudioWindowChromeView: NSView {
    private var lightObservers: [NSObjectProtocol] = []
    private var measuredTopSafeAreaInset: CGFloat = 0
    private var bandCheckScheduled = false
    private var bandCheckAttempts = 0
    private var didNudgeForBand = false

    override var mouseDownCanMoveWindow: Bool { true }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    /// SwiftUI lays the whole window out against the top safe-area inset it
    /// last measured, and every header that shares the titlebar band is placed
    /// from that same number. The band, though, only ever changes underneath
    /// SwiftUI: handing the window its toolbar grows it from 32pt to 52pt after
    /// the first layout, and fullscreen takes it away again. The re-measure that
    /// should follow usually lands within a frame — but it is not guaranteed,
    /// and when it goes missing the whole top bar is drawn 20pt too high,
    /// underneath the band, with the panels' first rows clipped by the same
    /// amount. That is the empty top bar people see at launch, and why resizing
    /// the window has always fixed it: a resize is the re-measure SwiftUI
    /// skipped. So force it here instead of waiting to be resized.
    func reconcileBand(measuredBy inset: CGFloat) {
        measuredTopSafeAreaInset = inset
        guard let window else { return }
        guard !bandMatchesMeasurement(in: window) else {
            didNudgeForBand = false
            return
        }
        scheduleBandCheck()
    }

    /// The band AppKit actually reserves above the content, against what
    /// SwiftUI last measured. A window mid-transition reports no band at all;
    /// treat that as agreement rather than something to correct.
    private func bandMatchesMeasurement(in window: NSWindow) -> Bool {
        let band = window.frame.height - window.contentLayoutRect.height
        guard band > 0 else { return true }
        return abs(band - measuredTopSafeAreaInset) <= 0.5
    }

    /// Give SwiftUI a second to notice the band on its own before correcting
    /// it: a disagreement is normal for a frame or two after the toolbar lands,
    /// and a window that resizes itself the moment anything is briefly out of
    /// step would be worse than the bug. One correction per disagreement — if
    /// the nudge does not take, nudging again will not help either.
    private func scheduleBandCheck() {
        guard !bandCheckScheduled, !didNudgeForBand else { return }
        bandCheckScheduled = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
            MainActor.assumeIsolated { self?.correctStaleBandIfNeeded() }
        }
    }

    private func correctStaleBandIfNeeded() {
        bandCheckScheduled = false
        guard let window else { return }
        // Fullscreen has no band to match: AppKit keeps the toolbar and paints
        // an opaque titlebar backdrop over the band, so the toolbar has to go
        // for the in-content layout to engage. Re-apply that here, since a
        // window restored straight into fullscreen can enter it before this
        // view is in the window to hear `willEnterFullScreen`.
        guard !window.styleMask.contains(.fullScreen) else {
            window.toolbar?.isVisible = false
            return
        }
        guard !bandMatchesMeasurement(in: window) else {
            bandCheckAttempts = 0
            return
        }
        bandCheckAttempts += 1
        guard bandCheckAttempts >= 4 else {
            scheduleBandCheck()
            return
        }
        didNudgeForBand = true
        // The window's own size is the one input every layout in it is derived
        // from, so changing it and putting it straight back is what makes
        // SwiftUI measure the band again — the same repair the learner has been
        // making by hand, a second after launch and a point wide.
        let frame = window.frame
        window.setFrame(frame.insetBy(dx: 0, dy: -1), display: false)
        window.setFrame(frame, display: true)
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        stopObservingLights()
        guard let window else { return }
        StudioWindowChrome.installTopBar(in: window)
        observeLights(in: window)
        recenterLights(in: window)
        window.toolbar?.isVisible = !window.styleMask.contains(.fullScreen)
        // Installing the toolbar is itself a band change SwiftUI has to notice,
        // and nothing here guarantees another `updateNSView` to ask from.
        scheduleBandCheck()
    }

    deinit {
        for observer in lightObservers {
            NotificationCenter.default.removeObserver(observer)
        }
    }

    private static let lightButtons: [NSWindow.ButtonType] = [
        .closeButton, .miniaturizeButton, .zoomButton,
    ]

    /// AppKit resets the buttons to its own placement whenever the window
    /// lays out its titlebar (resize, tab changes, fullscreen round-trips), so
    /// watch their frames and re-apply. Setting a frame re-fires the
    /// notification, but the already-at-target guard keeps that from looping.
    /// Fullscreen exit can rebuild the buttons entirely, which would strand the
    /// old observers — reinstall everything when it happens.
    private func observeLights(in window: NSWindow) {
        for type in Self.lightButtons {
            guard let button = window.standardWindowButton(type) else { continue }
            button.postsFrameChangedNotifications = true
            lightObservers.append(NotificationCenter.default.addObserver(
                forName: NSView.frameDidChangeNotification, object: button, queue: .main
            ) { [weak self, weak window] _ in
                guard let self, let window else { return }
                MainActor.assumeIsolated { self.recenterLights(in: window) }
            })
        }
        lightObservers.append(NotificationCenter.default.addObserver(
            forName: NSWindow.didExitFullScreenNotification, object: window, queue: .main
        ) { [weak self, weak window] _ in
            guard let self, let window else { return }
            MainActor.assumeIsolated {
                self.stopObservingLights()
                self.observeLights(in: window)
                self.recenterLights(in: window)
            }
        })
        // AppKit also re-places the lights on these without a frame change we
        // can see in time, so re-apply now and once more after its layout pass.
        for name in [NSWindow.didResizeNotification, NSWindow.didEndLiveResizeNotification,
                     NSWindow.didBecomeKeyNotification, NSWindow.didResignKeyNotification,
                     NSWindow.didChangeScreenNotification] {
            lightObservers.append(NotificationCenter.default.addObserver(
                forName: name, object: window, queue: .main
            ) { [weak self, weak window] _ in
                guard let self, let window else { return }
                MainActor.assumeIsolated {
                    self.recenterLights(in: window)
                    DispatchQueue.main.async { [weak self, weak window] in
                        MainActor.assumeIsolated {
                            guard let self, let window else { return }
                            self.recenterLights(in: window)
                        }
                    }
                }
            })
        }
        // AppKit re-places the zoom light on its own schedule too (the screenshot
        // that showed green 3pt above red and yellow was a window that had
        // already been through every notification above). After each window
        // update the check is three frame reads; the already-at-target guard
        // keeps it from moving anything once the row is level.
        lightObservers.append(NotificationCenter.default.addObserver(
            forName: NSWindow.didUpdateNotification, object: window, queue: .main
        ) { [weak self, weak window] _ in
            guard let self, let window else { return }
            MainActor.assumeIsolated { self.recenterLights(in: window) }
        })
        // In fullscreen AppKit keeps the (empty) unified toolbar on screen and
        // paints an opaque titlebar backdrop over the band, hiding every header
        // the panels hang up into it — while the top safe-area inset stays at
        // its 52pt windowed value, so the in-content fallback layout never
        // engages either: the whole top bar reads as lost. Hiding the toolbar
        // for the duration of fullscreen collapses the inset to zero, which
        // flips all band-dependent chrome to its in-content layout.
        lightObservers.append(NotificationCenter.default.addObserver(
            forName: NSWindow.willEnterFullScreenNotification, object: window, queue: .main
        ) { [weak window] _ in
            MainActor.assumeIsolated { window?.toolbar?.isVisible = false }
        })
        lightObservers.append(NotificationCenter.default.addObserver(
            forName: NSWindow.willExitFullScreenNotification, object: window, queue: .main
        ) { [weak window] _ in
            MainActor.assumeIsolated { window?.toolbar?.isVisible = true }
        })
    }

    private func stopObservingLights() {
        for observer in lightObservers {
            NotificationCenter.default.removeObserver(observer)
        }
        lightObservers = []
    }

    /// A no-op while `extraBandHeight` is zero: the target matches AppKit's
    /// own centering, and the guard skips the move.
    private func recenterLights(in window: NSWindow) {
        // In fullscreen the buttons live in the auto-revealed menu bar strip;
        // leave them to AppKit (there is no visual band to center in anyway).
        guard !window.styleMask.contains(.fullScreen) else { return }
        let buttons = Self.lightButtons.compactMap { window.standardWindowButton($0) }
        guard let first = buttons.first,
              let titlebar = first.superview,
              titlebar.frame.height >= 20 else { return }
        let visualBand = titlebar.frame.height + StudioTopBar.extraBandHeight
        // One row for all three: AppKit re-places the lights one at a time, and
        // a button it moved last (the zoom light on a resize or a key change)
        // must not be left higher than its neighbours.
        // Non-flipped titlebar view: y is measured from its bottom edge.
        let targetY = (titlebar.frame.height - visualBand / 2 - first.frame.height / 2).rounded()
        for button in buttons where button.superview === titlebar {
            if abs(button.frame.origin.y - targetY) > 0.5 {
                button.setFrameOrigin(NSPoint(x: button.frame.origin.x, y: targetY))
            }
        }
    }
}

extension View {
    /// - Parameter containsRow: Pass `true` for a full header row, which is
    ///   then kept inside its pane's strip of the band
    ///   (`studioChromeLineRowContainment`). Leave it off for a single control
    ///   that its caller positions itself, such as a close target: filling the
    ///   width would move the control to the center of the row.
    func studioPanelHeaderChrome(
        horizontalPadding: CGFloat = StudioPanelChrome.headerHorizontalPadding,
        height: CGFloat = StudioPanelChrome.headerHeight,
        extraLeadingPadding: CGFloat = 0,
        containsRow: Bool = false
    ) -> some View {
        // The row's own gutter goes inside the containment so an edge control's
        // hover wash has the gutter to draw into rather than the clip edge.
        self
            .padding(.horizontal, horizontalPadding)
            .modifier(StudioChromeLineRowContainmentIfNeeded(isEnabled: containsRow))
            .padding(.leading, extraLeadingPadding)
            .frame(height: height, alignment: .center)
    }
}

private struct StudioChromeLineRowContainmentIfNeeded: ViewModifier {
    let isEnabled: Bool

    func body(content: Content) -> some View {
        if isEnabled {
            content.studioChromeLineRowContainment()
        } else {
            content
        }
    }
}

extension View {

    /// Puts one header row on the window's chrome line — the line the traffic
    /// lights and the navigation rail's sidebar toggle share — and keeps the
    /// pane's content clear of it.
    ///
    /// Docked in a window the row hangs in the titlebar band and the in-flow
    /// copy collapses, handing the row's height back to content. Full screen
    /// has no band, so the row takes the shared in-flow header height. This is
    /// the part a pane must not derive by hand: a row placed with `.padding(.top,` some number `)` sits below the
    /// band instead of in it, and lands a few points off the toggle even in
    /// full screen.
    ///
    /// overlay + offset, never `.ignoresSafeArea`: on macOS 26 a
    /// safe-area-ignoring subtree stops painting its SwiftUI-drawn content in
    /// the band (the reader title went invisible; same failure as the source
    /// tab bar, see StudioSidebar).
    ///
    /// The row's own horizontal padding and any `WindowDragBlocker` stay with
    /// the caller — only the pane knows where its controls actually sit, and
    /// backing a full-width row would leave AppKit no draggable titlebar at
    /// all. Clearance for chrome the pane does not lay out is *not* the
    /// caller's job: this modifier insets the row past the traffic
    /// lights/sidebar toggle on the leading side and past whatever
    /// `StudioChromeLineReservation` says overlays the pane's top-right corner
    /// on the trailing side. Panes kept re-deriving both by hand and kept
    /// forgetting one (the Notebooks gallery ran its New notebook button
    /// underneath the Sources restore toggle).
    /// In the band the row always stands on the band's chrome, across the
    /// whole pane — the leading traffic-light/toggle inset and the trailing
    /// reservation included — so a pane's background and its scrolled content
    /// never show there (`StudioBandRow`). A pane that painted a backing itself
    /// could only cover its own controls, and its content still showed through
    /// the reserved corners (the planner's grey day cards slid under the pin
    /// and close buttons). `opaque` backs the in-flow row of a window with no
    /// band (fullscreen) the same way, in the pane's color. Backing is a color
    /// only: dragging the titlebar still works, since `WindowDragBlocker` is
    /// what takes that away.
    ///
    /// `yieldsToTab` is for a row that holds nothing the tab strip does not
    /// say: under a visible strip it is not drawn.
    func studioChromeLineHeader<Header: View>(
        opaque: Bool = false,
        yieldsToTab: Bool = false,
        @ViewBuilder _ header: () -> Header
    ) -> some View {
        modifier(StudioChromeLineHeader(isOpaque: opaque, yieldsToTab: yieldsToTab, header: header()))
    }

    /// A pane whose chrome line holds only its name: the name, where no tab
    /// names the pane. Under a strip whose tab already says it the row is
    /// not drawn at all, and the pane's content starts at its top.
    func studioPaneNameHeader(_ name: String) -> some View {
        modifier(StudioChromeLineHeader(
            isOpaque: false,
            yieldsToTab: true,
            header: StudioPaneNameRow(name: name)
        ))
    }

    /// Keeps a close affordance on center surfaces when the shared tab strip is
    /// hidden. With the strip visible, it owns the close button for every pane.
    /// Both affordances close the whole pane, preserving the adjacent pane's
    /// active surface while parking this pane's tabs beside it — and when this
    /// is the only pane, they reveal Chat in place rather than disappearing and
    /// leaving the surface no way out.
    func studioCenterTabCloseChrome(for tab: StudioCenterTab) -> some View {
        modifier(StudioCenterTabCloseChrome(tab: tab, close: nil))
    }
}

/// The hairline between two columns of the card: the column's full height,
/// and in the titlebar band a short stroke centered on the chrome line, the
/// way Codex divides its sidebar's line from the thread's title. Run up to the
/// window's top edge, as it was while the card filled the band, it would cross
/// the band's chrome and the card's top edge. Drawn with an overlay and an
/// offset, as the chrome line itself is, never `.ignoresSafeArea` (see
/// `studioChromeLineHeader`).
struct StudioColumnHairline: View {
    @Environment(\.studioTitlebarBandHeight) private var titlebarBandHeight
    var color = Color(nsColor: .separatorColor)

    /// Codex's stroke is 20pt of its 44pt band.
    static let bandStrokeHeight: CGFloat = 20

    var body: some View {
        Rectangle()
            .fill(color)
            .frame(width: 1)
            .overlay(alignment: .top) {
                if let band = titlebarBandHeight {
                    Rectangle()
                        .fill(color)
                        .frame(width: 1, height: Self.bandStrokeHeight)
                        .offset(y: (StudioTopBar.hangOffset(band: band) - Self.bandStrokeHeight) / 2)
                }
            }
            .accessibilityHidden(true)
    }
}

/// The short stroke between two columns' chrome lines where both columns are
/// one pane (the Space's sidebar and its list), whose band the pane's own
/// header backs: drawn in the header row, where the pane's backing cannot
/// cover it.
///
/// With no band (full screen) the row is in flow at the card's top and the
/// sidebar's tone runs up beside it (`SpaceSidebarHeader`), so the stroke runs
/// the row's full height and joins the column's divider below it.
struct StudioChromeLineDivider: View {
    @Environment(\.studioTitlebarBandHeight) private var titlebarBandHeight

    var body: some View {
        Rectangle()
            .fill(Color(nsColor: .separatorColor))
            .frame(width: 1)
            .frame(maxHeight: titlebarBandHeight == nil ? .infinity : StudioColumnHairline.bandStrokeHeight)
            .accessibilityHidden(true)
    }
}

/// A pane's name on its chrome line (`studioPaneNameHeader`).
private struct StudioPaneNameRow: View {
    let name: String

    var body: some View {
        HStack(spacing: 6) {
            Text(name)
                .zoomedSystemFont(size: 13, weight: .semibold)
                .lineLimit(1)
                .textSelection(.disabled)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
    }
}

private struct StudioCenterTabCloseChrome: ViewModifier {
    @Environment(StudioViewModel.self) private var vm
    @Environment(StudioWindowState.self) private var windowState
    @Environment(\.studioTitlebarBandHeight) private var titlebarBandHeight
    @Environment(\.studioCenterTabStripVisible) private var centerTabStripVisible
    @Environment(\.studioPanelTrailingOverflow) private var trailingOverflow
    @Environment(\.studioPaneChromePlacement) private var placement

    let tab: StudioCenterTab?
    /// What × does for a pane with no tab; nil closes `tab`'s surface.
    let close: (() -> Void)?

    func body(content: Content) -> some View {
        content
            .overlay {
                // The placement is the group's, resolved once beside the swap
                // control that shares this corner, so the two can never split between
                // the chrome line and the content row.
                if !centerTabStripVisible && drawsCloseControl && placement != .hidden {
                    GeometryReader { proxy in
                        PaneCloseButton(action: closePane)
                            .studioPanelHeaderChrome(
                                height: titlebarBandHeight ?? StudioPanelChrome.headerHeight
                            )
                            .offset(
                                x: -trailingOverflow,
                                y: placement == .chromeLine
                                ? titlebarBandHeight.map { StudioTopBar.hangOffset(band: $0) } ?? 0 : 0
                            )
                            .frame(
                                width: proxy.size.width,
                                height: proxy.size.height,
                                alignment: .topTrailing
                            )
                    }
                }
            }
    }

    private var drawsCloseControl: Bool {
        StudioTopBar.paneDrawsCloseControl()
    }

    /// Closes the whole pane while there is a neighbour to park these tabs in,
    /// and otherwise — this being the only pane — reveals Chat in place. Either
    /// way the surface the learner asked to dismiss goes away.
    private func closePane() {
        withAnimation(.easeInOut(duration: 0.22)) {
            if let close {
                close()
            } else if let tab {
                vm.dismissCenterSurface(tab, in: windowState)
            }
        }
    }
}

/// Height of the visual top bar a panel header may rise into: the hidden
/// titlebar band (the window's top safe-area inset) plus
/// `StudioTopBar.extraBandHeight` of content below it. `nil` when there is no
/// band to rise into (fullscreen, the pop-out reader window, or a pane docked
/// under a visible center tab strip — the strip owns the band then) — headers
/// then use their regular in-content chrome. Hiding the tab bar passes the
/// band back through to the panes.
private struct StudioTitlebarBandHeightKey: EnvironmentKey {
    static let defaultValue: CGFloat? = nil
}

/// Extra leading padding for the active center pane's top row while it sits in
/// the titlebar band, so Reader, Notebooks, Schedule, and their detail views all
/// clear the traffic lights and persistent toggles when the navigation rail and
/// center tab strip are hidden.
private struct StudioCenterPaneHeaderLeadingInsetKey: EnvironmentKey {
    static let defaultValue: CGFloat = 0
}

/// Whether a center pane currently has a visible tab strip above it. The strip
/// owns the pane-level close action while present; hidden strips hand that
/// action back to each pane's compact header.
private struct StudioCenterTabStripVisibleKey: EnvironmentKey {
    static let defaultValue = false
}

/// The tab whose name the strip over this pane shows, nil where no strip is
/// drawn. A pane never repeats that name under it: `SpacePlaceTitle` and
/// `studioPaneNameHeader` give way to it (product owner, 2026-11-07: "There
/// is already text like library in that tab… not sure we also need like
/// library underneath there as a title").
private struct StudioPaneTabKey: EnvironmentKey {
    static let defaultValue: StudioCenterTab? = nil
}

/// True inside a row that hangs in the window's titlebar band. Shared toolbar
/// controls read it to render as a `TitlebarBandButton` rather than a SwiftUI
/// `Button`: in the band a `Button` neither lights up under the pointer nor
/// receives its mouse-down (see `TitlebarBandHitSurfaceView`), while the same
/// control in an in-flow toolbar or an `NSToolbar` works as a plain `Button`.
private struct StudioTitlebarBandControlsKey: EnvironmentKey {
    static let defaultValue = false
}

/// What the chrome overlaying this pane's top-right corner claims on the
/// window's chrome line: the Sources restore control while the Sources panel
/// is collapsed, and the pane close target while the center tab strip is
/// hidden. Published once per center group, read by every header row that sits
/// on that line, so the controls and the rows never overlap.
private struct StudioChromeLineReservationKey: EnvironmentKey {
    static let defaultValue = StudioChromeLineReservation()
}

/// Where the pane's close and swap controls go — resolved once per center group
/// from the pane's *visible* width, and read by every control that shares the
/// line so none of them can reach a different answer.
private struct StudioPaneChromePlacementKey: EnvironmentKey {
    static let defaultValue = StudioPaneClosePlacement.chromeLine
}

/// Accumulated points that enclosing panel layouts clip off this content's
/// trailing edge.
///
/// Columns lay their content out at `minimumContentWidth` but clip at the
/// column's real width, anchored leading, so a column dragged narrower than its
/// minimum hides the right side of its own content. Nested layouts add their
/// overflow to the inherited value. Trailing-anchored chrome (and the adaptive
/// reader toolbar) reads the total so it stays inside the visible edge instead
/// of being clipped away and made unhittable.
private struct StudioPanelTrailingOverflowKey: EnvironmentKey {
    static let defaultValue: CGFloat = 0
}

/// The pane (`StudioCenterTabGroups.Group.id`) a surface is drawn in; nil
/// outside the tab layout, a notebook's slots included.
private struct StudioPaneGroupIDKey: EnvironmentKey {
    static let defaultValue: UUID? = nil
}

private struct StudioSpacePaneKey: EnvironmentKey {
    static let defaultValue: UUID? = nil
}

/// Whether the tab a surface is drawn for is the one its pane shows. False
/// only for a tab kept mounted behind another (`StudioKeptPaneTabs`).
private struct StudioPaneTabIsShownKey: EnvironmentKey {
    static let defaultValue = true
}

/// Whether a pane stands at the window's leading edge. True outside the tab
/// layout, where no pane stands beside another.
private struct StudioPaneIsLeadingKey: EnvironmentKey {
    static let defaultValue = true
}

/// The places a pane keeps mounted, hidden, while another of its tabs shows,
/// so coming back to one is instant. Pages first (product owner, 2026-11-08:
/// "if i go from pages to space and then back to pages; pages has to reload
/// for quite a bit"): rebuilt, it re-read the library, re-asked the published
/// statuses, re-read the page from disk and sent it to a fresh editor. Every
/// place now (product owner, 2026-11-30: "closing tabs by clicking X needs to
/// be INSTANT", then "do the same for the other tabs too"). A place is kept
/// only while it is safe hidden: what must stop when it is not seen stops on
/// `studioPaneTabIsShown` (media, microphones, reviews, reading time, focus,
/// requests meant for the tab on screen), and every AppKit view it hosts
/// hides itself and gives up the key focus (`StudioKeptPaneTabs.apply`). A new
/// surface reads `studioPaneTabIsShown` wherever it starts or registers
/// something on appear.
enum StudioKeptPaneTabs {
    static let places: Set<StudioCenterTab> = Set(StudioCenterTab.allCases)

    /// Hides an AppKit view of a kept tab while its tab is behind another,
    /// and takes the keyboard from it: an invisible web view holding the
    /// first responder would take the typing meant for the tab in front.
    ///
    /// A hidden AppKit view draws nothing, takes no clicks or drops, and is
    /// skipped by the shortcut routers (`ReaderShortcutRouter` and its
    /// siblings ask `isHiddenOrHasHiddenAncestor`). Only a view this hid is
    /// shown again, so a view that hides itself for its own reasons stays so.
    ///
    /// A web view's sound and video are suspended while it is hidden and
    /// resume where they were when it is shown (`suspendsMedia`); a hidden
    /// web view already stops its animation frames. The Browser passes false:
    /// a page playing in a tab behind keeps playing, as in a browser.
    @MainActor
    static func apply(isShown: Bool, to view: NSView, suspendsMedia: Bool = true) {
        if isShown {
            guard hiddenHere.contains(view) else { return }
            hiddenHere.remove(view)
            view.isHidden = false
            if suspendsMedia { setMediaSuspended(false, in: view) }
            return
        }
        // In `hiddenHere` and not hidden yet: its hide is waiting for the
        // next turn (`hideFromViewUpdate`).
        guard !view.isHidden, !hiddenHere.contains(view) else { return }
        hiddenHere.add(view)
        if suspendsMedia { setMediaSuspended(true, in: view) }
        view.hideFromViewUpdate { [weak view] in
            guard let view else { return false }
            return hiddenHere.contains(view)
        }
    }

    @MainActor
    private static func setMediaSuspended(_ suspended: Bool, in view: NSView) {
        if let webView = view as? WKWebView {
            webView.setAllMediaPlaybackSuspended(suspended)
        } else {
            for subview in view.subviews { setMediaSuspended(suspended, in: subview) }
        }
    }

    /// The views `apply` hid, held weakly.
    @MainActor private static let hiddenHere = NSHashTable<NSView>.weakObjects()
}

extension NSView {
    /// Whether this view, or a view inside it, holds its window's keyboard
    /// focus.
    var holdsFirstResponder: Bool {
        guard let responder = window?.firstResponder as? NSView else { return false }
        return responder === self || responder.isDescendant(of: self)
    }

    /// Hides this view from code that runs inside a view update
    /// (`updateNSView`, `layout`, `viewDidMoveToWindow`, …). The one way such
    /// code hides a view that can hold the keyboard; the build check
    /// `check_main_thread_blocking.py` refuses any other.
    ///
    /// AppKit moves the keyboard focus itself when a view holding it is
    /// hidden: `isHidden = true` looks for the next key view at once, and that
    /// search asks every `NSHostingView` in the window for its focusable
    /// views. Asked while SwiftUI is mid-update, SwiftUI's graph is read from
    /// inside its own update, finds a cycle and never returns: the main
    /// thread spun for good (build 368, 2026-12-20: a pane tab switched with
    /// the Browser's page holding the keyboard behind it). A WKWebView giving
    /// up the keyboard also waits on its input method in a nested run loop
    /// (2026-12-13). So a view that holds the keyboard is hidden on the next
    /// turn of the main queue, outside the update, after giving the keyboard
    /// up there; any other view is hidden now, which moves no focus.
    ///
    /// `stillWanted` is asked on that next turn, so a view shown again in
    /// between stays shown.
    func hideFromViewUpdate(stillWanted: @escaping @MainActor () -> Bool = { true }) {
        guard !isHidden else { return }
        guard holdsFirstResponder else {
            isHidden = true // main-thread-check: allow holds no keyboard focus (checked above), so hiding moves none
            return
        }
        DispatchQueue.main.async { [weak self] in
            guard let self, !self.isHidden, stillWanted() else { return }
            if self.holdsFirstResponder { self.window?.makeFirstResponder(nil) }
            self.isHidden = true
        }
    }
}

/// A `.task` id that also changes when its pane tab comes forward or goes
/// behind (`StudioKeptPaneTabs`): work a surface did when it was built runs
/// again when it is shown, as it did when every switch rebuilt it.
struct ShownKeyed<Value: Equatable>: Equatable {
    let isShown: Bool
    let value: Value

    init(_ isShown: Bool, _ value: Value) {
        self.isShown = isShown
        self.value = value
    }
}

extension View {
    /// Runs `reload` each time the pane tab this view is drawn in comes
    /// forward from behind another (`StudioKeptPaneTabs`): what a surface
    /// read when it was built, it reads again when shown, as it did when
    /// every switch rebuilt it. Built hidden, it has already loaded once.
    func studioReloadsWhenShown(_ reload: @escaping @MainActor () async -> Void) -> some View {
        modifier(StudioReloadsWhenShown(reload: reload))
    }
}

private struct StudioReloadsWhenShown: ViewModifier {
    let reload: @MainActor () async -> Void
    @Environment(\.studioPaneTabIsShown) private var isShown

    func body(content: Content) -> some View {
        content.task(id: isShown) {
            // The first run is the build, which loaded already.
            let isBuild = !hasRun
            hasRun = true
            guard isShown, !isBuild else { return }
            await reload()
        }
    }

    @State private var hasRun = false
}

/// Runs `action` each time the pane tab this view is drawn in goes behind
/// another (`StudioKeptPaneTabs`): what a surface did as it closed, it does
/// as it is hidden.
struct StudioRunsWhenHidden: ViewModifier {
    let action: @MainActor () -> Void
    @Environment(\.studioPaneTabIsShown) private var isShown

    func body(content: Content) -> some View {
        content.onChange(of: isShown) { _, isShown in
            if !isShown { action() }
        }
    }
}

/// Keeps the last places of a pane mounted behind the one it shows, hidden as
/// a pane's other tabs are (`StudioKeptPaneTabs`), so going back to one shows
/// it exactly as it was left. `content` is told whether its place is in front.
struct KeptPlaces<Place: Hashable, Content: View>: View {
    let place: Place
    var limit = 3
    @ViewBuilder let content: (Place, Bool) -> Content
    @Environment(\.studioPaneTabIsShown) private var paneTabIsShown
    /// The places kept, the one shown last at the end.
    @State private var kept: [Place] = []

    var body: some View {
        ZStack {
            ForEach(kept.contains(place) ? kept : kept + [place], id: \.self) { each in
                let isShown = each == place
                content(each, isShown)
                    .environment(\.studioPaneTabIsShown, paneTabIsShown && isShown)
                    .modifier(StudioKeptPaneTabVisibility(isShown: isShown))
            }
        }
        .onChange(of: place, initial: true) { _, place in
            kept = Array((kept.filter { $0 != place } + [place]).suffix(limit))
        }
    }
}

extension View {
    /// On what a `ScrollView` scrolls: keeps where it is scrolled to, for a
    /// restart to scroll it there again. `key` names the list in its window.
    /// An empty key keeps nothing. `holds` keeps the place for a few seconds
    /// where rows get their heights late, as a chat's do.
    func remembersScroll(_ key: String, holds: Bool = false) -> some View {
        modifier(RemembersScroll(key: key, holds: holds))
    }
}

private struct RemembersScroll: ViewModifier {
    let key: String
    let holds: Bool
    @Environment(StudioWindowState.self) private var windowState: StudioWindowState?

    func body(content: Content) -> some View {
        let revision = windowState?.resumeRevision ?? 0
        content.background {
            ScrollMemory(key: key, holds: holds, windowState: windowState, revision: revision).accessibilityHidden(true)
        }
    }
}

private struct ScrollMemory: NSViewRepresentable {
    let key: String
    let holds: Bool
    let windowState: StudioWindowState?
    let revision: Int

    func makeNSView(context: Context) -> ScrollMemoryView { ScrollMemoryView() }

    func updateNSView(_ view: ScrollMemoryView, context: Context) {
        view.holds = holds
        view.follow(
            key: key, in: windowState, revision: revision,
            isShown: context.environment.studioPaneTabIsShown
        )
    }

    static func dismantleNSView(_ view: ScrollMemoryView, coordinator: ()) { view.stop() }
}

private final class ScrollMemoryView: NSView {
    var holds = false
    private var key = ""
    private weak var windowState: StudioWindowState?
    private var revision = -1
    private var isShown = true
    private weak var scrollView: NSScrollView?
    private var observers: [NSObjectProtocol] = []
    private var returning: Task<Void, Never>?
    /// The learner scrolled while the place was waited for.
    private var tookOver = false

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func follow(key: String, in windowState: StudioWindowState?, revision: Int, isShown: Bool) {
        self.isShown = isShown
        guard key != self.key || revision != self.revision || windowState !== self.windowState else { return }
        self.key = key
        self.revision = revision
        self.windowState = windowState
        returning?.cancel()
        // The list is around this view only once SwiftUI has built both.
        returning = Task { [weak self] in await self?.begin() }
    }

    func stop() {
        returning?.cancel()
        observers.forEach { NotificationCenter.default.removeObserver($0) }
        observers = []
    }

    private func begin() async {
        for _ in 0..<20 where scrollView == nil {
            scrollView = enclosingScrollView
            if scrollView == nil { try? await Task.sleep(for: .milliseconds(100)) }
            if Task.isCancelled { return }
        }
        guard let scrollView else { return }
        if !key.isEmpty, let top = windowState?.takeResumedMark(key).flatMap(Double.init), top > 0 || holds { await scroll(scrollView, to: top) }
        guard !Task.isCancelled, observers.isEmpty else { return }
        scrollView.contentView.postsBoundsChangedNotifications = true
        observers.append(NotificationCenter.default.addObserver(
            forName: NSView.boundsDidChangeNotification, object: scrollView.contentView, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.note() }
        })
    }

    private func note() {
        guard isShown, !key.isEmpty, let scrollView else { return }
        windowState?.noteViewMark(key, "\(Double(scrollView.contentView.bounds.minY.rounded()))")
    }

    /// Rows arrive as the library is read, so the place is gone to once the
    /// list is long enough for it, and given up when the learner scrolls.
    private func scroll(_ scrollView: NSScrollView, to top: Double) async {
        tookOver = false
        let hand = NotificationCenter.default.addObserver(
            forName: NSScrollView.willStartLiveScrollNotification, object: scrollView, queue: .main
        ) { [weak self] _ in MainActor.assumeIsolated { self?.tookOver = true } }
        // A mouse wheel starts no live scroll.
        let wheel = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
            MainActor.assumeIsolated {
                if let self, let scrollView = self.scrollView, event.window === scrollView.window,
                   scrollView.bounds.contains(scrollView.convert(event.locationInWindow, from: nil)) { self.tookOver = true }
            }
            return event
        }
        defer {
            NotificationCenter.default.removeObserver(hand)
            if let wheel { NSEvent.removeMonitor(wheel) }
        }
        var held = 0
        for _ in 0..<150 {
            guard !Task.isCancelled, !tookOver else { return }
            let clip = scrollView.contentView
            if let document = scrollView.documentView, document.frame.height - clip.bounds.height >= top - 1 {
                if abs(clip.bounds.minY - top) > 0.5 {
                    clip.scroll(to: CGPoint(x: clip.bounds.minX, y: top))
                    scrollView.reflectScrolledClipView(clip)
                }
                windowState?.noteViewMark(key, "\(top)")
                held += 1
                if !holds || held >= 30 { return }
            }
            try? await Task.sleep(for: .milliseconds(100))
        }
    }
}

/// A pane tab kept mounted behind the one in front: not drawn, not hit, not
/// read by VoiceOver, and its controls' keyboard shortcuts off.
struct StudioKeptPaneTabVisibility: ViewModifier {
    let isShown: Bool

    func body(content: Content) -> some View {
        content
            .opacity(isShown ? 1 : 0)
            .allowsHitTesting(isShown)
            .disabled(!isShown)
            .accessibilityHidden(!isShown)
            .zIndex(isShown ? 1 : 0)
    }
}

extension EnvironmentValues {
    var studioTitlebarBandHeight: CGFloat? {
        get { self[StudioTitlebarBandHeightKey.self] }
        set { self[StudioTitlebarBandHeightKey.self] = newValue }
    }

    var studioPanelTrailingOverflow: CGFloat {
        get { self[StudioPanelTrailingOverflowKey.self] }
        set { self[StudioPanelTrailingOverflowKey.self] = newValue }
    }

    /// Which pane a request aimed at one copy of a place reaches
    /// (`ArtifactRevealRequest.groupID`).
    var studioPaneGroupID: UUID? {
        get { self[StudioPaneGroupIDKey.self] }
        set { self[StudioPaneGroupIDKey.self] = newValue }
    }

    /// The pane of the Space a view is drawn in; nil outside the Space, as in
    /// a Pages pane, which draws the same lists.
    var studioSpacePane: UUID? {
        get { self[StudioSpacePaneKey.self] }
        set { self[StudioSpacePaneKey.self] = newValue }
    }

    /// False while this surface's tab is kept mounted behind another tab of
    /// its pane (`StudioKeptPaneTabs`): what it shows is not on screen.
    var studioPaneTabIsShown: Bool {
        get { self[StudioPaneTabIsShownKey.self] }
        set { self[StudioPaneTabIsShownKey.self] = newValue }
    }

    /// Whether this pane stands at the window's leading edge, under the
    /// window's own controls (the traffic lights, ‹ › and the sidebar
    /// toggle): the first pane, or the one in full screen. Only it may hold
    /// a sidebar (`StudioWindowState.allowsSpaceSidebar`).
    var studioPaneIsLeading: Bool {
        get { self[StudioPaneIsLeadingKey.self] }
        set { self[StudioPaneIsLeadingKey.self] = newValue }
    }

    var studioCenterPaneHeaderLeadingInset: CGFloat {
        get { self[StudioCenterPaneHeaderLeadingInsetKey.self] }
        set { self[StudioCenterPaneHeaderLeadingInsetKey.self] = newValue }
    }

    var studioCenterTabStripVisible: Bool {
        get { self[StudioCenterTabStripVisibleKey.self] }
        set { self[StudioCenterTabStripVisibleKey.self] = newValue }
    }

    var studioPaneTab: StudioCenterTab? {
        get { self[StudioPaneTabKey.self] }
        set { self[StudioPaneTabKey.self] = newValue }
    }

    var studioTitlebarBandControls: Bool {
        get { self[StudioTitlebarBandControlsKey.self] }
        set { self[StudioTitlebarBandControlsKey.self] = newValue }
    }

    var studioChromeLineReservation: StudioChromeLineReservation {
        get { self[StudioChromeLineReservationKey.self] }
        set { self[StudioChromeLineReservationKey.self] = newValue }
    }
    var studioPaneChromePlacement: StudioPaneClosePlacement {
        get { self[StudioPaneChromePlacementKey.self] }
        set { self[StudioPaneChromePlacementKey.self] = newValue }
    }
}

/// The × that closes a pane, on the titlebar's chrome line.
struct PaneCloseButton: View {
    let action: () -> Void

    var body: some View {
        // A `Button` on the chrome line hands its mouse-down to the titlebar's
        // window drag; see `TitlebarBandHitSurfaceView`.
        TitlebarBandButton(
            help: "Close pane",
            accessibilityLabel: "Close pane",
            action: action
        ) {
            Image(systemName: "xmark")
                .zoomedSystemFont(size: 11, weight: .medium)
                .foregroundStyle(.secondary)
                .frame(
                    width: StudioPanelChrome.centerTabCloseButtonSize,
                    height: StudioPanelChrome.centerTabCloseButtonSize
                )
        }
    }
}
