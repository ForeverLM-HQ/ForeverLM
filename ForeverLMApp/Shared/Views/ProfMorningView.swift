import SwiftUI

/// What Prof's page of today holds (`ProfMorning`), as the Mac and the iPhone have read it.
struct ProfMorningContent {
    /// A slide's small picture. `title` is nil where naming it would answer what it asks.
    struct Tile: Identifiable {
        let id: String
        let title: String?
        let picture: @MainActor () async -> CGImage?
    }

    struct Suggestion {
        let canvas: String
        let beside: Tile
        let new: Tile
        let shared: [String]
    }

    /// The new slides have been read, and those to explain.
    var hasNew = false
    var hasExplain = false
    /// Made last night, or still waiting from the days before.
    var isOvernight = false
    /// Every new slide; the page shows the first few.
    var new: [Tile] = []
    var explain: [Tile] = []
    var suggestion: Suggestion?
    /// Today's calendar, "Gym 21:00"; nil where it is not read.
    var today: [String]?
}

/// Prof's morning: New overnight, Explain back, and one slide for the bigger picture, on one page
/// (product owner, 2026-12-30). No number of cards is on it.
struct ProfMorningView: View {
    struct Actions {
        let start: () -> Void
        /// Opens the new slides, at the one named or the first.
        let flip: (String?) -> Void
        let explain: () -> Void
        var put: () -> Void = {}
        var notNow: () -> Void = {}
        let plan: () -> Void
        /// To the briefing, the overnight note and the conversation; nil where that is elsewhere.
        var chat: (() -> Void)?
    }

    let day: Date
    let content: ProfMorningContent
    let actions: Actions

    @State private var width: CGFloat = 0

