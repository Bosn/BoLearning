import BoLearnCore
import SwiftUI

/// Every shared component in realistic use, and a sample lesson that exercises every block kind. A living reference
/// for building screens; the design snapshot tests render it section by section.
struct DesignGallery: View {
    var sections: [DesignGallerySection] = DesignGallerySection.allCases

    var body: some View {
        PageScaffold(title: L("design.gallery.title"), subtitle: L("design.gallery.subtitle")) {
            Button(L("design.gallery.plan")) {}
                .buttonStyle(.boSecondary)
            Button {
            } label: {
                Label(L("design.gallery.newGoal"), systemImage: "plus")
            }
            .buttonStyle(.boPrimary)
        } content: {
            ForEach(sections) { section in
                DesignGallerySectionView(section: section)
            }
        }
    }
}

enum DesignGallerySection: String, CaseIterable, Identifiable {
    case surfaces, controls, measures, states, reading, reference, checks

    var id: String { rawValue }
}

struct DesignGallerySectionView: View {
    let section: DesignGallerySection

    var body: some View {
        switch section {
        case .surfaces: GallerySurfaces()
        case .controls: GalleryControls()
        case .measures: GalleryMeasures()
        case .states: GalleryStates()
        case .reading: GalleryLesson(part: .reading)
        case .reference: GalleryLesson(part: .reference)
        case .checks: GalleryChecks()
        }
    }
}

// MARK: - Shared pieces

/// A labelled row in the gallery: the component's name on the left, examples on the right.
private struct Specimen<Content: View>: View {
    let name: String
    @ViewBuilder let content: () -> Content

    var body: some View {
        HStack(alignment: .center, spacing: Theme.Space.l) {
            Text(verbatim: name)
                .font(Theme.Fonts.caption.monospaced())
                .foregroundStyle(Theme.inkTertiary)
                .frame(width: 168, alignment: .leading)
            HStack(alignment: .center, spacing: Theme.Space.m) { content() }
            Spacer(minLength: 0)
        }
    }
}

private struct Hairline: View {
    var body: some View {
        Rectangle().fill(Theme.hairline).frame(height: 1)
    }
}

// MARK: - Surfaces

private struct GallerySurfaces: View {
    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.l) {
            SectionTitle(L("design.gallery.surfaces"), subtitle: L("design.gallery.surfacesNote"))
            HStack(alignment: .top, spacing: Theme.Space.l) {
                GalleryHeroCard()
                    .frame(maxWidth: .infinity)
                GalleryCourseCard()
                    .frame(width: 300)
            }
        }
    }
}

