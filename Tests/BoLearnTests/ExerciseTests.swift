import Foundation
import XCTest
@testable import BoLearn

final class ExerciseTests: XCTestCase {
    func testChoiceShapeAndScoring() throws {
        let point = UUID()
        var q = PracticeQuestion(id: UUID(), pointID: point, kind: .multiple, prompt: "Pick two",
                                 options: ["First", "Second", "Third"], correctIndices: [2, 0], explanation: "Two apply.")
        XCTAssertNoThrow(try q.validateShape(pointIDs: [point]))
        XCTAssertTrue(q.matches([0, 2])); XCTAssertFalse(q.matches([0]))
        q.correctIndices = [2, 2]
        XCTAssertThrowsError(try q.validateShape(pointIDs: [point]))
        q.kind = .listening; q.correctIndices = [0]; q.options += ["Fourth"]
        XCTAssertThrowsError(try q.validateShape(pointIDs: [point]))
    }

    func testReviewTimingAndRestartQueue() throws {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = try XCTUnwrap(TimeZone(secondsFromGMT: 0))
        let now = Date(timeIntervalSince1970: 1_735_732_800)
        let course = Course(title: "Fictional exercise")
        let word = PracticeQuestion(id: UUID(), pointID: UUID(), kind: .word, prompt: "Choose",
                                    options: ["A", "B", "C", "D"], correctIndices: [1], explanation: "B",
                                    term: "出口", reading: "でぐち", meaning: "exit", example: "出口はこちらです。")
        let item = JapaneseItem(question: word)
        XCTAssertEqual(JapaneseReview.queue(pool: [item], events: [], limit: 1, now: now, calendar: cal).count, 1)
        let tr = JapaneseReview.next(previous: 1, correct: true, guessed: false, sameDay: false, now: now, calendar: cal)
        XCTAssertEqual(tr.stage, 2)
        XCTAssertEqual(cal.dateComponents([.day], from: cal.startOfDay(for: now), to: tr.due).day, 7)
        XCTAssertEqual(JapaneseReview.next(previous: 2, correct: true, guessed: true, sameDay: false, now: now, calendar: cal).stage, 0)
        XCTAssertEqual(JapaneseReview.next(previous: 0, correct: true, guessed: false, sameDay: true, now: now, calendar: cal).stage, 0)
        var e = StudyEvent(date: now, kind: "japaneseReview", courseID: course.id,
                           details: ["cardID": item.cardID, "due": ISO8601DateFormatter().string(from: tr.due),
                                     "retryPending": "true", "isNew": "true"])
        XCTAssertEqual(JapaneseReview.queue(pool: [item], events: [e], limit: 0, now: now, calendar: cal).count, 1)
        e.details["retryPending"] = "false"
        XCTAssertTrue(JapaneseReview.queue(pool: [item], events: [e], limit: 0, now: now, calendar: cal).isEmpty)
        XCTAssertEqual(JapaneseReview.queue(pool: [item], events: [e], limit: 0, now: tr.due, calendar: cal).count, 1)
        var archived = e
        archived.lessonID = UUID(); archived.revision = UUID()
        XCTAssertEqual(JapaneseReview.activeEvents([archived, e], course: course).map(\.id), [e.id])
    }

