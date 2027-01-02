// The AppKit drop targets over a pane and the destinations a drop can name.

import SwiftUI
import Combine
import UniformTypeIdentifiers
import AppKit
import os

/// What a `StudioDropCatcherView` did with each drag it saw: claimed or
/// declined at entry, and what its drop handed on. A drop that "does nothing"
/// is read here first (`log show --predicate 'category == "DropCatcher"'`).
private let dropCatcherLogger = Logger(subsystem: "com.foreverlm", category: "DropCatcher")

/// An always-registered AppKit drop destination for a center area's far edge.
/// Center-tab drags already originate in AppKit, and keeping this endpoint in
/// the same drag system avoids SwiftUI registering a conditional destination
/// one run-loop turn after AppKit has selected candidates for the session.
struct StudioCenterTabEdgeDropTarget: NSViewRepresentable {
    let onTargeted: (Bool) -> Void
    let onDrop: (StudioCenterTabDragPayload.Payload) -> Void
    let onSessionDrop: (ReviewSessionTransfer) -> Void
    let onSourceDrop: (String) -> Void

    func makeNSView(context: Context) -> StudioCenterTabEdgeDropView {
        let view = StudioCenterTabEdgeDropView()
        update(view)
        return view
    }

    func updateNSView(_ nsView: StudioCenterTabEdgeDropView, context: Context) {
        update(nsView)
    }

    private func update(_ view: StudioCenterTabEdgeDropView) {
        view.onTargeted = onTargeted
        view.onDrop = onDrop
        view.onSessionDrop = onSessionDrop
        view.onSourceDrop = onSourceDrop
    }
}

final class StudioCenterTabEdgeDropView: NSView {
    var onTargeted: (Bool) -> Void = { _ in }
    var onDrop: (StudioCenterTabDragPayload.Payload) -> Void = { _ in }
    var onSessionDrop: (ReviewSessionTransfer) -> Void = { _ in }
    var onSourceDrop: (String) -> Void = { _ in }
    private var isTargeted = false

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        registerForDraggedTypes([
            StudioCenterTabDragPayload.pasteboardType,
            NSPasteboard.PasteboardType(UTType.reviewSession.identifier),
            NSPasteboard.PasteboardType(UTType.studioSourceID.identifier),
        ])
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        registerForDraggedTypes([
            StudioCenterTabDragPayload.pasteboardType,
            NSPasteboard.PasteboardType(UTType.reviewSession.identifier),
            NSPasteboard.PasteboardType(UTType.studioSourceID.identifier),
        ])
    }

    /// Dragging destinations are selected from registered view bounds, not
    /// ordinary mouse hit testing. Passing mouse events through preserves the
    /// rightmost pane's scrollbar and controls while the destination remains
    /// available for every drag session.
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard draggedPayload(from: sender.draggingPasteboard) != nil
                || draggedSession(from: sender.draggingPasteboard) != nil
                || draggedSourceID(from: sender.draggingPasteboard) != nil else {
            setTargeted(false)
            return []
        }
        setTargeted(true)
        return draggedPayload(from: sender.draggingPasteboard) == nil ? .copy : .move
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard draggedPayload(from: sender.draggingPasteboard) != nil
                || draggedSession(from: sender.draggingPasteboard) != nil
                || draggedSourceID(from: sender.draggingPasteboard) != nil else {
            setTargeted(false)
            return []
        }
        setTargeted(true)
        return draggedPayload(from: sender.draggingPasteboard) == nil ? .copy : .move
    }

    override func draggingExited(_ sender: NSDraggingInfo?) {
        setTargeted(false)
    }

    override func draggingEnded(_ sender: NSDraggingInfo) {
        setTargeted(false)
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        defer { setTargeted(false) }
        if let session = draggedSession(from: sender.draggingPasteboard) {
            onSessionDrop(session)
            return true
        }
        if let sourceID = draggedSourceID(from: sender.draggingPasteboard) {
            onSourceDrop(sourceID)
            return true
        }
        if let payload = draggedPayload(from: sender.draggingPasteboard) {
            onDrop(payload)
            return true
        }
        return false
    }

    private func setTargeted(_ targeted: Bool) {
        guard targeted != isTargeted else { return }
        isTargeted = targeted
        onTargeted(targeted)
    }

    private func draggedPayload(from pasteboard: NSPasteboard) -> StudioCenterTabDragPayload.Payload? {
        let rawValue = pasteboard.string(forType: StudioCenterTabDragPayload.pasteboardType)
            ?? pasteboard.data(forType: StudioCenterTabDragPayload.pasteboardType)
                .flatMap { String(data: $0, encoding: .utf8) }
        guard let rawValue else { return nil }
        return StudioCenterTabDragPayload.payload(from: rawValue)
    }

    private func draggedSession(from pasteboard: NSPasteboard) -> ReviewSessionTransfer? {
        let type = NSPasteboard.PasteboardType(UTType.reviewSession.identifier)
        guard let data = pasteboard.data(forType: type) else { return nil }
        return try? JSONDecoder().decode(ReviewSessionTransfer.self, from: data)
    }

    private func draggedSourceID(from pasteboard: NSPasteboard) -> String? {
        let type = NSPasteboard.PasteboardType(UTType.studioSourceID.identifier)
        let rawValue = pasteboard.string(forType: type)
            ?? pasteboard.data(forType: type).flatMap { String(data: $0, encoding: .utf8) }
        let sourceID = rawValue?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return sourceID.isEmpty ? nil : sourceID
    }
}

