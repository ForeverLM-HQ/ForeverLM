import Foundation
import Observation
import SwiftUI

/// Slides asked for from a list of decks: the source, and the moment of the
/// slide that was chosen.
struct SlideDeckRequest: Equatable, Codable, Sendable {
    let sourceID: String
    let seconds: Double?
    /// Asked for by a quiz (`SlideQuiz`): what was said over the slide stays out of sight.
    var isQuiz = false
    /// Its number, counted from 1, where the moment alone could name another slide.
    var number: Int?
    /// False when the learner is typing in this window, in a chat that asked for the slide.
    var takesKeys = true
}

// MARK: - Center Tabs

/// One of the center surfaces, shown in a center group. Permanent destinations
/// are singletons; a transient second Chat may be added while comparing two
/// conversations across one or two side-by-side groups.
enum StudioCenterTab: String, Codable, CaseIterable, Identifiable {
    case chat
    /// Optional second conversation surface created by dragging a chat to a
    /// workspace edge. Unlike the destination tabs it is not permanent: it
    /// exists only while the learner is comparing two conversations.
    case secondaryChat
    /// A second Reader beside the window's own, which the split button makes
    /// (product owner, 2026-11-07: "just like in a terminal window, we need
    /// to be able to have like two things side by side whenever we want"). It
    /// shows a source of its own — first the one the Reader it was split from
    /// showed — and takes another when one is dragged onto it
    /// (`StudioWindowState.sideReaderSources`); every other way of opening a
    /// source opens it in the window's Reader. Transient, as the second chat
    /// is: not permanent, and not stored with the layout.
    case secondaryReader
    /// A second Browser beside the window's own, made by the split button,
    /// with tabs of its own (`BrowserWorkspace.forSidePane`):
    /// it opens on the page the browser it was split from showed. An "Open in
    /// Browser" from anywhere still opens in the window's Browser. Transient,
    /// as the side chat and side reader are.
    case secondaryBrowser
    /// A call recorded on this Mac as it happens: its transcript, the slides
    /// kept from a window, and Ask, which opens the chat beside it with the
    /// meeting in it (product owner, 2026-11-08: "a real time transcript during
    /// a meeting", "and have a chat on the side then", "can it also look at the
    /// images on screen? the slides"). Transient, as the side panes are: it
    /// opens from Chat › Live Meeting and the Meetings list, and is never
    /// stored with the layout, since the recording lives only in this run.
    case liveMeeting
    case reader
    /// Recurring instructions the app runs by itself: an instruction on a clock.
    case tasks
    /// The Day: the Mac Calendar's day on a clock. The raw value is the name
    /// of the activity log's own pane, kept so stored layouts still read
    /// (`activityLog` is the log's tab).
    case activity
    /// Activity: what the app saw the learner do on one day — the papers
    /// read, the episodes heard, the chats had — and every day's time spent.
    /// It has its own tab and is also drawn beside the calendar in the Day
    /// (product owner: "There should be a separate view for that").
    case activityLog
    /// The Goals tab: everything the learner wants to be true by a date, in
    /// deadline order. A Goal stands on its own and a Notebook is only a tag
    /// on it (goals-design.md).
    case goals
    /// The Courses tab: every course as a card, and one course's page, its
    /// lectures and quizzes laid out Khan Academy style. A course is a
    /// structure over sources, not a source, so it is not a Sources tab
    /// (courses-design.md).
    case courses
    /// The Ideas tab: what the learner jotted down, newest first, and what
    /// each thought is linked to. A corollary to Goals: an Idea has no date
    /// until it becomes one (ideas-design.md).
    case ideas
    case notepad
    /// Pages that live elsewhere and open here as themselves — Claude
    /// artifacts and Codex sites — kept apart from Docs.
    case sites
    /// A WebKit browser with profiles — separate cookie jars — so a site can
    /// be signed in to under one Google account while the Drive plugin
    /// holds another, and any page can be added to Sources from where it is
    /// read.
    case browser
    /// The explainer films ForeverLM has made and the composer that makes
    /// one; a video is an ordinary source under Videos. See
    /// docs/explainer-video-design.md.
    case videos
    /// Moving explanations of the library's sources, hosted like a site and
    /// listed apart from Sites by the record's kind. See
    /// docs/animations-design.md.
    case animations
    /// The Space: ChatGPT's Space, the home of the app —
    /// every page, site, picture, idea, canvas, list, notebook and course in
    /// one list, with its own sidebar (docs/docs-design.md, "The Space").
    /// The one-off kinds (pictures, animations, audio overviews, films,
    /// walkthroughs, narrations) live in their notebooks' Studio alone. The
    /// raw value stays `artifacts`, as stored layouts name it.
    case artifacts
    /// The Memory pane: today's card review across every notebook or one
    /// (Start Review), the cards to check, and every kept card. The rail's
    /// Memory row opens it (docs/memory-design.md, "The card review"). In a notebook window it
    /// opens in a pane of the notebook's window.
    case memory
    /// The full-window Library: the whole library's Sources list laid out
    /// wide for managing it — every kind, search, imports, multi-select with
    /// a bulk bar, and the notebooks each source is in. The rail's Library
    /// row and ⇧⌘L open it (docs/notebooks-design.md, "The full-window
    /// Library"). It leaves a
    /// notebook the way the Space does: inside a notebook the library is its
    /// Sources column's search.
    case library
    /// The Map: the whole library on one zoomable plane, which the learner
    /// arranges and a chat may show a lens over. The rail's Map row opens it;
    /// (docs/knowledge-map-design.md). It leaves a notebook
    /// the way the Library does: the Map is the library's, not a notebook's.
    case knowledgeMap
    /// The Atlas: a topic laid out as concepts at levels of abstraction,
    /// grounded in the library (docs/atlas-design.md). A place like the
    /// Canvas; it leaves a notebook the way the Canvas does.
    case atlas
    /// Plugins, Codex's: every plugin and its state, and each
    /// plugin's own page (docs/codex-shell-plan.md, Track 2). The strip's Plugins row opens it;
    /// it leaves a notebook the way the Library does.
    case plugins

    var id: String { rawValue }

    static let permanentTabs: [StudioCenterTab] = [.chat, .reader, .tasks, .activity, .activityLog, .goals, .courses, .ideas, .notepad, .sites, .browser, .videos, .animations, .artifacts, .memory, .knowledgeMap, .atlas, .library, .plugins]

    /// The panes of the Space's kinds, which open beside one another: the
    /// Pages and Sites the sidebar's rows open (`ArtifactsHomeKind`), and
    /// Ideas, which a Doc's idea link opens beside it (`openIdea`).
    static let artifactKinds: Set<StudioCenterTab> = [.notepad, .sites, .ideas]

    /// The places whose view is an `ArtifactCanvas`, which registers the page
    /// it shows in `StudioWindowState.artifactsOnScreen`.
    static let showsArtifactPages: Set<StudioCenterTab> = [.notepad, .sites, .animations, .artifacts]

    /// The places that may stand in more than one pane of a window at once, a
    /// copy in each, as a terminal splits a pane (product owner, 2026-11-07:
    /// "just like in a terminal window, we need to be able to have like two
    /// things side by side whenever we want"). Pages came first because each
    /// Pages view already keeps the page it shows (`ArtifactCanvas`); a place
    /// joins once what it shows is its pane's and not the window's. Every
    /// other place stays once per window. The Space joined on 2027-01-02, each
    /// of its panes on a place of its own (`StudioWindowState.sideSpaces`): a
    /// deck beside a deck or beside the paper it is about. Only the leading
    /// pane draws its sidebar (`StudioWindowState.allowsSpaceSidebar`). The side chat (`.secondaryChat`)
    /// came second: each of its panes has a store of its own
    /// (`StudioComparisonChatStores`), while Chat itself stays the window's
    /// one chat, the one that takes the app-wide requests; a split asking for
    /// Chat beside a Chat makes a side chat.
    static let copyablePlaces: Set<StudioCenterTab> = [.artifacts, .notepad, .secondaryChat, .secondaryReader, .secondaryBrowser]

    /// What a split asking for this place beside it opens when this place is
    /// already open: Chat opens a side chat, the Reader a side reader, a
    /// copyable place a copy of itself; nil when it cannot stand twice in a
    /// window.
    var splitCopy: StudioCenterTab? {
        if self == .chat || self == .secondaryChat { return .secondaryChat }
        if self == .reader || self == .secondaryReader { return .secondaryReader }
        if self == .browser || self == .secondaryBrowser { return .secondaryBrowser }
        return canStandInSeveralPanes ? self : nil
    }

    /// The window's one Chat, Reader and Browser: asked for beside themselves,
    /// they open as a side pane (`splitCopy`).
    static let windowPlaces: Set<StudioCenterTab> = [.chat, .reader, .browser]

    /// The side panes a split makes, which are never stored with a layout:
    /// what they show lives only in this window's run.
    static let transientTabs: Set<StudioCenterTab> = [.secondaryChat, .secondaryReader, .secondaryBrowser, .liveMeeting]

    /// What a restart does not open again either: a call's recording has ended.
    static let tabsNotRestarted: Set<StudioCenterTab> = [.liveMeeting]

    /// Whether a copy of this place may open in a second pane.
    var canStandInSeveralPanes: Bool { Self.copyablePlaces.contains(self) }

    /// What the place registry calls it (`ShellPlaces`).
    var title: String { ShellPlaces.descriptor(for: self).title }
}

extension ArtifactSection {
    /// The center tab that lists the section: Docs is the pane that has
    /// always been called `notepad`; Sites and Animations are their own.
    var centerTab: StudioCenterTab {
        switch self {
        case .docs: return .notepad
        case .sites: return .sites
        case .animations: return .animations
        }
    }
}

/// The user's arrangement of the center tabs: an ordered partition into one,
/// two, three or four panes, each showing one active tab and a strip of the tabs
/// the learner has open there. Every destination is parked in some pane;
/// the ones the learner opened are that pane's tabs (`Group.openTabs`), and a
/// pane with two or more draws them as a strip above it. Tabs replaced pane
/// pins on 2026-10-19 (product owner: "a primarily tab-based system where i
/// can easily drag a tab to the side to view side by side ... clearer than
/// this whole thing with pinning stuff"): nothing the learner opens covers
/// another surface for good, so nothing needs guarding.
///
/// Persisted and synced as one string per pane — tab raw values joined by
/// "|", the active tab suffixed "*" and every other open tab "+"
/// (e.g. `["artifacts*|chat+|reader", "notepad*"]`), a plist-friendly shape
/// the preference sync rails already carry.
struct StudioCenterTabGroups: Equatable {
    struct Group: Equatable, Identifiable {
        /// Stable for the life of one pane, and deliberately outside `==`.
        ///
        /// The center columns are keyed on this, so reordering the panes moves
        /// each one's hosted views instead of rebuilding them. Keyed
        /// positionally — which is what the layout did before — swapping two
        /// panes kept the slots and changed their contents, so both subtrees
        /// were torn down and built again: the reader's `WKWebView` was
        /// recreated and reloaded its page over the network, and every chat
        /// bubble's measured height reset to its 36pt placeholder and re-grew
        /// as each web view reported back. That is the multi-second pause the
        /// swap control would produce.
        ///
        /// Equality stays content-only because every comparison of a layout
        /// asks "is this the same arrangement" — the `didSet` deciding whether
        /// reconciliation changed anything, the guards that skip a no-op write,
        /// and the tests that check a layout against a freshly built expected
        /// value. An identity inside `==` would make two identical arrangements
        /// compare unequal and defeat all three.
        fileprivate(set) var id = UUID()
        var tabs: [StudioCenterTab]
        var activeTab: StudioCenterTab {
            // What a pane stops showing stays one of its tabs: opening
            // something over it never closes it.
            didSet {
                guard activeTab != oldValue else { return }
                if tabs.contains(oldValue), !keptOpen.contains(oldValue) { keptOpen.append(oldValue) }
                if !keptOpen.contains(activeTab) { keptOpen.append(activeTab) }
            }
        }
        /// The open tabs as recorded; read them through `openTabs`.
        private var keptOpen: [StudioCenterTab]

        init(tabs: [StudioCenterTab], activeTab: StudioCenterTab, openTabs: [StudioCenterTab] = []) {
            self.tabs = tabs
            self.activeTab = activeTab
            self.keptOpen = []
            self.openTabs = openTabs
        }

        /// The pane's tabs in strip order: what it shows and every surface it
        /// showed before that the learner has not closed. Always holds the
        /// active tab, and only members of `tabs`.
        ///
        /// Outside `==`, like `id`: equality asks what each pane shows, which is
        /// what every no-op guard and every layout test compares. A change to
        /// the strip alone — a background tab closed — is assigned
        /// unconditionally (`StudioViewModel.closeCenterTab`).
        var openTabs: [StudioCenterTab] {
            get {
                var open = keptOpen.filter { tabs.contains($0) }
                if !open.contains(activeTab) { open.append(activeTab) }
                return open
            }
            set {
                var seen = Set<StudioCenterTab>()
                keptOpen = newValue.filter { seen.insert($0).inserted }
            }
        }

        /// Whether the pane draws its strip: always. Every pane is a tab, a
        /// lone one included, so it can be dragged, closed and added to with
        /// the strip's + (product owner, 2026-11-02: "every pane should
        /// always be a tab ... and i should be able to add additional
        /// tabs").
        var showsTabStrip: Bool { true }

        /// Takes `tab` out of the pane, its strip included. When it was the
        /// active tab the pane shows its neighbour in the strip — the tab to
        /// its right, else to its left — or, with no other tab open, the
        /// Reader, else whatever is parked first.
        mutating func remove(_ tab: StudioCenterTab) {
            let open = openTabs
            tabs.removeAll { $0 == tab }
            keptOpen.removeAll { $0 == tab }
            guard activeTab == tab, !tabs.isEmpty else { return }
            activeTab = Self.neighbour(of: tab, in: open)
                ?? (tabs.contains(.reader) ? .reader : tabs[0])
        }

        /// Closes `tab`'s tab and leaves it parked in the pane. False when it
        /// is the pane's only tab, which closes the pane or shows its home
        /// instead (`StudioViewModel.deactivateCenterTab`).
        mutating func closeTab(_ tab: StudioCenterTab) -> Bool {
            let open = openTabs
            guard open.contains(tab), let next = Self.neighbour(of: tab, in: open) else { return false }
            keptOpen.removeAll { $0 == tab }
            if activeTab == tab { activeTab = next }
            // The closed tab was just kept open by `activeTab`'s own rule.
            keptOpen.removeAll { $0 == tab }
            return true
        }

        private static func neighbour(of tab: StudioCenterTab, in open: [StudioCenterTab]) -> StudioCenterTab? {
            guard let position = open.firstIndex(of: tab) else { return nil }
            if position + 1 < open.count { return open[position + 1] }
            return position > 0 ? open[position - 1] : nil
        }

        static func == (lhs: Group, rhs: Group) -> Bool {
            lhs.tabs == rhs.tabs && lhs.activeTab == rhs.activeTab
        }
    }

    var groups: [Group]

    /// The Space across the center, every other surface behind it in the same
    /// pane: the first-launch shape, since the Space is what a window holding
    /// no notebook shows (docs/docs-design.md, "The Space"). Subsequent
    /// launches restore the learner's saved arrangement, and a source, a chat
    /// or a pane opened from the Space opens as a tab or beside it by the
    /// ordinary rules.
    static let defaultLayout = reconciled(StudioCenterTabGroups(groups: [
        Group(tabs: [.artifacts, .chat, .reader, .tasks, .notepad, .sites, .browser], activeTab: .artifacts),
    ]))

    /// What the app arranges on its own never makes more than two panes: a
    /// third column makes every surface too narrow to use as the default
    /// workspace.
    static let maximumGroupCount = 2

    /// Hard cap on the panes the learner makes: a third or a fourth appears
    /// only when they drag a tab to an edge or split a pane (product owner,
    /// 2026-11-07, after the split button: "Yes, allow four"). Five are never
    /// restored: extras fold into the fourth.
    static let draggedGroupCount = 4

    /// True when the app may open another pane on its own (`maximumGroupCount`).
    var canCreateGroup: Bool { groups.count < Self.maximumGroupCount }

    /// True when a tab dragged to an edge may open another pane there.
    var canCreateDraggedGroup: Bool { groups.count < Self.draggedGroupCount }

    /// The pane holding `tab`, preferring `groupID`'s when it does: a copyable
    /// place (`StudioCenterTab.copyablePlaces`) can stand in several panes, so
    /// a request from one pane's strip names that pane. With `openOnly`, only a
    /// pane whose strip shows the tab counts.
    func index(holding tab: StudioCenterTab, preferring groupID: UUID?, openOnly: Bool = false) -> Int? {
        let holds: (Group) -> Bool = { openOnly ? $0.openTabs.contains(tab) : $0.tabs.contains(tab) }
        if let groupID, let preferred = groups.firstIndex(where: { $0.id == groupID }), holds(groups[preferred]) {
            return preferred
        }
        // A copy closed in one pane is still parked there: the open one counts.
        return groups.firstIndex { $0.openTabs.contains(tab) } ?? groups.firstIndex(where: holds)
    }

    /// The pane `tab` is open in. With a copy in several panes: the one last
    /// clicked in, else one showing it, else the first. Nil when it is open in
    /// none.
    func openIndex(of tab: StudioCenterTab, focusedGroupID: UUID?) -> Int? {
        let openIn = groups.indices.filter { groups[$0].openTabs.contains(tab) }
        return openIn.first { groups[$0].id == focusedGroupID } ?? openIn.first { groups[$0].activeTab == tab } ?? openIn.first
    }

    /// The arrangement with a fresh copy of `tab` in a new pane beside the
    /// pane at `index` — the split a terminal makes. Nil when `tab` cannot
    /// stand in a second pane, `index` is not a pane, or the window already
    /// has `draggedGroupCount` panes.
    func splitting(_ tab: StudioCenterTab, besidePaneAt index: Int, towardRight: Bool) -> StudioCenterTabGroups? {
        guard tab.canStandInSeveralPanes, groups.indices.contains(index), canCreateDraggedGroup else { return nil }
        var layout = self
        layout.groups.insert(Group(tabs: [tab], activeTab: tab), at: towardRight ? index + 1 : index)
        return layout
    }

    /// Whether every pane has the same strip as in `other`, which `==` leaves
    /// out (`Group.openTabs`).
    func hasSameOpenTabs(as other: StudioCenterTabGroups) -> Bool {
        groups.map(\.openTabs) == other.groups.map(\.openTabs)
    }

