import XCTest

/// `내 기록` 탭 (spec/features/front-meok-levels-hero.md). 로그인 쪽은 서버(:9000)와 리뷰가 있는 사용자의 개발 토큰이 필요하다
/// (`MyReviewsUITests`).
final class RecordsUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    /// 탭 3개: 맛집 리스트 · 지도 · 일기장 (front-trip-look.md 4절)
    func testThereAreThreeTabs() {
        let app = XCUIApplication()
        app.disableHeroAnimation()
        app.launch()
        app.skipOnboarding()
        XCTAssertTrue(app.buttons["tab.lists"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["tab.map"].exists)
        XCTAssertTrue(app.buttons["tab.records"].exists)
        XCTAssertFalse(app.buttons["tab.bookmarks"].exists)
        XCTAssertFalse(app.buttons["tab.me"].exists)
    }

    func testLoggedOutShowsGuestCardAndProfileOpensLogin() {
        let app = XCUIApplication()
        app.openRecordsLoggedOut()
        XCTAssertTrue(app.element("records.guest").waitForExistence(timeout: 10))
        XCTAssertTrue(app.element("records.hero").exists)
        XCTAssertFalse(app.element("records.tree").exists)
        app.element("records.profile").tap()
        XCTAssertTrue(app.element("login.kakao").waitForExistence(timeout: 10))
    }
}
