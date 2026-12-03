import Combine
import Foundation

enum MaterialJobState: Equatable {
    case queued, running, paused, failed, finished, cancelled

    var isUnfinished: Bool {
        switch self {
        case .queued, .running, .paused, .failed: return true
        case .finished, .cancelled: return false
        }
    }
}

@MainActor
final class MaterialJob: ObservableObject, Identifiable {
    let id = UUID()
    let courseID: UUID
    let courseTitle: String
    let scope: BatchScope
    let items: [BatchItem]
    let activity = GenerationActivity()
    @Published fileprivate(set) var state: MaterialJobState = .queued
    @Published fileprivate(set) var completed = 0
    @Published fileprivate(set) var errorMessage: String?
    @Published fileprivate(set) var startedRequests = 0
    @Published fileprivate(set) var partialReports = 0
    var total: Int { items.count }
    var isActive: Bool { state.isUnfinished }
    var usageReports: [TokenUsage] { Array(reports.values) }
    var reportedRequests: Int { reports.count }

    fileprivate weak var store: LearningStore?
    fileprivate let ai: AIService
    fileprivate var startRecorded = false
    fileprivate var subscription: AnyCancellable?
    @Published private var reports: [UUID: TokenUsage] = [:]

    fileprivate init(store: LearningStore, ai: AIService, course: Course, scope: BatchScope, items: [BatchItem]) {
        self.store = store
        self.ai = ai.forMaterialTask()
        self.courseID = course.id
        self.courseTitle = course.title
        self.scope = scope
        self.items = items
    }

    fileprivate func report(_ usage: TokenUsage, attempt: UUID) {
        guard reports[attempt] != usage else { return }
        reports[attempt] = usage
    }

    fileprivate func report(for attempt: UUID) -> TokenUsage? { reports[attempt] }
}

@MainActor
final class MaterialQueue: ObservableObject {
    typealias Generate = @MainActor (LearningStore, AIService, Course, BatchItem, UUID, UUID,
                                     @escaping AIGenerationProgress) async throws -> Void
    @Published private(set) var jobs: [MaterialJob] = []
    private var waiting: [MaterialJob] = []
    /// Includes workers winding down after cancellation. Keying by course also excludes a successor
    /// on the same course until its predecessor releases the actual provider process or request.
    private var workers: [UUID: UUID] = [:]
    private var shuttingDown = false
    private var shutdownWaiters: [CheckedContinuation<Void, Never>] = []
    private static let workerLimit = 3
    private let generate: Generate

    init(generate: @escaping Generate = { store, ai, course, item, runID, attemptID, progress in
        try await generateMaterial(store: store, ai: ai, course: course, lesson: item.lesson,
                                   reading: item.reading, batchRunID: runID, batchAttemptID: attemptID, progress: progress)
    }) {
        self.generate = generate
    }

    var hasUnfinishedWork: Bool { !workers.isEmpty || jobs.contains(where: \.isActive) }

    func activeJob(courseID: UUID) -> MaterialJob? {
        jobs.first { $0.courseID == courseID && $0.isActive }
    }