    /// The arrangement once `tab` is on screen, the way a sidebar click asks:
    /// a tab already open in some pane comes to the front there; otherwise it
    /// opens as a new tab in `focusedGroupID`'s pane — the one the learner
    /// last clicked in — or, with none, the pane it is parked in. What that
    /// pane showed stays one of its tabs. Nil when no pane holds `tab`. The
    /// one rule `StudioViewModel.activateCenterTab` and a window arranging
    /// itself (`StudioWindowState.activateCenterTabForThisWindowOnly`) share.
    func activating(_ tab: StudioCenterTab, focusedGroupID: UUID? = nil) -> StudioCenterTabGroups? {
        var layout = self
        if let open = openIndex(of: tab, focusedGroupID: focusedGroupID) {
            layout.groups[open].activeTab = tab
            return layout
        }
        guard let source = layout.groups.firstIndex(where: { $0.tabs.contains(tab) }) else { return nil }
        let target = focusedGroupID.flatMap { id in layout.groups.firstIndex { $0.id == id } } ?? source
        if target != source {
            // Parked and not open, so not the source's active tab either.
            layout.groups[source].tabs.removeAll { $0 == tab }
            layout.groups[target].tabs.append(tab)
        }
        layout.groups[target].activeTab = tab
        return layout
    }

    /// The arrangement once the pane at `index` shows `tab`, the way a drag
    /// onto a pane says it: that pane, and no other, takes it. What the pane
    /// showed stays one of its tabs.
    ///
    /// - `tab` shown alone in another pane: the two panes trade places, so
    ///   what the drop covered stays on screen.
    /// - `tab` parked or sharing another pane: it moves into this one, and
    ///   what this pane showed parks behind it.
    ///
    /// Nil when `index` is not a pane or no pane holds `tab`.
    func replacingPane(at index: Int, with tab: StudioCenterTab) -> StudioCenterTabGroups? {
        guard groups.indices.contains(index) else { return nil }
        var layout = self
        if groups[index].tabs.contains(tab) {
            layout.groups[index].activeTab = tab
            return layout
        }
        // A copyable place shown elsewhere gets a copy of its own here.
        if tab.canStandInSeveralPanes, groups.contains(where: { $0.openTabs.contains(tab) }) {
            layout.groups[index].tabs.append(tab)
            layout.groups[index].activeTab = tab
            return layout
        }
        guard let source = groups.firstIndex(where: { $0.tabs.contains(tab) }) else { return nil }
        if layout.groups[source].tabs == [tab] {
            layout.groups.swapAt(source, index)
            return layout
        }
        layout.groups[source].remove(tab)
        layout.groups[index].tabs.append(tab)
        layout.groups[index].activeTab = tab
        return layout
    }

    // MARK: Tabs from another window

    /// The place a tab dragged in from another window becomes in this one
    /// (product owner, 2026-11-08: "if I have a chat on my right display I need
    /// to be able to drag it and then pop it over to the other window"). The
    /// window's one Chat, Reader and Browser come in as themselves while this
    /// window's are not open, and as a side copy (`splitCopy`) while they
    /// are, so what this window already shows stays. A side pane from the
    /// other window comes in the same way, as the window place it copies.
    /// Every other place is itself.
    func arrivingPlace(for tab: StudioCenterTab) -> StudioCenterTab {
        let own: StudioCenterTab
        switch tab {
        case .secondaryChat: own = .chat
        case .secondaryReader: own = .reader
        case .secondaryBrowser: own = .browser
        default: own = tab
        }
        guard StudioCenterTab.windowPlaces.contains(own),
              groups.contains(where: { $0.openTabs.contains(own) }) else { return own }
        return own.splitCopy ?? own
    }

    /// The arrangement once `place`, come in from another window, is the tab
    /// of the pane at `index` at `position` in its strip (clamped; `.max` is
    /// the end) and shows there. A place that may stand in several panes gets
    /// a copy of its own there; any other moves there from wherever it is
    /// parked or open, and a pane it leaves with nothing open dissolves, its
    /// parked places going with it, as a tab dropped on a strip does
    /// (`StudioViewModel.moveCenterTab`). Nil when `index` is not a pane.
    func receiving(_ place: StudioCenterTab, inPaneAt index: Int, at position: Int) -> StudioCenterTabGroups? {
        guard groups.indices.contains(index) else { return nil }
        var layout = self
        var target = index
        if !place.canStandInSeveralPanes,
           !layout.groups[target].tabs.contains(place),
           let source = layout.groups.firstIndex(where: { $0.tabs.contains(place) }) {
            let sourceWasAlone = layout.groups[source].openTabs == [place]
            layout.groups[source].remove(place)
            if sourceWasAlone {
                let parked = layout.groups.remove(at: source).tabs
                if source < target { target -= 1 }
                layout.groups[target].tabs.append(contentsOf: parked)
            }
        }
        if !layout.groups[target].tabs.contains(place) { layout.groups[target].tabs.append(place) }
        var open = layout.groups[target].openTabs.filter { $0 != place }
        open.insert(place, at: max(0, min(position, open.count)))
        layout.groups[target].openTabs = open
        layout.groups[target].activeTab = place
        return layout
    }

    /// The arrangement with no pane showing one of `unoffered`, the panes of
    /// a feature this Mac does not show yet (`BetaFeatures`): such a pane
    /// shows its first other tab instead, preferring the Space, and a
    /// pane that holds nothing else is closed (its tabs rejoin the last pane
    /// through `reconciled`, behind what that pane shows). No strip offers one
    /// as a tab either. Nothing else moves, so the arrangement comes back as
    /// it was once the feature shows.
    func withoutShowing(_ unoffered: Set<StudioCenterTab>) -> StudioCenterTabGroups {
        guard groups.contains(where: { $0.openTabs.contains(where: unoffered.contains) }) else { return self }
        var layout = self
        for index in layout.groups.indices where unoffered.contains(layout.groups[index].activeTab) {
            let others = layout.groups[index].tabs.filter { !unoffered.contains($0) }
            if let shown = others.first(where: { $0 == .artifacts }) ?? others.first {
                layout.groups[index].activeTab = shown
            } else {
                layout.groups[index].tabs = []
            }
        }
        // Changing the active tab keeps its predecessor open. Remove hidden tabs from the
        // strip after choosing the replacement, including a Canvas restored from a saved layout.
        for index in layout.groups.indices {
            layout.groups[index].openTabs.removeAll(where: unoffered.contains)
        }
        return Self.reconciled(layout)
    }

    /// Restores the invariants no persisted, synced, or mutated value may
    /// break: every permanent tab appears exactly once (first appearance wins,
    /// missing tabs join the last group) — a copyable place once in each pane
    /// that has it (`StudioCenterTab.copyablePlaces`) — no group is empty, every group's
    /// active tab is one of its members, and there are at most
    /// `draggedGroupCount` groups (extras merge into the last, parked). Like the panel
    /// orders, this must run at every assignment, not just at load, or a partial
    /// synced value would permanently drop tabs.
    static func reconciled(_ raw: StudioCenterTabGroups) -> StudioCenterTabGroups {
        // Copied and mutated rather than rebuilt, so a group that survives
        // reconciliation keeps its `id`. Constructing a replacement here would
        // hand every pane a new identity on each assignment, which is exactly
        // the remount this identity exists to avoid.
        var groups = raw.groups.filter { !$0.tabs.isEmpty }
        while groups.count > draggedGroupCount {
            let extra = groups.removeLast()
            groups[draggedGroupCount - 1].tabs.append(contentsOf: extra.tabs)
        }
        var seen = Set<StudioCenterTab>()
        groups = groups.map { group in
            var group = group
            var inPane = Set<StudioCenterTab>()
            group.tabs = group.tabs.filter { tab in
                guard inPane.insert(tab).inserted else { return false }
                return seen.insert(tab).inserted || tab.canStandInSeveralPanes
            }
            return group
        }
        groups.removeAll { $0.tabs.isEmpty }
        if groups.isEmpty { groups = [Group(tabs: [], activeTab: .reader)] }
        for tab in StudioCenterTab.permanentTabs where !seen.contains(tab) {
            groups[groups.count - 1].tabs.append(tab)
        }
        return StudioCenterTabGroups(groups: groups.map { group in
            var group = group
            if !group.tabs.contains(group.activeTab) {
                group.activeTab = group.tabs.first ?? .reader
            }
            return group
        })
    }

    /// The synced on-disk shape.
    var persistedRepresentation: [String] { representation(leavingOut: StudioCenterTab.transientTabs) }

    /// The same shape with the side panes in it, for a restart, which puts
    /// back what they showed too (`StudioWindowContent.layout`).
    var restartRepresentation: [String] { representation(leavingOut: StudioCenterTab.tabsNotRestarted) }

    /// The panes `restartRepresentation` holds: one with nothing to open again is left out.
    var restartedGroups: [Group] {
        groups.filter { !$0.tabs.allSatisfy(StudioCenterTab.tabsNotRestarted.contains) }
    }

    private func representation(leavingOut left: Set<StudioCenterTab>) -> [String] {
        groups.compactMap { group in
            // A dragged comparison chat is transient. Persisting its slot
            // without its live manager/session would reopen an empty mystery
            // pane on the next launch or another Mac.
            let tabs = group.tabs.filter { !left.contains($0) }
            guard !tabs.isEmpty else { return nil }
            let active = tabs.contains(group.activeTab) ? group.activeTab : tabs[0]
            let open = Set(group.openTabs)
            return tabs
                .map { tab in
                    if tab == active { return tab.rawValue + "*" }
                    return open.contains(tab) ? tab.rawValue + "+" : tab.rawValue
                }
                .joined(separator: "|")
        }
    }

    /// The same panes under the identities `ids`, in order, when there is one for each.
    func identified(by ids: [UUID]) -> StudioCenterTabGroups {
        guard ids.count == groups.count else { return self }
        var layout = self
        for (index, id) in ids.enumerated() { layout.groups[index].id = id }
        return layout
    }

    /// What a saved layout called the Notebooks home before it went.
    private static let retiredHomeTabNames: Set<String> = ["notebooks", "projects"]

    static func fromPersisted(
        _ raw: [String], leavingOut left: Set<StudioCenterTab> = StudioCenterTab.transientTabs
    ) -> StudioCenterTabGroups? {
        guard !raw.isEmpty else { return nil }
        let groups: [Group] = raw.map { line in
            var active: StudioCenterTab?
            var tabs: [StudioCenterTab] = []
            var open: [StudioCenterTab] = []
            for token in line.split(separator: "|") {
                var name = String(token)
                let isActive = name.hasSuffix("*")
                let isOpen = name.hasSuffix("+")
                if isActive || isOpen { name.removeLast() }
                // The Notebooks home is gone: a layout that still names it
                // shows the Space in its place, which is where every notebook
                // is listed. The one place the retired names are read.
                if Self.retiredHomeTabNames.contains(name) {
                    name = StudioCenterTab.artifacts.rawValue
                }
                guard let tab = StudioCenterTab(rawValue: name), !left.contains(tab) else { continue }
                tabs.append(tab)
                if isActive { active = tab }
                if isActive || isOpen { open.append(tab) }
            }
            return Group(tabs: tabs, activeTab: active ?? tabs.first ?? .reader, openTabs: open)
        }
        return reconciled(StudioCenterTabGroups(groups: groups))
    }
}

// MARK: - Per-window workspace state

/// One web page opened from a Deep Research citation before the learner has
/// chosen to save it. It is presentation state, not a library record: keeping
/// it out of `StudioViewModel.articles` prevents a click from masquerading as
/// persistence or appearing in Sources before the explicit Add action succeeds.
struct StudioExternalReaderPage: Codable, Equatable, Identifiable {
    let url: URL
    let title: String

    var id: String { SourceDiscovery.normalizedURL(url.absoluteString) }

    var article: StudioArticle {
        var article = StudioArticle(
            url: url.absoluteString,
            title: title,
            sourceType: StudioViewModel.detectSourceType(url: url.absoluteString),
            discoveryOrigin: .manual,
            id: "external-reader:\(id)"
        )
        article.domain = url.host ?? url.absoluteString
        article.normalizedURL = id
        return article
    }
}

/// One view choice a window keeps for itself, in the shape its preference
/// stores: a list or grid, a sort, a fold, a column's width
/// (`StudioWindowState.viewChoices`).
enum WindowViewChoice: Codable, Equatable {
    case bool(Bool)
    case int(Int)
    case double(Double)
    case string(String)
    /// The choice cleared: an optional preference set to nil.
    case absent

    /// The choice for a preference's stored object, or nil for a shape a
    /// window does not keep (a list, a dictionary, data).
    init?(object: Any?) {
        switch object {
        case nil: self = .absent
        case let text as String: self = .string(text)
        case let number as NSNumber:
            if CFGetTypeID(number) == CFBooleanGetTypeID() {
                self = .bool(number.boolValue)
            } else if CFNumberIsFloatType(number) {
                self = .double(number.doubleValue)
            } else {
                self = .int(number.intValue)
            }
        default: return nil
        }
    }

    /// The object as the defaults would hand it back, so a preference's own
    /// decoding reads a window's choice exactly as it reads the stored one.
    var object: Any? {
        switch self {
        case let .bool(value): NSNumber(value: value)
        case let .int(value): NSNumber(value: value)
        case let .double(value): NSNumber(value: value)
        case let .string(value): value
        case .absent: nil
        }
    }
}

/// Presentation state that belongs to one macOS Studio window.
///
/// The source catalog, storage actor, sync engine, imports, and AI workflows remain
/// app-wide on `StudioViewModel`. Pane arrangement and side-panel visibility are
/// scene state: changing one monitor's workspace must not rearrange another.
@Observable
@MainActor
final class StudioWindowState: Identifiable {
    struct Snapshot: Codable, Equatable {
        var centerTabGroups: [String]
        var navigationRailVisible: Bool
        /// Whether the window's Space sidebar is folded
        /// (`StudioWindowState.spaceSidebarHidden`). Absent in records saved
        /// before each window kept its own, which decode as folded with the
        /// navigation sidebar: the two are one choice.
        var spaceSidebarHidden: Bool? = nil
        /// The view choices the window made for itself, by preference name
        /// (`StudioWindowState.viewChoices`). Scene-only; absent in older
        /// records, whose window opens with this Mac's last choices.
        var viewChoices: [String: WindowViewChoice]? = nil
        /// The notebook the window holds, without its moments
        /// (`NotebookWorkspace.persisted`). Scene-only: it rides the scene
        /// storage, the last session and named workspaces, and never a
        /// template key. Absent in records saved without it, which decode
        /// as a window holding no notebook.
        var notebook: NotebookWorkspace? = nil
        /// The chat the window last had open in each notebook it held, by
        /// Notebook id (`StudioWindowState.notebookChats`). Scene-only, like
        /// `notebook`; absent in older records.
        var notebookChats: [String: String]? = nil
    }

    static let sceneStorageKey = "studio.window.workspace.v1"

    let id: UUID
    var persistenceRevision = 0

    var centerTabGroups: StudioCenterTabGroups {
        didSet {
            // A pane of a feature this Mac does not show yet never comes on
            // screen, by whatever route: a restored or synced layout, a
            // template, or a call that slipped past its entry point.
            let reconciled = StudioCenterTabGroups.reconciled(centerTabGroups)
                .withoutShowing(BetaFeatures.unofferedCenterTabs)
            if reconciled != centerTabGroups || !reconciled.hasSameOpenTabs(as: centerTabGroups) {
                centerTabGroups = reconciled
                return
            }
            noteReaderCover(from: oldValue)
            noteFullScreenPane(from: oldValue)
            settleSideSpaces()
            noteSpaceInFront()
            recordPersistentChange {
                Preferences.set(reconciled.persistedRepresentation, for: Prefs.Studio.centerTabGroups)
            }
        }
    }

    /// The tabs of each place that has had more than one (`StudioPageTabs`).
    var pageTabs: [StudioPageTabs] = []
    /// What each Pages and Sites pane last showed, as it says itself.
    var artifactPages: [StudioPageTabs.Key: StudioArtifactPage] = [:]
    /// What a Pages or Sites pane is asked to show: a tab of it came to the
    /// front. The pane takes it away again.
    var pageAsks: [StudioPageTabs.Key: StudioArtifactPage] = [:]
    /// The Space's place while it waits behind a Pages pane that shows another.
    var spaceBehind: StudioSpaceBehind?

    /// Where the Space stands in each pane that has one of its own: with the
    /// Space open in several panes, all but one, which stands on the window's
    /// `spaceDestinationKey`. Read through `spaceStay(in:)`.
    var sideSpaces: [UUID: StudioSideSpace] = [:]
    /// The pane whose Space stands on the window's own place.
    @ObservationIgnored private var ownSpacePane: UUID?

    /// Keeps one open Space, and no more, on the window's own place, by
    /// whatever route the panes changed.
    func settleSideSpaces() {
        let open = centerTabGroups.groups.filter { $0.openTabs.contains(.artifacts) }.map(\.id)
        var spaces = sideSpaces.filter { open.contains($0.key) }
        let own = open.filter { spaces[$0] == nil }
        let keeper = own.first { $0 == ownSpacePane } ?? own.first
        for pane in own where pane != keeper { spaces[pane] = StudioSideSpace() }
        if let keeper { ownSpacePane = keeper }
        if spaces != sideSpaces { sideSpaces = spaces }
    }

    /// The Space is on screen again, and on its own place, unless it was asked
    /// for at another.
    private func noteSpaceInFront() {
        guard let held = spaceBehind, showsOwnSpace else { return }
        spaceBehind = nil
        if spaceDestinationKey == held.over { returnToOwnSpace(held.key, visitID: held.visitID) }
    }

    /// What the Reader covered when it took a pane that showed something else:
    /// the Library a row was clicked in, the Space, Pages. Once the Reader has
    /// no source of its own to go back to, its ‹ shows that surface again
    /// (`returnFromReaderCover`), as a notebook's Reader gives its document
    /// slot back.
    struct ReaderCover: Equatable {
        /// The pane the Reader took, by `Group.id`.
        let groupID: UUID
        let tab: StudioCenterTab
        /// The Reader's history depth when it took the pane: a source opened
        /// since is the page before, and below this depth the way back is the
        /// surface rather than whatever was read before.
        fileprivate(set) var backDepth: Int
    }
    private(set) var readerCover: ReaderCover?

