#if DEBUG
import AppKit
import SwiftUI

/// A screenshot tour for CI and design review, compiled into debug builds only. It runs when the environment variable
/// BOLEARN_TOUR names an output folder: once the library has opened it writes `tour-started` there, sizes the window
/// to 1440 × 900, photographs every step in `steps` as `NN-name.png` and quits.
///
/// To add a step, append a `Step` to `steps`: a file name, what to do, and how long to let the screen settle.
@MainActor
enum SnapshotTour {
    struct Step {
        let name: String
        var settle: TimeInterval = 1.8
        let action: @MainActor (Context) -> Void
    }

    static var steps: [Step] {
        var steps: [Step] = [
            Step(name: "today") { $0.go(.home) },
            Step(name: "courses") { $0.go(.library) },
            Step(name: "course-home") { $0.openCourse() },
            Step(name: "lesson", settle: 2.4) { $0.openReading() },
            Step(name: "lesson-practice", settle: 2.4) { $0.openPractice() },
            Step(name: "daily", settle: 2.4) { $0.openDaily() },
            Step(name: "review") { $0.go(.review) },
            Step(name: "map") { $0.go(.tree) },
            Step(name: "insights") { $0.go(.dashboard) },
            Step(name: "history", settle: 2.4) { $0.go(.history) },
            Step(name: "settings") { $0.go(.settings) },
            Step(name: "new-goal", settle: 2.4) { $0.nav.creating = true },
            Step(name: "today-dark", settle: 2.6) { $0.appearance("dark"); $0.go(.home) },
            Step(name: "course-home-dark") { $0.openCourse() },
            Step(name: "lesson-dark", settle: 2.4) { $0.openReading() },
        ]
        for language in ["zh-Hans", "ja", "ko"] {
            steps.append(Step(name: "today-" + language, settle: 3) { context in
                context.appearance("light")
                context.language(language)
                context.go(.home)
            })
            steps.append(Step(name: "lesson-" + language, settle: 2.4) { $0.openReading() })
        }
        steps.append(Step(name: "courses-sidebar-hidden", settle: 3) { context in
            context.language("en")
            context.nav.showsSidebar = false
            context.go(.library)
        })
        return steps
    }

    /// What the steps act on. The courses and lessons are chosen once, before any step changes the history.
    @MainActor final class Context {
        let store: LearningStore
        let nav: Navigation
        let programming: Course?
        let japanese: Course?
        let readingLesson: Lesson?
        let practiceLesson: Lesson?

        init(store: LearningStore, nav: Navigation) {
            self.store = store
            self.nav = nav
            let general: [Course] = store.courses.filter { $0.targetLanguage == nil }
            let course: Course? = general.max { Context.lectures($0, store) < Context.lectures($1, store) }
            programming = course
            japanese = store.courses.first { $0.targetLanguage == "ja" }
            readingLesson = course.flatMap { Context.longestFinishedText($0, store) }
            practiceLesson = course.flatMap { (course: Course) -> Lesson? in
                let progress = CourseProgress(course: course, store: store)
                return progress.unfinishedSession ?? progress.next
            }
        }

        func go(_ destination: Destination) {
            nav.creating = false
            nav.destination = destination
        }

        func openCourse() {
            nav.creating = false
            if let programming { nav.open(programming) }
        }

        func openReading() {
            if let programming { nav.study(programming, readingLesson) }
        }

        func openPractice() {
            if let programming { nav.study(programming, practiceLesson) }
        }

        func openDaily() {
            if let japanese { nav.destination = .daily(japanese.id) }
        }

        /// Uses the same defaults keys as the Settings screen.
        func appearance(_ value: String) { UserDefaults.standard.set(value, forKey: "appearance") }
        func language(_ code: String) { UserDefaults.standard.set(code, forKey: "uiLanguage") }

        private static func lectures(_ course: Course, _ store: LearningStore) -> Int {
            course.lessons.filter { store.lecture(course: course.id, lesson: $0) != nil }.count
        }

        private static func longestFinishedText(_ course: Course, _ store: LearningStore) -> Lesson? {
            let progress = CourseProgress(course: course, store: store)
            var best: (lesson: Lesson, length: Int, finished: Bool)?
            for lesson in course.lessons {
                guard let text = store.lecture(course: course.id, lesson: lesson) else { continue }
                let finished: Bool = progress.completed(lesson)
                if let current = best, current.finished && !finished { continue }
                if let current = best, current.finished == finished && current.length >= text.count { continue }
                best = (lesson, text.count, finished)
            }
            return best?.lesson
        }
    }

    private static var started = false
    private static weak var window: NSWindow?

    static func startIfRequested(store: LearningStore, nav: Navigation) {
        guard !started, let path = ProcessInfo.processInfo.environment["BOLEARN_TOUR"], !path.isEmpty else { return }
        started = true
        let folder = URL(fileURLWithPath: path, isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        FileManager.default.createFile(atPath: folder.appendingPathComponent("tour-started").path, contents: Data())
        let context = Context(store: store, nav: nav)
        Task { @MainActor in await run(steps, in: folder, context: context) }
    }

    private static func run(_ steps: [Step], in folder: URL, context: Context) async {
        let defaults = UserDefaults.standard
        let language: String? = defaults.string(forKey: "uiLanguage")
        let appearance: String? = defaults.string(forKey: "appearance")
        context.language("en")
        context.appearance("light")
        try? await Task.sleep(for: .seconds(1.5))
        placeWindow()
        try? await Task.sleep(for: .seconds(1))
        for (index, step) in steps.enumerated() {
            step.action(context)
            try? await Task.sleep(for: .seconds(step.settle))
            let file: String = String(format: "%02d-", index + 1) + step.name + ".png"
            capture(to: folder.appendingPathComponent(file))
        }
        restore(language, forKey: "uiLanguage")
        restore(appearance, forKey: "appearance")
        NSApp.terminate(nil)
    }

    private static func restore(_ value: String?, forKey key: String) {
        if let value { UserDefaults.standard.set(value, forKey: key) } else { UserDefaults.standard.removeObject(forKey: key) }
    }

    private static func placeWindow() {
        let candidate: NSWindow? = NSApp.windows.first { $0.isVisible && $0.sheetParent == nil && $0.styleMask.contains(.titled) }
        guard let candidate, let screen = candidate.screen ?? NSScreen.main else {
            print("SnapshotTour: no window to place")
            return
        }
        window = candidate
        let visible: NSRect = screen.visibleFrame
        let size = NSSize(width: min(1440, visible.width), height: min(900, visible.height))
        let origin = NSPoint(x: visible.midX - size.width / 2, y: visible.midY - size.height / 2)
        candidate.setFrame(NSRect(origin: origin, size: size), display: true)
        candidate.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    /// Captures the window's rectangle on screen, so an attached sheet is included.
    private static func capture(to url: URL) {
        guard let window, let primary = NSScreen.screens.first else {
            print("SnapshotTour: no window to capture for " + url.lastPathComponent)
            return
        }
        let frame: NSRect = window.frame
        let top: CGFloat = primary.frame.maxY - frame.maxY
        let rect: String = String(format: "%.0f,%.0f,%.0f,%.0f", frame.minX, top, frame.width, frame.height)
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        process.arguments = ["-x", "-R" + rect, url.path]
        do {
            try process.run()
            process.waitUntilExit()
        } catch {
            print("SnapshotTour: screencapture failed: \(error.localizedDescription)")
        }
    }
}
#endif
