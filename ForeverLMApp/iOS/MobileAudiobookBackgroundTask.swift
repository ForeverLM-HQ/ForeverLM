// Keeps audiobooks being made while the phone is locked.

import BackgroundTasks
import Foundation
import OSLog
import UIKit

/// The system's continued processing task for Generate Audiobook (iOS 26).
///
/// A book takes many minutes of requests, and iOS suspends an app within
/// seconds of the phone being locked: a book started on a walk made one
/// chapter in two hours. This task is iOS's way to finish work a person
/// started and can see the progress of. While it runs, the app keeps its
/// network, and the system shows the books' progress with its own Stop.
///
/// One task covers every book being made. When the system refuses or ends it,
/// nothing is lost: the books go on while the app is open and pick up from
/// their finished parts when it is opened again.
@available(iOS 26.0, *)
@MainActor
final class MobileAudiobookBackgroundTask {
    static let shared = MobileAudiobookBackgroundTask()

    /// Matches `com.foreverlm.audiobook.*` in Info.plist. Every request has an
    /// identifier of its own, since the system ends an app that registers one
    /// twice.
    private static let identifierPrefix = "com.foreverlm.audiobook."
    private static let progressUnits: Int64 = 10_000
    private static let logger = Logger(subsystem: "com.foreverlm.mobile", category: "AudiobookBackgroundTask")

    private var task: BGContinuedProcessingTask?
    /// The request that is queued or running.
    private var identifier: String?
    private var summary: MobileAudiobookGeneration.Summary?
    /// Set when the system refused the task or ended it (its Stop, or the
    /// phone needing the resources), so it is not asked again until the
    /// learner is next back in the app.
    private var isHeld = false

    var isRunning: Bool { task != nil }

    func allowStart() {
        isHeld = false
    }

    /// Shows where the books stand, asking for the task first when there is none.
    func report(_ summary: MobileAudiobookGeneration.Summary) {
        guard summary != self.summary || identifier == nil else { return }
        self.summary = summary
        if identifier == nil {
            start(summary)
        } else {
            show(summary)
        }
    }

    /// Every book is finished or stopped.
    func finish() {
        if let task {
            task.progress.completedUnitCount = Self.progressUnits
            task.setTaskCompleted(success: true)
        } else if let identifier {
            BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: identifier)
        }
        task = nil
        identifier = nil
        summary = nil
    }

    private func start(_ summary: MobileAudiobookGeneration.Summary) {
        // The system takes these requests only from the app on screen.
        guard !isHeld, UIApplication.shared.applicationState == .active else { return }
        let identifier = Self.identifierPrefix + UUID().uuidString
        let isRegistered = BGTaskScheduler.shared.register(
            forTaskWithIdentifier: identifier,
            using: .main
        ) { task in
            MainActor.assumeIsolated {
                MobileAudiobookBackgroundTask.shared.run(task, identifier: identifier)
            }
        }
        guard isRegistered else {
            isHeld = true
            Self.logger.error("The audiobook background task is not permitted by Info.plist")
            return
        }
        self.identifier = identifier
        let title = summary.title
        let detail = summary.detail
        // Off the main thread, as the scheduler asks.
        Task.detached(priority: .userInitiated) {
            let request = BGContinuedProcessingTaskRequest(identifier: identifier, title: title, subtitle: detail)
            do {
                if #available(iOS 27.0, *) {
                    try await BGTaskScheduler.shared.submitTaskRequest(request)
                } else {
                    try BGTaskScheduler.shared.submit(request)
                }
            } catch {
                await MobileAudiobookBackgroundTask.shared.refused(identifier: identifier, error: error)
            }
        }
    }

    private func refused(identifier: String, error: Error) {
        guard self.identifier == identifier, task == nil else { return }
        self.identifier = nil
        isHeld = true
        Self.logger.error("The audiobook background task was refused: \(error.localizedDescription, privacy: .public)")
    }

    private func run(_ launched: BGTask, identifier: String) {
        guard self.identifier == identifier, let task = launched as? BGContinuedProcessingTask else {
            // The books were finished or stopped before the system got to it.
            launched.setTaskCompleted(success: true)
            return
        }
        self.task = task
        task.expirationHandler = {
            Task { @MainActor in
                MobileAudiobookBackgroundTask.shared.expired(identifier: identifier)
            }
        }
        task.progress.totalUnitCount = Self.progressUnits
        if let summary { show(summary) }
    }

    private func expired(identifier: String) {
        guard self.identifier == identifier else { return }
        isHeld = true
        task?.setTaskCompleted(success: false)
        task = nil
        self.identifier = nil
    }

    private func show(_ summary: MobileAudiobookGeneration.Summary) {
        guard let task else { return }
        task.progress.completedUnitCount = Int64(summary.fractionCompleted * Double(Self.progressUnits))
        if task.title != summary.title || task.subtitle != summary.detail {
            task.updateTitle(summary.title, subtitle: summary.detail)
        }
    }
}
