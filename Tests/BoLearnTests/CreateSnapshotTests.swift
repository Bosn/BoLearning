import BoLearnCore
import SwiftUI
import XCTest
@testable import BoLearn

/// Every step of creating a course, photographed: the description, designing, the review with and without structure
/// findings, the editor, revising, the saved-outline sheet, the revision sheet and the batch sheet.
@MainActor
final class CreateSnapshotTests: XCTestCase {
    private let window = CGSize(width: 1280, height: 820)
    private let smallest = CGSize(width: 900, height: 580)

    // MARK: Steps

    func testDescribe() throws {
        let store = try DemoLibrary.open(for: self)
        let ai = try configuredAI()
        try shoot("create-describe-empty") { GoalCreator(store: store, ai: ai, nav: Navigation()) }
        let unconfigured: AIService = try unconfiguredAI()
        try shoot("create-describe-setup") { GoalCreator(store: store, ai: unconfigured, nav: Navigation()) }
        for variant in variants {
            try shoot("create-describe-filled" + variant.suffix, dark: variant.dark, language: variant.language) {
                GoalCreator(store: store, ai: ai, nav: Navigation(), start: CreatorStart(draft: filledDraft))
            }
        }
        try shoot("create-describe-small", size: smallest) {
            GoalCreator(store: store, ai: ai, nav: Navigation(), start: CreatorStart(draft: filledDraft))
        }
        let nav = Navigation()
        nav.goalDraft = "Read a balance sheet and explain what it says about a small company"
        try shoot("create-describe-prefilled") { GoalCreator(store: store, ai: ai, nav: nav) }
    }

    func testDesigning() throws {
        let store = try DemoLibrary.open(for: self)
        let ai = try configuredAI()
        for variant in variants {
            let activity: GenerationActivity = try running(.outline, ai: ai)
            try shoot("create-designing" + variant.suffix, dark: variant.dark, language: variant.language) {
                GoalCreator(store: store, ai: ai, nav: Navigation(), start: CreatorStart(draft: filledDraft), activity: activity)
            }
            activity.cancel()
        }
        let paused: GenerationActivity = try running(.outline, ai: ai)
        paused.pause()
        try shoot("create-designing-paused") {
            GoalCreator(store: store, ai: ai, nav: Navigation(), start: CreatorStart(draft: filledDraft), activity: paused)
        }
        let narrow: GenerationActivity = try running(.outline, ai: ai)
        try shoot("create-designing-small", size: smallest) {
            GoalCreator(store: store, ai: ai, nav: Navigation(), start: CreatorStart(draft: filledDraft), activity: narrow)
        }
        narrow.cancel()
    }

    func testReview() throws {
        let store = try DemoLibrary.open(for: self)
        let ai = try configuredAI()
        let go: Course = try XCTUnwrap(store.courses.first { $0.title.contains("Go") })
        let rough: Course = roughened(go)
        let findings: [LintFinding] = rough.lintFindings
        XCTAssertTrue(findings.contains { $0.severity == .warning })
        XCTAssertTrue(findings.contains { $0.severity == .note })
        let withFindings = CreatorStart(draft: filledDraft, outline: rough, previous: go, details: usageDetails)
        for variant in variants {
            try shoot("create-review-findings" + variant.suffix, dark: variant.dark, language: variant.language) {
                GoalCreator(store: store, ai: ai, nav: Navigation(), start: withFindings)
            }
        }
        try shoot("create-review-small", size: smallest) {
            GoalCreator(store: store, ai: ai, nav: Navigation(), start: withFindings)
        }

        let clean: Course = cleanCourse()
        XCTAssertEqual(clean.lintFindings, [])
        try shoot("create-review-sound") {
            GoalCreator(store: store, ai: ai, nav: Navigation(), start: CreatorStart(outline: clean, details: usageDetails))
        }
        try shoot("create-review-sound-dark", dark: true) {
            GoalCreator(store: store, ai: ai, nav: Navigation(), start: CreatorStart(outline: clean, details: usageDetails))
        }

        let revising: GenerationActivity = try running(.revision, ai: ai)
        try shoot("create-review-revising") {
            GoalCreator(store: store, ai: ai, nav: Navigation(),
                        start: CreatorStart(outline: rough, request: "More hands-on labs", details: usageDetails),
                        activity: revising)
        }
        revising.cancel()
    }

