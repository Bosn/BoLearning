import SwiftUI

/// Progress toward a whole, 0...1, with an optional label in the center. Size it with `.frame`.
struct ProgressRing<Label: View>: View {
    private let value: Double
    private let tint: Color
    private let lineWidth: CGFloat
    private let label: Label
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(value: Double, tint: Color = Theme.jade, lineWidth: CGFloat = 6, @ViewBuilder label: () -> Label) {
        self.value = value
        self.tint = tint
        self.lineWidth = lineWidth
        self.label = label()
    }

    private var clamped: Double { min(max(value, 0), 1) }

    var body: some View {
        ZStack {
            Circle()
                .inset(by: lineWidth / 2)
                .stroke(Theme.track, lineWidth: lineWidth)
            Circle()
                .inset(by: lineWidth / 2)
                .trim(from: 0, to: clamped)
                .stroke(tint, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
            label
        }
        .animation(Theme.progress(reduceMotion), value: clamped)
        .accessibilityElement(children: .combine)
        .accessibilityValue(DesignMetrics.percent(clamped))
    }
}

extension ProgressRing where Label == EmptyView {
    init(value: Double, tint: Color = Theme.jade, lineWidth: CGFloat = 6) {
        self.init(value: value, tint: tint, lineWidth: lineWidth) { EmptyView() }
    }
}

/// A linear measure, 0...1, on a translucent track.
struct MeterBar: View {
    private let value: Double
    private let tint: Color
    private let height: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(value: Double, tint: Color = Theme.jade, height: CGFloat = 6) {
        self.value = value
        self.tint = tint
        self.height = height
    }

    private var clamped: Double { min(max(value, 0), 1) }

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule(style: .continuous).fill(Theme.track)
                Capsule(style: .continuous).fill(tint)
                    .frame(width: fillWidth(in: proxy.size.width))
                    .opacity(clamped > 0 ? 1 : 0)
            }
        }
        .frame(height: height)
        .animation(Theme.progress(reduceMotion), value: clamped)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L("design.progress.label"))
        .accessibilityValue(DesignMetrics.percent(clamped))
    }

    private func fillWidth(in width: CGFloat) -> CGFloat {
        let raw: CGFloat = width * CGFloat(clamped)
        return min(width, max(height, raw))
    }
}

/// A five-step skill level. Reached steps are filled; the target step carries an ink outline whether or not it is
/// reached, so the target reads without color.
struct LevelMeter: View {
    private let level: Int
    private let target: Int
    private let tint: Color

    init(level: Int, target: Int, tint: Color = Theme.jade) {
        self.level = level
        self.target = target
        self.tint = tint
    }

    private var clampedLevel: Int { min(max(level, 0), 5) }
    private var clampedTarget: Int { min(max(target, 0), 5) }

    var body: some View {
        HStack(spacing: 3) {
            ForEach(1...5, id: \.self) { step in
                segment(step)
            }
        }
        .frame(height: 10)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L("design.level.label"))
        .accessibilityValue(LF("design.level.value", clampedLevel, clampedTarget))
    }

    private func segment(_ step: Int) -> some View {
        let shape = Capsule(style: .continuous)
        let reached: Bool = step <= clampedLevel
        let isTarget: Bool = step == clampedTarget
        return shape
            .fill(reached ? tint : Theme.track)
            .overlay { shape.strokeBorder(Theme.ink.opacity(isTarget ? 0.75 : 0), lineWidth: 1.5) }
            .frame(minWidth: 10, maxWidth: .infinity)
    }
}

/// One number with its label and an optional trend line. It fills the height it is offered, so tiles in a row match
/// when the row has `.fixedSize(horizontal: false, vertical: true)`.
struct StatTile: View {
    private let title: String
    private let value: String
    private let caption: String?
    private let systemImage: String?
    private let tint: Color

    init(title: String, value: String, caption: String? = nil, systemImage: String? = nil, tint: Color = Theme.jade) {
        self.title = title
        self.value = value
        self.caption = caption
        self.systemImage = systemImage
        self.tint = tint
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            HStack(alignment: .center, spacing: Theme.Space.s) {
                Eyebrow(title)
                Spacer(minLength: Theme.Space.s)
                if let systemImage {
                    IconBadge(systemImage: systemImage, tint: tint, size: 26)
                }
            }
            Text(value)
                .font(Theme.display(30, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(Theme.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            if let caption {
                Text(caption)
                    .font(Theme.Fonts.callout)
                    .foregroundStyle(Theme.inkSecondary)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .card(padding: Theme.Space.l + 2)
        .accessibilityElement(children: .combine)
    }
}
