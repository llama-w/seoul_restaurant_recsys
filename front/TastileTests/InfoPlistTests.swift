import XCTest
@testable import Tastile

/// 지도 탭을 되살린 앱 (spec/features/front-trip-look.md 4절): 위치 문구와 지도 키가 있고, 네이버 지도 앱을 물을 수 있다.
final class InfoPlistTests: XCTestCase {
    func testWhenInUseUsageDescriptionIsTheSpecText() {
        XCTAssertEqual(Bundle.main.object(forInfoDictionaryKey: "NSLocationWhenInUseUsageDescription") as? String,
                       "내 주변 맛집을 보여드리기 위해 위치를 사용해요")
    }

    func testAppCanAskWhetherNaverMapIsInstalled() {
        let schemes = Bundle.main.object(forInfoDictionaryKey: "LSApplicationQueriesSchemes") as? [String]
        XCTAssertEqual(schemes, ["nmap"])
    }

    func testNaverMapKeyEntryExists() {
        XCTAssertNotNil(Bundle.main.object(forInfoDictionaryKey: "NMFNcpKeyId"))
    }

    /// 앱은 밝은 화면으로 고정한다 (front-trip-look.md 2절, 2026-12-26 결정)
    func testAppIsLockedToLightAppearance() {
        XCTAssertEqual(Bundle.main.object(forInfoDictionaryKey: "UIUserInterfaceStyle") as? String, "Light")
    }
}
