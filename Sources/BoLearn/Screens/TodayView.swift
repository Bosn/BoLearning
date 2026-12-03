import BoLearnCore
import SwiftUI

/// Today: the one thing to do next, the day's plan built to fit the learner's time, and how the day is going.
struct TodayView: View {
    @ObservedObject var store: LearningStore
    @ObservedObject var ai: AIService
    @ObservedObject var nav: Navigation
    /// A fixed moment for snapshots; nil means now.
    var now: Date? = nil
    @Environment(\.zenMode) private var zenMode

    var body: some View {
        let moment: Date = now ?? .now
        GeometryReader { proxy in
            PageScaffold(title: Self.greeting(at: moment), subtitle: Self.dateLine(moment)) {
                if !store.courses.isEmpty {
                    Button { nav.creating = true } label: {
                        Label(L("app.newGoal"), systemImage: "plus")
                    }
                    .buttonStyle(.boSecondary)
                    .disabled(store.root == nil)
                }
            } content: {
                let wide: Bool = HomeLayout.isWide(window: proxy.size.width, zenMode: zenMode)
                if store.courses.isEmpty {
                    TodayWelcome(configured: ai.isConfigured, wide: wide, create: { newGoal($0) }) {
                        nav.destination = .settings
                    }
                } else {
                    TodayContent(store: store, nav: nav, configured: ai.isConfigured, now: moment, wide: wide)
                }
            }
        }
        .interactionSurface(.home)
    }

    private func newGoal(_ draft: String) {
        nav.goalDraft = draft
        nav.creating = true
    }

    static func greeting(at date: Date, calendar: Calendar = .current) -> String {
        let hour: Int = calendar.component(.hour, from: date)
        if (5..<12).contains(hour) { return L("today.greeting.morning") }
        if (12..<18).contains(hour) { return L("today.greeting.afternoon") }
        return L("today.greeting.evening")
    }

    static func dateLine(_ date: Date) -> String {
        date.formatted(Date.FormatStyle().weekday(.wide).month(.wide).day().locale(Presentation.locale))
    }
}

/// Today for a learner with courses. Everything shown is derived once, here, from one `StudyOverview`.
private struct TodayContent: View {
    @ObservedObject var store: LearningStore
    @ObservedObject var nav: Navigation
    let configured: Bool
    let now: Date
    let wide: Bool

    var body: some View {
        let overview = StudyOverview(store: store, now: now)
        let steps: [TodayStep] = TodayStep.steps(overview)
        VStack(alignment: .leading, spacing: Theme.Space.xxl) {
            HomeColumns(wide: wide, sideWidth: 280) {
                main(overview, steps: steps)
            } side: {
                side(overview)
            }
            let glance: [TodayGlanceItem] = TodayGlanceItem.items(store: store, overview: overview)
            if !glance.isEmpty {
                TodayGlance(items: glance, open: { nav.open($0) }) {
                    nav.destination = .library
                }
            }
        }
    }

    private func main(_ overview: StudyOverview, steps: [TodayStep]) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.xxl) {
            if let first = steps.first {
                hero(first, plan: overview.plan)
                TodayPlanList(steps: steps, plan: overview.plan, start: { start($0) }) {
                    nav.destination = .settings
                }
            } else {
                TodayCaughtUp(pausedCourses: overview.courses.filter { $0.status == .paused }.count,
                              openMap: { nav.destination = .tree }, newGoal: { nav.creating = true })
            }
        }
    }

    private func hero(_ step: TodayStep, plan: DailyPlan) -> some View {
        let tone = TodayTone(plan)
        let left: Int = tone == .normal ? max(0, plan.budgetMinutes - plan.studiedMinutes) : 0
        var openCourse: (() -> Void)? = nil
        if case .lesson(let course, _) = step.target {
            openCourse = { nav.open(course) }
        }
        return TodayHero(step: step, tone: tone, minutesLeft: left, wide: wide, start: { start(step) },
                         openCourse: openCourse)
    }

    private func side(_ overview: StudyOverview) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.l) {
            TodayFocusCard(studiedMinutes: overview.plan.studiedMinutes, budget: overview.plan.budgetMinutes,
                           streak: overview.streak, week: TodayWeekDay.week(overview))
            TodayDoneCard(log: TodayLog.build(store: store, overview: overview))
            if !configured {
                TodayModelNote { nav.destination = .settings }
            }
        }
    }

    private func start(_ step: TodayStep) {
        switch step.target {
        case .review: nav.destination = .review
        case .daily(let id): nav.destination = .daily(id)
        case .lesson(let course, let lesson): nav.study(course, lesson)
        }
    }
}
