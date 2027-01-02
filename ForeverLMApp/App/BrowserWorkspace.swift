import AppKit
import Foundation
import Observation
import OSLog
import Security
import SwiftUI
import WebKit

// MARK: - Profiles

/// A named cookie jar.
///
/// The browser exists so a learner can be signed in to two Google accounts at
/// once — ChatGPT on one, the Google Drive plugin on another — and the
/// web has exactly one mechanism for that: separate website data stores.
/// The **Library** profile is `WKWebsiteDataStore.default()`, the jar Browser
/// and paper fetching share, so a publisher sign-in made there can serve an
/// explicit save or download. Every other profile is a persistent store of
/// its own (`WKWebsiteDataStore(forIdentifier:)`) that nothing else reads.
struct BrowserProfile: Codable, Identifiable, Hashable, Sendable {
    let id: UUID
    var name: String

    static let libraryID = UUID(uuidString: "6B1B9A6C-0F5B-4F9A-9C8E-000000000001")!
    static let library = BrowserProfile(id: libraryID, name: "Library")

    var isLibrary: Bool { id == Self.libraryID }
}

/// The profile list, persisted locally. Profiles are per Mac on purpose:
/// their data stores live on this disk and nothing else, so a synced list
/// would name jars another Mac does not have.
@MainActor
@Observable
final class BrowserProfileStore {
    /// The app's one profile list: every window's Browser pane and every
    /// linked page read the same jars, so a profile made in one window is
    /// offered in the next.
    static let shared = BrowserProfileStore()

    private let defaults: UserDefaults
    private(set) var profiles: [BrowserProfile]

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        var loaded: [BrowserProfile] = []
        if let data = Preferences.withStorage(defaults, { Preferences.value(Prefs.Readers.browserProfiles) }) as? Data,
           let decoded = try? JSONDecoder().decode([BrowserProfile].self, from: data) {
            loaded = decoded
        }
        profiles = Self.withLibraryFirst(loaded)
    }

    func profile(id: UUID) -> BrowserProfile? {
        profiles.first { $0.id == id }
    }

    /// Every profile but the given one: the jars a page could switch to. A
    /// linked page's "Use another account" offers these before it makes a new
    /// jar, because a profile signed in once keeps that sign-in on disk, and
    /// reassigning the page to it is the switch — no second login.
    func profiles(otherThan id: UUID) -> [BrowserProfile] {
        profiles.filter { $0.id != id }
    }

    /// Adds a profile with a fresh, empty data store. A blank or duplicate
    /// name gets a number so two jars are never indistinguishable in a menu.
    @discardableResult
    func add(name: String) -> BrowserProfile {
        let profile = BrowserProfile(id: UUID(), name: Self.uniqueName(name, among: profiles))
        profiles.append(profile)
        persist()
        return profile
    }

    func rename(_ id: UUID, to name: String) {
        guard id != BrowserProfile.libraryID,
              let index = profiles.firstIndex(where: { $0.id == id }) else { return }
        let others = profiles.filter { $0.id != id }
        profiles[index].name = Self.uniqueName(name, among: others)
        persist()
    }

    /// Forgets a profile and deletes its cookies, storage and caches. The
    /// caller closes the profile's tabs first: WebKit refuses to remove a
    /// store a live web view still holds.
    func remove(_ id: UUID) async {
        guard id != BrowserProfile.libraryID else { return }
        profiles.removeAll { $0.id == id }
        persist()
        do {
            try await WKWebsiteDataStore.remove(forIdentifier: id)
        } catch {
            Logger(subsystem: "com.foreverlm", category: "BrowserProfiles")
                .error("Removing a browser profile's website data failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    func dataStore(for profile: BrowserProfile) -> WKWebsiteDataStore {
        profile.isLibrary ? .default() : WKWebsiteDataStore(forIdentifier: profile.id)
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(profiles) {
            Preferences.withStorage(defaults) { Preferences.set(data, for: Prefs.Readers.browserProfiles) }
        }
    }

    static func withLibraryFirst(_ profiles: [BrowserProfile]) -> [BrowserProfile] {
        var result = profiles.filter { !$0.isLibrary }
        result.insert(.library, at: 0)
        return result
    }

    static func uniqueName(_ proposed: String, among profiles: [BrowserProfile]) -> String {
        let trimmed = proposed.trimmingCharacters(in: .whitespacesAndNewlines)
        let base = trimmed.isEmpty ? "Profile" : trimmed
        let taken = Set(profiles.map { $0.name.lowercased() })
        if !taken.contains(base.lowercased()) { return base }
        var suffix = 2
        while taken.contains("\(base) \(suffix)".lowercased()) { suffix += 1 }
        return "\(base) \(suffix)"
    }
}

/// Which browser profile a linked page — a Codex site, a Claude artifact, a
/// Google Doc in the Docs and Sites panes — opens under. Unassigned pages use
/// Library, the jar those panes have always shared with the readers; a page
/// assigned to a profile signs in as that profile does. Local, like the
/// profiles themselves: the jars are on this Mac.
@MainActor
@Observable
final class LinkedPageProfiles {
    static let key = Prefs.Readers.browserLinkedPageProfiles.name
    static let shared = LinkedPageProfiles()

    private let defaults: UserDefaults
    private var assignments: [String: String]

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        assignments = Preferences.withStorage(defaults) { Preferences.value(Prefs.Readers.browserLinkedPageProfiles) } as? [String: String] ?? [:]
    }

    /// The profile the page opens under; Library when none is assigned or
    /// the assigned profile no longer exists.
    func profile(for artifactID: String, in store: BrowserProfileStore) -> BrowserProfile {
        guard let raw = assignments[artifactID], let id = UUID(uuidString: raw),
              let profile = store.profile(id: id) else { return .library }
        return profile
    }

    func assign(_ profileID: UUID?, to artifactID: String) {
        if let profileID, profileID != BrowserProfile.libraryID {
            assignments[artifactID] = profileID.uuidString
        } else {
            assignments.removeValue(forKey: artifactID)
        }
        Preferences.withStorage(defaults) { Preferences.set(assignments, for: Prefs.Readers.browserLinkedPageProfiles) }
    }
}

// MARK: - Tabs

/// One page in one profile. The web view is created the first time the tab
/// is shown, so a restored session of twenty tabs costs one web process at
/// launch, not twenty.
@MainActor
@Observable
final class BrowserTab: Identifiable {
    let id: UUID
    let profileID: UUID
    /// What the address bar shows before the first navigation commits, and
    /// what a restored tab loads when it is first shown.
    var requestedURL: URL?
    var url: URL?
    var title = ""
    var canGoBack = false
    var canGoForward = false
    var isLoading = false
    var estimatedProgress = 0.0
    var hasOnlySecureContent = false
    /// The last navigation failure, cleared by the next load that commits.
    var loadErrorMessage: String?
    /// The page that asked for a passkey while this app cannot answer one
    /// (`BrowserPasskeySupport`), for the pane to offer in the default
    /// browser. Cleared by a load the learner starts, a commit on another
    /// host, or the notice's own ×.
    var passkeyRequestURL: URL?
    /// True for the tab a chat opened and drives (`StudioChatBrowserAgent`).
    /// The strip marks it, and it renders in the chat's hidden host while no
    /// pane shows it.
    var isDrivenByChat = false
    /// Ask for changes is on: the site's page is picking an element
    /// (`BrowserSitePage`). A new page ends it.
    private(set) var isPickingElement = false
    /// The page on screen is a PDF the web view shows itself (a publisher's
    /// `main.pdf` on its asset host), not a web page. Add to Sources then
    /// keeps that PDF (`keepShownPDF`) instead of adding its address.
    var showsPDF = false
    /// Where a library site's page stands, as the page last reported it
    /// (`BrowserSitePage.placeScript`): what the chat is told it shows. Kept
    /// with the site it came from, so a new site's page never reads the last
    /// one's place before it reports its own.
    var sitePlace: (siteID: String, text: String)?

    @ObservationIgnored private(set) var webView: WKWebView?
    @ObservationIgnored fileprivate var controller: BrowserTabController?

    init(id: UUID = UUID(), profileID: UUID, requestedURL: URL?) {
        self.id = id
        self.profileID = profileID
        let url = requestedURL.map(WebLinkOpening.removingUTMSource)
        self.requestedURL = url
        self.url = url
    }

    var displayTitle: String {
        if !title.isEmpty { return title }
        if let host = (url ?? requestedURL)?.host { return host }
        return "New Tab"
    }

    fileprivate func attach(_ webView: WKWebView, controller: BrowserTabController) {
        self.webView = webView
        self.controller = controller
    }

    /// Ask for changes on or off, carried into the page's own world.
    func setPickingElement(_ on: Bool) {
        guard isPickingElement != on else { return }
        isPickingElement = on
        webView?.evaluateJavaScript(
            "window.__foreverlmSitePick && window.__foreverlmSitePick(\(on ? "true" : "false"));",
            in: nil,
            in: LinkedDocWebView.selectionContentWorld,
            completionHandler: nil
        )
    }

    /// The page ended picking (a pick sent, Escape) or a new page began.
    func pickingEnded() {
        isPickingElement = false
    }

    /// See `BrowserTabController.fetchPaperPDFFromPage`.
    func fetchPaperPDFFromPage() async {
        await controller?.fetchPaperPDFFromPage()
    }

    /// See `BrowserTabController.keepShownPDF`.
    func keepShownPDF(intoNotebook notebookID: String?) async -> StudioViewModel.NotebookImportOutcome? {
        await controller?.keepShownPDF(explicit: true, intoNotebook: notebookID)
    }

    fileprivate func detach() {
        MCPOpenSitePages.remove(tabID: id)
        controller?.stop()
        controller = nil
        webView?.navigationDelegate = nil
        webView?.uiDelegate = nil
        webView?.stopLoading()
        webView = nil
    }
}

/// A restored session: which pages were open, in which profiles.
struct BrowserSessionSnapshot: Codable, Equatable {
    struct Tab: Codable, Equatable {
        var profileID: UUID
        var url: URL?
        var title: String
    }

    var tabs: [Tab]
    var activeIndex: Int?
}

// MARK: - Workspace

/// The tabs of one window's Browser pane.
///
/// One workspace per Studio window: an `NSView` has one superview, so two
/// windows showing the Browser tab cannot share web views. The first
/// workspace created in a launch restores the saved session and is the one
/// that keeps saving it; later windows start with a blank tab.
@MainActor
@Observable
final class BrowserWorkspace {
    static let sessionKey = Prefs.Readers.browserSession.name

    /// New tabs start in Library, where saving or downloading a source can
    /// reuse the tab's authenticated session.
    nonisolated static let newTabProfileID = BrowserProfile.libraryID

    let profiles: BrowserProfileStore
    private(set) var tabs: [BrowserTab] = []
    var activeTabID: UUID? {
        didSet { persistSession() }
    }
    /// Emitted for the pane to show as a toast: a finished download, a
    /// refused popup.
    var notice: BrowserNotice?

    private let defaults: UserDefaults
    private let persistsSession: Bool
    /// Whether WebKit can answer a page's passkey call in this process; when
    /// it cannot, every tab's page reports the call instead.
    let answersPasskeys: Bool

    struct BrowserNotice: Equatable {
        let message: String
        let token = UUID()
    }

    // MARK: Per-window registry

    private static var byWindow: [UUID: BrowserWorkspace] = [:]
    private static var sessionOwnerWindow: UUID?
    /// Side browsers (`StudioCenterTab.secondaryBrowser`): one workspace per
    /// pane, with the window that pane is in, so pruning one window's panes
    /// never closes another's. They neither restore nor save the session.
    private static var bySidePane: [UUID: (window: UUID, workspace: BrowserWorkspace)] = [:]

