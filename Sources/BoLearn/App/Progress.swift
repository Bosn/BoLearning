import AppKit
import SwiftUI

extension Course {
    var lessons: [Lesson] { chapters.flatMap(\.lessons) }
    var points: [KnowledgePoint] { lessons.flatMap(\.points) }
}

func qualifiesForLevel(questionIDs: [UUID], attempts: [StudyEvent]) -> Bool {
    !questionIDs.isEmpty
        && questionIDs.allSatisfy { id in
            guard
                let first = attempts.first(where: {
                    $0.kind == "answer" && $0.details["questionID"] == id.uuidString
                })
            else { return false }
            return first.details["correct"] == "true" && first.details["hinted"] != "true"
                && first.details["guess"] != "true"
        }
}

@MainActor
struct CourseProgress {
    let course: Course
    let store: LearningStore

    var events: [StudyEvent] { store.events.filter { $0.courseID == course.id } }
    var adaptation: CourseAdaptation { CourseAdaptation(course: course, store: store, events: store.events) }
    func answers(_ lesson: Lesson) -> [StudyEvent] {
        events.filter { $0.lessonID == lesson.id && $0.revision == lesson.revision && $0.kind == "answer" }
    }
    func passedQuestions(_ lesson: Lesson) -> Set<String> {
        var passed = Set<String>()
        for event in answers(lesson) where event.details["correct"] == "true" {
            if let id = event.details["questionID"] { passed.insert(id) }
            if let id = event.details["confirmedSourceID"] { passed.insert(id) }
        }
        return passed
    }
    func completed(_ lesson: Lesson) -> Bool {
        Self.isComplete(lesson, required: store.questions(course: course.id, lesson: lesson),
                        passed: passedQuestions(lesson), route: adaptation)
    }
    /// The completion rule, for callers that already hold the route and the passed question IDs.
    static func isComplete(_ lesson: Lesson, required: [PracticeQuestion], passed: Set<String>, route: CourseAdaptation) -> Bool {
        if route.isKnown(lesson) { return true }
        return !required.isEmpty && required.allSatisfy { passed.contains($0.id.uuidString) || route.isKnown($0, lesson: lesson) }
    }
    func read(_ lesson: Lesson) -> Bool {
        events.contains { $0.kind == "read" && $0.lessonID == lesson.id && $0.revision == lesson.revision }
    }
    var completedPoints: Set<UUID> {
        var result = Set<UUID>()
        let route = adaptation
        for lesson in course.lessons {
            if route.isKnown(lesson) {
                result.formUnion(lesson.points.map(\.id))
                continue
            }
            let correct = passedQuestions(lesson)
            let questions = store.questions(course: course.id, lesson: lesson)
            for point in lesson.points {
                let matching = questions.filter { $0.pointID == point.id }
                if !matching.isEmpty && matching.allSatisfy({ correct.contains($0.id.uuidString) || route.isKnown($0, lesson: lesson) }) {
                    result.insert(point.id)
                }
            }
        }
        return result
    }
    // Only the most recent evidence for each question determines its review state.
    var reviews: [(Lesson, UUID)] {
        let route = adaptation
        let hasRegularLessons = course.lessons.contains { !route.isLater($0) && !completed($0) }
        return route.orderedLessons.flatMap { lesson -> [(Lesson, UUID)] in
            if route.isKnown(lesson) || hasRegularLessons && route.isLater(lesson) { return [] }
            let questions = store.allPracticeQuestions(course: course.id, lesson: lesson)
            var latest = [UUID: StudyEvent]()
            for event in answers(lesson) {
                if let raw = event.details["questionID"], let question = UUID(uuidString: raw) {
                    latest[question] = event
                    if let source = event.details["confirmedSourceID"].flatMap(UUID.init(uuidString:)) {
                        latest = latest.filter { id, entry in id != source && entry.details["sourceQuestionID"] != source.uuidString }
                    }
                }
            }
            return latest.values.filter { event in
                // Scheduled word cards already appear in the daily queue.
                event.details["stage"] == nil
                    && (event.details["correct"] != "true" || event.details["hinted"] == "true"
                        || event.details["guess"] == "true")
            }
            .sorted { $0.date < $1.date }.compactMap { event in
                guard let id = event.details["questionID"].flatMap(UUID.init(uuidString:)) else { return nil }
                if let question = questions.first(where: { $0.id == id }),
                   route.isKnown(question, lesson: lesson) || hasRegularLessons && route.isDeferred(question, lesson: lesson) { return nil }
                return (lesson, id)
            }
        }
    }
    var next: Lesson? { adaptation.orderedLessons.first { !completed($0) } }
    var unfinishedSession: Lesson? {
        guard let event = events.last(where: { $0.kind == "sessionOpened" }),
            let lesson = course.lessons.first(where: {
                $0.id == event.lessonID && $0.revision == event.revision
            }),
            !completed(lesson)
        else { return nil }
        if adaptation.isLater(lesson), let next, !adaptation.isLater(next) { return nil }
        return lesson
    }
    func started(_ point: KnowledgePoint) -> Bool {
        guard let lesson = course.lessons.first(where: { $0.points.contains(where: { $0.id == point.id }) })
        else { return false }
        return events.contains { event in
            event.lessonID == lesson.id && event.revision == lesson.revision
                && (event.kind == "read" || event.kind == "studyTime"
                    || event.details["pointID"] == point.id.uuidString)
        }
    }
    func evidence(_ branch: SkillBranch) -> [StudyEvent] {
        let current = Set(
            course.lessons.filter { $0.points.contains(where: { $0.branchID == branch.id }) }.map {
                $0.revision.uuidString
            })
        return events.filter { event in
            guard event.kind == "mastery", event.details["branchID"] == branch.id.uuidString,
                let revisions = event.details["revisions"]
            else { return false }
            let requirements = event.details["requirements"]
            let level = Int(event.details["level"] ?? "") ?? 0
            return (1...5).contains(level)
                && Set(revisions.components(separatedBy: ",")).isSubset(of: current)
                && (requirements == nil
                    || requirements == branch.levels.prefix(level).joined(separator: "\n"))
        }
    }
    func level(_ branch: SkillBranch) -> Int {
        evidence(branch).compactMap { Int($0.details["level"] ?? "") }.max() ?? 0
    }
}

