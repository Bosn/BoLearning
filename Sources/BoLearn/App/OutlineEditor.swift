import BoLearnCore
import SwiftUI

private struct OutlineWindowSizeKey: EnvironmentKey {
    static let defaultValue = CGSize(width: 900, height: 580)
}

extension EnvironmentValues {
    var outlineWindowSize: CGSize {
        get { self[OutlineWindowSizeKey.self] }
        set { self[OutlineWindowSizeKey.self] = newValue }
    }
}

struct OutlineSheetFrame: ViewModifier {
    @Environment(\.outlineWindowSize) private var windowSize
    var compact = false

    func body(content: Content) -> some View {
        let availableWidth = max(1, windowSize.width - 32)
        let availableHeight = max(1, windowSize.height - 44)
        content.frame(width: compact ? min(760, availableWidth) : availableWidth,
                      height: compact ? min(600, availableHeight) : availableHeight)
    }
}

/// Fails when a course lacks what the library needs to show and teach it.
func validateEditableOutline(_ course: Course) throws {
    func filled(_ text: String) -> Bool { !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    guard filled(course.title), filled(course.goal), course.criteria.contains(where: filled),
        !course.chapters.isEmpty, !course.branches.isEmpty,
        course.branches.allSatisfy({ filled($0.title) && $0.levels.allSatisfy(filled) }),
        course.chapters.allSatisfy({ filled($0.title) && !$0.lessons.isEmpty }),
        course.lessons.allSatisfy({ filled($0.title) && !$0.points.isEmpty }),
        course.points.allSatisfy({ filled($0.title) })
    else { throw AppFailure("app.courseIncomplete") }
}

/// The outline as it will be saved: blank completion criteria left by the editor are dropped.
func outlineForSaving(_ course: Course) -> Course {
    var result: Course = course
    result.criteria = course.criteria.filter { !$0.trimmedForInput.isEmpty }
    return result
}

/// The outline itself: the route to read, or the cards to edit it.
struct OutlineForm: View {
    @Binding var course: Course
    let editable: Bool
    @Binding var collapsed: Set<UUID>

    var body: some View {
        if editable {
            OutlineEditorCards(course: $course, collapsed: $collapsed)
        } else {
            OutlineRoute(course: course, collapsed: $collapsed)
        }
    }
}

struct OutlineDisclosureTitle: View {
    let title: String
    let id: UUID
    let font: Font
    @Binding var collapsed: Set<UUID>
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let isCollapsed = collapsed.contains(id)
        Button {
            withAnimation(Theme.change(reduceMotion)) {
                if isCollapsed { collapsed.remove(id) } else { collapsed.insert(id) }
            }
        } label: {
            HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s) {
                Image(systemName: "chevron.right")
                    .font(Theme.Fonts.caption.weight(.semibold))
                    .foregroundStyle(Theme.inkTertiary)
                    .rotationEffect(.degrees(isCollapsed ? 0 : 90))
                    .frame(width: 12)
                Text(verbatim: title)
                    .font(font)
                    .foregroundStyle(Theme.ink)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: title))
        .accessibilityValue(Text(L(isCollapsed ? "app.outlineCollapsed" : "app.outlineExpanded")))
    }
}

struct InlineOrderButton: View {
    let symbol: String
    let key: String
    let action: () -> Void
    init(_ symbol: String, _ key: String, action: @escaping () -> Void) {
        self.symbol = symbol
        self.key = key
        self.action = action
    }
    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(Theme.Fonts.callout)
                .frame(width: 24, height: 24)
                .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .foregroundStyle(Theme.inkSecondary)
        .help(L(key)).accessibilityLabel(L(key)).accessibilityIdentifier(key)
    }
}

func levelName(_ level: Int) -> String {
    L(
        ["app.unlit", "app.novice", "app.familiar", "app.proficient", "app.master", "app.expert"][
            max(0, min(5, level))])
}

enum CourseOutlineMode: Identifiable {
    case viewing, editing
    var id: Self { self }
}

/// A saved course's outline: read it with the structure check beside it, or edit it and save.
struct CourseOutlineSheet: View {
    @ObservedObject var store: LearningStore
    @State var draft: Course
    @State var mode: CourseOutlineMode
    @Environment(\.dismiss) var dismiss
    @State private var collapsed = Set<UUID>()
    @State private var error: String?

    var body: some View {
        CreateSheetLayout {
            header
        } content: {
            OutlineBoard(course: $draft, editing: mode == .editing, locked: false, settings: store.planSettings,
                         eyebrow: L("app.outline"), collapsed: $collapsed)
        } footer: {
            footer
        }
        .modifier(OutlineSheetFrame())
        .interactionSurface(.outline)
        .problem($error)
    }

    private var header: some View {
        HStack(alignment: .center, spacing: Theme.Space.m) {
            VStack(alignment: .leading, spacing: 2) {
                Text(L(mode == .editing ? "app.editOutline" : "app.outline"))
                    .font(Theme.Fonts.title3)
                    .foregroundStyle(Theme.ink)
                Text(verbatim: draft.title)
                    .font(Theme.Fonts.callout)
                    .foregroundStyle(Theme.inkSecondary)
                    .lineLimit(1)
            }
            Spacer(minLength: Theme.Space.m)
            usage
        }
    }

    private var usage: some View {
        let generation: StudyEvent? = store.events.last { $0.kind == "generatedOutline" && $0.courseID == draft.id }
        return TokenUsageLabel(eventDetails: generation?.details ?? [:])
    }

    private var footer: some View {
        HStack(spacing: Theme.Space.m) {
            Button(L(mode == .editing ? "app.cancel" : "app.close")) { dismiss() }
                .buttonStyle(.boSecondary)
                .keyboardShortcut(.cancelAction)
            Spacer(minLength: Theme.Space.m)
            if mode == .editing {
                Text(L("creator.outlineSheet.saveNote"))
                    .font(Theme.Fonts.caption)
                    .foregroundStyle(Theme.inkTertiary)
                    .lineLimit(2)
                Button(L("app.saveCourse"), action: save)
                    .buttonStyle(.boPrimary)
                    .keyboardShortcut("s", modifiers: .command)
            } else {
                Button {
                    mode = .editing
                } label: {
                    Label(L("app.editOutline"), systemImage: "pencil")
                }
                .buttonStyle(.boPrimary)
            }
        }
    }

    private func save() {
        let course: Course = outlineForSaving(draft)
        do {
            try validateEditableOutline(course)
            try store.save(course, regenerationRequest: L("app.editOutline"))
            dismiss()
        } catch { self.error = error.localizedDescription }
    }
}
