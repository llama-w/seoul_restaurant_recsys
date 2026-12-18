import XCTest

/// `내 정보`의 `개발자` 영역은 버전 줄을 7번 눌러야 나타난다 (spec/features/front-restyle-screens.md)
final class DeveloperSectionUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    private func element(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    private func openMyInfo() -> XCUIApplication {
        let app = XCUIApplication()
        app.launch()
        let skip = app.buttons["건너뛰기"]
        if skip.waitForExistence(timeout: 5) { skip.tap() }
        app.tabBars.buttons["내 정보"].tap()
        return app
    }

    func testDeveloperSectionIsHiddenAtFirstAndAfterSixTaps() {
        let app = openMyInfo()
        let version = element(app, "myinfo.version")
        XCTAssertTrue(version.waitForExistence(timeout: 10))
        XCTAssertFalse(element(app, "myinfo.developer").exists)
        for _ in 0..<6 { version.tap() }
        XCTAssertFalse(element(app, "myinfo.developer").exists)
    }

    func testSeventhTapShowsDeveloperSection() {
        let app = openMyInfo()
        let version = element(app, "myinfo.version")
        XCTAssertTrue(version.waitForExistence(timeout: 10))
        for _ in 0..<7 { version.tap() }
        XCTAssertTrue(element(app, "myinfo.developer").waitForExistence(timeout: 5))
    }
}
