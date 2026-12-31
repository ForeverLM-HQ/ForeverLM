import AppKit
import SwiftUI

// MARK: - The talks and PDFs under Slides, and decks in the canvas's Slides search

/// A slide's small picture, read off the main actor and kept while there is
/// room. Slides of any shape stand whole in one 16:9 frame.
private struct DeckSlideThumbnail: View {
    let slide: DeckSlide
    var maxPixel: CGFloat = 480

    private static let kept: NSCache<NSString, NSImage> = {
        let cache = NSCache<NSString, NSImage>()
        cache.countLimit = 300
        return cache
    }()

    @State private var image: NSImage?
    @State private var isMissing = false

    var body: some View {
        Color.primary.opacity(0.06)
            .aspectRatio(KnowledgeMap.slideAspect, contentMode: .fit)
            .overlay {
                if let image {
                    Image(nsImage: image).resizable().scaledToFit()
                } else if isMissing {
                    Image(systemName: "photo")
                        .foregroundStyle(.tertiary)
                        .accessibilityLabel("This slide's picture is not on this Mac yet")
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.5)
            )
            .task(id: pictureName) { await load() }
    }

    /// With its file: a slide that builds up keeps its first second and shows its last step.
    private var pictureName: String {
        let file = if case .frame(let frame) = slide.place { frame.imagePath } else { "" }
        return "\(slide.key)|\(file)|\(Int(maxPixel))"
    }

    private func load() async {
        let name = pictureName as NSString
        if let kept = Self.kept.object(forKey: name) {
            image = kept
            return
        }
        let slide = slide
        let maxPixel = maxPixel
        let read = await Task.detached(priority: .userInitiated) {
            DeckSlidePicture.image(of: slide, maxPixel: maxPixel)
        }.value
        guard !Task.isCancelled else { return }
        if let read { Self.kept.setObject(read, forKey: name) }
        image = read
        isMissing = read == nil
    }
}

/// A picture over one or two lines: a deck by its first slide, or one slide.
private struct SlideDeckCell: View {
    let slide: DeckSlide
    let title: String
    let detail: String
    /// Nil where a click opens the cell; else whether the slide is chosen.
    var isChosen: Bool?
    let hint: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 4) {
                DeckSlideThumbnail(slide: slide)
                    .overlay {
                        if isChosen == true {
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .strokeBorder(Color.accentColor, lineWidth: 2.5)
                        }
                    }
                    .overlay(alignment: .topTrailing) {
                        if isChosen == true {
                            Image(systemName: "checkmark.circle.fill")
                                .symbolRenderingMode(.palette)
                                .foregroundStyle(.white, Color.accentColor)
                                .zoomedSystemFont(size: 16)
                                .padding(6)
                                .accessibilityHidden(true)
                        }
                    }
                if !title.isEmpty {
                    Text(title)
                        .zoomedSystemFont(size: 12, weight: .medium)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Text(detail)
                    .zoomedSystemFont(size: 11)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
            .padding(6)
            .contentShape(Rectangle())
        }
        .buttonStyle(.hoverWash(cornerRadius: 10, inset: 0, opacity: 0.06))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title.isEmpty ? detail : title)
        .accessibilityValue(title.isEmpty ? "" : detail)
        .accessibilityHint(hint)
        .accessibilityAddTraits(isChosen == true ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction { action() }
    }
}

struct SlideDeckHeading: View {
    let title: String

    var body: some View {
        Text(title)
            .zoomedSystemFont(size: 11, weight: .semibold)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 6)
            .padding(.top, 8)
            .accessibilityAddTraits(.isHeader)
    }
}

/// **Put … on Canvas ▸**: the learner's canvases, then **New Canvas…**. The
/// one chosen is handed on by its id.
struct CanvasChoiceMenu: View {
    @Environment(StudioViewModel.self) private var vm
    @Environment(StudioWindowState.self) private var windowState: StudioWindowState?
    let title: String
    /// What a new canvas is named to start with.
    let suggestion: String
    let put: (String) -> Void

