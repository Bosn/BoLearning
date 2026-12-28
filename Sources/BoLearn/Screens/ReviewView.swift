import BoLearnCore
import SwiftUI

/// Review: what is due to be remembered, what is coming, how each course's memory stands, and the mixed review session.
struct ReviewView: View {
    @ObservedObject var store: LearningStore
    @ObservedObject var ai: AIService
    @ObservedObject var nav: Navigation
    @ObservedObject var clock: StudyClock
    @State private var session: ReviewSessionState?

    var body: some View {
        if session != nil {
            ReviewSessionView(store: store, ai: ai, nav: nav, clock: clock, state: sessionBinding) { session = nil }
        } else {
            ReviewHome(store: store, nav: nav, overview: StudyOverview(store: store)) { items in
                session = ReviewSessionState(items: items)
            }
        }
    }

    private var sessionBinding: Binding<ReviewSessionState> {
        Binding(get: { session ?? ReviewSessionState(items: []) }, set: { session = $0 })
    }

    /// Vocabulary cards whose next review falls within the coming seven days.
    @MainActor static func upcomingWords(store: LearningStore, course: Course, now: Date = .now) -> Int {
        guard course.targetLanguage == "ja" else { return 0 }
        var latest: [String: StudyEvent] = [:]
        for event in JapaneseReview.activeEvents(store.events, course: course) {
            if let card = event.details["cardID"] { latest[card] = event }
        }
        let formatter = ISO8601DateFormatter()
        let horizon: Date = now.addingTimeInterval(7 * 24 * 3600)
        var count: Int = 0
        for event in latest.values {
            guard let raw = event.details["due"], let due = formatter.date(from: raw) else { continue }
            if due > now && due <= horizon { count += 1 }
        }
        return count
    }
}

/// One course's review picture, computed once per screen update.
struct ReviewCourseSummary: Identifiable {
    let course: Course
    let status: CourseStatus
    let due: [ReviewItem]
    let dueWords: Int
    let upcomingWords: Int
    let memory: MemoryCounts
    var id: UUID { course.id }
    var isPaused: Bool { status == .paused }

    /// Courses with something learned or vocabulary scheduled, in the store's order.
    @MainActor static func build(overview: StudyOverview, store: LearningStore) -> [ReviewCourseSummary] {
        store.courses.compactMap { course -> ReviewCourseSummary? in
            let plan: PlanCourse? = overview.planCourse(for: course.id)
            let review: CourseReview? = overview.review(for: course.id)
            let memory: MemoryCounts = review?.memoryCounts ?? MemoryCounts()
            let upcoming: Int = ReviewView.upcomingWords(store: store, course: course, now: overview.now)
            let summary = ReviewCourseSummary(course: course, status: plan?.status ?? .active, due: review?.due ?? [],
                                              dueWords: plan?.dueWords ?? 0, upcomingWords: upcoming, memory: memory)
            let learned: Bool = memory.total > memory.new
            return learned || summary.dueWords > 0 || upcoming > 0 ? summary : nil
        }
    }
}

/// The Review page when no session is running.
private struct ReviewHome: View {
    @ObservedObject var store: LearningStore
    @ObservedObject var nav: Navigation
    let overview: StudyOverview
    let start: ([ReviewItem]) -> Void

    var body: some View {
        // One session takes today's planned share; the rest stay due for the next session.
        let items: [ReviewItem] = ReviewSessionPlan.interleave(overview.sessionItems)
        let dueCount: Int = overview.reviewItems.count
        let courses: [ReviewCourseSummary] = ReviewCourseSummary.build(overview: overview, store: store)
        let forecast: [Int] = overview.forecast(days: 14)
        PageScaffold(title: L("nav.review"), subtitle: subtitle(dueCount)) {
            ReviewNowCard(items: items, dueCount: dueCount, courses: courses, dueWords: overview.dueWordCount,
                          next: ReviewSessionPlan.nextArrival(forecast: forecast), now: overview.now,
                          start: { start(items) }, practiceWords: openDaily)
            ReviewForecastCard(counts: forecast, now: overview.now)
            if !courses.isEmpty {
                ReviewCoursesSection(courses: courses, nav: nav, practiceWords: openDaily)
            }
            ReviewLadderCard()
        }
    }

    private func subtitle(_ count: Int) -> String {
        count > 0 ? LC("review.subtitle.due", count) : L("review.subtitle.idle")
    }

    private func openDaily(_ courseID: UUID) {
        nav.destination = .daily(courseID)
    }
}
