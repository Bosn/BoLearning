import AppKit
import SwiftUI
import XCTest
@testable import BoLearn

/// The study workspace, practice in each state, the tutor and daily Japanese, rendered from the demo library.
final class StudySnapshotTests: XCTestCase {
    private let size = CGSize(width: 1280, height: 820)
    /// The content area of the smallest window (900 × 580) beside the sidebar.
    private let minimum = CGSize(width: 900 - Theme.Layout.sidebarWidth - 1, height: 580)
    private let cardPage = CGSize(width: 860, height: 1000)

    // MARK: Workspace

    @MainActor
    func testWorkspaceReading() throws {
        let fixture = try Fixture(test: self)
        let lesson = try fixture.lesson("Errors are values")
        try fixture.workspace("study-reading-en", lesson: lesson, size: size)
        try fixture.workspace("study-reading-en-dark", lesson: lesson, size: size, dark: true)
        for language in ["zh-Hans", "ja", "ko"] {
            try fixture.workspace("study-reading-" + language, lesson: lesson, size: size, language: language)
        }
        try fixture.workspace("study-reading-minimum", lesson: lesson, size: minimum)
        try fixture.workspace("study-reading-zen", lesson: lesson, size: CGSize(width: 1700, height: 1000), zen: true,
                              panels: StudyPanels(route: false, tutor: true))
    }

    @MainActor
    func testWorkspacePractice() throws {
        let fixture = try Fixture(test: self)
        let lesson = try fixture.lesson("Structs, methods and interfaces")
        XCTAssertTrue(fixture.store.questions(course: fixture.course.id, lesson: lesson).contains { $0.kind == .recall })
        try fixture.workspace("study-practice-en", lesson: lesson, size: size)
        try fixture.workspace("study-practice-en-dark", lesson: lesson, size: size, dark: true)
        for language in ["zh-Hans", "ja", "ko"] {
            try fixture.workspace("study-practice-" + language, lesson: lesson, size: size, language: language)
        }
        try fixture.workspace("study-practice-minimum", lesson: lesson, size: minimum)
    }

    @MainActor
    func testWorkspaceWithTutorAndUnwrittenLesson() throws {
        let fixture = try Fixture(test: self)
        let reading = try fixture.lesson("Errors are values")
        try fixture.store.record("tutor", course: fixture.course.id, lesson: reading, details: [
            "question": "Why return the error last instead of first?",
            "reply": "Callers read results left to right, so `v, err := f()` keeps the value first and the check right "
                + "after it.\n\n```go\ncfg, err := loadSettings(path)\nif err != nil {\n    return err\n}\n```\n\n"
                + "Putting the error last is a convention every standard package follows.",
        ])
        try fixture.workspace("study-tutor-en", lesson: reading, size: size, panels: StudyPanels(route: true, tutor: true),
                              ai: Fixture.configuredAI())
        try fixture.workspace("study-tutor-en-dark", lesson: reading, size: size, dark: true,
                              panels: StudyPanels(route: false, tutor: true), ai: Fixture.configuredAI())
        try fixture.workspace("study-tutor-minimum", lesson: reading, size: minimum,
                              panels: StudyPanels(route: true, tutor: true))
        let unwritten = try fixture.lesson("Lab: a word-frequency tool")
        try fixture.workspace("study-unwritten-nomodel", lesson: unwritten, size: size)
        try fixture.workspace("study-unwritten-ready", lesson: unwritten, size: size, ai: Fixture.configuredAI())
        try fixture.workspace("study-unwritten-ko", lesson: unwritten, size: size, language: "ko")
    }

    @MainActor
    func testTutorLongCodeAtNarrowAndWideWidths() throws {
        guard Snapshot.directory != nil else { return }
        let fixture = try Fixture(test: self)
        let lesson = try fixture.lesson("Errors are values")
        let code = (1...14).map { "let sample\($0) = veryLongSampleValueForTheComparison" }.joined(separator: "\n")
        try fixture.store.record("tutor", course: fixture.course.id, lesson: lesson, details: [
            "question": "Show the complete example.",
            "reply": "Check each value.\n\n```swift\n" + code + "\n```\n\nThe final line completes the example.",
        ])
        for language in AppLanguage.codes {
            for dark in [false, true] {
                let width = language == "en" ? 580.0 : Double(Theme.Layout.tutorMinimumWidth)
                let name = "study-tutor-code-" + language + (dark ? "-dark" : "-light")
                try Snapshot.write(name, size: CGSize(width: width, height: 670), dark: dark, language: language) {
                    TutorPanel(store: fixture.store, course: fixture.course, lesson: lesson,
                               ai: Fixture.configuredAI(), exerciseContext: "", settings: {}, close: {})
                }
            }
        }
    }

