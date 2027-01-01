import AppKit
import Foundation
import Testing
@testable import ForeverLM

/// The pill releases Sparkle's session for the updates it shows, and a resumed
/// update is checked against the feed before anyone can install it, so the
/// build that gets installed is always the newest the feed had at that moment.
@Suite("App Update Offer Policy")
struct AppUpdateOfferPolicyTests {

    @Test("A scheduled update belongs to the pill while the rail is visible")
    func scheduledUpdateGoesToThePill() {
        #expect(AppUpdateOfferPolicy.pillOwnsOffer(
            userInitiated: false,
            isInformationOnly: false,
            railVisible: true
        ))
    }

    @Test("A user-initiated check is answered by Sparkle's dialog, which the user is waiting for")
    func userInitiatedCheckStaysWithSparkle() {
        #expect(!AppUpdateOfferPolicy.pillOwnsOffer(
            userInitiated: true,
            isInformationOnly: false,
            railVisible: true
        ))
    }

    @Test("An information-only update has no installer for the pill to run")
    func informationOnlyUpdateStaysWithSparkle() {
        #expect(!AppUpdateOfferPolicy.pillOwnsOffer(
            userInitiated: false,
            isInformationOnly: true,
            railVisible: true
        ))
    }

    @Test("With the rail hidden the pill has no surface, so Sparkle's dialog is shown")
    func hiddenRailFallsBackToSparkle() {
        #expect(!AppUpdateOfferPolicy.pillOwnsOffer(
            userInitiated: false,
            isInformationOnly: false,
            railVisible: false
        ))
    }

    @Test("Only a resumed download or staged install is checked against the feed; a fresh check just read it")
    func freshnessCheckOnlyForResumedOffers() {
        #expect(!AppUpdateOfferPolicy.needsFreshnessCheck(stage: .notDownloaded, isInformationOnly: false))
        #expect(AppUpdateOfferPolicy.needsFreshnessCheck(stage: .downloaded, isInformationOnly: false))
        #expect(AppUpdateOfferPolicy.needsFreshnessCheck(stage: .installing, isInformationOnly: false))
        #expect(!AppUpdateOfferPolicy.needsFreshnessCheck(stage: .downloaded, isInformationOnly: true))
    }

    @Test("A resumed build is stale only when the feed carries a newer one")
    func staleWhenFeedHasNewer() {
        #expect(AppUpdateOfferPolicy.resumedOfferIsStale(resumedVersion: "80", newestPublished: "81"))
        #expect(!AppUpdateOfferPolicy.resumedOfferIsStale(resumedVersion: "80", newestPublished: "80"))
        #expect(!AppUpdateOfferPolicy.resumedOfferIsStale(resumedVersion: "80", newestPublished: "79"))
    }

    @Test("An unreadable feed is not evidence, so the resumed build is shown as before")
    func unreadableFeedKeepsResumedBuild() {
        #expect(!AppUpdateOfferPolicy.resumedOfferIsStale(resumedVersion: "80", newestPublished: nil))
    }

    @Test("The same build is discarded at most twice, so a slow-to-exit installer cannot become a loop")
    func discardCeiling() {
        #expect(AppUpdateOfferPolicy.maximumDiscardsPerBuild == 2)
    }

    // MARK: Installing by itself

    private static let nobodyThere = UnattendedUpdateConditions(
        isOn: true, canReplaceApp: true, secondsSinceInput: 600, isScreenOff: true,
        secondsSinceAssistantCall: .infinity, busyWith: nil
    )

    private func mayInstall(
        lastTried: String? = nil,
        _ change: (inout UnattendedUpdateConditions) -> Void = { _ in }
    ) -> Bool {
        var conditions = Self.nobodyThere
        change(&conditions)
        return UnattendedUpdatePolicy.mayInstall(build: "82", lastTriedBuild: lastTried, conditions: conditions)
    }

    @Test("An update installs by itself once the screen has been locked or asleep for a minute")
    func installsWhenAway() {
        #expect(mayInstall())
        #expect(mayInstall { $0.secondsSinceInput = 60 })
        #expect(!mayInstall { $0.secondsSinceInput = 59 })
        #expect(!mayInstall { $0.secondsSinceInput = .infinity })
    }

    @Test("With the screen on, a still Mac may be one someone is reading at, for up to an hour")
    func waitsForAReader() {
        #expect(!mayInstall { $0.isScreenOff = false })
        #expect(!mayInstall { $0.isScreenOff = false; $0.secondsSinceInput = 3599 })
        #expect(mayInstall { $0.isScreenOff = false; $0.secondsSinceInput = 3600 })
    }

    @Test("In use, a Mac updates once another app has been in front for two minutes, and nothing would show")
    func installsBehindAnotherApp() {
        func inUse(_ change: (inout UnattendedUpdateConditions) -> Void = { _ in }) -> Bool {
            mayInstall {
                $0.isScreenOff = false
                $0.secondsSinceInput = 1
                $0.secondsInAnotherApp = 120
                change(&$0)
            }
        }
        #expect(inUse())
        #expect(!inUse { $0.secondsInAnotherApp = 119 })
        #expect(!inUse { $0.wouldShow = "a window is on another desktop" })
        #expect(!inUse { $0.secondsSinceLaunch = 29 * 60 })
        #expect(!inUse { $0.busyWith = "something is playing" })
        // None of that matters with nobody there.
        #expect(mayInstall { $0.wouldShow = "a window is on another desktop"; $0.secondsSinceLaunch = 60 })
    }

    @Test("The helper opens the app behind the one in front only when asked, and waits for the build that is coming")
    func reopens() {
        let behind = BackgroundReopen.helperArguments(processID: 7, appPath: "/Applications/A B.app", build: "82", inBackground: true)
        #expect(behind[1].contains("open -g \"$2\" --args \(BackgroundReopen.argument)"))
        #expect(behind[1].contains("CFBundleVersion"))
        #expect(Array(behind.suffix(3)) == ["7", "/Applications/A B.app", "82"])
        let plain = BackgroundReopen.helperArguments(processID: 7, appPath: "/Applications/A B.app", build: nil, inBackground: false)
        #expect(plain[1].hasSuffix("open \"$2\""))
        #expect(!plain[1].contains("CFBundleVersion"))
    }

    @Test("Switched off, an update waits for a click")
    func waitsWhenOff() {
        #expect(!mayInstall { $0.isOn = false })
    }

    @Test("An update waits for running work, for an assistant between two calls, and for a password")
    func waitsForWork() {
        #expect(!mayInstall { $0.busyWith = "a chat is running" })
        #expect(!mayInstall { $0.secondsSinceAssistantCall = 30 })
        #expect(mayInstall { $0.secondsSinceAssistantCall = 120 })
        #expect(!mayInstall { $0.canReplaceApp = false })
    }

    @Test("Assistants that never pause hold an update back for ten minutes, and nothing else gives way to that")
    func assistantsHoldItForAWhile() {
        #expect(!mayInstall { $0.secondsSinceAssistantCall = 0; $0.secondsHeldByAssistants = 599 })
        #expect(mayInstall { $0.secondsSinceAssistantCall = 0; $0.secondsHeldByAssistants = 600 })
        #expect(!mayInstall { $0.secondsHeldByAssistants = 600; $0.busyWith = "a chat is running" })
        #expect(!mayInstall { $0.secondsHeldByAssistants = 600; $0.secondsSinceInput = 5 })
    }

    @Test("The wait counts from when only assistants were in the way, until someone is back")
    func countsTheWaitForAssistants() {
        let start = Date(timeIntervalSince1970: 1_000)
        let now = start.addingTimeInterval(60)
        func held(since: Date?, _ change: (inout UnattendedUpdateConditions) -> Void = { _ in }) -> Date? {
            var conditions = Self.nobodyThere
            conditions.secondsSinceAssistantCall = 0
            change(&conditions)
            return UnattendedUpdatePolicy.heldByAssistants(
                since: since, now: now, build: "82", lastTriedBuild: nil, conditions: conditions
            )
        }
        #expect(held(since: nil) == now)
        #expect(held(since: start) == start)
        #expect(held(since: nil) { $0.busyWith = "a chat is running" } == nil)
        #expect(held(since: start) { $0.busyWith = "a chat is running" } == start)
        #expect(held(since: nil) { $0.secondsSinceAssistantCall = 120 } == nil)
        #expect(held(since: start) { $0.secondsSinceInput = 5 } == nil)
    }

    @Test("What holds an update back is named, and nothing is named when it may install")
    func namesWhatHoldsItBack() {
        func reason(_ change: (inout UnattendedUpdateConditions) -> Void) -> String? {
            var conditions = Self.nobodyThere
            change(&conditions)
            return UnattendedUpdatePolicy.holdsBack(build: "82", lastTriedBuild: nil, conditions: conditions)
        }
        #expect(reason { _ in } == nil)
        #expect(reason { $0.busyWith = "a dialog is open" } == "a dialog is open")
        #expect(reason { $0.secondsSinceAssistantCall = 0 } == "assistants are at work")
        #expect(reason { $0.secondsSinceInput = 5; $0.busyWith = "a dialog is open" } == "someone may be using ForeverLM")
    }

    @Test("What's New is told apart from other sheets, and lets the app quit under it")
    @MainActor
    func whatsNewIsNoDialog() {
        func window() -> NSWindow {
            let window = NSWindow(contentRect: .init(x: 0, y: 0, width: 100, height: 100), styleMask: .titled, backing: .buffered, defer: true)
            window.isReleasedWhenClosed = false
            return window
        }
        let other = window()
        let whatsNew = window()
        whatsNew.contentView = WhatsNewSheetWindow.MarkerView()
        #expect(WhatsNewSheetWindow.isWhatsNew(whatsNew))
        #expect(!whatsNew.preventsApplicationTerminationWhenModal)
        #expect(!WhatsNewSheetWindow.isWhatsNew(other))
        #expect(other.preventsApplicationTerminationWhenModal)
    }

    @Test("A build that did not take is not restarted for again, and the next one is")
    func triesABuildOnce() {
        #expect(!mayInstall(lastTried: "82"))
        #expect(mayInstall(lastTried: "81"))
    }

    @Test("The banner asks for a click only when a click is needed")
    func bannerOnlyWhenNeeded() {
        #expect(!UnattendedUpdatePolicy.notifies(build: "82", lastTriedBuild: nil, isOn: true, canReplaceApp: true))
        #expect(UnattendedUpdatePolicy.notifies(build: "82", lastTriedBuild: nil, isOn: false, canReplaceApp: true))
        #expect(UnattendedUpdatePolicy.notifies(build: "82", lastTriedBuild: nil, isOn: true, canReplaceApp: false))
        #expect(UnattendedUpdatePolicy.notifies(build: "82", lastTriedBuild: "82", isOn: true, canReplaceApp: true))
    }

    @Test("A video or a call holds the update back; an app that only keeps the Mac awake does not")
    func displayHeld() {
        #expect(UnattendedUpdatePolicy.isDisplayHeld(byProcesses: ["Amphetamine", "zoom.us"]))
        #expect(!UnattendedUpdatePolicy.isDisplayHeld(byProcesses: ["Amphetamine"]))
        #expect(!UnattendedUpdatePolicy.isDisplayHeld(byProcesses: []))
    }

    @Test("A Mac signed up for betas asks the feed every ten minutes, and no other Mac does")
    func looksForBetas() {
        #expect(UnattendedUpdatePolicy.looksForBeta(isSignedUp: true, secondsSinceLastLook: .infinity))
        #expect(UnattendedUpdatePolicy.looksForBeta(isSignedUp: true, secondsSinceLastLook: 600))
        #expect(!UnattendedUpdatePolicy.looksForBeta(isSignedUp: true, secondsSinceLastLook: 599))
        #expect(!UnattendedUpdatePolicy.looksForBeta(isSignedUp: false, secondsSinceLastLook: .infinity))
    }
}
