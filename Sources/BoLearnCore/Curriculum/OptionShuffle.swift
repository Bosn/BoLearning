import Foundation

/// Models tend to put the right answer in a favourite position. Reordering the choices in the app removes
/// that pattern without trusting the model to shuffle.
public enum OptionShuffle {
    /// A permutation of `options` that depends only on `seed`, with `correctIndices` moved to match.
    /// Two-choice questions keep their order, as do questions whose options refer to each other by position.
    public static func shuffled(options: [String], correctIndices: [Int], seed: UUID) -> (options: [String], correctIndices: [Int]) {
        guard options.count >= 3, correctIndices.allSatisfy(options.indices.contains),
              !options.contains(where: refersToPosition) else { return (options, correctIndices) }
        var generator = SeededGenerator(seed: seed)
        var order = Array(options.indices)
        for index in stride(from: order.count - 1, to: 0, by: -1) {
            let other = Int(generator.next() % UInt64(index + 1))
            order.swapAt(index, other)
        }
        let moved = correctIndices.compactMap { original in order.firstIndex(of: original) }.sorted()
        return (order.map { options[$0] }, moved)
    }

    /// Phrases that only make sense next to the other options. Ordinary words such as "above", 以上 or 모두 are not
    /// enough on their own: "rises above 100" and "3次以上" are answers in their own right.
    private static let positionalPhrases = [
        "all of the above", "none of the above", "both of the above",
        "以上都", "以上皆", "上述",
        "上記の", "以上のすべて",
        "위의 모두", "위 보기",
    ]

    /// Two option letters joined by "and", as whole words: "A and B", "b and d".
    private static let letterPair = try? NSRegularExpression(pattern: #"(?<![a-z0-9])[a-f] and [a-f](?![a-z0-9])"#)

    static func refersToPosition(_ option: String) -> Bool {
        let text = option.lowercased()
        if positionalPhrases.contains(where: { text.contains($0) }) { return true }
        let range = NSRange(text.startIndex..., in: text)
        return letterPair?.firstMatch(in: text, range: range) != nil
    }

    /// SplitMix64: small, well distributed, and identical on every platform.
    struct SeededGenerator {
        private var state: UInt64

        init(seed: UUID) {
            let bytes = seed.uuid
            let values: [UInt8] = [bytes.0, bytes.1, bytes.2, bytes.3, bytes.4, bytes.5, bytes.6, bytes.7,
                                   bytes.8, bytes.9, bytes.10, bytes.11, bytes.12, bytes.13, bytes.14, bytes.15]
            var combined: UInt64 = 0
            for (index, value) in values.enumerated() {
                combined ^= UInt64(value) << UInt64((index % 8) * 8)
                if index == 7 { combined = combined &* 0x9E37_79B9_7F4A_7C15 }
            }
            state = combined
        }

        mutating func next() -> UInt64 {
            state = state &+ 0x9E37_79B9_7F4A_7C15
            var value = state
            value = (value ^ (value >> 30)) &* 0xBF58_476D_1CE4_E5B9
            value = (value ^ (value >> 27)) &* 0x94D0_49BB_1331_11EB
            return value ^ (value >> 31)
        }
    }
}