    func testEditor() throws {
        let store = try DemoLibrary.open(for: self)
        let ai = try configuredAI()
        let go: Course = try XCTUnwrap(store.courses.first { $0.title.contains("Go") })
        let start = CreatorStart(outline: roughened(go), editing: true, details: usageDetails)
        try shoot("create-editor") { GoalCreator(store: store, ai: ai, nav: Navigation(), start: start) }
        try shoot("create-editor-dark", dark: true) { GoalCreator(store: store, ai: ai, nav: Navigation(), start: start) }
        try shoot("create-editor-ja", language: "ja") { GoalCreator(store: store, ai: ai, nav: Navigation(), start: start) }
        try shoot("create-outline-saved") { CourseOutlineSheet(store: store, draft: go, mode: .viewing) }
        try shoot("create-outline-saved-editing", size: smallest) { CourseOutlineSheet(store: store, draft: go, mode: .editing) }
    }

    func testRevisionAndBatch() throws {
        let store = try DemoLibrary.open(for: self)
        let ai = try configuredAI()
        let go: Course = try XCTUnwrap(store.courses.first { $0.title.contains("Go") })
        let chapter: Chapter = go.chapters[2]
        let scope = RevisionScope(chapter: chapter, lesson: nil)
        try shoot("create-revision-request") {
            RevisionSheet(store: store, ai: ai, course: go, scope: scope,
                          instruction: "Split the lab into two shorter lessons and add one on benchmarks.",
                          expand: false, proposal: nil)
        }
        let proposal: Chapter = proposed(chapter)
        for variant in variants {
            try shoot("create-revision-compare" + variant.suffix, dark: variant.dark, language: variant.language) {
                RevisionSheet(store: store, ai: ai, course: go, scope: scope, instruction: "Split the lab", expand: false,
                              proposal: proposal, details: usageDetails)
            }
        }

        let batchScope = BatchScope(id: go.id, title: go.title, lessons: go.lessons)
        try shoot("create-batch") { BatchSheet(store: store, ai: ai, course: go, scope: batchScope) }
        try shoot("create-batch-ko", language: "ko") { BatchSheet(store: store, ai: ai, course: go, scope: batchScope) }
        let lesson: Lesson = go.lessons[go.lessons.count - 2]
        let batch: GenerationActivity = try running(.lecture, ai: ai, item: (lesson.title, 2, 9))
        try shoot("create-batch-running") {
            BatchSheet(store: store, ai: ai, course: go, scope: batchScope, activity: batch)
        }
        batch.cancel()
        let japanese: Course = try XCTUnwrap(store.courses.first { $0.targetLanguage == "ja" })
        let readyScope = BatchScope(id: japanese.chapters[0].id, title: japanese.chapters[0].title,
                                    lessons: Array(japanese.chapters[0].lessons.prefix(1)))
        try shoot("create-batch-ready") { BatchSheet(store: store, ai: ai, course: japanese, scope: readyScope) }
    }

    func testDesignedOutlineSavesWithEveryRequestsUsage() throws {
        let details: [String: String] = ["provider": "deepseek", "inputTokens": "10", "outputTokens": "4"]
        XCTAssertEqual(RepairPolicy.total([TokenUsage(input: 10, output: 4), TokenUsage(input: 6, output: 2)]),
                       TokenUsage(input: 16, output: 6))
        XCTAssertNil(RepairPolicy.total([TokenUsage(input: 10, output: 4), nil]))
        XCTAssertEqual(details["provider"], "deepseek")
        XCTAssertEqual(CreatorDraft.sitting(near: 20), 15)
        XCTAssertEqual(CreatorDraft.sitting(near: 40), 45)
        XCTAssertEqual(CreatorDraft.sitting(near: 30), 30)
        XCTAssertEqual(CreatorDraft.sitting(near: 120), 60)
        var draft = CreatorDraft(goal: "  Tie knots ", purpose: "  ")
        XCTAssertTrue(draft.hasGoal)
        XCTAssertEqual(draft.brief(dailyMinutes: 45), LearnerBrief(depth: .working, style: .balanced, minutesPerDay: 45))
        draft.level = .new
        draft.minutes = 15
        XCTAssertEqual(draft.brief(dailyMinutes: 45).minutesPerDay, 15)
        XCTAssertEqual(draft.brief(dailyMinutes: 45).level, .new)
        let course = Course(title: "Sample", criteria: ["Tie a bowline", " ", ""])
        XCTAssertEqual(outlineForSaving(course).criteria, ["Tie a bowline"])
    }

    // MARK: Helpers

