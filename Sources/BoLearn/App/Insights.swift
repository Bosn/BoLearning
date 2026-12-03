import AppKit
import Charts
import SwiftUI

/// Insights overview: today, the week, the streak and totals; the study rhythm; recent days by course; each course.
struct DashboardView: View {
    @ObservedObject var store: LearningStore
    var tabs: InsightsTabs? = nil

    var body: some View {
        let snapshot = InsightsSnapshot(overview: StudyOverview(store: store), store: store)
        PageScaffold(title: L("nav.insights"), subtitle: L("insights.subtitle")) {
            if let tabs { tabs }
        } content: {
            if store.courses.isEmpty {
                EmptyState(systemImage: "chart.bar", title: L("insights.empty.title"), message: L("insights.empty.message"))
            } else {
                InsightsTiles(snapshot: snapshot)
                InsightsRhythm(snapshot: snapshot)
                InsightsCourses(courses: snapshot.courses)
            }
        }
    }
}

private struct InsightsTiles: View {
    let snapshot: InsightsSnapshot

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .top, spacing: Theme.Space.m) {
                today.frame(minWidth: 168)
                week.frame(minWidth: 168)
                streak.frame(minWidth: 168)
                total.frame(minWidth: 168)
                due.frame(minWidth: 168)
            }
            .fixedSize(horizontal: false, vertical: true)
            VStack(spacing: Theme.Space.m) {
                HStack(alignment: .top, spacing: Theme.Space.m) { today; week; streak }
                    .fixedSize(horizontal: false, vertical: true)
                HStack(alignment: .top, spacing: Theme.Space.m) { total; due }
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var today: some View {
        let met: Bool = snapshot.todaySeconds >= Double(snapshot.goalMinutes * 60)
        let caption: String = met ? L("insights.tile.goalMet") : LF("insights.tile.goal", snapshot.goalMinutes)
        return StatTile(title: L("app.today"), value: Presentation.duration(snapshot.todaySeconds), caption: caption,
                        systemImage: met ? "checkmark.circle" : "sun.max")
    }

    private var week: some View {
        StatTile(title: L("app.thisWeek"), value: Presentation.duration(snapshot.weekSeconds),
                 caption: LC("insights.tile.weekDays", snapshot.weekStudyDays), systemImage: "calendar",
                 tint: Theme.courseTints[4])
    }

    private var streak: some View {
        StatTile(title: L("insights.tile.streak"), value: LC("insights.tile.days", snapshot.streak.current),
                 caption: LC("insights.tile.longest", snapshot.streak.longest), systemImage: "flame", tint: Theme.ember)
    }

    private var total: some View {
        StatTile(title: L("insights.tile.total"), value: Presentation.duration(snapshot.totalSeconds),
                 caption: LC("insights.tile.activeDays", snapshot.activeDays), systemImage: "clock",
                 tint: Theme.courseTints[1])
    }

    private var due: some View {
        StatTile(title: L("insights.tile.due"), value: String(snapshot.dueCount), caption: L("insights.tile.dueCaption"),
                 systemImage: "arrow.triangle.2.circlepath", tint: Theme.review)
    }
}

/// The study heat map beside the last 14 days by course; stacked when the window is narrow.
private struct InsightsRhythm: View {
    let snapshot: InsightsSnapshot

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.l) {
            SectionTitle(L("insights.rhythm.title"), subtitle: L("insights.rhythm.note"))
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .top, spacing: Theme.Space.l) {
                    heat.fixedSize()
                    recent.frame(minWidth: 380)
                }
                .fixedSize(horizontal: false, vertical: true)
                VStack(alignment: .leading, spacing: Theme.Space.l) {
                    heat
                    recent
                }
            }
        }
    }

    private var heat: some View {
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            Eyebrow(L("insights.heat.title"))
            StudyHeatMap(days: snapshot.heatDays, calendar: snapshot.calendar)
        }
        .frame(maxHeight: .infinity, alignment: .topLeading)
        .card(padding: Theme.Space.xl)
    }

    private var recent: some View {
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            Eyebrow(L("insights.recent.title"))
            RecentStudyBars(days: snapshot.recentDays, courses: snapshot.courses, goalMinutes: snapshot.goalMinutes)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .card(padding: Theme.Space.xl)
    }
}

private struct InsightsCourses: View {
    let courses: [CourseInsight]

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.l) {
            SectionTitle(L("insights.courses.title"), subtitle: L("insights.courses.note"))
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 340), spacing: Theme.Space.l, alignment: .top)],
                      alignment: .leading, spacing: Theme.Space.l) {
                ForEach(courses) { insight in
                    InsightsCourseCard(insight: insight)
                }
            }
        }
    }
}