    /// Keeps `readerCover` in step with the panes: a Reader becoming a pane's
    /// active tab over another surface records it; the Reader leaving that
    /// pane forgets it. A pane the Reader opened in fresh covered nothing.
    private func noteReaderCover(from old: StudioCenterTabGroups) {
        guard let group = centerTabGroups.groups.first(where: { $0.activeTab == .reader }) else {
            if readerCover != nil { readerCover = nil }
            return
        }
        if readerCover?.groupID == group.id { return }
        guard let before = old.groups.first(where: { $0.id == group.id }),
              before.activeTab != .reader else {
            if readerCover != nil { readerCover = nil }
            return
        }
        readerCover = ReaderCover(
            groupID: group.id,
            tab: before.activeTab,
            backDepth: readerBackVisits.count
        )
    }

    /// The pane, by `Group.id`, drawn alone across the window: Full Screen
    /// from the Reader's header (product owner, 2026-11-11: "a nice way to
    /// quickly go into full screen mode for the reader"). Every other pane and
    /// Home's sidebar step aside, and the window goes full screen with it
    /// (`StudioPaneFullScreenWindowBridge`); the icon strip stays, as it
    /// always does. Presentation, absent from `Snapshot`: pane identities are
    /// new after a relaunch.
    var fullScreenGroupID: UUID?

    /// The pane drawn alone, while it is still one of this window's panes.
    var fullScreenGroup: StudioCenterTabGroups.Group? {
        guard let fullScreenGroupID else { return nil }
        return centerTabGroups.groups.first { $0.id == fullScreenGroupID }
    }

    /// The panes on screen: the full-screen one alone, else every pane.
    var drawnCenterGroups: [StudioCenterTabGroups.Group] {
        fullScreenGroup.map { [$0] } ?? centerTabGroups.groups
    }

    /// Full Screen's button and ⇧⌘↩: the pane `groupID` alone across the
    /// window, or every pane back.
    func toggleFullScreen(ofGroup groupID: UUID) {
        fullScreenGroupID = fullScreenGroupID == groupID ? nil : groupID
    }

    /// Full screen ends when the panes it hid change underneath it — a pane
    /// opened or closed, something opened in a hidden one — or its own pane
    /// goes, so nothing the learner asked for opens where they cannot see it.
    /// Compared by what each hidden pane shows — its identity, its tab in
    /// front and its open tabs — not by its parked tabs, which reconciling a
    /// layout appends to without anything coming on screen.
    private func noteFullScreenPane(from old: StudioCenterTabGroups) {
        guard let id = fullScreenGroupID else { return }
        let others = { (layout: StudioCenterTabGroups) in
            layout.groups.filter { $0.id != id }.map { group in
                [group.id.uuidString, group.activeTab.rawValue] + group.openTabs.map(\.rawValue)
            }
        }
        if fullScreenGroup == nil || others(centerTabGroups) != others(old) {
            fullScreenGroupID = nil
        }
    }

    /// Whether the Reader's ‹ goes back to the surface it covered: it still
    /// shows in that pane and has read nothing since it took it.
    var readerBackReturnsToCover: Bool {
        guard let readerCover else { return false }
        return readerBackVisits.count <= readerCover.backDepth
    }

    /// The Reader's ‹ over a covered surface: the pane shows that surface
    /// again. False when the surface has left the
    /// pane meanwhile, for the caller to bring it on screen the ordinary way.
    @discardableResult
    func returnFromReaderCover() -> Bool {
        guard let readerCover else { return false }
        var layout = centerTabGroups
        guard let index = layout.groups.firstIndex(where: { $0.id == readerCover.groupID }),
              layout.groups[index].activeTab == .reader,
              layout.groups[index].tabs.contains(readerCover.tab) else {
            self.readerCover = nil
            return false
        }
        layout.groups[index].activeTab = readerCover.tab
        centerTabGroups = layout
        return true
    }

    var navigationRailVisible: Bool {
        didSet {
            recordPersistentChange {
                Preferences.set(
                    navigationRailVisible,
                    for: Prefs.Studio.navigationRailVisible
                )
            }
        }
    }

    /// Whether this window's Space sidebar is folded: the sidebar beside the
    /// Space's lists, a page, a canvas and the courses. This window's own, as
    /// its panes are: folding it here leaves every other window as it was
    /// (product owner, 2026-11-12: "when I click like the expand sidebar thing
    /// on the right window, it also does stuff on the left window ... Those
    /// two windows have to be independent"). The last window changed is the
    /// template a brand-new window opens with (`space.sidebarHidden`).
    var spaceSidebarHidden: Bool {
        didSet {
            guard spaceSidebarHidden != oldValue else { return }
            recordPersistentChange {
                Preferences.set(spaceSidebarHidden, for: Prefs.Space.sidebarHidden)
            }
        }
    }

    /// The view choices this window made for itself, by preference name: the
    /// Space's list or grid and its sort, a folded section, a column's width,
    /// the layout of a reader. A view reads and writes one with
    /// `@WindowStorage`. A choice made here changes this window only (product
    /// owner, 2026-11-12: "Those two windows have to be independent"); the
    /// preference keeps the last choice made in any window, which is what a
    /// window that has made none of its own opens with.
    var viewChoices: [String: WindowViewChoice] = [:] {
        didSet {
            guard viewChoices != oldValue else { return }
            recordSceneOnlyChange()
        }
    }

    /// What each preference held when this window first read it, for a choice
    /// the window has not made: a later choice in another window must not
    /// reach this one, so the first reading stands. Not observed and not
    /// saved; `NSNull` stands for nothing stored.
    @ObservationIgnored private var openingViewChoices: [String: Any] = [:]

    /// The stored object of this window's choice for a preference: its own,
    /// or what the preference held (`template`) when the window first asked.
    func viewChoiceObject(named name: String, template: () -> Any?) -> Any? {
        if let choice = viewChoices[name] { return choice.object }
        if let opened = openingViewChoices[name] { return opened is NSNull ? nil : opened }
        let object = template()
        openingViewChoices[name] = object ?? NSNull()
        return object
    }

    /// Records a choice made in this window.
    func setViewChoice(_ object: Any?, named name: String) {
        guard let choice = WindowViewChoice(object: object) else {
            assertionFailure("\(name) has no shape a window keeps")
            return
        }
        if viewChoices[name] != choice { viewChoices[name] = choice }
    }

    /// Takes a preference written for every window rather than in one: a
    /// setting changed over MCP. Only a window that has read the preference
    /// holds a value to replace; any other reads the new one when it first
    /// asks.
    func adoptViewChoice(_ object: Any?, named name: String) {
        guard viewChoices[name] != nil || openingViewChoices[name] != nil,
              let choice = WindowViewChoice(object: object) else { return }
        if viewChoices[name] != choice { viewChoices[name] = choice }
    }

    /// Whether this window shows the sidebar beside the icon strip: the
    /// learner's choice. The strip itself is always drawn (product owner,
    /// 2026-10-12: "should never be hidden"); this folds Home's sidebar.
    var showsNavigationRail: Bool { navigationRailVisible }

    /// Whether this window draws that sidebar now: as `showsNavigationRail`
    /// says, unless a memory review has the window and the learner has not
    /// asked for the sidebar beside it.
    var drawsNavigationRail: Bool {
        showsNavigationRail && fullScreenGroupID == nil
            && (memoryReviewFocus == nil || memoryReviewFocusShowsSidebar)
    }

    /// The sidebar toggle, and View ▸ Show or Hide Navigation Sidebar. A
    /// sidebar stepping aside for a memory review comes back on asking: it
    /// shows beside the review, which runs on until a row in it is picked.
    func setNavigationRailShown(_ shown: Bool) {
        if memoryReviewFocus != nil, memoryReviewFocusShowsSidebar != shown { memoryReviewFocusShowsSidebar = shown }
        if navigationRailVisible != shown { navigationRailVisible = shown }
    }

    /// Whether the window is on a place that has the window's card to itself
    /// (the Library, Memory, the Canvas, the Atlas, Plugins): no notebook, no
    /// Space, and a pane on a place with no sidebar of its own
    /// (`ShellPlace.sidebar` nil).
    var isOnPlaceOfItsOwn: Bool {
        guard notebook == nil, !showsSpace else { return false }
        return centerTabGroups.groups.contains { ShellPlaces.descriptor(for: $0.activeTab).sidebar == nil }
    }

    /// Whether the sidebar toggle reads as shown: the sidebar it folds here is
    /// on screen. In a notebook that is the Sources column; on a place of its
    /// own, Home's sidebar beside it; elsewhere, Home's sidebar and the
    /// Space's together.
    var sidebarToggleReadsShown: Bool {
        if let notebook { return !notebook.sourcesCollapsed }
        if isOnPlaceOfItsOwn { return drawsNavigationRail }
        return drawsNavigationRail && !spaceSidebarHidden
    }

    /// The sidebar toggle pressed, from its button, ⌃⌘S or the View menu.
    /// In a notebook it folds or shows the Sources column. Everywhere else it
    /// is one choice: Home's sidebar and the Space's fold and come back
    /// together, wherever it was pressed, so moving between Home, the Space
    /// and a place of its own never makes the sidebar appear or vanish
    /// (product owner, 2026-10-26: "when I click memory, the left sidebar
    /// disappears randomly ... get rid of that"; product owner, 2026-11-07, of the Space:
    /// "randomly that like left chats bar disappears, which kind of looks
    /// weird"). Never the icon strip, and never another window's sidebar.
    func setSidebarShownFromToggle(_ shown: Bool) {
        // A sidebar asked for in full screen is the learner leaving it: the
        // panes come back with the sidebar.
        if shown, fullScreenGroupID != nil { fullScreenGroupID = nil }
        // A notebook's one sidebar beside the icon strip is its Sources
        // column; folded, it leaves the window rather than leaving a second
        // strip (product owner, 2026-10-17).
        if notebook != nil {
            notebook?.sourcesCollapsed = !shown
            if !shown { notebook?.sourcesExpanded = false }
            return
        }
        setNavigationRailShown(shown)
        spaceSidebarHidden = !shown
    }

    /// Whether the Space — its lists, the Courses list drawn beside its
    /// sidebar, or the global Pages and Sites with a page open — is in this
    /// window's leading pane, the one pane a sidebar stands beside
    /// (`allowsSpaceSidebar`). A notebook's own Pages keep their list inside its
    /// columns, and a course's page has no Space sidebar.
    var showsSpace: Bool {
        guard notebook == nil, let leading = leadingCenterGroup else { return false }
        return showsSpaceSidebar(beside: leading.activeTab)
    }

    /// The pane at the window's leading edge: the full-screen one, else the
    /// first. The one pane a sidebar may stand beside.
    var leadingCenterGroup: StudioCenterTabGroups.Group? {
        fullScreenGroup ?? centerTabGroups.groups.first
    }

    /// Whether a Space sidebar may draw in a pane: one sidebar a window, at
    /// its leading edge (product owner, 2026-12-09: "1 sidebar max"). Only in
    /// the leading pane, and never while Home's sidebar or a notebook's
    /// Sources is the window's sidebar. A page, a canvas or a list in any
    /// other pane is drawn without one.
    func allowsSpaceSidebar(inLeadingPane isLeading: Bool) -> Bool {
        isLeading && notebook == nil && !showsHomeSidebar
    }

    /// Whether `tab`, in front of a pane, draws the Space's sidebar: a place
    /// the registry puts beside it (`ShellPlace.sidebar`), unless the pane is
    /// on one thing of its own that has no Space sidebar — a notebook's own
    /// Pages, or one course's page.
    private func showsSpaceSidebar(beside tab: StudioCenterTab) -> Bool {
        guard ShellPlaces.descriptor(for: tab).sidebar == .space else { return false }
        switch tab {
        case .notepad: return artifactCanvasNotebookID == nil
        case .courses: return coursePageID == nil
        default: return true
        }
    }

    /// Whether this window is on Home, the window with no place of its own:
    /// no notebook, no Space, and none of the places that have the window's
    /// card to themselves (`ShellPlace.sidebar` nil) — the Library, the
    /// Canvas, the Atlas and Memory. Chats, the Reader and the rest of what
    /// the learner opens from the Space are Home's. There is no Notebooks home
    /// page.
    var isOnHome: Bool {
        guard notebook == nil, !showsSpace else { return false }
        return !centerTabGroups.groups.contains { ShellPlaces.descriptor(for: $0.activeTab).sidebar == nil }
    }

    /// Whether Home's sidebar — New chat, the notebooks and the chats, as
    /// Codex's Home draws its projects — shows beside the icon rail
    /// (product owner, 2026-10-07: "similar to codex; some stuff should then be
    /// moved into home ... that is where all the notebooks are"). The rail
    /// is the 52-point icon strip everywhere; this second sidebar is Home's,
    /// as the Space's is the Space's.
    /// It shows beside a place of its own too, as the one sidebar choice says.
    var showsHomeSidebar: Bool {
        showsNavigationRail && (isOnHome || isOnPlaceOfItsOwn)
    }

    /// Transient presentation belongs to the window too. It is deliberately not
    /// included in `Snapshot`, so relaunch never restores a half-open mode.
    /// Never set to true: the Mac has no voice workspace that takes the center.
    var isVoiceWorkspacePresented = false
    /// The memory review this window is giving itself over to, if any.
    ///
    /// Today's review is fifteen minutes of retrieval, and retrieval is what
    /// goes first when something else is one click away. While this is set the
    /// window shows the review and nothing else: no navigation rail, no
    /// Sources, no other center tab. It is presentation, not layout — the rail
    /// and panel state underneath are untouched and come straight back when the
    /// review is left — and like voice it is deliberately absent from
    /// `Snapshot`, so relaunch never reopens a half-finished review as a
    /// takeover.
    ///
    /// The review the Memory pane's Start Review gives the window to is a card
    /// review (`MemoryCardSessionView`); a day's review chat is focused the
    /// other way only by code that names one (docs/memory-design.md, "The card
    /// review").
    ///
    /// The rail comes back beside the review only when the learner asks with
    /// its toggle (`memoryReviewFocusShowsSidebar`); each review starts with
    /// the window to itself.
    var memoryReviewFocus: MemoryReviewFocus? {
        didSet {
            guard memoryReviewFocus?.id != oldValue?.id else { return }
            if memoryReviewFocusShowsSidebar { memoryReviewFocusShowsSidebar = false }
        }
    }
    /// Whether the learner brought the sidebar back beside the focused
    /// review (`setNavigationRailShown`). A row picked in it is the learner
    /// leaving the review, as any other surface asked for is
    /// (`memoryReviewFocusYields`).
    var memoryReviewFocusShowsSidebar = false
    /// The focused review's id: the day's chat, or the card sitting's key.
    /// Setting an id focuses that chat; nil leaves the focus.
    var memoryReviewFocusSessionID: String? {
        get { memoryReviewFocus?.id }
        set { memoryReviewFocus = newValue.map(MemoryReviewFocus.chat) }
    }
    /// The card review this window is given over to, if any.
    var memoryCardSession: MemoryCardSessionModel? {
        guard case .cards(let session) = memoryReviewFocus else { return nil }
        return session
    }

    /// Whether a request for `tab` leaves the focused review. A chat review
    /// stays for its own chat; a card review is all the window shows, so a
    /// request for any surface, Chat included, is the learner going — except
    /// the Reader a card's source opened beside it: a link followed in that
    /// Reader stays in it, as the chip promised ("without ending it").
    func memoryReviewFocusYields(to tab: StudioCenterTab) -> Bool {
        switch memoryReviewFocus {
        case .chat: return tab != .chat
        case .cards(let session): return !(tab == .reader && session.besideSourceID != nil)
        case nil: return false
        }
    }
    /// What this window's Memory pane shows: the notebooks it counts and
    /// deals, and its section. The entry point and the pane's scope control
    /// set them. Reopening To Check resumes its scope. Presentation, like the
    /// focus: absent from `Snapshot`, so a relaunched pane starts on every
    /// notebook's review.
    var memoryPaneScope: MemoryReviewScope = .allNotebooks
    /// Think first's ask before Find directions, in the window it was asked
    /// from (`StudioViewModel.requestDirectionSearch`): "What would you try?",
    /// the search waiting on the answer or Skip. Presentation, absent from
    /// `Snapshot`.
    var pendingDirectionTake: DirectionTakeRequest?
    var memoryPaneSection: MemoryPaneSection = .review
    /// The card To Check selects and scrolls to once it lists it: the one a
    /// chat's saved cards were opened at (`openChatSavedCard`). To Check
    /// clears it when it takes it, or once it has read its cards without it.
    var memoryPaneFocusCardID: String?
    /// To Check resumes per scope when its view is recreated in this window.
    var memoryToCheckQueues: [MemoryReviewScope: MemoryToCheckQueue] = [:]
    /// Decisions flushed during close must finish before a new pane reads.
    @ObservationIgnored var memoryToCheckWrites: [UUID: Task<Void, Never>] = [:]
    /// The learner writing cards for sources, one at a time, beside the
    /// Reader (`StudioViewModel.requestWriteCards`): while set, the Memory
    /// pane shows the card being written instead of its sections.
    /// Presentation, absent from `Snapshot`.
    var cardWriting: CardWritingSession?
    var isDockedReaderImmersive = false
    /// Whether this window's Reader shows its highlights list beside the source.
    var readerNotesListVisible = false
    /// Whether the Clip tool is on in a PDF of this window, so its ⋯ menu's
    /// item reads Stop Clipping (`ReaderClipTool`).
    var readerClipToolIsOn = false
    /// The source or group this window's previous-chats list is narrowed to.
    var reviewSessionFilter: ReviewSessionFilter?
    /// Navigation requests by source, counted in this window alone: a source
    /// row clicked again here starts this Reader over, and leaves the same
    /// source open in another window where it was.
    var readerNavigationRevisions: [String: UInt] = [:]
    /// The text selected in this window's Reader, if any: what ⇧⌘K pressed
    /// here asks about. Read imperatively, so not observed.
    @ObservationIgnored var activeReaderSelection: ReaderChatSelection?
    /// The pictures each web reader in this window last reported inside its
    /// selection, by source ID. Readers report their words through a text
    /// binding that re-reports on every change; keeping the pictures here
    /// lets that text-only report keep them rather than clear them.
    @ObservationIgnored var readerSelectionImages: [String: [ReaderSelectionImage]] = [:]
    /// Whether this window's chat is showing in its own pop-out window. The
    /// rail highlights the chat's row while the chat is on screen somewhere,
    /// and the pop-out shows it even when the docked Chat tab is hidden
    /// behind the Space or a notebook.
    var isChatPoppedOut = false
    /// A cited web page being inspected before it enters the library. This is
    /// deliberately absent from `Snapshot`, so reopening the app never revives
    /// an unsaved page or implies that it was imported.
    var externalReaderPage: StudioExternalReaderPage?
    /// The pane, by `Group.id`, the learner last clicked in: where a sidebar
    /// click opens what is not open yet (`StudioCenterTabGroups.activating`).
    /// Not observed, since nothing on screen draws from it, and not in
    /// `Snapshot`: pane identities are new after a relaunch.
    @ObservationIgnored var focusedGroupID: UUID?
    /// The sources this window's readers are displaying right now. Each docked
    /// reader registers what it shows while it is mounted, so work that asks
    /// whether a source is on screen here (a chat's routing, card drafting, a
    /// mnemonic reading) can tell. Presentation, so not in `Snapshot`.
    var readerSourceIDsOnScreen: Set<String> = []
    /// What each docked Reader shows, by the Reader's own key.
    @ObservationIgnored private var sourceByReaderOnScreen: [UUID: String] = [:]

