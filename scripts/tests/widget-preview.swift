import AppKit
import SwiftUI
import WidgetKit

/// Run through widget-preview.sh so the offscreen host has the extension's compiled localized resources.
@main
struct StudyWidgetPreviewCheck {
    private struct Failure: LocalizedError {
        let errorDescription: String?
        init(_ message: String) { errorDescription = message }
    }

    @MainActor static func main() throws {
        guard CommandLine.arguments.count == 2 else { throw Failure("Expected an output directory") }
        let destination = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
        let sample = try verifyTimeline()
        let expectedKeys = ["widget.name", "widget.description", "widget.recall", "widget.today", "widget.review",
                            "widget.access.today", "widget.access.review"] + RecallPrompt.allCases.map(\.rawValue)

        _ = NSApplication.shared
        let defaults = UserDefaults.standard
        let prior = defaults.string(forKey: "uiLanguage")
        defer {
            if let prior { defaults.set(prior, forKey: "uiLanguage") } else { defaults.removeObject(forKey: "uiLanguage") }
        }
        for language in ["en", "zh-Hans", "ja", "ko"] {
            guard let resource = Bundle.main.url(forResource: language, withExtension: "lproj"),
                  let localized = Bundle(url: resource) else { throw Failure("Missing language: " + language) }
            for key in expectedKeys {
                let value = localized.localizedString(forKey: key, value: nil, table: nil)
                guard !value.isEmpty, value != key else { throw Failure("Missing \(language): \(key)") }
            }
            defaults.set(language, forKey: "uiLanguage")
            for dark in [false, true] {
                for family in [WidgetFamily.systemSmall, .systemMedium] {
                    let size = CGSize(width: family == .systemSmall ? 155 : 329, height: 155)
                    let name = (family == .systemSmall ? "small-" : "medium-") + language + (dark ? "-dark" : "-light")
                    let content = DailyStudyContent(entry: sample, family: family)
                        .padding(Theme.Space.l)
                        .frame(width: size.width, height: size.height)
                        .background(Theme.canvas)
                        .environment(\.locale, Locale(identifier: language))
                        .environment(\.colorScheme, dark ? .dark : .light)
                    try render(content, size: size, dark: dark, output: destination.appendingPathComponent(name + ".png"))
                }
            }
        }
        print("Verified seven daily prompts, the local midnight timeline and both links. Rendered 16 native widget snapshots.")
    }

    private static func verifyTimeline() throws -> DailyStudyEntry {
        var cal = Calendar(identifier: .gregorian)
        guard let zone = TimeZone(identifier: "America/Los_Angeles") else { throw Failure("Missing time zone") }
        cal.timeZone = zone
        guard let friday = cal.date(from: DateComponents(year: 2026, month: 3, day: 6, hour: 12)) else {
            throw Failure("Invalid fixture date")
        }
        let entries = DailyStudyProvider.entries(from: friday, calendar: cal)
        guard entries.count == 8, entries.first?.date == friday, entries.first?.prompt == .predict,
              entries.last?.prompt == entries.first?.prompt, Set(entries.map(\.prompt)).count == 7 else {
            throw Failure("Timeline does not cover a full local week")
        }
        for (prior, next) in zip(entries, entries.dropFirst()) {
            guard next.date == cal.startOfDay(for: next.date),
                  cal.dateComponents([.day], from: cal.startOfDay(for: prior.date), to: next.date).day == 1 else {
                throw Failure("Timeline skipped a local midnight")
            }
        }
        guard zip(entries, entries.dropFirst()).contains(where: { $1.date.timeIntervalSince($0.date) == 23 * 3600 }) else {
            throw Failure("DST fixture missed its 23-hour day")
        }
        guard entries[0].dayLabel(locale: Locale(identifier: "en_US")).contains("Fri") else {
            throw Failure("Displayed weekday and recall prompt use different time zones")
        }
        guard StudyWidgetRoute.today.url.absoluteString == "bolearn://study/today",
              StudyWidgetRoute.review.url.absoluteString == "bolearn://study/review" else {
            throw Failure("Unexpected widget destination")
        }
        return entries[0]
    }

    @MainActor private static func render<V: View>(_ view: V, size: CGSize, dark: Bool, output: URL) throws {
        let frame = CGRect(origin: .zero, size: size)
        let host = NSHostingView(rootView: view)
        let window = NSWindow(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        window.contentView = host
        host.frame = frame
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.1))
        host.layoutSubtreeIfNeeded()
        guard let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width * 2),
                                             pixelsHigh: Int(size.height * 2), bitsPerSample: 8, samplesPerPixel: 4,
                                             hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                             bytesPerRow: 0, bitsPerPixel: 0) else { throw Failure("Bitmap creation failed") }
        bitmap.size = size
        host.cacheDisplay(in: host.bounds, to: bitmap)
        guard let png = bitmap.representation(using: .png, properties: [:]) else { throw Failure("PNG encoding failed") }
        try png.write(to: output)
    }
}
