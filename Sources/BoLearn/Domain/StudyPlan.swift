import BoLearnCore
import Foundation

/// Everything the Today and Insights screens need about the learner's plan, computed once per screen update.
/// It reads the event log once per course and only cached files otherwise.
@MainActor
struct StudyOverview {
    let now: Date
    let calendar: Calendar
    let settings: PlanSettings
    /// One per course in the store's order.
    let courses: [PlanCourse]
    let plan: DailyPlan
    let streak: StreakSummary
    let studiedSecondsToday: Double
    /// Knowledge points due now across courses that are not paused.
    let dueReviewCount: Int
    /// Vocabulary cards due now across courses that are not paused.
    let dueWordCount: Int
    /// What to review now across courses that are not paused: repairs (oldest miss first), then due points.
    let reviewItems: [ReviewItem]

    private struct CourseDetail {
        var course: Course
        var plan: CoursePlan
        var review: CourseReview
        /// Remaining minutes of every current lesson, 0 when complete.
        var lessonMinutes: [UUID: Int]
        var studyIntervals: [DateInterval]
        var wordDates: [Date]
    }

    private let details: [UUID: CourseDetail]
    private let secondsByDay: [Date: Double]

    init(store: LearningStore, now: Date = .now, calendar: Calendar = .current) {
        self.now = now
        self.calendar = calendar
        let settings: PlanSettings = store.planSettings
        self.settings = settings
        let grouped: [UUID: [StudyEvent]] = Dictionary(grouping: store.events, by: \.courseID)
        var planCourses: [PlanCourse] = []
        var details: [UUID: CourseDetail] = [:]
        var intervals: [DateInterval] = []
        var answerDates: [Date] = []
        for course in store.courses {
            let events: [StudyEvent] = grouped[course.id] ?? []
            let built = Self.build(course: course, events: events, store: store, now: now, calendar: calendar)
            planCourses.append(built.0)
            details[course.id] = built.1
            intervals += built.1.studyIntervals
            answerDates += built.2
        }
        courses = planCourses
        self.details = details
        let totals: [Date: Double] = StudyTime.secondsByDay(intervals, calendar: calendar)
        secondsByDay = totals
        let today: Double = totals[calendar.startOfDay(for: now)] ?? 0
        studiedSecondsToday = today
        let days: [Date] = StudyTime.studyDays(secondsByDay: totals, answerDates: answerDates, calendar: calendar)
        streak = Streak.summarize(studyDays: days, settings: settings, now: now, calendar: calendar)
        plan = DailyPlanner.plan(courses: planCourses, settings: settings, studiedSeconds: today, now: now, calendar: calendar)
        let open: [PlanCourse] = planCourses.filter { $0.status != .paused }
        dueReviewCount = open.reduce(0) { $0 + $1.dueReviews }
        dueWordCount = open.reduce(0) { $0 + $1.dueWords }
        let reviews: [ReviewItem] = open.flatMap { details[$0.id]?.review.due ?? [] }
        let order: [Int] = ReviewQueue.order(reviews.map(\.state), at: now, calendar: calendar)
        reviewItems = order.map { reviews[$0] }
    }

    private static func build(course: Course, events: [StudyEvent], store: LearningStore, now: Date,
                              calendar: Calendar) -> (PlanCourse, CourseDetail, [Date]) {
        let route = CourseAdaptation(course: course, store: store, events: events)
        let ledger = CourseLedger(course: course, events: events)
        let review = CourseReview(course: course, store: store, route: route, ledger: ledger, now: now, calendar: calendar)
        let plan: CoursePlan = store.coursePlan(course.id)
        var minutes: [UUID: Int] = [:]
        var complete = Set<UUID>()
        for lesson in course.lessons {
            let required: [PracticeQuestion] = store.questions(course: course.id, lesson: lesson)
            let passed: Set<String> = ledger.passed[lesson.id] ?? []
            let done: Bool = CourseProgress.isComplete(lesson, required: required, passed: passed, route: route)
            if done { complete.insert(lesson.id) }
            let open: [PracticeQuestion] = required.filter { !passed.contains($0.id.uuidString) && !route.isKnown($0, lesson: lesson) }
            let fraction: Double = required.isEmpty ? 1 : Double(open.count) / Double(required.count)
            minutes[lesson.id] = LessonTime.remainingMinutes(estimated: lesson.estimatedMinutes,
                                                            read: ledger.readLessons.contains(lesson.id),
                                                            unpassedFraction: fraction, complete: done)
        }
        let ordered: [Lesson] = route.orderedLessons.filter { !complete.contains($0.id) }
        let resume: UUID? = resumeLesson(ledger: ledger, ordered: ordered, route: route)
        // The open session goes first, so the planner treats the course as one to resume.
        let sequence: [Lesson] = ordered.filter { $0.id == resume } + ordered.filter { $0.id != resume }
        let lessons: [PlanLesson] = sequence.map { lesson in
            PlanLesson(id: lesson.id, minutes: minutes[lesson.id] ?? 1, isResume: lesson.id == resume)
        }
        let words: JapaneseReview.DailyCounts = JapaneseReview.dailyCounts(store: store, course: course, now: now,
                                                                         calendar: calendar)
        let planCourse = PlanCourse(id: course.id, status: plan.status, dueReviews: review.due.count,
                                    hasDailyPractice: course.targetLanguage == "ja", dueWords: words.dueWords,
                                    newWords: words.newWords, lessons: lessons, lastStudied: ledger.lastStudied,
                                    targetDate: plan.targetDate)
        let detail = CourseDetail(course: course, plan: plan, review: review, lessonMinutes: minutes,
                                  studyIntervals: ledger.studyIntervals, wordDates: words.dueDates)
        return (planCourse, detail, ledger.answerDates)
    }

