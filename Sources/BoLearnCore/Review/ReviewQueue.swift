import Foundation

/// One question that can test a knowledge point, with the learner's latest answer to it.
public struct ReviewVariant: Equatable, Sendable {
    public var id: UUID
    /// Latest answer; nil when never answered.
    public var lastAnswered: Date?
    /// The latest answer was wrong or assisted.
    public var lastMissed: Bool

    public init(id: UUID, lastAnswered: Date? = nil, lastMissed: Bool = false) {
        self.id = id
        self.lastAnswered = lastAnswered
        self.lastMissed = lastMissed
    }
}

/// How many knowledge points sit at each memory level.
public struct MemoryCounts: Equatable, Sendable {
    public var new: Int
    public var learning: Int
    public var reviewing: Int
    public var mastered: Int

    public init(new: Int = 0, learning: Int = 0, reviewing: Int = 0, mastered: Int = 0) {
        self.new = new
        self.learning = learning
        self.reviewing = reviewing
        self.mastered = mastered
    }

    public subscript(level: MemoryLevel) -> Int {
        get {
            switch level {
            case .new: return new
            case .learning: return learning
            case .reviewing: return reviewing
            case .mastered: return mastered
            }
        }
        set {
            switch level {
            case .new: new = newValue
            case .learning: learning = newValue
            case .reviewing: reviewing = newValue
            case .mastered: mastered = newValue
            }
        }
    }

    public var total: Int { new + learning + reviewing + mastered }
}

public enum ReviewQueue {
    /// Indices of `states` to review now: first the states that need repair, oldest miss first, then the states whose due
    /// day has arrived, most overdue first. Ties keep input order. States that are not due are left out.
    public static func order(_ states: [ReviewState], at now: Date, calendar: Calendar) -> [Int] {
        let repairs: [Int] = states.indices.filter { states[$0].needsRepair }
        let due: [Int] = states.indices.filter { index in
            !states[index].needsRepair && ReviewScheduler.isDue(states[index], at: now, calendar: calendar)
        }
        let byMiss: [Int] = repairs.sorted { left, right in
            let l: Date = states[left].lastReviewed
            let r: Date = states[right].lastReviewed
            return l == r ? left < right : l < r
        }
        let byDue: [Int] = due.sorted { left, right in
            let l: Date = calendar.startOfDay(for: states[left].due)
            let r: Date = calendar.startOfDay(for: states[right].due)
            return l == r ? left < right : l < r
        }
        return byMiss + byDue
    }

    /// The question to ask next for a point: among variants whose latest answer was missed, otherwise among all of them,
    /// the one answered least recently, never-answered first. Ties keep input order, so variants rotate. Empty → nil.
    public static func variant(_ variants: [ReviewVariant]) -> UUID? {
        let missed: [ReviewVariant] = variants.filter(\.lastMissed)
        let pool: [ReviewVariant] = missed.isEmpty ? variants : missed
        var best: ReviewVariant? = nil
        for candidate in pool {
            guard let current = best else {
                best = candidate
                continue
            }
            switch (candidate.lastAnswered, current.lastAnswered) {
            case (nil, .some): best = candidate
            case let (l?, r?) where l < r: best = candidate
            default: continue
            }
        }
        return best?.id
    }

    /// The most items one review session takes when today's plan has no review block.
    public static let unplannedSessionLimit = 30

    /// How many of the `due` items one session takes: today's planned review count, or at most
    /// `unplannedSessionLimit` when nothing is planned. The rest stay due for another session.
    public static func sessionSize(planned: Int?, due: Int) -> Int {
        max(0, min(due, planned ?? unplannedSessionLimit))
    }

    /// The day an item is expected next: today while it needs repair, otherwise its due day.
    public static func dueDate(_ state: ReviewState, at now: Date, calendar: Calendar) -> Date {
        state.needsRepair ? calendar.startOfDay(for: now) : calendar.startOfDay(for: state.due)
    }
}
