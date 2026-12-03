import SwiftUI

struct BatchScope: Identifiable {
    let id: UUID
    let title: String
    let lessons: [Lesson]
}

/// One missing material in a batch: a lesson's reading or its practice.
struct BatchItem: Identifiable {
    let lesson: Lesson
    let reading: Bool
    var id: String { lesson.revision.uuidString + (reading ? ":reading" : ":practice") }
}

/// The sheet previews a scope, then attaches to its workspace-owned job. Dismissing only closes the view.
struct BatchSheet: View {
    @ObservedObject var store: LearningStore
    @ObservedObject var ai: AIService
    @ObservedObject private var queue: MaterialQueue
    let course: Course
    let scope: BatchScope
    @Environment(\.dismiss) private var dismiss
    @StateObject private var previewActivity: GenerationActivity
    @State private var selectedID: UUID?

    init(store: LearningStore, ai: AIService, course: Course, scope: BatchScope, activity: GenerationActivity? = nil) {
        _store = ObservedObject(wrappedValue: store)
        _ai = ObservedObject(wrappedValue: ai)
        _queue = ObservedObject(wrappedValue: store.materialQueue)
        _previewActivity = StateObject(wrappedValue: activity ?? GenerationActivity())
        _selectedID = State(initialValue: store.materialQueue.activeJob(courseID: course.id)?.id)
        self.course = course
        self.scope = scope
    }

    private var attached: MaterialJob? {
        queue.jobs.first { $0.id == selectedID } ?? queue.activeJob(courseID: course.id)
    }

    private func missing() -> [BatchItem] {
        let route = CourseProgress(course: course, store: store).adaptation
        let revisions = Set(scope.lessons.map(\.revision))
        return route.orderedLessons.filter { revisions.contains($0.revision) && !route.isKnown($0) }.flatMap { lesson in
            var result = [BatchItem]()
            if store.lecture(course: course.id, lesson: lesson) == nil { result.append(BatchItem(lesson: lesson, reading: true)) }
            if store.questions(course: course.id, lesson: lesson).isEmpty { result.append(BatchItem(lesson: lesson, reading: false)) }
            return result
        }
    }

    var body: some View {
        Group {
            if let job = attached {
                MaterialJobDetail(store: store, queue: queue, job: job, requestedScope: scope,
                                  returnToRequest: { selectedID = nil })
                .onAppear { selectedID = job.id }
            } else { invitation }
        }
        .interactionSurface(.batch)
    }

    private var invitation: some View {
        let remaining = missing()
        let usage = BatchUsageSummary(events: store.events, courseID: course.id, scopeID: scope.id)
        return CreateSheetLayout {
            BatchHeader(title: scope.title)
        } content: {
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Space.l) {
                    BatchSummary(remaining: remaining)
                    if previewActivity.isVisible {
                        GenerationProgressPanel(activity: previewActivity, canResume: false) {}
                    }
                    BatchUsageCard(usage: usage, running: previewActivity.isVisible)
                    if !remaining.isEmpty { BatchList(items: remaining) }
                    if !ai.isConfigured {
                        ProviderSettingsView(ai: ai)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .card(padding: Theme.Space.l + 2)
                    }
                }.padding(Theme.Space.xl)
            }
        } footer: {
            HStack(spacing: Theme.Space.m) {
                Button(L(previewActivity.isVisible ? "tasks.minimize" : "app.close")) { dismiss() }
                    .buttonStyle(.boSecondary)
                    .keyboardShortcut(.cancelAction)
                Spacer(minLength: Theme.Space.m)
                if !previewActivity.isVisible {
                    Button {
                        guard ai.isConfigured, !remaining.isEmpty else { return }
                        selectedID = queue.enqueue(store: store, ai: ai, course: course, scope: scope, items: remaining).id
                    } label: {
                        Label(LC("creator.batch.run", remaining.count), systemImage: "sparkles")
                    }
                    .buttonStyle(.boPrimary)
                    .disabled(remaining.isEmpty || !ai.isConfigured)
                    .accessibilityIdentifier("app.generateRemaining")
                }
            }
        }.modifier(OutlineSheetFrame(compact: true))
    }
}

