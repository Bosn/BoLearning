import SwiftUI

/// The tutor conversation and its composer share one pending turn.
struct TutorPanel: View {
    @ObservedObject var store: LearningStore
    let course: Course
    let lesson: Lesson
    @ObservedObject var ai: AIService
    let exerciseContext: String
    var questionID: UUID? = nil
    let settings: () -> Void
    var close: (() -> Void)? = nil
    @State private var query = ""
    @State private var pending: (question: String, draftToRestore: String?)?
    @State private var replyTask: Task<Void, Never>?
    @State private var error: String?
    @State private var confirmsClear = false
    @FocusState private var inputFocused: Bool

    private var canSend: Bool {
        ai.isConfigured && pending == nil && !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var history: TutorHistory {
        TutorHistory(scope: TutorScope(courseID: course.id, lesson: lesson), events: store.events)
    }

    var body: some View {
        let history = history
        return VStack(spacing: 0) {
            TutorHeader(clear: { confirmsClear = true }, close: close)
            Rectangle().fill(Theme.hairline).frame(height: 1)
            TutorConversation(entries: history.exchanges, pendingQuestion: pending?.question, configured: ai.isConfigured)
            Rectangle().fill(Theme.hairline).frame(height: 1)
            composer
        }
        .background(Theme.surface)
        .interactionSurface(.tutor)
        .onDisappear { stopReply() }
        .onChange(of: history.resetID) { _, _ in
            stopReply()
            query = ""
        }
        .confirmationDialog(L("tutor.clear"), isPresented: $confirmsClear, titleVisibility: .visible) {
            Button(L("tutor.clear"), role: .destructive, action: clearConversation)
                .accessibilityIdentifier("tutor.clear.confirm")
            Button(L("app.cancel"), role: .cancel) {}
        } message: {
            Text(L("tutor.clear.message"))
        }
        .problem($error)
    }

    @ViewBuilder private var composer: some View {
        if ai.isConfigured || pending != nil {
            VStack(alignment: .leading, spacing: Theme.Space.m) {
                TutorQuickRequests(hasQuestion: questionID != nil, disabled: pending != nil) { text in
                    send(text, fromInput: false)
                }
                input
            }
            .padding(Theme.Space.m)
        } else {
            TutorSetup(settings: settings)
        }
    }

    private var input: some View {
        HStack(alignment: .bottom, spacing: Theme.Space.s) {
            TextField(L("tutor.placeholder"), text: $query, axis: .vertical)
                .textFieldStyle(.plain)
                .font(Theme.Fonts.body)
                .lineLimit(1...6)
                .focused($inputFocused)
                .disabled(pending != nil)
                .onSubmit { send(query, fromInput: true) }
                .onKeyPress(.return, phases: .down) { press in
                    guard press.modifiers.contains(.shift) else { return .ignored }
                    query += "\n"
                    return .handled
                }
                .accessibilityLabel(L("tutor.inputLabel"))
                .accessibilityIdentifier("tutor.input")
            if pending != nil {
                Button(action: stopReply) {
                    Image(systemName: "stop.circle.fill")
                        .font(Theme.Fonts.title2)
                        .foregroundStyle(Theme.inkSecondary)
                }
                .buttonStyle(.plain)
                .help(L("tutor.stop"))
                .accessibilityLabel(L("tutor.stop"))
                .accessibilityIdentifier("tutor.stop")
            } else {
                Button { send(query, fromInput: true) } label: {
                    Image(systemName: "arrow.up.circle.fill")
                        .font(Theme.Fonts.title2)
                        .foregroundStyle(canSend ? Theme.jade : Theme.inkTertiary)
                }
                .buttonStyle(.plain)
                .disabled(!canSend)
                .help(L("app.send"))
                .accessibilityLabel(L("app.send"))
                .accessibilityIdentifier("tutor.send")
            }
        }
        .padding(.horizontal, Theme.Space.m)
        .padding(.vertical, Theme.Space.s)
        .background(Theme.canvas, in: RoundedRectangle(cornerRadius: Theme.Radius.well, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: Theme.Radius.well, style: .continuous)
                .strokeBorder(inputFocused ? Theme.jade.opacity(0.6) : Theme.hairline, lineWidth: 1)
        }
    }

    private func stopReply() {
        replyTask?.cancel()
        if let draft = pending?.draftToRestore { query = draft }
        pending = nil
        replyTask = nil
    }

    private func clearConversation() {
        do {
            try store.record("tutorCleared", course: course.id, lesson: lesson)
            stopReply()
            query = ""
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func send(_ text: String, fromInput: Bool) {
        let question = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard ai.isConfigured, pending == nil, !question.isEmpty else { return }
        let history = history
        var configuration = ai.metadata
        configuration["requestID"] = UUID().uuidString
        configuration["conversationID"] = history.resetID
        configuration["questionID"] = questionID?.uuidString
        configuration["question"] = question
        var submitted = configuration
        submitted["input"] = text
        do {
            try store.record("tutorQuestion", course: course.id, lesson: lesson, details: submitted)
        } catch {
            self.error = error.localizedDescription
            return
        }
        let draftToRestore = fromInput ? text : nil
        pending = (question, draftToRestore)
        if fromInput { query = "" }
        let submittedQuestionID = questionID
        let context = [
            String((store.lecture(course: course.id, lesson: lesson) ?? "").prefix(18000)),
            exerciseContext, history.recentContext,
        ].joined(separator: "\n")
        replyTask = Task { @MainActor in
            do {
                let reply = try await ai.assistant(
                    course: course, lesson: lesson, context: context, question: question,
                    profile: PracticeDifficultyProfile(store: store, course: course, points: lesson.points))
                try Task.checkCancellation()
                var details = configuration
                details["reply"] = reply
                try store.record("tutor", course: course.id, lesson: lesson, details: details)
                if let submittedQuestionID {
                    NotificationCenter.default.post(
                        name: .init("BoLearnHintUsed"), object: nil,
                        userInfo: ["lessonID": lesson.id, "questionID": submittedQuestionID])
                }
            } catch {
                // An old task can finish after Stop and a new send. Its draft has already been restored.
                guard !Task.isCancelled else { return }
                if let draftToRestore { query = draftToRestore }
                if !(error is CancellationError) { self.error = error.localizedDescription }
            }
            pending = nil
            replyTask = nil
        }
    }
}

private struct TutorHeader: View {
    let clear: () -> Void
    let close: (() -> Void)?

    var body: some View {
        HStack(spacing: Theme.Space.s) {
            Image(systemName: "bubble.left.and.text.bubble.right")
                .foregroundStyle(Theme.jade)
                .accessibilityHidden(true)
            Text(L("app.assistant"))
                .font(Theme.Fonts.title3)
                .foregroundStyle(Theme.ink)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: Theme.Space.s)
            Button(action: clear) {
                Image(systemName: "trash")
                    .font(Theme.Fonts.callout)
                    .foregroundStyle(Theme.inkSecondary)
                    .frame(width: Theme.Space.xl, height: Theme.Space.xl)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(L("tutor.clear"))
            .accessibilityLabel(L("tutor.clear"))
            .accessibilityIdentifier("tutor.clear")
            if let close {
                Button(action: close) {
                    Image(systemName: "xmark")
                        .font(Theme.Fonts.caption.weight(.semibold))
                        .foregroundStyle(Theme.inkSecondary)
                        .frame(width: 24, height: 24)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(L("tutor.close"))
                .accessibilityLabel(L("tutor.close"))
            }
        }
        .padding(.horizontal, Theme.Space.l)
        .padding(.vertical, Theme.Space.m)
    }
}

/// The exchanges so far, newest at the bottom and kept in view, with the progress of a pending reply.
struct TutorConversation: View {
    let entries: [StudyEvent]
    let pendingQuestion: String?
    let configured: Bool
    private let bottom = "conversation-end"

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Space.l) {
                    if entries.isEmpty && pendingQuestion == nil {
                        TutorIntro(configured: configured)
                    }
                    ForEach(entries) { entry in
                        TutorExchange(question: entry.details["question"] ?? "", reply: entry.details["reply"] ?? "")
                    }
                    if let pendingQuestion {
                        VStack(alignment: .leading, spacing: Theme.Space.s) {
                            TutorQuestionBubble(text: pendingQuestion)
                            TutorWaitingIndicator()
                        }
                    }
                    Color.clear.frame(height: 1).id(bottom)
                }
                .padding(Theme.Space.l)
            }
            .onAppear { proxy.scrollTo(bottom, anchor: .bottom) }
            .onChange(of: entries.count) { _, _ in proxy.scrollTo(bottom, anchor: .bottom) }
            .onChange(of: pendingQuestion) { _, _ in proxy.scrollTo(bottom, anchor: .bottom) }
        }
        .frame(maxHeight: .infinity)
    }
}

