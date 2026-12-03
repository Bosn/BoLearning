import SwiftUI

enum AIGenerationStage: Equatable, Sendable {
    case preparing, contacting, generating, planning, receiving, validating, checkingCode
    /// A rejected reply is being sent back once with the reason.
    case repairing
    case approach(String)
    /// The provider's cumulative reported count for a material invocation, including a repair.
    case usage(TokenUsage)

    // Each phase owns a bounded part of an estimate. Elapsed time alone never advances the phase.
    var estimate: ClosedRange<Double> {
        switch self {
        case .preparing: return 0.02...0.08
        case .contacting: return 0.10...0.24
        case .generating: return 0.26...0.44
        case .planning: return 0.46...0.68
        case .receiving: return 0.70...0.89
        case .validating: return 0.90...0.94
        case .checkingCode: return 0.95...0.99
        case .repairing: return 0.92...0.97
        case .approach, .usage: return 0...0
        }
    }

    var label: String {
        switch self {
        case .preparing: return L("progress.stage.preparing")
        case .contacting: return L("progress.stage.contacting")
        case .generating: return L("progress.stage.generating")
        case .planning: return L("progress.stage.planning")
        case .receiving: return L("progress.stage.receiving")
        case .validating: return L("progress.stage.validating")
        case .checkingCode: return L("progress.stage.checkingCode")
        case .repairing: return L("progress.stage.repairing")
        case .approach(let summary): return summary
        case .usage: return ""
        }
    }
}

enum GenerationOperation {
    case outline, lecture, exercises, tutor, revision, challenge, connectionTest

    var title: String { L(titleKey) }
    var titleKey: String {
        switch self {
        case .outline: return "app.generateOutline"
        case .lecture: return "app.generateLecture"
        case .exercises: return "app.generateExercises"
        case .tutor: return "app.assistant"
        case .revision: return "progress.revision"
        case .challenge: return "app.startChallenge"
        case .connectionTest: return "ai.test"
        }
    }

    var focus: String {
        switch self {
        case .outline: return L("progress.focus.outline")
        case .lecture: return L("progress.focus.lecture")
        case .exercises: return L("progress.focus.exercises")
        case .tutor: return L("progress.focus.tutor")
        case .revision: return L("progress.focus.revision")
        case .challenge: return L("progress.focus.challenge")
        case .connectionTest: return L("progress.focus.connectionTest")
        }
    }
}

@MainActor
final class GenerationActivity: ObservableObject {
    private enum Status { case idle, running, paused, finished }
    @Published private var status = Status.idle
    @Published private(set) var operation = GenerationOperation.outline
    @Published private(set) var stage = AIGenerationStage.preparing
    @Published private(set) var history: [AIGenerationStage] = []
    @Published private(set) var approach: String?
    @Published private(set) var providerModel = ""
    @Published private(set) var itemTitle = ""
    @Published private(set) var completed = 0
    @Published private(set) var total = 1
    private var started = Date()
    private var stageStarted = Date()
    private var pausedAt: Date?
    private var runID: UUID?
    private var task: Task<Void, Never>?

    var isRunning: Bool { status == .running }
    var isPaused: Bool { status == .paused }
    var isVisible: Bool { isRunning || isPaused }

    func start(_ operation: GenerationOperation, ai: AIService, onError: @escaping (Error) -> Void,
               onSettled: @escaping (Result<Void, Error>) -> Void = { _ in },
               work: @escaping @MainActor (@escaping AIGenerationProgress) async throws -> Void) {
        guard runID == nil else { return }
        let id = UUID()
        runID = id
        let provider = ai.selection.map { $0 == .codex ? L("ai.codex") : L("ai.deepseek") } ?? ""
        let model = ai.modelID
        task = Task { @MainActor [self] in
            var result: Result<Void, Error> = .failure(CancellationError())
            // A cancelled provider may still be unwinding. Release its queue slot only here.
            defer {
                if runID == id {
                    runID = nil
                    task = nil
                }
                onSettled(result)
            }
            do {
                try Task.checkCancellation()
                // Finish the control's current activation before replacing it or locking its form.
                guard runID == id else { return }
                status = .running
                started = .now
                pausedAt = nil
                providerModel = [provider, model].filter { !$0.isEmpty }.joined(separator: " · ")
                beginItem(operation: operation, title: "", completed: 0, total: 1)
                try await work { [weak self] update in
                    guard let self, self.runID == id else { return }
                    self.receive(update)
                }
                try Task.checkCancellation()
                guard runID == id else { return }
                status = .finished
                result = .success(())
            } catch {
                result = .failure(error)
                guard runID == id else { return }
                status = .idle
                if !Task.isCancelled && !(error is CancellationError) { onError(error) }
            }
        }
    }

