import AppKit
import Foundation
import IOKit.pwr_mgt

#if DIRECT_DOWNLOAD
import Sparkle
#endif

/// Decides who shows a found update, and whether a resumed one may be shown at
/// all. Pure so the rules can be tested without Sparkle.
///
/// Two surfaces, two costs. Sparkle's dialog keeps the update session open
/// until the user answers it, and while a session is open the updater refuses
/// every further check — scheduled, on-activation, and manual alike. That is
/// fine for a dialog on screen, and ruinous for the pill: a pill that parked
/// the session would keep offering whatever build the check found the day it
/// appeared. So an update the pill shows is recorded and immediately handed
/// back to Sparkle as dismissed. Dismissing closes the session and nothing
/// else: a downloaded archive stays cached and an installer already waiting
/// for the app to quit keeps waiting, which is why the pill can own those
/// stages too and label them by stage (Update, Restart).
///
/// Closing the session is not enough on its own, because of how Sparkle
/// resumes. Once it holds a downloaded archive, or an installer is waiting,
/// every later check resumes that build without reading the appcast, so a
/// release published in between is invisible until the resumed build is
/// installed — and the freshly installed build then announces the next one
/// at once. `resumedOfferIsStale` is the check that closes that gap: before a
/// resumed build is shown, the app reads the appcast itself (`AppcastFeed`),
/// and a resumed build that is no longer the newest is discarded — Sparkle's
/// "skip" reply, which removes the archive or cancels the waiting installer
/// and ends the session — so the check that follows reads the appcast again
/// and offers the latest. That is the guarantee behind "update means update
/// to the latest": whichever route installs, the build installed is the newest
/// the feed had when the user acted.
enum AppUpdateOfferPolicy {
    enum Stage: Equatable {
        /// Nothing downloaded yet: the ordinary "a new version exists" case.
        case notDownloaded
        /// Sparkle already holds the archive from an earlier session.
        case downloaded
        /// The update is extracted and its installer waits for a relaunch.
        case installing
    }

    /// True when the pill owns this offer and Sparkle's session should be
    /// released; false when Sparkle's own dialog must handle it.
    ///
    /// - A user-initiated check is the pill click or the menu item: the user is
    ///   waiting for Sparkle's dialog, so it shows.
    /// - An information-only update has no installer to run, only a link, and
    ///   the pill cannot express that.
    /// - With the rail hidden the pill has no surface, and Sparkle's dialog is
    ///   the only thing left that can tell the user anything.
    ///
    /// The stage does not matter: dismissing a downloaded or staged update
    /// keeps the archive and the waiting installer, and the pill's click runs a
    /// user-initiated check that resumes exactly what Sparkle holds.
    static func pillOwnsOffer(
        userInitiated: Bool,
        isInformationOnly: Bool,
        railVisible: Bool
    ) -> Bool {
        guard !userInitiated, !isInformationOnly else { return false }
        return railVisible
    }

    /// Only a resumed offer can be stale: a fresh check has just read the feed,
    /// so what it found is by definition the newest.
    static func needsFreshnessCheck(stage: Stage, isInformationOnly: Bool) -> Bool {
        stage != .notDownloaded && !isInformationOnly
    }

    /// True when the feed now carries a build newer than the one Sparkle
    /// resumed. An unreadable feed (nil) is not evidence of anything, so the
    /// resumed build is shown as before rather than thrown away.
    static func resumedOfferIsStale(resumedVersion: String, newestPublished: String?) -> Bool {
        guard let newestPublished else { return false }
        return AppcastFeed.isVersion(newestPublished, newerThan: resumedVersion)
    }

    /// How many times the same build may be discarded before it is shown
    /// anyway. A cancelled installer takes a moment to exit; if the re-check
    /// probes before it has, Sparkle resumes the same build once more. Two
    /// attempts cover that; a third would be a loop, not a fix.
    static let maximumDiscardsPerBuild = 2
}

