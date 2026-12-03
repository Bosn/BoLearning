import SwiftUI

// MARK: - Surfaces

extension View {
    /// The standard surface: a `surface` fill with a hairline border and, in the light appearance, a soft two-layer
    /// shadow. A tint adds a wash of that color and a tinted border. The card does not stretch; put
    /// `.frame(maxWidth: .infinity, alignment: .leading)` before it for a full-width card.
    func card(padding: CGFloat = 18, tint: Color? = nil) -> some View {
        modifier(CardModifier(padding: padding, tint: tint))
    }

    /// The previous name of `card(padding:)`, kept for existing call sites.
    func surface(_ inset: CGFloat = 18) -> some View {
        card(padding: inset)
    }
}

private struct CardModifier: ViewModifier {
    let padding: CGFloat
    let tint: Color?
    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        content
            .padding(padding)
            .background { background }
            .overlay { border }
    }

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
    }

    private var isLight: Bool { colorScheme == .light }

    private var background: some View {
        shape.fill(Theme.surface)
            .overlay { shape.fill(washColor) }
            .shadow(color: Theme.ink.opacity(isLight ? 0.05 : 0), radius: 1, x: 0, y: 1)
            .shadow(color: Theme.ink.opacity(isLight ? 0.06 : 0), radius: 14, x: 0, y: 6)
    }

    private var washColor: Color {
        guard let tint else { return Color.clear }
        return Theme.soft(tint)
    }

    private var border: some View {
        shape.strokeBorder(borderColor, lineWidth: 1)
    }

    private var borderColor: Color {
        guard let tint else { return Theme.hairline }
        return tint.opacity(0.28)
    }
}

// MARK: - Page

/// A page: the display title, an optional subtitle and trailing actions over scrolling content at the page width.
struct PageScaffold<Trailing: View, Content: View>: View {
    private let title: String
    private let subtitle: String?
    private let trailing: Trailing
    private let content: Content
    @Environment(\.zenMode) private var zenMode