    private var isWide: Bool { width >= 620 }
    private static let gap: CGFloat = 14

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                heading
                Divider()
                newSlides.padding(.vertical, 22)
                Divider()
                explainBack.padding(.vertical, 22)
                if let suggestion = content.suggestion {
                    Divider()
                    biggerPicture(suggestion).padding(.vertical, 22)
                }
                Divider()
                foot.padding(.vertical, 18)
            }
            .frame(maxWidth: 960)
            .onGeometryChange(for: CGFloat.self, of: { $0.size.width }) { width = $0 }
            .padding(.horizontal, 20)
            .padding(.top, 20)
            .frame(maxWidth: .infinity)
        }
        .accessibilityIdentifier("prof.morning")
    }

    // MARK: The parts

    private var heading: some View {
        row {
            Text(day, format: .dateTime.weekday(.wide).day().month(.wide))
                .font(.title.weight(.semibold))
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
        } buttons: {
            Button("Start My Morning", action: actions.start)
                .buttonStyle(ProfMorningButtonStyle(isMain: true))
                .disabled(content.new.isEmpty && content.explain.isEmpty)
                .accessibilityIdentifier("prof.morning.start")
        }
        .padding(.bottom, 20)
    }

    private var newSlides: some View {
        section(content.isOvernight ? "New overnight" : "New slides", newDetail) {
            if !content.new.isEmpty {
                Button("Flip Through") { actions.flip(nil) }
                    .buttonStyle(ProfMorningButtonStyle())
                    .accessibilityIdentifier("prof.morning.flip")
            }
        } body: {
            if content.new.isEmpty {
                if !content.hasNew { ProgressView().frame(maxWidth: .infinity, minHeight: 120) }
            } else {
                newGrid(Array(content.new.prefix(ProfMorning.shownNew)))
            }
        }
    }

    private var newDetail: String {
        guard content.hasNew || !content.new.isEmpty else { return "Looking for new slides" }
        switch content.new.count {
        case 0: return "Nothing you have not looked through"
        case 1: return "1 source, as one slide with deeper slides under it"
        default: return "\(content.new.count) sources, each as one slide with deeper slides under it"
        }
    }

    /// The first large with its title, up to four small beside it, or under it where it is narrow.
    private func newGrid(_ tiles: [ProfMorningContent.Tile]) -> some View {
        let layout = isWide ? AnyLayout(HStackLayout(alignment: .top, spacing: Self.gap)) : AnyLayout(VStackLayout(alignment: .leading, spacing: Self.gap))
        let small = Array(tiles.dropFirst())
        return layout {
            VStack(alignment: .leading, spacing: 9) {
                open(tiles[0])
                if let title = tiles[0].title {
                    Text(title)
                        .font(.headline)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityHidden(true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if !small.isEmpty {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: Self.gap), count: 2), spacing: Self.gap) {
                    ForEach(small) { open($0) }
                }
                .frame(maxWidth: .infinity)
            }
        }
    }

    private func open(_ tile: ProfMorningContent.Tile) -> some View {
        Button { actions.flip(tile.id) } label: { ProfMorningPicture(tile: tile) }
            .buttonStyle(.plain)
            .accessibilityLabel(tile.title ?? "New slide")
            .help(tile.title ?? "")
    }

    private var explainBack: some View {
        section("Explain back", explainDetail) {
            if !content.explain.isEmpty {
                Button("Explain", action: actions.explain)
                    .buttonStyle(ProfMorningButtonStyle())
                    .accessibilityIdentifier("prof.morning.explain")
            }
        } body: {
            if !content.explain.isEmpty {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: Self.gap), count: isWide ? 5 : 2), spacing: Self.gap) {
                    ForEach(content.explain) { ProfMorningPicture(tile: $0) }
                }
                .accessibilityHidden(true)
            }
        }
    }

    private var explainDetail: String {
        guard content.hasExplain else { return "Looking for slides to explain" }
        switch content.explain.count {
        case 0: return "Nothing left to explain today"
        case 1: return "1 slide in your own words"
        default: return "\(content.explain.count) slides in your own words: new ones, and ones you are about to forget"
        }
    }

    private func biggerPicture(_ suggestion: ProfMorningContent.Suggestion) -> some View {
        section("Bigger picture", "This new slide could go beside one on your canvas \u{201C}\(suggestion.canvas)\u{201D}. Both are about \(Array(suggestion.shared.prefix(3)).formatted(.list(type: .and))).") {
            pair {
                Button("Not Now", action: actions.notNow)
                    .buttonStyle(ProfMorningButtonStyle())
                    .accessibilityIdentifier("prof.morning.notNow")
                Button(suggestion.canvas.count > 16 ? "Put on Canvas" : "Put on \(suggestion.canvas)", action: actions.put)
                    .buttonStyle(ProfMorningButtonStyle())
                    .accessibilityIdentifier("prof.morning.put")
            }
        } body: {
            HStack(alignment: .top, spacing: 28) {
                side(suggestion.beside, "Already on it", isNew: false)
                side(suggestion.new, "New", isNew: true)
            }
            .padding(20)
            .background(ProfMorningCanvasGround().clipShape(RoundedRectangle(cornerRadius: 13)).accessibilityHidden(true))
            .overlay(RoundedRectangle(cornerRadius: 13).strokeBorder(Color.primary.opacity(0.1)))
        }
    }

    private func side(_ tile: ProfMorningContent.Tile, _ label: String, isNew: Bool) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            ProfMorningPicture(tile: tile, isDashed: isNew)
            Text(label).font(.subheadline).foregroundStyle(.secondary)
            if let title = tile.title {
                Text(title).font(.headline).fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private var foot: some View {
        row {
            Text(todayLine)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        } buttons: {
            pair {
                if let chat = actions.chat {
                    Button("Note and Chat", action: chat)
                        .buttonStyle(ProfMorningButtonStyle())
                        .accessibilityIdentifier("prof.morning.chat")
                }
                Button("Plan Today", action: actions.plan)
                    .buttonStyle(ProfMorningButtonStyle())
                    .accessibilityIdentifier("prof.morning.plan")
            }
        }
    }

    private var todayLine: String {
        guard let today = content.today else { return "Plan the day with Prof" }
        return today.isEmpty ? "Nothing on your calendar today" : "Today: " + today.joined(separator: ", ")
    }

    // MARK: Their frame

    /// Words with buttons at the end of their line, or under them where it is narrow.
    private func row(@ViewBuilder _ words: () -> some View, @ViewBuilder buttons: () -> some View) -> some View {
        let layout = isWide ? AnyLayout(HStackLayout(alignment: .center, spacing: 16)) : AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
        return layout {
            words().frame(maxWidth: .infinity, alignment: .leading)
            buttons()
        }
    }

    /// Two buttons beside each other, or one under the other in large type.
    private func pair(@ViewBuilder _ buttons: () -> some View) -> some View {
        let both = buttons()
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) { both }
            VStack(alignment: .leading, spacing: 12) { both }
        }
    }

    private func section(
        _ title: String, _ detail: String, @ViewBuilder buttons: () -> some View, @ViewBuilder body: () -> some View
    ) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            row({
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.title3.weight(.semibold)).accessibilityAddTraits(.isHeader)
                    Text(detail)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }, buttons: buttons)
            body()
        }
        .accessibilityElement(children: .contain)
    }
}

