import AppKit
import XCTest
@testable import BoLearn

final class InteractionTests: XCTestCase {
    @MainActor func testOnlyKnownControlIDsLeaveHitTesting() throws {
        let button = NSButton(title: "Fictional personal project title", target: nil, action: nil)
        button.setAccessibilityIdentifier("synthetic-secret-2025")
        XCTAssertNil(InteractionLog.target(for: button).control)
        button.setAccessibilityIdentifier("app.newGoal")
        XCTAssertEqual(InteractionLog.target(for: button).control, "app.newGoal")
        let field = NSSecureTextField()
        field.stringValue = "synthetic-test-secret"
        field.setAccessibilitySubrole(.secureTextField)
        XCTAssertTrue(InteractionLog.target(for: field).secure)
        XCTAssertNil(InteractionLog.target(for: field).control)
    }

    @MainActor func testEachDestinationIsLoggedAsItsOwnSurface() {
        let course = UUID()
        let cases: [(Destination, InteractionSurface, UUID?)] = [
            (.home, .home, nil), (.library, .library, nil), (.review, .review, nil), (.tree, .tree, nil),
            (.dashboard, .dashboard, nil), (.history, .history, nil), (.settings, .settings, nil),
            (.courseHome(course), .courseHome, course), (.course(course), .course, course), (.daily(course), .daily, course),
        ]
        for (destination, surface, id) in cases {
            let logged = InteractionLog.surface(for: destination)
            XCTAssertEqual(logged.surface, surface, "\(destination)")
            XCTAssertEqual(logged.course, id, "\(destination)")
        }
        XCTAssertEqual(Set(cases.map { $0.1.rawValue }).count, cases.count)
        XCTAssertEqual(InteractionSurface.courseHome.rawValue, "courseHome")
    }

    @MainActor func testDwellClipsIdleAndBackwardsClock() {
        let start = Date(timeIntervalSinceReferenceDate: 5000)
        XCTAssertEqual(InteractionLog.dwell(from: start, until: start.addingTimeInterval(60), lastInput: start), 60)
        XCTAssertEqual(InteractionLog.dwell(from: start, until: start.addingTimeInterval(3600),
                                           lastInput: start.addingTimeInterval(20)), 20 + InteractionLog.idleInterval)
        XCTAssertEqual(InteractionLog.dwell(from: start, until: start.addingTimeInterval(-10), lastInput: start), 0)
    }

    func testBufferedWriterStaysInsidePrivateRootAndRetainsFailedWrites() throws {
        let manager = FileManager.default
        let repository = manager.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try manager.createDirectory(at: repository, withIntermediateDirectories: true)
        defer { try? manager.removeItem(at: repository) }
        let files = try LibraryFiles(repository: repository)
        let writer = InteractionWriter(files: files)
        let outside = repository.appendingPathComponent("outside")
        try manager.createDirectory(at: outside, withIntermediateDirectories: true)
        let directory = files.root.appendingPathComponent("interactions")
        try manager.createSymbolicLink(at: directory, withDestinationURL: outside)
        writer.enqueue([InteractionEvent(kind: .click, surface: .settings, control: "ai.test", button: 0, x: 270, y: 634)])
        XCTAssertFalse(writer.flush())
        XCTAssertTrue(try manager.contentsOfDirectory(atPath: outside.path).isEmpty)
        try manager.removeItem(at: directory)
        writer.enqueue([InteractionEvent(kind: .dwell, surface: .settings, seconds: 3.5)])
        XCTAssertTrue(writer.flush())
        let path = try files.url(writer.path)
        let content = try Data(contentsOf: path)
        let rows = try content.split(separator: 0x0a).map { try JSONSerialization.jsonObject(with: Data($0)) as? [String: Any] }
        XCTAssertEqual(rows.compactMap { $0?["kind"] as? String }, ["click", "dwell"])
        XCTAssertEqual(rows[0]?["control"] as? String, "ai.test")
        XCTAssertEqual(rows[1]?["seconds"] as? Double, 3.5)
        XCTAssertEqual((try manager.attributesOfItem(atPath: path.path)[.posixPermissions] as? NSNumber)?.intValue, 0o600)
        XCTAssertTrue(writer.flush())
        XCTAssertEqual(try Data(contentsOf: path), content)
    }
}
