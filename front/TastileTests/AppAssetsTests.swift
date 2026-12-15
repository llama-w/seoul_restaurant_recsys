import UIKit
import XCTest
@testable import Tastile

/// 로그인 화면 로고와 앱 아이콘이 같은 Tastile 아이콘(Assets.xcassets)에서 온다.
final class AppAssetsTests: XCTestCase {
    func testLogoImageIsInTheAppBundle() {
        XCTAssertNotNil(UIImage(named: LoginScreen.logoImageName, in: .main, with: nil))
    }

    func testAppIconIsTheAssetCatalogIcon() throws {
        let icons = try XCTUnwrap(Bundle.main.object(forInfoDictionaryKey: "CFBundleIcons") as? [String: Any])
        let primary = try XCTUnwrap(icons["CFBundlePrimaryIcon"] as? [String: Any])
        XCTAssertEqual(primary["CFBundleIconName"] as? String, "AppIcon")
    }
}
