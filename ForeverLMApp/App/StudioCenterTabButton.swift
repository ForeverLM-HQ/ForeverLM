// The centre tab button and drop delegate, the pane focus observer and the source row drag views.

import SwiftUI
import Combine
import AppKit

/// One tab in a center group's strip, drawn as Codex draws its tabs: every
/// tab one fixed width, icon and title at its leading edge, its × at the
/// trailing one; the active tab a flat grey rounded fill with dark text, the
/// others grey text on nothing (product owner, 2026-11-26: "look at the codex
/// app and how they design Tabs; i want the same design for my tab").
/// Measured off Codex's window: a 234 x 38pt tab, a 10pt corner, a #F2F3F3
/// fill, a regular-weight title, the × always on the active tab.
struct StudioCenterTabButton: View {
    let title: String
    let systemImage: String
    let isActive: Bool
    let action: () -> Void
    let payload: String
    let onDragBegan: () -> Void
    let onDragEnded: () -> Void
    let splitLeftEnabled: Bool
    let splitRightEnabled: Bool
    let onSplitLeft: () -> Void
    let onSplitRight: () -> Void
    let onClose: () -> Void
    var onRename: (() -> Void)? = nil
    /// The tab's width: `width`, or less where the pane's strip would not fit
    /// otherwise (`StudioCenterTabStripFit`).
    var tabWidth: CGFloat = StudioCenterTabButton.width
    /// The tab's height: `height`, or less where the band the strip hangs in
    /// is shorter than that (`StudioCenterTabStripFit.tabHeight`). A fixed
    /// height drew the fill over the pane's first row in a window whose
    /// titlebar is the bare 28pt one rather than the toolbar's ~52pt.
    var tabHeight: CGFloat = StudioCenterTabButton.height

    @State private var hovering = false
    /// The pointer is over the tab's × slot, which its own click surface reports
    /// (`StudioCenterTabDragHandleView.onCloseHoverChange`).
    @State private var closeHovering = false
    @ScaledMetric(relativeTo: .caption) private var tabTextSize: CGFloat = StudioCenterTabButton.textSize

    /// The tab's ×.
    static let closeSize: CGFloat = 16

    /// Every tab is this wide while its pane has the room; a crowded strip
    /// narrows them all alike, so no tab is wider than another.
    static let width: CGFloat = 234
    /// The band is 54pt (58pt windowed), so a 38pt tab leaves it air above
    /// and below.
    static let height: CGFloat = 38
    /// The title's base size, before Dynamic Type scales it.
    static let textSize: CGFloat = 14
    static let horizontalPadding: CGFloat = 14
    static let iconSpacing: CGFloat = 8
    static let cornerRadius: CGFloat = 10

    /// What a tab spends before a single letter of its title: its two edges,
    /// the icon, the gaps around the title and the × slot. No tab is ever
    /// narrower than this, or its own icon and × are squeezed
    /// (`StudioCenterTabStripFit.minimumTabWidth`).
    static let chromeWidth: CGFloat =
        2 * horizontalPadding + textSize + 2 * iconSpacing + closeSize
    /// The least room a title is drawn in. Below it the tab is its icon and ×
    /// alone: a couple of letters and a fade ("N", "Pa") read as a glitch
    /// rather than as a name cut short.
    static let minimumTitleRoom: CGFloat = 28

    /// The × stands at the trailing edge, in one place on every tab (product
    /// owner, 2026-11-21: "It doesn't make sense to me the way sometimes the X
    /// to close the tab is on the left and sometimes it's on the right"). The
    /// active tab always shows it; another tab shows it under the pointer.
    /// Tabs are a fixed width, so the slot it keeps moves neither the title
    /// nor the strip.
    private var showsClose: Bool { isActive || hovering }

    /// What the title may take: the tab less its padding, icon and × slot.
    private var titleRoom: CGFloat {
        max(0, tabWidth - 2 * Self.horizontalPadding - tabTextSize - 2 * Self.iconSpacing - Self.closeSize)
    }

    /// A crowded strip narrows every tab alike, and below `minimumTitleRoom`
    /// the title is dropped rather than cut to a letter or two.
    private var showsTitle: Bool { titleRoom >= Self.minimumTitleRoom }

