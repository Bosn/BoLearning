import BoLearnCore
import SwiftUI

/// Each course's review picture: knowledge items due, vocabulary due, and how its memory splits.
struct ReviewCoursesSection: View {
    let courses: [ReviewCourseSummary]
    @ObservedObject var nav: Navigation
    let practiceWords: (UUID) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.l) {
            SectionTitle(L("review.courses.title"), subtitle: L("review.courses.note"))
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 330), spacing: Theme.Space.l, alignment: .top)],
                      alignment: .leading, spacing: Theme.Space.l) {
                ForEach(courses) { summary in
                    ReviewCourseCard(summary: summary, nav: nav, practiceWords: practiceWords)
                }
            }
        }
    }
}

private struct ReviewCourseCard: View {
    let summary: ReviewCourseSummary
    @ObservedObject var nav: Navigation
    let practiceWords: (UUID) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.l) {
            header
            figures
            MemorySplitBar(counts: summary.memory)
            if !summary.isPaused && !summary.due.isEmpty { dueList }
            if summary.isPaused {
                Text(L("review.courses.paused"))
                    .font(Theme.Fonts.callout)
                    .foregroundStyle(Theme.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
        .opacity(summary.isPaused ? 0.8 : 1)
    }

    private var header: some View {
        HStack(alignment: .center, spacing: Theme.Space.m) {
            CourseMark(course: summary.course, size: 32)
            Text(verbatim: summary.course.title)
                .font(Theme.Fonts.title3)
                .foregroundStyle(Theme.ink)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: Theme.Space.s)
            if summary.isPaused {
                Pill(summary.status.title, systemImage: "pause.circle", tint: Theme.inkSecondary)
            }
        }
    }

    private var figures: some View {
        HStack(alignment: .top, spacing: Theme.Space.xl) {
            figure(value: summary.isPaused ? 0 : summary.due.count, label: LU("review.courses.itemsDue", summary.due.count))
            if summary.course.targetLanguage == "ja" {
                figure(value: summary.dueWords, label: LU("review.courses.wordsDue", summary.dueWords))
            }
            Spacer(minLength: 0)
            if summary.dueWords > 0 && !summary.isPaused {
                Button(L("nav.practiceWords")) { practiceWords(summary.id) }
                    .buttonStyle(.boSecondary)
                    .fixedSize()
            }
        }
    }

    private func figure(value: Int, label: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(verbatim: String(value))
                .font(Theme.display(26, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(value > 0 ? Theme.ink : Theme.inkTertiary)
            Text(label)
                .font(Theme.Fonts.caption)
                .foregroundStyle(Theme.inkSecondary)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }

    /// The first due items, each opening in its lesson.
    private var dueList: some View {
        VStack(alignment: .leading, spacing: 0) {
            Rectangle().fill(Theme.hairline).frame(height: 1)
            ForEach(summary.due.prefix(3)) { item in
                Button {
                    nav.study(summary.course, item.lesson, review: item.question.id)
                } label: {
                    ReviewDueRow(item: item)
                }
                .buttonStyle(.plain)
                .help(L("review.courses.openInLesson"))
            }
            if summary.due.count > 3 {
                Text(LC("review.courses.more", summary.due.count - 3))
                    .font(Theme.Fonts.caption)
                    .foregroundStyle(Theme.inkTertiary)
                    .padding(.top, Theme.Space.s)
            }
        }
    }
}

private struct ReviewDueRow: View {
    let item: ReviewItem

    var body: some View {
        HStack(alignment: .top, spacing: Theme.Space.s) {
            Image(systemName: item.reason == .repair ? "arrow.uturn.backward.circle" : "clock")
                .font(Theme.Fonts.callout)
                .foregroundStyle(item.reason == .repair ? Theme.ember : Theme.review)
                .frame(width: 18)
                .accessibilityLabel(L(item.reason == .repair ? "review.reason.repair" : "review.reason.dueShort"))
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: item.question.prompt)
                    .font(Theme.Fonts.callout)
                    .foregroundStyle(Theme.ink)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                Text(verbatim: item.lesson.title)
                    .font(Theme.Fonts.caption)
                    .foregroundStyle(Theme.inkTertiary)
                    .lineLimit(1)
            }
            Spacer(minLength: Theme.Space.s)
            Image(systemName: "chevron.right")
                .font(Theme.Fonts.caption)
                .foregroundStyle(Theme.inkTertiary)
                .accessibilityHidden(true)
        }
        .padding(.vertical, Theme.Space.s)
        .contentShape(Rectangle())
    }
}

