import SwiftUI

// MARK: - Recall

/// Write an answer from memory and send it to the configured model for assessment.
struct RecallArea: View {
    @Binding var text: String
    let configured: Bool
    let running: Bool
    let graded: Bool
    let submit: () -> Void
    let stop: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.l) {
            RecallEditor(text: $text, locked: graded || running)
            if running {
                HStack(spacing: Theme.Space.m) {
                    ProgressView().controlSize(.small).accessibilityHidden(true)
                    Text(L("practice.recall.checking"))
                        .font(Theme.Fonts.callout)
                        .foregroundStyle(Theme.inkSecondary)
                        .accessibilityIdentifier("practice.recall.checking")
                    Button(L("ai.cancel"), action: stop)
                        .buttonStyle(.boSecondary)
                        .accessibilityIdentifier("practice.recall.cancel")
                }
            } else if !graded {
                Button(action: submit) {
                    Label(L("practice.recall.submit"), systemImage: "checkmark.circle")
                }
                .buttonStyle(.boPrimaryLarge)
                .disabled(!configured || text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .accessibilityIdentifier("practice.recall.submit")
                if !configured {
                    Text(L("practice.recall.configure"))
                        .font(Theme.Fonts.callout)
                        .foregroundStyle(Theme.inkSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }
}

private struct RecallEditor: View {
    @Binding var text: String
    let locked: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            Label(L("practice.recall.label"), systemImage: "brain.head.profile")
                .font(Theme.Fonts.bodyStrong)
                .foregroundStyle(Theme.review)
            Text(L("practice.recall.prompt"))
                .font(Theme.Fonts.callout)
                .foregroundStyle(Theme.inkSecondary)
                .fixedSize(horizontal: false, vertical: true)
            TextEditor(text: $text)
                .font(Theme.Fonts.reading)
                .lineSpacing(3)
                .scrollContentBackground(.hidden)
                .padding(Theme.Space.s)
                .frame(minHeight: 110)
                .background(Theme.sunken.opacity(0.7), in: RoundedRectangle(cornerRadius: Theme.Radius.well,
                                                                           style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: Theme.Radius.well, style: .continuous)
                        .strokeBorder(Theme.hairline, lineWidth: 1)
                }
                .disabled(locked)
                .accessibilityLabel(L("practice.recall.label"))
                .accessibilityIdentifier("practice.recall.answer")
        }
    }
}

struct RecallReference: View {
    let question: PracticeQuestion

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            Eyebrow(L("practice.recall.model"), tint: Theme.review)
            MarkdownView(text: question.answer ?? "")
            let points = question.keyPoints ?? []
            if !points.isEmpty {
                Eyebrow(L("practice.recall.keyPoints"), tint: Theme.review)
                ForEach(Array(points.enumerated()), id: \.offset) { item in
                    Label {
                        Text(verbatim: item.element)
                            .font(Theme.Fonts.body)
                            .foregroundStyle(Theme.ink)
                            .fixedSize(horizontal: false, vertical: true)
                    } icon: {
                        Image(systemName: "circle.fill")
                            .font(Theme.Fonts.caption)
                            .foregroundStyle(Theme.review)
                            .accessibilityHidden(true)
                    }
                }
            }
            if !question.explanation.isEmpty {
                MarkdownView(text: question.explanation)
            }
        }
        .padding(Theme.Space.l)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.soft(Theme.review), in: RoundedRectangle(cornerRadius: Theme.Radius.well, style: .continuous))
    }
}

// MARK: - Go

/// A Go problem: the brief with its formats and samples, the editor and input as wells, the run controls and the
/// console.
struct GoWorkspace: View {
    let question: PracticeQuestion
    @Binding var form: AttemptDraft
    let running: Bool
    let graded: Bool
    let output: String
    let run: (Bool) -> Void
    let stop: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.l) {
            GoBrief(question: question)
            CodeWell(title: L("ex.code"), text: $form.code, minHeight: 220, locked: running, language: "go")
                .id(question.id)
            CodeWell(title: L("ex.stdin"), text: $form.input, minHeight: 60, locked: running)
            runRow
            if !output.isEmpty {
                StudyConsole(output: output)
            }
        }
    }

    private var runRow: some View {
        HStack(spacing: Theme.Space.m) {
            Button { run(false) } label: { Label(L("ex.run"), systemImage: "play.fill") }
                .buttonStyle(.boSecondaryLarge)
                .disabled(running)
            submit
            if running {
                ProgressView().controlSize(.small)
                Button { stop() } label: { Label(L("ex.stop"), systemImage: "stop.fill") }
                    .buttonStyle(.boSecondary)
            }
            Spacer(minLength: 0)
        }
    }

    /// Submitting is the primary action until the attempt has a result; then moving on is.
    @ViewBuilder private var submit: some View {
        if graded {
            Button(L("ex.submit")) { run(true) }.buttonStyle(.boSecondaryLarge).disabled(running)
        } else {
            Button(L("ex.submit")) { run(true) }.buttonStyle(.boPrimaryLarge).disabled(running)
        }
    }
}

