import Foundation

/// The expanding intervals, in days, between successful reviews.
public struct ReviewLadder: Equatable, Sendable {
    /// Days, ascending, never empty. The initializer drops values below 1, sorts the rest and falls back to `[1]`.
    public var intervals: [Int]

    public init(intervals: [Int]) {
        let valid: [Int] = intervals.filter { $0 >= 1 }.sorted()
        self.intervals = valid.isEmpty ? [1] : valid
    }

    public static let vocabulary = ReviewLadder(intervals: [1, 3, 7, 14, 30])
    public static let knowledge = ReviewLadder(intervals: [1, 3, 7, 14, 30, 60, 120])

    var lastStage: Int { max(0, intervals.count - 1) }

    func clamped(_ stage: Int) -> Int { min(max(0, stage), lastStage) }

    func interval(at stage: Int) -> Int { intervals.isEmpty ? 1 : intervals[clamped(stage)] }
}

public struct ReviewAttempt: Equatable, Sendable {
    public var date: Date
    public var correct: Bool
    /// A hint was used or the learner marked a guess.
    public var assisted: Bool

    public init(date: Date, correct: Bool, assisted: Bool) {
        self.date = date
        self.correct = correct
        self.assisted = assisted
    }

    var isIndependent: Bool { correct && !assisted }
}

public struct ReviewState: Equatable, Sendable {
    /// Index into the ladder.
    public var stage: Int
    /// Start of the day it becomes due.
    public var due: Date
    public var lastReviewed: Date
    /// Graded attempts so far.
    public var repetitions: Int
    /// Resets from stage 1 or higher.
    public var lapses: Int
    /// The latest attempt was wrong or assisted.
    public var needsRepair: Bool

    public init(stage: Int, due: Date, lastReviewed: Date, repetitions: Int, lapses: Int, needsRepair: Bool) {
        self.stage = stage
        self.due = due
        self.lastReviewed = lastReviewed
        self.repetitions = repetitions
        self.lapses = lapses
        self.needsRepair = needsRepair
    }
}

public enum MemoryLevel: Equatable, Sendable { case new, learning, reviewing, mastered }

public enum ReviewScheduler {
    public static func advance(_ state: ReviewState?, with attempt: ReviewAttempt, ladder: ReviewLadder,
                               calendar: Calendar) -> ReviewState {
        let day: Date = calendar.startOfDay(for: attempt.date)
        let firstDue: Date = CalendarDays.adding(ladder.interval(at: 0), to: day, calendar: calendar)
        let repairDue: Date = CalendarDays.adding(1, to: day, calendar: calendar)
        guard let previous = state else {
            let independent: Bool = attempt.isIndependent
            return ReviewState(stage: 0, due: independent ? firstDue : repairDue, lastReviewed: attempt.date,
                               repetitions: 1, lapses: 0, needsRepair: !independent)
        }
        let stage: Int = ladder.clamped(previous.stage)
        var next: ReviewState = previous
        next.stage = stage
        next.repetitions = previous.repetitions + 1
        next.lastReviewed = attempt.date
        if !attempt.isIndependent {
            next.stage = 0
            next.due = repairDue
            next.needsRepair = true
            if stage >= 1 { next.lapses = previous.lapses + 1 }
            return next
        }
        if previous.needsRepair {
            next.stage = 0
            next.due = firstDue
            next.needsRepair = false
            return next
        }
        let lastDay: Date = calendar.startOfDay(for: previous.lastReviewed)
        let dueDay: Date = calendar.startOfDay(for: previous.due)
        // Same day, an attempt dated before the last review, or early practice: the schedule stays as it is.
        if day <= lastDay || day < dueDay { return next }
        let advanced: Int = min(stage + 1, ladder.lastStage)
        next.stage = advanced
        next.due = CalendarDays.adding(ladder.interval(at: advanced), to: day, calendar: calendar)
        return next
    }

