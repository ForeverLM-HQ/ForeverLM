import SwiftUI

/// A story made of cards, inside one concept card (`ConceptStory`): the rows of cards on top, the
/// open card's picture with its words a few at a time, and the whole story as a map. The top row
/// comes first, then the row at each step down to the open card, then the rows under it; down is
/// always deeper, and rows that open under one card stand side by side, each in a box of its own
/// (product owner, 2026-12-26).
struct ConceptStoryView: View {
    let site: ConceptStorySite
    /// The card a link asked for, by its id or its code, and which asking it was.
    var asked: String?
    var askedToken: UUID?
    /// Room kept free at the foot, for controls the screen floats there.
    var footRoom: CGFloat = 0
    /// Tells which card is open, for an assistant asked about "this card".
    var onOpenCard: ((ConceptStory.Card) -> Void)?
    /// Lets the cards be explained back (`SlideReviewView`); nil where they are only shown.
    var reviewHost: SlideReviewHost?
    /// Asks for the review of what is due, each time it changes: Memory's Review opened the story.
    var dueToken: UUID?
    /// Opens a source, or any other address a card links.
    let openLink: (URL) -> Void

    @State private var open: String
    @State private var part = 0
    @State private var seen: Set<String>
    @State private var showsMap = false
    @State private var explaining: Explaining?
    /// What the review asks today, and how much detail it goes into.
    @State private var due: [SlideReview.Item] = []
    @State private var depth: Int
    @State private var pictures: ConceptStoryPictures
    /// Which way the card is changing: its words come in from that side.
    @State private var direction = 1
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private typealias Metrics = ConceptStoryMetrics

    /// A review under way, from its first question to Close.
    private struct Explaining: Identifiable {
        let id = UUID()
        let items: [SlideReview.Item]
    }

    init(site: ConceptStorySite, asked: String? = nil, askedToken: UUID? = nil, footRoom: CGFloat = 0,
         startsAtMap: Bool = false, startsExplaining: Bool = false, onOpenCard: ((ConceptStory.Card) -> Void)? = nil,
         reviewHost: SlideReviewHost? = nil, dueToken: UUID? = nil, openLink: @escaping (URL) -> Void) {
        self.site = site
        self.asked = asked
        self.askedToken = askedToken
        self.footRoom = footRoom
        self.onOpenCard = onOpenCard
        self.reviewHost = reviewHost
        self.dueToken = dueToken
        self.openLink = openLink
        let place = ConceptStoryPlace.held(for: site.cardID)
        let start = asked.flatMap { site.map.card(named: $0) } ?? place.card.flatMap { site.map[$0] == nil ? nil : $0 } ?? site.map.order[0]
        _open = State(initialValue: start)
        _showsMap = State(initialValue: startsAtMap)
        _explaining = State(initialValue: startsExplaining && reviewHost != nil ? Explaining(items: [SlideReview.Item(card: start)]) : nil)
        _depth = State(initialValue: place.depth ?? 0)
        _seen = State(initialValue: place.seen.union([start]))
        _pictures = State(initialValue: site.pictures())
    }

    private var map: ConceptStoryMap { site.map }
    private var ground: ConceptStoryGround { ConceptStoryGround(map.story.ground) }

