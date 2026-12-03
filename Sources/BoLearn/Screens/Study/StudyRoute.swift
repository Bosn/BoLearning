import SwiftUI

/// Where one lesson stands on the route, as the route column shows it.
enum RouteLessonState: Equatable {
    case notStarted, started, complete, completeWithSkips, known, deferred

    var symbol: String {
        switch self {
        case .notStarted: return "circle"
        case .started: return "circle.lefthalf.filled"
        case .complete: return "checkmark.circle.fill"
        case .completeWithSkips: return "checkmark.circle"
        case .known: return "forward.circle"
        case .deferred: return "clock"
        }
    }

    var tint: Color {
        switch self {
        case .notStarted: return Theme.inkTertiary
        case .started: return Theme.jade
        case .complete, .completeWithSkips: return Theme.success
        case .known, .deferred: return Theme.inkSecondary
        }
    }

    var label: String {
        switch self {
        case .notStarted: return L("lesson.route.notStarted")
        case .started: return L("lesson.route.started")
        case .complete: return L("feedback.passed")
        case .completeWithSkips: return L("feedback.completedWithKnown")
        case .known: return L("feedback.known")
        case .deferred: return L("feedback.deferred")
        }
    }

    /// Known and deferred lessons say so in words beside the title; the others rely on the icon and the help text.
    var showsCaption: Bool { self == .known || self == .deferred }
}

/// The state of every lesson of a course, worked out once per update of the workspace.
@MainActor
struct StudyRouteModel {
    private let states: [UUID: RouteLessonState]

    init(course: Course, store: LearningStore) {
        let progress = CourseProgress(course: course, store: store)
        let adaptation: CourseAdaptation = progress.adaptation
        var touched: Set<UUID> = []
        for event in progress.events where ["read", "answer", "studyTime"].contains(event.kind) {
            if event.lessonID != nil, let revision = event.revision { touched.insert(revision) }
        }
        var result: [UUID: RouteLessonState] = [:]
        for lesson in course.lessons {
            let required: [PracticeQuestion] = store.questions(course: course.id, lesson: lesson)
            let passed: Set<String> = progress.passedQuestions(lesson)
            let complete: Bool = CourseProgress.isComplete(lesson, required: required, passed: passed, route: adaptation)
            let started: Bool = touched.contains(lesson.revision)
            result[lesson.id] = Self.state(lesson, adaptation: adaptation, complete: complete, started: started,
                                           progress: progress)
        }
        states = result
    }

    func state(_ lesson: Lesson) -> RouteLessonState { states[lesson.id] ?? .notStarted }

    private static func state(_ lesson: Lesson, adaptation: CourseAdaptation, complete: Bool, started: Bool,
                              progress: CourseProgress) -> RouteLessonState {
        if adaptation.isKnown(lesson) { return .known }
        if adaptation.isDeferred(lesson) && !complete { return .deferred }
        if complete {
            return progress.completionLabelKey(lesson) == "feedback.passed" ? .complete : .completeWithSkips
        }
        return started ? .started : .notStarted
    }
}

/// The left column of the study workspace: the chapters and lessons of the course with their state.
struct StudyRoute: View {
    let course: Course
    let model: StudyRouteModel
    let currentID: UUID?
    let openChapter: (Chapter) -> Void
    let openLesson: (Lesson) -> Void
    let revise: (Chapter, Lesson?) -> Void
    let prepare: (Chapter) -> Void

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Space.xl) {
                    ForEach(Array(course.chapters.enumerated()), id: \.element.id) { item in
                        chapter(item.element, number: item.offset + 1)
                    }
                }
                .padding(.horizontal, Theme.Space.m)
                .padding(.vertical, Theme.Space.l)
            }
            .scrollIndicators(.automatic)
            .onAppear {
                if let currentID { proxy.scrollTo(currentID, anchor: .center) }
            }
        }
        .background(Theme.sunken.opacity(0.4))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L("lesson.panel.route"))
    }

    private func chapter(_ chapter: Chapter, number: Int) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            RouteChapterHeader(chapter: chapter, number: number, done: doneCount(chapter),
                               open: { openChapter(chapter) }, revise: { revise(chapter, nil) },
                               prepare: { prepare(chapter) })
            ForEach(chapter.lessons) { lesson in
                RouteLessonRow(lesson: lesson, state: model.state(lesson), current: lesson.id == currentID) {
                    openLesson(lesson)
                }
                .id(lesson.id)
                .contextMenu {
                    Button(L("lesson.menu.revise")) { revise(chapter, lesson) }
                }
            }
        }
    }

    private func doneCount(_ chapter: Chapter) -> Int {
        var count: Int = 0
        for lesson in chapter.lessons {
            let state: RouteLessonState = model.state(lesson)
            if state == .complete || state == .completeWithSkips || state == .known { count += 1 }
        }
        return count
    }
}

private struct RouteChapterHeader: View {
    let chapter: Chapter
    let number: Int
    let done: Int
    let open: () -> Void
    let revise: () -> Void
    let prepare: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: Theme.Space.xs) {
            Button(action: open) {
                VStack(alignment: .leading, spacing: 2) {
                    Eyebrow(LF("lesson.route.chapter", number, done, chapter.lessons.count))
                    Text(verbatim: chapter.title)
                        .font(Theme.Fonts.bodyStrong)
                        .foregroundStyle(Theme.ink)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(L("lesson.route.openChapter"))
            menu
        }
        .padding(.horizontal, Theme.Space.s)
        .padding(.bottom, Theme.Space.xs)
    }

    private var menu: some View {
        Menu {
            Button(L("lesson.route.reviseChapter"), action: revise)
            Button(L("lesson.route.prepareChapter"), action: prepare)
        } label: {
            Image(systemName: "ellipsis")
                .font(Theme.Fonts.caption.weight(.semibold))
                .foregroundStyle(Theme.inkSecondary)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .accessibilityLabel(L("app.chapterActions"))
    }
}

private struct RouteLessonRow: View {
    let lesson: Lesson
    let state: RouteLessonState
    let current: Bool
    let action: () -> Void
    @State private var hovering = false

    private var fill: Color {
        if current { return Theme.soft(Theme.jade) }
        return hovering ? Theme.hairline : Color.clear
    }

    var body: some View {
        Button(action: action) {
            HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s) {
                Image(systemName: state.symbol)
                    .font(Theme.Fonts.caption.weight(.semibold))
                    .foregroundStyle(state.tint)
                    .frame(width: 14)
                VStack(alignment: .leading, spacing: 1) {
                    Text(verbatim: lesson.title)
                        .font(current ? Theme.Fonts.callout.weight(.semibold) : Theme.Fonts.callout)
                        .foregroundStyle(current ? Theme.ink : Theme.inkSecondary)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                    if state.showsCaption {
                        Text(state.label)
                            .font(Theme.Fonts.caption)
                            .foregroundStyle(Theme.inkTertiary)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, Theme.Space.s)
            .padding(.vertical, 6)
            .background(fill, in: RoundedRectangle(cornerRadius: Theme.Radius.chip, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(state.label)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: lesson.title))
        .accessibilityValue(state.label)
        .accessibilityAddTraits(current ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction { action() }
    }
}
