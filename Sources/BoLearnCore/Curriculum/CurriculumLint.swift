import Foundation

/// The parts of a course outline that its structure can be judged by.
public struct OutlineSummary: Equatable, Sendable {
    public struct Point: Equatable, Sendable {
        public var title: String
        public var priority: Int
        public init(title: String, priority: Int) {
            self.title = title
            self.priority = priority
        }
    }

    public struct Lesson: Equatable, Sendable {
        public var title: String
        public var objective: String?
        public var kind: LessonKind?
        public var estimatedMinutes: Int?
        public var difficultyLevel: Int?
        public var points: [Point]
        public init(title: String, objective: String? = nil, kind: LessonKind? = nil, estimatedMinutes: Int? = nil,
                    difficultyLevel: Int? = nil, points: [Point]) {
            self.title = title
            self.objective = objective
            self.kind = kind
            self.estimatedMinutes = estimatedMinutes
            self.difficultyLevel = difficultyLevel
            self.points = points
        }
    }

    public struct Chapter: Equatable, Sendable {
        public var title: String
        public var outcome: String?
        public var lessons: [Lesson]
        public init(title: String, outcome: String? = nil, lessons: [Lesson]) {
            self.title = title
            self.outcome = outcome
            self.lessons = lessons
        }
    }

    public var chapters: [Chapter]
    public init(chapters: [Chapter]) { self.chapters = chapters }

    public var lessons: [Lesson] { chapters.flatMap(\.lessons) }
}

/// Totals a learner can read at a glance before accepting a course.
public struct OutlineStats: Equatable, Sendable {
    public var chapters: Int
    public var lessons: Int
    public var points: Int
    public var essentialPoints: Int
    /// Study minutes for the whole course. A lesson without an estimate counts as `CurriculumLint.defaultLessonMinutes`.
    public var minutes: Int
}

/// One structural observation about an outline. The app words it for the learner; `CurriculumLint.note(for:in:)`
/// words it for the model.
public struct LintFinding: Equatable, Sendable, Identifiable {
    public enum Rule: String, Sendable, CaseIterable {
        /// A lesson carries more ideas than one sitting can hold. `value` is the number of points.
        case lessonTooBroad
        /// A lesson is longer than one sitting. `value` is its minutes.
        case lessonTooLong
        /// A lesson has no stated objective.
        case missingObjective
        /// A chapter has no stated outcome.
        case missingOutcome
        /// A chapter has too many lessons to feel like one milestone. `value` is the number of lessons.
        case chapterTooLong
        /// A chapter of three or more lessons ends without a lab or checkpoint.
        case noIntegration
        /// Difficulty rises by more than one level between neighbouring lessons. `value` is the rise.
        case difficultyJump
        /// The first lesson is demanding for a learner who is new to the subject. `value` is its level.
        case steepStart
        /// Most essential points arrive in the second half of the course. `value` is the percentage that arrive late.
        case essentialsLate
        /// The same idea is listed in more than one lesson. The location is the later occurrence.
        case duplicatePoint
        /// Fewer lessons than the chosen depth calls for. `value` is the number of lessons.
        case scopeTooSmall
        /// More lessons than the chosen depth calls for. `value` is the number of lessons.
        case scopeTooLarge
    }

    public enum Severity: Equatable, Sendable { case note, warning }

    public var rule: Rule
    public var severity: Severity
    /// Zero-based chapter index, when the finding has a place.
    public var chapter: Int?
    /// Zero-based lesson index inside the chapter.
    public var lesson: Int?
    public var value: Int?

    public var id: String {
        [rule.rawValue, chapter.map(String.init) ?? "-", lesson.map(String.init) ?? "-"].joined(separator: ":")
    }

    public init(rule: Rule, severity: Severity, chapter: Int? = nil, lesson: Int? = nil, value: Int? = nil) {
        self.rule = rule
        self.severity = severity
        self.chapter = chapter
        self.lesson = lesson
        self.value = value
    }
}

/// Deterministic checks of a course outline against the design rules the model was given.
/// The checks advise; they never block a learner from saving a course they like.
public enum CurriculumLint {
    public static let defaultLessonMinutes = 20
    public static let maximumPointsPerLesson = 4
    public static let maximumLessonsPerChapter = 8