private struct BatchHeader: View {
    let title: String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(L("creator.batch.title"))
                .font(Theme.Fonts.title3)
                .foregroundStyle(Theme.ink)
            Text(verbatim: title)
                .font(Theme.Fonts.callout)
                .foregroundStyle(Theme.inkSecondary)
                .lineLimit(1)
        }
    }
}

/// What is still missing, in a sentence.
private struct BatchSummary: View {
    let remaining: [BatchItem]

    var body: some View {
        let readings: Int = remaining.filter(\.reading).count
        let practice: Int = remaining.count - readings
        HStack(alignment: .top, spacing: Theme.Space.m) {
            IconBadge(systemImage: remaining.isEmpty ? "checkmark" : "tray.full", tint: remaining.isEmpty ? Theme.success : Theme.jade,
                      size: 40)
            VStack(alignment: .leading, spacing: Theme.Space.xs) {
                Text(remaining.isEmpty ? L("creator.batch.ready") : LC("creator.batch.missing", remaining.count))
                    .font(Theme.display(20, weight: .semibold))
                    .foregroundStyle(Theme.ink)
                    .fixedSize(horizontal: false, vertical: true)
                Text(remaining.isEmpty ? L("creator.batch.readyNote") : LF("creator.batch.breakdown", readings, practice))
                    .font(Theme.Fonts.callout)
                    .foregroundStyle(Theme.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

/// The missing materials in course order.
private struct BatchList: View {
    let items: [BatchItem]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            CreateCardHeader(L("creator.batch.list"))
                .padding(.bottom, Theme.Space.s)
            ForEach(Array(items.enumerated()), id: \.element.id) { item in
                if item.offset > 0 { CreateRule() }
                row(item.element)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(padding: Theme.Space.l + 2)
    }

    private func row(_ item: BatchItem) -> some View {
        HStack(spacing: Theme.Space.m) {
            Text(verbatim: item.lesson.title)
                .font(Theme.Fonts.body)
                .foregroundStyle(Theme.ink)
                .lineLimit(1)
            Spacer(minLength: Theme.Space.s)
            if item.reading {
                Pill(L("app.reading"), systemImage: "book", tint: Theme.jade)
            } else {
                Pill(L("app.practice"), systemImage: "checklist", tint: Theme.courseTints[1])
            }
        }
        .padding(.vertical, Theme.Space.s + 2)
    }
}

/// Token usage reported for the latest run of this batch, and how much of the run it covers.
private struct BatchUsageCard: View {
    let usage: BatchUsageSummary?
    let running: Bool

    var body: some View {
        if let usage, usage.requests > 0 || !running {
            VStack(alignment: .leading, spacing: Theme.Space.xs + 2) {
                CreateCardHeader(L("app.batchTokenUsage"))
                if let tokens = ReportedTokens(usage.reports) {
                    Text(LF("tasks.rowTokens", tokens.totalText)).font(Theme.display(22, weight: .semibold).monospacedDigit())
                    Text(tokens.breakdownText).font(Theme.Fonts.caption).foregroundStyle(Theme.inkSecondary)
                } else { Text(L("app.tokenUsageUnavailable")).font(Theme.Fonts.caption).foregroundStyle(Theme.inkSecondary) }
                if usage.requests > 0 {
                    Text(LF("tasks.coverage", usage.reports.count, usage.requests))
                        .font(Theme.Fonts.caption)
                        .foregroundStyle(Theme.inkSecondary)
                }
                if usage.partialReports > 0 {
                    Text(LC("tasks.partialReports", usage.partialReports)).font(Theme.Fonts.caption).foregroundStyle(Theme.caution)
                }
                if !running && usage.completed < usage.planned {
                    Text(L("app.batchUsageIncomplete"))
                        .font(Theme.Fonts.caption)
                        .foregroundStyle(Theme.inkSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(Theme.Space.m + 2)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: Theme.Radius.well, style: .continuous).fill(Theme.sunken))
        }
    }
}

struct RevisionScope: Identifiable {
    let id = UUID()
    let chapter: Chapter
    let lesson: Lesson?
}

/// Expanding or replacing a chapter or lesson: the request, then the current and proposed outline side by side.
struct RevisionSheet: View {
    @ObservedObject var store: LearningStore
    @ObservedObject var ai: AIService
    let course: Course
    let scope: RevisionScope
    @Environment(\.dismiss) var dismiss
    @State private var instruction = ""
    @State private var expand = true
    @State private var draft: Chapter?
    @State private var generationDetails = [String: String]()
    @StateObject private var activity = GenerationActivity()
    @State private var error: String?
    @State private var requestID: UUID?
    @State private var accepted = false
    @State private var collapsed = Set<UUID>()

    init(store: LearningStore, ai: AIService, course: Course, scope: RevisionScope) {
        self.init(store: store, ai: ai, course: course, scope: scope, instruction: "", expand: true, proposal: nil)
    }

    /// Tests open the sheet with a request typed or a proposal already returned.
    init(store: LearningStore, ai: AIService, course: Course, scope: RevisionScope, instruction: String, expand: Bool,
         proposal: Chapter?, details: [String: String] = [:]) {
        _store = ObservedObject(wrappedValue: store)
        _ai = ObservedObject(wrappedValue: ai)
        self.course = course
        self.scope = scope
        _instruction = State(initialValue: instruction)
        _expand = State(initialValue: expand)
        _draft = State(initialValue: proposal)
        _generationDetails = State(initialValue: details)
    }

    private var canPreview: Bool {
        ai.isConfigured && !instruction.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var chapterNumber: Int {
        (course.chapters.firstIndex { $0.id == scope.chapter.id } ?? 0) + 1
    }

    var body: some View {
        CreateSheetLayout {
            RevisionHeader(isLesson: scope.lesson != nil, title: scope.lesson?.title ?? scope.chapter.title,
                           details: draft == nil ? nil : generationDetails)
        } content: {
            if let draft {
                RevisionComparison(before: scope.chapter, after: draft, number: chapterNumber, branches: course.branches,
                                   expand: expand, collapsed: $collapsed)
            } else {
                request
            }
        } footer: {
            footer
        }
        .modifier(OutlineSheetFrame(compact: draft == nil))
        .interactionSurface(.revision)
        .problem($error)
        .onDisappear {
            activity.cancel()
            if let requestID, !accepted {
                try? store.record(
                    "revisionDismissed", course: course.id, lesson: scope.lesson,
                    details: ["requestID": requestID.uuidString])
            }
        }
    }

    private var request: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Space.l) {
                RevisionRequestForm(instruction: $instruction, expand: $expand, isLesson: scope.lesson != nil)
                    .disabled(activity.isRunning)
                if activity.isVisible {
                    GenerationProgressPanel(activity: activity, canResume: canPreview) { preview() }
                }
                if !ai.isConfigured {
                    ProviderSettingsView(ai: ai)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .card(padding: Theme.Space.l + 2)
                        .disabled(activity.isRunning)
                }
            }
            .padding(Theme.Space.xl)
        }
    }

    private var footer: some View {
        HStack(spacing: Theme.Space.m) {
            Button(L("app.cancel")) { dismiss() }
                .buttonStyle(.boSecondary)
                .keyboardShortcut(.cancelAction)
                .disabled(activity.isRunning)
            if draft != nil {
                Button(L("creator.revise.changeRequest")) { draft = nil }
                    .buttonStyle(.boGhost)
            }
            Spacer(minLength: Theme.Space.m)
            if draft != nil {
                Button(L("app.acceptChanges")) { accept() }
                    .buttonStyle(.boPrimary)
            } else if !activity.isVisible {
                Button(L("app.preview")) { preview() }
                    .buttonStyle(.boPrimary)
                    .disabled(!canPreview)
                    .keyboardShortcut(.return, modifiers: .command)
            }
        }
    }

    private func preview() {
        guard canPreview else { return }
        let id = UUID()
        let requestedInstruction = instruction
        let requestedExpansion = expand
        activity.start(.revision, ai: ai, onError: { self.error = $0.localizedDescription }) { progress in
            try Task.checkCancellation()
            if let previous = requestID {
                try store.record("revisionDismissed", course: course.id, lesson: scope.lesson,
                                 details: ["requestID": previous.uuidString])
                requestID = nil
            }
            try store.record(
                "revisionRequested", course: course.id, lesson: scope.lesson,
                details: ["requestID": id.uuidString, "chapterID": scope.chapter.id.uuidString,
                          "request": requestedInstruction, "mode": requestedExpansion ? "expand" : "replace"])
            requestID = id
            let result = try await ai.revise(
                course: course, chapter: scope.chapter, lesson: scope.lesson, instruction: requestedInstruction,
                expand: requestedExpansion, profile: PracticeDifficultyProfile(store: store, course: course,
                    points: scope.lesson?.points ?? scope.chapter.lessons.flatMap(\.points)), progress: progress)
            try Task.checkCancellation()
            var chapter = result.value
            // A supplementary lesson keeps the original material and its earned evidence intact.
            if requestedExpansion, let old = scope.lesson,
                let i = chapter.lessons.firstIndex(where: { $0.id == old.id })
            {
                let oldPoints = Set(old.points.map(\.id))
                let additions = chapter.lessons[i].points.filter { !oldPoints.contains($0.id) }
                guard let first = additions.first else { throw AppFailure("app.emptyRevision") }
                chapter.lessons[i] = old
                chapter.lessons.insert(Lesson(title: first.title, points: additions), at: i + 1)
            }
            var details = result.metadata
            details["requestID"] = id.uuidString
            try store.record("revisionPreview", course: course.id, lesson: scope.lesson, details: details)
            generationDetails = details
            draft = chapter
        }
    }

    private func accept() {
        guard let draft, var current = store.courses.first(where: { $0.id == course.id }),
            let i = current.chapters.firstIndex(where: { $0.id == scope.chapter.id }),
            current.chapters[i] == scope.chapter
        else {
            error = L("app.changedCourse")
            return
        }
        do {
            current.chapters[i] = draft
            try store.save(current, regenerationRequest: instruction)
            accepted = true
            try store.record(
                "revisionAccepted", course: course.id, lesson: nil,
                details: ["requestID": requestID?.uuidString ?? "", "chapterID": scope.chapter.id.uuidString])
            dismiss()
        } catch { self.error = error.localizedDescription }
    }
}

private struct RevisionHeader: View {
    let isLesson: Bool
    let title: String
    let details: [String: String]?

    var body: some View {
        HStack(spacing: Theme.Space.m) {
            VStack(alignment: .leading, spacing: 2) {
                Text(L(isLesson ? "creator.revise.lessonTitle" : "creator.revise.chapterTitle"))
                    .font(Theme.Fonts.title3)
                    .foregroundStyle(Theme.ink)
                Text(verbatim: title)
                    .font(Theme.Fonts.callout)
                    .foregroundStyle(Theme.inkSecondary)
                    .lineLimit(1)
            }
            Spacer(minLength: Theme.Space.m)
            if let details {
                TokenUsageLabel(eventDetails: details)
            }
        }
    }
}

/// The request: add to the material or rewrite it, and what should change.
private struct RevisionRequestForm: View {
    @Binding var instruction: String
    @Binding var expand: Bool
    let isLesson: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.l) {
            Text(L(isLesson ? "creator.revise.lessonQuestion" : "creator.revise.chapterQuestion"))
                .font(Theme.display(24, weight: .semibold))
                .foregroundStyle(Theme.ink)
                .fixedSize(horizontal: false, vertical: true)
            HStack(alignment: .top, spacing: Theme.Space.m) {
                mode(expanding: true, systemImage: "plus.rectangle.on.rectangle")
                mode(expanding: false, systemImage: "arrow.triangle.2.circlepath")
            }
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityElement(children: .contain)
            .accessibilityLabel(L("app.revisionMode"))
            VStack(alignment: .leading, spacing: Theme.Space.s) {
                Text(L("creator.revise.what"))
                    .font(Theme.Fonts.title3)
                    .foregroundStyle(Theme.ink)
                CreateTextWell(placeholder: L("app.revisionPrompt"), text: $instruction, lines: 3...8,
                               label: L("creator.revise.what"))
            }
        }
    }

    private func mode(expanding: Bool, systemImage: String) -> some View {
        let selected: Bool = expand == expanding
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.well, style: .continuous)
        return Button {
            expand = expanding
        } label: {
            HStack(alignment: .top, spacing: Theme.Space.m) {
                Image(systemName: selected ? "largecircle.fill.circle" : "circle")
                    .foregroundStyle(selected ? Theme.jade : Theme.inkTertiary)
                VStack(alignment: .leading, spacing: Theme.Space.xs) {
                    Label(L(expanding ? "app.expand" : "app.replace"), systemImage: systemImage)
                        .font(Theme.Fonts.bodyStrong)
                        .foregroundStyle(Theme.ink)
                    Text(L(expanding ? "app.expandImpact" : "app.replaceImpact"))
                        .font(Theme.Fonts.callout)
                        .foregroundStyle(Theme.inkSecondary)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            .padding(Theme.Space.m + 2)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(shape.fill(selected ? Theme.soft(Theme.jade) : Theme.surface))
            .overlay(shape.strokeBorder(selected ? Theme.jade.opacity(0.7) : Theme.hairline, lineWidth: selected ? 1.5 : 1))
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// The current and proposed chapter side by side, with added, changed and archived lessons marked.
private struct RevisionComparison: View {
    let before: Chapter
    let after: Chapter
    let number: Int
    let branches: [SkillBranch]
    let expand: Bool
    @Binding var collapsed: Set<UUID>

    var body: some View {
        let marks: (before: [UUID: OutlineChange], after: [UUID: OutlineChange]) = changes()
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            Label(L(expand ? "app.expandImpact" : "app.replaceImpact"), systemImage: "info.circle")
                .font(Theme.Fonts.callout)
                .foregroundStyle(Theme.inkSecondary)
                .padding(.horizontal, Theme.Space.xl)
                .padding(.top, Theme.Space.l)
            HStack(alignment: .top, spacing: Theme.Space.l) {
                column(L("app.before"), chapter: before, marks: marks.before, tint: Theme.inkSecondary)
                column(L("app.after"), chapter: after, marks: marks.after, tint: Theme.jade)
            }
            .padding(.horizontal, Theme.Space.xl)
            .padding(.bottom, Theme.Space.l)
        }
    }

    private func column(_ title: String, chapter: Chapter, marks: [UUID: OutlineChange], tint: Color) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            Eyebrow(title, tint: tint)
            ScrollView {
                ChapterMilestone(chapter: chapter, number: number, branches: branches, collapsed: $collapsed, changes: marks)
                    .padding(2)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func changes() -> (before: [UUID: OutlineChange], after: [UUID: OutlineChange]) {
        let old: [UUID: Lesson] = Dictionary(uniqueKeysWithValues: before.lessons.map { ($0.id, $0) })
        let new: Set<UUID> = Set(after.lessons.map(\.id))
        var proposed: [UUID: OutlineChange] = [:]
        for lesson in after.lessons {
            if let previous = old[lesson.id] {
                if previous != lesson { proposed[lesson.id] = .changed }
            } else {
                proposed[lesson.id] = .added
            }
        }
        var current: [UUID: OutlineChange] = [:]
        for lesson in before.lessons where !new.contains(lesson.id) {
            current[lesson.id] = .removed
        }
        return (current, proposed)
    }
}

struct AppFailure: LocalizedError {
    let key: String
    init(_ key: String) { self.key = key }
    var errorDescription: String? { L(key) }
}