    @MainActor
    func testTutorWaitingAtMinimumWidth() throws {
        let size = CGSize(width: Theme.Layout.tutorMinimumWidth, height: 340)
        let examples = [
            ("en", "What is a line of symmetry?", "Folding along it makes the two halves match.",
             "Can I fold a square corner to corner and still make both halves match?"),
            ("zh-Hans", "什么是对称轴？", "沿着这条线折叠，两边就会完全重合。",
             "如果我沿正方形的对角线折叠，两边也会完全重合吗？"),
            ("ja", "対称の軸とは何ですか。", "その線に沿って折ると、両側がぴったり重なります。",
             "正方形を対角線に沿って折っても、両側はぴったり重なりますか。"),
            ("ko", "대칭축이란 무엇인가요?", "그 선을 따라 접으면 양쪽이 정확히 겹칩니다.",
             "정사각형을 대각선을 따라 접어도 양쪽이 정확히 겹칠까요?")
        ]
        for (language, question, reply, followUp) in examples {
            let entry = StudyEvent(kind: "tutor", courseID: UUID(), details: ["question": question, "reply": reply])
            for dark in [false, true] {
                let name = "study-tutor-waiting-" + language + (dark ? "-dark" : "-light")
                try Snapshot.write(name, size: size, dark: dark, language: language) {
                    TutorConversation(entries: [entry], pendingQuestion: followUp, configured: true)
                        .background(Theme.surface)
                }
            }
        }
    }

    @MainActor
    func testWritingInProgress() throws {
        _ = NSApplication.shared
        let ai = Fixture.configuredAI()
        let activity = GenerationActivity()
        activity.start(.lecture, ai: ai, onError: { _ in }) { _ in try await Task.sleep(for: .seconds(30)) }
        defer { activity.cancel() }
        try Snapshot.write("study-writing-progress", size: CGSize(width: 860, height: 520)) {
            CardPage {
                GenerationProgressPanel(activity: activity, onResume: {})
            }
        }
    }

    // MARK: Practice states

    @MainActor
    func testChoiceStates() throws {
        let fixture = try Fixture(test: self)
        let errors = try fixture.lesson("Errors are values")
        let questions = fixture.store.questions(course: fixture.course.id, lesson: errors)
        let single = try XCTUnwrap(questions.first { $0.kind == .single })
        let multiple = try XCTUnwrap(questions.first { $0.kind == .multiple })
        let speech = JapaneseSpeech()
        let chosen = AttemptDraft(indices: [1])
        for (name, dark, language) in Fixture.variants {
            try Snapshot.write("practice-choice-" + name, size: cardPage, dark: dark, language: language) {
                CardPage {
                    PracticeQuestionCard(state: PracticeCardState(question: single), form: .constant(chosen),
                                         guessed: .constant(false), speech: speech, actions: PracticeCardActions())
                }
            }
        }
        let wrong = AttemptDraft(indices: [0, 2], hinted: true)
        try Snapshot.write("practice-choice-graded-missed", size: cardPage) {
            CardPage {
                PracticeQuestionCard(state: PracticeCardState(question: multiple, outcome: false, canRate: true,
                                                              savedRating: .hard),
                                     form: .constant(wrong), guessed: .constant(false), speech: speech,
                                     actions: PracticeCardActions())
            }
        }
        let right = AttemptDraft(indices: [0])
        try Snapshot.write("practice-choice-graded-correct-dark", size: cardPage, dark: true) {
            CardPage {
                PracticeQuestionCard(state: PracticeCardState(question: single, outcome: true, canRate: true, isLast: true),
                                     form: .constant(right), guessed: .constant(true), speech: speech,
                                     actions: PracticeCardActions())
            }
        }
    }

