import AppKit
import ApplicationServices
import SwiftUI

/// A macOS privacy grant the learner gives by dropping ForeverLM onto the
/// list in System Settings. Device Control and Data Access (Accessibility on
/// earlier macOS) and Screen & System Audio Recording both take that drop;
/// the one-time system alert does not put the app on the list.
enum MacPrivacyGrant: Equatable {
    case deviceControl
    case screenRecording

    /// What the card names. The running app's name, so a Dev build says so.
    static var appName: String {
        let display = Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String
        let name = Bundle.main.object(forInfoDictionaryKey: "CFBundleName") as? String
        let resolved = (display?.isEmpty == false ? display : nil) ?? (name?.isEmpty == false ? name : nil)
        return resolved ?? "ForeverLM"
    }

    static let dragInstruction = "Drag this into the list above"

    /// The pane's name on this macOS. macOS 27 renamed Accessibility.
    static var deviceControlPaneName: String {
        if #available(macOS 27, *) { return "Device Control and Data Access" }
        return "Accessibility"
    }

    /// The Settings button that brings the card back. Short, so the row
    /// stays the width of its card.
    var allowButtonTitle: String {
        switch self {
        case .deviceControl:
            if #available(macOS 27, *) { return "Allow Device Control…" }
            return "Allow Accessibility…"
        case .screenRecording:
            return "Allow Screen Recording…"
        }
    }

    var isGranted: Bool {
        switch self {
        case .deviceControl: return AXIsProcessTrusted()
        case .screenRecording: return CGPreflightScreenCaptureAccess()
        }
    }

    /// Newest pane address first. macOS 15 and later name the extension;
    /// earlier systems still open the old preference pane.
    var settingsURLs: [URL] {
        switch self {
        case .deviceControl:
            return Self.urls(
                "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_Accessibility",
                "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"
            )
        case .screenRecording:
            return Self.urls(
                "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_ScreenCapture",
                "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture"
            )
        }
    }

    /// Bottom centre of the screen the list is on, clear of the Dock, so the
    /// instruction's "above" is the list.
    static func panelOrigin(panelSize: CGSize, visibleFrame: CGRect) -> CGPoint {
        let margin: CGFloat = 8
        let maxX = visibleFrame.maxX - panelSize.width - margin
        let x = min(max(visibleFrame.minX + margin, visibleFrame.midX - panelSize.width / 2), max(visibleFrame.minX + margin, maxX))
        return CGPoint(x: x, y: visibleFrame.minY + 36)
    }

    /// Opens the pane. The first address this macOS accepts wins.
    @discardableResult
    func openSystemSettings() -> Bool {
        for url in settingsURLs where NSWorkspace.shared.open(url) { return true }
        return false
    }

    private static func urls(_ raw: String...) -> [URL] {
        raw.compactMap(URL.init(string:))
    }
}

/// The drag card. One for the app: it follows whichever grant is being
/// asked, and goes away once macOS says that grant is on.
@MainActor
final class MacPrivacyGrantPanel {
    static let shared = MacPrivacyGrantPanel()

    private var panel: NSPanel?
    private var timer: Timer?
    private var grant: MacPrivacyGrant?

    /// Opens the pane and shows the card, unless the grant is already on.
    func present(_ grant: MacPrivacyGrant) {
        guard !grant.isGranted else { return }
        self.grant = grant
        grant.openSystemSettings()
        show(grant)
        startWatching()
    }

    func dismiss() {
        timer?.invalidate()
        timer = nil
        grant = nil
        panel?.orderOut(nil)
    }

    private func show(_ grant: MacPrivacyGrant) {
        let root = MacPrivacyGrantCard(
            grant: grant,
            onClose: { [weak self] in self?.dismiss() },
            onDragEnded: { [weak self] in self?.checkGranted() }
        )
        let hosting = NSHostingView(rootView: root)
        let fitting = hosting.fittingSize
        let size = NSSize(width: ceil(max(fitting.width, 300)), height: ceil(max(fitting.height, 96)))
        hosting.sizingOptions = []
        hosting.clipsToBounds = false
        hosting.frame = NSRect(origin: .zero, size: size)
        hosting.autoresizingMask = [.width, .height]

        let panel = self.panel ?? makePanel()
        self.panel = panel
        panel.contentView = hosting
        let visible = (NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main)?.visibleFrame
            ?? NSRect(x: 0, y: 0, width: 1280, height: 800)
        let origin = MacPrivacyGrant.panelOrigin(panelSize: size, visibleFrame: visible)
        panel.setFrame(NSRect(origin: origin, size: size), display: true)
        panel.orderFrontRegardless()
    }

    private func makePanel() -> NSPanel {
        let panel = NSPanel(
            contentRect: .zero,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: true
        )
        panel.isFloatingPanel = true
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .floating
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.becomesKeyOnlyIfNeeded = true
        panel.isExcludedFromWindowsMenu = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        panel.identifier = NSUserInterfaceItemIdentifier("privacyGrant.card")
        return panel
    }

    /// The list updates the grant a moment after the drop. A one-second
    /// look, only while the card is up, is the backstop: nothing posts when
    /// the toggle changes.
    private func startWatching() {
        timer?.invalidate()
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.checkGranted() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func checkGranted() {
        guard let grant else { return }
        if grant.isGranted {
            dismiss()
            FocusWatcher.shared.look()
        }
    }
}

// MARK: - The card

private struct MacPrivacyGrantCard: View {
    let grant: MacPrivacyGrant
    let onClose: () -> Void
    let onDragEnded: () -> Void

