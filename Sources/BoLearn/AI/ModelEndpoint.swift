import Foundation

enum AIProvider: String, Codable, CaseIterable {
    case codex, openAI, anthropic, gemini, deepseek, grok, mistral, cohere
    case qwen, qwenCN, kimi, zAI, miniMax, ark, siliconFlow
    case groq, together, openRouter, ollama, custom

    var title: String { L("ai." + rawValue) }

    var base: String? {
        switch self {
        case .codex, .custom: return nil
        case .openAI: return "https://api.openai.com/v1"
        case .anthropic: return "https://api.anthropic.com/v1"
        case .gemini: return "https://generativelanguage.googleapis.com/v1beta/openai"
        case .deepseek: return "https://api.deepseek.com"
        case .grok: return "https://api.x.ai/v1"
        case .mistral: return "https://api.mistral.ai/v1"
        case .cohere: return "https://api.cohere.ai/compatibility/v1"
        case .qwen: return "https://dashscope-intl.aliyuncs.com/compatible-mode/v1"
        case .qwenCN: return "https://dashscope.aliyuncs.com/compatible-mode/v1"
        case .kimi: return "https://api.moonshot.ai/v1"
        case .zAI: return "https://api.z.ai/api/paas/v4"
        case .miniMax: return "https://api.minimax.io/v1"
        case .ark: return "https://ark.cn-beijing.volces.com/api/v3"
        case .siliconFlow: return "https://api.siliconflow.com/v1"
        case .groq: return "https://api.groq.com/openai/v1"
        case .together: return "https://api.together.ai/v1"
        case .openRouter: return "https://openrouter.ai/api/v1"
        case .ollama: return "http://localhost:11434/v1"
        }
    }
}

struct ModelEndpoint: Equatable {
    let provider: AIProvider
    let base: URL
    var identity: String { provider.rawValue + ":" + base.absoluteString }
    var requiresKey: Bool { provider != .ollama }

    init?(_ provider: AIProvider?, custom: String = "") {
        guard let provider, provider != .codex else { return nil }
        var address = (provider.base ?? custom).trimmingCharacters(in: .whitespacesAndNewlines)
        while address.hasSuffix("/") { address.removeLast() }
        guard address.utf8.count < 1024, let url = URL(string: address, encodingInvalidCharacters: false),
              let host = url.host, !host.isEmpty, url.user == nil, url.password == nil,
              url.query == nil, url.fragment == nil, provider == .ollama || url.scheme == "https",
              !address.contains("%"), !address.contains("\\"), !url.pathComponents.contains("..")
        else { return nil }
        self.provider = provider
        self.base = url
    }

    func request(key: String, model: String? = nil, system: String = "", prompt: String = "") throws -> URLRequest {
        let route: String
        var body: [String: Any] = [:]
        if let model {
            switch provider {
            case .anthropic:
                route = "messages"
                body = ["model": model, "max_tokens": 8192, "system": system,
                        "messages": [["role": "user", "content": prompt]]]
            case .openAI, .grok:
                route = "responses"
                body = ["model": model, "instructions": system, "input": prompt, "store": false]
            default:
                route = "chat/completions"
                body = ["model": model, "messages": [["role": "system", "content": system],
                                                    ["role": "user", "content": prompt]]]
            }
        } else { route = "models" }
        var request = URLRequest(url: base.appendingPathComponent(route))
        if requiresKey {
            guard !key.isEmpty, key.rangeOfCharacter(from: .newlines) == nil else {
                throw ProviderFailure.message("ai.keyMissing")
            }
            if provider == .anthropic {
                request.setValue(key, forHTTPHeaderField: "x-api-key")
                request.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
            } else {
                request.setValue("Bearer " + key, forHTTPHeaderField: "Authorization")
            }
        }
        if model != nil {
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
        }
        return request
    }

    func models(_ data: Data) throws -> [AIModel] {
        let list = try DeepSeekClient.catalog(data)
        var seen = Set<String>()
        return list.filter { model in
            guard !model.id.isEmpty, seen.insert(model.id).inserted else { return false }
            let name = model.id.lowercased()
            return !["embedding", "whisper", "moderation", "tts-", "dall-e", "image-", "rerank", "transcribe"]
                .contains(where: name.contains)
        }.map { model in
            provider == .deepseek ? model : AIModel(id: model.id, efforts: [])
        }
    }

    func decode(_ data: Data) throws -> ProviderResponse {
        guard provider == .anthropic || provider == .openAI || provider == .grok else {
            return try DeepSeekClient.content(data)
        }
        typealias Object = [String: Any]
        guard let json = try JSONSerialization.jsonObject(with: data) as? Object else {
            throw ProviderFailure.message("ai.invalid")
        }
        let blocks: [Object]
        if provider == .anthropic {
            guard json["stop_reason"] as? String == "end_turn" else { throw ProviderFailure.message("ai.invalid") }
            blocks = json["content"] as? [Object] ?? []
        } else {
            guard json["status"] as? String == "completed" else { throw ProviderFailure.message("ai.invalid") }
            blocks = (json["output"] as? [Object] ?? []).filter { $0["type"] as? String == "message" }
                .flatMap { $0["content"] as? [Object] ?? [] }
        }
        let kind = provider == .anthropic ? "text" : "output_text"
        let text = blocks.filter { $0["type"] as? String == kind }.compactMap { $0["text"] as? String }.joined()
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw ProviderFailure.message("ai.invalid") }
        let counts = json["usage"] as? Object
        let usage = TokenUsage.reported(input: counts?["input_tokens"] as? Int, output: counts?["output_tokens"] as? Int)
        return ProviderResponse(data: Data(text.utf8), usage: usage)
    }

    func send(_ request: URLRequest, transport: URLSession = DeepSeekClient.session) async throws -> Data {
        try Task.checkCancellation()
        do {
            let (data, response) = try await transport.data(for: request)
            try Task.checkCancellation()
            try DeepSeekClient.validateStatus(response)
            guard data.count <= 32 * 1024 * 1024 else { throw ProviderFailure.message("ai.invalid") }
            return data
        } catch let error as URLError { throw DeepSeekClient.networkFailure(error) }
    }
}