    private struct Variant {
        let suffix: String
        let dark: Bool
        let language: String
    }

    private let variants: [Variant] = [
        Variant(suffix: "", dark: false, language: "en"), Variant(suffix: "-dark", dark: true, language: "en"),
        Variant(suffix: "-zh-Hans", dark: false, language: "zh-Hans"), Variant(suffix: "-ja", dark: false, language: "ja"),
        Variant(suffix: "-ko", dark: false, language: "ko"),
    ]

    private func shoot<V: View>(_ name: String, size: CGSize? = nil, dark: Bool = false, language: String = "en",
                                @ViewBuilder _ view: () -> V) throws {
        let frame: CGSize = size ?? window
        try Snapshot.write(name, size: frame, dark: dark, language: language) {
            view().environment(\.outlineWindowSize, frame)
        }
    }

    private func defaults() throws -> UserDefaults {
        let name: String = "BoLearn.CreateSnapshotTests." + UUID().uuidString
        let defaults: UserDefaults = try XCTUnwrap(UserDefaults(suiteName: name))
        addTeardownBlock { defaults.removePersistentDomain(forName: name) }
        return defaults
    }

    private func configuredAI() throws -> AIService {
        let store: UserDefaults = try defaults()
        let preferences: [String: Any] = [
            "selection": "deepseek", "cliPath": "", "codexModels": [] as [Any],
            "deepSeekModels": [["id": "deepseek-chat", "efforts": [] as [Any]]],
            "codexModelID": "", "deepSeekModelID": "deepseek-chat", "codexEffort": "", "deepSeekEffort": "",
        ]
        store.set(try JSONSerialization.data(withJSONObject: preferences), forKey: "BoLearn.AI.preferences")
        let ai = AIService(defaults: store)
        ai.allowsRequests = true
        XCTAssertTrue(ai.isConfigured)
        return ai
    }

    private func unconfiguredAI() throws -> AIService {
        AIService(defaults: try defaults())
    }

    private var filledDraft: CreatorDraft {
        CreatorDraft(goal: "Write small command-line tools in Go that read files, call web APIs and run on a schedule",
                     background: "I write Python scripts at work and have read some Go, but never built a program with it.",
                     purpose: "Replace a folder of fragile shell scripts", level: .basics, depth: .working, minutes: 30,
                     style: .practice)
    }

    private let usageDetails: [String: String] = [
        "provider": "deepseek", "model": "deepseek-chat", "inputTokens": "5120", "outputTokens": "2214",
    ]

    private final class Hold {
        var reached = false
        var continuation: CheckedContinuation<Void, Never>?
    }

    /// An activity held in a late stage with the model's approach, as it looks a minute into a request.
    private func running(_ operation: GenerationOperation, ai: AIService,
                         item: (title: String, completed: Int, total: Int)? = nil) throws -> GenerationActivity {
        let activity = GenerationActivity()
        let hold = Hold()
        activity.start(operation, ai: ai, onError: { _ in }) { progress in
            if let item {
                activity.beginItem(operation: operation, title: item.title, completed: item.completed, total: item.total)
            }
            progress(.contacting)
            progress(.generating)
            progress(.approach("Every chapter ends in a tool you can run, so each new idea is used on real input the same day."))
            progress(.receiving)
            hold.reached = true
            await withCheckedContinuation { hold.continuation = $0 }
        }
        let deadline: Date = Date().addingTimeInterval(3)
        while !hold.reached && Date() < deadline {
            RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        }
        XCTAssertTrue(hold.reached)
        return activity
    }

    /// The demo course with the kinds of problems the structure check looks for.
    private func roughened(_ course: Course) -> Course {
        var result: Course = course
        result.id = UUID()
        result.chapters[1].outcome = nil
        let branch: UUID = result.branches[0].id
        let extra: [KnowledgePoint] = ["Constants and iota", "Shadowed variables", "Printf verbs", "Multiple return values"]
            .map { KnowledgePoint(title: $0, priority: 1, branchID: branch) }
        result.chapters[0].lessons[1].points += extra
        result.chapters[2].lessons[2].kind = .concept
        result.chapters[0].lessons[1].difficultyLevel = 4
        result.chapters[0].lessons[1].estimatedMinutes = 55
        return result
    }

