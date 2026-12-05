import SwiftUI
import XCTest
@testable import BoLearn

final class CodeHighlightingTests: XCTestCase {
    func testMainstreamGrammarsAndFenceAliases() async throws {
        let examples: [(label: String, source: String, token: String, color: Color)] = [
            ("Go", "package main\nfunc main() {}", "package", Theme.Syntax.keyword),
            ("c", "#include <stdio.h>\nint main(void) { return 0; }", "include", Theme.Syntax.keyword),
            ("C++", "auto value = std::vector<int>{42};", "auto", Theme.Syntax.keyword),
            ("java", "public class Beacon { String label = \"ready\"; }", "Beacon", Theme.Syntax.type),
            ("ts", "interface Beacon { port: number }", "interface", Theme.Syntax.keyword),
            ("js", "const total = 42;", "42", Theme.Syntax.literal),
            ("tsx", "const tag = <strong>{active}</strong>;", "strong", Theme.Syntax.type),
            ("python", "def greet():\n    # a comment\n    return f\"Hello {name}\"", "# a comment", Theme.Syntax.comment),
            ("swift", "let message = \"Hello\"", "\"Hello\"", Theme.Syntax.string),
            ("shell", "printf '%s\\n' \"$name\"", "printf", Theme.Syntax.type),
            ("rust", "fn signal() -> bool { true }", "fn", Theme.Syntax.keyword),
            ("sql", "SELECT name FROM beacons;", "SELECT", Theme.Syntax.keyword),
            ("html", "<div>Example</div>", "div", Theme.Syntax.type),
            ("json", "{\"active\": true}", "true", Theme.Syntax.literal),
            ("yaml", "# example\nactive: true", "# example", Theme.Syntax.comment),
        ]
        for example in examples {
            let result = await CodeHighlighting.shared.highlight(.init(language: example.label, source: example.source))
            let text = try XCTUnwrap(result, example.label)
            XCTAssertEqual(String(text.characters), example.source, example.label)
            XCTAssertTrue(text.runs.contains { run in
                run.foregroundColor == example.color && String(text[run.range].characters).contains(example.token)
            }, "\(example.label) should color \(example.token)")
        }
    }

    func testMultilineCodePreservesLiteralText() async throws {
        let source = "package main\r\n\r\n/* 中文\r\n   日本語 한국어 */\r\n\tvar text = `<b>& e\u{301} 🛰</b>`  \r\n"
        let result = await CodeHighlighting.shared.highlight(.init(language: "golang", source: source))
        let text = try XCTUnwrap(result)
        XCTAssertEqual(Array(String(text.characters).utf8), Array(source.utf8))
        XCTAssertTrue(text.runs.contains { run in
            run.foregroundColor == Theme.Syntax.comment && String(text[run.range].characters).contains("日本語 한국어")
        })
        XCTAssertTrue(text.runs.contains { run in
            run.foregroundColor == Theme.Syntax.string && String(text[run.range].characters).contains("<b>&")
        })
    }

    func testPlainTextFallback() async {
        for language in [nil, "unknown-language", "text", "__proto__"] {
            let result = await CodeHighlighting.shared.highlight(.init(language: language, source: "var count = 42"))
            XCTAssertNil(result)
        }
        let large = String(repeating: "let count = 42\n", count: 5_000)
        let result = await CodeHighlighting.shared.highlight(.init(language: "js", source: large))
        XCTAssertNil(result)
    }

    @MainActor
    func testCodeBlockSnapshots() async throws {
        guard Snapshot.directory != nil else { return }
        // Warm the bundled grammar engine before capturing the first asynchronous render.
        let result = await CodeHighlighting.shared.highlight(.init(language: "go", source: "package beacon"))
        XCTAssertNotNil(result)
        for language in ["en", "zh-Hans", "ja", "ko"] {
            for dark in [false, true] {
                let name = "code-blocks-" + language + (dark ? "-dark" : "-light")
                try await Snapshot.writeAfterUpdates(name, size: CGSize(width: 880, height: 605), dark: dark, language: language) {
                    HStack(alignment: .top, spacing: Theme.Space.l) {
                        MarkdownView(text: Self.lessonCode, lazy: false)
                        MarkdownView(text: Self.tutorCode, lazy: false)
                            .frame(width: 310)
                    }
                    .padding(Theme.Space.l)
                    .frame(maxHeight: .infinity, alignment: .top)
                }
            }
        }
    }

    private static let lessonCode = """
    ```go
    package beacon

    // Preserve the advertised port in the snapshot.
    func snapshot(port int) string {
        return fmt.Sprintf("port %d", port+1)
    }
    ```

    ```c
    #include <stdio.h>

    int main(void) {
        printf("ready %d\\n", 42);
        return 0;
    }
    ```

    ```c++
    #include <vector>

    auto readings() -> std::vector<int> {
        return {1, 2, 3};
    }
    ```
    """

    private static let tutorCode = """
    ```java
    record Beacon(String name, int port) {
        boolean active() { return port > 0; }
    }
    ```

    ```ts
    interface Beacon {
        name: string;
        port: number;
    }
    ```

    ```js
    const name = "Beacon";
    console.log(`Hello, ${name}!`);
    ```

    ```
    Beacon ready
    ```
    """
}
