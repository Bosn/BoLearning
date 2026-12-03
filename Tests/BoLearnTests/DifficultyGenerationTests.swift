import XCTest
@testable import BoLearn

final class DifficultyGenerationTests: XCTestCase {
    @MainActor
    func testApprovedFeedbackChangesNewPracticeAndKeepsBaseEvidence() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = LearningStore()
        try store.open(repository: directory)
        let branch = SkillBranch(title: "Patterns", targetLevel: 3, levels: ["Identify", "Use", "Apply", "Compare", "Design"])
        let other = SkillBranch(title: "Colour", targetLevel: 2, levels: branch.levels)
        let point = KnowledgePoint(title: "Reflection", priority: 1, branchID: branch.id)
        let lesson = Lesson(title: "Mirror patterns", points: [point])
        let course = Course(title: "Mosaic geometry", chapters: [Chapter(title: "Patterns", lessons: [lesson])], branches: [branch, other])
        try store.save(course)
        let originals = (1...3).map {
            PracticeQuestion(id: UUID(), pointID: point.id, kind: .single, prompt: "Identify pattern \($0)",
                             options: ["Mirrored", "Asymmetric"], correctIndices: [0], explanation: "Compare the two halves.")
        }
        try store.saveQuestions(originals, course: course.id, lesson: lesson)
        for q in originals {
            try store.record("answer", course: course.id, lesson: lesson, details: ["questionID": q.id.uuidString, "correct": "true"])
            try store.recordFeedback(course: course, lesson: lesson, question: q, difficulty: .easy)
        }
        XCTAssertTrue(PracticeDifficultyProfile(store: store, course: course, points: [point]).isStandard)
        let decision = try XCTUnwrap(CourseProgress(course: course, store: store).adaptation.pendingProposal)
        try store.decide(decision, course: course, approve: true)
        let profile = PracticeDifficultyProfile(store: store, course: course, points: [point])
        XCTAssertEqual(profile.adjustments.map(\.steps), [1])
        XCTAssertTrue(PracticeDifficultyProfile(store: store, course: course,
                      points: [KnowledgePoint(title: "Colour balance", priority: 1, branchID: other.id)]).isStandard)
        var calls = 0
        let ai = AIService { system, prompt in
            calls += 1
            XCTAssertTrue(system.contains("relative difficulty adjustment 1"))
            XCTAssertTrue(system.contains("skillID " + branch.id.uuidString))
            // The skill the instruction names must be visible on the lesson's points.
            XCTAssertTrue(prompt.contains(#""skillID":""# + branch.id.uuidString + "\""))
            XCTAssertFalse(system.contains(other.id.uuidString))
            XCTAssertTrue(prompt.contains("Identify pattern 1"))
            var advanced = originals[0] // Reusing a provider-generated ID must not overwrite an old answer.
            advanced.prompt = "Choose a construction that preserves the axis after rotation."
            advanced.difficultyLevel = 3
            return ProviderResponse(data: try JSONEncoder().encode(["questions": [advanced]]),
                                    usage: TokenUsage(input: 510, output: 84))
        }
        try await generateAdjustedPractice(store: store, ai: ai, course: course, lesson: lesson, profile: profile, progress: { _ in })
        try await generateAdjustedPractice(store: store, ai: ai, course: course, lesson: lesson, profile: profile, progress: { _ in })
        XCTAssertEqual(calls, 1)
        try store.open(repository: directory)
        let set = try XCTUnwrap(store.adjustedPractice(course: course.id, lesson: lesson, profile: profile))
        XCTAssertEqual(set.generationDetails["inputTokens"], "510")
        XCTAssertEqual(set.generationDetails["outputTokens"], "84")
        XCTAssertEqual(set.questions.first?.difficultyLevel, 3)
        XCTAssertEqual(store.questions(course: course.id, lesson: lesson), originals)
        XCTAssertEqual(Set(store.allPracticeQuestions(course: course.id, lesson: lesson).map(\.id)).count, 4)
        XCTAssertTrue(CourseProgress(course: course, store: store).completed(lesson))
        XCTAssertEqual(CourseProgress(course: course, store: store).level(branch), 0)
    }
}