    /// A Reader shows another source, or none once it is gone or behind a tab.
    /// Kept per Reader: a source moved to another pane, or opened in a second
    /// Reader, arrives in the new one before the old one leaves, and the old
    /// one's leaving must not take it off the record (the strip's speaker went
    /// with it).
    func reader(_ key: UUID, shows sourceID: String?) {
        let previous = sourceByReaderOnScreen[key]
        guard previous != sourceID else { return }
        sourceByReaderOnScreen[key] = sourceID
        if let sourceID { readerSourceIDsOnScreen.insert(sourceID) }
        if let previous, !sourceByReaderOnScreen.values.contains(previous) {
            readerSourceIDsOnScreen.remove(previous)
        }
    }
    /// The linked pages (Docs, Sites, animations) this window's panes are
    /// showing right now, by artifact id; each `LinkedDocView` registers what
    /// it shows while mounted. A walkthrough step that shows an animation on
    /// screen here points the pane at the step and draws no card of its own.
    var linkedArtifactIDsOnScreen: Set<String> = []
    /// A concept card this window's Concepts is asked to show alone, one at
    /// a time (`ConceptViewer`): a card opened from a link, a chat or a
    /// toast, or a close-up just drawn (`StudioViewModel.showConceptCard`).
    /// The Space turns to Concepts for it, and Concepts takes it and clears
    /// it. Presentation, so not in `Snapshot`.
    var conceptViewerNextCardID: String?
    /// The slide a deck is asked to show: a link or a chat opened a concept card
    /// that is in it (`StudioViewModel.showConceptCard`). The deck's page takes
    /// it and clears it. Presentation, so not in `Snapshot`.
    var deckSlideAsk: DeckSlideAsk?

    struct DeckSlideAsk: Equatable {
        let deckID: String
        let slideID: String
        /// Asked for by a quiz (`SlideQuiz`): its speaker notes stay out of sight.
        var isQuiz = false
        /// False when the learner is typing in this window, in a chat that asked for the slide.
        var takesKeys = true
    }
    /// The slide this window's deck page shows, for its tab dragged to another
    /// window to open there at the same one. No view draws from it.
    @ObservationIgnored var deckSlideShown: DeckSlideAsk?
    /// A picture the Space's Images is asked to open: one dropped on a pane.
    /// Images takes it and clears it. Presentation, so not in `Snapshot`.
    var imageAsk: String?
    /// The Page, Site or animation each Pages, Sites or Space view in this
    /// window shows right now, by the view (`ArtifactCanvas`'s own key), with
    /// the pane it stands in (`StudioCenterTabGroups.Group.id`). Each canvas
    /// registers its page while it is on screen and showing one, and drops it
    /// when it shows its index, is hidden behind another tab of its pane
    /// (`StudioKeptPaneTabs`) or goes. Keyed by view, not pane, because a pane
    /// keeps a hidden Pages view mounted behind its Space. A Pages pane split
    /// in two shows two pages, so the window's one `openArtifactID` cannot say
    /// both. Every message from a chat in any window carries them
    /// (`ChatOpenPanes.openOnScreen`). Observed, for the chip over the chat's
    /// composer; it changes only when a page is opened. Presentation, so not
    /// in `Snapshot`.
    var artifactsOnScreen: [UUID: ArtifactOnScreen] = [:]

    /// One page an `ArtifactCanvas` shows, and the pane it stands in; nil
    /// for a canvas in no pane of the window's groups.
    struct ArtifactOnScreen: Equatable {
        var pane: UUID?
        var artifactID: String
    }
    #if os(macOS)
    /// The chat whose walkthrough is playing in this window: a click on a
    /// panel in the Reader answers that chat's Find it card. Its cards stay
    /// above its own transcript. Presentation, so not in `Snapshot`.
    var walkthroughDeckManager: ReviewSessionManager?
    #endif
    /// Where each Reader on screen stands in its source — "page 3 of 15",
    /// "chapter 2 of 9" — keyed by source id, as its toolbar says it. Read by
    /// the chat's `list_open_panes`, since "figure 2D" is usually on the page
    /// in front of the learner. Not observed: it changes on every page turn
    /// and no view renders from it.
    @ObservationIgnored var readerPositionsOnScreen: [String: String] = [:]
    /// The flashcard this window's Memory pane (To Check) has in front of
    /// the learner, registered by the pane while it is mounted and cleared
    /// when it goes. Every message sent from a chat beside it carries the
    /// card (`ChatContextAdditions.cardFraming`) and `list_open_panes` says
    /// it. Observed, for the chip over the chat's composer that shows it;
    /// it changes once per card dealt. Presentation, so not in `Snapshot`.
    var memoryCardOnScreen: ChatContextAdditions.CardOnScreen?
    /// Every card this window's To Check pane still has waiting, in front or
    /// not, registered by the pane while it is mounted. A chat that moved on
    /// to another card can still put a picture on one of these
    /// (`holdPicturesOnCardToCheck`). Not observed: no view renders from it.
    @ObservationIgnored var memoryCardsWaitingIDs: Set<String> = []
    /// Pictures put on a card to check from outside the pane, by card id: the
    /// chat beside it, through `update_card`, on the learner's word ("can you
    /// add it to the card?"). Like a drawn picture they are held with the card
    /// until it is decided: a Keep carries them, a Skip drops them, and nothing
    /// is written before. Presentation, so not in `Snapshot`.
    var memoryCardPictures: [String: MemoryCardPictures] = [:]

    /// The pictures held for one card: a nil face keeps the card's own.
    struct MemoryCardPictures: Equatable {
        var front: [MemoryCardImage]?
        var back: [MemoryCardImage]?
    }
    /// Where each video Reader on screen stands — the playhead, and whether
    /// the player is playing — keyed by source id, registered by the Reader
    /// while it is mounted. Every message sent beside it carries the moment
    /// (`ChatContextAdditions.VideoMoment`), and `list_open_panes` says it.
    /// Not observed: it changes every second while a video plays, and no view
    /// renders from it.
    @ObservationIgnored var videoPlayheadsOnScreen: [String: ChatOpenPanes.VideoPlayhead] = [:]
    /// The talk or recording whose slides the Reader opens on, once it shows
    /// that source; the Reader takes it away again.
    var slideDeckToOpen: SlideDeckRequest?
    /// The slide of a talk this window's Reader shows large (`SlideDeckBrowser`, which takes it away
    /// again), for an assistant to go on from. No view draws from it.
    @ObservationIgnored var talkSlideShown: TalkSlideShown?
    /// The slide every open deck stands on, by the view that shows it, also in
    /// a Reader behind another tab: what Back and a restart open it on again.
    @ObservationIgnored var slidesOpen: [UUID: SlideDeckRequest] = [:]

    func slideOpen(of sourceID: String) -> SlideDeckRequest? {
        slidesOpen.values.first { $0.sourceID == sourceID }
    }

    /// Small marks of how a view stands (its scroll, its search, the slide it
    /// is on), each under a key of its own, for a restart to put back
    /// (`StudioWindowContent.marks`). Views write them; none draws from them.
    @ObservationIgnored private(set) var viewMarks: [String: String] = [:]
    /// The marks of the last run that no view has taken up yet.
    @ObservationIgnored private var resumedMarks: [String: String] = [:]
    /// Counts the restarts put back in this window, so a view already on
    /// screen looks for its mark then.
    private(set) var resumeRevision = 0
    private static let viewMarkLimit = 200

    func noteViewMark(_ key: String, _ value: String?) {
        if value != nil, viewMarks.count >= Self.viewMarkLimit, viewMarks[key] == nil { viewMarks.removeAll() }
        viewMarks[key] = value
    }

    /// The mark the last run left under `key`, once, when `fits` accepts it.
    func takeResumedMark(_ key: String, where fits: (String) -> Bool = { _ in true }) -> String? {
        guard let value = resumedMarks[key], fits(value) else { return nil }
        resumedMarks[key] = nil
        return value
    }

    static func chatScrollMark(of sessionID: String) -> String { "chat:\(sessionID)" }

    /// The view this mark is of opens again as it was left (Back).
    private func returnToMark(_ key: String) {
        if let mark = viewMarks[key] { resumedMarks[key] = mark }
    }

    func resumeMarks(_ marks: [String: String]) {
        resumedMarks = marks
        resumeRevision += 1
    }

    /// This run's marks, over those of the last one that no view took up.
    var marksForRestart: [String: String] { resumedMarks.merging(viewMarks) { _, now in now } }
    /// The chat the window's Chat was asked to open and has not yet, since it
    /// waits behind another tab: what a restart must still ask for.
    @ObservationIgnored var requestedChatSessionID: String?
    /// The chat each side chat shows, by its pane, mirrored for a restart.
    @ObservationIgnored var sideChatSessions: [UUID: String] = [:]
    /// The page a side browser opens on after a restart, by its pane.
    @ObservationIgnored var sideBrowserPages: [UUID: URL] = [:]

    struct TalkSlideShown: Equatable {
        let sourceID: String
        /// Counted from 1.
        let number: Int
        let count: Int
        let seconds: Double?
        /// The view that shows it, so one that closes leaves another's alone.
        let viewID: UUID
    }
    /// The chat this window's docked Chat is showing, mirrored from the
    /// window's session store so the last-session record can name it. The
    /// store itself is view state in `StudioView`; this is only its id.
    var chatSessionID: String?
    /// The doc this window's Docs pane last showed, mirrored from the canvas
    /// while it is mounted and kept after it unmounts, so a window quit with
    /// Docs behind another tab still records the doc it would come back to.
    var openArtifactID: String?
    /// The source each side reader (`StudioCenterTab.secondaryReader`) shows,
    /// by its pane (`StudioCenterTabGroups.Group.id`). Presentation only: not
    /// in the snapshot, as the side panes are not in the stored layout.
    var sideReaderSources: [UUID: String] = [:] {
        didSet {
            guard !isNavigatingReaderHistory else { return }
            for (pane, source) in oldValue {
                guard let now = sideReaderSources[pane] else {
                    sideReaderBackSources[pane] = nil
                    continue
                }
                if now != source { sideReaderBackSources[pane, default: []].append(source) }
            }
        }
    }
    /// What each side reader showed before, for its own ‹.
    private(set) var sideReaderBackSources: [UUID: [String]] = [:]

    /// A side reader after a restart: its source, and those behind it.
    func resumeSideReader(inPane pane: UUID, source: String?, back: [String]) {
        sideReaderSources[pane] = source
        sideReaderBackSources[pane] = source == nil || back.isEmpty ? nil : back
    }

    /// A side reader's ‹: the source it showed before, or false for none.
    @discardableResult
    func navigateSideReaderBack(inPane pane: UUID, where isAvailable: (String) -> Bool) -> Bool {
        while let source = sideReaderBackSources[pane]?.popLast() {
            guard source != sideReaderSources[pane], isAvailable(source) else { continue }
            isNavigatingReaderHistory = true
            sideReaderSources[pane] = source
            isNavigatingReaderHistory = false
            return true
        }
        return false
    }
    /// A side pane's tab goes to another pane, and takes along what it shows,
    /// which is kept by pane: its source, chat or web pages. Called before the
    /// layout changes, so the new pane never draws empty. A side reader or a
    /// page already in that pane keeps a tab of its own.
    func carrySideTab(_ tab: StudioCenterTab, from pane: UUID, to newPane: UUID) {
        guard pane != newPane else { return }
        switch tab {
        case .secondaryReader:
            guard let source = sideReaderSources[pane] else { return }
            let back = sideReaderBackSources[pane] ?? []
            // One already there stays, a tab beside it.
            if sideReaderSources[newPane] != nil { addPageTab(to: tab, in: newPane) }
            sideReaderSources[pane] = nil
            resumeSideReader(inPane: newPane, source: source, back: back)
        case .notepad:
            let page = pageShown(by: tab, in: pane)
            if centerTabGroups.groups.contains(where: { $0.id == newPane && $0.openTabs.contains(tab) }) { addPageTab(to: tab, in: newPane) }
            if let page { showPage(page, in: tab, pane: newPane) }
        case .artifacts:
            if centerTabGroups.groups.contains(where: { $0.id == newPane && $0.openTabs.contains(tab) }) {
                let stay = spaceStay(in: pane)
                addPageTab(to: tab, in: newPane)
                returnToSpace(stay.key, visitID: stay.visitID, in: newPane)
            } else {
                // The Space itself goes, with all its tabs.
                carryPageTabs(of: tab, from: pane, to: newPane)
                if let space = sideSpaces.removeValue(forKey: pane) {
                    sideSpaces[newPane] = space
                } else {
                    ownSpacePane = newPane
                }
            }
        case .secondaryChat, .secondaryBrowser:
            if let chat = sideChatSessions.removeValue(forKey: pane) { sideChatSessions[newPane] = chat }
            if let page = sideBrowserPages.removeValue(forKey: pane) { sideBrowserPages[newPane] = page }
            sideTabMoved?(tab, pane, newPane)
        default:
            break
        }
    }
    /// Moves a side chat's or side browser's live store to another pane; the
    /// stores are view state (`StudioView`).
    @ObservationIgnored var sideTabMoved: ((_ tab: StudioCenterTab, _ pane: UUID, _ newPane: UUID) -> Void)?
    /// The pane each split made was split from, by the new pane: where a side
    /// browser takes its first page.
    var splitFromPane: [UUID: UUID] = [:]
    /// The Notebook this window's Docs canvas is scoped to — its list, and
    /// where a doc made there is filed — or nil for every doc. A notebook's
    /// own Docs scope it to the notebook (`revealArtifact` for a doc filed
    /// there); the rail's Docs row and a
    /// doc filed elsewhere clear it, and so does the notebook leaving the
    /// window (`notebook`): the Docs pane underneath and the next notebook's
    /// slot share this canvas, and must not come back on the last notebook's
    /// list. The window's, like the notebook it follows: another window's
    /// Docs keep their own list. Presentation, so not in `Snapshot`.
    var artifactCanvasNotebookID: String?
    /// Which of the Space sidebar's places this window's Space shows — All,
    /// Pages, Sites, Images, Ideas, Google Drive, Trash or one team's space —
    /// as `SpaceDestination.key` (docs/docs-design.md, "The Space"). The
    /// window's, like the notebook it holds: two windows can show two places,
    /// and the Space home and the page pane in one window share it, so the
    /// sidebar reads the same in both. With the Space in several panes it is
    /// one pane's, and the others have their own (`sideSpaces`). Presentation,
    /// so not in `Snapshot`.
    var spaceDestinationKey = "all" {
        didSet { if spaceDestinationKey != oldValue { spaceVisitID = UUID() } }
    }
    /// What this window should show once its views exist, set by the
    /// coordinator when the app is coming back from a relaunch it asked for
    /// itself. `StudioView` consumes it: the reader source and Sources tab are
    /// applied at once, the chat is requested from the window's session
    /// store, and the doc waits in `pendingArtifactID` for the Docs canvas.
    var pendingResumeContent: StudioWindowContent?
    /// The same, from then until all of it is back: what a quit in between
    /// records again.
    @ObservationIgnored var resumingContent: StudioWindowContent?
    /// The doc the Docs canvas selects when it next appears, from a resume.
    var pendingArtifactID: String?
    /// The course whose page this window's Courses pane shows; nil shows every
    /// course (courses-design.md). It belongs to the window, like the Sources
    /// tab: two windows can be on two courses. Presentation, so not in
    /// `Snapshot`.
    var coursePageID: String?
    /// Where this window's Plugins place is: the plugins' directory or a
    /// plugin's page. The window's, like the
    /// course page: two windows can be on two plugins. Presentation, so not
    /// in `Snapshot`.
    var pluginsLocation: PluginsPlaceLocation = .directory
    /// The notebook this window holds; nil while it holds none. It belongs
    /// to the window: two windows can hold two notebooks, and opening one
    /// here leaves the other window's alone. While it holds one, the notebook
    /// workspace draws the window, and the library's rows a window lists
    /// mark the notebook's sources (`StudioViewModel.sidebarNotebook(in:)`).
    ///
    /// In `Snapshot` without its moments, so a relaunch reopens it. A change
    /// advances only the scene snapshot, never a template key: the most
    /// recently edited window's layout is what a new window starts from, and
    /// a new window must not start inside somebody's notebook.
    ///
    /// A notebook closing here, or another taking its place, drops a Docs
    /// scope naming one this window no longer holds
    /// (`artifactCanvasNotebookID`), so the panes underneath come back as they
    /// were and the next notebook's Docs are not the last one's.
    var notebook: NotebookWorkspace? {
        didSet {
            if notebook?.notebookID != oldValue?.notebookID,
               let scope = artifactCanvasNotebookID, scope != notebook?.notebookID {
                artifactCanvasNotebookID = nil
            }
            // The notebook leaving — for the Space, the Library, a pane
            // underneath or another notebook — is the one the window can
            // go back to.
            if let oldValue, oldValue.notebookID != notebook?.notebookID {
                notebookLeft = oldValue.persisted
            }
            if notebook?.notebookID != oldValue?.notebookID {
                StudioWindowRegistry.shared.windowNotebookDidChange(self)
            }
            guard notebook?.persisted != oldValue?.persisted else { return }
            recordSceneOnlyChange()
        }
    }

    /// The notebook this window last left, and how it had it arranged (its
    /// faces and folds, not its moments): opening it here again — its rail
    /// row, its card — brings its columns back as they were (decisions v5, 2: "the
    /// rail brings the notebook back"). Presentation: absent from `Snapshot`,
    /// so a relaunch opens a notebook fresh, as before.
    private(set) var notebookLeft: NotebookWorkspace? = nil

