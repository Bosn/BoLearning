import XCTest
@testable import BoLearnCore

final class DailyPlannerTests: XCTestCase {
    let calendar = Fixture.calendar
    /// Wednesday, 15 April 2026, mid-morning.
    let now = Fixture.date(2026, 4, 15, 10)

    private func id(_ n: Int) -> UUID {
        let text = String(format: "00000000-0000-0000-0000-%012d", n)
        return UUID(uuidString: text) ?? UUID()
    }

    private func lesson(_ n: Int, _ minutes: Int, resume: Bool = false) -> PlanLesson {
        PlanLesson(id: id(1000 + n), minutes: minutes, isResume: resume)
    }

    private func plan(_ courses: [PlanCourse], minutes: Int = 30, weekdays: Set<Int> = [1, 2, 3, 4, 5, 6, 7],
                      studied: Double = 0, at date: Date? = nil) -> DailyPlan {
        DailyPlanner.plan(courses: courses, settings: PlanSettings(dailyMinutes: minutes, studyWeekdays: weekdays),
                          studiedSeconds: studied, now: date ?? now, calendar: calendar)
    }

    // MARK: settings and inputs

    func testSettingsClampMinutesAndDropInvalidWeekdays() {
        XCTAssertEqual(PlanSettings(dailyMinutes: 1).dailyMinutes, 5)
        XCTAssertEqual(PlanSettings(dailyMinutes: 500).dailyMinutes, 240)
        XCTAssertEqual(PlanSettings(dailyMinutes: 45).dailyMinutes, 45)
        XCTAssertEqual(PlanSettings(studyWeekdays: [0, 2, 8]).studyWeekdays, [2])
        XCTAssertEqual(PlanSettings(), PlanSettings(dailyMinutes: 30, studyWeekdays: [1, 2, 3, 4, 5, 6, 7]))
    }