private struct GoBrief: View {
    let question: PracticeQuestion

    private var samples: [GoCase] { (question.cases ?? []).filter(\.isSample) }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            format(L("ex.inputFormat"), question.inputFormat)
            format(L("ex.outputFormat"), question.outputFormat)
            ForEach(Array(samples.enumerated()), id: \.offset) { item in
                sample(item.element, number: item.offset + 1)
            }
        }
    }

    private func format(_ title: String, _ text: String?) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Eyebrow(title)
            Text(verbatim: text ?? "")
                .font(Theme.Fonts.body)
                .foregroundStyle(Theme.ink)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
        }
    }

    private func sample(_ sample: GoCase, number: Int) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.xs) {
            Eyebrow(LF("ex.sample", number))
            HStack(alignment: .top, spacing: Theme.Space.s) {
                SampleWell(title: L("ex.stdin"), text: sample.input)
                SampleWell(title: L("ex.expected"), text: sample.expected)
            }
        }
    }
}

private struct SampleWell: View {
    let title: String
    let text: String

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.xs) {
            Text(title)
                .font(Theme.Fonts.caption)
                .foregroundStyle(Theme.inkTertiary)
            Text(verbatim: text)
                .font(Theme.Fonts.code)
                .foregroundStyle(Theme.ink)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
        }
        .padding(Theme.Space.m)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .background(Theme.sunken, in: RoundedRectangle(cornerRadius: Theme.Radius.chip, style: .continuous))
    }
}

private struct CodeWell: View {
    let title: String
    @Binding var text: String
    let minHeight: CGFloat
    let locked: Bool
    var language: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.xs) {
            Eyebrow(title)
            editor
                .frame(minHeight: minHeight)
                .background(Theme.sunken, in: RoundedRectangle(cornerRadius: Theme.Radius.well, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: Theme.Radius.well, style: .continuous)
                        .strokeBorder(Theme.hairline, lineWidth: 1)
                }
        }
    }

    @ViewBuilder private var editor: some View {
        if let language {
            SyntaxCodeEditor(text: $text, language: language, label: title, locked: locked, minimumHeight: minHeight)
        } else {
            TextEditor(text: $text)
                .font(Theme.Fonts.code)
                .scrollContentBackground(.hidden)
                .padding(Theme.Space.s)
                .disabled(locked)
                .accessibilityLabel(title)
        }
    }
}

private struct StudyConsole: View {
    let output: String

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.xs) {
            Eyebrow(L("practice.go.console"))
            Text(verbatim: output)
                .font(Theme.Fonts.code)
                .foregroundStyle(Theme.ink)
                .lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
                .padding(Theme.Space.m)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.sunken, in: RoundedRectangle(cornerRadius: Theme.Radius.well, style: .continuous))
        }
    }
}

// MARK: - Progress across the set

/// One question's place in the set.
enum PracticeMark: Equatable {
    case passed, confirmedByFollowUp, missed, current, notYet

    var symbol: String {
        switch self {
        case .passed: return "checkmark.circle.fill"
        case .confirmedByFollowUp: return "checkmark.seal.fill"
        case .missed: return "arrow.counterclockwise.circle.fill"
        case .current: return "circle.inset.filled"
        case .notYet: return "circle"
        }
    }

    var tint: Color {
        switch self {
        case .passed, .confirmedByFollowUp: return Theme.success
        case .missed: return Theme.ember
        case .current: return Theme.jade
        case .notYet: return Theme.inkTertiary
        }
    }

    var label: String {
        switch self {
        case .passed: return L("practice.mark.passed")
        case .confirmedByFollowUp: return L("practice.followUp.verified")
        case .missed: return L("practice.mark.missed")
        case .current: return L("practice.mark.current")
        case .notYet: return L("practice.mark.notYet")
        }
    }

    /// Original questions can also be satisfied by a transfer check. A follow-up round scores the first try.
    @MainActor static func latestAnswers(store: LearningStore, course: Course, lesson: Lesson) -> [String: PracticeMark] {
        var result: [String: PracticeMark] = [:]
        for event in store.events where event.kind == "answer" && event.courseID == course.id {
            guard event.lessonID == lesson.id, event.revision == lesson.revision,
                  let id = event.details["questionID"] else { continue }
            if event.details["sourceQuestionID"] == nil {
                result[id] = event.details["correct"] == "true" ? .passed : .missed
            } else if result[id] == nil {
                result[id] = event.details["confirmedSourceID"] == nil ? .missed : .passed
            }
            if let source = event.details["confirmedSourceID"] { result[source] = .confirmedByFollowUp }
        }
        return result
    }

