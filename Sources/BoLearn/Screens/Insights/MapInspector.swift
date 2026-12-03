import BoLearnCore
import SwiftUI

/// The side panel for the selected node: a course's outcomes, a skill's levels and evidence, or a point's state.
struct MapInspector: View {
    let node: MapNode
    let context: MapContext
    let close: () -> Void
    let openCourse: (Course) -> Void
    let openLesson: (Course, Lesson) -> Void
    let challenge: (SkillBranch) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Eyebrow(L(eyebrow), tint: Theme.tint(for: node.course.id))
                Spacer()
                Button(action: close) {
                    Image(systemName: "xmark")
                        .font(Theme.Fonts.caption.weight(.bold))
                        .foregroundStyle(Theme.inkSecondary)
                        .frame(width: 24, height: 24)
                        .background(Theme.sunken, in: Circle())
                }
                .buttonStyle(.plain)
                .help(L("app.close"))
                .accessibilityLabel(L("app.close"))
                .keyboardShortcut(.cancelAction)
            }
            .padding([.horizontal, .top], Theme.Space.xl)
            ScrollView {
                details
                    .padding(Theme.Space.xl)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .background(Theme.surface)
    }

    private var eyebrow: String {
        switch node.kind {
        case .course: return "map.inspector.course"
        case .skill: return "map.inspector.skill"
        case .point: return "map.inspector.point"
        }
    }

    @ViewBuilder
    private var details: some View {
        if let point = node.point {
            MapPointDetails(course: node.course, point: point, context: context, openLesson: openLesson)
        } else if let branch = node.branch {
            MapSkillDetails(course: node.course, branch: branch, context: context, challenge: challenge)
        } else {
            MapCourseDetails(course: node.course, open: { openCourse(node.course) })
        }
    }
}