    var body: some View {
        if let place = map[open] {
            GeometryReader { proxy in
                ZStack {
                    ground.color(level: place.level)
                        .ignoresSafeArea()
                        .animation(reduceMotion ? nil : .easeOut(duration: 0.35), value: place.level)
                    story(place, in: proxy.size)
                        .accessibilityHidden(showsMap || explaining != nil)
                    if showsMap {
                        ConceptStoryMapView(map: map, open: open, seen: seen, ground: ground, pictures: pictures,
                                            close: { showsMap = false }) { id in
                            showsMap = false
                            go(to: id)
                        }
                        .transition(.opacity)
                    }
                    #if os(macOS)
                    if let explaining, let reviewHost {
                        review(explaining, reviewHost).id(explaining.id).transition(.opacity)
                    }
                    #endif
                }
                .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: showsMap)
                .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: explaining?.id)
            }
            .environment(\.colorScheme, .dark)
            .foregroundStyle(.white)
            #if os(macOS)
            .background {
                ConceptStepKeys(isEnabled: !showsMap && explaining == nil) { key, _ in arrow(key) }
            }
            #else
            // Over the whole screen, whose own box to type in would stand beside the answer's.
            .fullScreenCover(item: $explaining) { explaining in
                if let reviewHost { review(explaining, reviewHost) }
            }
            #endif
            .onChange(of: askedToken) { _, _ in
                if let id = asked.flatMap({ map.card(named: $0) }) { go(to: id) }
            }
            .onChange(of: open, initial: true) { _, id in
                seen.insert(id)
                ConceptStoryPlace(card: id, seen: seen, depth: depth).keep(for: site.cardID)
                if let card = map[id]?.card { onOpenCard?(card) }
            }
            .onDisappear { pictures.close() }
            .task(id: dueToken) {
                await readDue()
                if dueToken != nil, explaining == nil, !due.isEmpty, !Task.isCancelled { explaining = Explaining(items: due) }
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("concept.story")
        }
    }

    private func review(_ review: Explaining, _ host: SlideReviewHost) -> some View {
        var graded = host
        graded.grade = { item, grade in
            try await host.grade(item, grade)
            due.removeAll { $0 == item }
        }
        return SlideReviewView(
            map: map, pictures: .story(site, pictures), items: review.items, depth: depth, host: graded,
            onDepth: { chosen in
                depth = chosen
                ConceptStoryPlace.keepDepth(chosen, for: site.cardID)
            }
        ) { id in
            explaining = nil
            go(to: id)
        }
    }

    private func readDue() async {
        guard let state = await reviewHost?.schedule() else { return }
        due = SlideReview.due(in: map, state: state, at: Date())
    }

    /// What can be explained from here, and in how much detail.
    private var explainMenu: some View {
        let line = SlideReview.line(at: open, in: map)
        let levels = max(SlideReview.levels(under: SlideReview.Item(card: open), in: map), line.map { SlideReview.levels(under: $0, in: map) } ?? 0)
        return Menu {
            Button("This Card") { explaining = Explaining(items: [SlideReview.Item(card: open)]) }
                .accessibilityIdentifier("concept.story.explain.card")
            if let line {
                Button("How the Cards Fit Together") { explaining = Explaining(items: [line]) }
                    .accessibilityIdentifier("concept.story.explain.line")
            }
            if !due.isEmpty {
                Button("Due Today (\(due.count))") { explaining = Explaining(items: due) }
                    .accessibilityIdentifier("concept.story.explain.due")
            }
            if levels > 0 {
                Divider()
                SlideReviewDetailPicker(levels: levels, depth: Binding(get: { depth }, set: { chosen in
                    depth = chosen
                    ConceptStoryPlace.keepDepth(chosen, for: site.cardID)
                }))
            }
        } label: {
            Label(SlideReview.title, systemImage: "person.bubble")
                .font(Metrics.buttonFont)
                .padding(.horizontal, 12)
                .frame(minHeight: Metrics.control)
                .background(Capsule().fill(.white.opacity(0.16)))
                .contentShape(Capsule())
        }
        .menuStyle(.button)
        .menuIndicator(.hidden)
        .conceptStoryButtonStyle()
        .fixedSize()
        .help("Explain a card, or how the cards fit together, and be asked about the gaps")
        .accessibilityIdentifier("concept.story.explain")
    }

    // MARK: Going through it

    private func go(to id: String, atEnd: Bool = false) {
        guard id != open, let to = map[id], let from = map[open] else { return }
        direction = to.row == from.row ? (to.index > from.index ? 1 : -1) : (to.level < from.level ? -1 : 1)
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.22)) {
            part = atEnd ? to.card.words.count - 1 : 0
            open = id
        }
    }

    private func take(_ move: ConceptStoryMap.Move?) {
        guard let move else { return }
        switch move.step {
        case .words(let next):
            direction = next > part ? 1 : -1
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) { part = next }
        case .card(let id, let atEnd):
            go(to: id, atEnd: atEnd)
        }
    }

    private var next: ConceptStoryMap.Move? { map.next(from: open, words: part) }
    private var back: ConceptStoryMap.Move? { map.back(from: open, words: part) }

    /// A swipe or an arrow key: 1 for on, -1 for back. On the last card it does not start again.
    private func turn(_ step: Int) {
        if step < 0 { take(back) } else if !isAtEnd { take(next) }
    }

    #if os(macOS)
    /// ← and → are Back and Next; ↑ is the card this one opens under, ↓ the first card under it.
    private func arrow(_ key: ConceptArrow) -> Bool {
        switch key {
        case .left: turn(-1)
        case .right: turn(1)
        case .up:
            guard let above = map[open]?.parent else { return false }
            go(to: above)
        case .down:
            guard let under = map.rows(under: open).first?.cards.first else { return false }
            go(to: under.id)
        }
        return true
    }
    #endif

    private var isAtEnd: Bool { open == map.last && part + 1 == map[open]?.card.words.count }

    // MARK: The screen

    private func story(_ place: ConceptStoryMap.Place, in size: CGSize) -> some View {
        let isWide = size.width >= Metrics.wide && size.width > size.height * 0.9
        return VStack(spacing: 0) {
            header(place)
            ConceptStoryRows(map: map, open: open, seen: seen, isWide: isWide,
                             maxHeight: size.height * ConceptWebRowMetrics.share, pictures: pictures) { go(to: $0) }
            Group {
                if isWide {
                    HStack(alignment: .center, spacing: 32) {
                        picture(place).frame(maxHeight: 640)
                        text(place, isWide: true).frame(width: min(420, size.width * 0.4))
                    }
                } else {
                    VStack(spacing: 10) {
                        picture(place).frame(height: max(130, size.height * 0.29))
                        text(place, isWide: false)
                    }
                }
            }
            .padding(.horizontal, Metrics.margin)
            .padding(.top, 8)
            .frame(maxWidth: 1180, maxHeight: .infinity)
            foot
        }
        // In a wide pane what floats over the foot stands between Back and Next.
        .padding(.bottom, size.width >= 900 ? 0 : footRoom)
    }

    private func picture(_ place: ConceptStoryMap.Place) -> some View {
        ConceptStoryStageView(site: site, card: place.card, part: part) { turn($0) }
            .frame(maxWidth: .infinity)
            .accessibilityElement(children: .contain)
            .accessibilityLabel(place.card.title)
    }

    /// Where the open card is: its chapter and code, over the section it stands in.
    private func header(_ place: ConceptStoryMap.Place) -> some View {
        HStack(alignment: .center, spacing: 8) {
            VStack(alignment: .leading, spacing: 1) {
                Text(place.level == 0 ? map.story.title : whereabouts(place))
                    .font(Metrics.headerFont)
                    .lineLimit(1)
                if place.level > 0, let heading = map.heading(of: open) {
                    Text(heading)
                        .font(Metrics.smallFont)
                        .opacity(0.8)
                        .lineLimit(1)
                }
            }
            .textSelection(.disabled)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            if reviewHost != nil {
                explainMenu
            }
            Button { showsMap = true } label: {
                Label("Map", systemImage: "square.grid.3x2")
                    .font(Metrics.buttonFont)
                    .padding(.horizontal, 12)
                    .frame(minHeight: Metrics.control)
                    .background(Capsule().fill(.white.opacity(0.16)))
                    .contentShape(Capsule())
            }
            .conceptStoryButtonStyle()
            .help("All cards of this story")
            .accessibilityIdentifier("concept.story.map")
        }
        .padding(.horizontal, Metrics.margin)
        .padding(.vertical, 6)
    }

    private func whereabouts(_ place: ConceptStoryMap.Place) -> String {
        let top = map[place.top]?.card
        return [top?.label ?? top?.title, place.code, place.card.added == true ? "added, not from the source" : nil]
            .compactMap { $0 }.joined(separator: " · ")
    }

    private func text(_ place: ConceptStoryMap.Place, isWide: Bool) -> some View {
        let words = place.card.words
        let links = map.links(of: place.card)
        return ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: 12) {
                if place.level == 0 {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(place.card.title).font(Metrics.titleFont)
                        if let detail = place.card.detail { Text(detail).font(Metrics.headerFont).opacity(0.8) }
                    }
                    .accessibilityAddTraits(.isHeader)
                }
                Text(words.indices.contains(part) ? words[part] : "")
                    .font(isWide ? Metrics.wideWordsFont : Metrics.wordsFont)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .id("\(open)|\(part)")
                    .transition(reduceMotion ? .opacity : .asymmetric(
                        insertion: .offset(x: CGFloat(direction) * 18).combined(with: .opacity), removal: .identity))
                    .accessibilityIdentifier("concept.story.words")
                if words.count > 1 { dots(words.count) }
                if !links.isEmpty {
                    VStack(alignment: .leading, spacing: 2) {
                        ForEach(links) { link in
                            Button { openLink(link.url) } label: {
                                Text(link.title)
                                    .underline()
                                    .multilineTextAlignment(.leading)
                                    .font(Metrics.linkFont)
                                    .frame(minHeight: Metrics.linkHeight)
                                    .contentShape(Rectangle())
                            }
                            .conceptStoryButtonStyle()
                        }
                    }
                }
                if open == map.last, let note = map.story.note {
                    Text(note).font(Metrics.linkFont).opacity(0.8)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 4)
        }
        .scrollBounceBehavior(.basedOnSize)
        .id(open)
        // Swiping the words turns the card, as swiping the picture does.
        .simultaneousGesture(DragGesture(minimumDistance: 30).onEnded { drag in
            guard abs(drag.translation.width) > 50, abs(drag.translation.width) > 2 * abs(drag.translation.height) else { return }
            turn(drag.translation.width < 0 ? 1 : -1)
        })
    }

    private func dots(_ count: Int) -> some View {
        HStack(spacing: 7) {
            ForEach(0..<count, id: \.self) { index in
                Circle().fill(.white.opacity(index == part ? 1 : 0.35)).frame(width: 7, height: 7)
            }
        }
        .accessibilityElement()
        .accessibilityLabel("Text \(part + 1) of \(count)")
    }

    private var foot: some View {
        let next = next, back = back
        return HStack(spacing: 12) {
            Button { take(back) } label: { footLabel(back?.title ?? "Back", isMain: false) }
                .conceptStoryButtonStyle()
                .disabled(back == nil)
                .opacity(back == nil ? 0.4 : 1)
                .accessibilityIdentifier("concept.story.back")
            Spacer(minLength: 0)
            Button { take(next) } label: { footLabel(next?.title ?? "Next", isMain: true) }
                .conceptStoryButtonStyle()
                .disabled(next == nil)
                .opacity(next == nil ? 0.4 : 1)
                .accessibilityIdentifier("concept.story.next")
        }
        .padding(.horizontal, Metrics.margin)
        .padding(.vertical, 8)
        .frame(maxWidth: 1180)
    }

    private func footLabel(_ title: String, isMain: Bool) -> some View {
        Text(title)
            .font(Metrics.footFont)
            .lineLimit(1)
            .foregroundStyle(isMain ? ground.color(level: 1) : .white)
            .padding(.horizontal, 20)
            .frame(minWidth: 96, minHeight: Metrics.footControl)
            .background(Capsule().fill(.white.opacity(isMain ? 1 : 0.16)))
            .contentShape(Capsule())
    }
}

