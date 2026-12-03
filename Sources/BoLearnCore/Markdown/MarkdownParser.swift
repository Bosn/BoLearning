import Foundation

public enum MarkdownDocument {
    /// Parses lesson Markdown into blocks. Never fails: anything unrecognized becomes a paragraph.
    public static func parse(_ text: String) -> [MarkdownBlock] {
        BlockParser.parse(lines: MarkdownLine.split(text), depth: 0)
    }

    /// Visible text with all syntax removed, blocks separated by "\n". For search, previews and word counts.
    public static func plainText(_ blocks: [MarkdownBlock]) -> String {
        var lines: [String] = []
        MarkdownMeasure.collectText(blocks, into: &lines)
        return lines.joined(separator: "\n")
    }

    /// Whole minutes, at least 1, for attentive study reading. Latin-script words at `wordsPerMinute`; CJK (Han, kana, hangul)
    /// characters at `charactersPerMinute`; code lines at 6 seconds each; each check adds 20 seconds.
    public static func readingMinutes(_ blocks: [MarkdownBlock], wordsPerMinute: Int = 170,
                                      charactersPerMinute: Int = 320) -> Int {
        var tally = MarkdownMeasure.Tally()
        tally.add(blocks)
        let wordSeconds: Double = Double(tally.words) * 60 / Double(max(1, wordsPerMinute))
        let characterSeconds: Double = Double(tally.cjkCharacters) * 60 / Double(max(1, charactersPerMinute))
        let fixedSeconds: Double = Double(tally.codeLines * 6 + tally.checks * 20)
        let minutes: Double = ((wordSeconds + characterSeconds + fixedSeconds) / 60).rounded()
        return max(1, Int(minutes))
    }

    /// Headings of level 1...3 in document order, for a table of contents.
    public static func headings(_ blocks: [MarkdownBlock]) -> [(level: Int, text: String)] {
        var result: [(level: Int, text: String)] = []
        for block in blocks {
            if case let .heading(level, text) = block, level <= 3 { result.append((level: level, text: text)) }
        }
        return result
    }
}

// MARK: - Block parser

/// Parses the lines of one container (the document, a list item, a quote or a details body).
/// Each container consumes its lines once and hands its children a copy with the container syntax removed,
/// so work is proportional to input size times nesting depth, and nesting is capped at `maxDepth`.
struct BlockParser {
    static let maxDepth = 12

    private var lines: [String]
    private var index = 0
    private let depth: Int
    private var blocks: [MarkdownBlock] = []
    private var paragraph: [String] = []
    /// No `-->` exists on any line after this index, so unterminated comments are not rescanned.
    private var noCommentEndAfter: Int?

    static func parse(lines: [String], depth: Int) -> [MarkdownBlock] {
        if depth >= maxDepth { return flatten(lines) }
        var parser = BlockParser(lines: lines, depth: depth)
        parser.run()
        return parser.blocks
    }

    private init(lines: [String], depth: Int) {
        self.lines = lines
        self.depth = depth
    }

    /// Content nested beyond the cap: paragraphs separated by blank lines, syntax kept as text.
    private static func flatten(_ lines: [String]) -> [MarkdownBlock] {
        var blocks: [MarkdownBlock] = []
        var group: [String] = []
        for line in lines {
            let rest = MarkdownLine.indentation(line[...]).rest
            if MarkdownLine.isBlank(rest) {
                if !group.isEmpty { blocks.append(.paragraph(MarkdownLine.joinParagraph(group))) }
                group = []
            } else {
                group.append(String(rest))
            }
        }
        if !group.isEmpty { blocks.append(.paragraph(MarkdownLine.joinParagraph(group))) }
        return blocks
    }

