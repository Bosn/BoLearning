import BoLearnCore
import SwiftUI

/// Today's minutes against the daily goal, the streak and the current week. Encouragement, not a scoreboard: no red and
/// nothing that marks a missed day.
struct TodayFocusCard: View {
    let studiedMinutes: Int
    let budget: Int
    let streak: StreakSummary
    let week: [TodayWeekDay]

    private var fraction: Double { budget <= 0 ? 0 : Double(studiedMinutes) / Double(budget) }
    private var met: Bool { studiedMinutes >= budget }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.l) {
            Eyebrow(L("today.focus.title"))
            HStack(spacing: Theme.Space.l) {
                ring
                VStack(alignment: .leading, spacing: Theme.Space.xs) {
                    Text(status)
                        .font(Theme.Fonts.bodyStrong)
                        .foregroundStyle(Theme.ink)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(LC("today.focus.goal", budget))
                        .font(Theme.Fonts.caption)
                        .foregroundStyle(Theme.inkSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("today.focus.goal")
                }
            }
            HomeHairline()
            TodayStreakLine(streak: streak)
            TodayWeekStrip(days: week)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(padding: Theme.Space.l + Theme.Space.xs)
    }

    private var ring: some View {
        ProgressRing(value: fraction, tint: met ? Theme.success : Theme.jade, lineWidth: 8) {
            VStack(spacing: 0) {
                Text(verbatim: String(studiedMinutes))
                    .font(Theme.display(26, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(Theme.ink)
                Text(LF("today.focus.ofGoal", budget))
                    .font(Theme.Fonts.caption)
                    .foregroundStyle(Theme.inkSecondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
        }
        .frame(width: 92, height: 92)
        .accessibilityLabel(L("today.focus.title"))
    }

    private var status: String {
        if met { return L("today.focus.met") }
        if studiedMinutes == 0 { return L("today.focus.notStarted") }
        return LC("today.focus.left", budget - studiedMinutes)
    }
}

private struct TodayStreakLine: View {
    let streak: StreakSummary

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s) {
            Image(systemName: "flame.fill")
                .foregroundStyle(streak.current > 0 ? Theme.ember : Theme.inkTertiary)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(Theme.Fonts.bodyStrong)
                    .foregroundStyle(Theme.ink)
                    .fixedSize(horizontal: false, vertical: true)
                if streak.longest > streak.current {
                    Text(LC("today.streak.longest", streak.longest))
                        .font(Theme.Fonts.caption)
                        .foregroundStyle(Theme.inkSecondary)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var title: String {
        if streak.current == 0 { return L("today.streak.none") }
        return LC("today.streak.days", streak.current)
    }
}

/// The current week as seven marks: studied, today, a study day to come, an open past day, or a rest day.
private struct TodayWeekStrip: View {
    let days: [TodayWeekDay]

    var body: some View {
        HStack(spacing: 0) {
            ForEach(days) { day in
                VStack(spacing: Theme.Space.xs + 2) {
                    TodayDayMark(state: day.state)
                    Text(verbatim: day.letter)
                        .font(day.isToday ? Theme.Fonts.caption.weight(.bold) : Theme.Fonts.caption)
                        .foregroundStyle(day.isToday ? Theme.jade : Theme.inkTertiary)
                }
                .frame(maxWidth: .infinity)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text(verbatim: day.name))
                .accessibilityValue(Text(day.stateName))
            }
        }
    }
}

private struct TodayDayMark: View {
    let state: TodayWeekDay.Mark
    private let size: CGFloat = 24

    var body: some View {
        ZStack {
            switch state {
            case .studied:
                Circle().fill(Theme.jade)
                Image(systemName: "checkmark")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(Theme.onAccent)
            case .today:
                Circle().strokeBorder(Theme.jade, style: StrokeStyle(lineWidth: 2, dash: [3, 2.5]))
                Circle().fill(Theme.jade).frame(width: 6, height: 6)
            case .planned:
                Circle().strokeBorder(Theme.track, lineWidth: 1.5)
            case .open:
                Circle().fill(Theme.track.opacity(0.6))
            case .rest:
                Capsule(style: .continuous).fill(Theme.inkTertiary.opacity(0.5)).frame(width: 10, height: 2)
            }
        }
        .frame(width: size, height: size)
    }
}

/// A compact account of what was actually done today.
struct TodayDoneCard: View {
    let log: TodayLog

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            Eyebrow(L("today.done.title"))
            if log.isEmpty {
                Text(L("today.done.none"))
                    .font(Theme.Fonts.callout)
                    .foregroundStyle(Theme.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                rows
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(padding: Theme.Space.l + Theme.Space.xs)
    }

    private var rows: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            if log.seconds >= 60 {
                row(LF("today.done.time", Presentation.duration(log.seconds)), symbol: "clock")
            }
            if log.lessonsFinished > 0 {
                row(LC("today.done.lessons", log.lessonsFinished), symbol: "checkmark.circle")
            }
            if log.answers > 0 {
                row(LC("today.done.answers", log.answers), symbol: "questionmark.circle")
            }
            if log.words > 0 {
                row(LC("today.done.words", log.words), symbol: "character.bubble")
            }
        }
    }

    private func row(_ text: String, symbol: String) -> some View {
        Label {
            Text(text)
                .font(Theme.Fonts.callout)
                .foregroundStyle(Theme.ink)
                .fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: symbol)
                .foregroundStyle(Theme.jade)
                .frame(width: 18)
        }
    }
}

/// Said once, quietly, when no model is set up: what still works and the one step that fixes it.
struct TodayModelNote: View {
    let setUp: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            Label {
                Text(L("today.model.title"))
                    .font(Theme.Fonts.bodyStrong)
                    .foregroundStyle(Theme.ink)
            } icon: {
                Image(systemName: "sparkles").foregroundStyle(Theme.caution)
            }
            Text(L("today.model.message"))
                .font(Theme.Fonts.callout)
                .foregroundStyle(Theme.inkSecondary)
                .fixedSize(horizontal: false, vertical: true)
            Button(L("app.configureAI"), action: setUp)
                .buttonStyle(.boGhost)
                .padding(.leading, -(Theme.Space.s + 2))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(padding: Theme.Space.l + Theme.Space.xs)
    }
}
