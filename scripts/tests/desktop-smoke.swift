#!/usr/bin/env swift
// End-to-end acceptance test of the packaged app, driven through macOS accessibility with an offline, synthetic model.
//
//   swiftc scripts/tests/desktop-smoke.swift -o /tmp/desktop-smoke && /tmp/desktop-smoke dist/BoLearn.app [en zh-Hans ja ko]
//   /tmp/desktop-smoke dist/BoLearn.app --material-queue   (only the isolated four-course background task scenario)
//   /tmp/desktop-smoke dist/BoLearn.app --tutor            (only the isolated lesson tutor scenario)
//
// The invoking process needs Accessibility access. Screenshots and logs go to $BOLEARN_SMOKE_SHOTS (default: a folder in
// the temporary directory, printed at the end). Every stage reports PASS or FAIL; a failed step names what it waited for
// and lists what was on screen, and a screenshot of that moment is saved beside the log.
import AppKit
import ApplicationServices
import Foundation

// MARK: - Fictional fixtures

let pendingGoal = "Sample tide pool goal, first draft"
let resumedGoal = "Sample tide pool goal, second draft"
let backgroundText = "Sample background: weekend walks along a rocky shore."
let reviseRequest = "Sample request: give the second lesson a clear aim."
let recallAnswer = "Sample answer: it stings small prey and pulls it to its mouth."
let partialRecallAnswer = "Sample answer: it stings small prey."
let recallFeedback = "You explained how the anemone catches prey and moves it to its mouth."
let partialRecallFeedback = "You explained how it catches prey. Also describe where the food goes."
let courseTitles = ["en": "Sample Tide Pool Course", "zh-Hans": "示例潮池课程", "ja": "潮だまりのサンプル講座",
                    "ko": "조수 웅덩이 예시 강좌"]
let revisedSuffix = " (revised)"
let supersededTitle = "Superseded sample outline"
let approachText = "Sample approach: start with animals you can see at low tide."
let rationaleText = "Sample rationale: you start with animals that stay still, so you can look closely before anything moves."
let lessonOne = "Sample anemones"
let lessonTwo = "Sample crabs"
let lectureHeading = "Anemone tentacles"
let checkQuestion = "What do the tentacles do to small prey?"
let checkAnswer = "They sting the prey and pull it toward the mouth."
let choicePrompt = "Which animal catches prey with stinging tentacles?"
let choiceCode = "for _, animal := range tidePool {\n    fmt.Println(animal)\n}"
let choiceAnswer = "Sea anemone"
let hintPrompt = "Where does a hermit crab live?"
let hintAnswer = "In a borrowed shell"
let hintText = "Think about whose shell it is."
let recallPrompt = "Explain in your own words how an anemone feeds."
let recallModel = "It stings small animals with its tentacles and moves them to its mouth."
let tokens: [String: (input: Int, output: Int)] = ["outline": (157, 68), "refine": (211, 93), "lecture": (233, 79),
                                                   "exercises": (181, 57)]
// The demo library (scripts/ci/demo_library.py): the course to pause and its lesson that is in progress.
let demoCourse = "Command-Line Tools in Go"
let demoLesson = "Structs, methods and interfaces"

let manager = FileManager.default

// MARK: - Catalog

var catalog: [String: [String: Any]] = [:]

func loadCatalog(_ app: URL) throws {
    let folder = app.appendingPathComponent("Contents/Resources/Catalogs")
    for file in try manager.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil) where file.pathExtension == "xcstrings" {
        let json = try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any]
        let strings = json?["strings"] as? [String: [String: Any]] ?? [:]
        catalog.merge(strings) { first, _ in first }
    }
}

/// The catalog value as the app reads it: the string unit, or the plural form the app picks for `count`.
func entry(_ key: String, _ locale: String, count: Int? = nil) -> String {
    let languages = catalog[key]?["localizations"] as? [String: [String: Any]]
    guard let item = languages?[locale] ?? languages?["en"] else { return "<missing \(key)>" }
    if let variations = item["variations"] as? [String: Any], let plural = variations["plural"] as? [String: [String: Any]] {
        let form = ((count ?? 2) == 1 ? plural["one"] : nil) ?? plural["other"]
        return (form?["stringUnit"] as? [String: Any])?["value"] as? String ?? key
    }
    return (item["stringUnit"] as? [String: Any])?["value"] as? String ?? key
}

func text(_ key: String, _ locale: String) -> String { entry(key, locale) }
func format(_ key: String, _ locale: String, _ arguments: [CVarArg]) -> String {
    String(format: entry(key, locale), locale: Locale(identifier: locale), arguments: arguments)
}
func plural(_ key: String, _ locale: String, _ count: Int) -> String {
    String(format: entry(key, locale, count: count), locale: Locale(identifier: locale), arguments: [count])
}
func tokenCaption(_ kind: String, _ locale: String) -> String {
    let counts = tokens[kind]!
    return format("tasks.tokensCombined", locale, [String(counts.input), String(counts.output),
                                                  String(counts.input + counts.output)])
}

// MARK: - Accessibility snapshot

struct Node {
    let element: AXUIElement
    let role: String
    let identifier: String
    let labels: [String]
    let help: String
    let enabled: Bool
    let value: Any?

    func has(_ text: String) -> Bool { labels.contains(text) }
    func contains(_ text: String) -> Bool { labels.contains { $0.contains(text) } }
    var summary: String {
        let id = identifier.isEmpty ? "" : " #" + identifier
        let words = labels.map { String($0.replacingOccurrences(of: "\n", with: " ").prefix(90)) }.joined(separator: " | ")
        return role + id + (enabled ? "" : " (disabled)") + (words.isEmpty ? "" : " " + words)
    }
}

let attributeNames: [String] = ["AXRole", "AXIdentifier", "AXTitle", "AXDescription", "AXValue", "AXHelp",
                                "AXPlaceholderValue", "AXEnabled", "AXChildren"]

func attribute(_ element: AXUIElement, _ key: String) -> CFTypeRef? {
    var value: CFTypeRef?
    return AXUIElementCopyAttributeValue(element, key as CFString, &value) == .success ? value : nil
}

func collect(_ element: AXUIElement, depth: Int, into nodes: inout [Node]) {
    var values: CFArray?
    let result = AXUIElementCopyMultipleAttributeValues(element, attributeNames as CFArray,
                                                        AXCopyMultipleAttributeOptions(rawValue: 0), &values)
    guard result == .success, let list = values as? [Any], list.count == attributeNames.count else { return }
    func string(_ index: Int) -> String { list[index] as? String ?? "" }
    let labels: [String] = [2, 3, 4, 5, 6].map(string).filter { !$0.isEmpty }
    nodes.append(Node(element: element, role: string(0), identifier: string(1), labels: labels, help: string(5),
                      enabled: list[7] as? Bool ?? true, value: list[4]))
    guard depth < 70, let children = list[8] as? [AXUIElement] else { return }
    for child in children { collect(child, depth: depth + 1, into: &nodes) }
}

func subtree(_ element: AXUIElement) -> [Node] {
    var nodes: [Node] = []
    collect(element, depth: 0, into: &nodes)
    return nodes
}

func frame(_ element: AXUIElement) -> CGRect? {
    guard let sizeValue = attribute(element, "AXSize"), let positionValue = attribute(element, "AXPosition"),
          CFGetTypeID(sizeValue) == AXValueGetTypeID(), CFGetTypeID(positionValue) == AXValueGetTypeID() else { return nil }
    var size = CGSize.zero
    var origin = CGPoint.zero
    guard AXValueGetValue(sizeValue as! AXValue, .cgSize, &size),
          AXValueGetValue(positionValue as! AXValue, .cgPoint, &origin) else { return nil }
    return CGRect(origin: origin, size: size)
}

// MARK: - Results

struct StepFailure: Error, CustomStringConvertible {
    let description: String
}

final class Report {
    let shots: URL
    var stage = ""
    var stepName = ""
    var soft: [String] = []
    var results: [(stage: String, passed: Bool, detail: String)] = []
    var shotCount = 0

    init(shots: URL) { self.shots = shots }

    func step(_ name: String) {
        stepName = name
        print("    - " + name)
    }

    func fileName(_ name: String) -> String {
        shotCount += 1
        let safe = name.map { $0.isLetter || $0.isNumber || $0 == "-" ? $0 : "-" }
        return String(format: "%02d-", shotCount) + String(safe) + ".png"
    }
}

var report: Report!

/// Runs one numbered stage. A thrown failure ends the stage; soft failures are listed and the stage continues.
@discardableResult
func stage(_ title: String, _ session: Session?, _ body: () throws -> Void) -> Bool {
    report.stage = title
    report.soft = []
    print("\n== " + title)
    var thrown: String?
    do { try body() } catch { thrown = String(describing: error) }
    let failures: [String] = report.soft + (thrown.map { [$0] } ?? [])
    session?.screenshot("end " + title)
    let passed: Bool = failures.isEmpty
    report.results.append((title, passed, failures.joined(separator: "\n")))
    print(passed ? "PASS " + title : "FAIL " + title + "\n" + failures.map { "  ! " + $0 }.joined(separator: "\n"))
    return passed
}

func skip(_ title: String, because reason: String) {
    print("\n== " + title + "\nNOT RUN " + title + ": " + reason)
    report.results.append((title, false, "not run: " + reason))
}

// MARK: - Driving the app

final class Session {
    let process: Process
    let app: AXUIElement
    let locale: String

    init(process: Process, locale: String) {
        self.process = process
        self.locale = locale
        app = AXUIElementCreateApplication(process.processIdentifier)
        AXUIElementSetMessagingTimeout(app, 6)
    }

    var pid: pid_t { process.processIdentifier }
    func t(_ key: String) -> String { text(key, locale) }

    var windows: [AXUIElement] { attribute(app, "AXWindows") as? [AXUIElement] ?? [] }
    var mainWindow: AXUIElement? { windows.first { (attribute($0, "AXRole") as? String) == "AXWindow" } }

    func nodes() -> [Node] { windows.flatMap { subtree($0) } }
    func node(_ id: String, in nodes: [Node]) -> Node? { nodes.first { $0.identifier == id } }
    func all(_ id: String, in nodes: [Node]) -> [Node] { nodes.filter { $0.identifier == id } }
    func hasText(_ value: String, in nodes: [Node]) -> Bool { nodes.contains { $0.contains(value) } }

    /// What is on screen, for a failure message.
    func dump(_ nodes: [Node]) -> String {
        var seen = Set<String>()
        var lines: [String] = []
        for node in nodes where !node.identifier.isEmpty || !node.labels.isEmpty {
            let line = node.summary
            if seen.insert(line).inserted { lines.append("      " + line) }
        }
        if lines.isEmpty { return "      (no accessible elements; windows: \(windows.count))" }
        return lines.prefix(160).joined(separator: "\n")
    }

