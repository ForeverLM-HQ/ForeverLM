import AppKit
import SwiftUI

/// The page an agent's `screenshot_canvas` is drawn by
/// (docs/knowledge-map-design.md, "Agents on a canvas"): the same renderer the
/// Canvas pane uses, on the agent's own model, in a window that is never put
/// on screen. The learner's page used to draw these pictures, which held it up
/// and asked for the canvas to be open there. A page is kept a little while,
/// since an agent looks again after each change and the pictures take a moment.
@MainActor
final class CanvasAgentScreen {
    static let shared = CanvasAgentScreen()

    private struct Page {
        let model: KnowledgeMapModel
        let window: NSWindow
        let handle: KnowledgeMapCanvasHandle
        var closing: Task<Void, Never>?
    }

    private var pages: [String: Page] = [:]
    /// The pictures being taken, by agent: its page stays for all of them.
    private var working: [String: Int] = [:]
    private static let size = CGSize(width: 1280, height: 800)
    private static let keep: Duration = .seconds(120)

    private init() {}

    /// Runs `body` while a page draws `model`, once the page has its pictures.
    func withPage<T>(
        of agent: CanvasAgent, showing model: KnowledgeMapModel, in studio: StudioViewModel,
        _ body: () async throws -> T
    ) async throws -> T {
        let id = agent.id
        if let page = pages[id], page.model !== model { close(id) }
        pages[id]?.closing?.cancel()
        let page = pages[id] ?? open(model, window: agent.window, studio: studio)
        pages[id] = page
        working[id, default: 0] += 1
        defer {
            working[id, default: 1] -= 1
            if working[id] == 0, pages[id]?.window === page.window {
                pages[id]?.closing = Task { [weak self] in
                    try? await Task.sleep(for: Self.keep)
                    if !Task.isCancelled { self?.close(id) }
                }
            }
        }
        try await settle(page)
        return try await body()
    }

    private func open(_ model: KnowledgeMapModel, window state: StudioWindowState, studio: StudioViewModel) -> Page {
        let handle = KnowledgeMapCanvasHandle()
        let host = NSHostingView(
            rootView: CanvasAgentPageView(model: model, handle: handle)
                .environment(studio)
                .environment(state)
        )
        host.frame = CGRect(origin: .zero, size: Self.size)
        let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.isExcludedFromWindowsMenu = true
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        return Page(model: model, window: window, handle: handle)
    }

    private func close(_ id: String) {
        guard let page = pages.removeValue(forKey: id) else { return }
        page.closing?.cancel()
        page.window.contentView = nil
    }

    /// Waits for the page, then for its pictures: until none has come for a
    /// moment and no slide is being photographed, at most a quarter of a minute.
    private func settle(_ page: Page) async throws {
        let start = ContinuousClock.now
        while page.handle.coordinator?.isReady != true {
            guard ContinuousClock.now - start < .seconds(10) else { throw KnowledgeMapExportError.notReady }
            try await Task.sleep(for: .milliseconds(50))
        }
        page.handle.coordinator?.sync()
        let asked = ContinuousClock.now
        while let canvas = page.handle.coordinator, ContinuousClock.now - asked < .seconds(15) {
            try await Task.sleep(for: .milliseconds(100))
            let last = max(canvas.lastPicturesAt ?? asked, asked)
            if !canvas.isMakingPictures, ContinuousClock.now - last > .milliseconds(600) { return }
        }
    }
}

private struct CanvasAgentPageView: View {
    let model: KnowledgeMapModel
    let handle: KnowledgeMapCanvasHandle

    var body: some View {
        KnowledgeMapCanvasView(
            model: model,
            layoutRevision: model.layoutRevision,
            contentRevision: model.contentRevision,
            lensRevision: model.lensRevision,
            summariesRevision: model.summariesRevision,
            commandCount: 0,
            onOpen: { _ in },
            onNoteRequested: { _, _ in },
            onDrop: { _ in },
            onLinkEvidence: { _, _ in },
            role: .agent,
            handle: handle,
            facesRevision: model.facesRevision,
            sharedRevision: model.sharedRevision
        )
    }
}
