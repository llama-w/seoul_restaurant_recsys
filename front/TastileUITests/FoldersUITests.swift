import XCTest

/// 즐겨찾기 폴더 (spec/features/place-bookmark-folders.md "앱"). 서버는 `StubServer` (compose 서버가 필요 없다).
final class FoldersUITests: XCTestCase {
    private var server: StubServer!
    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        server = try StubServer()
    }

    /// 가짜 토큰이 키체인에 남아 다른 테스트가 실서버로 보내지 않게 로그아웃한다
    override func tearDown() {
        app?.terminate()
        if app != nil { launch(); app.openRecordsLoggedOut(); app.terminate() }
        server.stop()
    }

    private func launch(largeText: Bool = false) {
        app = XCUIApplication()
        app.launchEnvironment["TASTILE_API_BASE_URL"] = server.baseURL
        app.launchArguments = ["-ShowDeveloperSection", "YES"]
        if largeText {
            app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryXXXL"]
        }
    }

    private func logIn(largeText: Bool = false) {
        launch(largeText: largeText)
        app.openRecordsLoggedOut()
        app.pasteDevToken("stub-token")
        app.skipOnboarding()
    }

    private func wait(_ id: String, line: UInt = #line) -> XCUIElement {
        let element = app.element(id)
        XCTAssertTrue(element.waitForExistence(timeout: 15), id, line: line)
        return element
    }

    private func shot(_ name: String) {
        Thread.sleep(forTimeInterval: 1) // 시트가 다 올라온 뒤에 찍는다
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    /// 지도에서 하트 → 폴더 고르기 창 → 새 폴더 (비공개)
    private func saveIntoNewFolder(shots: String) {
        app.buttons["tab.map"].tap()
        wait("bookmark.1").tap()
        _ = wait("folderPicker.sheet")
        wait("folderPicker.new").tap()
        let name = wait("folder.name")
        name.tap()
        name.typeText("부산 여행")
        XCTAssertEqual(wait("folder.visibility").value as? String, "0")
        XCTAssertTrue(app.staticTexts["나만 봐요"].exists)
        shot("\(shots)-form")
        wait("folder.save").tap()
        let row = wait("folderPicker.folder.1")
        XCTAssertTrue(row.isSelected)
        shot("\(shots)-picker")
        wait("folderPicker.close").tap()
        app.buttons["tab.records"].tap()
    }

    func testHeartToNewFolderThenShareAndPublish() {
        logIn()
        saveIntoNewFolder(shots: "folders")

        _ = wait("folders.all")
        let card = wait("folders.card.1")
        XCTAssertTrue(card.label.contains("맛집 1곳"), card.label)
        XCTAssertTrue(card.label.contains("비공개"), card.label)
        shot("folders-row")
        card.tap()
        _ = wait("folder.place.1")
        XCTAssertTrue(app.staticTexts["🔒 비공개"].exists)
        shot("folders-screen")

        wait("folder.share").tap()
        let sheet = app.otherElements["ActivityListView"]
        XCTAssertTrue(sheet.waitForExistence(timeout: 15), "공유 시트")
        shot("folders-share")
        // 공유 시트는 닫기 버튼이 없다: 바깥(위쪽)을 누른다
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3)).tap()
        XCTAssertTrue(sheet.waitForNonExistence(timeout: 10), "공유 시트 닫힘")

        wait("folder.menu").tap()
        app.buttons["이름 바꾸기"].tap()
        let toggle = wait("folder.visibility")
        toggle.switches.firstMatch.tap()
        XCTAssertTrue(app.staticTexts["곧 다른 사람도 볼 수 있어요"].waitForExistence(timeout: 5))
        wait("folder.save").tap()
        XCTAssertTrue(app.staticTexts["🌏 공개"].waitForExistence(timeout: 10))
        app.navigationBars.buttons.firstMatch.tap()
        let published = wait("folders.card.1")
        XCTAssertTrue(published.label.contains("공개") && !published.label.contains("비공개"), published.label)

        published.tap()
        wait("folder.place.1").tap() // 지도에서 그 가게
        XCTAssertTrue(app.buttons["tab.map"].isSelected)
    }

    func testSavedAllAndDetailShareAndDelete() {
        logIn()
        saveIntoNewFolder(shots: "delete")

        wait("folders.all").tap()
        wait("bookmarks.row.1").tap()
        app.buttons["tab.records"].tap()
        _ = wait("bookmarks.row.1")
        app.navigationBars.buttons.firstMatch.tap()

        wait("folders.card.1").tap()
        wait("folder.menu").tap()
        app.buttons["지우기"].tap()
        app.buttons["폴더 지우기"].tap()
        _ = wait("folders.all")
        XCTAssertFalse(app.element("folders.card.1").exists)

        app.buttons["tab.map"].tap()
        wait("place.row.1").tap()
        wait("detail.share").tap()
        XCTAssertTrue(app.otherElements["ActivityListView"].waitForExistence(timeout: 15))
    }

    func testLargeTextKeepsFolderScreensScrollable() {
        logIn(largeText: true)
        saveIntoNewFolder(shots: "xxxl")
        app.swipeUp()
        let card = wait("folders.card.1")
        XCTAssertTrue(card.isHittable)
        shot("xxxl-row")
        card.tap()
        XCTAssertTrue(wait("folder.place.1").isHittable)
        shot("xxxl-screen")
    }
}
