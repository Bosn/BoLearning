import Foundation
import XCTest
@testable import BoLearnCore

final class MarkdownTests: XCTestCase {
    private func parse(_ text: String) -> [MarkdownBlock] { MarkdownDocument.parse(text) }

    // MARK: 1. Headings

    func testATXHeadings() {
        XCTAssertEqual(parse("# One\n## Two ##\n###### Six"), [
            .heading(level: 1, text: "One"), .heading(level: 2, text: "Two"), .heading(level: 6, text: "Six"),
        ])
        XCTAssertEqual(parse("### Use **bold** here ###   "), [.heading(level: 3, text: "Use **bold** here")])
    }

    func testHeadingEdgeCases() {
        XCTAssertEqual(parse("#hashtag"), [.paragraph("#hashtag")])
        XCTAssertEqual(parse("####### seven"), [.paragraph("####### seven")])
        XCTAssertEqual(parse("# C#"), [.heading(level: 1, text: "C#")])
        XCTAssertEqual(parse("## Title #tag"), [.heading(level: 2, text: "Title #tag")])
        XCTAssertEqual(parse("#"), [.heading(level: 1, text: "")])
        XCTAssertEqual(parse("Intro\n# Heading\nBody"), [
            .paragraph("Intro"), .heading(level: 1, text: "Heading"), .paragraph("Body"),
        ])
        // No setext headings: the underline is a rule.
        XCTAssertEqual(parse("Title\n---"), [.paragraph("Title"), .rule])
        XCTAssertEqual(parse("Title\n==="), [.paragraph("Title ===")])
    }

    // MARK: 2. Fenced code

    func testFencedCode() {
        XCTAssertEqual(parse("```swift\nlet a = 1\n\nprint(a)\n```"), [
            .code(language: "swift", text: "let a = 1\n\nprint(a)"),
        ])
        XCTAssertEqual(parse("~~~\nplain\n~~~"), [.code(language: nil, text: "plain")])
        XCTAssertEqual(parse("```go run main.go\nfunc main() {}\n```"), [.code(language: "go", text: "func main() {}")])
        XCTAssertEqual(parse("````md\n```\ninner\n```\n````"), [.code(language: "md", text: "```\ninner\n```")])
        XCTAssertEqual(parse("```\n# not a heading\n- not a list\n```"), [
            .code(language: nil, text: "# not a heading\n- not a list"),
        ])
    }

    func testFencedCodeEdgeCases() {
        XCTAssertEqual(parse("Text\n```py\nx = 1\n\ny = 2"), [.paragraph("Text"), .code(language: "py", text: "x = 1\n\ny = 2")])
        XCTAssertEqual(parse("~~~\n```\n~~~"), [.code(language: nil, text: "```")])
        XCTAssertEqual(parse("```\n```"), [.code(language: nil, text: "")])
        XCTAssertEqual(parse("```\nfunc f() {\n\treturn\n}\n```"), [.code(language: nil, text: "func f() {\n\treturn\n}")])
        XCTAssertEqual(parse("  ```\n  indented\n    more\n  ```"), [.code(language: nil, text: "indented\n  more")])
        XCTAssertEqual(parse("``not a fence``"), [.paragraph("``not a fence``")])
        XCTAssertEqual(parse("```\ncode\n```   \nafter"), [.code(language: nil, text: "code"), .paragraph("after")])
    }

    // MARK: 3. Paragraphs

    func testParagraphJoins() {
        XCTAssertEqual(parse("one\ntwo\n\nthree"), [.paragraph("one two"), .paragraph("three")])
        XCTAssertEqual(parse("hard  \nbreak\\\nagain"), [.paragraph("hard\nbreak\nagain")])
        XCTAssertEqual(parse("  leading\n   spaces  "), [.paragraph("leading spaces")])
    }

    func testCJKParagraphJoins() {
        XCTAssertEqual(parse("日本語の\n文章です。\nそして"), [.paragraph("日本語の文章です。そして")])
        XCTAssertEqual(parse("中文\n句子"), [.paragraph("中文句子")])
        XCTAssertEqual(parse("日本語\nEnglish\n日本語"), [.paragraph("日本語 English 日本語")])
        // Korean separates words with spaces.
        XCTAssertEqual(parse("한국어\n문장"), [.paragraph("한국어 문장")])
    }

