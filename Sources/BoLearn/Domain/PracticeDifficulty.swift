import CryptoKit
import Foundation

/// Only the approved relative adjustments for the material being generated are sent to the model.
struct PracticeDifficultyProfile: Equatable, Codable {
    struct Adjustment: Equatable, Codable {
        let branchID: UUID?
        let steps: Int
    }
    let adjustments: [Adjustment]
    static let standard = Self(adjustments: [])
    var isStandard: Bool { adjustments.isEmpty }

    @MainActor init(store: LearningStore, course: Course, points: [KnowledgePoint]) {
        let policy = CourseProgress(course: course, store: store).adaptation
        let branches = Set(points.map(\.branchID)).sorted { $0.uuidString < $1.uuidString }
        if branches.isEmpty {
            let offset = policy.courseDifficultyOffset
            adjustments = offset == 0 ? [] : [Adjustment(branchID: nil, steps: offset)]
        } else {
            adjustments = branches.compactMap { id in
                let offset = policy.difficultyOffset(for: id)
                return offset == 0 ? nil : Adjustment(branchID: id, steps: offset)
            }
        }
    }

    init(adjustments: [Adjustment]) { self.adjustments = adjustments }

    var cacheKey: String {
        let scope = adjustments.map { ($0.branchID?.uuidString ?? "course") + "=" + String($0.steps) }.joined(separator: ",")
        return SHA256.hash(data: Data(scope.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    var instruction: String {
        guard !isStandard else { return "" }
        let scope = adjustments.map {
            "Scope " + ($0.branchID.map { "skillID " + $0.uuidString } ?? "whole course") + ", relative difficulty adjustment " + String($0.steps)
        }.joined(separator: ". ")
        return """

        The learner approved the following adjustments for this material. \(scope).
        A skillID scope applies to the points whose skillID in the input matches it; a whole-course scope applies to every point.
        Apply each adjustment to the matching points, using the lesson's original level and stated background as the baseline.
        If the original level is unavailable, use the existing material and learner's stated background to establish the baseline.
        Positive steps increase depth: use authentic applications, transfer and more complex decisions; assume routine recall.
        Negative steps reduce complexity: teach prerequisites in shorter guided steps and move demanding transfer tasks to a later mastery stage.
        Keep the lesson's learning objective, language and knowledge-point coverage. Material difficulty ranges from 1 to 5.
        """
    }
}

struct AdjustedPracticeSet: Codable {
    let profile: PracticeDifficultyProfile
    let questions: [PracticeQuestion]
    let generationDetails: [String: String]
}
