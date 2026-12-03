import SwiftUI

/// Which side panels of the study workspace start open. Nil in `CourseWorkspace` means the defaults: the route open
/// except in Zen Mode, the tutor closed.
struct StudyPanels: Equatable {
    var route: Bool
    var tutor: Bool
}

/// How the three columns share the width. The lesson keeps at least `minimumLesson` points; when both panels do not
/// fit beside it, the route gives way first.
struct StudyLayout: Equatable {
    static let minimumLesson: CGFloat = 420
    let routeWidth: CGFloat
    let tutorWidth: CGFloat
    let showsRoute: Bool
    let showsTutor: Bool

    init(width: CGFloat, route: Bool, tutor: Bool, zen: Bool, preferredTutorWidth: CGFloat? = nil) {
        routeWidth = zen ? 280 : 244
        let idealTutor: CGFloat = zen ? 400 : 340
        let roomForTutor = max(0, width - Self.minimumLesson - Theme.Layout.tutorResizeWidth)
        let preferred = min(Theme.Layout.tutorMaximumWidth, max(Theme.Layout.tutorMinimumWidth, preferredTutorWidth ?? idealTutor))
        tutorWidth = min(preferred, roomForTutor)
        showsTutor = tutor
        let afterTutor: CGFloat = tutor ? width - tutorWidth - Theme.Layout.tutorResizeWidth : width
        showsRoute = route && afterTutor - routeWidth - 1 >= Self.minimumLesson
    }

    /// Whether the route fits beside the lesson once the tutor closes.
    func routeFitsWithoutTutor(width: CGFloat) -> Bool {
        width - routeWidth - 1 >= Self.minimumLesson
    }
}

struct CourseWorkspace: View {
    @ObservedObject var store: LearningStore
    var course: Course
    @ObservedObject var nav: Navigation
    @ObservedObject var ai: AIService
    @ObservedObject var clock: StudyClock
    var initialPanels: StudyPanels? = nil
    @Environment(\.zenMode) private var zenMode
    @State private var routeChoice: Bool?
    @State private var tutorChoice: Bool?
    @State private var outlineMode: CourseOutlineMode?
    @State private var revision: RevisionScope?
    @State private var batch: BatchScope?
    @AppStorage("preferredTutorWidth") private var tutorWidth = 0.0
    @State private var draggedTutorWidth: CGFloat?
    @State private var practice: (scope: TutorScope, text: String, questionID: UUID?)?

    private var current: Lesson? { course.lessons.first { $0.id == nav.lessonID } ?? course.lessons.first }
    private var wantsRoute: Bool { routeChoice ?? initialPanels?.route ?? !zenMode }
    private var wantsTutor: Bool { tutorChoice ?? initialPanels?.tutor ?? false }

    var body: some View {
        GeometryReader { proxy in
            let preferred = draggedTutorWidth ?? (tutorWidth > 0 ? CGFloat(tutorWidth) : nil)
            let layout = StudyLayout(width: proxy.size.width, route: wantsRoute, tutor: wantsTutor, zen: zenMode,
                                     preferredTutorWidth: preferred)
            VStack(spacing: 0) {
                header(layout, width: proxy.size.width)
                Rectangle().fill(Theme.hairline).frame(height: 1)
                columns(layout)
            }
        }
        .frame(maxWidth: zenMode ? 1680 : .infinity)
        .frame(maxWidth: .infinity)
        .background(Theme.canvas)
        .onChange(of: current.map { TutorScope(courseID: course.id, lesson: $0) }) { _, scope in
            if practice?.scope != scope { practice = nil }
        }
        .onReceive(NotificationCenter.default.publisher(for: .practiceAssistantContext)) { note in
            guard let current,
                  note.userInfo?["courseID"] as? UUID == course.id,
                  note.userInfo?["lessonID"] as? UUID == current.id,
                  note.userInfo?["revision"] as? UUID == current.revision else { return }
            practice = (TutorScope(courseID: course.id, lesson: current),
                        note.userInfo?["context"] as? String ?? "",
                        note.userInfo?["questionID"] as? UUID)
        }
        .sheet(item: $outlineMode) { CourseOutlineSheet(store: store, draft: course, mode: $0) }
        .sheet(item: $revision) { RevisionSheet(store: store, ai: ai, course: course, scope: $0) }
        .sheet(item: $batch) { BatchSheet(store: store, ai: ai, course: course, scope: $0) }
    }

