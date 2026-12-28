import SwiftUI
import XCTest
@testable import BoLearn

@MainActor final class StoreEditionTests: XCTestCase {
    private func freshLibrary() throws -> LearningStore {
        let manager = FileManager.default
        let directory = manager.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try manager.createDirectory(at: directory, withIntermediateDirectories: true)
        addTeardownBlock { try? manager.removeItem(at: directory) }
        let source = directory.appendingPathComponent("Starter.json")
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        process.arguments = ["python3", DemoLibrary.repository.appendingPathComponent("scripts/store/starters.py").path, source.path]
        try process.run()
        process.waitUntilExit()
        XCTAssertEqual(process.terminationStatus, 0)
        try StarterLibrary.install(in: directory, from: source)
        let store = LearningStore()
        try store.open(repository: directory)
        return store
    }

    func testOfflineLibraryAndRelaunch() throws {
        let store = try freshLibrary()
        XCTAssertTrue(store.events.isEmpty)
        XCTAssertEqual(store.courses.count, 2)
        XCTAssertEqual(store.courses.flatMap(\.lessons).count, 8)
        for course in store.courses {
            for lesson in course.lessons {
                XCTAssertFalse(try XCTUnwrap(store.lecture(course: course.id, lesson: lesson)).isEmpty)
                let questions = store.questions(course: course.id, lesson: lesson)
                let ids = Set(lesson.points.map(\.id))
                XCTAssertEqual(Set(questions.map(\.pointID)), ids, lesson.title)
                for question in questions {
                    XCTAssertTrue(question.kind.isChoice)
                    try question.validateShape(pointIDs: ids)
                }
            }
        }
        let directory = try XCTUnwrap(store.root).deletingLastPathComponent()
        var course = try XCTUnwrap(store.courses.first)
        course.title = "A revised title"
        try store.save(course)
        try StarterLibrary.install(in: directory, from: directory.appendingPathComponent("missing"))
        try store.open(repository: directory)
        XCTAssertTrue(store.courses.contains { $0.title == course.title })
    }

    #if APP_STORE
    func testOptInAndRevocation() throws {
        let id = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: id))
        defer { defaults.removePersistentDomain(forName: id) }
        let ai = AIService(defaults: defaults)
        XCTAssertNil(ai.selection)
        ai.selection = .codex
        XCTAssertNil(ai.selection)
        ai.selection = .deepseek
        ai.allowsRequests = true
        let task = ai.forMaterialTask()
        XCTAssertEqual(task.selection, .deepseek)
        ai.allowsRequests = false
        XCTAssertFalse(task.allowsRequests)
        ai.selection = nil
        XCTAssertNil(AIService(defaults: defaults).selection)
        XCTAssertFalse(PracticeQuestion.supportsExecution)
    }

    func testStoreScreens() throws {
        guard Snapshot.directory != nil else { return }
        _ = NSApplication.shared
        let store = try freshLibrary()
        let course = try XCTUnwrap(store.courses.first { $0.targetLanguage == "ja" })
        let lesson = try XCTUnwrap(course.lessons.first)
        let id = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: id))
        defer { defaults.removePersistentDomain(forName: id) }
        let ai = AIService(defaults: defaults)
        for language in AppLanguage.codes {
            for dark in [false, true] {
                let suffix = "-\(language)-" + (dark ? "dark" : "light")
                let size = CGSize(width: 1280, height: 800)
                for (name, destination) in [("01-today", Destination.home), ("02-lesson", .course(course.id)),
                                            ("03-library", .library), ("04-map", .tree)] {
                    let nav = Navigation()
                    nav.lessonID = lesson.id
                    nav.destination = destination
                    try Snapshot.write(name + suffix, size: size, dark: dark, language: language) {
                        LibraryWindow(store: store, ai: ai, nav: nav, clock: StudyClock(), zen: ZenMode())
                    }
                }
                try Snapshot.write("settings" + suffix, size: CGSize(width: 760, height: 1650), dark: dark, language: language) {
                    SettingsView(store: LearningStore(), ai: ai, chooseFolder: {})
                }
                ai.selection = .qwen
                ai.allowsRequests = true
                try Snapshot.write("consent" + suffix, size: CGSize(width: 520, height: 560), dark: dark, language: language) {
                    ProviderSettingsView(ai: ai).padding(Theme.Space.l)
                }
                ai.selection = .custom
                ai.customURL = "https://example.invalid/v1"
                try Snapshot.write("custom" + suffix, size: CGSize(width: 520, height: 620), dark: dark, language: language) {
                    ProviderSettingsView(ai: ai).padding(Theme.Space.l)
                }
                ai.selection = nil
            }
        }
    }
    #endif
}
