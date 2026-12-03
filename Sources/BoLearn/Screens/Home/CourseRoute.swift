import BoLearnCore
import SwiftUI

/// What the route's rows and menus ask the course home to do.
struct CourseRouteActions {
    let open: (Lesson) -> Void
    let reviseLesson: (Chapter, Lesson) -> Void
    let setKnown: (Lesson, Bool) -> Void
    let reviseChapter: (Chapter) -> Void
    let writeChapter: (Chapter) -> Void
}

/// The course as a route: chapters as milestones on one line, each with its outcome, progress and lessons.
struct CourseRoute: View {
    let chapters: [CourseChapterItem]
    let tint: Color
    let actions: CourseRouteActions

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.l) {
            SectionTitle(L("nav.route"), subtitle: subtitle)
            VStack(alignment: .leading, spacing: Theme.Space.l) {
                ForEach(chapters) { item in
                    CourseChapterView(item: item, tint: tint, actions: actions)
                }
            }
            .background(alignment: .topLeading) {
                Rectangle()
                    .fill(Theme.track)
                    .frame(width: 2)
                    .padding(.leading, CourseChapterView.railCenter - 1)
                    .padding(.vertical, Theme.Space.xl)
                    .accessibilityHidden(true)
            }
        }
    }

    private var subtitle: String {
        let lessons: Int = chapters.reduce(0) { $0 + $1.lessons.count }
        let parts: [String] = [LC("course.route.chapters", chapters.count), LC("course.route.lessons", lessons)]
        return parts.joined(separator: " · ")
    }
}

private struct CourseChapterView: View {
    static let railCenter: CGFloat = 15

    let item: CourseChapterItem
    let tint: Color
    let actions: CourseRouteActions

