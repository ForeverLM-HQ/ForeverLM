import Foundation
import OSLog

/// A finished OpenRouter clip and its reported cost.
struct GeneratedVideoClip: Sendable {
    let data: Data
    let durationSeconds: Int
    /// The cost OpenRouter reported for the job.
    let costUSD: Double?
}

/// One text-to-video request through OpenRouter's video API, and the local
/// ledger row for what it cost.
///
/// Submit, poll and download on the learner's OpenRouter key. The caller
/// supplies the video model selected in Settings.
enum ManagedVideoGeneration {
    enum Failure: LocalizedError, Sendable {
        case notSignedIn
        case emptyPrompt
        case providerRejected(String)
        case generationFailed(String)
        case timedOut
        case noVideoReturned

        var errorDescription: String? {
            switch self {
            case .notSignedIn:
                return "Sign in with Apple to use ForeverLM AI."
            case .emptyPrompt:
                return "The video request had no prompt."
            case .providerRejected(let reason):
                return reason
            case .generationFailed(let reason):
                return reason
            case .timedOut:
                return "The video took too long to generate."
            case .noVideoReturned:
                return "The model returned no video."
            }
        }
    }

    private static let logger = Logger(subsystem: "com.foreverlm", category: "VideoGeneration")

    /// How the poll paces itself: quick at first, then every eight seconds,
    /// for at most this long — twice the slowest model's usual worst case.
    static let pollIntervals: [TimeInterval] = [4, 4, 4, 6, 6, 8]
    static let maximumWait: TimeInterval = 12 * 60

    /// Generates one clip and records its provider-reported cost locally.
    ///
    /// - Parameters:
    ///   - usageTask: the feature label the ledger files the charge under
    ///     (`explainer_video`), so Settings → AI activity can say what the money
    ///     bought.
    ///   - source: the library record the clip is for, when there is one.
    static func generateClip(
        prompt: String,
        model: VideoGenerationModel,
        resolution: VideoGenerationCatalog.Resolution,
        durationSeconds: Int? = nil,
        usageTask: String,
        source: AIUsageSource? = nil,
        resolveModel: (VideoGenerationModel) async throws -> VideoGenerationModel = VideoGenerationDirectory.resolve,
        send: (URLRequest) async throws -> (Data, URLResponse) = { try await URLSession.shared.foreverLMData(for: $0) }
    ) async throws -> GeneratedVideoClip {
        guard ManagedAI.isSignedIn else { throw Failure.notSignedIn }
        let trimmed = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw Failure.emptyPrompt }
        _ = try openRouterRequest(url: openRouterVideosURL)
        let resolved = try await resolveModel(model)
        let duration = durationSeconds ?? resolved.clipSeconds