    // MARK: 4. Lists

    func testBulletAndOrderedLists() {
        XCTAssertEqual(parse("- one\n- two"), [
            .list(ordered: false, start: 1, items: [[.paragraph("one")], [.paragraph("two")]]),
        ])
        XCTAssertEqual(parse("3. three\n4. four"), [
            .list(ordered: true, start: 3, items: [[.paragraph("three")], [.paragraph("four")]]),
        ])
        XCTAssertEqual(parse("1) a\n2) b"), [.list(ordered: true, start: 1, items: [[.paragraph("a")], [.paragraph("b")]])])
        XCTAssertEqual(parse("* a\n+ b"), [
            .list(ordered: false, start: 1, items: [[.paragraph("a")]]),
            .list(ordered: false, start: 1, items: [[.paragraph("b")]]),
        ])
        XCTAssertEqual(parse("- a\n1. b"), [
            .list(ordered: false, start: 1, items: [[.paragraph("a")]]),
            .list(ordered: true, start: 1, items: [[.paragraph("b")]]),
        ])
        XCTAssertEqual(parse("1. a\n1) b"), [
            .list(ordered: true, start: 1, items: [[.paragraph("a")]]),
            .list(ordered: true, start: 1, items: [[.paragraph("b")]]),
        ])
    }

    func testListItemsContainBlocks() {
        let text = """
        - First item
          continues here.

          Second paragraph.
          - nested
          - nested two
        - ```swift
          let x = 1
          ```
        - > quoted
        """
        XCTAssertEqual(parse(text), [
            .list(ordered: false, start: 1, items: [
                [
                    .paragraph("First item continues here."),
                    .paragraph("Second paragraph."),
                    .list(ordered: false, start: 1, items: [[.paragraph("nested")], [.paragraph("nested two")]]),
                ],
                [.code(language: "swift", text: "let x = 1")],
                [.quote([.paragraph("quoted")])],
            ]),
        ])
    }

    func testListEdgeCases() {
        XCTAssertEqual(parse("- a\n\n- b"), parse("- a\n- b"))
        XCTAssertEqual(parse("- [ ] open\n- [x] done\n- [X] Done\n- [y] other"), [
            .list(ordered: false, start: 1, items: [
                [.paragraph("☐ open")], [.paragraph("☑ done")], [.paragraph("☑ Done")], [.paragraph("[y] other")],
            ]),
        ])
        // A lazy continuation line joins the item's paragraph.
        XCTAssertEqual(parse("- lazy\ncontinuation"), [.list(ordered: false, start: 1, items: [[.paragraph("lazy continuation")]])])
        // A two-space nested list under an ordered item still nests.
        XCTAssertEqual(parse("1. step\n  - detail\n  - more\n2. next"), [
            .list(ordered: true, start: 1, items: [
                [.paragraph("step"), .list(ordered: false, start: 1, items: [[.paragraph("detail")], [.paragraph("more")]])],
                [.paragraph("next")],
            ]),
        ])
        // Only "1." interrupts a paragraph.
        XCTAssertEqual(parse("The year\n2024. was long"), [.paragraph("The year 2024. was long")])
        XCTAssertEqual(parse("Steps:\n1. go"), [.paragraph("Steps:"), .list(ordered: true, start: 1, items: [[.paragraph("go")]])])
        XCTAssertEqual(parse("- a\n\nafter"), [.list(ordered: false, start: 1, items: [[.paragraph("a")]]), .paragraph("after")])
        XCTAssertEqual(parse("-\n- b"), [.list(ordered: false, start: 1, items: [[], [.paragraph("b")]])])
        XCTAssertEqual(parse("-no space"), [.paragraph("-no space")])
        XCTAssertEqual(parse("*emphasis* first"), [.paragraph("*emphasis* first")])
        XCTAssertEqual(parse("- a\n- - -\n- b"), [
            .list(ordered: false, start: 1, items: [[.paragraph("a")]]), .rule,
            .list(ordered: false, start: 1, items: [[.paragraph("b")]]),
        ])
    }

    // MARK: 5. Quotes

