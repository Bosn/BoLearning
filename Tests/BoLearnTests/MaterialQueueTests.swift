import Foundation
import XCTest
@testable import BoLearn

@MainActor
final class MaterialQueueTests: XCTestCase {
    private struct Failure: LocalizedError {
        let errorDescription: String?
        init(_ message: String) { errorDescription = message }
    }

    private func library() throws -> (LearningStore, AIService) {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let suite = "BoLearn.MaterialQueueTests." + UUID().uuidString
        let preferences = UserDefaults(suiteName: suite)!
        addTeardownBlock {
            try? FileManager.default.removeItem(at: directory)
            UserDefaults.standard.removePersistentDomain(forName: suite)
        }
        let store = LearningStore()
        try store.open(repository: directory)
        return (store, AIService(defaults: preferences))
    }

    private func course(_ number: Int, in store: LearningStore, lessons: Int = 1) throws -> Course {
        let branch = SkillBranch(title: "Sample geometry", targetLevel: 2, levels: ["A", "B", "C", "D", "E"])
        let content = (1...lessons).map { index in
            Lesson(title: "Sample \(number).\(index)",
                   points: [KnowledgePoint(title: "Sample shape \(index)", priority: 1, branchID: branch.id)])
        }
        let course = Course(title: "Sample course \(number)", chapters: [Chapter(title: "Shapes", lessons: content)], branches: [branch])
        try store.save(course)
        return course
    }

    private func enqueue(_ course: Course, queue: MaterialQueue, store: LearningStore, ai: AIService) -> MaterialJob {
        queue.enqueue(store: store, ai: ai, course: course,
                      scope: BatchScope(id: course.id, title: course.title, lessons: course.lessons),
                      items: course.lessons.map { BatchItem(lesson: $0, reading: true) })
    }

    private func until(_ description: String, _ predicate: () -> Bool) async throws {
        let timeout = ContinuousClock.now + .seconds(3)
        while !predicate() {
            if ContinuousClock.now >= timeout { throw Failure("Timed out waiting for " + description) }
            try await Task.sleep(for: .milliseconds(5))
        }
    }

    /// Cancellation deliberately does not release this generator. The test decides when a retiring
    /// provider has really stopped, as distinct from when the learner clicks Pause or Cancel.
    @MainActor
    private final class Gate {
        var launches: [UUID] = []
        var active: [UUID: CheckedContinuation<Void, Never>] = [:]
        var maximum = 0

        func generate(_ store: LearningStore, _ ai: AIService, _ course: Course, _ item: BatchItem,
                      _ run: UUID, _ attempt: UUID, progress: @escaping AIGenerationProgress) async throws {
            XCTAssertNil(active[course.id], "Two outstanding workers on the same course")
            launches.append(course.id)
            progress(.usage(TokenUsage(input: 2, output: 1)))
            await withCheckedContinuation { continuation in
                active[course.id] = continuation
                maximum = max(maximum, active.count)
            }
            try Task.checkCancellation()
            try store.saveLecture("Synthetic material", course: course.id, lesson: item.lesson)
            try store.record("generatedLecture", course: course.id, lesson: item.lesson, details: [
                "batchRunID": run.uuidString, "batchAttemptID": attempt.uuidString, "inputTokens": "2", "outputTokens": "1"
            ])
        }

        func release(_ id: UUID) { active.removeValue(forKey: id)?.resume() }
        func releaseAll() { for id in Array(active.keys) { release(id) } }
    }

