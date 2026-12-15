import XCTest
@testable import Tastile

/// 앱을 켤 때 위치 권한을 묻는 문구 (spec/features/place-location-search.md "내 위치").
final class LocationUsageTests: XCTestCase {
    func testWhenInUseUsageDescriptionIsTheSpecText() {
        XCTAssertEqual(Bundle.main.object(forInfoDictionaryKey: "NSLocationWhenInUseUsageDescription") as? String,
                       "내 주변 맛집을 보여드리기 위해 위치를 사용해요")
    }
}