    private mutating func run() {
        while index < lines.count {
            let line = lines[index]
            let (indent, rest) = MarkdownLine.indentation(line[...])
            if MarkdownLine.isBlank(rest) {
                flushParagraph()
                index += 1
                continue
            }
            if !paragraph.isEmpty {
                if indent >= 4 || !interrupts(at: index) {
                    paragraph.append(String(rest))
                    index += 1
                    continue
                }
                flushParagraph()
            }
            if indent >= 4 {
                paragraph.append(String(rest))
                index += 1
                continue
            }
            if parseFence(indent: indent, rest: rest) { continue }
            if parseComment(rest: rest) { continue }
            if parseDetails(rest: rest) { continue }
            if let heading = MarkdownLine.heading(rest) {
                blocks.append(heading)
                index += 1
                continue
            }
            if MarkdownLine.isRule(rest) {
                blocks.append(.rule)
                index += 1
                continue
            }
            if rest.first == ">" {
                parseQuote()
                continue
            }
            if let marker = ListMarker(rest: rest, indent: indent) {
                parseList(first: marker)
                continue
            }
            if parseTable() { continue }
            paragraph.append(String(rest))
            index += 1
        }
        flushParagraph()
    }

    private mutating func flushParagraph() {
        guard !paragraph.isEmpty else { return }
        blocks.append(.paragraph(MarkdownLine.joinParagraph(paragraph)))
        paragraph = []
    }

    /// Whether the line at `position` ends a running paragraph instead of continuing it.
    private func interrupts(at position: Int) -> Bool {
        let (indent, rest) = MarkdownLine.indentation(lines[position][...])
        if MarkdownLine.isBlank(rest) { return true }
        if indent >= 4 { return false }
        if Self.startsBlock(rest) { return true }
        if let marker = ListMarker(rest: rest, indent: indent), !MarkdownLine.isBlank(marker.content[...]) {
            if case .ordered = marker.kind { return marker.number == 1 }
            return true
        }
        return MarkdownTableParser.starts(lines, at: position)
    }

    private static func startsBlock(_ rest: Substring) -> Bool {
        if rest.first == ">" || rest.hasPrefix("<!--") { return true }
        if Fence(opening: rest) != nil || MarkdownLine.isRule(rest) { return true }
        if MarkdownHTML.detailsOpening(rest) != nil { return true }
        return MarkdownLine.heading(rest) != nil
    }

    // MARK: Fenced code

    private mutating func parseFence(indent: Int, rest: Substring) -> Bool {
        guard let fence = Fence(opening: rest) else { return false }
        var content: [String] = []
        index += 1
        while index < lines.count {
            let line = lines[index]
            index += 1
            let (lineIndent, lineRest) = MarkdownLine.indentation(line[...])
            if lineIndent <= 3 && fence.isClosing(lineRest) { break }
            content.append(MarkdownLine.dropColumns(line, indent))
        }
        while let last = content.last, MarkdownLine.isBlank(last[...]) { content.removeLast() }
        blocks.append(.code(language: fence.language, text: content.joined(separator: "\n")))
        return true
    }

    // MARK: HTML comments

    private mutating func parseComment(rest: Substring) -> Bool {
        guard rest.hasPrefix("<!--") else { return false }
        var position = index
        var searched: Substring = rest.dropFirst(4)
        while true {
            if let end = searched.range(of: "-->") {
                let remainder = searched[end.upperBound...]
                if MarkdownLine.isBlank(remainder) {
                    index = position + 1
                } else {
                    lines[position] = String(remainder)
                    index = position
                }
                return true
            }
            if let limit = noCommentEndAfter, position >= limit {
                return false
            }
            position += 1
            if position >= lines.count {
                noCommentEndAfter = index
                return false
            }
            searched = lines[position][...]
        }
    }

    // MARK: Details (checks)

