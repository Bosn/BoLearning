import BoLearnCore
import SwiftUI

/// Minutes studied each day of the last 16 weeks, one column per week, in steps of jade.
struct StudyHeatMap: View {
    let days: [DailySeconds]
    let calendar: Calendar

    private static let cell: CGFloat = 15
    private static let gap: CGFloat = 4

    private var weeks: [[DailySeconds?]] {
        var result: [[DailySeconds?]] = []
        var index: Int = 0
        while index < days.count {
            var week: [DailySeconds?] = []
            for offset in 0..<7 {
                let position: Int = index + offset
                week.append(position < days.count ? days[position] : nil)
            }
            result.append(week)
            index += 7
        }
        return result
    }

    var body: some View {
        let columns: [[DailySeconds?]] = weeks
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            HStack(alignment: .top, spacing: Theme.Space.s) {
                weekdayLabels
                VStack(alignment: .leading, spacing: Theme.Space.xs) {
                    monthLabels(columns)
                    grid(columns)
                }
            }
            legend
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L("insights.heat.title"))
        .accessibilityValue(spokenSummary)
    }

    private func grid(_ columns: [[DailySeconds?]]) -> some View {
        HStack(alignment: .top, spacing: Self.gap) {
            ForEach(Array(columns.enumerated()), id: \.offset) { column in
                VStack(spacing: Self.gap) {
                    ForEach(Array(column.element.enumerated()), id: \.offset) { entry in
                        HeatCell(day: entry.element, size: Self.cell)
                    }
                }
            }
        }
    }

    private func monthLabels(_ columns: [[DailySeconds?]]) -> some View {
        HStack(alignment: .top, spacing: Self.gap) {
            ForEach(Array(columns.enumerated()), id: \.offset) { column in
                Color.clear
                    .frame(width: Self.cell, height: 14)
                    .overlay(alignment: .leading) {
                        Text(monthLabel(columns, at: column.offset))
                            .font(Theme.Fonts.caption)
                            .foregroundStyle(Theme.inkTertiary)
                            .fixedSize()
                    }
            }
        }
    }

    private func monthLabel(_ columns: [[DailySeconds?]], at index: Int) -> String {
        guard let first = columns[index].compactMap({ $0 }).first else { return "" }
        let month: Int = calendar.component(.month, from: first.day)
        if index > 0, let previous = columns[index - 1].compactMap({ $0 }).first,
           calendar.component(.month, from: previous.day) == month {
            return ""
        }
        if index == 0 && calendar.component(.day, from: first.day) > 21 { return "" }
        return first.day.formatted(.dateTime.month(.abbreviated).locale(Presentation.locale))
    }

    private var weekdayLabels: some View {
        let symbols: [String] = weekdaySymbols
        return VStack(alignment: .trailing, spacing: Self.gap) {
            Color.clear.frame(width: 1, height: 14)
            ForEach(0..<7, id: \.self) { row in
                Text(verbatim: row % 2 == 0 ? symbols[row] : "")
                    .font(Theme.Fonts.caption)
                    .foregroundStyle(Theme.inkTertiary)
                    .frame(height: Self.cell)
                    .lineLimit(1)
                    .fixedSize()
            }
        }
    }

    /// Short weekday names in the order the rows run.
    private var weekdaySymbols: [String] {
        let formatter = DateFormatter()
        formatter.locale = Presentation.locale
        let names: [String] = formatter.shortStandaloneWeekdaySymbols ?? []
        let first: Int = calendar.firstWeekday
        return (0..<7).map { row in
            let index: Int = (first - 1 + row) % 7
            return names.indices.contains(index) ? names[index] : ""
        }
    }

    private var legend: some View {
        HStack(spacing: Theme.Space.xs) {
            Text(L("insights.heat.less"))
                .font(Theme.Fonts.caption)
                .foregroundStyle(Theme.inkTertiary)
            ForEach(0..<5, id: \.self) { level in
                RoundedRectangle(cornerRadius: 3, style: .continuous)
                    .fill(HeatCell.color(level))
                    .frame(width: 11, height: 11)
            }
            Text(L("insights.heat.more"))
                .font(Theme.Fonts.caption)
                .foregroundStyle(Theme.inkTertiary)
            Spacer(minLength: Theme.Space.m)
            Text(L("insights.heat.steps"))
                .font(Theme.Fonts.caption)
                .foregroundStyle(Theme.inkTertiary)
                .lineLimit(1)
        }
    }

    private var spokenSummary: String {
        let studied: Int = days.filter { $0.seconds >= StudyTime.minimumStudySeconds }.count
        let total: Double = days.reduce(0) { $0 + $1.seconds }
        return LF("insights.heat.summary", studied, days.count, Presentation.duration(total))
    }
}

private struct HeatCell: View {
    let day: DailySeconds?
    let size: CGFloat