// MARK: - The rows

/// The rows of cards over the picture. Everything under the open card, or under a card on the way
/// down to it, sits in a tinted box that points up at that card.
struct ConceptStoryRows: View {
    let map: ConceptStoryMap
    let open: String
    let seen: Set<String>
    let isWide: Bool
    let maxHeight: CGFloat
    let pictures: ConceptStoryPictures
    let go: (String) -> Void

    @State private var height: CGFloat = 0
    /// How tall the rows of each level are.
    @State private var heights: [String: CGFloat] = [:]
    /// Where the chosen card of each level stands, for the box under it to point at.
    @State private var tips: [String: CGFloat] = [:]
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private typealias Metrics = ConceptStoryMetrics
    private nonisolated static let space = "concept.story.rows"

    var body: some View {
        let levels = map.levels(of: open)
        ScrollViewReader { proxy in
            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: Self.gap) {
                    ForEach(Array(levels.enumerated()), id: \.element.id) { depth, level in
                        ConceptStoryLevel(level: level, isTop: depth == 0, isPictured: isWide || levels.count < 3 || depth > 0,
                                          open: open, pictures: pictures, go: go) { tips[level.id] = $0 }
                            .background {
                                if depth > 0 {
                                    ConceptStoryBox(tip: tips[levels[depth - 1].id].map { $0 - Metrics.boxMargin })
                                        .fill(.white.opacity(0.1))
                                }
                            }
                            .padding(.horizontal, depth == 0 ? 0 : Metrics.boxMargin)
                            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { heights[level.id] = $0 }
                            .id(level.id)
                            .transition(.opacity)
                    }
                }
                .padding(.bottom, 6)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
            }
            .coordinateSpace(name: Self.space)
            .scrollBounceBehavior(.basedOnSize)
            .frame(height: room(for: levels))
            // The open card's row and the first row under it in view.
            .onChange(of: open, initial: true) { _, _ in show(levels, proxy) }
            .onChange(of: height) { _, _ in show(levels, proxy) }
            .onChange(of: room(for: levels)) { _, _ in show(levels, proxy) }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Cards of this story")
        .accessibilityIdentifier("concept.story.rows")
    }

    private static let gap: CGFloat = 9

    private func room(for levels: [ConceptStoryMap.Level]) -> CGFloat {
        Self.room(content: height, rows: levels.map { heights[$0.id] ?? 0 }, gap: Self.gap, share: maxHeight)
    }

    /// Rows a little taller than their share stay whole rather than cut by a few points. Of rows
    /// that need far more, the last ones show, as many as fit whole; the others are a scroll away.
    nonisolated static func room(content: CGFloat, rows: [CGFloat], gap: CGFloat, share: CGFloat) -> CGFloat {
        let most = share * 1.12
        guard content > most else { return content }
        guard let last = rows.last, last > 0, last <= most else { return share }
        return rows.dropLast().reversed().reduce((room: last, isFull: false)) { shown, row in
            let next = shown.room + gap + row
            return shown.isFull || next > most ? (room: shown.room, isFull: true) : (room: next, isFull: false)
        }.room
    }

    private func show(_ levels: [ConceptStoryMap.Level], _ proxy: ScrollViewProxy) {
        guard height > room(for: levels), let last = levels.last else { return }
        proxy.scrollTo(last.id, anchor: .bottom)
    }

    nonisolated static func midX(_ proxy: GeometryProxy) -> CGFloat { proxy.frame(in: .named(space)).midX }
}