// MARK: - AppKit drop catcher over a SwiftUI panel

/// An AppKit dragging destination laid over a SwiftUI panel, registered for
/// exactly the given types, that hands what it catches to a handler written
/// for `.onDrop(of:perform:)` — the same `[NSItemProvider]` shape, so one
/// `handleDrop` serves both routes.
///
/// Why a panel needs one: AppKit chooses a drag's destination among the AppKit
/// views under the pointer, deepest match first, and only falls back to the
/// SwiftUI destination (a `_PlatformDraggingDestinationView` registered for
/// `public.data` and `public.item`) when none of them takes the drag. A
/// `WKWebView` takes every drag over it whatever the pasteboard carries, and an
/// `NSTextView` takes any with a string or a file promise on it — which every
/// source drag has, since it offers a PDF, text or web-location file to the
/// browsers it can also be dropped in. So a doc or source let go over a chat's
/// transcript (web views) or its composer (a text view) never reached the
/// chat's `.onDrop`; only a drop on the panel's own chrome did. Laid over the
/// whole panel and registered for the exact payload types, this view is the
/// deepest match for those drags and takes them first, while a dragged string
/// still carries none of its types and reaches the text view as before. Its
/// `hitTest` returns nil, so it never sees a click or a scroll.
struct StudioDropCatcher: NSViewRepresentable {
    let types: [UTType]
    /// Leaves a drag alone that started on a view inside this one's own bounds
    /// (a picture dragged out of the chat's transcript): the chat has nothing
    /// to take from itself, and claiming it lit "Drop into this chat" the
    /// moment the drag began, wherever the pointer went after.
    var declinesDragsFromWithin = false
    /// Names this catcher in the log.
    var logName = "catcher"
    let onTargeted: (Bool) -> Void
    let onDrop: ([NSItemProvider]) -> Bool

    func makeNSView(context: Context) -> StudioDropCatcherView {
        let view = StudioDropCatcherView(types: types)
        update(view)
        return view
    }

    func updateNSView(_ nsView: StudioDropCatcherView, context: Context) {
        // Hidden with its pane tab when kept behind another (`StudioKeptPaneTabs`).
        StudioKeptPaneTabs.apply(isShown: context.environment.studioPaneTabIsShown, to: nsView)
        update(nsView)
    }

    private func update(_ view: StudioDropCatcherView) {
        view.declinesDragsFromWithin = declinesDragsFromWithin
        view.logName = logName
        view.onTargeted = onTargeted
        view.onDrop = onDrop
    }
}

final class StudioDropCatcherView: NSView {
    var declinesDragsFromWithin = false
    var logName = "catcher"
    var onTargeted: (Bool) -> Void = { _ in }
    var onDrop: ([NSItemProvider]) -> Bool = { _ in false }

    let types: [UTType]
    private let pasteboardTypes: [NSPasteboard.PasteboardType]
    /// Whether the session in progress is one this view claimed at
    /// `draggingEntered`; a session it declined is never reported as targeted.
    private var ownsCurrentDrag = false

