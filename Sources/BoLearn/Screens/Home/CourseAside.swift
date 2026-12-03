import BoLearnCore
import SwiftUI

/// Beside the route: the course's plan, why the route looks as it does, when it is done, its skills and its memory.
struct CourseAside: View {
    let model: CourseHomeModel
    let now: Date
    let setStatus: (CourseStatus) -> Void
    let setTarget: (Date?) -> Void
    let challenge: (SkillBranch) -> Void

    private var course: Course { model.course }
    private var tint: Color { Theme.tint(for: course.id) }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.l) {
            CoursePlanCard(model: model, now: now, setStatus: setStatus, setTarget: setTarget)
            if let rationale = course.rationale, !rationale.isEmpty {
                CourseAsideCard(title: L("course.aside.why")) {
                    Text(verbatim: rationale)
                        .font(Theme.Fonts.callout)
                        .foregroundStyle(Theme.ink)
                        .lineSpacing(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            if !course.criteria.isEmpty {
                CourseAsideCard(title: L("course.aside.doneWhen")) { criteria }
            }
            if !course.branches.isEmpty {
                CourseAsideCard(title: L("nav.skills")) { skills }
            }
            if !course.points.isEmpty {
                CourseAsideCard(title: L("course.memory.title")) { CourseMemory(counts: model.memory) }
            }
        }
    }

    private var criteria: some View {
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            ForEach(Array(course.criteria.enumerated()), id: \.offset) { item in
                Label {
                    Text(verbatim: item.element)
                        .font(Theme.Fonts.callout)
                        .foregroundStyle(Theme.ink)
                        .fixedSize(horizontal: false, vertical: true)
                } icon: {
                    Image(systemName: "checkmark.circle").foregroundStyle(tint)
                }
            }
        }
    }

    private var skills: some View {
        VStack(alignment: .leading, spacing: Theme.Space.l) {
            ForEach(course.branches) { branch in
                CourseSkillRow(branch: branch, level: model.levels[branch.id] ?? 0, tint: tint) { challenge(branch) }
            }
        }
    }
}

/// A titled card in the side column.
private struct CourseAsideCard<Content: View>: View {
    let title: String
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            Eyebrow(title)
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(padding: Theme.Space.l + Theme.Space.xs)
    }
}

/// The course's place in the daily plan: its status, an optional target date and the projected finish.
private struct CoursePlanCard: View {
    let model: CourseHomeModel
    let now: Date
    let setStatus: (CourseStatus) -> Void
    let setTarget: (Date?) -> Void

    private var status: CourseStatus { model.plan.status }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            Eyebrow(L("course.plan.title"))
            Picker(L("course.plan.title"), selection: statusBinding) {
                ForEach(CourseStatus.allCases, id: \.self) { option in
                    Text(option.title).tag(option)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .accessibilityIdentifier("course.plan.status")
            Text(explanation)
                .font(Theme.Fonts.callout)
                .foregroundStyle(Theme.inkSecondary)
                .fixedSize(horizontal: false, vertical: true)
            HomeHairline()
            target
            CourseProjection(model: model)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(padding: Theme.Space.l + Theme.Space.xs)
    }

    private var statusBinding: Binding<CourseStatus> {
        Binding(get: { status }, set: { setStatus($0) })
    }

    private var explanation: String {
        switch status {
        case .active: return L("course.plan.active")
        case .maintenance: return L("course.plan.maintenance")
        case .paused: return L("course.plan.paused")
        }
    }

    @ViewBuilder private var target: some View {
        if let date = model.plan.targetDate {
            HStack(spacing: Theme.Space.s) {
                Text(L("course.plan.targetLabel"))
                    .font(Theme.Fonts.callout.weight(.medium))
                    .foregroundStyle(Theme.ink)
                Spacer(minLength: Theme.Space.xs)
                DatePicker(L("course.plan.targetLabel"), selection: binding(date), displayedComponents: .date)
                    .labelsHidden()
                    .datePickerStyle(.compact)
                    .fixedSize()
            }
            Button(L("course.plan.removeTarget")) { setTarget(nil) }
                .buttonStyle(.boGhost)
                .padding(.leading, -(Theme.Space.s + 2))
        } else {
            Button {
                setTarget(Self.suggestedTarget(model: model, now: now))
            } label: {
                Label(L("course.plan.addTarget"), systemImage: "calendar.badge.plus")
            }
            .buttonStyle(.boGhost)
            .padding(.leading, -(Theme.Space.s + 2))
        }
    }

    private func binding(_ date: Date) -> Binding<Date> {
        Binding(get: { date }, set: { setTarget($0) })
    }

    /// The projected finish when there is one, else four weeks from now.
    static func suggestedTarget(model: CourseHomeModel, now: Date) -> Date {
        if let finish = model.pace.finish { return finish }
        return now.addingTimeInterval(28 * 24 * 3600)
    }
}

/// The projection in a sentence, and whether it meets the target date.
private struct CourseProjection: View {
    let model: CourseHomeModel

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            ForEach(Array(lines.enumerated()), id: \.offset) { item in
                Label {
                    Text(item.element.text)
                        .font(Theme.Fonts.callout)
                        .foregroundStyle(Theme.ink)
                        .fixedSize(horizontal: false, vertical: true)
                } icon: {
                    Image(systemName: item.element.symbol).foregroundStyle(item.element.tint)
                }
            }
        }
    }

    private struct Line {
        let text: String
        let symbol: String
        let tint: Color
    }

    private var lines: [Line] {
        if model.isComplete { return [Line(text: L("nav.courseComplete"), symbol: "checkmark.seal", tint: Theme.success)] }
        guard model.plan.status == .active else {
            return [Line(text: L("course.plan.noProjection"), symbol: "calendar", tint: Theme.inkSecondary)]
        }
        guard let finish = model.pace.finish else {
            return [Line(text: L("course.plan.noStudyDays"), symbol: "calendar", tint: Theme.inkSecondary)]
        }
        let projection: String = LF("course.plan.projection", model.minutesPerStudyDay, HomeLayout.longDate(finish))
        var lines: [Line] = [Line(text: projection, symbol: "calendar", tint: Theme.inkSecondary)]
        guard model.plan.targetDate != nil else { return lines }
        if model.pace.daysBehind > 0 {
            lines.append(Line(text: LC("course.plan.behind", model.pace.daysBehind), symbol: "hourglass",
                              tint: Theme.caution))
            if let required = model.pace.requiredMinutesPerStudyDay {
                lines.append(Line(text: LC("course.plan.required", required), symbol: "lightbulb", tint: Theme.caution))
            }
        } else {
            lines.append(Line(text: L("course.plan.meetsTarget"), symbol: "checkmark.circle", tint: Theme.success))
        }
        return lines
    }
}

