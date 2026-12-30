import SwiftUI
import UIKit
import XCTest
@testable import ForeverLM

/// The iPhone's buttons seen in red light alone, as under the red screen
/// filter (DESIGN.md, "Seen through a red screen filter").
@MainActor
final class ScreenFilterContrastTests: XCTestCase {
    private let minimum = 2.0

    func testGlyphsStandOutFromTheScreenInRedLight() {
        let glyphs: [(String, Color)] = [
            ("accent", .accentColor), ("success", .successText), ("warning", .warningText),
            ("stop", .stopRed), ("teal", .tealText), ("primary", .primary),
        ]
        for style in [UIUserInterfaceStyle.light, .dark] {
            for background in [UIColor.systemBackground, .secondarySystemBackground] {
                for (name, color) in glyphs {
                    let contrast = redContrast(UIColor(color), background, style)
                    XCTAssertGreaterThanOrEqual(contrast, minimum, "\(name), \(style == .dark ? "dark" : "light")")
                }
            }
        }
    }

    func testLabelsStandOutFromTheirButtonsInRedLight() {
        let fills: [(String, Color)] = [
            ("accent", .accentColor), ("success", .successText), ("stop", .stopRed), ("primary", .primary),
        ]
        for style in [UIUserInterfaceStyle.light, .dark] {
            for (name, fill) in fills {
                let contrast = redContrast(UIColor(.onAccent), UIColor(fill), style)
                XCTAssertGreaterThanOrEqual(contrast, minimum, "\(name), \(style == .dark ? "dark" : "light")")
            }
            for (name, fill) in [("blue", Color.swipeBlue), ("orange", .swipeOrange), ("red", .swipeRed)] {
                XCTAssertGreaterThanOrEqual(redContrast(.white, UIColor(fill), style), minimum, "swipe \(name)")
            }
        }
    }

    /// WCAG's contrast ratio with the green and blue light taken away.
    private func redContrast(_ first: UIColor, _ second: UIColor, _ style: UIUserInterfaceStyle) -> Double {
        let lights = [first, second].map { color -> Double in
            var red: CGFloat = 0
            color.resolvedColor(with: UITraitCollection(userInterfaceStyle: style))
                .getRed(&red, green: nil, blue: nil, alpha: nil)
            let value = min(max(Double(red), 0), 1)
            return 0.2126 * (value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)) + 0.05
        }
        return max(lights[0], lights[1]) / min(lights[0], lights[1])
    }
}