    private var fullTextWidth: CGFloat {
        let font = NSFont.systemFont(ofSize: tabTextSize, weight: .regular)
        return ceil((title as NSString).size(withAttributes: [.font: font]).width)
    }

    private var tint: Color { isActive ? Color.primary : Color.secondary }

    /// Every tab stands on a fill, as ChatGPT's do (product owner,
    /// 2026-11-27, of ChatGPT's strip beside ours: "Yes, fill them"); a tab
    /// behind is fainter than the one in front, and darkens a little under
    /// the pointer.
    static func fill(isActive: Bool, isHovered: Bool) -> Color {
        if isActive { return Color.primary.opacity(0.05) }
        return Color.primary.opacity(isHovered ? 0.04 : 0.025)
    }

    var body: some View {
        ZStack {
            // This AppKit surface is the actual laid-out tab, rather than a
            // representable nested in a SwiftUI Button overlay. Native views in
            // an offset titlebar overlay are otherwise liable to wind up behind
            // the hosting view in hit testing, where dragging moves the window.
            StudioCenterTabDragHandle(
                title: title,
                isActive: isActive,
                payload: payload,
                onActivate: action,
                onDragBegan: onDragBegan,
                onDragEnded: onDragEnded,
                splitLeftEnabled: splitLeftEnabled,
                splitRightEnabled: splitRightEnabled,
                onSplitLeft: onSplitLeft,
                onSplitRight: onSplitRight,
                onClose: onClose,
                onRename: onRename,
                onCloseHoverChange: { closeHovering = $0 }
            )
            .frame(width: tabWidth, height: tabHeight)

            HStack(spacing: Self.iconSpacing) {
                // Light strokes beside a regular title, as ChatGPT draws its
                // tab icons.
                Image(systemName: systemImage)
                    .font(.system(size: max(10, tabTextSize - 1), weight: .light))
                    .foregroundStyle(tint)
                    .frame(width: tabTextSize)
                if showsTitle {
                    Text(title)
                        .font(.system(size: tabTextSize, weight: .regular))
                        .foregroundStyle(tint)
                        .lineLimit(1)
                        // The title is laid out whole and cut at the room it has,
                        // with a soft fade instead of an ellipsis.
                        .fixedSize(horizontal: true, vertical: false)
                        .frame(width: min(fullTextWidth, titleRoom), alignment: .leading)
                        .clipped()
                        .mask(alignment: .leading) {
                            if fullTextWidth > titleRoom {
                                LinearGradient(
                                    stops: [
                                        .init(color: .black, location: 0.85),
                                        .init(color: .clear, location: 1)
                                    ],
                                    startPoint: .leading,
                                    endPoint: .trailing
                                )
                            } else {
                                Color.black
                            }
                        }
                }
                Spacer(minLength: 0)
                // Only drawn here. The tab's own click surface owns the press,
                // × slot included: a second surface for the × let the band's
                // router pick it as the tightest target, and a click there
                // closed nothing (product owner, 2026-11-15 and 2026-11-21:
                // "clicking the X in these tabs doesn't actually close them").
                Image(systemName: "xmark")
                    .zoomedSystemFont(size: 11, weight: .light)
                    .foregroundStyle(closeHovering ? Color.primary : Color.secondary)
                    .frame(width: Self.closeSize, height: Self.closeSize)
                    .background {
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .fill(Color.primary.opacity(closeHovering ? 0.08 : 0))
                            .padding(-2)
                    }
                    .opacity(showsClose ? 1 : 0)
            }
                .padding(.horizontal, Self.horizontalPadding)
                .frame(width: tabWidth, height: tabHeight, alignment: .leading)
                .background(
                    RoundedRectangle(cornerRadius: Self.cornerRadius, style: .continuous)
                        .fill(Self.fill(isActive: isActive, isHovered: hovering))
                )
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
        .frame(width: tabWidth, height: tabHeight)
        .contentShape(RoundedRectangle(cornerRadius: Self.cornerRadius, style: .continuous))
        .onHover { hovering = $0 }
        .help(isActive ? title : "Show \(title); drag to the side to view side by side")
        .accessibilityAddTraits(isActive ? .isSelected : [])
    }
}

/// Shared drop handling for tab, strip-end, and edge-split targets. Validation
/// keys off the live `draggingTab` rather than inspecting the (async-only)
/// item payload, so source drags from the Sources panel fall straight through
/// to the panes underneath.
struct StudioCenterTabDropDelegate: DropDelegate {
    let target: StudioCenterTabDropTarget
    @Binding var draggingTab: StudioCenterTab?
    @Binding var dropTarget: StudioCenterTabDropTarget?
    /// A tab dragged here from another window's strip, which this window's
    /// `draggingTab` never hears of.
    let arriving: () -> StudioCenterTabWindowDrag.Origin?
    let perform: (StudioCenterTab) -> Void
    let receive: (StudioCenterTabWindowDrag.Origin) -> Void
    /// A thing dragged onto the strip opens in its pane, whose outline shows
    /// while it is over it, as a drop on the pane's page does.
    let itemTargeted: (Bool) -> Void
    let receiveItem: (StudioWindowDestination) -> Void