    /// The workspace of the side browser in `paneID`'s pane, made the first
    /// time with one tab on `url` (blank when nil).
    static func forSidePane(
        _ paneID: UUID, inWindow windowID: UUID, startingAt url: URL?, profileID: UUID = BrowserWorkspace.newTabProfileID
    ) -> BrowserWorkspace {
        if let existing = bySidePane[paneID] { return existing.workspace }
        let workspace = BrowserWorkspace(profiles: BrowserProfileStore.shared)
        workspace.openTab(url: url, profileID: profileID)
        bySidePane[paneID] = (windowID, workspace)
        return workspace
    }

    /// A side browser's workspace if its pane has drawn, without making one.
    static func existing(forSidePane paneID: UUID) -> BrowserWorkspace? {
        bySidePane[paneID]?.workspace
    }

    /// The side browser of `pane` goes to `newPane` with its tabs; one already
    /// there gets its tabs beside its own.
    static func moveSidePane(from pane: UUID, to newPane: UUID) {
        guard pane != newPane, let moved = bySidePane.removeValue(forKey: pane) else { return }
        guard let there = bySidePane[newPane]?.workspace else {
            bySidePane[newPane] = moved
            return
        }
        let front = moved.workspace.activeTab?.id
        for tab in moved.workspace.tabs {
            there.openTab(url: tab.url ?? tab.requestedURL, profileID: tab.profileID, activate: tab.id == front)
        }
    }

    /// Lets go of `windowID`'s side browsers whose panes are gone, and with
    /// them their web views.
    static func releaseSidePanes(inWindow windowID: UUID, keeping live: Set<UUID>) {
        bySidePane = bySidePane.filter { $0.value.window != windowID || live.contains($0.key) }
    }

    /// The workspace a chat's tab joins: the front Studio window's, so the
    /// tab is where the learner looks when the chat's preview is clicked;
    /// failing a registered window, the one that owns the session.
    static func forChatTabs() -> BrowserWorkspace {
        let registry = StudioWindowRegistry.shared
        if let active = registry.activeState { return forWindow(active.id) }
        if let owner = sessionOwnerWindow { return forWindow(owner) }
        if let any = registry.states.first { return forWindow(any.id) }
        // No Studio window registered — a chat outside one. A workspace of
        // its own, so it neither claims nor restores the saved session.
        return BrowserWorkspace(profiles: BrowserProfileStore.shared)
    }

    /// The Studio window whose Browser pane shows a workspace's tabs.
    static func windowID(of workspace: BrowserWorkspace) -> UUID? {
        byWindow.first { $0.value === workspace }?.key
    }

    /// The workspace a Studio window already has, without creating one: a
    /// look at what the Browser shows must not claim the saved session.
    static func existing(forWindow windowID: UUID) -> BrowserWorkspace? {
        byWindow[windowID]
    }

    /// The workspace for a Studio window, created on first use.
    static func forWindow(_ windowID: UUID) -> BrowserWorkspace {
        if let existing = byWindow[windowID] { return existing }
        let ownsSession = sessionOwnerWindow == nil
        if ownsSession { sessionOwnerWindow = windowID }
        let workspace = BrowserWorkspace(
            profiles: BrowserProfileStore.shared,
            defaults: .standard,
            restoreSession: ownsSession,
            persistSession: ownsSession
        )
        byWindow[windowID] = workspace
        return workspace
    }

    init(
        profiles: BrowserProfileStore,
        defaults: UserDefaults = .standard,
        restoreSession: Bool = false,
        persistSession: Bool = false,
        answersPasskeys: Bool = BrowserPasskeySupport.appAnswersPasskeys
    ) {
        self.profiles = profiles
        self.defaults = defaults
        self.persistsSession = persistSession
        self.answersPasskeys = answersPasskeys
        if restoreSession,
           let data = Preferences.withStorage(defaults, { Preferences.value(Prefs.Readers.browserSession) }) as? Data,
           let snapshot = try? JSONDecoder().decode(BrowserSessionSnapshot.self, from: data) {
            restore(snapshot)
        }
    }

    var activeTab: BrowserTab? {
        guard let activeTabID else { return nil }
        return tabs.first { $0.id == activeTabID }
    }

    func profile(for tab: BrowserTab) -> BrowserProfile {
        profiles.profile(id: tab.profileID) ?? .library
    }

    func tabs(in profileID: UUID) -> [BrowserTab] {
        tabs.filter { $0.profileID == profileID }
    }

    // MARK: Opening and closing

    /// Opens a tab. `beside` puts it right after a tab — where a popup or a
    /// "new tab" from a page belongs — rather than at the end of the strip.
    @discardableResult
    func openTab(
        url: URL?,
        profileID: UUID = BrowserWorkspace.newTabProfileID,
        beside anchor: BrowserTab? = nil,
        activate: Bool = true
    ) -> BrowserTab {
        let resolvedProfile = profiles.profile(id: profileID) ?? .library
        let tab = BrowserTab(profileID: resolvedProfile.id, requestedURL: url)
        if let anchor, let index = tabs.firstIndex(where: { $0.id == anchor.id }) {
            tabs.insert(tab, at: index + 1)
        } else {
            tabs.append(tab)
        }
        if activate || activeTabID == nil {
            activeTabID = tab.id
        } else {
            persistSession()
        }
        return tab
    }

    func select(_ tab: BrowserTab) {
        guard tabs.contains(where: { $0.id == tab.id }) else { return }
        activeTabID = tab.id
    }

    /// Closes a tab and, when it was the active one, moves to its right-hand
    /// neighbour, or the left-hand one at the end of the strip.
    func close(_ tab: BrowserTab) {
        guard let index = tabs.firstIndex(where: { $0.id == tab.id }) else { return }
        tabs.remove(at: index)
        tab.detach()
        if activeTabID == tab.id {
            if tabs.isEmpty {
                activeTabID = nil
            } else {
                activeTabID = tabs[min(index, tabs.count - 1)].id
            }
        } else {
            persistSession()
        }
    }

    /// Closes every tab in a profile — the step before the profile itself
    /// can be removed.
    func closeTabs(in profileID: UUID) {
        for tab in tabs(in: profileID) { close(tab) }
    }

    /// Removes a profile: its tabs first, then the store behind them.
    func removeProfile(_ id: UUID) async {
        closeTabs(in: id)
        await profiles.remove(id)
    }

    // MARK: Navigation

    /// Loads what the learner typed into the address bar.
    func load(address: String, in tab: BrowserTab) {
        guard let url = Self.resolveAddress(address) else { return }
        load(url, in: tab)
    }

    func load(_ address: URL, in tab: BrowserTab) {
        let url = WebContentFilter.filteredSearch(WebLinkOpening.removingUTMSource(address))
        tab.requestedURL = url
        tab.loadErrorMessage = nil
        tab.passkeyRequestURL = nil
        if let webView = tab.webView {
            webView.load(URLRequest(url: url))
        } else {
            tab.url = url
            persistSession()
        }
    }

    /// The web view for a tab, created on first request in the tab's
    /// profile and started on the tab's URL.
    func webView(for tab: BrowserTab) -> WKWebView {
        if let webView = tab.webView { return webView }
        let configuration = WKWebViewConfiguration()
        SharedWebKit.applySharedProcessPool(to: configuration)
        configuration.websiteDataStore = profiles.dataStore(for: profile(for: tab))
        configuration.preferences.isElementFullscreenEnabled = true
        configuration.preferences.javaScriptCanOpenWindowsAutomatically = true
        BrowserBlobDownloads.install(in: configuration.userContentController)
        // A YouTube player a page embeds shows no suggestions; a popup copies
        // this configuration, rule list included.
        YouTubeDistractionFilter.attach(to: configuration.userContentController)
        if !answersPasskeys {
            // A popup copies its opener's configuration, controller included,
            // so this is the one place the script and handler are installed.
            BrowserPasskeySupport.installReporting(in: configuration.userContentController, workspace: self)
        }
        // A library site's page gets the site pane's selection bar and
        // element picker; every other page runs nothing of ours.
        BrowserSitePage.install(in: configuration.userContentController, for: tab)
        let webView = makeWebView(configuration: configuration, for: tab)
        if let url = tab.requestedURL ?? tab.url {
            webView.load(URLRequest(url: url))
        }
        return webView
    }

    /// A popup (`window.open`, `target="_blank"`) becomes a tab beside the
    /// page that opened it, in the same profile. WebKit hands over the
    /// configuration the popup must be created with — that is what ties the
    /// new page to the opener's session, which is how a "Continue with
    /// Google" popup signs the opener in.
    func openPopup(from opener: BrowserTab, configuration: WKWebViewConfiguration) -> WKWebView {
        let tab = openTab(url: nil, profileID: opener.profileID, beside: opener, activate: true)
        return makeWebView(configuration: configuration, for: tab)
    }

    private func makeWebView(configuration: WKWebViewConfiguration, for tab: BrowserTab) -> WKWebView {
        let webView = ForeverLMWebView(frame: .zero, configuration: configuration)
        // A page's own text field keeps Ctrl+F as "move forward".
        webView.findTakesControlF = false
        // The stock WKWebView agent lacks Safari's version tokens, and Google's
        // sign-in refuses agents it takes for an embedded view.
        webView.customUserAgent = SharedWebKit.desktopSafariUserAgent
        webView.allowsBackForwardNavigationGestures = true
        webView.allowsMagnification = true
        let controller = BrowserTabController(tab: tab, workspace: self)
        webView.navigationDelegate = controller
        webView.uiDelegate = controller
        controller.observe(webView)
        tab.attach(webView, controller: controller)
        return webView
    }

    // MARK: Passkeys

    /// A page in one of the tabs called `navigator.credentials` for a
    /// passkey. Marks that tab so the pane can offer the page in the default
    /// browser, where the call is answered.
    func passkeyRequested(in webView: WKWebView) {
        guard let tab = tabs.first(where: { $0.webView === webView }) else { return }
        tab.passkeyRequestURL = webView.url ?? tab.url ?? tab.requestedURL
    }

    // MARK: Session

    func persistSession() {
        guard persistsSession else { return }
        let snapshot = BrowserSessionSnapshot(
            tabs: tabs.map { .init(profileID: $0.profileID, url: $0.url ?? $0.requestedURL, title: $0.title) },
            activeIndex: tabs.firstIndex { $0.id == activeTabID }
        )
        if let data = try? JSONEncoder().encode(snapshot) {
            Preferences.withStorage(defaults) { Preferences.set(data, for: Prefs.Readers.browserSession) }
        }
    }

    private func restore(_ snapshot: BrowserSessionSnapshot) {
        let known = Set(profiles.profiles.map(\.id))
        tabs = snapshot.tabs.map { saved in
            let tab = BrowserTab(
                profileID: known.contains(saved.profileID) ? saved.profileID : BrowserProfile.libraryID,
                requestedURL: saved.url
            )
            tab.title = saved.title
            return tab
        }
        if let index = snapshot.activeIndex, tabs.indices.contains(index) {
            activeTabID = tabs[index].id
        } else {
            activeTabID = tabs.first?.id
        }
    }

    // MARK: Addresses