    func fail(_ message: String, _ nodes: [Node]? = nil) -> StepFailure {
        let shot = screenshot("FAIL " + report.stage + " " + report.stepName)
        let seen = dump(nodes ?? self.nodes())
        return StepFailure(description: "[\(locale)] \(report.stage), step '\(report.stepName)': \(message)\n"
            + "    screenshot: \(shot)\n    on screen:\n" + seen)
    }

    /// Records a failure that does not stop the stage.
    func expect(_ condition: Bool, _ message: String) {
        guard !condition else { return }
        let shot = screenshot("SOFT " + report.stage + " " + report.stepName)
        report.soft.append("[\(locale)] \(report.stage), step '\(report.stepName)': \(message) (screenshot: \(shot))")
        print("      ! " + message)
    }

    @discardableResult
    func wait(_ what: String, timeout: Double = 15, _ match: ([Node]) -> Node?) throws -> Node {
        let until = Date().addingTimeInterval(timeout)
        var last: [Node] = []
        repeat {
            last = nodes()
            if let found = match(last) { return found }
            Thread.sleep(forTimeInterval: 0.2)
        } while Date() < until
        throw fail("waited \(Int(timeout))s for \(what)", last)
    }

    func waitUntil(_ what: String, timeout: Double = 15, _ condition: ([Node]) -> Bool) throws {
        let until = Date().addingTimeInterval(timeout)
        var last: [Node] = []
        repeat {
            last = nodes()
            if condition(last) { return }
            Thread.sleep(forTimeInterval: 0.2)
        } while Date() < until
        throw fail("waited \(Int(timeout))s until \(what)", last)
    }

    /// Like `waitUntil`, but a timeout is recorded and the stage goes on.
    @discardableResult
    func softWait(_ what: String, timeout: Double = 8, _ condition: ([Node]) -> Bool) -> Bool {
        do {
            try waitUntil(what, timeout: timeout, condition)
            return true
        } catch {
            report.soft.append(String(describing: error))
            print("      ! timed out until " + what)
            return false
        }
    }

    @discardableResult
    func find(_ id: String, timeout: Double = 15, enabled: Bool = false) throws -> Node {
        try wait("the element #\(id)" + (enabled ? " to be enabled" : ""), timeout: timeout) { nodes in
            nodes.first { $0.identifier == id && (!enabled || $0.enabled) }
        }
    }

    func findText(_ value: String, timeout: Double = 15) throws {
        try waitUntil("the text \"\(value)\" is shown", timeout: timeout) { self.hasText(value, in: $0) }
    }

    func press(_ node: Node, _ what: String, opensMenu: Bool = false) throws {
        let result = AXUIElementPerformAction(node.element, kAXPressAction as CFString)
        // A pop-up button's menu tracks inside the app, so the press can time out while the menu is open.
        if opensMenu && result == .cannotComplete { return }
        // A control that its own action removes (Next replaces the question card) can report a failure after acting.
        if [.failure, .invalidUIElement].contains(result) && attribute(node.element, "AXRole") == nil { return }
        guard result == .success else { throw fail("could not press \(what) (AX error \(result.rawValue))") }
    }

    func tap(_ id: String, timeout: Double = 15) throws {
        try press(find(id, timeout: timeout, enabled: true), "#" + id)
    }

    /// The text field itself: the element with the identifier, or the first text element inside it.
    func textElement(_ node: Node) -> Node {
        if ["AXTextField", "AXTextArea", "AXComboBox"].contains(node.role) { return node }
        return subtree(node.element).first { ["AXTextField", "AXTextArea"].contains($0.role) } ?? node
    }

    func value(of id: String) -> String {
        guard let found = node(id, in: nodes()) else { return "" }
        return attribute(textElement(found).element, "AXValue") as? String ?? ""
    }

    /// Replaces a field's text through accessibility; falls back to typing it when the field ignores that.
    func setText(_ id: String, _ value: String) throws {
        let field = textElement(try find(id, enabled: true))
        AXUIElementSetAttributeValue(field.element, kAXFocusedAttribute as CFString, kCFBooleanTrue)
        Thread.sleep(forTimeInterval: 0.15)
        AXUIElementSetAttributeValue(field.element, kAXValueAttribute as CFString, value as CFString)
        let until = Date().addingTimeInterval(2)
        while Date() < until {
            if self.value(of: id) == value { return }
            Thread.sleep(forTimeInterval: 0.1)
        }
        activate()
        AXUIElementSetAttributeValue(field.element, kAXFocusedAttribute as CFString, kCFBooleanTrue)
        key(0, flags: .maskCommand) // Command-A
        type(value)
        let typed = Date().addingTimeInterval(3)
        while Date() < typed {
            if self.value(of: id) == value { return }
            Thread.sleep(forTimeInterval: 0.1)
        }
        throw fail("could not enter \"\(value)\" into #\(id); it holds \"\(self.value(of: id))\"")
    }

    func key(_ code: CGKeyCode, flags: CGEventFlags = []) {
        for down in [true, false] {
            let event = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: down)
            event?.flags = flags
            event?.postToPid(pid)
            Thread.sleep(forTimeInterval: 0.03)
        }
    }

    func type(_ value: String) {
        for character in value.utf16 {
            var unit = character
            for down in [true, false] {
                let event = CGEvent(keyboardEventSource: nil, virtualKey: 0, keyDown: down)
                event?.keyboardSetUnicodeString(stringLength: 1, unicodeString: &unit)
                event?.postToPid(pid)
            }
            Thread.sleep(forTimeInterval: 0.01)
        }
    }

    func activate() {
        AXUIElementSetAttributeValue(app, "AXFrontmost" as CFString, kCFBooleanTrue)
        if let window = mainWindow { AXUIElementSetAttributeValue(window, "AXMain" as CFString, kCFBooleanTrue) }
        NSRunningApplication(processIdentifier: pid)?.activate(options: [])
        Thread.sleep(forTimeInterval: 0.3)
    }

    /// The whole screen, so sheets, alerts and full-screen windows are always in the picture.
    @discardableResult
    func screenshot(_ name: String) -> String {
        let file = report.shots.appendingPathComponent(locale + "-" + report.fileName(name))
        let capture = Process()
        capture.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        if report.stage.hasPrefix("en material queue") || report.stage == "en tutor" {
            let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
            guard let windows = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]],
                  let window = windows.first(where: { $0[kCGWindowOwnerPID as String] as? Int32 == pid && $0[kCGWindowLayer as String] as? Int == 0 }),
                  let id = window[kCGWindowNumber as String] as? Int else { return "(no test window to capture)" }
            capture.arguments = ["-x", "-l", String(id), file.path]
        } else { capture.arguments = ["-x", file.path] }
        do {
            try capture.run()
            capture.waitUntilExit()
        } catch { return "(screencapture failed: \(error))" }
        return capture.terminationStatus == 0 ? file.lastPathComponent : "(screencapture exited \(capture.terminationStatus))"
    }

    func quit() {
        guard process.isRunning else { return }
        NSRunningApplication(processIdentifier: pid)?.terminate()
        let until = Date().addingTimeInterval(6)
        while process.isRunning && Date() < until { Thread.sleep(forTimeInterval: 0.1) }
        if process.isRunning { process.terminate() }
        process.waitUntilExit()
    }
}

// MARK: - Environment

struct Environment {
    let bundle: URL
    let root: URL
    let fake: URL
}

func run(_ executable: String, _ arguments: [String], directory: URL? = nil) throws -> String {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: executable)
    process.arguments = arguments
    if let directory { process.currentDirectoryURL = directory }
    let pipe = Pipe()
    process.standardOutput = pipe
    process.standardError = pipe
    try process.run()
    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    let output = String(decoding: data, as: UTF8.self)
    guard process.terminationStatus == 0 else {
        throw StepFailure(description: "\(executable) \(arguments.joined(separator: " ")) failed:\n" + output)
    }
    return output
}

func launch(_ environment: Environment, workspace: URL, locale: String, arguments: [String]) throws -> Session {
    let process = Process()
    process.executableURL = environment.bundle.appendingPathComponent("Contents/MacOS/BoLearn")
    process.arguments = arguments + ["-ApplePersistenceIgnoreState", "YES", "-NSQuitAlwaysKeepsWindows", "NO"]
    var variables = ProcessInfo.processInfo.environment
    variables["BOLEARN_WORKSPACE"] = workspace.path
    variables["CFFIXED_USER_HOME"] = environment.root.path
    process.environment = variables
    process.currentDirectoryURL = workspace
    let log = environment.root.appendingPathComponent("app-" + locale + ".log")
    manager.createFile(atPath: log.path, contents: nil)
    if let handle = try? FileHandle(forWritingTo: log) {
        handle.seekToEndOfFile()
        process.standardOutput = handle
        process.standardError = handle
    }
    try process.run()
    let session = Session(process: process, locale: locale)
    let until = Date().addingTimeInterval(40)
    while session.mainWindow == nil && Date() < until && process.isRunning { Thread.sleep(forTimeInterval: 0.25) }
    guard session.mainWindow != nil else {
        throw StepFailure(description: "[\(locale)] the app showed no window within 40 s (running: \(process.isRunning))")
    }
    session.activate()
    return session
}

func localeArguments(_ locale: String) -> [String] {
    ["-uiLanguage", locale, "-AppleLanguages", "(\"\(locale)\")", "-appearance", "light"]
}

// MARK: - Synthetic model

let fakeModel = #"""
import json, os, sys, time, uuid

HERE = os.path.dirname(os.path.realpath(__file__))
CONFIG = json.load(open(os.path.join(HERE, "config.json"), encoding="utf-8"))
LOG = os.path.join(HERE, "fake-model.log")


def log(message):
    with open(LOG, "a", encoding="utf-8") as handle:
        handle.write(time.strftime("%H:%M:%S ") + message + "\n")


args = sys.argv[1:]
if args[:1] == ["login"]:
    print("Logged in using ChatGPT")
    sys.exit(0)
if args[:1] == ["debug"]:
    print(json.dumps({"models": [{"slug": CONFIG["model"], "visibility": "list"}]}))
    sys.exit(0)
if args[:2] == ["exec", "--help"]:
    print("--ignore-user-config --ignore-rules --ephemeral --json")
    sys.exit(0)
if "-o" not in args:
    log("no output path: " + " ".join(args))
    sys.exit(2)
output = args[args.index("-o") + 1]
prompt = sys.stdin.read()


def emit(event):
    sys.stdout.write(json.dumps(event) + "\n")
    sys.stdout.flush()


def finish(reply, usage):
    with open(output, "w", encoding="utf-8") as handle:
        json.dump(reply, handle, ensure_ascii=False)
    emit({"type": "turn.completed", "usage": {"input_tokens": usage[0], "cached_input_tokens": 0,
                                               "output_tokens": usage[1]}})
    sys.exit(0)


