import BoLearnCore
import SwiftUI

/// Where a course stands for the Courses page: its plan status, or completed once every lesson is complete.
enum CourseGroup: Int, CaseIterable, Comparable {
    case active, maintenance, paused, completed

    init(status: CourseStatus) {
        switch status {
        case .active: self = .active
        case .maintenance: self = .maintenance
        case .paused: self = .paused
        }
    }

    static func < (left: CourseGroup, right: CourseGroup) -> Bool { left.rawValue < right.rawValue }

    var title: String {
        switch self {
        case .active: return CourseStatus.active.title
        case .maintenance: return CourseStatus.maintenance.title
        case .paused: return CourseStatus.paused.title
        case .completed: return L("courses.status.completed")
        }
    }

    var symbol: String {
        switch self {
        case .active: return "play.fill"
        case .maintenance: return "arrow.triangle.2.circlepath"
        case .paused: return "pause.fill"
        case .completed: return "checkmark.seal.fill"
        }
    }

    var tint: Color {
        switch self {
        case .active: return Theme.jade
        case .maintenance: return Theme.review
        case .paused: return Theme.inkSecondary
        case .completed: return Theme.success
        }
    }
}

/// One course as the Courses page and Today show it, derived once per screen update.
struct CourseEntry: Identifiable {
    let course: Course
    let status: CourseStatus
    let group: CourseGroup
    let donePoints: Int
    let totalPoints: Int
    /// The lesson to open next (an unfinished session first); nil when every lesson is complete.
    let next: Lesson?
    let started: Bool
    let due: Int
    let pace: PaceEstimate
    let targetDate: Date?
    let lastStudied: Date?

    var id: UUID { course.id }
    var fraction: Double { totalPoints == 0 ? 0 : Double(donePoints) / Double(totalPoints) }

    /// Active courses by most recent study, then review-only, paused and completed ones.
    @MainActor static func entries(store: LearningStore, overview: StudyOverview) -> [CourseEntry] {
        let all: [CourseEntry] = store.courses.compactMap { course in
            guard let plan = overview.planCourse(for: course.id) else { return nil }
            return make(course, plan: plan, store: store, overview: overview)
        }
        return all.sorted { left, right in
            if left.group != right.group { return left.group < right.group }
            return (left.lastStudied ?? .distantPast) > (right.lastStudied ?? .distantPast)
        }
    }

    @MainActor private static func make(_ course: Course, plan: PlanCourse, store: LearningStore,
                                        overview: StudyOverview) -> CourseEntry {
        let progress = CourseProgress(course: course, store: store)
        let complete: Bool = !course.lessons.isEmpty && plan.lessons.isEmpty
        let group: CourseGroup = complete ? .completed : CourseGroup(status: plan.status)
        let nextID: UUID? = plan.lessons.first?.id
        let next: Lesson? = course.lessons.first { $0.id == nextID }
        return CourseEntry(course: course, status: plan.status, group: group,
                           donePoints: progress.completedPoints.count, totalPoints: course.points.count, next: next,
                           started: plan.lastStudied != nil, due: plan.dueReviews + plan.dueWords,
                           pace: overview.pace(for: course), targetDate: plan.targetDate, lastStudied: plan.lastStudied)
    }

    /// A short pace statement for an active course: on track, days behind, or the projected finish.
    var paceLabel: (text: String, symbol: String, tint: Color)? {
        guard group == .active else { return nil }
        if targetDate != nil {
            if pace.daysBehind > 0 {
                return (LC("courses.pace.behind", pace.daysBehind), "hourglass", Theme.caution)
            }
            return (L("courses.pace.onTrack"), "checkmark", Theme.success)
        }
        guard let finish = pace.finish else { return nil }
        return (LF("courses.pace.finish", HomeLayout.shortDate(finish)), "flag.checkered", Theme.inkSecondary)
    }
}
