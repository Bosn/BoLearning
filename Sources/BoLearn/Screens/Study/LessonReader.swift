import BoLearnCore
import SwiftUI

/// The two steps of a lesson.
enum StudyStep: Hashable {
    case learn, practice
}

/// One lesson in the study workspace: its header, the Learn and Practice steps, and the material of the chosen step.
struct LessonReader: View {
    @ObservedObject var store: LearningStore
    let course: Course
    let lesson: Lesson
    @ObservedObject var ai: AIService
    @ObservedObject var clock: StudyClock
    let reviewID: UUID?
    let revise: () -> Void
    let settings: () -> Void
    var next: PracticeNextStep? = nil
    @Environment(\.zenMode) private var zenMode
    @State private var step: StudyStep = .learn
    @State private var error: String?
    @State private var showAll = false
    @State private var showsPoints = true
    @State private var feedbackTarget: StudyFeedbackTarget?

    var body: some View {
        let progress = CourseProgress(course: course, store: store)
        let text: String? = store.lecture(course: course.id, lesson: lesson)
        let questions: [PracticeQuestion] = store.questions(course: course.id, lesson: lesson)
        let passed: Set<String> = progress.passedQuestions(lesson)
        let read: Bool = progress.read(lesson)
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Space.xl) {
                StudyLessonHeader(course: course, lesson: lesson, reviseDisabled: false, revise: revise,
                             rate: { feedbackTarget = StudyFeedbackTarget(lesson: lesson, question: nil) },
                             showsPoints: $showsPoints)
                StudyStepper(step: $step, read: read, passed: passedCount(questions, passed), total: questions.count)
                stepContent(text: text, questions: questions, read: read)
            }
            .padding(.horizontal, zenMode ? Theme.Space.xxxl : Theme.Space.xl)
            .padding(.top, Theme.Space.xl)
            .padding(.bottom, Theme.Space.xxxl)
            .frame(maxWidth: zenMode ? 900 : 780, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .background(Theme.canvas)
        .interactionSurface(step == .learn ? .reading : .practice)
        .onAppear(perform: opened)
        .onChange(of: step) { _, _ in updateTime() }
        .onChange(of: step == .learn ? text != nil : !questions.isEmpty) { _, _ in updateTime() }
        .onChange(of: reviewID) { _, value in
            if value != nil {
                step = .practice
                showAll = false
            }
        }
        .onDisappear { clock.end() }
        .problem($error)
        .sheet(item: $feedbackTarget) { target in
            StudyFeedbackSheet(store: store, course: course, target: target)
        }
    }

    @ViewBuilder
    private func stepContent(text: String?, questions: [PracticeQuestion], read: Bool) -> some View {
        switch step {
        case .learn:
            if let text {
                StudyLearnStep(store: store, course: course, lesson: lesson, text: text, read: read,
                          usage: usageDetails(for: "generatedLecture"), finish: { finishReading(read: read) },
                          more: { feedbackTarget = StudyFeedbackTarget(lesson: lesson, question: nil) })
            } else {
                invitation(.reading)
            }
        case .practice:
            if questions.isEmpty {
                invitation(.practice)
            } else {
                practice
            }
        }
    }

    private func invitation(_ kind: StudyMaterialInvitation.Kind) -> some View {
        LessonMaterialRequest(store: store, ai: ai, queue: store.materialQueue, course: course, lesson: lesson,
                              kind: kind, settings: settings)
    }

    private var singleReview: Bool { reviewID != nil && !showAll }

