import BoLearnCore
import SwiftUI

/// The top of the course home: the way back, the course in its tint with the one button that continues it, and four
/// facts about where it stands.
struct CourseHero: View {
    let model: CourseHomeModel
    let wide: Bool
    let act: () -> Void
    let daily: (() -> Void)?

    private var course: Course { model.course }
    private var tint: Color { Theme.tint(for: course.id) }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.xl) {
            HStack(alignment: .top, spacing: Theme.Space.xl) {
                VStack(alignment: .leading, spacing: Theme.Space.m) {
                    identity
                    summary
                    CourseHeroPills(model: model)
                    actions
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                ring
            }
            HomeHairline()
            CourseHeroFacts(model: model, wide: wide)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(padding: Theme.Space.xl + Theme.Space.xs, tint: tint)
    }

    private var identity: some View {
        HStack(alignment: .top, spacing: Theme.Space.l) {
            HomeCourseMark(course: course, size: 52)
            VStack(alignment: .leading, spacing: Theme.Space.xs + 2) {
                Eyebrow(L("nav.course"), tint: tint)
                Text(verbatim: course.title)
                    .font(Theme.display(30, weight: .semibold, for: course.title))
                    .foregroundStyle(Theme.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
            }
        }
    }

    private var summary: some View {
        let text: String = course.summary ?? ""
        return Text(verbatim: text.isEmpty ? course.goal : text)
            .font(Theme.Fonts.body)
            .foregroundStyle(Theme.inkSecondary)
            .lineSpacing(2)
            .frame(maxWidth: Theme.Layout.readingWidth, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var actions: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: Theme.Space.m) {
                buttons
                nextLine
            }
            VStack(alignment: .leading, spacing: Theme.Space.s) {
                HStack(spacing: Theme.Space.m) { buttons }
                nextLine
            }
        }
        .padding(.top, Theme.Space.s)
    }

    @ViewBuilder private var buttons: some View {
        Button(action: act) {
            Label(model.action.title, systemImage: "arrow.right")
        }
        .buttonStyle(.boPrimaryLarge)
        .keyboardShortcut(.defaultAction)
        .accessibilityIdentifier("course.hero.action")
        if let daily {
            Button(action: daily) {
                Label(L("app.dailyJapanese"), systemImage: "character.bubble")
            }
            .buttonStyle(.boSecondaryLarge)
        }
    }

    @ViewBuilder private var nextLine: some View {
        if let lesson = model.action.lesson {
            Text(verbatim: lesson.title)
                .font(Theme.Fonts.callout.weight(.medium))
                .foregroundStyle(Theme.inkSecondary)
                .lineLimit(1)
        }
    }

    private var ring: some View {
        let size: CGFloat = wide ? 140 : 112
        return ProgressRing(value: model.pointFraction, tint: tint, lineWidth: 10) {
            VStack(spacing: 2) {
                Text(DesignMetrics.percent(model.pointFraction))
                    .font(Theme.display(28, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(Theme.ink)
                Text(LF("course.hero.points", model.donePoints, course.points.count))
                    .font(Theme.Fonts.caption)
                    .foregroundStyle(Theme.inkSecondary)
                    .multilineTextAlignment(.center)
                    .frame(width: 92)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(width: size, height: size)
        .accessibilityLabel(L("course.hero.pointsLabel"))
    }
}

private struct CourseHeroPills: View {
    let model: CourseHomeModel

    var body: some View {
        HStack(spacing: Theme.Space.s) {
            status
            if !model.isComplete && model.remainingMinutes > 0 {
                Pill(LF("course.hero.timeLeft", Presentation.duration(Double(model.remainingMinutes) * 60)),
                     systemImage: "clock", tint: Theme.inkSecondary)
            }
            if let target = model.plan.targetDate {
                Pill(LF("course.hero.target", HomeLayout.shortDate(target)), systemImage: "calendar",
                     tint: Theme.inkSecondary)
            }
        }
    }

    private var status: some View {
        let group: CourseGroup = model.isComplete ? .completed : CourseGroup(status: model.plan.status)
        return Pill(group.title, systemImage: group.symbol, tint: group.tint)
    }
}

/// Lessons done, essentials covered, items due for review and time studied.
private struct CourseHeroFacts: View {
    let model: CourseHomeModel
    let wide: Bool

    var body: some View {
        let columns: Int = wide ? 4 : 2
        let items: [GridItem] = Array(repeating: GridItem(.flexible(), spacing: Theme.Space.l, alignment: .topLeading),
                                      count: columns)
        LazyVGrid(columns: items, alignment: .leading, spacing: Theme.Space.l) {
            CourseHeroFact(value: fraction(model.lessonsDone, model.lessonCount), label: L("course.fact.lessons"),
                           symbol: "book.closed")
            CourseHeroFact(value: fraction(model.essentialsDone, model.essentialsTotal), label: L("course.fact.essentials"),
                           symbol: "star")
            CourseHeroFact(value: String(model.due), label: L("course.fact.due"),
                           symbol: "arrow.triangle.2.circlepath")
            CourseHeroFact(value: Presentation.duration(model.studiedSeconds), label: L("course.fact.time"),
                           symbol: "clock")
        }
    }

    private func fraction(_ done: Int, _ total: Int) -> String {
        LF("course.fact.fraction", done, total)
    }
}

private struct CourseHeroFact: View {
    let value: String
    let label: String
    let symbol: String

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.xs) {
            Text(verbatim: value)
                .font(Theme.display(24, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(Theme.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Label {
                Text(label)
                    .fixedSize(horizontal: false, vertical: true)
            } icon: {
                Image(systemName: symbol)
            }
            .font(Theme.Fonts.caption)
            .foregroundStyle(Theme.inkSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}