/// A skill with its current and target level, what the next level asks for, and the challenge that proves it.
private struct CourseSkillRow: View {
    let branch: SkillBranch
    let level: Int
    let tint: Color
    let challenge: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: branch.title)
                    .font(Theme.Fonts.bodyStrong)
                    .foregroundStyle(Theme.ink)
                    .fixedSize(horizontal: false, vertical: true)
                Text(LF("course.skill.levels", levelName(level), levelName(branch.targetLevel)))
                    .font(Theme.Fonts.caption)
                    .foregroundStyle(Theme.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            LevelMeter(level: level, target: branch.targetLevel, tint: tint)
            if let next = nextLevel {
                Text(LF("course.skill.next", next))
                    .font(Theme.Fonts.caption)
                    .foregroundStyle(Theme.inkSecondary)
                    .lineLimit(3)
                    .fixedSize(horizontal: false, vertical: true)
                Button(action: challenge) {
                    Label(L("course.skill.challenge"), systemImage: "bolt")
                }
                .buttonStyle(.boGhost)
                .padding(.leading, -(Theme.Space.s + 2))
            }
        }
    }

    private var nextLevel: String? {
        guard level < 5, level < branch.levels.count else { return nil }
        let text: String = branch.levels[level]
        return text.isEmpty ? nil : text
    }
}

/// The course's knowledge points by memory level, as one segmented bar with a legend.
private struct CourseMemory: View {
    let counts: MemoryCounts

    private static let levels: [MemoryLevel] = [.new, .learning, .reviewing, .mastered]

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            bar
            legend
        }
    }

    private var total: Int { Self.levels.reduce(0) { $0 + counts[$1] } }

    private var bar: some View {
        GeometryReader { proxy in
            HStack(spacing: 2) {
                ForEach(Self.levels.filter { counts[$0] > 0 }, id: \.self) { level in
                    Rectangle()
                        .fill(Self.color(level))
                        .frame(width: width(level, in: proxy.size.width))
                }
            }
            .frame(width: proxy.size.width, alignment: .leading)
            .clipShape(Capsule(style: .continuous))
        }
        .frame(height: 10)
        .background(Capsule(style: .continuous).fill(Theme.track))
        .accessibilityHidden(true)
    }

    private func width(_ level: MemoryLevel, in width: CGFloat) -> CGFloat {
        let shown: Int = Self.levels.filter { counts[$0] > 0 }.count
        let available: CGFloat = max(0, width - CGFloat(max(0, shown - 1)) * 2)
        return available * CGFloat(counts[level]) / CGFloat(max(1, total))
    }

    private var legend: some View {
        LazyVGrid(columns: [GridItem(.flexible(), alignment: .leading), GridItem(.flexible(), alignment: .leading)],
                  alignment: .leading, spacing: Theme.Space.s) {
            ForEach(Self.levels, id: \.self) { level in
                HStack(spacing: Theme.Space.s) {
                    Circle().fill(Self.color(level)).frame(width: 8, height: 8)
                    Text(level.title)
                        .foregroundStyle(Theme.inkSecondary)
                    Text(verbatim: String(counts[level]))
                        .monospacedDigit()
                        .foregroundStyle(Theme.ink)
                }
                .font(Theme.Fonts.caption)
                .accessibilityElement(children: .combine)
            }
        }
    }

    static func color(_ level: MemoryLevel) -> Color {
        switch level {
        case .new: return Theme.inkTertiary.opacity(0.45)
        case .learning: return Theme.caution
        case .reviewing: return Theme.review
        case .mastered: return Theme.success
        }
    }
}