        return try await AIUsageAttribution.$task.withValue(usageTask) {
            try await ManagedImageGeneration.withOptionalSource(source) {
                // Built inside the closure: the body is not Sendable.
                let body = requestBody(prompt: trimmed, model: resolved, resolution: resolution, durationSeconds: duration)
                return try await generateOnOpenRouter(body: body, model: resolved, durationSeconds: duration, send: send)
            }
        }
    }

    /// One OpenRouter video body, carrying only what `model` lists: the
    /// explainer's 16:9 (or the nearest ratio it offers), the resolution, the
    /// clip length, and sound for a model that takes `generate_audio`.
    static func requestBody(
        prompt: String,
        model: VideoGenerationModel,
        resolution: VideoGenerationCatalog.Resolution,
        durationSeconds: Int
    ) -> [String: Any] {
        var body: [String: Any] = [
            "model": model.id,
            "prompt": prompt,
            "duration": durationSeconds,
        ]
        if !model.resolutions.isEmpty { body["resolution"] = resolution.rawValue }
        if model.aspectRatios.contains(VideoGenerationCatalog.aspectRatio) {
            body["aspect_ratio"] = VideoGenerationCatalog.aspectRatio
        } else if let nearest = nearestRatio(to: VideoGenerationCatalog.aspectRatio, among: model.aspectRatios) {
            body["aspect_ratio"] = nearest
        }
        if model.takesGenerateAudio { body["generate_audio"] = true }
        return body
    }

    private static func nearestRatio(to wanted: String, among offered: [String]) -> String? {
        guard let target = ImageGenerationCatalog.Shape.ratio(wanted) else { return nil }
        return offered
            .compactMap { value in ImageGenerationCatalog.Shape.ratio(value).map { (value, abs(log($0) - log(target))) } }
            .min { $0.1 < $1.1 }?
            .0
    }

    // MARK: - OpenRouter, on the learner's own key

    static let openRouterVideosURL = OpenRouterAPI.videos

    /// Authorize each step afresh, including after a long-running poll.
    static func openRouterRequest(url: URL) throws -> URLRequest {
        var request = URLRequest(url: url)
        ManagedAI.rewrite(&request)
        if let error = ManagedAI.blockedRouteError(for: request.url) {
            throw error
        }
        return request
    }

    private struct OpenRouterJob: Decodable {
        struct Usage: Decodable { let cost: Double? }
        struct JobError: Decodable { let message: String? }
        let id: String
        let status: String
        let usage: Usage?
        let error: JobError?
    }

    /// OpenRouter's video jobs: submit, poll until `completed`, download. Every
    /// request is bound for openrouter.ai, which `ManagedAI.rewrite` sends
    /// straight there with the learner's key. The poll answer carries the billed cost.
    private static func generateOnOpenRouter(
        body: [String: Any],
        model: VideoGenerationModel,
        durationSeconds: Int,
        send: (URLRequest) async throws -> (Data, URLResponse)
    ) async throws -> GeneratedVideoClip {
        var submit = try openRouterRequest(url: openRouterVideosURL)
        submit.httpMethod = "POST"
        submit.timeoutInterval = 120
        submit.setValue("application/json", forHTTPHeaderField: "Content-Type")
        submit.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (submitted, submitResponse) = try await send(submit)
        try checkOpenRouter(submitResponse, data: submitted, what: "start the video")
        let job = try JSONDecoder().decode(OpenRouterJob.self, from: submitted)
        let jobURL = openRouterVideosURL.appendingPathComponent(job.id)

        let deadline = Date().addingTimeInterval(maximumWait)
        var step = 0
        var cost: Double?
        while true {
            try Task.checkCancellation()
            let interval = pollIntervals[min(step, pollIntervals.count - 1)]
            step += 1
            try await Task.sleep(for: .seconds(interval))
            var poll = try openRouterRequest(url: jobURL)
            poll.timeoutInterval = 60
            let (data, response) = try await send(poll)
            try checkOpenRouter(response, data: data, what: "report the video's progress")
            let status = try JSONDecoder().decode(OpenRouterJob.self, from: data)
            if status.status == "completed" {
                cost = status.usage?.cost
                break
            }
            if status.status == "failed" {
                throw Failure.generationFailed(status.error?.message ?? "OpenRouter could not generate the video.")
            }
            if Date() >= deadline { throw Failure.timedOut }
        }

        await recordUsage(cost: cost, model: model, durationSeconds: durationSeconds)

        var download = try openRouterRequest(url: jobURL.appendingPathComponent("content"))
        download.timeoutInterval = 300
        let (video, downloadResponse) = try await send(download)
        try checkOpenRouter(downloadResponse, data: video, what: "hand over the video")
        guard !video.isEmpty else { throw Failure.noVideoReturned }

        return GeneratedVideoClip(data: video, durationSeconds: durationSeconds, costUSD: cost)
    }

    private static func checkOpenRouter(_ response: URLResponse, data: Data, what: String) throws {
        guard let http = response as? HTTPURLResponse else {
            throw Failure.providerRejected("OpenRouter returned no HTTP response.")
        }
        guard (200..<300).contains(http.statusCode) else {
            let detail = AIProviderErrorText.fromResponseBody(data) ?? "HTTP \(http.statusCode)"
            logger.error("OpenRouter video refused (\(http.statusCode)) while asked to \(what, privacy: .public)")
            throw Failure.providerRejected("OpenRouter could not \(what): \(detail)")
        }
    }

    /// Once OpenRouter completes the job its cost is incurred, even if the download fails.
    private static func recordUsage(
        cost: Double?,
        model: VideoGenerationModel,
        durationSeconds: Int
    ) async {
        let report = AIUsageReport(
            durationSeconds: Double(durationSeconds),
            providerReportedCost: cost,
            currency: cost == nil ? nil : "USD"
        )
        do {
            try await AIUsageTracker.shared.record(
                provider: "OpenRouter",
                model: model.id,
                operation: "video_generation",
                report: report,
                task: AIUsageAttribution.task ?? GeneratedExplainerVideo.usageTask
            )
        } catch {
            logger.warning("Video clip usage was not recorded locally: \(error.localizedDescription, privacy: .public)")
        }
    }
}

