import SwiftUI

/// The rows over an open card of a web, as small pictures (`ConceptWeb.strips`): the top row, a
/// row for each step down to the open card, then a row for each set that opens under it. A click
/// on any picture opens that card, and the rows under it become its own, so the way down from the
/// top stays in view at any depth and any level is one click away. Each row scrolls sideways by
/// itself; the rows take what they need up to `maxHeight` and then scroll, so the open card keeps
/// most of the screen.
struct ConceptWebRows<Picture: View>: View {
    let strips: [ConceptWeb.Strip]
    /// The most height the rows may take.
    let maxHeight: CGFloat
    /// Every card's title, by its id in lower case.
    let titles: [String: String]
    /// Shows the whole web as an outline; nil where there is nothing more to show.
    var showWeb: (() -> Void)?
    /// Opens a card of a row.
    let open: (String, ConceptWeb.Strip) -> Void
    /// A card's picture, given its id and its number in the row, shown until the picture is ready.
    @ViewBuilder let picture: (String, Int) -> Picture

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// A row's name grows with the learner's text size, and its row with it.
    @ScaledMetric(relativeTo: .caption) private var nameHeight: CGFloat = ConceptWebRowMetrics.nameHeight

    private typealias Metrics = ConceptWebRowMetrics

    private var rowHeight: CGFloat { nameHeight + Metrics.nameGap + Metrics.target }
    private var contentHeight: CGFloat {
        CGFloat(strips.count) * rowHeight + CGFloat(max(0, strips.count - 1)) * Metrics.rowGap + 2 * Metrics.margin
    }
    /// Never less than one row, on however short a screen.
    private var height: CGFloat { min(contentHeight, max(maxHeight, rowHeight + 2 * Metrics.margin)) }
    private var currentRow: String? { strips.first { $0.place == .current }?.id }

    var body: some View {
        if !strips.isEmpty {
            HStack(alignment: .top, spacing: 0) {
                rows
                if let showWeb { outlineButton(showWeb) }
            }
            .frame(height: height)
            .frame(maxWidth: .infinity)
            // Rows scrolled out of it do not run on under the phone's status bar.
            .clipped()
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Cards in this web")
            .accessibilityIdentifier("concepts.web.rows")
        }
    }