    // MARK: Header

    private func header(_ layout: StudyLayout, width: CGFloat) -> some View {
        HStack(spacing: Theme.Space.s) {
            Button { nav.open(course) } label: {
                Label { Text(verbatim: course.title) } icon: { Image(systemName: "chevron.backward") }
            }
            .buttonStyle(GhostButtonStyle(tint: Theme.inkSecondary))
            .help(L("nav.courseHome"))
            .accessibilityLabel(L("nav.courseHome"))
            .accessibilityIdentifier("nav.courseHome")
            .layoutPriority(-1)
            Spacer(minLength: Theme.Space.s)
            if course.targetLanguage == "ja" {
                Button { nav.destination = .daily(course.id) } label: {
                    Label(L("app.dailyJapanese"), systemImage: "character.book.closed")
                }
                .buttonStyle(.boSecondary)
            }
            StudyPanelToggle(title: L("lesson.panel.route"), symbol: "sidebar.leading", on: layout.showsRoute) {
                toggleRoute(layout, width: width)
            }
            StudyPanelToggle(title: L("lesson.panel.tutor"), symbol: "bubble.left.and.text.bubble.right",
                             on: layout.showsTutor) {
                tutorChoice = !layout.showsTutor
            }
            courseMenu
        }
        .padding(.horizontal, zenMode ? Theme.Space.xxl : Theme.Space.l)
        .padding(.vertical, Theme.Space.s + 2)
    }