    /// What the address bar means. A scheme is taken as typed; a bare host
    /// or path becomes https; anything with a space, or with no dot and no
    /// port, is a search.
    static func resolveAddress(_ text: String) -> URL? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if trimmed.range(of: #"^[A-Za-z][A-Za-z0-9+.-]*://"#, options: .regularExpression) != nil,
           let url = URL(string: trimmed) {
            return url
        }
        if trimmed.lowercased().hasPrefix("about:"), let url = URL(string: trimmed) {
            return url
        }
        if trimmed.contains(" ") {
            return searchURL(for: trimmed)
        }
        let hostPart = trimmed.split(separator: "/", maxSplits: 1).first.map(String.init) ?? trimmed
        let looksLikeHost = hostPart == "localhost"
            || hostPart.hasPrefix("localhost:")
            || hostPart.contains(".")
            || hostPart.range(of: #"^\d{1,3}(\.\d{1,3}){3}(:\d+)?$"#, options: .regularExpression) != nil
        if looksLikeHost, let url = URL(string: "https://\(trimmed)"), url.host != nil {
            return url
        }
        return searchURL(for: trimmed)
    }

    static func searchURL(for query: String) -> URL? {
        var components = URLComponents(string: "https://www.google.com/search")
        components?.queryItems = [URLQueryItem(name: "q", value: query)]
        return components?.url
    }

    /// The address bar's text for a page: the scheme is dropped for https,
    /// which is the default, and kept for anything else, so the learner sees
    /// an http page for what it is.
    static func displayAddress(for url: URL?) -> String {
        guard let url else { return "" }
        var text = url.absoluteString
        if url.scheme?.lowercased() == "https" {
            text = String(text.dropFirst("https://".count))
        }
        if text.hasSuffix("/"), url.path == "/" || url.path.isEmpty, url.query == nil, url.fragment == nil {
            text.removeLast()
        }
        return text
    }
}

// MARK: - Page policy

/// What a click and a response become, in every ForeverLM web view: a Browser
/// tab and a source's reader follow the same rules, which are a browser's.
///
/// A page is shown whatever its address looks like. The address never
/// decides that a link is a PDF: SSRN's Download This Paper
/// (`Delivery.cfm/….pdf`) answers with a page first — a Cloudflare check, a
/// sign-in — and a guess would save that page as the paper where any browser
/// would run it and receive the file. Only the response decides: a PDF on a
/// paper's page is caught and attached to the paper, another file goes to Downloads, a page is shown.
enum WebPagePolicy {
    enum ActionDecision: Equatable {
        case allow
        case download
        /// `mailto:`, `zoommtg:` and the like belong to another app.
        case openInOtherApp
        case cancel
        /// A YouTube video the page would leave for: it plays in the Reader's
        /// one-video player instead (`YouTubeContainment`).
        case openYouTubeVideo(URL)
        /// A page of YouTube's own that is not a video — the home feed, a
        /// channel, search: it does not open inside ForeverLM.
        case refuseYouTubePage
    }

    enum ResponseDecision: Equatable {
        case show
        /// A file to save to Downloads.
        case download
        /// A PDF the web view's paper is waiting for.
        case capturePDF
    }

    /// Schemes a web view renders itself.
    static func isWebScheme(_ url: URL) -> Bool {
        guard let scheme = url.scheme?.lowercased() else { return false }
        return ["http", "https", "about", "blob", "data", "javascript", "file"].contains(scheme)
    }

    static func action(
        for url: URL?,
        isLinkActivated: Bool,
        isMainFrame: Bool,
        shouldPerformDownload: Bool
    ) -> ActionDecision {
        guard let url else { return .allow }
        if !isWebScheme(url) {
            // Only a click the learner made hands an address to another app,
            // and `openInOtherApp(_:)` asks first. A page's own script or a
            // redirect never does (security audit, 2026-11-12).
            return isLinkActivated ? .openInOtherApp : .cancel
        }
        // A frame's YouTube player stays; its suggestions are hidden
        // (`YouTubeDistractionFilter`). The page itself never becomes YouTube.
        if isMainFrame {
            switch YouTubeContainment.decision(for: url) {
            case .video(let watchURL): return .openYouTubeVideo(watchURL)
            case .refused: return .refuseYouTubePage
            case .notYouTube: break
            }
        }
        return shouldPerformDownload ? .download : .allow
    }

    /// Schemes another app opens without asking, as Safari does: writing an
    /// email is all they can start.
    static let schemesOpenedWithoutAsking: Set<String> = ["mailto"]

    /// Whether handing `url` to another app needs the learner's yes first.
    static func needsConfirmationToOpenInOtherApp(_ url: URL) -> Bool {
        !schemesOpenedWithoutAsking.contains(url.scheme?.lowercased() ?? "")
    }

    /// Hands a clicked link with a scheme of another app's (`zoommtg:`,
    /// `tel:`, an App Store link) to macOS, after asking, as Safari does: a
    /// page can name any scheme an installed app registered, and some of them
    /// act on arrival.
    @MainActor
    static func openInOtherApp(_ url: URL, window: NSWindow?) {
        guard needsConfirmationToOpenInOtherApp(url) else {
            NSWorkspace.shared.open(url)
            return
        }
        let scheme = url.scheme ?? ""
        let appName = NSWorkspace.shared.urlForApplication(toOpen: url)
            .map { FileManager.default.displayName(atPath: $0.path) }
            .map { $0.hasSuffix(".app") ? String($0.dropLast(4)) : $0 }
        guard let appName else {
            library?.showToast("No app on this Mac opens \(scheme): links.")
            return
        }
        let alert = NSAlert()
        alert.messageText = "Open this link in \(appName)?"
        alert.informativeText = "The page wants to open a \(scheme): link in another app."
        alert.addButton(withTitle: "Open")
        alert.addButton(withTitle: "Cancel")
        if let window {
            alert.beginSheetModal(for: window) { response in
                if response == .alertFirstButtonReturn { NSWorkspace.shared.open(url) }
            }
        } else {
            AppModal.show(alert) { response in
                if response == .alertFirstButtonReturn { NSWorkspace.shared.open(url) }
            }
        }
    }

    /// A saved YouTube video opens as its source; any unsaved watch address
    /// stays in Browser, where it may be added to Sources.
    @MainActor
    static func openYouTubeVideo(_ watchURL: URL) {
        library?.openWebCitation(watchURL)
    }

    /// Why a click on one of YouTube's other pages did nothing.
    @MainActor
    static func refuseYouTubePage() {
        library?.showToast(YouTubeContainment.refusalMessage)
    }

    /// - Parameter capturesPDFs: whether this web view shows a paper still
    ///   waiting for its PDF, so a PDF it receives is that paper's.
    static func response(
        url: URL?,
        mimeType: String?,
        contentDisposition: String?,
        canShowMIMEType: Bool,
        capturesPDFs: Bool
    ) -> ResponseDecision {
        let mime = mimeType?.lowercased() ?? ""
        let disposition = contentDisposition?.lowercased() ?? ""
        let isAttachment = disposition.contains("attachment")
        if isPDF(url: url, mimeType: mime, contentDisposition: disposition) {
            if capturesPDFs { return .capturePDF }
            return isAttachment || !canShowMIMEType ? .download : .show
        }
        if !canShowMIMEType || isAttachment { return .download }
        return .show
    }

    /// A PDF by its type, or a generic binary a publisher names as one.
    static func isPDF(url: URL?, mimeType: String, contentDisposition: String) -> Bool {
        if mimeType == "application/pdf" || mimeType == "application/x-pdf" { return true }
        let genericBinary = ["application/octet-stream", "binary/octet-stream", "application/force-download", "application/download"]
        guard genericBinary.contains(mimeType) else { return false }
        return contentDisposition.contains(".pdf") || url?.pathExtension.lowercased() == "pdf"
    }

    /// The library the web views attach captured PDFs to. The Studio's view
    /// model, set by the first reader or Browser pane to appear; weak, so a
    /// torn-down model is never written to.
    @MainActor static weak var library: StudioViewModel?

    /// The paper whose page this is, while it still needs a PDF. A Browser
    /// tab uses it to catch the PDF a paper's own page hands over; the reader
    /// knows its paper already.
    /// The bytes of a web archive's main resource (`createWebArchiveData`):
    /// for a PDF the web view shows, the PDF as the server sent it.
    nonisolated static func mainResourceData(ofWebArchive archive: Data) -> Data? {
        guard let plist = try? PropertyListSerialization.propertyList(from: archive, format: nil) as? [String: Any],
              let main = plist["WebMainResource"] as? [String: Any] else { return nil }
        return main["WebResourceData"] as? Data
    }

    nonisolated static func looksLikePDF(_ data: Data) -> Bool {
        data.prefix(1024).range(of: Data("%PDF-".utf8)) != nil
    }

    /// A file name for a shown PDF: the address's own, ending in `.pdf`.
    /// A generic `main.pdf` (Elsevier's asset host) is named for the paper's
    /// PII in the path instead, so two papers' files never share a name.
    nonisolated static func shownPDFFilename(for url: URL) -> String {
        let components = url.pathComponents.filter { $0 != "/" }
        var name = components.last ?? "paper.pdf"
        if ["main.pdf", "pdf", "download", "fulltext.pdf", "content.pdf"].contains(name.lowercased()),
           components.count >= 2 {
            name = components[components.count - 2] + ".pdf"
        }
        if !name.lowercased().hasSuffix(".pdf") { name += ".pdf" }
        return name.replacingOccurrences(of: ":", with: "_")
    }

    @MainActor
    static func paperNeedingPDF(onPage pageURL: URL?) -> String? {
        guard let pageURL, let library,
              let scheme = pageURL.scheme?.lowercased(), scheme == "http" || scheme == "https" else { return nil }
        let key = SourceDiscovery.normalizedURL(pageURL.absoluteString)
        return library.articles.first {
            SourceDiscovery.normalizedURL($0.url) == key
                && (($0.sourceType == .paper
                        && $0.paperAttentionReason(hasUsablePDF: $0.cachedHasUsablePDF) == .pdfNeeded)
                    || awaitsDocumentPDF(sourceType: $0.sourceType, isUnreadable: $0.hasPaywallMarker || $0.state == .error))
        }?.id
    }

    /// An article the app could not read (`isUnreadable`: an error state or a
    /// paywall marker), which takes a PDF the learner brings as its document.
    static func awaitsDocumentPDF(sourceType: StudioSourceType?, isUnreadable: Bool) -> Bool {
        (sourceType == .article || sourceType == .unclassified) && isUnreadable
    }

    /// A free path in `directory`, since `WKDownload` refuses a destination
    /// that already exists.
    static func uniqueDestination(in directory: URL, suggestedFilename: String) -> URL {
        let sanitized = suggestedFilename.replacingOccurrences(of: "/", with: "-")
        let name = sanitized.isEmpty ? "download" : sanitized
        var candidate = directory.appendingPathComponent(name)
        let stem = candidate.deletingPathExtension().lastPathComponent
        let ext = candidate.pathExtension
        var counter = 2
        while FileManager.default.fileExists(atPath: candidate.path) {
            let numbered = ext.isEmpty ? "\(stem) \(counter)" : "\(stem) \(counter).\(ext)"
            candidate = directory.appendingPathComponent(numbered)
            counter += 1
        }
        return candidate
    }

    /// Moves a finished file into Downloads and returns where it landed.
    static func moveToDownloads(_ file: URL, named name: String? = nil) -> URL? {
        guard let downloads = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first else { return nil }
        while true {
            let destination = uniqueDestination(in: downloads, suggestedFilename: name ?? file.lastPathComponent)
            do {
                try FileManager.default.moveItem(at: file, to: destination)
                return destination
            } catch CocoaError.fileWriteFileExists {
                continue
            } catch {
                return nil
            }
        }
    }
}

// MARK: - Page panels

/// The JavaScript panels and file chooser a page asks its UI delegate for,
/// answered the same way in a Browser tab and in the reader. Publisher and
/// sign-in flows use these before continuing a link, so each is a sheet on the
/// page's window, as in a browser window. Never a modal run loop: a page with
/// no window — a chat's tab rendering in its hidden host — gets the answer a
/// dismissed panel gives, so the main thread is never held.
@MainActor
enum WebPagePanels {
    static func alert(
        _ message: String,
        from frame: WKFrameInfo,
        in webView: WKWebView,
        completion: @escaping () -> Void
    ) {
        guard let window = webView.window else {
            completion()
            return
        }
        let alert = NSAlert()
        alert.messageText = frame.request.url?.host ?? "This page"
        alert.informativeText = message
        alert.addButton(withTitle: "OK")
        alert.beginSheetModal(for: window) { _ in completion() }
    }

