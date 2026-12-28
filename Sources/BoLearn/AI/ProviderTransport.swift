import Foundation
import Security
import Darwin

struct TokenUsage: Equatable, Sendable {
    let input: Int
    let output: Int

    func adding(_ other: Self) -> Self? {
        let (inputs, inputOverflow) = input.addingReportingOverflow(other.input)
        let (outputs, outputOverflow) = output.addingReportingOverflow(other.output)
        guard !inputOverflow && !outputOverflow else { return nil }
        return Self(input: inputs, output: outputs)
    }

    static func reported(input: Int?, output: Int?) -> Self? {
        guard let input, let output, input >= 0, output >= 0 else { return nil }
        return Self(input: input, output: output)
    }
}

struct ProviderResponse {
    let data: Data
    var usage: TokenUsage? = nil
}

enum PublicGenerationApproach {
    private struct Field: Decodable { let approach: String }
    // Parse a complete, JSON-escaped first property while the rest of the object is arriving.
    private static let firstField = try! NSRegularExpression(pattern: #"^\s*\{\s*"approach"\s*:\s*("(?:[^"\\]|\\.)*")"#)
    static let prefixLimit = 4096

    static func prefix(_ data: Data) -> String? {
        let text = String(decoding: data.prefix(prefixLimit), as: UTF8.self)
        guard let match = firstField.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let range = Range(match.range(at: 1), in: text),
              let value = try? JSONDecoder().decode(String.self, from: Data(text[range].utf8)) else { return nil }
        return concise(value)
    }

    static func completed(_ data: Data) -> String? {
        guard let field = try? JSONDecoder().decode(Field.self, from: data) else { return nil }
        return concise(field.approach)
    }

    private static func concise(_ value: String) -> String? {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= 240,
              !trimmed.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains) else { return nil }
        return trimmed
    }
}

enum CodexSpeedTier: String, Codable {
    case standard, fast, ultrafast

    var serviceTier: String? {
        switch self {
        case .standard: return nil
        case .fast: return "priority"
        case .ultrafast: return "ultrafast"
        }
    }
}

struct AIModel: Codable, Identifiable, Equatable {
    var id: String
    var efforts: [String]
    var speedTiers: [CodexSpeedTier]

    init(id: String, efforts: [String], speedTiers: [CodexSpeedTier] = []) {
        self.id = id
        self.efforts = efforts
        self.speedTiers = speedTiers
    }

    private enum CodingKeys: String, CodingKey { case id, efforts, speedTiers }
    private enum LegacyKeys: String, CodingKey { case fast }

    init(from decoder: Decoder) throws {
        let fields = try decoder.container(keyedBy: CodingKeys.self)
        id = try fields.decode(String.self, forKey: .id)
        efforts = try fields.decode([String].self, forKey: .efforts)
        if let tiers = try fields.decodeIfPresent([CodexSpeedTier].self, forKey: .speedTiers) {
            speedTiers = tiers
        } else {
            let legacy = try decoder.container(keyedBy: LegacyKeys.self)
            speedTiers = try legacy.decodeIfPresent(Bool.self, forKey: .fast) == true ? [.fast] : []
        }
    }
}

enum ProviderFailure: Error, LocalizedError {
    case message(String), http(Int), keychain(OSStatus)
    var errorDescription: String? {
        switch self {
        case .message(let key): return L(key)
        case .http(let code): return LF("ai.http", code)
        case .keychain(let code): return LF("ai.keychain", Int(code))
        }
    }
}

struct ProviderSecret {
    let endpoint: ModelEndpoint
    private var service: String {
        if endpoint.provider != .deepseek {
            let prefix = StoreEdition.active ? "BoLearn.Store." : "BoLearn."
            return prefix + endpoint.identity
        }
        #if APP_STORE
        return "BoLearn.Store.DeepSeek"
        #else
        return "BoLearn.DeepSeek"
        #endif
    }

