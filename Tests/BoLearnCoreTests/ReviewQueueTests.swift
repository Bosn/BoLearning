import XCTest
@testable import BoLearnCore

final class ReviewQueueTests: XCTestCase {
    let calendar = Fixture.calendar
    let now = Fixture.date(2026, 4, 15, 10)

    private func id(_ n: Int) -> UUID { UUID(uuidString: String(format: "00000000-0000-0000-0000-%012d", n)) ?? UUID() }

    private func state(due: Date, last: Date, repair: Bool = false) -> ReviewState {
        ReviewState(stage: repair ? 0 : 1, due: due, lastReviewed: last, repetitions: 2, lapses: 0, needsRepair: repair)
    }

    func testRepairsComeFirstOldestMissThenMostOverdue() {
        let states: [ReviewState] = [
            state(due: Fixture.day(2026, 4, 14), last: Fixture.date(2026, 4, 11)),               // due, 1 day overdue
            state(due: Fixture.day(2026, 4, 16), last: Fixture.date(2026, 4, 14, 9), repair: true), // newer miss
            state(due: Fixture.day(2026, 4, 20), last: Fixture.date(2026, 4, 13)),               // not due
            state(due: Fixture.day(2026, 4, 10), last: Fixture.date(2026, 4, 7)),                // 5 days overdue
            state(due: Fixture.day(2026, 4, 13), last: Fixture.date(2026, 4, 12, 9), repair: true), // older miss
            state(due: Fixture.day(2026, 4, 15), last: Fixture.date(2026, 4, 12)),               // due today
        ]
        XCTAssertEqual(ReviewQueue.order(states, at: now, calendar: calendar), [4, 1, 3, 0, 5])
    }

    func testOrderKeepsInputOrderForTies() {
        let day = Fixture.day(2026, 4, 12)
        let states = [state(due: day, last: Fixture.date(2026, 4, 9)), state(due: day, last: Fixture.date(2026, 4, 9))]
        XCTAssertEqual(ReviewQueue.order(states, at: now, calendar: calendar), [0, 1])
        XCTAssertEqual(ReviewQueue.order([], at: now, calendar: calendar), [])
    }

    func testVariantPrefersMissedThenLeastRecentlyAnswered() {
        let early = Fixture.date(2026, 4, 1)
        let late = Fixture.date(2026, 4, 10)
        XCTAssertNil(ReviewQueue.variant([]))
        XCTAssertEqual(ReviewQueue.variant([ReviewVariant(id: id(1), lastAnswered: early),
                                            ReviewVariant(id: id(2), lastAnswered: late, lastMissed: true)]), id(2))
        XCTAssertEqual(ReviewQueue.variant([ReviewVariant(id: id(1), lastAnswered: late),
                                            ReviewVariant(id: id(2), lastAnswered: early),
                                            ReviewVariant(id: id(3))]), id(3))
        XCTAssertEqual(ReviewQueue.variant([ReviewVariant(id: id(1), lastAnswered: late),
                                            ReviewVariant(id: id(2), lastAnswered: early)]), id(2))
        XCTAssertEqual(ReviewQueue.variant([ReviewVariant(id: id(1), lastAnswered: late, lastMissed: true),
                                            ReviewVariant(id: id(2), lastAnswered: early, lastMissed: true),
                                            ReviewVariant(id: id(3))]), id(2))
        XCTAssertEqual(ReviewQueue.variant([ReviewVariant(id: id(1)), ReviewVariant(id: id(2))]), id(1))
    }

    func testDueDateIsTodayWhileRepairing() {
        let repairing = state(due: Fixture.day(2026, 4, 16), last: Fixture.date(2026, 4, 15, 8), repair: true)
        XCTAssertEqual(ReviewQueue.dueDate(repairing, at: now, calendar: calendar), Fixture.day(2026, 4, 15))
        let scheduled = state(due: Fixture.date(2026, 4, 18, 3), last: Fixture.date(2026, 4, 11))
        XCTAssertEqual(ReviewQueue.dueDate(scheduled, at: now, calendar: calendar), Fixture.day(2026, 4, 18))
    }

    func testSessionTakesThePlannedCountOrAtMostThirty() {
        XCTAssertEqual(ReviewQueue.sessionSize(planned: 18, due: 300), 18)
        XCTAssertEqual(ReviewQueue.sessionSize(planned: nil, due: 300), 30)
        XCTAssertEqual(ReviewQueue.sessionSize(planned: nil, due: 7), 7)
        XCTAssertEqual(ReviewQueue.sessionSize(planned: 40, due: 12), 12)
        XCTAssertEqual(ReviewQueue.sessionSize(planned: nil, due: 0), 0)
    }