    init(types: [UTType]) {
        self.types = types
        pasteboardTypes = types.map { NSPasteboard.PasteboardType($0.identifier) }
        super.init(frame: .zero)
        registerForDraggedTypes(pasteboardTypes)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("StudioDropCatcherView is built in code")
    }

    /// Dragging destinations are chosen from registered view bounds, not from
    /// mouse hit testing, so this keeps every click and scroll for the panel
    /// underneath while the view stays a destination for every drag session.
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    private func carriesPayload(_ sender: NSDraggingInfo) -> Bool {
        sender.draggingPasteboard.availableType(from: pasteboardTypes) != nil
    }

    /// Whether the drag began on a view whose visible part lies inside this
    /// view's bounds. A source in another process, or one beside this view, is
    /// not within.
    private func startedWithin(_ sender: NSDraggingInfo) -> Bool {
        guard declinesDragsFromWithin,
              let source = sender.draggingSource as? NSView,
              let window, source.window === window else { return false }
        let visible = source.convert(source.visibleRect, to: nil)
        guard !visible.isEmpty else { return false }
        return convert(bounds, to: nil).contains(visible)
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        let carries = carriesPayload(sender)
        let within = carries && startedWithin(sender)
        guard carries, !within else {
            dropCatcherLogger.notice("\(self.logName, privacy: .public) declined a drag: \(carries ? "it started inside" : "no payload type", privacy: .public); window \(self.window?.windowNumber ?? -1)")
            ownsCurrentDrag = false
            return []
        }
        dropCatcherLogger.notice("\(self.logName, privacy: .public) claimed a drag; window \(self.window?.windowNumber ?? -1), mask \(sender.draggingSourceOperationMask.rawValue)")
        ownsCurrentDrag = true
        onTargeted(true)
        return .copy
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        ownsCurrentDrag ? .copy : []
    }

    override func draggingExited(_ sender: NSDraggingInfo?) {
        guard ownsCurrentDrag else { return }
        onTargeted(false)
    }

    override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool {
        dropCatcherLogger.notice("\(self.logName, privacy: .public) prepare: \(self.ownsCurrentDrag ? "owns" : "does not own", privacy: .public) the drag")
        return ownsCurrentDrag
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        guard ownsCurrentDrag else {
            dropCatcherLogger.notice("\(self.logName, privacy: .public) perform: not its drag")
            return false
        }
        let providers = studioDropItemProviders(from: sender.draggingPasteboard, types: types)
        onTargeted(false)
        guard !providers.isEmpty else {
            let offered = sender.draggingPasteboard.pasteboardItems?.first?.types.map(\.rawValue).joined(separator: ",") ?? "none"
            dropCatcherLogger.notice("\(self.logName, privacy: .public) perform: no readable payload; item types \(offered, privacy: .public)")
            return false
        }
        let accepted = onDrop(providers)
        dropCatcherLogger.notice("\(self.logName, privacy: .public) perform: \(providers.count) item(s), handler \(accepted ? "took" : "refused", privacy: .public) them")
        return accepted
    }

    override func draggingEnded(_ sender: NSDraggingInfo) {
        guard ownsCurrentDrag else { return }
        ownsCurrentDrag = false
        onTargeted(false)
    }
}

// MARK: - Dropping a destination on a pane

/// What a destination dragged from the sidebar names: a pane to show, or a
/// Space place that has no pane of its own and shows inside the Space.
enum StudioPaneDropDestination: Equatable {
    case tab(StudioCenterTabDragPayload.Payload)
    case place(StudioRailShortcut)
    /// A row of the notebook's Studio column: the output opens in the pane.
    case output(NotebookOutput)
    /// A thing dragged as itself (`StudioItemDragPayload`): it opens in the
    /// window it was dropped on, from this pane.
    case item(StudioWindowDestination)
}

/// A thing dragged from a list, a sidebar or a deck, which the window it is
/// dropped on opens as itself (product owner, 2026-12-30: "i should be able to
/// drag anything from left to right and it should work"). What has no payload
/// of its own (a deck, a slide, a canvas, a list, a course) rides as a token
/// that stays in this process, like `NotebookOutputDragPayload`; a source, a
/// chat, a page and a notebook are read off the payload they always carry.
@MainActor
enum StudioItemDragPayload {
    static let pasteboardType = NSPasteboard.PasteboardType(UTType.windowItem.identifier)
    /// The payloads that name one thing to open, the most telling first.
    static let contentTypes: [UTType] = [
        .reviewSession, .studioArtifact, .studioNotebook, .studioSourceID, .studioArticle, .studioGroup,
    ]
    static let contentPasteboardTypes = contentTypes.map { NSPasteboard.PasteboardType($0.identifier) }
    static let types: [UTType] = [.windowItem] + contentTypes

