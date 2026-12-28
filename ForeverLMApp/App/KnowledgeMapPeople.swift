import SwiftUI

/// The people who have a shared canvas open now, as initials in the colour of their pointers. Pressed,
/// it shows who the canvas is shared with (docs-site/teams.md, "Share a canvas").
struct KnowledgeMapPeopleButton: View {
    let people: [SharedCanvasPerson]
    let canEdit: Bool
    let action: () -> Void

    /// How many are drawn before the rest become a count.
    private static let shown = 3

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: canEdit ? "person.2" : "eye")
                    .zoomedSystemFont(size: 13)
                    .foregroundStyle(Color.primary.opacity(0.8))
                if !people.isEmpty {
                    HStack(spacing: -4) {
                        ForEach(people.prefix(Self.shown)) { person in
                            circle(TeamMemberRecord.initials(for: person.name), Self.color(person.color))
                        }
                        if people.count > Self.shown {
                            circle("+\(people.count - Self.shown)", Color(nsColor: .systemGray))
                        }
                    }
                }
            }
            .padding(.horizontal, 7)
            .frame(minWidth: 32, minHeight: 28)
            .contentShape(Rectangle())
        }
        .buttonStyle(.hoverWash(cornerRadius: 8, inset: 0, opacity: 0.10))
        .fixedSize()
        .help(Self.words(people, canEdit: canEdit))
        .accessibilityLabel("People on this canvas")
        .accessibilityValue(Self.words(people, canEdit: canEdit))
        .accessibilityIdentifier("knowledgeMap.people")
    }

    private func circle(_ letters: String, _ color: Color) -> some View {
        Text(letters)
            .zoomedSystemFont(size: 10, weight: .semibold)
            .foregroundStyle(.white)
            .frame(width: 22, height: 22)
            .background(Circle().fill(color))
            .overlay(Circle().strokeBorder(Color(nsColor: .windowBackgroundColor), lineWidth: 1.5))
            .textSelection(.disabled)
            .accessibilityHidden(true)
    }

    static func words(_ people: [SharedCanvasPerson], canEdit: Bool) -> String {
        let here = people.isEmpty ? "Nobody else is here now" : "Here now: " + people.map(\.name).formatted(.list(type: .and))
        return canEdit ? here : here + ". You can look, not edit"
    }

    /// A pointer's `#RRGGBB`; the accent colour for anything else.
    static func color(_ hex: String) -> Color {
        guard hex.count == 7, hex.hasPrefix("#"), let value = UInt32(hex.dropFirst(), radix: 16) else { return .accentColor }
        return Color(
            .sRGB, red: Double((value >> 16) & 0xFF) / 255, green: Double((value >> 8) & 0xFF) / 255, blue: Double(value & 0xFF) / 255
        )
    }
}
