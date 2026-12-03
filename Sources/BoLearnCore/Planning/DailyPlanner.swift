import Foundation

public enum CourseStatus: String, Codable, Sendable, CaseIterable { case active, maintenance, paused }

public struct PlanSettings: Equatable, Codable, Sendable {
    /// Clamped to 5...240 by init.
    public var dailyMinutes: Int
    /// Calendar weekday numbers, 1 = Sunday … 7 = Saturday. Numbers outside 1...7 are dropped by init.
    public var studyWeekdays: Set<Int>

    public init(dailyMinutes: Int = 30, studyWeekdays: Set<Int> = [1, 2, 3, 4, 5, 6, 7]) {
        self.dailyMinutes = min(240, max(5, dailyMinutes))
        self.studyWeekdays = studyWeekdays.filter { (1...7).contains($0) }
    }

    private enum CodingKeys: String, CodingKey { case dailyMinutes, studyWeekdays }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(dailyMinutes: try container.decode(Int.self, forKey: .dailyMinutes),
                  studyWeekdays: try container.decode(Set<Int>.self, forKey: .studyWeekdays))
    }
}

public struct PlanLesson: Equatable, Sendable {
    public var id: UUID
    /// Estimated minutes still needed for this lesson, ≥ 1.
    public var minutes: Int
    /// Opened earlier and not finished.
    public var isResume: Bool

    public init(id: UUID, minutes: Int, isResume: Bool = false) {
        self.id = id
        self.minutes = max(1, minutes)
        self.isResume = isResume
    }
}

public struct PlanCourse: Equatable, Sendable {
    public var id: UUID
    public var status: CourseStatus
    /// Knowledge reviews due now.
    public var dueReviews: Int
    /// Language course with a daily vocabulary session.
    public var hasDailyPractice: Bool
    /// Vocabulary cards due now.
    public var dueWords: Int
    /// New words still available today.
    public var newWords: Int
    /// Unfinished lessons in study order.
    public var lessons: [PlanLesson]
    public var lastStudied: Date?
    public var targetDate: Date?

    public init(id: UUID, status: CourseStatus = .active, dueReviews: Int = 0, hasDailyPractice: Bool = false, dueWords: Int = 0,
                newWords: Int = 0, lessons: [PlanLesson] = [], lastStudied: Date? = nil, targetDate: Date? = nil) {
        self.id = id
        self.status = status
        self.dueReviews = dueReviews
        self.hasDailyPractice = hasDailyPractice
        self.dueWords = dueWords
        self.newWords = newWords
        self.lessons = lessons
        self.lastStudied = lastStudied
        self.targetDate = targetDate
    }

    /// Sum of lesson minutes.
    public var remainingMinutes: Int { lessons.reduce(0) { $0 + max(1, $1.minutes) } }
}

public enum PlanReason: Equatable, Sendable {
    case reviewsDue, wordsDue, newWords, resume, nextUp
    case behindPace(days: Int)
    case rotation(daysSince: Int)
}

public struct PlanBlock: Equatable, Identifiable, Sendable {
    public enum Kind: Equatable, Sendable { case review, dailyPractice, lesson }
    /// "review", "daily-<uuid>", "lesson-<uuid>".
    public var id: String
    public var kind: Kind
    /// nil for the mixed review block.
    public var courseID: UUID?
    public var lessonID: UUID?
    /// Review items or words; 1 for a lesson.
    public var count: Int
    public var minutes: Int
    public var reason: PlanReason
    /// Beyond today's budget, or today is a rest day, or the goal is met.
    public var optional: Bool

    public init(id: String, kind: Kind, courseID: UUID?, lessonID: UUID?, count: Int, minutes: Int, reason: PlanReason,
                optional: Bool) {
        self.id = id
        self.kind = kind
        self.courseID = courseID
        self.lessonID = lessonID
        self.count = count
        self.minutes = minutes
        self.reason = reason
        self.optional = optional
    }
}

public struct DailyPlan: Equatable, Sendable {
    public var blocks: [PlanBlock]
    public var budgetMinutes: Int
    public var studiedMinutes: Int
    /// Minutes of the non-optional blocks.
    public var plannedMinutes: Int
    public var isRestDay: Bool
    public var goalMet: Bool

    public init(blocks: [PlanBlock], budgetMinutes: Int, studiedMinutes: Int, plannedMinutes: Int, isRestDay: Bool,
                goalMet: Bool) {
        self.blocks = blocks
        self.budgetMinutes = budgetMinutes
        self.studiedMinutes = studiedMinutes
        self.plannedMinutes = plannedMinutes
        self.isRestDay = isRestDay
        self.goalMet = goalMet
    }
}