    public static func stats(_ outline: OutlineSummary) -> OutlineStats {
        let lessons = outline.lessons
        let points = lessons.flatMap(\.points)
        let minutes = lessons.reduce(0) { $0 + ($1.estimatedMinutes ?? defaultLessonMinutes) }
        return OutlineStats(chapters: outline.chapters.count, lessons: lessons.count, points: points.count,
                            essentialPoints: points.filter { $0.priority == 0 }.count, minutes: minutes)
    }

    public static func review(_ outline: OutlineSummary, brief: LearnerBrief?) -> [LintFinding] {
        var findings: [LintFinding] = []
        let limits = brief ?? LearnerBrief()
        findings += lessonFindings(outline, longest: limits.longestLessonMinutes)
        findings += chapterFindings(outline)
        findings += sequenceFindings(outline, level: brief?.level)
        findings += duplicateFindings(outline)
        findings += scopeFindings(outline, brief: brief)
        return findings
    }

    private static func filled(_ text: String?) -> Bool {
        !(text ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private static func lessonFindings(_ outline: OutlineSummary, longest: Int) -> [LintFinding] {
        var findings: [LintFinding] = []
        // Outlines written before objectives existed are not criticised for lacking them.
        let usesObjectives = outline.lessons.contains { filled($0.objective) }
        for (chapterIndex, chapter) in outline.chapters.enumerated() {
            for (lessonIndex, lesson) in chapter.lessons.enumerated() {
                if lesson.points.count > maximumPointsPerLesson {
                    findings.append(LintFinding(rule: .lessonTooBroad, severity: .warning, chapter: chapterIndex,
                                                lesson: lessonIndex, value: lesson.points.count))
                }
                // A lesson may run a little over one sitting before it is worth splitting.
                if let minutes = lesson.estimatedMinutes, minutes > longest + 10 {
                    findings.append(LintFinding(rule: .lessonTooLong, severity: .note, chapter: chapterIndex,
                                                lesson: lessonIndex, value: minutes))
                }
                if usesObjectives && !filled(lesson.objective) {
                    findings.append(LintFinding(rule: .missingObjective, severity: .note, chapter: chapterIndex, lesson: lessonIndex))
                }
            }
        }
        return findings
    }

    private static func chapterFindings(_ outline: OutlineSummary) -> [LintFinding] {
        var findings: [LintFinding] = []
        let usesOutcomes = outline.chapters.contains { filled($0.outcome) }
        let usesKinds = outline.lessons.contains { $0.kind != nil }
        for (index, chapter) in outline.chapters.enumerated() {
            if usesOutcomes && !filled(chapter.outcome) {
                findings.append(LintFinding(rule: .missingOutcome, severity: .note, chapter: index))
            }
            if chapter.lessons.count > maximumLessonsPerChapter {
                findings.append(LintFinding(rule: .chapterTooLong, severity: .note, chapter: index, value: chapter.lessons.count))
            }
            let closing = chapter.lessons.last?.kind ?? .concept
            if usesKinds && chapter.lessons.count >= 3 && closing == .concept {
                findings.append(LintFinding(rule: .noIntegration, severity: .warning, chapter: index))
            }
        }
        return findings
    }

    private static func sequenceFindings(_ outline: OutlineSummary, level: LearnerBrief.Level?) -> [LintFinding] {
        var findings: [LintFinding] = []
        var previous: Int?
        for (chapterIndex, chapter) in outline.chapters.enumerated() {
            for (lessonIndex, lesson) in chapter.lessons.enumerated() {
                guard let current = lesson.difficultyLevel else { continue }
                // A lab or checkpoint may sit one level above the lessons it draws on.
                let allowed = (lesson.kind ?? .concept) == .concept ? 1 : 2
                if let previous, current - previous > allowed {
                    findings.append(LintFinding(rule: .difficultyJump, severity: .warning, chapter: chapterIndex,
                                                lesson: lessonIndex, value: current - previous))
                }
                previous = current
            }
        }
        let beginner = level == .new || level == .basics
        if beginner, let first = outline.lessons.first, let start = first.difficultyLevel, start >= 3 {
            findings.append(LintFinding(rule: .steepStart, severity: .warning, chapter: 0, lesson: 0, value: start))
        }
        if let late = lateEssentials(outline) {
            findings.append(LintFinding(rule: .essentialsLate, severity: .note, value: late))
        }
        return findings
    }

    /// The percentage of essential points placed in the second half of the lessons, when it exceeds 60.
    private static func lateEssentials(_ outline: OutlineSummary) -> Int? {
        let lessons = outline.lessons
        guard lessons.count >= 6 else { return nil }
        let half = lessons.count / 2
        let early = lessons.prefix(half).flatMap(\.points).filter { $0.priority == 0 }.count
        let late = lessons.dropFirst(half).flatMap(\.points).filter { $0.priority == 0 }.count
        guard early + late >= 4 else { return nil }
        let share = late * 100 / (early + late)
        return share > 60 ? share : nil
    }

    private static func normalized(_ title: String) -> String {
        title.lowercased().unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) }.map(String.init).joined()
    }