    func testFIFOThreeWorkersAndRapidResumeWaitForDrain() async throws {
        let (store, ai) = try library()
        let courses = try (1...5).map { try course($0, in: store) }
        let gate = Gate()
        let queue = MaterialQueue(generate: gate.generate)
        let jobs = courses.map { enqueue($0, queue: queue, store: store, ai: ai) }
        defer { for job in jobs { queue.cancel(job) }; gate.releaseAll() }
        try await until("first three course workers") { gate.launches.count == 3 }
        XCTAssertEqual(Set(gate.launches), Set(courses.prefix(3).map(\.id)))
        XCTAssertEqual(ReportedTokens(jobs[0].usageReports), ReportedTokens([TokenUsage(input: 2, output: 1)]),
                       "Counts are visible before a material is committed")
        XCTAssertTrue(enqueue(courses[0], queue: queue, store: store, ai: ai) === jobs[0])
        XCTAssertEqual(queue.jobs.count, 5)
        queue.pause(jobs[0])
        queue.resume(jobs[0])
        XCTAssertEqual(jobs[0].state, .queued)
        gate.release(courses[1].id)
        try await until("fourth course admitted") { gate.launches.count == 4 }
        XCTAssertEqual(gate.launches.last, courses[3].id)
        gate.release(courses[0].id)
        try await until("fifth course admitted before resumed course") { gate.launches.count == 5 }
        XCTAssertEqual(gate.launches.last, courses[4].id)
        gate.release(courses[2].id)
        try await until("resumed course worker") { gate.launches.count == 6 }
        XCTAssertEqual(gate.launches.last, courses[0].id)
        gate.releaseAll()
        try await until("completed queue") { !queue.hasUnfinishedWork }
        XCTAssertEqual(gate.maximum, 3)
        XCTAssertTrue(jobs.allSatisfy { $0.state == .finished && $0.completed == 1 })
        XCTAssertEqual(jobs[0].startedRequests, 2)
        XCTAssertEqual(ReportedTokens(jobs[0].usageReports), ReportedTokens([TokenUsage(input: 4, output: 2)]))
        let firstEvents = store.events.filter { $0.details["batchRunID"] == jobs[0].id.uuidString }
        XCTAssertEqual(firstEvents.filter { $0.kind == "batchGenerationStarted" }.count, 1)
        XCTAssertEqual(firstEvents.filter { $0.kind == "batchMaterialAttempt" }.compactMap { $0.details["outcome"] }, ["cancelled", "succeeded"])
        queue.discardFinished()
        XCTAssertTrue(queue.jobs.isEmpty)
    }

    func testCancellationHoldsSameCourseUntilWorkerSettlesAndQueuedJobsCanPause() async throws {
        let (store, ai) = try library()
        let first = try course(1, in: store)
        let second = try course(2, in: store)
        let gate = Gate()
        let queue = MaterialQueue(generate: gate.generate)
        defer { for job in queue.jobs { queue.cancel(job) }; gate.releaseAll() }
        let original = enqueue(first, queue: queue, store: store, ai: ai)
        try await until("first worker") { gate.active[first.id] != nil }
        queue.cancel(original)
        queue.dismiss(original)
        XCTAssertTrue(queue.hasUnfinishedWork, "Workspace cannot switch out from under a cancelling worker")
        XCTAssertNil(queue.activeJob(courseID: first.id))
        let replacement = enqueue(first, queue: queue, store: store, ai: ai)
        XCTAssertEqual(replacement.state, .queued)
        queue.pause(replacement)
        XCTAssertEqual(replacement.state, .paused)
        let other = enqueue(second, queue: queue, store: store, ai: ai)
        try await until("independent course") { gate.active[second.id] != nil }
        gate.release(first.id)
        gate.release(second.id)
        try await until("other course complete") { other.state == .finished }
        XCTAssertEqual(gate.launches.filter { $0 == first.id }.count, 1)
        queue.resume(replacement)
        try await until("replacement writer") { gate.launches.last == first.id && gate.active[first.id] != nil }
        gate.release(first.id)
        try await until("replacement complete") { replacement.state == .finished }
        XCTAssertNotEqual(original.id, replacement.id)
        XCTAssertEqual(store.lecture(course: first.id, lesson: first.lessons[0]), "Synthetic material")
    }