    private var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
         kSecAttrAccount as String: "personal", kSecAttrSynchronizable as String: false]
    }
    func read() throws -> String {
        var request = query
        request[kSecReturnData as String] = true
        request[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(request as CFDictionary, &result)
        if status == errSecItemNotFound { throw ProviderFailure.message("ai.keyMissing") }
        guard status == errSecSuccess, let data = result as? Data, let key = String(data: data, encoding: .utf8) else {
            throw ProviderFailure.keychain(status)
        }
        return key
    }
    func remove() throws {
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw ProviderFailure.keychain(status) }
    }
    func save(_ key: String) throws {
        let data = Data(key.utf8)
        let status = SecItemUpdate(query as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if status == errSecItemNotFound {
            var record = query
            record[kSecValueData as String] = data
            record[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
            let insertion = SecItemAdd(record as CFDictionary, nil)
            guard insertion == errSecSuccess else { throw ProviderFailure.keychain(insertion) }
        } else if status != errSecSuccess {
            throw ProviderFailure.keychain(status)
        }
    }
}

private final class OfficialEndpointDelegate: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

enum DeepSeekClient {
    static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        config.urlCache = nil
        config.timeoutIntervalForRequest = 180
        config.timeoutIntervalForResource = 240
        return URLSession(configuration: config, delegate: OfficialEndpointDelegate(), delegateQueue: nil)
    }()
    private static func makeRequest(path: String, key: String, body: [String: Any]?) throws -> URLRequest {
        let url = URL(string: "https://api.deepseek.com")!.appendingPathComponent(path)
        var request = URLRequest(url: url)
        request.setValue("Bearer " + key, forHTTPHeaderField: "Authorization")
        if let body {
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
        }
        return request
    }
    static func validateStatus(_ response: URLResponse) throws {
        guard let status = (response as? HTTPURLResponse)?.statusCode else { throw ProviderFailure.message("ai.network") }
        guard (200..<300).contains(status) else { throw ProviderFailure.http(status) }
    }
    static func networkFailure(_ error: URLError) -> Error {
        if error.code == .cancelled || Task.isCancelled { return CancellationError() }
        return ProviderFailure.message(error.code == .timedOut ? "ai.timeout" : "ai.network")
    }
    static func request(path: String, key: String, body: [String: Any]? = nil, transport: URLSession = session) async throws -> Data {
        let request = try makeRequest(path: path, key: key, body: body)
        do {
            let (data, response) = try await transport.data(for: request)
            try validateStatus(response)
            return data
        } catch let error as URLError { throw networkFailure(error) }
    }

    private struct Completion<Choice: Decodable>: Decodable {
        enum Keys: CodingKey { case choices, usage }
        enum Counts: CodingKey { case prompt_tokens, completion_tokens }
        let choices: [Choice]
        let usage: TokenUsage?
        init(from decoder: Decoder) throws {
            let fields = try decoder.container(keyedBy: Keys.self)
            choices = try fields.decode([Choice].self, forKey: .choices)
            let counts = try? fields.nestedContainer(keyedBy: Counts.self, forKey: .usage)
            usage = TokenUsage.reported(input: try? counts?.decode(Int.self, forKey: .prompt_tokens),
                                        output: try? counts?.decode(Int.self, forKey: .completion_tokens))
        }
    }

    private struct StreamChoice: Decodable {
        struct Delta: Decodable {
            enum Keys: CodingKey { case content, reasoning_content }
            let content: String?
            let hasReasoning: Bool
            init(from decoder: Decoder) throws {
                let fields = try decoder.container(keyedBy: Keys.self)
                content = try fields.decodeIfPresent(String.self, forKey: .content)
                hasReasoning = try fields.decodeIfPresent(String.self, forKey: .reasoning_content)?.isEmpty == false
            }
        }
        let delta: Delta
        let finish_reason: String?
    }

    static func generate(key: String, body: [String: Any], transport: URLSession = session,
                         progress: @escaping AIGenerationProgress) async throws -> ProviderResponse {
        var body = body
        body["stream"] = true
        body["stream_options"] = ["include_usage": true]
        let request = try makeRequest(path: "chat/completions", key: key, body: body)
        try Task.checkCancellation()
        await progress(.contacting)
        do {
            let (bytes, response) = try await transport.bytes(for: request)
            defer { bytes.task.cancel() }
            return try await withTaskCancellationHandler {
                try Task.checkCancellation()
                try validateStatus(response)
                if response.mimeType == "application/json" {
                    await progress(.receiving)
                    var data = Data()
                    for try await byte in bytes {
                        guard data.count < 32 * 1024 * 1024 else { throw ProviderFailure.message("ai.invalid") }
                        data.append(byte)
                    }
                    try Task.checkCancellation()
                    let result = try content(data)
                    if let usage = result.usage { await progress(.usage(usage)) }
                    return result
                }
                await progress(.generating)
                var data = Data(), usage: TokenUsage?, finishReason: String?
                var planning = false, approachReported = false
                for try await line in bytes.lines {
                    try Task.checkCancellation()
                    guard line.hasPrefix("data:") else { continue }
                    let payload = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
                    if payload == "[DONE]" {
                        guard finishReason == "stop", !String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                            throw ProviderFailure.message("ai.invalid")
                        }
                        return ProviderResponse(data: data, usage: usage)
                    }
                    let chunk = try JSONDecoder().decode(Completion<StreamChoice>.self, from: Data(payload.utf8))
                    if let reported = chunk.usage, reported != usage {
                        usage = reported
                        await progress(.usage(reported))
                    }
                    if let choice = chunk.choices.first {
                        if choice.delta.hasReasoning && !planning && data.isEmpty {
                            planning = true
                            await progress(.planning)
                        }
                        if let visible = choice.delta.content, !visible.isEmpty {
                            if data.isEmpty { await progress(.receiving) }
                            guard visible.utf8.count <= 32 * 1024 * 1024 - data.count else { throw ProviderFailure.message("ai.invalid") }
                            let canReadApproach = !approachReported && data.count < PublicGenerationApproach.prefixLimit
                            data.append(contentsOf: visible.utf8)
                            if canReadApproach, let summary = PublicGenerationApproach.prefix(data) {
                                approachReported = true
                                await progress(.approach(summary))
                            }
                        }
                        if let reason = choice.finish_reason { finishReason = reason }
                    }
                }
                try Task.checkCancellation()
                throw ProviderFailure.message("ai.invalid")
            } onCancel: { bytes.task.cancel() }
        } catch let error as URLError { throw networkFailure(error) }
    }
    static func catalog(_ data: Data) throws -> [AIModel] {
        struct Entry: Decodable {
            struct Effort: Decodable { var supported_levels: [String] }
            var id: String
            var effort: Effort?
        }
        struct Envelope: Decodable { var data: [Entry] }
        return try JSONDecoder().decode(Envelope.self, from: data).data.map {
            AIModel(id: $0.id, efforts: $0.effort?.supported_levels ?? [])
        }
    }
    static func body(model: AIModel, effort: String, system: String, prompt: String) -> [String: Any] {
        var body: [String: Any] = [
            "model": model.id, "messages": [["role":"system","content":system],["role":"user","content":prompt]],
            "response_format": ["type":"json_object"], "max_tokens": 8192
        ]
        if model.efforts.contains(effort) { body["reasoning_effort"] = effort }
        return body
    }
    static func content(_ data: Data) throws -> ProviderResponse {
        struct Choice: Decodable {
            struct Message: Decodable { var content: String? }
            var message: Message
            var finish_reason: String?
        }
        let response = try JSONDecoder().decode(Completion<Choice>.self, from: data)
        guard let choice = response.choices.first,
              choice.finish_reason == "stop", let content = choice.message.content,
              !content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw ProviderFailure.message("ai.invalid")
        }
        return ProviderResponse(data: Data(content.utf8), usage: response.usage)
    }
}