    /// The rule of `CourseProgress.unfinishedSession`: the latest opened lesson while it is unfinished, unless it was moved
    /// to the end of the route and an ordinary lesson comes first.
    private static func resumeLesson(ledger: CourseLedger, ordered: [Lesson], route: CourseAdaptation) -> UUID? {
        guard let opened = ledger.lastOpenedLesson, let lesson = ordered.first(where: { $0.id == opened }) else { return nil }
        if route.isLater(lesson), let next = ordered.first, !route.isLater(next) { return nil }
        return lesson.id
    }

    // MARK: Review session

    /// The items one review session takes, highest priority first: today's planned review count, or at most
    /// `ReviewQueue.unplannedSessionLimit` when nothing is planned. The rest of `reviewItems` stay due.
    var sessionItems: [ReviewItem] {
        let planned: Int? = plan.blocks.first { $0.kind == .review }?.count
        let size: Int = ReviewQueue.sessionSize(planned: planned, due: reviewItems.count)
        return Array(reviewItems.prefix(size))
    }

    // MARK: Lookups

    func planCourse(for id: UUID) -> PlanCourse? { courses.first { $0.id == id } }

    func coursePlan(for id: UUID) -> CoursePlan { details[id]?.plan ?? CoursePlan() }

    func review(for courseID: UUID) -> CourseReview? { details[courseID]?.review }

    func course(for block: PlanBlock) -> Course? { block.courseID.flatMap { details[$0]?.course } }

    func lesson(for block: PlanBlock) -> Lesson? {
        guard let course = course(for: block), let id = block.lessonID else { return nil }
        return course.lessons.first { $0.id == id }
    }

    // MARK: Time

    /// Minutes the lesson still needs; 0 once complete. A lesson this overview does not know gets its full estimate.
    func minutes(for lesson: Lesson, in course: Course) -> Int {
        let current: Bool = course.lessons.contains { $0.id == lesson.id && $0.revision == lesson.revision }
        if current, let known = details[course.id]?.lessonMinutes[lesson.id] { return known }
        return LessonTime.remainingMinutes(estimated: lesson.estimatedMinutes, read: false, unpassedFraction: 1, complete: false)
    }

    /// Minutes of every unfinished lesson of the course.
    func remainingMinutes(for course: Course) -> Int { planCourse(for: course.id)?.remainingMinutes ?? 0 }

    /// When the course will be finished at the current budget, and how far that lands after its target date.
    func pace(for course: Course) -> PaceEstimate {
        let active: Int = courses.filter { $0.status == .active }.count
        let perDay: Int = Pace.learningMinutesPerStudyDay(settings: settings, activeCourses: active)
        return Pace.estimate(remainingMinutes: remainingMinutes(for: course), minutesPerStudyDay: perDay, settings: settings,
                             targetDate: details[course.id]?.plan.targetDate, now: now, calendar: calendar)
    }

    /// Recorded study seconds on each of the last `days` days, oldest first and ending today; one course or all of them.
    func secondsByDay(days: Int, courseID: UUID? = nil) -> [DailySeconds] {
        guard let courseID else { return StudyTime.series(secondsByDay, days: days, now: now, calendar: calendar) }
        let intervals: [DateInterval] = details[courseID]?.studyIntervals ?? []
        let totals: [Date: Double] = StudyTime.secondsByDay(intervals, calendar: calendar)
        return StudyTime.series(totals, days: days, now: now, calendar: calendar)
    }

    /// Knowledge points and vocabulary cards falling due on each of the next `days` days, today first; overdue counts today.
    /// Paused courses are left out.
    func forecast(days: Int) -> [Int] {
        var dates: [Date] = []
        for course in courses where course.status != .paused {
            guard let detail = details[course.id] else { continue }
            dates += detail.review.dueDates
            dates += detail.wordDates
        }
        return ReviewScheduler.forecast(dueDates: dates, days: days, from: now, calendar: calendar)
    }
}
