import AppKit
import BoLearnCore
import SwiftUI

/// A course's home: the whole route first, and one button that continues it.
struct CourseHomeView: View {
    @ObservedObject var store: LearningStore
    @ObservedObject var ai: AIService
    @ObservedObject var nav: Navigation
    @ObservedObject var clock: StudyClock
    let course: Course
    /// A fixed moment for snapshots; nil means now.
    var now: Date? = nil
    @Environment(\.zenMode) private var zenMode
    @State private var sheet: CourseHomeSheet?
    @State private var error: String?

    var body: some View {
        GeometryReader { proxy in
            ScrollView {
                page(wide: HomeLayout.isWide(window: proxy.size.width, zenMode: zenMode))
                    .frame(maxWidth: zenMode ? Theme.Layout.zenPageWidth : Theme.Layout.pageWidth, alignment: .leading)
                    .padding(.horizontal, Theme.Layout.pageMargin)
                    .padding(.top, Theme.Space.xl)
                    .padding(.bottom, Theme.Space.xxxl)
                    .frame(maxWidth: .infinity)
            }
        }
        .background(Theme.canvas)
        .sheet(item: $sheet) { sheetView($0) }
        .problem($error)
        .interactionSurface(.courseHome)
    }

    private func page(wide: Bool) -> some View {
        let moment: Date = now ?? .now
        let overview = StudyOverview(store: store, now: moment)
        let model = CourseHomeModel(course: course, store: store, overview: overview)
        return VStack(alignment: .leading, spacing: Theme.Space.xl) {
            CourseHomeBar(course: course, back: { nav.destination = .library }, choose: { perform($0) })
            CourseHero(model: model, wide: wide, act: { act(model.action) }, daily: dailyAction)
            HomeColumns(wide: wide, sideWidth: 300) {
                CourseRoute(chapters: model.chapters, tint: Theme.tint(for: course.id), actions: routeActions)
            } side: {
                CourseAside(model: model, now: moment, setStatus: { setStatus($0) }, setTarget: { setTarget($0) }) {
                    sheet = .challenge($0)
                }
            }
        }
    }

    private var dailyAction: (() -> Void)? {
        guard course.targetLanguage == "ja" else { return nil }
        return { nav.destination = .daily(course.id) }
    }

    private var routeActions: CourseRouteActions {
        CourseRouteActions(
            open: { nav.study(course, $0) },
            reviseLesson: { chapter, lesson in sheet = .revision(RevisionScope(chapter: chapter, lesson: lesson)) },
            setKnown: { setKnown($0, $1) },
            reviseChapter: { sheet = .revision(RevisionScope(chapter: $0, lesson: nil)) },
            writeChapter: { sheet = .batch(BatchScope(id: $0.id, title: $0.title, lessons: $0.lessons)) })
    }

    // MARK: Actions

    private func act(_ action: CourseHomeAction) {
        switch action {
        case .resume(let lesson), .start(let lesson), .next(let lesson):
            nav.study(course, lesson)
        case .review(let item):
            if let item {
                nav.study(course, item.lesson, review: item.question.id)
            } else {
                nav.destination = .review
            }
        }
    }

    private func perform(_ choice: CourseHomeMenuChoice) {
        switch choice {
        case .viewOutline: sheet = .outline(.viewing)
        case .editOutline: sheet = .outline(.editing)
        case .writeAll: sheet = .batch(BatchScope(id: course.id, title: course.title, lessons: course.lessons))
        case .daily: nav.destination = .daily(course.id)
        case .export: export()
        }
    }

    private func setStatus(_ status: CourseStatus) {
        var plan: CoursePlan = store.coursePlan(course.id)
        plan.status = status
        save(plan)
    }

    private func setTarget(_ date: Date?) {
        var plan: CoursePlan = store.coursePlan(course.id)
        plan.targetDate = date
        save(plan)
    }

    private func save(_ plan: CoursePlan) {
        do { try store.setCoursePlan(plan, for: course.id) } catch { self.error = error.localizedDescription }
    }

    private func setKnown(_ lesson: Lesson, _ known: Bool) {
        do { try store.declareKnown(lesson, in: course, known: known) } catch { self.error = error.localizedDescription }
    }

    private func export() {
        do {
            let folder: URL = try store.export(course: course.id)
            NSWorkspace.shared.activateFileViewerSelecting([folder])
        } catch {
            self.error = error.localizedDescription
        }
    }

    @ViewBuilder private func sheetView(_ sheet: CourseHomeSheet) -> some View {
        switch sheet {
        case .outline(let mode):
            CourseOutlineSheet(store: store, draft: course, mode: mode)
        case .revision(let scope):
            RevisionSheet(store: store, ai: ai, course: course, scope: scope)
        case .batch(let scope):
            BatchSheet(store: store, ai: ai, course: course, scope: scope)
        case .challenge(let branch):
            ChallengeSheet(clock: clock, store: store, ai: ai, course: course, branch: branch)
        }
    }
}

/// The sheets the course home presents. Their own builders own their contents.
enum CourseHomeSheet: Identifiable {
    case outline(CourseOutlineMode)
    case revision(RevisionScope)
    case batch(BatchScope)
    case challenge(SkillBranch)

    var id: String {
        switch self {
        case .outline(let mode): return mode == .editing ? "outline-edit" : "outline-view"
        case .revision(let scope): return "revision-" + scope.id.uuidString
        case .batch(let scope): return "batch-" + scope.id.uuidString
        case .challenge(let branch): return "challenge-" + branch.id.uuidString
        }
    }
}

enum CourseHomeMenuChoice {
    case viewOutline, editOutline, writeAll, daily, export
}

/// The way back to Courses and the course's menu.
private struct CourseHomeBar: View {
    let course: Course
    let back: () -> Void
    let choose: (CourseHomeMenuChoice) -> Void

    var body: some View {
        HStack {
            Button(action: back) {
                Label(L("nav.courses"), systemImage: "chevron.backward")
            }
            .buttonStyle(.boGhost)
            .padding(.leading, -(Theme.Space.s + 2))
            .accessibilityIdentifier("nav.courses")
            Spacer()
            menu
        }
    }

    private var menu: some View {
        Menu {
            Button(L("app.viewOutline")) { choose(.viewOutline) }
            Button(L("app.editOutline")) { choose(.editOutline) }
            Button(L("course.menu.writeAll")) { choose(.writeAll) }
            if course.targetLanguage == "ja" {
                Button(L("app.dailyJapanese")) { choose(.daily) }
            }
            Divider()
            Button(L("app.export")) { choose(.export) }
        } label: {
            Label(L("course.menu.title"), systemImage: "ellipsis.circle")
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .help(L("app.courseActions"))
        .accessibilityLabel(L("app.courseActions"))
    }
}
