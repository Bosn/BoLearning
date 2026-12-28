import AppKit
import BoLearnCore
import SwiftUI

/// Draws the blocks from `MarkdownDocument` at the reading measure. The caller provides the scroll view;
/// top-level blocks are built lazily, so long lessons stay smooth.
struct MarkdownView: View {
    private let blocks: [MarkdownBlock]
    private let lazy: Bool
    private let paragraphStyle: MarkdownParagraphStyle
    /// Paths of the checks whose answers are showing. Kept here, not in each card, so it survives scrolling.
    @State private var revealed: Set<String> = []

    /// Parses once per distinct text; repeated body evaluations reuse the cached blocks.
    init(text: String, lazy: Bool = true, paragraphStyle: MarkdownParagraphStyle = .reading) {
        self.lazy = lazy
        self.paragraphStyle = paragraphStyle
        blocks = MarkdownBlockCache.blocks(for: text)
    }

    init(blocks: [MarkdownBlock]) {
        lazy = true
        paragraphStyle = .reading
        self.blocks = blocks
    }

    var hasFencedCode: Bool { Self.hasFencedCode(in: blocks) }

    private static func hasFencedCode(in blocks: [MarkdownBlock]) -> Bool {
        blocks.contains { block in
            switch block {
            case .code: return true
            case let .list(_, _, items): return items.contains(where: hasFencedCode(in:))
            case let .quote(children), let .callout(_, _, children): return hasFencedCode(in: children)
            case let .check(_, answer): return hasFencedCode(in: answer)
            default: return false
            }
        }
    }

    var body: some View {
        Group {
            if lazy {
                LazyVStack(alignment: .leading, spacing: 0) { renderedBlocks }
            } else {
                VStack(alignment: .leading, spacing: 0) { renderedBlocks }
            }
        }
        .frame(maxWidth: Theme.Layout.readingWidth, alignment: .leading)
        .foregroundStyle(Theme.ink)
        .textSelection(.enabled)
        .onChange(of: blocks) { _, _ in revealed = [] }
    }

    private var renderedBlocks: some View {
        ForEach(Array(blocks.enumerated()), id: \.offset) { item in
            MarkdownBlockView(block: item.element, path: String(item.offset), listDepth: 0, revealed: $revealed,
                              paragraphStyle: paragraphStyle)
                .padding(.top, MarkdownRhythm.top(blocks, at: item.offset, nested: false))
        }
    }
}

struct MarkdownParagraphStyle {
    let font: Font
    let lineSpacing: CGFloat

    static let reading = Self(font: Theme.Fonts.reading, lineSpacing: Theme.readingLineSpacing)
}

// MARK: - Parsing cache

private final class MarkdownBlockBox {
    let blocks: [MarkdownBlock]
    init(_ blocks: [MarkdownBlock]) { self.blocks = blocks }
}

private enum MarkdownBlockCache {
    private static let storage: NSCache<NSString, MarkdownBlockBox> = {
        let cache = NSCache<NSString, MarkdownBlockBox>()
        cache.countLimit = 48
        return cache
    }()

    static func blocks(for text: String) -> [MarkdownBlock] {
        let key: NSString = text as NSString
        if let hit = storage.object(forKey: key) { return hit.blocks }
        let parsed: [MarkdownBlock] = MarkdownDocument.parse(text)
        storage.setObject(MarkdownBlockBox(parsed), forKey: key)
        return parsed
    }
}

// MARK: - Rhythm and type

/// Space above each block: more above a heading than below it, so a heading belongs to the text that follows.
enum MarkdownRhythm {
    static func top(_ blocks: [MarkdownBlock], at index: Int, nested: Bool) -> CGFloat {
        guard index > 0 else { return 0 }
        if case .heading = blocks[index - 1] { return nested ? 6 : 10 }
        let base: CGFloat = space(above: blocks[index])
        return nested ? (base * 0.6).rounded() : base
    }

    private static func space(above block: MarkdownBlock) -> CGFloat {
        switch block {
        case let .heading(level, _):
            if level <= 1 { return 40 }
            return level == 2 ? 34 : 26
        case .paragraph, .list, .quote:
            return 14
        case .code, .table, .callout, .check:
            return 22
        case .rule:
            return 28
        }
    }
}

