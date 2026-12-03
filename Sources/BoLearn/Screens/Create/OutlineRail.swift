import BoLearnCore
import SwiftUI

/// Chapters, lessons, ideas and hours, and what they mean at the learner's pace.
struct OutlineGlance: View {
    let course: Course
    let settings: PlanSettings
    var now = Date()

    var body: some View {
        let stats: OutlineStats = CurriculumLint.stats(course.outlineSummary)
        VStack(alignment: .leading, spacing: Theme.Space.l) {
            CreateCardHeader(L("creator.glance.title"))
            HStack(alignment: .top, spacing: Theme.Space.s) {
                figure(String(stats.chapters), LU("creator.glance.chapters", stats.chapters))
                figure(String(stats.lessons), LU("creator.glance.lessons", stats.lessons))
                figure(String(stats.points), LU("creator.glance.points", stats.points))
                figure(OutlineFormat.hours(minutes: stats.minutes), L("creator.glance.hours"))
            }
            .fixedSize(horizontal: false, vertical: true)
            if let pace = paceSentence(minutes: stats.minutes) {
                paceRow(pace)
            }
            if let brief = course.brief, !brief.isEmpty {
                briefPills(brief)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(padding: Theme.Space.l + 2)
    }

    private func figure(_ value: String, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: value)
                .font(Theme.display(26, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(Theme.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text(label)
                .font(Theme.Fonts.caption)
                .foregroundStyle(Theme.inkSecondary)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private func paceRow(_ sentence: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s) {
            Image(systemName: "calendar")
                .foregroundStyle(Theme.jade)
                .accessibilityHidden(true)
            Text(sentence)
                .font(Theme.Fonts.callout)
                .foregroundStyle(Theme.ink)
                .lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(Theme.Space.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: Theme.Radius.well, style: .continuous).fill(Theme.sunken))
    }

    private func briefPills(_ brief: LearnerBrief) -> some View {
        ChipFlow(spacing: Theme.Space.xs + 2) {
            if let level = brief.level { Pill(level.title, systemImage: "figure.stairs", tint: Theme.inkSecondary) }
            if let depth = brief.depth { Pill(depth.title, systemImage: "scope", tint: Theme.inkSecondary) }
            if let minutes = brief.minutesPerDay {
                Pill(LF("creator.glance.sitting", minutes), systemImage: "clock", tint: Theme.inkSecondary)
            }
            if let style = brief.style { Pill(style.title, systemImage: "slider.horizontal.3", tint: Theme.inkSecondary) }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(L("creator.glance.madeFor"))
    }

    /// "About 5 weeks at 30 minutes a sitting, five days a week. Finishing around 12 Jan if you start today."
    private func paceSentence(minutes: Int) -> String? {
        let sitting: Int = course.brief?.minutesPerDay ?? settings.dailyMinutes
        let weekdays: Int = settings.studyWeekdays.count
        guard minutes > 0, sitting > 0, weekdays > 0 else { return nil }
        let estimate: PaceEstimate = Pace.estimate(remainingMinutes: minutes, minutesPerStudyDay: sitting, settings: settings,
                                                   targetDate: nil, now: now, calendar: .current)
        guard let finish = estimate.finish else { return nil }
        let days: Int = (minutes + sitting - 1) / sitting
        let span: String
        if days <= 10 {
            span = LC("creator.glance.studyDays", days)
        } else {
            let weeks: Int = (days + weekdays - 1) / weekdays
            span = LC("creator.glance.weeks", weeks)
        }
        let rhythm: String = weekdays == 7 ? L("creator.glance.everyDay") : LC("creator.glance.daysPerWeek", weekdays)
        let pace: String = LF("creator.glance.pace", span, sitting, rhythm)
        let end: String = LF("creator.glance.finish", Presentation.date(finish))
        return pace + " " + end
    }
}

/// The structure check: findings in the learner's words, each naming its place, warnings first.
struct OutlineCheck: View {
    let course: Course
    let findings: [LintFinding]
    var onLocate: ((UUID) -> Void)?
    var onFix: (() -> Void)?
    var fixDisabled = false
    @State private var showsAll = false
    private let shortList = 3

    private var visible: [LintFinding] {
        showsAll ? ordered : Array(ordered.prefix(shortList))
    }

    private var ordered: [LintFinding] {
        let warnings: [LintFinding] = findings.filter { $0.severity == .warning }
        let notes: [LintFinding] = findings.filter { $0.severity == .note }
        return warnings + notes
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            CreateCardHeader(L("creator.check.title")) { countPill }
            if findings.isEmpty {
                sound
            } else {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(visible.enumerated()), id: \.element.id) { item in
                        if item.offset > 0 { CreateRule() }
                        OutlineFindingRow(finding: item.element, place: OutlinePlace(finding: item.element, in: course),
                                          onLocate: onLocate)
                    }
                }
                if findings.count > shortList {
                    Button(showsAll ? L("creator.check.showFewer") : LC("creator.check.showAll", findings.count)) {
                        showsAll.toggle()
                    }
                    .buttonStyle(.boGhost)
                    .padding(.leading, -(Theme.Space.s + 2))
                }
                fixAction
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(padding: Theme.Space.l + 2)
    }

    @ViewBuilder private var countPill: some View {
        if findings.isEmpty {
            Pill(L("creator.check.sound"), systemImage: "checkmark.seal.fill", tint: Theme.success)
        } else {
            Pill(LC("creator.check.count", findings.count), systemImage: "exclamationmark.triangle", tint: Theme.caution)
        }
    }

    private var sound: some View {
        Text(L("creator.check.soundDetail"))
            .font(Theme.Fonts.callout)
            .foregroundStyle(Theme.inkSecondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder private var fixAction: some View {
        if let onFix {
            VStack(alignment: .leading, spacing: Theme.Space.xs) {
                Button(action: onFix) {
                    Label(L("creator.check.fix"), systemImage: "wand.and.stars")
                }
                .buttonStyle(.boSecondary)
                .disabled(fixDisabled)
                Text(L("creator.check.fixNote"))
                    .font(Theme.Fonts.caption)
                    .foregroundStyle(Theme.inkTertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.top, Theme.Space.xs)
        }
    }
}

/// Where a finding sits in the outline, as words and as the item to scroll to.
struct OutlinePlace {
    let label: String
    let id: UUID?

    init(finding: LintFinding, in course: Course) {
        guard let chapterIndex = finding.chapter, course.chapters.indices.contains(chapterIndex) else {
            label = L("creator.check.wholeCourse")
            id = nil
            return
        }
        let chapter: Chapter = course.chapters[chapterIndex]
        if let lessonIndex = finding.lesson, chapter.lessons.indices.contains(lessonIndex) {
            let lesson: Lesson = chapter.lessons[lessonIndex]
            label = LF("creator.check.inLesson", chapterIndex + 1, lessonIndex + 1, lesson.title)
            id = lesson.id
        } else {
            label = LF("creator.check.inChapter", chapterIndex + 1, chapter.title)
            id = chapter.id
        }
    }
}

private struct OutlineFindingRow: View {
    let finding: LintFinding
    let place: OutlinePlace
    let onLocate: ((UUID) -> Void)?

    private var isWarning: Bool { finding.severity == .warning }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s + 2) {
            Image(systemName: isWarning ? "exclamationmark.triangle.fill" : "info.circle")
                .font(Theme.Fonts.caption.weight(.semibold))
                .foregroundStyle(isWarning ? Theme.caution : Theme.inkTertiary)
                .accessibilityLabel(L(isWarning ? "creator.check.warning" : "creator.check.note"))
            VStack(alignment: .leading, spacing: Theme.Space.xs) {
                placeLine
                Text(finding.message)
                    .font(Theme.Fonts.callout)
                    .foregroundStyle(Theme.ink)
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.vertical, Theme.Space.s + 2)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("creator.check.finding")
    }

    @ViewBuilder private var placeLine: some View {
        if let id = place.id, let onLocate {
            Button {
                onLocate(id)
            } label: {
                HStack(spacing: Theme.Space.xs) {
                    Text(verbatim: place.label).lineLimit(1)
                    Image(systemName: "arrow.down.right").imageScale(.small)
                }
                .font(Theme.Fonts.caption.weight(.semibold))
            }
            .buttonStyle(.plain)
            .foregroundStyle(Theme.jade)
            .help(L("creator.check.show"))
            .accessibilityHint(L("creator.check.show"))
        } else {
            Text(verbatim: place.label)
                .font(Theme.Fonts.caption.weight(.semibold))
                .foregroundStyle(Theme.inkSecondary)
                .lineLimit(1)
        }
    }
}

/// Why the route starts where it does, in the model's words to the learner.
struct OutlineRationale: View {
    let rationale: String

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            CreateCardHeader(L("creator.why.title"))
            Text(verbatim: rationale)
                .font(Theme.display(16, weight: .regular, for: rationale))
                .foregroundStyle(Theme.ink)
                .lineSpacing(4)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(padding: Theme.Space.l + 2)
    }
}

/// The completion criteria: what the learner can do when the course is done.
struct OutlineCriteria: View {
    let criteria: [String]

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            CreateCardHeader(L("creator.done.title"))
            ForEach(Array(criteria.enumerated()), id: \.offset) { item in
                HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s) {
                    Image(systemName: "checkmark.circle")
                        .foregroundStyle(Theme.jade)
                        .accessibilityHidden(true)
                    Text(verbatim: item.element)
                        .font(Theme.Fonts.callout)
                        .foregroundStyle(Theme.ink)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(padding: Theme.Space.l + 2)
    }
}

/// The skills the course builds and the level it aims for in each.
struct OutlineSkills: View {
    let branches: [SkillBranch]

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.l) {
            CreateCardHeader(L("creator.skills.title"))
            ForEach(branches) { branch in
                skill(branch)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(padding: Theme.Space.l + 2)
    }

    private func skill(_ branch: SkillBranch) -> some View {
        let target: Int = min(max(branch.targetLevel, 1), 5)
        let task: String? = branch.levels.indices.contains(target - 1) ? branch.levels[target - 1] : nil
        return VStack(alignment: .leading, spacing: Theme.Space.s - 2) {
            HStack(alignment: .firstTextBaseline) {
                Text(verbatim: branch.title)
                    .font(Theme.Fonts.bodyStrong)
                    .foregroundStyle(Theme.ink)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: Theme.Space.s)
                Text(LF("creator.skills.target", levelName(target)))
                    .font(Theme.Fonts.caption)
                    .foregroundStyle(Theme.inkSecondary)
                    .lineLimit(1)
            }
            LevelMeter(level: 0, target: target, tint: Theme.levels[target])
            if let task, !task.isEmpty {
                Text(verbatim: task)
                    .font(Theme.Fonts.caption)
                    .foregroundStyle(Theme.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
