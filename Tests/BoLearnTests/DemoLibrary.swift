import Foundation
import XCTest
@testable import BoLearn

/// The fictional demo library from scripts/ci/demo_library.py, written to a temporary folder and opened.
@MainActor
enum DemoLibrary {
    struct GeneratorFailed: Error, CustomStringConvertible {
        let description: String
    }

    static var repository: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    }

    /// Runs the generator with its history ending at `now` and returns a store opened on the result.
    /// The folder is removed when `testCase` finishes.
    static func open(now: Date = Date(), for testCase: XCTestCase) throws -> LearningStore {
        let manager = FileManager.default
        let folder = manager.temporaryDirectory.appendingPathComponent("bolearn-demo-" + UUID().uuidString, isDirectory: true)
        try manager.createDirectory(at: folder, withIntermediateDirectories: true)
        testCase.addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
        let script: String = repository.appendingPathComponent("scripts/ci/demo_library.py").path
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        process.arguments = ["python3", script, folder.path, "--now", ISO8601DateFormatter().string(from: now)]
        let errors = Pipe()
        process.standardError = errors
        process.standardOutput = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            let message = String(decoding: errors.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            throw GeneratorFailed(description: message)
        }
        let store = LearningStore()
        try store.open(repository: folder)
        return store
    }
}

final class DemoLibraryTests: XCTestCase {
    @MainActor
    func testDemoLibraryGivesEveryScreenSomethingToShow() throws {
        let store = try DemoLibrary.open(for: self)
        XCTAssertEqual(store.courses.count, 3)
        let japanese = try XCTUnwrap(store.courses.first { $0.targetLanguage == "ja" })
        let programming = try XCTUnwrap(store.courses.first { course in
            course.lessons.contains { lesson in
                store.questions(course: course.id, lesson: lesson).contains { $0.kind == .go }
            }
        })
        let fresh = try XCTUnwrap(store.courses.first { course in !store.events.contains { $0.courseID == course.id } })
        for course in store.courses {
            XCTAssertTrue((3...5).contains(course.chapters.count), course.title)
            XCTAssertEqual(Set(course.points.map(\.priority)), [0, 1, 2, 3], course.title)
        }

        // A programming course well under way.
        let progress = CourseProgress(course: programming, store: store)
        let complete: [Lesson] = programming.lessons.filter { progress.completed($0) }
        XCTAssertEqual(complete.count, 6)
        XCTAssertGreaterThanOrEqual(progress.reviews.count, 3)
        XCTAssertNotNil(progress.unfinishedSession)
        let read: [Lesson] = programming.lessons.filter { store.lecture(course: programming.id, lesson: $0) != nil }
        XCTAssertGreaterThanOrEqual(read.count, 6)
        let basics = try XCTUnwrap(programming.branches.first)
        XCTAssertEqual(progress.level(basics), 2)
        XCTAssertEqual(try store.archives(course: programming.id).count, 1)
        let adaptation = CourseAdaptation(course: programming, store: store, events: store.events)
        XCTAssertFalse(adaptation.feedbacks.isEmpty)
        XCTAssertNil(adaptation.pendingProposal)

        // Every question set has the shape the app validates.
        for course in [programming, japanese] {
            let points = Set(course.points.map(\.id))
            for lesson in course.lessons {
                for question in store.questions(course: course.id, lesson: lesson) {
                    XCTAssertNoThrow(try question.validateShape(pointIDs: points), question.prompt)
                }
            }
        }

        // An everyday-Japanese course with cards due today and later this week.
        let japaneseProgress = CourseProgress(course: japanese, store: store)
        XCTAssertGreaterThanOrEqual(japanese.lessons.filter { japaneseProgress.completed($0) }.count, 1)
        XCTAssertGreaterThanOrEqual(JapaneseReview.dueCount(store: store, course: japanese), 3)
        XCTAssertGreaterThan(ReviewView.upcomingWords(store: store, course: japanese), 0)
        XCTAssertTrue(japanese.lessons.contains { store.lecture(course: japanese.id, lesson: $0)?.contains("| Term |") == true })

        // A course just created, with nothing studied.
        XCTAssertTrue(CourseProgress(course: fresh, store: store).completedPoints.isEmpty)

        // History and the heat map.
        let summaries = try HistorySummary.courses(in: store)
        XCTAssertEqual(summaries.count, 2)
        XCTAssertTrue(summaries.allSatisfy { !$0.chapters.isEmpty && $0.seconds > 0 })
        let challenge = summaries.flatMap(\.chapters).filter { $0.kind == .challenge }.flatMap(\.lessons)
        XCTAssertEqual(challenge.compactMap(\.masteredLevel).max(), 2)
        XCTAssertTrue(summaries.flatMap(\.chapters).contains { $0.kind == .dailyJapanese })
        let calendar = Calendar.current
        let days = Set(store.events.filter { $0.kind == "studyTime" }.map { calendar.startOfDay(for: $0.date) })
        XCTAssertGreaterThanOrEqual(days.count, 20)
        XCTAssertNotNil(try store.privateFile(relativePath: "preferences/study-plan.json"))
        XCTAssertNotNil(try store.privateFile(relativePath: "courses/" + programming.id.uuidString + "/plan.json"))
    }
}