    static func confirm(
        _ message: String,
        from frame: WKFrameInfo,
        in webView: WKWebView,
        completion: @escaping (Bool) -> Void
    ) {
        guard let window = webView.window else {
            completion(false)
            return
        }
        let alert = NSAlert()
        alert.messageText = frame.request.url?.host ?? "This page"
        alert.informativeText = message
        alert.addButton(withTitle: "OK")
        alert.addButton(withTitle: "Cancel")
        alert.beginSheetModal(for: window) { completion($0 == .alertFirstButtonReturn) }
    }

    static func prompt(
        _ prompt: String,
        defaultText: String?,
        from frame: WKFrameInfo,
        in webView: WKWebView,
        completion: @escaping (String?) -> Void
    ) {
        guard let window = webView.window else {
            completion(nil)
            return
        }
        let alert = NSAlert()
        let field = NSTextField(string: defaultText ?? "")
        field.frame = NSRect(x: 0, y: 0, width: 320, height: 24)
        alert.messageText = frame.request.url?.host ?? "This page"
        alert.informativeText = prompt
        alert.accessoryView = field
        alert.addButton(withTitle: "OK")
        alert.addButton(withTitle: "Cancel")
        alert.beginSheetModal(for: window) { response in
            completion(response == .alertFirstButtonReturn ? field.stringValue : nil)
        }
    }

    /// The file chooser behind an HTML file input, through the app's shared
    /// asynchronous panel.
    static func chooseFiles(
        _ parameters: WKOpenPanelParameters,
        completion: @escaping ([URL]?) -> Void
    ) {
        Task { @MainActor in
            let urls = await FilePanel.open { panel in
                panel.allowsMultipleSelection = parameters.allowsMultipleSelection
                panel.canChooseDirectories = parameters.allowsDirectories
            }
            completion(urls.isEmpty ? nil : urls)
        }
    }
}

// MARK: - Page downloads

/// Downloads for every ForeverLM web view: a Browser tab and a source's reader
/// hand each `WKDownload` here, and a finished file is decided the same way in
/// both. A PDF for a paper waiting for one attaches to it, after which the page
/// goes back to where the learner clicked. Other PDFs downloaded by the learner
/// in Browser are imported into the library. Supplementary PDFs and other
/// files go to Downloads; a "download" the server answered with a page — a
/// check, a sign-in — is shown, as a browser would show it.
///
/// The reader knows its paper; a Browser tab asks `WebPagePolicy.paperNeedingPDF`
/// for the page the download came from. That is the only difference.
@MainActor
final class WebPageDownloads: NSObject {
    /// What a download is for, decided by the response that started it.
    enum Kind: Equatable {
        /// A PDF response on a paper's page: the paper's, to attach.
        case paperPDF
        /// Some other file, for Downloads.
        case file
        /// Started before any response (a `download` link, the reader's
        /// Download PDF): the finished file says which it is.
        case undecided
    }

    private struct Pending {
        let download: WKDownload
        /// The paper a PDF from this download attaches to, if there is one.
        var paperID: String?
        /// The page the learner was reading when they clicked.
        let returnItem: WKBackForwardListItem?
        let importsPDF: Bool
        var file: URL?
        var sourceURL: URL?
        var suggestedFilename: String?
        /// Set for a download this class started for the paper itself
        /// (`startPaperPDF`): the paper reads as processing until it settles.
        var marksPaperProcessing = false
    }

    /// The paper a download started in this web view belongs to, if any.
    private let paperID: (WKWebView?) -> String?
    /// The library a PDF attaches to. Main-actor, because it reads the
    /// window's view model and the class itself is `@MainActor`.
    private let library: @MainActor () -> StudioViewModel?
    private let importsUserPDFs: () -> Bool
    private let notify: (String) -> Void
    private var pending: [ObjectIdentifier: Pending] = [:]
    /// Set by the response policy just before it answers `.download`.
    private var nextResponseKind: Kind = .undecided
    /// Addresses whose server answered a download with a page, since shown in
    /// the web view. Each is shown once, and is not fetched again as a
    /// download when it finishes loading.
    private var pagesShownInsteadOfDownloaded = Set<String>()

    init(
        paperID: @escaping (WKWebView?) -> String?,
        library: @escaping @MainActor () -> StudioViewModel? = { @MainActor in WebPagePolicy.library },
        importsUserPDFs: @escaping () -> Bool = { false },
        notify: @escaping (String) -> Void
    ) {
        self.paperID = paperID
        self.library = library
        self.importsUserPDFs = importsUserPDFs
        self.notify = notify
    }

    /// Called by the response policy as it answers `.download`, so the
    /// download that follows knows what it is for.
    func expectResponseDownload(_ kind: Kind) {
        nextResponseKind = kind
    }

    /// A page shown once instead of being downloaded is shown again rather
    /// than downloaded again, unless it is now a PDF.
    func wasShownInsteadOfDownloaded(_ url: URL) -> Bool {
        pagesShownInsteadOfDownloaded.contains(url.absoluteString)
    }

    /// A navigation action became a download (a `download` link, a blob).
    func track(actionDownload download: WKDownload, returnItem: WKBackForwardListItem?) {
        track(download, kind: .undecided, returnItem: returnItem)
    }

    /// A navigation response became a download; its kind is the one the
    /// response policy just announced.
    func track(responseDownload download: WKDownload, returnItem: WKBackForwardListItem?) {
        track(download, kind: nextResponseKind, returnItem: returnItem)
        nextResponseKind = .undecided
    }

    /// Starts a download in the web view's session, so its cookies — an
    /// institutional sign-in — carry.
    func start(_ request: URLRequest, in webView: WKWebView, returnItem: WKBackForwardListItem? = nil) {
        webView.startDownload(using: request) { [weak self] download in
            self?.track(download, kind: .undecided, returnItem: returnItem)
        }
    }

    func startBlob(_ url: URL, named filename: String, in webView: WKWebView) {
        let returnItem = webView.backForwardList.currentItem
        webView.startDownload(using: URLRequest(url: url)) { [weak self] download in
            self?.track(download, kind: .undecided, returnItem: returnItem, blobFilename: filename)
        }
    }

    /// Downloads a paper's PDF in the web view's session, unasked: the page
    /// is the paper's, and this session got past the publisher's check that
    /// refused the app's own downloads (medRxiv's Cloudflare). Until the
    /// download settles the paper counts as processing, so its Reader says
    /// it is downloading rather than that it is not available.
    func startPaperPDF(_ url: URL, for paperID: String, in webView: WKWebView) {
        library()?.attachingPDFIds.insert(paperID)
        webView.startDownload(using: URLRequest(url: url)) { [weak self] download in
            guard let self else { return }
            self.track(download, kind: .undecided, returnItem: nil)
            self.pending[ObjectIdentifier(download)]?.paperID = paperID
            self.pending[ObjectIdentifier(download)]?.marksPaperProcessing = true
        }
    }

    /// Ends the processing mark `startPaperPDF` set, however the download ended.
    private func settle(_ item: Pending?) {
        guard let item, item.marksPaperProcessing, let paperID = item.paperID else { return }
        library()?.attachingPDFIds.remove(paperID)
    }

    private func track(
        _ download: WKDownload,
        kind: Kind,
        returnItem: WKBackForwardListItem?,
        blobFilename: String? = nil
    ) {
        download.delegate = self
        let key = ObjectIdentifier(download)
        guard pending[key] == nil else { return }
        let paper = kind == .file ? nil : paperID(download.webView)
        let userInitiated: Bool
        if #available(macOS 15.2, *) {
            userInitiated = download.isUserInitiated
        } else {
            userInitiated = false
        }
        pending[key] = Pending(
            download: download, paperID: paper, returnItem: returnItem,
            importsPDF: importsUserPDFs() && (userInitiated || blobFilename != nil),
            suggestedFilename: blobFilename
        )
    }

    static func isPMCDownloadURL(_ url: URL) -> Bool {
        if PaperService.extractPMCID(from: url.absoluteString) != nil { return true }
        guard let host = url.host?.lowercased() else { return false }
        return host == "pmc.ncbi.nlm.nih.gov"
            || (host.hasSuffix(".ncbi.nlm.nih.gov") && url.path.lowercased().contains("/pmc/articles/"))
    }

    /// Shows a page the web view fetched as a download. False when there is
    /// no web view to show it in, or it was shown once and came back a page
    /// again.
    private func showPageInsteadOfDownload(_ url: URL, in webView: WKWebView?) -> Bool {
        let key = url.absoluteString
        guard let webView, !pagesShownInsteadOfDownloaded.contains(key) else { return false }
        pagesShownInsteadOfDownloaded.insert(key)
        webView.load(URLRequest(url: url))
        return true
    }

    /// Back to the page the learner was reading when they clicked, once the
    /// PDF that click led to has attached. A site that showed pages on the
    /// way (a check, a sign-in, a viewer) leaves them behind; the history
    /// move restores the reading position like Back does.
    private func returnToReadingSpot(_ item: WKBackForwardListItem?, in webView: WKWebView?) {
        guard let item, let webView,
              webView.backForwardList.currentItem !== item,
              webView.backForwardList.backList.contains(where: { $0 === item }) else { return }
        webView.go(to: item)
    }

    private func keepInDownloads(
        _ file: URL, named name: String?,
        message: (URL) -> String = { "Downloaded \($0.lastPathComponent) to Downloads" }
    ) async {
        let saved = await Task.detached(priority: .utility) {
            WebPagePolicy.moveToDownloads(file, named: name)
        }.value
        if let saved {
            notify(message(saved))
        } else {
            notify("Couldn't save \(file.lastPathComponent)")
        }
    }

    private func finish(_ item: Pending, file fileURL: URL) async {
        defer {
            Self.removeTemporaryDownload(fileURL)
            settle(item)
        }
        let webView = item.download.webView
        let name = item.suggestedFilename

        guard item.paperID != nil || item.importsPDF, let library = library() else {
            await keepInDownloads(fileURL, named: name)
            return
        }

        let isPDF = await StudioViewModel.canOpenPDF(at: fileURL.path)

        // A supplementary file — Nature's Reporting Summary, Source Data —
        // downloaded from the paper's page is not the paper, and must not
        // become its PDF.
        if isPDF, [item.sourceURL?.absoluteString, name].compactMap({ $0 }).contains(where: PaperService.isSupplementaryPDFURL) {
            await keepInDownloads(fileURL, named: name) { _ in "Supplementary PDF saved to Downloads" }
            return
        }

        guard let paperID = item.paperID else {
            guard isPDF else {
                await keepInDownloads(fileURL, named: name)
                return
            }
            do {
                let pdfFilename = fileURL.pathExtension.lowercased() == "pdf"
                    ? fileURL.lastPathComponent
                    : fileURL.appendingPathExtension("pdf").lastPathComponent
                let sourceID = try await library.importPDF(
                    from: fileURL.path,
                    revealInLibrary: false,
                    reportsExistingPaper: false,
                    destinationFilename: pdfFilename,
                    processImmediately: false,
                    selectInReader: false
                )
                notify("PDF added to Library")
                if library.articlesById[sourceID]?.hasFinishedPaperIngestion == false {
                    Task { await library.enrichPaperMetadataAfterPDFAttachment(articleId: sourceID, userInitiated: false) }
                }
            } catch {
                await keepInDownloads(fileURL, named: name) { _ in
                    "Couldn't add the PDF to Library — \(error.localizedDescription). Saved to Downloads"
                }
            }
            return
        }

        let isPaper = library.articles.first { $0.id == paperID }?.sourceType == .paper

        // PMC can answer with an interstitial that WKDownload saves as is;
        // the validated downloader handles PMC's proof of work.
        if isPaper, !isPDF, let sourceURL = item.sourceURL, Self.isPMCDownloadURL(sourceURL) {
            do {
                try await library.attachPDFFromURL(to: paperID, urlString: sourceURL.absoluteString)
                notify("Attached the PDF to the paper")
                returnToReadingSpot(item.returnItem, in: webView)
            } catch {
                notify("Couldn't attach that PDF — \(error.localizedDescription)")
            }
            return
        }

        // A download that turned out to be a page — a `download` link or an
        // attachment response answered with a check or a sign-in — is shown.
        if !isPDF,
           await Task.detached(priority: .utility, operation: {
               guard let text = try? String(contentsOf: fileURL, encoding: .utf8) else { return false }
               return PaperService.looksLikeHTMLDocument(text)
           }).value {
            if let sourceURL = item.sourceURL, showPageInsteadOfDownload(sourceURL, in: webView) {
                return
            }
            notify("That link opened a page, not a PDF")
            return
        }

        // Any other file is the learner's, not the paper's.
        guard isPDF else {
            await keepInDownloads(fileURL, named: name)
            return
        }

        do {
            if isPaper {
                if try await library.attachPDF(to: paperID, pdfURL: fileURL) {
                    notify("Attached the PDF to the paper")
                    returnToReadingSpot(item.returnItem, in: webView)
                } else {
                    await keepInDownloads(fileURL, named: name)
                }
            } else {
                // An unreadable article's own PDF: it becomes the article's
                // document, and its reader shows the PDF from here on.
                try await library.attachDocumentPDF(to: paperID, pdfURL: fileURL)
                notify("Attached the PDF to the article")
            }
        } catch {
            await keepInDownloads(fileURL, named: name) { _ in "Couldn't attach that PDF — \(error.localizedDescription). It is in Downloads" }
        }
    }

