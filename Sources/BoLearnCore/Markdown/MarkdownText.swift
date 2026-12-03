import Foundation

/// Plain text and reading-time measures over parsed blocks.
enum MarkdownMeasure {
    static func collectText(_ blocks: [MarkdownBlock], into lines: inout [String]) {
        for block in blocks {
            switch block {
            case let .heading(_, text), let .paragraph(text):
                appendInline(text, to: &lines)
            case let .code(_, text):
                if !text.isEmpty { lines.append(text) }
            case let .list(_, _, items):
                for item in items { collectText(item, into: &lines) }
            case let .quote(children):
                collectText(children, into: &lines)
            case let .callout(_, title, children):
                if let title { appendInline(title, to: &lines) }
                collectText(children, into: &lines)
            case let .check(question, answer):
                appendInline(question, to: &lines)
                collectText(answer, into: &lines)
            case let .table(table):
                for row in [table.header] + table.rows {
                    let cells: [String] = row.map { InlineText.plain($0) }.filter { !$0.isEmpty }
                    if !cells.isEmpty { lines.append(cells.joined(separator: "\t")) }
                }
            case .rule:
                break
            }
        }
    }

    private static func appendInline(_ text: String, to lines: inout [String]) {
        let plain = InlineText.plain(text)
        if !plain.isEmpty { lines.append(plain) }
    }

    struct Tally {
        var words = 0
        var cjkCharacters = 0
        var codeLines = 0
        var checks = 0

        mutating func add(_ blocks: [MarkdownBlock]) {
            for block in blocks {
                switch block {
                case let .heading(_, text), let .paragraph(text):
                    count(InlineText.plain(text))
                case let .code(_, text):
                    codeLines += text.split(separator: "\n").filter { !MarkdownLine.isBlank($0) }.count
                case let .list(_, _, items):
                    for item in items { add(item) }
                case let .quote(children):
                    add(children)
                case let .callout(_, title, children):
                    if let title { count(InlineText.plain(title)) }
                    add(children)
                case let .check(question, answer):
                    checks += 1
                    count(InlineText.plain(question))
                    add(answer)
                case let .table(table):
                    for cell in table.header + table.rows.flatMap({ $0 }) { count(InlineText.plain(cell)) }
                case .rule:
                    break
                }
            }
        }

        /// Latin-script words are runs of non-space, non-CJK text containing a letter or digit; CJK counts per character.
        mutating func count(_ text: String) {
            var inWord = false
            var wordHasContent = false
            for scalar in text.unicodeScalars {
                let isCJK = MarkdownScript.isCJKCharacter(scalar)
                if isCJK || scalar.properties.isWhitespace || MarkdownScript.isCJKPunctuation(scalar) {
                    if inWord && wordHasContent { words += 1 }
                    inWord = false
                    wordHasContent = false
                    if isCJK { cjkCharacters += 1 }
                    continue
                }
                inWord = true
                if scalar.properties.isAlphabetic || scalar.properties.numericType != nil { wordHasContent = true }
            }
            if inWord && wordHasContent { words += 1 }
        }
    }
}

