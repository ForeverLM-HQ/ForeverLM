import SwiftUI
import WebKit

// MARK: - Decks of slides on the phone
//
// The Mac's Space › Slides (`LibraryDecks`): the learner's decks, a deck's slides in order and
// nested, and one slide at a time to swipe through, live, with nothing drawn on or under it. The
// phone reads decks; they are made and changed on the Mac and by assistants.

/// Every deck in use, the newest first, with a new slide drawn from here.
struct MobileSpaceDecksScreen: View {
    @Environment(MobileSpaceStore.self) private var store
    @State private var query = ""
    @State private var makesSlide = false

    var body: some View {
        MobileSpaceDeckList(query: query)
            .navigationTitle(MobileSpacePlace.slides.title)
            .searchable(text: $query, prompt: "Search by name")
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button("New Slide", systemImage: "plus") { makesSlide = true }
                        .accessibilityIdentifier("space.slides.new")
                }
            }
            .sheet(isPresented: $makesSlide) {
                MobileConceptNewCardSheet()
                    .environment(store)
            }
            .accessibilityIdentifier("space.list.slides")
    }
}

/// Home's Slides tab: the decks, as Space › Slides lists them.
struct MobileHomeSlides: View {
    let open: (MobileShellRoute) -> Void

    @MainActor
    static func hasAny(in store: MobileSpaceStore) -> Bool {
        store.decks.all.contains { !$0.isTrashed } || store.pages.contains(where: MobileConceptReviewView.isCard)
    }

    var body: some View {
        MobileSpaceDeckList(query: "")
            .mobileReadableWidth()
            .environment(\.spaceNavigation, MobileSpaceNavigation(
                openRoute: open, openPage: { open(.page($0)) }, openPlace: { open(.space($0)) }
            ))
            .accessibilityIdentifier("home.slides")
    }
}

/// The decks, then the cards in none: a story is a deck of its own, and a new
/// card is listed here until it is put in a deck.
struct MobileSpaceDeckList: View {
    let query: String
    @Environment(MobileSpaceStore.self) private var store
    @Environment(\.spaceNavigation) private var navigation

