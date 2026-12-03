import AppKit
import ApplicationServices
import Foundation

// Runs Apple's WidgetKit Simulator against one disposable, uniquely named host. Call via widget-smoke.sh --simulate.
struct CheckFailure: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

func attribute(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
    var value: CFTypeRef?
    return AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success ? value : nil
}
func children(_ element: AXUIElement) -> [AXUIElement] {
    attribute(element, "AXChildren") as? [AXUIElement] ?? []
}
func descendants(_ element: AXUIElement, depth: Int = 0) -> [AXUIElement] {
    [element] + (depth < 15 ? children(element).flatMap { descendants($0, depth: depth + 1) } : [])
}
func role(_ element: AXUIElement) -> String { attribute(element, "AXRole") as? String ?? "" }
func labels(_ element: AXUIElement) -> [String] {
    ["AXTitle", "AXValue", "AXDescription"].compactMap { attribute(element, $0) as? String }
}
func wait<T>(_ description: String, seconds: Double = 15, _ read: () -> T?) throws -> T {
    let deadline = Date().addingTimeInterval(seconds)
    repeat {
        if let value = read() { return value }
        RunLoop.main.run(until: Date().addingTimeInterval(0.15))
    } while Date() < deadline
    throw CheckFailure(message: "Timed out waiting for " + description)
}

