import AppKit
import SwiftUI

struct TutorResizeHandle: View {
    let width: CGFloat
    let change: (CGFloat) -> Void
    let finish: (CGFloat) -> Void
    @State private var startWidth: CGFloat?
    @State private var hovering = false

    var body: some View {
        Rectangle()
            .fill(.clear)
            .frame(width: Theme.Layout.tutorResizeWidth)
            .overlay { Rectangle().fill(hovering ? Theme.jade : Theme.hairline).frame(width: 1) }
            .contentShape(Rectangle())
            .onHover { inside in
                hovering = inside
                (inside ? NSCursor.resizeLeftRight : .arrow).set()
            }
            .gesture(DragGesture(minimumDistance: 1, coordinateSpace: .global)
                .onChanged { value in
                    if startWidth == nil { startWidth = width }
                    change((startWidth ?? width) - value.translation.width)
                }
                .onEnded { value in
                    finish(clamped((startWidth ?? width) - value.translation.width))
                    startWidth = nil
                })
            .help(L("tutor.resize"))
            .accessibilityLabel(L("tutor.resize"))
            .accessibilityIdentifier("tutor.resize")
            .accessibilityAdjustableAction { direction in
                switch direction {
                case .increment: finish(clamped(width + Theme.Space.xxxl))
                case .decrement: finish(clamped(width - Theme.Space.xxxl))
                @unknown default: break
                }
            }
    }

    private func clamped(_ proposed: CGFloat) -> CGFloat {
        min(Theme.Layout.tutorMaximumWidth, max(Theme.Layout.tutorMinimumWidth, proposed))
    }
}
