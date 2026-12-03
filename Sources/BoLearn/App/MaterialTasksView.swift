import SwiftUI

/// All material batches in this workspace session. Detail navigation stays in the same sheet.
struct MaterialTasksView: View {
    @ObservedObject var store: LearningStore
    @ObservedObject private var queue: MaterialQueue
    @Environment(\.dismiss) private var dismiss
    @State private var selection: UUID?

    init(store: LearningStore, ai _: AIService, queue: MaterialQueue? = nil) {
        self.store = store
        self.queue = queue ?? store.materialQueue
    }

    var body: some View {
        if let job = queue.jobs.first(where: { $0.id == selection }) {
            MaterialJobDetail(store: store, queue: queue, job: job, back: { selection = nil })
                .interactionSurface(.batch)
        } else {
            CreateSheetLayout {
                HStack(spacing: Theme.Space.m) {
                    IconBadge(systemImage: "tray.full", tint: Theme.jade, size: Theme.Space.xxxl)
                    VStack(alignment: .leading, spacing: Theme.Space.xs) {
                        Text(L("tasks.title")).font(Theme.Fonts.title3).foregroundStyle(Theme.ink)
                        Text(L("tasks.concurrency")).font(Theme.Fonts.callout).foregroundStyle(Theme.inkSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            } content: {
                ScrollView {
                    VStack(alignment: .leading, spacing: Theme.Space.l) {
                        if queue.jobs.isEmpty {
                            EmptyState(systemImage: "tray", title: L("tasks.empty"), message: L("tasks.emptyNote"))
                        } else {
                            totals
                            VStack(spacing: 0) {
                                let displayed = queue.jobs.filter(\.isActive) + queue.jobs.filter { !$0.isActive }.reversed()
                                ForEach(Array(displayed.enumerated()), id: \.element.id) { index, job in
                                    if index > 0 { CreateRule() }
                                    MaterialTaskRow(job: job, queue: queue) { selection = job.id }
                                }
                            }.card(padding: Theme.Space.l)
                        }
                    }.padding(Theme.Space.xl)
                }
            } footer: {
                Button(L("app.close")) { dismiss() }
                    .buttonStyle(.boSecondary).keyboardShortcut(.cancelAction)
                    .accessibilityIdentifier("tasks.close")
            }
            .modifier(OutlineSheetFrame(compact: true))
            .interactionSurface(.batch)
        }
    }

    private var totals: some View {
        let usage = ReportedTokens(queue.jobs.flatMap(\.usageReports))
        let running = queue.jobs.filter { $0.state == .running }.count
        let waiting = queue.jobs.filter { $0.state == .queued }.count
        return HStack(alignment: .center, spacing: Theme.Space.l) {
            VStack(alignment: .leading, spacing: Theme.Space.xs) {
                Eyebrow(L("tasks.listTotal"))
                Text(verbatim: usage?.totalText ?? L(running + waiting > 0 ? "tasks.noReportsShort" : "tasks.notReported"))
                    .font(Theme.display(24, weight: .semibold).monospacedDigit()).foregroundStyle(Theme.ink)
                    .accessibilityIdentifier("tasks.listTokenTotal")
                if let usage { Text(usage.breakdownText).font(Theme.Fonts.caption).foregroundStyle(Theme.inkSecondary) }
            }
            Spacer()
            Text(LF("tasks.activityCounts", running, waiting))
                .font(Theme.Fonts.callout.monospacedDigit()).foregroundStyle(Theme.inkSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }.card(padding: Theme.Space.l)
    }
}

extension MaterialJob {
    fileprivate var uiStatus: (key: String, symbol: String, tint: Color) {
        switch state {
        case .queued: return ("tasks.queued", "clock", Theme.inkSecondary)
        case .running: return ("tasks.running", "waveform.path.ecg", Theme.jade)
        case .paused: return ("tasks.paused", "pause.fill", Theme.caution)
        case .failed: return ("tasks.failed", "exclamationmark.circle", Theme.danger)
        case .finished: return ("tasks.finished", "checkmark.circle", Theme.success)
        case .cancelled: return ("tasks.cancelled", "xmark.circle", Theme.inkSecondary)
        }
    }
}

private struct MaterialTaskRow: View {
    @ObservedObject var job: MaterialJob
    let queue: MaterialQueue
    let details: () -> Void

    var body: some View {
        HStack(alignment: .center, spacing: Theme.Space.m) {
            VStack(alignment: .leading, spacing: Theme.Space.xs) {
                Text(verbatim: job.courseTitle).font(Theme.Fonts.bodyStrong).foregroundStyle(Theme.ink)
                    .fixedSize(horizontal: false, vertical: true)
                Text(job.scope.id == job.courseID ? L("tasks.entireCourse") : LF("tasks.scope", job.scope.title))
                    .font(Theme.Fonts.callout).foregroundStyle(Theme.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: Theme.Space.s) {
                    Text(LF("tasks.materialCount", job.completed, job.total))
                    if let tokens = ReportedTokens(job.usageReports) {
                        Text(LF("tasks.rowTokens", tokens.totalText))
                    } else {
                        Text(L(job.state == .running || job.state == .queued ? "tasks.awaitingShort" : "tasks.notReported"))
                    }
                }.font(Theme.Fonts.caption.monospacedDigit()).foregroundStyle(Theme.inkSecondary)
            }
            Spacer(minLength: Theme.Space.s)
            VStack(alignment: .trailing, spacing: Theme.Space.xs) {
                Pill(L(job.uiStatus.key), systemImage: job.uiStatus.symbol, tint: job.uiStatus.tint)
                    .accessibilityIdentifier("tasks.status." + job.courseID.uuidString)
                HStack(spacing: Theme.Space.xs) {
                    Button(L("tasks.openDetails"), action: details).buttonStyle(.boSecondary)
                        .accessibilityIdentifier("tasks.details." + job.courseID.uuidString)
                    MaterialJobActions(job: job, queue: queue, allowDismiss: true)
                }
            }
        }.padding(.vertical, Theme.Space.s)
    }
}

private struct MaterialJobActions: View {
    @ObservedObject var job: MaterialJob
    let queue: MaterialQueue
    var allowDismiss = false

    @ViewBuilder var body: some View {
        switch job.state {
        case .running, .queued:
            Button(L("progress.pause")) { queue.pause(job) }
                .buttonStyle(.boGhost).accessibilityIdentifier("tasks.pause")
            cancel
        case .paused, .failed:
            Button(L(job.state == .failed ? "tasks.retry" : "progress.resume")) { queue.resume(job) }
                .buttonStyle(.boSecondary).accessibilityIdentifier("tasks.resume")
            cancel
        case .finished, .cancelled:
            if allowDismiss {
                Button(L("tasks.dismiss")) { queue.dismiss(job) }
                    .buttonStyle(.boGhost).accessibilityIdentifier("tasks.dismiss")
            }
        }
    }

    private var cancel: some View {
        Button(L("tasks.cancel")) { queue.cancel(job) }
            .buttonStyle(GhostButtonStyle(tint: Theme.danger)).accessibilityIdentifier("tasks.cancel")
    }
}

struct MaterialJobDetail: View {
    @ObservedObject var store: LearningStore
    @ObservedObject var queue: MaterialQueue
    @ObservedObject var job: MaterialJob
    var requestedScope: BatchScope?
    var returnToRequest: (() -> Void)?
    var back: (() -> Void)?
    @Environment(\.dismiss) private var dismiss

    private var differentScope: Bool { requestedScope.map { $0.id != job.scope.id } ?? false }

    var body: some View {
        CreateSheetLayout {
            HStack(spacing: Theme.Space.m) {
                VStack(alignment: .leading, spacing: Theme.Space.xs) {
                    Text(verbatim: job.courseTitle).font(Theme.Fonts.title3).foregroundStyle(Theme.ink)
                    Text(job.scope.id == job.courseID ? L("tasks.entireCourse") : LF("tasks.scope", job.scope.title))
                        .font(Theme.Fonts.callout).foregroundStyle(Theme.inkSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: Theme.Space.s)
                Pill(L(job.uiStatus.key), systemImage: job.uiStatus.symbol, tint: job.uiStatus.tint)
                    .accessibilityIdentifier("tasks.status." + job.courseID.uuidString)
            }
        } content: {
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Space.l) {
                    if differentScope, let requestedScope { Text(LF("tasks.existingScope", job.scope.title, requestedScope.title))
                        .font(Theme.Fonts.callout).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true) }
                    MaterialTokenCard(job: job)
                    JobProgress(job: job, queue: queue)
                    if let error = job.errorMessage, !error.isEmpty {
                        Label { Text(verbatim: error).textSelection(.enabled) } icon: { Image(systemName: "exclamationmark.circle") }
                            .font(Theme.Fonts.callout).foregroundStyle(Theme.danger)
                            .frame(maxWidth: .infinity, alignment: .leading).card(padding: Theme.Space.l)
                    }
                    if job.state == .queued {
                        Text(L("tasks.waitingNote")).font(Theme.Fonts.callout).foregroundStyle(Theme.inkSecondary)
                    }
                    materialList
                }.padding(Theme.Space.xl)
            }
        } footer: {
            HStack(spacing: Theme.Space.m) {
                if let back {
                    Button { back() } label: { Label(L("tasks.back"), systemImage: "chevron.left") }
                        .buttonStyle(.boGhost).accessibilityIdentifier("tasks.back")
                }
                if differentScope, !job.isActive, let returnToRequest {
                    Button(L("tasks.requestedScope"), action: returnToRequest).buttonStyle(.boSecondary)
                }
                Spacer()
                Button(L(job.isActive ? "tasks.minimize" : "app.close")) { dismiss() }
                    .buttonStyle(.boSecondary).keyboardShortcut(.cancelAction)
                    .accessibilityIdentifier(job.isActive ? "tasks.minimize" : "tasks.close")
            }
        }.modifier(OutlineSheetFrame(compact: true))
    }

    private var materialList: some View {
        VStack(alignment: .leading, spacing: 0) {
            CreateCardHeader(L("tasks.materials"))
            ForEach(Array(job.items.enumerated()), id: \.element.id) { index, item in
                if index > 0 { CreateRule() }
                let cached = item.reading ? store.lecture(course: job.courseID, lesson: item.lesson) != nil :
                    !store.questions(course: job.courseID, lesson: item.lesson).isEmpty
                let skipped = !cached && index < job.completed
                HStack(spacing: Theme.Space.m) {
                    Image(systemName: cached ? "checkmark.circle.fill" : skipped ? "forward.end.circle" : "circle")
                        .foregroundStyle(cached ? Theme.success : Theme.inkTertiary)
                        .accessibilityLabel(L(cached ? "tasks.stored" : skipped ? "tasks.skipped" : "tasks.outstanding"))
                    Text(verbatim: item.lesson.title).font(Theme.Fonts.body).foregroundStyle(Theme.ink).lineLimit(2)
                    Spacer(minLength: Theme.Space.s)
                    Pill(L(item.reading ? "app.reading" : "app.practice"), systemImage: item.reading ? "book" : "checklist",
                         tint: item.reading ? Theme.jade : Theme.courseTints[1])
                }.padding(.vertical, Theme.Space.s)
            }
        }.frame(maxWidth: .infinity, alignment: .leading).card(padding: Theme.Space.l)
    }
}

private struct JobProgress: View {
    @ObservedObject var job: MaterialJob
    @ObservedObject private var activity: GenerationActivity
    let queue: MaterialQueue

    init(job: MaterialJob, queue: MaterialQueue) {
        self.job = job
        self.activity = job.activity
        self.queue = queue
    }

    var body: some View {
        if (job.state == .running || job.state == .paused) && activity.isVisible {
            GenerationProgressPanel(activity: activity, onPause: { queue.pause(job) },
                                    onCancel: { queue.cancel(job) }) { queue.resume(job) }
        } else {
            HStack {
                Text(LF("tasks.materialCount", job.completed, job.total)).font(Theme.Fonts.bodyStrong).foregroundStyle(Theme.ink)
                Spacer(minLength: Theme.Space.s)
                MaterialJobActions(job: job, queue: queue)
            }
        }
    }
}

private struct MaterialTokenCard: View {
    @ObservedObject var job: MaterialJob

    var body: some View {
        let usage = ReportedTokens(job.usageReports)
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            Eyebrow(L("tasks.tokenTotal"))
            HStack(alignment: .firstTextBaseline, spacing: Theme.Space.l) {
                Text(verbatim: usage?.totalText ?? "—")
                    .font(Theme.display(32, weight: .semibold).monospacedDigit())
                    .foregroundStyle(Theme.ink).accessibilityIdentifier("tasks.jobTokenTotal")
                if let usage {
                    Text(usage.breakdownText).font(Theme.Fonts.callout.monospacedDigit())
                        .foregroundStyle(Theme.inkSecondary).fixedSize(horizontal: false, vertical: true)
                }
            }
            if job.startedRequests > 0 {
                Text(LF("tasks.coverage", job.reportedRequests, job.startedRequests))
                    .font(Theme.Fonts.caption).foregroundStyle(Theme.inkSecondary)
            }
            if job.partialReports > 0 {
                Text(LC("tasks.partialReports", job.partialReports)).font(Theme.Fonts.caption).foregroundStyle(Theme.caution)
            }
            if (job.state == .queued || job.state == .running) && usage == nil {
                Text(L("tasks.awaitingReport")).font(Theme.Fonts.caption).foregroundStyle(Theme.inkSecondary)
            } else if usage == nil {
                Text(L("app.tokenUsageUnavailable")).font(Theme.Fonts.caption).foregroundStyle(Theme.inkSecondary)
            }
        }.frame(maxWidth: .infinity, alignment: .leading).card(padding: Theme.Space.l)
    }
}
