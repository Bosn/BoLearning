import BoLearnCore
import SwiftUI

/// What is due now and the one action that clears it; when nothing is due, when the next items arrive.
struct ReviewNowCard: View {
    /// The items the next session takes.
    let items: [ReviewItem]
    /// Every knowledge item due now; more than `items` when the session takes only today's share.
    let dueCount: Int
    let courses: [ReviewCourseSummary]
    let dueWords: Int
    let next: (days: Int, count: Int)?
    let now: Date
    let start: () -> Void
    let practiceWords: (UUID) -> Void

    var body: some View {
        if !items.isEmpty {
            due
        } else if dueWords > 0, let course = wordsCourse {
            ReviewWordsOnlyCard(count: dueWords) { practiceWords(course.id) }
        } else {
            ReviewRestCard(next: next, now: now)
        }
    }

    private var wordsCourse: Course? {
        courses.first { !$0.isPaused && $0.dueWords > 0 }?.course
    }

    private var due: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .top, spacing: Theme.Space.xxl) {
                headline.frame(minWidth: 300, maxWidth: .infinity, alignment: .leading)
                ReviewDueBreakdown(courses: courses, items: items, practiceWords: practiceWords)
                    .frame(width: 340)
            }
            VStack(alignment: .leading, spacing: Theme.Space.xl) {
                headline
                ReviewDueBreakdown(courses: courses, items: items, practiceWords: practiceWords)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(padding: Theme.Space.xl, tint: Theme.review)
    }

    private var headline: some View {
        VStack(alignment: .leading, spacing: Theme.Space.m) {
                Eyebrow(L("review.now.eyebrow"), tint: Theme.review)
                HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s) {
                    Text(verbatim: String(items.count))
                        .font(Theme.display(56, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(Theme.ink)
                    Text(LU("review.now.items", items.count))
                        .font(Theme.Fonts.title3)
                        .foregroundStyle(Theme.ink)
                }
                Text(LC("review.now.reason", ReviewSessionPlan.minutes(for: items.count)))
                    .font(Theme.Fonts.body)
                    .foregroundStyle(Theme.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                if dueCount > items.count {
                    Text(LF("review.now.partial", items.count, dueCount))
                        .font(Theme.Fonts.callout)
                        .foregroundStyle(Theme.inkSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Button(action: start) {
                    Label(L("nav.startReview"), systemImage: "play.fill")
                }
                .buttonStyle(.boPrimaryLarge)
                .accessibilityIdentifier("review.start")
                .padding(.top, Theme.Space.xs)
            }
    }
}

/// Where the due items come from: one row per course, and vocabulary cards with their own practice.
private struct ReviewDueBreakdown: View {
    let courses: [ReviewCourseSummary]
    let items: [ReviewItem]
    let practiceWords: (UUID) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            Eyebrow(L("review.now.byCourse"))
            ForEach(courses.filter { !$0.isPaused }) { summary in
                let count: Int = items.filter { $0.courseID == summary.id }.count
                if count > 0 { courseRow(summary.course, count: count) }
                if summary.dueWords > 0 { wordsRow(summary) }
            }
        }
        .padding(Theme.Space.l)
        .background(Theme.surface.opacity(0.7), in: RoundedRectangle(cornerRadius: Theme.Radius.well, style: .continuous))
    }

    private func courseRow(_ course: Course, count: Int) -> some View {
        HStack(spacing: Theme.Space.s) {
            Circle().fill(Theme.tint(for: course.id)).frame(width: 8, height: 8).accessibilityHidden(true)
            Text(verbatim: course.title)
                .font(Theme.Fonts.callout)
                .foregroundStyle(Theme.ink)
                .lineLimit(1)
                .truncationMode(.tail)
            Spacer(minLength: Theme.Space.s)
            Text(verbatim: String(count))
                .font(Theme.Fonts.callout.weight(.semibold).monospacedDigit())
                .foregroundStyle(Theme.ink)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: course.title))
        .accessibilityValue(LC("review.count.items", count))
    }

    private func wordsRow(_ summary: ReviewCourseSummary) -> some View {
        HStack(spacing: Theme.Space.s) {
            Image(systemName: "character.book.closed")
                .font(Theme.Fonts.caption)
                .foregroundStyle(Theme.tint(for: summary.id))
                .frame(width: 8)
                .accessibilityHidden(true)
            Text(LC("review.now.words", summary.dueWords))
                .font(Theme.Fonts.callout)
                .foregroundStyle(Theme.inkSecondary)
                .lineLimit(1)
            Spacer(minLength: Theme.Space.s)
            Button(L("nav.practiceWords")) { practiceWords(summary.id) }
                .buttonStyle(.boGhost)
        }
    }
}

/// Only vocabulary is due: its daily practice is the next step.
private struct ReviewWordsOnlyCard: View {
    let count: Int
    let action: () -> Void

    var body: some View {
        HStack(alignment: .center, spacing: Theme.Space.xl) {
            IconBadge(systemImage: "character.book.closed.fill", tint: Theme.review, size: 56)
            VStack(alignment: .leading, spacing: Theme.Space.s) {
                Eyebrow(L("review.now.eyebrow"), tint: Theme.review)
                Text(LC("nav.vocabularyDue", count))
                    .font(Theme.display(24, weight: .semibold))
                    .foregroundStyle(Theme.ink)
                Text(L("review.now.wordsOnly"))
                    .font(Theme.Fonts.body)
                    .foregroundStyle(Theme.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: Theme.Space.l)
            Button(L("nav.practiceWords"), action: action)
                .buttonStyle(.boPrimaryLarge)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(padding: Theme.Space.xl, tint: Theme.review)
    }
}

/// Nothing is due: a restful card that says when the next items arrive.
private struct ReviewRestCard: View {
    let next: (days: Int, count: Int)?
    let now: Date

    var body: some View {
        HStack(alignment: .center, spacing: Theme.Space.xl) {
            IconBadge(systemImage: "leaf", tint: Theme.success, size: 56)
            VStack(alignment: .leading, spacing: Theme.Space.s) {
                Text(L(next == nil ? "review.rest.emptyTitle" : "review.rest.title"))
                    .font(Theme.display(24, weight: .semibold))
                    .foregroundStyle(Theme.ink)
                Text(message)
                    .font(Theme.Fonts.body)
                    .foregroundStyle(Theme.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(padding: Theme.Space.xl)
    }

    private var message: String {
        guard let next else { return L("review.rest.emptyMessage") }
        let count: String = LC("review.count.items", next.count)
        if next.days == 1 { return LF("review.rest.nextTomorrow", count) }
        let day: Date = Calendar.current.date(byAdding: .day, value: next.days, to: now) ?? now
        return LF("review.rest.next", count, ReviewWords.day(day))
    }
}