private struct TutorWaitingIndicator: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: Theme.Space.s) {
            if reduceMotion {
                Image(systemName: "ellipsis")
            } else {
                ProgressView().controlSize(.small)
            }
            Text(L("tutor.waiting"))
        }
        .font(Theme.Fonts.callout)
        .foregroundStyle(Theme.inkSecondary)
        .padding(.vertical, Theme.Space.xs)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L("tutor.waiting"))
        .accessibilityIdentifier("tutor.waiting")
    }
}

private struct TutorQuestionBubble: View {
    let text: String

    var body: some View {
        HStack {
            Spacer(minLength: Theme.Space.xxl)
            Text(verbatim: text)
                .font(Theme.Fonts.body)
                .foregroundStyle(Theme.ink)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
                .padding(.horizontal, Theme.Space.m)
                .padding(.vertical, Theme.Space.s)
                .background(Theme.soft(Theme.jade), in: RoundedRectangle(cornerRadius: Theme.Radius.well))
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(LF("tutor.youAsked", text))
    }
}

/// One question and its reply, as two bubbles.
struct TutorExchange: View {
    let question: String
    let reply: String

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            TutorQuestionBubble(text: question)
            MarkdownView(text: reply, lazy: false)
                .fixedSize(horizontal: false, vertical: true)
                .padding(Theme.Space.m)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.canvas, in: bubble)
                .overlay { bubble.strokeBorder(Theme.hairline, lineWidth: 1) }
                .accessibilityElement(children: .contain)
                .accessibilityLabel(L("tutor.reply"))
        }
    }

    private var bubble: RoundedRectangle {
        RoundedRectangle(cornerRadius: Theme.Radius.well, style: .continuous)
    }
}