    func testSettingsDecodingAppliesTheSameClamp() throws {
        let data = Data(#"{"dailyMinutes": 999, "studyWeekdays": [2, 9]}"#.utf8)
        let decoded = try JSONDecoder().decode(PlanSettings.self, from: data)
        XCTAssertEqual(decoded, PlanSettings(dailyMinutes: 240, studyWeekdays: [2]))
        let roundTrip = try JSONDecoder().decode(PlanSettings.self, from: JSONEncoder().encode(decoded))
        XCTAssertEqual(roundTrip, decoded)
    }

    func testRemainingMinutesSumsLessons() {
        let course = PlanCourse(id: id(1), lessons: [lesson(1, 12), lesson(2, 8), lesson(3, 0)])
        XCTAssertEqual(course.remainingMinutes, 21, "a lesson always needs at least 1 minute")
    }

    // MARK: step 1

    func testStepOneTable() {
        let rows: [(studied: Double, minutes: Int, studiedMinutes: Int, goalMet: Bool)] = [
            (0, 30, 0, false), (599, 30, 9, false), (1799, 30, 29, false), (1800, 30, 30, true), (5000, 30, 83, true),
            (-60, 30, 0, false), (.nan, 30, 0, false),
        ]
        for row in rows {
            let result = plan([], minutes: row.minutes, studied: row.studied)
            XCTAssertEqual(result.studiedMinutes, row.studiedMinutes, "\(row.studied)")
            XCTAssertEqual(result.goalMet, row.goalMet, "\(row.studied)")
            XCTAssertEqual(result.budgetMinutes, row.minutes)
            XCTAssertFalse(result.isRestDay)
        }
    }

    func testEmptyInput() {
        let result = plan([])
        XCTAssertEqual(result, DailyPlan(blocks: [], budgetMinutes: 30, studiedMinutes: 0, plannedMinutes: 0, isRestDay: false,
                                         goalMet: false))
    }

    // MARK: step 2

    func testOnlyReviewsTakeTheWholeBudget() {
        let rows: [(due: Int, count: Int, minutes: Int)] = [(1, 1, 1), (10, 10, 7), (45, 45, 30), (100, 45, 30)]
        for row in rows {
            let result = plan([PlanCourse(id: id(1), dueReviews: row.due)])
            XCTAssertEqual(result.blocks.count, 1)
            let block = result.blocks[0]
            XCTAssertEqual(block.id, "review")
            XCTAssertEqual(block.kind, .review)
            XCTAssertNil(block.courseID)
            XCTAssertEqual(block.count, row.count, "\(row.due) due")
            XCTAssertEqual(block.minutes, row.minutes, "\(row.due) due")
            XCTAssertEqual(block.reason, .reviewsDue)
            XCTAssertFalse(block.optional)
            XCTAssertEqual(result.plannedMinutes, row.minutes)
        }
    }

    func testReviewsLargerThanTheBudgetAreCappedWhenOtherWorkExists() {
        let course = PlanCourse(id: id(1), dueReviews: 100, lessons: [lesson(1, 15), lesson(2, 15)])
        let result = plan([course])
        XCTAssertEqual(result.blocks.map(\.kind), [.review, .lesson, .lesson])
        XCTAssertEqual(result.blocks[0].count, 18)
        XCTAssertEqual(result.blocks[0].minutes, 12)
        XCTAssertFalse(result.blocks[1].optional, "18 minutes remain for lessons")
        XCTAssertTrue(result.blocks[2].optional)
        XCTAssertEqual(result.plannedMinutes, 27)
    }

    func testReviewShareUsesTheDailyGoalAndRoundsDownToWholeMinutes() {
        let rows: [(minutes: Int, count: Int, blockMinutes: Int)] = [(5, 7, 5), (10, 7, 5), (13, 7, 5), (15, 9, 6),
                                                                      (60, 36, 24), (240, 144, 96)]
        for row in rows {
            let course = PlanCourse(id: id(1), dueReviews: 1000, lessons: [lesson(1, 5)])
            let review = plan([course], minutes: row.minutes).blocks[0]
            XCTAssertEqual(review.count, row.count, "\(row.minutes) minutes")
            XCTAssertEqual(review.minutes, row.blockMinutes, "\(row.minutes) minutes")
        }
        let afterStudy = plan([PlanCourse(id: id(1), dueReviews: 1000, lessons: [lesson(1, 5)])], studied: 25 * 60)
        XCTAssertEqual(afterStudy.blocks[0].minutes, 12, "the review cap does not shrink with time already studied")
    }

    func testCappedReviewTakesASmallRemainderButNotALargeOne() {
        // 30 minutes allow 12 for review, which fits 18 items.
        let close = PlanCourse(id: id(1), dueReviews: 19, lessons: [lesson(1, 10)])
        XCTAssertEqual(plan([close]).blocks.first?.count, 19)
        XCTAssertEqual(plan([close]).blocks.first?.minutes, 13)
        let edge = PlanCourse(id: id(1), dueReviews: 23, lessons: [lesson(1, 10)])
        XCTAssertEqual(plan([edge]).blocks.first?.count, 23)
        let backlog = PlanCourse(id: id(1), dueReviews: 24, lessons: [lesson(1, 10)])
        XCTAssertEqual(plan([backlog]).blocks.first?.count, 18)
        XCTAssertEqual(plan([backlog]).blocks.first?.minutes, 12)
    }

    func testReviewsSumAcrossEligibleCoursesAndSkipPausedOnes() {
        let courses = [PlanCourse(id: id(1), dueReviews: 3), PlanCourse(id: id(2), status: .maintenance, dueReviews: 4),
                       PlanCourse(id: id(3), status: .paused, dueReviews: 50), PlanCourse(id: id(4), dueReviews: -2)]
        let result = plan(courses)
        XCTAssertEqual(result.blocks.count, 1)
        XCTAssertEqual(result.blocks[0].count, 7)
        XCTAssertEqual(result.blocks[0].minutes, 5)
    }

    func testDailyPracticeAloneAlsoCapsReviews() {
        let course = PlanCourse(id: id(1), dueReviews: 100, hasDailyPractice: true, dueWords: 3)
        XCTAssertEqual(plan([course]).blocks[0].count, 18)
    }

    // MARK: step 3

    func testDailyPracticeTable() {
        struct Row {
            var name: String
            var course: PlanCourse
            var expected: (count: Int, minutes: Int, reason: PlanReason)?
        }
        let rows: [Row] = [
            Row(name: "active with due and new words, scene included",
                course: PlanCourse(id: id(1), hasDailyPractice: true, dueWords: 10, newWords: 5),
                expected: (15, 10, .wordsDue)),
            Row(name: "active with only new words",
                course: PlanCourse(id: id(1), hasDailyPractice: true, newWords: 4), expected: (4, 5, .newWords)),
            Row(name: "active with only due words still gets the scene",
                course: PlanCourse(id: id(1), hasDailyPractice: true, dueWords: 3), expected: (3, 3, .wordsDue)),
            Row(name: "maintenance counts due words only, no new words, no scene",
                course: PlanCourse(id: id(1), status: .maintenance, hasDailyPractice: true, dueWords: 6, newWords: 5),
                expected: (6, 2, .wordsDue)),
            Row(name: "maintenance with only new words has no block",
                course: PlanCourse(id: id(1), status: .maintenance, hasDailyPractice: true, newWords: 5), expected: nil),
            Row(name: "paused has no block",
                course: PlanCourse(id: id(1), status: .paused, hasDailyPractice: true, dueWords: 9), expected: nil),
            Row(name: "no daily practice has no block",
                course: PlanCourse(id: id(1), dueWords: 9, newWords: 9), expected: nil),
            Row(name: "nothing due and nothing new has no block",
                course: PlanCourse(id: id(1), hasDailyPractice: true), expected: nil),
        ]
        for row in rows {
            let blocks = plan([row.course]).blocks
            guard let expected = row.expected else {
                XCTAssertTrue(blocks.isEmpty, row.name)
                continue
            }
            XCTAssertEqual(blocks.count, 1, row.name)
            guard let block = blocks.first else { continue }
            XCTAssertEqual(block.id, "daily-\(id(1).uuidString)", row.name)
            XCTAssertEqual(block.kind, .dailyPractice, row.name)
            XCTAssertEqual(block.courseID, id(1), row.name)
            XCTAssertEqual(block.count, expected.count, row.name)
            XCTAssertEqual(block.minutes, expected.minutes, row.name)
            XCTAssertEqual(block.reason, expected.reason, row.name)
        }
    }

    func testDailyPracticeOrderIsDueWordsDescendingThenID() {
        let courses = [PlanCourse(id: id(3), hasDailyPractice: true, dueWords: 2),
                       PlanCourse(id: id(1), hasDailyPractice: true, newWords: 5),
                       PlanCourse(id: id(4), hasDailyPractice: true, dueWords: 9),
                       PlanCourse(id: id(2), hasDailyPractice: true, dueWords: 2)]
        XCTAssertEqual(plan(courses).blocks.map(\.courseID), [id(4), id(2), id(3), id(1)])
    }

    // MARK: step 4

    func testLessonCourseOrder() {
        let behind = Fixture.date(2026, 4, 20)
        let courses = [
            PlanCourse(id: id(1), lessons: [lesson(1, 1)], lastStudied: Fixture.date(2026, 4, 1)),
            PlanCourse(id: id(2), lessons: [lesson(2, 1)]),
            PlanCourse(id: id(3), lessons: [lesson(3, 1, resume: true)], lastStudied: Fixture.date(2026, 4, 10)),
            PlanCourse(id: id(4), lessons: [lesson(4, 1, resume: true)], lastStudied: Fixture.date(2026, 4, 14)),
            PlanCourse(id: id(5), lessons: [lesson(5, 200)], lastStudied: Fixture.date(2026, 4, 14), targetDate: behind),
            PlanCourse(id: id(6), lessons: [lesson(6, 1)], lastStudied: Fixture.date(2026, 4, 1)),
        ]
        let result = plan(courses.reversed(), minutes: 240)
        XCTAssertEqual(result.blocks.map(\.courseID), [id(4), id(3), id(5), id(2), id(1), id(6)])
    }

    func testResumeWithoutStudyDateGoesAfterDatedResumes() {
        let courses = [PlanCourse(id: id(1), lessons: [lesson(1, 1, resume: true)]),
                       PlanCourse(id: id(2), lessons: [lesson(2, 1, resume: true)], lastStudied: Fixture.date(2026, 3, 1))]
        XCTAssertEqual(plan(courses).blocks.map(\.courseID), [id(2), id(1)])
    }

    func testRoundRobinStopsAtSixCandidates() {
        let courses = [
            PlanCourse(id: id(1), lessons: (1...5).map { lesson(10 + $0, 1) }, lastStudied: Fixture.date(2026, 4, 1)),
            PlanCourse(id: id(2), lessons: (1...2).map { lesson(20 + $0, 1) }, lastStudied: Fixture.date(2026, 4, 2)),
            PlanCourse(id: id(3), lessons: (1...1).map { lesson(30 + $0, 1) }, lastStudied: Fixture.date(2026, 4, 3)),
        ]
        let result = plan(courses)
        let expected: [UUID] = [lesson(11, 1), lesson(21, 1), lesson(31, 1), lesson(12, 1), lesson(22, 1), lesson(13, 1)].map(\.id)
        XCTAssertEqual(result.blocks.compactMap(\.lessonID), expected)
        XCTAssertTrue(result.blocks.allSatisfy { !$0.optional })
        XCTAssertEqual(result.blocks.map(\.id), expected.map { "lesson-\($0.uuidString)" })
        XCTAssertTrue(result.blocks.allSatisfy { $0.count == 1 && $0.kind == .lesson })
    }

    func testLessonsFillTheRemainingTimeThenOneOptionalBlock() {
        let rows: [(lessons: [Int], studied: Double, optional: [Bool])] = [
            ([10, 10, 10, 10, 10], 0, [false, false, false, true]),
            ([10, 25, 5], 0, [false, true]),
            ([10, 20], 0, [false, false]),
            ([10, 10], 15 * 60, [false, true]),
        ]
        for (index, row) in rows.enumerated() {
            let course = PlanCourse(id: id(1), lessons: row.lessons.enumerated().map { lesson($0.offset, $0.element) })
            XCTAssertEqual(plan([course], studied: row.studied).blocks.map(\.optional), row.optional, "row \(index)")
        }
    }

    func testLessonTimeExcludesReviewAndPractice() {
        let course = PlanCourse(id: id(1), dueReviews: 9, hasDailyPractice: true, dueWords: 12,
                                lessons: [lesson(1, 10), lesson(2, 10), lesson(3, 3)])
        let result = plan([course])
        // review 6 minutes, practice ceil((240 + 120) / 60) = 6 minutes, 18 left for lessons.
        XCTAssertEqual(result.blocks.map(\.minutes), [6, 6, 10, 10])
        XCTAssertEqual(result.blocks.map(\.optional), [false, false, false, true])
        XCTAssertEqual(result.plannedMinutes, 22)
    }

    func testALessonLongerThanTheWholeBudgetIsStillPlannedOnce() {
        let course = PlanCourse(id: id(1), dueReviews: 40, lessons: [lesson(1, 90), lesson(2, 5)])
        let result = plan([course])
        XCTAssertEqual(result.blocks.map(\.kind), [.review, .lesson, .lesson])
        XCTAssertEqual(result.blocks.map(\.optional), [false, false, true])
        XCTAssertEqual(result.plannedMinutes, 102)
    }

    func testTwoActiveCoursesRotate() {
        let courses = [PlanCourse(id: id(1), lessons: [lesson(1, 10), lesson(2, 10)], lastStudied: Fixture.date(2026, 4, 14)),
                       PlanCourse(id: id(2), lessons: [lesson(3, 10)], lastStudied: Fixture.date(2026, 4, 12, 23))]
        let result = plan(courses)
        XCTAssertEqual(result.blocks.map(\.courseID), [id(2), id(1), id(1)])
        XCTAssertEqual(result.blocks.map(\.reason), [.rotation(daysSince: 3), .nextUp, .nextUp])
        XCTAssertEqual(result.blocks.map(\.optional), [false, false, false])
    }

    func testRotationNeedsTwoActiveCoursesAndTwoDays() {
        let alone = PlanCourse(id: id(1), lessons: [lesson(1, 10)], lastStudied: Fixture.date(2026, 4, 1))
        XCTAssertEqual(plan([alone]).blocks.map(\.reason), [.nextUp])
        let maintained = PlanCourse(id: id(2), status: .maintenance, dueReviews: 1)
        XCTAssertEqual(plan([alone, maintained]).blocks.last?.reason, .nextUp, "a maintenance course is not active")
        let yesterday = PlanCourse(id: id(3), lessons: [lesson(3, 10)], lastStudied: Fixture.date(2026, 4, 14, 1))
        let reasons = plan([alone, yesterday]).blocks.map(\.reason)
        XCTAssertEqual(reasons, [.rotation(daysSince: 14), .nextUp])
        let never = PlanCourse(id: id(4), lessons: [lesson(4, 10)])
        XCTAssertEqual(plan([never, yesterday]).blocks.map(\.reason), [.nextUp, .nextUp],
                       "a never-studied course has no days since and is next up")
    }

    func testRotationCountsCalendarDaysAcrossAMonthBoundary() {
        let courses = [PlanCourse(id: id(1), lessons: [lesson(1, 5)], lastStudied: Fixture.date(2026, 4, 29, 23)),
                       PlanCourse(id: id(2), lessons: [lesson(2, 5)], lastStudied: Fixture.date(2026, 5, 2, 8))]
        let result = plan(courses, at: Fixture.date(2026, 5, 2, 9))
        XCTAssertEqual(result.blocks.map(\.reason), [.rotation(daysSince: 3), .nextUp])
    }

    func testResumeLesson() {
        let courses = [PlanCourse(id: id(1), lessons: [lesson(1, 10)], lastStudied: Fixture.date(2026, 4, 1)),
                       PlanCourse(id: id(2), lessons: [lesson(2, 8, resume: true), lesson(3, 10)],
                                  lastStudied: Fixture.date(2026, 4, 14))]
        let result = plan(courses)
        XCTAssertEqual(result.blocks.compactMap(\.lessonID), [lesson(2, 8).id, lesson(1, 10).id, lesson(3, 10).id])
        XCTAssertEqual(result.blocks.map(\.reason), [.resume, .rotation(daysSince: 14), .nextUp])
    }

    func testCourseBehindItsTargetDate() {
        // One active course gets max(5, 30 × 0.6) = 18 minutes a day; 300 minutes need 17 days, finishing 1 May.
        let lessons = (1...10).map { lesson($0, 30) }
        let behind = PlanCourse(id: id(2), lessons: lessons, lastStudied: Fixture.date(2026, 4, 14),
                                targetDate: Fixture.date(2026, 4, 25))
        XCTAssertEqual(plan([behind]).blocks.first?.reason, .behindPace(days: 6))
        var onTrack = behind
        onTrack.targetDate = Fixture.date(2026, 5, 1)
        XCTAssertEqual(plan([onTrack]).blocks.first?.reason, .nextUp)
        let other = PlanCourse(id: id(1), lessons: [lesson(99, 5)])
        let both = plan([other, behind])
        XCTAssertEqual(both.blocks.first?.courseID, id(2), "behind pace comes before a never-studied course")
        // Two active courses: 9 minutes a day each, 34 days, finishing 18 May.
        XCTAssertEqual(both.blocks.first?.reason, .behindPace(days: 23))
    }

    func testPausedCourseIsLeftOut() {
        let paused = PlanCourse(id: id(1), status: .paused, dueReviews: 5, hasDailyPractice: true, dueWords: 5,
                                newWords: 5, lessons: [lesson(1, 5)])
        let active = PlanCourse(id: id(2), lessons: [lesson(2, 5)], lastStudied: Fixture.date(2026, 4, 1))
        let result = plan([paused, active])
        XCTAssertEqual(result.blocks.map(\.courseID), [id(2)])
        XCTAssertEqual(result.blocks.first?.reason, .nextUp, "a paused course does not count toward rotation")
    }

    func testMaintenanceCourseIsReviewedButGetsNoLessonsOrNewWords() {
        let course = PlanCourse(id: id(1), status: .maintenance, dueReviews: 4, hasDailyPractice: true, dueWords: 3,
                                newWords: 10, lessons: [lesson(1, 5)])
        let result = plan([course])
        XCTAssertEqual(result.blocks.map(\.kind), [.review, .dailyPractice])
        XCTAssertEqual(result.blocks[1].count, 3)
        XCTAssertEqual(result.blocks[1].minutes, 1)
        XCTAssertEqual(result.blocks[0].count, 4, "practice exists, so reviews are capped, but 4 fit")
    }

    // MARK: step 5

    func testGoalAlreadyMetMakesEveryBlockOptional() {
        let course = PlanCourse(id: id(1), dueReviews: 5, hasDailyPractice: true, dueWords: 4, lessons: [lesson(1, 10)])
        let result = plan([course], studied: 31 * 60)
        XCTAssertTrue(result.goalMet)
        XCTAssertEqual(result.blocks.map(\.kind), [.review, .dailyPractice, .lesson])
        XCTAssertTrue(result.blocks.allSatisfy(\.optional))
        XCTAssertEqual(result.plannedMinutes, 0)
    }

    func testRestDayMakesEveryBlockOptional() {
        let course = PlanCourse(id: id(1), dueReviews: 5, lessons: [lesson(1, 10)])
        let result = plan([course], weekdays: [2, 3, 5, 6])
        XCTAssertTrue(result.isRestDay)
        XCTAssertFalse(result.goalMet)
        XCTAssertEqual(result.blocks.count, 2)
        XCTAssertTrue(result.blocks.allSatisfy(\.optional))
        XCTAssertEqual(result.plannedMinutes, 0)
        XCTAssertFalse(plan([course], weekdays: [4]).isRestDay)
    }

    func testRestDayUsesTheWeekdayOfTheGivenCalendarZone() {
        // 03:00 UTC on Thursday is still Wednesday evening in New York.
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(secondsFromGMT: 0) ?? utc.timeZone
        let moment = utc.date(from: DateComponents(year: 2026, month: 4, day: 16, hour: 3)) ?? now
        let settings = PlanSettings(studyWeekdays: [4])
        XCTAssertFalse(DailyPlanner.plan(courses: [], settings: settings, studiedSeconds: 0, now: moment, calendar: calendar).isRestDay)
        XCTAssertTrue(DailyPlanner.plan(courses: [], settings: settings, studiedSeconds: 0, now: moment, calendar: utc).isRestDay)
    }

    // MARK: step 6 and stability

    func testPlannedMinutesSumNonOptionalBlocks() {
        let course = PlanCourse(id: id(1), dueReviews: 3, lessons: [lesson(1, 20), lesson(2, 20)])
        let result = plan([course])
        XCTAssertEqual(result.blocks.map(\.minutes), [2, 20, 20])
        XCTAssertEqual(result.blocks.map(\.optional), [false, false, true])
        XCTAssertEqual(result.plannedMinutes, 22)
    }

    func testSameInputsInAnyOrderGiveTheSamePlan() {
        let courses = [
            PlanCourse(id: id(1), dueReviews: 2, hasDailyPractice: true, dueWords: 3, lessons: [lesson(1, 5), lesson(2, 5)]),
            PlanCourse(id: id(2), lessons: [lesson(3, 5)]),
            PlanCourse(id: id(3), lessons: [lesson(4, 5)]),
            PlanCourse(id: id(4), hasDailyPractice: true, dueWords: 3, lessons: [lesson(5, 5)], lastStudied: now),
        ]
        let reference = plan(courses)
        XCTAssertEqual(reference.blocks.compactMap(\.courseID), [id(1), id(4), id(1), id(2), id(3), id(4), id(1)])
        for shift in 1..<courses.count {
            let rotated = Array(courses[shift...] + courses[..<shift])
            XCTAssertEqual(plan(rotated), reference, "rotation \(shift)")
        }
        XCTAssertEqual(plan(courses.reversed()), reference)
    }
}