    nonisolated private static func removeTemporaryDownload(_ file: URL) {
        Task.detached(priority: .utility) {
            try? FileManager.default.removeItem(at: file.deletingLastPathComponent())
        }
    }
}

extension WebPageDownloads: WKDownloadDelegate {
    func download(
        _ download: WKDownload,
        decideDestinationUsing response: URLResponse,
        suggestedFilename: String,
        completionHandler: @escaping (URL?) -> Void
    ) {
        let key = ObjectIdentifier(download)
        if pending[key] == nil {
            track(download, kind: .undecided, returnItem: nil)
        }
        let filename = pending[key]?.suggestedFilename.flatMap { $0.isEmpty ? nil : $0 } ?? suggestedFilename
        Task {
            do {
                let destination = try await Task.detached(priority: .utility) {
                    let directory = FileManager.default.temporaryDirectory
                        .appendingPathComponent("WebPageDownloads-\(UUID().uuidString)", isDirectory: true)
                    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
                    let name = filename.replacingOccurrences(of: "/", with: "-")
                    return directory.appendingPathComponent(["", ".", ".."].contains(name) ? "download" : name)
                }.value
                guard pending[key] != nil else {
                    Self.removeTemporaryDownload(destination)
                    completionHandler(nil)
                    return
                }
                pending[key]?.file = destination
                pending[key]?.sourceURL = response.url
                pending[key]?.suggestedFilename = destination.lastPathComponent
                if pending[key]?.importsPDF == true,
                   WebPagePolicy.isPDF(url: response.url, mimeType: response.mimeType?.lowercased() ?? "",
                                       contentDisposition: (response as? HTTPURLResponse)?.value(forHTTPHeaderField: "Content-Disposition")?.lowercased() ?? "") {
                    notify("Downloading PDF…")
                }
                completionHandler(destination)
            } catch {
                notify("Couldn't download \(filename) — \(error.localizedDescription)")
                completionHandler(nil)
            }
        }
    }

    func download(_ download: WKDownload, didFailWithError error: Error, resumeData: Data?) {
        let item = pending.removeValue(forKey: ObjectIdentifier(download))
        settle(item)
        if let file = item?.file {
            Self.removeTemporaryDownload(file)
        }
        // The page stays on screen while a download runs, so a failure that
        // says nothing reads as the click having done nothing at all.
        let nsError = error as NSError
        guard !(nsError.domain == NSURLErrorDomain && nsError.code == NSURLErrorCancelled) else { return }
        notify("Couldn't download \(item?.suggestedFilename ?? "that file") — \(nsError.localizedDescription)")
    }

    func downloadDidFinish(_ download: WKDownload) {
        guard let item = pending.removeValue(forKey: ObjectIdentifier(download)) else { return }
        guard let file = item.file else {
            settle(item)
            return
        }
        Task { @MainActor in
            await self.finish(item, file: file)
        }
    }
}

// MARK: - Per-tab WebKit delegate

/// Mirrors one web view into its tab, and answers WebKit's questions the way
/// a browser window does: popups become tabs, downloads use WebPageDownloads,
/// JavaScript panels are sheets, a file chooser is an open panel, and a link
/// to another app's scheme goes to that app.
@MainActor
final class BrowserTabController: NSObject {
    private weak var tab: BrowserTab?
    private weak var workspace: BrowserWorkspace?
    private var observations: [NSKeyValueObservation] = []
    /// The page each main-frame navigation left, so a PDF it ends on can be
    /// matched to the paper that page is.
    private var navigationOriginURL: URL?
    /// The page the learner was reading when they clicked, for a PDF the
    /// click ends on to return to once it has attached.
    private var clickOriginItem: WKBackForwardListItem?
    /// Whether the main-frame response about to commit is a PDF the web
    /// view shows; `didCommit` moves it to `BrowserTab.showsPDF`.
    private var pendingMainFramePDF: Bool?
    /// The reader's download handling, with the paper found from the page.
    private lazy var downloads = WebPageDownloads(
        paperID: { [weak self] webView in self?.paperNeedingPDF(in: webView) },
        importsUserPDFs: { [weak self] in self?.tab?.isDrivenByChat == false },
        notify: { [weak self] message in self?.notify(message) }
    )

    /// The library site's files changed while this tab shows it: the page's
    /// state as it stood, to put back once the new files have loaded, and
    /// the picture of the old page that covers the load.
    private var siteRedraw: SiteRedraw?
    private struct SiteRedraw {
        var siteID: String
        var state: String?
        var cover: NSView?
        /// The state is read and the new files are loading.
        var isLoading = false
    }
    private var siteObservers: [NSObjectProtocol] = []

    init(tab: BrowserTab, workspace: BrowserWorkspace) {
        self.tab = tab
        self.workspace = workspace
    }

    /// The paper a PDF from this tab belongs to: the one whose page the
    /// navigation left, or the one at the page's own address.
    private func paperNeedingPDF(in webView: WKWebView?) -> String? {
        WebPagePolicy.paperNeedingPDF(onPage: navigationOriginURL)
            ?? WebPagePolicy.paperNeedingPDF(onPage: webView?.url)
    }

    func observe(_ webView: WKWebView) {
        observations = [
            webView.observe(\.url, options: [.new]) { [weak self] webView, _ in
                MainActor.assumeIsolated { self?.tab?.url = webView.url; self?.workspace?.persistSession() }
            },
            webView.observe(\.title, options: [.new]) { [weak self] webView, _ in
                MainActor.assumeIsolated { self?.tab?.title = webView.title ?? "" }
            },
            webView.observe(\.canGoBack, options: [.new]) { [weak self] webView, _ in
                MainActor.assumeIsolated { self?.tab?.canGoBack = webView.canGoBack }
            },
            webView.observe(\.canGoForward, options: [.new]) { [weak self] webView, _ in
                MainActor.assumeIsolated { self?.tab?.canGoForward = webView.canGoForward }
            },
            webView.observe(\.isLoading, options: [.new]) { [weak self] webView, _ in
                MainActor.assumeIsolated { self?.tab?.isLoading = webView.isLoading }
            },
            webView.observe(\.estimatedProgress, options: [.new]) { [weak self] webView, _ in
                MainActor.assumeIsolated { self?.tab?.estimatedProgress = webView.estimatedProgress }
            },
            webView.observe(\.hasOnlySecureContent, options: [.new]) { [weak self] webView, _ in
                MainActor.assumeIsolated { self?.tab?.hasOnlySecureContent = webView.hasOnlySecureContent }
            },
        ]
        siteObservers = [
            // A save, a restore or another device's change replaced the
            // site's files: the page draws them without being asked.
            NotificationCenter.default.addObserver(forName: .localSiteFilesDidChange, object: nil, queue: .main) { [weak self] note in
                guard let artifactID = note.userInfo?["artifactID"] as? String else { return }
                MainActor.assumeIsolated { self?.redrawSite(artifactID) }
            },
            // The change kept what it replaced: one click puts it back.
            NotificationCenter.default.addObserver(forName: .localSiteVersionKept, object: nil, queue: .main) { [weak self] note in
                guard let artifactID = note.userInfo?["artifactID"] as? String,
                      let versionID = note.userInfo?["versionID"] as? String else { return }
                let title = note.userInfo?["title"] as? String ?? ""
                let restored = note.userInfo?["restored"] as? Bool ?? false
                MainActor.assumeIsolated { self?.offerSiteUndo(artifactID: artifactID, versionID: versionID, title: title, restored: restored) }
            },
            // An assistant was told what the pointer rests on: the page marks it.
            NotificationCenter.default.addObserver(forName: .openSitePartWasRead, object: nil, queue: .main) { [weak self] note in
                guard let tabID = note.userInfo?["tabID"] as? UUID else { return }
                let elementID = note.userInfo?["elementID"] as? String
                MainActor.assumeIsolated { self?.markPointedPart(tabID: tabID, elementID: elementID) }
            },
        ]
    }

    func stop() {
        observations.forEach { $0.invalidate() }
        observations = []
        siteObservers.forEach { NotificationCenter.default.removeObserver($0) }
        siteObservers = []
        endSiteRedraw()
    }

    // MARK: A site's files changed under its page

    /// Loads the site's page again where the learner left it: its state is
    /// read first, a picture of the page as it stands covers the load so the
    /// tab never flashes white, and `didFinish` puts the state back and marks
    /// what changed (`BrowserSitePage.stateScript`). A learner talking an
    /// explainer through should see the piece they asked about change, not
    /// the page start over (product owner, 2026-12-19: "i want it to be very
    /// fluid").
    private func redrawSite(_ artifactID: String) {
        // A site's address names its record in lower case.
        let artifactID = artifactID.lowercased()
        guard let tab, let webView = tab.webView, !tab.showsPDF,
              BrowserSitePage.siteID(of: webView.url) == artifactID else { return }
        // A second change before the first has drawn: the state already read
        // is the learner's, so only the load starts over; while it is still
        // being read, the load that follows shows both changes.
        if let pending = siteRedraw, pending.siteID == artifactID {
            if pending.isLoading { webView.reloadFromOrigin() }
            return
        }
        endSiteRedraw()
        siteRedraw = SiteRedraw(siteID: artifactID)
        Task { @MainActor [weak self, weak webView] in
            guard let webView else { return }
            let state = try? await webView.evaluateJavaScript(
                "window.__foreverlmSiteState ? window.__foreverlmSiteState() : null",
                in: nil,
                contentWorld: LinkedDocWebView.selectionContentWorld
            ) as? String
            var cover: NSView?
            if webView.window != nil, webView.bounds.width > 0, webView.bounds.height > 0,
               let image = try? await webView.takeSnapshot(configuration: nil) {
                let picture = NSImageView(frame: webView.bounds)
                picture.image = image
                picture.imageScaling = .scaleAxesIndependently
                picture.autoresizingMask = [.width, .height]
                webView.addSubview(picture)
                cover = picture
            }
            guard let self, let pending = self.siteRedraw, pending.siteID == artifactID, !pending.isLoading,
                  BrowserSitePage.siteID(of: webView.url) == artifactID else {
                cover?.removeFromSuperview()
                return
            }
            self.siteRedraw = SiteRedraw(siteID: artifactID, state: state, cover: cover, isLoading: true)
            webView.reloadFromOrigin()
        }
    }