    func beginItem(operation: GenerationOperation, title: String, completed: Int, total: Int) {
        guard isRunning else { return }
        self.operation = operation
        itemTitle = title
        self.total = max(1, total)
        self.completed = min(max(0, completed), self.total - 1)
        stageStarted = .now
        stage = .preparing
        history = [.preparing]
        approach = nil
    }

    private func receive(_ update: AIGenerationStage) {
        if case .usage = update { return }
        if case .approach(let text) = update {
            let brief = text.trimmingCharacters(in: .whitespacesAndNewlines)
            if approach == nil && !brief.isEmpty { approach = String(brief.prefix(240)) }
        } else if update.estimate.lowerBound > stage.estimate.lowerBound {
            stage = update
            stageStarted = .now
            history.append(update)
        }
    }

    func pause() {
        guard runID != nil else { return }
        stop()
        pausedAt = .now
        status = .paused
    }

    func cancel() {
        stop()
        status = .idle
    }

    private func stop() {
        runID = nil
        task?.cancel()
        task = nil
    }

    func fraction(at date: Date) -> Double {
        if status == .finished { return 1 }
        let seconds = max(0, (pausedAt ?? date).timeIntervalSince(stageStarted))
        let range = stage.estimate
        let withinStage = range.lowerBound + (range.upperBound - range.lowerBound) * seconds / (seconds + 25)
        return min(0.99, (Double(completed) + withinStage) / Double(total))
    }

    func elapsed(at date: Date) -> String {
        let seconds = max(0, Int((pausedAt ?? date).timeIntervalSince(started)))
        return Duration.seconds(seconds).formatted(.time(pattern: .minuteSecond))
    }
}

/// What a running request is doing, told honestly: the observed stages, a labelled estimate, the model's approach
/// when it sends one, and Pause, Resume and Cancel.
struct GenerationProgressPanel: View {
    @ObservedObject var activity: GenerationActivity
    var canResume = true
    var onPause: (() -> Void)? = nil
    var onCancel: (() -> Void)? = nil
    let onResume: () -> Void
    @Environment(\.interactionLog) private var interactions

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            ProgressPanelHeader(activity: activity)
            if !activity.itemTitle.isEmpty {
                Text(verbatim: LF("progress.item", activity.completed + 1, activity.total, activity.itemTitle))
                    .font(Theme.Fonts.callout)
                    .foregroundStyle(Theme.ink)
                    .lineLimit(2)
            }
            TimelineView(.periodic(from: .now, by: 1)) { timeline in
                ProgressPanelMeter(activity: activity, date: timeline.date)
            }
            ProgressPanelNote(activity: activity)
            ProgressPanelStages(activity: activity)
            controls
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(padding: Theme.Space.l + 2)
        .onAppear { interactions?.use(activity.operation.titleKey) }
    }

    private var controls: some View {
        HStack(spacing: Theme.Space.s) {
            if activity.isPaused {
                Button {
                    interactions?.use("progress.resume")
                    onResume()
                } label: {
                    Label(L("progress.resume"), systemImage: "play.fill")
                }
                .buttonStyle(.boPrimary)
                .disabled(!canResume)
                .accessibilityIdentifier("progress.resume")
            } else {
                Button {
                    interactions?.use("progress.pause")
                    if let onPause { onPause() } else { activity.pause() }
                } label: {
                    Label(L("progress.pause"), systemImage: "pause.fill")
                }
                .buttonStyle(.boSecondary)
                .accessibilityIdentifier("progress.pause")
            }
            let cancelKey = onCancel == nil ? "progress.cancel" : "tasks.cancel"
            Button(L(cancelKey)) {
                interactions?.use(cancelKey)
                if let onCancel { onCancel() } else { activity.cancel() }
            }
            .buttonStyle(GhostButtonStyle(tint: Theme.danger))
            .accessibilityIdentifier(cancelKey)
            Spacer(minLength: 0)
        }
    }
}

/// What is being made, by which model, and whether it is running or paused.
private struct ProgressPanelHeader: View {
    @ObservedObject var activity: GenerationActivity

