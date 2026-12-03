import BoLearnCore
import Foundation

struct Course: Codable, Identifiable, Equatable {
    var id = UUID()
    var title: String
    var goal: String = ""
    var background: String = ""
    /// Language used to generate the initial outline.
    var language: String = "zh-Hans"
    var targetLanguage: String?
    var criteria: [String] = []
    var chapters: [Chapter] = []
    var branches: [SkillBranch] = []
    var updatedAt = Date()
    /// A draft opened from the library carries the generation it was based on.
    var snapshotGeneration: UUID?
    /// What the learner will be able to do and by what route. Older outlines have none.
    var summary: String?
    /// Why the course starts where it does and what it leaves out, addressed to the learner.
    var rationale: String?
    /// What the learner said about themselves when the course was planned.
    var brief: LearnerBrief?

    private enum CodingKeys: String, CodingKey {
        case id, title, goal, background, language, targetLanguage, criteria, chapters, branches, updatedAt
        case summary, rationale, brief
    }
}

struct Chapter: Codable, Identifiable, Equatable {
    var id = UUID()
    var title: String
    var summary: String = ""
    var lessons: [Lesson] = []
    /// What the learner can do after this chapter.
    var outcome: String?
}

struct Lesson: Codable, Identifiable, Equatable {
    var id = UUID()
    var title: String
    var points: [KnowledgePoint] = []
    var revision = UUID()
    /// Estimated learning difficulty on a 1–5 scale. Older outlines may omit this.
    var difficultyLevel: Int?
    /// One sentence completing "After this lesson you can …".
    var objective: String?
    /// Older outlines have no kind; they teach as `.concept`.
    var kind: LessonKind?
    /// Reading and practice together, 5...90.
    var estimatedMinutes: Int?
}

struct KnowledgePoint: Codable, Identifiable, Equatable {
    var id = UUID()
    var title: String
    var priority: Int
    var branchID: UUID
}

struct SkillBranch: Codable, Identifiable, Equatable {
    var id = UUID()
    var title: String
    var targetLevel: Int
    var levels: [String]
}

struct StudyEvent: Codable, Identifiable, Equatable {
    var id = UUID()
    var date = Date()
    var kind: String
    var courseID: UUID
    var lessonID: UUID?
    var revision: UUID?
    var details: [String: String] = [:]
}

struct OutlineArchive: Codable, Identifiable, Equatable {
    var id = UUID()
    var date = Date()
    var request: String
    var course: Course
}
