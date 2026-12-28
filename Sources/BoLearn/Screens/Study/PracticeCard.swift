import SwiftUI

private extension RecallGrade {
    var tone: OutcomeTone {
        switch self {
        case .got: return .correct
        case .partly: return .partly
        case .missed: return .missed
        }
    }
}

/// The step after the last question of a set, chosen by the screen that shows the set.
struct PracticeNextStep {
    let title: String
    let systemImage: String
    let action: () -> Void
}

/// Everything the question card shows about one attempt. `PracticePanel` owns the state and the persistence.
struct PracticeCardState {
    let question: PracticeQuestion
    var known = false
    var deferred = false
    /// Nil until the attempt is checked; then whether it counts as correct.
    var outcome: Bool? = nil
    var running = false
    var output = ""
    var recallConfigured = true
    var assessment: RecallAssessment?
    var canRate = false
    var isLast = false
    var savedRating: FeedbackDifficulty? = nil
}

/// What the card's controls do.
struct PracticeCardActions {
    var check: () -> Void = {}
    var assess: () -> Void = {}
    var run: (Bool) -> Void = { _ in }
    var stop: () -> Void = {}
    var retry: () -> Void = {}
    var advance: () -> Void = {}
    var hint: () -> Void = {}
    var rate: () -> Void = {}
}

/// One question on a card: its prompt, the way to answer it, an optional hint and, once checked, the result.
struct PracticeQuestionCard: View {
    let state: PracticeCardState
    @Binding var form: AttemptDraft
    @Binding var guessed: Bool
    @ObservedObject var speech: JapaneseSpeech
    let actions: PracticeCardActions

    private var question: PracticeQuestion { state.question }
    private var graded: Bool { state.outcome != nil }

    var body: some View {
        if question.kind.isChoice {
            card.modifier(ChoiceKeyboard(optionCount: question.options.count, select: { select($0) }, confirm: { confirm() }))
        } else {
            card
        }
    }

    private var card: some View {
        VStack(alignment: .leading, spacing: Theme.Space.l) {
            PracticeCardHeader(state: state, hintShown: form.hinted, hint: actions.hint)
            PracticePrompt(question: question)
            if question.kind == .listening, let text = question.audioText {
                SpeechControls(text: text, speech: speech)
            }
            answerArea
            if form.hinted, let hint = question.hint, !hint.isEmpty {
                HintNote(text: hint)
            }
            if let outcome = state.outcome {
                Rectangle().fill(Theme.hairline).frame(height: 1)
                result(outcome)
            } else if question.kind.isChoice {
                ChoiceFooter(optionCount: question.options.count, canCheck: !form.indices.isEmpty, guessed: $guessed,
                             check: actions.check)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(padding: Theme.Space.xl)
    }

    @ViewBuilder private var answerArea: some View {
        switch question.kind {
        case .go:
            GoWorkspace(question: question, form: $form, running: state.running, graded: graded, output: state.output,
                        run: actions.run, stop: actions.stop)
        case .recall:
            RecallArea(text: Binding(get: { form.response ?? "" }, set: { form.response = $0 }),
                       configured: state.recallConfigured, running: state.running, graded: graded,
                       submit: actions.assess, stop: actions.stop)
        default:
            ChoiceRows(question: question, selected: $form.indices, locked: graded, reveal: graded)
        }
    }

    private func result(_ outcome: Bool) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.l) {
            PracticeOutcomeView(tone: tone(outcome), title: resultTitle(outcome), detail: answerLine,
                                explanation: state.assessment?.feedback ?? question.explanation,
                                vocabulary: vocabulary, speech: speech)
            if question.kind == .recall {
                RecallReference(question: question)
            }
            PracticeResultActions(isLast: state.isLast, canRate: state.canRate, savedRating: state.savedRating,
                                  advance: actions.advance, retry: actions.retry, rate: actions.rate)
        }
    }

    private func tone(_ outcome: Bool) -> OutcomeTone {
        if let grade = state.assessment?.grade {
            return grade.tone
        }
        return outcome ? .correct : .missed
    }

    private func resultTitle(_ outcome: Bool) -> String {
        if let grade = state.assessment?.grade {
            return L("practice.recall.result." + grade.rawValue)
        }
        return L(outcome ? "ex.correct" : "ex.incorrect")
    }

    private var answerLine: String? {
        guard question.kind.isChoice else { return nil }
        let answers: [String] = question.correctIndices.compactMap { index in
            question.options.indices.contains(index) ? question.options[index] : nil
        }
        return answers.joined(separator: " · ")
    }

