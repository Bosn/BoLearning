import Foundation

/// The kind of a GitHub-style alert quote (`> [!NOTE]`). `[!CAUTION]` maps to `.warning`.
public enum CalloutKind: String, Sendable, CaseIterable {
    case note, tip, important, warning, example
}

/// A GFM pipe table. Cell strings are inline Markdown.
public struct MarkdownTable: Equatable, Sendable {
    public enum Alignment: Equatable, Sendable { case leading, center, trailing }
    public var header: [String]
    /// Same count as `header`.
    public var alignments: [Alignment]
    /// Every row padded or truncated to `header.count`.
    public var rows: [[String]]

    public init(header: [String], alignments: [Alignment], rows: [[String]]) {
        self.header = header
        self.alignments = alignments
        self.rows = rows
    }
}

/// One block of lesson text. Strings hold inline Markdown (emphasis, code spans, links), which the app renders.
public indirect enum MarkdownBlock: Equatable, Sendable {
    /// `level` is 1...6.
    case heading(level: Int, text: String)
    /// Soft line breaks are joined; `"\n"` marks a hard line break only.
    case paragraph(String)
    /// `text` excludes the fences and has no trailing newline.
    case code(language: String?, text: String)
    /// `start` is the first ordered number, 1 for bullet lists.
    case list(ordered: Bool, start: Int, items: [[MarkdownBlock]])
    case quote([MarkdownBlock])
    case callout(kind: CalloutKind, title: String?, blocks: [MarkdownBlock])
    /// A reveal-to-check question from a `<details>` block.
    case check(question: String, answer: [MarkdownBlock])
    case table(MarkdownTable)
    case rule
}