    private mutating func parseDetails(rest: Substring) -> Bool {
        guard let afterOpening = MarkdownHTML.detailsOpening(rest) else { return false }
        var body: [String] = []
        var nesting = 1
        var tracker = FenceTracker()
        var position = index
        var current: Substring = afterOpening
        scan: while true {
            let (currentIndent, currentRest) = MarkdownLine.indentation(current)
            if tracker.isOpen || (currentIndent <= 3 && Fence(opening: currentRest) != nil) {
                tracker.feed(current)
                body.append(String(current))
            } else {
                var searchFrom = current.startIndex
                while let tag = MarkdownHTML.nextDetailsTag(in: current, from: searchFrom) {
                    nesting += tag.isClosing ? -1 : 1
                    if nesting == 0 {
                        let before = current[current.startIndex..<tag.range.lowerBound]
                        if !MarkdownLine.isBlank(before) { body.append(String(before)) }
                        let remainder = current[tag.range.upperBound...]
                        if MarkdownLine.isBlank(remainder) {
                            index = position + 1
                        } else {
                            lines[position] = String(remainder)
                            index = position
                        }
                        break scan
                    }
                    searchFrom = tag.range.upperBound
                }
                body.append(String(current))
            }
            position += 1
            if position >= lines.count {
                index = position
                break
            }
            current = lines[position][...]
        }
        let (question, answer) = MarkdownHTML.splitSummary(body)
        blocks.append(.check(question: question, answer: Self.parse(lines: answer, depth: depth + 1)))
        return true
    }

    // MARK: Quotes and callouts

    private mutating func parseQuote() {
        var inner: [String] = []
        var tracker = FenceTracker()
        while index < lines.count {
            let line = lines[index]
            let (indent, rest) = MarkdownLine.indentation(line[...])
            if indent <= 3 && rest.first == ">" {
                let stripped = MarkdownLine.stripQuoteMarker(rest)
                inner.append(stripped)
                tracker.feed(stripped[...])
                index += 1
            } else if !MarkdownLine.isBlank(rest), !tracker.isOpen, let last = inner.last,
                      MarkdownLine.allowsLazyContinuation(after: last), !interrupts(at: index),
                      ListMarker(rest: rest, indent: indent) == nil {
                inner.append(String(rest))
                index += 1
            } else {
                break
            }
        }
        if let first = inner.first, let marker = MarkdownLine.calloutMarker(first) {
            let body: [MarkdownBlock] = Self.parse(lines: Array(inner.dropFirst()), depth: depth + 1)
            blocks.append(.callout(kind: marker.kind, title: marker.title, blocks: body))
        } else {
            blocks.append(.quote(Self.parse(lines: inner, depth: depth + 1)))
        }
    }

    // MARK: Lists

    private mutating func parseList(first: ListMarker) {
        var items: [[MarkdownBlock]] = []
        while index < lines.count {
            var next = index
            while next < lines.count, MarkdownLine.isBlank(lines[next][...]) { next += 1 }
            guard next < lines.count else { break }
            let (indent, rest) = MarkdownLine.indentation(lines[next][...])
            guard indent <= 3, !MarkdownLine.isRule(rest), let marker = ListMarker(rest: rest, indent: indent),
                  marker.kind == first.kind else { break }
            index = next + 1
            items.append(Self.parse(lines: collectItem(marker), depth: depth + 1))
        }
        let ordered: Bool
        if case .ordered = first.kind { ordered = true } else { ordered = false }
        blocks.append(.list(ordered: ordered, start: ordered ? first.number : 1, items: items))
    }

    /// The item's lines with its indentation removed. Leaves `index` on the first line after the item.
    private mutating func collectItem(_ marker: ListMarker) -> [String] {
        var itemLines: [String] = [MarkdownLine.taskMarker(marker.content)]
        var tracker = FenceTracker()
        tracker.feed(itemLines[0][...])
        // Models often indent a nested list by two spaces under "1." although the content starts at column three.
        var childIndent: Int?
        var blankStart: Int?
        while index < lines.count {
            let line = lines[index]
            let (indent, rest) = MarkdownLine.indentation(line[...])
            if MarkdownLine.isBlank(rest) {
                if blankStart == nil { blankStart = index }
                index += 1
                continue
            }
            let column: Int = childIndent ?? marker.contentColumn
            var accepted: String?
            if indent >= column {
                accepted = MarkdownLine.dropColumns(line, column)
            } else if childIndent == nil, indent >= marker.indent + 2, ListMarker(rest: rest, indent: 0) != nil {
                childIndent = indent
                accepted = MarkdownLine.dropColumns(line, indent)
            } else if blankStart == nil, !tracker.isOpen, let last = itemLines.last,
                      MarkdownLine.allowsLazyContinuation(after: last),
                      ListMarker(rest: rest, indent: indent) == nil, !interrupts(at: index) {
                accepted = String(rest)
            }
            guard let text = accepted else { break }
            if let start = blankStart {
                itemLines.append(contentsOf: Array(repeating: "", count: index - start))
                blankStart = nil
            }
            itemLines.append(text)
            tracker.feed(text[...])
            index += 1
        }
        if let start = blankStart { index = start }
        return itemLines
    }