/// Decides whether an update may install by itself: download, quit, and open
/// again with the windows as they were, with nobody pressing anything.
///
/// It happens while nobody is at the Mac, or while the learner has been busy in
/// another app for a while (ForeverLM then comes back behind that app), and
/// only when nothing would be cut off.
/// Anything that would be cut off makes the update wait for the next look, a
/// minute later, with the pill on screen meanwhile for whoever wants it now.
/// Pure so the rules can be tested; `UnattendedUpdateConditions.current()`
/// reads them from the running app.
enum UnattendedUpdatePolicy {
    /// How long the Mac must have gone without a key, click or pointer move
    /// once its screen is locked or asleep. Nobody reads a dark screen; the
    /// minute is for someone who locked it by mistake.
    static let screenOffIdleSeconds: TimeInterval = 60
    /// The same with the screen on. Reading a page of a paper takes many
    /// minutes without a touch, so stillness means someone may be reading, in
    /// ForeverLM or in the app in front of it, until it has lasted far longer
    /// than that. It is for a Mac that is kept awake and never locks.
    static let screenOnIdleSeconds: TimeInterval = 60 * 60
    /// How long another app must have been in front before ForeverLM may restart
    /// behind it. Whoever looks something up and comes straight back should not
    /// find it gone, and what was typed last has long been saved by then.
    static let anotherAppSeconds: TimeInterval = 2 * 60
    /// How long ForeverLM runs before it restarts under someone at the Mac.
    /// Betas come out many times a day; one restart should cover several.
    static let betweenRestartsInUse: TimeInterval = 30 * 60
    /// The pause in typing and pointing such a restart begins in, and how long
    /// to wait for one before the next look.
    static let inputPauseSeconds: TimeInterval = 3
    static let inputPauseWait: TimeInterval = 45
    /// How long since an assistant's last tool call. Between two calls it is
    /// thinking, not done.
    static let assistantQuietSeconds: TimeInterval = 2 * 60
    /// How long assistants' calls may hold back an update that nothing else
    /// does. An agent at work all day, or several in turn, never pauses for two
    /// minutes, and the update would never come. After this the restart makes
    /// its own pause: `MCPRunningWork.drainCalls`.
    static let maximumAssistantWait: TimeInterval = 10 * 60
    /// How long new calls wait for the running ones to finish before a restart.
    /// Well under the minute after which a caller's own request times out. A
    /// call that has run longer already is work to wait for, not to wait out.
    static let callDrainSeconds: TimeInterval = 20
    /// How often a waiting update looks whether it may install now.
    static let checkInterval: TimeInterval = 60
    /// How often a Mac signed up for beta releases asks the feed for one: a
    /// small file, and a beta comes out several times a day.
    static let betaLookInterval: TimeInterval = 10 * 60
    /// How long a download that failed is left alone.
    static let retryAfterFailure: TimeInterval = 60 * 60

    /// `lastTriedBuild` is the build this Mac last restarted for by itself.
    /// When it is on offer again, the install did not take, and trying it
    /// every few minutes would restart the app all night: it waits for a click.
    static func mayInstall(build: String, lastTriedBuild: String?, conditions: UnattendedUpdateConditions) -> Bool {
        holdsBack(build: build, lastTriedBuild: lastTriedBuild, conditions: conditions) == nil
    }

    /// What keeps the update from installing now, in words for the log; nil
    /// when nothing does. The words stay the same for as long as the reason
    /// does, so each is logged once.
    static func holdsBack(build: String, lastTriedBuild: String?, conditions: UnattendedUpdateConditions) -> String? {
        if !conditions.isOn { return "Automatic updates is off" }
        if build == lastTriedBuild { return "it was tried once already and did not take" }
        if !conditions.canReplaceApp { return "replacing the app needs a password" }
        if !isNobodyThere(conditions) {
            if conditions.secondsInAnotherApp < anotherAppSeconds { return "someone may be using ForeverLM" }
            if conditions.secondsSinceLaunch < betweenRestartsInUse { return "ForeverLM restarted a short while ago" }
            if let reason = conditions.wouldShow { return reason }
        }
        if let work = conditions.busyWith { return work }
        if conditions.secondsSinceAssistantCall < assistantQuietSeconds,
           conditions.secondsHeldByAssistants < maximumAssistantWait {
            return "assistants are at work"
        }
        return nil
    }