    static func marks(for questions: [PracticeQuestion], current: Int?, latest: [String: PracticeMark]) -> [PracticeMark] {
        var marks: [PracticeMark] = []
        for (index, question) in questions.enumerated() {
            if index == current {
                marks.append(.current)
            } else if let mark = latest[question.id.uuidString] {
                marks.append(mark)
            } else {
                marks.append(.notYet)
            }
        }
        return marks
    }
}

/// The marks of the whole set, the position, and previous and next.
struct PracticeSetBar: View {
    let marks: [PracticeMark]
    let index: Int
    let move: (Int) -> Void

    var body: some View {
        HStack(spacing: Theme.Space.m) {
            Text(LF("practice.position", index + 1, marks.count))
                .font(Theme.Fonts.caption.weight(.semibold).monospacedDigit())
                .foregroundStyle(Theme.inkSecondary)
                .fixedSize()
            PracticeMarkRow(marks: marks, move: move)
            Spacer(minLength: Theme.Space.s)
            Button { move(index - 1) } label: { Image(systemName: "chevron.left") }
                .buttonStyle(.boSecondary)
                .disabled(index == 0)
                .help(L("ex.previous"))
                .accessibilityLabel(L("ex.previous"))
            Button { move(index + 1) } label: { Image(systemName: "chevron.right") }
                .buttonStyle(.boSecondary)
                .disabled(index + 1 >= marks.count)
                .help(L("ex.next"))
                .accessibilityLabel(L("ex.next"))
        }
    }
}

struct PracticeMarkRow: View {
    let marks: [PracticeMark]
    var move: ((Int) -> Void)? = nil

    var body: some View {
        HStack(spacing: 5) {
            ForEach(Array(marks.enumerated()), id: \.offset) { item in
                Button { move?(item.offset) } label: {
                    Image(systemName: item.element.symbol)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(item.element.tint)
                }
                .buttonStyle(.plain)
                .allowsHitTesting(move != nil)
                .help(item.element.label)
                .accessibilityLabel(LF("practice.mark.label", item.offset + 1, item.element.label))
            }
        }
    }
}

// MARK: - End of the set

/// The end of a set: how it went, when its ideas come back, how the lesson felt and the next step.
struct PracticeSummaryCard<Feeling: View>: View {
    let marks: [PracticeMark]
    let reviewLine: String?
    let next: PracticeNextStep?
    let again: () -> Void
    @ViewBuilder let feeling: () -> Feeling

    private var passed: Int { marks.filter { $0 == .passed || $0 == .confirmedByFollowUp }.count }
    private var missed: Int { marks.filter { $0 == .missed }.count }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.xl) {
            HStack(alignment: .center, spacing: Theme.Space.xl) {
                ProgressRing(value: fraction, tint: Theme.success, lineWidth: 7) {
                    Text(verbatim: String(passed) + "/" + String(marks.count))
                        .font(Theme.Fonts.title3.monospacedDigit())
                        .foregroundStyle(Theme.ink)
                }
                .frame(width: 76, height: 76)
                headline
            }
            PracticeMarkRow(marks: marks)
            if let reviewLine {
                Label(reviewLine, systemImage: "arrow.triangle.2.circlepath")
                    .font(Theme.Fonts.body)
                    .foregroundStyle(Theme.ink)
                    .fixedSize(horizontal: false, vertical: true)
            }
            feeling()
            actions
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(padding: Theme.Space.xl)
    }

    private var fraction: Double {
        guard !marks.isEmpty else { return 0 }
        return Double(passed) / Double(marks.count)
    }

    private var headline: some View {
        VStack(alignment: .leading, spacing: Theme.Space.xs) {
            Eyebrow(L("practice.summary.eyebrow"), tint: Theme.success)
            Text(LF("practice.summary.title", passed, marks.count))
                .font(Theme.display(24, weight: .semibold))
                .foregroundStyle(Theme.ink)
                .fixedSize(horizontal: false, vertical: true)
            Text(missed == 0 ? L("practice.summary.allPassed") : LC("practice.summary.missed", missed))
                .font(Theme.Fonts.body)
                .foregroundStyle(Theme.inkSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var actions: some View {
        HStack(spacing: Theme.Space.m) {
            if let next {
                Button(action: next.action) {
                    Label(next.title, systemImage: next.systemImage)
                }
                .buttonStyle(.boPrimaryLarge)
                .accessibilityIdentifier("practice.summary.next")
            }
            Button(L("practice.summary.again"), action: again)
                .buttonStyle(.boSecondaryLarge)
            Spacer(minLength: 0)
        }
    }
}