    init(title: String, subtitle: String? = nil, @ViewBuilder trailing: () -> Trailing,
         @ViewBuilder content: () -> Content) {
        self.title = title
        self.subtitle = subtitle
        self.trailing = trailing()
        self.content = content()
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Space.xxl) {
                header
                content
            }
            .frame(maxWidth: zenMode ? Theme.Layout.zenPageWidth : Theme.Layout.pageWidth, alignment: .leading)
            .padding(.horizontal, Theme.Layout.pageMargin)
            .padding(.top, Theme.Space.xxl + Theme.Space.s)
            .padding(.bottom, Theme.Space.xxxl)
            .frame(maxWidth: .infinity)
        }
        .background(Theme.canvas)
    }

    private var header: some View {
        HStack(alignment: .bottom, spacing: Theme.Space.l) {
            VStack(alignment: .leading, spacing: Theme.Space.s) {
                Text(title)
                    .font(Theme.Fonts.display)
                    .foregroundStyle(Theme.ink)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("page.title")
                if let subtitle {
                    Text(subtitle)
                        .font(Theme.Fonts.body)
                        .foregroundStyle(Theme.inkSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: Theme.Space.l)
            HStack(spacing: Theme.Space.s) { trailing }
                .padding(.bottom, Theme.Space.xs)
        }
    }
}

extension PageScaffold where Trailing == EmptyView {
    init(title: String, subtitle: String? = nil, @ViewBuilder content: () -> Content) {
        self.init(title: title, subtitle: subtitle, trailing: { EmptyView() }, content: content)
    }
}

// MARK: - Headings

/// A section heading inside a page, with an optional supporting line.
struct SectionTitle: View {
    private let title: String
    private let subtitle: String?

    init(_ title: String, subtitle: String? = nil) {
        self.title = title
        self.subtitle = subtitle
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.xs) {
            Text(title)
                .font(Theme.Fonts.title2)
                .foregroundStyle(Theme.ink)
                .accessibilityAddTraits(.isHeader)
            if let subtitle {
                Text(subtitle)
                    .font(Theme.Fonts.callout)
                    .foregroundStyle(Theme.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// A small tracked label above a title. Latin text is set in capitals; CJK text is left as written.
struct Eyebrow: View {
    private let text: String
    private let tint: Color

    init(_ text: String, tint: Color = Theme.inkSecondary) {
        self.text = text
        self.tint = tint
    }

    var body: some View {
        Text(text)
            .font(Theme.Fonts.eyebrow)
            .textCase(.uppercase)
            .tracking(DesignMetrics.eyebrowTracking)
            .foregroundStyle(tint)
            .lineLimit(1)
    }
}

// MARK: - Small indicators

/// A short status or attribute. Soft by default; `filled` for the one state that must stand out.
struct Pill: View {
    private let text: String
    private let systemImage: String?
    private let tint: Color
    private let filled: Bool

    init(_ text: String, systemImage: String? = nil, tint: Color = Theme.jade, filled: Bool = false) {
        self.text = text
        self.systemImage = systemImage
        self.tint = tint
        self.filled = filled
    }

    var body: some View {
        HStack(spacing: Theme.Space.xs) {
            if let systemImage {
                Image(systemName: systemImage)
                    .imageScale(.small)
                    .accessibilityHidden(true)
            }
            Text(text)
        }
        .font(Theme.Fonts.caption.weight(.semibold))
        .foregroundStyle(filled ? Theme.onAccent : tint)
        .lineLimit(1)
        .padding(.horizontal, Theme.Space.s + 2)
        .padding(.vertical, Theme.Space.xs)
        .background(Capsule(style: .continuous).fill(filled ? tint : Theme.soft(tint)))
        .fixedSize()
        .accessibilityElement(children: .combine)
    }
}

/// A course or feature mark: a symbol on a tinted rounded square. Decorative, so hidden from VoiceOver.
struct IconBadge: View {
    private let systemImage: String
    private let tint: Color
    private let size: CGFloat

    init(systemImage: String, tint: Color, size: CGFloat = 36) {
        self.systemImage = systemImage
        self.tint = tint
        self.size = size
    }

    var body: some View {
        Image(systemName: systemImage)
            .font(.system(size: size * 0.42, weight: .semibold))
            .foregroundStyle(tint)
            .frame(width: size, height: size)
            .background {
                RoundedRectangle(cornerRadius: size * 0.3, style: .continuous).fill(Theme.soft(tint))
            }
            .overlay {
                RoundedRectangle(cornerRadius: size * 0.3, style: .continuous)
                    .strokeBorder(tint.opacity(0.18), lineWidth: 1)
            }
            .accessibilityHidden(true)
    }
}

/// Difficulty 1...5 as five dots: filled dots are solid, the rest are outlined. Nil draws nothing.
struct DifficultyDots: View {
    private let level: Int?

    init(level: Int?) {
        self.level = level
    }

    var body: some View {
        if let level {
            let clamped: Int = min(max(level, 0), 5)
            HStack(spacing: 3) {
                ForEach(1...5, id: \.self) { step in
                    dot(filled: step <= clamped)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(L("design.difficulty.label"))
            .accessibilityValue(LF("design.difficulty.value", clamped))
        }
    }

    @ViewBuilder
    private func dot(filled: Bool) -> some View {
        if filled {
            Circle().fill(Theme.inkSecondary).frame(width: 6, height: 6)
        } else {
            Circle().strokeBorder(Theme.inkTertiary, lineWidth: 1).frame(width: 6, height: 6)
        }
    }
}

/// Priority P0 to P3. P0 is ember on its soft wash; the others are neutral.
struct PriorityMark: View {
    private let priority: Int

    init(priority: Int) {
        self.priority = priority
    }

    private var clamped: Int { min(max(priority, 0), 3) }
    private var isEssential: Bool { clamped == 0 }

    var body: some View {
        Text(verbatim: "P" + String(clamped))
            .font(Theme.Fonts.eyebrow.monospaced())
            .foregroundStyle(isEssential ? Theme.ember : Theme.inkSecondary)
            .padding(.horizontal, Theme.Space.s - 2)
            .padding(.vertical, 2)
            .background(Capsule(style: .continuous).fill(isEssential ? Theme.soft(Theme.ember) : Theme.sunken))
            .fixedSize()
            .accessibilityLabel(LF("design.priority.value", clamped))
    }
}

/// A keyboard shortcut key, drawn as a small raised cap.
struct KeyCap: View {
    private let key: String

    init(_ key: String) {
        self.key = key
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.chip * 0.75, style: .continuous)
        Text(key)
            .font(Theme.Fonts.caption.weight(.medium))
            .foregroundStyle(Theme.inkSecondary)
            .padding(.horizontal, Theme.Space.s - 2)
            .frame(minWidth: 22, minHeight: 22)
            .background {
                shape.fill(Theme.hairline).offset(y: 1)
                    .overlay { shape.fill(Theme.surface) }
            }
            .overlay { shape.strokeBorder(Theme.hairline, lineWidth: 1) }
            .fixedSize()
    }
}

// MARK: - Empty state

/// What a place is for and the one action that fills it.
struct EmptyState: View {
    private let systemImage: String
    private let title: String
    private let message: String
    private let actionTitle: String?
    private let action: (() -> Void)?

    init(systemImage: String, title: String, message: String, actionTitle: String? = nil, action: (() -> Void)? = nil) {
        self.systemImage = systemImage
        self.title = title
        self.message = message
        self.actionTitle = actionTitle
        self.action = action
    }

    var body: some View {
        VStack(spacing: Theme.Space.l) {
            IconBadge(systemImage: systemImage, tint: Theme.jade, size: 60)
            VStack(spacing: Theme.Space.s) {
                Text(title)
                    .font(Theme.display(22, weight: .semibold))
                    .foregroundStyle(Theme.ink)
                    .accessibilityAddTraits(.isHeader)
                Text(message)
                    .font(Theme.Fonts.body)
                    .foregroundStyle(Theme.inkSecondary)
                    .lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .multilineTextAlignment(.center)
            .frame(maxWidth: 420)
            if let actionTitle, let action {
                Button(actionTitle, action: action)
                    .buttonStyle(.boPrimary)
                    .padding(.top, Theme.Space.xs)
            }
        }
        .padding(.vertical, Theme.Space.xxxl)
        .padding(.horizontal, Theme.Space.xxl)
        .frame(maxWidth: .infinity)
        .background {
            RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
                .strokeBorder(Theme.inkTertiary.opacity(0.45), style: StrokeStyle(lineWidth: 1, dash: [5, 4]))
        }
    }
}

// MARK: - Shared metrics

/// Values derived from the tokens that several components share.
enum DesignMetrics {
    /// CJK scripts have no capitals and need less tracking than Latin capitals.
    static var eyebrowTracking: CGFloat {
        AppLanguage.current == "en" ? 1.1 : 0.4
    }

    static func percent(_ value: Double) -> String {
        let clamped: Double = min(max(value, 0), 1)
        return LF("design.percent", Int((clamped * 100).rounded()))
    }
}
