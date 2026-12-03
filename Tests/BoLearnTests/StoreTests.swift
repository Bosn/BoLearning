import Foundation
import XCTest
@testable import BoLearn

final class StoreTests: XCTestCase {
    private func temporaryDirectory() throws -> URL {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: directory) }
        return directory
    }

    private func sampleCourse() -> Course {
        let branch = SkillBranch(title: "Patterns", targetLevel: 2, levels: ["Name", "Recognize", "Explain", "Apply", "Teach"])
        let lessons = ["Tiles", "Shapes"].map { title in
            Lesson(title: title, points: [KnowledgePoint(title: title, priority: 1, branchID: branch.id)])
        }
        return Course(title: "Sample patterns", goal: "Identify a repeating shape", language: "en",
                      chapters: [Chapter(title: "Patterns", lessons: lessons)], branches: [branch])
    }

    @MainActor
    func testRegenerationPreservesSiblingEvidenceAndArchivedMaterials() async throws {
        let directory = try temporaryDirectory()
        let store = LearningStore()
        try store.open(repository: directory)
        var course = sampleCourse()
        try store.save(course)
        let sibling = course.chapters[0].lessons[0]
        let changed = course.chapters[0].lessons[1]
        let question = PracticeQuestion(id: UUID(), pointID: changed.points[0].id, kind: .single, prompt: "Pick a shape",
                                        options: ["Circle", "Square"], correctIndices: [0], explanation: "One curved outline.")
        try store.saveLecture("An example", course: course.id, lesson: changed)
        try store.saveQuestions([question], course: course.id, lesson: changed)
        try store.record("answer", course: course.id, lesson: changed, details: ["questionID": question.id.uuidString])
        try store.record("read", course: course.id, lesson: sibling)
        course.chapters[0].lessons[1].title = "New shapes"
        try store.save(course, regenerationRequest: "Add a second shape")

        let reopened = LearningStore()
        try reopened.open(repository: directory)
        let active = try XCTUnwrap(reopened.courses.first)
        let revised = active.chapters[0].lessons[1]
        XCTAssertNotEqual(revised.revision, changed.revision)
        XCTAssertEqual(active.chapters[0].lessons[0].revision, sibling.revision)
        XCTAssertNil(reopened.lecture(course: course.id, lesson: revised))
        XCTAssertEqual(reopened.lecture(course: course.id, lesson: changed), "An example")
        XCTAssertEqual(reopened.questions(course: course.id, lesson: changed), [question])
        XCTAssertThrowsError(try reopened.saveLecture("Obsolete callback", course: course.id, lesson: changed))
        let archive = try XCTUnwrap(reopened.archives(course: course.id).first)
        XCTAssertEqual(archive.request, "Add a second shape")
        XCTAssertEqual(archive.course.chapters.first?.lessons.last?.revision, changed.revision)
        XCTAssertEqual(reopened.events.map(\.kind), ["answer", "read", "outlineRegenerated"])
        XCTAssertEqual(reopened.events.first?.revision, changed.revision)
    }

    @MainActor
    func testHistoryClearIsDisplayOnlyAndScopedExportSurvivesReopen() async throws {
        let directory = try temporaryDirectory()
        let store = LearningStore()
        try store.open(repository: directory)
        let course = sampleCourse()
        let other = sampleCourse()
        try store.save(course)
        try store.save(other)
        try store.record("studyTime", course: course.id, lesson: course.chapters[0].lessons[0], details: ["seconds": "3"])
        try store.record("read", course: other.id, lesson: other.chapters[0].lessons[0])
        try store.clearVisibleHistory()
        XCTAssertTrue(store.visibleEvents.isEmpty)
        try store.record("read", course: course.id, lesson: course.chapters[0].lessons[0])
        let settings = "courses/\(course.id.uuidString)/language/settings.json"
        let initial = Data("{}".utf8)
        XCTAssertEqual(try store.privateFileOrCreate(initial, relativePath: settings), initial)
        XCTAssertEqual(try store.privateFileOrCreate(Data("new setting".utf8), relativePath: settings), initial)
        let disposable = try store.workDirectory().appendingPathComponent("temporary-code.txt")
        try Data("temporary sample".utf8).write(to: disposable)
        let export = try store.export(course: course.id)
        let events = try String(contentsOf: export.appendingPathComponent("events.jsonl"), encoding: .utf8)
        XCTAssertEqual(events.split(separator: "\n").count, 2)
        XCTAssertFalse(events.contains(other.id.uuidString))
        XCTAssertTrue(FileManager.default.fileExists(atPath: export.appendingPathComponent(settings).path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: export.appendingPathComponent("work").path))
        let reopened = LearningStore()
        try reopened.open(repository: directory)
        XCTAssertEqual(reopened.visibleEvents.map(\.kind), ["read"])
        XCTAssertEqual(reopened.events.first?.details["seconds"], "3")
    }

    @MainActor
    func testInterruptedCommitReplaysExactlyOnce() async throws {
        let directory = try temporaryDirectory()
        let store = LearningStore()
        try store.open(repository: directory)
        let course = sampleCourse()
        try store.save(course)
        var updated = course
        updated.chapters[0].lessons[0].revision = UUID()
        updated.chapters[0].lessons[0].title = "Revised tile"
        let archive = OutlineArchive(request: "Change one tile", course: course)
        let event = StudyEvent(id: archive.id, date: archive.date, kind: "outlineRegenerated", courseID: course.id,
                               details: ["archiveID": archive.id.uuidString, "request": archive.request])
        struct Record: Encodable { var generation: UUID; var course: Course }
        struct Transaction: Encodable { var record: Record; var archive: OutlineArchive; var event: StudyEvent }
        let pending = Transaction(record: Record(generation: UUID(), course: updated), archive: archive, event: event)
        let journal = "transactions/\(pending.record.generation.uuidString).json"
        try store.savePrivateFile(LibraryJSON.encode(pending), relativePath: journal)
        let reopened = LearningStore()
        try reopened.open(repository: directory)
        XCTAssertEqual(reopened.events.map(\.id), [archive.id])
        XCTAssertEqual(reopened.courses.first?.chapters.first?.lessons.first?.title, "Revised tile")
        // Process death can also occur after all writes but before the journal is unlinked.
        try reopened.savePrivateFile(LibraryJSON.encode(pending), relativePath: journal)
        try reopened.open(repository: directory)
        XCTAssertEqual(reopened.events.map(\.id), [archive.id])
        XCTAssertEqual(try reopened.archives(course: course.id).map(\.id), [archive.id])
    }

    @MainActor
    func testMigrationBacksUpBeforeConvertingAndRebuildsIndex() async throws {
        let directory = try temporaryDirectory()
        let files = try LibraryFiles(repository: directory)
        let course = sampleCourse()
        let path = "courses/\(course.id.uuidString)/course.json"
        let legacy = try LibraryJSON.encode(course)
        try files.write(legacy, to: path)
        try files.write(Data(#"{"schemaVersion":1}"#.utf8), to: "library.json")
        try files.write(Data("broken cache".utf8), to: "course-index.json")
        let store = LearningStore()
        try store.open(repository: directory)
        XCTAssertEqual(store.courses.map(\.id), [course.id])
        XCTAssertEqual(try files.read("backups/schema-1-before-2/" + path), legacy)
        let index = try XCTUnwrap(files.read("course-index.json"))
        XCTAssertTrue(String(decoding: index, as: UTF8.self).contains(course.id.uuidString))
        let future = Data(#"{"schemaVersion":999}"#.utf8)
        try files.write(future, to: "library.json")
        XCTAssertThrowsError(try store.open(repository: directory)) { XCTAssertEqual($0 as? StoreError, .unsupportedVersion) }
        XCTAssertEqual(try files.read("library.json"), future)
    }

    @MainActor
    func testTraversalSymlinkAndRevisionConflictsFailBeforeOverwrite() async throws {
        let directory = try temporaryDirectory()
        let outside = try temporaryDirectory()
        let store = LearningStore()
        try store.open(repository: directory)
        let course = sampleCourse()
        try store.save(course)
        let concurrent = LearningStore()
        try concurrent.open(repository: directory)
        let staleDraft = try XCTUnwrap(store.courses.first)
        var changed = course
        changed.title = "Updated sample"
        try store.save(changed)
        XCTAssertThrowsError(try concurrent.save(course)) { XCTAssertEqual($0 as? StoreError, .changedElsewhere) }
        XCTAssertThrowsError(try store.save(staleDraft)) { XCTAssertEqual($0 as? StoreError, .changedElsewhere) }
        XCTAssertThrowsError(try store.savePrivateFile(Data(), relativePath: "../public.txt"))
        let root = try XCTUnwrap(store.root)
        try FileManager.default.createSymbolicLink(at: root.appendingPathComponent("escape"), withDestinationURL: outside)
        try FileManager.default.createSymbolicLink(at: root.appendingPathComponent("work"), withDestinationURL: outside)
        XCTAssertThrowsError(try store.workDirectory()) { XCTAssertEqual($0 as? StoreError, .unsafePath) }
        XCTAssertThrowsError(try store.savePrivateFile(Data(), relativePath: "escape/private.txt"))
        XCTAssertFalse(FileManager.default.fileExists(atPath: outside.appendingPathComponent("private.txt").path))
    }

    @MainActor
    func testGitRequiresIgnoredAndUntrackedDataDirectory() async throws {
        let directory = try temporaryDirectory()
        func git(_ arguments: [String]) throws {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/git")
            process.arguments = ["-C", directory.path] + arguments
            process.standardOutput = FileHandle.nullDevice
            process.standardError = FileHandle.nullDevice
            try process.run()
            process.waitUntilExit()
            XCTAssertEqual(process.terminationStatus, 0)
        }
        try git(["init", "--quiet"])
        let store = LearningStore()
        XCTAssertThrowsError(try store.open(repository: directory)) { XCTAssertEqual($0 as? StoreError, .gitPrivacy) }
        let ignoreFile = directory.appendingPathComponent(".gitignore")
        let rule = Data("/learning-data/\n".utf8)
        try rule.write(to: ignoreFile)
        try store.open(repository: directory)
        try FileManager.default.removeItem(at: ignoreFile)
        try git(["add", "--", "learning-data/library.json"])
        try rule.write(to: ignoreFile)
        XCTAssertThrowsError(try LearningStore().open(repository: directory)) { XCTAssertEqual($0 as? StoreError, .gitPrivacy) }
    }
}
