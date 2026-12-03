import BoLearnCore
import SwiftUI

/// Where the new-goal sheet opens. The app always starts at an empty description; tests open later steps.
struct CreatorStart {
    var draft = CreatorDraft()
    var outline: Course?
    var previous: Course?
    var editing = false
    var request = ""
    var details: [String: String] = [:]
}

/// Creating a course: describe the goal, watch it being designed, then review, refine and start it.
struct GoalCreator: View {
    private enum Step { case describe, review }
    private enum Work { case design, refine(fixOnly: Bool) }

    @ObservedObject var store: LearningStore
    @ObservedObject var ai: AIService
    @ObservedObject var nav: Navigation
    @Environment(\.dismiss) private var dismiss
    @State private var draft: CreatorDraft
    @State private var step: Step
    @State private var outline: Course?
    @State private var previous: Course?
    @State private var editing: Bool
    @State private var request: String
    @State private var collapsed = Set<UUID>()
    /// Metadata of the request that designed the outline; saved with the course.
    @State private var designDetails: [String: String]
    /// Metadata of the latest request, whose token usage the footer shows.
    @State private var latestDetails: [String: String]
    @State private var usages: [TokenUsage?] = []
    @State private var refinements = 0
    @State private var work = Work.design
    @State private var error: String?
    @StateObject private var activity: GenerationActivity
    @FocusState private var focus: CreatorField?

    init(store: LearningStore, ai: AIService, nav: Navigation) {
        self.init(store: store, ai: ai, nav: nav, start: CreatorStart())
    }

    init(store: LearningStore, ai: AIService, nav: Navigation, start: CreatorStart, activity: GenerationActivity? = nil) {
        _store = ObservedObject(wrappedValue: store)
        _ai = ObservedObject(wrappedValue: ai)
        _nav = ObservedObject(wrappedValue: nav)
        _draft = State(initialValue: start.draft)
        _step = State(initialValue: start.outline == nil ? .describe : .review)
        _outline = State(initialValue: start.outline)
        _previous = State(initialValue: start.previous)
        _editing = State(initialValue: start.editing)
        _request = State(initialValue: start.request)
        _designDetails = State(initialValue: start.details)
        _latestDetails = State(initialValue: start.details)
        _activity = StateObject(wrappedValue: activity ?? GenerationActivity())
    }

    private var dailyMinutes: Int { store.planSettings.dailyMinutes }
    private var canDesign: Bool { ai.isConfigured && draft.hasGoal }
    private var fixAction: (() -> Void)? {
        guard ai.isConfigured else { return nil }
        return { refine(fixOnly: true) }
    }

    var body: some View {
        CreateSheetLayout {
            header
        } content: {
            content
        } footer: {
            footer
        }
        .modifier(OutlineSheetFrame())
        .interactionSurface(step == .describe ? .newGoal : .outline)
        .onAppear(perform: adoptGoalDraft)
        .onDisappear { activity.cancel() }
        .problem($error)
    }

    // MARK: Header and footer

    private var header: some View {
        HStack(spacing: Theme.Space.m) {
            CreatorSteps(current: step == .describe ? .describe : .review)
            Spacer(minLength: Theme.Space.m)
            if step == .review && outline != nil {
                modeChips
            }
            if !activity.isVisible {
                Button(L("app.cancel")) { dismiss() }
                    .buttonStyle(.boSecondary)
                    .keyboardShortcut(.cancelAction)
            }
        }
    }

    private var modeChips: some View {
        HStack(spacing: Theme.Space.xs + 2) {
            Button(L("creator.review.read")) { editing = false }
                .buttonStyle(.boChip(selected: !editing))
            Button(L("creator.review.edit")) { editing = true }
                .buttonStyle(.boChip(selected: editing))
        }
        .disabled(activity.isRunning)
    }

    @ViewBuilder private var footer: some View {
        if step == .review {
            CreatorReviewFooter(details: latestDetails, locked: activity.isRunning, back: back, start: startCourse)
        } else {
            CreatorDescribeFooter(hasOutline: outline != nil, running: activity.isVisible, canDesign: canDesign,
                                  needsModel: !ai.isConfigured, toOutline: { step = .review }, design: design)
        }
    }

    // MARK: Content

