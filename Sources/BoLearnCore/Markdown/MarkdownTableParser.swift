import Foundation

/// GFM pipe tables: a header row, a delimiter row with the same cell count, then body rows.
enum MarkdownTableParser {
    struct Head {
        var header: [String]
        var alignments: [MarkdownTable.Alignment]
    }

    static func starts(_ lines: [String], at position: Int) -> Bool {
        head(lines, at: position) != nil
    }

    static func head(_ lines: [String], at position: Int) -> Head? {
        guard position + 1 < lines.count else { return nil }
        let (headerIndent, headerRest) = MarkdownLine.indentation(lines[position][...])
        let (delimiterIndent, delimiterRest) = MarkdownLine.indentation(lines[position + 1][...])
        guard headerIndent <= 3, delimiterIndent <= 3, headerRest.contains("|"), delimiterRest.contains("|") else {
            return nil
        }
        guard let alignments = alignments(delimiterRest) else { return nil }
        let header: [String] = cells(headerRest)
        guard header.count == alignments.count else { return nil }
        return Head(header: header, alignments: alignments)
    }

    static func fit(_ row: [String], count: Int) -> [String] {
        if row.count >= count { return Array(row.prefix(count)) }
        return row + Array(repeating: "", count: count - row.count)
    }

    private static func alignments(_ row: Substring) -> [MarkdownTable.Alignment]? {
        var result: [MarkdownTable.Alignment] = []
        for cell in cells(row) {
            let leading = cell.hasPrefix(":")
            let trailing = cell.hasSuffix(":") && cell.count > 1
            let dashes = cell.dropFirst(leading ? 1 : 0).dropLast(trailing ? 1 : 0)
            guard !dashes.isEmpty, dashes.allSatisfy({ $0 == "-" }) else { return nil }
            if leading && trailing {
                result.append(.center)
            } else if trailing {
                result.append(.trailing)
            } else {
                result.append(.leading)
            }
        }
        return result.isEmpty ? nil : result
    }

    /// Splits a row on unescaped pipes outside code spans. `\|` becomes a literal pipe.
    static func cells(_ row: Substring) -> [String] {
        let characters: [Character] = Array(MarkdownLine.trimmed(row))
        var start = 0
        var end = characters.count
        if characters.first == "|" { start = 1 }
        if end > start, characters[end - 1] == "|", !(end >= 2 && characters[end - 2] == "\\") { end -= 1 }
        var cells: [String] = []
        var current = ""
        var unmatchedTickRuns = Set<Int>()
        var position = start
        while position < end {
            let character = characters[position]
            if character == "\\", position + 1 < end, characters[position + 1] == "|" {
                current.append("|")
                position += 2
                continue
            }
            if character == "`" {
                var run = 0
                while position + run < end, characters[position + run] == "`" { run += 1 }
                let close: Int? = unmatchedTickRuns.contains(run) ? nil
                    : closingTicks(characters, from: position + run, end: end, length: run)
                guard let close else {
                    unmatchedTickRuns.insert(run)
                    current.append(contentsOf: characters[position..<(position + run)])
                    position += run
                    continue
                }
                var inner = position
                while inner < close + run {
                    if characters[inner] == "\\", inner + 1 < close, characters[inner + 1] == "|" {
                        current.append("|")
                        inner += 2
                    } else {
                        current.append(characters[inner])
                        inner += 1
                    }
                }
                position = close + run
                continue
            }
            if character == "|" {
                cells.append(String(MarkdownLine.trimmed(current[...])))
                current = ""
                position += 1
                continue
            }
            current.append(character)
            position += 1
        }
        cells.append(String(MarkdownLine.trimmed(current[...])))
        return cells
    }

    private static func closingTicks(_ characters: [Character], from start: Int, end: Int, length: Int) -> Int? {
        var position = start
        while position < end {
            if characters[position] == "`" {
                var run = 0
                while position + run < end, characters[position + run] == "`" { run += 1 }
                if run == length { return position }
                position += run
            } else {
                position += 1
            }
        }
        return nil
    }
}
