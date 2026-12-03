import XCTest
@testable import BoLearn

@MainActor
final class GenerationActivityTests: XCTestCase {
    func testPauseAndRestartIgnoreLateProgressAndFailure() async {
        let activity = GenerationActivity()
        let ai = AIService()
        let originalStarted = expectation(description: "First request waiting")
        let replacementStarted = expectation(description: "Replacement request waiting")
        let originalEnded = expectation(description: "Cancelled original resumed")
        var original: CheckedContinuation<Void, Never>?
        var replacement: CheckedContinuation<Void, Never>?
        activity.start(.outline, ai: ai, onError: { _ in XCTFail("A retired request surfaced an error") }) { progress in
            progress(.generating)
            await withCheckedContinuation { continuation in
                original = continuation
                originalStarted.fulfill()
            }
            progress(.checkingCode)
            originalEnded.fulfill()
            throw URLError(.timedOut)
        }
        await fulfillment(of: [originalStarted], timeout: 2)
        activity.pause()
        XCTAssertTrue(activity.isPaused)
        XCTAssertEqual(activity.fraction(at: .now), activity.fraction(at: Date().addingTimeInterval(300)))

        activity.start(.outline, ai: ai, onError: { _ in XCTFail("Unexpected error") }) { progress in
            progress(.contacting)
            await withCheckedContinuation { continuation in
                replacement = continuation
                replacementStarted.fulfill()
            }
        }
        await fulfillment(of: [replacementStarted], timeout: 2)
        original?.resume()
        await fulfillment(of: [originalEnded], timeout: 2)
        XCTAssertTrue(activity.isRunning)
        XCTAssertEqual(activity.stage, .contacting)
        activity.cancel()
        XCTAssertFalse(activity.isVisible)
        replacement?.resume()
    }

    func testBatchEstimateUsesCompletedWorkAndOnlyObservedStages() async {
        let activity = GenerationActivity()
        let ai = AIService()
        let completed = expectation(description: "Checks complete")
        activity.start(.exercises, ai: ai, onError: { _ in XCTFail("Unexpected error") }) { progress in
            activity.beginItem(operation: .exercises, title: "Sample patterns", completed: 3, total: 5)
            progress(.contacting)
            let waiting = activity.fraction(at: Date().addingTimeInterval(3600))
            XCTAssertGreaterThan(waiting, 0.60)
            XCTAssertLessThan(waiting, 0.65)
            progress(.receiving)
            progress(.approach("Compare two examples."))
            progress(.planning)
            XCTAssertEqual(activity.history, [.preparing, .contacting, .receiving])
            XCTAssertEqual(activity.approach, "Compare two examples.")
            XCTAssertGreaterThan(activity.fraction(at: .now), waiting)
            XCTAssertLessThan(activity.fraction(at: Date().addingTimeInterval(3600)), 0.80)
            completed.fulfill()
        }
        await fulfillment(of: [completed], timeout: 2)
        XCTAssertFalse(activity.isRunning)
        XCTAssertEqual(activity.fraction(at: .now), 1)
    }
}
