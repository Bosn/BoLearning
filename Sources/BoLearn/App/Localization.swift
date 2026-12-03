import Foundation
import SwiftUI

private enum Catalog {
    static let values: [String: [String: Any]] = {
        let packaged = Bundle.main.resourceURL?.appendingPathComponent("Catalogs")
        var directory: URL?
        if let packaged, FileManager.default.fileExists(atPath: packaged.path) {
            directory = packaged
        }
        #if DEBUG
        // Development and test runs read the catalogs beside the sources. A SwiftPM resource bundle would
        // embed the build directory's absolute path in the release executable.
        if directory == nil {
            directory = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
                .appendingPathComponent("Catalogs")
        }
        #endif
        guard let directory else { return [:] }
        var result: [String: [String: Any]] = [:]
        for file
            in (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil))
            ?? [] where file.pathExtension == "xcstrings"
        {
            guard let data = try? Data(contentsOf: file),
                let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
                let entries = json["strings"] as? [String: [String: Any]]
            else { continue }
            result.merge(entries) { first, _ in first }
        }
        return result
    }()

    static let controlsByLanguage: [String: [String: String]] = {
        var result = [String: [String: String]]()
        for key in values.keys.sorted() {
            guard let languages = values[key]?["localizations"] as? [String: [String: Any]] else { continue }
            for (language, entry) in languages {
                if let unit = entry["stringUnit"] as? [String: Any], let title = unit["value"] as? String {
                    // Shared translations (e.g. multiple "Close" actions) are ambiguous without an explicit identifier.
                    if result[language]?[title] == nil { result[language, default: [:]][title] = key }
                    else { result[language, default: [:]][title] = "" }
                }
            }
        }
        return result
    }()

    static func value(_ key: String, count: Int? = nil) -> String {
        guard let entries = values[key]?["localizations"] as? [String: [String: Any]],
            let entry = entries[AppLanguage.current] ?? entries["en"]
        else { return key }
        if let count, let variations = entry["variations"] as? [String: Any],
            let plurals = variations["plural"] as? [String: [String: Any]],
            let form = (count == 1 ? plurals["one"] : nil) ?? plurals["other"],
            let unit = form["stringUnit"] as? [String: Any], let value = unit["value"] as? String
        {
            return value
        }
        return (entry["stringUnit"] as? [String: Any])?["value"] as? String ?? key
    }
}

func catalogContains(_ key: String) -> Bool { Catalog.values[key] != nil }
func catalogControl(named label: String) -> String? {
    guard let key = Catalog.controlsByLanguage[AppLanguage.current]?[label], !key.isEmpty else { return nil }
    return key
}

func L(_ key: String) -> String { Catalog.value(key) }
func LF(_ key: String, _ arguments: CVarArg...) -> String {
    String(format: L(key), locale: Locale(identifier: AppLanguage.current), arguments: arguments)
}
/// A unit label shown beside a number that is drawn separately, such as "minutes" under a large figure.
/// The catalog holds `<key>.one` and `<key>.other`, because a plural variation must contain its number.
func LU(_ key: String, _ count: Int) -> String {
    L(count == 1 ? key + ".one" : key + ".other")
}
func LC(_ key: String, _ count: Int) -> String {
    String(
        format: Catalog.value(key, count: count), locale: Locale(identifier: AppLanguage.current),
        arguments: [count])
}

enum Presentation {
    static var locale: Locale { Locale(identifier: AppLanguage.current) }
    static func date(_ date: Date, time: Bool = false) -> String {
        date.formatted(
            Date.FormatStyle(date: .abbreviated, time: time ? .shortened : .omitted).locale(locale))
    }
    static func duration(_ seconds: Double) -> String {
        let formatter = DateComponentsFormatter()
        var calendar = Calendar.current
        calendar.locale = locale
        formatter.calendar = calendar
        formatter.unitsStyle = .abbreviated
        formatter.allowedUnits = seconds < 60 ? [.second] : [.hour, .minute]
        return formatter.string(from: max(0, seconds)) ?? "0"
    }
}

enum Palette {
    static let teal: Color = Theme.jade
    static let ember: Color = Theme.ember
    static let levels: [Color] = Theme.levels
}
