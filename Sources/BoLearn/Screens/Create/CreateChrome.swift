import SwiftUI

/// The frame every creation sheet shares: a header bar, the content and a bar of actions, on the canvas.
struct CreateSheetLayout<Header: View, Content: View, Footer: View>: View {
    private let header: Header
    private let content: Content
    private let footer: Footer

    init(@ViewBuilder header: () -> Header, @ViewBuilder content: () -> Content, @ViewBuilder footer: () -> Footer) {
        self.header = header()
        self.content = content()
        self.footer = footer()
    }

    var body: some View {
        VStack(spacing: 0) {
            header
                .padding(.horizontal, Theme.Space.xl)
                .padding(.vertical, Theme.Space.m + 2)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.surface)
            CreateRule()
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            CreateRule()
            footer
                .padding(.horizontal, Theme.Space.xl)
                .padding(.vertical, Theme.Space.m)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.surface)
        }
        .background(Theme.canvas)
        .tint(Theme.jade)
    }
}

/// A one-point divider in the hairline color.
struct CreateRule: View {
    var body: some View {
        Rectangle().fill(Theme.hairline).frame(height: 1)
    }
}

/// The page column inside a creation sheet: centred, padded and as wide as the window allows.
struct CreatePage<Content: View>: View {
    private let content: Content
    @Environment(\.zenMode) private var zenMode

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    var body: some View {
        content
            .frame(maxWidth: zenMode ? Theme.Layout.zenPageWidth : Theme.Layout.pageWidth + 120, alignment: .topLeading)
            .padding(.horizontal, Theme.Layout.pageMargin)
            .padding(.top, Theme.Space.xl + Theme.Space.xs)
            .padding(.bottom, Theme.Space.xxxl)
            .frame(maxWidth: .infinity)
    }
}

/// Where the learner is in creating a course: describe, review, start.
struct CreatorSteps: View {
    enum Step: Int, CaseIterable { case describe, review, start }

    let current: Step

    var body: some View {
        HStack(spacing: Theme.Space.s) {
            ForEach(Step.allCases, id: \.rawValue) { step in
                if step != .describe {
                    Rectangle().fill(Theme.hairline).frame(width: 22, height: 1)
                }
                item(step)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func title(_ step: Step) -> String {
        switch step {
        case .describe: return L("creator.step.describe")
        case .review: return L("creator.step.review")
        case .start: return L("creator.step.start")
        }
    }

    private func item(_ step: Step) -> some View {
        let done: Bool = step.rawValue < current.rawValue
        let active: Bool = step == current
        return HStack(spacing: Theme.Space.s - 2) {
            marker(step, done: done, active: active)
            Text(title(step))
                .font(active ? Theme.Fonts.bodyStrong : Theme.Fonts.body)
                .foregroundStyle(active ? Theme.ink : Theme.inkSecondary)
                .lineLimit(1)
        }
    }

    @ViewBuilder
    private func marker(_ step: Step, done: Bool, active: Bool) -> some View {
        if done {
            Image(systemName: "checkmark.circle.fill")
                .font(Theme.Fonts.title3)
                .foregroundStyle(Theme.jade)
        } else {
            Text(verbatim: String(step.rawValue + 1))
                .font(Theme.Fonts.caption.weight(.bold).monospacedDigit())
                .foregroundStyle(active ? Theme.onAccent : Theme.inkSecondary)
                .frame(width: 20, height: 20)
                .background(Circle().fill(active ? Theme.jade : Theme.sunken))
        }
    }
}

/// A card heading: an eyebrow with an optional count or state on the right.
struct CreateCardHeader<Trailing: View>: View {
    private let title: String
    private let tint: Color
    private let trailing: Trailing

    init(_ title: String, tint: Color = Theme.inkSecondary, @ViewBuilder trailing: () -> Trailing) {
        self.title = title
        self.tint = tint
        self.trailing = trailing()
    }

    var body: some View {
        HStack(alignment: .center, spacing: Theme.Space.s) {
            Eyebrow(title, tint: tint)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: Theme.Space.s)
            trailing
        }
    }
}

extension CreateCardHeader where Trailing == EmptyView {
    init(_ title: String, tint: Color = Theme.inkSecondary) {
        self.init(title, tint: tint) { EmptyView() }
    }
}

/// A text input set in a well: plain field, rounded border, jade border while focused.
struct CreateTextWell: View {
    let placeholder: String
    @Binding var text: String
    var lines: ClosedRange<Int> = 1...1
    var font: Font = Theme.Fonts.body
    var focused = false
    var label: String?

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.well, style: .continuous)
        TextField(placeholder, text: $text, axis: .vertical)
            .textFieldStyle(.plain)
            .font(font)
            .foregroundStyle(Theme.ink)
            .lineLimit(lines)
            .padding(.horizontal, Theme.Space.m)
            .padding(.vertical, Theme.Space.s + 2)
            .background(shape.fill(Theme.surface))
            .overlay(shape.strokeBorder(borderColor, lineWidth: borderWidth))
            .accessibilityLabel(label ?? placeholder)
    }

    private var borderColor: Color { focused ? Theme.jade.opacity(0.75) : Theme.ink.opacity(0.14) }
    private var borderWidth: CGFloat { focused ? 1.5 : 1 }
}

/// A labelled field in the outline editor: a small label above a text well.
struct CreateField: View {
    let label: String
    @Binding var text: String
    var placeholder = ""
    var lines: ClosedRange<Int> = 1...3
    var font: Font = Theme.Fonts.body

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.xs) {
            Text(label)
                .font(Theme.Fonts.caption.weight(.medium))
                .foregroundStyle(Theme.inkSecondary)
            CreateTextWell(placeholder: placeholder.isEmpty ? label : placeholder, text: $text, lines: lines, font: font,
                           label: label)
        }
    }
}

/// Chips and pills that wrap onto as many rows as the width needs.
struct ChipFlow: Layout {
    var spacing: CGFloat = Theme.Space.s

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let limit: CGFloat = proposal.width ?? .greatestFiniteMagnitude
        let frames: [CGRect] = arrange(limit: limit, subviews: subviews)
        let width: CGFloat = frames.map(\.maxX).max() ?? 0
        let height: CGFloat = frames.map(\.maxY).max() ?? 0
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let frames: [CGRect] = arrange(limit: bounds.width, subviews: subviews)
        for (index, frame) in frames.enumerated() {
            let origin = CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY)
            subviews[index].place(at: origin, proposal: ProposedViewSize(frame.size))
        }
    }

    private func arrange(limit: CGFloat, subviews: Subviews) -> [CGRect] {
        var frames: [CGRect] = []
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0
        for subview in subviews {
            let ideal: CGSize = subview.sizeThatFits(.unspecified)
            let width: CGFloat = min(ideal.width, limit)
            if x > 0 && x + width > limit {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            frames.append(CGRect(x: x, y: y, width: width, height: ideal.height))
            x += width + spacing
            rowHeight = max(rowHeight, ideal.height)
        }
        return frames
    }
}

extension String {
    /// The text without surrounding spaces and line breaks.
    var trimmedForInput: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}