    private struct Dragged {
        let token: String
        let destination: StudioWindowDestination
        /// The drag carries something a chat takes as well (a picture's file, a
        /// course's sources): over one, that is what counts.
        let besideContent: Bool
    }
    private static var registered: [Dragged] = []
    private static let kept = 8

    /// Adds `destination` to a drag. `besideContent` when a chat or a canvas
    /// takes what `provider` already carries.
    static func carry(
        _ destination: StudioWindowDestination, on provider: NSItemProvider, besideContent: Bool = false
    ) -> NSItemProvider {
        let data = register(destination, besideContent: besideContent)
        provider.registerDataRepresentation(
            forTypeIdentifier: UTType.windowItem.identifier,
            visibility: .ownProcess
        ) { completion in
            completion(data, nil)
            return nil
        }
        return provider
    }

    /// The same for a drag AppKit runs.
    static func pasteboardItem(for destination: StudioWindowDestination) -> NSPasteboardItem {
        let item = NSPasteboardItem()
        item.setData(register(destination, besideContent: false), forType: pasteboardType)
        return item
    }

    private static func register(_ destination: StudioWindowDestination, besideContent: Bool) -> Data {
        let token = UUID().uuidString
        registered.append(Dragged(token: token, destination: destination, besideContent: besideContent))
        if registered.count > kept { registered.removeFirst(registered.count - kept) }
        return Data(token.utf8)
    }

    /// The thing a drag names. `takesContent` is false for a pane that has its
    /// own use for a source, a page or a picture: a chat, a Reader, a canvas.
    static func destination(on pasteboard: NSPasteboard, takesContent: Bool) -> StudioWindowDestination? {
        func data(_ type: UTType) -> Data? {
            let type = NSPasteboard.PasteboardType(type.identifier)
            return pasteboard.data(forType: type) ?? pasteboard.string(forType: type).map { Data($0.utf8) }
        }
        if let token = data(.windowItem) {
            guard let dragged = dragged(token) else { return nil }
            return takesContent || !dragged.besideContent ? dragged.destination : nil
        }
        guard takesContent else { return nil }
        for type in contentTypes {
            if let data = data(type), let found = destination(type, data) { return found }
        }
        return nil
    }

    /// The same for a SwiftUI drop, whose data comes later. False when none of
    /// `providers` names a thing.
    @discardableResult
    static func load(
        from providers: [NSItemProvider], _ receive: @escaping @MainActor (StudioWindowDestination) -> Void
    ) -> Bool {
        for type in types {
            guard let provider = providers.first(where: { $0.hasItemConformingToTypeIdentifier(type.identifier) }) else { continue }
            provider.loadDataRepresentation(forTypeIdentifier: type.identifier) { data, _ in
                guard let data else { return }
                Task { @MainActor in
                    if let found = destination(type, data) { receive(found) }
                }
            }
            return true
        }
        return false
    }

    private static func dragged(_ token: Data) -> Dragged? {
        let token = String(decoding: token, as: UTF8.self)
        return registered.last { $0.token == token }
    }

    /// What one payload opens: a source in the Reader (the first of several, or
    /// of a book), a chat, a page or site, a notebook.
    static func destination(_ type: UTType, _ data: Data) -> StudioWindowDestination? {
        func decoded<Payload: Decodable>(_: Payload.Type) -> Payload? { try? JSONDecoder().decode(Payload.self, from: data) }
        switch type {
        case .windowItem: return dragged(data)?.destination
        case .reviewSession: return decoded(ReviewSessionTransfer.self).map { .chat($0.sessionID) }
        case .studioArtifact: return decoded(StudioArtifactTransfer.self).map { .doc($0.artifactID) }
        case .studioNotebook: return decoded(StudioNotebookTransfer.self).map { .notebook($0.notebookID) }
        case .studioArticle: return decoded(StudioArticleTransfer.self).map { .source($0.articleId) }
        case .studioGroup: return decoded(StudioGroupTransfer.self)?.sourceIDs?.first.map { .source($0) }
        case .studioSourceID:
            let id = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            return id.isEmpty ? nil : .source(id)
        default: return nil
        }
    }
}

