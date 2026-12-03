import XCTest
@testable import BoLearn

@MainActor
final class AdaptationTests: XCTestCase {
    @MainActor private struct Library {
        let directory: URL
        let store: LearningStore
        let course: Course
        let questions: [PracticeQuestion]
        var lessons: [Lesson] { course.lessons }
        var progress: CourseProgress { CourseProgress(course: course, store: store) }
        func rate(_ index: Int, _ rating: FeedbackDifficulty, arrangement: FeedbackArrangement? = nil) throws {
            try store.recordFeedback(course: course, lesson: lessons[0], question: questions[index],
                                     difficulty: rating, arrangement: arrangement)
        }
    }

    private func library(legacy: Bool = false, questionCount: Int = 5) throws -> Library {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let store = LearningStore()
        try store.open(repository: directory)
        let levels = ["Name", "Identify", "Apply", "Compare", "Create"]
        let main = SkillBranch(title: "Rhythm", targetLevel: 3, levels: levels)
        let other = SkillBranch(title: "Harmony", targetLevel: 3, levels: levels)
        func lesson(_ title: String, branch: SkillBranch, priority: Int, difficulty: Int?) -> Lesson {
            Lesson(title: title, points: [KnowledgePoint(title: title, priority: priority, branchID: branch.id)],
                   difficultyLevel: difficulty)
        }
        let lessons = [lesson("Patterns", branch: main, priority: 1, difficulty: 2),
                       lesson("Pulse", branch: main, priority: 3, difficulty: 1),
                       lesson("Cross-rhythm", branch: main, priority: 0, difficulty: 4),
                       lesson("Triads", branch: other, priority: 0, difficulty: 1),
                       lesson("Unrated example", branch: main, priority: 0, difficulty: nil)]
        let course = Course(title: "Sample music", chapters: [Chapter(title: "Sketches", lessons: lessons)], branches: [main, other])
        try store.save(course)
        let questions = (1...questionCount).map { number in
            PracticeQuestion(id: UUID(), pointID: lessons[0].points[0].id, kind: legacy && number == 5 ? .boolean : .single, prompt: "Example \(number)",
                             options: ["Pulse", "Rest"], correctIndices: [0], explanation: "The pulse repeats.",
                             difficultyLevel: legacy ? nil : 1)
        }
        try store.saveQuestions(questions, course: course.id, lesson: lessons[0])
        return Library(directory: directory, store: store, course: course, questions: questions)
    }

    func testLegacySimilarityAndRouteOnlyConsent() throws {
        let sample = try library(legacy: true)
        defer { try? FileManager.default.removeItem(at: sample.directory) }
        for index in 0..<3 { try sample.rate(index, .easy) }
        let proposal = try XCTUnwrap(sample.progress.adaptation.pendingProposal)
        XCTAssertTrue(proposal.candidates.contains { $0.id == sample.questions[3].id })
        XCTAssertFalse(proposal.candidates.contains { $0.id == sample.questions[4].id })
        XCTAssertFalse(proposal.candidates.contains { $0.id == sample.lessons[4].id })
        XCTAssertThrowsError(try sample.store.decide(proposal, course: sample.course, approve: true, adjustDifficulty: false))
        try sample.store.decide(proposal, course: sample.course, approve: true, candidateIDs: [sample.questions[3].id], adjustDifficulty: false)
        try sample.store.open(repository: sample.directory)
        XCTAssertTrue(sample.progress.adaptation.isKnown(sample.questions[3], lesson: sample.lessons[0]))
        XCTAssertEqual(sample.progress.adaptation.difficultyOffset(for: sample.course.branches[0].id), 0)
        XCTAssertFalse(try XCTUnwrap(sample.progress.adaptation.activeDecisions.first).adjustDifficulty)
    }

