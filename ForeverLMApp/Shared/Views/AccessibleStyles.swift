import SwiftUI
#if os(macOS)
import AppKit
#else
import UIKit
#endif

/// Colours for words that report a state.
///
/// The system orange, green and red are made for fills and glyphs. As small
/// text on a white window they reach 2.3:1, 2.2:1 and 3.6:1, and Apple's
/// Accessibility guideline asks for 4.5:1 up to 17 points. These are deep
/// enough to read in light mode and are the system colours in dark mode,
/// where those already pass. A glyph with no words beside it, a fill and a
/// dot keep `.orange`, `.green` and `.red`.
extension ShapeStyle where Self == Color {
    /// 6.4:1 on white.
    static var warningText: Color { .statusText(light: (0.604, 0.275, 0.0), dark: .systemOrange) }
    /// 5.4:1 on white.
    static var successText: Color { .statusText(light: (0.118, 0.478, 0.204), dark: .systemGreen) }
    /// 5.8:1 on white.
    static var errorText: Color { .statusText(light: (0.773, 0.133, 0.122), dark: .systemRed) }
}

private extension Color {
    #if os(macOS)
    typealias PlatformColor = NSColor
    #else
    typealias PlatformColor = UIColor
    #endif

    static func statusText(light: (red: CGFloat, green: CGFloat, blue: CGFloat), dark: PlatformColor) -> Color {
        let light = PlatformColor(red: light.red, green: light.green, blue: light.blue, alpha: 1)
        #if os(macOS)
        return Color(nsColor: NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
        })
        #else
        return Color(uiColor: UIColor { traits in
            traits.userInterfaceStyle == .dark ? dark : light
        })
        #endif
    }
}

/// A panel or banner that slides in from an edge while it fades, and only
/// fades when Reduce Motion is on.
struct EdgeSlideTransition: Transition {
    let edge: Edge

    func body(content: Content, phase: TransitionPhase) -> some View {
        content.modifier(EdgeSlide(edge: edge, phase: phase))
    }

    private struct EdgeSlide: ViewModifier {
        let edge: Edge
        let phase: TransitionPhase
        @Environment(\.accessibilityReduceMotion) private var reduceMotion

        func body(content: Content) -> some View {
            let faded = content.opacity(phase.isIdentity ? 1 : 0)
            if reduceMotion {
                faded
            } else {
                MoveTransition(edge: edge).apply(content: faded, phase: phase)
            }
        }
    }
}

extension Transition where Self == EdgeSlideTransition {
    static func edgeSlide(_ edge: Edge) -> EdgeSlideTransition { EdgeSlideTransition(edge: edge) }
}
