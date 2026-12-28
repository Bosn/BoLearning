import AppKit
import SwiftUI
import XCTest
@testable import BoLearn

@MainActor
final class FollowUpGenerationTests: XCTestCase {
    private struct Library {
        let store: LearningStore
        let course: Course
        let lesson: Lesson
        let questions: [PracticeQuestion]
        let directory: URL
    }

    private func fixture() throws -> Library {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: directory) }
        let store = LearningStore()
        try store.open(repository: directory)
        let branch = SkillBranch(title: "Geometry", targetLevel: 2, levels: ["Name", "Use", "Apply", "Compare", "Design"])
        let points = ["Reflection", "Rotation"].map { KnowledgePoint(title: $0, priority: 1, branchID: branch.id) }
        let lesson = Lesson(title: "Tile patterns", points: points)
        let course = Course(title: "Mosaic studio", chapters: [Chapter(title: "Patterns", lessons: [lesson])], branches: [branch])
        try store.save(course)
        let questions = points.map { point in
            PracticeQuestion(id: UUID(), pointID: point.id, kind: .single, prompt: "Which tile illustrates " + point.title + "?",
                             options: ["A folded tile", "A turned tile"], correctIndices: [0], explanation: "Compare the two edges.")
        }
        try store.saveQuestions(questions, course: course.id, lesson: lesson)
        let fixture = Library(store: store, course: course, lesson: lesson, questions: questions, directory: directory)
        for q in questions { try answer(q, in: fixture, correct: false) }
        return fixture
    }

    private func answer(_ q: PracticeQuestion, in fixture: Library, correct: Bool, guessed: Bool = false) throws {
        var details = ["questionID": q.id.uuidString, "pointID": q.pointID.uuidString, "correct": String(correct),
                       "guess": String(guessed), "selectedIndices": correct ? "0" : "1"]
        details["sourceQuestionID"] = q.sourceQuestionID?.uuidString
        try fixture.store.record("answer", course: fixture.course.id, lesson: fixture.lesson, details: details)
    }

    func testOldMissesResumeAcrossReopenAndFreshEvidenceCreditsOnlyItsSource() async throws {
        let f = try fixture()
        let store = f.store, course = f.course, lesson = f.lesson
        let targets = MissedQuestion.targets(store: store, course: course, lesson: lesson)
        XCTAssertEqual(Set(targets.map(\.sourceID)), Set(f.questions.map(\.id)))
        let target = targets[0]
        let oldAnswers = store.events
        var calls = 0
        var candidate = target.question
        let ai = AIService { _, prompt in
            calls += 1
            XCTAssertTrue(prompt.contains("A turned tile"))
            candidate.prompt = calls == 1 ? target.question.prompt : "Predict the tile after fold number \(calls)."
            return ProviderResponse(data: try JSONEncoder().encode(["questions": [candidate]]), usage: nil)
        }
        func generate(_ target: MissedQuestion) async throws -> PracticeQuestion {
            try await followUpQuestion(store: store, ai: ai, course: course, lesson: lesson, target: target, progress: { _ in })
        }
        let first = try await generate(target)
        XCTAssertEqual(calls, 2, "A repeated prompt needs repair")
        XCTAssertNotEqual(first.id, target.sourceID)
        try store.open(repository: f.directory)
        let resumed = try await generate(target)
        XCTAssertEqual(first, resumed)
        XCTAssertEqual(calls, 2)
        XCTAssertEqual(store.events, oldAnswers)
        try answer(first, in: f, correct: true, guessed: true)
        try answer(first, in: f, correct: true)
        let progress = CourseProgress(course: course, store: store)
        XCTAssertFalse(progress.passedQuestions(lesson).contains(target.sourceID.uuidString))
        let remaining = MissedQuestion.targets(store: store, course: course, lesson: lesson)
        let next = try await generate(XCTUnwrap(remaining.first { $0.sourceID == target.sourceID }))
        XCTAssertNotEqual(first.id, next.id)
        try answer(next, in: f, correct: true)
        XCTAssertEqual(store.events.last?.details["confirmedSourceID"], target.sourceID.uuidString)
        XCTAssertTrue(progress.passedQuestions(lesson).contains(target.sourceID.uuidString))
        let marks = PracticeMark.latestAnswers(store: store, course: course, lesson: lesson)
        XCTAssertEqual(marks[target.sourceID.uuidString], .confirmedByFollowUp)
        XCTAssertEqual(marks[first.id.uuidString], .missed)
        XCTAssertEqual(marks[next.id.uuidString], .passed)
        XCTAssertFalse(progress.completed(lesson))
        XCTAssertEqual(MissedQuestion.targets(store: store, course: course, lesson: lesson).count, 1)
        let later = MissedQuestion.targets(store: store, course: course, lesson: lesson, reviewPoint: target.question.pointID)
        let variant = try await generate(XCTUnwrap(later.first))
        XCTAssertNotEqual(variant.id, next.id)
        XCTAssertEqual(variant.pointID, target.question.pointID)
        XCTAssertEqual(store.questions(course: course.id, lesson: lesson), f.questions)
        XCTAssertTrue(store.events.starts(with: oldAnswers))
        XCTAssertTrue(store.allPracticeQuestions(course: course.id, lesson: lesson).contains(variant))
    }

    func testFollowUpScreens() throws {
        guard Snapshot.directory != nil else { return }
        _ = NSApplication.shared
        let f = try fixture(), ai = AIService(), clock = StudyClock()
        try f.store.record("studyTime", course: f.course.id, lesson: f.lesson, details: ["activity": "practice"])
        var variant = f.questions[0]
        variant.id = UUID()
        variant.sourceQuestionID = f.questions[0].id
        variant.prompt = "Which fold aligns the two edges?"
        try answer(variant, in: f, correct: true)
        let item = try XCTUnwrap(CourseReview(course: f.course, store: f.store).due.first)
        let size = CGSize(width: 640, height: 760)
        for language in AppLanguage.codes {
            for dark in [false, true] {
                let suffix = "-" + language + (dark ? "-dark" : "-light")
                try Snapshot.write("follow-up-lesson" + suffix, size: size, dark: dark, language: language) {
                    LessonReader(store: f.store, course: f.course, lesson: f.lesson, ai: ai, clock: clock,
                                 reviewID: nil, revise: {}, settings: {})
                }
                try Snapshot.write("follow-up-round" + suffix, size: size, dark: dark, language: language) {
                    FollowUpRound(store: f.store, ai: ai, course: f.course, lesson: f.lesson, questions: [variant])
                }
                try Snapshot.write("follow-up-review" + suffix, size: size, dark: dark, language: language) {
                    ReviewSessionView(store: f.store, ai: ai, nav: Navigation(), clock: clock,
                                      state: .constant(ReviewSessionState(items: [item]))) {}
                }
            }
        }
        clock.end()
    }
}
