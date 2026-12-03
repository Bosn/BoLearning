import SwiftUI

struct StudyFeedbackTarget: Identifiable {
    let id = UUID()
    let lesson: Lesson?
    let question: PracticeQuestion?
}

extension CourseProgress {
    func completionLabelKey(_ lesson: Lesson, pointID: UUID? = nil) -> String {
        let questions = store.questions(course: course.id, lesson: lesson).filter { pointID == nil || $0.pointID == pointID }
        let passed = passedQuestions(lesson)
        let passedCount = questions.filter { passed.contains($0.id.uuidString) }.count
        if passedCount == 0 { return "feedback.known" }
        return passedCount == questions.count ? "feedback.passed" : "feedback.completedWithKnown"
    }
}

private extension FeedbackDifficulty {
    var label: String { L("feedback.difficulty." + rawValue) }

    var symbol: String {
        switch self {
        case .easy: return "tortoise"
        case .appropriate: return "checkmark"
        case .hard: return "flame"
        }
    }
}

private extension FeedbackArrangement {
    var label: String { L("feedback.arrangement." + rawValue) }
}

private func adaptationScope(_ branches: Set<UUID>, in course: Course) -> String {
    if branches.isEmpty { return course.title }
    return course.branches.filter { branches.contains($0.id) }.map(\.title).joined(separator: " · ")
}

private func feedbackReceipt(_ difficulty: FeedbackDifficulty, _ arrangement: FeedbackArrangement?) -> String {
    LF("feedback.receipt", [difficulty.label, arrangement?.label].compactMap { $0 }.joined(separator: " · "))
}

/// The header of a feedback sheet: what the sheet is, and Close.
private struct FeedbackSheetHeader: View {
    let title: String
    let close: () -> Void

    var body: some View {
        HStack(alignment: .center, spacing: Theme.Space.m) {
            IconBadge(systemImage: "bubble.left.and.text.bubble.right", tint: Theme.jade, size: 32)
            Text(title)
                .font(Theme.display(22, weight: .semibold))
                .foregroundStyle(Theme.ink)
                .accessibilityAddTraits(.isHeader)
            Spacer()
            Button(L("app.close"), action: close)
                .buttonStyle(.boSecondary)
                .keyboardShortcut(.cancelAction)
        }
    }
}

struct StudyFeedbackButton: View {
    @ObservedObject var store: LearningStore
    let course: Course
    let lesson: Lesson?
    let question: PracticeQuestion?
    @Binding var target: StudyFeedbackTarget?

    var body: some View {
        let feedback = CourseProgress(course: course, store: store).adaptation.feedback(lesson: lesson, question: question)
        HStack(spacing: Theme.Space.s) {
            Button {
                target = StudyFeedbackTarget(lesson: lesson, question: question)
            } label: {
                Label(L(question == nil ? "feedback.rateLesson" : "feedback.rateQuestion"),
                      systemImage: "bubble.left.and.text.bubble.right")
            }
            .buttonStyle(.boGhost)
            if let feedback {
                Text(verbatim: feedbackReceipt(feedback.difficulty, feedback.arrangement))
                    .font(Theme.Fonts.caption)
                    .foregroundStyle(Theme.inkSecondary)
            }
        }
    }
}

struct StudyFeedbackSheet: View {
    @ObservedObject var store: LearningStore
    let course: Course
    let target: StudyFeedbackTarget
    var onAdjustmentChanged: () -> Void = {}
    @Environment(\.dismiss) private var dismiss
    @Environment(\.outlineWindowSize) private var windowSize
    @State private var rateWholeLesson = false
    @State private var difficulty: FeedbackDifficulty?
    @State private var arrangement: FeedbackArrangement?
    @State private var receipt: String?
    @State private var error: String?

    private var question: PracticeQuestion? { rateWholeLesson ? nil : target.question }
    private var subject: String { question?.prompt ?? target.lesson?.title ?? course.title }