    func testOfflineJapaneseModesAndSceneProgression() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(secondsFromGMT: 0))
        let now = Date(timeIntervalSince1970: 1_735_732_800)
        for language in ["en", "ja", "ko", "zh-Hans"] {
            let pool = JapaneseSeeds.items(language: language)
            XCTAssertEqual(Set(pool.map(\.id)).count, pool.count)
            for item in pool { try item.question.validateShape(pointIDs: [item.question.pointID]) }
            let firstDay = JapaneseReview.queue(pool: pool, events: [], limit: 5, now: now, calendar: calendar)
            XCTAssertTrue([PracticeKind.word, .context, .listening].allSatisfy(firstDay.map(\.question.kind).contains))
            XCTAssertEqual(firstDay.filter { $0.question.kind.isVocabulary }.count, 5)
            let scene = firstDay.filter { $0.question.kind == .grammar }
            XCTAssertEqual(scene.map(\.question.sceneStep), [1, 2])
            XCTAssertEqual(Set(scene.map(\.scene)).count, 1)
            let answered = StudyEvent(date: now, kind: "japaneseReview", courseID: UUID(),
                                      details: ["cardID": scene[0].cardID, "gradeMode": "grammar", "scene": scene[0].scene,
                                                "questionID": scene[0].id.uuidString])
            let resumed = JapaneseReview.queue(pool: pool, events: [answered], limit: 0, now: now, calendar: calendar)
            XCTAssertEqual(resumed.map(\.id), [scene[1].id])
            let tomorrow = try XCTUnwrap(calendar.date(byAdding: .day, value: 1, to: now))
            let nextScene = JapaneseReview.queue(pool: pool, events: [answered], limit: 0, now: tomorrow, calendar: calendar)
            XCTAssertEqual(nextScene.count, 2); XCTAssertNotEqual(nextScene.first?.scene, scene[0].scene)
        }
    }

    @MainActor func testStarterDeckUsesCurrentLanguageOnlyWhenCreated() async throws {
        let repository = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: repository, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: repository) }
        let store = LearningStore()
        try store.open(repository: repository)
        let course = Course(title: "Sample Japanese", language: "en", targetLanguage: "ja")
        try store.save(course)
        let path = JapaneseReview.starterPath(course.id)
        _ = try JapaneseReview.pool(store: store, course: course, language: "ja")
        XCTAssertNil(try store.privateFile(relativePath: path), "Reading the dashboard must not initialize a deck")
        let original = try JapaneseReview.pool(store: store, course: course, initializeStarter: true, language: "ko").map(\.question)
        XCTAssertNotNil(try store.privateFile(relativePath: path))
        XCTAssertEqual(original, JapaneseSeeds.items(language: "ko").map(\.question))
        let reopened = LearningStore()
        try reopened.open(repository: repository)
        let saved = try XCTUnwrap(reopened.courses.first)
        XCTAssertEqual(saved.language, "en")
        let after = try JapaneseReview.pool(store: reopened, course: saved, initializeStarter: true, language: "ja").map(\.question)
        XCTAssertEqual(after, original)
    }

    func testHintForInactiveQuestionTargetsOnlyItsPendingDraft() {
        let first = UUID(), second = UUID()
        var draft = PracticeDraft(questionID: second, items: [first.uuidString: AttemptDraft(), second.uuidString: AttemptDraft()])
        XCTAssertTrue(draft.rememberHint(for: first))
        XCTAssertTrue(draft.items[first.uuidString]?.hinted == true)
        XCTAssertFalse(draft.items[second.uuidString]?.hinted == true)
        draft.items[first.uuidString]?.submitted = true
        XCTAssertFalse(draft.rememberHint(for: first))
        XCTAssertFalse(draft.rememberHint(for: UUID()))
    }

    func testWorkspaceScopedRunRemovesJobAndRetainsOnlyPrivateCache() async throws {
        try needGo()
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let result = try await GoRunner.run(code: "package main\nfunc main(){println(7)}", inputs: [""], workDirectory: root)
        XCTAssertTrue(result[0].passed, result[0].stderr)
        let names = try FileManager.default.contentsOfDirectory(atPath: root.path)
        XCTAssertEqual(names, ["go-build-cache"])
    }

    func testPathToolchainDiscovery() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        for part in ["src/runtime", "pkg/tool", "bin"] {
            try FileManager.default.createDirectory(at: root.appendingPathComponent(part), withIntermediateDirectories: true)
        }
        let go = root.appendingPathComponent("bin/go")
        try Data().write(to: go)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: go.path)
        let actual = try XCTUnwrap(GoRunner.locateToolchain(environment: ["PATH": go.deletingLastPathComponent().path]))
        XCTAssertEqual(actual.lastPathComponent, "go")
        XCTAssertEqual(actual.deletingLastPathComponent().deletingLastPathComponent().lastPathComponent, root.lastPathComponent)
    }

    private func needGo() throws {
        try XCTSkipUnless(GoRunner.locateToolchain() != nil,
                          "Local Go toolchain is required for the integration case.")
    }

    func testGoExecutionAndReferenceValidation() async throws {
        try needGo()
        let code = """
        package main
        import "fmt"
        func main() {
            var n int
            fmt.Scan(&n)
            fmt.Println(n * 2)
        }
        """
        let results = try await GoRunner.run(code: code, inputs: ["21", "0"])
        XCTAssertEqual(results.map(\.status), [0, 0], results.map(\.stderr).joined())
        XCTAssertEqual(results.map(\.stdout), ["42\n", "0\n"])
        XCTAssertTrue(GoRunner.matches("42\r\n", expected: "42"))
        XCTAssertFalse(GoRunner.matches("42 \n", expected: "42"))
        let p = KnowledgePoint(title: "Integer", priority: 0, branchID: UUID())
        var q = PracticeQuestion(id: UUID(), pointID: p.id, kind: .go, prompt: "Double an integer", explanation: "Multiply by two.",
                                 starterCode: code, referenceCode: code, inputFormat: "One integer", outputFormat: "One integer",
                                 cases: [GoCase(input: "3", expected: "6", isSample: true), GoCase(input: "0", expected: "0", isSample: false)])
        try await PracticeQuestion.validate([q], points: [p])
        q.cases?[0].expected = "7"
        do { try await PracticeQuestion.validate([q], points: [p]); XCTFail("Inconsistent reference must be rejected") } catch is ExerciseError {}
    }

    func testGoRuntimeIsolationAndLimits() async throws {
        try needGo()
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("bolearn-fixture-" + UUID().uuidString)
        try Data("fictional fixture".utf8).write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }
        let code = """
        package main
        import ("fmt"; "net"; "os"; "os/exec"; "strings"; "time")
        func main() {
            var mode string; fmt.Scan(&mode)
            switch mode {
            case "access":
                var path string; fmt.Scan(&path)
                _, readErr := os.ReadFile(path)
                writeErr := os.WriteFile("output", []byte("fixture"), 0600)
                socket, netErr := net.Listen("tcp", "127.0.0.1:0")
                if socket != nil { socket.Close() }
                childErr := exec.Command("/bin/echo", "fixture").Run()
                fmt.Println(readErr != nil, writeErr != nil, netErr != nil, childErr != nil)
            case "delay": time.Sleep(15*time.Second)
            case "output": fmt.Print(strings.Repeat("a", 100000))
            }
        }
        """
        let results = try await GoRunner.run(code: code, inputs: ["access " + file.path, "delay", "output"])
        XCTAssertEqual(results[0].stdout, "true true true true\n", results[0].stderr)
        XCTAssertEqual(results[0].status, 0)
        XCTAssertFalse(results[1].passed); XCTAssertLessThan(results[1].seconds, 8)
        XCTAssertFalse(results[2].passed); XCTAssertLessThanOrEqual(results[2].stdout.utf8.count, GoRunner.maxOutput)
    }
}