private struct MapCourseDetails: View {
    let course: Course
    let open: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.l) {
            Text(verbatim: course.title)
                .font(Theme.display(22, weight: .semibold, for: course.title))
                .foregroundStyle(Theme.ink)
                .fixedSize(horizontal: false, vertical: true)
            if !course.criteria.isEmpty {
                VStack(alignment: .leading, spacing: Theme.Space.s) {
                    Text(L("nav.doneWhen"))
                        .font(Theme.Fonts.bodyStrong)
                        .foregroundStyle(Theme.ink)
                    ForEach(Array(course.criteria.enumerated()), id: \.offset) { entry in
                        Label { Text(verbatim: entry.element) } icon: { Image(systemName: "checkmark.circle") }
                            .font(Theme.Fonts.callout)
                            .foregroundStyle(Theme.inkSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            Button(action: open) {
                Label(L("nav.courseHome"), systemImage: "arrow.right")
            }
            .buttonStyle(.boPrimary)
        }
    }
}

private struct MapSkillDetails: View {
    let course: Course
    let branch: SkillBranch
    let context: MapContext
    let challenge: (SkillBranch) -> Void

    var body: some View {
        let level: Int = context.level(branch, in: course)
        VStack(alignment: .leading, spacing: Theme.Space.l) {
            Text(verbatim: branch.title)
                .font(Theme.display(22, weight: .semibold, for: branch.title))
                .foregroundStyle(Theme.ink)
                .fixedSize(horizontal: false, vertical: true)
            VStack(alignment: .leading, spacing: Theme.Space.s) {
                LevelMeter(level: level, target: branch.targetLevel, tint: Theme.levels[max(1, min(5, level))])
                Text(LF("map.skill.level", levelName(level), levelName(branch.targetLevel)))
                    .font(Theme.Fonts.callout)
                    .foregroundStyle(Theme.inkSecondary)
            }
            levels(current: level)
            evidence
            Button {
                challenge(branch)
            } label: {
                Label(L("app.challenge"), systemImage: "flag.checkered")
            }
            .buttonStyle(.boPrimary)
            Text(L("app.challengeRule"))
                .font(Theme.Fonts.caption)
                .foregroundStyle(Theme.inkTertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func levels(current: Int) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            ForEach(Array(branch.levels.prefix(5).enumerated()), id: \.offset) { entry in
                let step: Int = entry.offset + 1
                HStack(alignment: .top, spacing: Theme.Space.s) {
                    Image(systemName: symbol(step, current: current))
                        .font(Theme.Fonts.callout)
                        .foregroundStyle(step <= current ? Theme.levels[step] : Theme.inkTertiary)
                        .frame(width: 16)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(name(step))
                            .font(Theme.Fonts.caption.weight(.semibold))
                            .foregroundStyle(Theme.ink)
                        Text(verbatim: entry.element)
                            .font(Theme.Fonts.callout)
                            .foregroundStyle(Theme.inkSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .accessibilityElement(children: .combine)
            }
        }
    }

    private func symbol(_ step: Int, current: Int) -> String {
        if step <= current { return "checkmark.circle.fill" }
        return step == branch.targetLevel ? "flag" : "circle"
    }

    private func name(_ step: Int) -> String {
        guard step == branch.targetLevel else { return levelName(step) }
        return levelName(step) + " · " + L("app.targetLevel")
    }

    @ViewBuilder
    private var evidence: some View {
        let events: [StudyEvent] = context.evidence(branch, in: course)
        if !events.isEmpty {
            VStack(alignment: .leading, spacing: Theme.Space.xs) {
                Text(L("map.skill.evidence"))
                    .font(Theme.Fonts.bodyStrong)
                    .foregroundStyle(Theme.ink)
                ForEach(events.suffix(3)) { event in
                    let level: Int = Int(event.details["level"] ?? "") ?? 0
                    Label(levelName(level) + " · " + Presentation.date(event.date, time: true), systemImage: "rosette")
                        .font(Theme.Fonts.callout)
                        .foregroundStyle(Theme.inkSecondary)
                }
            }
        }
    }
}

private struct MapPointDetails: View {
    let course: Course
    let point: KnowledgePoint
    let context: MapContext
    let openLesson: (Course, Lesson) -> Void

    var body: some View {
        let state: MapPointState = context.state(of: point, in: course)
        let lesson: Lesson? = context.lesson(for: point, in: course)
        VStack(alignment: .leading, spacing: Theme.Space.l) {
            Text(verbatim: point.title)
                .font(Theme.display(22, weight: .semibold, for: point.title))
                .foregroundStyle(Theme.ink)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: Theme.Space.s) {
                PriorityMark(priority: point.priority)
                Pill(state.detail, systemImage: state.symbol, tint: state.tint)
            }
            if case .reviewing(let strength) = state {
                VStack(alignment: .leading, spacing: Theme.Space.xs) {
                    Text(L("map.point.strength"))
                        .font(Theme.Fonts.caption)
                        .foregroundStyle(Theme.inkSecondary)
                    MeterBar(value: strength, tint: Theme.review)
                }
            }
            facts(lesson: lesson)
            if let lesson {
                Button {
                    openLesson(course, lesson)
                } label: {
                    Label(L("map.point.openLesson"), systemImage: "book")
                }
                .buttonStyle(.boPrimary)
            }
        }
    }

    private func facts(lesson: Lesson?) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            if let lesson { fact(L("map.point.lesson"), lesson.title) }
            if let key = context.lessonStatusKey(of: point, in: course) { fact(L("map.point.status"), L(key)) }
            fact(L("map.point.nextReview"), nextReview)
        }
    }

    private var nextReview: String {
        guard let date = context.nextReview(of: point, in: course) else { return L("map.point.noReview") }
        let days: Int = ReviewWords.days(until: date, now: context.now)
        if days <= 0 { return L("map.state.due") }
        return ReviewWords.when(days: days) + " · " + ReviewWords.day(date)
    }

    private func fact(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(label)
                .font(Theme.Fonts.caption)
                .foregroundStyle(Theme.inkTertiary)
            Text(verbatim: value)
                .font(Theme.Fonts.callout)
                .foregroundStyle(Theme.ink)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }
}
