import BoLearnCore
import SwiftUI

/// The end of a review session: how many were recalled on their own, and when the reviewed ideas come back.
struct ReviewSummaryView: View {
    @ObservedObject var store: LearningStore
    let state: ReviewSessionState
    let onDone: () -> Void
    var now: Date = Date()
    @Environment(\.zenMode) private var zenMode

    var body: some View {
        let answered: [ReviewItem] = state.answeredItems
        let dueDates: [UUID: Date] = nextDates(for: answered)
        let returns: [ReviewReturn] = ReviewSessionPlan.returns(dueDates: Array(dueDates.values), now: now, calendar: .current)
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Space.xl) {
                ReviewSummaryHero(answered: answered.count, right: state.rightCount,
                                  skipped: state.items.count - answered.count, onDone: onDone)
                if !returns.isEmpty { ReviewReturnsCard(returns: returns) }
                if !answered.isEmpty {
                    ReviewSummaryList(store: store, items: answered, outcomes: state.outcomes, dueDates: dueDates, now: now)
                }
            }
            .frame(maxWidth: zenMode ? Theme.Layout.zenPageWidth : 820, alignment: .leading)
            .padding(.horizontal, Theme.Layout.pageMargin)
            .padding(.vertical, Theme.Space.xxl)
            .frame(maxWidth: .infinity)
        }
        .background(Theme.canvas)
    }

    /// The next due day of each answered item, read from the schedule as it stands after the session.
    private func nextDates(for items: [ReviewItem]) -> [UUID: Date] {
        var reviews: [UUID: CourseReview] = [:]
        var result: [UUID: Date] = [:]
        for item in items {
            if reviews[item.courseID] == nil, let course = store.courses.first(where: { $0.id == item.courseID }) {
                reviews[item.courseID] = CourseReview(course: course, store: store, now: now)
            }
            if let state = reviews[item.courseID]?.state(for: item.point) { result[item.id] = state.due }
        }
        return result
    }
}

private struct ReviewSummaryHero: View {
    let answered: Int
    let right: Int
    let skipped: Int
    let onDone: () -> Void