    func testMemoryCountsSubscript() {
        var counts = MemoryCounts()
        counts[.learning] += 2
        counts[.mastered] = 1
        XCTAssertEqual(counts, MemoryCounts(new: 0, learning: 2, reviewing: 0, mastered: 1))
        XCTAssertEqual(counts.total, 3)
        XCTAssertEqual(counts[.learning], 2)
    }
}

final class CoursePlanTests: XCTestCase {
    let calendar = Fixture.calendar

    func testPlanDecodesLenientlyAndOmitsMissingDate() throws {
        let decoder = JSONDecoder()
        XCTAssertEqual(try decoder.decode(CoursePlan.self, from: Data("{}".utf8)), CoursePlan())
        XCTAssertEqual(try decoder.decode(CoursePlan.self, from: Data(#"{"status":"archived"}"#.utf8)), CoursePlan())
        XCTAssertEqual(try decoder.decode(CoursePlan.self, from: Data(#"{"status":"paused"}"#.utf8)).status, .paused)
        let encoded = String(decoding: try JSONEncoder().encode(CoursePlan(status: .maintenance)), as: UTF8.self)
        XCTAssertEqual(encoded, #"{"status":"maintenance"}"#)
        let dated = CoursePlan(status: .active, targetDate: Fixture.day(2026, 6, 1))
        XCTAssertEqual(try decoder.decode(CoursePlan.self, from: try JSONEncoder().encode(dated)), dated)
    }

    func testLessonMinutesFollowReadingAndPractice() {
        XCTAssertEqual(LessonTime.remainingMinutes(estimated: nil, read: false, unpassedFraction: 1, complete: false), 20)
        XCTAssertEqual(LessonTime.remainingMinutes(estimated: 20, read: true, unpassedFraction: 1, complete: false), 9)
        XCTAssertEqual(LessonTime.remainingMinutes(estimated: 20, read: true, unpassedFraction: 0.5, complete: false), 5)
        XCTAssertEqual(LessonTime.remainingMinutes(estimated: 40, read: false, unpassedFraction: 0.25, complete: false), 27)
        XCTAssertEqual(LessonTime.remainingMinutes(estimated: 20, read: true, unpassedFraction: 0, complete: false), 1)
        XCTAssertEqual(LessonTime.remainingMinutes(estimated: 20, read: false, unpassedFraction: .nan, complete: false), 20)
        XCTAssertEqual(LessonTime.remainingMinutes(estimated: 20, read: false, unpassedFraction: 1, complete: true), 0)
    }

    func testStudyTimeMergesOverlapsAndSplitsAtMidnight() {
        let intervals = [
            DateInterval(start: Fixture.date(2026, 4, 14, 23, 50), end: Fixture.date(2026, 4, 15, 0, 10)),
            DateInterval(start: Fixture.date(2026, 4, 15, 0, 0), end: Fixture.date(2026, 4, 15, 0, 5)),
            DateInterval(start: Fixture.date(2026, 4, 15, 9), end: Fixture.date(2026, 4, 15, 9, 0) + 30),
        ]
        let totals = StudyTime.secondsByDay(intervals, calendar: calendar)
        XCTAssertEqual(totals[Fixture.day(2026, 4, 14)], 600)
        XCTAssertEqual(totals[Fixture.day(2026, 4, 15)], 630)
        let series = StudyTime.series(totals, days: 3, now: Fixture.date(2026, 4, 15, 20), calendar: calendar)
        XCTAssertEqual(series.map(\.day), [Fixture.day(2026, 4, 13), Fixture.day(2026, 4, 14), Fixture.day(2026, 4, 15)])
        XCTAssertEqual(series.map(\.seconds), [0, 600, 630])
        XCTAssertEqual(StudyTime.series(totals, days: 0, now: Fixture.date(2026, 4, 15), calendar: calendar), [])
    }

    func testStudyDaysNeedAMinuteOrAnAnswer() {
        let totals: [Date: Double] = [Fixture.day(2026, 4, 13): 59, Fixture.day(2026, 4, 14): 60]
        let days = StudyTime.studyDays(secondsByDay: totals, answerDates: [Fixture.date(2026, 4, 12, 18), Fixture.date(2026, 4, 14, 8)],
                                       calendar: calendar)
        XCTAssertEqual(days, [Fixture.day(2026, 4, 12), Fixture.day(2026, 4, 14)])
    }
}