    /// Folds attempts in date order (sort them; ties keep input order). Empty → nil.
    public static func state(after attempts: [ReviewAttempt], ladder: ReviewLadder, calendar: Calendar) -> ReviewState? {
        let ordered: [ReviewAttempt] = attempts.enumerated().sorted { left, right in
            left.element.date == right.element.date ? left.offset < right.offset : left.element.date < right.element.date
        }.map(\.element)
        var state: ReviewState? = nil
        for attempt in ordered {
            state = advance(state, with: attempt, ladder: ladder, calendar: calendar)
        }
        return state
    }

    /// Due when it needs repair, or when `now` is on or after the due day.
    public static func isDue(_ state: ReviewState, at now: Date, calendar: Calendar) -> Bool {
        state.needsRepair || calendar.startOfDay(for: now) >= calendar.startOfDay(for: state.due)
    }

    public static func level(_ state: ReviewState?, ladder: ReviewLadder) -> MemoryLevel {
        guard let state else { return .new }
        if state.needsRepair { return .learning }
        return ladder.interval(at: state.stage) >= 30 ? .mastered : .reviewing
    }

    /// Estimated chance of recall, 0...1: `0.9 ^ (elapsed days / interval days)`, at most 0.5 while it needs repair.
    /// Elapsed days are calendar days plus the difference in clock time, so a 23- or 25-hour daylight-saving day counts as one day.
    public static func retention(_ state: ReviewState, at now: Date, ladder: ReviewLadder, calendar: Calendar) -> Double {
        let elapsed: Double = max(0, CalendarDays.fractionalDays(from: state.lastReviewed, to: now, calendar: calendar))
        let interval: Double = Double(ladder.interval(at: state.stage))
        let value: Double = min(1, max(0, pow(0.9, elapsed / interval)))
        return state.needsRepair ? min(value, 0.5) : value
    }

    /// Items falling due on each of the next `days` days starting today. Overdue dates count on day 0. `days` ≤ 0 → [].
    public static func forecast(dueDates: [Date], days: Int, from now: Date, calendar: Calendar) -> [Int] {
        guard days > 0 else { return [] }
        var counts: [Int] = Array(repeating: 0, count: days)
        let today: Date = calendar.startOfDay(for: now)
        for date in dueDates {
            let offset: Int = max(0, CalendarDays.between(today, calendar.startOfDay(for: date), calendar: calendar))
            if offset < days { counts[offset] += 1 }
        }
        return counts
    }
}

/// Day arithmetic shared by the scheduler and the planner. Every result falls back to the input date when the calendar cannot
/// answer.
enum CalendarDays {
    static func adding(_ days: Int, to date: Date, calendar: Calendar) -> Date {
        guard let moved = calendar.date(byAdding: .day, value: days, to: date) else { return date }
        return calendar.startOfDay(for: moved)
    }

    /// Whole calendar days from the day of `from` to the day of `to`; negative when `to` is earlier.
    static func between(_ from: Date, _ to: Date, calendar: Calendar) -> Int {
        let start: Date = calendar.startOfDay(for: from)
        let end: Date = calendar.startOfDay(for: to)
        return calendar.dateComponents([.day], from: start, to: end).day ?? 0
    }

    static func fractionalDays(from start: Date, to end: Date, calendar: Calendar) -> Double {
        let whole: Double = Double(between(start, end, calendar: calendar))
        return whole + fractionOfDay(end, calendar: calendar) - fractionOfDay(start, calendar: calendar)
    }

    /// The wall-clock time of day as a fraction of 24 hours, so the same clock time on a later day is a whole number of days.
    private static func fractionOfDay(_ date: Date, calendar: Calendar) -> Double {
        let parts: DateComponents = calendar.dateComponents([.hour, .minute, .second, .nanosecond], from: date)
        let hours: Double = Double(parts.hour ?? 0)
        let minutes: Double = Double(parts.minute ?? 0)
        let seconds: Double = Double(parts.second ?? 0) + Double(parts.nanosecond ?? 0) / 1_000_000_000
        return (hours * 3600 + minutes * 60 + seconds) / 86_400
    }
}