    // MARK: Tables

    private mutating func parseTable() -> Bool {
        guard let head = MarkdownTableParser.head(lines, at: index) else { return false }
        index += 2
        var rows: [[String]] = []
        while index < lines.count {
            let (indent, rest) = MarkdownLine.indentation(lines[index][...])
            if MarkdownLine.isBlank(rest) || !rest.contains("|") { break }
            if indent <= 3 && (Self.startsBlock(rest) || ListMarker(rest: rest, indent: indent) != nil) { break }
            rows.append(MarkdownTableParser.fit(MarkdownTableParser.cells(rest), count: head.header.count))
            index += 1
        }
        blocks.append(.table(MarkdownTable(header: head.header, alignments: head.alignments, rows: rows)))
        return true
    }
}

// MARK: - List markers

struct ListMarker {
    enum Kind: Equatable {
        case bullet(Character)
        case ordered(Character)
    }

    let kind: Kind
    let number: Int
    /// Column of the marker itself.
    let indent: Int
    /// Column where the item's content starts; continuation lines indented this far belong to the item.
    let contentColumn: Int
    let content: String

    /// `rest` is the line after `indent` columns of whitespace.
    init?(rest: Substring, indent: Int) {
        guard indent <= 3, let first = rest.first else { return nil }
        let afterMarker: Substring
        let width: Int
        if first == "-" || first == "*" || first == "+" {
            kind = .bullet(first)
            number = 1
            afterMarker = rest.dropFirst()
            width = 1
        } else {
            let digits = rest.prefix(while: { $0.isASCII && $0.isNumber })
            guard (1...9).contains(digits.count), let value = Int(digits) else { return nil }
            let tail = rest[digits.endIndex...]
            guard let delimiter = tail.first, delimiter == "." || delimiter == ")" else { return nil }
            kind = .ordered(delimiter)
            number = value
            afterMarker = tail.dropFirst()
            width = digits.count + 1
        }
        self.indent = indent
        if MarkdownLine.isBlank(afterMarker) {
            contentColumn = indent + width + 1
            content = ""
            return
        }
        guard let separator = afterMarker.first, separator == " " || separator == "\t" else { return nil }
        let (spaces, text) = MarkdownLine.indentation(afterMarker)
        if spaces >= 5 {
            contentColumn = indent + width + 1
            content = MarkdownLine.dropColumns(String(afterMarker), 1)
        } else {
            contentColumn = indent + width + spaces
            content = String(text)
        }
    }
}

// MARK: - Fences

struct Fence {
    let character: Character
    let length: Int
    let language: String?

    init?(opening rest: Substring) {
        guard let first = rest.first, first == "`" || first == "~" else { return nil }
        let run = rest.prefix(while: { $0 == first })
        guard run.count >= 3 else { return nil }
        let info = rest[run.endIndex...]
        if first == "`" && info.contains("`") { return nil }
        character = first
        length = run.count
        let word = info.split(whereSeparator: { $0 == " " || $0 == "\t" }).first
        language = word.map(String.init)
    }

    func isClosing(_ rest: Substring) -> Bool {
        let run = rest.prefix(while: { $0 == character })
        return run.count >= length && MarkdownLine.isBlank(rest[run.endIndex...])
    }
}

/// Follows fence opening and closing lines so container scans know when a line is code.
struct FenceTracker {
    private var open: Fence?

    var isOpen: Bool { open != nil }

