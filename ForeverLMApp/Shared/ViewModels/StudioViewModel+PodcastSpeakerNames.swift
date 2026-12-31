import Foundation
import OSLog

struct PodcastSpeakerNamingDrainResult: Sendable {
    /// Episodes whose transcript now shows a name where a number stood.
    var namedSourceIDs: [String] = []
    /// Episodes looked at to an answer, named or not.
    var settledCount = 0
    var remainingCount = 0
    var errorMessage: String?
}

/// Names the speakers an episode's formatting pass left as numbers.
///
/// Formatting asks for the names once, along with everything else, and carries
/// on when that request fails. The episode then waits here and is asked about
/// again, with more to go on: where each voice is first heard and who spoke
/// just before, and who speaks in the show's other episodes. A name that
/// neither the episode nor its show ever says is not used, and whoever stays
/// unclear stays a number.
@MainActor
final class PodcastSpeakerNamingService {
    static let maxCandidatesPerDrain = 3

    typealias Asker = @Sendable (
        _ candidate: PodcastSpeakerNamingCandidate,
        _ question: String,
        _ config: AITaskConfig
    ) async throws -> String

    struct UnreadableAnswer: LocalizedError {
        var errorDescription: String? { "The model's answer was not a list of speaker names." }
    }

    private let storage: StorageService
    private let config: @MainActor () -> AITaskConfig?
    private let ask: Asker
    private let runsPaidCleanup: Bool
    private let log = Logger(subsystem: "com.foreverlm", category: "PodcastSpeakerNaming")
    private var isDraining = false
    private var hasRemovedNextAsSpeaker = false

    init(
        storage: StorageService,
        aiService: AIService,
        runsPaidCleanup: Bool = PaidSourceCleanupPolicy.runsPaidCleanup,
        config: @escaping @MainActor () -> AITaskConfig? = {
            KeychainService.resolveConfig(for: .podcastSpeakerIdentification)
        },
        ask: Asker? = nil
    ) {
        self.storage = storage
        self.config = config
        self.runsPaidCleanup = runsPaidCleanup
        self.ask = ask ?? { candidate, question, config in
            try await AIBackgroundRetry.run(config: config) { config in
                try await aiService.call(
                    config: config,
                    system: Prompts.podcastSpeakerNaming,
                    user: question,
                    maxTokens: 4_000,
                    temperature: 0,
                    sourceTitle: StudioViewModel.transcriptLedgerTitle(candidate.title, candidate.showName),
                    subjectID: candidate.sourceID,
                    subjectType: "podcast_episode"
                )
            }
        }
    }

    /// One batch. Nothing is asked without a model chosen for the task.
    func drain() async -> PodcastSpeakerNamingDrainResult {
        var result = PodcastSpeakerNamingDrainResult()
        guard !isDraining, runsPaidCleanup, let config = config() else { return result }
        isDraining = true
        defer { isDraining = false }

        do {
            let limit = Self.maxCandidatesPerDrain
            let candidates = try await storage.performStoreWork {
                try $0.podcastSpeakerNamingCandidates(limit: limit)
            }
            let storage = storage
            let ask = ask
            let log = log
            await withTaskGroup(of: (PodcastSpeakerNamingCandidate, Result<Bool, Error>).self) { group in
                for candidate in candidates {
                    group.addTask {
                        do {
                            let changed = try await Self.name(candidate, config: config, storage: storage, ask: ask, log: log)
                            return (candidate, .success(changed))
                        } catch {
                            return (candidate, .failure(error))
                        }
                    }
                }
                for await (candidate, outcome) in group {
                    switch outcome {
                    case .success(let changed):
                        result.settledCount += 1
                        if changed { result.namedSourceIDs.append(candidate.sourceID) }
                    case .failure(let error):
                        // Stopped, not failed: it waits as it was.
                        if AITransientErrorClassifier.isCancellation(error) { continue }
                        result.errorMessage = result.errorMessage ?? "\(candidate.title): \(error.localizedDescription)"
                        await recordFailure(of: candidate, error)
                    }
                }
            }
            result.remainingCount = try await storage.performStoreWork { try $0.podcastSpeakerNamingQueueCount() }
        } catch {
            result.errorMessage = error.localizedDescription
        }
        return result
    }

    /// Takes "NEXT" out as a speaker of the episodes that have it, looked for
    /// once each time the app runs. No model is asked.
    func removeNextAsSpeaker() async -> Set<String> {
        guard !hasRemovedNextAsSpeaker else { return [] }
        hasRemovedNextAsSpeaker = true
        var changed: Set<String> = []
        do {
            for id in try await storage.performStoreWork({ try $0.podcastsWithNextAsSpeaker() }) {
                guard !Task.isCancelled else { break }
                if try await storage.removeNextAsSpeaker(sourceID: id) { changed.insert(id) }
            }
        } catch {
            log.error("Taking NEXT out as a speaker failed: \(error.localizedDescription, privacy: .public)")
        }
        return changed
    }

    static let removedLabelsInsideTurnsKey = "podcastTranscripts.removedLabelsInsideTurns"