@MainActor
final class StudyClock: ObservableObject {
    private var store: LearningStore?
    private var courseID: UUID?
    private var lesson: Lesson?
    private var startDate: Date?
    private var activity = "reading"
    private var observers: [(NotificationCenter, NSObjectProtocol)] = []
    private var heartbeat: Timer?
    private var sleeping = false
    private var locked = false
    private var idleDeadline: Date?

    func noteInteraction(at now: Date) {
        if let idleDeadline, idleDeadline < now { flush() }
        idleDeadline = now.addingTimeInterval(InteractionLog.idleInterval)
        resume()
    }

    init() {
        observe(NotificationCenter.default, NSApplication.didResignActiveNotification) { $0.flush() }
        observe(NotificationCenter.default, NSApplication.didBecomeActiveNotification) { $0.resume() }
        observe(NotificationCenter.default, NSApplication.willTerminateNotification) { $0.flush() }
        observe(NSWorkspace.shared.notificationCenter, NSWorkspace.willSleepNotification) {
            $0.sleeping = true
            $0.flush()
        }
        observe(NSWorkspace.shared.notificationCenter, NSWorkspace.didWakeNotification) {
            $0.sleeping = false
            $0.resume()
        }
        observe(DistributedNotificationCenter.default(), Notification.Name("com.apple.screenIsLocked")) {
            $0.locked = true
            $0.flush()
        }
        observe(DistributedNotificationCenter.default(), Notification.Name("com.apple.screenIsUnlocked")) {
            $0.locked = false
            $0.resume()
        }
    }
    private func observe(
        _ center: NotificationCenter, _ name: Notification.Name, action: @escaping (StudyClock) -> Void
    ) {
        let observer = center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { if let self { action(self) } }
        }
        observers.append((center, observer))
    }
    func begin(store: LearningStore, courseID: UUID, lesson: Lesson?, activity: String) {
        end()
        self.store = store
        self.courseID = courseID
        self.lesson = lesson
        self.activity = activity
        resume()
        heartbeat = .scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.flush()
                self?.resume()
            }
        }
    }
    private func resume() {
        guard courseID != nil, NSApp.isActive, !sleeping, !locked, startDate == nil,
              idleDeadline.map({ $0 > Date() }) ?? true else { return }
        startDate = Date()
    }
    private func flush() {
        guard let store, let courseID, let start = startDate else { return }
        let now = Date()
        let end = min(now, idleDeadline ?? now)
        startDate = nil
        if end > start {
            try? store.record(
                "studyTime", course: courseID, lesson: lesson,
                details: [
                    "activity": activity, "start": start.ISO8601Format(), "end": end.ISO8601Format(),
                    "seconds": String(end.timeIntervalSince(start)),
                ])
        }
    }
    func end() {
        heartbeat?.invalidate()
        heartbeat = nil
        flush()
        store = nil
        courseID = nil
        lesson = nil
    }
}
