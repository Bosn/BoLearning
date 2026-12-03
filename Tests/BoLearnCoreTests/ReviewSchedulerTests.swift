import XCTest
@testable import BoLearnCore

/// Fixed Gregorian calendar in a zone with daylight saving (2026: spring forward March 8, fall back November 1).
enum Fixture {
    static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/New_York") ?? TimeZone(secondsFromGMT: -5 * 3600)!
        calendar.firstWeekday = 1
        return calendar
    }()

    static var mondayCalendar: Calendar {
        var calendar = Fixture.calendar
        calendar.firstWeekday = 2
        return calendar
    }

    static func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 12, _ minute: Int = 0) -> Date {
        let components = DateComponents(year: year, month: month, day: day, hour: hour, minute: minute)
        guard let date = calendar.date(from: components) else {
            XCTFail("invalid fixture date")
            return Date(timeIntervalSince1970: 0)
        }
        return date
    }

    static func day(_ year: Int, _ month: Int, _ day: Int) -> Date { date(year, month, day, 0) }
}

final class ReviewSchedulerTests: XCTestCase {
    let calendar = Fixture.calendar
    let ladder = ReviewLadder.knowledge

    private func state(stage: Int, due: Date, last: Date, repetitions: Int = 3, lapses: Int = 0,
                       needsRepair: Bool = false) -> ReviewState {
        ReviewState(stage: stage, due: due, lastReviewed: last, repetitions: repetitions, lapses: lapses, needsRepair: needsRepair)
    }

    // MARK: advance, one test per table row

    func testAdvanceTable() {
        struct Row {
            var name: String
            var previous: ReviewState?
            var attempt: ReviewAttempt
            var stage: Int
            var due: Date
            var lapses: Int
            var needsRepair: Bool
        }
        let mid = Fixture.date(2026, 4, 10, 15)
        let stage2 = state(stage: 2, due: Fixture.day(2026, 4, 10), last: Fixture.date(2026, 4, 3, 9))
        let repairing = state(stage: 0, due: Fixture.day(2026, 4, 10), last: Fixture.date(2026, 4, 9, 9), lapses: 1,
                              needsRepair: true)
        let rows: [Row] = [
            Row(name: "no state, independent", previous: nil,
                attempt: ReviewAttempt(date: mid, correct: true, assisted: false),
                stage: 0, due: Fixture.day(2026, 4, 11), lapses: 0, needsRepair: false),
            Row(name: "no state, wrong", previous: nil,
                attempt: ReviewAttempt(date: mid, correct: false, assisted: false),
                stage: 0, due: Fixture.day(2026, 4, 11), lapses: 0, needsRepair: true),
            Row(name: "no state, assisted", previous: nil,
                attempt: ReviewAttempt(date: mid, correct: true, assisted: true),
                stage: 0, due: Fixture.day(2026, 4, 11), lapses: 0, needsRepair: true),
            Row(name: "wrong from stage 2 lapses", previous: stage2,
                attempt: ReviewAttempt(date: mid, correct: false, assisted: false),
                stage: 0, due: Fixture.day(2026, 4, 11), lapses: 1, needsRepair: true),
            Row(name: "assisted from stage 2 lapses", previous: stage2,
                attempt: ReviewAttempt(date: mid, correct: true, assisted: true),
                stage: 0, due: Fixture.day(2026, 4, 11), lapses: 1, needsRepair: true),
            Row(name: "wrong from stage 0 does not lapse",
                previous: state(stage: 0, due: Fixture.day(2026, 4, 11), last: Fixture.date(2026, 4, 10, 8)),
                attempt: ReviewAttempt(date: mid, correct: false, assisted: false),
                stage: 0, due: Fixture.day(2026, 4, 11), lapses: 0, needsRepair: true),
            Row(name: "wrong while repairing does not lapse again", previous: repairing,
                attempt: ReviewAttempt(date: mid, correct: false, assisted: false),
                stage: 0, due: Fixture.day(2026, 4, 11), lapses: 1, needsRepair: true),
            Row(name: "independent repair restarts the ladder", previous: repairing,
                attempt: ReviewAttempt(date: mid, correct: true, assisted: false),
                stage: 0, due: Fixture.day(2026, 4, 11), lapses: 1, needsRepair: false),
            Row(name: "independent same day is unchanged",
                previous: state(stage: 1, due: Fixture.day(2026, 4, 13), last: Fixture.date(2026, 4, 10, 8)),
                attempt: ReviewAttempt(date: mid, correct: true, assisted: false),
                stage: 1, due: Fixture.day(2026, 4, 13), lapses: 0, needsRepair: false),
            Row(name: "independent early practice is unchanged",
                previous: state(stage: 2, due: Fixture.day(2026, 4, 14), last: Fixture.date(2026, 4, 7, 8)),
                attempt: ReviewAttempt(date: mid, correct: true, assisted: false),
                stage: 2, due: Fixture.day(2026, 4, 14), lapses: 0, needsRepair: false),
            Row(name: "independent on the due day advances", previous: stage2,
                attempt: ReviewAttempt(date: mid, correct: true, assisted: false),
                stage: 3, due: Fixture.day(2026, 4, 24), lapses: 0, needsRepair: false),
            Row(name: "independent overdue advances from the attempt day",
                previous: state(stage: 2, due: Fixture.day(2026, 4, 1), last: Fixture.date(2026, 3, 25)),
                attempt: ReviewAttempt(date: mid, correct: true, assisted: false),
                stage: 3, due: Fixture.day(2026, 4, 24), lapses: 0, needsRepair: false),
            Row(name: "independent at the last stage stays at the last stage",
                previous: state(stage: 6, due: Fixture.day(2026, 4, 10), last: Fixture.date(2025, 12, 11)),
                attempt: ReviewAttempt(date: mid, correct: true, assisted: false),
                stage: 6, due: Fixture.day(2026, 8, 8), lapses: 0, needsRepair: false),
        ]
        for row in rows {
            let result = ReviewScheduler.advance(row.previous, with: row.attempt, ladder: ladder, calendar: calendar)
            XCTAssertEqual(result.stage, row.stage, row.name)
            XCTAssertEqual(result.due, row.due, row.name)
            XCTAssertEqual(result.lapses, row.lapses, row.name)
            XCTAssertEqual(result.needsRepair, row.needsRepair, row.name)
            XCTAssertEqual(result.lastReviewed, row.attempt.date, row.name)
            XCTAssertEqual(result.repetitions, (row.previous?.repetitions ?? 0) + 1, row.name)
        }
    }

