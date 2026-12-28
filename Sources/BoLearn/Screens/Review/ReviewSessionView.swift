import BoLearnCore
import SwiftUI

/// The mixed review session: one item at a time through `PracticePanel`, then a summary of what comes back when.
struct ReviewSessionView: View {
    @ObservedObject var store: LearningStore
    @ObservedObject var ai: AIService
    @ObservedObject var nav: Navigation
    @ObservedObject var clock: StudyClock
    @Binding var state: ReviewSessionState
    let onExit: () -> Void

    var body: some View {
        Group {
            if let item = state.current, !state.finished {
                ReviewItemPage(store: store, ai: ai, state: $state, item: item, onEnd: end)
                    .id(item.id)
            } else {
                ReviewSummaryView(store: store, state: state, onDone: onExit)
            }
        }
        .onAppear { beginTiming() }
        .onChange(of: state.index) { _, _ in beginTiming() }
        .onChange(of: state.finished) { _, finished in if finished { clock.end() } }
        .onDisappear { clock.end() }
    }

    private func beginTiming() {
        guard let item = state.current, !state.finished else { return }
        clock.begin(store: store, courseID: item.courseID, lesson: item.lesson, activity: "review")
    }

    /// Ending early shows what was done; with nothing answered it simply leaves.
    private func end() {
        if state.outcomes.isEmpty {
            onExit()
        } else {
            state.finished = true
        }
    }
}

/// One item: where it comes from, why it is due, the question, and the step onward once it is answered.
private struct ReviewItemPage: View {
    @ObservedObject var store: LearningStore
    @ObservedObject var ai: AIService
    @Binding var state: ReviewSessionState
    let item: ReviewItem
    let onEnd: () -> Void
    @Environment(\.zenMode) private var zenMode

    @State private var substituted = false

    private var course: Course? { store.courses.first { $0.id == item.courseID } }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Space.xl) {
                ReviewSessionHeader(index: state.index, total: state.items.count, onEnd: onEnd)
                if let course {
                    ReviewItemSource(course: course, item: item)
                    if state.outcomes[item.id] == nil && !substituted {
                        FollowUpPracticeAction(store: store, ai: ai, course: course, lesson: item.lesson,
                                               reviewQuestion: item.question) { question in
                            guard state.current?.id == item.id else { return }
                            state.items[state.index].question = question
                            substituted = true
                        }
                    }
                    PracticePanel(store: store, ai: ai, course: course, lesson: item.lesson, questions: [item.question],
                                  draftNamespace: "review", onAnswer: { questionID, outcome in
                                      state.record(outcome, for: questionID)
                                  })
                        .id(item.question.id)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .card(padding: Theme.Space.xl)
                }
                ReviewItemFooter(store: store, state: $state, item: item)
            }
            .frame(maxWidth: zenMode ? Theme.Layout.zenPageWidth : 820, alignment: .leading)
            .padding(.horizontal, Theme.Layout.pageMargin)
            .padding(.vertical, Theme.Space.xxl)
            .frame(maxWidth: .infinity)
        }
        .background(Theme.canvas)
    }
}

private struct ReviewSessionHeader: View {
    let index: Int
    let total: Int
    let onEnd: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            HStack(alignment: .firstTextBaseline) {
                Eyebrow(L("review.session.eyebrow"), tint: Theme.review)
                Text(LF("review.session.progress", index + 1, total))
                    .font(Theme.Fonts.callout.monospacedDigit())
                    .foregroundStyle(Theme.inkSecondary)
                Spacer()
                Button(L("review.session.end"), action: onEnd)
                    .buttonStyle(.boGhost)
                    .accessibilityIdentifier("review.session.end")
                    .keyboardShortcut(.cancelAction)
            }
            MeterBar(value: Double(index) / Double(max(1, total)), tint: Theme.review, height: 4)
        }
    }
}

/// The course and lesson an item comes from, and why it is due today.
private struct ReviewItemSource: View {
    let course: Course
    let item: ReviewItem

    var body: some View {
        HStack(alignment: .center, spacing: Theme.Space.m) {
            CourseMark(course: course, size: 40)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: course.title)
                    .font(Theme.Fonts.caption)
                    .foregroundStyle(Theme.inkSecondary)
                    .lineLimit(1)
                Text(verbatim: item.lesson.title)
                    .font(Theme.display(20, weight: .semibold, for: item.lesson.title))
                    .foregroundStyle(Theme.ink)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: Theme.Space.m)
            reason
        }
    }

    @ViewBuilder
    private var reason: some View {
        switch item.reason {
        case .repair:
            Pill(L("review.reason.repair"), systemImage: "arrow.uturn.backward", tint: Theme.ember)
        case .due:
            Pill(LC("review.reason.due", ReviewItemSource.interval(item.state)), systemImage: "clock", tint: Theme.review)
        }
    }

    /// Days since the item was last reviewed, at least one.
    static func interval(_ state: ReviewState) -> Int {
        let calendar: Calendar = .current
        let last: Date = calendar.startOfDay(for: state.lastReviewed)
        let today: Date = calendar.startOfDay(for: Date())
        return max(1, calendar.dateComponents([.day], from: last, to: today).day ?? 1)
    }
}

/// Before an answer: a quiet way to skip. After it: what the answer means for the schedule, and "Next".
private struct ReviewItemFooter: View {
    @ObservedObject var store: LearningStore
    @Binding var state: ReviewSessionState
    let item: ReviewItem

    var body: some View {
        HStack(alignment: .center, spacing: Theme.Space.m) {
            if let outcome = state.outcomes[item.id] {
                ReviewOutcomeLine(outcome: outcome)
                Spacer(minLength: Theme.Space.m)
                Button {
                    state.advance()
                } label: {
                    Label(L(state.isLast ? "review.session.finish" : "review.session.next"), systemImage: "arrow.right")
                }
                .buttonStyle(.boPrimaryLarge)
                .keyboardShortcut(.return, modifiers: .command)
                .accessibilityIdentifier("review.session.next")
            } else {
                Text(L("review.session.answerFirst"))
                    .font(Theme.Fonts.callout)
                    .foregroundStyle(Theme.inkTertiary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: Theme.Space.m)
                Button(L(state.isLast ? "review.session.skipLast" : "review.session.skip")) { state.advance() }
                    .buttonStyle(.boSecondary)
                    .accessibilityIdentifier("review.session.skip")
            }
        }
    }
}

/// What an answer does to the schedule, in words.
struct ReviewOutcomeLine: View {
    let outcome: ReviewOutcome

    var body: some View {
        HStack(alignment: .center, spacing: Theme.Space.m) {
            IconBadge(systemImage: symbol, tint: tint, size: 32)
            VStack(alignment: .leading, spacing: 2) {
                Text(L(title))
                    .font(Theme.Fonts.bodyStrong)
                    .foregroundStyle(Theme.ink)
                Text(L(detail))
                    .font(Theme.Fonts.callout)
                    .foregroundStyle(Theme.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var symbol: String {
        if outcome.independent { return "checkmark" }
        return outcome.correct ? "lightbulb" : "arrow.uturn.backward"
    }

    private var tint: Color {
        if outcome.independent { return Theme.success }
        return outcome.correct ? Theme.caution : Theme.ember
    }

    private var title: String {
        if outcome.independent { return "review.outcome.right" }
        return outcome.correct ? "review.outcome.assisted" : "review.outcome.missed"
    }

    private var detail: String {
        if outcome.independent { return "review.outcome.rightDetail" }
        return outcome.correct ? "review.outcome.assistedDetail" : "review.outcome.missedDetail"
    }
}
