import Foundation
import XCTest
@testable import BoLearn

@MainActor
final class StudyWidgetRouteTests: XCTestCase {
    func testTodayAndReviewDuringColdLaunchInEitherEventOrder() throws {
        let destinations: [(String, StudyWidgetRoute, Destination)] = [
            ("bolearn://study/today", .today, .home),
            ("bolearn://study/review", .review, .review)
        ]
        for (address, route, expectedScreen) in destinations {
            let url = try XCTUnwrap(URL(string: address))
            XCTAssertEqual(StudyWidgetRoute(url: url), route)

            let linkFirst = Navigation()
            XCTAssertTrue(linkFirst.openWidget(url))
            linkFirst.libraryDidOpen(firstOpen: true)
            XCTAssertEqual(linkFirst.destination, expectedScreen, address)

            let libraryFirst = Navigation()
            libraryFirst.libraryDidOpen(firstOpen: true)
            XCTAssertTrue(libraryFirst.openWidget(url))
            XCTAssertEqual(libraryFirst.destination, expectedScreen, address)
        }
    }

    func testWidgetNavigatesFromAnOpenCourseAndLibrarySwitchStillReturnsHome() throws {
        let navigation = Navigation()
        navigation.destination = .course(UUID())
        navigation.openWidget(try XCTUnwrap(URL(string: "bolearn://study/review")))
        XCTAssertEqual(navigation.destination, .review)
        navigation.openWidget(try XCTUnwrap(URL(string: "bolearn://study/today")))
        XCTAssertEqual(navigation.destination, .home)

        navigation.openWidget(try XCTUnwrap(URL(string: "bolearn://study/review")))
        navigation.libraryDidOpen(firstOpen: false)
        XCTAssertEqual(navigation.destination, .home)
    }

    func testUnrecognizedOrDataBearingURLPreservesActiveScreenAndDraft() throws {
        let course = UUID(), lesson = UUID(), review = UUID()
        let navigation = Navigation()
        navigation.destination = .course(course)
        navigation.lessonID = lesson
        navigation.reviewID = review
        navigation.goalDraft = "Fictional geometry draft"
        navigation.creating = true
        navigation.showsSidebar = false
        let invalid = [
            "https://study/today", "bolearn://library/review", "bolearn://study/",
            "bolearn://study/course/\(course.uuidString)", "bolearn://study/review/lesson",
            "bolearn://study/today?course=\(course.uuidString)", "bolearn://study/review#fictional-section",
            "bolearn://sample@study/review", "bolearn://study:1234/today"
        ]
        for address in invalid {
            let url = try XCTUnwrap(URL(string: address))
            XCTAssertNil(StudyWidgetRoute(url: url), address)
            XCTAssertFalse(navigation.openWidget(url), address)
            XCTAssertEqual(navigation.destination, .course(course), address)
            XCTAssertEqual(navigation.lessonID, lesson, address)
            XCTAssertEqual(navigation.reviewID, review, address)
            XCTAssertEqual(navigation.goalDraft, "Fictional geometry draft", address)
            XCTAssertTrue(navigation.creating, address)
            XCTAssertFalse(navigation.showsSidebar, address)
        }
        navigation.creating = false
        navigation.showsMaterialTasks = true
        XCTAssertFalse(navigation.openWidget(try XCTUnwrap(URL(string: "bolearn://study/review?draft=fictional"))))
        XCTAssertTrue(navigation.showsMaterialTasks)
    }
}