def approach():
    emit({"type": "item.started", "item": {"id": "reasoning-1", "type": "reasoning"}})
    emit({"type": "item.completed", "item": {"type": "agent_message",
                                             "text": json.dumps({"approach": CONFIG["approach"]})}})


fields, lesson, draft = {}, None, None
for line in prompt.split("\n"):
    text = line.strip()
    try:
        if text.startswith("Lesson: "):
            lesson = json.loads(text[len("Lesson: "):])
        elif text.startswith("Draft: "):
            draft = json.loads(text[len("Draft: "):])
        elif text.startswith("{") and '"contentLanguage"' in text:
            fields = json.loads(text)
    except ValueError as error:
        log("unparsed input line: " + str(error))
language = fields.get("contentLanguage", "")
emit({"type": "turn.started"})

if "Connectivity test." in prompt:
    finish({"ready": True}, (22, 5))

if "Assess a learner's answer to one open-ended recall question." in prompt:
    rubric = json.loads(prompt.split("\n\n", 1)[1].splitlines()[0])
    assert rubric["question"] == "Explain in your own words how an anemone feeds."
    assert rubric["referenceAnswer"] == "It stings small animals with its tentacles and moves them to its mouth."
    assert rubric["keyPoints"]
    answer = rubric["learnerAnswer"]
    if answer == "Sample cancelled answer.":
        time.sleep(25)
        finish({"grade": "missed", "feedback": "This cancelled reply must never appear."}, (23, 6))
    if answer == "Sample failed answer.":
        finish({"grade": "invalid", "feedback": "This invalid reply must never appear."}, (23, 6))
    if answer == "Sample answer: it stings small prey.":
        finish({"grade": "partly", "feedback": "You explained how it catches prey. Also describe where the food goes."}, (23, 6))
    assert answer == "Sample answer: it stings small prey and pulls it to its mouth."
    finish({"grade": "got", "feedback": "You explained how the anemone catches prey and moves it to its mouth."}, (24, 7))

if "Write exactly one standalone question" in prompt:
    source = next(json.loads(line) for line in prompt.splitlines() if line.startswith("{") and '"missedQuestion"' in line)
    assert "stings small prey" in source["learnerAnswer"]
    question = {"id": str(uuid.uuid4()), "pointID": source["pointID"], "kind": "single",
                "prompt": "What happens after a tentacle stings prey?",
                "options": ["It moves the prey to the mouth.", "It releases the prey."], "correctIndices": [0],
                "explanation": "The tentacle carries captured prey to the mouth."}
    if question["prompt"] in prompt:
        question["prompt"] = "A tentacle has caught a shrimp. Where does it move the shrimp?"
    finish({"questions": [question]}, (80, 20))

if "You are the learner's tutor for this lesson." in prompt:
    control = os.path.join(HERE, "tutor-control")
    with open(os.path.join(control, "case"), encoding="utf-8") as f:
        case = f.read().strip()
    request = os.path.join(control, case)
    with open(request + ".started", "x", encoding="utf-8") as f:
        f.write(prompt.rsplit("Learner question:\n", 1)[-1].strip())
    approach()  # A chat should still show its compact waiting indicator after provider stages arrive.
    limit = time.monotonic() + 30
    while not os.path.exists(request + ".release"):
        if time.monotonic() > limit or not os.path.isdir(control):
            sys.exit(8)
        time.sleep(0.05)
    if case == "failed":
        sys.exit(9)
    if case == "fresh" and ("How does a limpet stay on a rock?" in prompt or "Synthetic tide pool reply" in prompt):
        sys.exit(10)
    finish({"text":"Synthetic tide pool reply " + case + "."}, (75,12))


# A queue smoke controls when each simulated request reports usage and when it may finish.
# The marker directory exists only in that invocation's synthetic model folder.
def queue_barrier(lesson, kind):
    gate = os.path.join(HERE, "gates")
    if not os.path.isdir(gate):
        return
    key = (lesson or {}).get("title", "").rsplit(" ", 1)[-1]
    if key not in ("A", "B", "C", "D"):
        raise ValueError("unexpected queue-smoke lesson")
    stem = os.path.join(gate, key + "." + kind)
    with open(stem + ".started", "x", encoding="utf-8") as marker:
        marker.write(str(os.getpid()))  # Exclusive creation detects accidental duplicates.
    deadline = time.monotonic() + 150
    published = False
    while not os.path.exists(stem + ".release"):
        if not os.path.isdir(gate):
            sys.exit(7)  # The isolated test has cleaned up after a failed assertion.
        if not published and os.path.exists(stem + ".report"):
            emit({"type":"turn.completed", "usage":{"input_tokens":31, "output_tokens":6,
                                                    "cached_input_tokens":9, "reasoning_output_tokens":2}})
            published = True
        if time.monotonic() >= deadline:
            raise TimeoutError("queue smoke stalled at " + key + "." + kind)
        time.sleep(0.05)


def outline(title):
    c = CONFIG
    first = {"title": c["lesson1"], "objective": c["objective1"], "kind": "concept", "estimatedMinutes": 15,
             "difficultyLevel": 1, "points": [{"title": c["point1"], "priority": 0, "branchIndex": 0},
                                              {"title": c["point2"], "priority": 1, "branchIndex": 0}]}
    second = {"title": c["lesson2"], "kind": "concept", "estimatedMinutes": 15, "difficultyLevel": 2,
              "points": [{"title": c["point3"], "priority": 0, "branchIndex": 0}]}
    return {"approach": c["approach"], "title": title, "summary": c["summary"], "rationale": c["rationale"],
            "targetLanguage": None, "criteria": [c["criterion"]],
            "branches": [{"title": c["branch"], "targetLevel": 2, "levels": c["levels"]}],
            "chapters": [{"title": c["chapter"], "summary": c["chapterSummary"], "outcome": c["outcome"],
                          "lessons": [first, second]}]}


if "You are revising a course outline" in prompt:
    log("refine request=" + fields.get("request", ""))
    approach()
    time.sleep(1.5)
    if draft is None:
        log("refine without a draft")
        sys.exit(4)
    reply = dict(draft)
    reply["approach"] = CONFIG["approach"]
    reply["title"] = draft["title"] + CONFIG["revisedSuffix"]
    reply["rationale"] = (draft.get("rationale") or "") + " " + CONFIG["revisedNote"]
    for chapter in reply["chapters"]:
        for item in chapter["lessons"]:
            if not item.get("objective"):
                item["objective"] = CONFIG["objective2"]
    if fields.get("request") != CONFIG["request"]:
        reply["title"] += " [unexpected request: " + fields.get("request", "") + "]"
    finish(reply, CONFIG["tokens"]["refine"])

if "You are designing a course" in prompt:
    goal = fields.get("goal", "")
    log("outline goal=" + goal + " language=" + language)
    approach()
    if goal == CONFIG["pendingGoal"]:
        time.sleep(45)
        title = CONFIG["supersededTitle"]
    elif goal == CONFIG["resumedGoal"]:
        time.sleep(3)
        title = CONFIG["titles"].get(language, "Unknown content language " + language)
    else:
        time.sleep(1)
        title = "Unexpected goal: " + goal
    expected = (("background", CONFIG["background"]), ("level", "basics"), ("depth", "essentials"))
    missing = [name for name, value in expected if fields.get(name) != value]
    if missing:
        title += " [brief without " + ", ".join(missing) + "]"
    finish(outline(title), CONFIG["tokens"]["outline"])

if 'Return {"text":"the Markdown lesson"}' in prompt:
    name = (lesson or {}).get("title", "")
    log("lecture lesson=" + name + " language=" + language)
    approach()
    queue_barrier(lesson, "reading")
    time.sleep(1.5)
    finish({"approach": CONFIG["approach"], "text": CONFIG["lecture"].replace("{title}", name)},
           CONFIG["tokens"]["lecture"])

if "Design the practice set for one lesson" in prompt:
    points = [point["id"] for point in (lesson or {}).get("points", [])]
    log("exercises lesson=" + (lesson or {}).get("title", "") + " points=" + str(len(points)))
    approach()
    queue_barrier(lesson, "practice")
    time.sleep(1.5)
    questions = []
    for item in CONFIG["questions"]:
        question = dict(item)
        question["id"] = str(uuid.uuid4()).upper()
        question["pointID"] = points[min(item["point"], len(points) - 1)]
        del question["point"]
        questions.append(question)
    finish({"approach": CONFIG["approach"], "questions": questions}, CONFIG["tokens"]["exercises"])

