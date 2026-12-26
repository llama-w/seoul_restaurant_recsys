import XCTest

/// 일기장 (spec/features/front-visit-diary.md 인수 조건 「front (UI 테스트)」). 서버는 `StubServer`.
final class DiaryUITests: XCTestCase {
    private var server: StubServer!
    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        server = try StubServer()
    }

    /// 가짜 토큰이 키체인에 남지 않게 로그아웃한다
    override func tearDown() {
        app?.terminate()
        if app != nil { launch(); app.openRecordsLoggedOut(); app.terminate() }
        server.stop()
    }

    private func launch() {
        app = XCUIApplication()
        app.launchEnvironment["TASTILE_API_BASE_URL"] = server.baseURL
        app.launchArguments = ["-ShowDeveloperSection", "YES"]
    }

    private func logIn() {
        launch()
        app.openRecordsLoggedOut()
        app.pasteDevToken("stub-token")
        app.skipOnboarding()
    }

    private func wait(_ id: String, line: UInt = #line) -> XCUIElement {
        let element = app.element(id)
        // 일기 카드는 서울 정복판 아래에 있고 화면에 들어올 때 만들어진다: 없으면 내려 본다
        if id.hasPrefix("reviews.card."), !element.waitForExistence(timeout: 8) {
            for _ in 0..<3 where !element.exists { app.swipeUp() }
        }
        XCTAssertTrue(element.waitForExistence(timeout: 15), id, line: line)
        return element
    }

    private func firstCard(line: UInt = #line) -> XCUIElement {
        let card = cards.firstMatch
        if !card.waitForExistence(timeout: 8) {
            for _ in 0..<3 where !card.exists { app.swipeUp() }
        }
        XCTAssertTrue(card.waitForExistence(timeout: 10), line: line)
        return card
    }

    private var cards: XCUIElementQuery {
        app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'reviews.card.'"))
    }

    /// 맛집 리스트 탭의 추천 카드로 가게 1의 상세를 연다
    private func openPlaceDetail() {
        app.buttons["tab.lists"].tap()
        wait("lists.recommend.1").tap()
        _ = wait("detail.name")
    }

    private func writeDiary() {
        let write = wait("detail.writeReview")
        write.tap()
        let submit = wait("review.submit")
        if !submit.isHittable { app.swipeUp() }
        submit.tap()
        _ = wait("lists.area") // 저장하면 맛집 리스트 첫 화면으로 돌아온다
    }

    func testTabIsDiaryBookWithTwoSegments() {
        logIn()
        XCTAssertTrue(app.buttons["tab.records"].label.contains("일기장"))
        for name in ["일기", "즐겨찾기"] {
            XCTAssertTrue(app.segmentedControls.buttons[name].waitForExistence(timeout: 10), name)
        }
        XCTAssertFalse(app.segmentedControls.buttons["지도"].exists)
    }

    /// 일기장 `+ 일기 쓰기` → 가게 검색(가게 결과만) → 고르면 바로 일기 쓰기 → 저장하면 일기 목록에 카드
    func testWriteFromDiaryBook() {
        logIn()
        _ = wait("reviews.empty")
        wait("records.write").tap()
        app.typeText("을지로")
        let result = app.buttons.matching(NSPredicate(format: "label CONTAINS '을지로 국수'")).firstMatch
        XCTAssertTrue(result.waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons.matching(NSPredicate(format: "label CONTAINS '을지로역'")).firstMatch.exists)
        result.tap()
        let submit = wait("review.submit")
        if !submit.isHittable { app.swipeUp() }
        submit.tap()
        XCTAssertTrue(app.buttons["tab.records"].isSelected)
        XCTAssertTrue(wait("reviews.card.1").exists)
    }

    func testSavingWithAnotherDayPutsTheCardUnderThatDay() {
        logIn()
        openPlaceDetail()
        wait("detail.writeReview").tap()
        wait("diary.date").tap()
        let day = app.buttons.matching(NSPredicate(format: "label CONTAINS '12월 1일'")).firstMatch
        XCTAssertTrue(day.waitForExistence(timeout: 10))
        day.tap()
        // 달력 닫기: 팝업 닫기 영역은 화면 전체다. 가운데는 달력이 가리므로 아래쪽을 누른다
        let dismiss = app.buttons["PopoverDismissRegion"]
        XCTAssertTrue(dismiss.waitForExistence(timeout: 5))
        dismiss.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.85)).tap()
        let submit = wait("review.submit")
        if !submit.isHittable { app.swipeUp() }
        submit.tap()
        app.buttons["tab.records"].tap()
        _ = firstCard()
        XCTAssertEqual(wait("reviews.date.1").label, "12.01 (화)")
        XCTAssertTrue(app.element("reviews.month.2026년 12월").exists)
    }

    func testDeletingFromTheDiaryViewRemovesTheCard() {
        server.seededDiaries = true
        logIn()
        wait("reviews.card.1").tap()
        wait("diary.menu").tap()
        wait("diary.delete").tap()
        // 메뉴가 닫히면 남는 `지우기`는 확인 창의 것이다
        let confirm = app.buttons.matching(NSPredicate(format: "label == '지우기' AND identifier != 'diary.delete'")).firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 10))
        confirm.tap()
        XCTAssertTrue(wait("reviews.card.2").exists)
        XCTAssertFalse(app.element("reviews.card.1").exists)
    }

    func testPlaceDetailShowsMyDiaryCount() {
        server.seededDiaries = true
        logIn()
        openPlaceDetail()
        XCTAssertTrue(wait("detail.myDiaries").label.contains("내 일기 2편"))
    }

    func testPlaceDetailHidesMyDiaryCountWithoutDiaries() {
        logIn()
        openPlaceDetail()
        XCTAssertFalse(app.element("detail.myDiaries").waitForExistence(timeout: 3))
    }

    func testWritingTwiceForTheSamePlaceWorks() {
        logIn()
        openPlaceDetail()
        writeDiary()
        openPlaceDetail()
        writeDiary()
        XCTAssertFalse(app.element("review.message").exists)
        app.buttons["tab.records"].tap()
        XCTAssertTrue(wait("reviews.card.2").exists)
        XCTAssertTrue(app.element("reviews.card.1").exists)
    }
}
