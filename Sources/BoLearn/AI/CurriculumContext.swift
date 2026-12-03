import BoLearnCore
import Foundation

/// The one place where a saved course and lesson become the Core curriculum contexts sent with every request.
extension Course {
    func curriculumContext(contentLanguage: String) -> CourseContext {
        CourseContext(title: title, goal: goal, background: background, contentLanguage: contentLanguage,
                      targetLanguage: targetLanguage, criteria: criteria, brief: brief)
    }

    /// Each point with the title of the skill it builds.
    func pointContexts(_ points: [KnowledgePoint]) -> [PointContext] {
        var skills: [UUID: String] = [:]
        for branch in branches { skills[branch.id] = branch.title }
        return points.map { point in
            PointContext(id: point.id.uuidString, title: point.title, priority: point.priority, skill: skills[point.branchID] ?? "",
                         skillID: point.branchID.uuidString)
        }
    }

    /// The lesson as given, placed in this course: its chapter, the lessons before it in course order and the next one.
    /// A lesson the course does not contain, such as a skill challenge, has no place.
    func lessonContext(for lesson: Lesson) -> LessonContext {
        let ordered: [Lesson] = lessons
        let chapter: Chapter? = chapters.first { $0.lessons.contains { $0.id == lesson.id } }
        let index: Int? = ordered.firstIndex { $0.id == lesson.id }
        var earlier: [LessonMention] = []
        var next: LessonMention?
        if let index {
            earlier = ordered[..<index].map { LessonMention(title: $0.title, objective: $0.objective) }
            if ordered.indices.contains(index + 1) {
                next = LessonMention(title: ordered[index + 1].title, objective: ordered[index + 1].objective)
            }
        }
        return LessonContext(title: lesson.title, objective: lesson.objective, kind: lesson.kind ?? .concept,
                             estimatedMinutes: lesson.estimatedMinutes, difficultyLevel: lesson.difficultyLevel,
                             points: pointContexts(lesson.points), chapterTitle: chapter?.title ?? "",
                             chapterOutcome: chapter?.outcome, earlier: earlier, next: next)
    }

    /// The outline as `CurriculumLint` judges it, for any course, saved or draft.
    var outlineSummary: OutlineSummary {
        OutlineSummary(chapters: chapters.map { chapter in
            OutlineSummary.Chapter(title: chapter.title, outcome: chapter.outcome, lessons: chapter.lessons.map { lesson in
                OutlineSummary.Lesson(title: lesson.title, objective: lesson.objective, kind: lesson.kind,
                                      estimatedMinutes: lesson.estimatedMinutes, difficultyLevel: lesson.difficultyLevel,
                                      points: lesson.points.map { OutlineSummary.Point(title: $0.title, priority: $0.priority) })
            })
        })
    }

    /// Structural findings for this outline against the learner's brief.
    var lintFindings: [LintFinding] { CurriculumLint.review(outlineSummary, brief: brief) }
}