    func testStageBeyondLadderIsClampedBeforeAdvancing() {
        let broken = state(stage: 40, due: Fixture.day(2026, 4, 10), last: Fixture.date(2026, 1, 1))
        let attempt = ReviewAttempt(date: Fixture.date(2026, 4, 10), correct: true, assisted: false)
        let result = ReviewScheduler.advance(broken, with: attempt, ladder: .vocabulary, calendar: calendar)
        XCTAssertEqual(result.stage, 4)
        XCTAssertEqual(result.due, Fixture.day(2026, 5, 10))
        let early = ReviewScheduler.advance(broken, with: ReviewAttempt(date: Fixture.date(2026, 4, 9), correct: true,
                                                                        assisted: false), ladder: .vocabulary, calendar: calendar)
        XCTAssertEqual(early.stage, 4)
        XCTAssertEqual(ReviewScheduler.level(broken, ladder: .vocabulary), .mastered)
    }

    func testNegativeStageIsClampedToZero() {
        let broken = state(stage: -3, due: Fixture.day(2026, 4, 10), last: Fixture.date(2026, 4, 9))
        let attempt = ReviewAttempt(date: Fixture.date(2026, 4, 10), correct: true, assisted: false)
        XCTAssertEqual(ReviewScheduler.advance(broken, with: attempt, ladder: ladder, calendar: calendar).stage, 1)
    }

    func testAttemptDatedBeforeLastReviewLeavesScheduleUnchanged() {
        let current = state(stage: 2, due: Fixture.day(2026, 4, 17), last: Fixture.date(2026, 4, 10))
        let attempt = ReviewAttempt(date: Fixture.date(2026, 4, 5), correct: true, assisted: false)
        let result = ReviewScheduler.advance(current, with: attempt, ladder: ladder, calendar: calendar)
        XCTAssertEqual(result.stage, 2)
        XCTAssertEqual(result.due, Fixture.day(2026, 4, 17))
        XCTAssertEqual(result.repetitions, 4)
    }

    func testLadderInitDropsInvalidIntervalsAndSorts() {
        XCTAssertEqual(ReviewLadder(intervals: []).intervals, [1])
        XCTAssertEqual(ReviewLadder(intervals: [0, -2]).intervals, [1])
        XCTAssertEqual(ReviewLadder(intervals: [7, 1, 3]).intervals, [1, 3, 7])
        XCTAssertEqual(ReviewLadder.vocabulary.intervals, [1, 3, 7, 14, 30])
        XCTAssertEqual(ReviewLadder.knowledge.intervals, [1, 3, 7, 14, 30, 60, 120])
    }

    // MARK: state(after:)

