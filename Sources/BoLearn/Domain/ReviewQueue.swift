import BoLearnCore
import Foundation

/// What one course's event log says about its current lessons, gathered in a single pass.
struct CourseLedger {
    struct LatestAnswer {
        var date: Date
        var missed: Bool
    }

    /// Correct answers per lesson, by question ID string, as `CourseProgress.passedQuestions` counts them.
    private(set) var passed: [UUID: Set<String>] = [:]
    private(set) var readLessons = Set<UUID>()
    /// Knowledge-point attempts, without vocabulary cards and skill challenges.
    private(set) var attempts: [UUID: [ReviewAttempt]] = [:]
    private(set) var latestAnswers: [UUID: LatestAnswer] = [:]
    /// The lesson of the latest opened session, when it is a current revision.
    private(set) var lastOpenedLesson: UUID?
    private(set) var lastStudied: Date?
    /// Study time as intervals ending at the moment it was recorded.
    private(set) var studyIntervals: [DateInterval] = []
    private(set) var answerDates: [Date] = []

    init(course: Course, events: [StudyEvent]) {
        var revisions: [UUID: UUID] = [:]
        for lesson in course.lessons { revisions[lesson.id] = lesson.revision }
        var lastSession: StudyEvent?
        for event in events where event.courseID == course.id {
            let current: Bool = event.lessonID.map { revisions[$0] == event.revision } ?? false
            switch event.kind {
            case "answer", "japaneseReview":
                answerDates.append(event.date)
                lastStudied = max(lastStudied ?? event.date, event.date)
                guard event.kind == "answer", current, let lessonID = event.lessonID else { continue }
                record(answer: event, lesson: lessonID)
            case "studyTime":
                lastStudied = max(lastStudied ?? event.date, event.date)
                if let interval = Self.studyInterval(event) { studyIntervals.append(interval) }
            case "read":
                if current, let lessonID = event.lessonID { readLessons.insert(lessonID) }
            case "sessionOpened":
                lastSession = event
            default:
                continue
            }
        }
        if let lastSession, let lessonID = lastSession.lessonID, revisions[lessonID] == lastSession.revision {
            lastOpenedLesson = lessonID
        }
    }

    /// When a study-time event's minutes happened. The recorded start and end come first: after an idle stop the event is
    /// written later than the study ended, so `date - seconds` could move minutes across midnight. Older events without
    /// both details fall back to that arithmetic.
    static func studyInterval(_ event: StudyEvent) -> DateInterval? {
        let formatter = ISO8601DateFormatter()
        if let start = event.details["start"].flatMap(formatter.date(from:)),
           let end = event.details["end"].flatMap(formatter.date(from:)), end > start {
            return DateInterval(start: start, end: end)
        }
        guard let raw = event.details["seconds"], let seconds = Double(raw), seconds.isFinite, seconds > 0 else { return nil }
        return DateInterval(start: event.date.addingTimeInterval(-seconds), end: event.date)
    }

    private mutating func record(answer event: StudyEvent, lesson: UUID) {
        let correct: Bool = event.details["correct"] == "true"
        let assisted: Bool = event.details["hinted"] == "true" || event.details["guess"] == "true"
        if correct, let question = event.details["questionID"] { passed[lesson, default: []].insert(question) }
        if let source = event.details["confirmedSourceID"] {
            passed[lesson, default: []].insert(source)
            if let id = UUID(uuidString: source) { latestAnswers[id] = LatestAnswer(date: event.date, missed: false) }
        }
        // Vocabulary cards keep their own schedule in JapaneseReview.
        guard event.details["cardID"] == nil else { return }
        if let question = event.details["questionID"].flatMap(UUID.init(uuidString:)) {
            latestAnswers[question] = LatestAnswer(date: event.date, missed: !correct || assisted)
        }
        if let point = event.details["pointID"].flatMap(UUID.init(uuidString:)) {
            attempts[point, default: []].append(ReviewAttempt(date: event.date, correct: correct, assisted: assisted))
        }
    }
}

/// One knowledge point to review now and the question to ask for it.
struct ReviewItem: Identifiable, Equatable {
    enum Reason: Equatable {
        /// The latest answer was wrong or assisted.
        case repair
        /// The scheduled day has arrived.
        case due
    }

    var id: UUID { point.id }
    let courseID: UUID
    let lesson: Lesson
    let point: KnowledgePoint
    var question: PracticeQuestion
    let state: ReviewState
    let reason: Reason
}

