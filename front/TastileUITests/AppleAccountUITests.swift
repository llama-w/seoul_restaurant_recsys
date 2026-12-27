import XCTest

/// Apple 로그인과 앱 안 계정 삭제 (spec/features/auth-apple-login.md 인수 조건 16~20). 서버는 `StubServer`,
/// Apple 창은 `TASTILE_UITEST_APPLE`(ok·cancel)로 고르는 가짜 창이다.
final class AppleAccountUITests: XCTestCase {
    private var server: StubServer!
    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        server = try StubServer()
    }

    override func tearDown() {
        app?.terminate()
        if app != nil { launch(); app.openRecordsLoggedOut(); app.terminate() }
        server.stop()
    }

    private func launch(appleSignIn: Bool = true, appleSheet: String = "ok") {
        app = XCUIApplication()
        app.launchEnvironment["TASTILE_API_BASE_URL"] = server.baseURL
        app.launchEnvironment["TASTILE_APPLE_SIGN_IN"] = appleSignIn ? "YES" : "NO"
        app.launchEnvironment["TASTILE_UITEST_APPLE"] = appleSheet
        app.launchArguments = ["-ShowDeveloperSection", "YES"]
    }

    private func wait(_ id: String, timeout: TimeInterval = 15, line: UInt = #line) -> XCUIElement {
        let element = app.element(id)
        XCTAssertTrue(element.waitForExistence(timeout: timeout), id, line: line)
        return element
    }

    /// 로그아웃 상태 일기장의 안내 카드에서 로그인 화면을 연다
    private func openLogin() {
        app.openRecordsLoggedOut()
        wait("records.kakao").tap()
        _ = wait("login.kakao")
    }

    private func openProfileAndDelete() {
        app.buttons["tab.records"].tap()
        wait("records.profile").tap()
        let delete = wait("myinfo.deleteAccount")
        for _ in 0..<3 where !delete.isHittable { app.swipeUp() }
        delete.tap()
        XCTAssertTrue(app.staticTexts["계정을 삭제하면 일기, 맛집 리스트, 즐겨찾기가 모두 지워지고 되돌릴 수 없어요."].waitForExistence(timeout: 5))
    }

    // 16
    func testAppleButtonIsHiddenWhenTheSwitchIsOff() {
        launch(appleSignIn: false)
        openLogin()
        XCTAssertFalse(app.element("login.apple").exists)
    }

    // 16
    func testAppleButtonSitsAboveKakaoWhenTheSwitchIsOn() {
        launch()
        openLogin()
        let apple = wait("login.apple")
        XCTAssertLessThan(apple.frame.maxY, app.element("login.kakao").frame.minY)
        XCTAssertEqual(apple.frame.height, app.element("login.kakao").frame.height, accuracy: 1)
    }

    // 14 (앱): 가짜 Apple 창 → 서버에 토큰과 nonce, 로그인 뒤 프로필 문구
    func testAppleLoginSignsInAndShowsAppleAccount() {
        launch()
        openLogin()
        wait("login.apple").tap()
        app.skipOnboarding()
        XCTAssertEqual(server.appleTokenBodies.first?["identityToken"] as? String, "uitest-identity-token")
        XCTAssertNotNil(server.appleTokenBodies.first?["nonce"] as? String)
        app.buttons["tab.records"].tap()
        wait("records.profile").tap()
        XCTAssertTrue(app.staticTexts["Apple 계정으로 로그인됨"].waitForExistence(timeout: 10))
    }

    // 15
    func testCancellingTheAppleSheetStaysOnLogin() {
        launch(appleSheet: "cancel")
        openLogin()
        wait("login.apple").tap()
        XCTAssertTrue(app.element("login.kakao").waitForExistence(timeout: 5))
        XCTAssertTrue(server.appleTokenBodies.isEmpty)
        XCTAssertFalse(app.element("login.message").exists)
    }

    // 17
    func testEmailUserDeletesTheAccount() {
        launch()
        app.openRecordsLoggedOut()
        app.pasteDevToken("stub-token")
        app.skipOnboarding()
        openProfileAndDelete()
        app.buttons["삭제"].tap()
        XCTAssertTrue(app.staticTexts["계정을 삭제했어요"].waitForExistence(timeout: 10))
        XCTAssertEqual(server.deleteMeCodes, [nil])
        XCTAssertTrue(app.element("lists.sort.recent").exists || app.element("lists.sort.popular").exists) // 맛집 리스트 탭
        app.buttons["tab.records"].tap()
        XCTAssertTrue(app.element("records.guest").waitForExistence(timeout: 10))
    }

    // 18
    func testCancellingTheConfirmationDoesNotDelete() {
        launch()
        app.openRecordsLoggedOut()
        app.pasteDevToken("stub-token")
        app.skipOnboarding()
        openProfileAndDelete()
        app.buttons["취소"].tap()
        XCTAssertTrue(wait("myinfo.deleteAccount").exists)
        XCTAssertTrue(server.deleteMeCodes.isEmpty)
    }

    // 19
    func testAppleUserDeleteSendsTheFreshCode() {
        launch()
        openLogin()
        wait("login.apple").tap()
        app.skipOnboarding()
        openProfileAndDelete()
        app.buttons["삭제"].tap()
        XCTAssertTrue(app.staticTexts["계정을 삭제했어요"].waitForExistence(timeout: 10))
        XCTAssertEqual(server.deleteMeCodes, ["uitest-authorization-code"])
    }

    // 20
    func testServerFailureKeepsTheUserLoggedIn() {
        server.failsDeleteMe = true
        launch()
        app.openRecordsLoggedOut()
        app.pasteDevToken("stub-token")
        app.skipOnboarding()
        openProfileAndDelete()
        app.buttons["삭제"].tap()
        XCTAssertTrue(app.staticTexts["계정을 삭제하지 못했어요. 다시 시도해 주세요"].waitForExistence(timeout: 10))
        XCTAssertEqual(server.deleteMeCodes.count, 1)
        XCTAssertTrue(app.element("myinfo.logout").exists)
    }
}