    @discardableResult
    func enqueue(store: LearningStore, ai: AIService, course: Course, scope: BatchScope, items: [BatchItem]) -> MaterialJob {
        if let existing = activeJob(courseID: course.id) { return existing }
        let scoped = Set(scope.lessons.map(\.revision))
        var seen = Set<String>()
        let selection = items.filter { scoped.contains($0.lesson.revision) && seen.insert($0.id).inserted }
        let job = MaterialJob(store: store, ai: ai, course: course, scope: scope, items: selection)
        if shuttingDown {
            job.state = .cancelled
            return job
        }
        job.subscription = job.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }
        jobs.append(job)
        if selection.isEmpty { job.state = .finished }
        else {
            waiting.append(job)
            schedule()
        }
        return job
    }

    func pause(_ job: MaterialJob) {
        guard jobs.contains(where: { $0 === job }), job.state == .running || job.state == .queued else { return }
        waiting.removeAll { $0 === job }
        job.state = .paused
        job.activity.pause()
    }

    func resume(_ job: MaterialJob) {
        guard !shuttingDown, jobs.contains(where: { $0 === job }), job.state == .paused || job.state == .failed else { return }
        job.errorMessage = nil
        job.state = .queued
        waiting.append(job)
        schedule()
    }

    func cancel(_ job: MaterialJob) {
        guard jobs.contains(where: { $0 === job }), job.isActive else { return }
        waiting.removeAll { $0 === job }
        job.state = .cancelled
        job.activity.cancel()
    }

    func dismiss(_ job: MaterialJob) {
        guard !job.isActive, jobs.contains(where: { $0 === job }) else { return }
        jobs.removeAll { $0 === job }
        job.subscription = nil
    }

    func discardFinished() {
        for job in jobs where !job.isActive { dismiss(job) }
    }

    /// Once the app commits to quitting, no new work is accepted. Pending providers get to release
    /// their subprocesses and write their attempt records before the termination reply is sent.
    func cancelAllAndWait() async {
        shuttingDown = true
        for job in jobs where job.isActive { cancel(job) }
        if !workers.isEmpty {
            await withCheckedContinuation { shutdownWaiters.append($0) }
        }
    }

    private func schedule() {
        guard !shuttingDown else {
            if workers.isEmpty {
                let waiters = shutdownWaiters
                shutdownWaiters.removeAll()
                for waiter in waiters { waiter.resume() }
            }
            return
        }
        while workers.count < Self.workerLimit,
              let index = waiting.firstIndex(where: { workers[$0.courseID] == nil }) {
            let job = waiting.remove(at: index)
            workers[job.courseID] = job.id
            job.state = .running
            let operation: GenerationOperation = job.items[job.completed].reading ? .lecture : .exercises
            job.activity.start(operation, ai: job.ai, onError: { _ in }, onSettled: { [self, job] result in
                workers[job.courseID] = nil
                if job.state == .running {
                    switch result {
                    case .success: job.state = .finished
                    case .failure(let error):
                        job.errorMessage = error.localizedDescription
                        job.state = .failed
                    }
                }
                // A terminal job can have been dismissed while its process was shutting down.
                objectWillChange.send()
                schedule()
            }) { [self, job] progress in
                try await run(job, progress: progress)
            }
        }
    }

    private func run(_ job: MaterialJob, progress: @escaping AIGenerationProgress) async throws {
        guard let store = job.store else { throw StoreError.unopened }
        if !job.startRecorded {
            try store.record("batchGenerationStarted", course: job.courseID, lesson: nil, details: [
                "batchScopeID": job.scope.id.uuidString, "batchRunID": job.id.uuidString,
                "plannedRequests": String(job.total)
            ])
            job.startRecorded = true
        }
        while job.completed < job.total {
            try Task.checkCancellation()
            let item = job.items[job.completed]
            guard let course = currentCourseNeeding(item, in: store, courseID: job.courseID) else {
                job.completed += 1
                continue
            }
            job.activity.beginItem(operation: item.reading ? .lecture : .exercises, title: item.lesson.title,
                                   completed: job.completed, total: job.total)
            let attempt = UUID()
            job.startedRequests += 1
            var outcome = "succeeded"
            do {
                try await generate(store, job.ai, course, item, job.id, attempt) { update in
                    if case .usage(let usage) = update { job.report(usage, attempt: attempt) }
                    progress(update)
                }
            } catch {
                // A single-lesson reader or another window may have completed or revised the material
                // while the provider was running. Retain its immutable result and advance.
                let storageError = error as? StoreError
                if !Task.isCancelled && (storageError == .missingLesson || (storageError == .changedElsewhere &&
                    currentCourseNeeding(item, in: store, courseID: job.courseID) == nil)) {
                    outcome = "skipped"
                } else {
                    outcome = Task.isCancelled || error is CancellationError ? "cancelled" : "failed"
                    try recordAttempt(attempt, outcome: outcome, item: item, job: job, store: store)
                    throw error
                }
            }
            try recordAttempt(attempt, outcome: outcome, item: item, job: job, store: store)
            try Task.checkCancellation()
            job.completed += 1
        }
    }

    private func recordAttempt(_ attempt: UUID, outcome: String, item: BatchItem, job: MaterialJob, store: LearningStore) throws {
        let completion = store.events.last {
            $0.courseID == job.courseID && $0.details["batchAttemptID"] == attempt.uuidString &&
                ($0.kind == "generatedLecture" || $0.kind == "generatedExercises")
        }
        let finalUsage = completion.flatMap { TokenUsage(eventDetails: $0.details) }
        if let finalUsage { job.report(finalUsage, attempt: attempt) }
        let recordedOutcome = Task.isCancelled && outcome == "succeeded" && completion == nil ? "cancelled" : outcome
        var details = ["batchRunID": job.id.uuidString, "attemptID": attempt.uuidString, "outcome": recordedOutcome,
                       "materialType": item.reading ? "lecture" : "exercises"]
        if let usage = job.report(for: attempt) {
            details["inputTokens"] = String(usage.input)
            details["outputTokens"] = String(usage.output)
            details["usageComplete"] = String(finalUsage != nil)
            if finalUsage == nil { job.partialReports += 1 }
        }
        try store.record("batchMaterialAttempt", course: job.courseID, lesson: item.lesson, details: details)
    }

    private func currentCourseNeeding(_ item: BatchItem, in store: LearningStore, courseID: UUID) -> Course? {
        guard let course = store.courses.first(where: { $0.id == courseID }),
              let lesson = course.lessons.first(where: { $0.id == item.lesson.id && $0.revision == item.lesson.revision }),
              !CourseProgress(course: course, store: store).adaptation.isKnown(lesson) else { return nil }
        let missing = item.reading ? store.lecture(course: courseID, lesson: lesson) == nil :
            store.questions(course: courseID, lesson: lesson).isEmpty
        return missing ? course : nil
    }
}