    func testRetryPreservesRunUsageAndSkipsCachedAndObsoleteRevisions() async throws {
        let (store, ai) = try library()
        let course = try course(1, in: store, lessons: 4)
        var calls: [UUID] = []
        let queue = MaterialQueue { store, _, course, item, run, attempt, progress in
            calls.append(item.lesson.id)
            progress(.usage(TokenUsage(input: 1, output: 1)))
            let usage = TokenUsage(input: calls.count + 4, output: 2)
            progress(.usage(usage))
            progress(.usage(usage))
            if calls.count == 2 { throw Failure("Synthetic temporary failure") }
            try store.saveLecture("Saved synthetic material", course: course.id, lesson: item.lesson)
            try store.record("generatedLecture", course: course.id, lesson: item.lesson, details: [
                "batchRunID": run.uuidString, "batchAttemptID": attempt.uuidString,
                "inputTokens": String(usage.input), "outputTokens": String(usage.output)
            ])
        }
        let job = enqueue(course, queue: queue, store: store, ai: ai)
        try await until("failed second item") { job.state == .failed }
        XCTAssertEqual(job.completed, 1)
        XCTAssertTrue(queue.hasUnfinishedWork)
        XCTAssertEqual(job.errorMessage, "Synthetic temporary failure")
        XCTAssertTrue(enqueue(course, queue: queue, store: store, ai: ai) === job)
        XCTAssertEqual(ReportedTokens(job.usageReports), ReportedTokens([TokenUsage(input: 11, output: 4)]))
        try store.saveLecture("Independent result", course: course.id, lesson: course.lessons[2])
        var revision = try XCTUnwrap(store.courses.first)
        revision.chapters[0].lessons[3].title = "A revised synthetic lesson"
        try store.save(revision, regenerationRequest: "Change a synthetic title")
        queue.resume(job)
        try await until("retry and skips") { job.state == .finished }
        XCTAssertEqual(calls, [course.lessons[0].id, course.lessons[1].id, course.lessons[1].id])
        XCTAssertEqual(job.completed, 4)
        XCTAssertEqual(ReportedTokens(job.usageReports), ReportedTokens([TokenUsage(input: 18, output: 6)]))
        XCTAssertEqual(job.reportedRequests, 3)
        XCTAssertEqual(job.startedRequests, 3)
        XCTAssertEqual(job.partialReports, 1)
        let attempts = store.events.filter { $0.kind == "batchMaterialAttempt" }
        XCTAssertTrue(attempts.allSatisfy { $0.details["batchRunID"] == job.id.uuidString })
        XCTAssertEqual(Set(attempts.compactMap { $0.details["attemptID"] }).count, 3)
        XCTAssertEqual(attempts.compactMap { $0.details["usageComplete"] }, ["true", "false", "true"])
        XCTAssertEqual(store.lecture(course: course.id, lesson: course.lessons[2]), "Independent result")
        XCTAssertNil(store.lecture(course: course.id, lesson: course.lessons[3]))
    }

    func testRevisionWhileGeneratingProtectsArchivedMaterialAndRetainsKnownUsage() async throws {
        let (store, ai) = try library()
        let course = try course(1, in: store)
        let gate = Gate()
        let queue = MaterialQueue(generate: gate.generate)
        let job = enqueue(course, queue: queue, store: store, ai: ai)
        defer { queue.cancel(job); gate.releaseAll() }
        try await until("material request") { gate.active[course.id] != nil }
        var revised = try XCTUnwrap(store.courses.first)
        revised.chapters[0].lessons[0].title += " revised"
        try store.save(revised, regenerationRequest: "Synthetic revision")
        gate.release(course.id)
        try await until("stale revision skipped") { job.state == .finished }
        XCTAssertEqual(job.completed, 1)
        XCTAssertEqual(job.usageReports, [TokenUsage(input: 2, output: 1)])
        XCTAssertEqual(store.events.last { $0.kind == "batchMaterialAttempt" }?.details["outcome"], "skipped")
        XCTAssertNil(store.lecture(course: course.id, lesson: course.lessons[0]))
        let current = try XCTUnwrap(store.courses.first?.lessons.first)
        XCTAssertNil(store.lecture(course: course.id, lesson: current))
    }