    var body: some View {
        let proposal: AdaptationProposal? = CourseProgress(course: course, store: store).adaptation.pendingProposal
        VStack(alignment: .leading, spacing: Theme.Space.l) {
            FeedbackSheetHeader(title: L("feedback.title")) { dismiss() }
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Space.xl) {
                    rating(hasProposal: proposal != nil)
                    if let proposal {
                        AdaptationProposalView(store: store, course: course, proposal: proposal) { approved in
                            receipt = L(approved ? "feedback.applied" : "feedback.declined")
                            if approved { onAdjustmentChanged() }
                        }
                        .id(proposal.id)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(Theme.Space.xl)
        .frame(width: min(660, max(1, windowSize.width - 32)), height: min(620, max(1, windowSize.height - 44)))
        .background(Theme.canvas)
        .onAppear(perform: load)
        .onChange(of: rateWholeLesson) { _, _ in load() }
        .problem($error)
        .interactionSurface(.feedback)
    }

    private func rating(hasProposal: Bool) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.l) {
            if target.lesson != nil && target.question != nil {
                Picker(L("feedback.target"), selection: $rateWholeLesson) {
                    Text(L("feedback.thisQuestion")).tag(false)
                    Text(L("feedback.thisLesson")).tag(true)
                }
                .pickerStyle(.segmented)
                .fixedSize()
            }
            Text(verbatim: subject)
                .font(Theme.Fonts.bodyStrong)
                .foregroundStyle(Theme.ink)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
                .padding(Theme.Space.m)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.sunken, in: RoundedRectangle(cornerRadius: Theme.Radius.well, style: .continuous))
            difficultyChoice
            arrangementChoice
            saveRow(hasProposal: hasProposal)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(padding: Theme.Space.xl)
    }

    private var difficultyChoice: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            Text(L("feedback.difficulty")).font(Theme.Fonts.bodyStrong).foregroundStyle(Theme.ink)
            HStack(spacing: Theme.Space.s) {
                ForEach(FeedbackDifficulty.allCases, id: \.self) { choice in
                    Button {
                        difficulty = choice
                    } label: {
                        Label(choice.label, systemImage: choice.symbol)
                    }
                    .buttonStyle(.boChip(selected: difficulty == choice))
                    .accessibilityAddTraits(difficulty == choice ? .isSelected : [])
                }
            }
        }
    }

    /// The order question is optional and secondary to difficulty.
    private var arrangementChoice: some View {
        HStack(spacing: Theme.Space.s) {
            Text(L("feedback.arrangement")).font(Theme.Fonts.callout).foregroundStyle(Theme.inkSecondary)
            Picker(L("feedback.arrangement"), selection: $arrangement) {
                Text(L("feedback.noArrangement")).tag(nil as FeedbackArrangement?)
                ForEach(FeedbackArrangement.allCases, id: \.self) { value in
                    Text(verbatim: value.label).tag(value as FeedbackArrangement?)
                }
            }
            .labelsHidden()
            .fixedSize()
        }
    }

    @ViewBuilder
    private func saveRow(hasProposal: Bool) -> some View {
        HStack(spacing: Theme.Space.m) {
            if hasProposal {
                Button(L("feedback.save"), action: save).buttonStyle(.boSecondary).disabled(difficulty == nil)
            } else {
                Button(L("feedback.save"), action: save).buttonStyle(.boPrimary).disabled(difficulty == nil)
            }
            if let receipt {
                Label(receipt, systemImage: "checkmark.circle")
                    .font(Theme.Fonts.callout)
                    .foregroundStyle(Theme.success)
            }
        }
    }

    private func load() {
        let saved = CourseProgress(course: course, store: store).adaptation.feedback(lesson: target.lesson, question: question)
        difficulty = saved?.difficulty
        arrangement = saved?.arrangement
        receipt = saved.map { feedbackReceipt($0.difficulty, $0.arrangement) }
    }

    private func save() {
        guard let difficulty else { return }
        do {
            try store.recordFeedback(course: course, lesson: target.lesson, question: question,
                                     difficulty: difficulty, arrangement: arrangement)
            receipt = feedbackReceipt(difficulty, arrangement)
        } catch { self.error = error.localizedDescription }
    }
}

private struct AdaptationCandidateLabel: View {
    let store: LearningStore
    let candidate: AdaptationCandidate
    let course: Course

    var body: some View {
        let lesson = course.lessons.first { $0.id == candidate.lessonID && $0.revision == candidate.revision }
        let prompt: String? = candidate.kind == .question ? lesson.flatMap {
            store.allPracticeQuestions(course: course.id, lesson: $0).first { $0.id == candidate.id }?.prompt
        } : nil
        let category: String = L(candidate.kind == .lesson ? "feedback.lessonAndExercises"
                                 : candidate.cardID != nil ? "feedback.vocabularyCard" : "feedback.thisQuestion")
        let parts: [String] = [category, candidate.kind == .question ? lesson?.title : nil].compactMap { $0 }
        VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: prompt ?? candidate.title)
                .font(Theme.Fonts.body)
                .foregroundStyle(Theme.ink)
                .fixedSize(horizontal: false, vertical: true)
            Text(verbatim: parts.joined(separator: " · "))
                .font(Theme.Fonts.caption)
                .foregroundStyle(Theme.inkTertiary)
        }
    }
}