    /// Puts the audio's speakers back where old formatting named another person
    /// inside their turn. Once on each Mac: formatting no longer does that. No
    /// model is asked.
    func removeLabelsInsideTurns(defaults: UserDefaults = .standard) async -> Set<String> {
        guard !defaults.bool(forKey: Self.removedLabelsInsideTurnsKey) else { return [] }
        var changed: Set<String> = []
        do {
            for id in try await storage.performStoreWork({ try $0.podcastsWithLabelsInsideTurns() }) {
                guard !Task.isCancelled else { return changed }
                if try await storage.removeLabelsInsideTurns(sourceID: id) { changed.insert(id) }
            }
            defaults.set(true, forKey: Self.removedLabelsInsideTurnsKey)
            log.notice("Speakers inside a turn corrected in \(changed.count) podcasts")
        } catch {
            log.error("Correcting speakers inside a turn failed: \(error.localizedDescription, privacy: .public)")
        }
        return changed
    }

    private func recordFailure(of candidate: PodcastSpeakerNamingCandidate, _ error: Error) async {
        let message = error.localizedDescription
        let transient = PodcastTranscriptCleanupService.isRetryableFailure(message)
        let wait = transient
            ? max(30 * 60, AITransientErrorClassifier.retryAfterSeconds(error) ?? 0)
            : KnowledgeStore.podcastSpeakerNamingRetryDelay(afterAttempt: candidate.attemptCount + 1)
        do {
            try await storage.performStoreWork {
                try $0.recordPodcastSpeakerNamingFailure(
                    sourceID: candidate.sourceID,
                    message: message,
                    consumesAttempt: !transient,
                    retryAfter: Date().addingTimeInterval(wait)
                )
            }
        } catch {
            log.error("Recording a speaker naming failure failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    /// Returns whether the transcript changed.
    nonisolated private static func name(
        _ candidate: PodcastSpeakerNamingCandidate,
        config: AITaskConfig,
        storage: StorageService,
        ask: Asker,
        log: Logger
    ) async throws -> Bool {
        let transcript = candidate.transcript
        let numbered = PodcastSpeakerNameInference.numberedSpeakers(in: transcript)
        guard !numbered.isEmpty else {
            try await storage.performStoreWork { try $0.settlePodcastSpeakerNaming(sourceID: candidate.sourceID) }
            return false
        }
        let usual = try await storage.performStoreWork {
            try $0.usualPodcastSpeakers(showName: candidate.showName, excluding: candidate.sourceID)
        }
        let answer = try await ask(candidate, question(about: candidate, numbered: numbered, usual: usual), config)
        guard let found = StudioViewModel.parsePodcastSpeakerNameMappingOffMain(
            answer, validSpeakerIDs: Set(numbered), transcript: transcript, log: log
        ) else { throw UnreadableAnswer() }

        let names = PodcastSpeakerNameInference.borneOut(
            found, title: candidate.title, showName: candidate.showName, transcript: transcript, usual: usual
        )
        let changed = try await storage.namePodcastSpeakers(
            sourceID: candidate.sourceID, names: names, expected: transcript
        )
        // A transcript that changed while the model read is looked at again.
        let stored = try await storage.performStoreWork { try $0.loadSourceContent(candidate.sourceID) }
        if changed || stored == transcript {
            try await storage.performStoreWork { try $0.settlePodcastSpeakerNaming(sourceID: candidate.sourceID) }
        }
        return changed
    }

    nonisolated static func question(
        about candidate: PodcastSpeakerNamingCandidate,
        numbered: [String],
        usual: [String]
    ) -> String {
        let question = StudioViewModel.podcastSpeakerInferenceUserMessageOffMain(
            speakerIDs: Set(numbered),
            episodeTitle: candidate.title,
            podcastName: candidate.showName,
            sourceURL: nil,
            podcastWebPageURL: nil,
            transcript: candidate.transcript,
            excerptLimit: 40_000
        )
        guard !usual.isEmpty else { return question }
        return "Speakers in the show's other episodes, most frequent first: \(usual.joined(separator: ", "))\n\n\(question)"
    }
}

extension StudioViewModel {
    /// Names queued episodes batch by batch, beside the other background work
    /// and within the daily background limit, until none is due.
    func runPodcastSpeakerNaming() async {
        let relabelled = await podcastSpeakerNamingService.removeNextAsSpeaker()
            .union(podcastSpeakerNamingService.removeLabelsInsideTurns())
        if !relabelled.isEmpty {
            await refreshLoadedSourcesAfterDerivedWrites(relabelled, rewrittenText: relabelled)
            kickSourceEmbeddingIndexing()
        }
        while !Task.isCancelled, await backgroundAISpendAllowed() {
            let result = await podcastSpeakerNamingService.drain()
            let named = Set(result.namedSourceIDs)
            if !named.isEmpty {
                await refreshLoadedSourcesAfterDerivedWrites(named, rewrittenText: named)
                kickSourceEmbeddingIndexing()
            }
            if let error = result.errorMessage {
                logger.error("Naming podcast speakers failed: \(error)")
            }
            guard result.settledCount > 0, result.remainingCount > 0 else { return }
        }
    }
}