    func testQuotes() {
        XCTAssertEqual(parse("> one\n> two\n>\n> three"), [.quote([.paragraph("one two"), .paragraph("three")])])
        XCTAssertEqual(parse("> outer\n>> inner"), [.quote([.paragraph("outer"), .quote([.paragraph("inner")])])])
        XCTAssertEqual(parse("> lazy\ncontinued"), [.quote([.paragraph("lazy continued")])])
        XCTAssertEqual(parse("> a\n\n> b"), [.quote([.paragraph("a")]), .quote([.paragraph("b")])])
    }

    func testQuoteEdgeCases() {
        XCTAssertEqual(parse("> a\n# h"), [.quote([.paragraph("a")]), .heading(level: 1, text: "h")])
        XCTAssertEqual(parse("> ```\n> code\nnot lazy"), [.quote([.code(language: nil, text: "code")]), .paragraph("not lazy")])
        XCTAssertEqual(parse(">no space"), [.quote([.paragraph("no space")])])
        XCTAssertEqual(parse("> - item\n> - item two"), [
            .quote([.list(ordered: false, start: 1, items: [[.paragraph("item")], [.paragraph("item two")]])]),
        ])
    }

    // MARK: 6. Callouts

    func testCallouts() {
        XCTAssertEqual(parse("> [!NOTE]\n> Body text."), [.callout(kind: .note, title: nil, blocks: [.paragraph("Body text.")])])
        XCTAssertEqual(parse("> [!tip] Remember this\n> Use the index."), [
            .callout(kind: .tip, title: "Remember this", blocks: [.paragraph("Use the index.")]),
        ])
        let kinds: [(String, CalloutKind)] = [
            ("NOTE", .note), ("TIP", .tip), ("IMPORTANT", .important), ("WARNING", .warning),
            ("CAUTION", .warning), ("EXAMPLE", .example), ("Example", .example),
        ]
        for (word, kind) in kinds {
            XCTAssertEqual(parse("> [!\(word)]\n> x"), [.callout(kind: kind, title: nil, blocks: [.paragraph("x")])], word)
        }
    }

    func testCalloutEdgeCases() {
        XCTAssertEqual(parse("> [!DANGER]\n> body"), [.quote([.paragraph("[!DANGER] body")])])
        XCTAssertEqual(parse("> [!WARNING]"), [.callout(kind: .warning, title: nil, blocks: [])])
        XCTAssertEqual(parse("> Text with [!NOTE] inside"), [.quote([.paragraph("Text with [!NOTE] inside")])])
        XCTAssertEqual(parse("> [!NOTE]\n>\n> - a\n> - b\n>\n> ```sh\n> ls\n> ```"), [
            .callout(kind: .note, title: nil, blocks: [
                .list(ordered: false, start: 1, items: [[.paragraph("a")], [.paragraph("b")]]),
                .code(language: "sh", text: "ls"),
            ]),
        ])
    }

    // MARK: 7. Checks

    func testCheckBlock() {
        let text = """
        <details>
        <summary>Check yourself: What does defer do when a function panics?</summary>

        Deferred calls still run, in last-in-first-out order.
        </details>
        After.
        """
        XCTAssertEqual(parse(text), [
            .check(question: "Check yourself: What does defer do when a function panics?",
                   answer: [.paragraph("Deferred calls still run, in last-in-first-out order.")]),
            .paragraph("After."),
        ])
    }

    func testCheckVariants() {
        XCTAssertEqual(parse("<details><summary> Same line </summary>\nAnswer\n</details>"), [
            .check(question: "Same line", answer: [.paragraph("Answer")]),
        ])
        XCTAssertEqual(parse("<DETAILS open class=\"x\">\n<Summary class=\"q\">Upper</SUMMARY>\nA\n</Details>"), [
            .check(question: "Upper", answer: [.paragraph("A")]),
        ])
        XCTAssertEqual(parse("<details>\n<summary>Open ended</summary>\n\nStill answer\n\n- point"), [
            .check(question: "Open ended", answer: [
                .paragraph("Still answer"), .list(ordered: false, start: 1, items: [[.paragraph("point")]]),
            ]),
        ])
        XCTAssertEqual(parse("<details>\nNo summary here.\n</details>"), [.check(question: "", answer: [.paragraph("No summary here.")])])
        XCTAssertEqual(parse("<details><summary>Q</summary>A inline</details>"), [.check(question: "Q", answer: [.paragraph("A inline")])])
        XCTAssertEqual(parse("<details>\n<summary>Two\nlines</summary>\nA\n</details>"), [.check(question: "Two lines", answer: [.paragraph("A")])])
        XCTAssertEqual(parse("<details>\n<summary>Unclosed summary\n\nBody\n</details>"), [
            .check(question: "Unclosed summary", answer: [.paragraph("Body")]),
        ])
    }

