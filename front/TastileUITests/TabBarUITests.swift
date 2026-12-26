import XCTest

/// 아래 탭 막대는 SwiftUI로 직접 그린다 (spec/features/front-restyle-screens.md 「아래 탭 막대」)
final class TabBarUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    func testCustomTabBarSwitchesTabsAndMarksSelection() {
        let app = XCUIApplication()
        app.disableHeroAnimation()
        app.launch()
        let skip = app.buttons["건너뛰기"]
        if skip.waitForExistence(timeout: 5) { skip.tap() }

        let lists = app.buttons["tab.lists"]
        let records = app.buttons["tab.records"]
        XCTAssertTrue(lists.waitForExistence(timeout: 10))
        XCTAssertTrue(lists.isSelected)
        XCTAssertFalse(records.isSelected)
        XCTAssertFalse(app.buttons["tab.map"].isSelected)
        records.tap()
        XCTAssertTrue(records.isSelected)
        XCTAssertFalse(lists.isSelected)
        XCTAssertTrue(app.element("records.profile").waitForExistence(timeout: 10))
    }
}
