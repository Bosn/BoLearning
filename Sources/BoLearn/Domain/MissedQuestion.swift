import BoLearnCore
import Foundation

struct MissedQuestion {
    let question: PracticeQuestion
    let mistake: StudyEvent
    /// Keys a reusable, unseen follow-up until a new attempt on this question family occurs.
    let latestAttempt: UUID

    var sourceID: UUID { question.sourceQuestionID ?? question.id }

    /// Some prompts refer to choices, spoken text, or a code stub that is displayed separately on the card.
    var promptContext: String {
        var parts = [question.prompt]
        if !question.options.isEmpty { parts.append("Options: " + question.options.joined(separator: " | ")) }
        if let spoken = question.audioText { parts.append("Spoken text: " + spoken) }
        if let starter = question.starterCode { parts.append("Starter code: " + starter) }
        if let answer = question.answer { parts.append("Reference answer: " + answer) }
        if let level = question.difficultyLevel { parts.append("Difficulty: " + String(level)) }
        return parts.joined(separator: "\n")
    }

    var answerText: String {
        let details = mistake.details
        if let indices = details["selectedIndices"] {
            return indices.split(separator: ",").compactMap { index -> String? in
                guard let i = Int(index), question.options.indices.contains(i) else { return nil }
                return question.options[i]
            }.joined(separator: "\n")
        }
        return ["response", "recallFeedback", "code", "input", "output"].compactMap { key in
            details[key].map { key + ": " + String($0.prefix(2400)) }
        }.joined(separator: "\n")
    }

    /// Lesson practice targets unresolved misses. Scheduled review can revisit any past miss on its point.
    @MainActor static func targets(store: LearningStore, course: Course, lesson: Lesson,
                                   reviewPoint: UUID? = nil, preferredSource: UUID? = nil) -> [Self] {
        let answers = CourseProgress(course: course, store: store).answers(lesson)
        guard answers.contains(where: { $0.details["correct"] == "false" }) else { return [] }
        let questions = store.allPracticeQuestions(course: course.id, lesson: lesson)
        let byID = Dictionary(questions.map { ($0.id.uuidString, $0) }, uniquingKeysWith: { first, _ in first })
        var history = FollowUpHistory()
        var mistakes: [UUID: (PracticeQuestion, StudyEvent)] = [:]
        for answer in answers where answer.details["cardID"] == nil {
            guard let q = byID[answer.details["questionID"] ?? ""],
                  reviewPoint == nil || reviewPoint == q.pointID else { continue }
            let root = q.sourceQuestionID ?? q.id
            let missed = answer.details["correct"] == "false"
            if missed { mistakes[answer.id] = (q, answer) }
            history.record(source: root, attempt: answer.id, missed: missed,
                           confirmed: answer.details["confirmedSourceID"] == root.uuidString)
        }
        return history.targets(reviewingPoint: reviewPoint != nil, preferredSource: preferredSource).compactMap { target in
            guard let (question, mistake) = mistakes[target.mistake] else { return nil }
            return Self(question: question, mistake: mistake, latestAttempt: target.latestAttempt)
        }
    }
}

struct SupplementalPracticeSet: Codable {
    let questions: [PracticeQuestion]
    let generationDetails: [String: String]
    let missedAttemptID: UUID?
}

@MainActor
func followUpQuestion(store: LearningStore, ai: AIService, course: Course, lesson: Lesson,
                      target: MissedQuestion, progress: @escaping AIGenerationProgress) async throws -> PracticeQuestion {
    if let saved = try store.followUp(course: course.id, lesson: lesson, attempt: target.latestAttempt) { return saved }
    guard let point = lesson.points.first(where: { $0.id == target.question.pointID }) else { throw StoreError.missingLesson }
    let root = store.root
    let previous = store.allPracticeQuestions(course: course.id, lesson: lesson).map(\.prompt)
    let profile = PracticeDifficultyProfile(store: store, course: course, points: [point])
    let result = try await ai.followUp(course: course, point: point, mistake: target, previous: previous,
                                       profile: profile, progress: progress)
    try Task.checkCancellation()
    guard root == store.root else { throw StoreError.changedElsewhere }
    guard var q = result.value.first else { throw ExerciseError("ex.error.questions") }
    q.id = UUID()
    q.sourceQuestionID = target.sourceID
    let set = SupplementalPracticeSet(questions: [q], generationDetails: result.metadata, missedAttemptID: target.mistake.id)
    return try store.saveFollowUp(set, course: course.id, lesson: lesson, attempt: target.latestAttempt)
}