    private func carriesItem(_ info: DropInfo) -> Bool {
        !takesDrag && info.hasItemsConforming(to: StudioItemDragPayload.types)
    }

    private var takesDrag: Bool { draggingTab != nil || arriving() != nil }

    func validateDrop(info: DropInfo) -> Bool {
        takesDrag || carriesItem(info)
    }

    func dropEntered(info: DropInfo) {
        if carriesItem(info) { itemTargeted(true) }
        guard takesDrag else { return }
        dropTarget = target
    }

    func dropExited(info: DropInfo) {
        if dropTarget == target { dropTarget = nil }
        itemTargeted(false)
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        DropProposal(operation: takesDrag ? .move : carriesItem(info) ? .copy : .cancel)
    }

    func performDrop(info: DropInfo) -> Bool {
        defer {
            draggingTab = nil
            dropTarget = nil
        }
        if let tab = draggingTab {
            perform(tab)
            return true
        }
        if let origin = arriving() {
            receive(origin)
            return true
        }
        itemTargeted(false)
        StudioDragVisibility.shared.endSoon()
        return StudioItemDragPayload.load(from: info.itemProviders(for: StudioItemDragPayload.types), receiveItem)
    }
}


extension View {
    func cursor(_ cursor: NSCursor) -> some View {
        onHover { inside in
            if inside { cursor.push() } else { NSCursor.pop() }
        }
    }
}

/// Reports a left-mouse-down inside this view's frame, without taking the
/// click: the pane a learner clicks in, whatever handles the click there — a
/// web view, a text view, a tab. A local monitor sees the press before AppKit
/// routes it, so no subview can swallow it first.
struct StudioPaneFocusObserver: NSViewRepresentable {
    let paneID: UUID
    let onFocus: () -> Void

    func makeNSView(context: Context) -> ObserverView {
        let view = ObserverView()
        view.onFocus = onFocus
        view.paneID = paneID
        return view
    }

    func updateNSView(_ nsView: ObserverView, context: Context) {
        nsView.onFocus = onFocus
        nsView.paneID = paneID
    }

    final class ObserverView: NSView {
        var onFocus: (() -> Void)?
        var paneID: UUID?
        private var monitor: Any?

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if window == nil {
                removeMonitor()
            } else if monitor == nil {
                monitor = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { [weak self] event in
                    guard let self, let window = self.window else { return event }
                    let isHere = event.window === window && self.bounds.contains(self.convert(event.locationInWindow, from: nil))
                    StudioPressedPane.note(event, isIn: isHere ? self.paneID : nil)
                    guard isHere else { return event }
                    // Never mutate SwiftUI state while a render may be
                    // tracking access.
                    Task { @MainActor [weak self] in self?.onFocus?() }
                    return event
                }
            }
        }

        deinit {
            removeMonitor()
        }

        private func removeMonitor() {
            if let monitor {
                NSEvent.removeMonitor(monitor)
            }
            monitor = nil
        }
    }
}

