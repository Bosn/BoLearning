import BoLearnCore
import SwiftUI

/// How a lesson differs between the current outline and a proposed revision.
enum OutlineChange: Equatable {
    case added, changed, removed

    var title: String {
        switch self {
        case .added: return L("creator.change.added")
        case .changed: return L("creator.change.changed")
        case .removed: return L("creator.change.removed")
        }
    }

    var systemImage: String {
        switch self {
        case .added: return "plus.circle"
        case .changed: return "pencil.circle"
        case .removed: return "archivebox"
        }
    }

    var tint: Color {
        switch self {
        case .added: return Theme.success
        case .changed: return Theme.caution
        case .removed: return Theme.inkSecondary
        }
    }
}

/// The course route to read: every chapter as a milestone with its lessons.
struct OutlineRoute: View {
    let course: Course
    @Binding var collapsed: Set<UUID>

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.l) {
            ForEach(Array(course.chapters.enumerated()), id: \.element.id) { item in
                ChapterMilestone(chapter: item.element, number: item.offset + 1, branches: course.branches,
                                 collapsed: $collapsed)
                    .id(item.element.id)
            }
        }
    }
}

/// One chapter: its number, title, outcome and key ideas, then its lessons. The title collapses the chapter.
struct ChapterMilestone: View {
    let chapter: Chapter
    let number: Int
    let branches: [SkillBranch]
    @Binding var collapsed: Set<UUID>
    var changes: [UUID: OutlineChange] = [:]

    private var minutes: Int {
        chapter.lessons.reduce(0) { $0 + ($1.estimatedMinutes ?? CurriculumLint.defaultLessonMinutes) }
    }

