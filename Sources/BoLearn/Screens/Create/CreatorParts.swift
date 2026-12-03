import SwiftUI

/// The description step's actions: the one primary action, and a way back to an outline already designed.
struct CreatorDescribeFooter: View {
    let hasOutline: Bool
    let running: Bool
    let canDesign: Bool
    let needsModel: Bool
    let toOutline: () -> Void
    let design: () -> Void

    var body: some View {
        HStack(spacing: Theme.Space.m) {
            if hasOutline && !running {
                Button(action: toOutline) {
                    Label(L("creator.describe.toOutline"), systemImage: "arrow.right")
                }
                .buttonStyle(.boSecondary)
            } else {
                note
            }
            Spacer(minLength: Theme.Space.m)
            if !running {
                KeyCap("⌘↩")
                    .accessibilityHidden(true)
                Button(action: design) {
                    Label(L("creator.describe.design"), systemImage: "sparkles")
                }
                .buttonStyle(.boPrimaryLarge)
                .keyboardShortcut(.return, modifiers: .command)
                .disabled(!canDesign)
                .accessibilityIdentifier("creator.describe.design")
            }
        }
    }

    private var note: some View {
        Text(L(noteKey))
            .font(Theme.Fonts.caption)
            .foregroundStyle(Theme.inkTertiary)
            .lineLimit(2)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var noteKey: String {
        if running { return "creator.describe.runningNote" }
        return needsModel ? "creator.describe.needsModel" : "creator.describe.savedNote"
    }
}

/// The review step's actions: back to the description, the latest request's token usage, and start.
struct CreatorReviewFooter: View {
    let details: [String: String]
    let locked: Bool
    let back: () -> Void
    let start: () -> Void

    var body: some View {
        HStack(spacing: Theme.Space.m) {
            Button(action: back) {
                Label(L("app.back"), systemImage: "chevron.left")
            }
            .buttonStyle(.boSecondary)
            .disabled(locked)
            VStack(alignment: .leading, spacing: 1) {
                Text(L("creator.review.lastRequest"))
                    .font(Theme.Fonts.caption)
                    .foregroundStyle(Theme.inkTertiary)
                TokenUsageLabel(eventDetails: details)
                    .accessibilityIdentifier("creator.usage")
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: Theme.Space.m)
            Text(L("creator.review.startNote"))
                .font(Theme.Fonts.caption)
                .foregroundStyle(Theme.inkTertiary)
                .lineLimit(2)
                .multilineTextAlignment(.trailing)
                .frame(maxWidth: 220, alignment: .trailing)
            Button(action: start) {
                Label(L("creator.review.start"), systemImage: "arrow.right")
            }
            .buttonStyle(.boPrimaryLarge)
            .keyboardShortcut(.return, modifiers: .command)
            .disabled(locked)
            .accessibilityIdentifier("creator.review.start")
        }
    }
}

/// Asking the model to change the outline in a sentence, and taking the last change back.
struct CreatorAskCard: View {
    @Binding var request: String
    var focus: FocusState<CreatorField?>.Binding
    let canRevise: Bool
    let canUndo: Bool
    let revise: () -> Void
    let undo: () -> Void

    private var suggestions: [String] {
        [L("creator.ask.suggestion1"), L("creator.ask.suggestion2"), L("creator.ask.suggestion3"),
         L("creator.ask.suggestion4")]
    }

    private var hasRequest: Bool { !request.trimmedForInput.isEmpty }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            CreateCardHeader(L("creator.ask.title"))
            CreateTextWell(placeholder: L("creator.ask.placeholder"), text: $request, lines: 2...5,
                           focused: focus.wrappedValue == .request, label: L("creator.ask.title"))
                .focused(focus, equals: .request)
                .accessibilityIdentifier("creator.ask.request")
            ChipFlow(spacing: Theme.Space.xs + 2) {
                ForEach(suggestions, id: \.self) { suggestion in
                    Button(suggestion) { add(suggestion) }
                        .buttonStyle(.boChip(selected: false))
                        .controlSize(.small)
                }
            }
            actions
            if !canRevise {
                Text(L("creator.ask.needsModel"))
                    .font(Theme.Fonts.caption)
                    .foregroundStyle(Theme.inkTertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(padding: Theme.Space.l + 2)
    }

    private var actions: some View {
        HStack(spacing: Theme.Space.s) {
            Button(action: revise) {
                Label(L("creator.ask.revise"), systemImage: "arrow.triangle.2.circlepath")
            }
            .buttonStyle(.boSecondary)
            .disabled(!canRevise || !hasRequest)
            .accessibilityIdentifier("creator.ask.revise")
            Spacer(minLength: Theme.Space.s)
            if canUndo {
                Button(action: undo) {
                    Label(L("creator.ask.undo"), systemImage: "arrow.uturn.backward")
                }
                .buttonStyle(.boGhost)
                .help(L("creator.ask.undoHelp"))
                .accessibilityIdentifier("creator.ask.undo")
            }
        }
    }

    private func add(_ suggestion: String) {
        let current: String = request.trimmedForInput
        request = current.isEmpty ? suggestion : current + "\n" + suggestion
    }
}
