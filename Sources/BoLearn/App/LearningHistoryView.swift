import AppKit
import SwiftUI

/// Learning history as a study journal: courses, then chapters, then lessons, most recent first.
struct HistoryView: View {
    @ObservedObject var store: LearningStore
    var tabs: InsightsTabs? = nil
    @State private var selectedCourse: UUID?
    @State private var courses = [HistoryCourseSummary]()
    @State private var archives = [OutlineArchive]()
    @State private var archive: OutlineArchive?
    @State private var error: String?
    @State private var clear = false
    @State private var includeCleared = false
    @State private var managingAdjustments = false

    private var visibleCourses: [HistoryCourseSummary] {
        courses.filter { selectedCourse == nil || $0.id == selectedCourse }
    }

    var body: some View {
        PageScaffold(title: L("nav.insights"), subtitle: L("insights.history.subtitle")) {
            if let tabs { tabs }
        } content: {
            toolbar
            if visibleCourses.isEmpty {
                EmptyState(systemImage: "book.pages", title: L("history.empty"), message: L("history.emptyHelp"))
            } else {
                ForEach(visibleCourses) { course in
                    HistoryCourseSection(summary: course)
                }
            }
        }
        .onAppear { loadHistory(); loadArchives() }
        .onChange(of: store.events.last?.id) { _, _ in loadHistory() }
        .onChange(of: store.courses.map(\.snapshotGeneration)) { _, _ in
            if let selectedCourse, !store.courses.contains(where: { $0.id == selectedCourse }) {
                self.selectedCourse = nil
            }
            loadHistory()
            loadArchives()
        }
        .onChange(of: selectedCourse) { _, _ in loadArchives() }
        .onChange(of: includeCleared) { _, _ in loadHistory() }
        .sheet(item: $archive) { ArchiveReader(store: store, archive: $0).interactionSurface(.archive) }
        .sheet(isPresented: $managingAdjustments) {
            FeedbackManagementSheet(store: store, selectedCourseID: selectedCourse ?? store.courses.first?.id)
        }
        .confirmationDialog(L("app.clearConfirm"), isPresented: $clear) {
            Button(L("app.clearHistory"), role: .destructive) {
                do { try store.clearVisibleHistory() } catch { self.error = error.localizedDescription }
            }
        } message: { Text(L("app.clearHelp")) }
        .problem($error)
    }

    /// What to show on the left; what to do with it on the right.
    private var toolbar: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: Theme.Space.m) {
                filters
                Spacer(minLength: Theme.Space.m)
                actions
            }
            VStack(alignment: .leading, spacing: Theme.Space.m) {
                filters
                actions
            }
        }
    }

    private var filters: some View {
        HStack(spacing: Theme.Space.m) {
            Picker(L("app.courses"), selection: $selectedCourse) {
                Text(L("app.allCourses")).tag(nil as UUID?)
                ForEach(store.courses) { Text(verbatim: $0.title).tag(Optional($0.id)) }
            }
            .labelsHidden()
            .frame(maxWidth: 300)
            .accessibilityLabel(L("app.courses"))
            if store.events.contains(where: { $0.kind == "historyCleared" }) {
                Toggle(L("app.includeCleared"), isOn: $includeCleared)
                    .toggleStyle(.checkbox)
                    .fixedSize()
            }
        }
    }

    private var actions: some View {
        HStack(spacing: Theme.Space.s) {
            if !archives.isEmpty {
                Menu {
                    ForEach(archives.sorted { $0.date > $1.date }) { item in
                        Button {
                            archive = item
                        } label: {
                            Text(verbatim: item.course.title + " · " + Presentation.date(item.date, time: true))
                        }
                    }
                } label: { Label(L("insights.history.archives"), systemImage: "archivebox") }
                .menuStyle(.borderlessButton)
                .fixedSize()
            }
            Button {
                managingAdjustments = true
            } label: {
                Label(L("feedback.manage"), systemImage: "slider.horizontal.3")
            }
            .buttonStyle(.boSecondary)
            .disabled(store.courses.isEmpty)
            Menu {
                Button(L("app.export"), action: export)
                Button(L("app.clearHistory"), role: .destructive) { clear = true }
            } label: {
                Image(systemName: "ellipsis.circle")
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .help(L("insights.history.more"))
            .accessibilityLabel(L("insights.history.more"))
        }
    }

    private func export() {
        do {
            NSWorkspace.shared.activateFileViewerSelecting([try store.export(course: selectedCourse)])
        } catch { self.error = error.localizedDescription }
    }

    private func loadHistory() {
        do { courses = try HistorySummary.courses(in: store, includeCleared: includeCleared) }
        catch { courses = []; self.error = error.localizedDescription }
    }

    private func loadArchives() {
        do {
            archives = try store.courses.filter { selectedCourse == nil || $0.id == selectedCourse }.flatMap {
                try store.archives(course: $0.id)
            }
        } catch { self.error = error.localizedDescription }
    }
}