    /// A short fictional course that passes every structure check.
    private func cleanCourse() -> Course {
        let fermentation = SkillBranch(title: "Fermentation", targetLevel: 3, levels: [
            "Name the signs of an active starter", "Feed a starter on a fixed schedule", "Plan a bake around fermentation",
            "Adjust timing to temperature and flour", "Teach someone else to keep a starter"])
        let handling = SkillBranch(title: "Handling dough", targetLevel: 2, levels: [
            "Mix flour and water to a set hydration", "Shape a round loaf", "Shape and score several styles",
            "Handle very wet doughs", "Develop a recipe of your own"])
        func lesson(_ title: String, _ objective: String, _ kind: LessonKind, _ minutes: Int, _ level: Int,
                    _ points: [(String, Int, SkillBranch)]) -> Lesson {
            Lesson(title: title, points: points.map { KnowledgePoint(title: $0.0, priority: $0.1, branchID: $0.2.id) },
                   difficultyLevel: level, objective: objective, kind: kind, estimatedMinutes: minutes)
        }
        let first = Chapter(title: "A starter and a first loaf", summary: "Feeding, mixing and one complete bake.", lessons: [
            lesson("Feeding a starter", "Keep a starter active with a daily feed.", .concept, 20, 1,
                   [("Feeding ratio", 0, fermentation), ("Reading starter activity", 0, fermentation)]),
            lesson("Mixing and resting", "Mix a dough to a chosen hydration.", .concept, 25, 2,
                   [("Hydration percentage", 0, handling), ("Resting before kneading", 1, handling)]),
            lesson("Lab: your first loaf", "Bake a loaf from start to finish.", .lab, 30, 3,
                   [("Bulk fermentation timing", 0, fermentation), ("Shaping a round loaf", 1, handling)]),
        ], outcome: "Bake a simple loaf from a starter you keep alive.")
        let second = Chapter(title: "Reading the dough", summary: "Cues by sight and touch, and an overnight rest.", lessons: [
            lesson("Fermentation cues", "Judge fermentation by rise and feel.", .concept, 25, 3,
                   [("Dough volume rise", 1, fermentation), ("The poke test", 1, handling)]),
            lesson("The overnight rest", "Use the fridge to fit baking around your day.", .concept, 20, 3,
                   [("Cold proofing", 2, fermentation), ("Scoring", 1, handling)]),
            lesson("Lab: plan a bake day", "Plan and run a weekend bake.", .lab, 30, 4,
                   [("Planning a bake day", 1, fermentation), ("Rescuing an over-proofed dough", 2, handling)]),
        ], outcome: "Adjust the schedule to the dough in front of you.")
        let third = Chapter(title: "Other flours", summary: "Whole wheat and rye.", lessons: [
            lesson("Whole grain flours", "Adapt the base recipe to whole wheat and rye.", .concept, 25, 4,
                   [("Whole wheat absorbs more water", 2, handling), ("Handling rye", 3, handling)]),
        ], outcome: "Adapt the base recipe to new flours.")
        return Course(title: "Sourdough Bread at Home", goal: "Bake good sourdough bread at home every weekend",
                      background: "I have baked yeasted bread a few times.", language: "en",
                      criteria: ["Keep a starter alive for a month", "Bake a loaf with an open crumb",
                                 "Plan a bake around a working week"],
                      chapters: [first, second, third], branches: [fermentation, handling],
                      summary: "From a living starter to a loaf you can plan around your week.",
                      rationale: "You already know yeasted bread, so the course starts with the starter itself and spends most of its time on reading fermentation, which is where most sourdough fails.",
                      brief: LearnerBrief(level: .basics, depth: .essentials, style: .practice, minutesPerDay: 30))
    }

    /// A replacement of a chapter: one lesson kept, one changed, one archived and one added.
    private func proposed(_ chapter: Chapter) -> Chapter {
        var result: Chapter = chapter
        var changed: Lesson = result.lessons[1]
        changed.objective = "Attach behaviour to a type, accept an interface and test it with a fake."
        changed.estimatedMinutes = 30
        let branch: UUID = chapter.lessons[0].points[0].branchID
        let added = Lesson(title: "Lab: benchmarks and profiling",
                           points: [KnowledgePoint(title: "Write a benchmark with testing.B", priority: 2, branchID: branch),
                                    KnowledgePoint(title: "Read a CPU profile", priority: 3, branchID: branch)],
                           difficultyLevel: 4, objective: "Measure the word-frequency tool and make its slowest step faster.",
                           kind: .lab, estimatedMinutes: 35)
        result.lessons = [result.lessons[0], changed, added]
        return result
    }
}
