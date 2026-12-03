import BoLearnCore
import SwiftUI

enum MapMetrics {
    static let courseX: CGFloat = 130
    static let skillX: CGFloat = 430
    static let pointX: CGFloat = 720
    static let courseWidth: CGFloat = 228
    static let skillWidth: CGFloat = 236
    static let pointWidth: CGFloat = 236
    static let pointStep: CGFloat = 58
    static let skillStep: CGFloat = 96
    static let courseGap: CGFloat = 40
}

/// A course root: the course's tint, its title and how many skills it builds.
struct MapCourseTile: View {
    let node: MapNode
    let selected: Bool
    let open: Bool
    let select: () -> Void
    let toggle: () -> Void

    private var tint: Color { Theme.tint(for: node.course.id) }

    var body: some View {
        HStack(spacing: Theme.Space.s) {
            Button(action: select) {
                HStack(spacing: Theme.Space.s) {
                    CourseMark(course: node.course, size: 30)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: node.course.title)
                            .font(Theme.display(15, weight: .semibold, for: node.course.title))
                            .foregroundStyle(Theme.ink)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                        Text(LC("map.skillCount", node.course.branches.count))
                            .font(Theme.Fonts.caption)
                            .foregroundStyle(Theme.inkSecondary)
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            MapToggle(open: open, action: toggle)
        }
        .padding(Theme.Space.m)
        .frame(width: MapMetrics.courseWidth)
        .background {
            RoundedRectangle(cornerRadius: Theme.Radius.well, style: .continuous).fill(Theme.surface)
                .overlay { RoundedRectangle(cornerRadius: Theme.Radius.well, style: .continuous).fill(Theme.soft(tint)) }
        }
        .overlay { MapSelection(selected: selected, tint: tint) }
        .shadow(color: Theme.ink.opacity(0.06), radius: 8, x: 0, y: 3)
    }
}

/// A skill: its level against the target, as a meter and in words.
struct MapSkillTile: View {
    let node: MapNode
    let level: Int
    let selected: Bool
    let open: Bool
    let select: () -> Void
    let toggle: () -> Void

    var body: some View {
        let target: Int = node.branch?.targetLevel ?? 0
        HStack(spacing: Theme.Space.s) {
            Button(action: select) {
                VStack(alignment: .leading, spacing: Theme.Space.xs + 2) {
                    Text(verbatim: node.title)
                        .font(Theme.Fonts.bodyStrong)
                        .foregroundStyle(Theme.ink)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                    LevelMeter(level: level, target: target, tint: Theme.levels[max(1, min(5, level))])
                        .frame(width: 120)
                    Text(LF("map.skill.level", levelName(level), levelName(target)))
                        .font(Theme.Fonts.caption)
                        .foregroundStyle(Theme.inkSecondary)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            MapToggle(open: open, action: toggle)
        }
        .padding(Theme.Space.m)
        .frame(width: MapMetrics.skillWidth)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: Theme.Radius.well, style: .continuous))
        .overlay { MapSelection(selected: selected, tint: Theme.jade) }
        .shadow(color: Theme.ink.opacity(0.05), radius: 6, x: 0, y: 2)
    }
}

/// A knowledge point: its memory state as an icon, a color and a word.
struct MapPointTile: View {
    let node: MapNode
    let state: MapPointState
    let selected: Bool
    let select: () -> Void