/// A box with a small point on its upper edge, under the card it belongs to.
private struct ConceptStoryBox: Shape {
    /// Where the point stands, from the box's left; nil, or outside the box, for none.
    let tip: CGFloat?

    func path(in rect: CGRect) -> Path {
        var path = Path(roundedRect: rect, cornerRadius: 12, style: .continuous)
        if let tip, tip > 18, tip < rect.width - 18 {
            path.move(to: CGPoint(x: rect.minX + tip - 8, y: rect.minY))
            path.addLine(to: CGPoint(x: rect.minX + tip, y: rect.minY - 7))
            path.addLine(to: CGPoint(x: rect.minX + tip + 8, y: rect.minY))
            path.closeSubpath()
        }
        return path
    }
}

/// The rows at one depth: one row, or several side by side.
private struct ConceptStoryLevel: View {
    let level: ConceptStoryMap.Level
    let isTop: Bool
    /// False for the top row on a phone once deeper cards take the room: its names are enough.
    let isPictured: Bool
    let open: String
    let pictures: ConceptStoryPictures
    let go: (String) -> Void
    let onTip: (CGFloat) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private typealias Metrics = ConceptStoryMetrics

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if level.rows.count == 1, let row = level.rows.first, let name = shownName(row) {
                rowName(name, first: row.cards[0].id).padding(.horizontal, 10)
            }
            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(alignment: .bottom, spacing: level.rows.count > 1 ? 8 : 0) {
                        if level.rows.count == 1, let row = level.rows.first {
                            cards(row)
                        } else {
                            ForEach(level.rows, id: \.id) { row in apart(row) }
                        }
                    }
                    .padding(.horizontal, isTop ? Metrics.margin - 4 : 8)
                    .padding(.vertical, isTop ? 2 : 7)
                }
                .onChange(of: level.chosen, initial: true) { old, chosen in
                    guard let chosen else { return }
                    withAnimation(old == chosen || reduceMotion ? nil : .easeOut(duration: 0.25)) {
                        proxy.scrollTo(chosen, anchor: .center)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// A row whose cards stand under headings needs no name of its own: the headings say it.
    private func shownName(_ row: ConceptStory.Row) -> String? {
        row.cards.contains { $0.heading != nil } ? nil : row.name
    }

    /// One of several rows: a box of its own, stronger where the open card is in it.
    private func apart(_ row: ConceptStory.Row) -> some View {
        let isHere = row.cards.contains { $0.id == level.chosen }
        return VStack(alignment: .leading, spacing: 2) {
            if let name = shownName(row) { rowName(name, first: row.cards[0].id) }
            cards(row)
        }
        .padding(7)
        .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(.white.opacity(isHere ? 0.2 : 0.09)))
        .contentShape(Rectangle())
        // A near miss in the row where you already are does not send you back to its start.
        .onTapGesture { if !isHere { go(row.cards[0].id) } }
        .opacity(level.chosen != nil && !isHere ? 0.65 : 1)
    }

    private func rowName(_ name: String, first: String) -> some View {
        Button { go(first) } label: {
            Text(name)
                .font(Metrics.nameFont)
                .lineLimit(1)
                .opacity(0.9)
                .frame(minHeight: Metrics.nameHeight)
                .contentShape(Rectangle())
        }
        .conceptStoryButtonStyle()
        .accessibilityHint("Opens the first card of this row")
    }

    @ViewBuilder
    private func cards(_ row: ConceptStory.Row) -> some View {
        let groups = ConceptStoryMap.groups(row.cards)
        if groups.contains(where: { $0.heading != nil }) {
            HStack(alignment: .bottom, spacing: 12) {
                ForEach(groups) { group in section(group) }
            }
        } else {
            strip(row.cards)
        }
    }

    /// Cards under one heading, wide enough for the heading to be read.
    private func section(_ group: ConceptStoryMap.Group) -> some View {
        let isHere = group.cards.contains { $0.id == level.chosen }
        let heading = group.heading ?? ""
        let needed = CGFloat(group.cards.count) * (Metrics.picture.width + 8)
        return VStack(alignment: .leading, spacing: 2) {
            if !heading.isEmpty {
                Button { go(group.cards[0].id) } label: {
                    Text(heading)
                        .font(Metrics.headingFont)
                        .multilineTextAlignment(.leading)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                        .opacity(isHere ? 1 : 0.85)
                        .frame(maxWidth: .infinity, alignment: .bottomLeading)
                        .contentShape(Rectangle())
                }
                .conceptStoryButtonStyle()
                .help(heading)
                .accessibilityHint("Opens the first card of this section")
            }
            strip(group.cards)
        }
        .frame(width: max(needed, min(Metrics.widestHeading, max(110, CGFloat(heading.count) * 4.6 + 16))), alignment: .leading)
        .contentShape(Rectangle())
        .onTapGesture { if !isHere { go(group.cards[0].id) } }
    }

    private func strip(_ cards: [ConceptStory.Card]) -> some View {
        HStack(alignment: .top, spacing: 0) {
            ForEach(cards, id: \.id) { card in
                button(card).id(card.id)
            }
        }
    }

    private func button(_ card: ConceptStory.Card) -> some View {
        let isOpen = card.id == open
        let isChosen = card.id == level.chosen
        let isOnTheWay = isChosen && !isOpen
        let shape = RoundedRectangle(cornerRadius: 9, style: .continuous)
        return Button { go(card.id) } label: {
            VStack(spacing: 3) {
                if isPictured {
                    ConceptStoryPicture(id: card.id, pictures: pictures)
                        .frame(width: isTop ? Metrics.topPicture.width : Metrics.picture.width,
                               height: isTop ? Metrics.topPicture.height : Metrics.picture.height)
                        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                }
                if isTop {
                    Text(card.label ?? card.title)
                        .font(Metrics.chapterFont)
                        .multilineTextAlignment(.center)
                        .lineLimit(3)
                        .frame(width: Metrics.topPicture.width, alignment: .top)
                        .foregroundStyle(isOpen ? Color.black : Color.white)
                }
            }
            .padding(4)
            .frame(minHeight: Metrics.target)
            .background(shape.fill(.white.opacity(isOpen ? 1 : isOnTheWay ? 0.3 : 0)))
            .overlay(alignment: .bottom) {
                // More opens under this card.
                if card.rows?.isEmpty == false, !isChosen, !isTop {
                    Capsule().fill(.white.opacity(0.65)).frame(width: 16, height: 3).offset(y: 1)
                }
            }
            .contentShape(shape)
        }
        .conceptStoryButtonStyle()
        .onGeometryChange(for: CGFloat?.self) { proxy in
            isChosen ? ConceptStoryRows.midX(proxy) : nil
        } action: { x in
            if let x { onTip(x) }
        }
        .help(card.title)
        .accessibilityLabel(card.title)
        .accessibilityValue(card.rows?.isEmpty == false ? "More cards under it" : "")
        .accessibilityAddTraits(isOpen ? .isSelected : [])
        .accessibilityIdentifier("concept.story.card.\(card.id)")
    }
}

