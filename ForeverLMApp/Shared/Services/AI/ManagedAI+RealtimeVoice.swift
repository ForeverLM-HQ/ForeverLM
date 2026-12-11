import Foundation
import os

private let realtimeVoiceUsageLogger = Logger(subsystem: "com.foreverlm", category: "RealtimeVoiceUsage")

extension ManagedAI {
    /// What a voice call is placed with: the learner's own OpenAI key and the
    /// model. The key is already on this device and is OpenAI's to bill, so
    /// the call is placed with it directly (`RealtimeVoiceSession.connect`),
    /// session and offer in one request, with no client secret minted first:
    /// that was a whole round trip, carrying the whole session, before the
    /// call could even be offered.
    struct RealtimeVoiceCall: Sendable {
        let apiKey: String
        let model: String
    }

    // MARK: - The learner's own OpenAI key for voice mode

    /// The learner may run voice mode on their own OpenAI API key (product
    /// owner, 2026-11-08: "let people put their own openai key for the voice
    /// mode"). With one stored, every voice session is opened straight with
    /// OpenAI on it: the key never reaches ForeverLM's server, OpenAI bills the
    /// learner. Without one, voice mode is off (product owner, 2026-11-15:
    /// realtime voice requires the learner's own OpenAI key). The key sits in iCloud Keychain, so the Mac and the iPhone share
    /// it, like the OpenRouter key.
    static let ownOpenAIVoiceKeysURL = URL(string: "https://platform.openai.com/api-keys")!

    /// OpenAI's help page on the monthly API credits an eligible ChatGPT
    /// subscription (Pro, Business) brings, claimed in OpenAI's billing
    /// settings (product owner, 2026-11-14: "a link to how people get a
    /// certain number of api credits for free ... when they have a
    /// subscription already").
    static let openAISubscriberCreditsURL = URL(string: "https://help.openai.com/en/articles/20001626-api-credits-benefit-for-eligible-chatgpt-subscriptions")!

    private static let ownOpenAIVoiceKeyLock = AppLock()
    /// `nil` until read this launch; then the answer, which every write keeps.
    nonisolated(unsafe) private static var ownOpenAIVoiceKeyCache: String??

    #if DEBUG
    /// Pins the voice key for a unit test; `.some(nil)` pins "no key".
    nonisolated(unsafe) static var ownOpenAIVoiceKeyOverrideForTesting: String??
    #endif

    /// The learner's own OpenAI key for voice mode, or nil.
    static var ownOpenAIVoiceKey: String? {
        #if DEBUG
        if let override = ownOpenAIVoiceKeyOverrideForTesting { return override }
        #endif
        return ownOpenAIVoiceKeyLock.withLock {
            if let cached = ownOpenAIVoiceKeyCache { return cached }
            let loaded = KeychainService.load(.ownOpenAIVoiceKey)?
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let key = (loaded?.isEmpty ?? true) ? nil : loaded
            ownOpenAIVoiceKeyCache = .some(key)
            return key
        }
    }

    /// The key's last four characters, for a row that names it.
    static var ownOpenAIVoiceKeySuffix: String? {
        ownOpenAIVoiceKey.map { String($0.suffix(4)) }
    }

    /// Stores, replaces, or (nil or empty) removes the voice key.
    static func setOwnOpenAIVoiceKey(_ rawKey: String?) {
        let key = rawKey?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        ownOpenAIVoiceKeyLock.withLock {
            if key.isEmpty {
                KeychainService.delete(.ownOpenAIVoiceKey)
                ownOpenAIVoiceKeyCache = .some(nil)
            } else {
                KeychainService.save(key, for: .ownOpenAIVoiceKey)
                ownOpenAIVoiceKeyCache = .some(key)
            }
        }
        NotificationCenter.default.post(name: .managedAIOwnKeyDidChange, object: nil)
    }

    /// Drops the in-memory copy, for a key synced in from another device.
    static func reloadOwnOpenAIVoiceKey() {
        ownOpenAIVoiceKeyLock.withLock { ownOpenAIVoiceKeyCache = nil }
    }

