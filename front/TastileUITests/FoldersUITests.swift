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

    private func launch(largeText: Bool = false, textSize: String = "UICTContentSizeCategoryXXXL") {
        app = XCUIApplication()
        app.launchEnvironment["TASTILE_API_BASE_URL"] = server.baseURL
        app.launchArguments = ["-ShowDeveloperSection", "YES"]
        if largeText {
            app.launchArguments += ["-UIPreferredContentSizeCategoryName", textSize]
        }
    }

    private func logIn(largeText: Bool = false, textSize: String = "UICTContentSizeCategoryXXXL") {
        launch(largeText: largeText, textSize: textSize)
        app.openRecordsLoggedOut()
        app.pasteDevToken("stub-token")
        app.skipOnboarding()
        app.openSaved()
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
        XCTAssertTrue(app.staticTexts["다른 사람이 닉네임과 함께 볼 수 있어요"].waitForExistence(timeout: 5))
        shot("folders-form-public")
        wait("folder.save").tap()
        XCTAssertTrue(app.staticTexts["🌏 공개"].waitForExistence(timeout: 10))
        app.navigationBars.buttons.firstMatch.tap()
        let published = wait("folders.card.1")
        XCTAssertTrue(published.label.contains("공개") && !published.label.contains("비공개"), published.label)

        published.tap()
        wait("folder.place.1").tap() // 지도에서 그 가게
        XCTAssertTrue(app.buttons["tab.map"].isSelected)
        XCTAssertTrue(wait("place.row.1").isSelected, "그 가게가 골라져 있다")
    }

    /// 폼에서 뒤로 가면 폼의 오류는 사라지고, 폴더를 만든 뒤 가게 넣기가 실패한 문구는 고르기 창에 남는다
    func testPickerKeepsTheMessageWhenOnlyPuttingThePlaceFailed() {
        logIn()
        app.buttons["tab.map"].tap()
        wait("bookmark.1").tap()
        wait("folderPicker.new").tap()

        server.failsFolderCreate = true
        var name = wait("folder.name")
        name.tap()
        name.typeText("부산 여행")
        wait("folder.save").tap()
        XCTAssertTrue(app.staticTexts["같은 이름의 리스트가 있어요"].waitForExistence(timeout: 10))
        app.navigationBars["새 리스트"].buttons.firstMatch.tap()
        _ = wait("folderPicker.new")
        XCTAssertFalse(app.staticTexts["같은 이름의 리스트가 있어요"].waitForExistence(timeout: 2))

        server.failsFolderCreate = false
        server.failsFolderPut = true
        wait("folderPicker.new").tap()
        name = wait("folder.name")
        name.tap()
        name.typeText("부산 여행")
        wait("folder.save").tap()
        XCTAssertFalse(wait("folderPicker.folder.1").isSelected)
        XCTAssertTrue(app.staticTexts["저장은 500곳까지 할 수 있어요"].waitForExistence(timeout: 5))
    }

    func testMapCardMenuSharesAndTheCardStillOpensTheDetail() {
        launch()
        app.disableHeroAnimation()
        app.launch()
        app.skipOnboarding()
        let menu = wait("place.menu.1")
        XCTAssertTrue(menu.isHittable)
        shot("map-card-menu")
        menu.tap()
        let share = app.buttons["공유"]
        XCTAssertTrue(share.waitForExistence(timeout: 5))
        XCTAssertFalse(app.element("detail.name").exists, "`…` 는 상세를 열지 않는다")
        share.tap()
        let sheet = app.otherElements["ActivityListView"]
        XCTAssertTrue(sheet.waitForExistence(timeout: 15), "공유 시트")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3)).tap()
        XCTAssertTrue(sheet.waitForNonExistence(timeout: 10), "공유 시트 닫힘")
        wait("place.row.1").tap()
        _ = wait("detail.name")
    }

    /// 맨 위에서는 상태 막대 자리까지 민트, 스크롤하면 띠가 남지 않는다
    func testScrolledRecordsLeaveNoMintBandUnderTheStatusBar() throws {
        logIn(largeText: true, textSize: "UICTContentSizeCategoryAccessibilityXXXL") // 주인공 영역이 다 지나갈 만큼 길게
        app.buttons["tab.records"].tap()
        _ = wait("folders.all")
        // `즐겨찾기` 칸을 누를 때 XCUITest가 화면을 내렸으므로 맨 위로 돌린다
        app.swipeDown()
        app.swipeDown()
        Thread.sleep(forTimeInterval: 1)
        XCTAssertTrue(try isMint(statusBarColor()), "맨 위")
        shot("records-top")
        // 조금만 스크롤: 상태 막대와 바로 아래 주인공 영역의 색이 이어진다
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.6))
        start.press(forDuration: 0.1, thenDragTo: start.withOffset(CGVector(dx: 0, dy: -90)),
                    withVelocity: .slow, thenHoldForDuration: 0.5)
        Thread.sleep(forTimeInterval: 1)
        shot("records-scrolled-a-little")
        let top = try XCTUnwrap(app.windows.firstMatch.frame.width)
        let above = try color(atPoint: CGPoint(x: 8, y: 55), width: top)
        let below = try color(atPoint: CGPoint(x: 8, y: 68), width: top)
        for (a, b) in zip(above, below) { XCTAssertLessThanOrEqual(abs(Int(a) - Int(b)), 4, "\(above) \(below)") }
        app.swipeUp()
        app.swipeUp()
        Thread.sleep(forTimeInterval: 1)
        shot("records-scrolled")
        XCTAssertFalse(try isMint(statusBarColor()), "주인공 영역이 다 지나간 뒤")
        app.swipeDown()
        app.swipeDown()
        app.swipeDown()
        Thread.sleep(forTimeInterval: 2)
        XCTAssertTrue(try isMint(statusBarColor()), "맨 위로 돌아온 뒤")
    }

    /// 화면 맨 위 왼쪽(시계 위)의 색
    private func statusBarColor() throws -> [UInt8] {
        let image = try XCTUnwrap(XCUIScreen.main.screenshot().image.cgImage)
        return try pixel(image, x: image.width / 25, y: 8)
    }

    /// 화면 좌표(pt)의 색
    private func color(atPoint point: CGPoint, width: CGFloat) throws -> [UInt8] {
        let image = try XCTUnwrap(XCUIScreen.main.screenshot().image.cgImage)
        let scale = CGFloat(image.width) / width
        return try pixel(image, x: Int(point.x * scale), y: Int(point.y * scale))
    }

    private func pixel(_ image: CGImage, x: Int, y: Int) throws -> [UInt8] {
        let corner = try XCTUnwrap(image.cropping(to: CGRect(x: x, y: y, width: 1, height: 1)))
        var pixel = [UInt8](repeating: 0, count: 4)
        let context = try XCTUnwrap(CGContext(data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                              space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(corner, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        return Array(pixel.prefix(3))
    }

    /// `heroTop`(DDF3EA)은 빨강보다 초록이 뚜렷이 크다. 크림 바탕은 그렇지 않다
    private func isMint(_ rgb: [UInt8]) -> Bool { Int(rgb[1]) - Int(rgb[0]) > 10 }

    /// 리스트 화면 제목은 리스트 이름이고, 누르면 이름을 바꾼다 (front-visit-diary.md 2-3)
    func testListTitleIsItsNameAndTappingItRenames() {
        logIn()
        XCTAssertTrue(app.staticTexts["📁 내 맛집 리스트"].waitForExistence(timeout: 10))
        saveIntoNewFolder(shots: "title")
        wait("folders.card.1").tap()
        let title = wait("folder.title")
        XCTAssertTrue(title.label.contains("부산 여행"), title.label)
        title.tap()
        let name = wait("folder.name")
        name.tap()
        name.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 10)) // `부산 여행`을 지운다
        name.typeText("을지로 노포")
        wait("folder.save").tap()
        XCTAssertTrue(app.element("folder.title").label.contains("을지로 노포"))
        XCTAssertFalse(app.staticTexts.containing(NSPredicate(format: "label CONTAINS '폴더'")).firstMatch.exists)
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
        app.buttons["리스트 지우기"].tap()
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