/// A card's small picture, on the story's darkest ground until it is made.
private struct ConceptStoryPicture: View {
    let id: String
    let pictures: ConceptStoryPictures
    @State private var made: CGImage?

    var body: some View {
        Color.black.opacity(0.35)
            .overlay {
                if let image = pictures.held(id) ?? made {
                    Image(decorative: image, scale: 2).resizable().scaledToFill()
                }
            }
            .clipped()
            .task(id: id) {
                if pictures.held(id) == nil { made = await pictures.picture(id) }
            }
            .accessibilityHidden(true)
    }
}

// MARK: - The map

/// The whole story: a column for each card on top, with the cards of its rows under their headings.
/// Cards are small pictures without numbers; a column scrolls by itself.
private struct ConceptStoryMapView: View {
    let map: ConceptStoryMap
    let open: String
    let seen: Set<String>
    let ground: ConceptStoryGround
    let pictures: ConceptStoryPictures
    let close: () -> Void
    let go: (String) -> Void

    private typealias Metrics = ConceptStoryMetrics

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(map.story.title).font(Metrics.titleFont).lineLimit(1)
                Spacer(minLength: 8)
                Button(action: close) {
                    Text("Close")
                        .font(Metrics.buttonFont)
                        .padding(.horizontal, 14)
                        .frame(minHeight: Metrics.control)
                        .background(Capsule().fill(.white.opacity(0.16)))
                        .contentShape(Capsule())
                }
                .conceptStoryButtonStyle()
                .keyboardShortcut(.cancelAction)
                .accessibilityIdentifier("concept.story.map.close")
            }
            .padding(.horizontal, Metrics.margin)
            .padding(.vertical, 8)
            ScrollViewReader { proxy in
                ScrollView(.horizontal) {
                    LazyHStack(alignment: .top, spacing: 22) {
                        ForEach(map.story.cards, id: \.id) { top in
                            ConceptStoryColumn(top: top, lines: Self.lines(under: top), open: open, seen: seen, pictures: pictures, go: go)
                                .frame(width: Metrics.column)
                                .id(top.id)
                        }
                    }
                    .padding(.horizontal, Metrics.margin)
                }
                .onAppear { if let top = map[open]?.top { proxy.scrollTo(top, anchor: .center) } }
            }
        }
        .background { ground.color(level: 1).ignoresSafeArea() }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("All cards")
        .accessibilityAddTraits(.isModal)
        .accessibilityIdentifier("concept.story.map.view")
    }

    enum Line: Identifiable {
        case heading(String, first: String)
        case card(ConceptStory.Card)
        case row(String, first: String, depth: Int)
        case pictures([ConceptStory.Card], depth: Int)

        var id: String {
            switch self {
            case .heading(_, let first): "h." + first
            case .card(let card): "c." + card.id
            case .row(_, let first, _): "r." + first
            case .pictures(let cards, _): "p." + (cards.first?.id ?? "")
            }
        }

        func holds(_ id: String) -> Bool {
            switch self {
            case .card(let card): card.id == id
            case .pictures(let cards, _): cards.contains { $0.id == id }
            case .heading, .row: false
            }
        }
    }

    /// A column line by line: the first row's cards with their titles, everything deeper as pictures.
    static func lines(under top: ConceptStory.Card) -> [Line] {
        var lines: [Line] = []
        func deeper(_ card: ConceptStory.Card, depth: Int) {
            for row in card.rows ?? [] where !row.cards.isEmpty {
                // A row of figures stands right under the card it belongs to, without a name.
                if let name = row.name, !row.cards.allSatisfy({ $0.image != nil }) {
                    lines.append(.row(name, first: row.cards[0].id, depth: depth))
                }
                let perLine = max(1, Int((Metrics.column - CGFloat(depth) * 14) / (Metrics.picture.width + 6)))
                for start in stride(from: 0, to: row.cards.count, by: perLine) {
                    lines.append(.pictures(Array(row.cards[start..<min(start + perLine, row.cards.count)]), depth: depth))
                }
                for card in row.cards { deeper(card, depth: depth + 1) }
            }
        }
        for (number, row) in (top.rows ?? []).enumerated() where !row.cards.isEmpty {
            if number > 0 {
                deeper(ConceptStory.Card(id: "", title: "", words: [], rows: [row]), depth: 0)
                continue
            }
            var heading: String?
            for card in row.cards {
                if let next = card.heading, next != heading { lines.append(.heading(next, first: card.id)) }
                heading = card.heading
                lines.append(.card(card))
                deeper(card, depth: 1)
            }
        }
        return lines
    }
}