    /// The Notebook of the notebook this window holds. Setting another opens
    /// that notebook here — as the window last left it, if it was the one
    /// it left (`notebookLeft`), else fresh; setting the one already open
    /// keeps its arrangement and republishes nothing; nil closes it
    /// (`NotebookWorkspace.opening(_:over:)`).
    var NotebookID: String? {
        get { notebook?.notebookID }
        set {
            let next = newValue.map { notebookID in
                NotebookWorkspace.opening(
                    notebookID,
                    over: notebook?.notebookID == notebookID ? notebook : notebookLeft
                )
            }
            guard next != notebook else { return }
            notebook = next
        }
    }

    /// The chat this window last had open in each notebook it held, by
    /// Notebook id: reopening a notebook here reopens its chat rather than
    /// starting over (`StudioViewModel.openNotebook`). Kept on the window and
    /// not in its `NotebookWorkspace`, which goes when the notebook closes;
    /// in the scene snapshot only, like the notebook, so another window or
    /// device never takes it.
    var notebookChats: [String: String] = [:] {
        didSet {
            guard notebookChats != oldValue else { return }
            recordSceneOnlyChange()
        }
    }
    /// The rows highlighted in this window's Sources list. A highlight is
    /// presentation, so it belongs to the window: two Studio windows browsing
    /// the same library select different rows, and a click in one must not grey
    /// out a row in the other. Deliberately absent from `Snapshot`, like the
    /// Reader source below.
    var sidebarSelectedSourceIDs: Set<String> = []
    /// This window's Sources panel: its tab, search text, filters, pagination,
    /// expanded groups, and the filtered-list caches that serve them. The tab a
    /// learner is browsing on one display is a view of the library, not a fact
    /// about the library, so switching to Podcasts here must not switch the
    /// window on the other monitor too. `StudioViewModel.sidebarStore` resolves
    /// to the key window's copy for imperative flows; views render their own
    /// window's copy from the environment. Not part of `Snapshot`: a relaunch
    /// starts every window on the default tab with an empty search, as before.
    let sidebarStore = StudioSidebarStore()
    /// The canvases this window opened, for ⌘[ and ⌘] and the Canvas's ‹ ›
    /// (`KnowledgeMapCanvasHistory`). Not part of `Snapshot`: a relaunch starts
    /// every window with none.
    let canvasHistory = KnowledgeMapCanvasHistory()
    /// This window's Canvas: the canvas it shows, with its own lens,
    /// selection, tool, camera, popup, review in place and its Minimap, Focus
    /// and Library switches, so opening a canvas or changing its view here
    /// leaves every other window's Canvas as it was (product owner,
    /// 2026-11-12: "Those two windows have to be independent"). Made the
    /// first time it is asked for, on the canvas this Mac had open last
    /// (`StudioViewModel.knowledgeMap(in:)`), and replaced, never turned into
    /// another canvas, by `StudioViewModel.showCanvas`. Not part of
    /// `Snapshot`: a relaunch opens every window on the canvas open last.
    ///
    /// Kept out of the macro's storage so that making it, which a view body
    /// may be the first to ask for, publishes nothing; reads and the swap to
    /// another canvas are observed by hand.
    @ObservationIgnored private var canvasModel: KnowledgeMapModel?

    /// The window's Canvas model, or nil while the window never asked for one.
    var canvasIfMade: KnowledgeMapModel? {
        access(keyPath: \.canvasIfMade)
        return canvasModel
    }

    /// The window's Canvas model, made by `make` when it has none yet.
    func canvas(orMake make: () -> KnowledgeMapModel) -> KnowledgeMapModel {
        access(keyPath: \.canvasIfMade)
        if let canvasModel { return canvasModel }
        let made = make()
        canvasModel = made
        return made
    }

    /// Puts another canvas's model in the window (`StudioViewModel.showCanvas`).
    func setCanvas(_ model: KnowledgeMapModel) {
        guard canvasModel !== model else { return }
        withMutation(keyPath: \.canvasIfMade) { canvasModel = model }
    }

    /// This window's Atlas pane: the Atlas on screen, the concept in focus
    /// and the way back, the level and the view (docs/atlas-design.md). Each
    /// window keeps its own, as it keeps its Canvas.
    let atlas = AtlasModel()
    /// Whether this window's Reader has a source of its own. Until it does, the
    /// window renders the app-wide selection, so navigation that only moves
    /// `selectedArticleId` still lands somewhere. Once it does — including on a
    /// deliberately empty Reader — another window's clicks no longer move it.
    private(set) var ownsReaderSelection = false
    /// The source displayed by this window's primary Reader. Selection is
    /// transient scene state: two Studio windows may read different sources,
    /// and a cross-display drop must not replace the source in its origin.
    var readerArticleID: String? {
        didSet {
            let adopts = !ownsReaderSelection && oldValue == nil
            ownsReaderSelection = true
            let shareKey = nextReaderShareKey ?? readerArticleID ?? ""
            nextReaderShareKey = nil
            guard readerArticleID != oldValue else { return }
            // The window makes the app-wide selection it already drew its own:
            // the same Reader goes on, with the same source.
            if adopts {
                readerPanel.sourceID = readerArticleID
                readerPanel.shareKey = shareKey
                return
            }
            leaveReaderVisit(of: oldValue)
            showReaderPanel(for: readerArticleID, shareKey: shareKey)
        }
    }
    /// Source navigation belongs to the Reader pane, not the global library
    /// selection. Keeping it beside `readerArticleID` preserves independent
    /// history when two Studio windows are reading on different displays.
    var readerBackStack: [String] { readerBackVisits.map(\.sourceID) }

    /// One stay at a source in this window's Reader. The same source opened
    /// twice is two visits, as a page is in a browser's history.
    struct ReaderVisit: Codable, Equatable {
        let id: UUID
        let sourceID: String
        let shareKey: String
    }
    /// A Reader that stays mounted, drawn or behind the one in front, so Back
    /// shows it exactly as it was left: its slide, its scroll, its zoom, its
    /// find (product owner, 2026-12-31: "when we click back, we should see the
    /// exact same thing that we saw before").
    struct ReaderPanel: Identifiable, Equatable {
        let id: UUID
        fileprivate(set) var sourceID: String?
        /// Sources with one key read in one Reader: the chapters of a book, a
        /// course's videos (`StudioViewModel.readerShareKey(for:)`).
        fileprivate(set) var shareKey: String
        /// The visit it was left at, or stands at.
        fileprivate(set) var visitID: UUID
    }
    private(set) var readerBackVisits: [ReaderVisit] = []
    /// The Reader on screen.
    private(set) var readerPanel = ReaderPanel(id: UUID(), sourceID: nil, shareKey: "", visitID: UUID())
    /// The Readers behind it, the one left last at the end.
    private(set) var keptReaderPanels: [ReaderPanel] = []
    /// How many stay behind. Each holds a document or a player.
    private static let keptReaderLimit = 3
    /// The slide a visit was left at, for a Reader that is no longer kept.
    @ObservationIgnored private var slidesOfReaderVisits: [UUID: SlideDeckRequest] = [:]
    @ObservationIgnored private var nextReaderShareKey: String?

    /// Shows `sourceID` in the Reader, in the Reader that already shows a
    /// source with the same key when there is one.
    func showInReader(_ sourceID: String, shareKey: String) {
        nextReaderShareKey = shareKey
        readerArticleID = sourceID
    }

    private func leaveReaderVisit(of sourceID: String?) {
        guard let sourceID else { return }
        noteSlideOfReaderVisit(of: sourceID)
        guard !isNavigatingReaderHistory else { return }
        readerBackVisits.append(ReaderVisit(id: readerPanel.visitID, sourceID: sourceID, shareKey: readerPanel.shareKey))
        guard readerBackVisits.count > Self.readerHistoryLimit else { return }
        let dropped = readerBackVisits.count - Self.readerHistoryLimit
        readerBackVisits.removeFirst(dropped)
        if let cover = readerCover { readerCover?.backDepth = max(0, cover.backDepth - dropped) }
    }

    private func noteSlideOfReaderVisit(of sourceID: String) {
        if slidesOfReaderVisits.count > 200 { slidesOfReaderVisits.removeAll() }
        slidesOfReaderVisits[readerPanel.visitID] = slideOpen(of: sourceID)
    }

    /// Puts the Reader for `sourceID` in front, and keeps the one it covers.
    private func showReaderPanel(for sourceID: String?, shareKey: String) {
        if sourceID != nil, readerPanel.sourceID != nil, readerPanel.shareKey == shareKey {
            readerPanel.sourceID = sourceID
            readerPanel.visitID = UUID()
            return
        }
        var kept = keptReaderPanels
        if readerPanel.sourceID != nil { kept.append(readerPanel) }
        if let sourceID, let index = kept.firstIndex(where: { $0.shareKey == shareKey }) {
            // One Reader a source: two of one would both answer what is asked of it.
            var panel = kept.remove(at: index)
            panel.sourceID = sourceID
            panel.visitID = UUID()
            readerPanel = panel
        } else {
            readerPanel = ReaderPanel(id: UUID(), sourceID: sourceID, shareKey: shareKey, visitID: UUID())
        }
        keptReaderPanels = Array(kept.suffix(Self.keptReaderLimit))
    }

    /// Goes back to a visit: its Reader as it was left while that is kept,
    /// else a new one, on the slide it showed. Adds no step.
    private func returnToReaderVisit(_ visit: ReaderVisit) {
        let left = keptReaderPanels.first { $0.shareKey == visit.shareKey }
        if left == nil, readerPanel.shareKey != visit.shareKey {
            for view in ["pdf", "pdfsteps", "video"] { returnToMark("\(view):\(visit.sourceID)") }
        }
        isNavigatingReaderHistory = true
        showInReader(visit.sourceID, shareKey: visit.shareKey)
        isNavigatingReaderHistory = false
        readerPanel.visitID = visit.id
        if left?.visitID != visit.id, let slide = slidesOfReaderVisits[visit.id] { slideDeckToOpen = slide }
    }

    /// The Reader scrolled on into the next chapter of its book: the same
    /// visit goes on there, so neither its ‹ nor the window's gets a step.
    func readOnInReader(to sourceID: String, shareKey: String) {
        guard readerArticleID != nil, readerPanel.shareKey == shareKey else { return }
        let visitID = readerPanel.visitID
        isNavigatingReaderHistory = true
        showInReader(sourceID, shareKey: shareKey)
        isNavigatingReaderHistory = false
        readerPanel.visitID = visitID
        guard settledPlace?.readerVisit?.id == visitID else { return }
        settledPlace?.readerArticleID = sourceID
        settledPlace?.readerVisit = ReaderVisit(id: visitID, sourceID: sourceID, shareKey: shareKey)
    }

    /// The Reader left this window's panes, and the Readers kept with it: the
    /// next Back builds them again.
    func forgetKeptReaderPanels() {
        if !keptReaderPanels.isEmpty { keptReaderPanels = [] }
    }

    var currentReaderVisit: ReaderVisit? {
        readerArticleID.map { ReaderVisit(id: readerPanel.visitID, sourceID: $0, shareKey: readerPanel.shareKey) }
    }

    /// The Reader turns to another of its tabs: a visit as it was left, or
    /// nothing, with the visits behind it. Adds no step.
    func showReaderVisit(_ visit: ReaderVisit?, back: [ReaderVisit]) {
        if let visit {
            if readerPanel.visitID != visit.id || readerArticleID != visit.sourceID { returnToReaderVisit(visit) }
        } else if readerArticleID != nil || !ownsReaderSelection {
            isNavigatingReaderHistory = true
            readerArticleID = nil
            isNavigatingReaderHistory = false
        }
        readerBackVisits = back
        readerCover = nil
    }

    /// The Reader of a place ‹ or › returns to, and what is behind it.
    func returnToReader(of place: StudioWindowPlace) {
        guard let visit = place.readerVisit else { return }
        if readerPanel.visitID != visit.id || readerArticleID != visit.sourceID { returnToReaderVisit(visit) }
        readerBackVisits = place.readerBackVisits
    }

    /// The Space's place on screen as one visit (`SpaceVisits`): another one
    /// each time a place is chosen, the same one when Back returns to it.
    private(set) var spaceVisitID = UUID()

    /// The Space at `key`, in the stay there that `visitID` names: the one in
    /// `pane`, or the one a request reaches (`spacePane`).
    func returnToSpace(_ key: String, visitID: UUID, in pane: UUID? = nil) {
        if let pane = pane ?? spacePane, let space = sideSpaces[pane] {
            let stay = StudioSideSpace(key: key, visitID: visitID)
            if space != stay { sideSpaces[pane] = stay }
        } else {
            returnToOwnSpace(key, visitID: visitID)
        }
    }

    /// The window's own place of the Space.
    func returnToOwnSpace(_ key: String, visitID: UUID) {
        if spaceBehind != nil { spaceBehind = nil }
        if spaceDestinationKey != key { spaceDestinationKey = key }
        if spaceVisitID != visitID { spaceVisitID = visitID }
    }

    /// The Space's place `key` as it was left, for a page's own way back to
    /// the list it was opened from. `pane` is nil in a Pages pane.
    func returnToSpacePlace(_ key: String, in pane: UUID? = nil) {
        if let pane, sideSpaces[pane] != nil {
            let left = placeHistory.back.last { $0.sideSpaces[pane]?.key == key }?.sideSpaces[pane]
            if let left { returnToSpace(key, visitID: left.visitID, in: pane) } else { turnSpace(to: key, in: pane) }
            return
        }
        let visitID = placeHistory.back.last { $0.spaceDestinationKey == key }?.spaceVisitID
        spaceDestinationKey = key
        if let visitID { spaceVisitID = visitID }
    }

    /// The page ‹ or › just returned to, whose editor scrolls to where it was
    /// left once it has the page (`takeReturn(toArtifact:)`).
    @ObservationIgnored private var returningArtifactID: String?

    func takeReturn(toArtifact id: String) -> Bool {
        guard returningArtifactID == id else { return false }
        returningArtifactID = nil
        return true
    }

    func noteReturn(toArtifact id: String) { returningArtifactID = id }

    @ObservationIgnored private var isRestoringSnapshot = false
    @ObservationIgnored private var isNavigatingReaderHistory = false
    /// Updated by the AppKit window attachment. Presentation metadata stays
    /// out of ordinary observation so moving/resizing a window never republishes
    /// the Studio view hierarchy.
    @ObservationIgnored var workspacePlacement: StudioWindowPlacement?
    @ObservationIgnored var workspaceRestoreOverridesSceneSnapshot = false
    private static let readerHistoryLimit = 50

    /// The places behind and ahead of the one this window shows, for the ‹ ›
    /// beside the traffic lights. Not part of `Snapshot`, which describes a
    /// layout: a restart puts them back from `StudioWindowHistory`.
    private(set) var placeHistory = StudioWindowPlaceHistory()
    /// The place the window last settled on: where the next move leaves
    /// from. Nil until it first settles.
    @ObservationIgnored private var settledPlace: StudioWindowPlace?

    /// What the window shows now, across its panes.
    var currentPlace: StudioWindowPlace {
        StudioWindowPlace(
            centerTabGroups: centerTabGroups,
            notebook: notebook,
            spaceDestinationKey: spaceDestinationKey,
            coursePageID: coursePageID,
            readerArticleID: readerArticleID,
            chatSessionID: chatSessionID,
            openArtifactID: openArtifactID,
            pluginsLocation: pluginsLocation,
            canvasID: canvasIfMade?.mapID,
            spaceVisitID: spaceVisitID,
            readerVisit: currentReaderVisit,
            readerBackVisits: readerBackVisits,
            sideSpaces: sideSpaces,
            frontTabs: pageTabs.map { tabs in
                let key = tabs.key
                let isKeptWithThePlace = ![.notepad, .sites, .secondaryReader, .memory, .library].contains(key.place)
                return .init(key: key, id: tabs.frontID, page: isKeptWithThePlace ? nil : pageShown(by: key.place, in: key.pane))
            }
        )
    }

    /// Whether ‹ › can move: never while a memory review has the window,
    /// which hands the window back as it found it.
    var canGoBackInPlaces: Bool { memoryReviewFocus == nil && placeHistory.canGoBack }
    var canGoForwardInPlaces: Bool { memoryReviewFocus == nil && placeHistory.canGoForward }

    /// The window has come to rest on what it shows (`StudioView` calls this
    /// once a move has stopped changing it): a place that differs from the
    /// one it settled on before is a step the learner can go back from.
    func notePlaceSettled() {
        guard memoryReviewFocus == nil else { return }
        let now = currentPlace
        defer { self.settledPlace = now }
        // A restart putting its view back piece by piece is no move.
        guard resumingContent == nil else { return }
        guard let previous = settledPlace, previous.identity != now.identity else { return }
        placeHistory.record(leaving: previous)
    }

    /// ‹: the place before this one, its panes, notebook and places put back
    /// here. The chat, the source and the canvas it showed are the caller's to
    /// reopen (`StudioView.reopenPlaceContent`).
    func goBackInPlaces() -> StudioWindowPlace? {
        guard memoryReviewFocus == nil else { return nil }
        notePlaceSettled()
        guard let place = placeHistory.goBack(from: currentPlace) else { return nil }
        restorePlace(place)
        return place
    }

    /// ›: the place ‹ left.
    func goForwardInPlaces() -> StudioWindowPlace? {
        guard memoryReviewFocus == nil else { return nil }
        notePlaceSettled()
        guard let place = placeHistory.goForward(from: currentPlace) else { return nil }
        restorePlace(place)
        return place
    }