    @MainActor
    func testChoicePromptWithFencedGo() async throws {
        let source = """
        names := []string{"Alice", "Morgan"}
        for _, name := range names {
            fmt.Println(name)
        }
        """
        let prompt = "What does this loop print?\n```go\n" + source + "\n```"
        let question = PracticeQuestion(id: UUID(), pointID: UUID(), kind: .single, prompt: prompt,
                                        options: ["The names", "The indexes", "The length"], correctIndices: [0],
                                        explanation: "The second value is the element.")
        XCTAssertTrue(MarkdownView(text: prompt).hasFencedCode)
        XCTAssertTrue(MarkdownView(text: "> ```go\n> var count = 2\n> ```").hasFencedCode)
        XCTAssertFalse(MarkdownView(text: "Explain `range` in your own words.").hasFencedCode)
        guard Snapshot.directory != nil else { return }
        let highlighted = await CodeHighlighting.shared.highlight(.init(language: "go", source: source))
        XCTAssertNotNil(highlighted)
        let speech = JapaneseSpeech()
        let prompts = ["en": "What does this loop print?", "zh-Hans": "这段循环会输出什么？",
                       "ja": "このループは何を出力しますか？", "ko": "이 반복문은 무엇을 출력하나요?"]
        for language in AppLanguage.codes {
            var example = question
            example.prompt = (prompts[language] ?? "What does this loop print?") + "\n```go\n" + source + "\n```"
            for dark in [false, true] {
                let name = "practice-choice-code-" + language + (dark ? "-dark" : "-light")
                try await Snapshot.writeAfterUpdates(name, size: CGSize(width: 580, height: 620), dark: dark, language: language) {
                    CardPage {
                        PracticeQuestionCard(state: PracticeCardState(question: example), form: .constant(AttemptDraft()),
                                             guessed: .constant(false), speech: speech, actions: PracticeCardActions())
                    }
                }
            }
        }
    }

    @MainActor
    func testRecallStates() throws {
        let fixture = try Fixture(test: self)
        let methods = try fixture.lesson("Structs, methods and interfaces")
        let recall = try XCTUnwrap(fixture.store.questions(course: fixture.course.id, lesson: methods).first { $0.kind == .recall })
        let speech = JapaneseSpeech()
        let typed = "A pointer receiver can change the struct. With a value receiver the method gets a copy."
        let form = AttemptDraft(response: typed)
        let assessment = RecallAssessment(grade: .partly, feedback: "You described both receivers. Explain when a method should use a pointer receiver.")
        let states: [(String, PracticeCardState)] = [
            ("ready", PracticeCardState(question: recall)),
            ("unconfigured", PracticeCardState(question: recall, recallConfigured: false)),
            ("checking", PracticeCardState(question: recall, running: true)),
            ("graded", PracticeCardState(question: recall, outcome: false, assessment: assessment, canRate: true)),
        ]
        for (name, state) in states {
            for language in AppLanguage.codes {
                for dark in [false, true] {
                    let variant = "practice-recall-" + name + "-" + language + (dark ? "-dark" : "-light")
                    try Snapshot.write(variant, size: CGSize(width: 600, height: 1000), dark: dark, language: language) {
                        CardPage {
                            PracticeQuestionCard(state: state, form: .constant(form), guessed: .constant(false),
                                                 speech: speech, actions: PracticeCardActions())
                        }
                    }
                }
            }
        }
    }

    @MainActor
    func testGoEditorAppearances() async throws {
        guard Snapshot.directory != nil else { return }
        let fixture = try Fixture(test: self)
        let lesson = try fixture.lesson("Reading standard input")
        let question = try XCTUnwrap(fixture.store.questions(course: fixture.course.id, lesson: lesson).first { $0.kind == .go })
        let source = """
        package main

        import "fmt"

        // Sample readings from the beacon.
        func main() {
            var readings int = 3
            fmt.Printf("Readings: %d\\n", readings)
        }
        """
        let highlighted = await CodeHighlighting.shared.highlight(.init(language: "go", source: source))
        XCTAssertNotNil(highlighted)
        let form = AttemptDraft(code: source, input: "3\n9\n4\n")
        for language in AppLanguage.codes {
            for dark in [false, true] {
                let name = "practice-go-editor-" + language + (dark ? "-dark" : "-light")
                try await Snapshot.writeAfterUpdates(name, size: CGSize(width: 600, height: 720), dark: dark, language: language) {
                    CardPage {
                        GoWorkspace(question: question, form: .constant(form), running: false, graded: false,
                                    output: "", run: { _ in }, stop: {})
                    }
                }
            }
        }
    }