    func testFoldWalksTheWholeVocabularyLadder() {
        let days: [Date] = [Fixture.date(2026, 1, 1), Fixture.date(2026, 1, 2), Fixture.date(2026, 1, 5),
                            Fixture.date(2026, 1, 12), Fixture.date(2026, 1, 26), Fixture.date(2026, 2, 25)]
        let attempts = days.map { ReviewAttempt(date: $0, correct: true, assisted: false) }
        let result = ReviewScheduler.state(after: attempts.reversed(), ladder: .vocabulary, calendar: calendar)
        XCTAssertEqual(result?.stage, 4)
        XCTAssertEqual(result?.due, Fixture.day(2026, 3, 27))
        XCTAssertEqual(result?.repetitions, 6)
        XCTAssertEqual(result?.lastReviewed, Fixture.date(2026, 2, 25))
    }

    func testFoldEmptyIsNil() {
        XCTAssertNil(ReviewScheduler.state(after: [], ladder: ladder, calendar: calendar))
    }

    func testFoldTiesKeepInputOrder() {
        let moment = Fixture.date(2026, 4, 10)
        let wrongThenRight = [ReviewAttempt(date: moment, correct: false, assisted: false),
                              ReviewAttempt(date: moment, correct: true, assisted: false)]
        let rightThenWrong = Array(wrongThenRight.reversed())
        XCTAssertEqual(ReviewScheduler.state(after: wrongThenRight, ladder: ladder, calendar: calendar)?.needsRepair, false)
        XCTAssertEqual(ReviewScheduler.state(after: rightThenWrong, ladder: ladder, calendar: calendar)?.needsRepair, true)
    }

    func testSameDayRetryRepairsButDoesNotAdvanceTwice() {
        let attempts = [ReviewAttempt(date: Fixture.date(2026, 4, 10, 9), correct: false, assisted: false),
                        ReviewAttempt(date: Fixture.date(2026, 4, 10, 10), correct: true, assisted: false),
                        ReviewAttempt(date: Fixture.date(2026, 4, 10, 11), correct: true, assisted: false)]
        let result = ReviewScheduler.state(after: attempts, ladder: ladder, calendar: calendar)
        XCTAssertEqual(result?.stage, 0)
        XCTAssertEqual(result?.due, Fixture.day(2026, 4, 11))
        XCTAssertEqual(result?.needsRepair, false)
    }

    // MARK: due dates across boundaries

    func testDueDateAcrossSpringForwardIsMidnight() {
        let result = ReviewScheduler.advance(state(stage: 1, due: Fixture.day(2026, 3, 6), last: Fixture.date(2026, 3, 3)),
                                             with: ReviewAttempt(date: Fixture.date(2026, 3, 6, 23, 30), correct: true,
                                                                 assisted: false),
                                             ladder: ladder, calendar: calendar)
        XCTAssertEqual(result.due, Fixture.day(2026, 3, 13))
        XCTAssertEqual(calendar.component(.hour, from: result.due), 0)
    }

    func testDueDateAcrossMonthBoundary() {
        let result = ReviewScheduler.advance(nil, with: ReviewAttempt(date: Fixture.date(2026, 1, 31, 22), correct: true,
                                                                      assisted: false), ladder: ladder, calendar: calendar)
        XCTAssertEqual(result.due, Fixture.day(2026, 2, 1))
    }

    // MARK: isDue

    func testIsDue() {
        let due = Fixture.day(2026, 4, 12)
        let scheduled = state(stage: 1, due: due, last: Fixture.date(2026, 4, 9))
        XCTAssertFalse(ReviewScheduler.isDue(scheduled, at: Fixture.date(2026, 4, 11, 23, 59), calendar: calendar))
        XCTAssertTrue(ReviewScheduler.isDue(scheduled, at: Fixture.date(2026, 4, 12, 0, 1), calendar: calendar))
        XCTAssertTrue(ReviewScheduler.isDue(scheduled, at: Fixture.date(2026, 5, 1), calendar: calendar))
        var repair = scheduled
        repair.needsRepair = true
        XCTAssertTrue(ReviewScheduler.isDue(repair, at: Fixture.date(2026, 4, 9, 13), calendar: calendar))
    }

    // MARK: level

    func testLevelTable() {
        let base = state(stage: 0, due: Fixture.day(2026, 4, 12), last: Fixture.date(2026, 4, 9))
        let rows: [(ReviewState?, ReviewLadder, MemoryLevel)] = [
            (nil, ladder, .new),
            (base, ladder, .reviewing),
            ({ var s = base; s.needsRepair = true; return s }(), ladder, .learning),
            ({ var s = base; s.stage = 3; return s }(), ladder, .reviewing),
            ({ var s = base; s.stage = 4; return s }(), ladder, .mastered),
            ({ var s = base; s.stage = 4; s.needsRepair = true; return s }(), ladder, .learning),
            ({ var s = base; s.stage = 4; return s }(), .vocabulary, .mastered),
            ({ var s = base; s.stage = 9; return s }(), .vocabulary, .mastered),
        ]
        for (index, row) in rows.enumerated() {
            XCTAssertEqual(ReviewScheduler.level(row.0, ladder: row.1), row.2, "row \(index)")
        }
    }

