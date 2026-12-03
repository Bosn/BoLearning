import BoLearnCore
import Foundation

// Interface names for the learning method's enums. Core returns values; the words live in Method.xcstrings.

extension LessonKind {
    var title: String {
        switch self {
        case .concept: return L("method.kind.concept")
        case .lab: return L("method.kind.lab")
        case .checkpoint: return L("method.kind.checkpoint")
        }
    }
}

extension LearnerBrief.Level {
    var title: String {
        switch self {
        case .new: return L("method.level.new")
        case .basics: return L("method.level.basics")
        case .working: return L("method.level.working")
        case .advanced: return L("method.level.advanced")
        }
    }
}

extension LearnerBrief.Depth {
    var title: String {
        switch self {
        case .essentials: return L("method.depth.essentials")
        case .working: return L("method.depth.working")
        case .deep: return L("method.depth.deep")
        }
    }
}

extension LearnerBrief.Style {
    var title: String {
        switch self {
        case .balanced: return L("method.style.balanced")
        case .practice: return L("method.style.practice")
        case .theory: return L("method.style.theory")
        }
    }
}

extension CourseStatus {
    var title: String {
        switch self {
        case .active: return L("method.status.active")
        case .maintenance: return L("method.status.maintenance")
        case .paused: return L("method.status.paused")
        }
    }
}

extension MemoryLevel {
    var title: String {
        switch self {
        case .new: return L("method.memory.new")
        case .learning: return L("method.memory.learning")
        case .reviewing: return L("method.memory.reviewing")
        case .mastered: return L("method.memory.mastered")
        }
    }
}

extension LintFinding {
    /// One sentence for the learner about this finding. Rules that carry a count use plural forms.
    var message: String {
        let value: Int = self.value ?? 0
        switch rule {
        case .lessonTooBroad: return LC("method.lint.lessonTooBroad", value)
        case .lessonTooLong: return LC("method.lint.lessonTooLong", value)
        case .missingObjective: return L("method.lint.missingObjective")
        case .missingOutcome: return L("method.lint.missingOutcome")
        case .chapterTooLong: return LC("method.lint.chapterTooLong", value)
        case .noIntegration: return L("method.lint.noIntegration")
        case .difficultyJump: return LC("method.lint.difficultyJump", value)
        case .steepStart: return LF("method.lint.steepStart", value)
        case .essentialsLate: return LF("method.lint.essentialsLate", value)
        case .duplicatePoint: return L("method.lint.duplicatePoint")
        case .scopeTooSmall: return LC("method.lint.scopeTooSmall", value)
        case .scopeTooLarge: return LC("method.lint.scopeTooLarge", value)
        }
    }
}