    func testChecksInsideContainers() {
        let fence = "```"
        let text = """
        1. Try it:
           <details>
           <summary>What prints?</summary>

           \(fence)go
           fmt.Println("</details>")
           \(fence)
           </details>
        2. Next

        > [!TIP] Practice
        > <details>
        > <summary>Why?</summary>
        > Because.
        > </details>
        """
        XCTAssertEqual(parse(text), [
            .list(ordered: true, start: 1, items: [
                [
                    .paragraph("Try it:"),
                    .check(question: "What prints?", answer: [.code(language: "go", text: "fmt.Println(\"</details>\")")]),
                ],
                [.paragraph("Next")],
            ]),
            .callout(kind: .tip, title: "Practice", blocks: [.check(question: "Why?", answer: [.paragraph("Because.")])]),
        ])
        XCTAssertEqual(parse("<details>\n<summary>Outer</summary>\n<details>\n<summary>Inner</summary>\nX\n</details>\nY\n</details>"), [
            .check(question: "Outer", answer: [.check(question: "Inner", answer: [.paragraph("X")]), .paragraph("Y")]),
        ])
        XCTAssertEqual(parse("<detailsx>\ntext"), [.paragraph("<detailsx> text")])
        XCTAssertEqual(parse("</details>"), [.paragraph("</details>")])
    }

    // MARK: 8. Tables

    func testTables() {
        let text = """
        | Term | Meaning | Count |
        |:-----|:-------:|------:|
        | `a|b` | pipe \\| inside | 3 |
        | short |
        | x | y | z | extra |
        """
        XCTAssertEqual(parse(text), [
            .table(MarkdownTable(
                header: ["Term", "Meaning", "Count"], alignments: [.leading, .center, .trailing],
                rows: [["`a|b`", "pipe | inside", "3"], ["short", "", ""], ["x", "y", "z"]])),
        ])
        XCTAssertEqual(parse("a | b\n--- | ---\n1 | 2\n\nafter"), [
            .table(MarkdownTable(header: ["a", "b"], alignments: [.leading, .leading], rows: [["1", "2"]])),
            .paragraph("after"),
        ])
    }

    func testTableEdgeCases() {
        XCTAssertEqual(parse("| a | b |\n| c | d |"), [.paragraph("| a | b | | c | d |")])
        XCTAssertEqual(parse("| a | b |\n| --- |"), [.paragraph("| a | b | | --- |")])
        XCTAssertEqual(parse("| a | b |\n| -x- | --- |"), [.paragraph("| a | b | | -x- | --- |")])
        XCTAssertEqual(parse("Intro line\n| h |\n|---|\n| v |\nplain text"), [
            .paragraph("Intro line"),
            .table(MarkdownTable(header: ["h"], alignments: [.leading], rows: [["v"]])),
            .paragraph("plain text"),
        ])
        XCTAssertEqual(parse("| h |\n|---|\n| `x \\| y` |"), [
            .table(MarkdownTable(header: ["h"], alignments: [.leading], rows: [["`x | y`"]])),
        ])
        XCTAssertEqual(parse("| h |\n|---|\n| `unclosed | cell |"), [
            .table(MarkdownTable(header: ["h"], alignments: [.leading], rows: [["`unclosed"]])),
        ])
    }

    // MARK: 9. Thematic breaks

    func testRules() {
        XCTAssertEqual(parse("---\n***\n___\n- - -\n *  *  * "), [.rule, .rule, .rule, .rule, .rule])
        XCTAssertEqual(parse("a\n***\nb"), [.paragraph("a"), .rule, .paragraph("b")])
    }

    func testRuleEdgeCases() {
        XCTAssertEqual(parse("--"), [.paragraph("--")])
        XCTAssertEqual(parse("-*-"), [.paragraph("-*-")])
        XCTAssertEqual(parse("***bold***"), [.paragraph("***bold***")])
    }