    mutating func feed(_ line: Substring) {
        let (indent, rest) = MarkdownLine.indentation(line)
        guard indent <= 3 else { return }
        if let fence = open {
            if fence.isClosing(rest) { open = nil }
        } else if let fence = Fence(opening: rest) {
            open = fence
        }
    }
}

// MARK: - Line helpers

enum MarkdownLine {
    static func split(_ text: String) -> [String] {
        var lines: [String] = []
        var current = ""
        for character in text {
            if character == "\n" || character == "\r\n" || character == "\r" {
                lines.append(current)
                current = ""
            } else {
                current.append(character)
            }
        }
        lines.append(current)
        if let first = lines.first, first.hasPrefix("\u{FEFF}") { lines[0] = String(first.dropFirst()) }
        return lines
    }

    /// Leading spaces and tabs as columns (a tab counts as 4) and the text after them.
    static func indentation(_ line: Substring) -> (columns: Int, rest: Substring) {
        var columns = 0
        var position = line.startIndex
        while position < line.endIndex {
            let character = line[position]
            if character == " " {
                columns += 1
            } else if character == "\t" {
                columns += 4
            } else {
                break
            }
            position = line.index(after: position)
        }
        return (columns, line[position...])
    }

    static func isBlank(_ text: Substring) -> Bool {
        text.allSatisfy { $0.isWhitespace }
    }

    /// Removes up to `columns` columns of leading whitespace; a tab that straddles the limit leaves spaces behind.
    static func dropColumns(_ line: String, _ columns: Int) -> String {
        var removed = 0
        var position = line.startIndex
        var padding = 0
        while removed < columns, position < line.endIndex {
            let character = line[position]
            if character == " " {
                removed += 1
            } else if character == "\t" {
                if removed + 4 > columns { padding = removed + 4 - columns }
                removed += 4
            } else {
                break
            }
            position = line.index(after: position)
        }
        let rest = line[position...]
        return padding > 0 ? String(repeating: " ", count: padding) + rest : String(rest)
    }

    static func trimmed(_ text: Substring) -> Substring {
        guard let start = text.firstIndex(where: { !$0.isWhitespace }),
              let end = text.lastIndex(where: { !$0.isWhitespace }) else { return text[text.endIndex...] }
        return text[start...end]
    }

    static func trimmedTrailing(_ text: Substring) -> Substring {
        guard let end = text.lastIndex(where: { !$0.isWhitespace }) else { return text[text.startIndex..<text.startIndex] }
        return text[...end]
    }

    /// Joins paragraph lines (leading whitespace already removed). A line ending in two spaces or a backslash is a hard break.
    static func joinParagraph(_ lines: [String]) -> String {
        var result = ""
        for (position, raw) in lines.enumerated() {
            var line: Substring = raw[...]
            if position == lines.count - 1 {
                result += trimmedTrailing(line)
                break
            }
            var hardBreak = false
            if line.hasSuffix("\\") {
                line = line.dropLast()
                hardBreak = true
            } else if line.hasSuffix("  ") {
                hardBreak = true
            }
            let content = trimmedTrailing(line)
            result += content
            if hardBreak {
                result += "\n"
            } else if let left = content.last, let right = lines[position + 1].first,
                      MarkdownScript.joinsWithoutSpace(left, right) {
                continue
            } else {
                result += " "
            }
        }
        return result
    }

    static func heading(_ rest: Substring) -> MarkdownBlock? {
        let hashes = rest.prefix(while: { $0 == "#" })
        guard (1...6).contains(hashes.count) else { return nil }
        let after = rest[hashes.endIndex...]
        if let separator = after.first, separator != " " && separator != "\t" { return nil }
        var text = trimmed(after)
        if let lastText = text.lastIndex(where: { $0 != "#" }) {
            if lastText < text.index(before: text.endIndex), text[lastText] == " " || text[lastText] == "\t" {
                text = trimmed(text[...lastText])
            }
        } else {
            text = text[text.endIndex...]
        }
        return .heading(level: hashes.count, text: String(text))
    }

    static func isRule(_ rest: Substring) -> Bool {
        guard let marker = rest.first, marker == "-" || marker == "*" || marker == "_" else { return false }
        var count = 0
        for character in rest {
            if character == marker {
                count += 1
            } else if character != " " && character != "\t" {
                return false
            }
        }
        return count >= 3
    }

