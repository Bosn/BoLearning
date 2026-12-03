import XCTest
@testable import BoLearn

@MainActor
final class HistorySummaryTests: XCTestCase {
    @MainActor private struct Sample {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let store = LearningStore()
        let branch = SkillBranch(title: "Reflection", targetLevel: 2, levels: ["Name", "Draw", "Compare", "Apply", "Teach"])
        let lesson: Lesson
        let foundation: Lesson
        let course: Course
        let questions: [PracticeQuestion]
        init() throws {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try store.open(repository: directory)
            let point = KnowledgePoint(title: "Mirrors", priority: 0, branchID: branch.id)
            lesson = Lesson(title: "Reflect a shape", points: [point])
            foundation = Lesson(title: "Find the axis", points: [KnowledgePoint(title: "Axis", priority: 3, branchID: branch.id)], difficultyLevel: 1)
            let later = Lesson(title: "Compare two mirrors", points: [KnowledgePoint(title: "Order", priority: 1, branchID: branch.id)])
            course = Course(title: "Sample symmetry", targetLanguage: "ja",
                chapters: [Chapter(title: "Mirrors", lessons: [lesson, later]), Chapter(title: "Axes", lessons: [foundation])], branches: [branch])
            questions = (1...4).map { n in
                PracticeQuestion(id: UUID(), pointID: point.id, kind: .single, prompt: "Shape \(n)", options: ["Yes", "No"],
                                 correctIndices: [0], explanation: "It reflects.", difficultyLevel: 1)
            }
            try store.save(course)
            try store.saveQuestions(questions, course: course.id, lesson: lesson)
        }
        func answer(_ q: PracticeQuestion, _ correct: Bool, hinted: Bool = false, at lesson: Lesson? = nil) throws {
            try store.record("answer", course: course.id, lesson: lesson ?? self.lesson, details: [
                "questionID": q.id.uuidString, "pointID": q.pointID.uuidString, "correct": String(correct), "hinted": String(hinted)])
        }
        func remove() { try? FileManager.default.removeItem(at: directory) }
    }

    func testDisplayClearHidesPriorStudyButKeepsEarnedProgress() throws {
        let sample = try Sample()
        defer { sample.remove() }
        try sample.store.record("generatedLecture", course: sample.course.id, lesson: sample.lesson, details: ["model":"fictional"])
        try sample.store.record("generatedOutline", course: sample.course.id, lesson: nil)
        XCTAssertTrue(try HistorySummary.courses(in: sample.store).isEmpty)
        for q in sample.questions { try sample.answer(q, true) }
        try sample.answer(sample.questions[0], true, hinted: true)
        try sample.store.record("read", course: sample.course.id, lesson: sample.lesson)
        try sample.store.record("studyTime", course: sample.course.id, lesson: sample.lesson, details: ["seconds":"30"])
        var row = try XCTUnwrap(HistorySummary.courses(in: sample.store).first?.chapters.first?.lessons.first)
        XCTAssertEqual(row.attempted, 4)
        XCTAssertEqual(row.required, 4)
        XCTAssertEqual(row.passed, 4)
        XCTAssertEqual(row.status, .earned)
        XCTAssertEqual(row.reviewCount, 1)
        XCTAssertTrue(row.read)
        XCTAssertEqual(row.seconds, 30, accuracy: 0.01)
        try sample.store.clearVisibleHistory()
        XCTAssertTrue(try HistorySummary.courses(in: sample.store).isEmpty)
        XCTAssertEqual(try HistorySummary.courses(in: sample.store, includeCleared: true).first?.studiedLessons, 1)
        try sample.store.record("sessionOpened", course: sample.course.id, lesson: sample.lesson)
        row = try XCTUnwrap(HistorySummary.courses(in: sample.store).first?.chapters.first?.lessons.first)
        XCTAssertEqual(row.seconds, 0)
        XCTAssertTrue(row.openedOnly)
        XCTAssertEqual(row.passed, 4)
        XCTAssertEqual(row.status, .earned)
    }