    var body: some View {
        let isCollapsed: Bool = collapsed.contains(chapter.id)
        HStack(alignment: .top, spacing: Theme.Space.l) {
            OutlineMilestoneMark(number: number)
            VStack(alignment: .leading, spacing: Theme.Space.s + 2) {
                Eyebrow(meta)
                OutlineDisclosureTitle(title: chapter.title, id: chapter.id,
                                       font: Theme.display(20, weight: .semibold, for: chapter.title), collapsed: $collapsed)
                if !isCollapsed {
                    details
                    lessons
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(padding: Theme.Space.l + 2)
    }

    private var meta: String {
        let count: String = LC("creator.outline.lessonCount", chapter.lessons.count)
        let time: String = OutlineFormat.duration(minutes: minutes)
        return LF("creator.outline.chapterMeta", number, count, time)
    }

    @ViewBuilder private var details: some View {
        if let outcome = chapter.outcome, !outcome.isEmpty {
            HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s) {
                Image(systemName: "flag.checkered")
                    .font(Theme.Fonts.caption.weight(.semibold))
                    .foregroundStyle(Theme.jade)
                    .accessibilityHidden(true)
                Text(verbatim: outcome)
                    .font(Theme.Fonts.bodyStrong)
                    .foregroundStyle(Theme.ink)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel(LF("creator.outline.outcomeLabel", outcome))
        }
        if !chapter.summary.isEmpty {
            Text(verbatim: chapter.summary)
                .font(Theme.Fonts.callout)
                .foregroundStyle(Theme.inkSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var lessons: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(chapter.lessons.enumerated()), id: \.element.id) { item in
                CreateRule()
                OutlineLessonRow(lesson: item.element, number: LF("creator.outline.lessonNumber", number, item.offset + 1),
                                 branches: branches, change: changes[item.element.id], collapsed: $collapsed)
                    .id(item.element.id)
            }
        }
        .padding(.top, Theme.Space.xs)
    }
}

/// The numbered milestone marker beside a chapter.
private struct OutlineMilestoneMark: View {
    let number: Int

    var body: some View {
        Text(verbatim: String(number))
            .font(Theme.display(17, weight: .semibold))
            .monospacedDigit()
            .foregroundStyle(Theme.jade)
            .frame(width: 34, height: 34)
            .background(Circle().fill(Theme.soft(Theme.jade)))
            .overlay(Circle().strokeBorder(Theme.jade.opacity(0.35), lineWidth: 1))
            .accessibilityHidden(true)
    }
}

/// A lesson: number, title, kind, minutes and difficulty, then its objective and knowledge points.
struct OutlineLessonRow: View {
    let lesson: Lesson
    let number: String
    let branches: [SkillBranch]
    var change: OutlineChange?
    @Binding var collapsed: Set<UUID>

    var body: some View {
        let isCollapsed: Bool = collapsed.contains(lesson.id)
        HStack(alignment: .firstTextBaseline, spacing: Theme.Space.m) {
            Text(verbatim: number)
                .font(Theme.Fonts.caption.monospacedDigit())
                .foregroundStyle(Theme.inkTertiary)
                .frame(width: 30, alignment: .leading)
            VStack(alignment: .leading, spacing: Theme.Space.s) {
                header
                if !isCollapsed {
                    objective
                    points
                }
            }
        }
        .padding(.vertical, Theme.Space.m)
        .opacity(change == .removed ? 0.6 : 1)
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s) {
            OutlineDisclosureTitle(title: lesson.title, id: lesson.id, font: Theme.Fonts.bodyStrong, collapsed: $collapsed)
            if let change {
                Pill(change.title, systemImage: change.systemImage, tint: change.tint)
            }
            OutlineKindPill(kind: lesson.kind)
            if let minutes = lesson.estimatedMinutes {
                Text(LF("creator.minutes", minutes))
                    .font(Theme.Fonts.caption.monospacedDigit())
                    .foregroundStyle(Theme.inkSecondary)
                    .fixedSize()
            }
            DifficultyDots(level: lesson.difficultyLevel)
        }
    }

    @ViewBuilder private var objective: some View {
        if let objective = lesson.objective, !objective.isEmpty {
            Text(verbatim: objective)
                .font(Theme.Fonts.callout)
                .foregroundStyle(Theme.inkSecondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.leading, 18)
        }
    }

    private var points: some View {
        VStack(alignment: .leading, spacing: Theme.Space.xs + 2) {
            ForEach(lesson.points) { point in
                OutlinePointRow(point: point, skill: branches.first { $0.id == point.branchID }?.title)
            }
        }
        .padding(.leading, 18)
    }
}

/// A knowledge point with its priority and the skill it builds.
private struct OutlinePointRow: View {
    let point: KnowledgePoint
    let skill: String?

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s) {
            PriorityMark(priority: point.priority)
            Text(verbatim: point.title)
                .font(Theme.Fonts.callout)
                .foregroundStyle(Theme.ink)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .layoutPriority(1)
            if let skill {
                Text(verbatim: skill)
                    .font(Theme.Fonts.caption)
                    .foregroundStyle(Theme.inkTertiary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(maxWidth: 160, alignment: .trailing)
            }
        }
    }
}

/// A pill for a lab or checkpoint. A concept lesson, the usual kind, carries none.
struct OutlineKindPill: View {
    let kind: LessonKind?

    var body: some View {
        switch kind ?? .concept {
        case .concept:
            EmptyView()
        case .lab:
            Pill(LessonKind.lab.title, systemImage: "hammer", tint: Theme.jade)
        case .checkpoint:
            Pill(LessonKind.checkpoint.title, systemImage: "checkmark.seal", tint: Theme.courseTints[1])
        }
    }
}

/// Numbers and durations as the outline shows them.
enum OutlineFormat {
    /// "45 min" under an hour, otherwise "2 h 30 min" in the interface language.
    static func duration(minutes: Int) -> String {
        if minutes < 60 { return LF("creator.minutes", minutes) }
        let hours: Int = minutes / 60
        let rest: Int = minutes % 60
        if rest == 0 { return LF("creator.hours", hours) }
        return LF("creator.hoursMinutes", hours, rest)
    }

    /// Hours with at most one decimal, such as "6.5".
    static func hours(minutes: Int) -> String {
        let value: Double = (Double(minutes) / 30).rounded() / 2
        return value.formatted(.number.precision(.fractionLength(0...1)).locale(Presentation.locale))
    }
}