    /// Puts back what the window state itself holds of `place`, and settles
    /// on it, so the chat and the source arriving after are no new step.
    private func restorePlace(_ place: StudioWindowPlace) {
        if notebook != place.notebook { notebook = place.notebook }
        bringPageTabsBack(of: place)
        let isShown: (StudioCenterTab) -> Bool = { tab in place.centerTabGroups.groups.contains { $0.activeTab == tab } }
        // A tab that waits behind, and is not the one it was then, keeps its page.
        let stands: (StudioCenterTab) -> Bool = { [pageTabs] tab in
            pageTabs.allSatisfy { $0.key.place != tab || $0.frontID == place.frontTab(of: $0) }
        }
        if !isShown(.artifacts), isShown(.notepad) || isShown(.sites) {
            if spaceDestinationKey != place.spaceDestinationKey {
                let held = spaceBehind ?? .init(key: spaceDestinationKey, visitID: spaceVisitID, over: "")
                returnToOwnSpace(place.spaceDestinationKey, visitID: place.spaceVisitID)
                spaceBehind = .init(key: held.key, visitID: held.visitID, over: place.spaceDestinationKey)
            }
        } else if isShown(.artifacts) || (spaceBehind == nil && stands(.artifacts)) {
            returnToOwnSpace(place.spaceDestinationKey, visitID: place.spaceVisitID)
        }
        if let sessionID = place.identity.chatSessionID, sessionID != chatSessionID { returnToMark(Self.chatScrollMark(of: sessionID)) }
        if coursePageID != place.coursePageID, stands(.courses) { coursePageID = place.coursePageID }
        if pluginsLocation != place.pluginsLocation, stands(.plugins) { pluginsLocation = place.pluginsLocation }
        if centerTabGroups != place.centerTabGroups { centerTabGroups = place.centerTabGroups }
        returnSideSpaces(of: place)
        if let artifactID = place.openArtifactID, openArtifactID != artifactID, stands(.notepad), pageAsks.isEmpty {
            // Both, as a resume does: the request switches a canvas already
            // on screen, the remembered doc is what one built later opens on.
            pendingArtifactID = artifactID
            openArtifactID = artifactID
            returningArtifactID = artifactID
        }
        settledPlace = place
    }

    /// The Spaces of a place's other panes, each where it stood. One that
    /// waits behind another tab keeps the place it is on.
    private func returnSideSpaces(of place: StudioWindowPlace) {
        // The same arrangement may stand in panes made since.
        let panes = Dictionary(zip(place.centerTabGroups.groups.map(\.id), centerTabGroups.groups.map(\.id)), uniquingKeysWith: { first, _ in first })
        var spaces = Dictionary(place.sideSpaces.map { (panes[$0.key] ?? $0.key, $0.value) }, uniquingKeysWith: { first, _ in first })
        for group in centerTabGroups.groups where group.activeTab != .artifacts {
            if let now = sideSpaces[group.id] { spaces[group.id] = now }
        }
        if spaces != sideSpaces { sideSpaces = spaces }
        settleSideSpaces()
    }

    /// The tab each place on screen showed then comes to the front of its
    /// others, opened again when it was closed since.
    private func bringPageTabsBack(of place: StudioWindowPlace) {
        for tabs in pageTabs {
            let key = tabs.key
            let id = place.frontTab(of: tabs)
            guard id != tabs.frontID, place.centerTabGroups.groups.contains(where: {
                $0.activeTab == key.place && (key.pane == nil || key.pane == $0.id)
            }) else { continue }
            let left = turnPageTab(to: id, of: key.place, in: key.pane)
            guard let page = place.frontTabs.first(where: { $0.key == key })?.page ?? left else { continue }
            if key.place == .reader, place.readerArticleID != nil {
                // Its source is reopened with the place (`returnToReader`).
                externalReaderPage = nil
            } else if key.place == .reader {
                showReaderVisit(nil, back: place.readerBackVisits)
                if case .source(_, _, let web) = page { externalReaderPage = web }
            } else {
                showPage(page, in: key.place, pane: key.pane)
            }
        }
    }

    // MARK: The way back, over a restart

    /// What ‹ and › lead to, for a restart; nil when they lead nowhere.
    var historyForRestart: StudioWindowHistory? {
        guard !readerBackVisits.isEmpty || readerCover != nil || placeHistory.canGoBack || placeHistory.canGoForward else { return nil }
        var history = StudioWindowHistory()
        var known: [String: Int] = [:]
        func number(_ visit: ReaderVisit) -> Int {
            // Reading on through a book keeps the visit and changes its source.
            let key = "\(visit.id)|\(visit.sourceID)"
            if let number = known[key] { return number }
            let slide = slidesOfReaderVisits[visit.id].flatMap { $0.sourceID == visit.sourceID ? $0 : nil }
            history.visits.append(.init(id: visit.id, sourceID: visit.sourceID, shareKey: visit.shareKey, slide: slide))
            known[key] = history.visits.count - 1
            return history.visits.count - 1
        }
        func kept(_ place: StudioWindowPlace) -> StudioWindowHistory.Place? {
            let panes = place.centerTabGroups.restartedGroups
            guard !panes.isEmpty else { return nil }
            return .init(
                panes: panes.map(\.id),
                layout: place.centerTabGroups.restartRepresentation,
                notebook: place.notebook,
                spaceDestinationKey: place.spaceDestinationKey,
                coursePageID: place.coursePageID,
                readerArticleID: place.readerArticleID,
                chatSessionID: place.chatSessionID,
                openArtifactID: place.openArtifactID,
                pluginPage: place.pluginsLocation.pluginPage?.rawValue,
                canvasID: place.canvasID,
                spaceVisitID: place.spaceVisitID,
                readerVisit: place.readerVisit.map(number),
                readerBackVisits: place.readerBackVisits.map(number),
                sideSpaces: place.sideSpaces.isEmpty ? nil : place.sideSpaces,
                frontTabs: place.frontTabs.isEmpty ? nil : place.frontTabs
            )
        }
        history.panes = centerTabGroups.restartedGroups.map(\.id)
        history.readerVisitID = readerPanel.visitID
        history.readerBackVisits = readerBackVisits.map(number)
        if let cover = readerCover {
            history.cover = .init(pane: cover.groupID, tab: cover.tab, backDepth: cover.backDepth)
        }
        history.back = placeHistory.back.compactMap(kept)
        history.forward = placeHistory.forward.compactMap(kept)
        return history
    }

    /// The Reader's own way back, once it shows the source it showed: the
    /// sources before it, and the pane it covered.
    func resumeReaderHistory(_ history: StudioWindowHistory) {
        if let id = history.readerVisitID { readerPanel.visitID = id }
        for visit in history.visits {
            if let slide = visit.slide { slidesOfReaderVisits[visit.id] = slide }
        }
        readerBackVisits = history.readerBackVisits.compactMap(history.visit)
        if let cover = history.cover {
            let pane = panesNow(of: history)[cover.pane]
            if let group = centerTabGroups.groups.first(where: { $0.id == pane }), group.activeTab == .reader {
                readerCover = ReaderCover(groupID: group.id, tab: cover.tab, backDepth: cover.backDepth)
            }
        }
    }

    /// The window's ‹ and ›, once the view itself is back.
    func finishResume(_ history: StudioWindowHistory?) {
        resumingContent = nil
        settledPlace = currentPlace
        guard let history else { return }
        let panes = panesNow(of: history)
        func place(_ kept: StudioWindowHistory.Place) -> StudioWindowPlace? {
            guard let layout = StudioCenterTabGroups.fromPersisted(kept.layout, leavingOut: StudioCenterTab.tabsNotRestarted) else { return nil }
            let groups = layout.identified(by: kept.panes.map { panes[$0] ?? $0 })
            return StudioWindowPlace(
                centerTabGroups: groups,
                notebook: kept.notebook,
                spaceDestinationKey: kept.spaceDestinationKey,
                coursePageID: kept.coursePageID,
                readerArticleID: kept.readerArticleID,
                chatSessionID: kept.chatSessionID,
                openArtifactID: kept.openArtifactID,
                pluginsLocation: kept.pluginPage.flatMap(PluginPage.init(rawValue:)).map { PluginsPlaceLocation.plugin($0) } ?? .directory,
                canvasID: kept.canvasID,
                spaceVisitID: kept.spaceVisitID,
                readerVisit: kept.readerVisit.flatMap(history.visit),
                readerBackVisits: kept.readerBackVisits.compactMap(history.visit),
                sideSpaces: Dictionary((kept.sideSpaces ?? [:]).map { (panes[$0.key] ?? $0.key, $0.value) }, uniquingKeysWith: { first, _ in first }),
                frontTabs: (kept.frontTabs ?? []).map { front in
                    var front = front
                    front.key = front.key.resumed(in: groups.groups, panes: panes)
                    return front
                }
            )
        }
        placeHistory = StudioWindowPlaceHistory(back: history.back.compactMap(place), forward: history.forward.compactMap(place))
    }

    /// The panes of the last run by their identity then, as the panes they are now.
    private func panesNow(of history: StudioWindowHistory) -> [UUID: UUID] { panesNow(of: history.panes) }

    func panesNow(of then: [UUID]) -> [UUID: UUID] {
        let now = centerTabGroups.groups.map(\.id)
        guard now.count == then.count else { return [:] }
        return Dictionary(zip(then, now), uniquingKeysWith: { first, _ in first })
    }

    init(id: UUID = UUID(), snapshot: Snapshot? = nil) {
        self.id = id

        let storedGroups = Preferences.value(Prefs.Studio.centerTabGroups)
            .flatMap { StudioCenterTabGroups.fromPersisted($0) }
            ?? .defaultLayout
        let storedNavigation = Preferences.value(Prefs.Studio.navigationRailVisible) ?? true

        // `didSet` does not run in an initializer, so the beta-feature rule it
        // applies is applied here to the layout a window opens with.
        let unoffered = BetaFeatures.unofferedCenterTabs
        if let snapshot {
            centerTabGroups = (StudioCenterTabGroups.fromPersisted(snapshot.centerTabGroups) ?? storedGroups)
                .withoutShowing(unoffered)
            navigationRailVisible = snapshot.navigationRailVisible
            spaceSidebarHidden = snapshot.spaceSidebarHidden ?? !snapshot.navigationRailVisible
            viewChoices = snapshot.viewChoices ?? [:]
            notebook = snapshot.notebook?.persisted
            notebookChats = snapshot.notebookChats ?? [:]
        } else {
            // A brand-new window holds no notebook: the template it starts
            // from is a layout, never a notebook. It shows the Space, set
            // when its window registers (`StudioWorkspaceWindowCoordinator.register`,
            // `StudioViewModel.showSpaceInNewWindow`).
            centerTabGroups = storedGroups.withoutShowing(unoffered)
            navigationRailVisible = storedNavigation
            spaceSidebarHidden = Preferences.value(Prefs.Space.sidebarHidden)
        }
        readerArticleID = nil
        externalReaderPage = nil
        // Last, and deliberately: clearing the Reader above is an assignment
        // like any other, and a window that has not been navigated yet owns
        // nothing — it still follows the app-wide selection.
        ownsReaderSelection = false
        // `didSet` did not run for the layout it opens with.
        settleSideSpaces()
    }

    /// The source this window's Reader shows, given the app-wide selection a
    /// window that has never navigated falls back to.
    func readerSourceID(fallingBackTo globalSelection: String?) -> String? {
        ownsReaderSelection ? readerArticleID : globalSelection
    }

    /// Stops this window from following the app-wide selection, keeping what it
    /// shows right now — including nothing at all. A window that already has a
    /// source of its own is left alone.
    func pinReaderSelection(to sourceID: String?) {
        guard !ownsReaderSelection else { return }
        readerArticleID = sourceID
    }

    /// Moves to the newest still-available source without recording that move
    /// as a fresh forward selection. Invalid IDs are retired as they are found,
    /// so a removed or not-yet-synced source cannot strand the Back button.
    @discardableResult
    func navigateReaderBack(where isAvailable: (String) -> Bool) -> String? {
        while let candidate = readerBackVisits.popLast() {
            guard candidate.sourceID != readerArticleID, isAvailable(candidate.sourceID) else { continue }
            returnToReaderVisit(candidate)
            return candidate.sourceID
        }
        return nil
    }

    var snapshot: Snapshot {
        Snapshot(
            centerTabGroups: centerTabGroups.persistedRepresentation,
            navigationRailVisible: navigationRailVisible,
            spaceSidebarHidden: spaceSidebarHidden,
            viewChoices: viewChoices.isEmpty ? nil : viewChoices,
            notebook: notebook?.persisted,
            notebookChats: notebookChats.isEmpty ? nil : notebookChats
        )
    }

    func restore(from encodedSnapshot: String) {
        guard !encodedSnapshot.isEmpty,
              let data = encodedSnapshot.data(using: .utf8),
              let snapshot = try? JSONDecoder().decode(Snapshot.self, from: data) else {
            return
        }
        isRestoringSnapshot = true
        centerTabGroups = StudioCenterTabGroups.fromPersisted(snapshot.centerTabGroups) ?? .defaultLayout
        navigationRailVisible = snapshot.navigationRailVisible
        spaceSidebarHidden = snapshot.spaceSidebarHidden ?? !snapshot.navigationRailVisible
        viewChoices = snapshot.viewChoices ?? [:]
        notebook = snapshot.notebook?.persisted
        notebookChats = snapshot.notebookChats ?? [:]
        isRestoringSnapshot = false
        persistenceRevision &+= 1
    }

    /// Applies a saved workspace to this window only. Ordinary property writes
    /// are intentional here: they advance the scene snapshot and make the
    /// restored arrangement the template for a subsequently opened window.
    /// The notebook is the exception the template never takes: the window
    /// holds the one the record names, or none for a record without one.
    func applyWorkspaceSnapshot(_ snapshot: Snapshot) {
        centerTabGroups = StudioCenterTabGroups.fromPersisted(snapshot.centerTabGroups) ?? .defaultLayout
        navigationRailVisible = snapshot.navigationRailVisible
        spaceSidebarHidden = snapshot.spaceSidebarHidden ?? !snapshot.navigationRailVisible
        viewChoices = snapshot.viewChoices ?? [:]
        notebook = snapshot.notebook?.persisted
        notebookChats = snapshot.notebookChats ?? [:]
        isVoiceWorkspacePresented = false
        memoryReviewFocus = nil
        externalReaderPage = nil
    }

    /// Takes a beta feature's pane off screen once this Mac stops showing the
    /// feature (`BetaFeatures`): the sign-up turned off here, from MCP or on
    /// another Mac. A scene-only change, like the one below, so turning a
    /// beta off does not rewrite the layout every other window starts from.
    func closeUnofferedPanes() {
        let layout = centerTabGroups.withoutShowing(BetaFeatures.unofferedCenterTabs)
        guard layout != centerTabGroups else { return }
        withoutRecordingPersistentChanges {
            centerTabGroups = layout
        }
        recordSceneOnlyChange()
    }

    /// Brings `tab` on screen the way a click does
    /// (`StudioCenterTabGroups.activating(_:)`), recorded in this window's
    /// scene snapshot alone: no template key is written. For what the app
    /// arranges in a window on its own — a brand-new window with no notebook
    /// to open showing the Space, the Space taking the place of a notebook
    /// deleted under the window — which must not become the layout every
    /// later window, here or on the other Mac, starts from.
    func activateCenterTabForThisWindowOnly(_ tab: StudioCenterTab) {
        guard !BetaFeatures.unofferedCenterTabs.contains(tab),
              let layout = centerTabGroups.activating(tab, focusedGroupID: focusedGroupID),
              layout != centerTabGroups else { return }
        withoutRecordingPersistentChanges {
            centerTabGroups = layout
        }
        recordSceneOnlyChange()
    }

    func replaceCenterTabGroupsFromDefault(_ groups: StudioCenterTabGroups) {
        // An inbound sync that agrees with what is already on screen is not a
        // change. Assigning it anyway would swap in a set of freshly parsed
        // groups whose identities are new, remounting both panes — a reader
        // page reload triggered by a preference echo.
        guard centerTabGroups != groups else { return }
        withoutRecordingPersistentChanges {
            centerTabGroups = groups
        }
    }


    func encodedSnapshot() -> String {
        guard let data = try? JSONEncoder().encode(snapshot) else { return "" }
        return String(data: data, encoding: .utf8) ?? ""
    }

    private func recordPersistentChange(_ updateDefault: () -> Void) {
        guard !isRestoringSnapshot else { return }
        persistenceRevision &+= 1
        // The most recently edited window becomes the template for a brand-new
        // window. Existing windows retain their own SceneStorage snapshot.
        updateDefault()
    }

    /// A change only this window's scene snapshot records: no template key
    /// is written, so no other window, new or synced, takes it.
    private func recordSceneOnlyChange() {
        guard !isRestoringSnapshot else { return }
        persistenceRevision &+= 1
    }

    private func withoutRecordingPersistentChanges(_ update: () -> Void) {
        isRestoringSnapshot = true
        update()
        isRestoringSnapshot = false
    }
}

/// Display-relative placement for one Studio window. Normalized coordinates
/// survive resolution and scaling changes; display identity/name/order provide
/// progressively weaker fallbacks when monitors are unplugged or reconnected.
struct StudioWindowPlacement: Codable, Equatable {
    /// CoreGraphics' persistent display UUID. Unlike `NSScreenNumber`, this
    /// survives ordinary display reconfiguration and disambiguates two
    /// monitors that publish the same product name. Optional so workspace
    /// records saved without it, and Web Studio's, keep decoding.
    var displayUUID: String? = nil
    var displayID: String?
    var displayName: String?
    var displayIndex: Int
    var normalizedX: Double
    var normalizedY: Double
    var normalizedWidth: Double
    var normalizedHeight: Double
    /// Whether the window was in full screen as the app quit. Kept with the
    /// last session only; nil in a named workspace and in older records.
    var isFullScreen: Bool? = nil
    /// Whether it was minimized in the Dock then, kept the same way.
    var isMinimized: Bool? = nil

    /// Whether a window put back goes into full screen: only on the display
    /// it was on, never on another in place of one that is gone.
    func returnsToFullScreen(on currentDisplayUUID: String?) -> Bool {
        isFullScreen == true && displayUUID != nil && displayUUID == currentDisplayUUID
    }

    /// Left-to-right, top-to-bottom across the connected displays. Workspace
    /// restore matches saved windows in this order, and so does any command
    /// that has to name the other windows to the learner — both must agree,
    /// or "Window 2" would mean a different window in each.
    var onScreenSortKey: String {
        String(
            format: "%06d:%012.6f:%012.6f",
            displayIndex,
            normalizedX,
            normalizedY
        )
    }

    /// A window whose frame has not been recorded yet sorts last.
    static func onScreenSortKey(_ placement: StudioWindowPlacement?) -> String {
        placement?.onScreenSortKey ?? "999999"
    }
}

