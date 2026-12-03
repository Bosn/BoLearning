import BoLearnCore
import SwiftUI

/// One course on the overview: progress, essentials covered, memory, time studied and pace against its target.
struct InsightsCourseCard: View {
    let insight: CourseInsight

    private var tint: Color { Theme.tint(for: insight.id) }
    private var share: Double { Double(insight.completedPoints) / Double(max(1, insight.totalPoints)) }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.l) {
            header
            progress
            MemorySplitBar(counts: insight.memory)
            Rectangle().fill(Theme.hairline).frame(height: 1)
            footer
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }

    private var header: some View {
        HStack(alignment: .center, spacing: Theme.Space.m) {
            CourseMark(course: insight.course, size: 32)
            Text(verbatim: insight.course.title)
                .font(Theme.Fonts.title3)
                .foregroundStyle(Theme.ink)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: Theme.Space.s)
            if insight.status != .active {
                Pill(insight.status.title, systemImage: insight.status == .paused ? "pause.circle" : "leaf",
                     tint: Theme.inkSecondary)
            }
        }
    }

    private var progress: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            HStack(alignment: .firstTextBaseline) {
                Text(DesignMetrics.percent(share))
                    .font(Theme.display(26, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(Theme.ink)
                Text(LF("app.pointProgress", insight.completedPoints, insight.totalPoints))
                    .font(Theme.Fonts.caption)
                    .foregroundStyle(Theme.inkSecondary)
                Spacer(minLength: Theme.Space.s)
                essentials
            }
            MeterBar(value: share, tint: tint)
        }
    }

    private var essentials: some View {
        HStack(spacing: Theme.Space.xs) {
            PriorityMark(priority: 0)
            Text(LF("insights.course.essentials", insight.essentialsCovered, insight.essentialsTotal))
                .font(Theme.Fonts.caption.monospacedDigit())
                .foregroundStyle(Theme.inkSecondary)
        }
        .accessibilityElement(children: .combine)
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: Theme.Space.xs) {
            Label(LF("insights.course.time", Presentation.duration(insight.seconds)), systemImage: "clock")
                .font(Theme.Fonts.callout)
                .foregroundStyle(Theme.inkSecondary)
            if let pace = paceText {
                Label(pace.text, systemImage: pace.symbol)
                    .font(Theme.Fonts.callout)
                    .foregroundStyle(pace.behind ? Theme.caution : Theme.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var paceText: (text: String, symbol: String, behind: Bool)? {
        if insight.remainingMinutes == 0 { return (L("insights.pace.done"), "checkmark.seal", false) }
        if insight.status == .paused { return (L("insights.pace.paused"), "pause.circle", false) }
        let estimate: PaceEstimate = insight.pace
        if let target = insight.targetDate {
            let targetText: String = Presentation.date(target)
            if estimate.daysBehind > 0 {
                let minutes: Int = estimate.requiredMinutesPerStudyDay ?? 0
                return (LF("insights.pace.behind", targetText, minutes), "exclamationmark.triangle", true)
            }
            return (LF("insights.pace.onTrack", targetText), "flag.checkered", false)
        }
        guard let finish = estimate.finish else { return nil }
        return (LF("insights.pace.finish", Presentation.date(finish)), "flag", false)
    }
}