    // MARK: 10. HTML

    func testHTMLComments() {
        XCTAssertEqual(parse("<!-- hidden -->\nVisible"), [.paragraph("Visible")])
        XCTAssertEqual(parse("a\n<!--\nmulti\nline\n-->\nb"), [.paragraph("a"), .paragraph("b")])
        XCTAssertEqual(parse("<!-- x --> tail text"), [.paragraph("tail text")])
        XCTAssertEqual(parse("<!-- unterminated\nkept"), [.paragraph("<!-- unterminated kept")])
    }

    func testOtherHTMLStaysText() {
        XCTAssertEqual(parse("<br>\n<span>hi</span>"), [.paragraph("<br> <span>hi</span>")])
        XCTAssertEqual(parse("<summary>stray</summary>"), [.paragraph("<summary>stray</summary>")])
    }

    // MARK: 11. Whitespace and line endings

    func testLineEndingsAndBlankLines() {
        XCTAssertEqual(parse("\n\n# T\r\none\r\ntwo\rthree\n\n\n"), [.heading(level: 1, text: "T"), .paragraph("one two three")])
        XCTAssertEqual(parse(""), [])
        XCTAssertEqual(parse("   \n\t\n"), [])
        XCTAssertEqual(parse("\u{FEFF}# Title"), [.heading(level: 1, text: "Title")])
    }

    func testIndentationAndTabs() {
        XCTAssertEqual(parse("    not code"), [.paragraph("not code")])
        XCTAssertEqual(parse("\tnot code either"), [.paragraph("not code either")])
        XCTAssertEqual(parse("    # not heading"), [.paragraph("# not heading")])
        XCTAssertEqual(parse("-\tTabbed item\n\tcontinued"), [
            .list(ordered: false, start: 1, items: [[.paragraph("Tabbed item continued")]]),
        ])
        XCTAssertEqual(parse("- a\n\t- nested"), [
            .list(ordered: false, start: 1, items: [[.paragraph("a"), .list(ordered: false, start: 1, items: [[.paragraph("nested")]])]]),
        ])
    }

    // MARK: Plain text, reading time, headings

    func testPlainText() {
        let blocks = parse("""
        # The **main** idea
        Use `defer` and [the docs](https://example.com/docs) or ![a chart](chart.png).
        snake_case stays, 2 * 3 stays, ~~old~~ goes, \\*literal\\*.

        | A | B |
        |---|---|
        | 1 | *2* |

        ---
        > [!NOTE] Title
        > Body
        """)
        XCTAssertEqual(MarkdownDocument.plainText(blocks), """
        The main idea
        Use defer and the docs or a chart. snake_case stays, 2 * 3 stays, old goes, *literal*.
        A\tB
        1\t2
        Title
        Body
        """)
    }

    func testReadingMinutes() {
        let words = Array(repeating: "word", count: 340).joined(separator: " ")
        XCTAssertEqual(MarkdownDocument.readingMinutes(parse(words)), 2)
        XCTAssertEqual(MarkdownDocument.readingMinutes(parse(words), wordsPerMinute: 340), 1)
        XCTAssertEqual(MarkdownDocument.readingMinutes([]), 1)
        let japanese = String(repeating: "日本語の文章", count: 160)  // 960 CJK characters
        XCTAssertEqual(MarkdownDocument.readingMinutes(parse(japanese)), 3)
        let code = "```\n" + Array(repeating: "x()", count: 30).joined(separator: "\n") + "\n```"  // 180 seconds
        XCTAssertEqual(MarkdownDocument.readingMinutes(parse(code)), 3)
        let checks = Array(repeating: "<details>\n<summary>Q</summary>\nA\n</details>", count: 9).joined(separator: "\n\n")
        XCTAssertEqual(MarkdownDocument.readingMinutes(parse(checks)), 3)  // 180 seconds plus 18 words
        XCTAssertEqual(MarkdownDocument.readingMinutes(parse(words), wordsPerMinute: 0), 340 * 60 / 60)
    }

    func testHeadingsForContents() {
        let blocks = parse("# A\n## B\n#### Deep\n> # Quoted\n### C")
        let headings = MarkdownDocument.headings(blocks)
        XCTAssertEqual(headings.map(\.level), [1, 2, 3])
        XCTAssertEqual(headings.map(\.text), ["A", "B", "C"])
    }

