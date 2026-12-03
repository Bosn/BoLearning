import BoLearnCore
import SwiftUI

/// The dominant element of Today: the first block of the plan, why it comes first, how long it takes, and the page's
/// one primary button.
struct TodayHero: View {
    let step: TodayStep
    let tone: TodayTone
    /// Minutes left of today's goal; 0 once it is met.
    let minutesLeft: Int
    let wide: Bool
    let start: () -> Void
    let openCourse: (() -> Void)?

    var body: some View {
        HStack(alignment: .top, spacing: Theme.Space.xl) {
            VStack(alignment: .leading, spacing: Theme.Space.m) {
                TodayToneLine(tone: tone)
                Eyebrow(step.eyebrow, tint: step.tint)
                title
                context
                Text(step.reason)
                    .font(Theme.Fonts.body)
                    .foregroundStyle(Theme.inkSecondary)
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
                actions
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if wide {
                TodayHeroMinutes(minutes: step.minutes, minutesLeft: minutesLeft, tint: step.tint)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(padding: Theme.Space.xl + Theme.Space.xs, tint: step.tint)
    }

    private var title: some View {
        let font: Font = Theme.display(30, weight: .semibold, for: step.titleIsContent ? step.title : nil)
        return Text(verbatim: step.title)
            .font(font)
            .foregroundStyle(Theme.ink)
            .lineLimit(3)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityAddTraits(.isHeader)
    }

    private var context: some View {
        HStack(spacing: Theme.Space.s) {
            if let course = step.course {
                HomeCourseMark(course: course, size: 22)
            }
            Text(verbatim: step.context)
                .font(Theme.Fonts.callout.weight(.medium))
                .foregroundStyle(Theme.inkSecondary)
                .lineLimit(1)
            if !wide {
                Pill(LC("today.minutes", step.minutes), systemImage: "clock", tint: Theme.inkSecondary)
            }
        }
    }

    private var actions: some View {
        HStack(spacing: Theme.Space.s) {
            Button(action: start) {
                Label(step.actionTitle, systemImage: "arrow.right")
            }
            .buttonStyle(.boPrimaryLarge)
            .keyboardShortcut(.defaultAction)
            .accessibilityHint(Text(verbatim: step.title))
            .accessibilityIdentifier("today.hero.start")
            if let openCourse {
                Button(L("today.action.openCourse"), action: openCourse)
                    .buttonStyle(.boGhost)
            }
        }
        .padding(.top, Theme.Space.s)
    }
}

/// The minutes of the next step set large, with how they sit in what is left of the day.
private struct TodayHeroMinutes: View {
    let minutes: Int
    let minutesLeft: Int
    let tint: Color

    var body: some View {
        VStack(alignment: .trailing, spacing: Theme.Space.xs) {
            Text(verbatim: String(minutes))
                .font(Theme.display(54, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(tint)
            Text(LU("today.hero.minutesUnit", minutes))
                .font(Theme.Fonts.callout.weight(.semibold))
                .foregroundStyle(Theme.ink)
            Text(fit)
                .font(Theme.Fonts.caption)
                .foregroundStyle(Theme.inkSecondary)
                .multilineTextAlignment(.trailing)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(width: 150, alignment: .trailing)
        .accessibilityElement(children: .combine)
    }

    private var fit: String {
        if minutesLeft <= 0 { return L("today.hero.extra") }
        return LC("today.hero.fits", minutesLeft)
    }
}

/// One quiet line that sets the day's tone: a rest day, or a goal already met. Draws nothing on an ordinary day.
struct TodayToneLine: View {
    let tone: TodayTone

    var body: some View {
        switch tone {
        case .normal:
            EmptyView()
        case .restDay:
            line(L("today.tone.rest"), symbol: "leaf", tint: Theme.success)
        case .goalMet:
            line(L("today.tone.goalMet"), symbol: "checkmark.seal.fill", tint: Theme.success)
        }
    }

    private func line(_ text: String, symbol: String, tint: Color) -> some View {
        Label {
            Text(text)
                .font(Theme.Fonts.callout.weight(.medium))
                .foregroundStyle(Theme.ink)
                .fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: symbol).foregroundStyle(tint)
        }
        .padding(.horizontal, Theme.Space.m)
        .padding(.vertical, Theme.Space.s)
        .background(Capsule(style: .continuous).fill(Theme.surface.opacity(0.7)))
        .overlay(Capsule(style: .continuous).strokeBorder(Theme.hairline, lineWidth: 1))
    }
}

/// Today when nothing is planned: every active course is up to date, finished or paused.
struct TodayCaughtUp: View {
    let pausedCourses: Int
    let openMap: () -> Void
    let newGoal: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: Theme.Space.xl) {
            IconBadge(systemImage: "checkmark.seal.fill", tint: Theme.jade, size: 56)
            VStack(alignment: .leading, spacing: Theme.Space.m) {
                Eyebrow(L("today.caughtUp.eyebrow"), tint: Theme.jade)
                Text(L("today.caughtUp.title"))
                    .font(Theme.display(28, weight: .semibold))
                    .foregroundStyle(Theme.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                Text(message)
                    .font(Theme.Fonts.body)
                    .foregroundStyle(Theme.inkSecondary)
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
                actions
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(padding: Theme.Space.xl + Theme.Space.xs, tint: Theme.jade)
    }

    private var message: String {
        if pausedCourses > 0 { return LC("today.caughtUp.paused", pausedCourses) }
        return L("today.caughtUp.message")
    }

    private var actions: some View {
        HStack(spacing: Theme.Space.s) {
            Button(action: openMap) {
                Label(L("today.caughtUp.challenge"), systemImage: "point.3.connected.trianglepath.dotted")
            }
            .buttonStyle(.boPrimaryLarge)
            .keyboardShortcut(.defaultAction)
            Button(action: newGoal) {
                Label(L("app.newGoal"), systemImage: "plus")
            }
            .buttonStyle(.boSecondaryLarge)
        }
        .padding(.top, Theme.Space.s)
    }
}