    static func color(_ level: Int) -> Color {
        switch level {
        case 0: return Theme.track
        case 1: return Theme.jade.opacity(0.28)
        case 2: return Theme.jade.opacity(0.52)
        case 3: return Theme.jade.opacity(0.76)
        default: return Theme.jade
        }
    }

    var body: some View {
        let level: Int = day.map { InsightsSnapshot.heatLevel(seconds: $0.seconds) } ?? 0
        RoundedRectangle(cornerRadius: 3, style: .continuous)
            .fill(day == nil ? Color.clear : Self.color(level))
            .frame(width: size, height: size)
            .help(tooltip)
    }

    private var tooltip: String {
        guard let day else { return "" }
        return Presentation.date(day.day) + " · " + Presentation.duration(day.seconds)
    }
}

/// The last 14 days as bars stacked by course in the courses' tints, with the daily goal as a line.
struct RecentStudyBars: View {
    let days: [Date]
    let courses: [CourseInsight]
    let goalMinutes: Int

    private static let height: CGFloat = 150

    private var studied: [CourseInsight] { courses.filter { $0.recent.contains { $0 > 0 } } }

    private var peakMinutes: Double {
        var peak: Double = Double(goalMinutes)
        for index in days.indices {
            let total: Double = studied.reduce(0) { $0 + ($1.recent.indices.contains(index) ? $1.recent[index] : 0) }
            peak = max(peak, total / 60)
        }
        return max(1, peak * 1.1)
    }

    var body: some View {
        let peak: Double = peakMinutes
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            ZStack(alignment: .bottomLeading) {
                goalLine(peak: peak)
                HStack(alignment: .bottom, spacing: Theme.Space.s) {
                    ForEach(Array(days.enumerated()), id: \.offset) { entry in
                        RecentDayColumn(index: entry.offset, day: entry.element, courses: studied, peak: peak,
                                        height: Self.height, isToday: entry.offset == days.count - 1)
                    }
                }
            }
            .frame(height: Self.height + 36, alignment: .bottom)
            legend
        }
    }

    private func goalLine(peak: Double) -> some View {
        let offset: CGFloat = CGFloat(Double(goalMinutes) / peak) * Self.height
        return HStack(spacing: Theme.Space.xs) {
            Rectangle()
                .fill(Theme.ink.opacity(0.35))
                .frame(height: 1)
            Text(LF("insights.recent.goal", goalMinutes))
                .font(Theme.Fonts.caption)
                .foregroundStyle(Theme.inkTertiary)
                .fixedSize()
        }
        .padding(.bottom, offset + 36)
        .accessibilityHidden(true)
    }

    private var legend: some View {
        HStack(spacing: Theme.Space.l) {
            ForEach(studied) { insight in
                HStack(spacing: Theme.Space.xs) {
                    RoundedRectangle(cornerRadius: 2).fill(Theme.tint(for: insight.id)).frame(width: 10, height: 10)
                    Text(verbatim: insight.course.title)
                        .font(Theme.Fonts.caption)
                        .foregroundStyle(Theme.inkSecondary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
                .frame(maxWidth: 220, alignment: .leading)
            }
            Spacer(minLength: 0)
        }
        .accessibilityHidden(true)
    }
}

private struct RecentDayColumn: View {
    let index: Int
    let day: Date
    let courses: [CourseInsight]
    let peak: Double
    let height: CGFloat
    let isToday: Bool

    private func seconds(_ insight: CourseInsight) -> Double {
        insight.recent.indices.contains(index) ? insight.recent[index] : 0
    }

    var body: some View {
        let total: Double = courses.reduce(0) { $0 + seconds($1) }
        VStack(spacing: Theme.Space.xs) {
            VStack(spacing: 1) {
                ForEach(Array(courses.reversed())) { insight in
                    let value: Double = seconds(insight)
                    if value > 0 {
                        Rectangle()
                            .fill(Theme.tint(for: insight.id))
                            .frame(height: max(2, CGFloat(value / 60 / peak) * height))
                    }
                }
            }
            .frame(maxWidth: 26)
            .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
            .frame(height: height, alignment: .bottom)
            labels
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(Presentation.date(day)))
        .accessibilityValue(Text(Presentation.duration(total)))
    }

    private var labels: some View {
        VStack(spacing: 0) {
            Text(verbatim: day.formatted(.dateTime.weekday(.narrow).locale(Presentation.locale)))
                .font(Theme.Fonts.caption.weight(isToday ? .bold : .regular))
                .foregroundStyle(isToday ? Theme.jade : Theme.inkTertiary)
            Text(verbatim: day.formatted(.dateTime.day().locale(Presentation.locale)))
                .font(Theme.Fonts.caption.monospacedDigit())
                .foregroundStyle(Theme.inkTertiary)
        }
        .lineLimit(1)
        .frame(height: 32)
    }
}