/// A canvas's dotted ground.
private struct ProfMorningCanvasGround: View {
    var body: some View {
        Canvas { context, size in
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(.primary.opacity(0.03)))
            var dots = Path()
            for x in stride(from: 11.0, to: size.width, by: 22) {
                for y in stride(from: 11.0, to: size.height, by: 22) { dots.addEllipse(in: CGRect(x: x, y: y, width: 2, height: 2)) }
            }
            context.fill(dots, with: .color(.primary.opacity(0.14)))
        }
    }
}

/// A slide, small, on white as slides are.
private struct ProfMorningPicture: View {
    let tile: ProfMorningContent.Tile
    var isDashed = false
    @State private var image: CGImage?
    @State private var isAsked = false

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: 10, style: .continuous) }

    var body: some View {
        Rectangle()
            .fill(Color.secondary.opacity(0.08))
            .aspectRatio(16.0 / 9.0, contentMode: .fit)
            .overlay {
                if let image {
                    Image(decorative: image, scale: 2).resizable().scaledToFit().background(.white)
                } else if isAsked {
                    // No picture of it could be made: its name stands for it.
                    Group {
                        if let title = tile.title { Text(title).font(.footnote) } else { Image(systemName: "rectangle.on.rectangle") }
                    }
                    .foregroundStyle(.secondary)
                    .padding(8)
                }
            }
            .clipShape(shape)
            .overlay {
                shape.strokeBorder(isDashed ? Color.accentColor : Color.primary.opacity(0.14),
                                   style: StrokeStyle(lineWidth: isDashed ? 2 : 1, dash: isDashed ? [6, 5] : []))
            }
            .contentShape(shape)
            .task(id: tile.id) {
                let made = await tile.picture()
                guard !Task.isCancelled else { return }
                if let made { image = made }
                isAsked = true
            }
    }
}

private struct ProfMorningButtonStyle: ButtonStyle {
    var isMain = false
    @Environment(\.isEnabled) private var isEnabled

    #if os(iOS)
    private static let height: CGFloat = 44
    #else
    private static let height: CGFloat = 32
    #endif

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body.weight(.medium))
            .lineLimit(1)
            .fixedSize()
            .foregroundStyle(isMain ? AnyShapeStyle(.background) : AnyShapeStyle(.primary))
            .padding(.horizontal, 16)
            .frame(minHeight: Self.height)
            .background(Capsule().fill(Color.primary.opacity(isMain ? (configuration.isPressed ? 0.7 : 0.9) : (configuration.isPressed ? 0.1 : 0))))
            .overlay(Capsule().strokeBorder(Color.primary.opacity(isMain ? 0 : 0.2)))
            .contentShape(Capsule())
            .opacity(isEnabled ? 1 : 0.4)
    }
}

