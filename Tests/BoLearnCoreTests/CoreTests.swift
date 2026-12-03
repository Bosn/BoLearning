import XCTest
@testable import BoLearnCore

final class CoreTests: XCTestCase {
    func testMethodVersion() {
        XCTAssertEqual(BoLearnCore.methodVersion, 1)
    }
}