    // MARK: Robustness

    func testNestingIsCapped() {
        let text = String(repeating: ">", count: 40) + " deep"
        let blocks = parse(text)
        XCTAssertLessThanOrEqual(depth(blocks), BlockParser.maxDepth + 1)
        XCTAssertTrue(MarkdownDocument.plainText(blocks).contains("deep"))
        var nested = ""
        for level in 0..<30 { nested += String(repeating: "  ", count: level) + "- level\(level)\n" }
        let listBlocks = parse(nested)
        XCTAssertLessThanOrEqual(depth(listBlocks), BlockParser.maxDepth + 1)
        let plain = MarkdownDocument.plainText(listBlocks)
        for level in 0..<30 { XCTAssertTrue(plain.contains("level\(level)"), "level\(level)") }
    }

    func testPathologicalInputIsFastAndKeepsText() {
        var parts: [String] = []
        var generator = SeededGenerator(seed: 7)
        let pieces = [
            ">", "- ", "* ", "1. ", "```", "~~~~", "<details>", "<summary>", "</summary>", "| a | b |", "|---|---|",
            "\t", "    ", "[!NOTE]", "<!--", "word", "語", "\\", "`", "**", "\n", "\n", "\n", "\n\n",
        ]
        var size = 0
        while size < 200_000 {
            let piece = pieces[Int(generator.next() % UInt64(pieces.count))]
            parts.append(piece)
            size += piece.utf8.count
        }
        let random = parts.joined()
        let deepQuotes = String(repeating: ">", count: 50_000) + " x\n" + String(repeating: "- ", count: 50_000) + "y\n"
        let deepLists = (0..<4_000).map { String(repeating: " ", count: $0 % 40) + "- item\($0)" }.joined(separator: "\n")
        let fences = String(repeating: "````\n```\n~~~\ntext\n", count: 10_000)
        let details = String(repeating: "<details>\n<summary>q\n> - ", count: 10_000)
        let comments = String(repeating: "<!-- open\n", count: 20_000)
        let tables = String(repeating: "| `a | b `` c |\n|---|---|\n", count: 5_000)
        for input in [random, deepQuotes, deepLists, fences, details, comments, tables] {
            let start = Date()
            let blocks = parse(input)
            let elapsed = Date().timeIntervalSince(start)
            XCTAssertLessThan(elapsed, 10, "parse took \(elapsed) s for \(input.utf8.count) bytes")
            XCTAssertLessThanOrEqual(depth(blocks), BlockParser.maxDepth + 1)
            _ = MarkdownDocument.readingMinutes(blocks)
            if input != comments { assertKeepsText(input, blocks: blocks) }
        }
    }

    func testRandomInputsKeepText() {
        var generator = SeededGenerator(seed: 42)
        let pieces = [
            "> ", "- ", "+ ", "2) ", "```js", "```", "<details>", "</details>", "<summary>Q", "</summary>", "| x | y |",
            "| :-: | --: |", "# ", "---", "[!TIP] t", "alpha", "beta", "かな", "漢字", "한글", "  ", "\t", "\n", "\n", "\n\n",
            "[link](https://example.com/z)", "*em*", "_u_",
        ]
        for _ in 0..<300 {
            var text = ""
            for _ in 0..<(Int(generator.next() % 60) + 1) {
                text += pieces[Int(generator.next() % UInt64(pieces.count))]
            }
            assertKeepsText(text, blocks: parse(text))
        }
    }

    // MARK: Realistic lessons