extension StoryMoves {
    /// The new slides of a deck looked through on this device, also while they were cards.
    func seen(inDeck deckID: String) -> Set<String> {
        moves.reduce(into: ConceptStoryPlace.held(for: deckID).seen) { seen, move in
            guard move.value.deck == deckID else { return }
            for card in ConceptStoryPlace.held(for: move.key).seen {
                if let slide = move.value.slides[card] { seen.insert(slide.lowercased()) }
            }
        }
    }
}

/// The pages the morning's pictures are photographed on, let go once a story's are made.
@MainActor
final class ProfMorningPictures {
    private var stories: [String: (revision: String, pictures: ConceptStoryPictures)] = [:]

    func picture(_ card: String, of site: ConceptStorySite) async -> CGImage? {
        if let held = stories[site.cardID], held.revision == site.revision { return await held.pictures.picture(card) }
        stories[site.cardID]?.pictures.close()
        let pictures = ConceptStoryPictures(site: site, ground: ConceptStoryGround(site.map.story.ground).css(level: 4), large: true)
        stories[site.cardID] = (site.revision, pictures)
        return await pictures.picture(card)
    }

    func close() {
        stories.values.forEach { $0.pictures.close() }
        stories = [:]
    }
}

/// Start My Morning, and its parts alone: the new slides one after another with their deeper ones,
/// then the slides to explain, in one place from the first to the last. `stage` draws one slide.
struct ProfMorningSitting<Stage: View, Explain: View>: View {
    let slides: [ProfMorning.Shown]
    /// The new slide to open at; the first when nil.
    var asked: String?
    /// Whether slides to explain follow.
    let explains: Bool
    let end: () -> Void
    @ViewBuilder let stage: (ProfMorning.Shown, _ step: @escaping (ProfMorning.Step) -> Void) -> Stage
    @ViewBuilder let explain: () -> Explain

    @State private var index: Int?

    private var at: Int { index ?? asked.flatMap { asked in slides.firstIndex { $0.slideID == asked } } ?? 0 }

    var body: some View {
        if at < slides.count {
            VStack(spacing: 0) {
                HStack(spacing: 12) {
                    Button("Close", action: end)
                        #if os(macOS)
                        .keyboardShortcut(.cancelAction)
                        #endif
                        .accessibilityIdentifier("prof.morning.close")
                    Spacer(minLength: 0)
                    if explains {
                        Button("Go On to Explain") { index = slides.count }
                            .accessibilityIdentifier("prof.morning.onward")
                    }
                }
                .buttonStyle(ProfMorningButtonStyle())
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                stage(slides[at]) { go($0) }
                    .id(slides[at].id)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                HStack(spacing: 12) {
                    button("Previous Slide", "chevron.left", .previous, key: .leftArrow)
                    Spacer(minLength: 0)
                    // Only where there is a deeper slide, or one to go back up to.
                    button("Back Up", "chevron.up", .out, key: .upArrow)
                    button("Go Deeper", "chevron.down", .deeper, key: .downArrow)
                    Spacer(minLength: 0)
                    button("Next Slide", "chevron.right", .next, key: .rightArrow)
                }
                .buttonStyle(ProfMorningButtonStyle())
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
            }
            .background(Color.black.ignoresSafeArea())
            .environment(\.colorScheme, .dark)
            .onChange(of: at, initial: true) { _, at in
                guard slides.indices.contains(at) else { return }
                var place = ConceptStoryPlace.held(for: slides[at].deckID)
                guard place.seen.insert(slides[at].slideID).inserted else { return }
                place.keep(for: slides[at].deckID)
            }
        } else {
            explain()
        }
    }

    private func go(_ step: ProfMorning.Step) {
        guard let next = ProfMorning.step(step, from: at, in: slides) else { return }
        index = next
    }

    private func button(_ title: String, _ symbol: String, _ step: ProfMorning.Step, key: KeyEquivalent) -> some View {
        Button { go(step) } label: { Image(systemName: symbol) }
            .keyboardShortcut(key, modifiers: [])
            .disabled(ProfMorning.step(step, from: at, in: slides) == nil)
            .accessibilityLabel(title)
            .help(title)
    }
}