/// Which pane the press that began the drag in flight was in, so a row let go
/// over the list it came from opens nothing. Every pane's
/// `StudioPaneFocusObserver` sees every press in the app and says when it is
/// its own.
@MainActor
enum StudioPressedPane {
    private(set) static var id: UUID? {
        didSet { if id != oldValue { for view in overlays.allObjects { view.registerTypes() } } }
    }
    private static var pressedAt: TimeInterval?
    /// The destinations over the panes, which follow where the press was.
    fileprivate static let overlays = NSHashTable<StudioPaneReplaceDropView>.weakObjects()

    static func note(_ event: NSEvent, isIn paneID: UUID?) { note(at: event.timestamp, isIn: paneID) }

    static func note(at time: TimeInterval, isIn paneID: UUID?) {
        // The first pane to hear of a press forgets the one before.
        if pressedAt != time {
            pressedAt = time
            id = nil
        }
        if let paneID { id = paneID }
    }
}

/// A pane's own SwiftUI destination for a source, a chat, a page or another
/// thing dropped where nothing in the pane takes it: it opens there. A row
/// inside the pane that takes the drag (a notebook a source is added to) is
/// deeper, so it still comes first.
struct StudioPaneItemDropDelegate: DropDelegate {
    let paneID: UUID
    let onTargeted: (Bool) -> Void
    let onDrop: (StudioWindowDestination) -> Void

    private func takes(_ info: DropInfo) -> Bool {
        StudioPressedPane.id != paneID && info.hasItemsConforming(to: StudioItemDragPayload.types)
    }

    func validateDrop(info: DropInfo) -> Bool { takes(info) }

    func dropEntered(info: DropInfo) {
        if takes(info) { onTargeted(true) }
    }

    func dropExited(info: DropInfo) { onTargeted(false) }

    func dropUpdated(info: DropInfo) -> DropProposal? { DropProposal(operation: takes(info) ? .copy : .cancel) }

    func performDrop(info: DropInfo) -> Bool {
        onTargeted(false)
        StudioDragVisibility.shared.endSoon()
        return StudioItemDragPayload.load(from: info.itemProviders(for: StudioItemDragPayload.types), onDrop)
    }
}

/// The drag a row of a notebook's Studio column starts: a token naming the
/// output, so a pane it is dropped on opens that output there, as a click on
/// the row opens it in the pane last clicked in. The output itself stays in
/// this process (`register`), since only this app's panes take the drag.
@MainActor
enum NotebookOutputDragPayload {
    static let pasteboardType = NSPasteboard.PasteboardType(UTType.notebookOutput.identifier)
    /// The rows dragged so far, by token. One drag at a time, so the last few
    /// are plenty; older ones are dropped as new ones come.
    private static var registered: [(token: String, output: NotebookOutput)] = []
    private static let kept = 8

    static func register(_ output: NotebookOutput) -> String {
        let token = UUID().uuidString
        registered.append((token, output))
        if registered.count > kept { registered.removeFirst(registered.count - kept) }
        return token
    }

    static func output(for token: String) -> NotebookOutput? {
        registered.last { $0.token == token }?.output
    }

    static func provider(for output: NotebookOutput) -> NSItemProvider {
        let provider = NSItemProvider()
        let data = Data(register(output).utf8)
        provider.registerDataRepresentation(
            forTypeIdentifier: UTType.notebookOutput.identifier,
            visibility: .ownProcess
        ) { completion in
            completion(data, nil)
            return nil
        }
        provider.suggestedName = output.title
        return provider
    }

    /// The output a drag carries; nil for any other drag.
    static func output(on pasteboard: NSPasteboard) -> NotebookOutput? {
        guard let raw = pasteboard.string(forType: pasteboardType)
            ?? pasteboard.data(forType: pasteboardType).flatMap({ String(data: $0, encoding: .utf8) }) else { return nil }
        return output(for: raw)
    }
}

