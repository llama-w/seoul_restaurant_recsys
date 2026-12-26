import XCTest
@testable import Tastile

/// 지도 없는 앱 (spec/features/front-list-first.md): 위치 권한을 묻지 않고, 네이버 지도 앱이 있는지 물을 수 있다.
final class InfoPlistTests: XCTestCase {
    func testAppDoesNotAskForLocation() {
        XCTAssertNil(Bundle.main.object(forInfoDictionaryKey: "NSLocationWhenInUseUsageDescription"))
    }

    func testAppCanAskWhetherNaverMapIsInstalled() {
        let schemes = Bundle.main.object(forInfoDictionaryKey: "LSApplicationQueriesSchemes") as? [String]
        XCTAssertEqual(schemes, ["nmap"])
    }

    func testNaverMapKeyIsGone() {
        XCTAssertNil(Bundle.main.object(forInfoDictionaryKey: "NMFNcpKeyId"))
    }
}