#if !APP_STORE || DEBUG
/// Reads exec JSONL without persisting events. Ignore long item lines while still draining stdout.
private final class CodexEventReader {
    let pipe = Pipe()
    private var line = Data()
    private var oversized = false
    private var usage: TokenUsage?
    private var buffer = [UInt8](repeating: 0, count: 16 * 1024)
    private var stages: [AIGenerationStage] = []
    private var delivered = 0
    private var approachReported = false

    func deliver(to progress: AIGenerationProgress) async throws {
        while delivered < stages.count {
            try Task.checkCancellation()
            await progress(stages[delivered])
            delivered += 1
        }
    }

    private func record(_ stage: AIGenerationStage) {
        if !stages.contains(stage) { stages.append(stage) }
    }

    init() throws {
        let fd = pipe.fileHandleForReading.fileDescriptor
        let flags = fcntl(fd, F_GETFL)
        guard flags >= 0, fcntl(fd, F_SETFL, flags | O_NONBLOCK) >= 0 else { throw ProviderFailure.message("ai.cliFailed") }
    }

    func drain() {
        // Yield to timeout/cancellation even if the child writes continuously.
        for _ in 0..<32 {
            let size = buffer.count
            let count = Darwin.read(pipe.fileHandleForReading.fileDescriptor, &buffer, size)
            guard count > 0 else { return }
            var start = 0
            while start < count {
                let newline = buffer[start..<count].firstIndex(of: 10)
                let end = newline ?? count
                if !oversized && line.count + end - start <= 16 * 1024 {
                    line.append(contentsOf: buffer[start..<end])
                } else {
                    oversized = true
                    line.removeAll(keepingCapacity: true)
                }
                if newline != nil { finishLine() }
                start = end + 1
            }
        }
    }

