import XCTest
@testable import BoLearnCore

final class PaceTests: XCTestCase {
    let calendar = Fixture.calendar
    let weekdays: Set<Int> = [2, 3, 4, 5, 6]
    /// Wednesday, 15 April 2026.
    let now = Fixture.date(2026, 4, 15, 20)

    private func estimate(_ remaining: Int, perDay: Int, weekdays: Set<Int>? = nil, target: Date? = nil,
                          at date: Date? = nil) -> PaceEstimate {
        Pace.estimate(remainingMinutes: remaining, minutesPerStudyDay: perDay,
                      settings: PlanSettings(studyWeekdays: weekdays ?? self.weekdays), targetDate: target, now: date ?? now,
                      calendar: calendar)
    }

    func testLearningMinutesPerStudyDayTable() {
        let rows: [(minutes: Int, courses: Int, expected: Int)] = [
            (30, 1, 18), (30, 2, 9), (30, 3, 6), (30, 4, 5), (30, 0, 18), (5, 1, 5), (60, 2, 18), (240, 1, 144), (25, 1, 15),
        ]
        for row in rows {
            let settings = PlanSettings(dailyMinutes: row.minutes)
            XCTAssertEqual(Pace.learningMinutesPerStudyDay(settings: settings, activeCourses: row.courses), row.expected,
                           "\(row.minutes) minutes, \(row.courses) courses")
        }
    }

    func testNothingRemaining() {
        XCTAssertEqual(estimate(0, perDay: 10), PaceEstimate(finish: nil, daysBehind: 0, requiredMinutesPerStudyDay: nil))
        XCTAssertEqual(estimate(0, perDay: 10, target: Fixture.date(2026, 5, 1)),
                       PaceEstimate(finish: nil, daysBehind: 0, requiredMinutesPerStudyDay: 0))
    }

    func testFinishCountsStudyDaysFromToday() {
        let rows: [(remaining: Int, perDay: Int, finish: Date)] = [
            (1, 20, Fixture.day(2026, 4, 15)),
            (20, 20, Fixture.day(2026, 4, 15)),
            (21, 20, Fixture.day(2026, 4, 16)),
            (100, 20, Fixture.day(2026, 4, 21)),
            (101, 20, Fixture.day(2026, 4, 22)),
            (200, 20, Fixture.day(2026, 4, 28)),
        ]
        for row in rows {
            let result = estimate(row.remaining, perDay: row.perDay)
            XCTAssertEqual(result.finish, row.finish, "\(row.remaining) minutes")
            XCTAssertEqual(result.daysBehind, 0)
            XCTAssertNil(result.requiredMinutesPerStudyDay)
        }
    }

    func testTodayIsSkippedWhenItIsARestDay() {
        let saturday = Fixture.date(2026, 4, 18, 9)
        XCTAssertEqual(estimate(10, perDay: 20, at: saturday).finish, Fixture.day(2026, 4, 20))
    }

    func testNoStudyDaySetHasNoFinish() {
        let result = estimate(100, perDay: 20, weekdays: [], target: Fixture.date(2026, 4, 20))
        XCTAssertNil(result.finish)
        XCTAssertEqual(result.daysBehind, 0, "without a projection there is nothing to be behind")
        XCTAssertEqual(result.requiredMinutesPerStudyDay, 100, "no study day before the target leaves everything for today")
    }

    func testZeroMinutesPerDayIsTreatedAsOne() {
        XCTAssertEqual(estimate(3, perDay: 0).finish, Fixture.day(2026, 4, 17))
    }

    func testTargetTable() {
        let rows: [(target: Date, behind: Int, required: Int)] = [
            (Fixture.date(2026, 4, 21, 8), 0, 20),
            (Fixture.date(2026, 4, 20), 1, 25),
            (Fixture.date(2026, 4, 18), 3, 34),
            (Fixture.date(2026, 4, 15, 1), 6, 100),
            (Fixture.date(2026, 4, 1), 20, 100),
            (Fixture.date(2026, 6, 30), 0, 2),
        ]
        for row in rows {
            let result = estimate(100, perDay: 20, target: row.target)
            XCTAssertEqual(result.finish, Fixture.day(2026, 4, 21))
            XCTAssertEqual(result.daysBehind, row.behind, "\(row.target)")
            XCTAssertEqual(result.requiredMinutesPerStudyDay, row.required, "\(row.target)")
        }
    }

    func testAcrossSpringForwardAndAMonthBoundary() {
        let everyDay: Set<Int> = [1, 2, 3, 4, 5, 6, 7]
        let spring = estimate(50, perDay: 10, weekdays: everyDay, target: Fixture.date(2026, 3, 9),
                              at: Fixture.date(2026, 3, 6, 23))
        XCTAssertEqual(spring.finish, Fixture.day(2026, 3, 10))
        XCTAssertEqual(spring.daysBehind, 1)
        XCTAssertEqual(spring.requiredMinutesPerStudyDay, 13)
        let month = estimate(30, perDay: 10, weekdays: everyDay, at: Fixture.date(2026, 1, 30))
        XCTAssertEqual(month.finish, Fixture.day(2026, 2, 1))
        let fall = estimate(30, perDay: 10, weekdays: everyDay, at: Fixture.date(2026, 10, 31, 23, 30))
        XCTAssertEqual(fall.finish, Fixture.day(2026, 11, 2))
    }

    func testLongHorizonMatchesDayByDayCounting() {
        let patterns: [Set<Int>] = [[1, 2, 3, 4, 5, 6, 7], [2, 4, 6], [1], [1, 7]]
        for pattern in patterns {
            var day = Fixture.day(2026, 4, 15)
            var counted = 0
            var expected: [Int: Date] = [:]
            while counted < 400 {
                if pattern.contains(calendar.component(.weekday, from: day)) {
                    counted += 1
                    expected[counted] = day
                }
                day = calendar.date(byAdding: .day, value: 1, to: day).map { calendar.startOfDay(for: $0) } ?? day
            }
            for n in [1, 2, 3, 7, 8, 50, 399, 400] {
                XCTAssertEqual(estimate(n, perDay: 1, weekdays: pattern).finish, expected[n], "\(pattern) n=\(n)")
            }
        }
    }

    func testVeryLargeRemainderStaysCheap() {
        let result = estimate(1_000_000, perDay: 5, weekdays: [1, 2, 3, 4, 5, 6, 7])
        let expected = calendar.date(byAdding: .day, value: 199_999, to: Fixture.day(2026, 4, 15))
        XCTAssertEqual(result.finish, expected)
    }
}