    var body: some View {
        if vm.listsCanvases, !vm.isActiveLibraryReadOnly {
            let canvases = vm.inWindow(windowState) { vm.canvasesToAddTo }
            Menu {
                ForEach(canvases) { canvas in
                    Button(canvas.name) { put(canvas.id) }
                }
                if !canvases.isEmpty { Divider() }
                Button("New Canvas…") {
                    KnowledgeMapCanvasNamePrompt.ask(startingWith: KnowledgeMapCanvases.cleanedName(suggestion)) { name in
                        put(vm.createCanvas(named: name).id)
                    }
                }
            } label: {
                Label(title, systemImage: "rectangle.on.rectangle")
            }
        }
    }
}

// MARK: - The talks and PDFs under Slides

/// The decks the library's sources hold, newest first: talks and recordings by
/// the slides taken from them, and PDFs of slides. Part of the scroll of the
/// Space's Slides, under the learner's own decks, and nowhere among the sources
/// (product owner, 2026-12-30: "i don't think slides should be their own
/// source; they should be their own item in spaces"). The page's search finds a
/// deck by its title and a slide by what is written on it. A click opens the deck.
struct SlideDeckShelfView: View {
    @Environment(StudioViewModel.self) private var vm
    @Environment(StudioWindowState.self) private var optionalWindowState: StudioWindowState?
    @Environment(\.studioPaneTabIsShown) private var paneTabIsShown
    let query: String
    /// Something else is listed over it, so nothing found here needs no word.
    var hidesEmpty = false

    private var windowState: StudioWindowState { optionalWindowState ?? vm.activeWindowState }

    private let shelf = SlideDeckShelf.shared
    private let columns = [GridItem(.adaptive(minimum: 170, maximum: 280), spacing: 8, alignment: .top)]

