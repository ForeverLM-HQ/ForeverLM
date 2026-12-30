import Foundation

/// OpenAI's models on the learner's own OpenAI key, straight at OpenAI (product
/// owner, 2026-12-30: "anything openai has to be deducted from there", with the
/// key "saved outside of openrouter"). It is the key voice mode and Listen
/// already run on (`ManagedAI.ownOpenAIVoiceKey`). Without one, these models
/// run through OpenRouter like every other.
///
/// Every caller still builds an OpenRouter request and reads an
/// OpenRouter-shaped answer. `ManagedAI.rewrite` turns the request into
/// OpenAI's (`reroute`), and whoever reads the answer turns it back
/// (`chatCompletion(from:)`, `chatChunk(from:)`, `openRouterShaped`). Text goes
/// to the Responses API, since GPT-6 models take tools and reasoning together
/// only there. A call OpenAI refuses fails with OpenAI's reason: it is never
/// sent to OpenRouter instead.
enum OpenAIDirect {
    static let host = "api.openai.com"
    static let responsesURL = URL(string: "https://api.openai.com/v1/responses")!
    static let imagesURL = URL(string: "https://api.openai.com/v1/images/generations")!
    static let imageEditsURL = URL(string: "https://api.openai.com/v1/images/edits")!
    static let transcriptionsURL = URL(string: "https://api.openai.com/v1/audio/transcriptions")!

    /// The mark a stored usage block carries when OpenAI billed the call.
    static let billedByField = "billed_by"
    static let billedByOpenAI = "openai"

    // MARK: - Which calls

    /// OpenAI's own id for a model that runs on the learner's OpenAI key, or
    /// nil for a model that is not OpenAI's to serve, or with no key stored.
    static func modelID(forSlug slug: String) -> String? {
        guard ManagedAI.directOpenAIKey != nil,
              OpenRouterRoutePreference.labServingItsOwnModel(slug: slug) == "openai" else { return nil }
        return String(slug.dropFirst("openai/".count))
    }

    /// Points an OpenRouter chat or picture request for an OpenAI model at
    /// OpenAI, with the learner's key. False leaves the request untouched: a
    /// model of another maker, no key, or a task the learner set to run on
    /// another company's hosts or in one region.
    static func reroute(_ request: inout URLRequest) -> Bool {
        guard let url = request.url,
              url == OpenRouterAPI.chatCompletions || url == OpenRouterAPI.images,
              let key = ManagedAI.directOpenAIKey,
              let data = request.httpBody,
              let body = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let slug = body["model"] as? String,
              let model = modelID(forSlug: slug),
              !namesOtherHosts(body["provider"] as? [String: Any])
        else { return false }

        let payload: [String: Any]
        let target: URL
        if url == OpenRouterAPI.images {
            payload = imagePayload(from: body, model: model)
            target = payload["images"] == nil ? imagesURL : imageEditsURL
        } else {
            payload = responsesPayload(from: body, model: model)
            target = responsesURL
        }
        // Sorted, so OpenAI's prompt cache sees the same bytes every time.
        guard let encoded = try? JSONSerialization.data(withJSONObject: payload, options: [.sortedKeys]) else { return false }
        request.url = target
        request.httpBody = encoded
        request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        return true
    }

    private static func namesOtherHosts(_ routing: [String: Any]?) -> Bool {
        guard let routing else { return false }
        let hosts = (routing["only"] as? [String] ?? []) + (routing["order"] as? [String] ?? [])
        return hosts.contains { $0 != "openai" && !$0.hasPrefix("openai/") }
    }

    // MARK: - Text, out