log("unknown request: " + prompt[:200].replace("\n", " "))
sys.exit(3)
"""#

func fakeConfig() -> [String: Any] {
    let lecture = """
    # {title}

    An anemone looks like a flower, but it is an animal that waits for food to come close.

    ## \(lectureHeading)

    Each tentacle carries tiny stinging cells that fire when something brushes against them.

    <details>
    <summary>\(checkQuestion)</summary>

    \(checkAnswer)
    </details>

    ## Recap

    - Tentacles sting.
    - Food moves to the mouth.
    """
    func usage(_ kind: String) -> [Int] { [tokens[kind]!.input, tokens[kind]!.output] }
    let choice: [String: Any] = ["point": 0, "kind": "single", "prompt": choicePrompt + "\n```go\n" + choiceCode + "\n```",
                                 "options": [choiceAnswer, "Hermit crab", "Limpet"], "correctIndices": [0],
                                 "explanation": "Anemones sting prey with their tentacles.",
                                 "hint": "Which animal has tentacles?", "difficultyLevel": 1]
    let hinted: [String: Any] = ["point": 0, "kind": "single", "prompt": hintPrompt,
                                 "options": [hintAnswer, "Inside an anemone"], "correctIndices": [0],
                                 "explanation": "Hermit crabs move into empty shells.", "hint": hintText,
                                 "difficultyLevel": 2]
    let recall: [String: Any] = ["point": 1, "kind": "recall", "prompt": recallPrompt, "options": [String](),
                                 "correctIndices": [Int](), "explanation": "Feeding uses the same tentacles that sting.",
                                 "hint": "Start with what the tentacles do.", "answer": recallModel,
                                 "keyPoints": ["Stings prey", "Moves food to the mouth"], "difficultyLevel": 2]
    return ["model": "sample-model", "approach": approachText, "rationale": rationaleText,
            "summary": "Sample summary: name the animals of a rock pool and say how they eat.",
            "criterion": "Name three tide pool animals and how they feed.", "branch": "Shore life",
            "levels": ["Name", "Recognize", "Explain", "Apply", "Teach"], "chapter": "Sample rock pools",
            "chapterSummary": "Animals that live between the tides.", "outcome": "Describe how two pool animals feed.",
            "lesson1": lessonOne, "objective1": "After this lesson you can say how an anemone catches food.",
            "lesson2": lessonTwo, "objective2": "After this lesson you can say how a crab finds shelter.",
            "point1": lectureHeading, "point2": "Anemone feeding", "point3": "Borrowed shells",
            "pendingGoal": pendingGoal, "resumedGoal": resumedGoal, "background": backgroundText,
            "request": reviseRequest, "titles": courseTitles, "supersededTitle": supersededTitle,
            "revisedSuffix": revisedSuffix, "revisedNote": "Sample note: the second lesson now has an aim.",
            "lecture": lecture, "questions": [choice, hinted, recall],
            "tokens": ["outline": usage("outline"), "refine": usage("refine"), "lecture": usage("lecture"),
                       "exercises": usage("exercises")]]
}

/// Writes the synthetic model as an executable script in a folder of its own, outside the app's sandboxed home.
func installFakeModel(in folder: URL) throws -> URL {
    try manager.createDirectory(at: folder, withIntermediateDirectories: true)
    let python = try run("/usr/bin/env", ["python3", "-c", "import sys; print(sys.executable)"])
        .trimmingCharacters(in: .whitespacesAndNewlines)
    let script = folder.appendingPathComponent("sample-cli")
    try Data(("#!" + python + " -I\n" + fakeModel).utf8).write(to: script)
    try manager.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)
    try JSONSerialization.data(withJSONObject: fakeConfig()).write(to: folder.appendingPathComponent("config.json"))
    print("Synthetic model: " + script.path + " (interpreter " + python + ")")
    return script
}

func seedPreferences(bundleID: String, root: URL, cli: URL) throws {
    let settings: [String: Any] = ["selection": "codex", "cliPath": cli.path, "codexModelID": "sample-model",
                                   "codexModels": [["id": "sample-model", "efforts": [String](), "speedTiers": [String]()]],
                                   "deepSeekModels": [Any](), "deepSeekModelID": "", "codexEffort": "", "deepSeekEffort": "",
                                   "codexSpeedTier": "standard"]
    let preferences: [String: Any] = ["BoLearn.AI.preferences": try JSONSerialization.data(withJSONObject: settings),
                                      "uiLanguage": "en", "appearance": "light"]
    let path = root.appendingPathComponent("Library/Preferences/" + bundleID + ".plist")
    try manager.createDirectory(at: path.deletingLastPathComponent(), withIntermediateDirectories: true)
    try PropertyListSerialization.data(fromPropertyList: preferences, format: .binary, options: 0).write(to: path)
    UserDefaults.standard.setPersistentDomain(preferences, forName: bundleID)
    UserDefaults.standard.synchronize()
}

// MARK: - Files the app wrote

func jsonObject(_ url: URL) -> [String: Any]? {
    guard let data = try? Data(contentsOf: url) else { return nil }
    return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
}

func savedCourses(_ workspace: URL) -> [[String: Any]] {
    let folder = workspace.appendingPathComponent("learning-data/courses")
    let items = (try? manager.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
    return items.compactMap { jsonObject($0.appendingPathComponent("course.json"))?["course"] as? [String: Any] }
}

/// The private interaction log records navigation and feature use, and never what the learner typed.
func checkInteractions(_ workspace: URL, typed: [String], surfaces: Set<String>, controls: Set<String>) -> [String] {
    let folder = workspace.appendingPathComponent("learning-data/interactions")
    guard let files = try? manager.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil),
          files.contains(where: { $0.pathExtension == "jsonl" }) else {
        return ["no interaction log in learning-data/interactions"]
    }
    var problems: [String] = []
    var kinds = Set<String>(), seenSurfaces = Set<String>(), seenControls = Set<String>()
    for file in files where file.pathExtension == "jsonl" {
        let data = (try? Data(contentsOf: file)) ?? Data()
        let content = String(decoding: data, as: UTF8.self)
        for value in typed where content.contains(value) {
            problems.append("the interaction log \(file.lastPathComponent) contains typed text \"\(value)\"")
        }
        for line in data.split(separator: 0x0a) {
            guard let row = (try? JSONSerialization.jsonObject(with: Data(line))) as? [String: Any] else { continue }
            if let kind = row["kind"] as? String { kinds.insert(kind) }
            if let surface = row["surface"] as? String { seenSurfaces.insert(surface) }
            if let control = row["control"] as? String { seenControls.insert(control) }
        }
    }
    if !kinds.contains("navigate") { problems.append("no navigation recorded (kinds: \(kinds.sorted()))") }
    let missingSurfaces = surfaces.subtracting(seenSurfaces)
    if !missingSurfaces.isEmpty { problems.append("surfaces never recorded: \(missingSurfaces.sorted()); seen \(seenSurfaces.sorted())") }
    let missingControls = controls.subtracting(seenControls)
    if !missingControls.isEmpty { problems.append("controls never recorded: \(missingControls.sorted())") }
    return problems
}

// MARK: - Stage 1 to 3: a new learner

func firstRun(_ s: Session) throws {
    report.step("Today shows the welcome on an empty library")
    try s.find("today.welcome.newGoal", timeout: 25)
    try s.findText(s.t("today.welcome.title"))
    report.step("an example goal opens the new-goal sheet with the goal filled in")
    let example: String = s.t("today.example.go")
    let card = try s.wait("an example goal card") { nodes in
        let cards = s.all("today.example", in: nodes)
        return cards.first { $0.contains(example) } ?? cards.first
    }
    try s.press(card, "the example goal")
    try s.find("creator.goal")
    try s.waitUntil("the goal field holds the example \"\(example)\"") { _ in s.value(of: "creator.goal") == example }
}

func createCourse(_ s: Session, full: Bool, workspace: URL) throws {
    let title: String = courseTitles[s.locale]!
    report.step("open the new-goal sheet")
    if s.node("creator.goal", in: s.nodes()) == nil {
        s.activate()
        s.key(45, flags: .maskCommand) // Command-N
        try s.find("creator.goal")
    }
    report.step("describe the goal, background, level and scope")
    try s.setText("creator.goal", pendingGoal)
    try s.setText("creator.background", backgroundText)
    try s.tap("creator.level.basics")
    try s.tap("creator.depth.essentials")
    report.step("design the course")
    try s.tap("creator.describe.design")
    report.step("while it runs the inputs are locked and the activity panel shows stages")
    try s.find("progress.stages")
    s.softWait("the goal and background fields are locked") { nodes in
        s.node("creator.goal", in: nodes)?.enabled == false && s.node("creator.background", in: nodes)?.enabled == false
    }
    s.softWait("the model's approach is quoted in the panel") { s.hasText(approachText, in: $0) }
    let stageLabels: [String] = ["progress.stage.contacting", "progress.stage.generating", "progress.stage.planning"]
        .map { s.t($0) }
    s.softWait("an observed stage is listed") { nodes in stageLabels.contains { s.hasText($0, in: nodes) } }
    report.step("pause, edit the goal, resume")
    try s.tap("progress.pause")
    try s.findText(s.t("progress.paused"))
    try s.waitUntil("the goal field is editable again") { s.node("creator.goal", in: $0)?.enabled == true }
    try s.setText("creator.goal", resumedGoal)
    try s.tap("progress.resume")
    s.softWait("the inputs lock again for the resumed request", timeout: 3) { s.node("creator.goal", in: $0)?.enabled == false }
    report.step("the review step shows the latest request's outline")
    try s.find("creator.review.start", timeout: 30)
    try s.findText(title, timeout: 5)
    let reviewNodes = s.nodes()
    s.expect(!s.hasText(supersededTitle, in: reviewNodes), "the superseded request's outline is on screen")
    s.expect(!reviewNodes.contains { $0.contains("[brief without") || $0.contains("Unexpected goal") },
             "the request did not carry the goal or brief as entered")
    report.step("the outline, totals, rationale and structure check are present")
    s.expect(s.hasText(lessonOne, in: reviewNodes) && s.hasText(lessonTwo, in: reviewNodes), "the outline's lessons are not listed")
    // Eyebrows are set in capitals, which the accessible text keeps.
    let glance: String = s.t("creator.glance.title").uppercased()
    s.expect(reviewNodes.contains { $0.labels.contains { $0.uppercased().contains(glance) } }, "the totals card is missing")
    s.expect(s.hasText(s.t("creator.glance.lessons.other"), in: reviewNodes), "the lesson total is missing")
    s.expect(s.hasText(rationaleText, in: reviewNodes), "the rationale is missing")
    s.expect(s.node("creator.usage", in: reviewNodes)?.contains(tokenCaption("outline", s.locale)) == true,
             "the outline's token counts \"\(tokenCaption("outline", s.locale))\" are not shown")
    try checkFinding(s)
    if full {
        report.step("ask for a change and see the revised draft")
        try s.setText("creator.ask.request", reviseRequest)
        try s.tap("creator.ask.revise")
        try s.findText(title + revisedSuffix, timeout: 20)
        s.softWait("the refinement's token counts are shown", timeout: 5) { nodes in
            s.node("creator.usage", in: nodes)?.contains(tokenCaption("refine", s.locale)) == true
        }
        report.step("undo the change")
        try s.tap("creator.ask.undo")
        try s.waitUntil("the original outline is back") { nodes in
            s.hasText(title, in: nodes) && !s.hasText(title + revisedSuffix, in: nodes)
        }
    }
    report.step("start the course and land on the course home")
    try s.tap("creator.review.start")
    try s.find("course.hero.action", timeout: 15)
    try s.findText(title)
    let saved = savedCourses(workspace).first { ($0["title"] as? String) == title }
    s.expect(saved != nil, "no saved course titled \"\(title)\" (saved: \(savedCourses(workspace).compactMap { $0["title"] }))")
    s.expect(saved?["goal"] as? String == resumedGoal, "the saved goal is \(String(describing: saved?["goal"])), not the resumed goal")
}

/// The synthetic outline leaves the second lesson without an aim; the structure check must name it and its place.
func checkFinding(_ s: Session) throws {
    report.step("the structure check names the missing aim of lesson 2")
    let message: String = s.t("method.lint.missingObjective")
    let place: String = format("creator.check.inLesson", s.locale, [1, 2, lessonTwo])
    try s.find("creator.check.finding")
    if !s.hasText(message, in: s.nodes()) {
        let nodes = s.nodes()
        if let more = (1...12).lazy.compactMap({ count in
            nodes.first { $0.role == "AXButton" && $0.has(plural("creator.check.showAll", s.locale, count)) }
        }).first {
            try s.press(more, "show all findings")
        }
    }
    s.softWait("the finding \"\(message)\" is shown", timeout: 5) { s.hasText(message, in: $0) }
    s.softWait("the finding names its place \"\(place)\"", timeout: 3) { s.hasText(place, in: $0) }
}

func study(_ s: Session) throws {
    report.step("continue into the first lesson")
    try s.tap("course.hero.action")
    try s.waitUntil("the lesson \"\(lessonOne)\" is open") { s.node("study.lesson.title", in: $0)?.contains(lessonOne) == true }
    report.step("write the lesson text")
    try s.tap("study.write.reading")
    try s.findText(lectureHeading, timeout: 25)
    try s.findText(checkQuestion)
    var nodes = s.nodes()
    s.expect(!s.hasText(checkAnswer, in: nodes), "the check's answer shows before it is revealed")
    s.expect(s.node("study.usage.reading", in: nodes)?.contains(tokenCaption("lecture", s.locale)) == true,
             "the lesson text's token counts \"\(tokenCaption("lecture", s.locale))\" are not shown")
    report.step("reveal the check")
    try s.tap("markdown.check.show")
    try s.findText(checkAnswer)
    report.step("mark the lesson read")
    try s.tap("study.finish")
    report.step("write the exercises")
    try s.tap("study.write.practice", timeout: 10)
    try s.findText(choicePrompt, timeout: 25)
    try s.findText("fmt.Println(animal)")
    try s.waitUntil("the practice prompt has a code-block copy control") { nodes in
        nodes.contains { $0.role == "AXButton" && $0.contains(s.t("design.code.copyLabel")) }
    }
    nodes = s.nodes()
    s.expect(!s.hasText("```go", in: nodes), "the raw Markdown fence is visible in the prompt")
    s.expect(s.node("study.usage.practice", in: nodes)?.contains(tokenCaption("exercises", s.locale)) == true,
             "the exercises' token counts \"\(tokenCaption("exercises", s.locale))\" are not shown")
    try answerFromKeyboard(s)
    report.step("use a hint, then answer")
    try s.findText(hintPrompt)
    try s.tap("practice.hint")
    try s.findText(hintText)
    let option = try s.wait("the option \"\(hintAnswer)\"") { nodes in
        s.all("practice.option", in: nodes).first { $0.contains(hintAnswer) }
    }
    try s.press(option, "the option \(hintAnswer)")
    try s.tap("practice.check")
    try s.tap("practice.advance")
    report.step("submit the recall question for model grading and read the reference and feedback")
    try s.findText(recallPrompt)
    let submitRecall = "practice.recall.submit"
    let recallEditor = "practice.recall.answer"
    let emptySubmit = try s.find(submitRecall)
    s.expect(!emptySubmit.enabled, "a blank recall answer can be submitted")
    s.expect(!s.hasText(recallModel, in: s.nodes()), "the reference answer is visible before submission")
    if s.locale == "en" {
        try s.setText(recallEditor, "Sample cancelled answer.")
        try s.tap(submitRecall)
        try s.find("practice.recall.checking")
        try s.tap("practice.recall.cancel")
        try s.find(submitRecall, enabled: true)
        s.expect(s.value(of: recallEditor) == "Sample cancelled answer.", "cancelling lost the answer draft")

        try s.setText(recallEditor, "Sample failed answer.")
        try s.tap(submitRecall)
        try s.findText(s.t("ai.invalid"))
        s.expect(s.value(of: recallEditor) == "Sample failed answer.", "a provider failure lost the answer draft")
        s.expect(!s.hasText(recallModel, in: s.nodes()), "a failed request revealed the reference answer")

        try s.setText(recallEditor, partialRecallAnswer)
        try s.tap(submitRecall)
        try s.findText(s.t("practice.recall.result.partly"))
        try s.findText(partialRecallFeedback)
        report.step("confirm a missed recall question with a fresh transfer question")
        try s.tap("practice.followUp.start")
        try s.findText("What happens after a tentacle stings prey?", timeout: 25)
        let transfer = try s.wait("the transfer question's correct choice") { nodes in
            s.all("practice.option", in: nodes).first { $0.has("It moves the prey to the mouth.") }
        }
        try s.press(transfer, "the transfer answer")
        try s.tap("practice.check")
        try s.findText(format("practice.followUp.confirmed", s.locale, [1, 1]))
        let close = try s.wait("the follow-up sheet's Close button") { nodes in
            nodes.first { $0.role == "AXButton" && $0.has(s.t("app.close")) && $0.enabled }
        }
        try s.press(close, "close follow-up practice")
        try s.findText(partialRecallFeedback)
        try s.tap("practice.retry")
    }
    try s.setText(recallEditor, recallAnswer)
    try s.tap(submitRecall)
    try s.findText(s.t("practice.recall.result.got"))
    try s.findText(recallFeedback)
    let surface = try s.find("bolearn.surface.practice")
    if let bar = attribute(surface.element, kAXVerticalScrollBarAttribute as String),
       CFGetTypeID(bar) == AXUIElementGetTypeID() {
        AXUIElementSetAttributeValue(bar as! AXUIElement, kAXValueAttribute as CFString, NSNumber(value: 1.0))
    }
    if !s.hasText(recallModel, in: s.nodes()), let bounds = frame(surface.element) {
        let scroll = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: -560, wheel2: 0, wheel3: 0)
        scroll?.location = CGPoint(x: bounds.midX, y: bounds.midY)
        scroll?.postToPid(s.pid)
    }
    try s.findText(recallModel)
    try s.tap("practice.advance")
    report.step("the end-of-set summary offers the next lesson")
    let next = try s.find("practice.summary.next")
    s.expect(next.contains(lessonTwo), "the summary's next step is \(next.labels), not the lesson \"\(lessonTwo)\"")
    try s.press(next, "the summary's next step")
    try s.waitUntil("the lesson \"\(lessonTwo)\" is open") { s.node("study.lesson.title", in: $0)?.contains(lessonTwo) == true }
}

/// Number keys pick an option and Return checks it. Falls back to pressing so the stage can go on.
func answerFromKeyboard(_ s: Session) throws {
    report.step("answer a choice question from the keyboard")
    let options = try s.wait("the choice options") { nodes in
        let found = s.all("practice.option", in: nodes)
        return found.count == 3 ? found.first : nil
    }
    _ = options
    let rows = s.all("practice.option", in: s.nodes())
        .sorted { (frame($0.element)?.minY ?? 0) < (frame($1.element)?.minY ?? 0) }
    guard let index = rows.firstIndex(where: { $0.contains(choiceAnswer) }) else {
        throw s.fail("the option \"\(choiceAnswer)\" is missing")
    }
    let digits: [CGKeyCode] = [18, 19, 20]
    s.activate()
    s.key(digits[index])
    s.key(36) // Return
    let correct: String = s.t("ex.correct")
    let answered = s.softWait("the keyboard answer is checked and shown correct", timeout: 6) { nodes in
        s.node("practice.advance", in: nodes) != nil && s.hasText(correct, in: nodes)
    }
    if !answered {
        try s.press(rows[index], "the option \(choiceAnswer)")
        try s.tap("practice.check")
        try s.findText(correct)
    }
    try s.tap("practice.advance")
}

func newLearner(_ environment: Environment, locale: String) {
    let full: Bool = locale == "en"
    let workspace = environment.root.appendingPathComponent("work-" + locale)
    try? manager.createDirectory(at: workspace, withIntermediateDirectories: true)
    let session: Session
    do {
        session = try launch(environment, workspace: workspace, locale: locale, arguments: localeArguments(locale))
    } catch {
        for title in ["1 first run", "2 create a course", "3 study"] {
            skip("\(locale) \(title)", because: String(describing: error))
        }
        return
    }
    defer { session.quit() }
    stage("\(locale) 1 first run", session) { try firstRun(session) }
    let created = stage("\(locale) 2 create a course", session) {
        try createCourse(session, full: full, workspace: workspace)
    }
    let courseExists = created || !savedCourses(workspace).isEmpty
    if courseExists {
        stage("\(locale) 3 study", session) {
            if !created, let row = session.nodes().first(where: { $0.role == "AXButton" && $0.has(courseTitles[locale]!) }) {
                try session.press(row, "the course in the sidebar")
                try session.find("course.hero.action")
            }
            try study(session)
        }
    } else {
        skip("\(locale) 3 study", because: "stage 2 saved no course")
    }
    if full && courseExists {
        stage("en review a past mistake with a new question", session) {
            report.step("replace the due question and answer it in the same review slot")
            try session.tap("nav.review")
            try session.tap("review.start")
            try session.find("review.session.end")
            if session.node("practice.followUp.start", in: session.nodes()) == nil { try session.tap("review.session.skip") }
            try session.tap("practice.followUp.start")
            try session.findText("A tentacle has caught a shrimp. Where does it move the shrimp?", timeout: 25)
            let answer = try session.wait("the new review answer") { nodes in
                session.all("practice.option", in: nodes).first { $0.has("It moves the prey to the mouth.") }
            }
            try session.press(answer, "the new review answer")
            try session.tap("practice.check")
            try session.findText(session.t("review.outcome.right"))
            try session.tap("review.session.next")
        }
    }
    session.quit()
    let problems = checkInteractions(workspace, typed: [pendingGoal, resumedGoal, backgroundText, reviseRequest, recallAnswer],
                                     surfaces: ["newGoal", "outline", "courseHome", "reading", "practice"],
                                     controls: ["progress.pause"])
    report.results.append(("\(locale) private interaction log", problems.isEmpty, problems.joined(separator: "\n")))
    print((problems.isEmpty ? "PASS " : "FAIL ") + "\(locale) private interaction log" + problems.map { "\n  ! " + $0 }.joined())
}

// MARK: - Stage 4 and 5: a returning learner on the demo library

func reviewAndPlan(_ s: Session) throws {
    report.step("Today shows a review step with a reason")
    let row = try s.find("today.plan.review", timeout: 25)
    let reasons: [String] = (1...300).map { plural("today.reason.reviewsDue", "en", $0) }
    s.expect(!row.labels.isEmpty, "the review step has no title")
    s.expect(reasons.contains(row.help), "the review step's reason is \"\(row.help)\"")
    report.step("start the review")
    try s.press(row, "the review step")
    try s.tap("review.start")
    report.step("answer an item")
    try s.find("review.session.end")
    let first = try s.find("practice.option")
    try s.press(first, "the first option")
    try s.tap("practice.check")
    report.step("go to the next item")
    try s.tap("review.session.next")
    try s.find("review.session.end")
    report.step("end the session and read the summary")
    try s.tap("review.session.end")
    try s.find("review.summary.done")
    try s.findText(s.t("review.summary.title"))
    s.screenshot("review summary")
    try s.tap("review.summary.done")
    try s.waitUntil("the Review page is back", timeout: 10) { s.node("page.title", in: $0)?.has(s.t("nav.review")) == true }

    report.step("change the daily goal in Settings")
    try s.tap("app.settings")
    try s.tap("settings.plan.preset.90")
    try s.tap("app.home")
    let goal: String = plural("today.focus.goal", "en", 90)
    try s.waitUntil("Today shows \"\(goal)\"") { s.node("today.focus.goal", in: $0)?.contains(goal) == true }

    report.step("before pausing, Today lists the course")
    func listsCourse(_ nodes: [Node]) -> Bool {
        s.all("today.glance.course", in: nodes).contains { $0.contains(demoCourse) }
            || s.all("today.plan.lesson", in: nodes).contains { $0.contains(demoLesson) }
    }
    try s.waitUntil("Today lists \"\(demoCourse)\"", timeout: 10, listsCourse)
    report.step("pause the course on its course home")
    let course = try s.wait("the course in the sidebar") { nodes in
        nodes.filter { $0.role == "AXButton" && $0.has(demoCourse) }
            .min { (frame($0.element)?.minX ?? 0) < (frame($1.element)?.minX ?? 0) }
    }
    try s.press(course, "the course in the sidebar")
    let picker = try s.find("course.plan.status")
    let paused: String = s.t("method.status.paused")
    guard let radio = subtree(picker.element).first(where: { $0.role == "AXRadioButton" && $0.has(paused) })
            ?? s.nodes().first(where: { $0.role == "AXRadioButton" && $0.has(paused) }) else {
        throw s.fail("the plan picker has no \"\(paused)\" choice")
    }
    try s.press(radio, "Paused")
    try s.findText(s.t("course.plan.paused"))
    report.step("the paused course leaves Today")
    try s.tap("app.home")
    try s.find("today.focus.goal")
    try s.waitUntil("Today no longer lists \"\(demoCourse)\"", timeout: 10) { !listsCourse($0) }
}

func edges(_ s: Session) throws {
    report.step("each sidebar destination opens")
    let destinations: [(id: String, title: String?)] = [
        ("nav.courses", s.t("nav.courses")), ("nav.review", s.t("nav.review")), ("app.tree", nil),
        ("app.dashboard", s.t("nav.insights")), ("app.settings", s.t("app.settings")), ("app.home", nil),
    ]
    for destination in destinations {
        report.step("open " + destination.id)
        let row = try s.wait("the sidebar row #\(destination.id)") { nodes in
            s.all(destination.id, in: nodes).min { (frame($0.element)?.minX ?? 0) < (frame($1.element)?.minX ?? 0) }
        }
        try s.press(row, "#" + destination.id)
        if let title = destination.title {
            s.softWait("the page title reads \"\(title)\"") { s.node("page.title", in: $0)?.has(title) == true }
        } else if destination.id == "app.tree" {
            s.softWait("the skill map is shown") { s.node("app.locate", in: $0) != nil }
        } else {
            s.softWait("Today is shown") { s.node("today.focus.goal", in: $0) != nil }
        }
    }

    report.step("Zen Mode enters")
    guard let window = s.mainWindow, let original = frame(window) else { throw s.fail("no main window") }
    s.activate()
    try s.tap("app.zenEnter")
    try s.waitUntil("the window is full screen without the sidebar", timeout: 20) { nodes in
        attribute(window, "AXFullScreen") as? Bool == true && s.node("app.home", in: nodes) == nil
            && s.node("app.zenExit", in: nodes) != nil
    }
    s.screenshot("zen")
    report.step("Zen Mode leaves and restores the window")
    try s.tap("app.zenExit")
    try s.waitUntil("the window is back at \(original) with the sidebar", timeout: 20) { nodes in
        guard attribute(window, "AXFullScreen") as? Bool == false, s.node("app.home", in: nodes) != nil,
              let now = frame(window) else { return false }
        return abs(now.width - original.width) <= 3 && abs(now.height - original.height) <= 3
    }

    report.step("switching the interface language changes the labels at once")
    try s.tap("app.settings")
    let pickerNode = try s.find("app.interfaceLanguage")
    let popup = subtree(pickerNode.element).first { $0.role == "AXPopUpButton" } ?? pickerNode
    try s.press(popup, "the interface language picker", opensMenu: true)
    let korean = try s.wait("the menu item 한국어") { nodes in
        nodes.first { $0.role == "AXMenuItem" && $0.has("한국어") }
    }
    try s.press(korean, "한국어")
    let today: String = text("nav.today", "ko")
    let settings: String = text("app.settings", "ko")
    try s.waitUntil("the sidebar reads \"\(today)\" and the page \"\(settings)\"", timeout: 6) { nodes in
        s.node("app.home", in: nodes)?.contains(today) == true && s.node("page.title", in: nodes)?.has(settings) == true
    }
}

func returningLearner(_ environment: Environment) {
    let workspace = environment.root.appendingPathComponent("work-demo")
    do {
        try manager.createDirectory(at: workspace, withIntermediateDirectories: true)
        let script = ProcessInfo.processInfo.environment["BOLEARN_DEMO_LIBRARY"] ?? "scripts/ci/demo_library.py"
        _ = try run("/usr/bin/env", ["python3", script, workspace.path])
    } catch {
        skip("en 4 review and plan", because: String(describing: error))
        skip("en 5 around the edges", because: String(describing: error))
        return
    }
    let session: Session
    do {
        session = try launch(environment, workspace: workspace, locale: "en",
                             arguments: ["-AppleLanguages", "(\"en\")", "-appearance", "light"])
    } catch {
        skip("en 4 review and plan", because: String(describing: error))
        skip("en 5 around the edges", because: String(describing: error))
        return
    }
    defer { session.quit() }
    stage("en 4 review and plan", session) { try reviewAndPlan(session) }
    stage("en 5 around the edges", session) { try edges(session) }
    session.quit()
    let problems = checkInteractions(workspace, typed: [], surfaces: ["home", "library", "courseHome"], controls: [])
    report.results.append(("en 5 private interaction log (demo library)", problems.isEmpty, problems.joined(separator: "\n")))
    print((problems.isEmpty ? "PASS " : "FAIL ") + "en 5 private interaction log (demo library)"
        + problems.map { "\n  ! " + $0 }.joined())
}

// MARK: - Background material generation

struct QueueFixture {
    let key: String
    let courseID = UUID().uuidString
    let lessonID = UUID().uuidString
    let revision = UUID().uuidString
    var courseTitle: String { "Sample shore course " + key }
    var lessonTitle: String { "Sample tide pool lesson " + key }

    func material(_ workspace: URL) -> URL {
        workspace.appendingPathComponent("learning-data/courses/\(courseID)/lessons/\(lessonID)/\(revision)")
    }
    func install(in workspace: URL) throws {
        let branch = UUID().uuidString
        let points: [[String: Any]] = [lectureHeading, "Feeding"].map {
            ["id": UUID().uuidString, "title": $0, "branchID": branch, "priority": 0]
        }
        let lesson: [String: Any] = ["id": lessonID, "revision": revision, "title": lessonTitle, "points": points,
                                     "objective": "Recognize an anemone.", "estimatedMinutes": 10]
        let chapter: [String: Any] = ["id": UUID().uuidString, "title": "Shore animals", "summary": "Look at a rock pool.",
                                      "lessons": [lesson]]
        let skill: [String: Any] = ["id": branch, "title": "Rock pools", "targetLevel": 2,
                                    "levels": ["Name", "Recognize", "Explain", "Compare", "Teach"]]
        let course: [String: Any] = ["id": courseID, "title": courseTitle, "goal": "Learn about coastal animals.",
                                     "background": "", "language": "en", "criteria": ["Recognize an anemone"],
                                     "chapters": [chapter], "branches": [skill], "updatedAt": "2026-01-01T12:00:00Z"]
        let folder = workspace.appendingPathComponent("learning-data/courses/" + courseID)
        try manager.createDirectory(at: folder, withIntermediateDirectories: true)
        try JSONSerialization.data(withJSONObject: ["generation": UUID().uuidString, "course": course])
            .write(to: folder.appendingPathComponent("course.json"))
        if key == "D" {
            let materials = material(workspace)
            try manager.createDirectory(at: materials, withIntermediateDirectories: true)
            try Data("# Saved shore reading\n\nA limpet has a low shell.\n".utf8)
                .write(to: materials.appendingPathComponent("lecture.md"))
        }
    }
}

func materialQueueSmoke(_ environment: Environment) {
    let workspace = environment.root.appendingPathComponent("queue-workspace")
    let library = workspace.appendingPathComponent("learning-data")
    let gate = environment.fake.appendingPathComponent("gates")
    let fixtures = ["A","B","C","D"].map { QueueFixture(key: $0) }
    let s: Session
    do {
        try manager.createDirectory(at: library, withIntermediateDirectories: true)
        try Data(#"{"schemaVersion":2}"#.utf8).write(to: library.appendingPathComponent("library.json"))
        try manager.createDirectory(at: gate, withIntermediateDirectories: true)
        for fixture in fixtures { try fixture.install(in: workspace) }
        s = try launch(environment, workspace: workspace, locale: "en", arguments: localeArguments("en"))
    } catch {
        skip("en material queue", because: String(describing: error))
        return
    }
    defer { s.quit(); try? manager.removeItem(at: gate) }
    let completed = stage("en material queue", s) {
        func mark(_ name: String) throws { try Data().write(to: gate.appendingPathComponent(name)) }
        func has(_ name: String) -> Bool { manager.fileExists(atPath: gate.appendingPathComponent(name).path) }
        func started(_ name: String) throws {
            try s.waitUntil("synthetic request " + name + " started") { _ in has(name + ".started") }
        }
        func course(_ fixture: QueueFixture) throws {
            let button = try s.wait("sidebar course " + fixture.courseTitle) { nodes in
                nodes.filter { $0.role == "AXButton" && $0.has(fixture.courseTitle) }
                    .min { (frame($0.element)?.minX ?? 0) < (frame($1.element)?.minX ?? 0) }
            }
            try s.press(button, fixture.courseTitle)
            try s.find("course.hero.action")
        }
        func batch(chapter: Bool) throws {
            let menuLabel = s.t(chapter ? "app.chapterActions" : "app.courseActions")
            let button = try s.wait(menuLabel) { nodes in
                nodes.first { $0.has(menuLabel) && ["AXMenuButton", "AXPopUpButton", "AXButton"].contains($0.role) }
            }
            try s.press(button, menuLabel, opensMenu: true)
            let title = s.t(chapter ? "course.menu.writeChapter" : "course.menu.writeAll")
            let item = try s.wait("menu item " + title) { nodes in
                nodes.first { $0.role == "AXMenuItem" && $0.has(title) }
                    ?? subtree(s.app).first { $0.role == "AXMenuItem" && $0.has(title) }
            }
            try s.press(item, title)
            try s.tap("app.generateRemaining")
        }
        func openDetails(_ fixture: QueueFixture, fromMenu: Bool = false) throws {
            if fromMenu {
                guard let bar = attribute(s.app, "AXMenuBar"),
                      let menu = subtree(bar as! AXUIElement).first(where: {
                          $0.role == "AXMenuBarItem" && $0.has(s.t("app.navigation"))
                      }) else { throw s.fail("the Navigation menu is missing") }
                try s.press(menu, s.t("app.navigation"), opensMenu: true)
                let command = try s.wait("the task center command in Navigation") { _ in
                    subtree(menu.element).first { $0.role == "AXMenuItem" && $0.has(s.t("tasks.title")) }
                }
                try s.press(command, s.t("tasks.title"))
            } else { try s.tap("tasks.center") }
            try s.tap("tasks.details." + fixture.courseID)
        }
        func total(_ expectation: String) throws {
            try s.waitUntil("task token total " + expectation) { nodes in
                s.node("tasks.jobTokenTotal", in: nodes)?.has(expectation) == true
            }
        }
        func status(_ fixture: QueueFixture, _ key: String) throws {
            try s.waitUntil(fixture.courseTitle + " reports " + s.t(key)) { nodes in
                s.node("tasks.status." + fixture.courseID, in: nodes)?.contains(s.t(key)) == true
            }
        }
        func verifyMaterial(_ fixture: QueueFixture, _ name: String) throws {
            try s.waitUntil("saved " + fixture.courseTitle + " " + name) { _ in
                manager.fileExists(atPath: fixture.material(workspace).appendingPathComponent(name).path)
            }
        }
        let a = fixtures[0], b = fixtures[1], c = fixtures[2], d = fixtures[3]

        report.step("start a whole-course batch and minimize before any usage is reported")
        try course(a)
        try batch(chapter: false)
        try started("A.reading")
        try total("—")
        try s.tap("tasks.minimize")

        report.step("read a saved lesson in another course while the first task runs")
        try course(d)
        try s.tap("course.hero.action")
        try s.findText("A limpet has a low shell.")
        try mark("A.reading.report")
        s.key(1, flags: [.maskCommand, .maskControl]) // Hide the sidebar with Control-Command-S.
        try s.waitUntil("the sidebar is hidden") { s.node("tasks.center", in: $0) == nil }
        try openDetails(a, fromMenu: true)
        try total("37")
        try s.tap("tasks.minimize")
        s.key(1, flags: [.maskCommand, .maskControl])
        try s.find("tasks.center")

        report.step("start a single reading and a chapter batch in two other courses")
        try course(b)
        try s.tap("course.hero.action")
        try s.tap("study.write.reading")
        try started("B.reading")
        try course(c)
        try batch(chapter: true)
        try started("C.reading")
        try s.tap("tasks.minimize")

        report.step("enqueue a fourth course from its practice step")
        try course(d)
        try s.tap("course.hero.action")
        try s.tap("study.finish")
        try s.tap("study.write.practice")
        try openDetails(d)
        try status(d, "tasks.queued")
        try total("—")
        guard !has("D.practice.started") else { throw s.fail("the fourth course started before any slot became free") }
        try s.tap("tasks.minimize")

        report.step("save the first reading and continue its batch without releasing that course's slot")
        try mark("A.reading.release")
        try verifyMaterial(a, "lecture.md")
        try started("A.practice")
        try openDetails(a)
        try total(String(tokens["lecture"]!.input + tokens["lecture"]!.output))
        guard !has("D.practice.started") else { throw s.fail("a slot was released between items in an active course") }
        try s.tap("tasks.minimize")

        report.step("finish the first course, release the fourth, and read the generated lesson")
        try mark("A.practice.release")
        try verifyMaterial(a, "questions.json")
        try started("D.practice")
        try course(a)
        try s.tap("course.hero.action")
        try s.findText(lectureHeading)
        try openDetails(a)
        let completed = [tokens["lecture"]!, tokens["exercises"]!].reduce(0) { $0 + $1.input + $1.output }
        try total(String(completed))
        try s.tap("tasks.close")
        try openDetails(d)
        try status(d, "tasks.running")
        try s.tap("tasks.minimize")

        report.step("complete the other jobs and verify their materials in the isolated library")
        try mark("B.reading.release")
        try mark("C.reading.release")
        try mark("D.practice.release")
        try started("C.practice")
        try mark("C.practice.release")
        try verifyMaterial(b, "lecture.md")
        try verifyMaterial(c, "lecture.md")
        try verifyMaterial(c, "questions.json")
        try verifyMaterial(d, "questions.json")
    }
    guard completed else { return }
    stage("en material queue quit", s) {
        let b = fixtures[1]
        report.step("quit normally with a practice request still inside the synthetic provider")
        let button = try s.wait("sidebar course " + b.courseTitle) { nodes in
            nodes.first { $0.role == "AXButton" && $0.has(b.courseTitle) }
        }
        try s.press(button, b.courseTitle)
        try s.tap("course.hero.action")
        try s.tap("study.finish")
        try s.tap("study.write.practice")
        let started = gate.appendingPathComponent("B.practice.started")
        try s.waitUntil("the synthetic practice worker starts") { _ in manager.fileExists(atPath: started.path) }
        guard let worker = Int32(try String(contentsOf: started, encoding: .utf8)), worker > 1 else {
            throw s.fail("the synthetic provider did not record its own process ID")
        }
        NSRunningApplication(processIdentifier: s.pid)?.terminate()
        let deadline = Date().addingTimeInterval(8)
        while (s.process.isRunning || kill(worker, 0) == 0) && Date() < deadline { Thread.sleep(forTimeInterval: 0.1) }
        guard !s.process.isRunning, kill(worker, 0) == -1, errno == ESRCH else {
            throw StepFailure(description: "normal quit did not finish cleanup (test app running: \(s.process.isRunning), synthetic provider running: \(kill(worker, 0) == 0))")
        }
        report.step("reopen the saved reading with no interrupted practice request running")
        let reopened = try launch(environment, workspace: workspace, locale: "en", arguments: localeArguments("en"))
        defer { reopened.quit() }
        try reopened.tap("tasks.center")
        try reopened.findText(reopened.t("tasks.empty"))
        try reopened.tap("tasks.close")
        let courseButton = try reopened.wait("reopened sidebar course") { nodes in
            nodes.first { $0.role == "AXButton" && $0.has(b.courseTitle) }
        }
        try reopened.press(courseButton, b.courseTitle)
        try reopened.tap("course.hero.action")
        try reopened.findText(lectureHeading)
        guard !manager.fileExists(atPath: b.material(workspace).appendingPathComponent("questions.json").path) else {
            throw reopened.fail("the interrupted practice set was committed")
        }
        reopened.screenshot("restored saved reading after quit")
    }
}

// MARK: - Lesson tutor

func tutorSmoke(_ environment: Environment) {
    let workspace = environment.root.appendingPathComponent("tutor-workspace")
    let library = workspace.appendingPathComponent("learning-data")
    let control = environment.fake.appendingPathComponent("tutor-control")
    let fixture = QueueFixture(key: "D") // One saved lesson is enough to reach the normal desk and tutor.
    let s: Session
    do {
        try manager.createDirectory(at: library, withIntermediateDirectories: true)
        try Data(#"{"schemaVersion":2}"#.utf8).write(to: library.appendingPathComponent("library.json"))
        try fixture.install(in: workspace)
        try manager.createDirectory(at: control, withIntermediateDirectories: true)
        s = try launch(environment, workspace: workspace, locale: "en", arguments: localeArguments("en"))
    } catch { skip("en tutor", because: String(describing: error)); return }
    defer { s.quit(); try? manager.removeItem(at: control) }

    stage("en tutor", s) {
        let course = try s.wait("the synthetic course in the sidebar") { nodes in
            nodes.first { $0.role == "AXButton" && $0.has(fixture.courseTitle) }
        }
        try s.press(course, fixture.courseTitle)
        try s.tap("course.hero.action")
        let toggle = try s.wait("the lesson tutor toggle") { nodes in
            nodes.first { $0.role == "AXButton" && $0.has(s.t("lesson.panel.tutor")) }
        }
        try s.press(toggle, s.t("lesson.panel.tutor"))
        try s.find("tutor.input")
        report.step("widen the tutor with the divider's accessibility control")
        let divider = try s.find("tutor.resize")
        guard let initial = frame(divider.element) else { throw s.fail("the tutor divider has no frame") }
        guard AXUIElementPerformAction(divider.element, "AXIncrement" as CFString) == .success else {
            throw s.fail("the tutor divider did not accept an accessibility increment")
        }
        try s.waitUntil("the divider moves left after widening") { nodes in
            guard let resized = s.node("tutor.resize", in: nodes), let bounds = frame(resized.element) else { return false }
            return bounds.midX < initial.midX - 20
        }
        let input = "How does a limpet stay on a rock?"
        let draft = "Sample unsent draft"
        let quick = s.t("tutor.quick.exampleAsk")
        let interrupted = "  Sample question to stop  "
        let failed = "  Sample question to retry  "

        func select(_ name: String) throws {
            try Data(name.utf8).write(to: control.appendingPathComponent("case"), options: .atomic)
        }
        func release(_ name: String) throws {
            try Data().write(to: control.appendingPathComponent(name + ".release"))
        }
        func bubble(_ question: String, in nodes: [Node]) -> [Node] {
            let label = format("tutor.youAsked", "en", [question.trimmingCharacters(in: .whitespacesAndNewlines)])
            return nodes.filter { $0.has(label) }
        }
        func waiting(_ example: String, _ question: String) throws {
            // The provider cannot return until release(). Look for the submitted message in the conversation, not the field.
            try s.waitUntil("one submitted bubble and one compact tutor indicator", timeout: 3) { nodes in
                bubble(question, in: nodes).count == 1 && s.all("tutor.waiting", in: nodes).count == 1
            }
            let started = control.appendingPathComponent(example + ".started")
            try s.waitUntil("the gated tutor received the question") { _ in
                (try? String(contentsOf: started, encoding: .utf8)) == question.trimmingCharacters(in: .whitespacesAndNewlines)
            }
            let nodes = s.nodes()
            for id in ["progress.stages", "progress.pause", "tutor.send"] {
                s.expect(s.node(id, in: nodes) == nil, "unexpected #\(id) while the tutor waits")
            }
            let stop = try s.find("tutor.stop", enabled: true)
            let field = s.textElement(try s.find("tutor.input"))
            if let f = frame(field.element), let button = frame(stop.element) {
                s.expect(button.midX > f.maxX && abs(button.midY - f.midY) < max(40, f.height),
                         "Stop is not next to the tutor composer")
            }
        }
        func complete(_ example: String, _ question: String) throws {
            try release(example)
            let reply = "Synthetic tide pool reply " + example + "."
            try s.waitUntil("a single settled tutor exchange for " + example) { nodes in
                s.node("tutor.waiting", in: nodes) == nil && s.node("tutor.stop", in: nodes) == nil
                    && s.node("tutor.send", in: nodes) != nil && bubble(question, in: nodes).count == 1
                    && nodes.filter { $0.has(reply) }.count == 1
            }
        }

        report.step("submit typed text, see it immediately, and replace the waiting indicator with one reply")
        try select("typed")
        try s.setText("tutor.input", input)
        try s.tap("tutor.send")
        try waiting("typed", input)
        s.expect(s.value(of: "tutor.input").isEmpty, "the submitted typed draft is still in the field")
        try complete("typed", input)

        report.step("submit a quick question without consuming an unsent draft")
        try select("quick")
        try s.setText("tutor.input", draft)
        let chip = try s.wait("the example quick question") { nodes in
            nodes.first { $0.role == "AXButton" && $0.has(s.t("tutor.quick.example")) }
        }
        try s.press(chip, "the example quick question")
        try waiting("quick", quick)
        try complete("quick", quick)
        s.expect(s.value(of: "tutor.input") == draft, "the quick question replaced the unsent draft")

        report.step("stop a pending question and restore the typed draft")
        try select("stopped")
        try s.setText("tutor.input", interrupted)
        try s.tap("tutor.send")
        try waiting("stopped", interrupted)
        try s.tap("tutor.stop")
        try release("stopped") // An already-running provider may return late.
        try s.waitUntil("Stop removes the pending turn and restores the draft") { nodes in
            s.node("tutor.waiting", in: nodes) == nil && bubble(interrupted, in: nodes).isEmpty
                && s.value(of: "tutor.input") == interrupted
        }

        report.step("surface a provider failure, restore the draft and keep only successful exchanges on disk")
        try select("failed")
        try s.setText("tutor.input", failed)
        try s.tap("tutor.send")
        try waiting("failed", failed)
        try release("failed")
        try s.findText(s.t("ai.cliFailed"))
        s.key(36) // The error alert's default Close button.
        try s.waitUntil("the error is dismissed and the failed question returns to its input") { nodes in
            !s.hasText(s.t("ai.cliFailed"), in: nodes)
                && s.node("tutor.waiting", in: nodes) == nil && bubble(failed, in: nodes).isEmpty
                && s.value(of: "tutor.input") == failed
        }
        report.step("clear the tutor, then send a question without earlier turns in the model context")
        try s.tap("tutor.clear")
        let confirmation = try s.wait("the conversation reset confirmation") { nodes in
            s.node("tutor.clear.confirm", in: nodes) ??
                nodes.first { $0.role == "AXButton" && $0.identifier != "tutor.clear" && $0.has(s.t("tutor.clear")) }
        }
        let resetPress = AXUIElementPerformAction(confirmation.element, kAXPressAction as CFString)
        // The macOS confirmation can report attributeUnsupported after applying the reset.
        guard resetPress == .success || resetPress == .attributeUnsupported else {
            throw s.fail("could not press confirm conversation reset (AX error \(resetPress.rawValue))")
        }
        try s.waitUntil("the composer and visible conversation are empty (AX press result \(resetPress.rawValue))") { nodes in
            s.node("tutor.input", in: nodes) != nil && s.value(of: "tutor.input").isEmpty
                && bubble(input, in: nodes).isEmpty && bubble(quick, in: nodes).isEmpty
        }
        print("      conversation reset confirmed (AX press result \(resetPress.rawValue))")
        let fresh = "A new question after clearing"
        try select("fresh")
        try s.setText("tutor.input", fresh)
        try s.tap("tutor.send")
        try waiting("fresh", fresh)
        try complete("fresh", fresh)

        let shards = try manager.contentsOfDirectory(at: library.appendingPathComponent("events"), includingPropertiesForKeys: nil)
        var saved: [[String:String]] = []
        var questions: [[String:String]] = []
        for shard in shards where shard.pathExtension == "jsonl" {
            for line in try String(contentsOf: shard, encoding: .utf8).split(separator: "\n") {
                let event = try JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String:Any]
                if event?["kind"] as? String == "tutor", let details = event?["details"] as? [String:String] { saved.append(details) }
                if event?["kind"] as? String == "tutorQuestion", let details = event?["details"] as? [String:String] { questions.append(details) }
            }
        }
        s.expect(saved.compactMap { $0["question"] } == [input, quick, fresh], "tutor history contains missing, duplicate or unfinished questions")
        s.expect(saved.compactMap { $0["reply"] } == ["typed", "quick", "fresh"].map { "Synthetic tide pool reply " + $0 + "." },
                 "the log must retain completed replies across a reset")
        s.expect(questions.compactMap { $0["input"] } == [input, quick, interrupted, failed, fresh],
                 "the log must retain submitted input verbatim even when the request is stopped or fails")
        s.expect(saved.allSatisfy { reply in questions.contains { $0["requestID"] == reply["requestID"] } },
                 "every completed reply must match a submitted request")
    }
}

// A widget tap delivers an ordinary URL through Launch Services. Target the synthetic host by
// bundle path, so a cold launch and a subsequent tap never navigate the learner's own app.
func widgetLinksSmoke(_ environment: Environment) {
    stage("widget links cold and warm launch", nil) {
        let workspace = environment.root.appendingPathComponent("widget-link-library")
        try manager.createDirectory(at: workspace, withIntermediateDirectories: true)
        guard let identifier = Bundle(url: environment.bundle)?.bundleIdentifier else {
            throw StepFailure(description: "Missing synthetic host identifier")
        }
        var host: NSRunningApplication?
        defer { _ = host?.terminate() }
        func show(_ path: String, cold: Bool) throws {
            var args = ["-g", "-a", environment.bundle.path]
            if cold {
                args += ["--env", "BOLEARN_WORKSPACE=" + workspace.path, "--env", "CFFIXED_USER_HOME=" + environment.root.path]
            }
            args += ["-u", "bolearn://study/" + path]
            if cold { args += ["--args"] + localeArguments("en") }
            _ = try run("/usr/bin/open", args)
        }
        func waitForScreen(_ description: String, _ matches: ([Node]) -> Bool) throws {
            let end = Date().addingTimeInterval(20)
            var lastNodes: [Node] = []
            while Date() < end {
                host = NSRunningApplication.runningApplications(withBundleIdentifier: identifier).first(where: {
                    $0.bundleURL?.standardizedFileURL == environment.bundle.standardizedFileURL
                })
                if let host {
                    let ax = AXUIElementCreateApplication(host.processIdentifier)
                    if let windows = attribute(ax, "AXWindows") as? [AXUIElement], let window = windows.first {
                        lastNodes = subtree(window)
                        if matches(lastNodes) { return }
                    }
                }
                RunLoop.current.run(until: Date().addingTimeInterval(0.15))
            }
            throw StepFailure(description: "Widget route did not open " + description + ": " +
                              lastNodes.prefix(30).map(\.summary).joined(separator: " | "))
        }
        try show("review", cold: true)
        try waitForScreen("Review") { nodes in nodes.contains { $0.contains(text("review.rest.emptyTitle", "en")) } }
        try show("today", cold: false)
        try waitForScreen("Today") { nodes in nodes.contains { $0.identifier == "today.welcome.newGoal" } }
    }
}

// MARK: - Main

func main() -> Int32 {
    let arguments = CommandLine.arguments
    guard arguments.count >= 2 else {
        print("Usage: desktop-smoke dist/BoLearn.app [en zh-Hans ja ko | --material-queue | --tutor | --widget-links]")
        return 2
    }
    guard AXIsProcessTrusted() else {
        print("This process has no Accessibility access; grant it to the invoking terminal or runner.")
        return 1
    }
    let started = Date()
    let root = manager.temporaryDirectory.appendingPathComponent("BoLearn-ui-" + UUID().uuidString)
    let fakeFolder = manager.temporaryDirectory.appendingPathComponent("BoLearn-model-" + UUID().uuidString)
    let shots = URL(fileURLWithPath: ProcessInfo.processInfo.environment["BOLEARN_SMOKE_SHOTS"]
        ?? root.deletingLastPathComponent().appendingPathComponent("BoLearn-smoke-shots").path)
    let identifier = "org.bolearn.smoke." + UUID().uuidString.lowercased()
    defer {
        UserDefaults.standard.removePersistentDomain(forName: identifier)
        try? manager.removeItem(at: root)
        try? manager.removeItem(at: fakeFolder)
    }
    do {
        try manager.createDirectory(at: root, withIntermediateDirectories: true)
        try manager.createDirectory(at: shots, withIntermediateDirectories: true)
        report = Report(shots: shots)
        // A private bundle identifier keeps this run apart from the learner's own preferences.
        let bundle = root.appendingPathComponent("Smoke.app")
        try manager.copyItem(at: URL(fileURLWithPath: arguments[1]), to: bundle)
        // App-only smoke copies have unique identifiers. Leave the installed widget's discovery to its own smoke.
        let widget = bundle.appendingPathComponent("Contents/PlugIns/BoLearnWidget.appex")
        if manager.fileExists(atPath: widget.path) { try manager.removeItem(at: widget) }
        let plist = bundle.appendingPathComponent("Contents/Info.plist")
        var info = try PropertyListSerialization.propertyList(from: Data(contentsOf: plist), options: [], format: nil) as? [String: Any] ?? [:]
        info["CFBundleIdentifier"] = identifier
        try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0).write(to: plist)
        _ = try run("/usr/bin/codesign", ["--force", "--sign", "-", bundle.path])
        try loadCatalog(bundle)
        let cli = try installFakeModel(in: fakeFolder)
        try seedPreferences(bundleID: identifier, root: root, cli: cli)
        let environment = Environment(bundle: bundle, root: root, fake: fakeFolder)
        let locales: [String] = arguments.count > 2 ? Array(arguments.dropFirst(2)) : ["en", "zh-Hans", "ja", "ko"]
        if locales == ["--material-queue"] { materialQueueSmoke(environment) }
        else if locales == ["--tutor"] { tutorSmoke(environment) }
        else if locales == ["--widget-links"] { widgetLinksSmoke(environment) }
        else {
            for locale in locales { newLearner(environment, locale: locale) }
            if locales.contains("en") { returningLearner(environment); materialQueueSmoke(environment); tutorSmoke(environment); widgetLinksSmoke(environment) }
        }
    } catch {
        print("Setup failed: \(error)")
        return 1
    }
    for name in ["fake-model.log"] {
        try? manager.copyItem(at: fakeFolder.appendingPathComponent(name), to: shots.appendingPathComponent(name))
    }
    for file in (try? manager.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? [] where file.pathExtension == "log" {
        try? manager.copyItem(at: file, to: shots.appendingPathComponent(file.lastPathComponent))
    }
    print("\n== Summary (\(Int(Date().timeIntervalSince(started))) s; screenshots and logs in \(shots.path))")
    for result in report.results { print((result.passed ? "PASS  " : "FAIL  ") + result.stage) }
    let failed = report.results.filter { !$0.passed }
    if !failed.isEmpty {
        print("\n\(failed.count) of \(report.results.count) checks failed:")
        for result in failed { print("\n" + result.stage + "\n" + result.detail) }
        return 1
    }
    print("All \(report.results.count) checks passed.")
    return 0
}

exit(main())