/// One course in the journal: its mark and title, what was studied, then its chapters.
private struct HistoryCourseSection: View {
    let summary: HistoryCourseSummary

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            HStack(alignment: .center, spacing: Theme.Space.m) {
                CourseMark(course: summary.course, size: 36)
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: summary.course.title)
                        .font(Theme.display(20, weight: .semibold, for: summary.course.title))
                        .foregroundStyle(Theme.ink)
                        .textSelection(.enabled)
                    Text(meta)
                        .font(Theme.Fonts.callout)
                        .foregroundStyle(Theme.inkSecondary)
                }
            }
            VStack(alignment: .leading, spacing: Theme.Space.m) {
                ForEach(summary.chapters) { chapter in
                    StudiedChapterView(chapter: chapter, tint: Theme.tint(for: summary.id))
                }
            }
            .padding(.leading, Theme.Space.xxl + Theme.Space.l)
        }
    }

    private var meta: String {
        var parts: [String] = []
        if summary.studiedLessons > 0 { parts.append(LC("history.lessonCount", summary.studiedLessons)) }
        if summary.seconds > 0 { parts.append(LF("history.duration", Presentation.duration(summary.seconds))) }
        parts.append(LF("history.lastStudied", Presentation.date(summary.lastStudied)))
        return parts.joined(separator: " · ")
    }
}

private struct StudiedChapterView: View {
    let chapter: HistoryChapterSummary
    let tint: Color
    @State private var expanded = true

    private var title: String {
        if let title = chapter.title, !title.isEmpty { return title }
        switch chapter.kind {
        case .chapter: return L("app.chapter")
        case .archived: return L("history.earlierStudy")
        case .dailyJapanese: return L("ex.daily")
        case .challenge: return L("history.challenges")
        }
    }

    private var symbol: String {
        switch chapter.kind {
        case .chapter: return "book"
        case .archived: return "archivebox"
        case .dailyJapanese: return "character.book.closed"
        case .challenge: return "flag.checkered"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            if expanded {
                ForEach(chapter.lessons) { lesson in
                    Rectangle().fill(Theme.hairline).frame(height: 1)
                    StudiedLessonView(lesson: lesson)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(padding: Theme.Space.l)
    }

    private var header: some View {
        Button {
            expanded.toggle()
        } label: {
            HStack(alignment: .center, spacing: Theme.Space.m) {
                IconBadge(systemImage: symbol, tint: tint, size: 28)
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: title)
                        .font(Theme.Fonts.title3)
                        .foregroundStyle(Theme.ink)
                        .multilineTextAlignment(.leading)
                    if let completion { Text(completion).font(Theme.Fonts.caption).foregroundStyle(Theme.inkSecondary) }
                }
                Spacer(minLength: Theme.Space.m)
                Text(LF("history.lastStudied", Presentation.date(chapter.lastStudied)))
                    .font(Theme.Fonts.caption)
                    .foregroundStyle(Theme.inkTertiary)
                Image(systemName: expanded ? "chevron.up" : "chevron.down")
                    .font(Theme.Fonts.caption.weight(.semibold))
                    .foregroundStyle(Theme.inkTertiary)
            }
            .padding(.bottom, expanded ? Theme.Space.m : 0)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: title))
        .accessibilityValue(Text(L(expanded ? "app.outlineExpanded" : "app.outlineCollapsed")))
    }