/// Type for lesson text that the general tokens do not cover: headings inside a lesson and code set inline with
/// reading text, which needs a larger monospaced size than `Theme.Fonts.code` to match the reading x-height.
enum MarkdownType {
    static func heading(_ level: Int, text: String? = nil) -> Font {
        switch level {
        case ...1: return Theme.display(28, weight: .bold, for: text)
        case 2: return Theme.display(22, weight: .semibold, for: text)
        case 3: return .system(size: 18, weight: .semibold)
        default: return .system(size: 16, weight: .semibold)
        }
    }

    static let inlineCode: Font = .system(size: 14.5, design: .monospaced)
    static let tableInlineCode: Font = .system(size: 13, design: .monospaced)
    static let table: Font = .system(size: 14)
    static let tableHeader: Font = .system(size: 13, weight: .semibold)
}

/// Inline Markdown (emphasis, code spans, links) as an attributed string, or the plain text when parsing fails.
enum MarkdownInline {
    static func attributed(_ source: String, codeFont: Font = MarkdownType.inlineCode) -> AttributedString {
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        guard var result = try? AttributedString(markdown: source, options: options) else {
            return AttributedString(source)
        }
        for run in result.runs {
            if let intent = run.inlinePresentationIntent, intent.contains(.code) {
                result[run.range][AttributeScopes.SwiftUIAttributes.FontAttribute.self] = codeFont
                result[run.range][AttributeScopes.SwiftUIAttributes.BackgroundColorAttribute.self] = Theme.sunken
            }
            if run.link != nil {
                result[run.range][AttributeScopes.SwiftUIAttributes.ForegroundColorAttribute.self] = Theme.jade
            }
        }
        return result
    }
}

// MARK: - Blocks

private struct MarkdownBlockView: View {
    let block: MarkdownBlock
    let path: String
    let listDepth: Int
    @Binding var revealed: Set<String>
    var paragraphStyle: MarkdownParagraphStyle = .reading

    var body: some View {
        switch block {
        case let .heading(level, text):
            MarkdownHeading(level: level, text: text)
        case let .paragraph(text):
            MarkdownParagraph(text: text, style: paragraphStyle)
        case let .code(language, text):
            MarkdownCodeBlock(language: language, text: text)
        case let .list(ordered, start, items):
            MarkdownList(ordered: ordered, start: start, items: items, path: path, listDepth: listDepth, revealed: $revealed)
        case let .quote(children):
            MarkdownQuote(blocks: children, path: path, listDepth: listDepth, revealed: $revealed)
        case let .callout(kind, title, children):
            MarkdownCallout(kind: kind, title: title, blocks: children, path: path, listDepth: listDepth, revealed: $revealed)
        case let .check(question, answer):
            MarkdownCheckCard(question: question, answer: answer, path: path, isRevealed: revealBinding, revealed: $revealed)
        case let .table(table):
            MarkdownTableView(table: table)
        case .rule:
            MarkdownRule()
        }
    }

    private var revealBinding: Binding<Bool> {
        let store: Binding<Set<String>> = $revealed
        let key: String = path
        return Binding(
            get: { store.wrappedValue.contains(key) },
            set: { show in
                if show { store.wrappedValue.insert(key) } else { store.wrappedValue.remove(key) }
            })
    }
}

/// Child blocks of a list item, quote, callout or answer, with a tighter rhythm than the page.
struct MarkdownBlockStack: View {
    let blocks: [MarkdownBlock]
    let path: String
    let listDepth: Int
    @Binding var revealed: Set<String>

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(blocks.enumerated()), id: \.offset) { item in
                MarkdownBlockView(block: item.element, path: childPath(item.offset), listDepth: listDepth, revealed: $revealed)
                    .padding(.top, MarkdownRhythm.top(blocks, at: item.offset, nested: true))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func childPath(_ index: Int) -> String {
        path + "." + String(index)
    }
}

private struct MarkdownHeading: View {
    let level: Int
    let text: String

    var body: some View {
        if level >= 5 {
            Eyebrow(InlineHeadingText.plain(text), tint: Theme.inkSecondary)
                .accessibilityAddTraits(.isHeader)
        } else {
            Text(MarkdownInline.attributed(text))
                .font(MarkdownType.heading(level, text: text))
                .lineSpacing(level <= 2 ? 4 : 2)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityAddTraits(.isHeader)
        }
    }
}

/// Plain text of an inline Markdown string, for places that cannot show attributes.
enum InlineHeadingText {
    static func plain(_ text: String) -> String {
        String(MarkdownInline.attributed(text).characters)
    }
}

