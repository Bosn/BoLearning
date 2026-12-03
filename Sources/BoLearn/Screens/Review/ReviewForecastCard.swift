import SwiftUI

/// The next 14 days as bars of items falling due, today marked.
struct ReviewForecastCard: View {
    let counts: [Int]
    let now: Date

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.l) {
            SectionTitle(L("review.forecast.title"), subtitle: L("review.forecast.note"))
            chart
                .frame(maxWidth: .infinity, alignment: .leading)
                .card(padding: Theme.Space.xl)
        }
    }

    private var peak: Int { max(1, counts.max() ?? 0) }

    private var chart: some View {
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            HStack(alignment: .bottom, spacing: Theme.Space.s) {
                ForEach(Array(counts.enumerated()), id: \.offset) { entry in
                    ReviewForecastColumn(offset: entry.offset, count: entry.element, peak: peak,
                                         day: day(entry.offset))
                }
            }
            .frame(height: 168)
            Text(LC("review.forecast.total", counts.reduce(0, +)))
                .font(Theme.Fonts.caption)
                .foregroundStyle(Theme.inkTertiary)
        }
    }

    private func day(_ offset: Int) -> Date {
        Calendar.current.date(byAdding: .day, value: offset, to: Calendar.current.startOfDay(for: now)) ?? now
    }
}

private struct ReviewForecastColumn: View {
    let offset: Int
    let count: Int
    let peak: Int
    let day: Date

    private static let barHeight: CGFloat = 112
    private var isToday: Bool { offset == 0 }

    var body: some View {
        VStack(spacing: Theme.Space.xs) {
            Spacer(minLength: 0)
            Text(verbatim: count > 0 ? String(count) : "")
                .font(Theme.Fonts.caption.weight(isToday ? .bold : .regular).monospacedDigit())
                .foregroundStyle(isToday ? Theme.ink : Theme.inkSecondary)
            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .fill(fill)
                .frame(height: height)
            labels
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(isToday ? L("review.when.today") : ReviewWords.day(day)))
        .accessibilityValue(LC("review.count.items", count))
    }

    private var height: CGFloat {
        guard count > 0 else { return 3 }
        let share: CGFloat = CGFloat(count) / CGFloat(peak)
        return max(6, share * Self.barHeight)
    }

    private var fill: Color {
        if count == 0 { return Theme.track }
        return isToday ? Theme.review : Theme.review.opacity(0.45)
    }

    private var labels: some View {
        VStack(spacing: 0) {
            Text(isToday ? L("review.forecast.today") : day.formatted(.dateTime.weekday(.narrow).locale(Presentation.locale)))
                .font(Theme.Fonts.caption.weight(isToday ? .bold : .regular))
                .foregroundStyle(isToday ? Theme.review : Theme.inkTertiary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(verbatim: day.formatted(.dateTime.day().locale(Presentation.locale)))
                .font(Theme.Fonts.caption.monospacedDigit())
                .foregroundStyle(Theme.inkTertiary)
                .lineLimit(1)
        }
        .frame(height: 32)
    }
}