    func testDifficultyStaysBoundedAndNeedsNewEvidenceForEachChange() throws {
        let sample = try library(questionCount: 11)
        defer { try? FileManager.default.removeItem(at: sample.directory) }
        for start in [0, 3, 6] {
            for index in start..<start+3 { try sample.rate(index, .easy) }
            let proposal = try XCTUnwrap(sample.progress.adaptation.pendingProposal)
            XCTAssertEqual(proposal.canAdjustDifficulty, start < 6)
            if start < 6 {
                try sample.store.decide(proposal, course: sample.course, approve: true)
                XCTAssertNil(sample.progress.adaptation.pendingProposal)
            } else {
                XCTAssertThrowsError(try sample.store.decide(proposal, course: sample.course, approve: true))
                try sample.store.decide(proposal, course: sample.course, approve: true, candidateIDs: [sample.lessons[1].id])
            }
        }
        XCTAssertEqual(sample.progress.adaptation.difficultyOffset(for: sample.course.branches[0].id), 2)
        XCTAssertEqual(sample.progress.adaptation.activeDecisions.filter(\.adjustDifficulty).count, 2)
    }

    func testDistinctStreakAndExplicitSkipPersistWithoutMastery() throws {
        let sample = try library()
        defer { try? FileManager.default.removeItem(at: sample.directory) }
        try sample.rate(0, .hard)
        let firstDate = try XCTUnwrap(sample.progress.adaptation.feedback(lesson: sample.lessons[0], question: sample.questions[0])).date
        try sample.rate(0, .easy, arrangement: .outOfOrder)
        try sample.rate(0, .easy, arrangement: .outOfOrder)
        try sample.rate(1, .easy)
        XCTAssertNil(sample.progress.adaptation.pendingProposal)
        try sample.rate(2, .easy)
        XCTAssertEqual(sample.progress.adaptation.feedbacks.count, 3)
        XCTAssertEqual(sample.progress.adaptation.feedbacks[0].date, firstDate)
        let proposal = try XCTUnwrap(sample.progress.adaptation.pendingProposal)
        XCTAssertEqual(proposal.branchIDs, [sample.course.branches[0].id])
        XCTAssertFalse(sample.progress.completed(sample.lessons[1]))
        XCTAssertEqual(sample.progress.adaptation.difficultyOffset(for: sample.course.branches[0].id), 0)
        let candidates = Set(proposal.candidates.map(\.id))
        XCTAssertTrue(candidates.contains(sample.lessons[1].id))
        XCTAssertTrue(candidates.contains(sample.questions[4].id))
        XCTAssertFalse(candidates.contains(sample.lessons[2].id))
        XCTAssertFalse(candidates.contains(sample.lessons[3].id))
        XCTAssertFalse(candidates.contains(sample.lessons[4].id))

        let secondWindow = LearningStore()
        try secondWindow.open(repository: sample.directory)
        try sample.store.decide(proposal, course: sample.course, approve: true, candidateIDs: [sample.lessons[1].id, sample.questions[4].id])
        XCTAssertThrowsError(try secondWindow.decide(proposal, course: sample.course, approve: true))
        try sample.store.open(repository: sample.directory)
        let decision = try XCTUnwrap(sample.progress.adaptation.activeDecisions.first)
        XCTAssertEqual(sample.progress.adaptation.difficultyOffset(for: sample.course.branches[0].id), 1)
        XCTAssertEqual(sample.progress.adaptation.difficultyOffset(for: sample.course.branches[1].id), 0)
        XCTAssertTrue(sample.progress.completed(sample.lessons[1]))
        XCTAssertTrue(sample.progress.adaptation.isKnown(sample.questions[4], lesson: sample.lessons[0]))
        XCTAssertTrue(sample.progress.answers(sample.lessons[0]).isEmpty)
        XCTAssertEqual(sample.progress.level(sample.course.branches[0]), 0)
        try sample.store.undoAdaptation(decision.id, course: sample.course)
        XCTAssertFalse(sample.progress.completed(sample.lessons[1]))
        XCTAssertEqual(sample.progress.adaptation.difficultyOffset(for: sample.course.branches[0].id), 0)
        XCTAssertNil(sample.progress.adaptation.pendingProposal)
        try sample.rate(0, .hard)
        try sample.rate(0, .easy)
        XCTAssertNil(sample.progress.adaptation.pendingProposal)
    }