/// A suggestion presented as a proposal: the difficulty change and each item are approved one by one.
private struct AdaptationProposalView: View {
    @ObservedObject var store: LearningStore
    let course: Course
    let proposal: AdaptationProposal
    var reconsidering = false
    let onDecision: (Bool) -> Void
    @State private var selected = Set<UUID>()
    @State private var adjustDifficulty = true
    @State private var error: String?

    private var easier: Bool { proposal.difficulty == .hard }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.l) {
            HStack(alignment: .top, spacing: Theme.Space.m) {
                IconBadge(systemImage: "slider.horizontal.3", tint: Theme.caution, size: 32)
                VStack(alignment: .leading, spacing: 2) {
                    Text(L("feedback.suggestion")).font(Theme.Fonts.title3).foregroundStyle(Theme.ink)
                    Text(verbatim: LF("feedback.scope", adaptationScope(proposal.branchIDs, in: course)))
                        .font(Theme.Fonts.callout)
                        .foregroundStyle(Theme.inkSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            difficultyOption
            if !proposal.candidates.isEmpty { candidates }
            basis
            actions
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(padding: Theme.Space.xl, tint: Theme.caution)
        .onChange(of: proposal.candidates.map(\.id)) { _, available in selected.formIntersection(available) }
        .problem($error)
    }

    @ViewBuilder
    private var difficultyOption: some View {
        if proposal.canAdjustDifficulty {
            ProposalRow(isOn: $adjustDifficulty) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(L(easier ? "feedback.suggestLower" : "feedback.suggestRaise"))
                        .font(Theme.Fonts.bodyStrong)
                        .foregroundStyle(Theme.ink)
                    Text(L(easier ? "feedback.lowerEffect" : "feedback.raiseEffect"))
                        .font(Theme.Fonts.callout)
                        .foregroundStyle(Theme.inkSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        } else {
            Text(L("feedback.atLimit"))
                .font(Theme.Fonts.callout)
                .foregroundStyle(Theme.inkSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var candidates: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            Text(L(easier ? "feedback.selectDeferred" : "feedback.selectKnown"))
                .font(Theme.Fonts.bodyStrong)
                .foregroundStyle(Theme.ink)
                .fixedSize(horizontal: false, vertical: true)
            ForEach(proposal.candidates, id: \.id) { candidate in
                ProposalRow(isOn: Binding(get: { selected.contains(candidate.id) }, set: { checked in
                    if checked { selected.insert(candidate.id) } else { selected.remove(candidate.id) }
                })) {
                    AdaptationCandidateLabel(store: store, candidate: candidate, course: course)
                }
            }
        }
    }

    private var basis: some View {
        let feedbacks = CourseProgress(course: course, store: store).adaptation.feedbacks
            .filter { proposal.evidenceIDs.contains($0.id) }
        return DisclosureGroup(L("feedback.basis")) {
            VStack(alignment: .leading, spacing: Theme.Space.xs) {
                ForEach(feedbacks) { feedback in
                    Text(verbatim: feedback.difficulty.label + " · " + feedback.subject.title)
                        .font(Theme.Fonts.callout)
                        .foregroundStyle(Theme.inkSecondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(.top, Theme.Space.xs)
        }
        .font(Theme.Fonts.callout)
    }

    private var actions: some View {
        HStack(spacing: Theme.Space.s) {
            Button(L("feedback.apply")) { decide(true) }
                .buttonStyle(.boPrimary)
                .disabled(!(proposal.canAdjustDifficulty && adjustDifficulty) && selected.isEmpty)
            if !reconsidering {
                Button(L("feedback.decline")) { decide(false) }
                    .buttonStyle(.boSecondary)
            }
        }
    }

    private func decide(_ approve: Bool) {
        do {
            try store.decide(proposal, course: course, approve: approve, candidateIDs: approve ? selected : [],
                             adjustDifficulty: approve && proposal.canAdjustDifficulty && adjustDifficulty)
            onDecision(approve)
        } catch { self.error = error.localizedDescription }
    }
}

/// One approvable part of a proposal: a checkbox and what it changes, on a surface row.
private struct ProposalRow<Content: View>: View {
    @Binding var isOn: Bool
    @ViewBuilder let content: () -> Content

    var body: some View {
        Toggle(isOn: $isOn) { content() }
            .toggleStyle(.checkbox)
            .padding(Theme.Space.m)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: Theme.Radius.well, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: Theme.Radius.well, style: .continuous)
                    .strokeBorder(isOn ? Theme.jade.opacity(0.5) : Theme.hairline)
            }
    }
}

struct StudyFeedbackEventDetail: View {
    let event: StudyEvent
    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.xs) {
            if let title = event.details["subjectTitle"] {
                Text(verbatim: title).font(Theme.Fonts.bodyStrong).foregroundStyle(Theme.ink)
            }
            if let difficulty = event.details["difficulty"].flatMap(FeedbackDifficulty.init(rawValue:)) {
                Text(verbatim: difficulty.label).font(Theme.Fonts.callout).foregroundStyle(Theme.inkSecondary)
            }
            if let sequence = event.details["arrangement"].flatMap(FeedbackArrangement.init(rawValue:)) {
                Text(verbatim: L("feedback.arrangement") + " · " + sequence.label)
                    .font(Theme.Fonts.callout)
                    .foregroundStyle(Theme.inkSecondary)
            }
        }.textSelection(.enabled)
    }
}

struct FeedbackManagementSheet: View {
    @ObservedObject var store: LearningStore
    @State var selectedCourseID: UUID?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.outlineWindowSize) private var windowSize
    @State private var revisiting: UUID?
    @State private var receipt: String?
    @State private var error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.l) {
            FeedbackSheetHeader(title: L("feedback.manage")) { dismiss() }
            Picker(L("app.courses"), selection: $selectedCourseID) {
                ForEach(store.courses) { course in Text(verbatim: course.title).tag(course.id as UUID?) }
            }
            .frame(maxWidth: 420)
            if let course = store.courses.first(where: { $0.id == selectedCourseID }) {
                ScrollView { content(course).frame(maxWidth: .infinity, alignment: .leading) }
            }
        }
        .padding(Theme.Space.xl)
        .frame(width: min(720, max(1, windowSize.width - 32)), height: min(640, max(1, windowSize.height - 44)))
        .background(Theme.canvas)
        .onAppear { if selectedCourseID == nil { selectedCourseID = store.courses.first?.id } }
        .onChange(of: selectedCourseID) { _, _ in revisiting = nil; receipt = nil }
        .problem($error)
        .interactionSurface(.feedback)
    }

    private func content(_ course: Course) -> some View {
        let adaptation = CourseProgress(course: course, store: store).adaptation
        let decisions = Array(adaptation.decisions.reversed())
        return VStack(alignment: .leading, spacing: Theme.Space.l) {
            if let receipt {
                Label(receipt, systemImage: "checkmark.circle").font(Theme.Fonts.callout).foregroundStyle(Theme.success)
            }
            if let proposal = adaptation.pendingProposal {
                AdaptationProposalView(store: store, course: course, proposal: proposal) { approved in
                    receipt = L(approved ? "feedback.applied" : "feedback.declined")
                }
                .id(proposal.id)
            }
            if adaptation.pendingProposal == nil && adaptation.decisions.isEmpty {
                EmptyState(systemImage: "slider.horizontal.3", title: L("feedback.noSuggestions"), message: L("insights.feedback.emptyMessage"))
            }
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(decisions.enumerated()), id: \.element.id) { entry in
                    DecisionTimelineRow(store: store, course: course, decision: entry.element, adaptation: adaptation,
                                        isLast: entry.offset == decisions.count - 1, revisiting: $revisiting,
                                        receipt: $receipt, error: $error)
                }
            }
            savedFeedback(course)
        }
    }

    @ViewBuilder
    private func savedFeedback(_ course: Course) -> some View {
        let feedbacks = store.events.filter { $0.courseID == course.id && $0.kind == "learningFeedback" }
        if !feedbacks.isEmpty {
            DisclosureGroup(L("feedback.savedFeedback")) {
                VStack(alignment: .leading, spacing: Theme.Space.s) {
                    ForEach(Array(feedbacks.reversed())) { event in
                        VStack(alignment: .leading, spacing: Theme.Space.xs) {
                            StudyFeedbackEventDetail(event: event)
                            Text(Presentation.date(event.date, time: true))
                                .font(Theme.Fonts.caption)
                                .foregroundStyle(Theme.inkTertiary)
                        }
                        .padding(Theme.Space.m)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Theme.surface, in: RoundedRectangle(cornerRadius: Theme.Radius.well, style: .continuous))
                    }
                }
                .padding(.top, Theme.Space.s)
            }
            .font(Theme.Fonts.bodyStrong)
        }
    }
}

