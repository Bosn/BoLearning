import BoLearnCore
import SwiftUI

/// One block of today's plan in the learner's words: what it is, where it comes from, why it is here and how to start it.
struct TodayStep: Identifiable {
    enum Target {
        case review
        case daily(UUID)
        case lesson(Course, Lesson)
    }

    let block: PlanBlock
    let target: Target
    let course: Course?
    /// The lesson title, or a sentence such as "Review 12 items".
    let title: String
    /// True when the title is learner content, so the display face follows its script.
    let titleIsContent: Bool
    /// The course, or "Across 2 courses" for the mixed review.
    let context: String
    let reason: String
    let eyebrow: String
    let actionTitle: String
    let symbol: String
    let tint: Color

    var id: String { block.id }
    /// The kind of block, for accessibility identifiers.
    var kindName: String {
        switch target {
        case .review: return "review"
        case .daily: return "daily"
        case .lesson: return "lesson"
        }
    }
    var minutes: Int { block.minutes }
    var isOptional: Bool { block.optional }

    /// The plan's blocks in order. Blocks whose course or lesson has disappeared are left out.
    @MainActor static func steps(_ overview: StudyOverview) -> [TodayStep] {
        overview.plan.blocks.compactMap { make($0, overview: overview) }
    }

    @MainActor private static func make(_ block: PlanBlock, overview: StudyOverview) -> TodayStep? {
        switch block.kind {
        case .review: return review(block, overview: overview)
        case .dailyPractice: return daily(block, overview: overview)
        case .lesson: return lesson(block, overview: overview)
        }
    }

    @MainActor private static func review(_ block: PlanBlock, overview: StudyOverview) -> TodayStep {
        let due: Int = max(block.count, overview.dueReviewCount)
        let title: String = block.count < due
            ? LF("today.review.partialTitle", block.count, due)
            : LC("today.review.title", block.count)
        let dueCourses: [PlanCourse] = overview.courses.filter { $0.status != .paused && $0.dueReviews > 0 }
        var single: Course? = nil
        if dueCourses.count == 1 { single = overview.review(for: dueCourses[0].id)?.course }
        let context: String = single?.title ?? LC("today.review.context", dueCourses.count)
        return TodayStep(block: block, target: .review, course: single, title: title, titleIsContent: false,
                         context: context, reason: reason(block, overview: overview), eyebrow: L("today.kind.review"),
                         actionTitle: L("nav.startReview"), symbol: "arrow.triangle.2.circlepath", tint: Theme.review)
    }

    @MainActor private static func daily(_ block: PlanBlock, overview: StudyOverview) -> TodayStep? {
        guard let course = overview.course(for: block), let id = block.courseID else { return nil }
        return TodayStep(block: block, target: .daily(id), course: course, title: LC("today.daily.title", block.count),
                         titleIsContent: false, context: course.title, reason: reason(block, overview: overview),
                         eyebrow: L("today.kind.daily"), actionTitle: L("nav.practiceWords"), symbol: "character.bubble",
                         tint: Theme.tint(for: course.id))
    }

    @MainActor private static func lesson(_ block: PlanBlock, overview: StudyOverview) -> TodayStep? {
        guard let course = overview.course(for: block), let lesson = overview.lesson(for: block) else { return nil }
        let resume: Bool = block.reason == .resume
        let eyebrow: String = resume ? L("today.kind.resume") : L("today.kind.lesson")
        let action: String = resume ? L("nav.continue") : L("today.action.startLesson")
        return TodayStep(block: block, target: .lesson(course, lesson), course: course, title: lesson.title,
                         titleIsContent: true, context: course.title, reason: reason(block, overview: overview),
                         eyebrow: eyebrow, actionTitle: action, symbol: symbol(for: lesson, resume: resume),
                         tint: Theme.tint(for: course.id))
    }

    private static func symbol(for lesson: Lesson, resume: Bool) -> String {
        if resume { return "bookmark.fill" }
        switch lesson.kind {
        case .lab: return "hammer.fill"
        case .checkpoint: return "flag.checkered"
        default: return "book.fill"
        }
    }

    /// The sentence that says why the block is in today's plan.
    @MainActor static func reason(_ block: PlanBlock, overview: StudyOverview) -> String {
        switch block.reason {
        case .reviewsDue:
            return LC("today.reason.reviewsDue", max(block.count, overview.dueReviewCount))
        case .wordsDue:
            let due: Int = block.courseID.flatMap { overview.planCourse(for: $0) }?.dueWords ?? block.count
            return LC("today.reason.wordsDue", due)
        case .newWords:
            return LC("today.reason.newWords", block.count)
        case .resume:
            return L("today.reason.resume")
        case .nextUp:
            return L("today.reason.nextUp")
        case .behindPace(let days):
            return LC("today.reason.behindPace", days)
        case .rotation(let days):
            return LC("today.reason.rotation", days)
        }
    }
}