extension StudioViewModel {
    /// The pane at `groupIndex` of `windowState` shows what a drop named, in
    /// place of what it showed. A Space place with no pane of its own shows
    /// inside the Space, which takes the pane first. A notebook's window is
    /// no different: its panes are the window's.
    func showDropped(_ destination: StudioPaneDropDestination, inPaneAt groupIndex: Int, in windowState: StudioWindowState) {
        StudioDragVisibility.shared.endNow()
        switch destination {
        case .tab(let payload):
            replaceCenterPane(
                at: groupIndex,
                with: payload.tab,
                startsBlankChat: payload.startsBlankChat,
                in: windowState
            )
            if payload.tab == .courses { openCoursesListInReader(in: windowState) }
        case .place(let shortcut):
            // The Feynman Technique is a chat: the pane shows Chat and the
            // chat starts there.
            if shortcut == .feynmanTechnique {
                replaceCenterPane(at: groupIndex, with: .chat, in: windowState)
                inWindow(windowState) { requestRecentTeachBack() }
                return
            }
            replaceCenterPane(at: groupIndex, with: .artifacts, in: windowState)
            // The Space of this pane, with one open in another too.
            let groups = windowState.centerTabGroups.groups
            if groups.indices.contains(groupIndex) { windowState.focusedGroupID = groups[groupIndex].id }
            switch shortcut {
            case .place(let place): showSpace(place, in: windowState)
            case .courses: openCoursesListInReader(in: windowState)
            case .feynmanTechnique: break
            }
        case .output(let output):
            Task { await openNotebookOutput(output, inPaneAt: groupIndex, in: windowState) }
        case .item(let item):
            // Where it opens is the ordinary rule: where it already is in this
            // window, else as a tab of the pane it was dropped on.
            let groups = windowState.centerTabGroups.groups
            if groups.indices.contains(groupIndex) {
                windowState.focusedGroupID = groups[groupIndex].id
                // A deck or a list opens in this pane, and the one another
                // pane shows stays.
                if item.newTabPlace(vm: self) == .artifacts, !groups[groupIndex].openTabs.contains(.artifacts),
                   windowState.spacePane != nil {
                    replaceCenterPane(at: groupIndex, with: .artifacts, in: windowState)
                }
            }
            item.open(in: windowState, vm: self)
        }
    }
}

/// An AppKit destination laid over one pane that takes a bare pane drag — a
/// rail or Space-sidebar destination, the "New chat" row, a kept shortcut —
/// and hands it to `onDrop`, so the pane under the pointer shows it. Any pane
/// is a destination, and what it showed stays one of its tabs
/// (`StudioCenterTabGroups.replacingPane`).
///
/// It declines a drag that carries content as well (a Docs row names its pane
/// but carries the Page, a chat row, a source): the pane's own destination,
/// such as the chat attaching it, takes those, as before. Whether a drag
/// carries content is read off the pasteboard, so the answer does not depend
/// on the drag's visibility state still being alive.
struct StudioPaneReplaceDropTarget: NSViewRepresentable {
    /// The pane, for a drag that began in it (`StudioPressedPane`).
    let paneID: UUID
    /// Whether a source, a chat or a page dropped here opens: true for a pane
    /// that has no use of its own for one and no rows that take one, such as a
    /// deck or the Browser, whose web page would swallow the drag.
    let takesContent: Bool
    /// The pointer's place across the pane, 0 at its leading edge and 1 at
    /// its trailing one; nil when the drag leaves or is not one it takes.
    let onTargeted: (CGFloat?) -> Void
    let onDrop: (StudioPaneDropDestination, CGFloat) -> Void

    func makeNSView(context: Context) -> StudioPaneReplaceDropView {
        let view = StudioPaneReplaceDropView()
        update(view)
        return view
    }

    func updateNSView(_ nsView: StudioPaneReplaceDropView, context: Context) {
        update(nsView)
    }

    private func update(_ view: StudioPaneReplaceDropView) {
        view.paneID = paneID
        view.takesContent = takesContent
        view.onTargeted = onTargeted
        view.onDrop = onDrop
    }
}

