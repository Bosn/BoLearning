import BoLearnCore
import SwiftUI

extension MemoryLevel {
    /// From the first answer to long-term memory.
    static let ordered: [MemoryLevel] = [.new, .learning, .reviewing, .mastered]

    var tint: Color {
        switch self {
        case .new: return Theme.inkTertiary
        case .learning: return Theme.caution
        case .reviewing: return Theme.review
        case .mastered: return Theme.success
        }
    }

    var symbol: String {
        switch self {
        case .new: return "circle.dashed"
        case .learning: return "arrow.uturn.backward.circle"
        case .reviewing: return "arrow.triangle.2.circlepath"
        case .mastered: return "checkmark.seal"
        }
    }
}

/// How a course's knowledge points split across the memory levels: a segmented bar and a legend with the counts.
struct MemorySplitBar: View {
    let counts: MemoryCounts
    var showsLegend: Bool = true

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            bar
            if showsLegend {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: Theme.Space.m) { legendItems }
                    LazyVGrid(columns: [GridItem(.flexible(), alignment: .leading), GridItem(.flexible(), alignment: .leading)],
                              alignment: .leading, spacing: Theme.Space.xs) { legendItems }
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L("review.memory.label"))
        .accessibilityValue(spokenValue)
    }

    private var bar: some View {
        GeometryReader { proxy in
            HStack(spacing: 2) {
                if counts.total == 0 {
                    Capsule(style: .continuous).fill(Theme.track)
                } else {
                    ForEach(Array(MemoryLevel.ordered.enumerated()), id: \.offset) { entry in
                        segment(entry.element, width: proxy.size.width)
                    }
                }
            }
        }
        .frame(height: 8)
    }

    @ViewBuilder
    private func segment(_ level: MemoryLevel, width: CGFloat) -> some View {
        let count: Int = counts[level]
        if count > 0 {
            let share: CGFloat = CGFloat(count) / CGFloat(max(1, counts.total))
            let color: Color = level == .new ? Theme.track : level.tint
            Capsule(style: .continuous)
                .fill(color)
                .frame(width: max(4, share * width - 2))
        }
    }

    @ViewBuilder
    private var legendItems: some View {
        ForEach(Array(MemoryLevel.ordered.enumerated()), id: \.offset) { entry in
            MemoryLegendItem(level: entry.element, count: counts[entry.element])
        }
    }

    private var spokenValue: String {
        let parts: [String] = MemoryLevel.ordered.map { level in
            LF("review.memory.part", level.title, counts[level])
        }
        return parts.joined(separator: ", ")
    }
}

/// One memory level with its count, for legends.
struct MemoryLegendItem: View {
    let level: MemoryLevel
    var count: Int? = nil

    var body: some View {
        HStack(spacing: Theme.Space.xs) {
            Image(systemName: level.symbol)
                .font(Theme.Fonts.caption)
                .foregroundStyle(level.tint)
                .accessibilityHidden(true)
            Text(level.title)
                .font(Theme.Fonts.caption)
                .foregroundStyle(Theme.inkSecondary)
            if let count {
                Text(verbatim: String(count))
                    .font(Theme.Fonts.caption.weight(.semibold).monospacedDigit())
                    .foregroundStyle(Theme.ink)
            }
        }
        .lineLimit(1)
        .fixedSize()
    }
}

/// A course's mark, as the rest of the app draws it: a book on the course's tint.
struct CourseMark: View {
    let course: Course
    var size: CGFloat = 36

    var body: some View {
        let symbol: String = course.targetLanguage == nil ? "book.closed.fill" : "character.book.closed.fill"
        IconBadge(systemImage: symbol, tint: Theme.tint(for: course.id), size: size)
    }
}
