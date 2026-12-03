import Foundation

public struct StreakSummary: Equatable, Sendable {
    public var current: Int
    public var longest: Int
    public var studiedToday: Bool
    /// 7 entries, the current week starting at `calendar.firstWeekday`.
    public var week: [Bool]

    public init(current: Int, longest: Int, studiedToday: Bool, week: [Bool]) {
        self.current = current
        self.longest = longest
        self.studiedToday = studiedToday
        self.week = week
    }
}

public enum Streak {
    /// `studyDays` holds any moment inside each day the learner studied. Days after today are ignored.
    public static func summarize(studyDays: [Date], settings: PlanSettings, now: Date, calendar: Calendar) -> StreakSummary {
        let today: Date = calendar.startOfDay(for: now)
        let studied: Set<Date> = Set(studyDays.map { calendar.startOfDay(for: $0) }.filter { $0 <= today })
        let ordered: [Date] = studied.sorted()
        let weekdays: Set<Int> = settings.studyWeekdays
        var longest: Int = 0
        var run: Int = 0
        var previous: Date? = nil
        for day in ordered {
            if let previous, breaks(after: previous, before: day, weekdays: weekdays, calendar: calendar) { run = 0 }
            run += 1
            longest = max(longest, run)
            previous = day
        }
        var current: Int = run
        if let last = previous, last < today, breaks(after: last, before: today, weekdays: weekdays, calendar: calendar) {
            current = 0
        }
        let studiedToday: Bool = studied.contains(today)
        let offset: Int = (calendar.component(.weekday, from: today) - calendar.firstWeekday + 7) % 7
        let weekStart: Date = CalendarDays.adding(-offset, to: today, calendar: calendar)
        let week: [Bool] = (0..<7).map { studied.contains(CalendarDays.adding($0, to: weekStart, calendar: calendar)) }
        return StreakSummary(current: current, longest: longest, studiedToday: studiedToday, week: week)
    }

    /// A gap breaks a streak when a planned study day lies strictly between the two days.
    private static func breaks(after earlier: Date, before later: Date, weekdays: Set<Int>, calendar: Calendar) -> Bool {
        let first: Date = CalendarDays.adding(1, to: earlier, calendar: calendar)
        let last: Date = CalendarDays.adding(-1, to: later, calendar: calendar)
        return StudyDays.count(from: first, through: last, weekdays: weekdays, calendar: calendar) > 0
    }
}