/// Removes inline Markdown syntax for plain text. Not a full inline parser: it keeps every visible character
/// and drops emphasis markers, code-span backticks, link brackets and link destinations.
enum InlineText {
    static func plain(_ text: String) -> String {
        let characters: [Character] = Array(text)
        var output: [Character] = []
        output.reserveCapacity(characters.count)
        // Positions in `output` of `[` that may open a link text; removed when the link closes.
        var openBrackets: [Int] = []
        var removed = Set<Int>()
        var noClosingParenthesis = false
        var unmatchedTickRuns = Set<Int>()
        var position = 0
        while position < characters.count {
            let character = characters[position]
            if character == "\\", position + 1 < characters.count, isASCIIPunctuation(characters[position + 1]) {
                output.append(characters[position + 1])
                position += 2
                continue
            }
            if character == "`" {
                let run = runLength(characters, from: position)
                if !unmatchedTickRuns.contains(run), let close = closingTicks(characters, from: position + run, length: run) {
                    var code = Array(characters[(position + run)..<close])
                    if code.count >= 2, code.first == " ", code.last == " " { code = Array(code.dropFirst().dropLast()) }
                    output.append(contentsOf: code)
                    position = close + run
                } else {
                    unmatchedTickRuns.insert(run)
                    output.append(contentsOf: characters[position..<(position + run)])
                    position += run
                }
                continue
            }
            if character == "!", position + 1 < characters.count, characters[position + 1] == "[" {
                openBrackets.append(output.count)
                output.append("[")
                position += 2
                continue
            }
            if character == "[" {
                openBrackets.append(output.count)
                output.append(character)
                position += 1
                continue
            }
            if character == "]", let open = openBrackets.popLast(), position + 1 < characters.count,
               characters[position + 1] == "(", !noClosingParenthesis {
                if let close = closingParenthesis(characters, from: position + 2) {
                    removed.insert(open)
                    position = close + 1
                    continue
                }
                noClosingParenthesis = true
            }
            if character == "*" || character == "_" || character == "~" {
                let run = runLength(characters, from: position)
                let before: Character? = position > 0 ? characters[position - 1] : nil
                let after: Character? = position + run < characters.count ? characters[position + run] : nil
                if isDelimiter(character, run: run, before: before, after: after) {
                    position += run
                    continue
                }
                output.append(contentsOf: characters[position..<(position + run)])
                position += run
                continue
            }
            output.append(character)
            position += 1
        }
        var result = ""
        for (offset, character) in output.enumerated() where !removed.contains(offset) { result.append(character) }
        return String(MarkdownLine.trimmed(result[...]))
    }

    private static func runLength(_ characters: [Character], from start: Int) -> Int {
        var end = start
        while end < characters.count, characters[end] == characters[start] { end += 1 }
        return end - start
    }

    private static func closingTicks(_ characters: [Character], from start: Int, length: Int) -> Int? {
        var position = start
        while position < characters.count {
            if characters[position] == "`" {
                let run = runLength(characters, from: position)
                if run == length { return position }
                position += run
            } else {
                position += 1
            }
        }
        return nil
    }

    private static func closingParenthesis(_ characters: [Character], from start: Int) -> Int? {
        var depth = 0
        var position = start
        while position < characters.count {
            let character = characters[position]
            if character == "(" { depth += 1 }
            if character == ")" {
                if depth == 0 { return position }
                depth -= 1
            }
            position += 1
        }
        return nil
    }

    /// Flanking rules, simplified from CommonMark: `_` does not mark emphasis inside a word, `~` only in runs of 1 or 2.
    private static func isDelimiter(_ marker: Character, run: Int, before: Character?, after: Character?) -> Bool {
        let afterSpace = after.map { $0.isWhitespace } ?? true
        let beforeSpace = before.map { $0.isWhitespace } ?? true
        let afterPunctuation = after.map { $0.isPunctuation || $0.isSymbol } ?? false
        let beforePunctuation = before.map { $0.isPunctuation || $0.isSymbol } ?? false
        let leftFlanking = !afterSpace && (!afterPunctuation || beforeSpace || beforePunctuation)
        let rightFlanking = !beforeSpace && (!beforePunctuation || afterSpace || afterPunctuation)
        switch marker {
        case "_":
            return (leftFlanking && (!rightFlanking || beforePunctuation)) || (rightFlanking && (!leftFlanking || afterPunctuation))
        case "~":
            return run <= 2 && (leftFlanking || rightFlanking)
        default:
            return leftFlanking || rightFlanking
        }
    }

    private static func isASCIIPunctuation(_ character: Character) -> Bool {
        guard let ascii = character.asciiValue else { return false }
        return (33...47).contains(ascii) || (58...64).contains(ascii) || (91...96).contains(ascii) || (123...126).contains(ascii)
    }
}
