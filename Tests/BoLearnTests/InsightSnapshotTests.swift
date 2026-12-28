import AppKit
import BoLearnCore
import SwiftUI
import XCTest
@testable import BoLearn

/// Review, the skill map, Insights, History, Settings and the feedback sheets on the demo library, plus the review
/// session rules.
@MainActor
final class InsightSnapshotTests: XCTestCase {
    private static let page = CGSize(width: 1280, height: 820)
    /// The content area of a window at its minimum size, beside the sidebar.
    private static let narrow = CGSize(width: 668, height: 580)
    private static let languages: [String] = ["zh-Hans", "ja", "ko"]

    override func setUp() {
        super.setUp()
        _ = NSApplication.shared
    }

    // MARK: Review rules

    func testInterleaveTakesCoursesInTurnAndKeepsEachCoursesOrder() throws {
        let store = try DemoLibrary.open(for: self)
        let items: [ReviewItem] = StudyOverview(store: store).reviewItems
        XCTAssertGreaterThanOrEqual(Set(items.map(\.courseID)).count, 2)
        let mixed: [ReviewItem] = ReviewSessionPlan.interleave(items)
        XCTAssertEqual(mixed.count, items.count)
        XCTAssertEqual(Set(mixed.map(\.id)), Set(items.map(\.id)))
        XCTAssertNotEqual(mixed[0].courseID, mixed[1].courseID)
        for course in Set(items.map(\.courseID)) {
            XCTAssertEqual(mixed.filter { $0.courseID == course }.map(\.id), items.filter { $0.courseID == course }.map(\.id))
        }
    }

