import AppKit
import SwiftUI

// MARK: - The canvas's Slides button: search every slide, put one on the canvas
//
// Opened only by its button among the tools, and closed by choosing a slide,
// Esc or a click elsewhere: nothing is listed beside a canvas, and nothing is
// put on one, that was not asked for (product owner, 2026-12-27 and -29).

/// The slides of the library as the picker lists them, and the stories their
/// pictures are drawn from, by artifact.
struct KnowledgeMapSlideLibrary {
    var slides: [KnowledgeMapFoundSlide] = []
    var stories: [String: ConceptStorySite] = [:]
    var figures: [String: KnowledgeMapFigureCard] = [:]
}

extension StudioViewModel {
    /// Every slide a canvas can be given: the cards of each story, the story
    /// changed last first, then the slides other sites mark. Read from the
    /// sites' files off the main actor.
    func knowledgeMapSlideLibrary(for map: KnowledgeMapModel) async -> KnowledgeMapSlideLibrary {
        let root = URL(fileURLWithPath: StorageService.libraryRootPath, isDirectory: true)
        var library = KnowledgeMapSlideLibrary()
        for artifact in knowledgeMapFigureSites.sorted(by: { $0.updatedAt > $1.updatedAt }) {
            guard !Task.isCancelled else { return library }
            guard let siteID = LinkedPage.localSiteID(fromURLString: artifact.linkedURL),
                  let address = URL(string: "\(LocalSiteServing.scheme)://\(siteID.lowercased())/"),
                  let story = await ConceptStorySite.read(
                      cardID: artifact.id, address: address,
                      directory: LocalSiteSchemeHandler.siteDirectory(artifactID: siteID, contentRoot: root),
                      revision: "\(siteID)|\(Int(artifact.updatedAt.timeIntervalSince1970))"
                  ) else { continue }
            library.stories[artifact.id] = story
            library.slides += KnowledgeMapSlideSearch.slides(of: story.map, artifactID: artifact.id)
        }
        for figure in map.figureLibrary?.cards ?? [] where library.stories[figure.artifactID] == nil
            && figure.isSlide(aspect: map.figureAspects[figure.ref]) {
            library.figures[figure.ref] = figure
            library.slides.append(KnowledgeMapFoundSlide(
                ref: figure.ref, artifactID: figure.artifactID, title: figure.question, origin: figure.siteTitle
            ))
        }
        return library
    }

    /// A slide chosen in the picker: a story's comes with the slides nested
    /// under it (`putStorySlide`), any other alone. One already on the canvas
    /// is flown to and stays where it is.
    func putKnowledgeMapSlide(_ slide: KnowledgeMapFoundSlide, on map: KnowledgeMapModel) async {
        if map.layout.placements[slide.ref] != nil {
            map.send(.focus(refs: [slide.ref], regionID: nil))
        } else if let card = slide.storyCard {
            await putStorySlide(artifactID: slide.artifactID, cardID: card, on: map)
        } else {
            map.send(.dropAtCenter(refs: [slide.ref], regionName: nil))
        }
    }
}

/// The slides' small pictures while the picker is open: a story's are drawn by
/// its own page, any other slide's is its photograph.
@MainActor
final class KnowledgeMapSlidePictures {
    private var library = KnowledgeMapSlideLibrary()
    private var stories: [String: ConceptStoryPictures] = [:]

    func use(_ library: KnowledgeMapSlideLibrary) {
        close()
        self.library = library
    }

    func picture(of slide: KnowledgeMapFoundSlide) async -> Image? {
        if let card = slide.storyCard, let site = library.stories[slide.artifactID] {
            let pictures = stories[slide.artifactID] ?? ConceptStoryPictures(
                site: site, ground: ConceptStoryGround(site.map.story.ground).css(level: 4)
            )
            stories[slide.artifactID] = pictures
            return await pictures.picture(card).map { Image(decorative: $0, scale: 2) }
        }
        guard let figure = library.figures[slide.ref] else { return nil }
        return await KnowledgeMapFigurePictures.shared.pictures(for: [figure])[slide.ref].map { Image(nsImage: $0) }
    }

    /// Lets the stories' pages go.
    func close() {
        stories.values.forEach { $0.close() }
        stories = [:]
    }
}

/// The search: a field with the cursor in it over a grid of slides. A click or
/// Return puts a slide on the canvas; ↑ and ↓ move by a line. **Decks** lists
/// the talks and PDFs with slides instead (`KnowledgeMapDeckPicker`).
struct KnowledgeMapSlidePicker: View {
    @Environment(StudioViewModel.self) private var vm

    let map: KnowledgeMapModel
    let onChoose: (KnowledgeMapFoundSlide) -> Void
    let onPutDeckSlides: ([(slide: DeckSlide, deck: SlideDeck)]) -> Void

    private static let columns = 3
    private static let size = CGSize(width: 540, height: 460)

    @State private var library: KnowledgeMapSlideLibrary?
    @State private var pictures = KnowledgeMapSlidePictures()
    /// Counts the reads of the library: a slide asks for its picture again after each, as a
    /// read ends the requests of the one before.
    @State private var reads = 0
    @State private var found: [KnowledgeMapFoundSlide] = []
    @State private var query = ""
    @State private var highlighted = 0
    @State private var showsDecks = false
    @FocusState private var fieldFocused: Bool

