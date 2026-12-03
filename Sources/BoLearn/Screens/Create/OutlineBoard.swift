import BoLearnCore
import SwiftUI

/// An outline to judge and change: the route (or its editor) beside a rail with the numbers, the structure check,
/// any tools the caller adds, and the reasons behind the route. Wide windows get two columns; narrow ones one.
struct OutlineBoard<Tools: View>: View {
    @Binding var course: Course
    let editing: Bool
    let locked: Bool
    let settings: PlanSettings
    let eyebrow: String
    @Binding var collapsed: Set<UUID>
    var onFix: (() -> Void)?
    var fixDisabled = false
    /// While a request runs, its progress leads the rail so it stays in view.
    var toolsFirst = false
    private let tools: Tools
    @Environment(\.outlineWindowSize) private var windowSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(course: Binding<Course>, editing: Bool, locked: Bool, settings: PlanSettings, eyebrow: String,
         collapsed: Binding<Set<UUID>>, onFix: (() -> Void)? = nil, fixDisabled: Bool = false,
         toolsFirst: Bool = false, @ViewBuilder tools: () -> Tools) {
        _course = course
        self.editing = editing
        self.locked = locked
        self.settings = settings
        self.eyebrow = eyebrow
        _collapsed = collapsed
        self.onFix = onFix
        self.fixDisabled = fixDisabled
        self.toolsFirst = toolsFirst
        self.tools = tools()
    }

    private var wide: Bool { windowSize.width >= 1100 }

    var body: some View {
        let findings: [LintFinding] = course.lintFindings
        ScrollViewReader { proxy in
            ScrollView {
                CreatePage {
                    if wide {
                        HStack(alignment: .top, spacing: Theme.Space.xl) {
                            main.frame(maxWidth: .infinity, alignment: .leading)
                            rail(findings, proxy).frame(width: 360)
                        }
                    } else {
                        VStack(alignment: .leading, spacing: Theme.Space.xl) {
                            heading
                            judge(findings, proxy)
                            form
                            context
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder private var heading: some View {
        if !editing {
            OutlineHeading(course: course, eyebrow: eyebrow)
        }
    }

    private var form: some View {
        OutlineForm(course: $course, editable: editing, collapsed: $collapsed)
            .disabled(locked && editing)
    }

    private var main: some View {
        VStack(alignment: .leading, spacing: Theme.Space.xl) {
            heading
            form
        }
    }

    private func rail(_ findings: [LintFinding], _ proxy: ScrollViewProxy) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.l) {
            judge(findings, proxy)
            context
        }
    }

    private func judge(_ findings: [LintFinding], _ proxy: ScrollViewProxy) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.l) {
            if toolsFirst { tools }
            OutlineGlance(course: course, settings: settings)
            OutlineCheck(course: course, findings: findings, onLocate: { locate($0, proxy) }, onFix: onFix,
                         fixDisabled: fixDisabled || locked)
            if !toolsFirst { tools }
        }
    }

    @ViewBuilder private var context: some View {
        if !editing {
            if let rationale = course.rationale, !rationale.isEmpty {
                OutlineRationale(rationale: rationale)
            }
            if !course.criteria.isEmpty {
                OutlineCriteria(criteria: course.criteria)
            }
            if !course.branches.isEmpty {
                OutlineSkills(branches: course.branches)
            }
        }
    }

    private func locate(_ id: UUID, _ proxy: ScrollViewProxy) {
        let chapter: Chapter? = course.chapters.first { $0.id == id || $0.lessons.contains { $0.id == id } }
        if let chapter { collapsed.remove(chapter.id) }
        collapsed.remove(id)
        withAnimation(Theme.change(reduceMotion)) {
            proxy.scrollTo(id, anchor: .top)
        }
    }
}

extension OutlineBoard where Tools == EmptyView {
    init(course: Binding<Course>, editing: Bool, locked: Bool, settings: PlanSettings, eyebrow: String,
         collapsed: Binding<Set<UUID>>) {
        self.init(course: course, editing: editing, locked: locked, settings: settings, eyebrow: eyebrow,
                  collapsed: collapsed) { EmptyView() }
    }
}

/// The course's name, what it leads to and the goal it came from.
struct OutlineHeading: View {
    let course: Course
    let eyebrow: String

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s + 2) {
            Eyebrow(eyebrow, tint: Theme.jade)
            Text(verbatim: course.title)
                .font(Theme.display(30, weight: .bold, for: course.title))
                .foregroundStyle(Theme.ink)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            if let summary = course.summary, !summary.isEmpty {
                Text(verbatim: summary)
                    .font(Theme.Fonts.reading)
                    .foregroundStyle(Theme.inkSecondary)
                    .lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if !course.goal.isEmpty {
                Text(LF("creator.review.fromGoal", course.goal))
                    .font(Theme.Fonts.caption)
                    .foregroundStyle(Theme.inkTertiary)
                    .lineLimit(2)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
