import XCTest
@testable import Tastile

final class SmokeTests: XCTestCase {
    func testAppTargetLoads() {
        XCTAssertNotNil(Bundle.main)
    }
}