    /// A chat-completions body as the Responses API takes it. OpenRouter's own
    /// fields (`provider`, `usage`, `plugins`, `session_id`) have OpenAI's
    /// counterpart or are left out.
    static func responsesPayload(from body: [String: Any], model: String) -> [String: Any] {
        var payload: [String: Any] = [
            "model": model,
            "input": (body["messages"] as? [[String: Any]] ?? []).flatMap(inputItems),
            // Nothing is kept at OpenAI for later calls: the app sends the
            // whole conversation each time.
            "store": false,
        ]
        if let limit = body["max_tokens"] as? Int { payload["max_output_tokens"] = max(16, limit) }
        if body["stream"] as? Bool == true { payload["stream"] = true }
        if let temperature = body["temperature"] { payload["temperature"] = temperature }
        if let session = body["session_id"] as? String { payload["prompt_cache_key"] = String(session.prefix(64)) }
        if let effort = (body["reasoning"] as? [String: Any])?["effort"] as? String ?? body["reasoning_effort"] as? String {
            var reasoning: [String: Any] = ["effort": effort]
            #if os(macOS)
            // The Mac's chat shows the thinking while the learner waits.
            if effort != "none", payload["stream"] != nil, !ReasoningSummaries.refused { reasoning["summary"] = "auto" }
            #endif
            payload["reasoning"] = reasoning
        }
        if let format = body["response_format"] as? [String: Any] {
            var text = (format["json_schema"] as? [String: Any]) ?? [:]
            text["type"] = format["type"]
            payload["text"] = ["format": text]
        }
        var tools = (body["tools"] as? [[String: Any]] ?? []).compactMap { tool -> [String: Any]? in
            guard var function = tool["function"] as? [String: Any] else { return nil }
            function["type"] = "function"
            // The Responses API reads schemas strictly unless told not to, and
            // the app's tools have optional arguments.
            if function["strict"] == nil { function["strict"] = false }
            return function
        }
        if (body["plugins"] as? [[String: Any]])?.contains(where: { $0["id"] as? String == "web" }) == true {
            tools.append(["type": "web_search"])
        }
        if !tools.isEmpty { payload["tools"] = tools }
        if let choice = body["tool_choice"] as? String {
            payload["tool_choice"] = choice
        } else if let choice = body["tool_choice"] as? [String: Any], let name = (choice["function"] as? [String: Any])?["name"] {
            payload["tool_choice"] = ["type": "function", "name": name]
        }
        if let tier = serviceTier(body["provider"] as? [String: Any]) { payload["service_tier"] = tier }
        return payload
    }

    /// OpenRouter names OpenAI's service tiers as endpoints ("openai/flex").
    private static func serviceTier(_ routing: [String: Any]?) -> String? {
        guard let tag = (routing?["order"] as? [String])?.first, tag.hasPrefix("openai/") else { return nil }
        let tier = String(tag.dropFirst("openai/".count))
        return tier == "fast" ? "priority" : tier
    }

    private static func inputItems(from message: [String: Any]) -> [[String: Any]] {
        let role = message["role"] as? String ?? "user"
        switch role {
        case "tool":
            return [[
                "type": "function_call_output",
                "call_id": message["tool_call_id"] as? String ?? "",
                "output": plainText(message["content"]),
            ]]
        case "assistant":
            var items: [[String: Any]] = []
            let text = plainText(message["content"])
            if !text.isEmpty { items.append(["role": "assistant", "content": text]) }
            for call in message["tool_calls"] as? [[String: Any]] ?? [] {
                let function = call["function"] as? [String: Any] ?? [:]
                items.append([
                    "type": "function_call",
                    "call_id": call["id"] as? String ?? "",
                    "name": function["name"] as? String ?? "",
                    "arguments": function["arguments"] as? String ?? "{}",
                ])
            }
            return items
        default:
            guard let parts = message["content"] as? [[String: Any]] else {
                return [["role": role, "content": message["content"] as? String ?? ""]]
            }
            let content = parts.compactMap { part -> [String: Any]? in
                if let text = part["text"] as? String { return ["type": "input_text", "text": text] }
                if let url = (part["image_url"] as? [String: Any])?["url"] as? String {
                    return ["type": "input_image", "image_url": url]
                }
                return nil
            }
            return [["role": role, "content": content]]
        }
    }

