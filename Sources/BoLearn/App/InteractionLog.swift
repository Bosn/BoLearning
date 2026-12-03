import AppKit
import Darwin
import SwiftUI

enum InteractionSurface: String, Codable {
    case home, library, review, tree, dashboard, history, settings, courseHome, course, daily
    case reading, practice, adjustedPractice, tutor, newGoal, outline, revision, batch, challenge, archive, feedback

    fileprivate var priority: Int {
        switch self {
        case .reading, .practice: return 1
        case .tutor: return 0 // Visible beside a lesson, focused only on interaction.
        case .newGoal, .outline, .revision, .batch, .challenge, .archive, .feedback, .adjustedPractice: return 2
        default: return 0
        }
    }
}

struct InteractionEvent: Encodable {
    enum Kind: String, Encodable { case navigate, shown, hidden, use, click, activate, scroll, gesture, dwell }
    var date = Date()
    let kind: Kind
    let surface: InteractionSurface
    var courseID: UUID?
    var lessonID: UUID?
    var control: String?
    var role: String?
    var button: Int?
    var x: Int?
    var y: Int?
    var seconds: TimeInterval?
}

/// One private file per app session. Pending bytes survive temporary write failures and partial writes.
final class InteractionWriter {
    private let queue = DispatchQueue(label: "org.bolearn.interactions.writer", qos: .utility)
    private let files: LibraryFiles
    let path = "interactions/" + UUID().uuidString + ".jsonl"
    private var pending = Data()
    private let encoder: JSONEncoder

    init(files: LibraryFiles) {
        self.files = files
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .custom { date, encoder in
            var value = encoder.singleValueContainer()
            try value.encode(formatter.string(from: date))
        }
        self.encoder = encoder
    }

    func enqueue(_ events: [InteractionEvent]) {
        guard !events.isEmpty else { return }
        queue.async {
            for event in events {
                guard let encoded = try? self.encoder.encode(event) else { continue }
                self.pending.append(encoded)
                self.pending.append(0x0a)
            }
            self.writePending()
        }
    }
    @discardableResult func flush() -> Bool {
        queue.sync { writePending(); return pending.isEmpty }
    }
    private func writePending() {
        guard !pending.isEmpty else { return }
        let flags = O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC
        let root = Darwin.open(files.root.path, flags)
        guard root >= 0 else { return }
        defer { Darwin.close(root) }
        guard mkdirat(root, "interactions", 0o700) == 0 || errno == EEXIST else { return }
        let directory = openat(root, "interactions", flags)
        guard directory >= 0 else { return }
        defer { Darwin.close(directory) }
        let name = (path as NSString).lastPathComponent
        let fd = openat(directory, name, O_WRONLY | O_CREAT | O_APPEND | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC, 0o600)
        guard fd >= 0 else { return }
        defer { Darwin.close(fd) }
        var info = stat()
        guard fstat(fd, &info) == 0, (info.st_mode & S_IFMT) == S_IFREG, info.st_nlink == 1 else { return }
        let written = pending.withUnsafeBytes { buffer -> Int in
            guard let base = buffer.baseAddress else { return 0 }
            var offset = 0
            while offset < buffer.count {
                let count = Darwin.write(fd, base.advanced(by: offset), buffer.count - offset)
                if count < 0 && errno == EINTR { continue }
                guard count > 0 else { break }
                offset += count
            }
            return offset
        }
        pending.removeFirst(written)
    }
}

@MainActor
final class InteractionLog: ObservableObject {
    static let idleInterval: TimeInterval = 300
    private var writer: InteractionWriter?
    private var retiredWriters = [InteractionWriter]()
    private var root: URL?
    private weak var studyClock: StudyClock?
    private var buffer = [InteractionEvent]()
    private var base: InteractionSurface = .home
    private var courseID: UUID?
    private var lessonID: UUID?
    private var visible = [(id: UUID, surface: InteractionSurface)]()
    private var focus: InteractionSurface?
    private var surface: InteractionSurface {
        visible.last(where: { $0.surface.priority == 2 })?.surface ?? focus
            ?? visible.last(where: { $0.surface.priority == 1 })?.surface ?? base
    }
    private var since: Date?
    private var lastInput = Date()
    private var lastScroll = Date.distantPast
    private var sleeping = false
    private var locked = false
    private var monitor: Any?
    private var heartbeat: Timer?
    private var observers = [(NotificationCenter, NSObjectProtocol)]()

    func attach(_ files: LibraryFiles, clock: StudyClock) {
        guard files.root != root else { return }
        closeInterval()
        submit()
        if let writer, !writer.flush() { retiredWriters.append(writer) }
        root = files.root
        studyClock = clock
        writer = InteractionWriter(files: files)
        visible.removeAll()
        base = .home; focus = nil; courseID = nil; lessonID = nil
        if monitor == nil { install() }
        activity()
        record(.navigate)
    }