    var body: some View {
        HStack(alignment: .center, spacing: Theme.Space.xl) {
            VStack(alignment: .leading, spacing: Theme.Space.m) {
                Eyebrow(L("review.summary.eyebrow"), tint: Theme.review)
                Text(L(answered == 0 ? "review.summary.nothing" : "review.summary.title"))
                    .font(Theme.Fonts.display)
                    .foregroundStyle(Theme.ink)
                    .fixedSize(horizontal: false, vertical: true)
                Text(message)
                    .font(Theme.Fonts.body)
                    .foregroundStyle(Theme.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                Button(L("review.summary.done"), action: onDone)
                    .buttonStyle(.boPrimaryLarge)
                    .accessibilityIdentifier("review.summary.done")
                    .keyboardShortcut(.defaultAction)
                    .padding(.top, Theme.Space.s)
            }
            Spacer(minLength: Theme.Space.l)
            if answered > 0 { ring }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(padding: Theme.Space.xl, tint: Theme.review)
    }

    private var message: String {
        var parts: [String] = []
        if answered > 0 { parts.append(LF("review.summary.right", right, answered)) }
        if right < answered { parts.append(LC("review.summary.again", answered - right)) }
        if skipped > 0 { parts.append(LC("review.summary.skipped", skipped)) }
        if parts.isEmpty { parts.append(L("review.summary.nothingDetail")) }
        return parts.joined(separator: " ")
    }

    private var ring: some View {
        ProgressRing(value: Double(right) / Double(max(1, answered)), tint: Theme.success, lineWidth: 8) {
            VStack(spacing: 0) {
                Text(verbatim: String(right) + "/" + String(answered))
                    .font(Theme.display(24, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(Theme.ink)
                Text(L("review.summary.ringCaption"))
                    .font(Theme.Fonts.caption)
                    .foregroundStyle(Theme.inkSecondary)
                    .multilineTextAlignment(.center)
            }
            .padding(Theme.Space.m)
        }
        .frame(width: 128, height: 128)
    }
}

/// When the reviewed ideas return, grouped by day.
private struct ReviewReturnsCard: View {
    let returns: [ReviewReturn]

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            SectionTitle(L("review.summary.returnsTitle"), subtitle: L("review.summary.returnsNote"))
            VStack(spacing: 0) {
                ForEach(Array(returns.enumerated()), id: \.offset) { entry in
                    if entry.offset > 0 { Rectangle().fill(Theme.hairline).frame(height: 1) }
                    row(entry.element)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .card(padding: Theme.Space.l)
        }
    }

    private func row(_ group: ReviewReturn) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Theme.Space.m) {
            Image(systemName: "calendar")
                .foregroundStyle(Theme.review)
                .accessibilityHidden(true)
            Text(ReviewWords.when(days: group.days))
                .font(Theme.Fonts.bodyStrong)
                .foregroundStyle(Theme.ink)
            Text(ReviewWords.day(group.day))
                .font(Theme.Fonts.callout)
                .foregroundStyle(Theme.inkSecondary)
            Spacer(minLength: Theme.Space.m)
            Text(LC("review.count.items", group.count))
                .font(Theme.Fonts.callout.monospacedDigit())
                .foregroundStyle(Theme.inkSecondary)
        }
        .padding(.vertical, Theme.Space.s)
        .accessibilityElement(children: .combine)
    }
}

/// Each answered item with its result and its next review day.
private struct ReviewSummaryList: View {
    @ObservedObject var store: LearningStore
    let items: [ReviewItem]
    let outcomes: [UUID: ReviewOutcome]
    let dueDates: [UUID: Date]
    let now: Date

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            SectionTitle(L("review.summary.itemsTitle"))
            VStack(spacing: 0) {
                ForEach(Array(items.enumerated()), id: \.offset) { entry in
                    if entry.offset > 0 { Rectangle().fill(Theme.hairline).frame(height: 1) }
                    row(entry.element)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .card(padding: Theme.Space.l)
        }
    }

    private func row(_ item: ReviewItem) -> some View {
        let outcome: ReviewOutcome? = outcomes[item.id]
        let course: String = store.courses.first { $0.id == item.courseID }?.title ?? ""
        return HStack(alignment: .top, spacing: Theme.Space.m) {
            ReviewResultMark(outcome: outcome)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: item.question.prompt)
                    .font(Theme.Fonts.body)
                    .foregroundStyle(Theme.ink)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                Text(verbatim: course + " · " + item.lesson.title)
                    .font(Theme.Fonts.caption)
                    .foregroundStyle(Theme.inkTertiary)
                    .lineLimit(1)
            }
            Spacer(minLength: Theme.Space.m)
            if let due = dueDates[item.id] {
                Text(ReviewWords.when(days: max(1, ReviewWords.days(until: due, now: now))))
                    .font(Theme.Fonts.caption)
                    .foregroundStyle(Theme.inkSecondary)
                    .fixedSize()
            }
        }
        .padding(.vertical, Theme.Space.s)
        .accessibilityElement(children: .combine)
    }
}

private struct ReviewResultMark: View {
    let outcome: ReviewOutcome?

    var body: some View {
        let symbol: String = outcome?.independent == true ? "checkmark.circle.fill"
            : outcome?.correct == true ? "lightbulb.circle.fill" : "arrow.uturn.backward.circle.fill"
        let tint: Color = outcome?.independent == true ? Theme.success
            : outcome?.correct == true ? Theme.caution : Theme.ember
        Image(systemName: symbol)
            .font(Theme.Fonts.title3)
            .foregroundStyle(tint)
            .accessibilityLabel(L(label))
    }

    private var label: String {
        if outcome?.independent == true { return "review.outcome.right" }
        return outcome?.correct == true ? "review.outcome.assisted" : "review.outcome.missed"
    }
}

/// Words for review days.
enum ReviewWords {
    static func days(until date: Date, now: Date = Date()) -> Int {
        let calendar: Calendar = .current
        let today: Date = calendar.startOfDay(for: now)
        let day: Date = calendar.startOfDay(for: date)
        return calendar.dateComponents([.day], from: today, to: day).day ?? 0
    }

    /// "today", "tomorrow" or "in 3 days".
    static func when(days: Int) -> String {
        if days <= 0 { return L("review.when.today") }
        if days == 1 { return L("review.when.tomorrow") }
        return LC("review.when.inDays", days)
    }

    /// "Thu, Dec 3".
    static func day(_ date: Date) -> String {
        date.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day().locale(Presentation.locale))
    }
}