private struct MarkdownParagraph: View {
    let text: String
    let style: MarkdownParagraphStyle

    var body: some View {
        Text(MarkdownInline.attributed(text))
            .font(style.font)
            .lineSpacing(style.lineSpacing)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct MarkdownList: View {
    let ordered: Bool
    let start: Int
    let items: [[MarkdownBlock]]
    let path: String
    let listDepth: Int
    @Binding var revealed: Set<String>

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            ForEach(Array(items.enumerated()), id: \.offset) { item in
                HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s + 2) {
                    marker(item.offset)
                    MarkdownBlockStack(blocks: item.element, path: itemPath(item.offset), listDepth: listDepth + 1,
                                       revealed: $revealed)
                }
            }
        }
        .padding(.leading, listDepth == 0 ? Theme.Space.xs : 0)
    }

    private func itemPath(_ index: Int) -> String {
        path + "." + String(index)
    }

    private var markerWidth: CGFloat {
        guard ordered else { return 12 }
        let largest: Int = start + max(items.count - 1, 0)
        let digits: CGFloat = CGFloat(String(largest).count)
        return digits * 9 + 8
    }

    private func marker(_ index: Int) -> some View {
        Text(verbatim: markerText(index))
            .font(ordered ? Theme.Fonts.reading.monospacedDigit() : Theme.Fonts.reading)
            .foregroundStyle(ordered ? Theme.inkSecondary : Theme.inkTertiary)
            .frame(width: markerWidth, alignment: ordered ? .trailing : .center)
            .accessibilityHidden(!ordered)
    }

    private func markerText(_ index: Int) -> String {
        if ordered { return String(start + index) + "." }
        let bullets: [String] = ["\u{2022}", "\u{25E6}", "\u{25AA}"]
        return bullets[min(listDepth, bullets.count - 1)]
    }
}

private struct MarkdownQuote: View {
    let blocks: [MarkdownBlock]
    let path: String
    let listDepth: Int
    @Binding var revealed: Set<String>

    var body: some View {
        MarkdownBlockStack(blocks: blocks, path: path, listDepth: listDepth, revealed: $revealed)
            .foregroundStyle(Theme.inkSecondary)
            .padding(.leading, Theme.Space.l + 2)
            .padding(.vertical, 2)
            .overlay(alignment: .leading) {
                Capsule(style: .continuous)
                    .fill(Theme.jade.opacity(0.55))
                    .frame(width: 3)
            }
    }
}

private struct MarkdownRule: View {
    var body: some View {
        Rectangle()
            .fill(Theme.hairline)
            .frame(height: 1)
            .frame(maxWidth: .infinity)
            .padding(.vertical, Theme.Space.s)
            .accessibilityHidden(true)
    }
}

// MARK: - Callouts

private struct MarkdownCallout: View {
    let kind: CalloutKind
    let title: String?
    let blocks: [MarkdownBlock]
    let path: String
    let listDepth: Int
    @Binding var revealed: Set<String>

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            header
            if !blocks.isEmpty {
                MarkdownBlockStack(blocks: blocks, path: path, listDepth: listDepth, revealed: $revealed)
            }
        }
        .padding(.horizontal, Theme.Space.l + 2)
        .padding(.vertical, Theme.Space.l)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            RoundedRectangle(cornerRadius: Theme.Radius.well, style: .continuous).fill(fillColor)
        }
        .overlay {
            RoundedRectangle(cornerRadius: Theme.Radius.well, style: .continuous)
                .strokeBorder(strokeColor, lineWidth: 1)
        }
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s) {
            Image(systemName: style.systemImage)
                .font(Theme.Fonts.bodyStrong)
                .accessibilityHidden(true)
            Text(titleText)
                .font(Theme.Fonts.bodyStrong)
                .fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(style.tint)
        .accessibilityAddTraits(.isHeader)
    }

    private var titleText: AttributedString {
        if let title, !title.isEmpty { return MarkdownInline.attributed(title) }
        return AttributedString(style.title)
    }

    private var style: CalloutStyle { CalloutStyle(kind) }

    /// Neutral kinds sit on a plain surface; a gray wash over the canvas reads as muddy.
    private var fillColor: Color {
        style.isNeutral ? Theme.surface : Theme.soft(style.tint)
    }

    private var strokeColor: Color {
        style.isNeutral ? Theme.hairline : style.tint.opacity(0.22)
    }
}

