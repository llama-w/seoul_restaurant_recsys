import NMapsMap
@testable import TastileCore
import XCTest
@testable import Tastile

/// 요청한 카메라 이동과 고른 핀 보정 (spec/features/front-meok-levels-hero.md "즐겨찾기 가게를 누르면")
@MainActor
final class NaverMapViewTests: XCTestCase {
    func testSheetHeightChangeDoesNotCutOffARequestedMove() async throws {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        let map = NMFMapView(frame: CGRect(x: 0, y: 0, width: 390, height: 700))
        window.addSubview(map)
        window.isHidden = false
        defer { window.isHidden = true }
        await map.moveCamera(NMFCameraUpdate(scrollTo: NMGLatLng(lat: 37.5665, lng: 126.978), zoomTo: 15))
        let coordinator = NaverMapView.Coordinator()
        coordinator.attach(to: map)
        let place = PlaceSummary(id: 7, name: "성수 가게", category: "KOREAN", lat: 37.5446, lng: 127.056,
                                 reviewCount: 0, ratingAvg: nil)
        let request = MapModel.CameraRequest(id: 1, center: Coordinate(lat: place.lat, lng: place.lng), zoom: 16)

        // 펼친 시트(큰 가림)로 요청을 받고, 옮기는 도중에 시트가 접힌다
        let followed = coordinator.follow(request, on: map)
        coordinator.adjust(to: place, followed: followed, coveredTop: 150, coveredBottom: 480, on: map)
        try await Task.sleep(for: .milliseconds(80))
        coordinator.adjust(to: place, followed: false, coveredTop: 150, coveredBottom: 250, on: map)
        try await Task.sleep(for: .seconds(2))

        XCTAssertEqual(map.cameraPosition.zoom, 16, accuracy: 0.01)
        XCTAssertEqual(map.cameraPosition.target.lat, place.lat, accuracy: 0.0005)
        XCTAssertEqual(map.cameraPosition.target.lng, place.lng, accuracy: 0.0005)
    }
}
