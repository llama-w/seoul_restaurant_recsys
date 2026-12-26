import XCTest

/// 지도 없는 맛집 리스트 탭 (spec/features/front-list-first.md). 서버는 `StubServer`.
final class ListsHomeUITests: XCTestCase {
    private var server: StubServer!
    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        server = try StubServer()
        app = XCUIApplication()
        app.launchEnvironment["TASTILE_API_BASE_URL"] = server.baseURL
        app.disableHeroAnimation()
        app.launch()
        app.skipOnboarding()
        resetArea()
    }

    /// 고른 동네는 앱을 다시 켜도 남는다: 앞 테스트가 고른 동네를 `서울 전체`로 되돌린다
    private func resetArea() {
        let area = app.element("lists.area")
        XCTAssertTrue(area.waitForExistence(timeout: 15))
        guard !area.label.contains("서울 전체") else { return }
        area.tap()
        app.buttons["area.서울 전체"].tap()
        expectation(for: NSPredicate(format: "label CONTAINS '📍 서울 전체'"), evaluatedWith: area)
        waitForExpectations(timeout: 10)
    }

    override func tearDown() {
        app?.terminate()
        server.stop()
    }

    private func wait(_ id: String, line: UInt = #line) -> XCUIElement {
        let element = app.element(id)
        XCTAssertTrue(element.waitForExistence(timeout: 15), id, line: line)
        return element
    }

    /// 탭 3개: 맛집 리스트(처음) · 지도 · 일기장 (front-trip-look.md 인수 조건 9)
    func testThreeTabsAndStartsOnLists() {
        let lists = app.buttons["tab.lists"]
        XCTAssertTrue(lists.waitForExistence(timeout: 10))
        XCTAssertTrue(lists.isSelected)
        let map = app.buttons["tab.map"], records = app.buttons["tab.records"]
        XCTAssertTrue(map.exists)
        XCTAssertTrue(records.exists)
        XCTAssertLessThan(lists.frame.minX, map.frame.minX)
        XCTAssertLessThan(map.frame.minX, records.frame.minX)
    }

    func testListsHomeOrder() {
        server.seededLists = 1
        app.terminate()
        app.launch()
        let search = wait("lists.search")
        let area = wait("lists.area")
        let card = wait("lists.recommend.1")
        let list = wait("lists.card.101")
        XCTAssertTrue(area.label.contains("📍 서울 전체"), area.label)
        XCTAssertLessThan(search.frame.minY, area.frame.minY)
        XCTAssertLessThan(area.frame.minY, card.frame.minY)
        XCTAssertLessThan(card.frame.minY, list.frame.minY)
    }

    func testPickingMapoChangesTheChip() {
        wait("lists.area").tap()
        let mapo = app.buttons["area.마포구"]
        for _ in 0..<4 where !(mapo.exists && mapo.isHittable) { app.swipeUp() }
        XCTAssertTrue(mapo.isHittable)
        mapo.tap()
        let area = app.element("lists.area")
        let changed = NSPredicate(format: "label CONTAINS '📍 마포구'")
        expectation(for: changed, evaluatedWith: area)
        waitForExpectations(timeout: 10)
        let bbox = NSPredicate { _, _ in self.server.lastRecommendQuery?.contains("bbox=126.8885") == true }
        expectation(for: bbox, evaluatedWith: nil)
        waitForExpectations(timeout: 10)
    }

    func testRecommendCardOpensDetailWithMapButton() {
        wait("lists.recommend.1").tap()
        XCTAssertEqual(wait("detail.name").label, "을지로 국수")
        XCTAssertTrue(wait("detail.openMap").exists)
        XCTAssertFalse(app.element("detail.preview").exists)
        XCTAssertTrue(app.buttons["tab.lists"].isSelected)
    }

    func testSearchingAStationMakesItTheArea() {
        wait("lists.search").tap()
        app.typeText("을지로")
        let station = app.buttons.matching(NSPredicate(format: "label CONTAINS '을지로역'")).firstMatch
        XCTAssertTrue(station.waitForExistence(timeout: 10))
        station.tap()
        let area = wait("lists.area")
        expectation(for: NSPredicate(format: "label CONTAINS '📍 을지로역 근처'"), evaluatedWith: area)
        waitForExpectations(timeout: 10)
    }

    /// 추천 카드마다 업종 색 타일 (front-trip-look.md 인수 조건 14)
    func testRecommendCardsHaveTiles() {
        let card = app.element("lists.recommend.1")
        XCTAssertTrue(card.waitForExistence(timeout: 15))
        // 카드는 읽기 프로그램에 한 요소로 묶이므로 타일의 업종 이름이 카드 이름에 들어간다
        XCTAssertTrue(card.label.contains("한식"), card.label)
    }
}