/// Label for "more actions" menus: three plain vertical dots with no circle
/// or menu chevron, gaining a subtle highlight while the pointer is over the
/// dots themselves. Pair with `.menuIndicator(.hidden)` on the enclosing Menu.
/// The dots are drawn as circles rather than a rotated `ellipsis` symbol:
/// macOS snapshots a Menu's label into a flat image and drops
/// `rotationEffect`, which quietly rendered the dots horizontal again.
///
/// Host this in a `.menuStyle(.button)` + `.buttonStyle(.plain)` Menu, never
/// `.menuStyle(.borderlessButton)` (nor `.buttonStyle(.borderless)`). Those
/// styles size the control from the *text and image* they can extract out of
/// the label and ignore its SwiftUI layout entirely; a label built only from
/// shapes — which is exactly what the circles above make this — extracts to
/// nothing, so the menu collapses to an empty 6x14 box and draws nothing at
/// all. It is invisible *and* takes no space, so a row holding one is only as
/// tall as its text. Measured on macOS 26: `.borderlessButton` 6x14 against
/// `.button` + `.plain` 33.8x33.8, the same size as this label standing bare.
struct RowMoreActionsLabel: View {
    @Environment(\.uiZoomScale) private var uiZoomScale
    /// Draws a persistent fill and border so the dots read as a button before
    /// they are hovered. A row in a list borrows affordance from the row it
    /// sits in; a lone menu on an otherwise empty page header borrows nothing,
    /// and three unadorned 3pt dots at the far edge go unnoticed entirely.
    var bordered = false
    @State private var isHovering = false

    var body: some View {
        VStack(spacing: 2.5 * uiZoomScale) {
            ForEach(0..<3, id: \.self) { _ in
                Circle()
                    .frame(width: 3 * uiZoomScale, height: 3 * uiZoomScale)
            }
        }
        .foregroundStyle(.secondary)
        // The frame is the click target, not just the highlight: keep it
        // comfortably larger than the dots and scale it with zoom so the
        // target doesn't shrink relative to the rest of the UI.
        .frame(width: 26 * uiZoomScale, height: 26 * uiZoomScale)
        .background {
            RoundedRectangle(cornerRadius: 6 * uiZoomScale)
                .fill(Color.primary.opacity(isHovering ? 0.08 : 0))
                .background {
                    if bordered {
                        RoundedRectangle(cornerRadius: 6 * uiZoomScale)
                            .fill(Color(nsColor: .controlBackgroundColor))
                    }
                }
        }
        .overlay {
            if bordered {
                RoundedRectangle(cornerRadius: 6 * uiZoomScale)
                    .strokeBorder(Color.primary.opacity(0.10), lineWidth: 1)
            }
        }
        .contentShape(Rectangle())
        .onHover { isHovering = $0 }
    }
}

/// Makes an entire source row draggable when a drag provider is available.
struct SourceRowDragModifier<Preview: View>: ViewModifier {
    let itemProvider: (() -> NSItemProvider)?
    @ViewBuilder let preview: () -> Preview

    @ViewBuilder
    func body(content: Content) -> some View {
        if let itemProvider {
            // The main windows turn `.textSelection(.enabled)` on, so a press on
            // a row's title started a text selection instead of the drag (a
            // notebook source dragged toward the chat only highlighted its
            // title). A draggable row's words are not prose to select.
            content
                .contentShape(Rectangle())
                .textSelection(.disabled)
                .onDrag(itemProvider, preview: preview)
        } else {
            content
        }
    }
}

struct SourceDragPreview: View {
    let title: String
    let subtitle: String?
    let sourceType: StudioSourceType
    var isCompleted = false
    var isMissing = false

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: 7)
                    .fill(sourceType.tintColor.opacity(0.14))
                Image(systemName: isMissing ? "questionmark" : sourceType.symbolName)
                    .zoomedSystemFont(size: 18, weight: .medium)
                    .foregroundStyle(sourceType.tintColor)
            }
            .frame(width: 38, height: 38)

            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)

                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if isCompleted {
                Image(systemName: "checkmark.circle.fill")
                    .font(.caption)
                    .foregroundStyle(.green)
                    .padding(.top, 2)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(width: 300, alignment: .leading)
        .background {
            RoundedRectangle(cornerRadius: 9)
                .fill(Color(nsColor: .controlBackgroundColor).opacity(0.82))
                .shadow(color: .black.opacity(0.18), radius: 14, x: 0, y: 8)
        }
        .overlay {
            RoundedRectangle(cornerRadius: 9)
                .stroke(Color.primary.opacity(0.10), lineWidth: 1)
        }
        .opacity(0.92)
    }
}