    private func finishLine() {
        defer { line.removeAll(keepingCapacity: true); oversized = false }
        struct Counts: Decodable { let input_tokens: Int?; let output_tokens: Int? }
        struct Item: Decodable {
            enum Keys: CodingKey { case type, text }
            let type: String
            let publicMessage: String?
            init(from decoder: Decoder) throws {
                let fields = try decoder.container(keyedBy: Keys.self)
                type = try fields.decode(String.self, forKey: .type)
                publicMessage = type == "agent_message" ? try? fields.decode(String.self, forKey: .text) : nil
            }
        }
        struct Event: Decodable {
            enum Keys: CodingKey { case type, usage, item }
            let type: String
            let usage: Counts?
            let item: Item?
            init(from decoder: Decoder) throws {
                let fields = try decoder.container(keyedBy: Keys.self)
                type = try fields.decode(String.self, forKey: .type)
                usage = type == "turn.completed" ? try? fields.decode(Counts.self, forKey: .usage) : nil
                item = try? fields.decode(Item.self, forKey: .item)
            }
        }
        guard !oversized, !line.isEmpty, let event = try? JSONDecoder().decode(Event.self, from: line) else { return }
        switch event.type {
        case "turn.started": record(.generating)
        case "item.started", "item.updated", "item.completed":
            if event.item?.type == "reasoning" { record(.planning) }
            if let publicText = event.item?.publicMessage, !publicText.isEmpty {
                let data = Data(publicText.utf8)
                if let summary = PublicGenerationApproach.completed(data) {
                    if !approachReported {
                        approachReported = true
                        record(.approach(summary))
                    }
                    if (try? JSONDecoder().decode([String: String].self, from: data))?.count == 1 { return }
                }
                record(.receiving)
            }
        case "turn.completed": record(.receiving)
        default: return
        }
        guard event.type == "turn.completed" else { return }
        // The CLI emits cumulative thread totals and defaults to all zeros without a usage update.
        usage = TokenUsage.reported(input: event.usage?.input_tokens, output: event.usage?.output_tokens)
        if usage == TokenUsage(input: 0, output: 0) { usage = nil }
        if let usage { record(.usage(usage)) }
    }