/// What one Studio window was showing, as opposed to how it was arranged:
/// the source in its Reader, the chat in its Chat pane, the doc in Docs, and
/// the Sources tab, and how each of them stands. Recorded beside the layout
/// when the app quits and put back at the next launch, an update's as any
/// other (product owner, 2026-12-31: "upon restart, the EXACT SAME view should
/// be shown"). None of this lives in `StudioWindowState.Snapshot`, which a new
/// window and another Mac take their layout from.
/// One place a window showed, for the ‹ › beside the traffic lights (product
/// owner, 2026-10-12, showing Codex's top left: "can do front and back
/// arrow"): the panes and what each shows in front, the notebook and how it
/// is laid out, and the Space's place, the course, the source, the chat and
/// the page on screen. Going back puts all of it back as it was.
struct StudioWindowPlace: Equatable {
    var centerTabGroups: StudioCenterTabGroups
    var notebook: NotebookWorkspace?
    var spaceDestinationKey: String
    var coursePageID: String?
    var readerArticleID: String?
    var chatSessionID: String?
    var openArtifactID: String?
    var pluginsLocation: PluginsPlaceLocation = .directory
    var canvasID: String?
    /// Which stay at the Space's place and in the Reader it was, so that very
    /// one comes back rather than the same place opened anew.
    var spaceVisitID = UUID()
    var readerVisit: StudioWindowState.ReaderVisit?
    var readerBackVisits: [StudioWindowState.ReaderVisit] = []
    /// `StudioWindowState.sideSpaces`.
    var sideSpaces: [UUID: StudioSideSpace] = [:]
    /// The tab in front of each place that had several.
    var frontTabs: [StudioPageTabs.Front] = []

    /// The tab of `tabs` in front then: with one tab only, its first.
    func frontTab(of tabs: StudioPageTabs) -> UUID {
        frontTabs.first { $0.key == tabs.key }?.id ?? tabs.originID
    }

    /// What makes two places two to the learner: which panes are in front
    /// and what they show. A fold, a pin or what waits behind another pane
    /// is not a move, so it never becomes a step back.
    struct Identity: Equatable {
        var activeTabs: [StudioCenterTab]
        var notebookID: String?
        /// Of every Space in front, in the panes' order.
        var spaceDestinationKeys: [String]
        var coursePageID: String?
        var readerArticleID: String?
        var chatSessionID: String?
        var openArtifactID: String?
        var pluginsLocation: PluginsPlaceLocation?
        var canvasID: String?
    }

    var identity: Identity {
        let activeTabs = centerTabGroups.groups.map(\.activeTab)
        let shows: (StudioCenterTab) -> Bool = { activeTabs.contains($0) }
        return Identity(
            activeTabs: activeTabs,
            notebookID: notebook?.notebookID,
            spaceDestinationKeys: centerTabGroups.groups.filter { $0.activeTab == .artifacts }.map { sideSpaces[$0.id]?.key ?? spaceDestinationKey },
            coursePageID: shows(.courses) ? coursePageID : nil,
            readerArticleID: shows(.reader) ? readerArticleID : nil,
            chatSessionID: shows(.chat) ? chatSessionID : nil,
            openArtifactID: shows(.notepad) ? openArtifactID : nil,
            pluginsLocation: shows(.plugins) ? pluginsLocation : nil,
            canvasID: shows(.knowledgeMap) ? canvasID : nil
        )
    }
}

/// A window's places behind and ahead of the one it shows, as a browser keeps
/// its pages: going somewhere new drops what was ahead.
struct StudioWindowPlaceHistory: Equatable {
    private(set) var back: [StudioWindowPlace] = []
    private(set) var forward: [StudioWindowPlace] = []
    static let limit = 50

    init(back: [StudioWindowPlace] = [], forward: [StudioWindowPlace] = []) {
        self.back = back
        self.forward = forward
    }

    var canGoBack: Bool { !back.isEmpty }
    var canGoForward: Bool { !forward.isEmpty }

    /// The window moved on from `previous` to a place of its own choosing.
    mutating func record(leaving previous: StudioWindowPlace) {
        back.append(previous)
        if back.count > Self.limit { back.removeFirst(back.count - Self.limit) }
        forward.removeAll()
    }

    /// The place before `current`, skipping any that look the same to the
    /// learner; `current` waits ahead.
    mutating func goBack(from current: StudioWindowPlace) -> StudioWindowPlace? {
        while let place = back.popLast() {
            guard place.identity != current.identity else { continue }
            forward.append(current)
            return place
        }
        return nil
    }

    /// The place `goBack` left, `current` going behind again.
    mutating func goForward(from current: StudioWindowPlace) -> StudioWindowPlace? {
        while let place = forward.popLast() {
            guard place.identity != current.identity else { continue }
            back.append(current)
            return place
        }
        return nil
    }
}

/// A window's ways back as a restart keeps them (product owner, 2027-01-01,
/// on ‹ after an update: "that is not saved", "which paper it came from").
struct StudioWindowHistory: Codable, Equatable {
    struct Visit: Codable, Equatable {
        var id: UUID
        var sourceID: String
        var shareKey: String
        /// The slide it was left at.
        var slide: SlideDeckRequest?
    }
    /// The pane the Reader covered (`StudioWindowState.ReaderCover`).
    struct Cover: Codable, Equatable {
        var pane: UUID
        var tab: StudioCenterTab
        var backDepth: Int
    }
    /// A `StudioWindowPlace`, its visits by their number in `visits`.
    struct Place: Codable, Equatable {
        var panes: [UUID]
        var layout: [String]
        var notebook: NotebookWorkspace?
        var spaceDestinationKey: String
        var coursePageID: String?
        var readerArticleID: String?
        var chatSessionID: String?
        var openArtifactID: String?
        var pluginPage: String?
        var canvasID: String?
        var spaceVisitID: UUID
        var readerVisit: Int?
        var readerBackVisits: [Int]
        var sideSpaces: [UUID: StudioSideSpace]?
        var frontTabs: [StudioPageTabs.Front]?
    }

    /// Every stay in the Reader named below, once.
    var visits: [Visit] = []
    /// The panes on screen, in order: a restart gives them new identities.
    var panes: [UUID] = []
    var readerVisitID: UUID?
    var readerBackVisits: [Int] = []
    var cover: Cover?
    var back: [Place] = []
    var forward: [Place] = []

    func visit(_ number: Int) -> StudioWindowState.ReaderVisit? {
        guard visits.indices.contains(number) else { return nil }
        let visit = visits[number]
        return .init(id: visit.id, sourceID: visit.sourceID, shareKey: visit.shareKey)
    }
}

struct StudioWindowContent: Codable, Equatable {
    var readerSourceID: String?
    var chatSessionID: String?
    var artifactID: String?
    var sidebarTab: String?
    /// The slide the Reader shows large.
    var slide: SlideDeckRequest? = nil
    /// The Space's place, by its key; nil for All.
    var spaceDestinationKey: String? = nil
    var coursePageID: String? = nil
    /// The plugin whose page shows, by its id; nil for the directory.
    var pluginPage: String? = nil
    var canvas: Canvas? = nil
    /// The panes with their side panes, which the layout's own record leaves
    /// out, and what each side pane shows, in the panes' order.
    var layout: [String]? = nil
    var sidePanes: [SidePane]? = nil
    /// The pane drawn alone across the window, by its place in the layout.
    var fullScreenPane: Int? = nil
    /// `StudioWindowState.marksForRestart`.
    var marks: [String: String]? = nil
    /// The web page the Reader shows over its source.
    var readerPage: StudioExternalReaderPage? = nil
    /// Where ‹ and › lead, in the window, its Reader and its Canvas.
    var history: StudioWindowHistory? = nil
    var canvasHistory: CanvasHistory? = nil
    /// The places with several tabs, and the panes of then, in order.
    var pageTabs: [StudioPageTabs]? = nil
    var panes: [UUID]? = nil
    var spaceBehind: StudioSpaceBehind? = nil
    /// `StudioWindowState.sideSpaces`, by the panes of then.
    var sideSpaces: [UUID: StudioSideSpace]? = nil

    struct CanvasHistory: Codable, Equatable {
        var stack: [String]
        var index: Int
        /// The part of each that showed when it was left.
        var views: [Canvas]
    }

    /// A canvas and the part of it on screen, in its own coordinates.
    struct Canvas: Codable, Equatable {
        var id: String
        var x: Double
        var y: Double
        var width: Double
        var height: Double

        init(id: String, view: KnowledgeMapViewport) {
            // A number that is none would fail the whole record.
            let numbers = [view.center.x, view.center.y, view.span.w, view.span.h].map { $0.isFinite ? $0 : 0 }
            self.id = id
            x = numbers[0]
            y = numbers[1]
            width = numbers[2]
            height = numbers[3]
        }

        var view: KnowledgeMapViewport {
            var view = KnowledgeMapViewport()
            view.center = (x, y)
            view.span = (width, height)
            return view
        }
    }

    struct SidePane: Codable, Equatable {
        var sourceID: String?
        /// The sources behind it, for its own ‹.
        var back: [String]? = nil
        var chatSessionID: String?
        var page: URL?
    }

    var isEmpty: Bool { self == StudioWindowContent() }
}

struct StudioSavedWorkspaceWindow: Codable, Equatable {
    var snapshot: StudioWindowState.Snapshot
    var placement: StudioWindowPlacement?
    /// Absent in records saved without it and in named workspaces, which
    /// describe an arrangement rather than a moment.
    var content: StudioWindowContent? = nil

    init(
        snapshot: StudioWindowState.Snapshot,
        placement: StudioWindowPlacement?,
        content: StudioWindowContent? = nil
    ) {
        self.snapshot = snapshot
        self.placement = placement
        self.content = content
    }

}

/// The windows that were open when the app last quit, so relaunching puts them
/// back rather than opening one empty Studio.
///
/// Deliberately local, and deliberately not an account row: this records
/// window frames and which panes sat in them, which belong to one Mac and one
/// display arrangement. Syncing it would drag a laptop's two-window layout onto
/// a desk with a different screen, and would fight the other Mac's own last
/// session every time either one quit. Named workspaces are the synced concept;
/// this is the unnamed one that only means something here.
enum StudioLastSessionStore {
    static let preferenceKey = Prefs.Studio.lastSessionWindows.name

    /// More Studio windows than anyone arranges by hand. The store is capped
    /// here, and the coordinator closes live windows past it, because a saved
    /// session that has grown beyond this is a bug's output, not a workspace:
    /// a launch that reopened the saved count on top of the windows SwiftUI
    /// had already restored, and a quit that saved the sum, once grew a library
    /// into 269 cascaded copies of two windows; a library that quit with seven
    /// windows opened by verification runs put six Studio windows back on every
    /// launch after it, all of them under a cap of twelve.
    /// Four is one or two windows on each of two displays; anything past that
    /// is left over from something that opened windows, not an arrangement.
    static let maximumWindows = 4

    /// `FOREVERLM_LAST_SESSION=0` in the environment turns the whole record
    /// off for that process: nothing is put back at launch and nothing is
    /// saved at quit. For launches that are not the learner's — a build script
    /// or a driver opening the Dev app to look at one change — whose windows
    /// would otherwise become the arrangement the next launch restores.
    static let environmentKey = "FOREVERLM_LAST_SESSION"

    static func isDisabled(by environment: [String: String] = ProcessInfo.processInfo.environment) -> Bool {
        guard let value = environment[environmentKey]?.trimmingCharacters(in: .whitespaces).lowercased() else {
            return false
        }
        return ["0", "off", "no", "false"].contains(value)
    }

    static func save(_ windows: [StudioSavedWorkspaceWindow]) {
        let windows = normalized(windows)
        guard !windows.isEmpty, let data = try? JSONEncoder().encode(windows) else {
            clear()
            return
        }
        Preferences.set(data, for: Prefs.Studio.lastSessionWindows)
    }

    static func load() -> [StudioSavedWorkspaceWindow] {
        guard let data = Preferences.value(Prefs.Studio.lastSessionWindows),
              let windows = try? JSONDecoder().decode([StudioSavedWorkspaceWindow].self, from: data)
        else { return [] }
        return normalized(windows)
    }

    /// Drops exact copies and caps the count. Two records with the same panes
    /// on the same frame describe one window sitting on top of itself, which
    /// is what an inflated session is made of; keeping the first of each and
    /// at most `maximumWindows` lets a library that already saved hundreds
    /// come back as a workable set, and the next quit saves that set.
    static func normalized(_ windows: [StudioSavedWorkspaceWindow]) -> [StudioSavedWorkspaceWindow] {
        var distinct: [StudioSavedWorkspaceWindow] = []
        for window in windows where !distinct.contains(window) {
            distinct.append(window)
            if distinct.count == maximumWindows { break }
        }
        return distinct
    }

    static func clear() {
        Preferences.reset(Prefs.Studio.lastSessionWindows)
    }

    /// Set when the app is about to quit for a relaunch it started itself, for
    /// the log to say so: every launch puts the saved content back. Read once
    /// and cleared.
    static let resumeContentKey = Prefs.Studio.lastSessionResumesContent.name

    static func requestContentResume() {
        Preferences.set(true, for: Prefs.Studio.lastSessionResumesContent)
    }

    static func consumeContentResumeRequest() -> Bool {
        guard let requested = Preferences.value(Prefs.Studio.lastSessionResumesContent) else { return false }
        Preferences.reset(Prefs.Studio.lastSessionResumesContent)
        return requested
    }
}

/// A named, synced whole-app workspace arrangement. Each view occupies its own
/// preference row so independently saved notebooks cannot overwrite one another.
struct StudioSavedWorkspaceView: Identifiable, Equatable {

    let id: String
    var name: String
    var createdAt: Double
    var windows: [StudioSavedWorkspaceWindow]

    var preferenceKey: String { Prefs.Families.workspaceViews.name(id) }
    var snapshot: StudioWindowState.Snapshot { windows[0].snapshot }

    var propertyList: [String] {
        let encoder = JSONEncoder()
        return ["v2", name, String(createdAt)] + windows.compactMap { window in
            guard let data = try? encoder.encode(window) else { return nil }
            return "window:" + data.base64EncodedString()
        }
    }

    init(id: String, name: String, createdAt: Double, snapshot: StudioWindowState.Snapshot) {
        self.init(
            id: id,
            name: name,
            createdAt: createdAt,
            windows: [.init(snapshot: snapshot, placement: nil)]
        )
    }

    init(
        id: String,
        name: String,
        createdAt: Double,
        windows: [StudioSavedWorkspaceWindow]
    ) {
        precondition(!windows.isEmpty)
        self.id = id
        self.name = name
        self.createdAt = createdAt
        self.windows = windows
    }

    init?(preferenceKey: String, value: Any) {
        guard preferenceKey.hasPrefix(Prefs.Families.workspaceViews.prefix),
              let values = value as? [String],
              let version = values.first,
              ["v1", "v2"].contains(version),
              values.count >= 3 else {
            return nil
        }
        let name = values[1]
        guard !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return nil
        }
        let keyID = String(preferenceKey.dropFirst(Prefs.Families.workspaceViews.prefix.count))
        id = keyID
        self.name = name
        createdAt = Double(values[2]) ?? 0
        if version == "v2" {
            let decoder = JSONDecoder()
            windows = values.compactMap { value in
                guard value.hasPrefix("window:"),
                      let data = Data(base64Encoded: String(value.dropFirst("window:".count))) else {
                    return nil
                }
                return try? decoder.decode(StudioSavedWorkspaceWindow.self, from: data)
            }
            guard !windows.isEmpty else { return nil }
        } else {
            guard let navigation = values.first(where: { $0.hasPrefix("navigation:") }) else {
                return nil
            }
            windows = [.init(
                snapshot: StudioWindowState.Snapshot(
                    centerTabGroups: values.compactMap {
                        $0.hasPrefix("group:") ? String($0.dropFirst("group:".count)) : nil
                    },
                    navigationRailVisible: navigation == "navigation:1"
                ),
                placement: nil
            )]
        }
    }
}

@Observable
@MainActor
final class StudioWorkspaceViewStore {
    static let shared = StudioWorkspaceViewStore()

    private(set) var views: [StudioSavedWorkspaceView] = []
    @ObservationIgnored private var remoteObserver: NSObjectProtocol?

    private init() {
        reload()
        remoteObserver = NotificationCenter.default.addObserver(
            forName: PreferenceStore.didChangeRemotely,
            object: nil,
            queue: .main
        ) { [weak self] note in
            let changed = note.userInfo?[PreferenceStore.changedKeysKey] as? Set<String> ?? []
            guard changed.contains(where: {
                $0.hasPrefix(Prefs.Families.workspaceViews.prefix)
            }) else { return }
            MainActor.assumeIsolated { self?.reload() }
        }
    }

    func reload() {
        views = Preferences.storage.rows(withPrefix: Prefs.Families.workspaceViews.prefix)
            .compactMap { key, value in
                StudioSavedWorkspaceView(preferenceKey: key, value: value)
            }
            .sorted {
                if $0.createdAt == $1.createdAt {
                    return $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
                }
                return $0.createdAt < $1.createdAt
            }
    }

    @discardableResult
    func save(name rawName: String, snapshot: StudioWindowState.Snapshot) -> Bool {
        save(
            name: rawName,
            windows: [.init(snapshot: snapshot, placement: nil)]
        )
    }

    @discardableResult
    func save(name rawName: String, windows: [StudioSavedWorkspaceWindow]) -> Bool {
        let name = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, !windows.isEmpty else { return false }
        let existing = views.first {
            $0.name.localizedCaseInsensitiveCompare(name) == .orderedSame
        }
        let saved = StudioSavedWorkspaceView(
            id: existing?.id ?? UUID().uuidString,
            name: name,
            createdAt: existing?.createdAt ?? Date().timeIntervalSince1970,
            windows: windows
        )
        Preferences.set(saved.propertyList, for: Prefs.Families.workspaceViews.key(saved.id))
        reload()
        return true
    }

    /// Renames a workspace in place, keeping its identity, creation order,
    /// and windows. Unlike `save(name:windows:)`, which matches by name and
    /// would mint a second workspace under the new name, this edits the one
    /// row. Refuses an empty name and a name another workspace already holds,
    /// so two menu items never read the same.
    @discardableResult
    func rename(_ view: StudioSavedWorkspaceView, to rawName: String) -> Bool {
        let name = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return false }
        if name == view.name { return true }
        let taken = views.contains {
            $0.id != view.id && $0.name.localizedCaseInsensitiveCompare(name) == .orderedSame
        }
        guard !taken else { return false }
        var renamed = view
        renamed.name = name
        Preferences.set(renamed.propertyList, for: Prefs.Families.workspaceViews.key(renamed.id))
        reload()
        return true
    }

    func delete(_ view: StudioSavedWorkspaceView) {
        Preferences.reset(Prefs.Families.workspaceViews.key(view.id))
        reload()
    }
}

