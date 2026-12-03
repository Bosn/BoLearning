import SwiftUI

// Every style shows hover, pressed and disabled states and keeps the system focus ring.

/// Filled jade: the one primary action on a screen.
struct PrimaryButtonStyle: ButtonStyle {
    private let large: Bool
    private let tint: Color

    init(large: Bool = false, tint: Color = Theme.jade) {
        self.large = large
        self.tint = tint
    }

    func makeBody(configuration: Configuration) -> some View {
        PrimaryButtonBody(configuration: configuration, large: large, tint: tint)
    }
}

/// Bordered neutral, for every other action.
struct SecondaryButtonStyle: ButtonStyle {
    private let large: Bool

    init(large: Bool = false) {
        self.large = large
    }

    func makeBody(configuration: Configuration) -> some View {
        SecondaryButtonBody(configuration: configuration, large: large)
    }
}

/// Text only, for quiet actions inside a card or a row.
struct GhostButtonStyle: ButtonStyle {
    private let tint: Color

    init(tint: Color = Theme.jade) {
        self.tint = tint
    }

    func makeBody(configuration: Configuration) -> some View {
        GhostButtonBody(configuration: configuration, tint: tint)
    }
}

/// A selectable chip. The selected chip also shows a checkmark, so selection does not rely on color.
struct ChoiceChipStyle: ButtonStyle {
    private let selected: Bool

    init(selected: Bool) {
        self.selected = selected
    }

    func makeBody(configuration: Configuration) -> some View {
        ChoiceChipBody(configuration: configuration, selected: selected)
    }
}

extension ButtonStyle where Self == PrimaryButtonStyle {
    static var boPrimary: PrimaryButtonStyle { PrimaryButtonStyle() }
    static var boPrimaryLarge: PrimaryButtonStyle { PrimaryButtonStyle(large: true) }
}

extension ButtonStyle where Self == SecondaryButtonStyle {
    static var boSecondary: SecondaryButtonStyle { SecondaryButtonStyle() }
    static var boSecondaryLarge: SecondaryButtonStyle { SecondaryButtonStyle(large: true) }
}

extension ButtonStyle where Self == GhostButtonStyle {
    static var boGhost: GhostButtonStyle { GhostButtonStyle() }
}

extension ButtonStyle where Self == ChoiceChipStyle {
    static func boChip(selected: Bool) -> ChoiceChipStyle { ChoiceChipStyle(selected: selected) }
}

// MARK: - Bodies

private enum ButtonMetrics {
    static func horizontal(_ large: Bool) -> CGFloat { large ? 22 : 14 }
    static func vertical(_ large: Bool) -> CGFloat { large ? 11 : 6 }
    static func minHeight(_ large: Bool) -> CGFloat { large ? 44 : 30 }
    static func font(_ large: Bool) -> Font { large ? Theme.Fonts.title3 : Theme.Fonts.bodyStrong }
    static let disabledOpacity: Double = 0.42
}

private struct PrimaryButtonBody: View {
    let configuration: ButtonStyleConfiguration
    let large: Bool
    let tint: Color
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hovering = false

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous)
    }

    var body: some View {
        configuration.label
            .font(ButtonMetrics.font(large))
            .foregroundStyle(Theme.onAccent)
            .lineLimit(1)
            .padding(.horizontal, ButtonMetrics.horizontal(large))
            .padding(.vertical, ButtonMetrics.vertical(large))
            .frame(minHeight: ButtonMetrics.minHeight(large))
            .background { fill }
            .contentShape(shape)
            .opacity(isEnabled ? 1 : ButtonMetrics.disabledOpacity)
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .onHover { hovering = $0 }
            .animation(Theme.change(reduceMotion), value: hovering)
            .animation(Theme.change(reduceMotion), value: configuration.isPressed)
    }

    private var fill: some View {
        shape.fill(tint)
            .overlay { shape.fill(stateWash) }
            .overlay { shape.strokeBorder(Theme.ink.opacity(0.08), lineWidth: 1) }
            .shadow(color: tint.opacity(shadowOpacity), radius: 6, x: 0, y: 2)
    }

    private var shadowOpacity: Double {
        colorScheme == .light && isEnabled ? 0.28 : 0
    }

    private var stateWash: Color {
        if configuration.isPressed { return Theme.ink.opacity(0.16) }
        if hovering && isEnabled { return Theme.onAccent.opacity(0.12) }
        return Color.clear
    }
}