    private var listed: ArraySlice<KnowledgeMapFoundSlide> { found.prefix(KnowledgeMapSlideSearch.shown) }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .zoomedSystemFont(size: 13)
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                TextField(showsDecks ? "Search decks and their slides" : "Search slides", text: $query)
                    .textFieldStyle(.plain)
                    .zoomedSystemFont(size: 14)
                    .focused($fieldFocused)
                    .onSubmit {
                        if !showsDecks, listed.indices.contains(highlighted) { onChoose(listed[highlighted]) }
                    }
                    .onKeyPress(.downArrow) { move(Self.columns) }
                    .onKeyPress(.upArrow) { move(-Self.columns) }
                    .accessibilityIdentifier("knowledgeMap.slides.field")
                SpaceScopePill(title: "Slides", isSelected: !showsDecks) { show(decks: false) }
                    .help("The slides made for you, and your own")
                SpaceScopePill(title: "Decks", isSelected: showsDecks) { show(decks: true) }
                    .help("The slides of your talks, recordings and PDFs")
                    .accessibilityIdentifier("knowledgeMap.slides.decks")
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            Divider().opacity(0.5)
            if showsDecks {
                KnowledgeMapDeckPicker(query: query, onPut: onPutDeckSlides)
            } else {
                results
            }
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .task {
            fieldFocused = true
            let read = await vm.knowledgeMapSlideLibrary(for: map)
            guard !Task.isCancelled else { return }
            pictures.use(read)
            library = read
            reads += 1
            search()
        }
        .onChange(of: query) { search() }
        .onDisappear { pictures.close() }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("knowledgeMap.slides")
    }

    @ViewBuilder
    private var results: some View {
        if library == nil {
            ProgressView()
                .controlSize(.small)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if found.isEmpty {
            Text(library?.slides.isEmpty == true
                ? "No slides yet. The slides made from your sources are listed here."
                : "No slide mentions “\(query.trimmingCharacters(in: .whitespacesAndNewlines))”.")
                .zoomedSystemFont(size: 13)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(24)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVGrid(
                        columns: Array(repeating: GridItem(.flexible(), spacing: 8, alignment: .top), count: Self.columns),
                        spacing: 8
                    ) {
                        ForEach(Array(listed.enumerated()), id: \.element.id) { index, slide in
                            KnowledgeMapSlideCell(
                                slide: slide, pictures: pictures, read: reads,
                                isOnCanvas: map.layout.placements[slide.ref] != nil,
                                isHighlighted: index == highlighted
                            ) { onChoose(slide) }
                        }
                    }
                    .padding(10)
                    if found.count > listed.count {
                        Text("Showing \(listed.count) of \(found.count) slides. Type more to narrow them down.")
                            .zoomedSystemFont(size: 11.5)
                            .foregroundStyle(.secondary)
                            .padding(.bottom, 12)
                    }
                }
                .onChange(of: highlighted) { _, index in
                    if listed.indices.contains(index) { proxy.scrollTo(listed[index].id) }
                }
                .onChange(of: query) {
                    if let first = listed.first { proxy.scrollTo(first.id, anchor: .top) }
                }
            }
        }
    }

    private func show(decks: Bool) {
        showsDecks = decks
        fieldFocused = true
    }

    private func search() {
        found = KnowledgeMapSlideSearch.matches(query, in: library?.slides ?? [])
        highlighted = 0
    }

    private func move(_ step: Int) -> KeyPress.Result {
        guard !showsDecks else { return .ignored }
        if listed.indices.contains(highlighted + step) { highlighted += step }
        return .handled
    }
}

/// A slide in the search: its picture, its title, and where it comes from.
private struct KnowledgeMapSlideCell: View {
    let slide: KnowledgeMapFoundSlide
    let pictures: KnowledgeMapSlidePictures
    let read: Int
    let isOnCanvas: Bool
    let isHighlighted: Bool
    let choose: () -> Void

    @State private var picture: Image?

    /// "12 slides under it", "On this canvas", or both.
    private var status: String? {
        let parts = [
            slide.deeper > 0 ? (slide.deeper == 1 ? "1 slide under it" : "\(slide.deeper) slides under it") : nil,
            isOnCanvas ? "On this canvas" : nil,
        ].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    var body: some View {
        Button(action: choose) {
            VStack(alignment: .leading, spacing: 4) {
                Color.primary.opacity(0.06)
                    .aspectRatio(KnowledgeMap.slideAspect, contentMode: .fit)
                    .overlay {
                        if let picture { picture.resizable().scaledToFill() }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.5)
                    )
                Text(slide.title)
                    .zoomedSystemFont(size: 12, weight: .medium)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                Text(slide.origin)
                    .zoomedSystemFont(size: 11)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                if let status {
                    Text(status)
                        .zoomedSystemFont(size: 11)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
            .padding(6)
            .background(
                isHighlighted ? Color.accentColor.opacity(0.14) : .clear,
                in: RoundedRectangle(cornerRadius: 10, style: .continuous)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.hoverWash(cornerRadius: 10, inset: 0, opacity: 0.06))
        .accessibilityLabel(slide.title)
        .accessibilityValue([slide.origin, status].compactMap { $0 }.joined(separator: ", "))
        .accessibilityHint(isOnCanvas ? "Shows it on the canvas" : "Puts it on the canvas")
        .accessibilityIdentifier("knowledgeMap.slides.\(slide.ref)")
        .task(id: "\(read)|\(slide.ref)") {
            if let made = await pictures.picture(of: slide) { picture = made }
        }
    }
}
