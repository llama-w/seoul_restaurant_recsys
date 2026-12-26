import XCTest

extension XCUIApplication {
    func element(_ id: String) -> XCUIElement {
        descendants(matching: .any).matching(identifier: id).firstMatch
    }

    /// 떠다니는 그림이 계속 움직이면 앱이 조용해지기를 오래 기다린다
    func disableHeroAnimation() {
        if !launchArguments.contains("-DisableHeroAnimation") { launchArguments += ["-DisableHeroAnimation", "YES"] }
    }

    /// 온보딩을 마치지 않은 사용자면 덮개가 탭 바를 가린다
    func skipOnboarding() {
        let skip = buttons["건너뛰기"]
        if skip.waitForExistence(timeout: 5) { skip.tap() }
    }

    /// 이전 실행의 로그인이 키체인에 남아 있을 수 있으니 로그아웃 상태의 `내 기록`에서 시작한다
    func openRecordsLoggedOut() {
        disableHeroAnimation()
        launch()
        skipOnboarding()
        buttons["tab.records"].tap()
        // 로그인 전에는 안내 카드가 바로 보인다
        if element("records.guest").waitForExistence(timeout: 5) { return }
        element("records.profile").tap()
        let logout = element("myinfo.logout")
        if logout.waitForExistence(timeout: 5) { logout.tap() } // 로그아웃하면 프로필 시트가 닫힌다
    }
}

extension XCUIApplication {
    /// 일기장의 `즐겨찾기` 칸 (폴더와 즐겨찾기)
    func openSaved() {
        let saved = segmentedControls.buttons["즐겨찾기"]
        if saved.waitForExistence(timeout: 10) { saved.tap() }
    }

    /// `-ShowDeveloperSection YES` 로 띄운 앱(로그인 전에도 프로필이 열린다)에서 개발 토큰을 붙여넣고 프로필을 닫는다
    func pasteDevToken(_ token: String) {
        element("records.profile").tap()
        let field = element("dev.token")
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        field.tap()
        field.typeText(token)
        element("dev.saveToken").tap()
        element("profile.close").tap()
    }
}