    func testRealMaterialPipelinePublishesAndPersistsRepairUsageOnce() async throws {
        let (store, _) = try library()
        let course = try course(1, in: store)
        let suite = "BoLearn.MaterialQueueTests." + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { UserDefaults.standard.removePersistentDomain(forName: suite) }
        var calls = 0
        var releaseRepair: CheckedContinuation<Void, Never>?
        let ai = AIService(defaults: defaults) { _, _ in
            calls += 1
            if calls == 1 { return ProviderResponse(data: Data("{}".utf8), usage: TokenUsage(input: 5, output: 2)) }
            await withCheckedContinuation { releaseRepair = $0 }
            return ProviderResponse(data: Data(#"{"text":"Synthetic reading"}"#.utf8), usage: TokenUsage(input: 8, output: 3))
        }
        let queue = MaterialQueue()
        let job = enqueue(course, queue: queue, store: store, ai: ai)
        defer { queue.cancel(job); releaseRepair?.resume() }
        try await until("repair provider entered") { releaseRepair != nil }
        XCTAssertEqual(job.usageReports, [TokenUsage(input: 5, output: 2)])
        XCTAssertEqual(job.completed, 0)
        releaseRepair?.resume()
        releaseRepair = nil
        try await until("persisted reading") { job.state == .finished }
        XCTAssertEqual(store.lecture(course: course.id, lesson: course.lessons[0]), "Synthetic reading")
        XCTAssertEqual(job.usageReports, [TokenUsage(input: 13, output: 5)])
        XCTAssertEqual(job.reportedRequests, 1)
        XCTAssertEqual(job.partialReports, 0)
        let material = try XCTUnwrap(store.events.first { $0.kind == "generatedLecture" })
        let attempt = try XCTUnwrap(store.events.first { $0.kind == "batchMaterialAttempt" })
        XCTAssertEqual(material.details["batchAttemptID"], attempt.details["attemptID"])
        XCTAssertEqual(attempt.details["usageComplete"], "true")
        XCTAssertEqual(TokenUsage(eventDetails: attempt.details), TokenUsage(eventDetails: material.details))
    }

    func testQuitWaitsForAlreadyRetiringAndRunningWorkersAndRejectsNewWork() async throws {
        let (store, ai) = try library()
        let courses = try (1...5).map { try course($0, in: store) }
        let gate = Gate()
        let queue = MaterialQueue(generate: gate.generate)
        let jobs = courses.prefix(4).map { enqueue($0, queue: queue, store: store, ai: ai) }
        defer { gate.releaseAll() }
        try await until("three live workers") { gate.active.count == 3 }
        queue.cancel(jobs[0])
        var ended = false
        let shutdown = Task { @MainActor in await queue.cancelAllAndWait(); ended = true }
        try await until("all jobs cancelled for shutdown") { jobs.allSatisfy { $0.state == .cancelled } }
        let rejected = enqueue(courses[4], queue: queue, store: store, ai: ai)
        XCTAssertEqual(rejected.state, .cancelled)
        gate.release(courses[1].id)
        gate.release(courses[2].id)
        try await until("two cancellation records persisted") { store.events.filter { $0.kind == "batchMaterialAttempt" }.count == 2 }
        XCTAssertFalse(ended)
        XCTAssertTrue(queue.hasUnfinishedWork)
        gate.release(courses[0].id)
        await shutdown.value
        XCTAssertTrue(ended)
        XCTAssertFalse(queue.hasUnfinishedWork)
        XCTAssertEqual(gate.launches.count, 3)
        await queue.cancelAllAndWait()
        XCTAssertEqual(enqueue(courses[4], queue: queue, store: store, ai: ai).state, .cancelled)
    }
}
