import Foundation
import JavaScriptCore
import SwiftUI

/// Tokenizes on a background executor. The bundled scripts receive lesson code as a string argument.
actor CodeHighlighting {
    struct Input: Hashable, Sendable {
        let language: String?
        let source: String
    }

    static let shared = CodeHighlighting()

    private lazy var tokenize: JSValue? = Self.loadTokenizer()
    private let cache: NSCache<NSString, CachedHighlight> = {
        let cache = NSCache<NSString, CachedHighlight>()
        cache.countLimit = 96
        cache.totalCostLimit = 2 * 1024 * 1024
        return cache
    }()

    func highlight(_ input: Input) -> AttributedString? {
        guard !Task.isCancelled, let language = input.language?.lowercased(), !language.isEmpty,
              !input.source.isEmpty, input.source.utf8.count <= 64 * 1024 else { return nil }
        let key = (language + "\n" + input.source) as NSString
        if let cached = cache.object(forKey: key) { return cached.text }
        guard let spans = tokenize?.call(withArguments: [language, input.source])?.toArray() as? [[String]],
              !spans.isEmpty else { return nil }

        var highlighted = AttributedString()
        for span in spans {
            guard span.count == 2 else { return nil }
            var text = AttributedString(span[1])
            if let color = Self.color(for: span[0]) { text.foregroundColor = color }
            highlighted.append(text)
        }
        guard String(highlighted.characters).utf8.elementsEqual(input.source.utf8) else { return nil }
        cache.setObject(CachedHighlight(highlighted), forKey: key, cost: input.source.utf8.count + spans.count * 64)
        return highlighted
    }

    private static func color(for role: String) -> Color? {
        switch role {
        case "keyword": Theme.Syntax.keyword
        case "string": Theme.Syntax.string
        case "type": Theme.Syntax.type
        case "function": Theme.Syntax.function
        case "literal": Theme.Syntax.literal
        case "comment": Theme.Syntax.comment
        case "operator": Theme.Syntax.operatorSymbol
        default: nil
        }
    }

    private static func loadTokenizer() -> JSValue? {
        // Look beside the packaged app's catalogs, then in the SwiftPM resource bundle for tests and swift run.
        // Resolve relative paths because some versions of Bundle.module embed the absolute build path.
        let main = Bundle.main
        let packageResources = [main.resourceURL, Bundle(for: CachedHighlight.self).resourceURL, main.bundleURL]
            .compactMap { $0?.appendingPathComponent("BoLearn_BoLearn.bundle") }
            .compactMap { Bundle(url: $0)?.resourceURL }
        let candidates = [main.resourceURL].compactMap { $0 } + packageResources
        guard let directory = candidates.map({ $0.appendingPathComponent("Syntax") })
            .first(where: { FileManager.default.fileExists(atPath: $0.path) }),
              let prism = try? String(contentsOf: directory.appendingPathComponent("prism.min.js"), encoding: .utf8),
              let bridge = try? String(contentsOf: directory.appendingPathComponent("tokenize.js"), encoding: .utf8),
              let context = JSContext() else { return nil }
        context.evaluateScript(prism)
        guard context.exception == nil else { return nil }
        return context.evaluateScript(bridge)
    }
}

private final class CachedHighlight {
    let text: AttributedString

    init(_ text: AttributedString) { self.text = text }
}