    func testMixedKnownAndSupplementalPracticeAreNotEarnedRequiredAnswers() throws {
        let sample = try Sample()
        defer { sample.remove() }
        for q in sample.questions.prefix(3) {
            try sample.answer(q, true)
            try sample.store.recordFeedback(course: sample.course, lesson: sample.lesson, question: q, difficulty: .easy)
        }
        let proposal = try XCTUnwrap(CourseProgress(course: sample.course, store: sample.store).adaptation.pendingProposal)
        try sample.store.decide(proposal, course: sample.course, approve: true, candidateIDs: [sample.questions[3].id, sample.foundation.id])
        var extra = sample.questions[0]
        extra.id = UUID()
        let profile = PracticeDifficultyProfile(adjustments: [.init(branchID: sample.branch.id, steps: 1)])
        try sample.store.saveAdjustedPractice(AdjustedPracticeSet(profile: profile, questions: [extra], generationDetails: [:]),
                                             course: sample.course.id, lesson: sample.lesson)
        try sample.answer(extra, true)
        let summary = try XCTUnwrap(HistorySummary.courses(in: sample.store).first)
        XCTAssertEqual(summary.chapters.count, 1, "An unvisited exemption must not appear as study activity")
        XCTAssertEqual(summary.chapters[0].totalLessons, 2)
        XCTAssertEqual(summary.chapters[0].completedLessons, 1)
        XCTAssertEqual(summary.chapters[0].knownOrMixedLessons, 1)
        let row = try XCTUnwrap(summary.chapters[0].lessons.first)
        XCTAssertEqual(row.status, .mixed)
        XCTAssertEqual(row.attempted, 4)
        XCTAssertEqual(row.requiredAttempted, 3)
        XCTAssertEqual(row.required, 4)
        XCTAssertEqual(row.passed, 3)
        XCTAssertEqual(row.knownQuestions, 1)
        XCTAssertEqual(row.supplementalPassed, 1)
        try sample.answer(sample.questions[3], false)
        try sample.answer(extra, true, hinted: true)
        let reviews = try XCTUnwrap(HistorySummary.courses(in: sample.store).first?.chapters.first?.lessons.first)
        XCTAssertEqual(reviews.reviewCount, 1, "Only the supplemental question still needs review")
        try sample.store.record("sessionOpened", course: sample.course.id, lesson: sample.foundation)
        let known = try XCTUnwrap(HistorySummary.courses(in: sample.store).first?.chapters.flatMap(\.lessons).first { $0.lesson?.id == sample.foundation.id })
        XCTAssertEqual(known.status, .known)
        XCTAssertEqual(known.passed, 0)
    }

    func testDailyStarterAndMasteryChallengeDoNotBecomeUnnamedLessons() throws {
        let sample = try Sample()
        defer { sample.remove() }
        let session = Lesson(title: "Synthetic challenge", points: sample.lesson.points)
        let assessment = String(decoding: try JSONEncoder().encode(Array(sample.questions.prefix(2))), as: UTF8.self)
        try sample.store.record("challenge", course: sample.course.id, lesson: session, details: [
            "assessment":assessment, "branchID":sample.branch.id.uuidString, "level":"2"])
        XCTAssertTrue(try HistorySummary.courses(in: sample.store).isEmpty)
        for q in sample.questions.prefix(2) { try sample.answer(q, true, at: session) }
        try sample.store.record("mastery", course: sample.course.id, lesson: session, details: [
            "assessment":assessment, "branchID":sample.branch.id.uuidString, "level":"2", "revisions":sample.lesson.revision.uuidString])
        let cardID = UUID().uuidString
        for correct in ["false", "true"] {
            try sample.store.record("japaneseReview", course: sample.course.id, lesson: nil, details: [
                "questionID":cardID, "cardID":"sample-word", "correct":correct, "stage":"1", "due":"2099-01-01T00:00:00Z"])
        }
        try sample.store.record("studyTime", course: sample.course.id, lesson: nil, details: ["seconds":"12","activity":"dailyPractice"])
        let starter = try XCTUnwrap(JapaneseReview.starters(store: sample.store, course: sample.course).first)
        try sample.store.record("tutor", course: sample.course.id, lesson: Lesson(id: starter.id, title: "Prompt", revision: starter.id))
        let summary = try XCTUnwrap(HistorySummary.courses(in: sample.store).first)
        XCTAssertEqual(summary.studiedLessons, 0)
        let daily = try XCTUnwrap(summary.chapters.first { $0.kind == .dailyJapanese }?.lessons.first)
        XCTAssertEqual(daily.attempted, 1)
        XCTAssertEqual(daily.passed, 1)
        XCTAssertNil(daily.required)
        XCTAssertEqual(daily.reviewCount, 0)
        XCTAssertEqual(daily.seconds, 12, accuracy: 0.01)
        let challenge = try XCTUnwrap(summary.chapters.first { $0.kind == .challenge }?.lessons.first)
        XCTAssertEqual(challenge.title, "Reflection")
        XCTAssertEqual(challenge.masteredLevel, 2)
        XCTAssertEqual(challenge.required, 2)
        XCTAssertEqual(challenge.passed, 2)
        XCTAssertEqual(challenge.status, .earned)
    }

