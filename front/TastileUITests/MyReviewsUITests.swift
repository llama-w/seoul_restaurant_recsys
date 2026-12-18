import XCTest

/// 내 리뷰 목록 (place-my-reviews.md "front" 앱 조건). 로그인 쪽은 서버(:9000)와 리뷰가 있는 사용자의 개발 토큰이 필요하다:
/// `TEST_RUNNER_TASTILE_TEST_TOKEN=<토큰>` 이 없으면 건너뛴다.
final class MyReviewsUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    private func element(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    /// 이전 실행의 로그인이 키체인에 남아 있을 수 있으니 로그아웃 상태에서 시작한다
    private func openMyInfoLoggedOut(_ app: XCUIApplication) {
        app.launch()
        skipOnboarding(app)
        app.tabBars.buttons["내 정보"].tap()
        let logout = element(app, "myinfo.logout")
        if logout.waitForExistence(timeout: 5) { logout.tap() }
    }

    /// 온보딩을 마치지 않은 사용자면 덮개가 탭 바를 가린다
    private func skipOnboarding(_ app: XCUIApplication) {
        let skip = app.buttons["건너뛰기"]
        if skip.waitForExistence(timeout: 5) { skip.tap() }
    }

    func testLoggedOutMyInfoHasNoReviewsRow() {
        let app = XCUIApplication()
        openMyInfoLoggedOut(app)
        XCTAssertTrue(element(app, "myinfo.login").waitForExistence(timeout: 10))
        XCTAssertFalse(element(app, "myinfo.reviews").exists)
    }

    func testLoggedInRowOpensListAndCardOpensDetail() throws {
        let token = ProcessInfo.processInfo.environment["TASTILE_TEST_TOKEN"] ?? ""
        try XCTSkipIf(token.isEmpty, "TEST_RUNNER_TASTILE_TEST_TOKEN 없음")
        let app = XCUIApplication()
        app.launchArguments += ["-ShowDeveloperSection", "YES"]
        openMyInfoLoggedOut(app)
        let field = element(app, "dev.token")
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        field.tap()
        field.typeText(token)
        element(app, "dev.saveToken").tap()
        skipOnboarding(app)
        let row = element(app, "myinfo.reviews")
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        row.tap()
        XCTAssertTrue(element(app, "reviews.list").waitForExistence(timeout: 10))
        let card = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'reviews.card.'")).firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 10))
        card.tap()
        XCTAssertTrue(element(app, "detail.name").waitForExistence(timeout: 10))
    }
}