    private var rows: some View {
        ScrollViewReader { proxy in
            ScrollView(.vertical, showsIndicators: contentHeight > height) {
                VStack(alignment: .leading, spacing: Metrics.rowGap) {
                    ForEach(strips) { strip in
                        row(strip)
                            .id(strip.id)
                            .transition(.opacity)
                    }
                }
                .padding(.vertical, Metrics.margin)
                .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: strips.map(\.id))
            }
            .scrollBounceBehavior(.basedOnSize)
            // The open card's row in the middle, so what is over and under it both show.
            .onChange(of: strips.map(\.id), initial: true) { _, _ in
                guard contentHeight > height, let currentRow else { return }
                proxy.scrollTo(currentRow, anchor: .center)
            }
        }
    }

    private func row(_ strip: ConceptWeb.Strip) -> some View {
        let number = strip.cardID.flatMap { id in strip.set.cardIDs.firstIndex { $0.lowercased() == id.lowercased() } }
        let count = strip.set.cardIDs.count
        return VStack(alignment: .leading, spacing: Metrics.nameGap) {
            HStack(spacing: 5) {
                if strip.place == .below {
                    Image(systemName: "arrow.turn.down.right")
                        .imageScale(.small)
                }
                Text(strip.set.name)
                    .fontWeight(.medium)
                    .foregroundStyle(strip.place == .path ? Color.secondary : Color.primary)
                    .truncationMode(.tail)
                Text(number.map { "\($0 + 1) of \(count)" } ?? "\(count)")
                    .monospacedDigit()
                    .layoutPriority(1)
            }
            .font(Metrics.nameFont)
            .foregroundStyle(Color.secondary)
            .lineLimit(1)
            .frame(height: nameHeight)
            .padding(.horizontal, Metrics.margin)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(spokenName(of: strip, number: number))
            .accessibilityAddTraits(.isHeader)
            cards(of: strip)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
    }

    private func spokenName(of strip: ConceptWeb.Strip, number: Int?) -> String {
        let count = strip.set.cardIDs.count
        if let number { return "\(strip.set.name), card \(number + 1) of \(count)" }
        return "Under this card: \(strip.set.name), \(count == 1 ? "1 card" : "\(count) cards")"
    }

    private func cards(of strip: ConceptWeb.Strip) -> some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: Metrics.cardGap) {
                    ForEach(Array(strip.set.cardIDs.enumerated()), id: \.element) { index, id in
                        thumbnail(id, number: index + 1, in: strip)
                    }
                }
                .padding(.horizontal, Metrics.margin)
            }
            .onChange(of: strip.cardID, initial: true) { old, chosen in
                guard let id = strip.set.cardIDs.first(where: { $0.lowercased() == chosen?.lowercased() }) else { return }
                withAnimation(old == chosen || reduceMotion ? nil : .easeOut(duration: 0.2)) {
                    proxy.scrollTo(id, anchor: .center)
                }
            }
        }
        .frame(height: Metrics.target)
    }

    private func thumbnail(_ id: String, number: Int, in strip: ConceptWeb.Strip) -> some View {
        let shape = RoundedRectangle(cornerRadius: Metrics.corner, style: .continuous)
        let isChosen = strip.cardID?.lowercased() == id.lowercased()
        let isOpen = isChosen && strip.place == .current
        let leads = strip.leads.contains(id.lowercased())
        let title = titles[id.lowercased()] ?? "Card \(number)"
        return Button { open(id, strip) } label: {
            picture(id, number)
                .frame(width: Metrics.picture.width, height: Metrics.picture.height)
                .background(Color.primary.opacity(0.05))
                .clipShape(shape)
                .overlay(alignment: .bottomTrailing) {
                    // More opens under this card. The rows of the chosen one already show it.
                    if leads, !isChosen { leadsMark }
                }
                .overlay {
                    shape.strokeBorder(
                        Color.primary.opacity(isOpen ? 1 : isChosen ? 0.5 : 0.12),
                        lineWidth: isOpen ? 2.5 : isChosen ? 1.5 : 1
                    )
                }
                .frame(height: Metrics.target)
                .contentShape(Rectangle())
        }
        .conceptRowButtonStyle()
        .help(title)
        .accessibilityLabel("Card \(number): \(title)")
        .accessibilityValue(leads ? "More cards under it" : "")
        .accessibilityAddTraits(isOpen ? .isSelected : [])
        .accessibilityIdentifier("concepts.web.card.\(id)")
    }

    private var leadsMark: some View {
        Image(systemName: "chevron.down")
            .font(.system(size: 7, weight: .bold))
            .foregroundStyle(.white)
            .frame(width: 13, height: 13)
            .background(Circle().fill(.black.opacity(0.65)))
            .padding(3)
            .accessibilityHidden(true)
    }

    private func outlineButton(_ showWeb: @escaping () -> Void) -> some View {
        Button(action: showWeb) {
            Image(systemName: "list.bullet.indent")
                .font(Metrics.buttonFont)
                .foregroundStyle(.secondary)
                .frame(width: Metrics.button, height: Metrics.button)
                .contentShape(Rectangle())
        }
        .conceptRowButtonStyle()
        .help("All sets in this web")
        .padding(.top, 4)
        .padding(.trailing, 4)
        .accessibilityLabel("All Sets in This Web")
        .accessibilityIdentifier("concepts.web.outline")
    }
}

/// The rows' sizes: a pointer's on the Mac, a finger's on the iPhone and iPad.
enum ConceptWebRowMetrics {
    #if os(macOS)
    static let picture = CGSize(width: 72, height: 45)
    static let target: CGFloat = 45
    static let nameHeight: CGFloat = 15
    static let nameFont = Font.system(size: 11)
    static let buttonFont = Font.system(size: 13, weight: .medium)
    static let button: CGFloat = 28
    static let margin: CGFloat = 12
    /// The share of the pane the rows may take.
    static let share: CGFloat = 0.4
    #else
    static let picture = CGSize(width: 60, height: 40)
    static let target: CGFloat = 44
    static let nameHeight: CGFloat = 16
    static let nameFont = Font.caption
    static let buttonFont = Font.body.weight(.medium)
    static let button: CGFloat = 44
    static let margin: CGFloat = 10
    /// The share of the screen the rows may take.
    static let share: CGFloat = 1 / 3
    #endif
    static let nameGap: CGFloat = 3
    static let rowGap: CGFloat = 8
    static let cardGap: CGFloat = 8
    static let corner: CGFloat = 7
}

private extension View {
    /// The hover wash on the Mac; on a touch screen the picture itself answers the press.
    @ViewBuilder
    func conceptRowButtonStyle() -> some View {
        #if os(macOS)
        buttonStyle(.hoverWash(cornerRadius: 9, inset: -3))
        #else
        buttonStyle(ConceptRowPressStyle())
        #endif
    }
}

#if !os(macOS)
private struct ConceptRowPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.opacity(configuration.isPressed ? 0.6 : 1)
    }
}
#endif