    func finish() -> TokenUsage? {
        drain()
        finishLine()
        return usage
    }
}

enum CodexClient {
    static let bundled = "/Applications/ChatGPT.app/Contents/Resources/codex-cli/CodexCLI.app/Contents/MacOS/codex"
    static func detect() -> String? {
        let paths = ["/opt/homebrew/bin/codex","/usr/local/bin/codex",bundled] +
            (ProcessInfo.processInfo.environment["PATH"] ?? "").split(separator: ":").map { String($0) + "/codex" }
        return paths.first { $0.hasPrefix("/") && FileManager.default.isExecutableFile(atPath: $0) }
    }

    // A GUI launch can inherit a developer shell full of API keys and provider endpoint overrides.
    static func environment(from inherited: [String: String]) -> [String: String] {
        var result = ["PATH":"/usr/bin:/bin:/usr/sbin:/sbin", "LANG":"en_US.UTF-8",
                      "HOME": FileManager.default.homeDirectoryForCurrentUser.path]
        if let home = inherited["CODEX_HOME"], home.hasPrefix("/") { result["CODEX_HOME"] = home }
        return result
    }

    // CLI-level toggles alone still load some global instructions and skills. Keep the CLI's
    // own login store available, but make personal files and prompt-bearing stores unreadable.
    static func sandbox(home: URL, cliHome: URL, scratch: URL, executable: URL, library: URL? = nil) -> String {
        func literal(_ url: URL) -> String {
            // Foundation shortens /private/var to /var; Seatbelt matches the kernel's real path.
            var ancestor = url
            var suffix: [String] = []
            while !FileManager.default.fileExists(atPath: ancestor.path), ancestor.path != "/" {
                suffix.insert(ancestor.lastPathComponent, at: 0)
                ancestor.deleteLastPathComponent()
            }
            let resolved = realpath(ancestor.path, nil)
            defer { if let resolved { free(resolved) } }
            let base = resolved.map { String(cString: $0) } ?? ancestor.path
            let path = ([base] + suffix).joined(separator: "/")
            return "\"" + path.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
        }
        let sensitive = ["AGENTS.md", "AGENTS.override.md", "skills", "plugins", "memories", "memories_v2",
                         "sessions", "archived_sessions", "rules", "hooks", "hooks.json", "history.jsonl", "extensions"]
        let libraryBoundary = library.map { "(subpath " + literal($0) + ")" } ?? ""
        let exclusions = sensitive.map { "(subpath " + literal(cliHome.appendingPathComponent($0)) + ")" }.joined(separator: " ")
        return """
        (version 1)
        (allow default)
        (deny file-read* (subpath \(literal(home))) \(libraryBoundary))
        (allow file-read* (literal \(literal(home))) (subpath \(literal(cliHome))) (subpath \(literal(scratch))) (literal \(literal(executable))))
        (deny file-read* \(exclusions))
        """
    }

    static func arguments(model: AIModel, effort: String, speedTier: CodexSpeedTier, output: URL) -> [String] {
        var args = ["--no-daemon", "-a", "never", "exec", "--json", "--ephemeral", "--ignore-user-config", "--ignore-rules",
                    "--skip-git-repo-check", "--sandbox", "read-only", "--model", model.id, "--color", "never",
                    "-c", "model_provider=\"openai\"", "-c", "project_doc_max_bytes=0",
                    "-c", "project_root_markers=[\".bolearn-prompt-root\"]",
                    "-c", "web_search=\"disabled\"", "-c", "history.persistence=\"none\"",
                    "-c", "memories.use_memories=false", "-c", "memories.generate_memories=false",
                    "--enable", "skip_host_skill_discovery"]
        for feature in ["apps", "plugins", "hooks", "shell_tool", "view_image", "browser_use", "image_generation",
                        "skill_search", "multi_agent", "multi_agent_v2", "code_mode"] {
            args += ["--disable", feature]
        }
        if model.efforts.contains(effort) { args += ["-c", "model_reasoning_effort=" + effort] }
        if model.speedTiers.contains(speedTier), let tier = speedTier.serviceTier {
            args += ["-c", "service_tier=\"\(tier)\""]
        }
        args += ["-o", output.path, "-"]
        return args
    }

