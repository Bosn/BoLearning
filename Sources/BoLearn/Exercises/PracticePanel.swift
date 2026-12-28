import AVFoundation
import BoLearnCore
import SwiftUI

/// The options of a choice question as full-width rows, each with its number key. After checking, `reveal` marks the
/// right options and any wrong selection.
struct ChoiceRows: View {
    let question: PracticeQuestion
    @Binding var selected: Set<Int>
    var locked = false
    var reveal = false

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            ForEach(Array(question.options.enumerated()), id: \.offset) { item in
                ChoiceRow(number: item.offset + 1, text: item.element, multiple: question.kind == .multiple,
                          selected: selected.contains(item.offset), mark: mark(item.offset)) {
                    toggle(item.offset)
                }
            }
        }
    }

    private func mark(_ index: Int) -> ChoiceRow.Mark {
        guard reveal else { return .none }
        if question.correctIndices.contains(index) { return .right }
        return selected.contains(index) ? .wrong : .none
    }

    private func toggle(_ index: Int) {
        guard !locked else { return }
        if question.kind == .multiple {
            if selected.contains(index) { selected.remove(index) } else { selected.insert(index) }
        } else {
            selected = [index]
        }
    }
}

private struct ChoiceRow: View {
    enum Mark { case none, right, wrong }

    let number: Int
    let text: String
    let multiple: Bool
    let selected: Bool
    let mark: Mark
    let action: () -> Void
    @State private var hovering = false

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous)
    }

    var body: some View {
        Button(action: action) {
            HStack(alignment: .center, spacing: Theme.Space.m) {
                if number <= 9 { KeyCap(String(number)) }
                Text(verbatim: text)
                    .font(Theme.Fonts.reading)
                    .foregroundStyle(Theme.ink)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: Theme.Space.s)
                Image(systemName: symbol)
                    .font(Theme.Fonts.title3)
                    .foregroundStyle(symbolTint)
            }
            .padding(.horizontal, Theme.Space.m)
            .padding(.vertical, Theme.Space.m - 2)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(shape.fill(fill))
            .overlay(shape.strokeBorder(border, lineWidth: selected ? 1.5 : 1))
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .accessibilityLabel(Text(verbatim: text))
        .accessibilityValue(markLabel)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("practice.option")
    }

    private var symbol: String {
        switch mark {
        case .right: return "checkmark.circle.fill"
        case .wrong: return "xmark.circle.fill"
        case .none:
            if multiple { return selected ? "checkmark.square.fill" : "square" }
            return selected ? "largecircle.fill.circle" : "circle"
        }
    }

    private var symbolTint: Color {
        switch mark {
        case .right: return Theme.success
        case .wrong: return Theme.danger
        case .none: return selected ? Theme.jade : Theme.inkTertiary
        }
    }

    private var fill: Color {
        switch mark {
        case .right: return Theme.soft(Theme.success)
        case .wrong: return Theme.soft(Theme.danger)
        case .none:
            if selected { return Theme.soft(Theme.jade) }
            return hovering ? Theme.sunken : Theme.surface
        }
    }

    private var border: Color {
        switch mark {
        case .right: return Theme.success.opacity(0.5)
        case .wrong: return Theme.danger.opacity(0.5)
        case .none: return selected ? Theme.jade.opacity(0.7) : Theme.hairline
        }
    }

    private var markLabel: String {
        switch mark {
        case .right: return L("practice.choice.right")
        case .wrong: return L("practice.choice.wrong")
        case .none: return ""
        }
    }
}

@MainActor final class JapaneseSpeech: ObservableObject {
    private let speaker = AVSpeechSynthesizer()
    var available: Bool { AVSpeechSynthesisVoice(language: "ja-JP")?.language.hasPrefix("ja") == true }
    func speak(_ text: String, slow: Bool) {
        guard let voice = AVSpeechSynthesisVoice(language: "ja-JP"), voice.language.hasPrefix("ja") else { return }
        stop()
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = voice
        utterance.rate = AVSpeechUtteranceDefaultSpeechRate * (slow ? 0.78 : 0.95)
        speaker.speak(utterance)
    }
    func stop() { speaker.stopSpeaking(at: .immediate) }
}