private struct ConceptStoryColumn: View {
    let top: ConceptStory.Card
    let lines: [ConceptStoryMapView.Line]
    let open: String
    let seen: Set<String>
    let pictures: ConceptStoryPictures
    let go: (String) -> Void

    private typealias Metrics = ConceptStoryMetrics

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.vertical, showsIndicators: false) {
                LazyVStack(alignment: .leading, spacing: 4) {
                    Button { go(top.id) } label: {
                        VStack(alignment: .leading, spacing: 5) {
                            picture(top.id, width: 150, height: 100)
                            Text(top.label ?? top.title).font(Metrics.footFont).multilineTextAlignment(.leading)
                        }
                        .padding(4)
                        .background(mark(top.id))
                    }
                    .conceptStoryButtonStyle()
                    .accessibilityLabel(top.title)
                    ForEach(lines) { line($0) }
                }
                .padding(.bottom, 24)
            }
            .onAppear { if let line = lines.first(where: { $0.holds(open) }) { proxy.scrollTo(line.id, anchor: .center) } }
        }
    }

    @ViewBuilder
    private func line(_ line: ConceptStoryMapView.Line) -> some View {
        switch line {
        case .heading(let heading, let first):
            Button { go(first) } label: {
                Text(heading)
                    .font(Metrics.headerFont)
                    .multilineTextAlignment(.leading)
                    .opacity(0.85)
                    .padding(.top, 12)
                    .contentShape(Rectangle())
            }
            .conceptStoryButtonStyle()
        case .card(let card):
            Button { go(card.id) } label: {
                HStack(spacing: 9) {
                    picture(card.id, width: Metrics.picture.width, height: Metrics.picture.height)
                    Text(card.title)
                        .font(Metrics.linkFont.weight(.medium))
                        .multilineTextAlignment(.leading)
                        .foregroundStyle(card.id == open ? Color.black : Color.white)
                    Spacer(minLength: 0)
                }
                .padding(4)
                .frame(minHeight: Metrics.target)
                .background(mark(card.id))
                .contentShape(Rectangle())
            }
            .conceptStoryButtonStyle()
            .accessibilityAddTraits(card.id == open ? .isSelected : [])
        case .row(let name, let first, let depth):
            Button { go(first) } label: {
                Text(name).font(Metrics.nameFont).multilineTextAlignment(.leading).opacity(0.85).contentShape(Rectangle())
            }
            .conceptStoryButtonStyle()
            .padding(.leading, CGFloat(depth) * 14)
        case .pictures(let cards, let depth):
            HStack(spacing: 0) {
                ForEach(cards, id: \.id) { card in
                    Button { go(card.id) } label: {
                        picture(card.id, width: Metrics.picture.width, height: Metrics.picture.height)
                            .padding(3)
                            .background(mark(card.id))
                    }
                    .conceptStoryButtonStyle()
                    .help(card.title)
                    .accessibilityLabel(card.title)
                    .accessibilityAddTraits(card.id == open ? .isSelected : [])
                }
            }
            .padding(.leading, CGFloat(depth) * 14)
        }
    }

    /// Cards not seen yet are dimmer.
    private func picture(_ id: String, width: CGFloat, height: CGFloat) -> some View {
        ConceptStoryPicture(id: id, pictures: pictures)
            .frame(width: width, height: height)
            .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
            .opacity(seen.contains(id) ? 1 : 0.65)
    }

    private func mark(_ id: String) -> some View {
        RoundedRectangle(cornerRadius: 9, style: .continuous).fill(.white.opacity(id == open ? 1 : 0))
    }
}

