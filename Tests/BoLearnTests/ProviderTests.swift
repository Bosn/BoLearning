import XCTest
@testable import BoLearn

final class ProviderTests: XCTestCase {
    func testOnlySupportedParametersAreSentAndNoDeveloperKeysAreInherited() throws {
        let catalog = Data(#"{"models":[{"slug":"mock","visibility":"list","supported_reasoning_levels":[{"effort":"low"}],"service_tiers":[{"id":"priority"},{"id":"ultrafast"}],"additional_speed_tiers":["fast","ultrafast"]},{"slug":"hidden","visibility":"hide"}]}"#.utf8)
        let models = try CodexClient.catalog(catalog)
        XCTAssertEqual(models, [AIModel(id: "mock", efforts: ["low"], speedTiers: [.fast, .ultrafast])])
        let end = URL(fileURLWithPath: "/tmp/result")
        let supported = CodexClient.arguments(model: models[0], effort: "low", speedTier: .fast, output: end)
        XCTAssertTrue(supported.contains("model_reasoning_effort=low"))
        XCTAssertTrue(supported.contains("service_tier=\"priority\""))
        let ultrafast = CodexClient.arguments(model: models[0], effort: "", speedTier: .ultrafast, output: end)
        XCTAssertEqual(ultrafast.filter { $0.hasPrefix("service_tier=") }, ["service_tier=\"ultrafast\""])
        let standard = CodexClient.arguments(model: models[0], effort: "", speedTier: .standard, output: end)
        XCTAssertFalse(standard.contains { $0.hasPrefix("service_tier=") })
        let plain = AIModel(id: "mockPlain", efforts: [])
        let unsupported = CodexClient.arguments(model: plain, effort: "low", speedTier: .ultrafast, output: end)
        XCTAssertFalse(unsupported.contains("model_reasoning_effort=low"))
        XCTAssertFalse(unsupported.contains { $0.hasPrefix("service_tier=") })
        XCTAssertTrue(unsupported.contains("--ignore-user-config"))
        let clean = CodexClient.environment(from: ["OPENAI_API_KEY":"fake","CODEX_API_KEY":"fake",
                                                  "OPENAI_BASE_URL":"https://example.invalid","PATH":"/private/bin"])
        XCTAssertNil(clean["OPENAI_API_KEY"])
        XCTAssertNil(clean["CODEX_API_KEY"])
        XCTAssertNil(clean["OPENAI_BASE_URL"])
        XCTAssertFalse(clean["PATH"]!.contains("/private/bin"))
        let deepCatalog = Data(#"{"data":[{"id":"demo","effort":{"supported_levels":["high"]}},{"id":"unknown"}]}"#.utf8)
        let deepModels = try DeepSeekClient.catalog(deepCatalog)
        XCTAssertEqual(deepModels.map(\.efforts), [["high"], []])
        let body = DeepSeekClient.body(model: deepModels[0], effort: "high", system: "json", prompt: "demo")
        XCTAssertEqual(body["reasoning_effort"] as? String, "high")
        XCTAssertNil(body["service_tier"])
        XCTAssertNil(DeepSeekClient.body(model: deepModels[1], effort: "high", system: "", prompt: "")["reasoning_effort"])
        XCTAssertThrowsError(try DeepSeekClient.content(Data(#"{"choices":[{"finish_reason":"length","message":{"content":"{}"}}]}"#.utf8)))
        XCTAssertThrowsError(try DeepSeekClient.content(Data(#"{"choices":[{"finish_reason":"stop","message":{"content":" "}}]}"#.utf8)))
    }

    @MainActor
    func testLegacyFastSelectionAndSubscriptionCatalogRefresh() async throws {
        let directory = try CodexClient.scratch()
        defer { try? FileManager.default.removeItem(at: directory) }
        let cli = directory.appendingPathComponent("sample-cli")
        let script = """
        #!/bin/sh
        case "$1" in
          exec) echo '--ignore-user-config --ignore-rules --ephemeral' ;;
          login) echo 'Logged in using ChatGPT' ;;
          debug)
            case "$*" in *--bundled*) exit 1 ;; esac
            echo '{"models":[{"slug":"sample","service_tiers":[{"id":"priority"},{"id":"ultrafast"}]},{"slug":"limited","additional_speed_tiers":["fast"]}]}'
            ;;
          *) exit 1 ;;
        esac
        """
        try Data(script.utf8).write(to: cli)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: cli.path)
        let domain = "BoLearn.SpeedTests." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: domain))
        defer { defaults.removePersistentDomain(forName: domain) }
        let legacy: [String: Any] = [
            "selection": "codex", "cliPath": cli.path,
            "codexModels": [["id": "sample", "efforts": [], "fast": true]],
            "codexModelID": "sample", "codexEffort": "", "fast": true,
            "deepSeekModels": [], "deepSeekModelID": "", "deepSeekEffort": "",
        ]
        defaults.set(try JSONSerialization.data(withJSONObject: legacy), forKey: "BoLearn.AI.preferences")

        let ai = AIService(defaults: defaults)
        XCTAssertEqual(ai.speedTier, .fast)
        XCTAssertTrue(ai.needsCodexCatalogRefresh)
        try await ai.refreshModels(key: "")
        XCTAssertFalse(ai.needsCodexCatalogRefresh)
        XCTAssertEqual(ai.speedTier, .fast)
        XCTAssertEqual(ai.model?.speedTiers, [.fast, .ultrafast])
        ai.speedTier = .ultrafast
        let restored = AIService(defaults: defaults)
        XCTAssertEqual(restored.speedTier, .ultrafast)
        XCTAssertEqual(restored.metadata["serviceTier"], "ultrafast")
        restored.selection = .deepseek
        XCTAssertEqual(restored.speedTier, .standard)
        restored.selection = .codex
        XCTAssertEqual(restored.speedTier, .ultrafast)
        restored.modelID = "limited"
        XCTAssertEqual(restored.speedTier, .standard)
        XCTAssertEqual(restored.model?.speedTiers, [.fast])
        XCTAssertEqual(restored.metadata["serviceTier"], "provider-default")
    }

    func testSandboxBlocksPersonalInstructionsAndAllowsScratch() throws {
        let root = try CodexClient.scratch()
        defer { try? FileManager.default.removeItem(at: root) }
        let home = root.appendingPathComponent("home")
        let cliHome = home.appendingPathComponent(".codex")
        let library = root.appendingPathComponent("library")
        let scratch = library.appendingPathComponent("work/job")
        try FileManager.default.createDirectory(at: cliHome, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
        let denied = cliHome.appendingPathComponent("AGENTS.md")
        let sibling = library.appendingPathComponent("course.json")
        try Data("private-course-marker".utf8).write(to: sibling)
        let allowed = scratch.appendingPathComponent("prompt.txt")
        try Data("private-marker".utf8).write(to: denied)
        try Data("synthetic-context".utf8).write(to: allowed)
        let executable = URL(fileURLWithPath: "/bin/cat")
        let policy = CodexClient.sandbox(home: home, cliHome: cliHome, scratch: scratch, executable: executable, library: library)
        for (url, readable) in [(denied, false), (sibling, false), (allowed, true)] {
            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: "/usr/bin/sandbox-exec")
            proc.arguments = ["-p", policy, executable.path, url.path]
            proc.standardOutput = FileHandle.nullDevice
            proc.standardError = FileHandle.nullDevice
            try proc.run()
            proc.waitUntilExit()
            XCTAssertEqual(proc.terminationStatus == 0, readable)
        }
    }

    func testSubscriptionPreflightDistinguishesMissingCLIAndAPIKeyLogin() async throws {
        let dir = try CodexClient.scratch()
        defer { try? FileManager.default.removeItem(at: dir) }
        let executable = dir.appendingPathComponent("fictional-cli")
        do { try await CodexClient.checkLogin(path: executable.path, in: dir); XCTFail("A missing CLI should fail") }
        catch ProviderFailure.message(let key) { XCTAssertEqual(key, "ai.cliMissing") }
        for (message, exitCode, failureKey) in [("Logged in using an API key", 0, "ai.loginAPI"),
                                                ("Not logged in", 1, "ai.login"),
                                                ("Logged in using ChatGPT", 0, "")] {
            let script = "#!/bin/sh\necho '\(message)' >&2\nexit \(exitCode)\n"
            try Data(script.utf8).write(to: executable)
            try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: executable.path)
            do {
                try await CodexClient.checkLogin(path: executable.path, in: dir)
                XCTAssertEqual(failureKey, "")
            } catch ProviderFailure.message(let key) { XCTAssertEqual(key, failureKey) }
        }
    }

    @MainActor func testPersonalPromptJobUsesLibraryWorkDirectoryAndCleansUp() async throws {
        let testRoot = try CodexClient.scratch()
        defer { try? FileManager.default.removeItem(at: testRoot) }
        let work = testRoot.appendingPathComponent("library/work")
        try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
        let cli = testRoot.appendingPathComponent("synthetic-codex")
        let script = """
        #!/bin/sh
        if [ "$1" = "login" ]; then echo 'Logged in using ChatGPT'; exit 0; fi
        test -f .bolearn-prompt-root || exit 2
        echo '{"type":"turn.started"}'
        echo '{"type":"item.started","item":{"type":"reasoning","text":"synthetic private marker"}}'
        printf '%s\\n' '{"type":"item.completed","item":{"type":"agent_message","text":"{\\"approach\\":\\"Compare two shapes.\\"}"}}'
        echo '{"type":"turn.completed","usage":{"input_tokens":20,"output_tokens":4}}'
        /usr/bin/awk 'BEGIN { for (i = 0; i < 150000; i++) printf "x"; print "" }'
        echo '{"type":"item.completed","usage":{"input_tokens":999,"output_tokens":999}}'
        printf '%s' '{"type":"turn.completed","usage":{"input_tokens":70,"cached_input_tokens":30,"output_tokens":18,"reasoning_output_tokens":5}}'
        while [ "$#" -gt 0 ]; do
          if [ "$1" = "-o" ]; then pwd > "$2"; exit 0; fi
          shift
        done
        exit 2
        """
        try Data(script.utf8).write(to: cli)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: cli.path)
        var stages: [AIGenerationStage] = []
        let response = try await CodexClient.generate(path: cli.path, model: AIModel(id:"mock", efforts:[]),
                                                      effort:"", speedTier:.standard, prompt:"synthetic", workDirectory:work) { stages.append($0) }
        XCTAssertEqual(response.usage, TokenUsage(input: 70, output: 18))
        XCTAssertEqual(stages, [.contacting, .generating, .planning, .approach("Compare two shapes."), .receiving,
                                .usage(TokenUsage(input: 20, output: 4)), .usage(TokenUsage(input: 70, output: 18))])
        let job = URL(fileURLWithPath:String(decoding:response.data, as:UTF8.self).trimmingCharacters(in:.whitespacesAndNewlines))
        XCTAssertEqual(job.deletingLastPathComponent().resolvingSymlinksInPath().standardizedFileURL.path, work.resolvingSymlinksInPath().standardizedFileURL.path)
        XCTAssertTrue(try FileManager.default.contentsOfDirectory(atPath: work.path).isEmpty)
    }

    func testUnreportedOrInvalidUsageKeepsContentAvailable() async throws {
        let choice = #""choices":[{"finish_reason":"stop","message":{"content":"text"}}]"#
        for fields in ["", #","usage":{"prompt_tokens":"unknown","completion_tokens":10}"#, #","usage":{"prompt_tokens":20}"#] {
            let result = try DeepSeekClient.content(Data(("{"+choice+fields+"}").utf8))
            XCTAssertEqual(String(decoding: result.data, as: UTF8.self), "text")
            XCTAssertNil(result.usage)
        }
        let dir = try CodexClient.scratch()
        defer { try? FileManager.default.removeItem(at: dir) }
        let zero = #"{"type":"turn.completed","usage":{"input_tokens":0,"output_tokens":0}}"#
        let result = try await CodexClient.run(path: "/bin/echo", args: [zero], in: dir, timeout: 5, captureUsage: true)
        XCTAssertNil(result.usage)
        XCTAssertTrue(result.data.isEmpty)
        XCTAssertFalse(FileManager.default.fileExists(atPath: dir.appendingPathComponent("process-output").path))
        let invalidFinalTotal = """
        {"type":"turn.completed","usage":{"input_tokens":14,"output_tokens":2}}
        {"type":"turn.completed","usage":{"input_tokens":"unknown","output_tokens":3}}
        """
        let partial = try await CodexClient.run(path: "/bin/echo", args: [invalidFinalTotal], in: dir, timeout: 5, captureUsage: true)
        XCTAssertNil(partial.usage)
    }

    func testTransportTimeoutStopsChild() async throws {
        let dir = try CodexClient.scratch()
        defer { try? FileManager.default.removeItem(at: dir) }
        do {
            _ = try await CodexClient.run(path: "/bin/sleep", args: ["5"], in: dir, timeout: 0.15)
            XCTFail("A long-running process must time out")
        } catch ProviderFailure.message(let key) { XCTAssertEqual(key, "ai.timeout") }
    }

    func testCancellationStopsChild() async throws {
        let dir = try CodexClient.scratch()
        defer { try? FileManager.default.removeItem(at: dir) }
        let began = expectation(description: "Synthetic CLI started its child")
        let script = """
        (while [ ! -f release ]; do sleep 0.05; done; echo late > orphan-result) &
        echo '{"type":"turn.started"}'
        wait
        """
        let operation = Task {
            try await CodexClient.run(path: "/bin/sh", args: ["-c", script], in: dir, timeout: 5, captureUsage: true) {
                if $0 == .generating { began.fulfill() }
            }
        }
        await fulfillment(of: [began], timeout: 3)
        operation.cancel()
        do { _ = try await operation.value; XCTFail("Expected cancellation") }
        catch is CancellationError {}
        try Data().write(to: dir.appendingPathComponent("release"))
        try await Task.sleep(nanoseconds: 200_000_000)
        XCTAssertFalse(FileManager.default.fileExists(atPath: dir.appendingPathComponent("orphan-result").path))
    }

    @MainActor
    func testJapanesePracticeRequiresCardsListeningAndAConnectedDialogue() async throws {
        let suite = "BoLearn.JapaneseTests." + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set("en", forKey: "uiLanguage")
        let outline = AIService(defaults: defaults) { _, _ in
            ProviderResponse(data: Data(#"{"title":"Japanese","targetLanguage":"ja-JP","criteria":["Order stationery"],"branches":[{"title":"Stationery","targetLevel":1,"levels":["Spot","Label","Use","Explain","Teach"]}],"chapters":[{"title":"Shopping","summary":"Ask for an item","lessons":[{"title":"At the stationery shop","points":[{"title":"Notebook","priority":0,"branchIndex":0}]}]}]}"#.utf8))
        }
        let course = try await outline.outline(goal: "Order stationery in Japanese", background: "").value
        XCTAssertEqual(course.targetLanguage, "ja")
        XCTAssertEqual(course.language, "en")
        let lesson = course.chapters[0].lessons[0], point = lesson.points[0]
        defaults.set("zh-Hans", forKey: "uiLanguage")
        func question(_ kind: PracticeKind, step: Int? = nil) -> PracticeQuestion {
            PracticeQuestion(id: UUID(), pointID: point.id, kind: kind, prompt: "请选择正确选项。",
                             options: ["ノート", "ペン", "えんぴつ", "かばん"], correctIndices: [0], explanation: "这是笔记本。",
                             term: "ノート", reading: "のーと", meaning: "笔记本", example: "ノートをください。",
                             audioText: kind == .listening ? "ノートをください。" : nil,
                             sceneID: step == nil ? nil : "stationery", sceneStep: step)
        }
        let word = question(.word), listening = question(.listening), first = question(.grammar, step: 1)
        let second = question(.grammar, step: 2)
        for (items, valid) in [([word, listening, first, second], true), ([word, first, second], false),
                               ([word, listening, first], false)] {
            let ai = AIService(defaults: defaults) { system, prompt in
                XCTAssertTrue(system.contains("Simplified Chinese"))
                XCTAssertTrue(system.contains("This is Japanese language practice"))
                XCTAssertTrue(prompt.contains(#""targetLanguage":"ja""#))
                XCTAssertTrue(prompt.contains(#""contentLanguage":"zh-Hans""#))
                return ProviderResponse(data: try JSONEncoder().encode(["questions": items]))
            }
            do {
                _ = try await ai.exercises(course: course, lesson: lesson)
                XCTAssertTrue(valid)
            } catch ProviderFailure.message(let key) {
                XCTAssertFalse(valid)
                XCTAssertEqual(key, "ai.invalid")
            }
        }
    }

    @MainActor
    func testSharedGenerationContractsAndScopedRevision() async throws {
        let outline = #"{"title":"Shapes","targetLanguage":null,"criteria":["Name circles"],"branches":[{"title":"Recognition","targetLevel":2,"levels":["Spot","Label","Compare","Apply","Teach"]}],"chapters":[{"title":"Round shapes","summary":"Comparing shapes","lessons":[{"title":"Circles","points":[{"title":"Curves","priority":0,"branchIndex":0}]},{"title":"Discs","points":[{"title":"Area","priority":1,"branchIndex":0}]}]}]}"#
        let defaultsName = "BoLearn.ProviderTests." + UUID().uuidString
        let defaults = UserDefaults(suiteName: defaultsName)!
        defer { defaults.removePersistentDomain(forName: defaultsName) }
        defaults.set("ko", forKey: "uiLanguage")
        let generated = AIService(defaults: defaults) { _, _ in ProviderResponse(data: Data(outline.utf8)) }
        XCTAssertFalse(generated.isConfigured)
        let generatedOutline = try await generated.outline(goal: "Classify shapes", background: "Beginner")
        XCTAssertNil(generatedOutline.usage)
        XCTAssertNil(generatedOutline.metadata["inputTokens"])
        let course = generatedOutline.value
        XCTAssertEqual(course.language, "ko")
        XCTAssertNil(course.targetLanguage)
        let chapter = course.chapters[0], lesson = chapter.lessons[0]
        XCTAssertEqual(lesson.points[0].branchID, course.branches[0].id)
        defaults.set("en", forKey: "uiLanguage")
        let revised = AIService(defaults: defaults) { system, prompt in
            XCTAssertTrue(system.contains("English"))
            XCTAssertTrue(prompt.contains(#""contentLanguage":"en""#))
            return ProviderResponse(data: Data(#"{"title":"New point","points":[{"title":"Radius","priority":1,"branchIndex":0}]}"#.utf8),
                                    usage: TokenUsage(input: 128, output: 33))
        }
        let revision = try await revised.revise(course: course, chapter: chapter, lesson: lesson, instruction: "Add radius", expand: true)
        XCTAssertEqual(revision.metadata["outputTokens"], "33")
        let result = revision.value
        XCTAssertEqual(result.id, chapter.id)
        XCTAssertEqual(result.lessons[1], chapter.lessons[1])
        XCTAssertEqual(result.lessons[0].id, lesson.id)
        XCTAssertNotEqual(result.lessons[0].revision, lesson.revision)
        XCTAssertEqual(result.lessons[0].points.dropLast(), lesson.points[...])
        let malformed = AIService(defaults: defaults) { _, _ in
            ProviderResponse(data: Data(outline.replacingOccurrences(of: #""branchIndex":0"#, with: #""branchIndex":17"#).utf8))
        }
        do { _ = try await malformed.outline(goal: "Demo", background: ""); XCTFail("Unknown branch accepted") }
        catch ProviderFailure.message(let key) { XCTAssertEqual(key, "ai.invalid") }
    }
}

// URLProtocol responds in process: the exact official URL, HTTP auth and JSON payload are
// exercised without a network connection, API balance or access to a personal Keychain.
private final class SyntheticDeepSeek: URLProtocol {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        do {
            guard request.url?.host == "api.deepseek.com", request.url?.path == "/chat/completions",
                  request.value(forHTTPHeaderField: "Authorization") == "Bearer fictional-test-key",
                  request.httpMethod == "POST" else { throw URLError(.badURL) }
            let body: Data
            if let data = request.httpBody { body = data }
            else if let stream = request.httpBodyStream {
                stream.open(); defer { stream.close() }
                var data = Data(), buffer = [UInt8](repeating: 0, count: 4096)
                while true {
                    let count = stream.read(&buffer, maxLength: buffer.count)
                    if count == 0 { break }
                    guard count > 0 else { throw URLError(.cannotDecodeContentData) }
                    data.append(contentsOf: buffer.prefix(count))
                }
                body = data
            } else { throw URLError(.badServerResponse) }
            guard let input = try JSONSerialization.jsonObject(with: body) as? [String:Any],
                  input["reasoning_effort"] as? String == "low",
                  (input["response_format"] as? [String:String])?["type"] == "json_object",
                  let messages = input["messages"] as? [[String:String]], messages.count == 2 else {
                throw URLError(.cannotParseResponse)
            }
            let system = messages[0]["content"] ?? "", prompt = messages[1]["content"] ?? ""
            let content: String
            if system.contains("You are designing a course") {
                content = #"{"title":"Paper shapes","criteria":["Recognize circles"],"branches":[{"title":"Circles","targetLevel":1,"levels":["Spot","Name","Draw","Apply","Teach"]}],"chapters":[{"title":"Shape names","summary":"Identify a shape","lessons":[{"title":"Round shapes","points":[{"title":"Circle","priority":0,"branchIndex":0}]}]}]}"#
            } else if system.contains("Design the practice set") || system.contains("Create a fresh assessment") {
                struct PointInput: Decodable { let id: UUID }
                struct LessonInput: Decodable { let points: [PointInput] }
                let points: [PointInput]
                if let range = prompt.range(of: "\nCandidate points: ") {
                    points = try JSONDecoder().decode([PointInput].self, from: Data(prompt[range.upperBound...].utf8))
                } else {
                    // A repair request appends the rejection after the lesson object.
                    let lessonPart = prompt.components(separatedBy: "\nLesson: ").last ?? ""
                    let raw = lessonPart.components(separatedBy: "\n\nYour previous reply").first ?? ""
                    points = try JSONDecoder().decode(LessonInput.self, from: Data(raw.utf8)).points
                }
                guard let point = points.first else { throw URLError(.cannotDecodeContentData) }
                content = """
                {"questions":[{"id":"\(UUID())","pointID":"\(point.id)","kind":"single","prompt":"Which is round?","options":["Circle","Square"],"correctIndices":[0],"explanation":"A circle is round."}]}
                """
            } else { content = #"{"text":"A circle is round."}"# }
            let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: "HTTP/1.1",
                                           headerFields: ["Content-Type":"application/json"])!
            let output = system.contains("You are designing a course") ? 71 : (system.contains("Design the practice set") ? 53 : 29)
            let data = try JSONSerialization.data(withJSONObject: ["choices":[["finish_reason":"stop","message":["content":content]]],
                                                                  "usage":["prompt_tokens":180,"prompt_cache_hit_tokens":55,"completion_tokens":output]])
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch { client?.urlProtocol(self, didFailWithError: error) }
    }
    override func stopLoading() {}
}

extension ProviderTests {
    @MainActor
    func testDeepSeekStreamReportsPublicProgressAndExactFinalUsage() async throws {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.protocolClasses = [SyntheticCompletionStream.self]
        let transport = URLSession(configuration: cfg)
        defer { transport.invalidateAndCancel() }
        var stages: [AIGenerationStage] = []
        let response = try await DeepSeekClient.generate(key: "sample", body: [:], transport: transport) { stages.append($0) }
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: response.data) as? [String: String])
        XCTAssertEqual(json, ["approach":"Use a \"mirror\".", "text":"Sample."])
        XCTAssertEqual(stages, [.contacting, .generating, .planning, .receiving, .approach("Use a \"mirror\"."), .usage(TokenUsage(input: 130, output: 38))])
        XCTAssertEqual(response.usage, TokenUsage(input: 130, output: 38))

        for key in ["incomplete", "length"] {
            do { _ = try await DeepSeekClient.generate(key: key, body: [:], transport: transport) { _ in }; XCTFail("Accepted incomplete generation") }
            catch ProviderFailure.message(let issue) { XCTAssertEqual(issue, "ai.invalid") }
        }
        let fallback = try await DeepSeekClient.generate(key: "json", body: [:], transport: transport) { _ in }
        XCTAssertEqual(String(decoding: fallback.data, as: UTF8.self), "Sample.")
        XCTAssertNil(fallback.usage)

        let began = expectation(description: "Stream produced its first provider activity")
        let pending = Task {
            try await DeepSeekClient.generate(key: "wait", body: [:], transport: transport) {
                if $0 == .planning { began.fulfill() }
            }
        }
        await fulfillment(of: [began], timeout: 4)
        pending.cancel()
        do { _ = try await pending.value; XCTFail("A cancelled stream produced a result") }
        catch is CancellationError {}
    }

    @MainActor
    func testSyntheticDeepSeekHTTPAcrossTheLearningFlow() async throws {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.protocolClasses = [SyntheticDeepSeek.self]
        let transport = URLSession(configuration: cfg)
        defer { transport.invalidateAndCancel() }
        let defaultsName = "BoLearn.ProviderHTTPTests." + UUID().uuidString
        let defaults = UserDefaults(suiteName: defaultsName)!
        defer { defaults.removePersistentDomain(forName: defaultsName) }
        defaults.set("en", forKey: "uiLanguage")
        let ai = AIService(defaults: defaults) { system, prompt in
            let isOutline = system.contains("You are designing a course")
            XCTAssertTrue(system.contains(isOutline ? "English" : "Korean (한국어)"))
            XCTAssertTrue(prompt.contains(isOutline ? #""contentLanguage":"en""# : #""contentLanguage":"ko""#))
            let model = AIModel(id: "synthetic-model", efforts: ["low"])
            let body = DeepSeekClient.body(model: model, effort: "low", system: system, prompt: prompt)
            let response = try await DeepSeekClient.request(path: "chat/completions", key: "fictional-test-key",
                                                            body: body, transport: transport)
            return try DeepSeekClient.content(response)
        }
        let outline = try await ai.outline(goal: "Paper shapes", background: "")
        XCTAssertEqual(outline.usage, TokenUsage(input: 180, output: 71))
        XCTAssertEqual(outline.metadata["inputTokens"], "180")
        let course = outline.value
        let lesson = course.chapters[0].lessons[0]
        defaults.set("ko", forKey: "uiLanguage")
        async let pendingArticle = ai.lecture(course: course, lesson: lesson)
        async let pendingQuestions = ai.exercises(course: course, lesson: lesson)
        let (article, questions) = try await (pendingArticle, pendingQuestions)
        XCTAssertFalse(article.value.isEmpty)
        XCTAssertEqual(article.metadata["outputTokens"], "29")
        XCTAssertEqual(questions.value.map(\.pointID), lesson.points.map(\.id))
        XCTAssertEqual(questions.metadata["outputTokens"], "53")
        let answer = try await ai.assistant(course: course, lesson: lesson, context: article.value, question: "What is round?")
        XCTAssertFalse(answer.isEmpty)
        let challenge = try await ai.challenge(course: course, branch: course.branches[0], level: 1)
        XCTAssertEqual(challenge.first?.pointID, lesson.points[0].id)
        XCTAssertEqual(course.language, "en")
        var extra = lesson
        extra.points.append(KnowledgePoint(title: "Radius", priority: 1, branchID: course.branches[0].id))
        do { _ = try await ai.exercises(course: course, lesson: extra); XCTFail("Missing coverage was accepted") }
        catch ProviderFailure.message(let issue) { XCTAssertEqual(issue, "ai.invalid") }
    }
}

private final class SyntheticCompletionStream: URLProtocol {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        let key = request.value(forHTTPHeaderField: "Authorization")
        let json = key == "Bearer json"
        let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: "HTTP/1.1",
                                       headerFields: ["Content-Type": json ? "application/json" : "text/event-stream"])!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        if json {
            client?.urlProtocol(self, didLoad: Data(#"{"choices":[{"finish_reason":"stop","message":{"content":"Sample."}}]}"#.utf8))
        } else {
            func chunk(_ delta: [String: String], reason: String? = nil, usage: [String: Int]? = nil) {
                var choice: [String: Any] = ["delta": delta]
                if let reason { choice["finish_reason"] = reason }
                var object: [String: Any] = ["choices":[choice]]
                if let usage { object["usage"] = usage }
                let data = try! JSONSerialization.data(withJSONObject: object)
                client?.urlProtocol(self, didLoad: Data("data: ".utf8) + data + Data("\n\n".utf8))
            }
            chunk(["reasoning_content":#"{"approach":"This field is private."}"#])
            if key == "Bearer wait" { return }
            chunk(["content":#"{"approach":"Use a \"mir"#])
            chunk(["content":#"ror\".","text":"Sample."}"#])
            chunk([:], reason: key == "Bearer length" ? "length" : "stop", usage: ["prompt_tokens":130, "completion_tokens":38])
            if key != "Bearer incomplete" { client?.urlProtocol(self, didLoad: Data("data: [DONE]\n\n".utf8)) }
        }
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}