    private static func duplicateFindings(_ outline: OutlineSummary) -> [LintFinding] {
        var findings: [LintFinding] = []
        var seen = Set<String>()
        for (chapterIndex, chapter) in outline.chapters.enumerated() {
            for (lessonIndex, lesson) in chapter.lessons.enumerated() {
                var reported = false
                for point in lesson.points {
                    let key = normalized(point.title)
                    guard !key.isEmpty else { continue }
                    if !seen.insert(key).inserted && !reported {
                        findings.append(LintFinding(rule: .duplicatePoint, severity: .note, chapter: chapterIndex, lesson: lessonIndex))
                        reported = true
                    }
                }
            }
        }
        return findings
    }

    private static func scopeFindings(_ outline: OutlineSummary, brief: LearnerBrief?) -> [LintFinding] {
        // Without a chosen depth the model picked the scope, so there is nothing to compare it with.
        guard let depth = brief?.depth else { return [] }
        let range = depth.lessonRange
        let count = outline.lessons.count
        if count * 4 < range.lowerBound * 3 {
            return [LintFinding(rule: .scopeTooSmall, severity: .note, value: count)]
        }
        if count * 2 > range.upperBound * 3 {
            return [LintFinding(rule: .scopeTooLarge, severity: .note, value: count)]
        }
        return []
    }

    // MARK: Notes for the model

    /// The finding as an instruction a model can act on when it revises the outline.
    public static func note(for finding: LintFinding, in outline: OutlineSummary) -> String {
        let chapter = finding.chapter.flatMap { outline.chapters.indices.contains($0) ? outline.chapters[$0] : nil }
        let lesson = finding.lesson.flatMap { index in
            chapter.flatMap { $0.lessons.indices.contains(index) ? $0.lessons[index] : nil }
        }
        let lessonName = lesson.map { "Lesson \"\($0.title)\"" } ?? "A lesson"
        let chapterName = chapter.map { "Chapter \"\($0.title)\"" } ?? "A chapter"
        let value = finding.value ?? 0
        switch finding.rule {
        case .lessonTooBroad:
            return "\(lessonName) has \(value) points. Split it so that each lesson has at most \(maximumPointsPerLesson)."
        case .lessonTooLong:
            return "\(lessonName) is estimated at \(value) minutes, longer than one sitting. Split it or narrow it."
        case .missingObjective:
            return "\(lessonName) has no objective. Add one sentence completing \"After this lesson you can …\"."
        case .missingOutcome:
            return "\(chapterName) has no outcome. State what the learner can do after it."
        case .chapterTooLong:
            return "\(chapterName) has \(value) lessons. Divide it into two milestones."
        case .noIntegration:
            return "\(chapterName) ends without a lab or checkpoint. End it with a lesson that uses its ideas together."
        case .difficultyJump:
            return "\(lessonName) is \(value) difficulty levels above the lesson before it. Add a bridging step or reorder."
        case .steepStart:
            return "The first lesson is at difficulty \(value), too demanding for this learner's starting level. Open with an easier step."
        case .essentialsLate:
            return "\(value)% of the priority 0 points come in the second half. Move essentials earlier."
        case .duplicatePoint:
            return "\(lessonName) repeats a point taught in an earlier lesson. Keep each idea in one lesson."
        case .scopeTooSmall:
            return "The course has \(value) lessons, fewer than the chosen depth calls for. Add the coverage that depth needs."
        case .scopeTooLarge:
            return "The course has \(value) lessons, more than the chosen depth calls for. Cut the lower-priority material."
        }
    }

    public static func notes(for findings: [LintFinding], in outline: OutlineSummary) -> String {
        findings.map { "- " + note(for: $0, in: outline) }.joined(separator: "\n")
    }
}