public enum DailyPlanner {
    public static let secondsPerReview = 40
    public static let secondsPerDueWord = 20
    public static let secondsPerNewWord = 45
    public static let sceneSeconds = 120
    public static let reviewShare = 0.4
    public static let minimumReviewMinutes = 5
    /// A capped review that would leave this many items or fewer behind takes them all.
    public static let reviewRemainderTolerance = 5
    static let maximumLessonCandidates = 6

    public static func plan(courses: [PlanCourse], settings: PlanSettings, studiedSeconds: Double, now: Date,
                            calendar: Calendar) -> DailyPlan {
        // Step 1.
        let budget: Int = settings.dailyMinutes
        let studied: Int = studiedSeconds.isFinite ? Int(max(0, studiedSeconds) / 60) : 0
        let goalMet: Bool = studied >= budget
        let isRestDay: Bool = !StudyDays.isStudyDay(now, weekdays: settings.studyWeekdays, calendar: calendar)
        let remaining: Int = max(0, budget - studied)
        let eligible: [PlanCourse] = courses.filter { $0.status != .paused }
        let practice: [PlanBlock] = dailyPracticeBlocks(eligible)
        let context = LessonContext(courses: courses, settings: settings, now: now, calendar: calendar)
        let candidates: [Candidate] = lessonCandidates(context)
        // Step 2.
        var blocks: [PlanBlock] = []
        let review: PlanBlock? = reviewBlock(eligible, budget: budget, hasOtherWork: !practice.isEmpty || !candidates.isEmpty)
        if let review { blocks.append(review) }
        // Step 3.
        blocks += practice
        // Step 4.
        let used: Int = (review?.minutes ?? 0) + practice.reduce(0) { $0 + $1.minutes }
        blocks += lessonBlocks(candidates, available: max(0, remaining - used))
        // Step 5.
        if isRestDay || goalMet {
            for index in blocks.indices { blocks[index].optional = true }
        }
        // Step 6.
        let planned: Int = blocks.filter { !$0.optional }.reduce(0) { $0 + $1.minutes }
        return DailyPlan(blocks: blocks, budgetMinutes: budget, studiedMinutes: studied, plannedMinutes: planned,
                         isRestDay: isRestDay, goalMet: goalMet)
    }

    // MARK: Step 2

    private static func reviewBlock(_ eligible: [PlanCourse], budget: Int, hasOtherWork: Bool) -> PlanBlock? {
        let due: Int = eligible.reduce(0) { $0 + max(0, $1.dueReviews) }
        guard due > 0 else { return nil }
        let share: Int = Int(Double(budget) * reviewShare)
        let cap: Int = hasOtherWork ? max(minimumReviewMinutes, share) : budget
        let fitting: Int = cap * 60 / secondsPerReview
        let capped: Int = min(due, max(1, fitting))
        // Asking 18 of 19 items saves no real time and leaves a stray item for tomorrow.
        let count: Int = due - capped <= reviewRemainderTolerance ? due : capped
        let minutes: Int = max(1, ceilMinutes(seconds: count * secondsPerReview))
        return PlanBlock(id: "review", kind: .review, courseID: nil, lessonID: nil, count: count, minutes: minutes,
                         reason: .reviewsDue, optional: false)
    }

    // MARK: Step 3

    private static func dailyPracticeBlocks(_ eligible: [PlanCourse]) -> [PlanBlock] {
        let practising: [PlanCourse] = eligible.filter { course in
            guard course.hasDailyPractice else { return false }
            return course.dueWords > 0 || (course.status == .active && course.newWords > 0)
        }
        let ordered: [PlanCourse] = practising.sorted { left, right in
            let leftDue: Int = max(0, left.dueWords)
            let rightDue: Int = max(0, right.dueWords)
            if leftDue != rightDue { return leftDue > rightDue }
            return left.id.uuidString < right.id.uuidString
        }
        return ordered.map { course in
            let due: Int = max(0, course.dueWords)
            let isActive: Bool = course.status == .active
            let fresh: Int = isActive ? max(0, course.newWords) : 0
            var seconds: Int = due * secondsPerDueWord + fresh * secondsPerNewWord
            if isActive { seconds += sceneSeconds }
            let minutes: Int = max(1, ceilMinutes(seconds: seconds))
            let reason: PlanReason = due > 0 ? .wordsDue : .newWords
            return PlanBlock(id: "daily-\(course.id.uuidString)", kind: .dailyPractice, courseID: course.id, lessonID: nil,
                             count: due + fresh, minutes: minutes, reason: reason, optional: false)
        }
    }