struct SpeechControls: View {
    let text: String
    @ObservedObject var speech: JapaneseSpeech
    var body: some View {
        if speech.available {
            HStack(spacing: Theme.Space.s) {
                Button { speech.speak(text, slow: false) } label: { Label(L("ex.listen"), systemImage: "speaker.wave.2") }
                    .buttonStyle(.boSecondary)
                Button { speech.speak(text, slow: true) } label: { Label(L("ex.slow"), systemImage: "tortoise") }
                    .buttonStyle(.boSecondary)
            }
        } else {
            VStack(alignment: .leading, spacing: Theme.Space.xs) {
                Text(L("ex.noVoice"))
                    .font(Theme.Fonts.caption)
                    .foregroundStyle(Theme.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                Text(verbatim: text)
                    .font(Theme.display(16, weight: .regular, for: text))
                    .foregroundStyle(Theme.ink)
                    .textSelection(.enabled)
            }
        }
    }
}

struct PracticeDraft: Codable {
    var questionID: UUID?
    var items: [String: AttemptDraft] = [:]

    mutating func rememberHint(for questionID: UUID) -> Bool {
        let id = questionID.uuidString
        guard var previous = items[id], previous.submitted != true else { return false }
        previous.hinted = true
        items[id] = previous
        return true
    }
}

/// One question's unfinished attempt. Fields added after 0.3.0 are optional, so earlier drafts still decode.
struct AttemptDraft: Codable {
    var indices: Set<Int> = []
    var code = ""
    var input = ""
    var hinted = false
    var submitted: Bool?
    /// The answer a recall question was given from memory.
    var response: String?
    /// Tracks reference assistance on a retry and in drafts saved by the previous recall flow.
    var revealed: Bool?
}

struct PracticePanel: View {
    @ObservedObject var store: LearningStore
    @ObservedObject var ai: AIService
    let course: Course
    let lesson: Lesson
    let questions: [PracticeQuestion]
    var draftNamespace: String? = nil
    /// Offered at the end of the set as the primary action; nil offers only another round.
    var nextStep: PracticeNextStep? = nil
    var onAnswer: ((UUID, ReviewOutcome) -> Void)? = nil

    @State private var index = 0
    @State private var form = AttemptDraft()
    @State private var draft = PracticeDraft()
    @State private var correct: Bool?
    @State private var output = ""
    @State private var error: String?
    @State private var attemptTask: Task<Void, Never>?
    @State private var jobID: UUID?
    @State private var assessment: RecallAssessment?
    @State private var saveTask: Task<Void, Never>?
    @StateObject private var speech = JapaneseSpeech()
    @State private var showKnown = false
    @State private var guessed = false
    @State private var finished = false
    @State private var feedbackTarget: StudyFeedbackTarget?

    private var orderedQuestions: [PracticeQuestion] {
        ordered(using: CourseProgress(course: course, store: store).adaptation)
    }
    private func ordered(using adaptation: CourseAdaptation) -> [PracticeQuestion] {
        var regular: [PracticeQuestion] = []
        var deferred: [PracticeQuestion] = []
        for question in questions where showKnown || !adaptation.isKnown(question, lesson: lesson) {
            if adaptation.isDeferred(question, lesson: lesson) { deferred.append(question) }
            else { regular.append(question) }
        }
        return regular + deferred
    }
    private var question: PracticeQuestion? {
        let items = orderedQuestions
        return items.indices.contains(index) ? items[index] : nil
    }
    private var draftPath: String {
        let prefix = "courses/\(course.id.uuidString)/practice/\(lesson.id)/\(lesson.revision)"
        return draftNamespace.map { prefix + "-" + $0 + ".json" } ?? prefix + ".json"
    }
    /// Feedback and review apply only to a current lesson of the course, not to a challenge or an archive.
    private var isCourseLesson: Bool {
        course.lessons.contains { $0.id == lesson.id && $0.revision == lesson.revision }
    }