    var body: some View {
        Button(action: select) {
            HStack(spacing: Theme.Space.s) {
                Image(systemName: state.symbol)
                    .font(Theme.Fonts.callout)
                    .foregroundStyle(state.tint)
                    .frame(width: 18)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 1) {
                    Text(verbatim: node.title)
                        .font(Theme.Fonts.callout)
                        .foregroundStyle(Theme.ink)
                        .lineLimit(1)
                    Text(state.detail)
                        .font(Theme.Fonts.caption)
                        .foregroundStyle(state.tint)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
                if let priority = node.point?.priority, priority == 0 { PriorityMark(priority: 0) }
            }
            .padding(.horizontal, Theme.Space.m)
            .padding(.vertical, Theme.Space.s)
            .frame(width: MapMetrics.pointWidth, alignment: .leading)
            .background(Theme.surface, in: Capsule(style: .continuous))
            .overlay { Capsule(style: .continuous).strokeBorder(state.tint.opacity(selected ? 1 : 0.35), lineWidth: selected ? 2 : 1) }
            .contentShape(Capsule(style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
    }
}

private struct MapSelection: View {
    let selected: Bool
    let tint: Color

    var body: some View {
        RoundedRectangle(cornerRadius: Theme.Radius.well, style: .continuous)
            .strokeBorder(selected ? tint : Theme.hairline, lineWidth: selected ? 2 : 1)
    }
}

/// Expands or collapses a node's children; keeps the identifiers the previous map used.
struct MapToggle: View {
    let open: Bool
    let action: () -> Void

    var body: some View {
        let key: String = open ? "app.collapse" : "app.expand"
        Button(action: action) {
            Image(systemName: open ? "chevron.left" : "chevron.right")
                .font(Theme.Fonts.caption.weight(.bold))
                .foregroundStyle(Theme.inkSecondary)
                .frame(width: 24, height: 24)
                .background(Theme.sunken, in: Circle())
        }
        .buttonStyle(.plain)
        .help(L(key))
        .accessibilityLabel(L(key))
        .accessibilityIdentifier(key)
    }
}

/// The memory states with their icons and colors.
struct MapLegend: View {
    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.xs + 2) {
            Eyebrow(L("map.legend"))
            ForEach(Array(MapPointState.legend.enumerated()), id: \.offset) { entry in
                HStack(spacing: Theme.Space.s) {
                    Image(systemName: entry.element.symbol)
                        .font(Theme.Fonts.caption)
                        .foregroundStyle(entry.element.tint)
                        .frame(width: 14)
                    Text(entry.element.title)
                        .font(Theme.Fonts.caption)
                        .foregroundStyle(Theme.inkSecondary)
                }
            }
        }
        .padding(Theme.Space.m)
        .background(Theme.surface.opacity(0.94), in: RoundedRectangle(cornerRadius: Theme.Radius.well, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: Theme.Radius.well, style: .continuous).strokeBorder(Theme.hairline) }
        .fixedSize()
    }
}

/// Zoom out, the zoom level, zoom in and locate, floating over the map.
struct MapControls: View {
    let zoom: CGFloat
    let zoomOut: () -> Void
    let zoomIn: () -> Void
    let locate: () -> Void

    var body: some View {
        HStack(spacing: Theme.Space.xs) {
            icon("minus.magnifyingglass", key: "app.zoomOut", action: zoomOut)
            Text(Double(zoom).formatted(.percent.precision(.fractionLength(0)).locale(Presentation.locale)))
                .font(Theme.Fonts.caption.monospacedDigit())
                .foregroundStyle(Theme.inkSecondary)
                .frame(width: 44)
            icon("plus.magnifyingglass", key: "app.zoomIn", action: zoomIn)
            Rectangle().fill(Theme.hairline).frame(width: 1, height: 20)
            Button(action: locate) {
                Label(L("app.locate"), systemImage: "scope")
            }
            .buttonStyle(.boGhost)
            .accessibilityIdentifier("app.locate")
        }
        .padding(.horizontal, Theme.Space.s)
        .padding(.vertical, Theme.Space.xs)
        .background(Theme.surface.opacity(0.96), in: Capsule(style: .continuous))
        .overlay { Capsule(style: .continuous).strokeBorder(Theme.hairline) }
        .shadow(color: Theme.ink.opacity(0.08), radius: 10, x: 0, y: 4)
        .fixedSize()
    }

    private func icon(_ symbol: String, key: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(Theme.Fonts.body)
                .foregroundStyle(Theme.ink)
                .frame(width: 28, height: 28)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(L(key))
        .accessibilityLabel(L(key))
        .accessibilityIdentifier(key)
    }
}
