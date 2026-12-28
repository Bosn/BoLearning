import Foundation
import XCTest
@testable import BoLearn

final class ModelEndpointTests: XCTestCase {
    func testAllPresetsAndAuthentication() throws {
        var identities = Set<String>()
        for provider in AIProvider.allCases {
            XCTAssertTrue(catalogContains("ai." + provider.rawValue))
            if provider == .codex || provider == .custom { continue }
            let endpoint = try XCTUnwrap(ModelEndpoint(provider))
            XCTAssertTrue(identities.insert(endpoint.identity).inserted)
            let key = "fictional-example"
            let catalog = try endpoint.request(key: key)
            let call = try endpoint.request(key: key, model: "sample", system: "Only JSON", prompt: "A lesson")
            XCTAssertEqual(catalog.url?.lastPathComponent, "models")
            XCTAssertEqual(call.url?.host, endpoint.base.host)
            XCTAssertFalse(try XCTUnwrap(call.url?.absoluteString).contains(key))
            if provider == .ollama {
                XCTAssertEqual(call.url?.host, "localhost")
                XCTAssertNil(call.value(forHTTPHeaderField: "Authorization"))
            } else {
                XCTAssertEqual(call.url?.scheme, "https")
                XCTAssertThrowsError(try endpoint.request(key: ""))
                if provider == .anthropic {
                    XCTAssertEqual(call.value(forHTTPHeaderField: "x-api-key"), key)
                    XCTAssertEqual(call.url?.lastPathComponent, "messages")
                } else {
                    XCTAssertEqual(call.value(forHTTPHeaderField: "Authorization"), "Bearer " + key)
                    XCTAssertEqual(call.url?.lastPathComponent, [.grok, .openAI].contains(provider) ? "responses" : "completions")
                }
            }
            let json = try JSONSerialization.jsonObject(with: XCTUnwrap(call.httpBody)) as? [String: Any]
            XCTAssertEqual(json?["model"] as? String, "sample")
        }
    }

    func testResponsesAndFailures() throws {
        let claude = try XCTUnwrap(ModelEndpoint(.anthropic))
        let response = try claude.decode(Data(#"{"stop_reason":"end_turn","content":[{"type":"thinking","text":"ignored"},{"type":"text","text":"{}"}],"usage":{"input_tokens":42,"output_tokens":3}}"#.utf8))
        XCTAssertEqual(response.data, Data("{}".utf8))
        XCTAssertEqual(response.usage, TokenUsage(input: 42, output: 3))
        XCTAssertThrowsError(try claude.decode(Data(#"{"stop_reason":"max_tokens","content":[]}"#.utf8)))
        let openAI = try XCTUnwrap(ModelEndpoint(.openAI))
        let ready = try openAI.decode(Data(#"{"status":"completed","output":[{"type":"message","content":[{"type":"output_text","text":"{}"}]}]}"#.utf8))
        XCTAssertEqual(ready.data, Data("{}".utf8))
        XCTAssertThrowsError(try openAI.decode(Data(#"{"status":"incomplete","output":[]}"#.utf8)))
        let compatible = try XCTUnwrap(ModelEndpoint(.gemini))
        let catalog = try compatible.models(Data(#"{"data":[{"id":"demo-embedding"},{"id":"demo"},{"id":"demo"}]}"#.utf8))
        XCTAssertEqual(catalog.map(\.id), ["demo"])
        let reply = try compatible.decode(Data(#"{"choices":[{"finish_reason":"stop","message":{"content":"{}"}}]}"#.utf8))
        XCTAssertEqual(reply.data, Data("{}".utf8))
    }

    @MainActor func testDestinationAndPermissionIsolation() throws {
        for base in ["http://example.invalid", "https://a:b@example.invalid", "https://example.invalid/?key=sample",
                     "https://example.invalid/#fragment", "file:///no", "relative", ""] {
            XCTAssertNil(ModelEndpoint(.custom, custom: base))
        }
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let ai = AIService(defaults: defaults)
        ai.selection = .openAI
        ai.modelID = "first"
        XCTAssertFalse(ai.allowsRequests)
        ai.allowsRequests = true
        let task = ai.forMaterialTask()
        XCTAssertTrue(task.allowsRequests)
        ai.selection = .custom
        XCTAssertFalse(task.allowsRequests)
        ai.customURL = "https://example.invalid/v1/"
        ai.allowsRequests = true
        ai.modelID = "second"
        XCTAssertFalse(task.allowsRequests)
        ai.customURL = "https://other.invalid/v1"
        XCTAssertFalse(ai.allowsRequests)
        XCTAssertEqual(ai.modelID, "")
        ai.selection = .openAI
        XCTAssertEqual(ai.modelID, "first")
        XCTAssertFalse(ai.allowsRequests)
        XCTAssertEqual(AIService(defaults: defaults).modelID, "first")
    }
}