    private static func plainText(_ content: Any?) -> String {
        if let text = content as? String { return text }
        return (content as? [[String: Any]] ?? []).compactMap { $0["text"] as? String }.joined(separator: "\n")
    }

    // MARK: - Text, back

    /// A whole Responses answer as a chat completion. Anything else, an
    /// OpenRouter answer included, comes back as it was.
    static func chatCompletion(from json: [String: Any]) -> [String: Any] {
        guard json["object"] as? String == "response", let output = json["output"] as? [[String: Any]] else { return json }
        if json["status"] as? String == "failed" { return failure(json["error"]) }
        var text = ""
        var annotations: [[String: Any]] = []
        var calls: [[String: Any]] = []
        for item in output {
            switch item["type"] as? String {
            case "message":
                for part in item["content"] as? [[String: Any]] ?? [] {
                    text += part["text"] as? String ?? part["refusal"] as? String ?? ""
                    annotations += part["annotations"] as? [[String: Any]] ?? []
                }
            case "function_call":
                calls.append(toolCall(item, index: calls.count, arguments: item["arguments"] as? String ?? "{}"))
            default:
                break
            }
        }
        var message: [String: Any] = ["role": "assistant", "content": text]
        if !annotations.isEmpty { message["annotations"] = annotations }
        if !calls.isEmpty { message["tool_calls"] = calls }
        var completion: [String: Any] = ["choices": [["index": 0, "message": message, "finish_reason": finishReason(json)] as [String: Any]]]
        completion["id"] = json["id"]
        completion["model"] = json["model"]
        if let usage = json["usage"] as? [String: Any] { completion["usage"] = markedUsage(usage, tier: json["service_tier"]) }
        return completion
    }

    /// One event of a Responses stream as the chat-completions chunk it stands
    /// for. An event that says nothing the app reads is an empty chunk; an
    /// event of any other stream comes back as it was.
    static func chatChunk(from event: [String: Any]) -> [String: Any] {
        guard let type = event["type"] as? String else { return event }
        if type == "error", event["error"] == nil, event["message"] is String { return failure(event) }
        guard type.hasPrefix("response.") else { return event }
        func chunk(_ delta: [String: Any]) -> [String: Any] {
            ["choices": [["index": 0, "delta": delta] as [String: Any]]]
        }
        let response = event["response"] as? [String: Any] ?? [:]
        let index = event["output_index"] as? Int ?? 0
        switch type {
        case "response.created":
            return response["model"].map { ["model": $0] } ?? [:]
        case "response.output_text.delta", "response.refusal.delta":
            return chunk(["content": event["delta"] as? String ?? ""])
        case "response.reasoning_summary_text.delta":
            return chunk(["reasoning": event["delta"] as? String ?? ""])
        case "response.reasoning_summary_part.done":
            return chunk(["reasoning": "\n\n"])
        case "response.output_text.annotation.added":
            return chunk(["annotations": [event["annotation"] as? [String: Any] ?? [:]]])
        case "response.output_item.added":
            guard let item = event["item"] as? [String: Any], item["type"] as? String == "function_call" else { return [:] }
            return chunk(["tool_calls": [toolCall(item, index: index, arguments: "")]])
        case "response.function_call_arguments.delta":
            return chunk(["tool_calls": [[
                "index": index, "function": ["arguments": event["delta"] as? String ?? ""],
            ] as [String: Any]]])
        case "response.completed", "response.incomplete":
            var last: [String: Any] = [
                "choices": [["index": 0, "delta": [String: Any](), "finish_reason": finishReason(response)] as [String: Any]],
            ]
            last["model"] = response["model"]
            if let usage = response["usage"] as? [String: Any] { last["usage"] = markedUsage(usage, tier: response["service_tier"]) }
            return last
        case "response.failed":
            return failure(response["error"])
        default:
            return [:]
        }
    }