/// A read-only copy of an outline that a revision replaced, with the material and answers it held.
struct ArchiveReader: View {
    @ObservedObject var store: LearningStore
    let archive: OutlineArchive
    @Environment(\.dismiss) var dismiss
    @Environment(\.outlineWindowSize) private var windowSize

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            Rectangle().fill(Theme.hairline).frame(height: 1)
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Space.m) {
                    ForEach(archive.course.lessons) { lesson in
                        ArchivedLessonView(store: store, course: archive.course, lesson: lesson)
                    }
                }
                .padding(Theme.Space.xl)
            }
        }
        .background(Theme.canvas)
        .frame(width: min(760, max(560, windowSize.width - 48)), height: min(720, max(460, windowSize.height - 48)))
    }

    private var header: some View {
        HStack(alignment: .top, spacing: Theme.Space.l) {
            IconBadge(systemImage: "archivebox", tint: Theme.inkSecondary, size: 40)
            VStack(alignment: .leading, spacing: Theme.Space.xs) {
                Eyebrow(L("app.archive"))
                Text(verbatim: archive.course.title)
                    .font(Theme.display(22, weight: .semibold, for: archive.course.title))
                    .foregroundStyle(Theme.ink)
                    .fixedSize(horizontal: false, vertical: true)
                Text(verbatim: archive.request)
                    .font(Theme.Fonts.callout)
                    .foregroundStyle(Theme.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                Text(Presentation.date(archive.date, time: true))
                    .font(Theme.Fonts.caption)
                    .foregroundStyle(Theme.inkTertiary)
            }
            Spacer(minLength: Theme.Space.m)
            Button(L("app.close")) { dismiss() }
                .buttonStyle(.boSecondary)
                .keyboardShortcut(.cancelAction)
        }
        .padding(Theme.Space.xl)
    }
}

private struct ArchivedLessonView: View {
    @ObservedObject var store: LearningStore
    let course: Course
    let lesson: Lesson
    @State private var expanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            Button {
                expanded.toggle()
            } label: {
                HStack(spacing: Theme.Space.s) {
                    Image(systemName: expanded ? "chevron.down" : "chevron.right")
                        .font(Theme.Fonts.caption.weight(.semibold))
                        .foregroundStyle(Theme.inkTertiary)
                        .frame(width: 14)
                    Text(verbatim: lesson.title)
                        .font(Theme.Fonts.bodyStrong)
                        .foregroundStyle(Theme.ink)
                        .multilineTextAlignment(.leading)
                    Spacer()
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityValue(Text(L(expanded ? "app.outlineExpanded" : "app.outlineCollapsed")))
            if expanded { ArchivedLessonContent(store: store, course: course, lesson: lesson) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(padding: Theme.Space.l)
    }
}

private struct ArchivedLessonContent: View {
    @ObservedObject var store: LearningStore
    let course: Course
    let lesson: Lesson

    var body: some View {
        let questions: [PracticeQuestion] = store.questions(course: course.id, lesson: lesson)
        let answers: [StudyEvent] = store.events.filter {
            $0.courseID == course.id && $0.lessonID == lesson.id && $0.revision == lesson.revision && $0.kind == "answer"
        }
        let byQuestion: [String: [StudyEvent]] = Dictionary(grouping: answers) { $0.details["questionID"] ?? "" }
        let archivedIDs: Set<String> = Set(questions.map { $0.id.uuidString })
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            if let text = store.lecture(course: course.id, lesson: lesson) {
                MarkdownView(text: text)
            }
            ForEach(questions) { question in
                ArchivedQuestionView(question: question, answers: byQuestion[question.id.uuidString] ?? [])
            }
            ForEach(answers.filter { !archivedIDs.contains($0.details["questionID"] ?? "") }) { answer in
                ArchivedAnswerView(answer: answer, question: nil)
            }
        }
    }
}

private struct ArchivedQuestionView: View {
    let question: PracticeQuestion
    let answers: [StudyEvent]

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.xs) {
            Text(verbatim: question.prompt).font(Theme.Fonts.bodyStrong).foregroundStyle(Theme.ink)
            Text(verbatim: question.explanation).font(Theme.Fonts.callout).foregroundStyle(Theme.inkSecondary)
            ForEach(answers) { answer in
                ArchivedAnswerView(answer: answer, question: question)
            }
        }
        .textSelection(.enabled)
        .padding(Theme.Space.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.sunken.opacity(0.6), in: RoundedRectangle(cornerRadius: Theme.Radius.well, style: .continuous))
    }
}

private struct ArchivedAnswerView: View {
    let answer: StudyEvent
    let question: PracticeQuestion?

    private var correct: Bool? { answer.details["correct"].flatMap(Bool.init) }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.xs) {
            HStack(spacing: Theme.Space.s) {
                if let correct {
                    Pill(L(correct ? "ex.correct" : "ex.incorrect"),
                         systemImage: correct ? "checkmark" : "arrow.uturn.backward",
                         tint: correct ? Theme.success : Theme.ember)
                } else {
                    Pill(L("ex.answer"), tint: Theme.inkSecondary)
                }
                Text(Presentation.date(answer.date, time: true))
                    .font(Theme.Fonts.caption)
                    .foregroundStyle(Theme.inkTertiary)
            }
            if let selected = selectedOptions {
                Text(LF("history.learnerAnswer", selected)).font(Theme.Fonts.callout).foregroundStyle(Theme.ink)
            }
            if let code = answer.details["code"], !code.isEmpty {
                DisclosureGroup(L("ex.code")) {
                    Text(verbatim: code).font(Theme.Fonts.code).textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .font(Theme.Fonts.callout)
            }
        }
    }

    private var selectedOptions: String? {
        guard let question, let indices = answer.details["selectedIndices"] else { return nil }
        let chosen: [String] = indices.split(separator: ",").compactMap { Int($0) }.compactMap { index in
            question.options.indices.contains(index) ? question.options[index] : nil
        }
        return chosen.isEmpty ? nil : chosen.joined(separator: " · ")
    }
}