    var body: some View {
        let adaptation = CourseProgress(course: course, store: store).adaptation
        let items: [PracticeQuestion] = ordered(using: adaptation)
        let latest: [String: PracticeMark] = PracticeMark.latestAnswers(store: store, course: course, lesson: lesson)
        VStack(alignment: .leading, spacing: Theme.Space.l) {
            if questions.contains(where: { adaptation.isKnown($0, lesson: lesson) }) {
                Toggle(L("feedback.includeKnown"), isOn: $showKnown).toggleStyle(.checkbox)
            }
            if finished && !items.isEmpty {
                summary(items, latest: latest)
            } else if items.indices.contains(index) {
                PracticeSetBar(marks: PracticeMark.marks(for: items, current: index, latest: latest), index: index,
                               move: { move(to: $0) })
                card(items[index], adaptation: adaptation, count: items.count, answered: latest)
            } else {
                EmptyState(systemImage: "checklist", title: L(questions.isEmpty ? "ex.empty" : "feedback.allKnown"),
                           message: L(questions.isEmpty ? "practice.empty.message" : "practice.allKnown.message"))
            }
            if let error {
                Label(error, systemImage: "exclamationmark.triangle")
                    .font(Theme.Fonts.callout)
                    .foregroundStyle(Theme.danger)
                    .textSelection(.enabled)
            }
        }
        .onAppear { load() }
        .onChange(of: items.map(\.id)) { _, _ in load() }
        .sheet(item: $feedbackTarget) { target in
            StudyFeedbackSheet(store: store, course: course, target: target)
        }
        .onChange(of: form.indices) { _, _ in update() }
        .onChange(of: form.code) { _, _ in beginEditedAttempt(); update() }
        .onChange(of: form.input) { _, _ in beginEditedAttempt(); update() }
        .onChange(of: form.response) { _, _ in update() }
        .onReceive(NotificationCenter.default.publisher(for: Notification.Name("BoLearnHintUsed"))) { note in
            guard note.userInfo?["lessonID"] as? UUID == lesson.id, let target = note.userInfo?["questionID"] as? UUID else { return }
            if question?.id == target {
                if correct == nil && form.submitted != true { form.hinted = true; persist() }
            } else if draft.rememberHint(for: target) { persist() }
        }
        .onDisappear {
            stop(); speech.stop(); saveTask?.cancel(); persist()
            NotificationCenter.default.post(name: .practiceAssistantContext, object: nil,
                                            userInfo: ["courseID": course.id, "lessonID": lesson.id, "revision": lesson.revision, "context": ""])
        }
    }

    // MARK: Pieces

    private func card(_ q: PracticeQuestion, adaptation: CourseAdaptation, count: Int,
                      answered: [String: PracticeMark]) -> some View {
        let rateable: Bool = isCourseLesson && (correct != nil || answered[q.id.uuidString] != nil)
        let state = PracticeCardState(question: q, known: adaptation.isKnown(q, lesson: lesson),
                                      deferred: adaptation.isDeferred(q, lesson: lesson), outcome: correct,
                                      running: jobID != nil, output: output, recallConfigured: ai.isConfigured,
                                      assessment: assessment, canRate: rateable,
                                      isLast: index + 1 >= count,
                                      savedRating: rateable ? adaptation.feedback(lesson: lesson, question: q)?.difficulty : nil)
        return PracticeQuestionCard(state: state, form: $form, guessed: $guessed, speech: speech, actions: actions(for: q))
    }

    private func actions(for q: PracticeQuestion) -> PracticeCardActions {
        PracticeCardActions(
            check: { submitSelection(q, guessed: guessed) },
            assess: { submitRecall(q) },
            run: { run(q, submit: $0) },
            stop: { stop() },
            retry: { retry() },
            advance: { advance() },
            hint: { showHint(q) },
            rate: { feedbackTarget = StudyFeedbackTarget(lesson: lesson, question: q) })
    }

    private func summary(_ items: [PracticeQuestion], latest: [String: PracticeMark]) -> some View {
        PracticeSummaryCard(marks: PracticeMark.marks(for: items, current: nil, latest: latest),
                            reviewLine: isCourseLesson ? reviewLine() : nil, next: nextStep, again: { startAgain() }) {
            if isCourseLesson {
                StudyFeelingRow(store: store, course: course, lesson: lesson) {
                    feedbackTarget = StudyFeedbackTarget(lesson: lesson, question: nil)
                }
            }
        }
    }

    /// When this lesson's ideas come back: the earliest scheduled day and how many ideas fall on it.
    private func reviewLine() -> String? {
        let review = CourseReview(course: course, store: store)
        let calendar = Calendar.current
        var days: [Date] = []
        for point in lesson.points {
            guard let state = review.state(for: point) else { continue }
            days.append(StudyReviewDay.day(state, now: review.now, calendar: calendar))
        }
        guard let first = days.min() else { return nil }
        let count: Int = days.filter { $0 == first }.count
        return StudyReviewDay.sentence(count: count, day: first, now: review.now, calendar: calendar)
    }

    // MARK: Behavior

    private func load() {
        stop(); saveTask?.cancel()
        error = nil
        do {
            if let data = try store.privateFile(relativePath: draftPath) { draft = try JSONDecoder().decode(PracticeDraft.self, from: data) }
            else { draft = PracticeDraft() }
        } catch { self.error = error.localizedDescription }
        index = orderedQuestions.firstIndex { $0.id == draft.questionID } ?? 0
        finished = false
        showCurrent()
    }