    func testEnglishLesson() {
        let fence = "```"
        let lesson = """
        # Cleaning Up with `defer`

        You open a file, read it, and an early `return` skips the `Close` call. The file handle leaks.

        ## Learning outcomes

        - Explain when a deferred call runs.
        - Predict the order of several deferred calls.
        - [ ] Use `defer` to release a resource.

        ## How it works

        A deferred call runs when the surrounding function returns,
        whether it returns normally or panics.

        > [!IMPORTANT] Arguments are evaluated early
        > The arguments of a deferred call are evaluated when the `defer` statement runs, not when the call runs.

        | Situation | Deferred calls run? |
        |-----------|:-------------------:|
        | normal return | yes |
        | panic | yes |
        | `os.Exit` | no |

        ### Worked example

        1. Open the file.
        2. Defer the close immediately:

           \(fence)go
           f, err := os.Open("notes.txt")
           if err != nil {
           \treturn err
           }
           defer f.Close()
           \(fence)

        3. Read as usual.

        > [!WARNING]
        > A `defer` inside a loop runs only when the function returns.

        ---

        ## Check yourself

        <details>
        <summary>Check yourself: What does defer do when a function panics?</summary>

        Deferred calls still run, in last-in-first-out order.
        </details>

        <details>
        <summary>Check yourself: In what order do three deferred calls run?</summary>

        Last in, first out: the third runs first.
        </details>
        <!-- generated: fictional sample -->
        """
        let blocks = parse(lesson)
        XCTAssertEqual(blocks.count, 15)
        XCTAssertEqual(blocks.first, .heading(level: 1, text: "Cleaning Up with `defer`"))
        XCTAssertEqual(blocks[4], .heading(level: 2, text: "How it works"))
        XCTAssertEqual(blocks[5], .paragraph(
            "A deferred call runs when the surrounding function returns, whether it returns normally or panics."))
        XCTAssertEqual(blocks[3], .list(ordered: false, start: 1, items: [
            [.paragraph("Explain when a deferred call runs.")],
            [.paragraph("Predict the order of several deferred calls.")],
            [.paragraph("☐ Use `defer` to release a resource.")],
        ]))
        guard case let .callout(kind, title, body) = blocks[6] else { return XCTFail("expected a callout") }
        XCTAssertEqual(kind, .important)
        XCTAssertEqual(title, "Arguments are evaluated early")
        XCTAssertEqual(body.count, 1)
        guard case let .table(table) = blocks[7] else { return XCTFail("expected a table") }
        XCTAssertEqual(table.alignments, [.leading, .center])
        XCTAssertEqual(table.rows.count, 3)
        XCTAssertEqual(table.rows[2], ["`os.Exit`", "no"])
        XCTAssertEqual(blocks[9], .list(ordered: true, start: 1, items: [
            [.paragraph("Open the file.")],
            [.paragraph("Defer the close immediately:"), .code(language: "go", text: """
            f, err := os.Open("notes.txt")
            if err != nil {
            \treturn err
            }
            defer f.Close()
            """)],
            [.paragraph("Read as usual.")],
        ]))
        guard case .callout(.warning, nil, _) = blocks[10] else { return XCTFail("expected a warning") }
        XCTAssertEqual(blocks[11], .rule)
        XCTAssertEqual(blocks[13], .check(
            question: "Check yourself: What does defer do when a function panics?",
            answer: [.paragraph("Deferred calls still run, in last-in-first-out order.")]))
        guard case let .check(question, _) = blocks[14] else { return XCTFail("expected a check") }
        XCTAssertEqual(question, "Check yourself: In what order do three deferred calls run?")
        XCTAssertEqual(MarkdownDocument.headings(blocks).map(\.text), [
            "Cleaning Up with `defer`", "Learning outcomes", "How it works", "Worked example", "Check yourself",
        ])
        XCTAssertFalse(MarkdownDocument.plainText(blocks).contains("generated"))
        XCTAssertEqual(MarkdownDocument.readingMinutes(blocks), 2)
        assertKeepsText(lesson, blocks: blocks)
    }

