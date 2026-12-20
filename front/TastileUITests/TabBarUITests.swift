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

        let map = app.buttons["tab.map"]
        let records = app.buttons["tab.records"]
        XCTAssertTrue(map.waitForExistence(timeout: 10))
        XCTAssertTrue(map.isSelected)
        XCTAssertFalse(records.isSelected)
        let lists = app.buttons["tab.lists"]
        XCTAssertTrue(lists.exists)
        lists.tap()
        XCTAssertTrue(lists.isSelected)
        XCTAssertFalse(map.isSelected)
        records.tap()
        XCTAssertTrue(records.isSelected)
        XCTAssertFalse(map.isSelected)
        XCTAssertTrue(app.element("records.profile").waitForExistence(timeout: 10))
    }
}
