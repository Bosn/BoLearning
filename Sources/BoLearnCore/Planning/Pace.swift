import Foundation

public struct PaceEstimate: Equatable, Sendable {
    /// Projected last study day; nil when nothing remains or no study day is set.
    public var finish: Date?
    /// Calendar days the projection lands after the target; 0 without a target.
    public var daysBehind: Int
    /// To meet the target date; nil without a target.
    public var requiredMinutesPerStudyDay: Int?

    public init(finish: Date?, daysBehind: Int, requiredMinutesPerStudyDay: Int?) {
        self.finish = finish
        self.daysBehind = daysBehind
        self.requiredMinutesPerStudyDay = requiredMinutesPerStudyDay
    }
}

public enum Pace {
    /// Lesson minutes one active course can expect per study day: (1 − reviewShare) of the budget split across active courses, min 5.
    public static func learningMinutesPerStudyDay(settings: PlanSettings, activeCourses: Int) -> Int {
        let learning: Double = Double(settings.dailyMinutes) * (1 - DailyPlanner.reviewShare)
        let share: Int = Int(learning / Double(max(1, activeCourses)))
        return max(5, share)
    }

    public static func estimate(remainingMinutes: Int, minutesPerStudyDay: Int, settings: PlanSettings, targetDate: Date?,
                                now: Date, calendar: Calendar) -> PaceEstimate {
        let remaining: Int = max(0, remainingMinutes)
        let perDay: Int = max(1, minutesPerStudyDay)
        let today: Date = calendar.startOfDay(for: now)
        let weekdays: Set<Int> = settings.studyWeekdays
        var finish: Date? = nil
        if remaining > 0 {
            let neededDays: Int = (remaining + perDay - 1) / perDay
            finish = StudyDays.nth(neededDays, from: today, weekdays: weekdays, calendar: calendar)
        }
        guard let targetDate else {
            return PaceEstimate(finish: finish, daysBehind: 0, requiredMinutesPerStudyDay: nil)
        }
        let targetDay: Date = calendar.startOfDay(for: targetDate)
        var behind: Int = 0
        if let finish { behind = max(0, CalendarDays.between(targetDay, finish, calendar: calendar)) }
        let available: Int = max(1, StudyDays.count(from: today, through: targetDay, weekdays: weekdays, calendar: calendar))
        let required: Int = (remaining + available - 1) / available
        return PaceEstimate(finish: finish, daysBehind: behind, requiredMinutesPerStudyDay: required)
    }
}

/// Counting of planned study days without walking day by day, so long horizons stay cheap.
enum StudyDays {
    static func valid(_ weekdays: Set<Int>) -> Set<Int> { weekdays.filter { (1...7).contains($0) } }

    static func isStudyDay(_ date: Date, weekdays: Set<Int>, calendar: Calendar) -> Bool {
        weekdays.contains(calendar.component(.weekday, from: date))
    }

    /// Study days in the closed range of days `[start, end]`; 0 when `end` is before `start`.
    static func count(from start: Date, through end: Date, weekdays: Set<Int>, calendar: Calendar) -> Int {
        let weekdays: Set<Int> = valid(weekdays)
        let span: Int = CalendarDays.between(start, end, calendar: calendar) + 1
        guard span > 0, !weekdays.isEmpty else { return 0 }
        var total: Int = (span / 7) * weekdays.count
        let rest: Int = span % 7
        let tailStart: Date = CalendarDays.adding(span - rest, to: start, calendar: calendar)
        for offset in 0..<rest {
            let day: Date = CalendarDays.adding(offset, to: tailStart, calendar: calendar)
            if isStudyDay(day, weekdays: weekdays, calendar: calendar) { total += 1 }
        }
        return total
    }

    /// The day on which the `n`-th study day counted from `start` (inclusive) falls; nil when no weekday is a study day.
    static func nth(_ n: Int, from start: Date, weekdays: Set<Int>, calendar: Calendar) -> Date? {
        let weekdays: Set<Int> = valid(weekdays)
        guard n >= 1, !weekdays.isEmpty else { return nil }
        let perWeek: Int = weekdays.count
        let fullWeeks: Int = (n - 1) / perWeek
        var left: Int = n - fullWeeks * perWeek
        var day: Date = CalendarDays.adding(fullWeeks * 7, to: start, calendar: calendar)
        for _ in 0..<14 {
            if isStudyDay(day, weekdays: weekdays, calendar: calendar) {
                left -= 1
                if left == 0 { return day }
            }
            day = CalendarDays.adding(1, to: day, calendar: calendar)
        }
        return day
    }
}