    var body: some View {
        VStack(spacing: 8) {
            chip
            instruction
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 22)
        .frame(width: 384)
        .fixedSize(horizontal: true, vertical: true)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("privacyGrant.card")
    }

    private var chip: some View {
        HStack(spacing: 8) {
            Image(nsImage: Self.appIcon)
                .resizable()
                .frame(width: 28, height: 28)
                .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                .accessibilityHidden(true)
            Text(MacPrivacyGrant.appName)
                .font(.system(size: 13, weight: .semibold))
                .lineLimit(1)
                .truncationMode(.tail)
                .textSelection(.disabled)
                .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
            Menu {
                Button("Show in Finder") { revealInFinder() }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 13, weight: .semibold))
                    .frame(width: 22, height: 22)
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .frame(width: 28, height: 28)
            .hoverHighlight(cornerRadius: 7, inset: 0)
            .accessibilityLabel("Show \(MacPrivacyGrant.appName) in Finder")
        }
        .padding(.leading, 8)
        .padding(.trailing, 4)
        .padding(.vertical, 6)
        .background(cardBackground)
        .overlay {
            HStack(spacing: 0) {
                PrivacyGrantDragSurface(onDragEnded: onDragEnded)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                Color.clear.frame(width: 44).allowsHitTesting(false)
            }
        }
    }

    private var instruction: some View {
        ZStack {
            Text(MacPrivacyGrant.dragInstruction)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
                .textSelection(.disabled)
                .padding(.horizontal, 28)
            HStack {
                Spacer(minLength: 0)
                Button(action: onClose) {
                    Image(systemName: "xmark")
                        .font(.system(size: 11, weight: .bold))
                        .frame(width: 16, height: 16)
                }
                .buttonStyle(.hoverWash(cornerRadius: 6, inset: -4))
                .accessibilityLabel("Close")
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity)
        .background(cardBackground)
    }

    private var cardBackground: some View {
        RoundedRectangle(cornerRadius: 14, style: .continuous)
            .fill(Color(nsColor: .windowBackgroundColor))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
            )
            .shadow(color: .black.opacity(0.28), radius: 16, y: 8)
    }

    private static var appIcon: NSImage {
        let icon = NSWorkspace.shared.icon(forFile: Bundle.main.bundleURL.path)
        icon.size = NSSize(width: 64, height: 64)
        return icon
    }

    private func revealInFinder() {
        NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL])
    }
}

/// The invisible drag source over the name row. The drop is the app bundle,
/// which is what the privacy list accepts.
private struct PrivacyGrantDragSurface: NSViewRepresentable {
    let onDragEnded: () -> Void

    func makeNSView(context: Context) -> PrivacyGrantDragView {
        let view = PrivacyGrantDragView()
        view.onDragEnded = onDragEnded
        return view
    }

    func updateNSView(_ view: PrivacyGrantDragView, context: Context) {
        view.onDragEnded = onDragEnded
    }
}

private final class PrivacyGrantDragView: NSView, NSDraggingSource {
    var onDragEnded: () -> Void = {}

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .openHand)
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        window?.invalidateCursorRects(for: self)
    }

    override func mouseDown(with event: NSEvent) {
        let url = Bundle.main.bundleURL
        let item = NSPasteboardItem()
        item.setString(url.absoluteString, forType: .fileURL)
        item.setPropertyList([url.path], forType: NSPasteboard.PasteboardType("NSFilenamesPboardType"))
        let dragging = NSDraggingItem(pasteboardWriter: item)
        dragging.setDraggingFrame(bounds, contents: dragImage())
        beginDraggingSession(with: [dragging], event: event, source: self)
    }

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        .copy
    }

    func ignoreModifierKeys(for session: NSDraggingSession) -> Bool { true }

    func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
        let ended = onDragEnded
        Task { @MainActor in ended() }
    }

    /// A small stand-in of the row, so the pointer carries the app rather
    /// than an empty frame.
    private func dragImage() -> NSImage {
        let icon = NSWorkspace.shared.icon(forFile: Bundle.main.bundleURL.path)
        let side: CGFloat = 32
        icon.size = NSSize(width: side, height: side)
        let title = MacPrivacyGrant.appName as NSString
        let font = NSFont.systemFont(ofSize: 13, weight: .semibold)
        let attributes: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: NSColor.labelColor,
        ]
        let titleSize = title.size(withAttributes: attributes)
        let width = max(bounds.width, 16 + side + 8 + titleSize.width + 16)
        let height = max(bounds.height, 44)
        return NSImage(size: NSSize(width: width, height: height), flipped: false) { _ in
            NSColor.windowBackgroundColor.setFill()
            let rect = NSRect(x: 0, y: 0, width: width, height: height)
            NSBezierPath(roundedRect: rect, xRadius: 14, yRadius: 14).fill()
            icon.draw(in: NSRect(x: 8, y: (height - side) / 2, width: side, height: side))
            title.draw(
                at: NSPoint(x: 8 + side + 8, y: (height - titleSize.height) / 2),
                withAttributes: attributes
            )
            return true
        }
    }
}
