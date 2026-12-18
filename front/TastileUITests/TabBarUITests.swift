import XCTest

/// 아래 탭 막대는 SwiftUI로 직접 그린다 (spec/features/front-restyle-screens.md 「아래 탭 막대」)
final class TabBarUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    func testCustomTabBarSwitchesTabsAndMarksSelection() {
        let app = XCUIApplication()
        app.launch()
        let skip = app.buttons["건너뛰기"]
        if skip.waitForExistence(timeout: 5) { skip.tap() }

        let map = app.buttons["tab.map"]
        let me = app.buttons["tab.me"]
        XCTAssertTrue(map.waitForExistence(timeout: 10))
        XCTAssertTrue(map.isSelected)
        XCTAssertFalse(me.isSelected)
        me.tap()
        XCTAssertTrue(me.isSelected)
        XCTAssertFalse(map.isSelected)
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "myinfo.version").firstMatch.waitForExistence(timeout: 10))
    }
}