    private static func mayInstallButForAssistants(
        build: String, lastTriedBuild: String?, conditions: UnattendedUpdateConditions
    ) -> Bool {
        var withoutAssistants = conditions
        withoutAssistants.secondsSinceAssistantCall = .infinity
        return mayInstall(build: build, lastTriedBuild: lastTriedBuild, conditions: withoutAssistants)
    }

    static func isNobodyThere(_ conditions: UnattendedUpdateConditions) -> Bool {
        conditions.secondsSinceInput.isFinite
            && conditions.secondsSinceInput >= (conditions.isScreenOff ? screenOffIdleSeconds : screenOnIdleSeconds)
    }

    /// Since when assistants alone have held the update back, as of a look at
    /// `now`. Other work in between does not start the count again; someone
    /// coming back to ForeverLM does.
    static func heldByAssistants(
        since: Date?, now: Date, build: String, lastTriedBuild: String?, conditions: UnattendedUpdateConditions
    ) -> Date? {
        guard isNobodyThere(conditions) || conditions.secondsInAnotherApp >= anotherAppSeconds else { return nil }
        if let since { return since }
        guard conditions.secondsSinceAssistantCall < assistantQuietSeconds,
              mayInstallButForAssistants(build: build, lastTriedBuild: lastTriedBuild, conditions: conditions)
        else { return nil }
        return now
    }

    /// Whether this registered work keeps an update waiting: work a tool left
    /// running after its answer, and a call too long to wait out. A short call
    /// only makes the assistant count as at work.
    static func isLongWork(_ entry: MCPRunningWork.Entry, now: Date) -> Bool {
        entry.kind == .background || now.timeIntervalSince(entry.startedAt) >= callDrainSeconds
    }

    static func looksForBeta(isSignedUp: Bool, secondsSinceLastLook: TimeInterval) -> Bool {
        isSignedUp && secondsSinceLastLook >= betaLookInterval
    }

    /// Whether the learner is told of a found update with a banner. One that
    /// will install by itself has nothing to ask.
    static func notifies(build: String, lastTriedBuild: String?, isOn: Bool, canReplaceApp: Bool) -> Bool {
        !isOn || !canReplaceApp || build == lastTriedBuild
    }

    /// Apps whose whole purpose is keeping the display on. What they hold says
    /// nothing about whether someone is watching.
    static let keepAwakeApps: Set<String> = [
        "Amphetamine", "caffeinate", "Caffeine", "KeepingYouAwake", "Lungo", "Theine",
    ]

    /// Whether an app keeps the display on because something is being watched:
    /// a video, a call, a presentation, here or in another app.
    static func isDisplayHeld(byProcesses names: [String]) -> Bool {
        names.contains { !keepAwakeApps.contains($0) }
    }
}

/// What `UnattendedUpdatePolicy` asks about the moment.
struct UnattendedUpdateConditions: Equatable {
    /// Settings › Automatic updates.
    var isOn: Bool
    /// The installer can replace the app without asking for a password, which
    /// nobody is there to type.
    var canReplaceApp: Bool
    var secondsSinceInput: TimeInterval
    /// The screen is locked or asleep, or shows another account's desktop.
    var isScreenOff: Bool
    /// How long another app has been in front; zero while ForeverLM is.
    var secondsInAnotherApp: TimeInterval = 0
    var secondsSinceLaunch: TimeInterval = .infinity
    /// Why someone at the Mac would notice a restart behind their app, or find
    /// something not as they left it; nil when they would not. It does not
    /// matter with nobody there.
    var wouldShow: String?
    /// Zero while a call runs; infinite when none was made since launch.
    var secondsSinceAssistantCall: TimeInterval
    /// How long assistants alone have held the update back
    /// (`UnattendedUpdatePolicy.heldByAssistants`).
    var secondsHeldByAssistants: TimeInterval = 0
    /// What runs, plays or records that a restart would cut off, for the log;
    /// nil when nothing does.
    var busyWith: String?