    private func showCurrent() {
        guard let q = question else { return }
        form = draft.items[q.id.uuidString] ?? AttemptDraft(code: q.starterCode ?? "", input: q.cases?.first(where: \.isSample)?.input ?? "")
        if form.submitted == true {
            resetAttempt(keepingSelection: true)
            form.response = nil
        }
        assessment = nil; output = ""; correct = nil; guessed = false; postContext()
    }

    private func resetAttempt(keepingSelection: Bool) {
        form.submitted = false
        form.hinted = false
        form.revealed = nil
        if !keepingSelection { form.indices = [] }
    }

    private func move(to newIndex: Int) {
        guard orderedQuestions.indices.contains(newIndex) else { return }
        persist(); stop(); speech.stop(); error = nil; index = newIndex; showCurrent(); persist()
    }

    private func advance() {
        if index + 1 < orderedQuestions.count {
            move(to: index + 1)
        } else {
            persist(); stop(); speech.stop()
            finished = true
        }
    }

    private func startAgain() {
        finished = false
        move(to: 0)
    }

    private func retry() {
        correct = nil
        resetAttempt(keepingSelection: false)
        if assessment != nil { form.revealed = true }
        assessment = nil
        output = ""
        guessed = false
        persist()
        postContext()
    }

    private func beginEditedAttempt() {
        guard question?.kind == .go && form.submitted == true else { return }
        form.submitted = false; form.hinted = false; correct = nil; output = ""
    }

    private func update() {
        postContext()
        saveTask?.cancel()
        saveTask = Task { @MainActor in
            do { try await Task.sleep(for: .milliseconds(350)); persist() } catch {}
        }
    }

    private func persist() {
        guard let q = question else { return }
        draft.questionID = q.id; draft.items[q.id.uuidString] = form
        do { try store.savePrivateFile(try JSONEncoder().encode(draft), relativePath: draftPath) }
        catch { self.error = error.localizedDescription }
    }

    /// Showing the question's hint counts the attempt as hinted, as a tutor hint does.
    private func showHint(_ q: PracticeQuestion) {
        guard correct == nil, form.submitted != true, !(q.kind == .recall && jobID != nil) else { return }
        form.hinted = true
        persist()
        postContext()
        guard isCourseLesson else { return }
        do {
            try store.record("hint", course: course.id, lesson: lesson,
                             details: ["questionID": q.id.uuidString, "pointID": q.pointID.uuidString, "source": "question"])
        } catch { self.error = error.localizedDescription }
    }

    private func submitSelection(_ q: PracticeQuestion, guessed: Bool) {
        guard correct == nil, !form.indices.isEmpty else { return }
        let result = q.matches(form.indices)
        do {
            try saveAnswer(q, result: result, details: ["selectedIndices": form.indices.sorted().map(String.init).joined(separator: ","), "guess": String(guessed)])
            correct = result; postContext()
        } catch { self.error = error.localizedDescription }
    }