    @ViewBuilder private var practice: some View {
        VStack(alignment: .leading, spacing: Theme.Space.l) {
            if singleReview {
                SingleReviewBanner { showAll = true }
            } else {
                AdjustedPracticeLauncher(store: store, ai: ai, course: course, lesson: lesson)
            }
            FollowUpPracticeAction(store: store, ai: ai, course: course, lesson: lesson,
                                   reviewQuestion: singleReview ? practiceQuestions.first : nil)
            PracticePanel(store: store, ai: ai, course: course, lesson: lesson, questions: practiceQuestions, nextStep: next)
                .id(showAll ? nil : reviewID)
            TokenUsageLabel(eventDetails: usageDetails(for: "generatedExercises"))
                .accessibilityIdentifier("study.usage.practice")
        }
    }

    /// The whole set, or the one question under review. A reviewed question may come from an adjusted set.
    private var practiceQuestions: [PracticeQuestion] {
        guard singleReview else { return store.questions(course: course.id, lesson: lesson) }
        return store.allPracticeQuestions(course: course.id, lesson: lesson).filter { $0.id == reviewID }
    }

    private func passedCount(_ questions: [PracticeQuestion], _ passed: Set<String>) -> Int {
        questions.filter { passed.contains($0.id.uuidString) }.count
    }

    private func usageDetails(for kind: String) -> [String: String] {
        let generation = store.events.last {
            $0.kind == kind && $0.courseID == course.id && $0.lessonID == lesson.id && $0.revision == lesson.revision
        }
        return generation?.details ?? [:]
    }

    // MARK: Behavior

    private func opened() {
        let prior = store.events.last {
            $0.courseID == course.id && $0.lessonID == lesson.id && $0.revision == lesson.revision
                && $0.kind == "studyTime"
        }
        if reviewID != nil || prior?.details["activity"] == "practice" { step = .practice }
        // The key ideas lead an unread lesson; once read, the header stays short.
        showsPoints = !CourseProgress(course: course, store: store).read(lesson)
        do { try store.record("sessionOpened", course: course.id, lesson: lesson, details: [:]) } catch {
            self.error = error.localizedDescription
        }
        updateTime()
    }

    /// Marks the lesson read the first time, then moves on to practice.
    private func finishReading(read: Bool) {
        if !read {
            do { try store.record("read", course: course.id, lesson: lesson, details: [:]) } catch {
                self.error = error.localizedDescription
                return
            }
        }
        step = .practice
    }

    private func updateTime() {
        let available: Bool = step == .learn
            ? store.lecture(course: course.id, lesson: lesson) != nil
            : !store.questions(course: course.id, lesson: lesson).isEmpty
        if available {
            clock.begin(store: store, courseID: course.id, lesson: lesson,
                        activity: step == .learn ? "reading" : "practice")
        } else {
            clock.end()
        }
    }

}

/// A single reading or practice set occupies a course slot just like a chapter batch.
private struct LessonMaterialRequest: View {
    @ObservedObject var store: LearningStore
    @ObservedObject var ai: AIService
    @ObservedObject var queue: MaterialQueue
    let course: Course
    let lesson: Lesson
    let kind: StudyMaterialInvitation.Kind
    let settings: () -> Void
    @State private var details: BatchScope?