    func testReturnsGroupByDayLargestFirstAndNeverBeforeTomorrow() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? .current
        let now: Date = Date(timeIntervalSince1970: 1_800_000_000)
        let day: (Int) -> Date = { calendar.date(byAdding: .day, value: $0, to: now) ?? now }
        let dates: [Date] = [day(3), day(3), day(1), day(3), day(0), day(7)]
        let groups: [ReviewReturn] = ReviewSessionPlan.returns(dueDates: dates, now: now, calendar: calendar)
        XCTAssertEqual(groups.map(\.days), [3, 1, 7])
        XCTAssertEqual(groups.map(\.count), [3, 2, 1])
        XCTAssertNil(ReviewSessionPlan.nextArrival(forecast: [4, 0, 0]))
        XCTAssertEqual(ReviewSessionPlan.nextArrival(forecast: [4, 0, 2, 5])?.days, 2)
        XCTAssertEqual(ReviewSessionPlan.minutes(for: 0), 1)
        XCTAssertEqual(ReviewSessionPlan.minutes(for: 3), 2)
    }

    func testAnswerRecordedDuringTheSessionBecomesTheOutcome() throws {
        let store = try DemoLibrary.open(for: self)
        let item: ReviewItem = try XCTUnwrap(StudyOverview(store: store).reviewItems.first)
        let course: Course = try XCTUnwrap(store.courses.first { $0.id == item.courseID })
        var session = ReviewSessionState(items: [item])
        let assisted = ReviewOutcome(correct: true, assisted: true)
        try store.record("answer", course: course.id, lesson: item.lesson, details: [
            "questionID": item.question.id.uuidString, "pointID": item.point.id.uuidString,
            "correct": "true", "hinted": "true",
        ])
        XCTAssertNil(session.outcomes[item.id])
        var replacement = item.question
        replacement.id = UUID()
        session.items[0].question = replacement
        session.record(assisted, for: item.question.id)
        XCTAssertNil(session.outcomes[item.id])
        session.record(assisted, for: replacement.id)
        session.record(ReviewOutcome(correct: true, assisted: false), for: replacement.id)
        XCTAssertEqual(session.outcomes[item.id], assisted)
        let review = CourseReview(course: course, store: store)
        XCTAssertFalse(review.due.contains { $0.id == item.id && $0.reason == .due })
    }

    func testStudyPlanSentenceNamesMinutesAndDays() {
        let defaults = UserDefaults.standard
        let previous: String? = defaults.string(forKey: "uiLanguage")
        defer { if let previous { defaults.set(previous, forKey: "uiLanguage") } else { defaults.removeObject(forKey: "uiLanguage") } }
        defaults.set("en", forKey: "uiLanguage")
        let weekdays = PlanSettings(dailyMinutes: 45, studyWeekdays: [2, 3, 4, 5, 6])
        XCTAssertEqual(StudyPlanWords.summary(weekdays),
                       "BoLearn plans about 45 minutes on 5 days a week. Other days are rest days and never break your streak.")
        XCTAssertEqual(StudyPlanWords.summary(PlanSettings(dailyMinutes: 30)), "BoLearn plans about 30 minutes every day.")
    }

    // MARK: Snapshots

    private func services() -> (AIService, Navigation, StudyClock) {
        (AIService(), Navigation(), StudyClock())
    }

    func testReviewSnapshots() throws {
        let store = try DemoLibrary.open(for: self)
        let (ai, nav, clock) = services()
        nav.destination = .review
        let page = { ReviewView(store: store, ai: ai, nav: nav, clock: clock) }
        try Snapshot.write("insight-review-home-en", size: Self.page) { page() }
        try Snapshot.write("insight-review-home-dark", size: Self.page, dark: true) { page() }
        try Snapshot.write("insight-review-home-narrow", size: Self.narrow) { page() }
        try Snapshot.write("insight-review-home-long", size: CGSize(width: 1280, height: 2100)) { page() }
        for language in Self.languages {
            try Snapshot.write("insight-review-home-" + language, size: Self.page, language: language) { page() }
        }

        let items: [ReviewItem] = ReviewSessionPlan.interleave(StudyOverview(store: store).reviewItems)
        var state = ReviewSessionState(items: items)
        let session = { (value: ReviewSessionState) in
            ReviewSessionView(store: store, ai: ai, nav: nav, clock: clock, state: .constant(value)) {}
        }
        try Snapshot.write("insight-review-session-en", size: Self.page) { session(state) }
        try Snapshot.write("insight-review-session-ja", size: Self.page, language: "ja") { session(state) }
        state.outcomes[items[0].id] = ReviewOutcome(correct: false, assisted: false)
        try Snapshot.write("insight-review-session-answered", size: Self.page) { session(state) }
        try Snapshot.write("insight-review-session-dark", size: Self.page, dark: true) { session(state) }
        clock.end()

        var summary = ReviewSessionState(items: items)
        for (index, item) in items.enumerated() where index < items.count - 1 {
            summary.outcomes[item.id] = ReviewOutcome(correct: index != 1, assisted: index == 2)
        }
        summary.finished = true
        try Snapshot.write("insight-review-summary-en", size: Self.page) { session(summary) }
        try Snapshot.write("insight-review-summary-ko", size: Self.page, language: "ko") { session(summary) }
        try Snapshot.write("insight-review-summary-narrow", size: Self.narrow) { session(summary) }
    }

    func testEmptyLibrarySnapshots() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("bolearn-empty-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
        let store = LearningStore()
        try store.open(repository: folder)
        let (ai, nav, clock) = services()
        try Snapshot.write("insight-review-empty-en", size: Self.page) {
            ReviewView(store: store, ai: ai, nav: nav, clock: clock)
        }
        try Snapshot.write("insight-overview-empty-en", size: Self.page) { InsightsView(store: store, nav: nav) }
        try Snapshot.write("insight-map-empty-en", size: Self.page) {
            AtlasView(store: store, ai: ai, nav: nav, clock: clock)
        }
    }

    func testSettingsSnapshots() throws {
        let store = try DemoLibrary.open(for: self)
        let (ai, _, _) = services()
        let page = { SettingsView(store: store, ai: ai, chooseFolder: {}) }
        try Snapshot.write("insight-settings-en", size: Self.page) { page() }
        try Snapshot.write("insight-settings-dark", size: Self.page, dark: true) { page() }
        try Snapshot.write("insight-settings-narrow", size: Self.narrow) { page() }
        for language in Self.languages {
            try Snapshot.write("insight-settings-" + language, size: Self.page, language: language) { page() }
        }
        try store.setPlanSettings(PlanSettings(dailyMinutes: 45, studyWeekdays: [2, 3, 4, 5, 6]))
        try Snapshot.write("insight-settings-weekdays", size: Self.page) { page() }
        XCTAssertEqual(store.planSettings.studyWeekdays, [2, 3, 4, 5, 6])
    }

    func testInsightsSnapshots() throws {
        let store = try DemoLibrary.open(for: self)
        let (_, nav, _) = services()
        nav.destination = .dashboard
        let page = { InsightsView(store: store, nav: nav) }
        try Snapshot.write("insight-overview-en", size: Self.page) { page() }
        try Snapshot.write("insight-overview-dark", size: Self.page, dark: true) { page() }
        try Snapshot.write("insight-overview-narrow", size: Self.narrow) { page() }
        for language in Self.languages {
            try Snapshot.write("insight-overview-" + language, size: Self.page, language: language) { page() }
        }
        try Snapshot.write("insight-overview-long", size: CGSize(width: 1280, height: 1500)) { page() }
        nav.destination = .history
        try Snapshot.write("insight-history-en", size: Self.page) { page() }
        try Snapshot.write("insight-history-dark", size: Self.page, dark: true) { page() }
        try Snapshot.write("insight-history-narrow", size: Self.narrow) { page() }
        try Snapshot.write("insight-history-zh-Hans", size: Self.page, language: "zh-Hans") { page() }
        let course: Course = try XCTUnwrap(store.courses.first { !((try? store.archives(course: $0.id)) ?? []).isEmpty })
        let archive: OutlineArchive = try XCTUnwrap(try store.archives(course: course.id).first)
        try Snapshot.write("insight-archive-en", size: CGSize(width: 760, height: 640)) {
            ArchiveReader(store: store, archive: archive)
        }
    }

    func testMapSnapshots() throws {
        let store = try DemoLibrary.open(for: self)
        let (ai, nav, clock) = services()
        let page = { AtlasView(store: store, ai: ai, nav: nav, clock: clock) }
        try Snapshot.write("insight-map-en", size: Self.page) { page() }
        try Snapshot.write("insight-map-dark", size: Self.page, dark: true) { page() }
        try Snapshot.write("insight-map-narrow", size: Self.narrow) { page() }
        try Snapshot.write("insight-map-ja", size: Self.page, language: "ja") { page() }
        let course: Course = try XCTUnwrap(store.courses.first { course in
            !course.branches.isEmpty && store.events.contains { $0.courseID == course.id }
        })
        let branch: SkillBranch = try XCTUnwrap(course.branches.first)
        try Snapshot.write("insight-challenge-en", size: CGSize(width: 640, height: 600)) {
            ChallengeSheet(clock: clock, store: store, ai: ai, course: course, branch: branch)
        }
    }

    func testFeedbackSnapshots() throws {
        let store = try DemoLibrary.open(for: self)
        let course: Course = try XCTUnwrap(store.courses.first { !CourseAdaptation(course: $0, store: store, events: store.events).feedbacks.isEmpty })
        let lesson: Lesson = try XCTUnwrap(course.lessons.first { !store.questions(course: course.id, lesson: $0).isEmpty })
        let question: PracticeQuestion? = store.questions(course: course.id, lesson: lesson).first
        let target = StudyFeedbackTarget(lesson: lesson, question: question)
        let size = CGSize(width: 680, height: 640)
        try Snapshot.write("insight-feedback-en", size: size) { StudyFeedbackSheet(store: store, course: course, target: target) }
        try Snapshot.write("insight-feedback-dark", size: size, dark: true) {
            StudyFeedbackSheet(store: store, course: course, target: target)
        }
        try Snapshot.write("insight-feedback-ko", size: size, language: "ko") {
            StudyFeedbackSheet(store: store, course: course, target: target)
        }
        try Snapshot.write("insight-feedback-manage-en", size: CGSize(width: 740, height: 660)) {
            FeedbackManagementSheet(store: store, selectedCourseID: course.id)
        }
    }
}