private struct GalleryHeroCard: View {
    var body: some View {
        HStack(alignment: .top, spacing: Theme.Space.xl) {
            VStack(alignment: .leading, spacing: Theme.Space.m) {
                Eyebrow(L("design.gallery.upNext"), tint: Theme.jade)
                Text(L("design.gallery.lessonTitle"))
                    .font(Theme.Fonts.title1)
                    .foregroundStyle(Theme.ink)
                    .fixedSize(horizontal: false, vertical: true)
                Text(L("design.gallery.reason"))
                    .font(Theme.Fonts.body)
                    .foregroundStyle(Theme.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                pills
                actions
            }
            Spacer(minLength: 0)
            ProgressRing(value: 0.4, lineWidth: 7) {
                ringLabel
            }
            .frame(width: 84, height: 84)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(padding: Theme.Space.xl, tint: Theme.jade)
    }

    private var pills: some View {
        HStack(spacing: Theme.Space.s) {
            Pill(LF("design.gallery.minutes", 18), systemImage: "clock", tint: Theme.inkSecondary)
            Pill(L("design.gallery.essential"), systemImage: "star.fill", tint: Theme.ember)
            DifficultyDots(level: 3)
        }
    }

    private var actions: some View {
        HStack(spacing: Theme.Space.s) {
            Button {
            } label: {
                Label(L("design.gallery.continue"), systemImage: "arrow.right")
            }
            .buttonStyle(.boPrimaryLarge)
            Button(L("design.gallery.reviewFirst")) {}
                .buttonStyle(.boSecondaryLarge)
        }
        .padding(.top, Theme.Space.s)
    }

    private var ringLabel: some View {
        VStack(spacing: 0) {
            Text(DesignMetrics.percent(0.4))
                .font(Theme.Fonts.title3)
                .monospacedDigit()
                .foregroundStyle(Theme.ink)
            Text(L("design.gallery.done"))
                .font(Theme.Fonts.caption)
                .foregroundStyle(Theme.inkSecondary)
        }
    }
}

private struct GalleryCourseCard: View {
    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            HStack(spacing: Theme.Space.m) {
                IconBadge(systemImage: "curlybraces", tint: Theme.courseTints[1])
                VStack(alignment: .leading, spacing: 2) {
                    Text(L("design.gallery.courseTitle"))
                        .font(Theme.Fonts.title3)
                        .foregroundStyle(Theme.ink)
                    Text(L("design.gallery.courseMeta"))
                        .font(Theme.Fonts.caption)
                        .foregroundStyle(Theme.inkSecondary)
                }
            }
            MeterBar(value: 0.62, tint: Theme.courseTints[1])
            HStack {
                Text(LF("design.gallery.lessonsLeft", 8))
                    .font(Theme.Fonts.caption)
                    .foregroundStyle(Theme.inkSecondary)
                Spacer()
                Pill(L("design.gallery.due"), systemImage: "clock.badge.exclamationmark", tint: Theme.ember)
            }
            Hairline()
            Button(L("design.gallery.openCourse")) {}
                .buttonStyle(.boGhost)
                .padding(.leading, -(Theme.Space.s + 2))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }
}

// MARK: - Controls

private struct GalleryControls: View {
    @State private var level = 1

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.l) {
            SectionTitle(L("design.gallery.actions"), subtitle: L("design.gallery.actionsNote"))
            VStack(alignment: .leading, spacing: Theme.Space.l) {
                buttons
                Hairline()
                labels
            }
            .card(padding: Theme.Space.xl)
        }
    }

    private var buttons: some View {
        VStack(alignment: .leading, spacing: Theme.Space.l) {
            Specimen(name: "boPrimary") {
                Button(L("design.gallery.continue")) {}.buttonStyle(.boPrimary)
                Button(L("design.gallery.continue")) {}.buttonStyle(.boPrimaryLarge)
                Button(L("design.gallery.continue")) {}.buttonStyle(.boPrimary).disabled(true)
            }
            Specimen(name: "boSecondary") {
                Button(L("design.gallery.skip")) {}.buttonStyle(.boSecondary)
                Button(L("design.gallery.skip")) {}.buttonStyle(.boSecondaryLarge)
                Button(L("design.gallery.skip")) {}.buttonStyle(.boSecondary).disabled(true)
            }
            Specimen(name: "boGhost") {
                Button(L("design.gallery.details")) {}.buttonStyle(.boGhost)
                Button {
                } label: {
                    Label(L("design.gallery.reviewFirst"), systemImage: "arrow.triangle.2.circlepath")
                }
                .buttonStyle(GhostButtonStyle(tint: Theme.review))
            }
            Specimen(name: "boChip(selected:)") { chips }
        }
    }

    private var chips: some View {
        let titles: [String] = [L("design.gallery.beginner"), L("design.gallery.intermediate"), L("design.gallery.advanced")]
        return HStack(spacing: Theme.Space.s) {
            ForEach(Array(titles.enumerated()), id: \.offset) { item in
                Button(item.element) { level = item.offset }
                    .buttonStyle(.boChip(selected: level == item.offset))
            }
        }
    }

    private var labels: some View {
        VStack(alignment: .leading, spacing: Theme.Space.l) {
            Specimen(name: "Pill") {
                Pill(L("design.gallery.due"), systemImage: "clock", tint: Theme.ember)
                Pill(L("design.gallery.new"))
                Pill(L("design.gallery.mastered"), systemImage: "checkmark.seal", tint: Theme.success)
                Pill(L("design.gallery.inReview"), systemImage: "arrow.triangle.2.circlepath", tint: Theme.review)
                Pill(L("design.gallery.current"), systemImage: "play.fill", filled: true)
            }
            Specimen(name: "Eyebrow") {
                Eyebrow(L("design.gallery.upNext"), tint: Theme.jade)
                Eyebrow(LF("design.gallery.chapter", 2))
            }
            Specimen(name: "PriorityMark") {
                ForEach(0..<4, id: \.self) { PriorityMark(priority: $0) }
            }
            Specimen(name: "DifficultyDots") {
                ForEach([1, 3, 5], id: \.self) { DifficultyDots(level: $0) }
            }
            Specimen(name: "KeyCap") {
                KeyCap("⌘1")
                KeyCap("⌘K")
                KeyCap("⇧⌘F")
                KeyCap("↩")
            }
        }
    }
}