    @MainActor
    static func current() -> UnattendedUpdateConditions {
        UnattendedUpdateConditions(
            isOn: isOnNow,
            canReplaceApp: canReplaceAppNow,
            secondsSinceInput: secondsSinceInputNow,
            isScreenOff: isScreenOffNow,
            secondsInAnotherApp: NSApp.isActive ? 0 : Date().timeIntervalSince(leftFrontAt),
            secondsSinceLaunch: Date().timeIntervalSince(launchedAt),
            wouldShow: wouldShowNow,
            secondsSinceAssistantCall: MCPRunningWork.shared.snapshot.isEmpty
                ? MCPRunningWork.shared.lastCallEndedAt.map { Date().timeIntervalSince($0) } ?? .infinity
                : 0,
            busyWith: busyWithNow
        )
    }

    static var secondsSinceInputNow: TimeInterval {
        CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!)
    }

    /// When ForeverLM was last in front; its launch, when it has not been since.
    @MainActor static var leftFrontAt = Date()
    @MainActor static let launchedAt = Date()

    /// The windows a restart puts back are the Studio windows, each with what
    /// it shows (`StudioWorkspaceWindowCoordinator`), on the desktop in view.
    @MainActor
    private static var wouldShowNow: String? {
        // The quick assistant is typed in over another app.
        if NSApp.keyWindow != nil { return "one of its windows is in use over another app" }
        if NSApp.isHidden { return "ForeverLM is hidden" }
        // Its second window may have to go into full screen again, over
        // whatever is on that display.
        if KnowledgeMapDisplayExtension.shared.isActive { return "a canvas is across two displays" }
        let coordinator = StudioWorkspaceWindowCoordinator.shared
        let windows = NSApp.windows.filter {
            StudioWorkspaceWindowCoordinator.isOnScreen($0) && $0.styleMask.contains(.titled)
                && $0.sheetParent == nil && !($0 is NSPanel)
        }
        guard windows.contains(where: coordinator.isStudioWindow) else { return "no library window is open" }
        if windows.contains(where: { !coordinator.isStudioWindow($0) }) { return "a window is open that would not come back" }
        // A new window opens on the desktop in view. One in full screen has a
        // desktop of its own and gets it back (`FullScreenReturn`).
        if windows.contains(where: { !$0.isOnActiveSpace && !$0.isMiniaturized && !$0.styleMask.contains(.fullScreen) }) {
            return "a window is on another desktop"
        }
        if windows.contains(where: hasUnsavedText) { return "text in a field is not saved yet" }
        return nil
    }

    /// A field with words in it that only the field holds. The chat's box is
    /// not one: its drafts are kept (`ChatDraftArchive`).
    @MainActor
    private static func hasUnsavedText(_ window: NSWindow) -> Bool {
        guard let field = window.firstResponder as? NSText, field.isEditable else { return false }
        return !field.string.isEmpty && !ChatDraftArchive.shared.keeps(field.string)
    }

    static var isOnNow: Bool { Preferences.value(Prefs.Lifecycle.installsUpdatesAutomatically) }

    /// Locked, asleep, or another account's. macOS takes no window into full
    /// screen then.
    static var isScreenOffNow: Bool {
        if CGDisplayIsAsleep(CGMainDisplayID()) != 0 { return true }
        guard let session = CGSessionCopyCurrentDictionary() as? [String: Any] else { return false }
        // The lock key is there only while the screen is locked; the other is
        // kCGSessionOnConsoleKey, which Swift does not import.
        return session["CGSSessionScreenIsLocked"] as? Bool == true
            || session["kCGSSessionOnConsoleKey"] as? Bool == false
    }

    static var canReplaceAppNow: Bool {
        let app = Bundle.main.bundleURL
        return FileManager.default.isWritableFile(atPath: app.path)
            && FileManager.default.isWritableFile(atPath: app.deletingLastPathComponent().path)
    }

    /// The app's own processing of the library (cleaning a text, reading a
    /// paper's first page) does not count: it runs for hours after an import
    /// and takes up again where it was at the next launch.
    @MainActor
    private static var busyWithNow: String? {
        // A dialog or sheet waits for an answer, and holds the quit back.
        // What's New asks nothing: it opens after every unattended update, and
        // counting it left the next one waiting for a click on Continue.
        if NSApp.modalWindow != nil
            || NSApp.windows.contains(where: { $0.attachedSheet.map { !WhatsNewSheetWindow.isWhatsNew($0) } ?? false }) {
            return "a dialog is open"
        }
        if StudioAssistantSessionStore.isAnyChatRunning { return "a chat is running" }
        let now = Date()
        if MCPRunningWork.shared.snapshot.contains(where: { UnattendedUpdatePolicy.isLongWork($0, now: now) }) {
            return "an assistant's long work is running"
        }
        if #available(macOS 26.0, *), LiveMeetingController.shared.isActive { return "a meeting is being recorded" }
        let speech = ArticleSpeechService.shared
        if speech.isPlaying && !speech.isPaused { return "something is playing" }
        BackgroundWorkMonitor.shared.refresh()
        // An assistant's calls were judged above.
        if let work = BackgroundWorkMonitor.shared.items.first(where: { $0.kind != .modelCall && $0.kind != .assistantCall }) {
            return "work is running (\(work.kind))"
        }
        if MacAudioDevice.isMicrophoneInUse { return "the microphone is in use" }
        return UnattendedUpdatePolicy.isDisplayHeld(byProcesses: processesHoldingTheDisplay())
            ? "an app keeps the display on" : nil
    }

    /// The names of the processes keeping the display on, as `pmset -g
    /// assertions` lists them.
    private static func processesHoldingTheDisplay() -> [String] {
        var copied: Unmanaged<CFDictionary>?
        guard IOPMCopyAssertionsByProcess(&copied) == kIOReturnSuccess,
              let held = copied?.takeRetainedValue() as? [NSNumber: [[String: Any]]] else { return [] }
        let displayTypes: Set<String> = ["PreventUserIdleDisplaySleep", "NoDisplaySleepAssertion"]
        return held.compactMap { pid, assertions in
            guard assertions.contains(where: { displayTypes.contains($0["AssertType"] as? String ?? "") }) else { return nil }
            var name = [CChar](repeating: 0, count: 256)
            proc_name(pid.int32Value, &name, UInt32(name.count))
            return String(cString: name)
        }
    }
}

