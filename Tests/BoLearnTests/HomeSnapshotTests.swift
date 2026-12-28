import BoLearnCore
import SwiftUI
import XCTest
@testable import BoLearn

/// Today, Courses and the course home on the fictional demo library, in each state that changes the page.
@MainActor
final class HomeSnapshotTests: XCTestCase {
    private let regular = CGSize(width: 1280, height: 820)
    /// The content area of the smallest window (900 × 580) beside the sidebar.
    private let narrow = CGSize(width: 667, height: 580)

    /// Early evening today, so the greeting and the day's history are the same in every run.
    private var moment: Date {
        Calendar.current.date(bySettingHour: 18, minute: 30, second: 0, of: Date()) ?? Date()
    }

    private func demo() throws -> LearningStore {
        try DemoLibrary.open(now: moment, for: self)
    }

    private func emptyLibrary() throws -> LearningStore {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("bolearn-empty-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
        let store = LearningStore()
        try store.open(repository: folder)
        return store
    }

    /// An AIService with a model chosen, or with none, kept apart from the user's own preferences.
    private func ai(configured: Bool) throws -> AIService {
        let name = "BoLearn.HomeSnapshotTests." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        addTeardownBlock { defaults.removePersistentDomain(forName: name) }
        if configured {
            let preferences: [String: Any] = [
                "selection": "deepseek", "cliPath": "", "codexModels": [], "codexModelID": "", "codexEffort": "",
                "deepSeekModels": [["id": "sample-model", "efforts": [], "speedTiers": []]],
                "deepSeekModelID": "sample-model", "deepSeekEffort": "",
            ]
            defaults.set(try JSONSerialization.data(withJSONObject: preferences), forKey: "BoLearn.AI.preferences")
        }
        let service = AIService(defaults: defaults)
        service.allowsRequests = configured
        XCTAssertEqual(service.isConfigured, configured)
        return service
    }

    private func course(_ store: LearningStore, _ match: (Course) -> Bool) throws -> Course {
        try XCTUnwrap(store.courses.first(where: match))
    }

    private func programming(_ store: LearningStore) throws -> Course {
        try course(store) { candidate in
            candidate.targetLanguage == nil && store.events.contains { $0.courseID == candidate.id }
        }
    }

    // MARK: Today

    func testToday() throws {
        let store = try demo()
        let service = try ai(configured: true)
        let variants: [(name: String, dark: Bool, language: String)] = [
            ("en", false, "en"), ("en-dark", true, "en"), ("zh-Hans", false, "zh-Hans"), ("ja", false, "ja"),
            ("ko", false, "ko"),
        ]
        for variant in variants {
            try Snapshot.write("home-today-" + variant.name, size: regular, dark: variant.dark, language: variant.language) {
                TodayView(store: store, ai: service, nav: Navigation(), now: moment)
            }
        }
        try Snapshot.write("home-today-full", size: CGSize(width: 1280, height: 1500)) {
            TodayView(store: store, ai: service, nav: Navigation(), now: moment)
        }
        try Snapshot.write("home-today-narrow", size: narrow) {
            TodayView(store: store, ai: service, nav: Navigation(), now: moment)
        }
        try Snapshot.write("home-today-narrow-full", size: CGSize(width: 667, height: 1900), language: "ko") {
            TodayView(store: store, ai: service, nav: Navigation(), now: moment)
        }
        try Snapshot.write("home-today-zen", size: CGSize(width: 1700, height: 1000)) {
            TodayView(store: store, ai: service, nav: Navigation(), now: moment).environment(\.zenMode, true)
        }
    }

    func testTodayStates() throws {
        let store = try demo()
        let configured = try ai(configured: true)
        let unconfigured = try ai(configured: false)
        try Snapshot.write("home-today-nomodel", size: regular) {
            TodayView(store: store, ai: unconfigured, nav: Navigation(), now: moment)
        }

        let weekday: Int = Calendar.current.component(.weekday, from: moment)
        try store.setPlanSettings(PlanSettings(dailyMinutes: 30, studyWeekdays: Set(1...7).subtracting([weekday])))
        let rest = StudyOverview(store: store, now: moment)
        XCTAssertTrue(rest.plan.isRestDay)
        XCTAssertTrue(rest.plan.blocks.allSatisfy(\.optional))
        try Snapshot.write("home-today-rest", size: regular) {
            TodayView(store: store, ai: configured, nav: Navigation(), now: moment)
        }

        try store.setPlanSettings(PlanSettings(dailyMinutes: 5))
        XCTAssertTrue(StudyOverview(store: store, now: moment).plan.goalMet)
        try Snapshot.write("home-today-goalmet", size: regular) {
            TodayView(store: store, ai: configured, nav: Navigation(), now: moment)
        }

        try store.setPlanSettings(PlanSettings(dailyMinutes: 30))
        for course in store.courses {
            try store.setCoursePlan(CoursePlan(status: .paused), for: course.id)
        }
        XCTAssertTrue(StudyOverview(store: store, now: moment).plan.blocks.isEmpty)
        try Snapshot.write("home-today-caughtup", size: regular) {
            TodayView(store: store, ai: configured, nav: Navigation(), now: moment)
        }
    }

    func testTodayFirstRun() throws {
        let store = try emptyLibrary()
        let configured = try ai(configured: true)
        let unconfigured = try ai(configured: false)
        try Snapshot.write("home-today-firstrun", size: regular) {
            TodayView(store: store, ai: configured, nav: Navigation(), now: moment)
        }
        try Snapshot.write("home-today-firstrun-nomodel", size: regular) {
            TodayView(store: store, ai: unconfigured, nav: Navigation(), now: moment)
        }
        try Snapshot.write("home-today-firstrun-ja", size: regular, language: "ja") {
            TodayView(store: store, ai: unconfigured, nav: Navigation(), now: moment)
        }
        try Snapshot.write("home-today-firstrun-narrow", size: narrow) {
            TodayView(store: store, ai: unconfigured, nav: Navigation(), now: moment)
        }
    }

    /// The plan Today shows is the planner's, and every block becomes a step with a reason in every language.
    func testTodayStepsFollowThePlan() throws {
        let store = try demo()
        let overview = StudyOverview(store: store, now: moment)
        let steps: [TodayStep] = TodayStep.steps(overview)
        XCTAssertEqual(steps.map(\.id), overview.plan.blocks.map(\.id))
        XCTAssertFalse(steps.isEmpty)
        let defaults = UserDefaults.standard
        let previous: String? = defaults.string(forKey: "uiLanguage")
        defer {
            if let previous { defaults.set(previous, forKey: "uiLanguage") } else { defaults.removeObject(forKey: "uiLanguage") }
        }
        for language in ["en", "zh-Hans", "ja", "ko"] {
            defaults.set(language, forKey: "uiLanguage")
            for step in TodayStep.steps(overview) {
                XCTAssertFalse(step.reason.isEmpty)
                XCTAssertFalse(step.reason.hasPrefix("today."), step.reason)
                XCTAssertFalse(step.title.hasPrefix("today."), step.title)
            }
        }
        let week: [TodayWeekDay] = TodayWeekDay.week(overview)
        XCTAssertEqual(week.count, 7)
        XCTAssertEqual(week.filter(\.isToday).count, 1)
    }

    // MARK: Courses

    func testCourses() throws {
        let store = try demo()
        let variants: [(name: String, dark: Bool, language: String)] = [
            ("en", false, "en"), ("en-dark", true, "en"), ("zh-Hans", false, "zh-Hans"), ("ja", false, "ja"),
            ("ko", false, "ko"),
        ]
        for variant in variants {
            try Snapshot.write("home-courses-" + variant.name, size: regular, dark: variant.dark, language: variant.language) {
                CoursesView(store: store, nav: Navigation(), now: moment)
            }
        }
        try Snapshot.write("home-courses-narrow", size: narrow) {
            CoursesView(store: store, nav: Navigation(), now: moment)
        }
        let empty = try emptyLibrary()
        try Snapshot.write("home-courses-empty", size: regular) {
            CoursesView(store: empty, nav: Navigation(), now: moment)
        }
    }

    func testCoursesOrderAndLongTitles() throws {
        let store = try demo()
        let overview = StudyOverview(store: store, now: moment)
        let entries: [CourseEntry] = CourseEntry.entries(store: store, overview: overview)
        XCTAssertEqual(entries.map(\.group), entries.map(\.group).sorted())
        XCTAssertEqual(entries.last?.group, .paused)
        var paused: Course = try course(store) { candidate in
            candidate.targetLanguage == nil && !store.events.contains { $0.courseID == candidate.id }
        }
        paused.title = "Relational Database Design from First Principles, for Small Teams Who Ship Every Week"
        try store.save(paused)
        try Snapshot.write("home-courses-long", size: regular) {
            CoursesView(store: store, nav: Navigation(), now: moment)
        }
        try Snapshot.write("home-courses-long-ko", size: regular, language: "ko") {
            CoursesView(store: store, nav: Navigation(), now: moment)
        }
        let updated: Course = try course(store) { $0.id == paused.id }
        try Snapshot.write("home-course-long", size: regular) {
            CourseHomeView(store: store, ai: AIService(), nav: Navigation(), clock: StudyClock(), course: updated, now: moment)
        }
    }

    // MARK: Course home

    func testCourseHome() throws {
        let store = try demo()
        let service = try ai(configured: true)
        let go: Course = try programming(store)
        let japanese: Course = try course(store) { $0.targetLanguage == "ja" }
        let variants: [(name: String, dark: Bool, language: String)] = [
            ("en", false, "en"), ("en-dark", true, "en"), ("zh-Hans", false, "zh-Hans"), ("ja", false, "ja"),
            ("ko", false, "ko"),
        ]
        for variant in variants {
            try Snapshot.write("home-course-" + variant.name, size: regular, dark: variant.dark, language: variant.language) {
                CourseHomeView(store: store, ai: service, nav: Navigation(), clock: StudyClock(), course: go, now: moment)
            }
        }
        try Snapshot.write("home-course-full", size: CGSize(width: 1280, height: 2300)) {
            CourseHomeView(store: store, ai: service, nav: Navigation(), clock: StudyClock(), course: go, now: moment)
        }
        try Snapshot.write("home-course-full-dark", size: CGSize(width: 1280, height: 2300), dark: true) {
            CourseHomeView(store: store, ai: service, nav: Navigation(), clock: StudyClock(), course: go, now: moment)
        }
        try Snapshot.write("home-course-japanese-full", size: CGSize(width: 1280, height: 2000), language: "zh-Hans") {
            CourseHomeView(store: store, ai: service, nav: Navigation(), clock: StudyClock(), course: japanese, now: moment)
        }
        try Snapshot.write("home-course-narrow", size: narrow) {
            CourseHomeView(store: store, ai: service, nav: Navigation(), clock: StudyClock(), course: go, now: moment)
        }
        try Snapshot.write("home-course-narrow-full", size: CGSize(width: 667, height: 3200), language: "ja") {
            CourseHomeView(store: store, ai: service, nav: Navigation(), clock: StudyClock(), course: go, now: moment)
        }
        let model = CourseHomeModel(course: go, store: store, overview: StudyOverview(store: store, now: moment))
        XCTAssertEqual(model.lessonsDone, 6)
        XCTAssertEqual(model.chapters.flatMap(\.lessons).filter(\.isNext).count, 1)
        if case .resume = model.action {} else { XCTFail("The demo's programming course has a session to resume") }
    }
}
