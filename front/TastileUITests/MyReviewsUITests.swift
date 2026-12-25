import XCTest

/// 내 기록의 내 리뷰 (place-my-reviews.md, front-my-records.md). 로그인 쪽은 서버(:9000)와 리뷰가 있는 사용자의 개발 토큰이 필요하다:
/// `TEST_RUNNER_TASTILE_TEST_TOKEN=<토큰>` 이 없으면 건너뛴다.
final class MyReviewsUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    private func openRecordsLoggedIn() throws -> XCUIApplication {
        let token = ProcessInfo.processInfo.environment["TASTILE_TEST_TOKEN"] ?? ""
        try XCTSkipIf(token.isEmpty, "TEST_RUNNER_TASTILE_TEST_TOKEN 없음")
        let app = XCUIApplication()
        app.launchArguments = ["-ShowDeveloperSection", "YES"]
        app.openRecordsLoggedOut()
        app.pasteDevToken(token)
        app.skipOnboarding()
        return app
    }

    func testLoggedInRecordsShowTreeReviewsAndProfile() throws {
        let app = try openRecordsLoggedIn()
        XCTAssertTrue(app.element("records.tree").waitForExistence(timeout: 10))
        XCTAssertTrue(app.element("records.countLine").exists)
        XCTAssertTrue(app.element("reviews.list").waitForExistence(timeout: 10)) // 처음 칸은 `일기`
        let card = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'reviews.card.'")).firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 10))
        card.tap()
        app.element("diary.detail.place").tap() // 일기 보기 → 가게 상세
        XCTAssertTrue(app.element("detail.name").waitForExistence(timeout: 10))
        app.navigationBars.buttons.firstMatch.tap() // 상세 → 일기 보기
        app.navigationBars.buttons.firstMatch.tap() // 일기 보기 → 일기장
        app.element("records.profile").tap()
        XCTAssertTrue(app.element("myinfo.version").waitForExistence(timeout: 10))
    }

    func testTappingABookmarkSelectsItOnTheMap() throws {
        let app = try openRecordsLoggedIn()
        app.openSaved()
        app.element("folders.all").tap()
        let row = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'bookmarks.row.'")).firstMatch
        try XCTSkipIf(!row.waitForExistence(timeout: 10), "즐겨찾기가 없는 사용자")
        let name = row.label.components(separatedBy: ",")[0]
        row.tap()
        XCTAssertTrue(app.buttons["tab.map"].isSelected)
        let selected = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'place.row.' AND selected == true"))
            .firstMatch
        XCTAssertTrue(selected.waitForExistence(timeout: 10))
        XCTAssertTrue(selected.label.contains(name), selected.label)
    }

    /// 프로필 동그라미는 주인공 영역 위에 있다: 위로 밀면 함께 올라가 폴더 카드를 가리지 않는다
    func testProfileButtonScrollsAwayWithTheHero() throws {
        let app = try openRecordsLoggedIn()
        let hero = app.element("records.hero")
        let profile = app.element("records.profile")
        XCTAssertTrue(app.element("records.tree").waitForExistence(timeout: 10))
        let heroTop = hero.frame.minY
        let profileTop = profile.frame.minY
        app.swipeUp()
        let heroMoved = heroTop - hero.frame.minY
        try XCTSkipIf(heroMoved < 20, "즐겨찾기가 적어 스크롤되지 않는 사용자")
        XCTAssertEqual(profileTop - profile.frame.minY, heroMoved, accuracy: 2)
    }
}