// MARK: - Colours and sizes

/// The colour behind a story, darker with each step down, so depth is seen without being counted.
struct ConceptStoryGround: Equatable {
    private let red: Double, green: Double, blue: Double

    init(_ hex: String?) {
        let value = Int((hex ?? ConceptStory.plainGround).dropFirst(), radix: 16) ?? 0
        (red, green, blue) = (Double(value >> 16 & 255), Double(value >> 8 & 255), Double(value & 255))
    }

    private func shade(_ level: Int) -> Double { [1, 0.78, 0.62, 0.5, 0.4][min(max(level, 0), 4)] }

    func color(level: Int) -> Color {
        let shade = shade(level) / 255
        return Color(red: red * shade, green: green * shade, blue: blue * shade)
    }

    func css(level: Int) -> String {
        let shade = shade(level)
        return String(format: "#%02x%02x%02x", Int(red * shade), Int(green * shade), Int(blue * shade))
    }
}

/// A pointer's sizes on the Mac, a finger's on the iPhone and iPad, where text follows Dynamic Type.
enum ConceptStoryMetrics {
    static let wide: CGFloat = 760
    #if os(macOS)
    static let margin: CGFloat = 18
    static let boxMargin: CGFloat = 12
    static let picture = CGSize(width: 66, height: 44)
    static let topPicture = CGSize(width: 92, height: 54)
    static let target: CGFloat = 44
    static let control: CGFloat = 28
    static let footControl: CGFloat = 34
    static let linkHeight: CGFloat = 24
    static let nameHeight: CGFloat = 20
    static let widestHeading: CGFloat = 190
    static let column: CGFloat = 270
    static let headerFont = Font.system(size: 13, weight: .semibold, design: .rounded)
    static let smallFont = Font.system(size: 12, design: .rounded)
    static let nameFont = Font.system(size: 12, weight: .medium, design: .rounded)
    static let headingFont = Font.system(size: 11.5, weight: .semibold, design: .rounded)
    static let chapterFont = Font.system(size: 11, weight: .semibold, design: .rounded)
    static let buttonFont = Font.system(size: 13, weight: .semibold, design: .rounded)
    static let footFont = Font.system(size: 14, weight: .semibold, design: .rounded)
    static let linkFont = Font.system(size: 13, design: .rounded)
    static let titleFont = Font.system(size: 22, weight: .bold, design: .rounded)
    static let wordsFont = Font.system(size: 18, weight: .medium, design: .rounded)
    static let wideWordsFont = Font.system(size: 22, weight: .medium, design: .rounded)
    #else
    static let margin: CGFloat = 16
    static let boxMargin: CGFloat = 8
    static let picture = CGSize(width: 58, height: 40)
    static let topPicture = CGSize(width: 90, height: 48)
    static let target: CGFloat = 44
    static let control: CGFloat = 44
    static let footControl: CGFloat = 48
    static let linkHeight: CGFloat = 44
    static let nameHeight: CGFloat = 26
    static let widestHeading: CGFloat = 180
    static let column: CGFloat = 270
    static let headerFont = Font.system(.subheadline, design: .rounded, weight: .semibold)
    static let smallFont = Font.system(.footnote, design: .rounded)
    static let nameFont = Font.system(.footnote, design: .rounded, weight: .medium)
    static let headingFont = Font.system(.caption, design: .rounded, weight: .semibold)
    static let chapterFont = Font.system(.caption, design: .rounded, weight: .semibold)
    static let buttonFont = Font.system(.subheadline, design: .rounded, weight: .semibold)
    static let footFont = Font.system(.headline, design: .rounded)
    static let linkFont = Font.system(.subheadline, design: .rounded)
    static let titleFont = Font.system(.title2, design: .rounded, weight: .bold)
    static let wordsFont = Font.system(.title3, design: .rounded, weight: .medium)
    static let wideWordsFont = Font.system(.title2, design: .rounded, weight: .medium)
    #endif
}

extension View {
    /// As the rows of a web of cards, light on the story's dark ground.
    @ViewBuilder
    func conceptStoryButtonStyle() -> some View {
        #if os(macOS)
        buttonStyle(.hoverWash(cornerRadius: 10, inset: -2, opacity: 0.14, tint: .white))
        #else
        conceptRowButtonStyle()
        #endif
    }
}
