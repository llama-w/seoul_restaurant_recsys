import XCTest

/// 공개 맛집 리스트 (spec/features/place-public-lists.md "앱"). 서버는 `StubServer`.
final class PublicListsUITests: XCTestCase {
    private var server: StubServer!
    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        server = try StubServer()
    }

    override func tearDown() {
        app?.terminate()
        if app != nil { launch(); app.openRecordsLoggedOut(); app.terminate() }
        server.stop()
    }

    private func launch(textSize: String? = nil) {
        app = XCUIApplication()
        app.launchEnvironment["TASTILE_API_BASE_URL"] = server.baseURL
        app.launchArguments = ["-ShowDeveloperSection", "YES"]
        if let textSize { app.launchArguments += ["-UIPreferredContentSizeCategoryName", textSize] }
    }

    private func openLists(loggedIn: Bool, textSize: String? = nil) {
        launch(textSize: textSize)
        app.openRecordsLoggedOut()
        if loggedIn {
            app.pasteDevToken("stub-token")
            app.skipOnboarding()
        }
        app.buttons["tab.lists"].tap()
    }

    private func wait(_ id: String, line: UInt = #line) -> XCUIElement {
        let element = app.element(id)
        XCTAssertTrue(element.waitForExistence(timeout: 15), id, line: line)
        return element
    }

    private func waitLabel(_ element: XCUIElement, contains text: String, line: UInt = #line) {
        let done = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label CONTAINS %@", text), object: element)
        XCTAssertEqual(XCTWaiter.wait(for: [done], timeout: 10), .completed, element.label, line: line)
    }

    private func shot(_ name: String) {
        Thread.sleep(forTimeInterval: 1)
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    func testGuestBrowsesAndLikingGoesToLogin() {
        server.seededLists = 25
        openLists(loggedIn: false)
        let card = wait("lists.card.101")
        XCTAssertTrue(card.label.contains("맛집러") && card.label.contains("맛집 1곳"), card.label)
        shot("lists-browse")
        for _ in 0..<12 where !app.element("lists.card.125").exists { app.swipeUp() }
        XCTAssertTrue(app.element("lists.card.125").waitForExistence(timeout: 10), "다음 쪽")
        for _ in 0..<12 where !app.element("lists.card.101").isHittable { app.swipeDown() }
        wait("lists.card.101").tap()
        wait("publicList.like").tap()
        _ = wait("login.kakao")
    }

    func testLikeChangesAtOnceAndGoesBackWhenItFails() {
        server.seededLists = 2
        openLists(loggedIn: true)
        wait("lists.card.101").tap()
        let like = wait("publicList.like")
        XCTAssertTrue(like.label.contains("12"), like.label)
        shot("lists-detail")
        like.tap()
        waitLabel(like, contains: "13")
        XCTAssertTrue(like.isSelected)

        server.failsLike = true
        like.tap()
        XCTAssertTrue(app.staticTexts["좋아요를 저장하지 못했어요"].waitForExistence(timeout: 10))
        waitLabel(like, contains: "13")
        XCTAssertTrue(like.isSelected, "실패하면 되돌아간다")

        app.navigationBars.buttons.firstMatch.tap()
        waitLabel(wait("lists.card.101"), contains: "좋아요 13")
    }

    func testNicknameToProfileToListToPlaceOnTheMap() {
        server.seededLists = 2
        openLists(loggedIn: false)
        wait("lists.card.101").tap()
        wait("publicList.owner").tap()
        XCTAssertEqual(wait("profilePublic.title").label, "맛집러님의 맛집")
        XCTAssertTrue(app.staticTexts["⭐ 모두의 미식가"].exists)
        XCTAssertTrue(app.staticTexts["🏆 이번 주 TOP 10"].exists)
        shot("lists-profile")
        wait("lists.card.102").tap()
        wait("publicList.place.1").tap()
        XCTAssertTrue(app.buttons["tab.map"].isSelected)
        XCTAssertTrue(wait("place.row.1").isSelected, "그 가게가 골라져 있다")
    }

    /// 빈 화면 → 내 폴더 → 공개 폴더를 만들면 둘러보기에 보이고, 내 리스트에는 좋아요 버튼과 신고가 없다
    func testEmptyStateLeadsToFoldersAndAPublishedFolderShowsUp() {
        openLists(loggedIn: true)
        _ = wait("lists.empty")
        shot("lists-empty")
        wait("lists.showFolders").tap()
        XCTAssertTrue(app.buttons["tab.records"].isSelected)
        _ = wait("folders.all")

        app.buttons["tab.map"].tap()
        wait("bookmark.1").tap()
        wait("folderPicker.new").tap()
        let name = wait("folder.name")
        name.tap()
        name.typeText("부산 여행")
        wait("folder.visibility").switches.firstMatch.tap()
        wait("folder.save").tap()
        _ = wait("folderPicker.folder.1")
        wait("folderPicker.close").tap()

        app.buttons["tab.lists"].tap()
        wait("lists.card.1").tap()
        XCTAssertTrue(wait("publicList.likeCount").label.contains("♥ 0"))
        XCTAssertFalse(app.element("publicList.like").exists)
        XCTAssertFalse(app.element("publicList.menu").exists)
        _ = wait("publicList.share")
    }

    func testReportAsksThenSaysItWasReceived() {
        server.seededLists = 1
        openLists(loggedIn: true)
        wait("lists.card.101").tap()
        wait("publicList.menu").tap()
        app.buttons["신고하기"].tap()
        app.buttons["신고"].tap()
        XCTAssertEqual(wait("publicList.notice").label, "신고했어요")
    }

    func testLargeTextKeepsBrowsingUsable() {
        server.seededLists = 2
        openLists(loggedIn: false, textSize: "UICTContentSizeCategoryAccessibilityL")
        let card = wait("lists.card.101")
        XCTAssertTrue(card.isHittable)
        for tab in ["tab.map", "tab.lists", "tab.records"] { XCTAssertTrue(app.buttons[tab].isHittable, tab) }
        shot("lists-large-text")
        card.tap()
        XCTAssertTrue(wait("publicList.owner").isHittable)
        shot("lists-large-text-detail")
    }
}
