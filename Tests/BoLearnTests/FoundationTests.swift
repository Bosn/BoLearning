import BoLearnCore
import Combine
import XCTest
@testable import BoLearn

/// Model fields, the learner's plan files, self-declared knowledge, knowledge review and the daily plan adapter.
@MainActor
final class FoundationTests: XCTestCase {
    private struct Sample {
        let directory: URL
        let store: LearningStore
        let course: Course
        let branch: SkillBranch
        var lessons: [Lesson] { course.lessons }
    }

    private func sample(estimates: [Int?] = [20, 30, 10]) throws -> Sample {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: directory) }
        let store = LearningStore()
        try store.open(repository: directory)
        let branch = SkillBranch(title: "Knots", targetLevel: 2, levels: ["Name", "Tie", "Choose", "Adapt", "Teach"])
        let titles = ["Square knot", "Bowline", "Clove hitch"]
        let lessons = titles.enumerated().map { index, title in
            Lesson(title: title, points: [KnowledgePoint(title: title + " basics", priority: 0, branchID: branch.id),
                                          KnowledgePoint(title: title + " uses", priority: 1, branchID: branch.id)],
                   difficultyLevel: 1, estimatedMinutes: estimates[index])
        }
        let course = Course(title: "Sample knots", goal: "Tie three knots", language: "en",
                            chapters: [Chapter(title: "Knots", lessons: lessons)], branches: [branch])
        try store.save(course)
        let saved = try XCTUnwrap(store.courses.first)
        return Sample(directory: directory, store: store, course: saved, branch: branch)
    }

    private func question(_ point: KnowledgePoint, _ prompt: String) -> PracticeQuestion {
        PracticeQuestion(id: UUID(), pointID: point.id, kind: .single, prompt: prompt, options: ["Left", "Right", "Both"],
                         correctIndices: [0], explanation: "The left end crosses first.")
    }

    private func answer(_ sample: Sample, _ q: PracticeQuestion, in lesson: Lesson, correct: Bool, hinted: Bool = false,
                        extra: [String: String] = [:]) throws {
        var details = ["questionID": q.id.uuidString, "pointID": q.pointID.uuidString, "correct": String(correct),
                       "hinted": String(hinted), "guess": "false"]
        details.merge(extra) { _, new in new }
        try sample.store.record("answer", course: sample.course.id, lesson: lesson, details: details)
    }

    // MARK: 1. Model fields

    func testVersionThreeLibraryLoadsUnchangedAndNewFieldsAreOmittedWhenEmpty() throws {
        let branchID = UUID(), lessonID = UUID(), pointID = UUID(), questionID = UUID()
        let course = """
        {"id":"\(UUID())","title":"Sample","goal":"Practice","background":"","language":"en","criteria":["Tie a knot"],
         "branches":[{"id":"\(branchID)","title":"Knots","targetLevel":2,"levels":["a","b","c","d","e"]}],
         "chapters":[{"id":"\(UUID())","title":"First","summary":"Start","lessons":[{"id":"\(lessonID)","title":"One",
           "revision":"\(UUID())","difficultyLevel":2,"points":[{"id":"\(pointID)","title":"Loop","priority":0,"branchID":"\(branchID)"}]}]}],
         "updatedAt":"2026-03-01T10:00:00Z"}
        """
        let decoded = try LibraryJSON.decode(Course.self, from: Data(course.utf8))
        XCTAssertNil(decoded.summary)
        XCTAssertNil(decoded.rationale)
        XCTAssertNil(decoded.brief)
        XCTAssertNil(decoded.chapters[0].outcome)
        XCTAssertNil(decoded.lessons[0].objective)
        XCTAssertNil(decoded.lessons[0].kind)
        XCTAssertNil(decoded.lessons[0].estimatedMinutes)
        let questions = """
        [{"id":"\(questionID)","pointID":"\(pointID)","kind":"single","prompt":"Which?","options":["A","B"],"correctIndices":[0],"explanation":"A."}]
        """
        let practice = try LibraryJSON.decode([PracticeQuestion].self, from: Data(questions.utf8))
        XCTAssertNil(practice[0].hint)
        XCTAssertNil(practice[0].answer)
        XCTAssertNil(practice[0].keyPoints)
        let object = try XCTUnwrap(try JSONSerialization.jsonObject(with: try LibraryJSON.encode(decoded)) as? [String: Any])
        for key in ["summary", "rationale", "brief"] { XCTAssertNil(object[key], key) }
        let chapter = try XCTUnwrap((object["chapters"] as? [[String: Any]])?.first)
        XCTAssertNil(chapter["outcome"])
        let lesson = try XCTUnwrap((chapter["lessons"] as? [[String: Any]])?.first)
        for key in ["objective", "kind", "estimatedMinutes"] { XCTAssertNil(lesson[key], key) }
        let written = String(decoding: try LibraryJSON.encode(practice), as: UTF8.self)
        for key in ["hint", "answer", "keyPoints"] { XCTAssertFalse(written.contains(key), key) }
        var enriched = decoded
        enriched.brief = LearnerBrief(level: .basics, depth: .essentials)
        enriched.chapters[0].lessons[0].kind = .lab
        let again = try LibraryJSON.decode(Course.self, from: try LibraryJSON.encode(enriched))
        XCTAssertEqual(again.brief, enriched.brief)
        XCTAssertEqual(again.lessons[0].kind, .lab)
    }

    func testRecallShapeRules() throws {
        let point = KnowledgePoint(title: "Loop", priority: 0, branchID: UUID())
        let valid = PracticeQuestion(id: UUID(), pointID: point.id, kind: .recall, prompt: "Why does a bowline hold?",
                                     explanation: "The loop locks under load.", hint: "Think about friction.",
                                     answer: "The standing part pinches the working end.", keyPoints: ["Pinch", "Load"])
        XCTAssertNoThrow(try valid.validateShape(pointIDs: [point.id]))
        var withOptions = valid
        withOptions.options = ["A", "B"]
        withOptions.correctIndices = [0]
        var withoutAnswer = valid
        withoutAnswer.answer = "  "
        var tooManyPoints = valid
        tooManyPoints.keyPoints = (1...7).map { "Point \($0)" }
        var blankPoint = valid
        blankPoint.keyPoints = []
        for invalid in [withOptions, withoutAnswer, tooManyPoints, blankPoint] {
            XCTAssertThrowsError(try invalid.validateShape(pointIDs: [point.id])) { error in
                XCTAssertNotNil((error as? ExerciseError)?.reason)
            }
        }
        XCTAssertFalse(PracticeKind.recall.isChoice)
        XCTAssertFalse(PracticeKind.go.isChoice)
        XCTAssertTrue(PracticeKind.word.isChoice)
        XCTAssertTrue(catalogContains("ex.kind.recall"))
    }

    // MARK: 2. Plan files

    func testPlanFilesPersistWithoutTouchingTheCourse() throws {
        let sample = try sample()
        let store = sample.store
        XCTAssertEqual(store.planSettings, PlanSettings())
        XCTAssertEqual(store.coursePlan(sample.course.id), CoursePlan())
        var notifications = 0
        let observer = store.objectWillChange.sink { _ in notifications += 1 }
        defer { observer.cancel() }
        let settings = PlanSettings(dailyMinutes: 45, studyWeekdays: [2, 3, 4, 5, 6])
        try store.setPlanSettings(settings)
        let target = Date(timeIntervalSince1970: 1_800_000_000)
        try store.setCoursePlan(CoursePlan(status: .maintenance, targetDate: target), for: sample.course.id)
        XCTAssertEqual(notifications, 2)
        XCTAssertEqual(store.courses.first?.updatedAt, sample.course.updatedAt)
        XCTAssertEqual(store.courses.first?.snapshotGeneration, sample.course.snapshotGeneration)
        XCTAssertTrue(try store.archives(course: sample.course.id).isEmpty)
        XCTAssertTrue(store.events.isEmpty)
        XCTAssertThrowsError(try store.setCoursePlan(CoursePlan(status: .paused), for: UUID())) {
            XCTAssertEqual($0 as? StoreError, .changedElsewhere)
        }

        let reopened = LearningStore()
        try reopened.open(repository: sample.directory)
        XCTAssertEqual(reopened.planSettings, settings)
        XCTAssertEqual(reopened.coursePlan(sample.course.id), CoursePlan(status: .maintenance, targetDate: target))
        try reopened.save(try XCTUnwrap(reopened.courses.first))

        let plan = "courses/\(sample.course.id.uuidString)/plan.json"
        let scoped = try reopened.export(course: sample.course.id)
        XCTAssertTrue(FileManager.default.fileExists(atPath: scoped.appendingPathComponent(plan).path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: scoped.appendingPathComponent("preferences/study-plan.json").path))
        let whole = try reopened.export()
        XCTAssertTrue(FileManager.default.fileExists(atPath: whole.appendingPathComponent(plan).path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: whole.appendingPathComponent("preferences/study-plan.json").path))

        try reopened.savePrivateFile(Data("not json".utf8), relativePath: plan)
        try reopened.open(repository: sample.directory)
        XCTAssertEqual(reopened.coursePlan(sample.course.id), CoursePlan())
    }

    // MARK: 3. Declared knowledge

    func testDeclaredKnowledgeRoutesEverywhereAndCanBeTakenBack() throws {
        let sample = try sample()
        let store = sample.store
        let first = sample.lessons[0]
        let questions = first.points.map { question($0, "Pick for " + $0.title) }
        try store.saveQuestions(questions, course: sample.course.id, lesson: first)
        var progress = CourseProgress(course: sample.course, store: store)
        XCTAssertEqual(progress.next?.id, first.id)

        try store.declareKnown(first, in: sample.course, known: true)
        try store.declareKnown(first, in: sample.course, known: true)
        XCTAssertEqual(store.events.map(\.kind), ["lessonDeclaredKnown"])
        XCTAssertEqual(store.events.first?.revision, first.revision)
        progress = CourseProgress(course: sample.course, store: store)
        let route = progress.adaptation
        XCTAssertTrue(route.isKnown(first))
        XCTAssertTrue(route.isDeclaredKnown(first))
        XCTAssertTrue(route.isKnown(questions[0], lesson: first))
        XCTAssertFalse(route.isDeferred(first))
        XCTAssertTrue(progress.completed(first))
        XCTAssertEqual(progress.next?.id, sample.lessons[1].id)
        XCTAssertEqual(progress.completedPoints, Set(first.points.map(\.id)))
        XCTAssertTrue(progress.passedQuestions(first).isEmpty)
        XCTAssertEqual(progress.level(sample.branch), 0)
        // History lists studied lessons; the declaration alone is not study, but it sets the status of a studied lesson.
        XCTAssertTrue(try HistorySummary.courses(in: store).isEmpty)
        try store.record("read", course: sample.course.id, lesson: first)
        let history = try XCTUnwrap(HistorySummary.courses(in: store).first)
        XCTAssertEqual(history.chapters.first?.completedLessons, 1)
        XCTAssertEqual(history.chapters.first?.knownOrMixedLessons, 1)
        XCTAssertEqual(history.chapters.first?.lessons.first?.status, .known)

        try store.declareKnown(first, in: sample.course, known: false)
        try store.declareKnown(first, in: sample.course, known: false)
        XCTAssertEqual(store.events.map(\.kind), ["lessonDeclaredKnown", "read", "lessonDeclarationCleared"])
        progress = CourseProgress(course: sample.course, store: store)
        XCTAssertFalse(progress.adaptation.isKnown(first))
        XCTAssertFalse(progress.completed(first))
        XCTAssertEqual(progress.next?.id, first.id)

        try store.declareKnown(first, in: sample.course, known: true)
        var revised = sample.course
        revised.chapters[0].lessons[0].revision = UUID()
        try store.save(revised, regenerationRequest: "New examples")
        let current = try XCTUnwrap(store.courses.first)
        progress = CourseProgress(course: current, store: store)
        XCTAssertFalse(progress.adaptation.isKnown(current.lessons[0]))
        XCTAssertThrowsError(try store.declareKnown(first, in: current, known: true)) {
            XCTAssertEqual($0 as? StoreError, .missingLesson)
        }
    }

    // MARK: 4. Knowledge review

    func testKnowledgeReviewSchedulesAnsweredPointsAndRotatesVariants() throws {
        let sample = try sample()
        let store = sample.store
        let first = sample.lessons[0], second = sample.lessons[1], third = sample.lessons[2]
        let a = first.points[0], b = first.points[1], c = second.points[0]
        let a1 = question(a, "A one"), a2 = question(a, "A two"), a3 = question(a, "A three")
        let b1 = question(b, "B one"), c1 = question(c, "C one")
        try store.saveQuestions([a1, a2, a3, b1], course: sample.course.id, lesson: first)
        try store.saveQuestions([c1], course: sample.course.id, lesson: second)
        let d1 = question(third.points[0], "D one")
        try store.saveQuestions([d1], course: sample.course.id, lesson: third)

        try answer(sample, b1, in: first, correct: false)          // older miss
        try answer(sample, a1, in: first, correct: true)
        try answer(sample, a2, in: first, correct: true, hinted: true) // newer miss on point A
        try answer(sample, c1, in: second, correct: true)
        // A vocabulary card answer and a skill-challenge answer never enter the knowledge schedule.
        try answer(sample, c1, in: second, correct: false, extra: ["cardID": "ja/sample/sample"])
        let session = Lesson(title: "Knots", points: sample.course.points)
        try answer(sample, d1, in: session, correct: false)

        let calendar = Calendar(identifier: .gregorian)
        let later = Date().addingTimeInterval(3 * 86_400)
        let review = CourseReview(course: sample.course, store: store, now: later, calendar: calendar)
        XCTAssertEqual(review.due.map(\.point.id), [b.id, a.id, c.id])
        XCTAssertEqual(review.due.map(\.reason), [.repair, .repair, .due])
        XCTAssertEqual(review.due[0].question.id, b1.id)
        XCTAssertEqual(review.due[1].question.id, a2.id, "the missed variant is asked again")
        XCTAssertNil(review.state(for: third.points[0]))
        XCTAssertEqual(review.level(for: third.points[0]), .new)
        XCTAssertNil(review.retention(for: third.points[0]))
        XCTAssertEqual(review.level(for: c), .reviewing)
        XCTAssertLessThanOrEqual(try XCTUnwrap(review.retention(for: a)), 0.5)
        XCTAssertEqual(review.memoryCounts, MemoryCounts(new: 3, learning: 2, reviewing: 1, mastered: 0))
        XCTAssertEqual(review.dueDates.count, 3)

        // A repaired point rotates to the variant answered least recently, never-answered first.
        try answer(sample, a2, in: first, correct: true)
        let repaired = CourseReview(course: sample.course, store: store, now: later.addingTimeInterval(3 * 86_400),
                                    calendar: calendar)
        XCTAssertEqual(repaired.due.first { $0.point.id == a.id }?.question.id, a3.id)

        // A lesson the learner declares known leaves the queue.
        try store.declareKnown(first, in: sample.course, known: true)
        let afterKnown = CourseReview(course: sample.course, store: store, now: later, calendar: calendar)
        XCTAssertEqual(afterKnown.due.map(\.point.id), [c.id])
    }

    func testGoProblemIsAReviewVariantOnlyWithoutAQuickerQuestion() throws {
        let sample = try sample()
        let store = sample.store
        let first = sample.lessons[0]
        let mixed = first.points[0], goOnly = first.points[1]
        func program(_ point: KnowledgePoint) -> PracticeQuestion {
            PracticeQuestion(id: UUID(), pointID: point.id, kind: .go, prompt: "Print the knot count.", explanation: "Count them.",
                             starterCode: "package main", referenceCode: "package main", inputFormat: "n", outputFormat: "n",
                             cases: [GoCase(input: "1", expected: "1", isSample: true), GoCase(input: "2", expected: "2", isSample: false)])
        }
        let quick = question(mixed, "Quick one")
        let longGo = program(mixed), onlyGo = program(goOnly)
        try store.saveQuestions([longGo, quick, onlyGo], course: sample.course.id, lesson: first)
        try answer(sample, quick, in: first, correct: true)
        try answer(sample, onlyGo, in: first, correct: true)
        let review = CourseReview(course: sample.course, store: store, now: Date().addingTimeInterval(3 * 86_400), calendar: .current)
        XCTAssertEqual(review.due.first { $0.point.id == mixed.id }?.question.id, quick.id, "the never-answered Go problem waits")
        XCTAssertEqual(review.due.first { $0.point.id == goOnly.id }?.question.id, onlyGo.id)
    }

    func testStudyTimeUsesTheRecordedStartAndEnd() {
        let course = UUID()
        let stamped = Date(timeIntervalSince1970: 1_800_003_600)
        let recorded = StudyEvent(date: stamped, kind: "studyTime", courseID: course, details: [
            "start": "2027-01-15T07:50:00Z", "end": "2027-01-15T08:00:00Z", "seconds": "600"])
        let interval = CourseLedger.studyInterval(recorded)
        XCTAssertEqual(interval?.start, ISO8601DateFormatter().date(from: "2027-01-15T07:50:00Z"))
        XCTAssertEqual(interval?.duration, 600)
        let older = StudyEvent(date: stamped, kind: "studyTime", courseID: course, details: ["seconds": "60"])
        XCTAssertEqual(CourseLedger.studyInterval(older), DateInterval(start: stamped.addingTimeInterval(-60), end: stamped))
        let malformed = StudyEvent(date: stamped, kind: "studyTime", courseID: course,
                                   details: ["start": "soon", "end": "2027-01-15T08:00:00Z", "seconds": "60"])
        XCTAssertEqual(CourseLedger.studyInterval(malformed), DateInterval(start: stamped.addingTimeInterval(-60), end: stamped))
        XCTAssertNil(CourseLedger.studyInterval(StudyEvent(date: stamped, kind: "studyTime", courseID: course)))
    }

    // MARK: 5. Daily plan

    func testReviewSessionTakesTodaysPlannedShare() throws {
        let sample = try sample()
        let store = sample.store
        let branch = sample.branch
        let points = (1...20).map { KnowledgePoint(title: "Hitch \($0)", priority: 1, branchID: branch.id) }
        var course = sample.course
        course.chapters[0].lessons.append(Lesson(title: "Many hitches", points: points))
        try store.save(course)
        let saved = try XCTUnwrap(store.courses.first)
        let lesson = try XCTUnwrap(saved.lessons.last)
        let questions = points.map { question($0, "Pick for " + $0.title) }
        try store.saveQuestions(questions, course: saved.id, lesson: lesson)
        for q in questions {
            try store.record("answer", course: saved.id, lesson: lesson, details: [
                "questionID": q.id.uuidString, "pointID": q.pointID.uuidString, "correct": "false", "hinted": "false"])
        }
        try store.setPlanSettings(PlanSettings(dailyMinutes: 5))
        let overview = StudyOverview(store: store, now: Date(), calendar: .current)
        let planned = try XCTUnwrap(overview.plan.blocks.first { $0.kind == .review }?.count)
        XCTAssertEqual(overview.reviewItems.count, 20)
        XCTAssertEqual(planned, 7)
        XCTAssertEqual(overview.sessionItems.map(\.id), Array(overview.reviewItems.prefix(7)).map(\.id))
        XCTAssertTrue(catalogContains("review.now.partial"))
    }

    func testStudyOverviewBuildsThePlanFromTheLog() throws {
        let sample = try sample(estimates: [20, nil, 40])
        let store = sample.store
        let first = sample.lessons[0], second = sample.lessons[1], third = sample.lessons[2]
        let q1 = question(first.points[0], "One"), q2 = question(first.points[1], "Two")
        try store.saveQuestions([q1, q2], course: sample.course.id, lesson: first)
        try store.record("read", course: sample.course.id, lesson: first)
        try answer(sample, q1, in: first, correct: true)
        try store.record("studyTime", course: sample.course.id, lesson: first, details: ["seconds": "600"])
        try store.record("sessionOpened", course: sample.course.id, lesson: third)

        let now = Date()
        let overview = StudyOverview(store: store, now: now, calendar: .current)
        XCTAssertEqual(overview.minutes(for: first, in: sample.course), 5, "read, half the practice left of 20 minutes")
        XCTAssertEqual(overview.minutes(for: second, in: sample.course), CurriculumLint.defaultLessonMinutes)
        XCTAssertEqual(overview.minutes(for: third, in: sample.course), 40)
        let course = try XCTUnwrap(overview.planCourse(for: sample.course.id))
        XCTAssertEqual(course.lessons.map(\.id), [third.id, first.id, second.id])
        XCTAssertEqual(course.lessons.map(\.isResume), [true, false, false])
        XCTAssertEqual(overview.remainingMinutes(for: sample.course), 65)
        XCTAssertEqual(course.lastStudied.map { abs($0.timeIntervalSince(now)) < 60 }, true)
        XCTAssertEqual(overview.studiedSecondsToday, 600, accuracy: 1)
        XCTAssertTrue(overview.streak.studiedToday)
        XCTAssertEqual(overview.plan.studiedMinutes, 10)
        let lessonBlock = try XCTUnwrap(overview.plan.blocks.first { $0.kind == .lesson })
        XCTAssertEqual(lessonBlock.reason, .resume)
        XCTAssertEqual(overview.lesson(for: lessonBlock)?.id, third.id)
        XCTAssertEqual(overview.course(for: lessonBlock)?.id, sample.course.id)
        XCTAssertEqual(overview.secondsByDay(days: 2, courseID: sample.course.id).last?.seconds ?? 0, 600, accuracy: 1)
        XCTAssertEqual(overview.secondsByDay(days: 7).count, 7)
        XCTAssertEqual(overview.pace(for: sample.course).daysBehind, 0)

        // A point answered today is due tomorrow; a paused course leaves the counts and the forecast.
        XCTAssertEqual(overview.dueReviewCount, 0)
        XCTAssertEqual(overview.forecast(days: 3), [0, 1, 0])
        try answer(sample, q2, in: first, correct: false)
        XCTAssertEqual(StudyOverview(store: store, now: now, calendar: .current).dueReviewCount, 1)
        XCTAssertEqual(StudyOverview(store: store, now: now, calendar: .current).reviewItems.map(\.point.id), [first.points[1].id])
        try store.setCoursePlan(CoursePlan(status: .paused), for: sample.course.id)
        let paused = StudyOverview(store: store, now: now, calendar: .current)
        XCTAssertEqual(paused.dueReviewCount, 0)
        XCTAssertEqual(paused.forecast(days: 3), [0, 0, 0])
        XCTAssertFalse(paused.plan.blocks.contains { $0.kind == .lesson })
    }
}
