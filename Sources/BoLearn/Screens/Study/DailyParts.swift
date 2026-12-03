import Charts
import SwiftUI

/// What today's Japanese session holds.
struct DailySummary: Equatable {
    var reviews: Int
    var newWords: Int
    var sceneSteps: Int
    var remaining: Int
}

/// The top of daily Japanese: the course, what today holds, and the session settings and tutor controls.
struct DailyHeader<Settings: View>: View {
    let course: Course
    let summary: DailySummary
    let placement: Bool
    @Binding var showSettings: Bool
    let showsTutorToggle: Bool
    let tutorOn: Bool
    let toggleTutor: () -> Void
    @ViewBuilder let settings: () -> Settings

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            HStack(alignment: .center, spacing: Theme.Space.s) {
                Eyebrow(course.title, tint: Theme.tint(for: course.id))
                Spacer(minLength: Theme.Space.s)
                settingsButton
                if showsTutorToggle {
                    StudyPanelToggle(title: L("lesson.panel.tutor"), symbol: "bubble.left.and.text.bubble.right",
                                     on: tutorOn, action: toggleTutor)
                }
            }
            Text(L("ex.daily"))
                .font(Theme.Fonts.display)
                .foregroundStyle(Theme.ink)
                .accessibilityAddTraits(.isHeader)
            Text(L(placement ? "practice.daily.placementNote" : "practice.daily.order"))
                .font(Theme.Fonts.body)
                .foregroundStyle(Theme.inkSecondary)
                .fixedSize(horizontal: false, vertical: true)
            if !placement { pills }
        }
    }

    private var settingsButton: some View {
        Button { showSettings.toggle() } label: {
            Label(L("practice.daily.settingsButton"), systemImage: "slider.horizontal.3")
        }
        .buttonStyle(GhostButtonStyle(tint: Theme.inkSecondary))
        .popover(isPresented: $showSettings, arrowEdge: .bottom) { settings() }
        .help(L("practice.daily.settings"))
    }

    private var pills: some View {
        HStack(spacing: Theme.Space.s) {
            if summary.reviews > 0 {
                Pill(LC("practice.daily.reviews", summary.reviews), systemImage: "arrow.triangle.2.circlepath",
                     tint: Theme.ember)
            }
            if summary.newWords > 0 {
                Pill(LC("practice.daily.new", summary.newWords), systemImage: "sparkle", tint: Theme.jade)
            }
            if summary.sceneSteps > 0 {
                Pill(LC("practice.daily.scene", summary.sceneSteps), systemImage: "bubble.left.and.bubble.right",
                     tint: Theme.review)
            }
        }
    }
}

struct DailyCardHeader: View {
    let kind: String
    let symbol: String
    let deferred: Bool
    let remaining: Int

    var body: some View {
        HStack(alignment: .center, spacing: Theme.Space.s) {
            Label {
                Eyebrow(kind, tint: Theme.jade)
            } icon: {
                Image(systemName: symbol)
                    .font(Theme.Fonts.caption.weight(.semibold))
                    .foregroundStyle(Theme.jade)
            }
            if deferred {
                Pill(L("feedback.deferred"), systemImage: "clock", tint: Theme.inkSecondary)
            }
            Spacer(minLength: Theme.Space.s)
            Text(LC("practice.daily.left", remaining))
                .font(Theme.Fonts.caption.monospacedDigit())
                .foregroundStyle(Theme.inkSecondary)
        }
    }
}

/// The end of a session: what was done and when the next words are due. After a placement check, its score and the
/// way into the daily session.
struct DailyFinish: View {
    let placement: Bool
    let done: Int
    let tested: Int
    let familiar: Int
    let nextDue: Date?
    let startDaily: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.l) {
            IconBadge(systemImage: placement ? "scope" : "checkmark.seal", tint: Theme.success, size: 48)
            VStack(alignment: .leading, spacing: Theme.Space.s) {
                Text(L(placement ? "ex.placementDone" : "ex.dailyDone"))
                    .font(Theme.display(24, weight: .semibold))
                    .foregroundStyle(Theme.ink)
                    .fixedSize(horizontal: false, vertical: true)
                Text(detail)
                    .font(Theme.Fonts.body)
                    .foregroundStyle(Theme.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if placement {
                Button(action: startDaily) { Label(L("ex.startDaily"), systemImage: "arrow.right") }
                    .buttonStyle(.boPrimaryLarge)
            } else if let nextDue {
                Label(LF("practice.daily.nextDue", Presentation.date(nextDue)), systemImage: "calendar")
                    .font(Theme.Fonts.callout)
                    .foregroundStyle(Theme.ink)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(padding: Theme.Space.xl, tint: Theme.success)
    }

    private var detail: String {
        if placement { return LF("ex.placementScore", familiar, tested) }
        if done == 0 { return L("practice.daily.nothingDue") }
        return LC("practice.daily.doneCount", done)
    }
}

/// One word's review intervals over time and its latest attempts.
struct DailyHistory: View {
    let attempts: [StudyEvent]

    private var points: [(StudyEvent, Int)] {
        attempts.compactMap { event -> (StudyEvent, Int)? in
            guard let stage = event.details["stage"].flatMap(Int.init),
                  JapaneseReview.intervals.indices.contains(stage) else { return nil }
            return (event, JapaneseReview.intervals[stage])
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            Chart(points, id: \.0.id) { event, days in
                LineMark(x: .value(L("ex.date"), event.date), y: .value(L("ex.interval"), days))
                    .foregroundStyle(Theme.review)
                PointMark(x: .value(L("ex.date"), event.date), y: .value(L("ex.interval"), days))
                    .foregroundStyle(Theme.review)
            }
            .frame(height: 120)
            .accessibilityLabel(L("ex.interval"))
            ForEach(Array(attempts.suffix(8).reversed())) { event in
                row(event)
            }
        }
    }

    private func row(_ event: StudyEvent) -> some View {
        HStack(spacing: Theme.Space.m) {
            Text(Presentation.date(event.date, time: true))
                .foregroundStyle(Theme.inkSecondary)
            Text(L(resultKey(event)))
                .foregroundStyle(Theme.ink)
            if let next = event.details["due"].flatMap(ISO8601DateFormatter().date) {
                Text(L("ex.due") + " " + Presentation.date(next))
                    .foregroundStyle(Theme.inkSecondary)
            }
            Spacer(minLength: 0)
        }
        .font(Theme.Fonts.caption)
    }

    private func resultKey(_ event: StudyEvent) -> String {
        if event.details["guess"] == "true" { return "ex.guessed" }
        return event.details["correct"] == "true" ? "ex.correct" : "ex.incorrect"
    }
}
