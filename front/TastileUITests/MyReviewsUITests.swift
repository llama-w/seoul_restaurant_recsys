import XCTest

/// 내 기록의 내 리뷰 (place-my-reviews.md, front-my-records.md). 로그인 쪽은 서버(:9000)와 리뷰가 있는 사용자의 개발 토큰이 필요하다:
/// `TEST_RUNNER_TASTILE_TEST_TOKEN=<토큰>` 이 없으면 건너뛴다.
final class MyReviewsUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    func testLoggedInRecordsShowTreeReviewsAndProfile() throws {
        let token = ProcessInfo.processInfo.environment["TASTILE_TEST_TOKEN"] ?? ""
        try XCTSkipIf(token.isEmpty, "TEST_RUNNER_TASTILE_TEST_TOKEN 없음")
        let app = XCUIApplication()
        app.launchArguments = ["-ShowDeveloperSection", "YES"]
        app.openRecordsLoggedOut()
        app.pasteDevToken(token)
        app.skipOnboarding()
        XCTAssertTrue(app.element("records.tree").waitForExistence(timeout: 10))
        XCTAssertTrue(app.element("records.segment.bookmarks").exists)
        app.element("records.segment.reviews").tap()
        XCTAssertTrue(app.element("reviews.list").waitForExistence(timeout: 10))
        let card = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'reviews.card.'")).firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 10))
        card.tap()
        XCTAssertTrue(app.element("detail.name").waitForExistence(timeout: 10))
        app.navigationBars.buttons.firstMatch.tap()
        app.element("records.profile").tap()
        XCTAssertTrue(app.element("myinfo.version").waitForExistence(timeout: 10))
    }
}
