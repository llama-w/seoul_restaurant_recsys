import XCTest

/// 지도 홈 레이아웃 (front-map-home-redesign.md). 서버 데이터가 필요한 첫 카드 테스트는 compose 서버(:9000)가 떠 있어야 한다.
final class MapHomeUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    private func launch(offline: Bool = false) -> XCUIApplication {
        let app = XCUIApplication()
        if offline { app.launchEnvironment["TASTILE_API_BASE_URL"] = "http://127.0.0.1:1" }
        app.disableHeroAnimation()
        app.launch()
        return app
    }

    /// 온보딩 덮개가 떠 있으면 건너뛴다 (로그인하지 않으면 뜨지 않는다)
    private func element(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    func testSearchAndSortShareOneRowAndTheTasteChipIsGone() {
        let app = launch()
        let search = element(app, "map.search"), taste = element(app, "map.sort.taste"), popular = element(app, "map.sort.popular")
        XCTAssertTrue(search.waitForExistence(timeout: 10))
        XCTAssertTrue(taste.exists && popular.exists)
        XCTAssertLessThanOrEqual(abs(search.frame.midY - taste.frame.midY), 4)
        XCTAssertLessThanOrEqual(abs(search.frame.midY - popular.frame.midY), 4)
        XCTAssertFalse(element(app, "map.chip.taste").exists)
    }

    func testCategoryRowEndsWithin110ptOfTheSafeAreaTop() {
        let app = launch()
        let search = element(app, "map.search")
        XCTAssertTrue(search.waitForExistence(timeout: 10))
        let all = app.buttons["전체 업종"]
        XCTAssertTrue(all.waitForExistence(timeout: 5))
        // 검색 카드는 안전 영역 아래 8pt(Space.sm)에서 시작한다. 카드 높이 48이라 위 끝은 midY - 24
        let safeTop = search.frame.midY - 24 - 8
        XCTAssertLessThanOrEqual(all.frame.maxY - safeTop, 110)
    }

    func testAlertPillSitsAboveTheSheetAndBelowTheCategoryRowWhenTheServerIsDown() {
        let app = launch(offline: true)
        let alert = element(app, "map.alert")
        XCTAssertTrue(alert.waitForExistence(timeout: 15))
        let sheet = element(app, "map.sheet")
        XCTAssertTrue(sheet.exists)
        XCTAssertLessThanOrEqual(alert.frame.maxY, sheet.frame.minY)
        XCTAssertGreaterThan(alert.frame.minY, app.buttons["전체 업종"].frame.maxY)
    }

    func testTappingTheFirstCardOpensTheDetail() {
        let app = launch()
        let card = element(app, "place.row.1")
        XCTAssertTrue(card.waitForExistence(timeout: 20), "서버(:9000)가 떠 있어야 한다")
        card.tap()
        XCTAssertTrue(element(app, "detail.name").waitForExistence(timeout: 10))
    }

    /// 직접 그린 탭 막대가 상세의 `평점 남기기`를 가리지 않는다. 비로그인이라 누르면 로그인 화면이 열릴 뿐이다
    func testWriteReviewButtonSitsAboveTheTabBar() {
        let app = XCUIApplication()
        app.openRecordsLoggedOut()
        app.buttons["tab.map"].tap()
        let card = element(app, "place.row.1")
        XCTAssertTrue(card.waitForExistence(timeout: 20), "서버(:9000)가 떠 있어야 한다")
        card.tap()
        let write = element(app, "detail.writeReview")
        XCTAssertTrue(write.waitForExistence(timeout: 10))
        XCTAssertLessThanOrEqual(write.frame.maxY, app.buttons["tab.map"].frame.minY)
        write.tap()
        XCTAssertTrue(element(app, "login.kakao").waitForExistence(timeout: 10))
    }
}
