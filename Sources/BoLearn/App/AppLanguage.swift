import Foundation

enum AppLanguage {
    static let codes = ["zh-Hans", "en", "ja", "ko"]
    static let names = ["zh-Hans": "简体中文", "en": "English", "ja": "日本語", "ko": "한국어"]

    static func resolve(_ setting: String, preferred: [String] = Locale.preferredLanguages) -> String {
        if codes.contains(setting) { return setting }
        for candidate in preferred {
            let base = candidate.lowercased().split(whereSeparator: { $0 == "-" || $0 == "_" }).first
            if base == "zh" { return "zh-Hans" }
            if let base, codes.contains(String(base)) { return String(base) }
        }
        return "zh-Hans"
    }

    static var current: String {
        current(in: .standard)
    }

    static func current(in defaults: UserDefaults) -> String {
        resolve(defaults.string(forKey: "uiLanguage") ?? "system")
    }
}
