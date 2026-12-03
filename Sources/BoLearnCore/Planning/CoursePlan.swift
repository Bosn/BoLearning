import Foundation

/// The learner's plan for one course: whether it is in the daily rotation and when they want to finish it.
public struct CoursePlan: Equatable, Codable, Sendable {
    public var status: CourseStatus
    /// The day the learner wants to finish by; nil for no deadline.
    public var targetDate: Date?

    public init(status: CourseStatus = .active, targetDate: Date? = nil) {
        self.status = status
        self.targetDate = targetDate
    }

    private enum CodingKeys: String, CodingKey { case status, targetDate }

    /// A missing or unknown status reads as active, so a file from a later version never hides a course.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let raw: String? = try? container.decodeIfPresent(String.self, forKey: .status)
        self.status = raw.flatMap(CourseStatus.init(rawValue:)) ?? .active
        self.targetDate = try container.decodeIfPresent(Date.self, forKey: .targetDate)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(status, forKey: .status)
        try container.encodeIfPresent(targetDate, forKey: .targetDate)
    }
}

/// How long the rest of a lesson should take.
public enum LessonTime {
    /// Share of a lesson's minutes spent reading; the rest is practice.
    public static let readingShare = 0.55

    /// Minutes still needed: the reading share until the lesson is read, plus the practice share scaled by the fraction of
    /// required questions not yet passed (1 when the lesson has no practice yet). A complete lesson needs 0; any other
    /// lesson needs at least 1.
    public static func remainingMinutes(estimated: Int?, read: Bool, unpassedFraction: Double, complete: Bool) -> Int {
        guard !complete else { return 0 }
        let total: Double = Double(max(1, estimated ?? CurriculumLint.defaultLessonMinutes))
        let fraction: Double = unpassedFraction.isFinite ? min(1, max(0, unpassedFraction)) : 1
        let reading: Double = read ? 0 : total * readingShare
        let practice: Double = total * (1 - readingShare) * fraction
        return max(1, Int((reading + practice).rounded()))
    }
}

/// Recorded study time, totalled per calendar day.
public struct DailySeconds: Equatable, Sendable {
    /// Start of the day.
    public var day: Date
    public var seconds: Double

    public init(day: Date, seconds: Double) {
        self.day = day
        self.seconds = seconds
    }
}

public enum StudyTime {
    /// A day counts as studied with at least this much recorded time, or with one answer.
    public static let minimumStudySeconds: Double = 60

    /// Seconds per day for intervals that may overlap (two windows can record the same minutes). Overlaps count once and an
    /// interval that crosses midnight is split between the two days. Empty or reversed intervals are ignored.
    public static func secondsByDay(_ intervals: [DateInterval], calendar: Calendar) -> [Date: Double] {
        let ordered: [DateInterval] = intervals.filter { $0.duration > 0 }.sorted { $0.start < $1.start }
        var merged: [DateInterval] = []
        for interval in ordered {
            if let last = merged.last, interval.start <= last.end {
                merged[merged.count - 1] = DateInterval(start: last.start, end: max(last.end, interval.end))
            } else {
                merged.append(interval)
            }
        }
        var result: [Date: Double] = [:]
        for interval in merged {
            var start: Date = interval.start
            while start < interval.end {
                let day: Date = calendar.startOfDay(for: start)
                let next: Date = CalendarDays.adding(1, to: day, calendar: calendar)
                // A calendar that cannot step forward would loop; count the rest on this day.
                let end: Date = next > start ? min(next, interval.end) : interval.end
                result[day, default: 0] += end.timeIntervalSince(start)
                start = end
            }
        }
        return result
    }

    /// `days` consecutive days ending today, oldest first. `days` ≤ 0 → [].
    public static func series(_ totals: [Date: Double], days: Int, now: Date, calendar: Calendar) -> [DailySeconds] {
        guard days > 0 else { return [] }
        let today: Date = calendar.startOfDay(for: now)
        return (0..<days).map { index in
            let day: Date = CalendarDays.adding(index - days + 1, to: today, calendar: calendar)
            return DailySeconds(day: day, seconds: totals[day] ?? 0)
        }
    }

    /// The days that count for a streak: enough recorded time, or any answer.
    public static func studyDays(secondsByDay: [Date: Double], answerDates: [Date], calendar: Calendar) -> [Date] {
        let timed: [Date] = secondsByDay.filter { $0.value >= minimumStudySeconds }.map(\.key)
        let answered: [Date] = answerDates.map { calendar.startOfDay(for: $0) }
        return Array(Set(timed + answered)).sorted()
    }
}