    var body: some View {
        HStack(alignment: .top, spacing: Theme.Space.m) {
            IconBadge(systemImage: symbol, tint: activity.isPaused ? Theme.caution : Theme.jade, size: 32)
            VStack(alignment: .leading, spacing: 2) {
                Text(ProgressPanelText.title(activity.operation))
                    .font(Theme.Fonts.title3)
                    .foregroundStyle(Theme.ink)
                    .fixedSize(horizontal: false, vertical: true)
                if !activity.providerModel.isEmpty {
                    Text(verbatim: activity.providerModel)
                        .font(Theme.Fonts.caption.monospaced())
                        .foregroundStyle(Theme.inkSecondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }
            Spacer(minLength: Theme.Space.s)
            if activity.isPaused {
                Pill(L("progress.paused"), systemImage: "pause.fill", tint: Theme.caution)
            } else {
                ProgressView()
                    .controlSize(.small)
                    .accessibilityHidden(true)
            }
        }
    }

    private var symbol: String {
        switch activity.operation {
        case .outline, .revision: return "point.topleft.down.to.point.bottomright.curvepath"
        case .lecture: return "book"
        case .exercises, .challenge: return "checklist"
        case .tutor: return "text.bubble"
        case .connectionTest: return "bolt.horizontal"
        }
    }
}

/// The labelled estimate and the elapsed time. The estimate moves only within the stage observed so far.
private struct ProgressPanelMeter: View {
    @ObservedObject var activity: GenerationActivity
    let date: Date
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let fraction: Double = activity.fraction(at: date)
        let percent: String = fraction.formatted(.percent.precision(.fractionLength(0)).locale(Presentation.locale))
        VStack(alignment: .leading, spacing: Theme.Space.xs + 2) {
            ProgressView(value: fraction)
                .progressViewStyle(.linear)
                .tint(activity.isPaused ? Theme.caution : Theme.jade)
                .accessibilityLabel(L("progress.bar"))
                .accessibilityValue(Text(verbatim: percent))
                .animation(Theme.progress(reduceMotion), value: fraction)
            HStack {
                Text(verbatim: LF("progress.estimated", percent))
                Spacer(minLength: Theme.Space.xs)
                Text(verbatim: LF("progress.elapsed", activity.elapsed(at: date)))
            }
            .font(Theme.Fonts.caption.monospacedDigit())
            .foregroundStyle(Theme.inkSecondary)
        }
    }
}

/// The model's one-sentence approach as a quotation once it arrives; until then, what the request is for.
private struct ProgressPanelNote: View {
    @ObservedObject var activity: GenerationActivity

    var body: some View {
        if activity.isPaused {
            note(L("progress.restartHint"))
        } else if let approach = activity.approach {
            quotation(approach)
        } else {
            note(activity.operation.focus)
        }
    }

    private func note(_ value: String) -> some View {
        Text(verbatim: value)
            .font(Theme.Fonts.callout)
            .foregroundStyle(Theme.inkSecondary)
            .lineSpacing(2)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func quotation(_ approach: String) -> some View {
        HStack(alignment: .top, spacing: Theme.Space.m) {
            RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                .fill(Theme.jade)
                .frame(width: 3)
            VStack(alignment: .leading, spacing: Theme.Space.xs) {
                Eyebrow(L("creator.progress.approach"), tint: Theme.jade)
                Text(verbatim: LF("creator.progress.quote", approach))
                    .font(Theme.display(16, weight: .regular, for: approach))
                    .foregroundStyle(Theme.ink)
                    .lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
    }
}

/// The stages observed so far, oldest first, as a quiet timeline. The last one is the current stage.
private struct ProgressPanelStages: View {
    @ObservedObject var activity: GenerationActivity

    var body: some View {
        let stages: [AIGenerationStage] = activity.history
        VStack(alignment: .leading, spacing: Theme.Space.xs + 2) {
            ForEach(Array(stages.enumerated()), id: \.offset) { item in
                row(item.element, current: item.offset == stages.count - 1)
            }
        }
        .padding(Theme.Space.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: Theme.Radius.well, style: .continuous).fill(Theme.sunken))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L("progress.stages"))
        .accessibilityIdentifier("progress.stages")
    }

    private func row(_ stage: AIGenerationStage, current: Bool) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s) {
            Image(systemName: symbol(stage, current: current))
                .font(Theme.Fonts.caption.weight(.semibold))
                .foregroundStyle(tint(stage, current: current))
                .frame(width: 14)
                .accessibilityHidden(true)
            Text(verbatim: stage.label)
                .font(current ? Theme.Fonts.caption.weight(.semibold) : Theme.Fonts.caption)
                .foregroundStyle(current ? Theme.ink : Theme.inkSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func symbol(_ stage: AIGenerationStage, current: Bool) -> String {
        if !current { return "checkmark.circle.fill" }
        if activity.isPaused { return "pause.circle.fill" }
        return stage == .repairing ? "arrow.triangle.2.circlepath.circle.fill" : "circle.inset.filled"
    }

    private func tint(_ stage: AIGenerationStage, current: Bool) -> Color {
        if !current { return Theme.inkTertiary }
        if activity.isPaused || stage == .repairing { return Theme.caution }
        return Theme.jade
    }
}

/// The panel's words for each operation, in the learner's terms.
enum ProgressPanelText {
    static func title(_ operation: GenerationOperation) -> String {
        switch operation {
        case .outline: return L("creator.progress.outline")
        case .lecture: return L("creator.progress.lecture")
        case .exercises: return L("creator.progress.exercises")
        case .tutor: return L("creator.progress.tutor")
        case .revision: return L("creator.progress.revision")
        case .challenge: return L("creator.progress.challenge")
        case .connectionTest: return L("creator.progress.connectionTest")
        }
    }
}