    /// The new page has loaded: the learner's place goes back and the cover
    /// comes off.
    private func finishSiteRedraw(in webView: WKWebView) {
        guard let redraw = siteRedraw, redraw.isLoading else { return }
        guard BrowserSitePage.siteID(of: webView.url) == redraw.siteID, let state = redraw.state,
              let json = try? JSONSerialization.data(withJSONObject: [state]),
              let argument = String(data: json, encoding: .utf8) else {
            endSiteRedraw()
            return
        }
        // The state travels as a JSON string inside a one-element array, so
        // no character of the page's own labels can end the script.
        webView.evaluateJavaScript(
            "window.__foreverlmSiteRestore && window.__foreverlmSiteRestore(\(argument)[0]);",
            in: nil,
            in: LinkedDocWebView.selectionContentWorld
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.endSiteRedraw() }
        }
    }

    private func endSiteRedraw() {
        guard let cover = siteRedraw?.cover else {
            siteRedraw = nil
            return
        }
        siteRedraw = nil
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = 0.18
            cover.animator().alphaValue = 0
        }, completionHandler: {
            MainActor.assumeIsolated { cover.removeFromSuperview() }
        })
    }

    /// A change made while the learner watches is said in a toast whose Undo
    /// restores the files it replaced: a change asked for out loud misses
    /// often, and taking it back must cost one click. Only the tab in front
    /// says it, so one change is one toast.
    private func offerSiteUndo(artifactID: String, versionID: String, title: String, restored: Bool) {
        guard let tab, let workspace, workspace.activeTab === tab,
              BrowserSitePage.siteID(of: tab.webView?.url) == artifactID.lowercased(),
              let vm = AppModelBridge.studio else { return }
        vm.showToast(restored ? "Restored ‘\(title)’" : "Changed ‘\(title)’", undo: {
            do {
                _ = try await MCPDataStore().restoreSiteVersion(site: artifactID, versionID: versionID)
            } catch {
                await MainActor.run { vm.showToast(error.localizedDescription) }
            }
        })
    }

    private func markPointedPart(tabID: UUID, elementID: String?) {
        guard let tab, tab.id == tabID, let webView = tab.webView,
              let json = try? JSONSerialization.data(withJSONObject: elementID.map { [$0] } ?? []),
              let ids = String(data: json, encoding: .utf8) else { return }
        webView.evaluateJavaScript(
            "window.__foreverlmSiteMark && window.__foreverlmSiteMark(\(ids), 900);",
            in: nil,
            in: LinkedDocWebView.selectionContentWorld,
            completionHandler: nil
        )
    }

    /// Schemes the web view renders itself. Anything else — `mailto:`,
    /// `zoommtg:`, `x-apple.systempreferences:` — belongs to another app.
    static func isWebScheme(_ url: URL) -> Bool {
        WebPagePolicy.isWebScheme(url)
    }

    private func notify(_ message: String) {
        workspace?.notice = .init(message: message)
    }

    fileprivate func downloadBlob(_ url: URL, named filename: String, in webView: WKWebView) {
        downloads.startBlob(url, named: filename, in: webView)
    }

    /// Papers whose PDF a Browser tab has already fetched from their page
    /// this run, so a reload or a second tab does not fetch it again.
    private static var pagePDFFetches = Set<String>()

    /// When the page on screen is a library paper still without its PDF,
    /// downloads the PDF the page advertises, in this tab's session. The
    /// app's own downloads run outside it, and a publisher check (medRxiv's
    /// Cloudflare) refuses them while this tab, past the check, is reading
    /// the paper; the learner added it here and should not be sent to click
    /// Download PDF by hand. The finished file attaches as a clicked one does.
    func fetchPaperPDFFromPage() async {
        guard let library = WebPagePolicy.library,
              let pageURL = tab?.webView?.url,
              let candidateID = library.librarySourceID(forURL: pageURL.absoluteString),
              let candidate = library.articlesById[candidateID],
              candidate.sourceType == .paper, !candidate.cachedHasUsablePDF,
              !Self.pagePDFFetches.contains(candidate.id) else { return }
        // The app's own download may still be trying (just added, or the
        // Reader's Open in Browser retrying); it may yet succeed, and the two
        // must not race. Then only a paper still without its PDF, on a page
        // still showing it, is fetched.
        await library.waitForSourceWork(candidate.id, timeout: .seconds(300))
        guard let webView = tab?.webView, webView.url == pageURL,
              let paperID = WebPagePolicy.paperNeedingPDF(onPage: pageURL), paperID == candidate.id,
              !Self.pagePDFFetches.contains(paperID),
              let html = try? await webView.evaluateJavaScript("document.documentElement.outerHTML") as? String,
              webView.url == pageURL,
              let raw = PaperService.extractPDFURL(fromHTML: html, relativeTo: pageURL),
              let pdfURL = URL(string: raw),
              let scheme = pdfURL.scheme?.lowercased(), scheme == "http" || scheme == "https",
              Self.pagePDFFetches.insert(paperID).inserted else { return }
        notify("Downloading the paper's PDF…")
        downloads.startPaperPDF(pdfURL, for: paperID, in: webView)
    }

    /// Shown PDFs this run has already kept, by address, so a reload or a
    /// second click does not keep the same file twice.
    private static var keptShownPDFs = Set<String>()

    /// Keeps the PDF on screen. It is the paper's the learner came from when
    /// a library paper still waiting for its PDF is the page this PDF was
    /// opened from, or the page before that (a Scholar citation → the
    /// publisher's article page → its PDF), and the PDF's printed DOI does not
    /// name another paper. Otherwise, on an explicit Add to Sources only, it
    /// is imported as a paper of its own, found by that DOI when the library
    /// holds it already. Never the address: a publisher's asset host
    /// (`pdf.sciencedirectassets.com`) signs it for minutes, and a paper
    /// filed under it is named for the host and searches for a PDF that was
    /// on screen. The bytes are the ones the web view shows; only when WebKit
    /// will not hand them over is the address fetched once more, now, while
    /// its signature holds, with this tab's cookies.
    func keepShownPDF(explicit: Bool, intoNotebook notebookID: String?) async -> StudioViewModel.NotebookImportOutcome? {
        guard let library = WebPagePolicy.library, let webView = tab?.webView,
              let pdfURL = webView.url, tab?.showsPDF == true else { return nil }
        let key = pdfURL.absoluteString
        var candidate = Self.paperAwaitingPDF(behind: webView, library: library)
        guard explicit || candidate != nil else { return nil }
        guard !Self.keptShownPDFs.contains(key) else { return nil }
        guard let file = await Self.shownPDFFile(of: webView, url: pdfURL) else {
            if explicit { notify("Couldn't read the PDF on this page") }
            return nil
        }
        defer {
            Task.detached(priority: .utility) {
                try? FileManager.default.removeItem(at: file.deletingLastPathComponent())
            }
        }
        // A paper the library holds already is not added again: it only joins
        // the notebook, or gets this PDF when it has none.
        if candidate == nil {
            await Self.notePrintedIdentity(of: file, at: pdfURL, in: library)
            if let held = library.librarySourceID(forURL: key), library.articlesById[held]?.sourceType == .paper {
                guard library.lacksReadableCopy(held) else {
                    return await library.importLink(key, intoNotebook: notebookID)
                }
                candidate = held
            }
        }
        if let candidate {
            let printedDOI = await Task.detached(priority: .utility) {
                StudioViewModel.extractDOIFromPDF(at: file.path)
            }.value
            let paperDOI = library.articlesById[candidate]?.doi
            let sameWork = printedDOI == nil || paperDOI == nil
                || StudioViewModel.normalizeDOI(printedDOI!) == StudioViewModel.normalizeDOI(paperDOI!)
            if sameWork {
                Self.keptShownPDFs.insert(key)
                do {
                    if try await library.attachPDF(to: candidate, pdfURL: file) {
                        notify("Attached the PDF to the paper")
                        Task { await library.enrichPaperMetadataAfterPDFAttachment(articleId: candidate, userInitiated: explicit) }
                        if notebookID != nil, library.librarySourceID(forURL: key) == candidate {
                            return await library.importLink(key, intoNotebook: notebookID)
                        }
                        return StudioViewModel.NotebookImportOutcome(
                            sourceID: candidate,
                            library: .alreadyHeld,
                            membership: .none
                        )
                    }
                } catch {
                    Self.keptShownPDFs.remove(key)
                    notify("Couldn't attach that PDF — \(error.localizedDescription)")
                    return nil
                }
                Self.keptShownPDFs.remove(key)
            }
        }
        guard explicit else { return nil }
        Self.keptShownPDFs.insert(key)
        let outcome = await library.importPaperPDF(at: file, intoNotebook: notebookID)
        if outcome.sourceID == nil { Self.keptShownPDFs.remove(key) }
        if let sourceID = outcome.sourceID,
           library.articlesById[sourceID]?.hasFinishedPaperIngestion == false {
            Task { await library.enrichPaperMetadataAfterPDFAttachment(articleId: sourceID, userInitiated: true) }
        }
        return outcome
    }

    /// Reads which paper the PDF on screen is, so the toolbar over it says
    /// View in Library for a paper held under any address. Not for an address
    /// that names its DOI, nor twice for one page.
    private func noteShownPDFIdentity() async {
        guard let library = WebPagePolicy.library, let webView = tab?.webView, tab?.showsPDF == true,
              let url = webView.url, url.scheme == "https" || url.scheme == "http",
              PaperService.extractDOI(from: url.absoluteString) == nil,
              library.pageDeclaredDOIs[SourceDiscovery.normalizedURL(url.absoluteString)] == nil,
              let file = await Self.shownPDFFile(of: webView, url: url, refetching: false) else { return }
        // The bytes are this page's only while it is still the one on screen.
        if webView.url == url { await Self.notePrintedIdentity(of: file, at: url, in: library) }
        Task.detached(priority: .utility) {
            try? FileManager.default.removeItem(at: file.deletingLastPathComponent())
        }
    }

    private static func notePrintedIdentity(of file: URL, at url: URL, in library: StudioViewModel) async {
        let printed = await Task.detached(priority: .utility) {
            (doi: StudioViewModel.extractDOIFromPDF(at: file.path), title: StudioViewModel.extractPDFTitle(from: file.path))
        }.value
        library.notePrintedIdentity(ofPDFAt: url, doi: printed.doi, title: printed.title)
    }

    /// A library paper still waiting for its PDF at the page this one was
    /// opened from or the page before it. Two steps, no further: past them
    /// the learner has followed a reference, whose PDF is another paper's.
    private static func paperAwaitingPDF(behind webView: WKWebView, library: StudioViewModel) -> String? {
        let pages = webView.backForwardList.backList.suffix(2).reversed().map(\.url)
        for page in pages {
            if let id = WebPagePolicy.paperNeedingPDF(onPage: page),
               library.articlesById[id]?.sourceType == .paper {
                return id
            }
        }
        return nil
    }

    /// The PDF the web view shows, written to a temporary folder of its own:
    /// the main resource of the page's web archive, else the address fetched
    /// with this tab's cookies unless `refetching` is false. Nil unless the
    /// bytes are a PDF.
    private static func shownPDFFile(of webView: WKWebView, url: URL, refetching: Bool = true) async -> URL? {
        var data: Data? = await withCheckedContinuation { continuation in
            webView.createWebArchiveData { result in
                continuation.resume(returning: try? result.get())
            }
        }.flatMap(WebPagePolicy.mainResourceData(ofWebArchive:))
        if refetching, data.map(WebPagePolicy.looksLikePDF) != true {
            let cookies = await webView.configuration.websiteDataStore.httpCookieStore.allCookies()
            var request = URLRequest(url: url)
            for (field, value) in HTTPCookie.requestHeaderFields(with: cookies.filter { cookie in
                guard let host = url.host?.lowercased() else { return false }
                let domain = cookie.domain.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "."))
                return host == domain || host.hasSuffix("." + domain)
            }) {
                request.setValue(value, forHTTPHeaderField: field)
            }
            if let agent = webView.customUserAgent, !agent.isEmpty {
                request.setValue(agent, forHTTPHeaderField: "User-Agent")
            }
            data = try? await URLSession.shared.data(for: request).0
        }
        guard let data, WebPagePolicy.looksLikePDF(data) else { return nil }
        let name = WebPagePolicy.shownPDFFilename(for: url)
        return await Task.detached(priority: .utility) {
            let directory = FileManager.default.temporaryDirectory
                .appendingPathComponent("BrowserShownPDF-\(UUID().uuidString)", isDirectory: true)
            do {
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
                let file = directory.appendingPathComponent(name)
                try data.write(to: file)
                return file
            } catch {
                return nil
            }
        }.value
    }
}