#if DIRECT_DOWNLOAD
/// Sparkle user driver that lets the navigation rail's pill announce scheduled
/// updates, and that refuses to show a resumed update the feed has since
/// superseded, while every other interaction stays with
/// `SPUStandardUserDriver`.
///
/// Every protocol method forwards to the standard driver except
/// `showUpdateFound`, which applies `AppUpdateOfferPolicy`:
///
/// - A resumed offer (downloaded or installing) is first checked against the
///   feed through `newestPublishedVersion`. A stale one is reported through
///   `onStaleResumedUpdate` and answered `.skip`, which makes Sparkle drop it
///   and end the session; `AppUpdateController` then starts the check that
///   finds the newer build.
/// - When the pill owns the offer, `onPillOwnedUpdate` records it and the
///   reply is `.dismiss`, so no session lingers. Sparkle's delegate still
///   hears that dismissal through `updater(_:userDidMake:forUpdate:state:)`;
///   the controller tells it apart from a real "Remind Me Later" by the build
///   it just recorded.
/// - When nobody is at the Mac and `mayInstallUnattended` agrees, that same
///   offer is answered `.install` instead, and the steps that follow draw
///   nothing. If the learner comes back before the restart, the installed
///   build waits behind the pill's Restart (or the next quit); if they ask to
///   see the update, the standard driver takes over at the step it is at.
/// - Otherwise the standard driver shows its dialog.
@MainActor
final class AppUpdateUserDriver: NSObject, SPUUserDriver {
    private let standardDriver: SPUStandardUserDriver
    /// Fires on the main thread with the update the pill is about to show and
    /// its stage, before Sparkle is told the offer was dismissed.
    var onPillOwnedUpdate: ((SUAppcastItem, AppUpdateOfferPolicy.Stage) -> Void)?
    /// Fires on the main thread with a resumed update the feed has superseded,
    /// the newer build's version, and the check's state, before Sparkle is told
    /// to skip it.
    var onStaleResumedUpdate: ((SUAppcastItem, String, SPUUserUpdateState) -> Void)?
    /// Reads the feed and reports the newest installable build, or nil when
    /// the feed cannot be read. Called on the main thread; must complete on it.
    var newestPublishedVersion: (@escaping (String?) -> Void) -> Void = { completion in completion(nil) }
    /// Whether the icon strip, whose footer holds the update pill, is on
    /// screen: always, because the sidebar toggle does not fold it. Injected
    /// so tests and previews can drive the rule.
    var isRailVisible: () -> Bool = { true }