    private func submitRecall(_ q: PracticeQuestion) {
        let response = (form.response ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard correct == nil, jobID == nil, ai.isConfigured, !response.isEmpty else { return }
        error = nil
        persist()
        let id = UUID()
        jobID = id
        attemptTask = Task { @MainActor in
            defer { if jobID == id { jobID = nil; attemptTask = nil } }
            do {
                let result = try await ai.assessRecall(question: q, learnerAnswer: response)
                try Task.checkCancellation()
                guard jobID == id, question?.id == q.id else { return }
                let verdict = result.value
                var details = result.metadata
                details["recallGrade"] = verdict.grade.rawValue
                details["recallFeedback"] = verdict.feedback
                details["response"] = response
                try saveAnswer(q, result: verdict.grade.passes, details: details)
                assessment = verdict
                correct = verdict.grade.passes
                postContext()
            } catch is CancellationError {} catch {
                if jobID == id { self.error = error.localizedDescription }
            }
        }
    }

    private func saveAnswer(_ q: PracticeQuestion, result: Bool, details: [String: String]) throws {
        var data = details
        data["questionID"] = q.id.uuidString; data["pointID"] = q.pointID.uuidString
        data["correct"] = String(result); data["hinted"] = String(form.hinted || form.revealed == true)
        data["sourceQuestionID"] = q.sourceQuestionID?.uuidString
        try store.record("answer", course: course.id, lesson: lesson, details: data)
        form.submitted = true; persist()
        let assisted = data["hinted"] == "true" || data["guess"] == "true"
        onAnswer?(q.id, ReviewOutcome(correct: result, assisted: assisted))
    }

    private func stop() {
        attemptTask?.cancel(); attemptTask = nil; jobID = nil
    }

    private func run(_ q: PracticeQuestion, submit: Bool) {
        beginEditedAttempt()
        stop(); error = nil; correct = nil; output = ""
        let id = UUID(), code = form.code, input = form.input
        jobID = id
        attemptTask = Task { @MainActor in
            defer { if jobID == id { jobID = nil; attemptTask = nil } }
            do {
                let cases = q.cases ?? []
                let runs = try await GoRunner.run(code: code, inputs: submit ? cases.map(\.input) : [input], workDirectory: try store.workDirectory())
                try Task.checkCancellation()
                guard jobID == id, question?.id == q.id else { return }
                var lines: [String] = [], passed = true
                for (i, result) in runs.enumerated() {
                    if submit {
                        let match = result.passed && GoRunner.matches(result.stdout, expected: cases[i].expected)
                        passed = passed && match
                        lines.append(LF("ex.case", i + 1) + " · " + L(match ? "ex.correct" : "ex.incorrect"))
                        if !match { lines += [L("ex.stdin") + "\n" + cases[i].input, L("ex.expected") + "\n" + cases[i].expected] }
                        if match { continue }
                    }
                    lines += [L("ex.stdout") + "\n" + result.stdout]
                    if !result.stderr.isEmpty { lines += [L("ex.stderr") + "\n" + result.stderr] }
                    lines.append(LF("ex.execution", result.status, result.seconds))
                }
                output = lines.joined(separator: "\n")
                let data = ["code": code, "input": input, "output": String(output.prefix(32768)), "questionID": q.id.uuidString]
                if submit { try saveAnswer(q, result: passed, details: data); correct = passed }
                else { try store.record("codeRun", course: course.id, lesson: lesson, details: data) }
                postContext()
            } catch is CancellationError {} catch { if jobID == id { self.error = error.localizedDescription } }
        }
    }

    private func postContext() {
        guard let q = question else { return }
        // Do not reveal keys, reference code, hidden tests or a recall model answer to the pre-submission tutor.
        let options = q.options.enumerated().map { "\($0.offset + 1). \($0.element)" }.joined(separator: "\n")
        let selections = form.indices.sorted().compactMap { q.options.indices.contains($0) ? q.options[$0] : nil }.joined(separator: " · ")
        // Keep each part separately typed: one large literal exceeds the type checker's budget on slower machines.
        var parts: [String] = ["Question: " + q.prompt, options, "Learner selection: " + selections]
        if q.kind == .go {
            let code: String = String(form.code.prefix(12000))
            let input: String = String(form.input.prefix(1500))
            parts.append("Learner code:\n" + code + "\nstdin:\n" + input)
        }
        if q.kind == .recall {
            let response: String = String((form.response ?? "").prefix(6000))
            parts.append("Learner answer from memory:\n" + response)
        }
        parts.append(String(output.prefix(4500)))
        if let correct {
            parts.append("Submitted: " + String(correct) + "\n" + q.explanation)
            if q.kind == .recall { parts.append(recallKey(q)) }
        }
        let text: String = parts.filter { !$0.isEmpty }.joined(separator: "\n")
        NotificationCenter.default.post(name: .practiceAssistantContext, object: nil,
                                        userInfo: ["courseID": course.id, "lessonID": lesson.id, "revision": lesson.revision, "questionID": q.id, "context": text])
    }

    /// The reference and assessment become tutor context after grading.
    private func recallKey(_ q: PracticeQuestion) -> String {
        let points: String = (q.keyPoints ?? []).map { "- " + $0 }.joined(separator: "\n")
        let answer: String = q.answer ?? ""
        let feedback: String = assessment.map { "\nGrade: " + $0.grade.rawValue + "\nFeedback: " + $0.feedback } ?? ""
        return "Reference answer:\n" + answer + "\nKey points:\n" + points + feedback
    }
}

/// The review day of a knowledge point and the sentence that announces it at the end of a set.
enum StudyReviewDay {
    static func day(_ state: ReviewState, now: Date, calendar: Calendar) -> Date {
        ReviewQueue.dueDate(state, at: now, calendar: calendar)
    }

    static func sentence(count: Int, day: Date, now: Date, calendar: Calendar) -> String {
        let today: Date = calendar.startOfDay(for: now)
        let days: Int = calendar.dateComponents([.day], from: today, to: day).day ?? 0
        if days <= 0 { return LC("practice.summary.reviewToday", count) }
        if days == 1 { return LC("practice.summary.reviewTomorrow", count) }
        let date: String = Presentation.date(day)
        return LC("practice.summary.reviewLater", count).replacingOccurrences(of: "{date}", with: date)
    }
}
