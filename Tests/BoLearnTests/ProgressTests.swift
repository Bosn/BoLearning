import XCTest

@testable import BoLearn

final class ProgressTests: XCTestCase {
    func testLanguagePreferenceOrderingAndExplicitOverride() {
        XCTAssertEqual(AppLanguage.resolve("system", preferred: ["fr-CA", "ko-KR", "en-US"]), "ko")
        XCTAssertEqual(AppLanguage.resolve("ja", preferred: ["zh-CN"]), "ja")
        XCTAssertEqual(AppLanguage.resolve("system", preferred: ["fr"]), "zh-Hans")
    }

    func testBatchUsageCountsOnlyCompletionsInLatestScopedRun() throws {
        let course = UUID()
        let chapter = UUID()
        let otherCourse = UUID()
        let previousRun = UUID()
        let run = UUID()
        let wholeCourseRun = UUID()

        func started(_ run: UUID, course: UUID, scope: UUID, planned: Int) -> StudyEvent {
            StudyEvent(kind: "batchGenerationStarted", courseID: course, details: [
                "batchRunID": run.uuidString, "batchScopeID": scope.uuidString, "plannedRequests": String(planned),
            ])
        }
        func generated(_ kind: String, course: UUID, run: UUID?, input: Int?, output: Int?) -> StudyEvent {
            var details = [String: String]()
            details["batchRunID"] = run?.uuidString
            details["inputTokens"] = input.map { String($0) }
            details["outputTokens"] = output.map { String($0) }
            return StudyEvent(kind: kind, courseID: course, details: details)
        }
        var events = [
            generated("generatedLecture", course: course, run: nil, input: 60, output: 12),
            started(previousRun, course: course, scope: chapter, planned: 1),
            generated("generatedLecture", course: course, run: previousRun, input: 70, output: 20),
            started(run, course: course, scope: chapter, planned: 4),
            generated("generatedLecture", course: course, run: run, input: 80, output: 0),
            generated("generatedExercises", course: course, run: run, input: nil, output: nil),
            generated("generatedLecture", course: course, run: run, input: 90, output: nil),
            started(wholeCourseRun, course: course, scope: course, planned: 1),
            generated("generatedExercises", course: course, run: wholeCourseRun, input: 100, output: 5),
            started(UUID(), course: otherCourse, scope: chapter, planned: 2),
            generated("generatedExercises", course: otherCourse, run: run, input: 110, output: 6),
        ]
        let summary = try XCTUnwrap(BatchUsageSummary(events: events, courseID: course, scopeID: chapter))
        XCTAssertEqual(summary.planned, 4)
        XCTAssertEqual(summary.completed, 3)
        XCTAssertEqual(summary.reports, [TokenUsage(input: 80, output: 0)])

        events.append(started(UUID(), course: course, scope: chapter, planned: 1))
        let stopped = try XCTUnwrap(BatchUsageSummary(events: events, courseID: course, scopeID: chapter))
        XCTAssertEqual(stopped.planned, 1)
        XCTAssertEqual(stopped.completed, 0)
        XCTAssertTrue(stopped.reports.isEmpty)
    }

    func testChallengeRequiresIndependentFirstAnswersForEveryItem() {
        let a = UUID()
        let b = UUID()
        let course = UUID()
        func answer(_ id: UUID, correct: Bool, hinted: Bool = false) -> StudyEvent {
            StudyEvent(
                kind: "answer", courseID: course,
                details: ["questionID": id.uuidString, "correct": String(correct), "hinted": String(hinted)])
        }
        XCTAssertTrue(
            qualifiesForLevel(
                questionIDs: [a, b], attempts: [answer(a, correct: true), answer(b, correct: true)]))
        XCTAssertFalse(qualifiesForLevel(questionIDs: [a, b], attempts: [answer(a, correct: true)]))
        XCTAssertFalse(
            qualifiesForLevel(
                questionIDs: [a], attempts: [answer(a, correct: false), answer(a, correct: true)]))
        XCTAssertFalse(
            qualifiesForLevel(questionIDs: [a], attempts: [answer(a, correct: true, hinted: true)]))
    }

    @MainActor func testEvidenceAndReviewSurviveReloadAndExcludeReplacedLesson() throws {
        let repo = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: repo, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: repo) }
        let store = LearningStore()
        try store.open(repository: repo)
        let branch = SkillBranch(
            title: "Arithmetic", targetLevel: 2, levels: ["Read", "Solve", "Apply", "Compare", "Explain"])
        let point = KnowledgePoint(title: "Add", priority: 0, branchID: branch.id)
        let lesson = Lesson(title: "Addition", points: [point])
        var course = Course(
            title: "Numbers", goal: "Add integers", criteria: ["Add two integers"],
            chapters: [Chapter(title: "Basics", lessons: [lesson])], branches: [branch])
        try store.save(course)
        let question = PracticeQuestion(
            id: UUID(), pointID: point.id, kind: .single, prompt: "1 + 1?", options: ["2", "3"],
            correctIndices: [0], explanation: "1 + 1 = 2")
        try store.saveQuestions([question], course: course.id, lesson: lesson)
        try store.record(
            "answer", course: course.id, lesson: lesson,
            details: [
                "questionID": question.id.uuidString, "pointID": point.id.uuidString, "correct": "true",
                "hinted": "true",
            ])
        var progress = CourseProgress(course: course, store: store)
        XCTAssertTrue(progress.completed(lesson))
        XCTAssertEqual(progress.reviews.first?.1, question.id)
        try store.record(
            "answer", course: course.id, lesson: lesson,
            details: ["questionID": question.id.uuidString, "correct": "true", "hinted": "false"])
        try store.record(
            "mastery", course: course.id, lesson: nil,
            details: [
                "branchID": branch.id.uuidString, "level": "3", "revisions": lesson.revision.uuidString,
            ])
        try store.open(repository: repo)
        XCTAssertTrue(progress.reviews.isEmpty)
        XCTAssertEqual(progress.level(branch), 3)
        course.chapters[0].lessons[0].revision = UUID()
        try store.save(course, regenerationRequest: "Use a new example")
        progress = CourseProgress(course: course, store: store)
        XCTAssertEqual(progress.level(branch), 0)
        XCTAssertTrue(progress.completedPoints.isEmpty)
        XCTAssertFalse(progress.completed(course.lessons[0]))
    }
}