extension BrowserTabController: WKNavigationDelegate {
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        finishSiteRedraw(in: webView)
        // A paper's page opened in Browser — from its Reader, or by the
        // learner — hands over its PDF if the library is still without it.
        // A PDF on screen that a paper a click or two back is waiting for
        // is that paper's: viewing it is enough.
        Task {
            if tab?.showsPDF == true {
                _ = await keepShownPDF(explicit: false, intoNotebook: nil)
                await noteShownPDFIdentity()
            } else {
                await fetchPaperPDFFromPage()
            }
        }
    }

    func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationAction: WKNavigationAction,
        preferences: WKWebpagePreferences
    ) async -> (WKNavigationActionPolicy, WKWebpagePreferences) {
        let isMainFrame = navigationAction.targetFrame?.isMainFrame != false
        // A site's link to a source (`foreverlm://source/…`, or the web form
        // assistants write) opens the Reader beside the Browser, as it does
        // in the site pane, never another ForeverLM through macOS.
        if let url = navigationAction.request.url, isMainFrame,
           let link = ChatMarkdownView.sourceLink(from: url), let vm = AppModelBridge.studio {
            Task { @MainActor in
                _ = await vm.openLinkedSourceInReader(
                    link.sourceID, at: link.seconds, passage: link.passage, page: link.page, figure: link.figure, beside: .browser
                )
            }
            return (.cancel, preferences)
        }
        // The web form of a link to anything else in the app opens it here.
        // The page there only hands it over, so it is loaded for nothing else.
        if let url = navigationAction.request.url, isMainFrame, StudioEntityLink.parse(url) != nil,
           let vm = AppModelBridge.studio {
            vm.openAppLink(url)
            closeIfNothingLoaded(webView)
            return (.cancel, preferences)
        }
        if let url = navigationAction.request.url {
            switch await WebContentFilter.answer(for: url) {
            case .allow: break
            case .load(let filtered):
                // A new window is asked again in its own web view.
                if let frame = navigationAction.targetFrame {
                    if frame.isMainFrame {
                        DispatchQueue.main.async { [weak webView] in webView?.load(URLRequest(url: filtered)) }
                        return (.cancel, preferences)
                    }
                    // A results page's own frames follow its setting.
                    guard url.host == webView.url?.host else { return (.cancel, preferences) }
                }
            case .refuse(let message):
                if isMainFrame { tab?.loadErrorMessage = message }
                return (.cancel, preferences)
            }
        }
        if isMainFrame {
            navigationOriginURL = webView.url
            if navigationAction.navigationType == .linkActivated || navigationAction.navigationType == .formSubmitted {
                clickOriginItem = webView.backForwardList.currentItem
            }
        }
        switch WebPagePolicy.action(
            for: navigationAction.request.url,
            isLinkActivated: navigationAction.navigationType == .linkActivated,
            isMainFrame: isMainFrame,
            shouldPerformDownload: navigationAction.shouldPerformDownload
        ) {
        case .allow: return (.allow, preferences)
        case .download: return (.download, preferences)
        case .openInOtherApp:
            if let url = navigationAction.request.url {
                WebPagePolicy.openInOtherApp(url, window: webView.window)
            }
            return (.cancel, preferences)
        case .cancel: return (.cancel, preferences)
        case .openYouTubeVideo(let watchURL):
            WebPagePolicy.openYouTubeVideo(watchURL)
            closeIfNothingLoaded(webView)
            return (.cancel, preferences)
        case .refuseYouTubePage:
            workspace?.notice = .init(message: YouTubeContainment.refusalMessage)
            closeIfNothingLoaded(webView)
            return (.cancel, preferences)
        }
    }

    /// A tab opened straight onto YouTube — typed into the address bar, a link
    /// handed to ForeverLM as the default browser, a popup — has nothing to
    /// show once that page is refused, so it goes rather than sit blank. After
    /// the policy has answered: WebKit is still waiting on this web view.
    private func closeIfNothingLoaded(_ webView: WKWebView) {
        guard webView.url == nil, webView.backForwardList.currentItem == nil,
              let tab, let workspace else { return }
        DispatchQueue.main.async { [weak workspace, weak tab] in
            guard let workspace, let tab else { return }
            workspace.close(tab)
        }
    }

    func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationResponse: WKNavigationResponse
    ) async -> WKNavigationResponsePolicy {
        // A site's Cloudflare check never clears under the Safari user agent;
        // the page is asked for again under WebKit's own.
        if SharedWebKit.retryCloudflareChallengeWithWebKitUserAgent(navigationResponse, in: webView) {
            return .cancel
        }
        // A PDF reached from a paper's own page — or shown at the paper's own
        // address — is that paper's, as in the reader.
        let paperID = paperNeedingPDF(in: webView)
        let response = navigationResponse.response
        // A page that already came back as a download once is shown as that
        // page; only a PDF from it downloads.
        if let url = response.url,
           downloads.wasShownInsteadOfDownloaded(url),
           navigationResponse.canShowMIMEType,
           !WebPagePolicy.isPDF(url: url, mimeType: response.mimeType?.lowercased() ?? "", contentDisposition: "") {
            return .allow
        }
        let disposition = (response as? HTTPURLResponse)?.value(forHTTPHeaderField: "Content-Disposition")
        switch WebPagePolicy.response(
            url: response.url,
            mimeType: response.mimeType,
            contentDisposition: disposition,
            canShowMIMEType: navigationResponse.canShowMIMEType,
            capturesPDFs: paperID != nil
        ) {
        case .show:
            if navigationResponse.isForMainFrame {
                pendingMainFramePDF = WebPagePolicy.isPDF(
                    url: response.url,
                    mimeType: response.mimeType?.lowercased() ?? "",
                    contentDisposition: disposition?.lowercased() ?? ""
                )
            }
            return .allow
        case .download:
            downloads.expectResponseDownload(.file)
            return .download
        case .capturePDF:
            downloads.expectResponseDownload(.paperPDF)
            return .download
        }
    }

    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        // A page restored from the back-forward cache comes without a
        // response to read; its address says whether it is a PDF.
        tab?.showsPDF = pendingMainFramePDF ?? (webView.url?.pathExtension.lowercased() == "pdf")
        pendingMainFramePDF = nil
        tab?.loadErrorMessage = nil
        tab?.pickingEnded()
        // Off the library's sites, the tab has no open site to report.
        if let tab, BrowserSitePage.siteID(of: webView.url) == nil { MCPOpenSitePages.remove(tabID: tab.id) }
        // A sign-in page that fails a passkey usually lands on another page
        // of the same site; the notice outlives that, not a move elsewhere.
        if let asked = tab?.passkeyRequestURL, asked.host?.lowercased() != webView.url?.host?.lowercased() {
            tab?.passkeyRequestURL = nil
        }
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        report(error)
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        report(error)
    }

    private func report(_ error: Error) {
        let nsError = error as NSError
        // A cancelled load is the learner typing a new address, or a
        // download taking the navigation over — not a failure.
        if nsError.domain == NSURLErrorDomain, nsError.code == NSURLErrorCancelled { return }
        if nsError.domain == "WebKitErrorDomain", nsError.code == 102 { return }  // frame load interrupted (download)
        tab?.loadErrorMessage = nsError.localizedDescription
        endSiteRedraw()
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        webView.reload()
    }

    func webView(_ webView: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) {
        downloads.track(actionDownload: download, returnItem: clickOriginItem)
    }

    func webView(_ webView: WKWebView, navigationResponse: WKNavigationResponse, didBecome download: WKDownload) {
        downloads.track(responseDownload: download, returnItem: clickOriginItem)
    }
}

extension BrowserTabController {
    static func uniqueDestination(in directory: URL, suggestedFilename: String) -> URL {
        WebPagePolicy.uniqueDestination(in: directory, suggestedFilename: suggestedFilename)
    }
}

extension BrowserTabController: WKUIDelegate {
    func webView(
        _ webView: WKWebView,
        createWebViewWith configuration: WKWebViewConfiguration,
        for navigationAction: WKNavigationAction,
        windowFeatures: WKWindowFeatures
    ) -> WKWebView? {
        guard let tab, let workspace else { return nil }
        // A popup never hands an address to another app: a page can open one
        // from script, unasked. A click on such a link arrives through
        // `decidePolicyFor` instead, which asks.
        if let url = navigationAction.request.url, !Self.isWebScheme(url) {
            return nil
        }
        // WebKit loads the popup's request into the view it is handed, body
        // and headers included, and the popup keeps its opener: that is how a
        // "Continue with Google" window signs the page that opened it in.
        return workspace.openPopup(from: tab, configuration: configuration)
    }

    func webViewDidClose(_ webView: WKWebView) {
        guard let tab, let workspace else { return }
        workspace.close(tab)
    }

    func webView(
        _ webView: WKWebView,
        runJavaScriptAlertPanelWithMessage message: String,
        initiatedByFrame frame: WKFrameInfo,
        completionHandler: @escaping () -> Void
    ) {
        WebPagePanels.alert(message, from: frame, in: webView, completion: completionHandler)
    }

    func webView(
        _ webView: WKWebView,
        runJavaScriptConfirmPanelWithMessage message: String,
        initiatedByFrame frame: WKFrameInfo,
        completionHandler: @escaping (Bool) -> Void
    ) {
        WebPagePanels.confirm(message, from: frame, in: webView, completion: completionHandler)
    }

    func webView(
        _ webView: WKWebView,
        runJavaScriptTextInputPanelWithPrompt prompt: String,
        defaultText: String?,
        initiatedByFrame frame: WKFrameInfo,
        completionHandler: @escaping (String?) -> Void
    ) {
        WebPagePanels.prompt(prompt, defaultText: defaultText, from: frame, in: webView, completion: completionHandler)
    }

    func webView(
        _ webView: WKWebView,
        runOpenPanelWith parameters: WKOpenPanelParameters,
        initiatedByFrame frame: WKFrameInfo,
        completionHandler: @escaping ([URL]?) -> Void
    ) {
        WebPagePanels.chooseFiles(parameters, completion: completionHandler)
    }
}

// MARK: - Embedded downloads

/// Embedded PDF viewers generate a blob and click a download link targeting
/// their parent frame. WebKit can drop that navigation before either download
/// delegate sees it. Start the same blob in the browser's download session.
@MainActor
enum BrowserBlobDownloads {
    static let name = "foreverlmEmbeddedDownload"
    private static let world = WKContentWorld.world(name: "ForeverLMEmbeddedDownloads")