    func testHardSequenceCanBeDeclinedReconsideredAndRevisited() throws {
        let sample = try library()
        defer { try? FileManager.default.removeItem(at: sample.directory) }
        try sample.rate(0, .hard)
        try sample.rate(1, .appropriate)
        try sample.rate(2, .hard)
        try sample.rate(3, .hard)
        XCTAssertNil(sample.progress.adaptation.pendingProposal)
        try sample.rate(4, .hard)
        let proposal = try XCTUnwrap(sample.progress.adaptation.pendingProposal)
        XCTAssertTrue(proposal.candidates.contains { $0.id == sample.lessons[2].id })
        XCTAssertFalse(proposal.candidates.contains { $0.id == sample.lessons[1].id })
        try sample.store.decide(proposal, course: sample.course, approve: false)
        XCTAssertNil(sample.progress.adaptation.pendingProposal)
        let declined = try XCTUnwrap(sample.progress.adaptation.decisions.last)
        let reviewed = try XCTUnwrap(sample.progress.adaptation.proposalToReconsider(declined.id))
        try sample.store.decide(reviewed, course: sample.course, approve: true, candidateIDs: [sample.lessons[2].id])
        try sample.store.record("sessionOpened", course: sample.course.id, lesson: sample.lessons[2])
        try sample.store.open(repository: sample.directory)
        XCTAssertNil(sample.progress.unfinishedSession)
        XCTAssertTrue(sample.progress.adaptation.isDeferred(sample.lessons[2]))
        XCTAssertEqual(sample.progress.adaptation.orderedLessons.last?.id, sample.lessons[2].id)
        XCTAssertFalse(sample.progress.completed(sample.lessons[2]))
        XCTAssertEqual(sample.progress.adaptation.difficultyOffset(for: sample.course.branches[0].id), -1)
        XCTAssertNil(sample.progress.adaptation.proposalToReconsider(declined.id))
        for lesson in sample.lessons where lesson.id != sample.lessons[2].id {
            var required = sample.store.questions(course: sample.course.id, lesson: lesson)
            if required.isEmpty {
                var question = sample.questions[0]
                question.id = UUID()
                question.pointID = lesson.points[0].id
                try sample.store.saveQuestions([question], course: sample.course.id, lesson: lesson)
                required = [question]
            }
            for question in required {
                try sample.store.record("answer", course: sample.course.id, lesson: lesson,
                    details: ["questionID": question.id.uuidString, "correct": "true"])
            }
        }
        XCTAssertEqual(sample.progress.next?.id, sample.lessons[2].id)
        XCTAssertEqual(sample.progress.unfinishedSession?.id, sample.lessons[2].id)
        var changed = try XCTUnwrap(sample.store.courses.first)
        changed.chapters[0].lessons[2].title = "Replacement"
        try sample.store.save(changed, regenerationRequest: "Replace the example")
        let reopened = try XCTUnwrap(sample.store.courses.first)
        let adaptation = CourseProgress(course: reopened, store: sample.store).adaptation
        XCTAssertFalse(adaptation.isDeferred(reopened.lessons[2]))
        XCTAssertEqual(adaptation.activeDecisions.count, 1)
    }

    func testIndependentStarterCardsParticipateWithoutFabricatedAnswers() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = LearningStore()
        try store.open(repository: directory)
        let course = Course(title: "Japanese station phrases", targetLanguage: "ja")
        try store.save(course)
        let cards = try JapaneseReview.starters(store: store, course: course, initializeStarter: true, language: "en")
        let words = cards.filter { $0.question.kind == .word }
        for item in words.prefix(3) {
            try store.recordFeedback(course: course, lesson: nil, question: item.question, difficulty: .easy)
        }
        let progress = CourseProgress(course: course, store: store)
        let proposal = try XCTUnwrap(progress.adaptation.pendingProposal)
        let candidate = try XCTUnwrap(proposal.candidates.first)
        XCTAssertNil(candidate.lessonID)
        try store.decide(proposal, course: course, approve: true, candidateIDs: [candidate.id])
        let variants = cards.filter { $0.cardID == candidate.cardID }
        XCTAssertGreaterThan(variants.count, 1)
        XCTAssertTrue(variants.allSatisfy { progress.adaptation.isKnown($0.question) })
        XCTAssertTrue(JapaneseReview.activeEvents(store.events, course: course).isEmpty)
        XCTAssertEqual(progress.adaptation.courseDifficultyOffset, 1)
    }
}