private struct SecondaryButtonBody: View {
    let configuration: ButtonStyleConfiguration
    let large: Bool
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hovering = false

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous)
    }

    var body: some View {
        configuration.label
            .font(ButtonMetrics.font(large))
            .foregroundStyle(Theme.ink)
            .lineLimit(1)
            .padding(.horizontal, ButtonMetrics.horizontal(large))
            .padding(.vertical, ButtonMetrics.vertical(large))
            .frame(minHeight: ButtonMetrics.minHeight(large))
            .background { fill }
            .contentShape(shape)
            .opacity(isEnabled ? 1 : ButtonMetrics.disabledOpacity)
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .onHover { hovering = $0 }
            .animation(Theme.change(reduceMotion), value: hovering)
            .animation(Theme.change(reduceMotion), value: configuration.isPressed)
    }

    private var fill: some View {
        shape.fill(fillColor)
            .overlay { shape.strokeBorder(Theme.ink.opacity(borderOpacity), lineWidth: 1) }
            .shadow(color: Theme.ink.opacity(colorScheme == .light ? 0.06 : 0), radius: 1, x: 0, y: 1)
    }

    private var fillColor: Color {
        if configuration.isPressed { return Theme.sunken }
        if hovering && isEnabled { return Theme.sunken }
        return Theme.surface
    }

    private var borderOpacity: Double {
        hovering && isEnabled ? 0.24 : 0.14
    }
}

private struct GhostButtonBody: View {
    let configuration: ButtonStyleConfiguration
    let tint: Color
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hovering = false

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: Theme.Radius.chip, style: .continuous)
    }

    var body: some View {
        configuration.label
            .font(Theme.Fonts.bodyStrong)
            .foregroundStyle(isEnabled ? tint : Theme.inkTertiary)
            .lineLimit(1)
            .padding(.horizontal, Theme.Space.s + 2)
            .padding(.vertical, Theme.Space.xs + 1)
            .background { shape.fill(tint.opacity(washOpacity)) }
            .contentShape(shape)
            .onHover { hovering = $0 }
            .animation(Theme.change(reduceMotion), value: hovering)
            .animation(Theme.change(reduceMotion), value: configuration.isPressed)
    }

    private var washOpacity: Double {
        guard isEnabled else { return 0 }
        if configuration.isPressed { return 0.2 }
        return hovering ? 0.1 : 0
    }
}

private struct ChoiceChipBody: View {
    let configuration: ButtonStyleConfiguration
    let selected: Bool
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hovering = false

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: Theme.Radius.chip, style: .continuous)
    }

    var body: some View {
        HStack(spacing: Theme.Space.xs + 2) {
            if selected {
                Image(systemName: "checkmark")
                    .font(Theme.Fonts.caption.weight(.bold))
                    .accessibilityHidden(true)
            }
            configuration.label
        }
        .font(selected ? Theme.Fonts.bodyStrong : Theme.Fonts.body)
        .foregroundStyle(selected ? Theme.jade : Theme.ink)
        .lineLimit(1)
        .padding(.horizontal, Theme.Space.m)
        .padding(.vertical, Theme.Space.xs + 2)
        .frame(minHeight: 30)
        .background { shape.fill(fillColor) }
        .overlay { shape.strokeBorder(borderColor, lineWidth: selected ? 1.5 : 1) }
        .contentShape(shape)
        .opacity(isEnabled ? 1 : ButtonMetrics.disabledOpacity)
        .scaleEffect(configuration.isPressed ? 0.97 : 1)
        .onHover { hovering = $0 }
        .animation(Theme.change(reduceMotion), value: hovering)
        .animation(Theme.change(reduceMotion), value: selected)
        .accessibilityAddTraits(traits)
    }

    private var traits: AccessibilityTraits {
        selected ? .isSelected : []
    }

    private var fillColor: Color {
        if selected { return Theme.soft(Theme.jade) }
        if (hovering && isEnabled) || configuration.isPressed { return Theme.sunken }
        return Theme.surface
    }

    private var borderColor: Color {
        if selected { return Theme.jade.opacity(0.7) }
        return Theme.ink.opacity(hovering && isEnabled ? 0.24 : 0.14)
    }
}