    /// Whether this build may install now with nobody there. Asked when a
    /// check finds it, and again just before the restart.
    var mayInstallUnattended: (_ build: String) -> Bool = { _ in false }
    /// Lets assistants' running calls finish and holds new ones, just before
    /// an unattended restart. False when they took too long: no restart now.
    var makeWayForRestart: @MainActor () async -> Bool = { true }
    /// The restart that way was made for is not coming after all.
    var onRestartCalledOff: () -> Void = {}
    /// The unattended install of this build is about to quit the app. True when
    /// the app quits and opens again by itself, behind the app in front:
    /// Sparkle would bring it to the front.
    var onUnattendedRestart: ((_ build: String) -> Bool)?
    /// An unattended install ended in an error, which nobody was shown.
    var onUnattendedFailure: ((_ build: String, Error) -> Void)?
    /// The build installing with nothing on screen, if one is.
    private(set) var unattendedBuild: String?
    /// The steps not drawn, to draw them after all in `showUpdateInFocus`.
    private var undrawnSteps: [() -> Void] = []
    /// What the undrawn download has received so far.
    private var undrawnBytes: UInt64 = 0

    /// Builds discarded as stale this session, with how often. See
    /// `AppUpdateOfferPolicy.maximumDiscardsPerBuild`.
    private var discards: [String: Int] = [:]

    init(hostBundle: Bundle, delegate: SPUStandardUserDriverDelegate?) {
        standardDriver = SPUStandardUserDriver(hostBundle: hostBundle, delegate: delegate)
        super.init()
    }

    nonisolated static func stage(for state: SPUUserUpdateState) -> AppUpdateOfferPolicy.Stage {
        switch state.stage {
        case .notDownloaded:
            return .notDownloaded
        case .downloaded:
            return .downloaded
        case .installing:
            return .installing
        @unknown default:
            return .installing
        }
    }

    // MARK: SPUUserDriver

    func show(_ request: SPUUpdatePermissionRequest, reply: @escaping (SUUpdatePermissionResponse) -> Void) {
        standardDriver.show(request, reply: reply)
    }

    func showUserInitiatedUpdateCheck(cancellation: @escaping () -> Void) {
        standardDriver.showUserInitiatedUpdateCheck(cancellation: cancellation)
    }