    var body: some View {
        let item = BatchItem(lesson: lesson, reading: kind == .reading)
        Group {
            if let active = queue.activeJob(courseID: course.id) {
                if active.items.count == 1, active.items.first?.id == item.id,
                   active.state == .running || active.state == .paused {
                    GenerationProgressPanel(activity: active.activity,
                                            onPause: { queue.pause(active) }, onCancel: { queue.cancel(active) },
                                            onResume: { queue.resume(active) })
                } else {
                    VStack(alignment: .leading, spacing: Theme.Space.m) {
                        Text(L("tasks.courseBusy")).font(Theme.Fonts.bodyStrong)
                        Text(verbatim: active.scope.title).font(Theme.Fonts.body).foregroundStyle(Theme.inkSecondary)
                        Button(L("tasks.openDetails")) { details = active.scope }
                            .buttonStyle(.boSecondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .card(padding: Theme.Space.xl)
                }
            } else {
                StudyMaterialInvitation(kind: kind, pointCount: lesson.points.count, configured: ai.isConfigured,
                                        write: {
                    let scope = BatchScope(id: lesson.id, title: lesson.title, lessons: [lesson])
                    _ = queue.enqueue(store: store, ai: ai, course: course, scope: scope, items: [item])
                }, settings: settings)
            }
        }
        .sheet(item: $details) { BatchSheet(store: store, ai: ai, course: course, scope: $0) }
    }
}

/// Shown above a single question opened from review, with the way to the lesson's whole set.
private struct SingleReviewBanner: View {
    let showAll: () -> Void

    var body: some View {
        HStack(spacing: Theme.Space.m) {
            Image(systemName: "arrow.triangle.2.circlepath")
                .foregroundStyle(Theme.review)
                .accessibilityHidden(true)
            Text(L("practice.review.single"))
                .font(Theme.Fonts.callout)
                .foregroundStyle(Theme.ink)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: Theme.Space.s)
            Button(L("app.allExercises"), action: showAll)
                .buttonStyle(GhostButtonStyle(tint: Theme.review))
        }
        .padding(.horizontal, Theme.Space.l)
        .padding(.vertical, Theme.Space.m)
        .background(Theme.soft(Theme.review), in: RoundedRectangle(cornerRadius: Theme.Radius.well, style: .continuous))
    }
}

// MARK: - Header

/// Where the lesson sits, its title and objective, its kind, length and difficulty, and its knowledge points.
struct StudyLessonHeader: View {
    let course: Course
    let lesson: Lesson
    let reviseDisabled: Bool
    let revise: () -> Void
    let rate: () -> Void
    @Binding var showsPoints: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            HStack(alignment: .center, spacing: Theme.Space.s) {
                Eyebrow(position, tint: Theme.jade)
                Spacer(minLength: Theme.Space.s)
                menu
            }
            Text(verbatim: lesson.title)
                .font(Theme.display(30, weight: .semibold, for: lesson.title))
                .foregroundStyle(Theme.ink)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("study.lesson.title")
            if let objective = lesson.objective, !objective.isEmpty {
                Text(verbatim: objective)
                    .font(Theme.Fonts.reading)
                    .foregroundStyle(Theme.inkSecondary)
                    .lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)
            }
            StudyLessonFacts(lesson: lesson, showsPoints: $showsPoints)
            if showsPoints && !lesson.points.isEmpty {
                StudyPointList(points: lesson.points)
            }
        }
    }

    private var position: String {
        for (chapterIndex, chapter) in course.chapters.enumerated() {
            if let index = chapter.lessons.firstIndex(where: { $0.id == lesson.id }) {
                return LF("lesson.position", chapterIndex + 1, index + 1, chapter.lessons.count)
            }
        }
        return L("app.lesson")
    }

    private var menu: some View {
        Menu {
            Button(L("lesson.menu.revise"), action: revise).disabled(reviseDisabled)
            Button(L("lesson.menu.rate"), action: rate)
        } label: {
            Image(systemName: "ellipsis.circle")
                .font(Theme.Fonts.body)
                .foregroundStyle(Theme.inkSecondary)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help(L("lesson.menu.label"))
        .accessibilityLabel(L("lesson.menu.label"))
    }
}

private struct StudyLessonFacts: View {
    let lesson: Lesson
    @Binding var showsPoints: Bool

    var body: some View {
        HStack(spacing: Theme.Space.m) {
            kindPill
            if let minutes = lesson.estimatedMinutes, minutes > 0 {
                Label(LF("lesson.minutes", minutes), systemImage: "clock")
                    .font(Theme.Fonts.caption)
                    .foregroundStyle(Theme.inkSecondary)
                    .fixedSize()
            }
            DifficultyDots(level: lesson.difficultyLevel)
            if !lesson.points.isEmpty {
                Button { showsPoints.toggle() } label: {
                    Label(LC("lesson.points", lesson.points.count),
                          systemImage: showsPoints ? "chevron.up" : "chevron.down")
                }
                .buttonStyle(GhostButtonStyle(tint: Theme.inkSecondary))
                .accessibilityValue(L(showsPoints ? "app.outlineExpanded" : "app.outlineCollapsed"))
            }
            Spacer(minLength: 0)
        }
    }