    static func catalog(_ data: Data) throws -> [AIModel] {
        struct Entry: Decodable {
            struct Level: Decodable { var effort: String }
            struct Tier: Decodable { var id: String }
            var slug: String
            var visibility: String?
            var supported_reasoning_levels: [Level]?
            var additional_speed_tiers: [String]?
            var service_tiers: [Tier]?
        }
        struct Envelope: Decodable { var models: [Entry] }
        return try JSONDecoder().decode(Envelope.self, from: data).models.filter {
            $0.visibility == nil || $0.visibility == "list"
        }.map { entry in
            let ids = Set((entry.service_tiers ?? []).map(\.id) + (entry.additional_speed_tiers ?? []))
            var tiers: [CodexSpeedTier] = []
            if ids.contains("priority") || ids.contains("fast") { tiers.append(.fast) }
            if ids.contains("ultrafast") { tiers.append(.ultrafast) }
            return AIModel(id: entry.slug, efforts: (entry.supported_reasoning_levels ?? []).map(\.effort), speedTiers: tiers)
        }
    }

    static func checkLogin(path: String, in dir: URL) async throws {
        let result = try await run(path: path, args: ["login","status"], in: dir, timeout: 15)
        let answer = String(decoding: result.data, as: UTF8.self).lowercased()
        if result.status == 0 && answer.contains("api key") { throw ProviderFailure.message("ai.loginAPI") }
        guard result.status == 0 && answer.contains("logged in using chatgpt") else {
            throw ProviderFailure.message("ai.login")
        }
    }