/// A place inside a pane that takes a thing itself, such as a slide's row in a
/// deck's list, for a slide (`LibraryDeckDropTarget`). A drag picked up in the
/// same pane comes here by itself; one from another pane or window meets
/// `StudioPaneReplaceDropView` first, which lies over everything and hands it on.
final class StudioPaneInnerDropView: NSView {
    /// What a drag at a distance from the top would do; nil for a thing this
    /// place has no use for, which the pane then opens.
    var hover: (NSDraggingInfo, CGFloat) -> NSDragOperation? = { _, _ in nil }
    var leave: () -> Void = {}
    var drop: (NSDraggingInfo, CGFloat) -> Bool = { _, _ in false }
    var isActive = false {
        didSet {
            guard isActive != oldValue else { return }
            unregisterDraggedTypes()
            if isActive { registerForDraggedTypes([StudioItemDragPayload.pasteboardType]) }
        }
    }
    private static let all = NSHashTable<StudioPaneInnerDropView>.weakObjects()

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        Self.all.add(self)
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        Self.all.add(self)
    }

    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    /// The place under the pointer, the smallest of those on top of each other.
    static func under(_ sender: NSDraggingInfo, in window: NSWindow?) -> StudioPaneInnerDropView? {
        guard let window else { return nil }
        return all.allObjects.filter { view in
            view.isActive && view.window === window && !view.isHiddenOrHasHiddenAncestor
                && view.visibleRect.contains(view.convert(sender.draggingLocation, from: nil))
        }
        .min { $0.bounds.width * $0.bounds.height < $1.bounds.width * $1.bounds.height }
    }

    private func fromTop(_ sender: NSDraggingInfo) -> CGFloat { convert(sender.draggingLocation, from: nil).y }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation { draggingUpdated(sender) }
    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation { hovered(sender) ?? [] }
    override func draggingExited(_ sender: NSDraggingInfo?) { leave() }
    override func draggingEnded(_ sender: NSDraggingInfo) { leave() }
    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        defer { leave() }
        return drop(sender, fromTop(sender))
    }

    func hovered(_ sender: NSDraggingInfo) -> NSDragOperation? { hover(sender, fromTop(sender)) }
}

final class StudioPaneReplaceDropView: NSView {
    var onTargeted: (CGFloat?) -> Void = { _ in }
    var onDrop: (StudioPaneDropDestination, CGFloat) -> Void = { _, _ in }
    var paneID: UUID? {
        didSet { if paneID != oldValue { registerTypes() } }
    }
    var takesContent = false {
        didSet { if takesContent != oldValue { registerTypes() } }
    }
    private var targetedAt: CGFloat?
    /// The place in the pane the drag is over, which takes it instead.
    private weak var inner: StudioPaneInnerDropView? {
        didSet { if inner !== oldValue { oldValue?.leave() } }
    }

