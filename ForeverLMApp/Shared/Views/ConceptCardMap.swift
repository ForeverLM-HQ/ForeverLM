import SwiftUI

/// All the cards of a web at once, as small pictures: the top row's cards side by side, and under
/// each card the rows it opens, each in a box of its own. Rows of one card stand beside each other,
/// so down always means deeper. A click on a card opens it; a click on a row's name, or anywhere in
/// its box, opens the row's first card. It scrolls both ways and starts at the open card.
struct ConceptCardMap<Picture: View, RowMenu: View>: View {
    let cards: [ConceptMapCard]
    /// The card on screen, marked.
    let openCard: String?
    /// Every card's title, by its id in lower case.
    let titles: [String: String]
    let open: (String) -> Void
    @ViewBuilder let picture: (String) -> Picture
    /// What can be done with a row, by its id.
    @ViewBuilder let rowMenu: (String) -> RowMenu

    private typealias Metrics = ConceptCardMapMetrics

    var body: some View {
        GeometryReader { geometry in
            ScrollViewReader { proxy in
                ScrollView([.horizontal, .vertical]) {
                    HStack(alignment: .top, spacing: Metrics.columnGap) {
                        ForEach(cards) { card in
                            VStack(alignment: .leading, spacing: 2) {
                                ConceptMapTile(id: card.id, isTop: true, map: self)
                                ConceptMapRows(rows: card.rows, depth: 1, map: self)
                            }
                        }
                    }
                    .padding(Metrics.margin)
                    // A map smaller than its window starts at the corner reading starts at.
                    .frame(minWidth: geometry.size.width, minHeight: geometry.size.height, alignment: .topLeading)
                }
                .task {
                    guard let openCard, let id = Self.find(openCard, in: cards) else { return }
                    proxy.scrollTo(id, anchor: .center)
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("concepts.web.map")
    }

    /// The card's id as the map holds it, whatever the case it is asked for in.
    private static func find(_ id: String, in cards: [ConceptMapCard]) -> String? {
        for card in cards {
            if card.id.lowercased() == id.lowercased() { return card.id }
            for row in card.rows {
                if let found = find(id, in: row.cards) { return found }
            }
        }
        return nil
    }

    fileprivate func title(of id: String) -> String { titles[id.lowercased()] ?? "Untitled card" }
    fileprivate func isOpen(_ id: String) -> Bool { openCard?.lowercased() == id.lowercased() }
}

/// The rows under one card, side by side.
private struct ConceptMapRows<Picture: View, RowMenu: View>: View {
    let rows: [ConceptMapRow]
    let depth: Int
    let map: ConceptCardMap<Picture, RowMenu>

    var body: some View {
        if !rows.isEmpty {
            HStack(alignment: .top, spacing: ConceptCardMapMetrics.boxGap) {
                ForEach(rows) { row in
                    ConceptMapBox(row: row, depth: depth, pointsUp: row.id == rows.first?.id, map: map)
                }
            }
        }
    }
}

/// One row: its name, and its cards under it, each with what opens from it.
private struct ConceptMapBox<Picture: View, RowMenu: View>: View {
    let row: ConceptMapRow
    let depth: Int
    /// The first box under a card points at it.
    let pointsUp: Bool
    let map: ConceptCardMap<Picture, RowMenu>
    @ScaledMetric(relativeTo: .footnote) private var width: CGFloat = ConceptCardMapMetrics.boxWidth

    private typealias Metrics = ConceptCardMapMetrics

    /// Past this many boxes in each other a row shows its name and how much is in it, and opens
    /// from there: a web can be hundreds of rows deep, a map can not.
    private var showsCards: Bool { depth <= Metrics.deepest && !row.cards.isEmpty }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Button { map.open(row.firstCardID) } label: {
                VStack(alignment: .leading, spacing: 1) {
                    Text(row.name)
                        .font(Metrics.nameFont)
                        .foregroundStyle(Color.primary.opacity(0.7))
                        .fixedSize(horizontal: false, vertical: true)
                    if !showsCards {
                        Text(row.cards.isEmpty ? "Shown under another card" : row.cardCount == 1 ? "1 card" : "\(row.cardCount) cards")
                            .font(Metrics.cardFont)
                            .foregroundStyle(Color.primary.opacity(0.7))
                    }
                }
                .multilineTextAlignment(.leading)
                .padding(.horizontal, 4)
                .frame(width: width, alignment: .leading)
                .frame(minHeight: Metrics.nameHeight)
                .contentShape(Rectangle())
            }
            .conceptRowButtonStyle()
            .contextMenu { map.rowMenu(row.id) }
            .accessibilityHint("Opens the first card")
            if showsCards {
                ForEach(row.cards) { card in
                    ConceptMapTile(id: card.id, isTop: false, map: map)
                    ConceptMapRows(rows: card.rows, depth: depth + 1, map: map)
                }
            }
        }
        .padding(Metrics.boxPadding)
        .padding(.top, Metrics.tip)
        .background { ConceptMapBoxShape(tip: pointsUp ? Metrics.tip : 0, top: Metrics.tip).fill(Color.primary.opacity(0.055)) }
        .contentShape(Rectangle())
        .onTapGesture { map.open(row.firstCardID) }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(row.name)
    }
}

/// A card's picture with its title: under it in the top row, beside it in a box.
private struct ConceptMapTile<Picture: View, RowMenu: View>: View {
    let id: String
    let isTop: Bool
    let map: ConceptCardMap<Picture, RowMenu>
    @ScaledMetric(relativeTo: .footnote) private var width: CGFloat = ConceptCardMapMetrics.boxWidth
    @ScaledMetric(relativeTo: .subheadline) private var topWidth: CGFloat = ConceptCardMapMetrics.topWidth