    /// Asks OpenAI whether it accepts `key` before it is stored: listing the
    /// models spends nothing and answers 401 for a key OpenAI does not know.
    /// Throws when OpenAI cannot be asked at all.
    static func checkOwnOpenAIVoiceKey(_ key: String, session: URLSession = .shared) async throws -> OwnKeyCheck {
        var request = URLRequest(url: URL(string: "https://api.openai.com/v1/models")!)
        request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        request.timeoutInterval = 15
        let (_, response) = try await session.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard let result = ownOpenAIVoiceKeyCheckResult(statusCode: status) else {
            throw OwnKeyCheckError(message: "OpenAI answered \(status) when asked about the key. Try again in a moment.")
        }
        return result
    }

    /// The status-code half of `checkOwnOpenAIVoiceKey`. Nil for an answer
    /// that says nothing about the key (a 5xx, a 429).
    static func ownOpenAIVoiceKeyCheckResult(statusCode: Int) -> OwnKeyCheck? {
        switch statusCode {
        case 200..<300: return .accepted
        case 401, 403: return .rejected("OpenAI didn't accept this key. Check that you copied all of it.")
        default: return nil
        }
    }

    /// The session as `POST /v1/realtime/calls` takes it: the app's session
    /// (`OpenAIRealtimeWire.sessionConfiguration`) under type and model.
    static func realtimeCallSession(model: String, session: [String: Any]) -> [String: Any] {
        var configured = session
        configured["type"] = "realtime"
        configured["model"] = model
        return configured
    }

    /// The key and model a voice call is placed with. Voice mode runs on the
    /// learner's own OpenAI key alone (product owner, 2026-11-15: realtime
    /// voice requires the learner's own OpenAI key); ForeverLM's server places
    /// nothing and sees nothing.
    static func realtimeVoiceCall(model: String = RealtimeVoiceDefaults.model) throws -> RealtimeVoiceCall {
        guard let ownKey = ownOpenAIVoiceKey else {
            throw ServiceError(
                code: "no_openai_key",
                message: "Voice mode runs on your own OpenAI key. Add it in Settings, then try again."
            )
        }
        return RealtimeVoiceCall(apiKey: ownKey, model: model)
    }

    /// What OpenAI refusing to place a call means to the learner. A refused
    /// key is the one they can fix, in Settings.
    static func realtimeCallRefusal(status: Int, detail: String?) -> ServiceError {
        if status == 401 || status == 403 {
            return ServiceError(
                code: "own_openai_key_rejected",
                message: "OpenAI didn't accept your OpenAI key for voice mode. Replace or remove it in Settings, under API keys."
            )
        }
        return ServiceError(
            code: "upstream_error",
            message: "OpenAI couldn't start a voice session on your key (HTTP \(status))." + (detail.map { " \($0)" } ?? "")
        )
    }

    /// Keeps one reply's tokens in the Mac's own usage ledger as an own-key
    /// call at OpenAI's list price. The iPhone keeps no local ledger, and
    /// OpenAI's usage page has the rest. Fire and forget: a conversation never
    /// waits on its bookkeeping.
    static func reportRealtimeVoiceUsage(
        _ usage: RealtimeVoiceUsage,
        model: String,
        sourceTitle: String?,
        activityID: String,
        paidByOwnKey: Bool = true
    ) {
        #if os(macOS)
        recordOwnKeyRealtimeVoiceUsage(usage, model: model, sourceTitle: sourceTitle, activityID: activityID)
        #endif
    }
}

extension RealtimeVoiceUsage {
    /// OpenAI's list price per 1M tokens for the voice models, the proxy's
    /// `REALTIME_VOICE_RATES` (workers/ai-proxy, checked 2026-11-07). Nil for a
    /// model not listed.
    static let listRatesPerMillion: [String: (textIn: Double, cachedTextIn: Double, textOut: Double, audioIn: Double, cachedAudioIn: Double, audioOut: Double)] = [
        "gpt-realtime-2.1": (4, 0.4, 24, 32, 0.4, 64),
        "gpt-realtime-2.1-mini": (0.6, 0.06, 2.4, 10, 0.3, 20),
    ]