func runSmoke(hostName: String, catalogs: [NSDictionary]) throws {
    guard AXIsProcessTrusted() else { throw CheckFailure(message: "Accessibility access is required for --simulate.") }
    let url = URL(fileURLWithPath: "/System/Library/CoreServices/WidgetKit Simulator.app")
    guard let id = Bundle(url: url)?.bundleIdentifier else { throw CheckFailure(message: "WidgetKit Simulator is unavailable.") }
    guard NSRunningApplication.runningApplications(withBundleIdentifier: id).isEmpty else {
        throw CheckFailure(message: "WidgetKit Simulator is already in use. Close it before running this optional smoke.")
    }
    let config = NSWorkspace.OpenConfiguration()
    config.createsNewApplicationInstance = true
    config.activates = false
    config.arguments = ["-AppleLanguages", "(\"en\")", "-ApplePersistenceIgnoreState", "YES", "-NSQuitAlwaysKeepsWindows", "NO"]
    var launch: Result<NSRunningApplication, Error>?
    NSWorkspace.shared.openApplication(at: url, configuration: config) { app, error in
        if let app { launch = .success(app) }
        else { launch = .failure(error ?? CheckFailure(message: "Unable to launch WidgetKit Simulator.")) }
    }
    let process = try wait("the simulator to launch") { launch }.get()
    defer { process.terminate() }
    let app = AXUIElementCreateApplication(process.processIdentifier)
    _ = try wait("the simulator to accept commands") { process.isFinishedLaunching && attribute(app, "AXMenuBar") != nil ? true : nil }
    process.activate(options: [])
    func nodes() -> [AXUIElement] {
        (attribute(app, "AXWindows") as? [AXUIElement] ?? []).flatMap { descendants($0) }
    }
    // Ask for a new document only when the simulator didn't automatically open its chooser.
    RunLoop.main.run(until: Date().addingTimeInterval(0.8))
    if (attribute(app, "AXWindows") as? [AXUIElement] ?? []).isEmpty {
        for down in [true, false] {
            let event = CGEvent(keyboardEventSource: nil, virtualKey: 45, keyDown: down)
            event?.flags = .maskCommand
            event?.postToPid(process.processIdentifier)
        }
    }
    func hostRows() -> [AXUIElement] {
        nodes().filter { role($0) == "AXOutline" }.flatMap { outline in
            attribute(outline, "AXRows") as? [AXUIElement] ?? children(outline).filter { role($0) == "AXRow" }
        }
    }
    func fixtureRow(_ row: AXUIElement) -> Bool {
        descendants(row).contains { element in labels(element).contains { $0.localizedCaseInsensitiveContains(hostName) } }
    }
    var maximumRows = 0
    let host: AXUIElement
    do {
        host = try wait("the isolated host in Apple's widget chooser", seconds: 35) {
            let rows = hostRows()
            maximumRows = max(maximumRows, rows.count)
            return rows.first(where: fixtureRow)
        }
    } catch {
        throw CheckFailure(message: error.localizedDescription + " (chooser exposed \(maximumRows) rows)")
    }
    let selected = AXUIElementSetAttributeValue(host, "AXSelected" as CFString, kCFBooleanTrue)
    // NSOutlineView can report selection to AX before its delegate receives a click.
    // Click only the uniquely identified host in the disposable Simulator process.
    func clickRow(_ row: AXUIElement) {
        _ = AXUIElementPerformAction(row, "AXScrollToVisible" as CFString)
        guard let origin = attribute(row, "AXPosition"), let extent = attribute(row, "AXSize") else { return }
        var point = CGPoint.zero, size = CGSize.zero
        guard AXValueGetValue(origin as! AXValue, .cgPoint, &point), AXValueGetValue(extent as! AXValue, .cgSize, &size) else { return }
        let target = CGPoint(x: point.x + min(50, size.width / 2), y: point.y + size.height / 2)
        for type in [CGEventType.leftMouseDown, .leftMouseUp] {
            CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: target, mouseButton: .left)?.postToPid(process.processIdentifier)
        }
    }
    _ = AXUIElementSetAttributeValue(host, "AXDisclosing" as CFString, kCFBooleanTrue)
    clickRow(host)
    RunLoop.main.run(until: Date().addingTimeInterval(1))
    func localized(_ key: String) -> [String] { catalogs.compactMap { $0[key] as? String } }
    let names = localized("widget.name") + ["BoLearnDailyStudy"]
    let actions = localized("widget.today") + localized("widget.access.today")
    guard names.count > 1, !actions.isEmpty else { throw CheckFailure(message: "Missing widget localizations.") }
    var openEnabled = false
    let title: AXUIElement
    do {
        title = try wait("the fixture's native widget descriptor", seconds: 30) {
            let visible = nodes()
            openEnabled = visible.contains { role($0) == "AXButton" && labels($0).contains("Open") && attribute($0, "AXEnabled") as? Bool == true }
            // New extensions may arrive after the initial application row. Select the
            // indented extension row; it drives the descriptor pane on the right.
            let candidates = hostRows().filter(fixtureRow)
            if let extensionRow = candidates.max(by: {
                (attribute($0, "AXDisclosureLevel") as? Int ?? 0) < (attribute($1, "AXDisclosureLevel") as? Int ?? 0)
            }), attribute(extensionRow, "AXSelected") as? Bool != true {
                _ = AXUIElementSetAttributeValue(extensionRow, "AXSelected" as CFString, kCFBooleanTrue)
            }
            return visible.first { element in labels(element).contains { value in names.contains { value.localizedCaseInsensitiveContains($0) } } }
        }
    } catch {
        throw CheckFailure(message: error.localizedDescription + " (selection result \(selected.rawValue), Open enabled: \(openEnabled))")
    }
    var ancestor = title
    for _ in 0..<6 {
        if role(ancestor) == "AXRow" {
            _ = AXUIElementSetAttributeValue(ancestor, "AXSelected" as CFString, kCFBooleanTrue)
            break
        }
        guard let parent = attribute(ancestor, "AXParent") else { break }
        ancestor = parent as! AXUIElement
    }
    let open = try wait("an enabled Open control") {
        nodes().first { role($0) == "AXButton" && labels($0).contains("Open") && attribute($0, "AXEnabled") as? Bool == true }
    }
    _ = AXUIElementPerformAction(open, kAXPressAction as CFString)
    let prompts = catalogs.flatMap { catalog in catalog.compactMap { key, value -> String? in
        guard (key as? String)?.hasPrefix("widget.prompt.") == true else { return nil }
        return value as? String
    } }
    _ = try wait("the hosted timeline with the widget's actual prompt and study action", seconds: 20) {
        let rendered = nodes().flatMap(labels)
        let has = { (text: String) in rendered.contains { $0.localizedCaseInsensitiveContains(text) } }
        return has("Small") && has("Medium") && actions.contains(where: has) && prompts.contains(where: has) ? true : nil
    }
    let medium = try wait("the Medium family control") {
        nodes().first { role($0) == "AXRadioButton" && labels($0).contains("Medium") }
    }
    _ = AXUIElementPerformAction(medium, kAXPressAction as CFString)
    let reviews = localized("widget.review") + localized("widget.access.review")
    _ = try wait("the Medium timeline with Study today and Review") {
        let rendered = nodes().flatMap(labels)
        let has = { (text: String) in rendered.contains { $0.localizedCaseInsensitiveContains(text) } }
        return actions.contains(where: has) && reviews.contains(where: has) ? true : nil
    }
    print("PASS: Apple's WidgetKit Simulator fetched the descriptor and rendered the small and medium timelines with their study and review actions")
}

do {
    guard CommandLine.arguments.count == 3 else { throw CheckFailure(message: "Expected a unique test host and its widget resources.") }
    let resources = URL(fileURLWithPath: CommandLine.arguments[2])
    let catalogs = try ["en", "zh-Hans", "ja", "ko"].map { locale -> NSDictionary in
        let url = resources.appendingPathComponent(locale + ".lproj/Localizable.strings")
        guard let strings = try PropertyListSerialization.propertyList(from: Data(contentsOf: url), format: nil) as? NSDictionary
        else { throw CheckFailure(message: "Missing widget resources for " + locale) }
        return strings
    }
    try runSmoke(hostName: CommandLine.arguments[1], catalogs: catalogs)
} catch {
    FileHandle.standardError.write(Data((error.localizedDescription + "\n").utf8))
    exit(1)
}
