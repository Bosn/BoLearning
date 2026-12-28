import XCTest
@testable import BoLearnCore

final class FollowUpPracticeTests: XCTestCase {
    func testTransferPromptKeepsTheMistakeAndLanguagesSeparate() {
        let point = PointContext(id: "point", title: "Distance", priority: 1, skill: "Maps")
        let pair = CurriculumPrompts.followUp(contentLanguage: "ko", targetLanguage: "ja", point: point,
                                              missedPrompt: "Which station?", learnerAnswer: "West station",
                                              explanation: "Read the second stop.", previousPrompts: ["Old example"])
        XCTAssertTrue(pair.system.contains("same knowledge point"))
        XCTAssertTrue(pair.system.contains("Korean"))
        XCTAssertTrue(pair.system.contains("four-choice Japanese"))
        XCTAssertTrue(pair.input.contains("West station"))
        XCTAssertTrue(pair.input.contains("Old example"))
        XCTAssertFalse(FollowUpPractice.isFresh("  OLD\n EXAMPLE", among: ["Old example"]))
    }

    func testConfirmationKeepsTheMissForLaterReviewAndANewMissReopensIt() {
        let source = UUID(), other = UUID(), miss = UUID(), pass = UUID(), later = UUID()
        var history = FollowUpHistory()
        history.record(source: source, attempt: miss, missed: true, confirmed: false)
        history.record(source: other, attempt: UUID(), missed: true, confirmed: false)
        history.record(source: source, attempt: pass, missed: false, confirmed: true)
        XCTAssertEqual(history.targets(reviewingPoint: false, preferredSource: nil).map(\.source), [other])
        let review = history.targets(reviewingPoint: true, preferredSource: source).first
        XCTAssertEqual(review?.mistake, miss)
        XCTAssertEqual(review?.latestAttempt, pass)
        history.record(source: source, attempt: later, missed: true, confirmed: false)
        XCTAssertEqual(history.targets(reviewingPoint: false, preferredSource: nil).map(\.source), [other, source])
    }

    func testOnlyAnIndependentFirstAnswerConfirmsTransfer() {
        for first in [true, false] {
            for correct in [true, false] {
                for assisted in [true, false] {
                    XCTAssertEqual(FollowUpPractice.confirmsSource(firstAttempt: first, correct: correct, assisted: assisted),
                                   first && correct && !assisted)
                }
            }
        }
    }
}