    /// The surface a destination is logged as, and the course it belongs to.
    static func surface(for destination: Destination) -> (surface: InteractionSurface, course: UUID?) {
        switch destination {
        case .home: return (.home, nil)
        case .library: return (.library, nil)
        case .review: return (.review, nil)
        case .tree: return (.tree, nil)
        case .dashboard: return (.dashboard, nil)
        case .history: return (.history, nil)
        case .settings: return (.settings, nil)
        case .courseHome(let id): return (.courseHome, id)
        case .course(let id): return (.course, id)
        case .daily(let id): return (.daily, id)
        }
    }

    func navigate(_ destination: Destination, lesson: UUID?) {
        let (next, course) = Self.surface(for: destination)
        let nextLesson = next == .course ? lesson : nil
        guard next != base || course != courseID || nextLesson != lessonID else { return }
        closeInterval()
        base = next; courseID = course; lessonID = nextLesson; focus = nil
        record(.navigate, on: next)
        activity()
    }

    fileprivate func show(_ screen: InteractionSurface, id: UUID) {
        guard !visible.contains(where: { $0.id == id && $0.surface == screen }) else { return }
        closeInterval()
        visible.removeAll { $0.id == id }
        visible.append((id, screen))
        if screen.priority > 0 { focus = nil }
        record(.shown, on: screen)
        resume()
    }
    fileprivate func hide(id: UUID) {
        guard let index = visible.firstIndex(where: { $0.id == id }) else { return }
        closeInterval()
        let removed = visible.remove(at: index)
        if focus == removed.surface { focus = nil }
        record(.hidden, on: removed.surface)
        resume()
    }
    func use(_ publicControl: String) {
        guard catalogContains(publicControl) else { return }
        activity()
        record(.use, control: publicControl)
    }
    private func record(_ kind: InteractionEvent.Kind, on screen: InteractionSurface? = nil, control: String? = nil) {
        append(InteractionEvent(kind: kind, surface: screen ?? surface, courseID: courseID, lessonID: lessonID, control: control))
    }
    private func append(_ event: InteractionEvent) {
        guard writer != nil else { return }
        buffer.append(event)
        if buffer.count >= 64 { submit() }
    }
    private func submit() {
        writer?.enqueue(buffer)
        buffer.removeAll(keepingCapacity: true)
    }
    private var active: Bool { NSApp.isActive && !sleeping && !locked }
    private func activity(at now: Date = .now) {
        guard active else { return }
        if now.timeIntervalSince(lastInput) > Self.idleInterval { closeInterval(at: now) }
        lastInput = now
        studyClock?.noteInteraction(at: now)
        resume(at: now)
    }
    private func resume(at now: Date = .now) {
        if writer != nil && active && since == nil && now.timeIntervalSince(lastInput) < Self.idleInterval { since = now }
    }
    static func dwell(from start: Date, until now: Date, lastInput: Date) -> TimeInterval {
        max(0, min(now, lastInput.addingTimeInterval(idleInterval)).timeIntervalSince(start))
    }
    private func closeInterval(at now: Date = .now) {
        guard let start = since else { return }
        since = nil
        let seconds = Self.dwell(from: start, until: now, lastInput: lastInput)
        if seconds > 0 {
            append(InteractionEvent(date: start, kind: .dwell, surface: surface, courseID: courseID, lessonID: lessonID, seconds: seconds))
        }
    }
    private func suspend() { closeInterval(); submit() }