    @MainActor
    func testGoAndSummary() throws {
        let fixture = try Fixture(test: self)
        let stdin = try fixture.lesson("Reading standard input")
        let program = try XCTUnwrap(fixture.store.questions(course: fixture.course.id, lesson: stdin).first { $0.kind == .go })
        let form = AttemptDraft(code: program.starterCode ?? "", input: "3\n9\n4\n")
        let output = "Test 1 · Correct\nTest 2 · Needs another try\nStandard input\n\nExpected output\n0\n0\n"
        try Snapshot.write("practice-go-graded", size: CGSize(width: 860, height: 1500)) {
            CardPage {
                PracticeQuestionCard(state: PracticeCardState(question: program, outcome: false, output: output),
                                     form: .constant(form), guessed: .constant(false), speech: JapaneseSpeech(),
                                     actions: PracticeCardActions())
            }
        }
        let marks: [PracticeMark] = [.passed, .passed, .missed, .passed, .notYet, .passed]
        let next = PracticeNextStep(title: "Next: Lab: a word-frequency tool", systemImage: "arrow.right") {}
        for (name, dark, language) in Fixture.variants {
            try Snapshot.write("practice-summary-" + name, size: CGSize(width: 860, height: 640), dark: dark, language: language) {
                CardPage {
                    PracticeSummaryCard(marks: marks, reviewLine: StudyReviewDay.sentence(
                        count: 2, day: Date().addingTimeInterval(86_400), now: Date(), calendar: .current),
                                        next: next, again: {}) {
                        StudyFeelingRow(store: fixture.store, course: fixture.course, lesson: stdin) {}
                    }
                }
            }
        }
    }

    // MARK: Daily Japanese

    @MainActor
    func testDailyJapanese() throws {
        _ = NSApplication.shared
        let store = try DemoLibrary.open(for: self)
        let japanese = try XCTUnwrap(store.courses.first { $0.targetLanguage == "ja" })
        let ai = Fixture.unconfiguredAI()
        for (name, dark, language) in Fixture.variants {
            try Snapshot.write("daily-" + name, size: size, dark: dark, language: language) {
                JapaneseDailyView(store: store, course: japanese, ai: ai, settings: {})
            }
        }
        try Snapshot.write("daily-minimum", size: minimum) {
            JapaneseDailyView(store: store, course: japanese, ai: ai, settings: {})
        }
        let word = try XCTUnwrap(japanese.lessons.flatMap { store.questions(course: japanese.id, lesson: $0) }
            .first { $0.kind == .word })
        let answer = AttemptDraft(indices: Set(word.correctIndices))
        try Snapshot.write("daily-result", size: cardPage) {
            CardPage {
                PracticeQuestionCard(state: PracticeCardState(question: word, outcome: true, canRate: true),
                                     form: .constant(answer), guessed: .constant(false), speech: JapaneseSpeech(),
                                     actions: PracticeCardActions())
            }
        }
        try Snapshot.write("daily-finish", size: CGSize(width: 860, height: 420)) {
            CardPage {
                DailyFinish(placement: false, done: 14, tested: 0, familiar: 0,
                            nextDue: Date().addingTimeInterval(2 * 86_400)) {}
            }
        }
    }

    // MARK: Behavior

    @MainActor
    func testOlderDraftsStillDecode() throws {
        let saved = #"{"questionID":null,"items":{"A":{"indices":[1],"code":"","input":"","hinted":true,"submitted":false}}}"#
        let draft = try JSONDecoder().decode(PracticeDraft.self, from: Data(saved.utf8))
        XCTAssertEqual(draft.items["A"]?.indices, [1])
        XCTAssertNil(draft.items["A"]?.response)
        XCTAssertNil(draft.items["A"]?.revealed)

        let selfGraded = #"{"indices":[],"code":"","input":"","hinted":false,"submitted":false,"response":"A value copy.","revealed":true,"ticked":[0],"selfGrade":"partly"}"#
        let attempt = try JSONDecoder().decode(AttemptDraft.self, from: Data(selfGraded.utf8))
        XCTAssertEqual(attempt.response, "A value copy.")
        XCTAssertEqual(attempt.revealed, true)
    }