    func showUpdateFound(
        with appcastItem: SUAppcastItem,
        state: SPUUserUpdateState,
        reply: @escaping (SPUUserUpdateChoice) -> Void
    ) {
        let stage = Self.stage(for: state)
        let build = appcastItem.versionString
        guard AppUpdateOfferPolicy.needsFreshnessCheck(stage: stage, isInformationOnly: appcastItem.isInformationOnlyUpdate),
              discards[build, default: 0] < AppUpdateOfferPolicy.maximumDiscardsPerBuild else {
            present(appcastItem, stage: stage, state: state, reply: reply)
            return
        }
        // Sparkle resumed this build without reading the feed. Read it, and
        // only then decide whether this is still the update to offer.
        newestPublishedVersion { [weak self] newest in
            guard let self else {
                reply(.dismiss)
                return
            }
            if AppUpdateOfferPolicy.resumedOfferIsStale(resumedVersion: build, newestPublished: newest), let newest {
                self.discards[build, default: 0] += 1
                self.onStaleResumedUpdate?(appcastItem, newest, state)
                // Skip removes a downloaded archive or cancels a waiting
                // installer, then ends the session. It also marks this build
                // skipped for background checks, which only ever hides a build
                // older than the one the feed now carries.
                reply(.skip)
            } else {
                self.present(appcastItem, stage: stage, state: state, reply: reply)
            }
        }
    }

    private func present(
        _ appcastItem: SUAppcastItem,
        stage: AppUpdateOfferPolicy.Stage,
        state: SPUUserUpdateState,
        reply: @escaping (SPUUserUpdateChoice) -> Void
    ) {
        let pillOwnsOffer = AppUpdateOfferPolicy.pillOwnsOffer(
            userInitiated: state.userInitiated,
            isInformationOnly: appcastItem.isInformationOnlyUpdate,
            railVisible: isRailVisible()
        )
        guard pillOwnsOffer else {
            standardDriver.showUpdateFound(with: appcastItem, state: state, reply: reply)
            return
        }
        let build = appcastItem.versionString
        if mayInstallUnattended(build) {
            endUnattendedInstall()
            unattendedBuild = build
            guard stage == .installing else {
                reply(.install)
                return
            }
            // A staged build has no step left between this answer and the quit.
            restartUnattended(into: build, reply: reply) { [standardDriver] in
                standardDriver.showUpdateFound(with: appcastItem, state: state, reply: reply)
            } otherwise: { [weak self] in
                self?.onPillOwnedUpdate?(appcastItem, stage)
            }
            return
        }
        onPillOwnedUpdate?(appcastItem, stage)
        reply(.dismiss)
    }

    /// The last step of an unattended install: makes way for the restart, looks
    /// once more whether nobody is there, and answers Sparkle. `show` draws
    /// this step if the learner asks for the update meanwhile, and then Sparkle
    /// gets its answer from them; `otherwise` runs when it does not restart.
    private func restartUnattended(
        into build: String,
        reply: @escaping (SPUUserUpdateChoice) -> Void,
        show: @escaping () -> Void,
        otherwise: @escaping () -> Void = {}
    ) {
        undrawnSteps.append(show)
        Task { @MainActor in
            let isClear = await makeWayForRestart()
            guard unattendedBuild == build else {
                if isClear { onRestartCalledOff() }
                return
            }
            if isClear, mayInstallUnattended(build) {
                if onUnattendedRestart?(build) == true {
                    // Dismissed, the installer waits for the app to quit, puts
                    // the new build in place and opens nothing.
                    endUnattendedInstall()
                    reply(.dismiss)
                } else {
                    reply(.install)
                }
                return
            }
            // Someone is back, or something started meanwhile. Dismissing
            // leaves the installer waiting: the pill says Restart, the next
            // quit installs it, and the next quiet moment tries again.
            if isClear { onRestartCalledOff() }
            endUnattendedInstall()
            otherwise()
            reply(.dismiss)
        }
    }

    /// Draws a step of an install, or keeps it while the install is unattended.
    private func draw(_ step: @escaping () -> Void) {
        if unattendedBuild == nil {
            step()
        } else {
            undrawnSteps.append(step)
        }
    }

    private func endUnattendedInstall() {
        unattendedBuild = nil
        undrawnSteps = []
        undrawnBytes = 0
    }

    func showUpdateReleaseNotes(with downloadData: SPUDownloadData) {
        guard unattendedBuild == nil else { return }
        standardDriver.showUpdateReleaseNotes(with: downloadData)
    }

    func showUpdateReleaseNotesFailedToDownloadWithError(_ error: Error) {
        guard unattendedBuild == nil else { return }
        standardDriver.showUpdateReleaseNotesFailedToDownloadWithError(error)
    }