    @ViewBuilder private var kindPill: some View {
        switch lesson.kind ?? .concept {
        case .lab: Pill(LessonKind.lab.title, systemImage: "hammer", tint: Theme.caution)
        case .checkpoint: Pill(LessonKind.checkpoint.title, systemImage: "flag.checkered", tint: Theme.review)
        case .concept: EmptyView()
        }
    }
}

private struct StudyPointList: View {
    let points: [KnowledgePoint]

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            ForEach(points) { point in
                HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s) {
                    PriorityMark(priority: point.priority)
                    Text(verbatim: point.title)
                        .font(Theme.Fonts.callout)
                        .foregroundStyle(Theme.ink)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(Theme.Space.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.sunken.opacity(0.6), in: RoundedRectangle(cornerRadius: Theme.Radius.well, style: .continuous))
    }
}

// MARK: - Stepper

/// Learn then Practice: each step says whether it is done and switches the lesson to it.
struct StudyStepper: View {
    @Binding var step: StudyStep
    let read: Bool
    let passed: Int
    let total: Int

    var body: some View {
        HStack(spacing: Theme.Space.xs) {
            StudyStepButton(number: 1, title: L("lesson.step.learn"), status: learnStatus, done: read,
                             selected: step == .learn) { step = .learn }
            StudyStepButton(number: 2, title: L("lesson.step.practice"), status: practiceStatus,
                             done: total > 0 && passed >= total, selected: step == .practice) { step = .practice }
        }
        .padding(Theme.Space.xs)
        .background(Theme.sunken, in: RoundedRectangle(cornerRadius: Theme.Radius.well, style: .continuous))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L("lesson.step.label"))
    }

    private var learnStatus: String { L(read ? "lesson.step.read" : "lesson.step.unread") }

    private var practiceStatus: String {
        if total == 0 { return L("lesson.step.noQuestions") }
        return LF("lesson.step.passed", passed, total)
    }
}

private struct StudyStepButton: View {
    let number: Int
    let title: String
    let status: String
    let done: Bool
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: Theme.Space.m) {
                badge
                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                        .font(Theme.Fonts.bodyStrong)
                        .foregroundStyle(selected ? Theme.ink : Theme.inkSecondary)
                    Text(status)
                        .font(Theme.Fonts.caption)
                        .foregroundStyle(done ? Theme.success : Theme.inkTertiary)
                }
                .lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, Theme.Space.m)
            .padding(.vertical, Theme.Space.s)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background { background }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(status)
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction { action() }
    }

    @ViewBuilder private var background: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous)
        if selected {
            shape.fill(Theme.surface)
                .overlay { shape.strokeBorder(Theme.hairline, lineWidth: 1) }
                .shadow(color: Theme.ink.opacity(0.06), radius: 3, x: 0, y: 1)
        }
    }

    private var badge: some View {
        ZStack {
            Circle().fill(badgeFill)
            if done {
                Image(systemName: "checkmark").font(Theme.Fonts.caption.weight(.bold))
            } else {
                Text(verbatim: String(number)).font(Theme.Fonts.caption.weight(.bold)).monospacedDigit()
            }
        }
        .foregroundStyle(badgeInk)
        .frame(width: 24, height: 24)
        .accessibilityHidden(true)
    }

    private var badgeFill: Color {
        if done { return Theme.soft(Theme.success) }
        return selected ? Theme.jade : Theme.track
    }

    private var badgeInk: Color {
        if done { return Theme.success }
        return selected ? Theme.onAccent : Theme.inkSecondary
    }
}
