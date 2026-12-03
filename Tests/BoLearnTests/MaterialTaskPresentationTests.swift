import SwiftUI
import XCTest
@testable import BoLearn

@MainActor
final class MaterialTaskPresentationTests: XCTestCase {
    func testReportedTotalsPreserveZeroAndDoNotOverflow() throws {
        XCTAssertNil(ReportedTokens([]))
        XCTAssertEqual(try XCTUnwrap(ReportedTokens([TokenUsage(input: 0, output: 0)])).total, 0)
        let maximum = TokenUsage(input: Int.max, output: Int.max)
        let totals = try XCTUnwrap(ReportedTokens([maximum, maximum]))
        XCTAssertEqual(totals.input, Decimal(Int.max) * 2)
        XCTAssertEqual(totals.output, Decimal(Int.max) * 2)
        XCTAssertEqual(totals.total, Decimal(Int.max) * 4)
    }

    func testHistoricalUsageDeduplicatesCompletedAttemptsAndIncludesPartialUsage() throws {
        let course = UUID(), scope = UUID(), run = UUID()
        let ok = UUID(), failed = UUID(), interrupted = UUID()
        func event(_ kind: String, _ data: [String: String]) -> StudyEvent {
            var details = data
            details["batchRunID"] = run.uuidString
            return StudyEvent(kind: kind, courseID: course, details: details)
        }
        let events = [
            event("batchGenerationStarted", ["batchScopeID": scope.uuidString, "plannedRequests": "3"]),
            event("generatedLecture", ["batchAttemptID": ok.uuidString, "inputTokens": "100", "outputTokens": "20"]),
            event("batchMaterialAttempt", ["attemptID": ok.uuidString, "outcome": "succeeded", "usageComplete": "true",
                                           "inputTokens": "100", "outputTokens": "20"]),
            event("batchMaterialAttempt", ["attemptID": failed.uuidString, "outcome": "cancelled", "usageComplete": "false",
                                           "inputTokens": "80", "outputTokens": "5"]),
            event("generatedExercises", ["batchAttemptID": interrupted.uuidString, "inputTokens": "60", "outputTokens": "10"]),
            event("batchMaterialAttempt", ["attemptID": UUID().uuidString, "outcome": "failed"])
        ]
        let summary = try XCTUnwrap(BatchUsageSummary(events: events, courseID: course, scopeID: scope))
        XCTAssertEqual(summary.completed, 2)
        XCTAssertEqual(summary.requests, 4)
        XCTAssertEqual(summary.reports.count, 3)
        XCTAssertEqual(summary.partialReports, 1)
        XCTAssertEqual(try XCTUnwrap(ReportedTokens(summary.reports)).total, 275)
    }

    func testTaskCenterAndBatchDetailInEveryLanguageAndAppearance() async throws {
        guard Snapshot.directory != nil else { return }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("bolearn-tasks-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = LearningStore()
        try store.open(repository: folder)
        let ai = AIService(defaults: try XCTUnwrap(UserDefaults(suiteName: "BoLearn.task-presentation." + UUID().uuidString)))
        let queue = MaterialQueue { _, _, _, _, _, _, progress in
            progress(.receiving)
            progress(.usage(TokenUsage(input: 11740, output: 816)))
            try await Task.sleep(for: .seconds(90))
        }
        defer { for job in queue.jobs { queue.cancel(job) } }
        for (name, chapterTitle) in [("Geometric optics", "Lenses and focal length"), ("Ceramic glazing", "Mixing a test glaze"),
                                     ("Weather maps", "Pressure and fronts"), ("Everyday Japanese", "At the ticket counter")] {
            let lesson = Lesson(title: chapterTitle)
            let chapter = Chapter(title: chapterTitle, lessons: [lesson])
            let course = Course(title: name, chapters: [chapter])
            try store.save(course)
            queue.enqueue(store: store, ai: ai, course: course, scope: BatchScope(id: chapter.id, title: chapterTitle, lessons: [lesson]),
                          items: [BatchItem(lesson: lesson, reading: true), BatchItem(lesson: lesson, reading: false)])
        }
        for _ in 0..<100 where queue.jobs.filter({ !$0.usageReports.isEmpty }).count < 3 {
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertEqual(queue.jobs.filter { !$0.usageReports.isEmpty }.count, 3)
        let running = try XCTUnwrap(queue.jobs.first)
        let waiting = try XCTUnwrap(queue.jobs.last)
        XCTAssertEqual(waiting.state, .queued)
        let size = CGSize(width: 800, height: 645)
        for language in ["zh-Hans", "en", "ja", "ko"] {
            for dark in [false, true] {
                let variant = language + (dark ? "-dark" : "-light")
                try Snapshot.write("material-tasks-" + variant, size: size, dark: dark, language: language) {
                    MaterialTasksView(store: store, ai: ai, queue: queue).environment(\.outlineWindowSize, size)
                }
                try Snapshot.write("material-task-detail-" + variant, size: size, dark: dark, language: language) {
                    MaterialJobDetail(store: store, queue: queue, job: running, back: {})
                        .environment(\.outlineWindowSize, size)
                }
            }
        }
        try Snapshot.write("material-task-waiting", size: size) {
            MaterialJobDetail(store: store, queue: queue, job: waiting).environment(\.outlineWindowSize, size)
        }

        let course = try XCTUnwrap(store.courses.first(where: { $0.id == waiting.courseID }))
        let item = try XCTUnwrap(waiting.items.first)
        let terminal = MaterialQueue { library, _, c, material, run, attempt, progress in
            progress(.usage(TokenUsage(input: 110, output: 35)))
            if material.reading {
                try library.saveLecture("A fictional example.", course: c.id, lesson: material.lesson)
                try library.record("generatedLecture", course: c.id, lesson: material.lesson, details: [
                    "batchRunID": run.uuidString, "batchAttemptID": attempt.uuidString, "inputTokens": "110", "outputTokens": "35"
                ])
            } else { throw NSError(domain: "SyntheticFixture", code: 1, userInfo: [
                NSLocalizedDescriptionKey: "The sample provider stopped responding."
            ]) }
        }
        let finished = terminal.enqueue(store: store, ai: ai, course: course, scope: waiting.scope, items: [item])
        for _ in 0..<100 where finished.state != .finished { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertEqual(finished.state, .finished)
        try Snapshot.write("material-task-finished", size: size) {
            MaterialJobDetail(store: store, queue: terminal, job: finished).environment(\.outlineWindowSize, size)
        }
        let failed = terminal.enqueue(store: store, ai: ai, course: course, scope: waiting.scope,
                                      items: [BatchItem(lesson: item.lesson, reading: false)])
        for _ in 0..<100 where failed.state != .failed { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertEqual(failed.state, .failed)
        XCTAssertEqual(failed.partialReports, 1)
        try Snapshot.write("material-task-failed-other-scope", size: size) {
            MaterialJobDetail(store: store, queue: terminal, job: failed,
                              requestedScope: BatchScope(id: course.id, title: course.title, lessons: course.lessons))
                .environment(\.outlineWindowSize, size)
        }
        terminal.cancel(failed)
    }
}