    static let script = """
    (() => {
        if (window === window.top) return;
        document.addEventListener("click", event => {
            if (event.isTrusted) return;
            const link = event.target.closest?.("a[download]");
            if (!link || link.target.toLowerCase() !== "_parent" || !navigator.userActivation.isActive) return;
            const url = new URL(link.href);
            if (url.protocol !== "blob:" || url.origin !== window.origin) return;
            // Leave cross-origin and sandboxed frames to WebKit.
            for (let frame = window; frame !== frame.top; frame = frame.parent) {
                if (!frame.frameElement || frame.frameElement.hasAttribute("sandbox")) return;
            }
            event.preventDefault();
            window.webkit.messageHandlers.\(name).postMessage({ url: url.href, filename: link.download });
        }, true);
    })();
    """

    static func install(in controller: WKUserContentController) {
        controller.add(MessageHandler(), contentWorld: world, name: name)
        controller.addUserScript(WKUserScript(
            source: script, injectionTime: .atDocumentStart, forMainFrameOnly: false, in: world
        ))
    }

    private final class MessageHandler: NSObject, WKScriptMessageHandler {
        func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
            guard !message.frameInfo.isMainFrame,
                  let webView = message.webView,
                  let browser = webView.navigationDelegate as? BrowserTabController,
                  let body = message.body as? [String: String],
                  let address = body["url"], let url = URL(string: address), url.scheme == "blob",
                  let filename = body["filename"] else { return }
            browser.downloadBlob(url, named: filename, in: webView)
        }
    }
}

// MARK: - Passkeys

/// Passkeys in the Browser pane.
///
/// WebKit answers a page's WebAuthn call — `navigator.credentials.get` or
/// `.create` with a `publicKey` option, the passkey and security-key prompt —
/// only in an app that holds `com.apple.developer.web-browser.public-key-credential`,
/// which Apple grants on request to apps that act as a web browser
/// (`docs/browser-passkeys.md`; ForeverLM's request is filed). Without it the
/// call is refused and the page shows its own error: Amazon's "Passkey error",
/// Google's prompt that never appears. Until the entitlement ships, a user
/// script reports each such call to the workspace, which marks the tab so the
/// pane can offer the page in the default browser, where the passkey works.
/// The script only reports — the call itself runs unchanged — and nothing is
/// installed at all once the process holds the entitlement.
enum BrowserPasskeySupport {
    static let entitlement = "com.apple.developer.web-browser.public-key-credential"
    static let messageName = "foreverlmPasskeyRequest"

    /// Whether this process holds the entitlement, read once from its code
    /// signature. The Developer ID release adds the key when its profile
    /// carries it (`build_dmg.sh`); a Dev build reads its entitlements file.
    static let appAnswersPasskeys: Bool = {
        guard let task = SecTaskCreateFromSelf(nil) else { return false }
        return isGranted(SecTaskCopyValueForEntitlement(task, entitlement as CFString, nil))
    }()

    static func isGranted(_ entitlementValue: Any?) -> Bool {
        (entitlementValue as? Bool) == true
    }

    /// Wraps `navigator.credentials.get` and `.create` so a passkey call is
    /// reported before it runs. Password-credential calls (no `publicKey`)
    /// are left alone; the wrapper never touches the call's result.
    static let reportingScript = """
    (() => {
      const credentials = navigator.credentials;
      if (!credentials || credentials.__foreverlmPasskeyReporting) { return; }
      credentials.__foreverlmPasskeyReporting = true;
      const report = (kind, options) => {
        try {
          if (!options || !options.publicKey) { return; }
          window.webkit.messageHandlers.\(messageName).postMessage({ kind: kind });
        } catch (_) {}
      };
      for (const kind of ["get", "create"]) {
        const original = credentials[kind];
        if (typeof original !== "function") { continue; }
        credentials[kind] = function (options) {
          report(kind, options);
          return original.apply(this, arguments);
        };
      }
    })();
    """

    /// Installs the script in every frame at document start — a sign-in
    /// page may run its passkey prompt in an iframe — and the handler the
    /// script posts to. Once per content controller: a popup copies its
    /// opener's configuration and with it this controller.
    @MainActor
    static func installReporting(in controller: WKUserContentController, workspace: BrowserWorkspace) {
        controller.removeScriptMessageHandler(forName: messageName)
        controller.add(PasskeyMessageHandler(workspace: workspace), name: messageName)
        controller.addUserScript(WKUserScript(source: reportingScript, injectionTime: .atDocumentStart, forMainFrameOnly: false))
    }

    /// The browser the notice offers: the default one for https, or Safari
    /// when ForeverLM itself is the default — it registers http and https,
    /// so handing the page to the default browser could hand it to us.
    struct ExternalBrowser: Equatable {
        let name: String
        let applicationURL: URL
    }

    static var externalBrowser: ExternalBrowser? {
        let workspace = NSWorkspace.shared
        let probe = URL(string: "https://foreverlm.com")!
        return pickExternalBrowser(
            defaultBrowser: workspace.urlForApplication(toOpen: probe),
            safari: workspace.urlForApplication(withBundleIdentifier: "com.apple.Safari"),
            ownBundlePath: Bundle.main.bundleURL.standardizedFileURL.path
        )
    }

    static func pickExternalBrowser(defaultBrowser: URL?, safari: URL?, ownBundlePath: String) -> ExternalBrowser? {
        let candidates = [defaultBrowser, safari].compactMap { $0 }
        guard let chosen = candidates.first(where: { $0.standardizedFileURL.path != ownBundlePath }) else { return nil }
        let localized = (try? chosen.resourceValues(forKeys: [.localizedNameKey]).localizedName)
        let name = localized.map { $0.hasSuffix(".app") ? String($0.dropLast(4)) : $0 }
            ?? chosen.deletingPathExtension().lastPathComponent
        return ExternalBrowser(name: name, applicationURL: chosen)
    }

    /// Opens the page in the external browser; falls back to the system's
    /// own routing when none was found.
    @MainActor
    static func openOutside(_ address: URL) {
        let url = WebLinkOpening.removingUTMSource(address)
        if let browser = externalBrowser {
            NSWorkspace.shared.open([url], withApplicationAt: browser.applicationURL, configuration: .init()) { _, _ in }
        } else {
            NSWorkspace.shared.open(url)
        }
    }

    /// WebKit retains its message handlers; the workspace must not be
    /// retained by its own tabs' content controllers.
    private final class PasskeyMessageHandler: NSObject, WKScriptMessageHandler {
        private weak var workspace: BrowserWorkspace?

        init(workspace: BrowserWorkspace) {
            self.workspace = workspace
        }

        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            guard message.name == BrowserPasskeySupport.messageName, let webView = message.webView else { return }
            MainActor.assumeIsolated {
                workspace?.passkeyRequested(in: webView)
            }
        }
    }
}

// MARK: - Where a web link opens

/// Where a web link clicked in ForeverLM opens on this Mac (product owner,
/// 2026-11-08: "allow to open links by default in the in app browser; let me
/// set that in settings"). The Browser pane is the default: a page opened
/// there can go into the library with the pane’s Add to Library, and it
/// shares the Library profile's sign-ins with the readers. The other choice
/// is the Mac's own default browser (Safari when ForeverLM itself is the
/// default, `BrowserPasskeySupport.externalBrowser`).
enum WebLinkDestination: String, CaseIterable, Identifiable {
    case browserPane
    case defaultBrowser

    var id: String { rawValue }

    var title: String {
        switch self {
        case .browserPane: return "ForeverLM’s Browser"
        case .defaultBrowser: return "Your Default Browser"
        }
    }
}

/// Every web link a click opens goes through `open(_:)`, which honours
/// `WebLinkDestination`. A link of another app's (`mailto:`, `zoommtg:`, a
/// System Settings anchor) always goes to macOS. Menu items that name a
/// browser of their own ("Open in Browser" beside "Open in ForeverLM's
/// Browser") keep their word and do not come here.
enum WebLinkOpening {
    /// This Mac's choice; never synced (`SyncedPreferenceKeys.excluded`).
    static let preferenceKey = Prefs.Readers.webLinksOpenIn.name

    static var destination: WebLinkDestination {
        destination(stored: Preferences.value(Prefs.Readers.webLinksOpenIn))
    }

    /// The Browser pane unless this Mac chose otherwise.
    static func destination(stored raw: String?) -> WebLinkDestination {
        raw.flatMap(WebLinkDestination.init(rawValue:)) ?? .browserPane
    }

    static func setDestination(_ destination: WebLinkDestination) {
        Preferences.set(destination.rawValue, for: Prefs.Readers.webLinksOpenIn)
    }

    /// An http or https address with a host: the only links the Browser pane
    /// takes.
    static func isWebLink(_ url: URL) -> Bool {
        guard let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" else { return false }
        return url.host?.isEmpty == false
    }

    static func removingUTMSource(_ url: URL) -> URL {
        guard isWebLink(url),
              var components = URLComponents(url: url, resolvingAgainstBaseURL: true),
              let items = components.percentEncodedQueryItems else { return url }
        // Keep the original encoding of every other query item.
        let kept = items.filter { $0.name.removingPercentEncoding?.lowercased() != "utm_source" }
        guard kept.count != items.count else { return url }
        components.percentEncodedQueryItems = kept.isEmpty ? nil : kept
        return components.url ?? url
    }

    /// Whether a web link goes to the Browser pane rather than out of the
    /// app: the setting says so and a Studio window is there to show it.
    @MainActor
    static func opensInApp(_ url: URL) -> Bool {
        isWebLink(url) && destination == .browserPane && AppModelBridge.studio != nil
    }

    /// Opens a clicked link where the setting says, unless it names a paper of
    /// the library: that opens in the Reader. `inLibrary` is false where the
    /// button promises the publisher's page itself; `fromReader` is for a link
    /// in what a Reader shows (`StudioViewModel.openSavedPaper`).
    @MainActor
    static func open(_ url: URL, profileID: UUID? = nil, inLibrary: Bool = true, fromReader: Bool = false) {
        // A library site's own file — a picture, another page — that the
        // site opens in a new window: macOS has nothing that reads
        // `foreverlm-site://` and asked which app should (product owner,
        // 2026-12-11), so it opens at the site's address on this Mac.
        if let siteFile = LocalSiteWebAddress.webURL(forLibraryURL: url) {
            open(siteFile, profileID: profileID)
            return
        }
        guard isWebLink(url) else {
            NSWorkspace.shared.open(url)
            return
        }
        if let vm = AppModelBridge.studio, vm.openAppLink(url) { return }
        if inLibrary, let vm = AppModelBridge.studio, vm.openSavedPaper(forLink: url, exceptOnScreen: fromReader) { return }
        if opensInApp(url), let vm = AppModelBridge.studio {
            vm.openInBrowser(url, profileID: profileID)
            if let state = StudioWindowRegistry.shared.activeState,
               let window = StudioWorkspaceWindowCoordinator.shared.window(for: state),
               !window.isKeyWindow {
                window.makeKeyAndOrderFront(nil)
            }
        } else {
            BrowserPasskeySupport.openOutside(url)
        }
    }

    /// The same choice for a SwiftUI `Link` or a link in a `Text`: the
    /// Studio window's `openURL` (`ForeverLMApp`).
    @MainActor
    ///
    /// An app link a card or a reply writes (`foreverlm://source/…`) goes to
    /// this running app: under a build whose own scheme differs (`foreverlm-dev`
    /// in Dev) it is readdressed to that scheme first, so the system never
    /// hands it to another ForeverLM that happens to be installed.
    static func handle(_ url: URL) -> OpenURLAction.Result {
        let ownScheme = ForeverLMRuntimeIdentity.urlScheme
        if url.scheme?.lowercased() == "foreverlm", ownScheme.lowercased() != "foreverlm",
           var parts = URLComponents(url: url, resolvingAgainstBaseURL: false) {
            parts.scheme = ownScheme
            if let own = parts.url {
                NSWorkspace.shared.open(own)
                return .handled
            }
        }
        guard isWebLink(url) else { return .systemAction }
        open(url)
        return .handled
    }
}