    private typealias Metrics = ConceptCardMapMetrics

    var body: some View {
        let isOpen = map.isOpen(id)
        Button { map.open(id) } label: {
            Group {
                if isTop {
                    VStack(alignment: .leading, spacing: 6) {
                        framed(width: topWidth - 8, height: (topWidth - 8) * 0.625)
                        Text(map.title(of: id)).font(Metrics.topFont)
                    }
                } else {
                    HStack(spacing: 8) {
                        framed(width: Metrics.picture.width, height: Metrics.picture.height)
                        Text(map.title(of: id)).font(Metrics.cardFont)
                        Spacer(minLength: 0)
                    }
                }
            }
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            .padding(4)
            .frame(width: isTop ? topWidth : width, alignment: .leading)
            .frame(minHeight: Metrics.target)
            .background {
                RoundedRectangle(cornerRadius: Metrics.corner + 3, style: .continuous)
                    .fill(Color.accentColor.opacity(isOpen ? 0.2 : 0))
            }
            .contentShape(Rectangle())
        }
        .conceptRowButtonStyle()
        .id(id)
        .accessibilityLabel(map.title(of: id))
        .accessibilityAddTraits(isOpen ? .isSelected : [])
        .accessibilityIdentifier("concepts.web.map.card.\(id)")
    }

    private func framed(width: CGFloat, height: CGFloat) -> some View {
        map.picture(id)
            .frame(width: width, height: height)
            .background(Color.primary.opacity(0.05))
            .clipShape(RoundedRectangle(cornerRadius: Metrics.corner, style: .continuous))
    }
}

/// A rounded box, with a tip on its top edge under the middle of a small picture.
private struct ConceptMapBoxShape: Shape {
    let tip: CGFloat
    /// The room over the box, which the tip stands in.
    let top: CGFloat

    func path(in rect: CGRect) -> Path {
        let box = CGRect(x: rect.minX, y: rect.minY + top, width: rect.width, height: max(0, rect.height - top))
        var path = Path(roundedRect: box, cornerRadius: 12, style: .continuous)
        if tip > 0 {
            let x = box.minX + ConceptCardMapMetrics.picture.width / 2 + 4
            path.move(to: CGPoint(x: x - tip, y: box.minY))
            path.addLine(to: CGPoint(x: x, y: box.minY - tip))
            path.addLine(to: CGPoint(x: x + tip, y: box.minY))
            path.closeSubpath()
        }
        return path
    }
}

/// The map's sizes: a pointer's on the Mac, a finger's on the iPhone and iPad.
enum ConceptCardMapMetrics {
    #if os(macOS)
    static let picture = CGSize(width: 64, height: 40)
    static let target: CGFloat = 44
    static let topWidth: CGFloat = 168
    static let boxWidth: CGFloat = 224
    static let nameHeight: CGFloat = 22
    static let margin: CGFloat = 20
    static let topFont = Font.system(size: 13, weight: .semibold)
    static let nameFont = Font.system(size: 12, weight: .medium)
    static let cardFont = Font.system(size: 12)
    #else
    static let picture = CGSize(width: 64, height: 40)
    static let target: CGFloat = 48
    static let topWidth: CGFloat = 176
    static let boxWidth: CGFloat = 236
    static let nameHeight: CGFloat = 44
    static let margin: CGFloat = 16
    static let topFont = Font.subheadline.weight(.semibold)
    static let nameFont = Font.footnote.weight(.medium)
    static let cardFont = Font.footnote
    #endif
    static let boxPadding: CGFloat = 8
    /// Between two rows of one card, and, wider, between two cards of the top row.
    static let boxGap: CGFloat = 8
    static let columnGap: CGFloat = 24
    static let tip: CGFloat = 7
    static let corner: CGFloat = 7
    static let deepest = 5
}