    var body: some View {
        let decks = store.decks.all.filter { !$0.isTrashed }
        let shown = decks.filter { query.isEmpty || $0.name.localizedCaseInsensitiveContains(query) }
        let inDecks = Set(decks.flatMap(\.slideIDs))
        let stories = MobileConceptReviewView.cards(in: store.pages, chosen: store.conceptOrder).filter {
            !inDecks.contains($0.id.lowercased()) && (query.isEmpty || $0.title.localizedCaseInsensitiveContains(query))
        }
        List {
            ForEach(shown) { MobileSpaceDeckRow(deck: $0) }
            if !stories.isEmpty {
                Section("Stories") {
                    ForEach(stories) { story in
                        Button { navigation.openPage(story.id) } label: {
                            Label {
                                Text(story.title).lineLimit(2)
                            } icon: {
                                Image(systemName: MobileSpacePlace.slides.symbolName)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .tint(.primary)
                    }
                }
            }
        }
        .overlay {
            if !stories.isEmpty {
                EmptyView()
            } else if decks.isEmpty {
                ContentUnavailableView("No decks yet", systemImage: MobileSpacePlace.slides.symbolName)
            } else if shown.isEmpty {
                ContentUnavailableView.search(text: query)
            }
        }
        .safeAreaInset(edge: .bottom) { MobileConceptDrawingBanner(open: { navigation.openPage($0) }) }
        .refreshable { await store.refresh() }
    }
}

/// A deck in a list: its name and how many slides it has.
struct MobileSpaceDeckRow: View {
    let deck: LibraryDeck
    @Environment(MobileSpaceStore.self) private var store
    @Environment(\.spaceNavigation) private var navigation
    @Environment(\.spaceBooks) private var books
    @State private var cover: UIImage?

    /// The record of the book this is the deck of, which has the book's cover.
    private var coverRecordName: String? {
        deck.bookID(titles: books.mapValues(\.title)).flatMap { books[$0]?.recordName }
    }

    var body: some View {
        let count = deck.slideIDs.filter { store.slides[$0] != nil }.count
        Button {
            navigation.openPlace(.deck(deck.id))
        } label: {
            Label {
                HStack {
                    Text(deck.name).lineLimit(2)
                    Spacer(minLength: 12)
                    Text(count, format: .number)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .accessibilityLabel(count == 1 ? "1 slide" : "\(count) slides")
                }
            } icon: {
                if let cover {
                    Image(uiImage: cover)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .clipShape(RoundedRectangle(cornerRadius: 3, style: .continuous))
                        .frame(width: 28, height: 40)
                } else {
                    Image(systemName: MobileSpacePlace.slides.symbolName)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .tint(.primary)
        .task(id: coverRecordName) {
            guard let coverRecordName else {
                cover = nil
                return
            }
            cover = await MobileSourceArtworkLoader.bookCover(recordName: coverRecordName)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("space.deck.\(deck.id)")
    }
}

/// One deck: its slides in order, each under the one it goes deeper into. A tap opens the slide.
struct MobileSpaceDeckScreen: View {
    let deckID: String
    /// The set of cards it was, when a link to that one opened it.
    var movedFrom: String?
    /// The slide a link named, shown as the deck opens.
    var opensSlide: String?
    @Environment(MobileSpaceStore.self) private var store
    @Environment(\.spaceNavigation) private var navigation
    @Environment(\.openURL) private var openURL
    @State private var showing: MobileDeckShowing?
    @State private var review: ConceptReview?
    @State private var hasOpenedSlide = false

    /// A slide deeper than this stands as far in as the last level that has room beside its picture.
    private static let deepestIndent = 4

    var body: some View {
        let deck = store.decks.deck(deckID).flatMap { $0.isTrashed ? nil : $0 }
        let slides = deck.map { MobileSpaceListing.slides(of: $0, held: store.slides) } ?? []
        List {
            ForEach(Array(slides.enumerated()), id: \.element.slide.id) { index, item in
                if let name = deck?.names[item.slide.id.lowercased()] {
                    Text(name)
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(.secondary)
                        .padding(.leading, CGFloat(min(item.level, Self.deepestIndent)) * 16)
                        .padding(.top, 8)
                        .listRowSeparator(.hidden)
                        .accessibilityAddTraits(.isHeader)
                }
                Button {
                    if item.slide.isCard {
                        navigation.openPage(item.slide.id)
                    } else {
                        show(item.slide, among: slides.map(\.slide))
                    }
                } label: {
                    HStack(spacing: 12) {
                        MobileSlideThumbnail(slide: item.slide, number: index + 1)
                            .frame(width: 112, height: 63)
                            .background(Color.primary.opacity(0.06))
                            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                        Text(item.slide.title.isEmpty ? "Slide \(index + 1)" : item.slide.title)
                            .font(.subheadline)
                            .lineLimit(3)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(.leading, CGFloat(min(item.level, Self.deepestIndent)) * 16)
                    .contentShape(Rectangle())
                }
                .tint(.primary)
                // No line under the title.
                .listRowSeparator(index == 0 ? .hidden : .automatic, edges: .top)
                .accessibilityIdentifier("space.deck.slide.\(index + 1)")
            }
        }
        .listStyle(.plain)
        .overlay {
            if deck == nil {
                ContentUnavailableView("This deck was deleted", systemImage: MobileSpacePlace.slides.symbolName)
            } else if slides.isEmpty {
                ContentUnavailableView("No slides on this device yet", systemImage: MobileSpacePlace.slides.symbolName)
            }
        }
        .navigationTitle(deck?.name ?? MobileSpacePlace.slides.title)
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await store.refresh() }
        .toolbar {
            if deck != nil, let talk = store.slideTalks.url(of: deckID) {
                ToolbarItem(placement: .primaryAction) {
                    Button("Open Talk", systemImage: "play.rectangle") { follow(talk) }
                        .accessibilityIdentifier("space.deck.talk")
                }
            }
            let cards = slides.map(\.slide).filter(\.isCard).map { ConceptReview.Card(id: $0.id, title: $0.title) }
            if !cards.isEmpty {
                ToolbarItem(placement: .primaryAction) {
                    Menu("Review") {
                        Button("One by One") { review = ConceptReview(cards: cards, mode: .look) }
                        Button("Picture It First") { review = ConceptReview(cards: cards, mode: .recall) }
                        Button("Quiz") { review = ConceptReview(cards: cards, mode: .quiz) }
                    }
                    .accessibilityIdentifier("space.deck.review")
                }
            }
        }
        .sheet(item: $review) { pass in
            MobileConceptReviewView(review: pass, openSource: { navigation.openRoute(.source($0, notebookID: nil)) })
        }
        .fullScreenCover(item: $showing) { showing in
            MobileDeckPlayer(showing: showing) { url in
                self.showing = nil
                follow(url)
            }
        }
        // The slide a link to the old set names; the deck alone where it names none.
        .onChange(of: store.conceptPart, initial: true) { _, asked in
            guard let asked, asked.cardID == movedFrom else { return }
            store.conceptPart = nil
            guard let id = store.storyMoves.place(of: asked.cardID, part: asked.part)?.slideID,
                  let item = slides.first(where: { $0.slide.id.lowercased() == id }) else { return }
            show(item.slide, among: slides.map(\.slide))
        }
        // Once as the deck opens, and again each time the slide's link is followed.
        .onAppear {
            guard !hasOpenedSlide else { return }
            hasOpenedSlide = true
            showLinked(among: slides.map(\.slide))
        }
        .onChange(of: store.followedPage) { _, followed in
            guard let followed, followed.id == opensSlide else { return }
            showLinked(among: slides.map(\.slide))
        }
        .accessibilityIdentifier("space.list.deck")
    }

    private func showLinked(among all: [MobileSpaceSlide]) {
        guard let id = opensSlide?.lowercased(), let slide = all.first(where: { $0.id.lowercased() == id }) else { return }
        show(slide, among: all)
    }

    private func show(_ slide: MobileSpaceSlide, among all: [MobileSpaceSlide]) {
        let pictures = all.filter { !$0.isCard }
        showing = MobileDeckShowing(
            slides: pictures, index: pictures.firstIndex(of: slide) ?? 0,
            talks: pictures.reduce(into: [:]) { $0[$1.id] = store.slideTalks.url(ofSlide: $1.id, inDeck: deckID) },
            notes: pictures.reduce(into: [:]) { $0[$1.id] = store.slideNotes.text(of: $1.id) }
        )
    }

    /// A link on a slide, or the talk it is from: a source of the library in the Reader.
    private func follow(_ url: URL) {
        if case .source(let id)? = MobileDeepLink.parse(url) {
            navigation.openRoute(.source(id, notebookID: nil))
        } else {
            openURL(url)
        }
    }
}

/// The slides being swiped through, as they were when the deck was opened.
struct MobileDeckShowing: Identifiable {
    let id = UUID()
    let slides: [MobileSpaceSlide]
    let index: Int
    /// The talk each slide is from, by the slide's id.
    var talks: [String: URL] = [:]
    /// The speaker notes of the slides that have them, by the slide's id.
    var notes: [String: String] = [:]
}

/// A slide's small picture; its number until there is one.
private struct MobileSlideThumbnail: View {
    let slide: MobileSpaceSlide
    let number: Int
    private let thumbnails = MobileConceptThumbnails.shared

    var body: some View {
        let key = MobileConceptThumbnails.key(cardID: slide.id, revision: slide.revision)
        Color.clear
            .overlay {
                if let image = thumbnails.images[key] {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFit()
                } else {
                    Text(number, format: .number)
                        .font(.caption)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
            }
            .accessibilityHidden(true)
            .onAppear(perform: request)
            .onChange(of: key) { _, _ in request() }
            .onDisappear { thumbnails.withdraw(key) }
    }

    private func request() {
        thumbnails.request(cardID: slide.id, revision: slide.revision, number: number, isSlide: !slide.isCard)
    }
}

// MARK: - One slide at a time

/// A deck to swipe through, a slide as large as the screen lets it be. Upright, the way out and the
/// slide's place are above it; with the phone on its side only the way out is there, in the margin
/// beside the slide.
struct MobileDeckPlayer: View {
    let slides: [MobileSpaceSlide]
    private let talks: [String: URL]
    private let notes: [String: String]
    /// Follows a link on a slide, once the player is closed.
    let follow: (URL) -> Void
    @State private var index: Int
    /// From the start in a deck with notes: under an upright slide there is room.
    @State private var showsNotes: Bool
    @Environment(\.dismiss) private var dismiss
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    init(showing: MobileDeckShowing, follow: @escaping (URL) -> Void) {
        slides = showing.slides
        talks = showing.talks
        notes = showing.notes
        _showsNotes = State(initialValue: !showing.notes.isEmpty)
        self.follow = follow
        _index = State(initialValue: showing.index)
    }

    var body: some View {
        let isOnItsSide = verticalSizeClass == .compact
        VStack(spacing: 0) {
            if !isOnItsSide {
                ZStack {
                    Text("\(index + 1) of \(slides.count)")
                        .font(.subheadline)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                    closeButton
                        .frame(maxWidth: .infinity, alignment: .leading)
                    HStack(spacing: 0) {
                        // Only in a deck with notes; there it stays put from slide to slide.
                        if !notes.isEmpty {
                            Button { showsNotes.toggle() } label: {
                                Image(systemName: "note.text")
                                    .font(.body.weight(.semibold))
                                    .frame(width: 44, height: 44)
                                    .contentShape(Rectangle())
                            }
                            .tint(.primary)
                            .accessibilityLabel(showsNotes ? "Hide Speaker Notes" : "Show Speaker Notes")
                            .accessibilityIdentifier("space.deck.player.notes")
                        }
                        if slides.indices.contains(index), let talk = talks[slides[index].id] {
                            Button { follow(talk) } label: {
                                Image(systemName: "play.rectangle")
                                    .font(.body.weight(.semibold))
                                    .frame(width: 44, height: 44)
                                    .contentShape(Rectangle())
                            }
                            .tint(.primary)
                            .accessibilityLabel("Open Talk")
                            .accessibilityIdentifier("space.deck.player.talk")
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .trailing)
                }
                .padding(.horizontal, 8)
            }
            TabView(selection: $index) {
                ForEach(Array(slides.enumerated()), id: \.offset) { offset, slide in
                    Group {
                        // Only the slide on screen and the two beside it are live: a deck can
                        // hold hundreds of pages.
                        if abs(offset - index) <= 1 {
                            MobileSlideView(slide: slide, follow: follow)
                        } else {
                            Color.clear
                        }
                    }
                    .accessibilityElement(children: .contain)
                    .accessibilityLabel(slide.title)
                    .tag(offset)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            if showsNotes, !isOnItsSide, slides.indices.contains(index) {
                let said = notes[slides[index].id]
                ScrollView {
                    Text(said ?? "No notes for this slide")
                        .font(.body)
                        .foregroundStyle(said == nil ? .secondary : .primary)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 20)
                        .padding(.vertical, 12)
                }
                .containerRelativeFrame(.vertical) { height, _ in height * 0.4 }
                .id(index)
                .accessibilityIdentifier("space.deck.player.notes.text")
            }
        }
        .overlay(alignment: .topLeading) {
            if isOnItsSide { closeButton }
        }
        .background(Color.black.ignoresSafeArea())
        .preferredColorScheme(.dark)
        .accessibilityIdentifier("space.deck.player")
    }

    private var closeButton: some View {
        Button { dismiss() } label: {
            Image(systemName: "xmark")
                .font(.body.weight(.semibold))
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .tint(.primary)
        .accessibilityLabel("Close")
        .accessibilityIdentifier("space.deck.close")
    }
}

/// A slide fetched when it is next to be seen, then shown live.
struct MobileSlideView: View {
    let slide: MobileSpaceSlide
    let follow: (URL) -> Void
    @State private var address: URL?
    @State private var failure: String?
    @State private var isDrawn = false

    var body: some View {
        ZStack {
            if let address {
                MobileSlidePage(address: address, follow: follow) { isDrawn = true }
            }
            if let failure {
                ContentUnavailableView("Slide Unavailable", systemImage: MobileSpacePlace.slides.symbolName, description: Text(failure))
            } else if !isDrawn {
                ProgressView()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task(id: slide) {
            do {
                guard case .local(let url) = try await MobileAnimationSiteStore.shared.page(forSlideID: slide.id) else { return }
                if !Task.isCancelled { address = url }
            } catch {
                if !Task.isCancelled { failure = error.localizedDescription }
            }
        }
    }
}

/// A slide's own page, laid out as wide as the Mac lays it out and scaled to fit, showing the slide
/// and nothing of the page around it. Two fingers enlarge it.
struct MobileSlidePage: UIViewRepresentable {
    let address: URL
    let follow: (URL) -> Void
    /// The slide is on screen.
    let onDrawn: () -> Void

    /// The page when the Mac photographs a slide: slides are written for this width.
    static let layout = CGSize(width: 1_120, height: 630)
    /// The most a page is laid out tall, for a slide lower on it.
    static let tallest: CGFloat = 4_000

    private static let world = WKContentWorld.world(name: "ForeverLMSlide")
    private static let messageName = "foreverlmSlide"
    /// The slide's place on its page: the one element the page marks (`SlidePage`).
    private static let place = """
    (function () {
      var el = document.querySelector('[data-canvas]') || document.querySelector('[data-recall]');
      if (!el) return null;
      var r = el.getBoundingClientRect();
      return { x: r.left + window.scrollX, y: r.top + window.scrollY, w: r.width, h: r.height };
    })()
    """
    /// Lays any page out as wide as its web view, as a Mac does. Without a viewport of its own a page
    /// gets 980 points here, blown up to fill the view, so the slide is not where the page says.
    private static let wide = """
    (function () {
      var all = document.querySelectorAll('meta[name="viewport" i]');
      for (var i = 0; i < all.length; i++) all[i].remove();
      var meta = document.createElement('meta');
      meta.name = 'viewport';
      meta.content = 'width=device-width, initial-scale=1';
      (document.head || document.documentElement).appendChild(meta);
    })();
    """
    /// Says where the slide is once the page has loaded, and again when it moves or grows.
    private static let script = """
    (function () {
      function tell() { window.webkit.messageHandlers.\(messageName).postMessage(\(place)); }
      function start() {
        tell();
        var el = document.querySelector('[data-canvas]') || document.querySelector('[data-recall]');
        if (el && window.ResizeObserver) new ResizeObserver(tell).observe(el);
      }
      if (document.readyState === 'complete') start(); else window.addEventListener('load', start);
    })();
    """

    /// The slide's place on the page a web view shows; nil when the page marks none.
    static func frame(in webView: WKWebView) async -> CGRect? {
        frame(try? await webView.evaluateJavaScript(place, in: nil, contentWorld: world))
    }

    private static func frame(_ value: Any?) -> CGRect? {
        guard let value = value as? [String: Any] else { return nil }
        func number(_ key: String) -> CGFloat { CGFloat((value[key] as? NSNumber)?.doubleValue ?? 0) }
        let rect = CGRect(x: number("x"), y: number("y"), width: number("w"), height: number("h"))
        return rect.width >= 20 && rect.height >= 20 ? trimmed(rect) : nil
    }

    /// A slide is 16:9. One whose drawing stands on a line of text is a few points taller, and the
    /// page shows in that strip along its foot.
    static func trimmed(_ slide: CGRect) -> CGRect {
        let height = slide.width * 9 / 16
        guard slide.height > height, slide.height - height <= height * 0.02 else { return slide }
        return CGRect(x: slide.minX, y: slide.minY, width: slide.width, height: height)
    }

    /// How tall the page is laid out for the whole slide to be on it.
    static func pageHeight(for slide: CGRect) -> CGFloat {
        min(max(layout.height, slide.maxY.rounded(.up)), tallest)
    }

    /// Sets a web view's configuration up to lay a slide's page out as the Mac does.
    static func prepare(_ configuration: WKWebViewConfiguration) {
        MobileLocalSiteSchemeHandler.install(on: configuration)
        configuration.userContentController.addUserScript(
            WKUserScript(source: wide, injectionTime: .atDocumentEnd, forMainFrameOnly: true, in: world)
        )
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> Stage {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        configuration.preferences.javaScriptCanOpenWindowsAutomatically = false
        configuration.allowsInlineMediaPlayback = true
        configuration.mediaTypesRequiringUserActionForPlayback = .audio
        Self.prepare(configuration)
        configuration.userContentController.addUserScript(
            WKUserScript(source: Self.script, injectionTime: .atDocumentEnd, forMainFrameOnly: true, in: Self.world)
        )
        configuration.userContentController.add(Relay(context.coordinator), contentWorld: Self.world, name: Self.messageName)
        let webView = WKWebView(frame: CGRect(origin: .zero, size: Self.layout), configuration: configuration)
        webView.navigationDelegate = context.coordinator
        webView.uiDelegate = context.coordinator
        let stage = Stage(webView: webView)
        context.coordinator.stage = stage
        context.coordinator.load(address)
        return stage
    }

    func updateUIView(_ stage: Stage, context: Context) {
        context.coordinator.parent = self
        context.coordinator.load(address)
    }

    static func dismantleUIView(_ stage: Stage, coordinator: Coordinator) {
        stage.webView.configuration.userContentController.removeScriptMessageHandler(forName: messageName, contentWorld: world)
        stage.webView.stopLoading()
    }

    /// The page holds its handler; this keeps it from holding the coordinator.
    private final class Relay: NSObject, WKScriptMessageHandler {
        weak var target: Coordinator?

        init(_ target: Coordinator) { self.target = target }

        func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
            target?.show(MobileSlidePage.frame(message.body))
        }
    }

    @MainActor
    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate {
        var parent: MobileSlidePage
        weak var stage: Stage?
        private var loaded: URL?

        init(_ parent: MobileSlidePage) { self.parent = parent }

        func load(_ address: URL) {
            guard loaded != address, let stage else { return }
            loaded = address
            stage.webView.load(URLRequest(url: address))
        }

        /// The page says where its slide is by itself; this asks one that has not.
        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            guard stage?.isShown == false else { return }
            Task { [weak self] in
                let slide = await MobileSlidePage.frame(in: webView)
                if self?.stage?.isShown == false { self?.show(slide) }
            }
        }

        /// The system took the page's process, to save memory.
        func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
            webView.reload()
        }

        /// A page that marks no slide is shown from its top.
        func show(_ slide: CGRect?) {
            guard let stage else { return }
            let wasShown = stage.isShown
            stage.show(slide ?? CGRect(origin: .zero, size: MobileSlidePage.layout))
            if !wasShown { parent.onDrawn() }
        }

        func webView(
            _ webView: WKWebView,
            decidePolicyFor navigationAction: WKNavigationAction,
            decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void
        ) {
            guard let url = navigationAction.request.url else { return decisionHandler(.cancel) }
            let isOwn = url.scheme?.lowercased() == parent.address.scheme?.lowercased()
                && url.host?.lowercased() == parent.address.host?.lowercased()
            if isOwn || url.absoluteString == "about:blank" { return decisionHandler(.allow) }
            decisionHandler(.cancel)
            // Only a link that was tapped leaves the slide.
            if navigationAction.navigationType == .linkActivated { parent.follow(url) }
        }

        func webView(
            _ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
            for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures
        ) -> WKWebView? {
            nil
        }
    }

    /// The slide cut out of its page, fitted to the screen.
    final class Stage: UIScrollView, UIScrollViewDelegate {
        let webView: WKWebView
        private let cut = UIView()
        private var slide: CGRect?
        private var fitted: CGSize = .zero

        var isShown: Bool { slide != nil }

        init(webView: WKWebView) {
            self.webView = webView
            super.init(frame: .zero)
            delegate = self
            maximumZoomScale = 4
            showsHorizontalScrollIndicator = false
            showsVerticalScrollIndicator = false
            contentInsetAdjustmentBehavior = .never
            cut.clipsToBounds = true
            cut.alpha = 0
            webView.scrollView.isScrollEnabled = false
            webView.scrollView.contentInsetAdjustmentBehavior = .never
            webView.layer.anchorPoint = .zero
            cut.addSubview(webView)
            addSubview(cut)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

        func show(_ new: CGRect) {
            // The page's own zoom would move the slide out of the cut; the stage has one.
            webView.scrollView.pinchGestureRecognizer?.isEnabled = false
            if let slide, abs(slide.minX - new.minX) < 1, abs(slide.minY - new.minY) < 1,
               abs(slide.width - new.width) < 1, abs(slide.height - new.height) < 1 { return }
            slide = new
            fit()
            cut.alpha = 1
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            // Scrolling lays out too: only a new size fits the slide again.
            if bounds.size != fitted { fit() }
            center()
        }

        private func fit() {
            fitted = bounds.size
            guard let slide, bounds.width > 0, bounds.height > 0 else { return }
            zoomScale = 1
            let scale = min(bounds.width / slide.width, bounds.height / slide.height)
            let height = MobileSlidePage.pageHeight(for: slide)
            webView.transform = .identity
            webView.bounds = CGRect(x: 0, y: 0, width: MobileSlidePage.layout.width, height: height)
            webView.transform = CGAffineTransform(scaleX: scale, y: scale)
            // Its anchor is its top left corner.
            webView.center = CGPoint(x: -slide.minX * scale, y: -slide.minY * scale)
            cut.frame = CGRect(x: 0, y: 0, width: slide.width * scale, height: slide.height * scale)
            contentSize = cut.frame.size
            center()
        }

        /// In the middle while it is smaller than the screen.
        private func center() {
            cut.center = CGPoint(x: max(contentSize.width, bounds.width) / 2, y: max(contentSize.height, bounds.height) / 2)
        }

        func viewForZooming(in scrollView: UIScrollView) -> UIView? { cut }
        func scrollViewDidZoom(_ scrollView: UIScrollView) { center() }
    }
}
