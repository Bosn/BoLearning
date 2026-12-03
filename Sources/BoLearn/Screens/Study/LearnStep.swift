import BoLearnCore
import SwiftUI

/// The Learn step: the lesson text at reading width, then the way on to practice and how the lesson felt.
struct StudyLearnStep: View {
    @ObservedObject var store: LearningStore
    let course: Course
    let lesson: Lesson
    let text: String
    let read: Bool
    let usage: [String: String]
    let finish: () -> Void
    let more: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.xl) {
            MarkdownView(blocks: Self.readingBlocks(text, title: lesson.title))
            TokenUsageLabel(eventDetails: usage)
                .accessibilityIdentifier("study.usage.reading")
            ReadingFinish(read: read, finish: finish)
            if read {
                StudyFeelingRow(store: store, course: course, lesson: lesson, more: more)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .card(padding: Theme.Space.l + 2)
            }
        }
    }
}

extension StudyLearnStep {
    /// The text without a leading heading that repeats the lesson title, which the header already shows.
    static func readingBlocks(_ text: String, title: String) -> [MarkdownBlock] {
        let blocks: [MarkdownBlock] = MarkdownDocument.parse(text)
        guard let first = blocks.first, case let .heading(level, heading) = first, level <= 1 else { return blocks }
        let plain: String = InlineHeadingText.plain(heading).trimmingCharacters(in: .whitespaces)
        guard plain.caseInsensitiveCompare(title.trimmingCharacters(in: .whitespaces)) == .orderedSame else { return blocks }
        return Array(blocks.dropFirst())
    }
}

/// The end of the text: one primary action that records the reading and moves on to practice.
private struct ReadingFinish: View {
    let read: Bool
    let finish: () -> Void

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .center, spacing: Theme.Space.l) {
                badge
                words
                Spacer(minLength: Theme.Space.s)
                action
            }
            VStack(alignment: .leading, spacing: Theme.Space.m) {
                HStack(alignment: .center, spacing: Theme.Space.m) {
                    badge
                    words
                }
                action
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(padding: Theme.Space.l + 2, tint: read ? nil : Theme.jade)
    }

    private var badge: some View {
        IconBadge(systemImage: read ? "checkmark" : "book", tint: read ? Theme.success : Theme.jade, size: 40)
    }

    private var words: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(L(read ? "lesson.finish.readTitle" : "lesson.finish.title"))
                .font(Theme.Fonts.title3)
                .foregroundStyle(Theme.ink)
            Text(L(read ? "lesson.finish.readMessage" : "lesson.finish.message"))
                .font(Theme.Fonts.callout)
                .foregroundStyle(Theme.inkSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var action: some View {
        Button(action: finish) {
            Label(L(read ? "lesson.finish.practise" : "lesson.finish.markRead"), systemImage: "arrow.right")
        }
        .buttonStyle(.boPrimaryLarge)
        .accessibilityIdentifier("study.finish")
    }
}

/// How a lesson felt, in one row: three choices saved with `recordFeedback`, the saved answer shown as selected,
/// the full feedback sheet behind "More", and a note when the course has a pending suggestion.
struct StudyFeelingRow: View {
    @ObservedObject var store: LearningStore
    let course: Course
    let lesson: Lesson
    let more: () -> Void
    @State private var error: String?

    var body: some View {
        let adaptation = CourseProgress(course: course, store: store).adaptation
        let saved: StudyFeedback? = adaptation.feedback(lesson: lesson)
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            Text(L("lesson.feeling.question"))
                .font(Theme.Fonts.bodyStrong)
                .foregroundStyle(Theme.ink)
            HStack(spacing: Theme.Space.s) {
                ForEach(FeedbackDifficulty.allCases, id: \.self) { choice in
                    Button(L("feedback.difficulty." + choice.rawValue)) { save(choice, keeping: saved) }
                        .buttonStyle(.boChip(selected: saved?.difficulty == choice))
                }
                Button(L("lesson.feeling.more"), action: more)
                    .buttonStyle(GhostButtonStyle(tint: Theme.inkSecondary))
            }
            if saved != nil {
                Text(L("lesson.feeling.saved"))
                    .font(Theme.Fonts.caption)
                    .foregroundStyle(Theme.inkTertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if adaptation.pendingProposal != nil {
                SuggestionNote(open: more)
            }
        }
        .problem($error)
    }

    /// Keeps a sequencing answer given earlier in the full sheet.
    private func save(_ difficulty: FeedbackDifficulty, keeping saved: StudyFeedback?) {
        do {
            try store.recordFeedback(course: course, lesson: lesson, difficulty: difficulty,
                                     arrangement: saved?.arrangement)
        } catch { self.error = error.localizedDescription }
    }
}

private struct SuggestionNote: View {
    let open: () -> Void

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s) {
            Image(systemName: "slider.horizontal.3")
                .foregroundStyle(Theme.review)
                .accessibilityHidden(true)
            Text(L("lesson.feeling.suggestion"))
                .font(Theme.Fonts.callout)
                .foregroundStyle(Theme.ink)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: Theme.Space.s)
            Button(L("lesson.feeling.openSuggestion"), action: open)
                .buttonStyle(GhostButtonStyle(tint: Theme.review))
        }
        .padding(Theme.Space.m)
        .background(Theme.soft(Theme.review), in: RoundedRectangle(cornerRadius: Theme.Radius.well, style: .continuous))
    }
}

/// A missing material and the action to prepare it or set up a provider.
struct StudyMaterialInvitation: View {
    enum Kind {
        case reading, practice
    }

    let kind: Kind
    let pointCount: Int
    let configured: Bool
    let write: () -> Void
    let settings: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.l) {
            IconBadge(systemImage: kind == .reading ? "text.book.closed" : "checklist", tint: Theme.jade, size: 48)
            VStack(alignment: .leading, spacing: Theme.Space.s) {
                Text(L(kind == .reading ? "lesson.write.title" : "practice.write.title"))
                    .font(Theme.display(22, weight: .semibold))
                    .foregroundStyle(Theme.ink)
                Text(message)
                    .font(Theme.Fonts.body)
                    .foregroundStyle(Theme.inkSecondary)
                    .lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if configured {
                Button(action: write) {
                    Label(L(kind == .reading ? "lesson.write.action" : "practice.write.action"), systemImage: "sparkles")
                }
                .buttonStyle(.boPrimaryLarge)
                .accessibilityIdentifier(kind == .reading ? "study.write.reading" : "study.write.practice")
            } else {
                setup
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(padding: Theme.Space.xl)
    }

    private var message: String {
        L(kind == .reading ? "lesson.write.message" : "practice.write.message")
    }

    private var setup: some View {
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            Label(L("lesson.write.noModel"), systemImage: "exclamationmark.circle")
                .font(Theme.Fonts.callout)
                .foregroundStyle(Theme.caution)
                .fixedSize(horizontal: false, vertical: true)
            Button(action: settings) {
                Label(L("app.configureAI"), systemImage: "gearshape")
            }
            .buttonStyle(.boPrimaryLarge)
        }
    }
}