    /// Whether a Responses event is the last one: that stream has no `[DONE]`.
    static func endsStream(_ event: [String: Any]) -> Bool {
        ["response.completed", "response.incomplete", "response.failed"].contains(event["type"] as? String ?? "")
    }

    private static func toolCall(_ item: [String: Any], index: Int, arguments: String) -> [String: Any] {
        [
            "index": index,
            "id": item["call_id"] as? String ?? "",
            "type": "function",
            "function": ["name": item["name"] as? String ?? "", "arguments": arguments],
        ]
    }

    private static func finishReason(_ response: [String: Any]) -> String {
        if response["status"] as? String == "incomplete" {
            let reason = (response["incomplete_details"] as? [String: Any])?["reason"] as? String
            return reason == "max_output_tokens" ? "length" : reason ?? "incomplete"
        }
        let calls = (response["output"] as? [[String: Any]])?.contains { $0["type"] as? String == "function_call" }
        return calls == true ? "tool_calls" : "stop"
    }

    private static func failure(_ error: Any?) -> [String: Any] {
        let message = (error as? [String: Any])?["message"] as? String
        return ["error": ["message": message ?? "OpenAI could not finish the answer."]]
    }

    /// OpenAI's usage block, marked as billed on the learner's own key. It
    /// names no price, so the ledger prices it from the model's list price.
    /// `tier` is the service tier the answer says it ran on.
    static func markedUsage(_ usage: [String: Any], tier: Any? = nil) -> [String: Any] {
        var marked = usage
        if let details = usage["input_tokens_details"] { marked["prompt_tokens_details"] = details }
        marked["is_byok"] = true
        marked[billedByField] = billedByOpenAI
        if let tier = tier as? String { marked["service_tier"] = tier }
        return marked
    }

    /// What a call OpenAI billed costs against the model's list price: a fast
    /// answer about twice as much, a flex one half (OpenAI's price list,
    /// 2026-12-29). The model's own tier prices decide once they are read.
    static func priceFactor(rawUsageJSON: String?, model: String) -> Double {
        guard let data = rawUsageJSON?.data(using: .utf8),
              let usage = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              usage[billedByField] as? String == billedByOpenAI,
              let name = usage["service_tier"] as? String else { return 1 }
        #if os(macOS)
        // The endpoint list is the Mac's; the iPhone target has none.
        let slug = model.contains("/") ? model : "openai/\(model)"
        let speed: AISpeed? = ["priority": .fast, "fast": .fast, "ultrafast": .ultrafast, "flex": .flex][name]
        if let speed,
           let tier = OpenRouterEndpointTierCatalog.cachedTier(slug: slug, speed: speed),
           let standard = OpenRouterEndpointTierCatalog.cachedTier(slug: slug, speed: .standard),
           standard.outputUSDPerMTokens > 0 {
            return tier.outputUSDPerMTokens / standard.outputUSDPerMTokens
        }
        #endif
        return ["priority": 2, "fast": 2, "ultrafast": 6, "flex": 0.5][name] ?? 1
    }