/// The icon, default title and tint of a callout kind.
struct CalloutStyle {
    let systemImage: String
    let title: String
    let tint: Color
    /// Note and example carry no status color.
    var isNeutral: Bool { kind == .note || kind == .example }
    private let kind: CalloutKind

    init(_ kind: CalloutKind) {
        self.kind = kind
        switch kind {
        case .note:
            systemImage = "info.circle"
            title = L("design.callout.note")
            tint = Theme.inkSecondary
        case .tip:
            systemImage = "lightbulb"
            title = L("design.callout.tip")
            tint = Theme.success
        case .important:
            systemImage = "exclamationmark.circle"
            title = L("design.callout.important")
            tint = Theme.jade
        case .warning:
            systemImage = "exclamationmark.triangle"
            title = L("design.callout.warning")
            tint = Theme.ember
        case .example:
            systemImage = "text.book.closed"
            title = L("design.callout.example")
            tint = Theme.inkSecondary
        }
    }
}

// MARK: - Code

private struct MarkdownCodeBlock: View {
    let language: String?
    let text: String
    @State private var copied = false
    @State private var highlighted: (input: CodeHighlighting.Input, text: AttributedString)?

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: Theme.Radius.well, style: .continuous)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            Rectangle().fill(Theme.hairline).frame(height: 1)
            ScrollView(.horizontal, showsIndicators: true) {
                code
                    .font(Theme.Fonts.code)
                    .lineSpacing(4)
                    .foregroundStyle(Theme.ink)
                    .fixedSize(horizontal: true, vertical: true)
                    .padding(.horizontal, Theme.Space.l)
                    .padding(.vertical, Theme.Space.m + 2)
            }
        }
        .background { shape.fill(Theme.sunken) }
        .overlay { shape.strokeBorder(Theme.hairline, lineWidth: 1) }
        .clipShape(shape)
    }

    private var code: some View {
        let input = CodeHighlighting.Input(language: language, source: text)
        let result = highlighted?.input == input ? highlighted?.text : nil
        return Text(result ?? AttributedString(text))
            .task(id: input) {
                let result = await CodeHighlighting.shared.highlight(input)
                guard !Task.isCancelled else { return }
                highlighted = result.map { (input, $0) }
            }
    }

    private var header: some View {
        HStack(spacing: Theme.Space.s) {
            Text(verbatim: languageLabel)
                .font(Theme.Fonts.eyebrow.monospaced())
                .tracking(0.6)
                .foregroundStyle(Theme.inkTertiary)
            Spacer(minLength: Theme.Space.s)
            Button(action: copy) {
                Label(copied ? L("design.code.copied") : L("design.code.copy"), systemImage: copyImage)
                    .font(Theme.Fonts.caption.weight(.semibold))
            }
            .buttonStyle(GhostButtonStyle(tint: Theme.inkSecondary))
            .accessibilityLabel(L("design.code.copyLabel"))
        }
        .padding(.leading, Theme.Space.l)
        .padding(.trailing, Theme.Space.s)
        .padding(.vertical, Theme.Space.xs + 1)
    }

    private var languageLabel: String {
        guard let language, !language.isEmpty else { return L("design.code.label") }
        return language.lowercased()
    }

    private var copyImage: String {
        copied ? "checkmark" : "doc.on.doc"
    }

    private func copy() {
        let pasteboard: NSPasteboard = .general
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
        copied = true
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_600_000_000)
            copied = false
        }
    }
}

// MARK: - Tables

private struct MarkdownTableView: View {
    let table: MarkdownTable