    func showUpdateNotFoundWithError(_ error: Error, acknowledgement: @escaping () -> Void) {
        showOutsideTheMainQueue { [standardDriver] in
            standardDriver.showUpdateNotFoundWithError(error, acknowledgement: acknowledgement)
        }
    }

    func showUpdaterError(_ error: Error, acknowledgement: @escaping () -> Void) {
        if let build = unattendedBuild {
            endUnattendedInstall()
            onUnattendedFailure?(build, error)
            acknowledgement()
            return
        }
        showOutsideTheMainQueue { [standardDriver] in
            standardDriver.showUpdaterError(error, acknowledgement: acknowledgement)
        }
    }

    /// Shows one of the standard driver's alerts from the main run loop
    /// rather than from the main-queue block Sparkle calls this driver in.
    /// Those alerts are `NSAlert.runModal()`, which from a main-queue block
    /// holds back every `@MainActor` task in the app until it is answered
    /// (`AppModal`): "You're up to date" left on screen stopped sync, imports
    /// and scheduled work for as long as it stayed there.
    private func showOutsideTheMainQueue(_ show: @escaping @MainActor () -> Void) {
        AppModal.onMainRunLoop(show)
    }

    func showDownloadInitiated(cancellation: @escaping () -> Void) {
        draw { [standardDriver] in standardDriver.showDownloadInitiated(cancellation: cancellation) }
    }

    func showDownloadDidReceiveExpectedContentLength(_ expectedContentLength: UInt64) {
        draw { [standardDriver] in standardDriver.showDownloadDidReceiveExpectedContentLength(expectedContentLength) }
    }

    func showDownloadDidReceiveData(ofLength length: UInt64) {
        guard unattendedBuild == nil else {
            undrawnBytes += length
            return
        }
        standardDriver.showDownloadDidReceiveData(ofLength: length)
    }

    func showDownloadDidStartExtractingUpdate() {
        // The download is over; its steps are not worth drawing any more.
        undrawnSteps = []
        undrawnBytes = 0
        draw { [standardDriver] in standardDriver.showDownloadDidStartExtractingUpdate() }
    }

    func showExtractionReceivedProgress(_ progress: Double) {
        guard unattendedBuild == nil else { return }
        standardDriver.showExtractionReceivedProgress(progress)
    }

    func showReady(toInstallAndRelaunch reply: @escaping (SPUUserUpdateChoice) -> Void) {
        if let build = unattendedBuild {
            guard mayInstallUnattended(build) else {
                endUnattendedInstall()
                reply(.dismiss)
                return
            }
            restartUnattended(into: build, reply: reply) { [standardDriver] in
                standardDriver.showReady(toInstallAndRelaunch: reply)
            }
            return
        }
        standardDriver.showReady(toInstallAndRelaunch: reply)
    }

    func showInstallingUpdate(withApplicationTerminated applicationTerminated: Bool, retryTerminatingApplication: @escaping () -> Void) {
        draw { [standardDriver] in
            standardDriver.showInstallingUpdate(
                withApplicationTerminated: applicationTerminated,
                retryTerminatingApplication: retryTerminatingApplication
            )
        }
    }

    func showUpdateInstalledAndRelaunched(_ relaunched: Bool, acknowledgement: @escaping () -> Void) {
        standardDriver.showUpdateInstalledAndRelaunched(relaunched, acknowledgement: acknowledgement)
    }

    func dismissUpdateInstallation() {
        endUnattendedInstall()
        standardDriver.dismissUpdateInstallation()
    }

    func showUpdateInFocus() {
        if unattendedBuild != nil {
            // The learner asked for the update while it was installing by
            // itself: from here on it is an ordinary one, with its window.
            let steps = undrawnSteps
            let bytes = undrawnBytes
            endUnattendedInstall()
            for step in steps { step() }
            if bytes > 0 { standardDriver.showDownloadDidReceiveData(ofLength: bytes) }
        }
        standardDriver.showUpdateInFocus()
    }
}
#endif