    private var completion: String? {
        guard let total = chapter.totalLessons, let completed = chapter.completedLessons else { return nil }
        let known: Int = chapter.knownOrMixedLessons ?? 0
        var parts: [String] = [LF("history.chapterCompletion", completed, total)]
        if known > 0 { parts.append(LC("history.chapterKnown", known)) }
        return parts.joined(separator: " · ")
    }
}

private struct StudiedLessonView: View {
    let lesson: HistoryLessonSummary

    private var title: String {
        if let title = lesson.title, !title.isEmpty { return title }
        switch lesson.kind {
        case .lesson: return L("history.earlierLesson")
        case .dailyJapanese: return L("history.dailyPractice")
        case .challenge: return L("history.challengePractice")
        }
    }

    private var state: (text: String, symbol: String, tint: Color) {
        if let level = lesson.masteredLevel { return (LF("history.verifiedLevel", levelName(level)), "rosette", Theme.ember) }
        switch lesson.status {
        case .earned: return (L("feedback.passed"), "checkmark.circle", Theme.success)
        case .known: return (L("feedback.known"), "checkmark.circle", Theme.inkSecondary)
        case .mixed: return (L("feedback.completedWithKnown"), "checkmark.circle", Theme.success)
        case .deferred: return (L("feedback.deferred"), "arrow.down.to.line", Theme.inkTertiary)
        case .inProgress:
            let key: String = lesson.openedOnly ? "history.opened"
                : (lesson.read && lesson.attempted == 0 ? "history.read" : "app.inProgress")
            return (L(key), "circle.lefthalf.filled", Theme.jade)
        }
    }

    var body: some View {
        let status = state
        VStack(alignment: .leading, spacing: Theme.Space.xs) {
            HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s) {
                Text(verbatim: title)
                    .font(Theme.Fonts.bodyStrong)
                    .foregroundStyle(Theme.ink)
                    .fixedSize(horizontal: false, vertical: true)
                if lesson.isArchived {
                    Pill(L("history.previousVersion"), systemImage: "archivebox", tint: Theme.inkSecondary)
                }
                Spacer(minLength: Theme.Space.m)
                Pill(status.text, systemImage: status.symbol, tint: status.tint)
            }
            details
        }
        .padding(.vertical, Theme.Space.m)
        .textSelection(.enabled)
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: 2) {
            if let required = lesson.required, required > 0 {
                line(LF("history.questionCounts", lesson.attempted, lesson.passed, required))
            } else if lesson.attempted > 0 {
                line(LF("history.attemptedAndPassed", lesson.attempted, lesson.passed))
            }
            if lesson.kind == .lesson && lesson.attempted > 0 {
                Label(L(lesson.read ? "history.read" : "history.readUnmarked"), systemImage: "book")
                    .font(Theme.Fonts.caption)
                    .foregroundStyle(Theme.inkSecondary)
            }
            if lesson.supplementalPassed > 0 { line(LC("history.extraPassed", lesson.supplementalPassed)) }
            if lesson.knownQuestions > 0 { line(LC("history.knownQuestions", lesson.knownQuestions)) }
            if lesson.reviewCount > 0 {
                Label(LC("history.reviewQuestions", lesson.reviewCount), systemImage: "arrow.counterclockwise.circle")
                    .font(Theme.Fonts.caption.weight(.semibold))
                    .foregroundStyle(Theme.ember)
            }
            Text(footer)
                .font(Theme.Fonts.caption)
                .foregroundStyle(Theme.inkTertiary)
        }
    }

    private func line(_ text: String) -> some View {
        Text(text).font(Theme.Fonts.callout).foregroundStyle(Theme.inkSecondary)
    }

    private var footer: String {
        var parts: [String] = []
        if lesson.seconds > 0 { parts.append(LF("history.duration", Presentation.duration(lesson.seconds))) }
        parts.append(LF("history.lastStudied", Presentation.date(lesson.lastStudied, time: true)))
        return parts.joined(separator: " · ")
    }
}