private struct TutorIntro: View {
    let configured: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            IconBadge(systemImage: "sparkles", tint: Theme.jade, size: 36)
            Text(L("tutor.empty.title"))
                .font(Theme.Fonts.title3)
                .foregroundStyle(Theme.ink)
            Text(L(configured ? "tutor.empty.message" : "tutor.noModel.message"))
                .font(Theme.Fonts.callout)
                .foregroundStyle(Theme.inkSecondary)
                .lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.top, Theme.Space.s)
    }
}

/// Ready questions in the interface language.
private struct TutorQuickRequests: View {
    let hasQuestion: Bool
    let disabled: Bool
    let send: (String) -> Void

    private var requests: [(title: String, text: String)] {
        var result: [(title: String, text: String)] = []
        if hasQuestion { result.append((L("tutor.quick.hint"), L("tutor.quick.hintAsk"))) }
        result.append((L("tutor.quick.explain"), L("tutor.quick.explainAsk")))
        result.append((L("tutor.quick.example"), L("tutor.quick.exampleAsk")))
        result.append((L("tutor.quick.quiz"), L("tutor.quick.quizAsk")))
        return result
    }

    var body: some View {
        StudyFlowLayout(spacing: Theme.Space.xs + 2) {
            ForEach(Array(requests.enumerated()), id: \.offset) { item in
                Button(item.element.title) { send(item.element.text) }
                    .buttonStyle(.boChip(selected: false))
                    .help(item.element.text)
                    .disabled(disabled)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L("tutor.quick.label"))
    }
}

private struct TutorSetup: View {
    let settings: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            Text(L("tutor.noModel.title"))
                .font(Theme.Fonts.bodyStrong)
                .foregroundStyle(Theme.ink)
            Button(action: settings) {
                Label(L("app.configureAI"), systemImage: "gearshape")
            }
            .buttonStyle(.boSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Theme.Space.l)
    }
}

/// Lays its children out in rows, wrapping to a new row when the next child does not fit.
struct StudyFlowLayout: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width: CGFloat = proposal.width ?? .infinity
        let rows: [[CGSize]] = arrange(subviews: subviews, width: width)
        var height: CGFloat = 0
        var widest: CGFloat = 0
        for (index, row) in rows.enumerated() {
            let rowHeight: CGFloat = row.map(\.height).max() ?? 0
            height += rowHeight
            if index > 0 { height += spacing }
            let rowWidth: CGFloat = row.map(\.width).reduce(0, +) + spacing * CGFloat(max(row.count - 1, 0))
            widest = max(widest, rowWidth)
        }
        return CGSize(width: proposal.width ?? widest, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x: CGFloat = bounds.minX
        var y: CGFloat = bounds.minY
        var rowHeight: CGFloat = 0
        for subview in subviews {
            let size: CGSize = subview.sizeThatFits(.unspecified)
            if x > bounds.minX && x + size.width > bounds.maxX {
                x = bounds.minX
                y += rowHeight + spacing
                rowHeight = 0
            }
            subview.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }

    private func arrange(subviews: Subviews, width: CGFloat) -> [[CGSize]] {
        var rows: [[CGSize]] = [[]]
        var x: CGFloat = 0
        for subview in subviews {
            let size: CGSize = subview.sizeThatFits(.unspecified)
            if x > 0 && x + size.width > width {
                rows.append([])
                x = 0
            }
            rows[rows.count - 1].append(size)
            x += size.width + spacing
        }
        return rows
    }
}