/// How review works: the ladder of intervals and what moves an item up or back.
struct ReviewLadderCard: View {
    private static let steps: [Int] = ReviewLadder.knowledge.intervals

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.l) {
            SectionTitle(L("review.ladder.title"), subtitle: L("review.ladder.note"))
            VStack(alignment: .leading, spacing: Theme.Space.xl) {
                staircase
                rules
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .card(padding: Theme.Space.xl)
        }
    }

    private var staircase: some View {
        HStack(alignment: .bottom, spacing: Theme.Space.s) {
            ForEach(Array(Self.steps.enumerated()), id: \.offset) { entry in
                ReviewLadderStep(position: entry.offset, days: entry.element)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L("review.ladder.title"))
        .accessibilityValue(Self.steps.map { LC("review.ladder.days", $0) }.joined(separator: ", "))
    }

    private var rules: some View {
        VStack(alignment: .leading, spacing: Theme.Space.l) {
            ReviewRule(symbol: "arrow.up.right", tint: Theme.success, title: L("review.ladder.upTitle"),
                       text: L("review.ladder.up"))
            ReviewRule(symbol: "arrow.uturn.backward", tint: Theme.ember, title: L("review.ladder.backTitle"),
                       text: L("review.ladder.back"))
            ReviewRule(symbol: "lightbulb", tint: Theme.caution, title: L("review.ladder.helpTitle"),
                       text: L("review.ladder.help"))
            ReviewRule(symbol: "clock", tint: Theme.inkSecondary, title: L("review.ladder.earlyTitle"),
                       text: L("review.ladder.early"))
        }
    }
}

private struct ReviewLadderStep: View {
    let position: Int
    let days: Int

    private var mastered: Bool { days >= 30 }

    var body: some View {
        VStack(spacing: Theme.Space.xs) {
            Text(LC("review.ladder.days", days))
                .font(Theme.Fonts.caption.weight(.semibold).monospacedDigit())
                .foregroundStyle(mastered ? Theme.success : Theme.review)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(Theme.soft(mastered ? Theme.success : Theme.review))
                .overlay(alignment: .top) {
                    RoundedRectangle(cornerRadius: 2, style: .continuous)
                        .fill(mastered ? Theme.success : Theme.review)
                        .frame(height: 3)
                        .padding(.horizontal, Theme.Space.xs)
                        .padding(.top, Theme.Space.xs)
                }
                .frame(height: 22 + CGFloat(position) * 14)
            Text(L(mastered ? "method.memory.mastered" : "method.memory.reviewing"))
                .font(Theme.Fonts.caption)
                .foregroundStyle(Theme.inkTertiary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .opacity(position == 0 || days == 30 ? 1 : 0)
        }
        .frame(maxWidth: .infinity)
    }
}

private struct ReviewRule: View {
    let symbol: String
    let tint: Color
    let title: String
    let text: String

    var body: some View {
        HStack(alignment: .top, spacing: Theme.Space.m) {
            IconBadge(systemImage: symbol, tint: tint, size: 30)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(Theme.Fonts.bodyStrong)
                    .foregroundStyle(Theme.ink)
                Text(text)
                    .font(Theme.Fonts.callout)
                    .foregroundStyle(Theme.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
    }
}