    private var columns: [Int] { Array(table.header.indices) }
    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: Theme.Radius.well, style: .continuous)
    }

    var body: some View {
        Grid(alignment: .leading, horizontalSpacing: 0, verticalSpacing: 0) {
            GridRow {
                ForEach(columns, id: \.self) { column in
                    cell(table.header[column], column: column, header: true)
                }
            }
            ForEach(Array(table.rows.enumerated()), id: \.offset) { row in
                Rectangle().fill(Theme.hairline).frame(height: 1).gridCellUnsizedAxes(.horizontal)
                GridRow {
                    ForEach(columns, id: \.self) { column in
                        cell(value(row.element, column), column: column, header: false)
                    }
                }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .background { shape.fill(Theme.surface) }
        .overlay { shape.strokeBorder(Theme.hairline, lineWidth: 1) }
        .clipShape(shape)
    }

    private func value(_ row: [String], _ column: Int) -> String {
        column < row.count ? row[column] : ""
    }

    private func cell(_ text: String, column: Int, header: Bool) -> some View {
        let alignment: MarkdownTable.Alignment = column < table.alignments.count ? table.alignments[column] : .leading
        return Text(MarkdownInline.attributed(text, codeFont: MarkdownType.tableInlineCode))
            .font(header ? MarkdownType.tableHeader : MarkdownType.table)
            .foregroundStyle(header ? Theme.inkSecondary : Theme.ink)
            .lineSpacing(3)
            .multilineTextAlignment(TableAlignment.text(alignment))
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, Theme.Space.m + 2)
            .padding(.vertical, header ? Theme.Space.s + 1 : Theme.Space.m - 1)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: TableAlignment.frame(alignment))
            .background(header ? Theme.sunken : Color.clear)
            .gridColumnAlignment(TableAlignment.column(alignment))
    }
}

private enum TableAlignment {
    static func text(_ alignment: MarkdownTable.Alignment) -> TextAlignment {
        switch alignment {
        case .leading: return .leading
        case .center: return .center
        case .trailing: return .trailing
        }
    }

    static func frame(_ alignment: MarkdownTable.Alignment) -> Alignment {
        switch alignment {
        case .leading: return .topLeading
        case .center: return .top
        case .trailing: return .topTrailing
        }
    }

    static func column(_ alignment: MarkdownTable.Alignment) -> HorizontalAlignment {
        switch alignment {
        case .leading: return .leading
        case .center: return .center
        case .trailing: return .trailing
        }
    }
}

// MARK: - Checks

/// A reveal-to-check question. It asks the learner to answer first; the answer appears only when asked for.
struct MarkdownCheckCard: View {
    let question: String
    let answer: [MarkdownBlock]
    let path: String
    @Binding var isRevealed: Bool
    /// Reveal state for checks nested inside the answer.
    @Binding var revealed: Set<String>
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(question: String, answer: [MarkdownBlock], path: String, isRevealed: Binding<Bool>,
         revealed: Binding<Set<String>>) {
        self.question = question
        self.answer = answer
        self.path = path
        _isRevealed = isRevealed
        _revealed = revealed
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            Label {
                Eyebrow(L("design.check.eyebrow"), tint: Theme.review)
            } icon: {
                Image(systemName: "brain.head.profile")
                    .font(Theme.Fonts.caption.weight(.semibold))
                    .foregroundStyle(Theme.review)
            }
            Text(questionText)
                .font(Theme.display(19, weight: .semibold, for: question))
                .lineSpacing(4)
                .foregroundStyle(Theme.ink)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            if isRevealed {
                revealedAnswer
                    .transition(.opacity.combined(with: .move(edge: .top)))
            } else {
                invitation
            }
        }
        .padding(.horizontal, Theme.Space.xs)
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(padding: Theme.Space.l + 4, tint: Theme.review)
        .accessibilityElement(children: .contain)
    }

    private var questionText: AttributedString {
        if question.isEmpty { return AttributedString(L("design.check.untitled")) }
        return MarkdownInline.attributed(question)
    }

    private var invitation: some View {
        HStack(alignment: .center, spacing: Theme.Space.l) {
            Text(L("design.check.prompt"))
                .font(Theme.Fonts.callout)
                .foregroundStyle(Theme.inkSecondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: Theme.Space.s)
            Button(action: toggle) {
                Label(L("design.check.show"), systemImage: "eye")
            }
            .buttonStyle(.boSecondary)
            .accessibilityIdentifier("markdown.check.show")
        }
    }

    private var revealedAnswer: some View {
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            Rectangle().fill(Theme.review.opacity(0.25)).frame(height: 1)
            Eyebrow(L("design.check.answer"), tint: Theme.inkSecondary)
            MarkdownBlockStack(blocks: answer, path: path, listDepth: 0, revealed: $revealed)
            HStack {
                Spacer()
                Button(action: toggle) {
                    Label(L("design.check.hide"), systemImage: "eye.slash")
                }
                .buttonStyle(GhostButtonStyle(tint: Theme.review))
            }
        }
    }

    private func toggle() {
        withAnimation(Theme.change(reduceMotion)) {
            isRevealed.toggle()
        }
    }
}