/// Spaced review of a course's knowledge points on `ReviewLadder.knowledge`, derived from the event log. Every point the
/// learner has answered at least once in its lesson's current revision is scheduled.
@MainActor
struct CourseReview {
    let course: Course
    let now: Date
    let calendar: Calendar
    /// What to review now, one item per point: repairs (oldest miss first), then due points (most overdue first).
    let due: [ReviewItem]
    /// The expected review day of every point that can be reviewed, for the forecast chart. Repairs count today.
    let dueDates: [Date]
    /// Points of the course at each memory level. Points of a lesson the route marks known are left out until answered.
    let memoryCounts: MemoryCounts
    private let states: [UUID: ReviewState]

    init(course: Course, store: LearningStore, now: Date = .now, calendar: Calendar = .current) {
        let route = CourseAdaptation(course: course, store: store, events: store.events)
        self.init(course: course, store: store, route: route, ledger: CourseLedger(course: course, events: store.events),
                  now: now, calendar: calendar)
    }

    init(course: Course, store: LearningStore, route: CourseAdaptation, ledger: CourseLedger, now: Date, calendar: Calendar) {
        self.course = course
        self.now = now
        self.calendar = calendar
        var states: [UUID: ReviewState] = [:]
        for (point, attempts) in ledger.attempts {
            states[point] = ReviewScheduler.state(after: attempts, ladder: .knowledge, calendar: calendar)
        }
        self.states = states
        let candidates: [ReviewItem] = Self.candidates(course: course, store: store, route: route, ledger: ledger, states: states)
        let order: [Int] = ReviewQueue.order(candidates.map(\.state), at: now, calendar: calendar)
        due = order.map { candidates[$0] }
        dueDates = candidates.map { ReviewQueue.dueDate($0.state, at: now, calendar: calendar) }
        var counts = MemoryCounts()
        for lesson in course.lessons {
            let known: Bool = route.isKnown(lesson)
            for point in lesson.points where !(known && states[point.id] == nil) {
                counts[ReviewScheduler.level(states[point.id], ladder: .knowledge)] += 1
            }
        }
        memoryCounts = counts
    }

    func state(for point: KnowledgePoint) -> ReviewState? { states[point.id] }

    func level(for point: KnowledgePoint) -> MemoryLevel { ReviewScheduler.level(states[point.id], ladder: .knowledge) }

    /// Estimated chance of recall now; nil for a point never answered.
    func retention(for point: KnowledgePoint) -> Double? {
        states[point.id].map { ReviewScheduler.retention($0, at: now, ladder: .knowledge, calendar: calendar) }
    }

    /// Every scheduled point that can be asked, in route order, whether due or not. The same skips as
    /// `CourseProgress.reviews`: known lessons and questions, and deferred material while ordinary lessons remain.
    private static func candidates(course: Course, store: LearningStore, route: CourseAdaptation, ledger: CourseLedger,
                                   states: [UUID: ReviewState]) -> [ReviewItem] {
        let hasRegularLessons: Bool = course.lessons.contains { lesson in
            guard !route.isLater(lesson) else { return false }
            let required: [PracticeQuestion] = store.questions(course: course.id, lesson: lesson)
            let passed: Set<String> = ledger.passed[lesson.id] ?? []
            return !CourseProgress.isComplete(lesson, required: required, passed: passed, route: route)
        }
        var items: [ReviewItem] = []
        for lesson in route.orderedLessons {
            guard lesson.points.contains(where: { states[$0.id] != nil }) else { continue }
            if route.isKnown(lesson) || hasRegularLessons && route.isLater(lesson) { continue }
            let questions: [PracticeQuestion] = store.allPracticeQuestions(course: course.id, lesson: lesson).filter { question in
                !route.isKnown(question, lesson: lesson) && !(hasRegularLessons && route.isDeferred(question, lesson: lesson))
            }
            for point in lesson.points {
                guard let state = states[point.id] else { continue }
                let all: [PracticeQuestion] = questions.filter { $0.pointID == point.id }
                // A runnable Go problem takes minutes; it is a review variant only when the point has nothing quicker.
                let quick: [PracticeQuestion] = all.filter { $0.kind != .go }
                let options: [PracticeQuestion] = quick.isEmpty ? all : quick
                let variants: [ReviewVariant] = options.map { question in
                    let latest = ledger.latestAnswers[question.id]
                    return ReviewVariant(id: question.id, lastAnswered: latest?.date, lastMissed: latest?.missed ?? false)
                }
                guard let chosen = ReviewQueue.variant(variants),
                      let question = options.first(where: { $0.id == chosen }) else { continue }
                items.append(ReviewItem(courseID: course.id, lesson: lesson, point: point, question: question, state: state,
                                        reason: state.needsRepair ? .repair : .due))
            }
        }
        return items
    }
}
