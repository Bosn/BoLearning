import BoLearnCore
import SwiftUI

/// A node of the skill map: a course root, one of its skills, or a knowledge point under a skill.
struct MapNode: Identifiable {
    enum Kind { case course, skill, point }

    let id: UUID
    let course: Course
    var branch: SkillBranch? = nil
    var point: KnowledgePoint? = nil
    var parent: UUID? = nil
    var position: CGPoint

    var kind: Kind {
        if point != nil { return .point }
        return branch == nil ? .course : .skill
    }

    var title: String { point?.title ?? branch?.title ?? course.title }
}

/// Where a knowledge point stands in memory, as the map shows it.
enum MapPointState: Equatable {
    case notStarted, studying, known, deferred, due, learning, mastered
    case reviewing(Double)

    /// The states the legend explains, in the order a point moves through them.
    static let legend: [MapPointState] = [.notStarted, .studying, .reviewing(1), .due, .mastered, .known]

    var title: String {
        switch self {
        case .notStarted: return L("map.state.notStarted")
        case .studying: return L("map.state.studying")
        case .known: return L("map.state.known")
        case .deferred: return L("feedback.deferred")
        case .due: return L("map.state.due")
        case .learning: return L("method.memory.learning")
        case .mastered: return L("method.memory.mastered")
        case .reviewing: return L("method.memory.reviewing")
        }
    }

    /// The title with the estimated strength for a point in review: "In review · 82%".
    var detail: String {
        if case .reviewing(let strength) = self { return title + " · " + DesignMetrics.percent(strength) }
        return title
    }

    var tint: Color {
        switch self {
        case .notStarted, .deferred: return Theme.inkTertiary
        case .studying: return Theme.jade
        case .known: return Theme.inkSecondary
        case .due: return Theme.ember
        case .learning: return Theme.caution
        case .mastered: return Theme.success
        case .reviewing: return Theme.review
        }
    }

    var symbol: String {
        switch self {
        case .notStarted: return "circle.dashed"
        case .studying: return "circle.lefthalf.filled"
        case .known: return "checkmark.circle"
        case .deferred: return "arrow.down.to.line"
        case .due: return "clock.badge.exclamationmark"
        case .learning: return "arrow.uturn.backward.circle"
        case .mastered: return "checkmark.seal.fill"
        case .reviewing: return "arrow.triangle.2.circlepath"
        }
    }
}

/// What the map knows about every course, computed once per screen update.
@MainActor
struct MapContext {
    let now: Date
    private let progress: [UUID: CourseProgress]
    private let reviews: [UUID: CourseReview]
    private let completed: [UUID: Set<UUID>]
    private let routes: [UUID: CourseAdaptation]

    init(store: LearningStore, now: Date = Date()) {
        self.now = now
        var progress: [UUID: CourseProgress] = [:]
        var reviews: [UUID: CourseReview] = [:]
        var completed: [UUID: Set<UUID>] = [:]
        var routes: [UUID: CourseAdaptation] = [:]
        for course in store.courses {
            let value = CourseProgress(course: course, store: store)
            progress[course.id] = value
            reviews[course.id] = CourseReview(course: course, store: store, now: now)
            completed[course.id] = value.completedPoints
            routes[course.id] = value.adaptation
        }
        self.progress = progress
        self.reviews = reviews
        self.completed = completed
        self.routes = routes
    }

    func level(_ branch: SkillBranch, in course: Course) -> Int { progress[course.id]?.level(branch) ?? 0 }

    func evidence(_ branch: SkillBranch, in course: Course) -> [StudyEvent] { progress[course.id]?.evidence(branch) ?? [] }

    func lesson(for point: KnowledgePoint, in course: Course) -> Lesson? {
        course.lessons.first { lesson in lesson.points.contains { $0.id == point.id } }
    }

    func state(of point: KnowledgePoint, in course: Course) -> MapPointState {
        if let review = reviews[course.id], let state = review.state(for: point) {
            if ReviewScheduler.isDue(state, at: now, calendar: review.calendar) { return .due }
            switch review.level(for: point) {
            case .learning: return .learning
            case .mastered: return .mastered
            case .new, .reviewing: return .reviewing(review.retention(for: point) ?? 1)
            }
        }
        if completed[course.id]?.contains(point.id) == true { return .known }
        if let lesson = lesson(for: point, in: course), routes[course.id]?.isDeferred(lesson) == true { return .deferred }
        if progress[course.id]?.started(point) == true { return .studying }
        return .notStarted
    }

    /// The day the point is next due; nil before its first answer.
    func nextReview(of point: KnowledgePoint, in course: Course) -> Date? {
        guard let review = reviews[course.id], let state = review.state(for: point) else { return nil }
        return ReviewQueue.dueDate(state, at: now, calendar: review.calendar)
    }

    /// The lesson outcome behind a point, in the words the outline and history use.
    func lessonStatusKey(of point: KnowledgePoint, in course: Course) -> String? {
        guard let progress = progress[course.id], let lesson = lesson(for: point, in: course) else { return nil }
        if completed[course.id]?.contains(point.id) == true { return progress.completionLabelKey(lesson, pointID: point.id) }
        if routes[course.id]?.isDeferred(lesson) == true { return "feedback.deferred" }
        return progress.started(point) ? "app.inProgress" : "app.pending"
    }

    /// Points of a skill at each memory level, for the skill tile.
    func points(of branch: SkillBranch, in course: Course) -> [KnowledgePoint] {
        course.points.filter { $0.branchID == branch.id }
    }
}
