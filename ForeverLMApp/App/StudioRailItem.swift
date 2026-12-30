// The rail items and the hidden rail items.
import SwiftUI
import AppKit

/// A rail row above the notebooks the learner may take off the rail: New
/// chat, Memory, Browser, Library and the Space. Memory is one row like
/// the others (the product owner, 2026-09-22: it "just needs to be part of that
/// list"), not a row of its own over the notebooks. The Notebooks header,
/// the chats and the footer are the rail's skeleton and stay.
///
/// Names of rows this build no longer has fall out of the stored hidden set
/// as names it does not know (`StudioRailHiddenItems.init(storage:)`):
///
/// - Docs, Sites, Videos and Animations (`docs`, `sites`, `videos`,
///   `animations`) are the Artifacts index's kind chips, not rail rows
///   (product owner, 2026-09-17: "we should just have an 'artifacts' page in
///   the left sidebar"); only Docs and Sites are chips, on the Space's tab,
///   and the rest are listed in their notebook's Studio.
/// - Planner (`planner`): the Now chip in the footer shows the day, which is
///   the Mac's Calendar.
/// - Goals and Ideas (`goals`, `ideas`) are Artifacts chips (product owner,
///   2026-09-29: "maybe ideas and goals should live under artifacts").
/// - Activity, Courses and Artifacts (`activity`, `courses`, `artifacts`):
///   the rail leads with the notebooks, where the learner works
///   (docs/notebooks-design.md, "The rail"). Activity is reached from the
///   menu bar's Today menu and the Now chip's popover; the courses (a course
///   lives in no notebook) are the Space's Courses row, and the Goals the
///   Space's tab.
/// - Home (`notebooks`): the Space is the rail's first row, and its All lists
///   every notebook and course ("it doesn't add anything").
/// - Canvas (`knowledgeMap`): canvases are items in the Space (product owner,
///   2026-10-07: "canvases should be within spaces; just like sites, pages,
///   etc"): each opens from the Space's Canvases, its Recents or its Pinned,
///   as a page does (docs/knowledge-map-design.md).
/// Prof's row (`profPage`) went on 2026-12-19, when Home opened Prof, and is
/// back under New chat since 2026-12-30 ("it should only be opened when i want
/// to"): Home is a blank chat again. Its stored name before was `prof`.
enum StudioRailItem: String, CaseIterable, Identifiable {
    /// Home, Codex's first icon, and the strip's + before it
    /// (product owner, 2026-10-16: "the home button should just replace that
    /// + button; and it should show what's currently shown under that +
    /// button"): a blank chat with Home's sidebar beside it, New chat, the
    /// notebooks and every chat. An action that takes the window home, not a
    /// pane of its own.
    case home
    case newChat
    /// Prof's page for today, a row of Home's sidebar and its one way in.
    case profPage
    /// The Space's Slides, a row of Home's sidebar: the decks, the concept cards'
    /// among them (product owner, 2026-12-18, of those: "a spot in the left
    /// sidebar"). Stored under the name the row had as Concepts, so one the
    /// learner hid stays hidden.
    case slides = "concepts"
    case memory
    /// The Space: the Pages home, ChatGPT's Space with its own sidebar.
    /// Today's note is one page in the Space (docs/notes-graph-design.md), and
    /// ⇧⌘D opens it.
    case space
    /// The web itself, in tabs. Inside a notebook it opens in the document
    /// slot; Discover lives in Add sources.
    case browser
    /// The full-window Library (decisions v5, 2): the whole
    /// library, every kind, laid out for managing it.
    case library
    /// Plugins, Codex's grid: every plugin and its state, and
    /// each plugin's page (docs/codex-shell-plan.md, Track 2).
    case plugins
    var id: String { rawValue }

    var title: String {
        switch self {
        case .home: return "Home"
        case .newChat: return "New chat"
        case .profPage: return Prof.title
        case .slides: return SpaceDestination.slides.title
        case .memory: return "Memory"
        case .space: return "Spaces"
        case .browser: return "Browser"
        case .library: return "Library"
        case .plugins: return ShellPlaces.descriptor(for: .plugins).title
        }
    }

    var systemImage: String {
        switch self {
        case .home: return "house"
        case .newChat: return "square.and.pencil"
        case .profPage: return "graduationcap"
        case .slides: return SpaceDestination.slides.symbolName
        case .memory: return MemoryReviewSession.sidebarIcon
        case .space: return "square.on.square"
        case .browser: return "safari"
        case .library: return "books.vertical"
        case .plugins: return ShellPlaces.descriptor(for: .plugins).glyph
        }
    }
}

/// Which rail rows the learner has hidden. Follows the account, like
/// `studio.hiddenTabs` and `studio.pinnedNotebooks.v1`: hiding a row is tidying
/// work, and the learner who did it on one Mac meant it about their sidebar,
/// not about that Mac (product owner, 2026-09-14: "please make sure it all behaves
/// the same way"). Every row is shown until the learner hides it, and a hidden
/// row comes back from the Show in Sidebar submenu on any remaining row's menu
/// — the Notebooks header's included, so the way back never disappears with the
/// rows.
struct StudioRailHiddenItems: Equatable {
    static let storageKey = Prefs.Rail.hiddenItems.name

    var items: Set<StudioRailItem>

    init(_ items: Set<StudioRailItem> = []) {
        self.items = items
    }

    /// Decodes the comma-separated raw values `@AppStorage` holds. A name this
    /// build does not know — a row a later build added, then removed, or a row
    /// that retired (`StudioRailItem`'s list) — is dropped rather than kept as a
    /// phantom, and leaves the stored value with the learner's next change.
    init(storage: String) {
        items = Set(
            storage.split(separator: ",")
                .compactMap { StudioRailItem(rawValue: String($0).trimmingCharacters(in: .whitespaces)) }
        )
    }

    /// Sorted so equal sets encode identically.
    var storage: String {
        items.map(\.rawValue).sorted().joined(separator: ",")
    }

    func contains(_ item: StudioRailItem) -> Bool { items.contains(item) }

    func toggling(_ item: StudioRailItem) -> StudioRailHiddenItems {
        var copy = self
        if copy.items.contains(item) { copy.items.remove(item) } else { copy.items.insert(item) }
        return copy
    }

    func setting(_ item: StudioRailItem, hidden: Bool) -> StudioRailHiddenItems {
        var copy = self
        if hidden { copy.items.insert(item) } else { copy.items.remove(item) }
        return copy
    }

    /// The rows still shown at the top of the rail, in rail order.
    var visibleTopItems: [StudioRailItem] {
        [.home, .newChat, .memory, .space, .browser, .library, .plugins].filter { !items.contains($0) }
    }

    /// The icon rail's rows, Codex's: Home, then Spaces, Memory, Library and
    /// Plugins, in that order, less any the learner hid. Plugins sit under the Library. New chat
    /// is Home's sidebar's row alone.
    static let railOrder: [StudioRailItem] = [.home, .space, .memory, .library, .plugins]

    /// The rows at the top of Home's sidebar: New chat, Prof, Slides and the Browser.
    static let sidebarOrder: [StudioRailItem] = [.newChat, .profPage, .slides, .browser]

    func railItems() -> [StudioRailItem] {
        Self.railOrder.filter { !items.contains($0) }
    }

    func sidebarItems() -> [StudioRailItem] {
        Self.sidebarOrder.filter { !items.contains($0) }
    }
}
