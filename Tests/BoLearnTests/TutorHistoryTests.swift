import Foundation
import XCTest
@testable import BoLearn

final class TutorHistoryTests: XCTestCase {
    @MainActor
    func testResetPersistsAndSeparatesLessonRevisionsWithoutErasingLog() throws {
        let workspace = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: workspace, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: workspace) }

        let store = LearningStore()
        try store.open(repository: workspace)
        let courseID = UUID()
        let otherCourseID = UUID()
        let lesson = Lesson(title: "Paper patterns")
        let otherLesson = Lesson(title: "Paper shapes")
        var revised = lesson
        revised.revision = UUID()
        func state(_ course: UUID = courseID, _ item: Lesson = lesson, in store: LearningStore) -> TutorHistory {
            TutorHistory(scope: TutorScope(courseID: course, lesson: item), events: store.events)
        }

        try store.record("tutor", course: courseID, lesson: lesson, details: ["question": "Earlier question", "reply": "Earlier reply"])
        try store.record("tutor", course: otherCourseID, lesson: lesson, details: ["reply": "Other course"])
        try store.record("tutor", course: courseID, lesson: otherLesson, details: ["reply": "Other lesson"])
        try store.record("tutor", course: courseID, lesson: revised, details: ["reply": "Different revision"])
        XCTAssertEqual(state(in: store).recentContext, "Earlier question\nEarlier reply")

        try store.record("tutorCleared", course: courseID, lesson: lesson)
        let resetID = try XCTUnwrap(state(in: store).resetID)
        XCTAssertTrue(state(in: store).exchanges.isEmpty)
        try store.record("tutor", course: courseID, lesson: lesson, details: ["reply": "Late reply to the old turn"])
        let request = UUID().uuidString
        let details = ["conversationID": resetID, "requestID": request, "question": "Fresh question"]
        try store.record("tutorQuestion", course: courseID, lesson: lesson,
                         details: details.merging(["input": "  Fresh question  "]) { _, new in new })
        XCTAssertTrue(state(in: store).exchanges.isEmpty)
        try store.record("tutor", course: courseID, lesson: lesson,
                         details: details.merging(["reply": "Fresh reply"]) { _, new in new })

        let reopened = LearningStore()
        try reopened.open(repository: workspace)
        XCTAssertEqual(state(in: reopened).recentContext, "Fresh question\nFresh reply")
        XCTAssertTrue(state(otherCourseID, in: reopened).recentContext.contains("Other course"))
        XCTAssertTrue(state(courseID, otherLesson, in: reopened).recentContext.contains("Other lesson"))
        XCTAssertTrue(state(courseID, revised, in: reopened).recentContext.contains("Different revision"))
        XCTAssertEqual(reopened.events.first { $0.kind == "tutorQuestion" }?.details["input"], "  Fresh question  ")
        XCTAssertEqual(reopened.events.last { $0.kind == "tutor" }?.details["requestID"], request)
        XCTAssertEqual(reopened.events.filter { $0.kind == "tutor" }.count, 6)
    }
}