// MARK: - Measures

private struct GalleryMeasures: View {
    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.l) {
            SectionTitle(L("design.gallery.measures"), subtitle: L("design.gallery.measuresNote"))
            tiles
            HStack(alignment: .top, spacing: Theme.Space.l) {
                GalleryCourseMeters()
                GallerySkillMeters()
            }
        }
    }

    private var tiles: some View {
        HStack(alignment: .top, spacing: Theme.Space.l) {
            StatTile(title: L("design.gallery.studyTime"), value: L("design.gallery.studyTimeValue"),
                     caption: L("design.gallery.studyTimeCaption"), systemImage: "clock")
            StatTile(title: L("design.gallery.streak"), value: LF("design.gallery.days", 12),
                     caption: L("design.gallery.streakCaption"), systemImage: "flame", tint: Theme.ember)
            StatTile(title: L("design.gallery.dueReview"), value: "18",
                     caption: L("design.gallery.dueCaption"), systemImage: "arrow.triangle.2.circlepath",
                     tint: Theme.review)
            StatTile(title: L("design.gallery.accuracy"), value: DesignMetrics.percent(0.86),
                     caption: L("design.gallery.accuracyCaption"), systemImage: "checkmark.circle", tint: Theme.success)
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}

private struct GalleryCourseMeters: View {
    private let rows: [(String, Double, Color, String)] = [
        ("design.gallery.courseTitle", 0.62, Theme.courseTints[1], "curlybraces"),
        ("design.gallery.courseJapanese", 0.35, Theme.courseTints[6], "character.book.closed"),
        ("design.gallery.courseStats", 0.88, Theme.courseTints[5], "chart.bar"),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.l) {
            HStack(spacing: Theme.Space.l) {
                ProgressRing(value: 0.62, tint: Theme.courseTints[1]) {
                    Image(systemName: "curlybraces")
                        .font(Theme.Fonts.bodyStrong)
                        .foregroundStyle(Theme.courseTints[1])
                }
                .frame(width: 52, height: 52)
                VStack(alignment: .leading, spacing: Theme.Space.xs) {
                    Eyebrow(L("design.gallery.thisWeek"))
                    Text(LF("design.gallery.lessonsLeft", 8))
                        .font(Theme.Fonts.title3)
                        .foregroundStyle(Theme.ink)
                }
                Spacer()
                ProgressRing(value: 0.88, tint: Theme.success, lineWidth: 4)
                    .frame(width: 28, height: 28)
            }
            ForEach(Array(rows.enumerated()), id: \.offset) { item in
                meter(item.element)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }

    private func meter(_ row: (String, Double, Color, String)) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.s - 2) {
            HStack {
                Label(L(row.0), systemImage: row.3)
                    .font(Theme.Fonts.body)
                    .foregroundStyle(Theme.ink)
                Spacer()
                Text(DesignMetrics.percent(row.1))
                    .font(Theme.Fonts.caption.monospacedDigit())
                    .foregroundStyle(Theme.inkSecondary)
            }
            MeterBar(value: row.1, tint: row.2)
        }
    }
}