    // MARK: Step 4

    struct LessonContext {
        var active: [PlanCourse]
        var perDay: Int
        var settings: PlanSettings
        var now: Date
        var calendar: Calendar

        init(courses: [PlanCourse], settings: PlanSettings, now: Date, calendar: Calendar) {
            self.active = courses.filter { $0.status == .active }
            self.perDay = Pace.learningMinutesPerStudyDay(settings: settings, activeCourses: active.count)
            self.settings = settings
            self.now = now
            self.calendar = calendar
        }

        func daysBehind(_ course: PlanCourse) -> Int {
            guard course.targetDate != nil else { return 0 }
            let estimate: PaceEstimate = Pace.estimate(remainingMinutes: course.remainingMinutes, minutesPerStudyDay: perDay,
                                                       settings: settings, targetDate: course.targetDate, now: now,
                                                       calendar: calendar)
            return estimate.daysBehind
        }

        func daysSince(_ course: PlanCourse) -> Int? {
            guard let last = course.lastStudied else { return nil }
            return CalendarDays.between(last, now, calendar: calendar)
        }
    }

    struct Candidate {
        var course: PlanCourse
        var lesson: PlanLesson
        var reason: PlanReason
    }

    private struct RankedCourse {
        var course: PlanCourse
        var resumes: Bool
        var behind: Int
        var reason: PlanReason
    }

    static func lessonCandidates(_ context: LessonContext) -> [Candidate] {
        let ranked: [RankedCourse] = context.active.filter { !$0.lessons.isEmpty }.map { course in
            let behind: Int = context.daysBehind(course)
            return RankedCourse(course: course, resumes: course.lessons[0].isResume, behind: behind,
                                reason: courseReason(course, behind: behind, context: context))
        }
        let ordered: [RankedCourse] = ranked.sorted(by: precedes)
        var candidates: [Candidate] = []
        var round: Int = 0
        while candidates.count < maximumLessonCandidates {
            let row: [RankedCourse] = ordered.filter { $0.course.lessons.count > round }
            if row.isEmpty { break }
            for entry in row where candidates.count < maximumLessonCandidates {
                let lesson: PlanLesson = entry.course.lessons[round]
                let reason: PlanReason = lesson.isResume ? .resume : entry.reason
                candidates.append(Candidate(course: entry.course, lesson: lesson, reason: reason))
            }
            round += 1
        }
        return candidates
    }

    private static func courseReason(_ course: PlanCourse, behind: Int, context: LessonContext) -> PlanReason {
        if behind > 0 { return .behindPace(days: behind) }
        if context.active.count >= 2, let since = context.daysSince(course), since >= 2 { return .rotation(daysSince: since) }
        return .nextUp
    }

    private static func precedes(_ left: RankedCourse, _ right: RankedCourse) -> Bool {
        if left.resumes != right.resumes { return left.resumes }
        let leftID: String = left.course.id.uuidString
        let rightID: String = right.course.id.uuidString
        if left.resumes {
            // Most recently studied first; a resume without a study date goes last.
            switch (left.course.lastStudied, right.course.lastStudied) {
            case let (l?, r?) where l != r: return l > r
            case (.some, .none): return true
            case (.none, .some): return false
            default: return leftID < rightID
            }
        }
        if left.behind != right.behind { return left.behind > right.behind }
        // Least recently studied first; never studied comes before everything.
        switch (left.course.lastStudied, right.course.lastStudied) {
        case let (l?, r?) where l != r: return l < r
        case (.none, .some): return true
        case (.some, .none): return false
        default: return leftID < rightID
        }
    }

    private static func lessonBlocks(_ candidates: [Candidate], available: Int) -> [PlanBlock] {
        var blocks: [PlanBlock] = []
        var total: Int = 0
        for (index, candidate) in candidates.enumerated() {
            let minutes: Int = max(1, candidate.lesson.minutes)
            let fits: Bool = index == 0 || total + minutes <= available
            blocks.append(PlanBlock(id: "lesson-\(candidate.lesson.id.uuidString)", kind: .lesson,
                                    courseID: candidate.course.id, lessonID: candidate.lesson.id, count: 1,
                                    minutes: minutes, reason: candidate.reason, optional: !fits))
            if !fits { break }
            total += minutes
        }
        return blocks
    }

    private static func ceilMinutes(seconds: Int) -> Int { (max(0, seconds) + 59) / 60 }
}