/// One decision on the timeline: its status and date, what it changed, and Undo or Reconsider.
private struct DecisionTimelineRow: View {
    @ObservedObject var store: LearningStore
    let course: Course
    let decision: AdaptationDecision
    let adaptation: CourseAdaptation
    let isLast: Bool
    @Binding var revisiting: UUID?
    @Binding var receipt: String?
    @Binding var error: String?

    private var active: Bool { adaptation.activeDecisions.contains { $0.id == decision.id } }

    private var status: (text: String, symbol: String, tint: Color) {
        if !decision.approved { return (L("feedback.declined"), "xmark.circle.fill", Theme.inkTertiary) }
        if active { return (L("feedback.applied"), "checkmark.circle.fill", Theme.success) }
        return (L("feedback.undone"), "arrow.uturn.backward.circle.fill", Theme.caution)
    }

    var body: some View {
        let mark = status
        HStack(alignment: .top, spacing: Theme.Space.m) {
            VStack(spacing: 0) {
                Image(systemName: mark.symbol).font(Theme.Fonts.title3).foregroundStyle(mark.tint)
                if !isLast { Rectangle().fill(Theme.hairline).frame(width: 2).frame(maxHeight: .infinity) }
            }
            .frame(width: 22)
            VStack(alignment: .leading, spacing: Theme.Space.s) {
                HStack(spacing: Theme.Space.s) {
                    Text(mark.text).font(Theme.Fonts.bodyStrong).foregroundStyle(Theme.ink)
                    Text(Presentation.date(decision.date, time: true)).font(Theme.Fonts.caption).foregroundStyle(Theme.inkTertiary)
                }
                details
                actions
            }
            .padding(.bottom, Theme.Space.xl)
        }
    }

