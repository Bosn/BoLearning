import BoLearnCore
import SwiftUI

/// A course on the Courses page: a tinted header with its mark and status, then its title, summary, progress, next
/// lesson, reviews due and pace. The card opens the course home; its context menu sets the status and exports it.
struct CourseCard: View {
    let entry: CourseEntry
    let open: () -> Void
    let setStatus: (CourseStatus) -> Void
    let export: () -> Void
    @State private var hovering = false

    private var tint: Color { Theme.tint(for: entry.course.id) }

    var body: some View {
        Button(action: open) {
            VStack(alignment: .leading, spacing: 0) {
                CourseCardBand(entry: entry, tint: tint)
                details
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .card(padding: 0)
            .overlay(
                RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
                    .strokeBorder(tint.opacity(hovering ? 0.55 : 0), lineWidth: 1.5)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .contextMenu { menu }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: entry.course.title))
        .accessibilityValue(Text(accessibilityValue))
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { open() }
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            Text(verbatim: entry.course.title)
                .font(Theme.display(19, weight: .semibold, for: entry.course.title))
                .foregroundStyle(Theme.ink)
                .lineLimit(2, reservesSpace: true)
                .multilineTextAlignment(.leading)
            Text(verbatim: summary)
                .font(Theme.Fonts.callout)
                .foregroundStyle(Theme.inkSecondary)
                .lineLimit(2, reservesSpace: true)
                .multilineTextAlignment(.leading)
            CourseCardProgress(entry: entry, tint: tint)
            CourseCardPills(entry: entry)
        }
        .padding(Theme.Space.l + Theme.Space.xs)
    }

    private var summary: String {
        let text: String = entry.course.summary ?? ""
        return text.isEmpty ? entry.course.goal : text
    }

    private var accessibilityValue: String {
        let parts: [String] = [entry.group.title, DesignMetrics.percent(entry.fraction)]
        return parts.joined(separator: ", ")
    }

    @ViewBuilder private var menu: some View {
        Button(L("courses.menu.open"), action: open)
        Menu(L("courses.menu.status")) {
            ForEach(CourseStatus.allCases, id: \.self) { status in
                Toggle(status.title, isOn: Binding(get: { entry.status == status }, set: { if $0 { setStatus(status) } }))
            }
        }
        Divider()
        Button(L("app.export"), action: export)
    }
}

/// The tinted band at the top of a course card: the course mark and its status.
private struct CourseCardBand: View {
    let entry: CourseEntry
    let tint: Color

    private var shape: UnevenRoundedRectangle {
        UnevenRoundedRectangle(topLeadingRadius: Theme.Radius.card, topTrailingRadius: Theme.Radius.card,
                               style: .continuous)
    }

    var body: some View {
        ZStack {
            shape.fill(Theme.soft(tint))
            HStack(alignment: .center) {
                HomeCourseMark(course: entry.course, size: 40)
                Spacer(minLength: Theme.Space.s)
                Pill(entry.group.title, systemImage: entry.group.symbol, tint: entry.group.tint)
            }
            .padding(.horizontal, Theme.Space.l + Theme.Space.xs)
            .frame(maxHeight: .infinity)
        }
        .frame(height: 72)
        .clipShape(shape)
    }
}

private struct CourseCardProgress: View {
    let entry: CourseEntry
    let tint: Color

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            MeterBar(value: entry.fraction, tint: tint)
            HStack {
                Text(LF("app.pointProgress", entry.donePoints, entry.totalPoints))
                    .font(Theme.Fonts.caption.monospacedDigit())
                    .foregroundStyle(Theme.inkSecondary)
                Spacer(minLength: Theme.Space.s)
                Text(DesignMetrics.percent(entry.fraction))
                    .font(Theme.Fonts.caption.weight(.semibold).monospacedDigit())
                    .foregroundStyle(Theme.ink)
            }
            Label {
                Text(next).lineLimit(1)
            } icon: {
                Image(systemName: entry.next == nil ? "checkmark.circle" : "arrow.right.circle")
            }
            .font(Theme.Fonts.caption)
            .foregroundStyle(entry.next == nil ? Theme.success : Theme.inkSecondary)
        }
    }

    private var next: String {
        guard let lesson = entry.next else { return L("nav.courseComplete") }
        return LF(entry.started ? "nav.nextLesson" : "nav.firstLesson", lesson.title)
    }
}

private struct CourseCardPills: View {
    let entry: CourseEntry

    var body: some View {
        HStack(spacing: Theme.Space.s) {
            if entry.due > 0 {
                Pill(LC("app.dueCount", entry.due), systemImage: "arrow.triangle.2.circlepath", tint: Theme.ember)
            }
            if let pace = entry.paceLabel {
                Pill(pace.text, systemImage: pace.symbol, tint: pace.tint)
            }
            Spacer(minLength: 0)
        }
        .frame(minHeight: 24)
    }
}