/// How the day reads: an ordinary study day, a rest day, or a day whose goal is already met.
enum TodayTone: Equatable {
    case normal, restDay, goalMet

    init(_ plan: DailyPlan) {
        if plan.isRestDay {
            self = .restDay
        } else if plan.goalMet {
            self = .goalMet
        } else {
            self = .normal
        }
    }
}

/// One day of the current week as the focus card draws it.
struct TodayWeekDay: Identifiable {
    enum Mark {
        /// The learner studied that day.
        case studied
        /// Today, not studied yet.
        case today
        /// A study day still to come.
        case planned
        /// A past study day without study. Drawn as quietly as a planned day: no guilt.
        case open
        /// Not one of the learner's study days.
        case rest
    }

    let id: Int
    let letter: String
    let name: String
    let state: Mark
    let isToday: Bool

    @MainActor static func week(_ overview: StudyOverview) -> [TodayWeekDay] {
        var calendar: Calendar = overview.calendar
        calendar.locale = Presentation.locale
        let letters: [String] = calendar.veryShortStandaloneWeekdaySymbols
        let names: [String] = calendar.standaloneWeekdaySymbols
        let todayWeekday: Int = calendar.component(.weekday, from: overview.now)
        let todayIndex: Int = (todayWeekday - calendar.firstWeekday + 7) % 7
        let studied: [Bool] = overview.streak.week
        return (0..<7).map { index in
            let weekday: Int = (calendar.firstWeekday - 1 + index) % 7 + 1
            let didStudy: Bool = index < studied.count && studied[index]
            let isStudyDay: Bool = overview.settings.studyWeekdays.contains(weekday)
            let state: Mark = Self.state(index: index, today: todayIndex, studied: didStudy, studyDay: isStudyDay)
            return TodayWeekDay(id: index, letter: letters[weekday - 1], name: names[weekday - 1], state: state,
                                isToday: index == todayIndex)
        }
    }

    private static func state(index: Int, today: Int, studied: Bool, studyDay: Bool) -> Mark {
        if studied { return .studied }
        if index == today { return .today }
        if !studyDay { return .rest }
        return index > today ? .planned : .open
    }

    var stateName: String {
        switch state {
        case .studied: return L("today.week.studied")
        case .today: return L("today.week.today")
        case .planned: return L("today.week.planned")
        case .open: return L("today.week.open")
        case .rest: return L("today.week.rest")
        }
    }
}

/// What the learner actually did today, from today's events.
struct TodayLog {
    var seconds: Double = 0
    var answers: Int = 0
    var words: Int = 0
    var lessonsFinished: Int = 0

    var isEmpty: Bool { seconds < 60 && answers == 0 && words == 0 && lessonsFinished == 0 }

    /// A lesson counts as finished today when it is complete now and was answered today.
    @MainActor static func build(store: LearningStore, overview: StudyOverview) -> TodayLog {
        let start: Date = overview.calendar.startOfDay(for: overview.now)
        let today: [StudyEvent] = store.events.filter { $0.date >= start && $0.date <= overview.now }
        var log = TodayLog(seconds: overview.studiedSecondsToday)
        var answered: [UUID: Set<UUID>] = [:]
        for event in today {
            if event.kind == "japaneseReview" {
                log.words += 1
            } else if event.kind == "answer" {
                if event.details["cardID"] != nil {
                    log.words += 1
                } else {
                    log.answers += 1
                }
                if let lesson = event.lessonID { answered[event.courseID, default: []].insert(lesson) }
            }
        }
        for course in store.courses {
            guard let lessons = answered[course.id], !lessons.isEmpty else { continue }
            let progress = CourseProgress(course: course, store: store)
            let finished: [Lesson] = course.lessons.filter { lessons.contains($0.id) && progress.completed($0) }
            log.lessonsFinished += finished.count
        }
        return log
    }
}

/// A course on Today's "at a glance" row.
struct TodayGlanceItem: Identifiable {
    let course: Course
    let fraction: Double
    let next: Lesson?

    var id: UUID { course.id }

    /// Up to four courses that are not paused, most recently studied first.
    @MainActor static func items(store: LearningStore, overview: StudyOverview) -> [TodayGlanceItem] {
        let open: [PlanCourse] = overview.courses.filter { $0.status != .paused }
        let ordered: [PlanCourse] = open.sorted { left, right in
            (left.lastStudied ?? .distantPast) > (right.lastStudied ?? .distantPast)
        }
        return ordered.prefix(4).compactMap { plan in
            guard let course = store.courses.first(where: { $0.id == plan.id }) else { return nil }
            let total: Int = course.points.count
            let done: Int = CourseProgress(course: course, store: store).completedPoints.count
            let fraction: Double = total == 0 ? 0 : Double(done) / Double(total)
            let nextID: UUID? = plan.lessons.first?.id
            let next: Lesson? = course.lessons.first { $0.id == nextID }
            return TodayGlanceItem(course: course, fraction: fraction, next: next)
        }
    }
}