    /// The quote content after `>` and one optional space.
    static func stripQuoteMarker(_ rest: Substring) -> String {
        let after = rest.dropFirst()
        if after.first == " " { return String(after.dropFirst()) }
        if after.first == "\t" { return "   " + after.dropFirst() }
        return String(after)
    }

    /// Whether `last` (a container's last line) is paragraph text that an unmarked following line may continue.
    static func allowsLazyContinuation(after last: String) -> Bool {
        var text: Substring = last[...]
        while true {
            text = indentation(text).rest
            guard text.first == ">" else { break }
            text = text.dropFirst()
        }
        if isBlank(text) || isRule(text) || heading(text) != nil || Fence(opening: text) != nil { return false }
        return !text.hasPrefix("<!--") && !text.hasPrefix("</") && MarkdownHTML.detailsOpening(text) == nil
    }

    /// `[ ]` and `[x]` at the start of an item become visible check boxes.
    static func taskMarker(_ content: String) -> String {
        let box = content.prefix(3)
        let rest = content.dropFirst(3)
        guard rest.isEmpty || rest.first == " " || rest.first == "\t" else { return content }
        if box == "[ ]" { return "☐" + rest }
        if box == "[x]" || box == "[X]" { return "☑" + rest }
        return content
    }

    static func calloutMarker(_ line: String) -> (kind: CalloutKind, title: String?)? {
        let text = trimmed(line[...])
        guard text.hasPrefix("[!"), let close = text.firstIndex(of: "]") else { return nil }
        let word = text[text.index(text.startIndex, offsetBy: 2)..<close].lowercased()
        let kind: CalloutKind
        switch word {
        case "note": kind = .note
        case "tip": kind = .tip
        case "important": kind = .important
        case "warning", "caution": kind = .warning
        case "example": kind = .example
        default: return nil
        }
        let title = trimmed(text[text.index(after: close)...])
        return (kind, title.isEmpty ? nil : String(title))
    }
}

// MARK: - HTML (details, summary)

enum MarkdownHTML {
    /// The text after `<details …>` when the line opens a details block.
    static func detailsOpening(_ rest: Substring) -> Substring? {
        openingTagRemainder(rest, name: "details")
    }

    /// For `<name>` or `<name attr…>` at the start of `text`, the text after the tag.
    static func openingTagRemainder(_ text: Substring, name: String) -> Substring? {
        let utf8 = text.utf8
        guard let after = matchASCII(Array(("<" + name).utf8), in: utf8, at: utf8.startIndex) else { return nil }
        guard after < utf8.endIndex else { return nil }
        let boundary = utf8[after]
        guard boundary == UInt8(ascii: ">") || boundary == UInt8(ascii: " ") || boundary == UInt8(ascii: "\t") else {
            return nil
        }
        guard let close = utf8[after...].firstIndex(of: UInt8(ascii: ">")) else { return nil }
        return text[utf8.index(after: close)...]
    }

    /// The next `<details…>` opening or `</details>` closing tag at or after `start`.
    static func nextDetailsTag(in text: Substring, from start: Substring.Index) -> (range: Range<Substring.Index>, isClosing: Bool)? {
        let utf8 = text.utf8
        let opening = Array("<details".utf8)
        let closing = Array("</details>".utf8)
        var position = start
        while let found = utf8[position...].firstIndex(of: UInt8(ascii: "<")) {
            if let end = matchASCII(closing, in: utf8, at: found) {
                return (found..<end, true)
            }
            if let end = matchASCII(opening, in: utf8, at: found), end < utf8.endIndex {
                let boundary = utf8[end]
                if boundary == UInt8(ascii: ">") || boundary == UInt8(ascii: " ") || boundary == UInt8(ascii: "\t"),
                   let close = utf8[end...].firstIndex(of: UInt8(ascii: ">")) {
                    return (found..<utf8.index(after: close), false)
                }
            }
            position = utf8.index(after: found)
        }
        return nil
    }