    private var vocabulary: StudyVocabulary? {
        guard let example = question.example, let reading = question.reading else { return nil }
        return StudyVocabulary(term: question.term, reading: reading, meaning: question.meaning, example: example,
                              speechText: example)
    }

    private func select(_ index: Int) {
        guard !graded, question.options.indices.contains(index) else { return }
        if question.kind == .multiple {
            if form.indices.contains(index) { form.indices.remove(index) } else { form.indices.insert(index) }
        } else {
            form.indices = [index]
        }
    }

    private func confirm() {
        if graded {
            actions.advance()
        } else if !form.indices.isEmpty {
            actions.check()
        }
    }
}

// MARK: - Header, prompt and hint

private struct PracticeCardHeader: View {
    let state: PracticeCardState
    let hintShown: Bool
    let hint: () -> Void

    private var canHint: Bool {
        guard state.outcome == nil, !hintShown, let text = state.question.hint,
              !(state.question.kind == .recall && state.running) else { return false }
        return !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        HStack(alignment: .center, spacing: Theme.Space.s) {
            Eyebrow(state.question.kind.title, tint: Theme.jade)
            if state.known {
                Pill(L("feedback.known"), systemImage: "forward.circle", tint: Theme.inkSecondary)
            } else if state.deferred {
                Pill(L("feedback.deferred"), systemImage: "clock", tint: Theme.inkSecondary)
            }
            Spacer(minLength: Theme.Space.s)
            if canHint {
                Button(action: hint) {
                    Label(L("practice.hint.show"), systemImage: "lightbulb")
                }
                .buttonStyle(GhostButtonStyle(tint: Theme.caution))
                .help(L("practice.hint.help"))
                .accessibilityIdentifier("practice.hint")
            }
        }
    }
}

struct PracticePrompt: View {
    let question: PracticeQuestion

    var body: some View {
        let lineSpacing = question.kind == .go ? Theme.readingLineSpacing : 4
        let markdown = MarkdownView(text: question.prompt, lazy: false,
                                    paragraphStyle: MarkdownParagraphStyle(font: font, lineSpacing: lineSpacing))
        if markdown.hasFencedCode {
            markdown
        } else {
            Text(verbatim: question.prompt)
                .font(font)
                .foregroundStyle(Theme.ink)
                .lineSpacing(lineSpacing)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .textSelection(.enabled)
        }
    }

    /// A long programming brief reads better in the reading face than in the display face.
    private var font: Font {
        if question.kind == .go { return Theme.Fonts.reading }
        return Theme.display(20, weight: .semibold, for: question.prompt)
    }
}

private struct HintNote: View {
    let text: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s) {
            Image(systemName: "lightbulb.fill")
                .foregroundStyle(Theme.caution)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: Theme.Space.xs) {
                Text(verbatim: text)
                    .font(Theme.Fonts.body)
                    .foregroundStyle(Theme.ink)
                    .fixedSize(horizontal: false, vertical: true)
                Text(L("practice.hint.counts"))
                    .font(Theme.Fonts.caption)
                    .foregroundStyle(Theme.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(Theme.Space.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.soft(Theme.caution), in: RoundedRectangle(cornerRadius: Theme.Radius.well, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityLabel(L("practice.hint.label"))
        .accessibilityValue(Text(verbatim: text))
    }
}

// MARK: - Checking and the result

private struct ChoiceFooter: View {
    let optionCount: Int
    let canCheck: Bool
    @Binding var guessed: Bool
    let check: () -> Void

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: Theme.Space.m) {
                controls
                Spacer(minLength: Theme.Space.s)
                Text(LF("practice.keys", min(optionCount, 9)))
                    .font(Theme.Fonts.caption)
                    .foregroundStyle(Theme.inkTertiary)
                    .lineLimit(1)
            }
            HStack(spacing: Theme.Space.m) {
                controls
                Spacer(minLength: 0)
            }
        }
    }

    @ViewBuilder private var controls: some View {
        Button(L("practice.check"), action: check)
            .buttonStyle(.boPrimaryLarge)
            .disabled(!canCheck)
            .accessibilityIdentifier("practice.check")
        Button(L("ex.guessed")) { guessed.toggle() }
            .buttonStyle(.boChip(selected: guessed))
            .help(L("practice.guessed.help"))
    }
}

/// How a checked answer turned out.
enum OutcomeTone {
    case correct, partly, missed

    var tint: Color {
        switch self {
        case .correct: return Theme.success
        case .partly: return Theme.caution
        case .missed: return Theme.ember
        }
    }

    var symbol: String {
        switch self {
        case .correct: return "checkmark.circle.fill"
        case .partly: return "circle.lefthalf.filled"
        case .missed: return "arrow.counterclockwise.circle.fill"
        }
    }
}