    /// What this reply costs at OpenAI's list price, in dollars.
    func listCostUSD(model: String) -> Double? {
        guard let rates = Self.listRatesPerMillion[model] else { return nil }
        let micro = Double(textInputTokens) * rates.textIn
            + Double(cachedTextInputTokens) * rates.cachedTextIn
            + Double(audioInputTokens) * rates.audioIn
            + Double(cachedAudioInputTokens) * rates.cachedAudioIn
            + Double(textOutputTokens) * rates.textOut
            + Double(audioOutputTokens) * rates.audioOut
        return micro / 1_000_000
    }
}

#if os(macOS)
extension ManagedAI {
    /// One reply on the learner's own OpenAI key, kept in this Mac's usage
    /// ledger as an own-key call, priced at OpenAI's list price.
    fileprivate static func recordOwnKeyRealtimeVoiceUsage(
        _ usage: RealtimeVoiceUsage,
        model: String,
        sourceTitle: String?,
        activityID: String
    ) {
        var report = AIUsageReport(
            inputTokens: usage.textInputTokens + usage.audioInputTokens + usage.cachedTextInputTokens + usage.cachedAudioInputTokens,
            outputTokens: usage.textOutputTokens + usage.audioOutputTokens
        )
        report.cachedInputTokens = usage.cachedTextInputTokens + usage.cachedAudioInputTokens
        report.audioInputTokens = usage.audioInputTokens + usage.cachedAudioInputTokens
        report.audioOutputTokens = usage.audioOutputTokens
        if let cost = usage.listCostUSD(model: model) {
            report.providerReportedCost = cost
            report.currency = "USD"
        }
        Task.detached(priority: .utility) {
            do {
                try await AIUsageTracker.shared.record(
                    provider: "OpenAI",
                    model: model,
                    operation: "realtime_voice",
                    report: report,
                    eventID: "rt-own:\(usage.responseID)",
                    task: "realtime_voice",
                    activityID: activityID,
                    subjectTitle: sourceTitle,
                    ownKey: true
                )
            } catch {
                realtimeVoiceUsageLogger.error("Recording the realtime voice usage failed: \(error.localizedDescription, privacy: .public)")
            }
        }
    }
}
#endif

/// Any JSON value, so the session dictionary rides in a typed request body. It
/// is read back from `JSONSerialization`'s text, so every number and flag is
/// exactly what JSON says (a Bool is never a 0 or 1 in disguise).
enum RealtimeSessionJSON: Codable, Equatable {
    case null
    case bool(Bool)
    case integer(Int)
    case number(Double)
    case string(String)
    case array([RealtimeSessionJSON])
    case object([String: RealtimeSessionJSON])

    init(_ object: [String: Any]) throws {
        let data = try JSONSerialization.data(withJSONObject: object)
        self = try JSONDecoder().decode(RealtimeSessionJSON.self, from: data)
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            self = .null
        } else if let value = try? container.decode(Bool.self) {
            self = .bool(value)
        } else if let value = try? container.decode(Int.self) {
            self = .integer(value)
        } else if let value = try? container.decode(Double.self) {
            self = .number(value)
        } else if let value = try? container.decode(String.self) {
            self = .string(value)
        } else if let value = try? container.decode([RealtimeSessionJSON].self) {
            self = .array(value)
        } else {
            self = .object(try container.decode([String: RealtimeSessionJSON].self))
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .null: try container.encodeNil()
        case .bool(let value): try container.encode(value)
        case .integer(let value): try container.encode(value)
        case .number(let value): try container.encode(value)
        case .string(let value): try container.encode(value)
        case .array(let value): try container.encode(value)
        case .object(let value): try container.encode(value)
        }
    }
}