    var body: some View {
        HStack(alignment: .top, spacing: Theme.Space.m) {
            CourseMilestone(number: item.number, fraction: item.fraction, tint: tint)
                .padding(.top, Theme.Space.l + 2)
            VStack(alignment: .leading, spacing: Theme.Space.m) {
                header
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(item.lessons) { lesson in
                        CourseLessonRow(item: lesson, chapter: item.chapter, tint: tint, actions: actions)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .card(padding: Theme.Space.l)
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s) {
                Eyebrow(LF("nav.chapterNumber", item.number))
                Spacer(minLength: Theme.Space.s)
                Text(LF("course.fact.fraction", item.done, item.lessons.count))
                    .font(Theme.Fonts.caption.weight(.semibold).monospacedDigit())
                    .foregroundStyle(item.fraction >= 1 ? Theme.success : Theme.inkSecondary)
                    .accessibilityLabel(Text(LF("course.chapter.progress", item.done, item.lessons.count)))
                menu
            }
            Text(verbatim: item.chapter.title)
                .font(Theme.display(19, weight: .semibold, for: item.chapter.title))
                .foregroundStyle(Theme.ink)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            outcome
            MeterBar(value: item.fraction, tint: tint, height: 4)
                .padding(.top, Theme.Space.xs)
        }
        .padding(.horizontal, Theme.Space.s)
        .padding(.bottom, Theme.Space.xs)
    }

    @ViewBuilder private var outcome: some View {
        if let outcome = item.chapter.outcome, !outcome.isEmpty {
            Label {
                Text(verbatim: outcome)
                    .font(Theme.Fonts.callout)
                    .foregroundStyle(Theme.ink)
                    .fixedSize(horizontal: false, vertical: true)
            } icon: {
                Image(systemName: "flag.checkered").foregroundStyle(tint)
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel(Text(LF("course.chapter.outcome", outcome)))
        } else if !item.chapter.summary.isEmpty {
            Text(verbatim: item.chapter.summary)
                .font(Theme.Fonts.callout)
                .foregroundStyle(Theme.inkSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var menu: some View {
        Menu {
            Button(L("course.menu.reviseChapter")) { actions.reviseChapter(item.chapter) }
            Button(L("course.menu.writeChapter")) { actions.writeChapter(item.chapter) }
        } label: {
            Image(systemName: "ellipsis")
                .foregroundStyle(Theme.inkSecondary)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help(L("app.chapterActions"))
        .accessibilityLabel(L("app.chapterActions"))
    }
}

/// A chapter's node on the route line: its number, a check once every lesson is done, a partial ring in between.
private struct CourseMilestone: View {
    let number: Int
    let fraction: Double
    let tint: Color

    var body: some View {
        ZStack {
            Circle().fill(fraction >= 1 ? tint : Theme.surface)
            if fraction < 1 {
                ProgressRing(value: fraction, tint: tint, lineWidth: 2.5)
            }
            label
        }
        .frame(width: 30, height: 30)
        .accessibilityHidden(true)
    }

    @ViewBuilder private var label: some View {
        if fraction >= 1 {
            Image(systemName: "checkmark")
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(Theme.onAccent)
        } else {
            Text(verbatim: String(number))
                .font(Theme.Fonts.caption.weight(.bold).monospacedDigit())
                .foregroundStyle(fraction > 0 ? tint : Theme.inkSecondary)
        }
    }
}

private struct CourseLessonRow: View {
    let item: CourseLessonItem
    let chapter: Chapter
    let tint: Color
    let actions: CourseRouteActions
    @State private var hovering = false

    var body: some View {
        HStack(spacing: Theme.Space.s) {
            Button { actions.open(item.lesson) } label: {
                content
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: item.lesson.title))
            .accessibilityValue(Text(accessibilityValue))
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { actions.open(item.lesson) }
            menu
        }
        .padding(.horizontal, Theme.Space.s)
        .padding(.vertical, Theme.Space.s)
        .background(fill, in: RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous))
        .onHover { hovering = $0 }
        .contextMenu { menuItems }
    }

    private var fill: Color {
        if item.isNext { return Theme.soft(tint) }
        return hovering ? Theme.sunken : Color.clear
    }

    private var content: some View {
        HStack(alignment: .center, spacing: Theme.Space.m) {
            Image(systemName: item.state.symbol)
                .font(Theme.Fonts.body)
                .foregroundStyle(item.state.color(tint: tint))
                .frame(width: 18)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: item.lesson.title)
                    .font(item.isNext ? Theme.Fonts.bodyStrong : Theme.Fonts.body)
                    .foregroundStyle(item.state == .later ? Theme.inkSecondary : Theme.ink)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                detail
            }
            Spacer(minLength: Theme.Space.s)
            badges
        }
        .contentShape(Rectangle())
    }

    private var detail: some View {
        HStack(spacing: Theme.Space.s) {
            Text(item.state.title)
                .foregroundStyle(item.state.isDone ? Theme.success : Theme.inkSecondary)
            if item.minutes > 0 {
                Text(LC("today.minutes", item.minutes))
                    .monospacedDigit()
                    .foregroundStyle(Theme.inkTertiary)
            }
        }
        .font(Theme.Fonts.caption)
        .lineLimit(1)
    }

    private var badges: some View {
        HStack(spacing: Theme.Space.s) {
            if item.isNext {
                Pill(L("nav.upNext"), systemImage: "arrow.right", tint: tint, filled: true)
            }
            if let kind = item.lesson.kind, kind != .concept {
                Pill(kind.title, systemImage: kind == .lab ? "hammer" : "flag.checkered", tint: Theme.inkSecondary)
            }
            DifficultyDots(level: item.lesson.difficultyLevel)
        }
        .fixedSize()
    }

    private var accessibilityValue: String {
        var parts: [String] = [item.state.title]
        if item.isNext { parts.append(L("nav.upNext")) }
        if item.minutes > 0 { parts.append(LC("today.minutes", item.minutes)) }
        return parts.joined(separator: ", ")
    }

    private var menu: some View {
        Menu { menuItems } label: {
            Image(systemName: "ellipsis")
                .foregroundStyle(Theme.inkSecondary)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .opacity(hovering ? 1 : 0.0)
        .help(L("course.menu.lessonActions"))
        .accessibilityLabel(L("course.menu.lessonActions"))
    }

    @ViewBuilder private var menuItems: some View {
        Button(L("course.menu.reviseLesson")) { actions.reviseLesson(chapter, item.lesson) }
        if item.known {
            Button(L("course.menu.studyAgain")) { actions.setKnown(item.lesson, false) }
        } else {
            Button(L("course.menu.markKnown")) { actions.setKnown(item.lesson, true) }
        }
    }
}