/// A word with its reading, meaning and example sentence, spoken on request.
struct StudyVocabulary {
    let term: String?
    let reading: String
    let meaning: String?
    let example: String
    let speechText: String
}

/// The result of a checked answer: the verdict, the right answer, the explanation and, for a word, its card.
/// Practice and daily Japanese share it so a result reads the same everywhere.
struct PracticeOutcomeView: View {
    let tone: OutcomeTone
    let title: String
    let detail: String?
    let explanation: String
    let vocabulary: StudyVocabulary?
    @ObservedObject var speech: JapaneseSpeech

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            Label {
                Text(title).font(Theme.Fonts.title3)
            } icon: {
                Image(systemName: tone.symbol)
            }
            .foregroundStyle(tone.tint)
            if let detail, !detail.isEmpty {
                VStack(alignment: .leading, spacing: 2) {
                    Eyebrow(L("ex.answer"))
                    Text(verbatim: detail)
                        .font(Theme.Fonts.bodyStrong)
                        .foregroundStyle(Theme.ink)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Text(verbatim: explanation)
                .font(Theme.Fonts.reading)
                .lineSpacing(4)
                .foregroundStyle(Theme.ink)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
            if let vocabulary {
                VocabularyBlock(card: vocabulary, speech: speech)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct VocabularyBlock: View {
    let card: StudyVocabulary
    @ObservedObject var speech: JapaneseSpeech

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s) {
                if let term = card.term {
                    Text(verbatim: term).font(Theme.display(24, weight: .semibold, for: term))
                }
                Text(verbatim: card.reading).font(Theme.Fonts.body).foregroundStyle(Theme.inkSecondary)
                if let meaning = card.meaning {
                    Text(verbatim: meaning).font(Theme.Fonts.bodyStrong).foregroundStyle(Theme.ink)
                }
            }
            Text(verbatim: card.example)
                .font(Theme.display(17, weight: .regular, for: card.example))
                .foregroundStyle(Theme.ink)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
            SpeechControls(text: card.speechText, speech: speech)
        }
        .padding(Theme.Space.l)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.sunken.opacity(0.7), in: RoundedRectangle(cornerRadius: Theme.Radius.well, style: .continuous))
    }
}

private struct PracticeResultActions: View {
    let isLast: Bool
    let canRate: Bool
    let savedRating: FeedbackDifficulty?
    let advance: () -> Void
    let retry: () -> Void
    let rate: () -> Void

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: Theme.Space.m) {
                buttons
                Spacer(minLength: Theme.Space.s)
                rating
            }
            VStack(alignment: .leading, spacing: Theme.Space.s) {
                HStack(spacing: Theme.Space.m) { buttons }
                rating
            }
        }
    }

    @ViewBuilder private var buttons: some View {
        Button(action: advance) {
            Label(L(isLast ? "practice.finish" : "ex.next"), systemImage: isLast ? "flag.checkered" : "arrow.right")
        }
        .buttonStyle(.boPrimaryLarge)
        .accessibilityIdentifier("practice.advance")
        Button(L("ex.retry"), action: retry)
            .buttonStyle(.boSecondaryLarge)
            .accessibilityIdentifier("practice.retry")
    }

    @ViewBuilder private var rating: some View {
        if canRate {
            StudyRateButton(question: true, saved: savedRating, action: rate)
        }
    }
}

/// The quiet way to the feedback sheet, with the saved rating beside it.
struct StudyRateButton: View {
    let question: Bool
    let saved: FeedbackDifficulty?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: "bubble.left.and.text.bubble.right")
        }
        .buttonStyle(GhostButtonStyle(tint: Theme.inkSecondary))
    }

    private var title: String {
        let base: String = L(question ? "feedback.rateQuestion" : "feedback.rateLesson")
        guard let saved else { return base }
        return base + " · " + L("feedback.difficulty." + saved.rawValue)
    }
}

// MARK: - Keyboard

/// Number keys pick an option and Return checks or continues, while the card has keyboard focus. Text fields keep
/// their keys, so cards with a text area do not use this.
struct ChoiceKeyboard: ViewModifier {
    let optionCount: Int
    let select: (Int) -> Void
    let confirm: () -> Void
    @FocusState private var focused: Bool

    func body(content: Content) -> some View {
        content
            .focusable()
            .focusEffectDisabled()
            .focused($focused)
            .onKeyPress(characters: .decimalDigits) { press in
                guard let digit = Int(press.characters), digit >= 1, digit <= min(9, optionCount) else { return .ignored }
                select(digit - 1)
                return .handled
            }
            .onKeyPress(.return) {
                confirm()
                return .handled
            }
            .onAppear { focused = true }
    }
}
