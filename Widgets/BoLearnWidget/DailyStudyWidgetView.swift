import SwiftUI
import WidgetKit

/// The extension renders only a dated recall prompt and navigation. It is independent of the learning library.
struct DailyStudyWidgetView: View {
    let entry: DailyStudyEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        Group {
            if family == .systemSmall {
                DailyStudyContent(entry: entry, family: family)
                    .accessibilityElement(children: .combine)
                    .accessibilityHint(Text("widget.access.today"))
                    .accessibilityAddTraits(.isLink)
            } else {
                DailyStudyContent(entry: entry, family: family)
            }
        }
            .containerBackground(for: .widget) { Theme.canvas }
            .widgetURL(StudyWidgetRoute.today.url)
    }
}

/// The exact native content is also used by the offscreen size and localization check.
struct DailyStudyContent: View {
    let entry: DailyStudyEntry
    let family: WidgetFamily
    @Environment(\.locale) private var locale
    @Environment(\.widgetRenderingMode) private var renderingMode

    private var small: Bool { family == .systemSmall }
    private var accent: Color { renderingMode == .fullColor ? Theme.jade : .primary }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s - 2) {
            HStack(spacing: Theme.Space.xs) {
                Image(systemName: "book").accessibilityHidden(true)
                Text("widget.recall")
                    .lineLimit(1).minimumScaleFactor(0.85)
                if !small {
                    Spacer(minLength: Theme.Space.s)
                    Text(verbatim: entry.dayLabel(locale: locale))
                        .fontWeight(.regular).foregroundStyle(Theme.inkSecondary).lineLimit(1)
                }
            }
            .font(Theme.Fonts.caption.weight(.semibold))
            .foregroundStyle(accent)
            .widgetAccentable()

            Spacer(minLength: 0)
            Text(LocalizedStringKey(entry.prompt.rawValue))
                .font(Theme.display(small ? 17 : 22, weight: .semibold))
                .foregroundStyle(Theme.ink)
                .lineLimit(small ? 4 : 2)
                .minimumScaleFactor(0.82)
                .frame(maxWidth: .infinity, alignment: .leading)
                .layoutPriority(1)
            Spacer(minLength: 0)

            if small {
                HStack(spacing: Theme.Space.xs) {
                    Text("widget.today").lineLimit(1)
                    Image(systemName: "arrow.up.right").font(Theme.Fonts.eyebrow).accessibilityHidden(true)
                }
                .font(Theme.Fonts.caption.weight(.semibold))
                .foregroundStyle(accent)
                .widgetAccentable()
            } else {
                HStack(spacing: Theme.Space.s) {
                    destination(.today, title: "widget.today", symbol: "play.fill", accessibility: "widget.access.today")
                    destination(.review, title: "widget.review", symbol: "arrow.counterclockwise", accessibility: "widget.access.review")
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    private func destination(_ route: StudyWidgetRoute, title: LocalizedStringKey,
                             symbol: String, accessibility: LocalizedStringKey) -> some View {
        Link(destination: route.url) {
            HStack(spacing: Theme.Space.xs) {
                Image(systemName: symbol).font(Theme.Fonts.eyebrow).accessibilityHidden(true)
                Text(title).lineLimit(1)
            }
            .font(Theme.Fonts.caption.weight(.semibold))
            .foregroundStyle(route == .today ? accent : Theme.ink)
            .padding(.horizontal, Theme.Space.m).padding(.vertical, Theme.Space.s - 2)
            .background(Capsule().fill(Theme.soft(route == .today ? accent : Theme.ink)))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(accessibility))
        .widgetAccentable(route == .today)
    }
}