    // MARK: retention

    func testRetentionCurve() {
        let last = Fixture.date(2026, 4, 10, 12)
        let scheduled = state(stage: 2, due: Fixture.day(2026, 4, 17), last: last)
        XCTAssertEqual(ReviewScheduler.retention(scheduled, at: last, ladder: ladder, calendar: calendar), 1, accuracy: 1e-9)
        XCTAssertEqual(ReviewScheduler.retention(scheduled, at: Fixture.date(2026, 4, 17, 12), ladder: ladder,
                                                 calendar: calendar), 0.9, accuracy: 1e-9)
        XCTAssertEqual(ReviewScheduler.retention(scheduled, at: Fixture.date(2026, 4, 24, 12), ladder: ladder,
                                                 calendar: calendar), 0.81, accuracy: 1e-9)
        XCTAssertEqual(ReviewScheduler.retention(scheduled, at: Fixture.date(2026, 4, 11, 0), ladder: ladder,
                                                 calendar: calendar), pow(0.9, 0.5 / 7), accuracy: 1e-9)
        XCTAssertEqual(ReviewScheduler.retention(scheduled, at: Fixture.date(2026, 4, 1), ladder: ladder,
                                                 calendar: calendar), 1, accuracy: 1e-9, "a moment before the review clamps to 1")
    }

    func testRetentionCountsADaylightSavingDayAsOneDay() {
        let last = Fixture.date(2026, 3, 7, 12)
        let scheduled = state(stage: 0, due: Fixture.day(2026, 3, 8), last: last)
        let next = Fixture.date(2026, 3, 8, 12)
        XCTAssertEqual(next.timeIntervalSince(last), 23 * 3600)
        XCTAssertEqual(ReviewScheduler.retention(scheduled, at: next, ladder: ladder, calendar: calendar), 0.9, accuracy: 1e-9)
        let autumn = state(stage: 0, due: Fixture.day(2026, 11, 1), last: Fixture.date(2026, 10, 31, 12))
        let afterFallBack = Fixture.date(2026, 11, 1, 12)
        XCTAssertEqual(afterFallBack.timeIntervalSince(autumn.lastReviewed), 25 * 3600)
        XCTAssertEqual(ReviewScheduler.retention(autumn, at: afterFallBack, ladder: ladder, calendar: calendar), 0.9,
                       accuracy: 1e-9)
    }

    func testRetentionWhileRepairingIsAtMostHalf() {
        let last = Fixture.date(2026, 4, 10, 12)
        let repair = state(stage: 0, due: Fixture.day(2026, 4, 11), last: last, needsRepair: true)
        XCTAssertEqual(ReviewScheduler.retention(repair, at: last, ladder: ladder, calendar: calendar), 0.5, accuracy: 1e-9)
        let later = ReviewScheduler.retention(repair, at: Fixture.date(2026, 4, 20), ladder: ladder, calendar: calendar)
        XCTAssertLessThan(later, 0.5)
        XCTAssertGreaterThanOrEqual(later, 0)
    }

    // MARK: forecast

    func testForecast() {
        let now = Fixture.date(2026, 4, 30, 18)
        let dates: [Date] = [Fixture.day(2026, 4, 1), Fixture.day(2026, 4, 30), Fixture.date(2026, 4, 30, 23),
                             Fixture.day(2026, 5, 1), Fixture.day(2026, 5, 3), Fixture.day(2026, 5, 4)]
        XCTAssertEqual(ReviewScheduler.forecast(dueDates: dates, days: 4, from: now, calendar: calendar), [3, 1, 0, 1])
        XCTAssertEqual(ReviewScheduler.forecast(dueDates: dates, days: 0, from: now, calendar: calendar), [])
        XCTAssertEqual(ReviewScheduler.forecast(dueDates: dates, days: -2, from: now, calendar: calendar), [])
        XCTAssertEqual(ReviewScheduler.forecast(dueDates: [], days: 2, from: now, calendar: calendar), [0, 0])
    }

    func testForecastAcrossFallBack() {
        let now = Fixture.date(2026, 10, 31, 20)
        let dates: [Date] = [Fixture.day(2026, 11, 1), Fixture.day(2026, 11, 2), Fixture.date(2026, 11, 2, 23, 30)]
        XCTAssertEqual(ReviewScheduler.forecast(dueDates: dates, days: 3, from: now, calendar: calendar), [0, 1, 2])
    }
}
