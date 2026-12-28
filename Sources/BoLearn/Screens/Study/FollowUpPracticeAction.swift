import SwiftUI

/// Starts a set alongside lesson practice, or substitutes one fresh question in the current review slot.
struct FollowUpPracticeAction: View {
    @ObservedObject var store: LearningStore
    @ObservedObject var ai: AIService
    let course: Course
    let lesson: Lesson
    var reviewQuestion: PracticeQuestion?
    var onReview: ((PracticeQuestion) -> Void)?
    @StateObject private var activity = GenerationActivity()
    @State private var round: Round?
    @State private var settings = false
    @State private var error: String?

    private struct Round: Identifiable {
        let id = UUID()
        let questions: [PracticeQuestion]
    }

    var body: some View {
        let targets = MissedQuestion.targets(store: store, course: course, lesson: lesson,
                                             reviewPoint: reviewQuestion?.pointID,
                                             preferredSource: reviewQuestion?.sourceQuestionID ?? reviewQuestion?.id)
        if !targets.isEmpty || round != nil || activity.isVisible {
            controls(targets)
        }
    }

    private func controls(_ targets: [MissedQuestion]) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            if activity.isVisible {
                GenerationProgressPanel(activity: activity) { start(targets) }
            } else {
                Button { start(targets) } label: {
                    Label(L(reviewQuestion == nil ? "practice.followUp.start" : "practice.followUp.review"), systemImage: "sparkles")
                        .fixedSize(horizontal: false, vertical: true)
                }
                .buttonStyle(.boSecondary)
                .help(L("practice.followUp.help"))
                .accessibilityIdentifier("practice.followUp.start")
            }
        }
        .onDisappear { activity.cancel() }
        .problem($error)
        .sheet(isPresented: $settings) {
            VStack(alignment: .leading, spacing: Theme.Space.l) {
                ProviderSettingsView(ai: ai)
                Button(L("app.close")) { settings = false }.buttonStyle(.boSecondary)
            }
            .padding(Theme.Space.xl)
        }
        .sheet(item: $round) { item in
            FollowUpRound(store: store, ai: ai, course: course, lesson: lesson, questions: item.questions)
        }
    }

    private func start(_ targets: [MissedQuestion]) {
        guard !targets.isEmpty else { return }
        let service = ai.forMaterialTask()
        activity.start(.exercises, ai: service, onError: { error = $0.localizedDescription }) { progress in
            var questions: [PracticeQuestion] = []
            for (index, target) in targets.enumerated() {
                try Task.checkCancellation()
                if !service.isConfigured, try store.followUp(course: course.id, lesson: lesson, attempt: target.latestAttempt) == nil {
                    settings = true
                    return
                }
                let title = lesson.points.first { $0.id == target.question.pointID }?.title ?? lesson.title
                activity.beginItem(operation: .exercises, title: title, completed: index, total: targets.count)
                let question = try await followUpQuestion(store: store, ai: service, course: course, lesson: lesson,
                                                         target: target, progress: progress)
                questions.append(question)
            }
            try Task.checkCancellation()
            if let onReview, let q = questions.first { onReview(q) }
            else { round = Round(questions: questions) }
        }
    }
}

struct FollowUpRound: View {
    @ObservedObject var store: LearningStore
    @ObservedObject var ai: AIService
    let course: Course
    let lesson: Lesson
    let questions: [PracticeQuestion]
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let ids = Set(questions.map { $0.id.uuidString })
        let confirmed = Set(CourseProgress(course: course, store: store).answers(lesson).filter {
            $0.details["confirmedSourceID"] != nil
        }.compactMap { $0.details["questionID"] }).intersection(ids)
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            HStack {
                Text(L("practice.followUp.title")).font(Theme.Fonts.title2)
                Spacer()
                Button(L("app.close")) { dismiss() }.buttonStyle(.boSecondary).keyboardShortcut(.cancelAction)
            }
            Text(LF("practice.followUp.confirmed", confirmed.count, questions.count)).font(Theme.Fonts.bodyStrong)
            Text(L("practice.followUp.help")).font(Theme.Fonts.callout).foregroundStyle(Theme.inkSecondary)
            ScrollView {
                PracticePanel(store: store, ai: ai, course: course, lesson: lesson, questions: questions,
                              draftNamespace: "follow-up")
            }
        }
        .padding(Theme.Space.xl)
        .frame(minWidth: 540, idealWidth: 720, minHeight: 440, idealHeight: 620)
        .background(Theme.canvas)
    }
}