    private var courseMenu: some View {
        Menu {
            Button(L("app.viewOutline")) { outlineMode = .viewing }
            Button(L("app.editOutline")) { outlineMode = .editing }
            Divider()
            Button(L("lesson.menu.prepareCourse")) {
                batch = BatchScope(id: course.id, title: course.title, lessons: course.lessons)
            }
        } label: {
            Image(systemName: "ellipsis.circle")
                .font(Theme.Fonts.body)
                .foregroundStyle(Theme.inkSecondary)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help(L("app.courseActions"))
        .accessibilityLabel(L("app.courseActions"))
    }

    private func toggleRoute(_ layout: StudyLayout, width: CGFloat) {
        if layout.showsRoute {
            routeChoice = false
            return
        }
        routeChoice = true
        // Asking for the route when only the tutor fits makes room by closing the tutor.
        if layout.showsTutor && layout.routeFitsWithoutTutor(width: width) { tutorChoice = false }
    }

    // MARK: Columns

    private func columns(_ layout: StudyLayout) -> some View {
        HStack(spacing: 0) {
            if layout.showsRoute {
                route.frame(width: layout.routeWidth)
                Rectangle().fill(Theme.hairline).frame(width: 1)
            }
            lessonColumn
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            if layout.showsTutor, let current {
                let scope = TutorScope(courseID: course.id, lesson: current)
                let context = practice.flatMap { $0.scope == scope ? $0 : nil }
                TutorResizeHandle(width: layout.tutorWidth, change: { draggedTutorWidth = $0 },
                                  finish: { tutorWidth = Double($0); draggedTutorWidth = nil })
                TutorPanel(store: store, course: course, lesson: current, ai: ai, exerciseContext: context?.text ?? "",
                           questionID: context?.questionID, settings: { nav.destination = .settings },
                           close: { tutorChoice = false })
                    .id(scope)
                    .frame(width: layout.tutorWidth)
            }
        }
        .frame(maxHeight: .infinity)
    }

    private var route: some View {
        StudyRoute(course: course, model: StudyRouteModel(course: course, store: store), currentID: current?.id,
                   openChapter: { openChapter($0) }, openLesson: { nav.study(course, $0) },
                   revise: { chapter, lesson in revision = RevisionScope(chapter: chapter, lesson: lesson) },
                   prepare: { chapter in
                       batch = BatchScope(id: chapter.id, title: chapter.title, lessons: chapter.lessons)
                   })
    }

    @ViewBuilder private var lessonColumn: some View {
        if let current {
            LessonReader(store: store, course: course, lesson: current, ai: ai, clock: clock, reviewID: nav.reviewID,
                         revise: { reviseLesson(current) }, settings: { nav.destination = .settings },
                         next: nextStep(after: current))
                .id(current.revision)
        } else {
            EmptyState(systemImage: "list.bullet.rectangle", title: L("lesson.empty.title"),
                       message: L("lesson.empty.message"), actionTitle: L("app.editOutline")) {
                outlineMode = .editing
            }
            .padding(Theme.Space.xxl)
        }
    }

    // MARK: Actions

    /// A chapter opens on its first unfinished lesson in route order.
    private func openChapter(_ chapter: Chapter) {
        let progress = CourseProgress(course: course, store: store)
        let ordered: [Lesson] = progress.adaptation.orderedLessons
        let unfinished: Lesson? = ordered.first { lesson in
            chapter.lessons.contains { $0.id == lesson.id } && !progress.completed(lesson)
        }
        nav.study(course, unfinished ?? chapter.lessons.first)
    }

    private func reviseLesson(_ lesson: Lesson) {
        if let chapter = course.chapters.first(where: { $0.lessons.contains { $0.id == lesson.id } }) {
            revision = RevisionScope(chapter: chapter, lesson: lesson)
        }
    }

    /// After the last question of a set: the next lesson of the chapter, or the course home at the chapter's end.
    private func nextStep(after lesson: Lesson) -> PracticeNextStep {
        let home = PracticeNextStep(title: L("practice.next.courseHome"), systemImage: "flag.checkered") {
            nav.open(course)
        }
        guard let chapter = course.chapters.first(where: { $0.lessons.contains { $0.id == lesson.id } }),
              let index = chapter.lessons.firstIndex(where: { $0.id == lesson.id }),
              index + 1 < chapter.lessons.count else { return home }
        let next: Lesson = chapter.lessons[index + 1]
        return PracticeNextStep(title: LF("practice.next.lesson", next.title), systemImage: "arrow.right") {
            nav.study(course, next)
        }
    }
}

/// A header control that shows or hides a side panel. It reads as selected while its panel is open.
struct StudyPanelToggle: View {
    let title: String
    let symbol: String
    let on: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
        }
        .buttonStyle(GhostButtonStyle(tint: on ? Theme.jade : Theme.inkSecondary))
        .background {
            RoundedRectangle(cornerRadius: Theme.Radius.chip, style: .continuous)
                .fill(on ? Theme.soft(Theme.jade) : Color.clear)
        }
        .help(title)
        .accessibilityLabel(title)
        .accessibilityValue(L(on ? "lesson.panel.shown" : "lesson.panel.hidden"))
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

@MainActor func generateMaterial(
    store: LearningStore, ai: AIService, course: Course, lesson: Lesson, reading: Bool,
    batchRunID: UUID? = nil, batchAttemptID: UUID? = nil, progress: @escaping AIGenerationProgress = { _ in }
) async throws {
    var details: [String: String]
    let profile = PracticeDifficultyProfile(store: store, course: course, points: lesson.points)
    if reading {
        let result = try await ai.lecture(course: course, lesson: lesson, profile: profile, progress: progress)
        try Task.checkCancellation()
        try store.saveLecture(result.value, course: course.id, lesson: lesson)
        details = result.metadata
    } else {
        let result = try await ai.exercises(course: course, lesson: lesson, profile: profile, progress: progress)
        try Task.checkCancellation()
        try store.saveQuestions(result.value, course: course.id, lesson: lesson)
        details = result.metadata
    }
    if !profile.isStandard { details["difficultyProfile"] = profile.cacheKey }
    details["batchRunID"] = batchRunID?.uuidString
    details["batchAttemptID"] = batchAttemptID?.uuidString
    try store.record(
        reading ? "generatedLecture" : "generatedExercises", course: course.id, lesson: lesson,
        details: details)
}

struct MarkdownReading: View {
    var text: String
    var body: some View {
        MarkdownView(text: text)
    }
}