    /// Splits a details body into the summary text and the answer lines.
    static func splitSummary(_ body: [String]) -> (question: String, answer: [String]) {
        guard let first = body.firstIndex(where: { !MarkdownLine.isBlank($0[...]) }) else { return ("", body) }
        let (indent, rest) = MarkdownLine.indentation(body[first][...])
        guard indent <= 3, let afterTag = openingTagRemainder(rest, name: "summary") else { return ("", body) }
        var parts: [Substring] = []
        var position = first
        var current: Substring = afterTag
        let closing = Array("</summary>".utf8)
        while true {
            if let close = firstASCII(closing, in: current) {
                parts.append(current[current.startIndex..<close.lowerBound])
                let remainder = current[close.upperBound...]
                var answer: [String] = Array(body[(position + 1)...])
                if !MarkdownLine.isBlank(remainder) { answer.insert(String(remainder), at: 0) }
                let question = parts.map { MarkdownLine.trimmed($0) }.filter { !$0.isEmpty }.joined(separator: " ")
                return (question, answer)
            }
            parts.append(current)
            position += 1
            guard position < body.count, !MarkdownLine.isBlank(body[position][...]) else { break }
            current = body[position][...]
        }
        return (String(MarkdownLine.trimmed(afterTag)), Array(body[(first + 1)...]))
    }

    /// Case-insensitive ASCII match of `pattern` at `position`; returns the index after the match.
    private static func matchASCII(_ pattern: [UInt8], in utf8: Substring.UTF8View, at position: Substring.Index) -> Substring.Index? {
        var cursor = position
        for byte in pattern {
            guard cursor < utf8.endIndex, lowered(utf8[cursor]) == byte else { return nil }
            cursor = utf8.index(after: cursor)
        }
        return cursor
    }

    private static func firstASCII(_ pattern: [UInt8], in text: Substring) -> Range<Substring.Index>? {
        let utf8 = text.utf8
        var position = utf8.startIndex
        while let found = utf8[position...].firstIndex(of: UInt8(ascii: "<")) {
            if let end = matchASCII(pattern, in: utf8, at: found) { return found..<end }
            position = utf8.index(after: found)
        }
        return nil
    }

    private static func lowered(_ byte: UInt8) -> UInt8 {
        byte >= 65 && byte <= 90 ? byte + 32 : byte
    }
}

// MARK: - Scripts

enum MarkdownScript {
    /// Han, kana and hangul: the characters read one by one rather than as words.
    static func isCJKCharacter(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.value {
        case 0x3040...0x30FF, 0x31F0...0x31FF, 0xFF66...0xFF9F: return true  // kana
        case 0x3005, 0x3007, 0x3400...0x4DBF, 0x4E00...0x9FFF, 0xF900...0xFAFF, 0x20000...0x3FFFF: return true  // Han
        case 0x1100...0x11FF, 0x3130...0x318F, 0xA960...0xA97F, 0xAC00...0xD7FF: return true  // hangul
        default: return false
        }
    }

    static func isHangul(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.value {
        case 0x1100...0x11FF, 0x3130...0x318F, 0xA960...0xA97F, 0xAC00...0xD7FF: return true
        default: return false
        }
    }

    /// CJK ideographic punctuation and full-width forms, which take no space around them either.
    static func isCJKPunctuation(_ scalar: Unicode.Scalar) -> Bool {
        (0x3000...0x303F).contains(scalar.value) || (0xFF00...0xFF65).contains(scalar.value)
    }

    /// Chinese and Japanese are written without spaces, so a soft line break between them adds none.
    /// Korean separates words with spaces, so hangul keeps the space.
    static func joinsWithoutSpace(_ left: Character, _ right: Character) -> Bool {
        guard let a = left.unicodeScalars.last, let b = right.unicodeScalars.first else { return false }
        return isTight(a) && isTight(b)
    }

    private static func isTight(_ scalar: Unicode.Scalar) -> Bool {
        (isCJKCharacter(scalar) && !isHangul(scalar)) || isCJKPunctuation(scalar)
    }
}
