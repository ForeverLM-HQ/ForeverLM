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
/// dot keep `.orange`, `.green` and `.red` on the Mac.
///
/// The iPhone uses them for glyphs and buttons too, and there each one also
/// differs from its background in red alone. Under the red screen filter
/// people read with at night, only red light is left: blue and green go black
/// on a dark screen, and red and orange go white on a light one (product
/// owner, 2026-12-29). `ScreenFilterContrastTests` holds the numbers.
extension ShapeStyle where Self == Color {
    /// 6.4:1 on white.
    static var warningText: Color { .statusText(light: (0.604, 0.275, 0.0), dark: .systemOrange) }
    /// 5.4:1 on white.
    static var successText: Color {
        #if os(iOS)
        return .statusText(light: (0.118, 0.478, 0.204), dark: UIColor(red: 0.70, green: 0.95, blue: 0.74, alpha: 1))
        #else
        return .statusText(light: (0.118, 0.478, 0.204), dark: .systemGreen)
        #endif
    }
    /// 5.8:1 on white, and deeper on the iPhone.
    static var errorText: Color {
        #if os(iOS)
        return .stopRed
        #else
        return .statusText(light: (0.773, 0.133, 0.122), dark: .systemRed)
        #endif
    }

    /// What sits on a fill of the accent colour, `stopRed` or a status colour.
    /// The iPhone's fills are light in Dark Mode, so it is black there.
    static var onAccent: Color {
        #if os(iOS)
        return Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? .black : .white })
        #else
        return .white
        #endif
    }

    /// Stop, end and recording: a glyph, or a fill under `onAccent`.
    static var stopRed: Color {
        #if os(iOS)
        return .statusText(light: (0.60, 0.07, 0.07), dark: .systemRed)
        #else
        return .red
        #endif
    }
}

#if os(iOS)
extension ShapeStyle where Self == Color {
    static var tealText: Color {
        .statusText(light: (0.0, 0.44, 0.49), dark: UIColor(red: 0.70, green: 0.93, blue: 0.96, alpha: 1))
    }

    // Fills of swipe actions. The system draws their labels white in both
    // appearances, so the fill is what stays dark.
    static var swipeBlue: Color { .blue }
    static var swipeOrange: Color { Color(red: 0.604, green: 0.275, blue: 0.0) }
    static var swipeRed: Color { Color(red: 0.60, green: 0.07, blue: 0.07) }
}
#endif

/// A screen's main button. On the Mac it is the system's prominent button; on
/// the iPhone the same button with its label in `onAccent`, since the system's
/// white label can't be read on the accent colour of Dark Mode.
struct MainActionButtonStyle: PrimitiveButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        #if os(iOS)
        ProminentButton(configuration: configuration)
        #else
        Button(configuration).buttonStyle(.borderedProminent)
        #endif
    }

    #if os(iOS)
    private struct ProminentButton: View {
        let configuration: Configuration
        @Environment(\.isEnabled) private var isEnabled

        var body: some View {
            Button(role: configuration.role, action: configuration.trigger) {
                configuration.label
                    .foregroundStyle(isEnabled ? Color.onAccent : Color.secondary)
            }
            .buttonStyle(.borderedProminent)
        }
    }
    #endif
}

extension PrimitiveButtonStyle where Self == MainActionButtonStyle {
    static var mainAction: MainActionButtonStyle { MainActionButtonStyle() }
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
