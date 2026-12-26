import XCTest

/// 상세의 메뉴 카드 (spec/features/place-menus.md). 서버는 `StubServer` (메뉴 11개, 가격 9000원).
final class PlaceMenuUITests: XCTestCase {
    private var server: StubServer!

    override func setUpWithError() throws {
        continueAfterFailure = false
        server = try StubServer()
    }

    override func tearDown() { server.stop() }

    func testMenuCardShowsTenThenAllWithSourceAndNoPrice() {
        let app = XCUIApplication()
        app.launchEnvironment["TASTILE_API_BASE_URL"] = server.baseURL
        app.disableHeroAnimation()
        app.launch()
        let card = app.element("lists.recommend.1")
        XCTAssertTrue(card.waitForExistence(timeout: 20))
        card.tap()

        let more = app.element("detail.menu.more")
        XCTAssertTrue(more.waitForExistence(timeout: 10))
        XCTAssertEqual(more.label, "메뉴 11개 모두 보기")
        let items = app.staticTexts.matching(identifier: "detail.menu.item")
        XCTAssertEqual(items.count, 10)
        XCTAssertEqual(app.element("detail.menu.footnote").label, "2022년 자료라 지금과 다를 수 있어요 · 서울관광재단")
        XCTAssertFalse(app.staticTexts.containing(NSPredicate(format: "label CONTAINS '9000' OR label CONTAINS '9,000'")).firstMatch.exists)

        // 떠 있는 `평점 남기기` 버튼에 가리면 올려서 누른다
        if !more.isHittable { app.swipeUp() }
        more.tap()
        XCTAssertEqual(items.count, 11)
        XCTAssertFalse(more.exists)
    }
}