    private static let shortcutType = NSPasteboard.PasteboardType(UTType.studioRailShortcut.identifier)
    /// Types whose presence means the drag carries content for a pane to take.
    private static let contentTypes: [NSPasteboard.PasteboardType] = [
        UTType.studioArtifact, .studioArticle, .studioSourceID, .studioGroup, .reviewSession, .studioNotebook,
    ].map { NSPasteboard.PasteboardType($0.identifier) }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        StudioPressedPane.overlays.add(self)
        registerTypes()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        StudioPressedPane.overlays.add(self)
        registerTypes()
    }

    /// A thing picked up in this pane is none of this view's business, and it
    /// must not be registered for it: AppKit gives a drag to the topmost view
    /// registered for it, and one that declines can still keep it from the
    /// views under it, such as a deck's own list that reorders its slides
    /// (product owner, 2027-01-01: "let me also drag to reorder slides"). The
    /// press comes before the drag, so this is settled when the drag begins.
    fileprivate func registerTypes() {
        let isOwn = paneID != nil && StudioPressedPane.id == paneID
        let things = [StudioItemDragPayload.pasteboardType] + (takesContent ? StudioItemDragPayload.contentPasteboardTypes : [])
        unregisterDraggedTypes()
        registerForDraggedTypes([
            StudioCenterTabDragPayload.pasteboardType, Self.shortcutType, NotebookOutputDragPayload.pasteboardType,
        ] + (isOwn ? [] : things))
    }

    /// What `pasteboard` opens here: a pane or a place, as `destination(on:)`
    /// reads it, or a thing from another pane or window.
    func dropped(on pasteboard: NSPasteboard) -> StudioPaneDropDestination? {
        if let destination = Self.destination(on: pasteboard) { return destination }
        guard paneID == nil || StudioPressedPane.id != paneID else { return nil }
        return StudioItemDragPayload.destination(on: pasteboard, takesContent: takesContent).map { .item($0) }
    }

    /// Destinations are chosen from registered bounds, not mouse hit testing,
    /// so every click and scroll still reaches the pane underneath.
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        update(for: sender)
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        update(for: sender)
    }

    override func draggingExited(_ sender: NSDraggingInfo?) {
        inner = nil
        setTargeted(nil)
    }

    override func draggingEnded(_ sender: NSDraggingInfo) {
        inner = nil
        setTargeted(nil)
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        defer { setTargeted(nil) }
        if let inner {
            self.inner = nil
            return inner.performDragOperation(sender)
        }
        guard let destination = dropped(on: sender.draggingPasteboard) else { return false }
        onDrop(destination, fraction(of: sender))
        return true
    }

    private func update(for sender: NSDraggingInfo) -> NSDragOperation {
        if let place = StudioPaneInnerDropView.under(sender, in: window), let operation = place.hovered(sender) {
            inner = place
            setTargeted(nil)
            return operation
        }
        inner = nil
        guard let destination = dropped(on: sender.draggingPasteboard) else {
            setTargeted(nil)
            return []
        }
        setTargeted(fraction(of: sender))
        // The thing stays where it was dragged from.
        if case .item = destination { return .copy }
        return .move
    }

    /// Where the pointer is across the pane, 0 leading to 1 trailing.
    private func fraction(of sender: NSDraggingInfo) -> CGFloat {
        guard bounds.width > 0 else { return 0.5 }
        let x = convert(sender.draggingLocation, from: nil).x
        let fraction = min(max(x / bounds.width, 0), 1)
        return userInterfaceLayoutDirection == .rightToLeft ? 1 - fraction : fraction
    }

    /// Reported only when the side the pointer is on changes, so a drag
    /// across the pane does not redraw it on every mouse move.
    private func setTargeted(_ fraction: CGFloat?) {
        let side = fraction.map { $0 < 0.5 }
        guard side != targetedAt.map({ $0 < 0.5 }) || (fraction == nil) != (targetedAt == nil) else { return }
        targetedAt = fraction
        onTargeted(fraction)
    }

    /// The destination a bare pane drag names; nil for a drag that carries
    /// content, or anything else. A pane wins over a place, since Pages, Sites
    /// and Courses carry both.
    static func destination(on pasteboard: NSPasteboard) -> StudioPaneDropDestination? {
        if let output = NotebookOutputDragPayload.output(on: pasteboard) {
            return .output(output)
        }
        guard pasteboard.availableType(from: contentTypes) == nil else { return nil }
        let tabType = StudioCenterTabDragPayload.pasteboardType
        if let raw = pasteboard.string(forType: tabType)
            ?? pasteboard.data(forType: tabType).flatMap({ String(data: $0, encoding: .utf8) }),
           let payload = StudioCenterTabDragPayload.payload(from: raw) {
            return .tab(payload)
        }
        if let raw = pasteboard.string(forType: shortcutType)
            ?? pasteboard.data(forType: shortcutType).flatMap({ String(data: $0, encoding: .utf8) }),
           let shortcut = StudioRailShortcut(key: raw) {
            return .place(shortcut)
        }
        return nil
    }
}

/// One item provider per pasteboard item, carrying the item's data for each of
/// `types` it has — the shape `.onDrop(of:perform:)` delivers, so a handler
/// written for it reads these unchanged. A source item offers both its transfer
/// and its bare id on the one provider, and the handler's own precedence
/// decides which it reads; an item carrying none of the types (a dragged
/// string, a bare pane) yields no provider. Data is read here, at the drop,
/// which is when a SwiftUI drag source is expected to supply what it promised.
func studioDropItemProviders(from pasteboard: NSPasteboard, types: [UTType]) -> [NSItemProvider] {
    (pasteboard.pasteboardItems ?? []).compactMap { item in
        let provider = NSItemProvider()
        var carriesAny = false
        for type in types {
            let pasteboardType = NSPasteboard.PasteboardType(type.identifier)
            guard item.types.contains(pasteboardType),
                  let data = item.data(forType: pasteboardType) else { continue }
            provider.registerDataRepresentation(forTypeIdentifier: type.identifier, visibility: .all) { completion in
                completion(data, nil)
                return nil
            }
            carriesAny = true
        }
        return carriesAny ? provider : nil
    }
}