    @ViewBuilder private var content: some View {
        if step == .review, let binding = Binding($outline) {
            OutlineBoard(course: binding, editing: editing, locked: activity.isRunning, settings: store.planSettings,
                         eyebrow: L("creator.review.eyebrow"), collapsed: $collapsed, onFix: fixAction,
                         fixDisabled: activity.isVisible, toolsFirst: activity.isVisible) {
                refinePanel
            }
        } else {
            CreatorDescribeView(draft: $draft, focus: $focus, locked: activity.isRunning, dailyMinutes: dailyMinutes,
                                setup: ai.isConfigured ? nil : ai) {
                if activity.isVisible {
                    GenerationProgressPanel(activity: activity, canResume: canDesign) { resume() }
                } else {
                    CreatorNextSteps()
                }
            }
        }
    }

    @ViewBuilder private var refinePanel: some View {
        if activity.isVisible {
            GenerationProgressPanel(activity: activity, canResume: ai.isConfigured) { resume() }
        } else {
            CreatorAskCard(request: $request, focus: $focus, canRevise: ai.isConfigured, canUndo: previous != nil,
                           revise: { refine(fixOnly: false) }, undo: undo)
        }
    }

    // MARK: Actions

    private func adoptGoalDraft() {
        guard !nav.goalDraft.isEmpty else { return }
        if !draft.hasGoal { draft.goal = nav.goalDraft }
        nav.goalDraft = ""
    }

    private func design() {
        guard canDesign, !activity.isRunning else { return }
        focus = nil
        let goal: String = draft.goal.trimmedForInput
        let background: String = draft.background.trimmedForInput
        let brief: LearnerBrief = draft.brief(dailyMinutes: dailyMinutes)
        work = .design
        activity.start(.outline, ai: ai, onError: { self.error = $0.localizedDescription }) { progress in
            let result = try await ai.outline(goal: goal, background: background, brief: brief, progress: progress)
            try Task.checkCancellation()
            outline = result.value
            previous = nil
            designDetails = result.metadata
            latestDetails = result.metadata
            usages = [result.usage]
            refinements = 0
            request = ""
            editing = false
            collapsed = []
            step = .review
        }
    }

    private func refine(fixOnly: Bool) {
        guard let current = outline, ai.isConfigured else { return }
        let text: String = fixOnly ? "" : request.trimmedForInput
        let findings: [LintFinding] = current.lintFindings
        guard !text.isEmpty || !findings.isEmpty else { return }
        focus = nil
        work = .refine(fixOnly: fixOnly)
        activity.start(.revision, ai: ai, onError: { self.error = $0.localizedDescription }) { progress in
            let result = try await ai.refineOutline(draft: current, request: text, findings: findings, progress: progress)
            try Task.checkCancellation()
            previous = current
            outline = result.value
            latestDetails = result.metadata
            usages.append(result.usage)
            refinements += 1
            if !fixOnly { request = "" }
        }
    }

    /// Resuming starts a fresh request from the inputs as they are now, including edits made while paused.
    private func resume() {
        switch work {
        case .design: design()
        case .refine(let fixOnly): refine(fixOnly: fixOnly)
        }
    }

    private func undo() {
        guard let previous else { return }
        outline = previous
        self.previous = nil
    }

    private func back() {
        if activity.isPaused { activity.cancel() }
        editing = false
        step = .describe
    }

    private func startCourse() {
        guard let draftOutline = outline, !activity.isRunning else { return }
        activity.cancel()
        let course: Course = outlineForSaving(draftOutline)
        do {
            try validateEditableOutline(course)
            try store.save(course)
            try store.record("generatedOutline", course: course.id, lesson: nil, details: savedDetails())
            nav.open(course)
            dismiss()
        } catch { self.error = error.localizedDescription }
    }

    /// The design request's metadata, with token counts covering every request that shaped the outline.
    private func savedDetails() -> [String: String] {
        var details: [String: String] = designDetails
        details.removeValue(forKey: "inputTokens")
        details.removeValue(forKey: "outputTokens")
        if let total = RepairPolicy.total(usages) {
            details["inputTokens"] = String(total.input)
            details["outputTokens"] = String(total.output)
        }
        if refinements > 0 { details["outlineRefinements"] = String(refinements) }
        return details
    }
}
