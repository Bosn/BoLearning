import BoLearnCore
import SwiftUI

/// A course's mark: its symbol on a rounded square in the course's tint.
struct HomeCourseMark: View {
    let course: Course
    var size: CGFloat = 36

    var body: some View {
        IconBadge(systemImage: Self.symbol(for: course), tint: Theme.tint(for: course.id), size: size)
    }

    static func symbol(for course: Course) -> String {
        course.targetLanguage == nil ? "book.closed.fill" : "character.book.closed.fill"
    }
}

/// A main column and a side column of fixed width when the page is wide enough; otherwise the side column follows
/// below the main one.
struct HomeColumns<Main: View, Side: View>: View {
    let wide: Bool
    var sideWidth: CGFloat = 300
    @ViewBuilder let main: () -> Main
    @ViewBuilder let side: () -> Side

    var body: some View {
        if wide {
            HStack(alignment: .top, spacing: Theme.Space.xl) {
                main().frame(maxWidth: .infinity, alignment: .topLeading)
                side().frame(width: sideWidth, alignment: .topLeading)
            }
        } else {
            VStack(alignment: .leading, spacing: Theme.Space.xl) {
                main()
                side()
            }
        }
    }
}

/// Page geometry shared by the three screens: the content width a window offers and whether it holds two columns.
enum HomeLayout {
    /// Content narrower than this stacks the side column under the main one.
    static let twoColumnWidth: CGFloat = 720

    static func contentWidth(window: CGFloat, zenMode: Bool) -> CGFloat {
        let limit: CGFloat = zenMode ? Theme.Layout.zenPageWidth : Theme.Layout.pageWidth
        return min(limit, max(0, window - 2 * Theme.Layout.pageMargin))
    }

    static func isWide(window: CGFloat, zenMode: Bool) -> Bool {
        contentWidth(window: window, zenMode: zenMode) >= twoColumnWidth
    }

    /// "14 Jan" in the interface language.
    static func shortDate(_ date: Date) -> String {
        date.formatted(Date.FormatStyle().month(.abbreviated).day().locale(Presentation.locale))
    }

    /// "14 January" in the interface language.
    static func longDate(_ date: Date) -> String {
        date.formatted(Date.FormatStyle().month(.wide).day().locale(Presentation.locale))
    }
}

/// A hairline between rows.
struct HomeHairline: View {
    var body: some View {
        Rectangle().fill(Theme.hairline).frame(height: 1)
    }
}