    var body: some View {
        let all = shelf.decks
        Group {
            if let all {
                let found = SlideDeckSearch.matches(query, in: all)
                if found.decks.isEmpty, found.slides.isEmpty {
                    if !hidesEmpty {
                        Text(all.isEmpty
                            ? "No slides yet. The slides of a talk are taken by themselves once it is in your library, and a PDF of slides is listed here too."
                            : "No slides match.")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: 360)
                            .padding(24)
                            .frame(maxWidth: .infinity)
                    }
                } else {
                    grid(found, decks: Dictionary(all.map { ($0.sourceID, $0) }, uniquingKeysWith: { first, _ in first }))
                }
            } else {
                ProgressView()
                    .controlSize(.small)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        // Read again each time the list comes up, for what was taken since.
        .task(id: "\(paneTabIsShown)|\(vm.articles.count)|\(vm.activeTeamID ?? "")") {
            guard paneTabIsShown else { return }
            await shelf.refresh(from: vm)
        }
        .task(id: "\(query.isEmpty)|\(all?.count ?? 0)") {
            if !query.isEmpty { await shelf.readPages() }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Slides")
        .accessibilityIdentifier("space.slides.sources")
    }

    private func grid(_ found: (decks: [SlideDeck], slides: [DeckSlide]), decks: [String: SlideDeck]) -> some View {
        LazyVStack(spacing: 8) {
            if !found.decks.isEmpty {
                SlideDeckHeading(title: "Talks and PDFs")
                LazyVGrid(columns: columns, spacing: 8) {
                    ForEach(found.decks) { deck in cell(deck) }
                }
            }
            if !found.slides.isEmpty {
                SlideDeckHeading(title: "Slides that mention it")
                LazyVGrid(columns: columns, spacing: 8) {
                    ForEach(found.slides.prefix(SlideDeckSearch.shown)) { slide in
                        if let deck = decks[slide.sourceID] { cell(slide, of: deck) }
                    }
                }
                if found.slides.count > SlideDeckSearch.shown {
                    Text("Showing \(SlideDeckSearch.shown) of \(found.slides.count) slides. Type more to narrow them down.")
                        .zoomedSystemFont(size: 11.5)
                        .foregroundStyle(.secondary)
                        .padding(.vertical, 8)
                }
            }
        }
        .padding(.vertical, 6)
    }

    @ViewBuilder
    private func cell(_ deck: SlideDeck) -> some View {
        if let first = deck.slides.first {
            SlideDeckCell(slide: first, title: deck.title, detail: deck.count, hint: "Opens the slides") {
                vm.task(in: windowState) { await vm.openSlideDeck(deck, in: windowState) }
            }
            .onDrag { StudioItemDragPayload.carry(vm.dragDestination(of: deck), on: NSItemProvider()) }
            .contextMenu {
                Button("Open", systemImage: "rectangle.stack") {
                    vm.task(in: windowState) { await vm.openSlideDeck(deck, in: windowState) }
                }
                CanvasChoiceMenu(title: "Put All \(deck.count) on Canvas", suggestion: deck.title) { canvasID in
                    vm.task(in: windowState) { await vm.putDeckSlides(deck.slides, of: deck, onCanvas: canvasID, in: windowState) }
                }
                Divider()
                SlideExportMenu { vm.exportDeckSlides(deck.slides, of: deck, as: $0) }
            }
        }
    }

    private func cell(_ slide: DeckSlide, of deck: SlideDeck) -> some View {
        SlideDeckCell(
            slide: slide, title: slide.title(inDeck: deck.title), detail: deck.title, hint: "Opens the slides at this one"
        ) {
            vm.task(in: windowState) { await vm.openSlideDeck(deck, at: slide, in: windowState) }
        }
        .onDrag { StudioItemDragPayload.carry(vm.dragDestination(of: deck, at: slide), on: NSItemProvider()) }
        .contextMenu {
            Button("Open", systemImage: "rectangle.stack") {
                vm.task(in: windowState) { await vm.openSlideDeck(deck, at: slide, in: windowState) }
            }
            CanvasChoiceMenu(title: "Put Slide on Canvas", suggestion: deck.title) { canvasID in
                vm.task(in: windowState) { await vm.putDeckSlides([slide], of: deck, onCanvas: canvasID, in: windowState) }
            }
            Divider()
            SlideExportMenu { vm.exportDeckSlides([slide], of: deck, as: $0) }
        }
    }
}

// MARK: - Decks in the canvas's Slides search

/// The canvas's Slides search on **Decks**: every deck, and in a deck its
/// slides. Clicks choose slides, from one deck or several, and one button puts
/// them on the canvas.
struct KnowledgeMapDeckPicker: View {
    @Environment(StudioViewModel.self) private var vm
    let query: String
    let onPut: ([(slide: DeckSlide, deck: SlideDeck)]) -> Void

    private let shelf = SlideDeckShelf.shared
    private let columns = Array(repeating: GridItem(.flexible(), spacing: 8, alignment: .top), count: 3)
    @State private var openID: String?
    @State private var chosen: Set<String> = []

    private var openDeck: SlideDeck? { openID.flatMap { id in shelf.decks?.first { $0.sourceID == id } } }

    var body: some View {
        VStack(spacing: 0) {
            if let openDeck { head(of: openDeck) }
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            if !chosen.isEmpty { foot }
        }
        .task { await shelf.refresh(from: vm) }
        .task(id: "\(query.isEmpty)|\(shelf.decks?.count ?? 0)") {
            if !query.isEmpty { await shelf.readPages() }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("knowledgeMap.decks")
    }

    /// The open deck's slides, or with words typed those that mention them.
    private func slides(of deck: SlideDeck) -> [DeckSlide] {
        query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? deck.slides : SlideDeckSearch.matches(query, in: [deck]).slides
    }

    private func listed(of decks: [SlideDeck]) -> (decks: [SlideDeck], slides: [DeckSlide]) {
        if let openDeck { return (decks: [], slides: slides(of: openDeck)) }
        return SlideDeckSearch.matches(query, in: decks)
    }

    @ViewBuilder
    private var content: some View {
        if let decks = shelf.decks {
            let found = listed(of: decks)
            if found.decks.isEmpty, found.slides.isEmpty {
                Text(decks.isEmpty
                    ? "No decks yet. Talks with slides and PDFs of slides in your library are listed here."
                    : "No slide mentions “\(query.trimmingCharacters(in: .whitespacesAndNewlines))”.")
                    .zoomedSystemFont(size: 13)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(24)
            } else {
                grid(found, titles: Dictionary(decks.map { ($0.sourceID, $0.title) }, uniquingKeysWith: { first, _ in first }))
                    // Each deck's slides start at their top.
                    .id(openID ?? "")
            }
        } else {
            ProgressView().controlSize(.small)
        }
    }

    private func grid(_ found: (decks: [SlideDeck], slides: [DeckSlide]), titles: [String: String]) -> some View {
        ScrollView {
            LazyVStack(spacing: 8) {
                if !found.decks.isEmpty {
                    LazyVGrid(columns: columns, spacing: 8) {
                        ForEach(found.decks) { deck in
                            if let first = deck.slides.first {
                                SlideDeckCell(slide: first, title: deck.title, detail: deck.count, hint: "Shows its slides") { openID = deck.sourceID }
                            }
                        }
                    }
                }
                if !found.slides.isEmpty {
                    if !found.decks.isEmpty { SlideDeckHeading(title: "Slides that mention it") }
                    // An open deck is listed whole; a search over all of them is cut.
                    let shown = openDeck == nil ? found.slides.prefix(SlideDeckSearch.shown) : found.slides[...]
                    LazyVGrid(columns: columns, spacing: 8) {
                        ForEach(shown) { slide in
                            SlideDeckCell(
                                slide: slide, title: "",
                                detail: openDeck == nil ? titles[slide.sourceID] ?? "" : "Slide \(slide.number)",
                                isChosen: chosen.contains(slide.key), hint: "Chooses it for the canvas"
                            ) {
                                if chosen.remove(slide.key) == nil { chosen.insert(slide.key) }
                            }
                        }
                    }
                    if found.slides.count > shown.count {
                        Text("Showing \(shown.count) of \(found.slides.count) slides. Type more to narrow them down.")
                            .zoomedSystemFont(size: 11.5)
                            .foregroundStyle(.secondary)
                            .padding(.vertical, 8)
                    }
                }
            }
            .padding(10)
        }
    }

    private func head(of deck: SlideDeck) -> some View {
        let keys = Set(slides(of: deck).map(\.key))
        let hasAll = !keys.isEmpty && keys.isSubset(of: chosen)
        return HStack(spacing: 6) {
            StudioChromeIconButton(systemImage: "chevron.left", label: "All Decks") { openID = nil }
            Text(deck.title)
                .zoomedSystemFont(size: 13, weight: .medium)
                .lineLimit(1)
            Spacer(minLength: 8)
            Button(hasAll ? "Choose None" : "Choose All") {
                if hasAll { chosen.subtract(keys) } else { chosen.formUnion(keys) }
            }
            .buttonStyle(.hoverWash)
            .zoomedSystemFont(size: 12)
            .disabled(keys.isEmpty)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 4)
    }

    private var foot: some View {
        VStack(spacing: 0) {
            Divider().opacity(0.5)
            HStack {
                Text(chosen.count == 1 ? "1 slide chosen" : "\(chosen.count) slides chosen")
                    .zoomedSystemFont(size: 12)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                Spacer(minLength: 8)
                Button("Put on Canvas") {
                    // In the order their decks have them.
                    onPut((shelf.decks ?? []).flatMap { deck in
                        deck.slides.filter { chosen.contains($0.key) }.map { (slide: $0, deck: deck) }
                    })
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .accessibilityIdentifier("knowledgeMap.decks.put")
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
        }
    }
}