    @MainActor
    func testReadingDropsOnlyARepeatedTitle() {
        let repeated = StudyLearnStep.readingBlocks("# Paper *shapes*\n\nFold once.", title: "Paper shapes")
        XCTAssertEqual(repeated.count, 1)
        let different = StudyLearnStep.readingBlocks("# Before you fold\n\nFold once.", title: "Paper shapes")
        XCTAssertEqual(different.count, 2)
    }

    @MainActor
    func testLayoutGivesTheLessonRoomFirst() {
        let wide = StudyLayout(width: 1280, route: true, tutor: true, zen: false)
        XCTAssertTrue(wide.showsRoute && wide.showsTutor)
        let narrow = StudyLayout(width: minimum.width, route: true, tutor: true, zen: false)
        XCTAssertTrue(narrow.showsTutor)
        XCTAssertFalse(narrow.showsRoute)
        XCTAssertTrue(narrow.routeFitsWithoutTutor(width: minimum.width))
        XCTAssertTrue(StudyLayout(width: minimum.width, route: true, tutor: false, zen: false).showsRoute)
        let expanded = StudyLayout(width: 1100, route: true, tutor: true, zen: false, preferredTutorWidth: 650)
        XCTAssertEqual(expanded.tutorWidth, 650)
        XCTAssertFalse(expanded.showsRoute)
        let constrained = StudyLayout(width: minimum.width, route: false, tutor: true, zen: false, preferredTutorWidth: 800)
        XCTAssertEqual(constrained.tutorWidth + Theme.Layout.tutorResizeWidth + StudyLayout.minimumLesson, minimum.width)
    }
}

/// A demo store, its programming course and the snapshot settings shared by the study tests.
@MainActor
private struct Fixture {
    static let variants: [(String, Bool, String)] = [
        ("en", false, "en"), ("en-dark", true, "en"), ("zh-Hans", false, "zh-Hans"), ("ja", false, "ja"), ("ko", false, "ko"),
    ]

    let store: LearningStore
    let course: Course

    init(test: XCTestCase) throws {
        _ = NSApplication.shared
        store = try DemoLibrary.open(for: test)
        let store = self.store
        course = try XCTUnwrap(store.courses.first { course in
            course.lessons.contains { store.questions(course: course.id, lesson: $0).contains { $0.kind == .go } }
        })
    }

    func lesson(_ title: String) throws -> Lesson {
        try XCTUnwrap(course.lessons.first { $0.title == title }, title)
    }

    func workspace(_ name: String, lesson: Lesson, size: CGSize, dark: Bool = false, language: String = "en",
                   zen: Bool = false, panels: StudyPanels? = nil, ai: AIService? = nil) throws {
        let nav = Navigation()
        nav.study(course, lesson)
        let service: AIService = ai ?? Self.unconfiguredAI()
        let clock = StudyClock()
        try Snapshot.write(name, size: size, dark: dark, language: language) {
            CourseWorkspace(store: store, course: course, nav: nav, ai: service, clock: clock, initialPanels: panels)
                .environment(\.zenMode, zen)
        }
        clock.end()
    }

    static func unconfiguredAI() -> AIService {
        AIService(defaults: isolatedDefaults())
    }

    /// A service that reads as set up with a fictional model. It is never asked for anything.
    static func configuredAI() -> AIService {
        let defaults = isolatedDefaults()
        let preferences = #"{"selection":"deepseek","cliPath":"","codexModels":[],"#
            + #""deepSeekModels":[{"id":"fictional-model","efforts":[],"speedTiers":[]}],"#
            + #""codexModelID":"","deepSeekModelID":"fictional-model","codexEffort":"","deepSeekEffort":""}"#
        defaults.set(Data(preferences.utf8), forKey: "BoLearn.AI.preferences")
        let service = AIService(defaults: defaults)
        service.allowsRequests = true
        return service
    }

    private static func isolatedDefaults() -> UserDefaults {
        let name = "BoLearn.StudySnapshots." + UUID().uuidString
        return UserDefaults(suiteName: name) ?? .standard
    }
}

/// A single card at practice width on the canvas.
private struct CardPage<Content: View>: View {
    @ViewBuilder let content: () -> Content

    var body: some View {
        ScrollView {
            content()
                .frame(maxWidth: 760, alignment: .leading)
                .padding(Theme.Space.xxl)
                .frame(maxWidth: .infinity)
        }
        .background(Theme.canvas)
    }
}