/// Routes `StudioViewModel` navigation helpers to the key Studio window.
/// Views render from their own `StudioWindowState`; this registry is only the
/// imperative bridge for commands and workflows that predate multi-window state.
@Observable
@MainActor
final class StudioWindowRegistry {
    static let shared = StudioWindowRegistry()

    private(set) var activeState: StudioWindowState?
    @ObservationIgnored private var registeredStates: [UUID: StudioWindowState] = [:]
    /// True while one of the app's own windows that is not a Studio window — a
    /// popped-out Reader — is key. `activeState` still names the Studio window
    /// used last, which is where a request made in that window lands; this
    /// flag is what tells the chat router the request was not made there, so
    /// it can say where the chat went. Not observed: it flips on every focus
    /// change and no view renders from it.
    @ObservationIgnored private(set) var detachedWindowIsKey = false

    /// The windows' ids in the order they registered, for `get_app_context`.
    @ObservationIgnored private var registrationOrder: [UUID] = []

    private init() {}

    var states: [StudioWindowState] {
        Array(registeredStates.values)
    }

    func register(_ state: StudioWindowState, makeActive: Bool = false) {
        registeredStates[state.id] = state
        if !registrationOrder.contains(state.id) { registrationOrder.append(state.id) }
        if makeActive || activeState == nil {
            activeState = state
        }
        publishWindowNotebooks()
    }

    func activate(_ state: StudioWindowState) {
        registeredStates[state.id] = state
        if !registrationOrder.contains(state.id) { registrationOrder.append(state.id) }
        detachedWindowIsKey = false
        if activeState !== state {
            activeState = state
        }
        publishWindowNotebooks()
    }

    /// A registered window opened, left or swapped its notebook
    /// (`StudioWindowState.notebook`).
    func windowNotebookDidChange(_ state: StudioWindowState) {
        guard registeredStates[state.id] === state else { return }
        publishWindowNotebooks()
    }

    /// Tells MCP which notebook each window holds and which window is
    /// frontmost (`MCPAppWindows`, read by `get_app_context` alone).
    private func publishWindowNotebooks() {
        let windows = registrationOrder.compactMap { registeredStates[$0] }
        MCPAppWindows.publish(MCPAppWindows.ordered(
            notebookIDs: windows.map(\.NotebookID),
            frontmost: windows.firstIndex { $0 === activeState }
        ))
    }

    /// A window that stands for a Studio window became key — the chat popped
    /// out of it. Acting there is acting in that window, so it becomes the one
    /// requests route to; a window that has since closed is left closed rather
    /// than resurrected by its pop-out.
    func activateIfRegistered(_ state: StudioWindowState) {
        guard registeredStates[state.id] != nil else { return }
        activate(state)
    }

    func noteDetachedWindowIsKey(_ isKey: Bool) {
        detachedWindowIsKey = isKey
    }

    func unregister(_ state: StudioWindowState) {
        registeredStates.removeValue(forKey: state.id)
        registrationOrder.removeAll { $0 == state.id }
        if activeState === state {
            activeState = registeredStates.values.first
        }
        publishWindowNotebooks()
    }
}

/// A button on the Studio status banner besides Undo: `title` is its label,
/// and `run` receives the Studio window whose banner was pressed — the same
/// message shows in every window at once, so "here" is decided by the click,
/// not by the request. Nil when the banner sits on a window that is no Studio
/// window (a popped-out Reader), which has no panes to open anything in.
struct StudioToastAction {
    let title: String
    let run: @MainActor (StudioWindowState?) async -> Void

    /// "Open here" for a notice that names another window.
    static func openHere(_ run: @escaping @MainActor (StudioWindowState) async -> Void) -> StudioToastAction {
        StudioToastAction(title: "Open here") { window in
            guard let window else { return }
            await run(window)
        }
    }
}

/// One message `showToast` reported, kept in the Activity pane's App Log
/// rather than popped up over the window (product owner, 2026-11-24: "I
/// don't think we should have these things pop up in the middle of the
/// screen"), and never under the bell (2026-11-25: "should never be under
/// notifications"). It keeps its Undo and its second offer until used, so a notice
/// read a minute later can still be taken back.
struct StudioNotice: Identifiable {
    let id = UUID()
    let message: String
    let date: Date
    var undo: (() async -> Void)?
    var action: StudioToastAction?
    var isRead = false
}

enum ReviewChatPanelMode: String, CaseIterable, Codable, Hashable {
    case chat
    case sessions

    var title: String {
        switch self {
        case .chat: return "Chat"
        case .sessions: return "Sessions"
        }
    }
}

// MARK: - Sidebar Tab

enum StudioSidebarTab: String, CaseIterable, Codable {
    case articles = "Articles"
    case papers = "Papers"
    case books = "Books"
    case meetings = "Meetings"
    case podcasts = "Podcasts"
    case videos = "YouTube"
    case xPosts = "X"
    case substack = "Substack"

    /// Restores tabs saved before the Videos → YouTube rename, and before the
    /// Google Drive, Read AI and Zoom tabs were folded back into one Meetings
    /// tab. "Courses" names no tab since courses moved to their own pane
    /// (courses-design.md), so a stored order or hidden set drops it.
    ///
    /// All three provider raw values resolve to `.meetings`, and so does the
    /// pre-split "Meetings" value — which the split itself stranded, since
    /// nothing answered to that name while the two tabs existed. A saved order
    /// naming several providers therefore yields `.meetings` more than once;
    /// `reconciledOrder` de-duplicates, and every other reader is a `Set`.
    static func fromPersistedRawValue(_ raw: String) -> StudioSidebarTab? {
        if raw == "Videos" { return .videos }
        if raw == "Google Drive" || raw == "Read AI" || raw == "Zoom" { return .meetings }
        return StudioSidebarTab(rawValue: raw)
    }

    /// The source family a record belongs to: the Sources tab that lists it.
    /// Course material — a generated lesson, a course's own PDF — belongs to no
    /// family: it has no tab, lives on its course's page, and is searched with
    /// the rest of the library (courses-design.md).
    static func knowledgeTab(
        sourceType: StudioSourceType,
        url: String
    ) -> StudioSidebarTab? {
        switch sourceType {
        case .article, .manual, .unclassified:
            // Still an article in every other way (`SubstackPublications`).
            return SubstackPublications.isSubstackAddress(url) ? .substack : .articles
        case .paper: return .papers
        case .book: return .books
        case .course: return nil
        case .meeting: return .meetings
        case .podcast: return .podcasts
        case .video:
            // A Zoom recording is stored as a meeting from ingest onward, so
            // this arm is for one synced from a build that still typed it a
            // video: route it to the family it belongs to rather than to
            // YouTube, where nothing would ever show it.
            return ZoomRecordingService.isZoomRecordingURL(url) ? .meetings : .videos
        case .xPost: return .xPosts
        }
    }


    static func knowledgeTab(for article: StudioArticle) -> StudioSidebarTab? {
        knowledgeTab(sourceType: article.sourceType, url: article.url)
    }

    /// Completes a persisted tab order so it names every case exactly once.
    ///
    /// A saved order is a preference about *arrangement*, never about
    /// membership — hiding a tab is `hiddenTabs`, which is stored separately. So
    /// any case missing from the persisted array is appended rather than
    /// dropped: that heals orders written before a tab existed (or delivered by
    /// a partial sync) instead of letting them silently delete tabs. Meetings
    /// slots in right after Books rather than trailing at the very end.
    ///
    /// Must be applied at *every* assignment to the stored order, not just at
    /// load: adopting a short array verbatim persists it through `didSet` and
    /// makes the truncation permanent.
    static func reconciledOrder(_ persisted: [StudioSidebarTab]) -> [StudioSidebarTab] {
        var ordered = persisted.reduce(into: [StudioSidebarTab]()) { result, tab in
            if !result.contains(tab) { result.append(tab) }
        }
        for tab in StudioSidebarTab.allCases where !ordered.contains(tab) {
            if tab == .meetings, let anchorIndex = ordered.firstIndex(of: .books) {
                ordered.insert(tab, at: anchorIndex + 1)
            } else {
                ordered.append(tab)
            }
        }
        return ordered
    }

    /// Tabs fed wholly from outside the app by a plugin, rather than by
    /// the learner's own ingestion on this Mac. None today: Slack is read live
    /// through the plugin and files nothing. Meetings is deliberately not one
    /// even though Read AI and Zoom feed it: it is a source *family* with
    /// several providers behind it, so Settings draws their branded cards from
    /// `MeetingProvider.isPlugin` instead. The rule stays because the pin
    /// logic and Settings are written against it, so the next plugin-fed tab
    /// only has to answer here.
    var isPluginBacked: Bool { false }

    /// Tabs whose sources can only arrive once the learner sets something up:
    /// an account sign-in (Google Drive behind Meetings, X) or a registered
    /// ingest plugin (Read AI and Zoom behind Meetings). Studio keeps these
    /// off a new library's tab bar until there is evidence the integration is in
    /// use — a brand-new Studio showing a Meetings tab reads as "that app is
    /// connected" to someone who has connected nothing.
    ///
    /// Podcasts and YouTube are deliberately absent: both ingest from this Mac
    /// and both are steps in Getting Started, so their tabs are part of the
    /// first-run surface rather than a claim about a connected account.
    var requiresIntegrationSetup: Bool {
        switch self {
        case .meetings, .xPosts, .substack: return true
        default: return false
        }
    }

    /// Names the integration tabs whose one-time unpin has already run, so no
    /// tab is unpinned twice. Synced: a rebuild lands in a fresh preferences
    /// container, and a marker that does not survive that turns a one-time
    /// default into one the learner has to override after every build.
    static let integrationUnpinAppliedPreferenceKey = Prefs.Studio.integrationTabUnpinDefaultsApplied.name

    /// Names the integration tabs Studio unpinned on its own and the learner
    /// has not touched since — the only tabs eligible to be pinned back when
    /// the integration turns out to be in use. Synced for the same reason: it
    /// says which of the unpinned tabs are still Studio's call.
    static let autoUnpinnedIntegrationTabsPreferenceKey = Prefs.Studio.integrationTabsUnpinnedByDefault.name

    /// Plural noun for use mid-sentence ("Search 12 articles", "Refresh YouTube videos").
    /// Brand names keep their casing instead of being lowercased.
    var itemNoun: String {
        switch self {
        case .videos: return "videos from YouTube"
        case .xPosts: return "X posts"
        case .substack: return "Substack posts"
        default: return rawValue.lowercased()
        }
    }

    var icon: String {
        switch self {
        case .articles: return "doc.richtext"
        case .papers: return "doc.text.magnifyingglass"
        case .books: return "book.closed"
        case .meetings: return "person.2.wave.2"
        case .podcasts: return "headphones"
        case .videos: return "play.rectangle"
        case .xPosts: return "" // uses custom XLogoShape instead
        case .substack: return "bookmark" // where a symbol is needed; the tab bar draws SubstackLogoShape
        }
    }

    /// Full-color icon asset, rendered in place of the SF Symbol when present.
    /// Plugin tabs use their brand logos; the local source-type tabs use
    /// solid rounded-square badges drawn in the same idiom so the tab bar and
    /// Settings lists read as one family. X stays a bare monochrome logo by
    /// brand convention, so it is the lone custom-shape holdout.
    ///
    /// Meetings takes the family badge rather than any one provider's mark —
    /// the Google Drive, Read AI and Zoom logos moved onto the rows, where they
    /// say which provider a given series or session came from.
    var iconAsset: String? {
        switch self {
        case .articles: return "ArticlesIcon"
        case .papers: return "PapersIcon"
        case .books: return "BooksIcon"
        case .meetings: return "MeetingsIcon"
        case .videos: return "YouTubeIcon"
        case .podcasts: return "ApplePodcastsIcon"
        case .xPosts: return nil
        case .substack: return "SubstackIcon"
        }
    }

    var color: Color {
        switch self {
        case .articles: return .blue
        case .papers: return .teal
        case .books: return .orange
        case .meetings: return .teal
        case .podcasts: return .purple
        case .videos: return .red
        case .xPosts: return .primary
        case .substack: return .orange
        }
    }

    /// Tabs that render their items inside collapsible groups (book chapters,
    /// meeting series, video playlists). These paginate by group, not by
    /// individual item, so their sections stay coherent.
    var isGrouped: Bool {
        switch self {
        case .books, .meetings, .videos: return true
        default: return false
        }
    }

    /// The source type that articles in this tab have.
    var sourceType: StudioSourceType? {
        switch self {
        case .articles: return .article
        case .papers:   return .paper
        case .books:    return .book
        case .meetings: return .meeting
        case .podcasts: return .podcast
        case .videos:   return .video
        case .xPosts:   return .xPost
        case .substack: return .article
        }
    }
}

// MARK: - X Logo

/// The X logo drawn as a SwiftUI Shape using the official brand path.
struct XLogoShape: Shape {
    func path(in rect: CGRect) -> Path {
        // Official X logo path, original viewBox: 0 0 1200 1227
        let svgWidth: CGFloat = 1200
        let svgHeight: CGFloat = 1227
        let scale = min(rect.width / svgWidth, rect.height / svgHeight)
        let offsetX = rect.minX + (rect.width - svgWidth * scale) / 2
        let offsetY = rect.minY + (rect.height - svgHeight * scale) / 2

        func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: offsetX + x * scale, y: offsetY + y * scale)
        }

        var p = Path()

        // Outer shape
        p.move(to: pt(714.163, 519.284))
        p.addLine(to: pt(1160.89, 0))
        p.addLine(to: pt(1055.03, 0))
        p.addLine(to: pt(667.137, 450.887))
        p.addLine(to: pt(357.328, 0))
        p.addLine(to: pt(0, 0))
        p.addLine(to: pt(468.492, 681.821))
        p.addLine(to: pt(0, 1226.37))
        p.addLine(to: pt(105.866, 1226.37))
        p.addLine(to: pt(515.491, 750.218))
        p.addLine(to: pt(842.672, 1226.37))
        p.addLine(to: pt(1200, 1226.37))
        p.addLine(to: pt(714.137, 519.284))
        p.closeSubpath()

        // Inner cutout (rendered with even-odd fill rule)
        p.move(to: pt(569.165, 687.828))
        p.addLine(to: pt(521.697, 619.934))
        p.addLine(to: pt(144.011, 79.6944))
        p.addLine(to: pt(306.615, 79.6944))
        p.addLine(to: pt(611.412, 515.685))
        p.addLine(to: pt(658.88, 583.579))
        p.addLine(to: pt(1055.08, 1150.3))
        p.addLine(to: pt(892.476, 1150.3))
        p.closeSubpath()

        return p
    }
}

// MARK: - Substack Logo

/// Substack's mark: two bars over a ribbon, on its 24-point grid.
struct SubstackLogoShape: Shape {
    func path(in rect: CGRect) -> Path {
        let scale = min(rect.width, rect.height) / 24
        let origin = CGPoint(x: rect.midX - 12 * scale, y: rect.midY - 12 * scale)
        func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: origin.x + x * scale, y: origin.y + y * scale)
        }
        func bar(_ y: CGFloat) -> CGRect {
            CGRect(origin: pt(1.46, y), size: CGSize(width: 21.08 * scale, height: 2.836 * scale))
        }
        var p = Path()
        p.addRect(bar(0))
        p.addRect(bar(5.406))
        p.move(to: pt(1.46, 10.812))
        p.addLine(to: pt(1.46, 24))
        p.addLine(to: pt(12, 18.11))
        p.addLine(to: pt(22.54, 24))
        p.addLine(to: pt(22.54, 10.812))
        p.closeSubpath()
        return p
    }
}

// MARK: - Meeting plugin notice

/// The Meetings tab's one-line notice that a meeting plugin has gone quiet,
/// and the single action that goes with it.
///
/// Two different situations need different words and different actions, not one
/// "disconnected — reconnect" line. When no plugin exists for meetings that only
/// a plugin can bring in, the useful thing to hand over is the setup prompt
/// itself, filled in for that provider. When a plugin exists and has
/// reported trouble, the useful thing is what it reported.
struct MeetingPluginNotice: Equatable {
    /// A registered ingest plugin as the notice sees it: its name, and why
    /// it needs attention — nil while it is healthy.
    struct Plugin: Equatable {
        let name: String
        let trouble: String?
    }

    enum Action: Equatable {
        /// No plugin is registered for this provider, yet its meetings are
        /// in the library, so one ran once: copy the setup prompt filled in for
        /// it, asking the user's assistant to find and reconnect that plugin
        /// and to build one only if none is left.
        case copySetupPrompt
        /// No plugin exists and MCP isn't set up either, so there is no
        /// address to put in a prompt. The Build Your Own page explains the
        /// model and offers Set Up MCP.
        case openBuildYourOwn
        /// A plugin exists and reported trouble; the Plugins place lists
        /// what it said.
        case showPluginStatus
    }

    let provider: MeetingProvider
    let message: String
    let actionTitle: String
    let action: Action

    /// - Parameters:
    ///   - providersInUse: providers the library has meetings from.
    ///   - expectsSync: whether meetings from a provider can only keep arriving
    ///     through a plugin — Read AI always; Zoom only once a plugin has
    ///     pushed some, since a Zoom link can also be added by hand.
    ///   - plugins: every registered ingest plugin.
    ///   - hasMCPAddress: whether MCP is set up, so a prompt can be filled in.
    static func resolve(
        providersInUse: [MeetingProvider],
        expectsSync: (MeetingProvider) -> Bool,
        plugins: [Plugin],
        hasMCPAddress: Bool
    ) -> MeetingPluginNotice? {
        for provider in providersInUse where provider.isPlugin && expectsSync(provider) {
            let claiming = plugins.filter { provider.matches(connectorLabel: $0.name) }
            if claiming.isEmpty {
                return MeetingPluginNotice(
                    provider: provider,
                    message: "\(provider.displayName) meetings aren't syncing — get the plugin going again for the latest",
                    actionTitle: hasMCPAddress ? "Copy Setup Prompt" : "Set Up…",
                    action: hasMCPAddress ? .copySetupPrompt : .openBuildYourOwn
                )
            }
            // One healthy plugin for the provider is enough; an abandoned
            // second registration for it is not worth a banner.
            if claiming.contains(where: { $0.trouble == nil }) { continue }
            guard let troubled = claiming.first, let trouble = troubled.trouble else { continue }
            return MeetingPluginNotice(
                provider: provider,
                message: "\(troubled.name) \(trouble)",
                actionTitle: "Details",
                action: .showPluginStatus
            )
        }
        return nil
    }
}
