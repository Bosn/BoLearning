import BoLearnCore
import Foundation

/// How the learner did on one review item: the first answer recorded for it during the session.
struct ReviewOutcome: Equatable {
    let correct: Bool
    /// A hint was used or the answer was marked as a guess.
    let assisted: Bool

    /// What the schedule counts as remembering.
    var independent: Bool { correct && !assisted }
}

/// A review session in progress: a fixed list of items, the one on screen and what the learner answered.
/// Every answer is recorded by the store as it is given, so leaving a session loses nothing.
struct ReviewSessionState: Equatable {
    var items: [ReviewItem]
    var index: Int = 0
    /// When the current item appeared; answers recorded before it belong to earlier study.
    var shownAt: Date = Date()
    var outcomes: [UUID: ReviewOutcome] = [:]
    var finished: Bool = false

    init(items: [ReviewItem], shownAt: Date = Date()) {
        self.items = items
        self.shownAt = shownAt
    }

    var current: ReviewItem? { items.indices.contains(index) ? items[index] : nil }
    var isLast: Bool { index >= items.count - 1 }
    var answeredItems: [ReviewItem] { items.filter { outcomes[$0.id] != nil } }
    var rightCount: Int { outcomes.values.filter(\.independent).count }

    mutating func advance(now: Date = Date()) {
        if isLast {
            finished = true
        } else {
            index += 1
            shownAt = now
        }
    }
}

/// When a group of reviewed items comes back.
struct ReviewReturn: Equatable {
    /// Calendar days from today; 1 is tomorrow.
    let days: Int
    let day: Date
    let count: Int
}

/// The rules of a review session, kept out of the views so they can be tested.
enum ReviewSessionPlan {
    /// Mixes courses: each course keeps its own order (repairs, then the most overdue), and the courses take turns in the
    /// order their first item appears.
    static func interleave(_ items: [ReviewItem]) -> [ReviewItem] {
        var order: [UUID] = []
        var queues: [UUID: [ReviewItem]] = [:]
        for item in items {
            if queues[item.courseID] == nil { order.append(item.courseID) }
            queues[item.courseID, default: []].append(item)
        }
        var result: [ReviewItem] = []
        var round: Int = 0
        while result.count < items.count {
            for course in order {
                let queue: [ReviewItem] = queues[course] ?? []
                if round < queue.count { result.append(queue[round]) }
            }
            round += 1
        }
        return result
    }

    /// The first answer to the item's question recorded since `since`; nil while the learner has not answered.
    /// The library stores dates to the millisecond, so an answer can read as slightly earlier than it was given.
    static func outcome(for item: ReviewItem, in events: [StudyEvent], since: Date) -> ReviewOutcome? {
        let question: String = item.question.id.uuidString
        let earliest: Date = since.addingTimeInterval(-1)
        let answers: [StudyEvent] = events.filter { event in
            event.kind == "answer" && event.courseID == item.courseID && event.date >= earliest
                && event.details["questionID"] == question
        }
        guard let first = answers.min(by: { $0.date < $1.date }) else { return nil }
        let assisted: Bool = first.details["hinted"] == "true" || first.details["guess"] == "true"
        return ReviewOutcome(correct: first.details["correct"] == "true", assisted: assisted)
    }

    /// Groups due dates by the day they fall on, the largest group first and then the soonest. Dates today or earlier
    /// count as tomorrow, the soonest a reviewed item can come back.
    static func returns(dueDates: [Date], now: Date, calendar: Calendar) -> [ReviewReturn] {
        let today: Date = calendar.startOfDay(for: now)
        var counts: [Int: Int] = [:]
        for date in dueDates {
            let day: Date = calendar.startOfDay(for: date)
            let offset: Int = calendar.dateComponents([.day], from: today, to: day).day ?? 1
            counts[max(1, offset), default: 0] += 1
        }
        let groups: [ReviewReturn] = counts.map { entry in
            let day: Date = calendar.date(byAdding: .day, value: entry.key, to: today) ?? today
            return ReviewReturn(days: entry.key, day: day, count: entry.value)
        }
        return groups.sorted { left, right in
            left.count == right.count ? left.days < right.days : left.count > right.count
        }
    }

    /// The first day after today on which something falls due, with how many; nil when nothing is scheduled.
    static func nextArrival(forecast: [Int]) -> (days: Int, count: Int)? {
        guard forecast.count > 1 else { return nil }
        for offset in 1..<forecast.count where forecast[offset] > 0 {
            return (offset, forecast[offset])
        }
        return nil
    }

    /// Minutes a review of `count` items should take, at least one.
    static func minutes(for count: Int) -> Int {
        let seconds: Int = count * DailyPlanner.secondsPerReview
        return max(1, (seconds + 59) / 60)
    }
}