    static func models(path: String) async throws -> [AIModel] {
        let dir = try scratch()
        defer { try? FileManager.default.removeItem(at: dir) }
        let help = try await run(path: path, args: ["exec", "--help"], in: dir, timeout: 10, stdoutOnly: true)
        let usage = String(decoding: help.data, as: UTF8.self)
        guard help.status == 0, ["--ignore-user-config", "--ignore-rules", "--ephemeral"].allSatisfy(usage.contains) else {
            throw ProviderFailure.message("ai.cliVersion")
        }
        try await checkLogin(path: path, in: dir)
        let result = try await run(path: path, args: ["debug", "models", "-c", "model_provider=\"openai\""], in: dir, timeout: 20, stdoutOnly: true)
        guard result.status == 0 else { throw ProviderFailure.message("ai.cliVersion") }
        return try catalog(result.data)
    }
    static func generate(path: String, model: AIModel, effort: String, speedTier: CodexSpeedTier, prompt: String,
                         workDirectory: URL? = nil, progress: @escaping AIGenerationProgress = { _ in }) async throws -> ProviderResponse {
        let dir = try scratch(parent: workDirectory)
        defer { try? FileManager.default.removeItem(at: dir) }
        try await checkLogin(path: path, in: dir)
        try Data().write(to: dir.appendingPathComponent(".bolearn-prompt-root"))
        let output = dir.appendingPathComponent("response.json")
        try Task.checkCancellation()
        await progress(.contacting)
        let result = try await run(path: path, args: arguments(model: model, effort: effort, speedTier: speedTier, output: output),
                                   in: dir, input: Data(prompt.utf8), timeout: 240, captureUsage: true,
                                   library: workDirectory?.deletingLastPathComponent(), progress: progress)
        guard result.status == 0 else { throw ProviderFailure.message("ai.cliFailed") }
        return ProviderResponse(data: try readLimited(output), usage: result.usage)
    }
    static func scratch(parent: URL? = nil) throws -> URL {
        let root = parent ?? FileManager.default.temporaryDirectory
        let dir = root.appendingPathComponent("BoLearn-AI-" + UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        return dir
    }
    static func readLimited(_ url: URL) throws -> Data {
        guard let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size > 0, size < 32 * 1024 * 1024 else {
            throw ProviderFailure.message("ai.invalid")
        }
        return try Data(contentsOf: url)
    }

    static func run(path: String, args: [String], in dir: URL, input: Data = Data(), timeout: Double,
                    stdoutOnly: Bool = false, captureUsage: Bool = false, library: URL? = nil,
                    progress: @escaping AIGenerationProgress = { _ in }) async throws -> (status: Int32, data: Data, usage: TokenUsage?) {
        try Task.checkCancellation()
        guard path.hasPrefix("/"), FileManager.default.isExecutableFile(atPath: path) else {
            throw ProviderFailure.message("ai.cliMissing")
        }
        let inputURL = dir.appendingPathComponent("stdin")
        let logURL = dir.appendingPathComponent("process-output")
        try input.write(to: inputURL)
        let stdin = try FileHandle(forReadingFrom: inputURL)
        defer { try? stdin.close() }
        let reader = captureUsage ? try CodexEventReader() : nil
        let captured: FileHandle
        if let reader {
            captured = reader.pipe.fileHandleForWriting
        } else {
            try Data().write(to: logURL)
            captured = try FileHandle(forWritingTo: logURL)
        }
        defer { try? captured.close() }
        let process = Process()
        let originalEnvironment = environment(from: ProcessInfo.processInfo.environment)
        let home = FileManager.default.homeDirectoryForCurrentUser
        let cliHome = originalEnvironment["CODEX_HOME"].map { URL(fileURLWithPath: $0) } ?? home.appendingPathComponent(".codex")
        var scopedEnvironment = originalEnvironment
        scopedEnvironment["HOME"] = dir.path
        scopedEnvironment["CODEX_HOME"] = cliHome.path
        process.executableURL = URL(fileURLWithPath: "/usr/bin/sandbox-exec")
        process.currentDirectoryURL = dir
        let policy = sandbox(home: home, cliHome: cliHome, scratch: dir, executable: URL(fileURLWithPath: path), library: library)
        process.arguments = ["-p", policy, path] + args
        process.environment = scopedEnvironment
        process.standardInput = stdin
        process.standardOutput = captured
        process.standardError = stdoutOnly || captureUsage ? FileHandle.nullDevice : captured
        do { try process.run() } catch { throw ProviderFailure.message("ai.cliMissing") }
        let child = process.processIdentifier
        let ownsProcessGroup = getpgid(child) == child
        let clock = ContinuousClock()
        let end = clock.now + .milliseconds(Int(timeout * 1000))
        do {
            while process.isRunning {
                try Task.checkCancellation()
                if clock.now >= end { throw ProviderFailure.message("ai.timeout") }
                reader?.drain()
                try await reader?.deliver(to: progress)
                try await Task.sleep(nanoseconds: reader == nil ? 100_000_000 : 20_000_000)
            }
            try Task.checkCancellation()
        } catch {
            if ownsProcessGroup {
                // Foundation launches the job in its own group; also stop CLI subprocesses.
                kill(-child, SIGTERM)
                kill(-child, SIGKILL)
            } else if process.isRunning {
                process.terminate()
                if process.isRunning { kill(child, SIGKILL) }
            }
            process.waitUntilExit()
            throw error
        }
        let data = captureUsage ? Data() : (try? readLimited(logURL)) ?? Data()
        let usage = reader?.finish()
        try await reader?.deliver(to: progress)
        try Task.checkCancellation()
        return (process.terminationStatus, data, usage)
    }
}
#endif