private struct GallerySkillMeters: View {
    private let rows: [(String, Int, Int)] = [
        ("design.gallery.skillReading", 3, 4),
        ("design.gallery.skillTesting", 1, 3),
        ("design.gallery.skillDesign", 4, 4),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.l) {
            Eyebrow(L("design.gallery.skills"))
            ForEach(Array(rows.enumerated()), id: \.offset) { item in
                skill(item.element)
            }
            HStack(spacing: Theme.Space.s) {
                ForEach(Array(Theme.courseTints.enumerated()), id: \.offset) { item in
                    IconBadge(systemImage: GallerySymbols.course[item.offset], tint: item.element, size: 30)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }

    private func skill(_ row: (String, Int, Int)) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.s - 2) {
            HStack {
                Text(L(row.0))
                    .font(Theme.Fonts.body)
                    .foregroundStyle(Theme.ink)
                Spacer()
                Text(LF("design.gallery.levelTarget", row.1, row.2))
                    .font(Theme.Fonts.caption.monospacedDigit())
                    .foregroundStyle(Theme.inkSecondary)
            }
            LevelMeter(level: row.1, target: row.2, tint: Theme.levels[max(row.1, 1)])
        }
    }
}

private enum GallerySymbols {
    static let course: [String] = [
        "leaf", "curlybraces", "flame", "paintpalette", "drop", "chart.bar", "character.book.closed", "function",
    ]
}

// MARK: - States

private struct GalleryStates: View {
    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.l) {
            SectionTitle(L("design.gallery.states"), subtitle: L("design.gallery.statesNote"))
            HStack(alignment: .top, spacing: Theme.Space.l) {
                EmptyState(systemImage: "books.vertical", title: L("design.gallery.emptyTitle"),
                           message: L("design.gallery.emptyMessage"), actionTitle: L("design.gallery.emptyAction")) {}
                    .frame(maxWidth: .infinity)
                GalleryLessonList()
                    .frame(maxWidth: .infinity)
            }
        }
    }
}

private struct GalleryLessonList: View {
    private let rows: [(String, Int, Int, Int)] = [
        ("design.gallery.row1", 0, 2, 12),
        ("design.gallery.row2", 1, 3, 18),
        ("design.gallery.row3", 2, 4, 25),
        ("design.gallery.row4", 3, 2, 9),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Eyebrow(L("design.gallery.thisWeek"))
                Spacer()
                KeyCap("⌘2")
            }
            .padding(.bottom, Theme.Space.m)
            ForEach(Array(rows.enumerated()), id: \.offset) { item in
                if item.offset > 0 { Hairline() }
                row(item.element)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }

    private func row(_ row: (String, Int, Int, Int)) -> some View {
        HStack(spacing: Theme.Space.m) {
            PriorityMark(priority: row.1)
            Text(L(row.0))
                .font(Theme.Fonts.body)
                .foregroundStyle(Theme.ink)
                .lineLimit(1)
            Spacer(minLength: Theme.Space.s)
            DifficultyDots(level: row.2)
            Text(LF("design.gallery.minutes", row.3))
                .font(Theme.Fonts.caption.monospacedDigit())
                .foregroundStyle(Theme.inkSecondary)
                .frame(minWidth: 52, alignment: .trailing)
        }
        .padding(.vertical, Theme.Space.m)
    }
}

// MARK: - Lesson

private struct GalleryLesson: View {
    let part: DesignSampleLesson.Part

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.l) {
            Eyebrow(L("design.gallery.lessonText"))
            MarkdownView(text: DesignSampleLesson.markdown(part))
        }
    }
}

private struct GalleryChecks: View {
    @State private var revealed: Set<String> = []

    var body: some View {
        let sample: (question: String, answer: String) = DesignSampleLesson.revealedCheck()
        VStack(alignment: .leading, spacing: Theme.Space.l) {
            Eyebrow(L("design.gallery.lessonText"))
            MarkdownCheckCard(question: sample.question, answer: MarkdownDocument.parse(sample.answer), path: "gallery",
                              isRevealed: .constant(true), revealed: $revealed)
                .frame(maxWidth: Theme.Layout.readingWidth, alignment: .leading)
            MarkdownView(text: DesignSampleLesson.markdown(.checks))
        }
    }
}
