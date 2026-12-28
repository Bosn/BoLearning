import AppKit
import SwiftUI

/// A plain-text AppKit editor with color applied only to its layout.
struct SyntaxCodeEditor: NSViewRepresentable {
    @Binding var text: String
    let language: String
    let label: String
    let locked: Bool
    let minimumHeight: CGFloat
    @Environment(\.colorScheme) private var colorScheme

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSScrollView {
        let editor = CodeTextView(usingTextLayoutManager: false)
        editor.configureForSource()
        editor.delegate = context.coordinator

        let scroll = NSScrollView()
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.documentView = editor
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        guard let editor = scroll.documentView as? CodeTextView else { return }
        let coordinator = context.coordinator
        let languageChanged = coordinator.parent.language != language
        coordinator.parent = self
        scroll.appearance = NSAppearance(named: colorScheme == .dark ? .darkAqua : .aqua)
        editor.isEditable = !locked
        editor.setAccessibilityLabel(label)
        if !editor.string.utf8.elementsEqual(text.utf8) {
            editor.string = text
            coordinator.refreshHighlighting(in: editor)
        } else if languageChanged {
            coordinator.refreshHighlighting(in: editor)
        }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView scroll: NSScrollView, context: Context) -> CGSize? {
        guard let width = proposal.width, let editor = scroll.documentView as? CodeTextView,
              let container = editor.textContainer, let layout = editor.layoutManager else { return nil }
        let inset = editor.textContainerInset
        container.containerSize.width = max(1, width - 2 * inset.width)
        layout.ensureLayout(for: container)
        let textHeight = max(layout.usedRect(for: container).maxY, layout.extraLineFragmentUsedRect.maxY)
        let height = ceil(textHeight + 2 * inset.height)
        return CGSize(width: width, height: max(minimumHeight, min(proposal.height ?? height, height)))
    }

    static func dismantleNSView(_ scroll: NSScrollView, coordinator: Coordinator) {
        coordinator.highlightTask?.cancel()
    }

    @MainActor
    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: SyntaxCodeEditor
        var highlightTask: Task<Void, Never>?

        init(_ parent: SyntaxCodeEditor) { self.parent = parent }

        func textDidChange(_ notification: Notification) {
            guard let editor = notification.object as? CodeTextView else { return }
            parent.text = editor.string
            refreshHighlighting(in: editor, debounce: true)
        }

        func refreshHighlighting(in editor: CodeTextView, debounce: Bool = false) {
            highlightTask?.cancel()
            let input = CodeHighlighting.Input(language: parent.language, source: editor.string)
            highlightTask = Task { [weak editor] in
                if debounce {
                    do { try await Task.sleep(for: .milliseconds(90)) } catch { return }
                }
                let highlighted = await CodeHighlighting.shared.highlight(input)
                guard !Task.isCancelled, let editor, editor.string.utf8.elementsEqual(input.source.utf8) else { return }
                editor.displayHighlight(highlighted)
            }
        }
    }
}

final class CodeTextView: NSTextView {
    func configureForSource() {
        isRichText = false
        importsGraphics = false
        allowsUndo = true
        drawsBackground = false
        font = Theme.Fonts.nativeCode
        textColor = NSColor(Theme.ink)
        insertionPointColor = NSColor(Theme.ink)
        textContainerInset = NSSize(width: Theme.Space.s, height: Theme.Space.s)
        textContainer?.lineFragmentPadding = 0
        textContainer?.widthTracksTextView = true
        isVerticallyResizable = true
        autoresizingMask = [.width]
        maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        isAutomaticTextCompletionEnabled = false
        inlinePredictionType = .no
        if #available(macOS 15, *) { mathExpressionCompletionType = .no }
        isAutomaticSpellingCorrectionEnabled = false
        isContinuousSpellCheckingEnabled = false
        isGrammarCheckingEnabled = false
        isAutomaticQuoteSubstitutionEnabled = false
        isAutomaticDashSubstitutionEnabled = false
        isAutomaticTextReplacementEnabled = false
        isAutomaticLinkDetectionEnabled = false
        isAutomaticDataDetectionEnabled = false
        smartInsertDeleteEnabled = false
    }

    override func complete(_ sender: Any?) {}

    func displayHighlight(_ highlighted: AttributedString?) {
        guard let layout = layoutManager else { return }
        let range = NSRange(location: 0, length: string.utf16.count)
        layout.removeTemporaryAttribute(.foregroundColor, forCharacterRange: range)
        guard let highlighted else { return }
        var offset = 0
        for run in highlighted.runs {
            let length = String(highlighted[run.range].characters).utf16.count
            if let color = run.foregroundColor {
                layout.addTemporaryAttribute(.foregroundColor, value: NSColor(color),
                                             forCharacterRange: NSRange(location: offset, length: length))
            }
            offset += length
        }
    }
}
