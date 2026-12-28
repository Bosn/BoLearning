import SwiftUI

/// Offers a practice set at the difficulty the learner approved, when the lesson's own set predates that adjustment.
struct AdjustedPracticeLauncher: View {
    @ObservedObject var store: LearningStore
    @ObservedObject var ai: AIService
    let course: Course
    let lesson: Lesson
    @State private var showing = false
    @Environment(\.interactionLog) private var interactionLog

    var body: some View {
        let profile = PracticeDifficultyProfile(store: store, course: course, points: lesson.points)
        let original = store.events.last {
            $0.courseID == course.id && $0.lessonID == lesson.id && $0.revision == lesson.revision && $0.kind == "generatedExercises"
        }
        if !profile.isStandard && original?.details["difficultyProfile"] != profile.cacheKey {
            HStack(alignment: .center, spacing: Theme.Space.m) {
                IconBadge(systemImage: "slider.horizontal.3", tint: Theme.review, size: 34)
                VStack(alignment: .leading, spacing: 2) {
                    Text(L("practice.adjusted.open"))
                        .font(Theme.Fonts.bodyStrong)
                        .foregroundStyle(Theme.ink)
                    Text(L("practice.adjusted.note"))
                        .font(Theme.Fonts.caption)
                        .foregroundStyle(Theme.inkSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: Theme.Space.s)
                Button(L("practice.adjusted.start")) {
                    interactionLog?.use("practice.adjusted.open")
                    showing = true
                }
                .buttonStyle(.boSecondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .card(padding: Theme.Space.l, tint: Theme.review)
            .sheet(isPresented: $showing) {
                AdjustedPracticeSheet(store: store, ai: ai, course: course, lesson: lesson, profile: profile)
            }
        }
    }
}

private struct AdjustedPracticeSheet: View {
    @ObservedObject var store: LearningStore
    @ObservedObject var ai: AIService
    let course: Course
    let lesson: Lesson
    let profile: PracticeDifficultyProfile
    @StateObject private var activity = GenerationActivity()
    @State private var error: String?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            Rectangle().fill(Theme.hairline).frame(height: 1)
            content
        }
        .background(Theme.canvas)
        .frame(minWidth: 560, idealWidth: 760, minHeight: 460, idealHeight: 620)
        .interactionSurface(.adjustedPractice)
        .onDisappear { activity.cancel() }.problem($error)
    }

    private var header: some View {
        HStack(alignment: .center, spacing: Theme.Space.m) {
            VStack(alignment: .leading, spacing: Theme.Space.xs) {
                Eyebrow(L("practice.adjusted.title"), tint: Theme.review)
                Text(verbatim: lesson.title)
                    .font(Theme.display(22, weight: .semibold, for: lesson.title))
                    .foregroundStyle(Theme.ink)
                    .lineLimit(2)
            }
            Spacer(minLength: Theme.Space.s)
            Button(L("app.close")) { activity.cancel(); dismiss() }
                .buttonStyle(.boSecondary)
                .keyboardShortcut(.cancelAction)
        }
        .padding(.horizontal, Theme.Space.xl)
        .padding(.vertical, Theme.Space.l)
    }

    @ViewBuilder private var content: some View {
        if let set = store.adjustedPractice(course: course.id, lesson: lesson, profile: profile) {
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Space.l) {
                    PracticePanel(store: store, ai: ai, course: course, lesson: lesson, questions: set.questions,
                                  draftNamespace: profile.cacheKey)
                    TokenUsageLabel(eventDetails: set.generationDetails)
                }
                .padding(Theme.Space.xl)
            }
        } else {
            ScrollView {
                invitation.padding(Theme.Space.xl)
            }
        }
    }

    private var invitation: some View {
        VStack(alignment: .leading, spacing: Theme.Space.l) {
            Text(L("practice.adjusted.help"))
                .font(Theme.Fonts.body)
                .foregroundStyle(Theme.inkSecondary)
                .fixedSize(horizontal: false, vertical: true)
            if activity.isVisible {
                GenerationProgressPanel(activity: activity, canResume: ai.isConfigured) { generate() }
            } else {
                if !ai.isConfigured { ProviderSettingsView(ai: ai) }
                Button(action: generate) {
                    Label(L("practice.write.action"), systemImage: "sparkles")
                }
                .buttonStyle(.boPrimaryLarge)
                .disabled(!ai.isConfigured)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(padding: Theme.Space.xl)
    }

    private func generate() {
        activity.start(.exercises, ai: ai, onError: { error = $0.localizedDescription }) { progress in
            try await generateAdjustedPractice(store: store, ai: ai, course: course, lesson: lesson,
                                              profile: profile, progress: progress)
        }
    }
}

@MainActor
func generateAdjustedPractice(store: LearningStore, ai: AIService, course: Course, lesson: Lesson,
                              profile: PracticeDifficultyProfile, progress: @escaping AIGenerationProgress) async throws {
    guard !profile.isStandard, store.adjustedPractice(course: course.id, lesson: lesson, profile: profile) == nil else { return }
    let previous = store.allPracticeQuestions(course: course.id, lesson: lesson)
    let response = try await ai.exercises(course: course, lesson: lesson, profile: profile,
                                         previousPrompts: previous.map(\.prompt), progress: progress)
    try Task.checkCancellation()
    var ids = Set(previous.map(\.id))
    var questions = response.value
    for index in questions.indices {
        if !ids.insert(questions[index].id).inserted { questions[index].id = UUID() }
        if let scene = questions[index].sceneID { questions[index].sceneID = profile.cacheKey + "/" + scene }
    }
    var details = response.metadata
    details["difficultyProfile"] = profile.cacheKey
    let set = AdjustedPracticeSet(profile: profile, questions: questions, generationDetails: details)
    try store.saveAdjustedPractice(set, course: course.id, lesson: lesson)
    try store.record("generatedAdjustedExercises", course: course.id, lesson: lesson, details: details)
}