    func testJapaneseLesson() {
        let lesson = """
        # 第3課：カフェで注文する

        初めてのカフェで、メニューを見ても
        何と言えばいいか分からない。この課では、丁寧な注文の言い方を学びます。

        ## 語彙

        | 単語 | 読み | 意味 |
        | --- | --- | --- |
        | 注文 | ちゅうもん | order |
        | お冷 | おひや | water (served free) |
        | 持ち帰り | もちかえり | takeout |

        ## 会話

        > 店員：いらっしゃいませ。ご注文は？
        > 客：コーヒーを一つください。
        > 店員：店内でお召し上がりですか。
        > 客：いいえ、持ち帰りでお願いします。

        > [!TIP] 「ください」と「お願いします」
        > どちらも丁寧ですが、「お願いします」の方が柔らかく聞こえます。

        ## 確認

        <details>
        <summary>確認：「takeout」は日本語で何と言いますか。</summary>

        「持ち帰り」です。
        </details>

        <details><summary>確認：水を頼むとき、何と言いますか。</summary>
        「お冷をください」と言います。
        </details>
        """
        let blocks = parse(lesson)
        XCTAssertEqual(blocks.count, 10)
        XCTAssertEqual(blocks[1], .paragraph("初めてのカフェで、メニューを見ても何と言えばいいか分からない。この課では、丁寧な注文の言い方を学びます。"))
        guard case let .table(table) = blocks[3] else { return XCTFail("expected a table") }
        XCTAssertEqual(table.header, ["単語", "読み", "意味"])
        XCTAssertEqual(table.rows[1], ["お冷", "おひや", "water (served free)"])
        XCTAssertEqual(blocks[5], .quote([.paragraph("店員：いらっしゃいませ。ご注文は？客：コーヒーを一つください。店員：店内でお召し上がりですか。客：いいえ、持ち帰りでお願いします。")]))
        XCTAssertEqual(blocks[6], .callout(kind: .tip, title: "「ください」と「お願いします」", blocks: [
            .paragraph("どちらも丁寧ですが、「お願いします」の方が柔らかく聞こえます。"),
        ]))
        XCTAssertEqual(blocks[8], .check(question: "確認：「takeout」は日本語で何と言いますか。", answer: [.paragraph("「持ち帰り」です。")]))
        XCTAssertEqual(blocks[9], .check(question: "確認：水を頼むとき、何と言いますか。", answer: [.paragraph("「お冷をください」と言います。")]))
        XCTAssertEqual(MarkdownDocument.headings(blocks).map(\.level), [1, 2, 2, 2])
        XCTAssertGreaterThanOrEqual(MarkdownDocument.readingMinutes(blocks), 1)
        assertKeepsText(lesson, blocks: blocks)
    }

    // MARK: Helpers

    private func depth(_ blocks: [MarkdownBlock]) -> Int {
        var deepest = 0
        for block in blocks {
            let children: [[MarkdownBlock]]
            switch block {
            case let .list(_, _, items): children = items
            case let .quote(inner): children = [inner]
            case let .callout(_, _, inner): children = [inner]
            case let .check(_, answer): children = [answer]
            default: children = []
            }
            let below: Int = children.map { depth($0) }.max() ?? 0
            deepest = max(deepest, 1 + below)
        }
        return deepest
    }

    /// Every letter of the input, outside syntax that is removed by design, appears in the plain text at least as often.
    private func assertKeepsText(_ input: String, blocks: [MarkdownBlock], file: StaticString = #filePath, line: UInt = #line) {
        var visible = input
        // Comments, tags, callout markers, link destinations, task boxes and fence info strings are not visible text.
        // Text after a closing tag starts a new line, so a fence there may open with an info string too.
        let removals = [
            "<!--[\\s\\S]*?-->", "(?i)</?(details|summary)\\b[^>]*>", "(?i)\\[!(note|tip|important|warning|caution|example)\\]",
            "\\]\\([^)]*\\)", "(?m)^(?:[ \\t>]|[-+*][ \\t]|[0-9]{1,9}[.)][ \\t])*(?:```|~~~)[^\\n]*$", "\\[[xX]\\]",
            "(?:```|~~~)[`~]*[^\\s`~]*",
        ]
        for pattern in removals {
            guard let expression = try? NSRegularExpression(pattern: pattern) else { return XCTFail("bad pattern", file: file, line: line) }
            let range = NSRange(visible.startIndex..., in: visible)
            visible = expression.stringByReplacingMatches(in: visible, range: range, withTemplate: " ")
        }
        let plain = MarkdownDocument.plainText(blocks)
        let expected = letterCounts(visible)
        let actual = letterCounts(plain)
        for (letter, count) in expected where (actual[letter] ?? 0) < count {
            XCTFail("lost '\(letter)': \(actual[letter] ?? 0) of \(count) in \(input.prefix(300).debugDescription)", file: file, line: line)
            return
        }
    }

    private func letterCounts(_ text: String) -> [Character: Int] {
        var counts: [Character: Int] = [:]
        for character in text where character.isLetter { counts[character, default: 0] += 1 }
        return counts
    }
}

/// Deterministic generator so the random tests are reproducible.
private struct SeededGenerator {
    private var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        return state >> 33
    }
}
