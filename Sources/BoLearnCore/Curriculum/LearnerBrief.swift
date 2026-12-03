import Foundation

/// What the learner told BoLearn about themselves when they set a goal. Every field is optional:
/// a goal sentence alone is a valid brief.
public struct LearnerBrief: Codable, Equatable, Sendable {
    public enum Level: String, Codable, Sendable, CaseIterable { case new, basics, working, advanced }
    public enum Depth: String, Codable, Sendable, CaseIterable { case essentials, working, deep }
    public enum Style: String, Codable, Sendable, CaseIterable { case balanced, practice, theory }

    public var level: Level?
    public var depth: Depth?
    public var style: Style?
    /// Minutes of one study sitting.
    public var minutesPerDay: Int?
    /// What the learner will use the skill for.
    public var purpose: String?

    public init(level: Level? = nil, depth: Depth? = nil, style: Style? = nil, minutesPerDay: Int? = nil, purpose: String? = nil) {
        self.level = level
        self.depth = depth
        self.style = style
        self.minutesPerDay = minutesPerDay.map { min(240, max(5, $0)) }
        let trimmed = purpose?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.purpose = trimmed?.isEmpty == false ? trimmed : nil
    }

    private enum CodingKeys: String, CodingKey { case level, depth, style, minutesPerDay, purpose }

    /// A brief describes preferences, so a value this version does not recognise is dropped rather than
    /// making the course that carries it unreadable.
    public init(from decoder: Decoder) throws {
        let fields = try decoder.container(keyedBy: CodingKeys.self)
        func text(_ key: CodingKeys) -> String? {
            guard let value = try? fields.decodeIfPresent(String.self, forKey: key) else { return nil }
            return value
        }
        let minutes: Int? = (try? fields.decodeIfPresent(Int.self, forKey: .minutesPerDay)) ?? nil
        self.init(level: text(.level).flatMap(Level.init(rawValue:)), depth: text(.depth).flatMap(Depth.init(rawValue:)),
                  style: text(.style).flatMap(Style.init(rawValue:)), minutesPerDay: minutes, purpose: text(.purpose))
    }

    public var isEmpty: Bool { level == nil && depth == nil && style == nil && minutesPerDay == nil && purpose == nil }

    /// The number of lessons a course of this depth should have.
    public var lessonRange: ClosedRange<Int> { (depth ?? .working).lessonRange }

    /// The longest single lesson, reading and practice together, that fits one sitting.
    public var longestLessonMinutes: Int { min(40, max(15, minutesPerDay ?? 30)) }
}

extension LearnerBrief.Depth {
    public var lessonRange: ClosedRange<Int> {
        switch self {
        case .essentials: return 6...10
        case .working: return 12...20
        case .deep: return 22...36
        }
    }
}

/// How a lesson teaches. Older outlines have no kind and behave as `concept`.
public enum LessonKind: String, Codable, Sendable, CaseIterable {
    /// Teaches new ideas.
    case concept
    /// Applies recent ideas to a realistic task with little new theory.
    case lab
    /// Closes a chapter by mixing everything in it.
    case checkpoint

    /// A kind this version does not recognise reads as `concept`, the behavior of a lesson without a kind.
    public init(from decoder: Decoder) throws {
        let raw: String = try decoder.singleValueContainer().decode(String.self)
        self = LessonKind(rawValue: raw.lowercased()) ?? .concept
    }
}
