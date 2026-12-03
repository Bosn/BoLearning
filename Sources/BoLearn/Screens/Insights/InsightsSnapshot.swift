import BoLearnCore
import Foundation

/// One course on the Insights overview.
struct CourseInsight: Identifiable {
    let course: Course
    let status: CourseStatus
    let completedPoints: Int
    let totalPoints: Int
    let essentialsCovered: Int
    let essentialsTotal: Int
    let memory: MemoryCounts
    let seconds: Double
    let remainingMinutes: Int
    let pace: PaceEstimate
    let targetDate: Date?
    /// Study seconds on each of the last 14 days, oldest first.
    let recent: [Double]
    var id: UUID { course.id }
}

/// Everything the Insights overview shows, computed once per screen update from one `StudyOverview`.
@MainActor
struct InsightsSnapshot {
    static let heatWeeks: Int = 16
    static let recentLength: Int = 14

    let now: Date
    let calendar: Calendar
    let goalMinutes: Int
    let todaySeconds: Double
    let weekSeconds: Double
    let weekStudyDays: Int
    let totalSeconds: Double
    let activeDays: Int
    let streak: StreakSummary
    let dueCount: Int
    /// Days of the heat map, oldest first: whole weeks starting on the calendar's first weekday, ending today.
    let heatDays: [DailySeconds]
    /// The last 14 days, oldest first.
    let recentDays: [Date]
    let courses: [CourseInsight]

    init(overview: StudyOverview, store: LearningStore) {
        let calendar: Calendar = overview.calendar
        let now: Date = overview.now
        self.now = now
        self.calendar = calendar
        goalMinutes = overview.settings.dailyMinutes
        todaySeconds = overview.studiedSecondsToday
        streak = overview.streak
        dueCount = overview.dueReviewCount + overview.dueWordCount

        let weekStart: Date = calendar.dateInterval(of: .weekOfYear, for: now)?.start ?? calendar.startOfDay(for: now)
        let weekLength: Int = Self.days(from: weekStart, to: now, calendar: calendar) + 1
        let week: [DailySeconds] = overview.secondsByDay(days: weekLength)
        weekSeconds = week.reduce(0) { $0 + $1.seconds }
        weekStudyDays = week.filter { $0.seconds >= StudyTime.minimumStudySeconds }.count

        let first: Date? = store.events.lazy.filter { $0.kind == "studyTime" }.map(\.date).min()
        let span: Int = first.map { Self.days(from: $0, to: now, calendar: calendar) + 1 } ?? 1
        let history: [DailySeconds] = overview.secondsByDay(days: max(1, span))
        totalSeconds = history.reduce(0) { $0 + $1.seconds }
        activeDays = history.filter { $0.seconds >= StudyTime.minimumStudySeconds }.count

        let position: Int = (calendar.component(.weekday, from: now) - calendar.firstWeekday + 7) % 7
        heatDays = overview.secondsByDay(days: (Self.heatWeeks - 1) * 7 + position + 1)
        let recent: [DailySeconds] = overview.secondsByDay(days: Self.recentLength)
        recentDays = recent.map(\.day)
        courses = store.courses.map { Self.insight(for: $0, overview: overview, store: store, span: span) }
    }

    private static func insight(for course: Course, overview: StudyOverview, store: LearningStore, span: Int) -> CourseInsight {
        let progress = CourseProgress(course: course, store: store)
        let completed: Set<UUID> = progress.completedPoints
        let essentials: [KnowledgePoint] = course.points.filter { $0.priority == 0 }
        let covered: Int = essentials.filter { completed.contains($0.id) }.count
        let plan: CoursePlan = overview.coursePlan(for: course.id)
        let history: [DailySeconds] = overview.secondsByDay(days: max(1, span), courseID: course.id)
        let recent: [DailySeconds] = overview.secondsByDay(days: recentLength, courseID: course.id)
        let memory: MemoryCounts = overview.review(for: course.id)?.memoryCounts ?? MemoryCounts()
        return CourseInsight(course: course, status: plan.status, completedPoints: completed.count,
                             totalPoints: course.points.count, essentialsCovered: covered, essentialsTotal: essentials.count,
                             memory: memory, seconds: history.reduce(0) { $0 + $1.seconds },
                             remainingMinutes: overview.remainingMinutes(for: course), pace: overview.pace(for: course),
                             targetDate: plan.targetDate, recent: recent.map(\.seconds))
    }

    private static func days(from start: Date, to end: Date, calendar: Calendar) -> Int {
        let from: Date = calendar.startOfDay(for: start)
        let to: Date = calendar.startOfDay(for: end)
        return max(0, calendar.dateComponents([.day], from: from, to: to).day ?? 0)
    }

    /// The heat-map step of a day: 0 for no study, then up to 4 for an hour or more.
    static func heatLevel(seconds: Double) -> Int {
        let minutes: Double = seconds / 60
        if minutes < 1 { return 0 }
        if minutes < 15 { return 1 }
        if minutes < 30 { return 2 }
        if minutes < 60 { return 3 }
        return 4
    }
}
