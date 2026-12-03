import SwiftUI

/// Today before the first course: the loop in three steps, example goals that fill in the new-goal sheet, and the way
/// to a model when none is set up.
struct TodayWelcome: View {
    let configured: Bool
    let wide: Bool
    /// Opens the new-goal sheet, with an example goal or empty.
    let create: (String) -> Void
    let setUpModel: () -> Void

    private static let exampleKeys: [String] = [
        "today.example.go", "today.example.language", "today.example.statistics", "today.example.piano",
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.xl) {
            intro
            examples
        }
    }

    private var intro: some View {
        VStack(alignment: .leading, spacing: Theme.Space.l) {
            Eyebrow(L("today.welcome.eyebrow"), tint: Theme.jade)
            Text(L("today.welcome.title"))
                .font(Theme.display(32, weight: .semibold))
                .foregroundStyle(Theme.ink)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            Text(L("today.welcome.message"))
                .font(Theme.Fonts.body)
                .foregroundStyle(Theme.inkSecondary)
                .lineSpacing(3)
                .frame(maxWidth: Theme.Layout.readingWidth, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
            steps.padding(.vertical, Theme.Space.s)
            if !configured {
                modelLine
            }
            actions
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(padding: Theme.Space.xxl, tint: Theme.jade)
    }

    @ViewBuilder private var steps: some View {
        if wide {
            HStack(alignment: .top, spacing: Theme.Space.xl) { stepItems }
        } else {
            VStack(alignment: .leading, spacing: Theme.Space.l) { stepItems }
        }
    }

    @ViewBuilder private var stepItems: some View {
        TodayWelcomeStep(number: 1, title: L("today.welcome.step1"), message: L("today.welcome.step1Detail"))
        TodayWelcomeStep(number: 2, title: L("today.welcome.step2"), message: L("today.welcome.step2Detail"))
        TodayWelcomeStep(number: 3, title: L("today.welcome.step3"), message: L("today.welcome.step3Detail"))
    }

    private var modelLine: some View {
        Label {
            Text(L("today.welcome.model"))
                .font(Theme.Fonts.callout)
                .foregroundStyle(Theme.ink)
                .fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: "sparkles").foregroundStyle(Theme.caution)
        }
        .padding(Theme.Space.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: Theme.Radius.well, style: .continuous).fill(Theme.surface.opacity(0.8)))
    }

    @ViewBuilder private var actions: some View {
        HStack(spacing: Theme.Space.s) {
            if configured {
                Button { create("") } label: {
                    Label(L("app.newGoal"), systemImage: "plus")
                }
                .buttonStyle(.boPrimaryLarge)
                .keyboardShortcut(.defaultAction)
                .accessibilityIdentifier("today.welcome.newGoal")
            } else {
                Button(action: setUpModel) {
                    Label(L("app.configureAI"), systemImage: "arrow.right")
                }
                .buttonStyle(.boPrimaryLarge)
                .keyboardShortcut(.defaultAction)
                Button { create("") } label: {
                    Label(L("app.newGoal"), systemImage: "plus")
                }
                .buttonStyle(.boSecondaryLarge)
                .accessibilityIdentifier("today.welcome.newGoal")
            }
        }
    }

    private var examples: some View {
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            SectionTitle(L("today.welcome.examples"), subtitle: L("today.welcome.examplesDetail"))
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 260), spacing: Theme.Space.m)], alignment: .leading,
                      spacing: Theme.Space.m) {
                ForEach(Self.exampleKeys, id: \.self) { key in
                    TodayExampleGoal(text: L(key)) { create(L(key)) }
                }
            }
        }
    }
}

private struct TodayWelcomeStep: View {
    let number: Int
    let title: String
    let message: String

    var body: some View {
        HStack(alignment: .top, spacing: Theme.Space.m) {
            Text(verbatim: String(number))
                .font(Theme.display(17, weight: .bold))
                .foregroundStyle(Theme.onAccent)
                .frame(width: 30, height: 30)
                .background(Circle().fill(Theme.jade))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: Theme.Space.xs) {
                Text(title)
                    .font(Theme.Fonts.title3)
                    .foregroundStyle(Theme.ink)
                    .fixedSize(horizontal: false, vertical: true)
                Text(message)
                    .font(Theme.Fonts.callout)
                    .foregroundStyle(Theme.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .accessibilityElement(children: .combine)
    }
}

private struct TodayExampleGoal: View {
    let text: String
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(alignment: .top, spacing: Theme.Space.m) {
                Image(systemName: "text.quote")
                    .foregroundStyle(Theme.jade)
                    .accessibilityHidden(true)
                Text(text)
                    .font(Theme.Fonts.body)
                    .foregroundStyle(Theme.ink)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: Theme.Space.s)
                Image(systemName: "arrow.up.forward")
                    .font(Theme.Fonts.caption.weight(.semibold))
                    .foregroundStyle(hovering ? Theme.jade : Theme.inkTertiary)
                    .accessibilityHidden(true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .card(padding: Theme.Space.l)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .accessibilityHint(Text(L("today.welcome.exampleHint")))
        .accessibilityIdentifier("today.example")
    }
}

/// Up to four courses that are not paused, as small cards that open each course home.
struct TodayGlance: View {
    let items: [TodayGlanceItem]
    let open: (Course) -> Void
    let allCourses: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.l) {
            HStack(alignment: .firstTextBaseline) {
                SectionTitle(L("today.glance.title"))
                Button(L("app.allCourses"), action: allCourses)
                    .buttonStyle(.boGhost)
                    .fixedSize()
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 210), spacing: Theme.Space.m)], alignment: .leading,
                      spacing: Theme.Space.m) {
                ForEach(items) { item in
                    TodayGlanceCard(item: item) { open(item.course) }
                }
            }
        }
    }
}

private struct TodayGlanceCard: View {
    let item: TodayGlanceItem
    let action: () -> Void
    @State private var hovering = false

    private var tint: Color { Theme.tint(for: item.course.id) }

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: Theme.Space.m) {
                HStack(alignment: .top, spacing: Theme.Space.s) {
                    HomeCourseMark(course: item.course, size: 28)
                    Text(verbatim: item.course.title)
                        .font(Theme.Fonts.bodyStrong)
                        .foregroundStyle(Theme.ink)
                        .lineLimit(2, reservesSpace: true)
                        .multilineTextAlignment(.leading)
                }
                MeterBar(value: item.fraction, tint: tint, height: 5)
                Text(next)
                    .font(Theme.Fonts.caption)
                    .foregroundStyle(Theme.inkSecondary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .card(padding: Theme.Space.l)
            .overlay(
                RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
                    .strokeBorder(tint.opacity(hovering ? 0.55 : 0), lineWidth: 1.5)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: item.course.title))
        .accessibilityValue(Text(DesignMetrics.percent(item.fraction)))
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { action() }
        .accessibilityIdentifier("today.glance.course")
    }

    private var next: String {
        guard let lesson = item.next else { return L("nav.courseComplete") }
        return LF("nav.nextLesson", lesson.title)
    }
}