    @ViewBuilder
    private var details: some View {
        if decision.adjustDifficulty {
            Text(L(decision.difficulty == .hard ? "feedback.suggestLower" : "feedback.suggestRaise"))
                .font(Theme.Fonts.callout).foregroundStyle(Theme.ink)
        }
        Text(verbatim: LF("feedback.scope", adaptationScope(decision.branchIDs, in: course)))
            .font(Theme.Fonts.caption).foregroundStyle(Theme.inkSecondary)
        if !decision.approved {
            DisclosureGroup(L("feedback.originalSuggestion")) {
                VStack(alignment: .leading, spacing: Theme.Space.s) {
                    if decision.proposal.canAdjustDifficulty {
                        Text(L(decision.difficulty == .hard ? "feedback.suggestLower" : "feedback.suggestRaise"))
                            .font(Theme.Fonts.callout)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    ForEach(decision.proposal.candidates, id: \.id) {
                        AdaptationCandidateLabel(store: store, candidate: $0, course: course)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
            .font(Theme.Fonts.callout)
        }
        if !decision.candidates.isEmpty {
            Text(L(decision.difficulty == .hard ? "feedback.deferred" : "feedback.known"))
                .font(Theme.Fonts.caption.weight(.semibold)).foregroundStyle(Theme.inkSecondary)
            ForEach(decision.candidates, id: \.id) {
                AdaptationCandidateLabel(store: store, candidate: $0, course: course)
            }
        }
    }

    @ViewBuilder
    private var actions: some View {
        if active {
            Button(L("feedback.undo")) {
                do {
                    try store.undoAdaptation(decision.id, course: course)
                    receipt = L("feedback.undone")
                } catch { self.error = error.localizedDescription }
            }
            .buttonStyle(.boSecondary)
        } else if let proposal = adaptation.proposalToReconsider(decision.id) {
            if revisiting == decision.id {
                AdaptationProposalView(store: store, course: course, proposal: proposal, reconsidering: true) { _ in
                    revisiting = nil
                    receipt = L("feedback.applied")
                }
                .id(proposal.id)
                Button(L("app.cancel")) { revisiting = nil }.buttonStyle(.boGhost)
            } else {
                Button(L("feedback.revisit")) { revisiting = decision.id }.buttonStyle(.boSecondary)
            }
        }
    }
}
