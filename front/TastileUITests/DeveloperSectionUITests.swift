import XCTest

/// 프로필 화면의 `개발자` 영역은 버전 줄을 7번 눌러야 나타난다 (spec/features/front-my-records.md, front-restyle-screens.md).
/// 프로필 화면은 로그인해야 열리므로 가짜 토큰으로 로그인하고, 서버는 닿지 않게 해 토큰이 만료 처리되지 않게 한다.
final class DeveloperSectionUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    private func openProfile() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["TASTILE_API_BASE_URL"] = "http://127.0.0.1:1"
        app.launchArguments = ["-ShowDeveloperSection", "YES"]
        app.openRecordsLoggedOut()
        app.pasteDevToken("ui-test-token")
        app.terminate()
        app.launchArguments = []
        app.disableHeroAnimation()
        app.launch()
        app.buttons["tab.records"].tap()
        app.element("records.profile").tap()
        return app
    }

    /// 가짜 토큰을 남기지 않는다
    private func logout(_ app: XCUIApplication) { app.element("myinfo.logout").tap() }

    func testDeveloperSectionIsHiddenAtFirstAndAfterSixTaps() {
        let app = openProfile()
        let version = app.element("myinfo.version")
        XCTAssertTrue(version.waitForExistence(timeout: 10))
        XCTAssertFalse(app.element("myinfo.developer").exists)
        for _ in 0..<6 { version.tap() }
        XCTAssertFalse(app.element("myinfo.developer").exists)
        logout(app)
    }

    func testSeventhTapShowsDeveloperSectionUntilTheAppRestarts() {
        let app = openProfile()
        let version = app.element("myinfo.version")
        XCTAssertTrue(version.waitForExistence(timeout: 10))
        for _ in 0..<7 { version.tap() }
        XCTAssertTrue(app.element("myinfo.developer").waitForExistence(timeout: 5))
        // 시트를 닫았다 다시 열어도 그대로다
        app.element("profile.close").tap()
        app.element("records.profile").tap()
        XCTAssertTrue(app.element("myinfo.developer").waitForExistence(timeout: 5))
        logout(app)
    }
}
