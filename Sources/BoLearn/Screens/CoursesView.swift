import AppKit
import BoLearnCore
import SwiftUI

/// Courses: what the learner is studying and how far along each course is.
struct CoursesView: View {
    @ObservedObject var store: LearningStore
    @ObservedObject var nav: Navigation
    /// A fixed moment for snapshots; nil means now.
    var now: Date? = nil
    @State private var filter: CoursesFilter = .all
    @State private var error: String?

    var body: some View {
        let overview = StudyOverview(store: store, now: now ?? .now)
        let entries: [CourseEntry] = CourseEntry.entries(store: store, overview: overview)
        PageScaffold(title: L("nav.courses"), subtitle: subtitle(entries)) {
            if !entries.isEmpty {
                Button { nav.creating = true } label: {
                    Label(L("app.newGoal"), systemImage: "plus")
                }
                .buttonStyle(.boPrimary)
                .disabled(store.root == nil)
            }
        } content: {
            if entries.isEmpty {
                EmptyState(systemImage: "books.vertical", title: L("courses.empty.title"),
                           message: L("courses.empty.message"), actionTitle: L("app.newGoal")) { nav.creating = true }
            } else {
                VStack(alignment: .leading, spacing: Theme.Space.l) {
                    CoursesFilterBar(entries: entries, selection: $filter)
                    grid(entries.filter { filter.includes($0) })
                }
            }
        }
        .interactionSurface(.library)
        .problem($error)
    }

    private func subtitle(_ entries: [CourseEntry]) -> String? {
        guard !entries.isEmpty else { return nil }
        return LC("nav.coursesCount", entries.count)
    }

    @ViewBuilder private func grid(_ shown: [CourseEntry]) -> some View {
        if shown.isEmpty {
            Text(L("courses.filter.empty"))
                .font(Theme.Fonts.body)
                .foregroundStyle(Theme.inkSecondary)
                .frame(maxWidth: .infinity, minHeight: 160)
        } else {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 290), spacing: Theme.Space.l)], alignment: .leading,
                      spacing: Theme.Space.l) {
                ForEach(shown) { entry in
                    CourseCard(entry: entry, open: { nav.open(entry.course) },
                               setStatus: { setStatus($0, for: entry.course) }, export: { export(entry.course) })
                }
            }
        }
    }

    private func setStatus(_ status: CourseStatus, for course: Course) {
        var plan: CoursePlan = store.coursePlan(course.id)
        plan.status = status
        do { try store.setCoursePlan(plan, for: course.id) } catch { self.error = error.localizedDescription }
    }

    private func export(_ course: Course) {
        do {
            let folder: URL = try store.export(course: course.id)
            NSWorkspace.shared.activateFileViewerSelecting([folder])
        } catch {
            self.error = error.localizedDescription
        }
    }
}

/// Which courses the Courses page shows.
enum CoursesFilter: Hashable, CaseIterable {
    case all, active, maintenance, paused, completed

    var group: CourseGroup? {
        switch self {
        case .all: return nil
        case .active: return .active
        case .maintenance: return .maintenance
        case .paused: return .paused
        case .completed: return .completed
        }
    }

    var title: String { group?.title ?? L("courses.filter.all") }

    func includes(_ entry: CourseEntry) -> Bool {
        guard let group else { return true }
        return entry.group == group
    }
}

private struct CoursesFilterBar: View {
    let entries: [CourseEntry]
    @Binding var selection: CoursesFilter

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: Theme.Space.s) {
                ForEach(CoursesFilter.allCases, id: \.self) { filter in
                    chip(filter, count: entries.filter { filter.includes($0) }.count)
                }
            }
            .padding(.vertical, 2)
        }
    }

    private func chip(_ filter: CoursesFilter, count: Int) -> some View {
        Button { selection = filter } label: {
            HStack(spacing: Theme.Space.s - 2) {
                Text(filter.title)
                Text(verbatim: String(count))
                    .monospacedDigit()
                    .opacity(0.6)
            }
        }
        .buttonStyle(.boChip(selected: selection == filter))
        .accessibilityLabel(Text(filter.title))
        .accessibilityValue(Text(LC("courses.filter.count", count)))
    }
}
