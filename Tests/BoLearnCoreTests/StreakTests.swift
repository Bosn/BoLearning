import XCTest
@testable import BoLearnCore

final class StreakTests: XCTestCase {
    let calendar = Fixture.calendar
    let weekdays: Set<Int> = [2, 3, 4, 5, 6]
    /// Wednesday, 15 April 2026.
    let now = Fixture.date(2026, 4, 15, 21)

    private func summary(_ days: [Date], weekdays: Set<Int> = [1, 2, 3, 4, 5, 6, 7], at date: Date? = nil,
                         calendar: Calendar? = nil) -> StreakSummary {
        Streak.summarize(studyDays: days, settings: PlanSettings(studyWeekdays: weekdays), now: date ?? now,
                         calendar: calendar ?? self.calendar)
    }

    private func april(_ days: [Int], hour: Int = 9) -> [Date] { days.map { Fixture.date(2026, 4, $0, hour) } }

    func testEmptyHistory() {
        XCTAssertEqual(summary([]), StreakSummary(current: 0, longest: 0, studiedToday: false,
                                                  week: Array(repeating: false, count: 7)))
    }

    func testStreakTable() {
        let rows: [(name: String, days: [Date], weekdays: Set<Int>, current: Int, longest: Int, today: Bool)] = [
            ("every day through today", april([12, 13, 14, 15]), [1, 2, 3, 4, 5, 6, 7], 4, 4, true),
            ("today not studied yet keeps yesterday's streak", april([12, 13, 14]), [1, 2, 3, 4, 5, 6, 7], 3, 3, false),
            ("a missed planned day breaks", april([10, 12, 13]), [1, 2, 3, 4, 5, 6, 7], 0, 2, false),
            ("a gap before yesterday breaks", april([9, 10, 12, 13, 14]), [1, 2, 3, 4, 5, 6, 7], 3, 3, false),
            ("weekend rest does not break", april([10, 13, 14, 15]), [2, 3, 4, 5, 6], 4, 4, true),
            ("study on a rest day counts", april([10, 11, 12, 13, 14]), [2, 3, 4, 5, 6], 5, 5, false),
            ("a missed weekday breaks", april([9, 13, 15]), [2, 3, 4, 5, 6], 1, 1, true),
            ("several times a day counts once", april([14, 14, 15]) + april([15], hour: 22), [1, 2, 3, 4, 5, 6, 7], 2, 2, true),
            ("future days are ignored", april([14, 16, 17]), [1, 2, 3, 4, 5, 6, 7], 1, 1, false),
        ]
        for row in rows {
            let result = summary(row.days, weekdays: row.weekdays)
            XCTAssertEqual(result.current, row.current, row.name)
            XCTAssertEqual(result.longest, row.longest, row.name)
            XCTAssertEqual(result.studiedToday, row.today, row.name)
        }
    }

    func testLongestUsesTheWholeHistory() {
        let march = (2...8).map { Fixture.date(2026, 3, $0) }
        let result = summary(march + april([14, 15]))
        XCTAssertEqual(result.current, 2)
        XCTAssertEqual(result.longest, 7)
    }

    func testLongestBridgesRestDaysTheSameWay() {
        // Friday, then Monday to Wednesday of the next week, then a missed Thursday.
        let days = april([3, 6, 7, 8, 10])
        let result = summary(days, weekdays: weekdays, at: Fixture.date(2026, 4, 13))
        XCTAssertEqual(result.longest, 4)
        XCTAssertEqual(result.current, 1, "the missed Thursday restarted the run on Friday; the weekend does not break it")
    }

    func testAcrossAMonthBoundaryAndSpringForward() {
        let spring = [Fixture.date(2026, 3, 7, 23), Fixture.date(2026, 3, 8, 1), Fixture.date(2026, 3, 9, 0, 30)]
        XCTAssertEqual(summary(spring, at: Fixture.date(2026, 3, 9, 12)).current, 3)
        let month = [Fixture.date(2026, 3, 30), Fixture.date(2026, 3, 31), Fixture.date(2026, 4, 1)]
        XCTAssertEqual(summary(month, at: Fixture.date(2026, 4, 2, 8)).current, 3)
        let fall = [Fixture.date(2026, 10, 31, 23), Fixture.date(2026, 11, 1, 1, 30), Fixture.date(2026, 11, 2)]
        XCTAssertEqual(summary(fall, at: Fixture.date(2026, 11, 2, 23)).current, 3)
    }

    func testNoStudyWeekdaysMeansEveryStudiedDayCountsAndNothingBreaks() {
        let result = summary(april([1, 5, 15]), weekdays: [])
        XCTAssertEqual(result.current, 3)
        XCTAssertEqual(result.longest, 3)
    }

    func testWeekStartingOnSunday() {
        let result = summary(april([11, 12, 14, 15, 18]))
        XCTAssertEqual(result.week, [true, false, true, true, false, false, false])
    }

    func testWeekStartingOnMonday() {
        let result = summary(april([12, 13, 15, 19]), calendar: Fixture.mondayCalendar)
        XCTAssertEqual(result.week, [true, false, true, false, false, false, false])
        let sunday = summary(april([13, 19]), at: Fixture.date(2026, 4, 19, 10), calendar: Fixture.mondayCalendar)
        XCTAssertEqual(sunday.week, [true, false, false, false, false, false, true], "Sunday is the last day of a Monday week")
    }

    func testWeekAcrossAMonthBoundary() {
        let days = [Fixture.date(2026, 4, 27), Fixture.date(2026, 5, 1)]
        let result = summary(days, at: Fixture.date(2026, 5, 1, 9), calendar: Fixture.mondayCalendar)
        XCTAssertEqual(result.week, [true, false, false, false, true, false, false])
    }
}
