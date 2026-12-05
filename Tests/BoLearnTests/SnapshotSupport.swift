import AppKit
import SwiftUI
import XCTest
@testable import BoLearn

/// Renders views to PNG files so that a person can look at them. Rendering is active only when the
/// BOLEARN_SHOTS environment variable names an output directory, as it does in CI.
@MainActor
enum Snapshot {
    static var directory: URL? {
        guard let path = ProcessInfo.processInfo.environment["BOLEARN_SHOTS"], !path.isEmpty else { return nil }
        return URL(fileURLWithPath: path, isDirectory: true)
    }

    /// Lays the view out in an offscreen window, so AppKit-backed controls draw as they do in the app,
    /// and writes `<name>.png` at two pixels per point.
    static func write<Content: View>(_ name: String, size: CGSize, dark: Bool = false, language: String = "en",
                                     @ViewBuilder _ content: () -> Content) throws {
        guard let directory else { return }
        let restoreLanguage = setLanguage(language)
        defer { restoreLanguage() }
        let window = makeWindow(size: size, dark: dark, language: language, content: content)
        // One turn of the run loop lets onAppear handlers and deferred layout finish.
        RunLoop.main.run(until: Date().addingTimeInterval(0.4))
        try capture(window, named: name, size: size, in: directory)
    }

    /// Yields the main actor so asynchronous view tasks can publish their results before capture.
    static func writeAfterUpdates<Content: View>(_ name: String, size: CGSize, dark: Bool, language: String,
                                                 @ViewBuilder _ content: () -> Content) async throws {
        guard let directory else { return }
        let restoreLanguage = setLanguage(language)
        defer { restoreLanguage() }
        let window = makeWindow(size: size, dark: dark, language: language, content: content)
        try await Task.sleep(for: .milliseconds(400))
        try capture(window, named: name, size: size, in: directory)
    }

    private static func setLanguage(_ language: String) -> () -> Void {
        let defaults = UserDefaults.standard
        let previous: String? = defaults.string(forKey: "uiLanguage")
        defaults.set(language, forKey: "uiLanguage")
        return {
            if let previous { defaults.set(previous, forKey: "uiLanguage") } else { defaults.removeObject(forKey: "uiLanguage") }
        }
    }

    private static func makeWindow<Content: View>(size: CGSize, dark: Bool, language: String,
                                                  content: () -> Content) -> NSWindow {
        let root = content()
            .frame(width: size.width, height: size.height)
            .background(Theme.canvas)
            .environment(\.locale, Locale(identifier: language))
            .environment(\.colorScheme, dark ? .dark : .light)
        let frame = CGRect(origin: .zero, size: size)
        let host = NSHostingView(rootView: root)
        host.frame = frame
        let window = NSWindow(contentRect: frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        return window
    }

    private static func capture(_ window: NSWindow, named name: String, size: CGSize, in directory: URL) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        guard let host = window.contentView else { throw CocoaError(.fileWriteUnknown) }
        host.layoutSubtreeIfNeeded()
        let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width * 2), pixelsHigh: Int(size.height * 2),
                                      bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                      colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)
        guard let bitmap else { throw CocoaError(.fileWriteUnknown) }
        bitmap.size = size
        host.cacheDisplay(in: host.bounds, to: bitmap)
        guard let data = bitmap.representation(using: .png, properties: [:]) else { throw CocoaError(.fileWriteUnknown) }
        try data.write(to: directory.appendingPathComponent(name + ".png"))
    }
}