    /// Whether a stored usage block says OpenAI billed the call.
    static func billed(rawUsageJSON: String?) -> Bool {
        guard let data = rawUsageJSON?.data(using: .utf8),
              let usage = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return false }
        return usage[billedByField] as? String == billedByOpenAI
    }

    // MARK: - Pictures

    /// OpenRouter's picture request as OpenAI's Image API takes it.
    static func imagePayload(from body: [String: Any], model: String) -> [String: Any] {
        var payload: [String: Any] = ["model": model, "prompt": body["prompt"] as? String ?? ""]
        for field in ["n", "quality", "output_format"] {
            if let value = body[field] { payload[field] = value }
        }
        if let ratio = (body["aspect_ratio"] as? String).flatMap(ImageRatio.value) {
            payload["size"] = ratio > 1 ? "1536x1024" : ratio < 1 ? "1024x1536" : "1024x1024"
        }
        let pictures = (body["input_references"] as? [[String: Any]] ?? [])
            .compactMap { ($0["image_url"] as? [String: Any])?["url"] as? String }
        if !pictures.isEmpty { payload["images"] = pictures.map { ["image_url": $0] } }
        return payload
    }

    private enum ImageRatio {
        /// "3:2" as 1.5.
        static func value(_ text: String) -> Double? {
            let sides = text.split(separator: ":").compactMap { Double($0) }
            guard sides.count == 2, sides[1] > 0 else { return nil }
            return sides[0] / sides[1]
        }
    }

    /// OpenAI's picture answer with the fields OpenRouter's carries.
    static func openRouterShaped(imageAnswer json: [String: Any]) -> [String: Any] {
        var answer = json
        if let format = json["output_format"] as? String, let pictures = json["data"] as? [[String: Any]] {
            answer["data"] = pictures.map { $0.merging(["media_type": "image/\(format)"]) { own, _ in own } }
        }
        if let usage = json["usage"] as? [String: Any] { answer["usage"] = markedUsage(usage) }
        return answer
    }

    /// A finished answer from OpenAI as OpenRouter words it; every other
    /// answer, and every refusal, as it came.
    static func openRouterShaped(_ data: Data, for request: URLRequest) -> Data {
        guard request.url?.host == host,
              let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any], json["error"] as? [String: Any] == nil
        else { return data }
        let shaped: [String: Any]
        switch request.url {
        case responsesURL: shaped = chatCompletion(from: json)
        case imagesURL, imageEditsURL: shaped = openRouterShaped(imageAnswer: json)
        default: return data
        }
        return (try? JSONSerialization.data(withJSONObject: shaped)) ?? data
    }

    // MARK: - Transcription

    /// A transcription upload as OpenAI takes it: a form with the recording in
    /// it, where OpenRouter takes JSON. Nil when the model is not OpenAI's or
    /// no key is stored.
    static func transcriptionRequest(slug: String, audio: Data, format: String) -> (request: URLRequest, body: Data)? {
        guard let model = modelID(forSlug: slug), let key = ManagedAI.directOpenAIKey else { return nil }
        let boundary = "foreverlm-\(UUID().uuidString)"
        var body = Data()
        for (name, value) in [("model", model), ("response_format", "json")] {
            body.append(Data("--\(boundary)\r\nContent-Disposition: form-data; name=\"\(name)\"\r\n\r\n\(value)\r\n".utf8))
        }
        let type = ["mp3": "audio/mpeg", "wav": "audio/wav"][format] ?? "audio/mp4"
        body.append(Data("--\(boundary)\r\nContent-Disposition: form-data; name=\"file\"; filename=\"audio.\(format)\"\r\nContent-Type: \(type)\r\n\r\n".utf8))
        body.append(audio)
        body.append(Data("\r\n--\(boundary)--\r\n".utf8))
        var request = URLRequest(url: transcriptionsURL)
        request.httpMethod = "POST"
        request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        return (request, body)
    }

    // MARK: - Reasoning summaries

    /// OpenAI shows a model's thinking only to organizations it has verified,
    /// and refuses the whole request otherwise. Once it has, the app stops
    /// asking for the thinking for the rest of the run.
    enum ReasoningSummaries {
        private static let lock = AppLock()
        nonisolated(unsafe) private static var wasRefused = false

        static var refused: Bool { lock.withLock { wasRefused } }

        /// The same request without the summary, when that is what a refusal
        /// was about.
        static func retry(_ request: URLRequest, status: Int, message: String) -> URLRequest? {
            guard status == 400 || status == 403, request.url == responsesURL,
                  message.lowercased().contains("summar"),
                  let data = request.httpBody,
                  var body = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
                  var reasoning = body["reasoning"] as? [String: Any],
                  reasoning.removeValue(forKey: "summary") != nil else { return nil }
            lock.withLock { wasRefused = true }
            body["reasoning"] = reasoning
            var retry = request
            retry.httpBody = try? JSONSerialization.data(withJSONObject: body, options: [.sortedKeys])
            return retry
        }
    }
}
