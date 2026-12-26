import CoreGraphics
import Foundation
import Testing
@testable import ForeverLM

#if os(macOS)

/// The drag card that grants Device Control and Data Access and Screen
/// Recording (`MacPrivacyGrant`). The card itself is a panel; these cover
/// the addresses and where it sits.
@Suite("Privacy grant card")
struct MacPrivacyGrantTests {

    @Test("Each grant opens the current pane, then the older one")
    func settingsURLs() {
        #expect(MacPrivacyGrant.deviceControl.settingsURLs.map(\.absoluteString) == [
            "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_Accessibility",
            "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility",
        ])
        #expect(MacPrivacyGrant.screenRecording.settingsURLs.map(\.absoluteString) == [
            "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_ScreenCapture",
            "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture",
        ])
    }

    @Test("The card says to drag, and names the pane this macOS shows")
    func copy() {
        #expect(MacPrivacyGrant.dragInstruction == "Drag this into the list above")
        if #available(macOS 27, *) {
            #expect(MacPrivacyGrant.deviceControlPaneName == "Device Control and Data Access")
            #expect(MacPrivacyGrant.deviceControl.allowButtonTitle == "Allow Device Control…")
        } else {
            #expect(MacPrivacyGrant.deviceControlPaneName == "Accessibility")
            #expect(MacPrivacyGrant.deviceControl.allowButtonTitle == "Allow Accessibility…")
        }
        #expect(MacPrivacyGrant.screenRecording.allowButtonTitle == "Allow Screen Recording…")
    }

    @Test("The card sits at the bottom centre, and stays inside a narrow screen")
    func origin() {
        let wide = CGRect(x: 0, y: 80, width: 1440, height: 800)
        let centred = MacPrivacyGrant.panelOrigin(panelSize: CGSize(width: 384, height: 120), visibleFrame: wide)
        #expect(centred.x == 528, "(1440 - 384) / 2")
        #expect(centred.y == 116, "80 + 36")

        let narrow = CGRect(x: 100, y: 40, width: 320, height: 500)
        let clamped = MacPrivacyGrant.panelOrigin(panelSize: CGSize(width: 348, height: 120), visibleFrame: narrow)
        #expect(clamped.x == 108)
        #expect(clamped.y == 76)
    }
}

#endif
