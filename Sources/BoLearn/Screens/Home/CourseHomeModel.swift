import BoLearnCore
import SwiftUI

/// A lesson's place on the route, always shown as an icon and a word together.
enum CourseLessonState: Equatable {
    case complete, known, inProgress, later, notStarted

    var symbol: String {
        switch self {
        case .complete: return "checkmark.circle.fill"
        case .known: return "forward.circle.fill"
        case .inProgress: return "circle.lefthalf.filled"
        case .later: return "clock"
        case .notStarted: return "circle"
        }
    }

    var title: String {
        switch self {
        case .complete: return L("course.state.complete")
        case .known: return L("course.state.known")
        case .inProgress: return L("course.state.inProgress")
        case .later: return L("course.state.later")
        case .notStarted: return L("course.state.notStarted")
        }
    }

    var isDone: Bool { self == .complete || self == .known }

    func color(tint: Color) -> Color {
        switch self {
        case .complete, .known: return Theme.success
        case .inProgress: return tint
        case .later, .notStarted: return Theme.inkTertiary
        }
    }
}

/// One lesson row of the route.
struct CourseLessonItem: Identifiable {
    let lesson: Lesson
    let state: CourseLessonState
    let isNext: Bool
    /// Minutes still needed; 0 once complete.
    let minutes: Int
    let known: Bool

    var id: UUID { lesson.id }
}

/// One chapter of the route with its lessons.
struct CourseChapterItem: Identifiable {
    let number: Int
    let chapter: Chapter
    let lessons: [CourseLessonItem]

    var id: UUID { chapter.id }
    var done: Int { lessons.filter { $0.state.isDone }.count }
    var fraction: Double { lessons.isEmpty ? 0 : Double(done) / Double(lessons.count) }
}

/// What the course home's one primary button does.
enum CourseHomeAction {
    case resume(Lesson)
    case start(Lesson)
    case next(Lesson)
    case review(ReviewItem?)

    var title: String {
        switch self {
        case .resume, .next: return L("nav.continue")
        case .start: return L("nav.startCourse")
        case .review: return L("nav.reviewNow")
        }
    }

    var lesson: Lesson? {
        switch self {
        case .resume(let lesson), .start(let lesson), .next(let lesson): return lesson
        case .review(let item): return item?.lesson
        }
    }
}

/// Everything the course home shows, derived once per screen update from one `StudyOverview`.
@MainActor
struct CourseHomeModel {
    let course: Course
    let plan: CoursePlan
    let chapters: [CourseChapterItem]
    let action: CourseHomeAction
    let donePoints: Int
    let essentialsDone: Int
    let essentialsTotal: Int
    let due: Int
    let studiedSeconds: Double
    let remainingMinutes: Int
    let pace: PaceEstimate
    /// Lesson minutes one active course can expect on a study day at the current goal.
    let minutesPerStudyDay: Int
    let levels: [UUID: Int]
    let memory: MemoryCounts
    let isComplete: Bool

    var lessonsDone: Int { chapters.reduce(0) { $0 + $1.done } }
    var lessonCount: Int { chapters.reduce(0) { $0 + $1.lessons.count } }
    var pointFraction: Double { course.points.isEmpty ? 0 : Double(donePoints) / Double(course.points.count) }

    init(course: Course, store: LearningStore, overview: StudyOverview) {
        self.course = course
        let progress = CourseProgress(course: course, store: store)
        let route: CourseAdaptation = progress.adaptation
        let planCourse: PlanCourse? = overview.planCourse(for: course.id)
        let courseEvents: [StudyEvent] = progress.events
        let touched: Set<UUID> = Set(courseEvents.compactMap(\.lessonID))
        let nextID: UUID? = planCourse?.lessons.first?.id
        plan = overview.coursePlan(for: course.id)
        var chapters: [CourseChapterItem] = []
        for (index, chapter) in course.chapters.enumerated() {
            var lessons: [CourseLessonItem] = []
            for lesson in chapter.lessons {
                lessons.append(Self.item(lesson, course: course, progress: progress, route: route, touched: touched,
                                         nextID: nextID, overview: overview))
            }
            chapters.append(CourseChapterItem(number: index + 1, chapter: chapter, lessons: lessons))
        }
        self.chapters = chapters
        let completed: Set<UUID> = progress.completedPoints
        donePoints = completed.count
        let essentials: [KnowledgePoint] = course.points.filter { $0.priority == 0 }
        essentialsTotal = essentials.count
        essentialsDone = essentials.filter { completed.contains($0.id) }.count
        let review: CourseReview? = overview.review(for: course.id)
        due = (planCourse?.dueReviews ?? 0) + (planCourse?.dueWords ?? 0)
        memory = review?.memoryCounts ?? MemoryCounts()
        remainingMinutes = overview.remainingMinutes(for: course)
        pace = overview.pace(for: course)
        let active: Int = overview.courses.filter { $0.status == .active }.count
        minutesPerStudyDay = Pace.learningMinutesPerStudyDay(settings: overview.settings, activeCourses: max(1, active))
        isComplete = !course.lessons.isEmpty && (planCourse?.lessons.isEmpty ?? false)
        studiedSeconds = Self.totalSeconds(courseEvents, course: course, overview: overview)
        var levels: [UUID: Int] = [:]
        for branch in course.branches { levels[branch.id] = progress.level(branch) }
        self.levels = levels
        action = Self.action(course: course, planCourse: planCourse, started: !courseEvents.isEmpty, review: review)
    }

    private static func item(_ lesson: Lesson, course: Course, progress: CourseProgress, route: CourseAdaptation,
                             touched: Set<UUID>, nextID: UUID?, overview: StudyOverview) -> CourseLessonItem {
        let known: Bool = route.isKnown(lesson)
        let state: CourseLessonState = Self.state(lesson, known: known, progress: progress, route: route, touched: touched)
        let minutes: Int = state.isDone ? 0 : overview.minutes(for: lesson, in: course)
        return CourseLessonItem(lesson: lesson, state: state, isNext: lesson.id == nextID, minutes: minutes, known: known)
    }

    private static func state(_ lesson: Lesson, known: Bool, progress: CourseProgress, route: CourseAdaptation,
                              touched: Set<UUID>) -> CourseLessonState {
        if known { return .known }
        if progress.completed(lesson) { return .complete }
        if route.isLater(lesson) { return .later }
        return touched.contains(lesson.id) ? .inProgress : .notStarted
    }

    private static func action(course: Course, planCourse: PlanCourse?, started: Bool,
                               review: CourseReview?) -> CourseHomeAction {
        guard let first = planCourse?.lessons.first, let lesson = course.lessons.first(where: { $0.id == first.id }) else {
            return .review(review?.due.first)
        }
        if first.isResume { return .resume(lesson) }
        return started ? .next(lesson) : .start(lesson)
    }

    /// Recorded study time from the course's first event to now.
    private static func totalSeconds(_ events: [StudyEvent], course: Course, overview: StudyOverview) -> Double {
        guard let first = events.map(\.date).min() else { return 0 }
        let start: Date = overview.calendar.startOfDay(for: first)
        let today: Date = overview.calendar.startOfDay(for: overview.now)
        let span: Int = overview.calendar.dateComponents([.day], from: start, to: today).day ?? 0
        let days: Int = min(3660, max(1, span + 1))
        return overview.secondsByDay(days: days, courseID: course.id).reduce(0) { $0 + $1.seconds }
    }
}