    func testArchivedRevisionHasItsOwnTitleQuestionsAndEvidence() throws {
        let sample = try Sample()
        defer { sample.remove() }
        try sample.answer(sample.questions[0], true)
        var revised = try XCTUnwrap(sample.store.courses.first)
        revised.chapters[0].title = "Reworked mirrors"
        revised.chapters[0].lessons[0].title = "Construct a prism"
        try sample.store.save(revised, regenerationRequest: "Use prisms")
        let replacement = try XCTUnwrap(sample.store.courses.first?.lessons.first)
        try sample.store.record("read", course: revised.id, lesson: replacement)
        let summary = try XCTUnwrap(HistorySummary.courses(in: sample.store).first)
        let archived = try XCTUnwrap(summary.chapters.first { $0.kind == .archived })
        XCTAssertEqual(archived.title, "Mirrors")
        XCTAssertEqual(archived.lessons.first?.title, "Reflect a shape")
        XCTAssertEqual(archived.lessons.first?.passed, 1)
        XCTAssertEqual(archived.lessons.first?.required, 4)
        XCTAssertEqual(archived.lessons.first?.isArchived, true)
        let current = try XCTUnwrap(summary.chapters.first { $0.kind == .chapter })
        XCTAssertEqual(current.title, "Reworked mirrors")
        XCTAssertTrue(current.lessons[0].read)
        XCTAssertEqual(current.lessons[0].passed, 0)
    }

    func testMostRecentStudySortsCoursesAndChaptersAndOverlappingTimeCountsOnce() throws {
        let sample = try Sample()
        defer { sample.remove() }
        let otherLesson = Lesson(title: "Count beats")
        let other = Course(title: "Sample rhythm", chapters: [Chapter(title: "Beats", lessons: [otherLesson])])
        try sample.store.save(other)
        let day = Date(timeIntervalSince1970: 1_735_689_600)
        func event(_ offset: TimeInterval, _ kind: String, _ course: Course, _ lesson: Lesson, seconds: String? = nil) -> StudyEvent {
            StudyEvent(date: day.addingTimeInterval(offset), kind: kind, courseID: course.id, lessonID: lesson.id,
                       revision: lesson.revision, details: seconds.map { ["seconds": $0] } ?? [:])
        }
        let records = [event(50, "studyTime", sample.course, sample.lesson, seconds: "30"),
                       event(60, "studyTime", sample.course, sample.lesson, seconds: "30"),
                       event(63, "read", other, otherLesson), event(70, "read", sample.course, sample.foundation),
                       event(90, "studyTime", other, otherLesson, seconds: "nan"),
                       event(95, "generatedExercises", other, otherLesson)]
        var jsonl = Data()
        for row in records { jsonl.append(try LibraryJSON.encode(row, pretty: false)); jsonl.append(0x0a) }
        try sample.store.savePrivateFile(jsonl, relativePath: "events/2025-01.jsonl")
        try sample.store.open(repository: sample.directory)
        let summaries = try HistorySummary.courses(in: sample.store)
        XCTAssertEqual(summaries.map(\.id), [sample.course.id, other.id])
        XCTAssertEqual(summaries[0].chapters.compactMap(\.title), ["Axes", "Mirrors"])
        XCTAssertEqual(summaries[0].seconds, 40)
        XCTAssertEqual(summaries[1].lastStudied, day.addingTimeInterval(63))
    }
}
