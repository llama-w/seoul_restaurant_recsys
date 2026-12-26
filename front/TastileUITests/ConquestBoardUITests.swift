import XCTest

/// 일기장 "나의 서울 정복" 판, 구 판(동 확대), 오픈소스 고지
/// (front-trip-look.md 인수 조건 11, 13, 15, front-conquest-dong.md 인수 조건 9~14). 서버는 `StubServer`.
final class ConquestBoardUITests: XCTestCase {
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
        XCTAssertTrue(element.waitForExistence(timeout: 15), id, line: line)
        return element
    }

    /// 중구 명동(을지로 국수 일기 2편) + 마포구 연남동 2곳(2번, 3번)
    private func seedTwoDistricts() {
        server.seededDiaries = true
        server.extraVisited = [
            StubServer.visitedPlace(id: 2, name: "연남 스시", lat: 37.5627, lng: 126.9236, count: 2, on: "2026-12-10"),
            StubServer.visitedPlace(id: 3, name: "연남 라멘", lat: 37.5630, lng: 126.9240, count: 1, on: "2026-12-12"),
        ]
    }

    func testBoardShowsAboveDiaries() {
        seedTwoDistricts()
        logIn()
        let board = wait("diary.board")
        XCTAssertTrue(board.staticTexts["정복 2/25구"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.element("diary.board.gu.마포구").exists)
        // 일기 목록은 화면에 들어올 때 만들어진다: 판 아래로 내려 첫 카드를 띄운다
        let firstCard = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'reviews.card.'")).firstMatch
        for _ in 0..<3 where !firstCard.exists { app.swipeUp() }
        XCTAssertTrue(firstCard.waitForExistence(timeout: 10))
        XCTAssertLessThan(board.frame.minY, firstCard.frame.minY)
    }

    /// 판 오른쪽 위에 지금 먹 등급을 작게 둔다 (front-trip-look.md 3절)
    func testBoardShowsTheLevelAtTopRight() {
        seedTwoDistricts()
        logIn()
        let board = wait("diary.board")
        let level = board.descendants(matching: .any).matching(identifier: "diary.board.level").firstMatch
        XCTAssertTrue(level.waitForExistence(timeout: 10))
        XCTAssertTrue(level.label.hasPrefix("Lv."), level.label)
        XCTAssertGreaterThan(level.frame.minX, board.frame.midX)
        XCTAssertLessThan(level.frame.maxY, app.element("diary.board.gu.마포구").frame.minY)
    }

    /// 다녀온 구를 누르면 시트가 아니라 구 판: 숫자 줄, `‹ 서울`, 동 경계 (인수 조건 9)
    func testTappingAGuShowsItsDongBoard() {
        seedTwoDistricts()
        logIn()
        wait("diary.board.gu.마포구").tap()
        XCTAssertEqual(wait("diary.board.gu.summary").label, "마포구 · 다녀온 곳 2곳 · 정복 1/16동")
        XCTAssertTrue(wait("diary.board.back").exists)
        XCTAssertTrue(wait("diary.board.dong.연남동").exists)
        XCTAssertFalse(app.element("diary.board.sheet").exists)
    }

    /// 동을 누르면 그 동의 가게 시트, 가게를 누르면 그 가게의 내 일기 (인수 조건 10)
    func testTappingADongOpensItsPlacesAndThenThatPlacesDiaries() {
        seedTwoDistricts()
        logIn()
        wait("diary.board.gu.마포구").tap()
        wait("diary.board.dong.연남동").tap()
        let sheet = wait("diary.board.sheet")
        XCTAssertTrue(sheet.staticTexts["연남동 · 2곳"].waitForExistence(timeout: 5))
        let rows = sheet.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'diary.board.place.'"))
        XCTAssertEqual(rows.count, 2)
        XCTAssertEqual(rows.element(boundBy: 0).identifier, "diary.board.place.3")
        sheet.swipeDown(velocity: .fast)
        XCTAssertTrue(sheet.waitForNonExistence(timeout: 5))
        wait("diary.board.back").tap()
        wait("diary.board.gu.중구").tap()
        wait("diary.board.dong.명동").tap()
        wait("diary.board.place.1").tap()
        XCTAssertTrue(app.navigationBars["을지로 국수"].waitForExistence(timeout: 10))
        XCTAssertTrue(wait("diary.writeAgain").exists)
    }

    /// `‹ 서울`로 돌아가고, 탭을 오가도 구 판은 남고, 앱을 다시 켜면 서울 판 (인수 조건 11, 12)
    func testBackGoesToSeoulAndTheGuBoardLastsUntilRelaunch() {
        seedTwoDistricts()
        logIn()
        wait("diary.board.gu.마포구").tap()
        wait("diary.board.back").tap()
        XCTAssertTrue(wait("diary.board").staticTexts["정복 2/25구"].waitForExistence(timeout: 5))
        wait("diary.board.gu.마포구").tap()
        _ = wait("diary.board.gu.summary")
        app.buttons["tab.lists"].tap()
        app.buttons["tab.records"].tap()
        XCTAssertTrue(wait("diary.board.gu.summary").exists)
        app.terminate()
        app.launch()
        app.buttons["tab.records"].tap()
        XCTAssertTrue(wait("diary.board").staticTexts["정복 2/25구"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.element("diary.board.gu.summary").exists)
    }

    func testNoBoardWithoutDiaries() {
        logIn()
        XCTAssertTrue(wait("reviews.empty").exists)
        XCTAssertFalse(app.element("diary.board").exists)
    }

    func testLicensesShowSeoulDataAndNaverMap() {
        logIn()
        wait("records.profile").tap()
        let row = wait("profile.licenses")
        if !row.isHittable { app.swipeUp() }
        row.tap()
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS 'southkorea/seoul-maps'")).firstMatch.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS 'NAVER Maps'")).firstMatch.exists)
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS 'vuski/admdongkor'")).firstMatch.exists)
        app.navigationBars.buttons.element(boundBy: 0).tap()
        wait("profile.close").tap()
    }
}
