import Foundation
import os

enum MCPRuntimePreferences {
    static var assistantIntegrationsEnabled: Bool {
        Preferences.value(Prefs.MCP.assistantIntegrationsEnabled)
    }
}

/// Which notebook each open Studio window holds, and which window is frontmost
/// (the key Studio window, or the one used last while another app or a
/// popped-out Reader is in front), as the app last published them. Only
/// `get_app_context` reads it, to answer what is open in ForeverLM: what a
/// window holds is the learner's view, never an implicit MCP default, so every
/// notebook-scoped tool still takes its notebook_id from the caller.
///
/// Published on the main actor by `StudioWindowRegistry` whenever a window
/// opens, closes, becomes key or opens or leaves a notebook; read by tool
/// calls on their own tasks, so the list sits behind a lock. Nothing is
/// written to disk: with no window open there is nothing to name.
enum MCPAppWindows {
    struct Window: Equatable, Sendable {
        /// Nil while the window shows the Space, the Library or
        /// panes outside any notebook.
        let notebookID: String?
        let isFrontmost: Bool
    }

    private static let published = OSAllocatedUnfairLock<[Window]>(initialState: [])

    /// Frontmost first, then the others in the order they opened.
    static var current: [Window] {
        published.withLock { $0 }
    }

    static func publish(_ windows: [Window]) {
        published.withLock { $0 = windows }
    }

    /// `notebookIDs` in the order the windows opened; `frontmost` the index of
    /// the frontmost one. The frontmost leads, the rest keep their order.
    static func ordered(notebookIDs: [String?], frontmost: Int?) -> [Window] {
        var windows = notebookIDs.enumerated().map { index, id in
            Window(notebookID: id, isFrontmost: index == frontmost)
        }
        if let index = windows.firstIndex(where: \.isFrontmost) {
            windows.insert(windows.remove(at: index), at: 0)
        }
        return windows
    }
}

/// The library sites and concept cards open in Browser tabs, with where each
/// page stands and the part of it the learner's pointer last rested on, as
/// the pages last reported them (`BrowserSitePage`). `get_app_context` reads
/// it, so an assistant the learner is talking to knows what "this piece"
/// means without being told (product owner, 2026-12-19: "i just want to be
/// able to talk through foreverlm concept cards").
///
/// Published on the main actor as the pages report; read by tool calls on
/// their own tasks, so it sits behind a lock. Nothing is written to disk.
enum MCPOpenSitePages {
    /// An element with an `id`, which is how a part of the file is named to
    /// `edit_site_file`.
    struct NamedPart: Equatable, Sendable {
        var id: String
        var tag: String
        /// Its accessible name: `aria-label`, an SVG `<title>`, a `title`.
        var label: String
        /// The start of the text it shows.
        var text: String
    }

    /// The element under the pointer when it last came to rest.
    struct PointedPart: Equatable, Sendable {
        /// Its start tag in short: `<circle id="spin" class="dot">`.
        var element: String
        var label: String
        var text: String
        /// It and its ancestors that have an id, innermost first.
        var named: [NamedPart]
        /// The question the part answers in the card's quiz (`data-recall`).
        var recallQuestion: String
        /// The heading it sits under.
        var heading: String
        /// The start of its markup as the page holds it now, scripts run.
        var renderedHTML: String
        /// The learner clicked it, where a hover only rested on it.
        var clicked: Bool
        var at: Date
    }

    struct Page: Equatable, Sendable {
        var tabID: UUID
        var siteID: String
        /// The page's address on this Mac.
        var address: String
        /// Where it stands (`BrowserSitePage.placeScript`).
        var place: String
        var pointed: PointedPart?
        /// The words the learner has selected on it.
        var selectedText: String
        /// When the page last reported anything: the page the learner is on
        /// is the one that reported last.
        var touchedAt: Date
    }

    private static let published = OSAllocatedUnfairLock<[UUID: Page]>(initialState: [:])

    /// The open pages, the one the learner touched last first.
    static var current: [Page] {
        published.withLock { $0.values.sorted { $0.touchedAt > $1.touchedAt } }
    }

    /// Records what a tab's page reported. A page of another site starts the
    /// tab's entry afresh, so one site's pointed part is never read as the
    /// next one's.
    static func report(tabID: UUID, siteID: String, address: String, at date: Date = Date(), _ change: (inout Page) -> Void) {
        published.withLock { pages in
            var page = pages[tabID].flatMap { $0.siteID == siteID ? $0 : nil }
                ?? Page(tabID: tabID, siteID: siteID, address: address, place: "", pointed: nil, selectedText: "", touchedAt: date)
            page.address = address
            page.touchedAt = date
            change(&page)
            pages[tabID] = page
        }
    }

    /// The tab closed, or left the site.
    static func remove(tabID: UUID) {
        published.withLock { $0[tabID] = nil }
    }
}

extension Notification.Name {
    /// An assistant was just told which part of an open page the pointer
    /// rests on; the page marks that part for a moment, so the learner sees
    /// what "this" was taken to mean. `userInfo`: `tabID` (UUID) and, when a
    /// named part was resolved in the file, `elementID`.
    static let openSitePartWasRead = Notification.Name("ForeverLMOpenSitePartWasRead")
}