    private func install() {
        let mask: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown, .otherMouseDown, .keyDown, .mouseMoved,
                                          .leftMouseDragged, .rightMouseDragged, .scrollWheel, .magnify, .swipe, .rotate]
        monitor = NSEvent.addLocalMonitorForEvents(matching: mask) { [weak self] event in
            MainActor.assumeIsolated { self?.handle(event) }
            return event
        }
        heartbeat = .scheduledTimer(withTimeInterval: 10, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.closeInterval(); self.resume(); self.submit()
            }
        }
        func observe(_ center: NotificationCenter, _ name: Notification.Name, _ action: @escaping (InteractionLog) -> Void) {
            let token = center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { if let self { action(self) } }
            }
            observers.append((center, token))
        }
        observe(.default, NSApplication.didBecomeActiveNotification) { $0.activity() }
        observe(.default, NSApplication.didResignActiveNotification) { $0.suspend() }
        observe(.default, NSApplication.willTerminateNotification) { $0.finish() }
        observe(NSWorkspace.shared.notificationCenter, NSWorkspace.willSleepNotification) { $0.sleeping = true; $0.suspend() }
        observe(NSWorkspace.shared.notificationCenter, NSWorkspace.didWakeNotification) { $0.sleeping = false; $0.activity() }
        observe(DistributedNotificationCenter.default(), Notification.Name("com.apple.screenIsLocked")) { $0.locked = true; $0.suspend() }
        observe(DistributedNotificationCenter.default(), Notification.Name("com.apple.screenIsUnlocked")) { $0.locked = false; $0.activity() }
    }
    func finish() {
        suspend()
        writer?.flush()
        retiredWriters.removeAll { $0.flush() }
    }

    private func handle(_ event: NSEvent) {
        guard root != nil, !sleeping, !locked else { return }
        activity()
        guard let window = event.window ?? NSApp.keyWindow, !window.isKind(of: NSSavePanel.self) else { return }
        let kind: InteractionEvent.Kind
        switch event.type {
        case .leftMouseDown, .rightMouseDown, .otherMouseDown: kind = .click
        case .keyDown:
            // Edit-field input, including its length and physical key codes, is never serialized.
            guard event.modifierFlags.contains(.command) || [36, 49, 76].contains(event.keyCode) else { return }
            kind = .activate
        case .scrollWheel, .magnify, .swipe, .rotate:
            let now = Date()
            guard now.timeIntervalSince(lastScroll) >= 0.8 else { return }
            lastScroll = now
            kind = event.type == .scrollWheel ? .scroll : .gesture
        default: return
        }
        let point = event.window == nil ? window.convertPoint(fromScreen: event.locationInWindow) : event.locationInWindow
        let hit: Any?
        if kind == .activate { hit = window.firstResponder }
        else { hit = window.contentView?.accessibilityHitTest(window.convertPoint(toScreen: point)) }
        let target = Self.target(for: hit)
        if target.secure { return }
        if kind == .activate && !["button", "picker", "choice", "toggle", "menu", "disclosure", "link"].contains(target.role) { return }
        if let pane = target.pane, pane != focus, visible.contains(where: { $0.surface == pane }) {
            closeInterval(); focus = pane; resume()
        }
        var row = InteractionEvent(kind: kind, surface: surface, courseID: courseID, lessonID: lessonID,
                                   control: target.control, role: target.role)
        if kind == .click {
            row.button = event.buttonNumber
            let bounds = window.frame.size
            if bounds.width > 0 && bounds.height > 0 {
                row.x = Int((1000 * min(1, max(0, point.x / bounds.width))).rounded())
                row.y = Int((1000 * min(1, max(0, 1 - point.y / bounds.height))).rounded())
            }
        }
        append(row)
    }
    static func target(for hit: Any?) -> (role: String, control: String?, pane: InteractionSurface?, secure: Bool) {
        let roles = ["AXButton": "button", "AXPopUpButton": "picker", "AXMenuItem": "menu", "AXRadioButton": "choice",
                     "AXCheckBox": "toggle", "AXTextField": "input", "AXTextArea": "input", "AXSlider": "slider",
                     "AXLink": "link", "AXScrollArea": "scrollArea", "AXStaticText": "text", "AXDisclosureTriangle": "disclosure"]
        var node = hit as? NSAccessibilityProtocol
        var role: String?, control: String?, pane: InteractionSurface?
        for _ in 0..<14 {
            guard let current = node else { break }
            if current.accessibilitySubrole()?.rawValue == "AXSecureTextField" { return ("input", nil, nil, true) }
            let rawRole = current.accessibilityRole()?.rawValue ?? ""
            let category = roles[rawRole]
            if role == nil { role = category }
            if let id = current.accessibilityIdentifier() {
                if id.hasPrefix("bolearn.surface.") { pane = pane ?? InteractionSurface(rawValue: String(id.dropFirst("bolearn.surface.".count))) }
                if control == nil && catalogContains(id) { control = id }
            }
            // Only allow exact public catalog labels on native controls. Never inspect field values, links, or window titles.
            if control == nil, ["button", "picker", "menu", "choice", "toggle", "disclosure"].contains(category ?? "") {
                if let title = current.accessibilityTitle() { control = catalogControl(named: title) }
                if control == nil, let label = current.accessibilityLabel() { control = catalogControl(named: label) }
            }
            node = current.accessibilityParent() as? NSAccessibilityProtocol
        }
        return (role ?? "area", control, pane, false)
    }
}

private struct InteractionLogKey: EnvironmentKey { static let defaultValue: InteractionLog? = nil }
extension EnvironmentValues {
    var interactionLog: InteractionLog? {
        get { self[InteractionLogKey.self] }
        set { self[InteractionLogKey.self] = newValue }
    }
}
private struct InteractionSurfaceModifier: ViewModifier {
    @Environment(\.interactionLog) var log
    @State var id = UUID()
    let surface: InteractionSurface
    func body(content: Content) -> some View {
        // A container element of its own keeps the surface identifier from replacing its controls' identifiers.
        content.accessibilityElement(children: .contain)
            .accessibilityIdentifier("bolearn.surface." + surface.rawValue)
            .onAppear { log?.show(surface, id: id) }
            .onChange(of: surface) { _, screen in log?.show(screen, id: id) }
            .onDisappear { log?.hide(id: id) }
    }
}
extension View {
    func interactionSurface(_ surface: InteractionSurface) -> some View { modifier(InteractionSurfaceModifier(surface: surface)) }
}
