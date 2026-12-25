import NMapsMap
import SwiftUI
import TastileCore

/// 일기장 지도 (front-visit-diary.md 2-2): 다녀온 가게마다 점 하나. 점 색은 최근 별점, 점을 누르면 `onSelect`.
/// 기기 위치는 쓰지 않는다. 처음 카메라는 `DiaryRules.camera`이고, 점이 바뀔 때만 다시 맞춘다.
struct DiaryMapView: UIViewRepresentable {
    let places: [VisitedPlace]
    let selectedId: Int?
    let onSelect: (Int) -> Void

    static func color(_ tone: DotTone) -> Color {
        switch tone {
        case .primary: DesignTokens.primary
        case .amber: DesignTokens.starAmber
        case .muted: DesignTokens.onSurfaceVariant
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> NMFMapView {
        let map = NMFMapView()
        map.isRotateGestureEnabled = false
        map.isTiltGestureEnabled = false
        return map
    }

    func updateUIView(_ map: NMFMapView, context: Context) {
        let coordinator = context.coordinator
        coordinator.onSelect = onSelect
        let ids = places.map(\.id)
        if ids != coordinator.drawnIds {
            coordinator.drawnIds = ids
            coordinator.markers.forEach { $0.mapView = nil }
            coordinator.markers = places.map { visited in
                let marker = NMFMarker(position: NMGLatLng(lat: visited.place.lat, lng: visited.place.lng))
                let tone = DiaryRules.dotTone(rating: visited.latest.rating)
                marker.iconImage = NMFOverlayImage(image: PinImage.diaryDot(Self.color(tone)), reuseIdentifier: "diary-\(tone)")
                marker.anchor = CGPoint(x: 0.5, y: 0.5)
                let id = visited.id
                marker.touchHandler = { [weak coordinator] _ in
                    coordinator?.onSelect(id)
                    return true
                }
                marker.mapView = map
                return marker
            }
            moveCamera(map)
        }
        for (marker, visited) in zip(coordinator.markers, places) {
            marker.zIndex = visited.id == selectedId ? 1 : 0
        }
    }

    private func moveCamera(_ map: NMFMapView) {
        switch DiaryRules.camera(for: places) {
        case .cityHall:
            let hall = NaverMapView.seoulCityHall
            map.moveCamera(NMFCameraUpdate(scrollTo: NMGLatLng(lat: hall.lat, lng: hall.lng), zoomTo: NaverMapView.startZoom))
        case .center(let point, let zoom):
            map.moveCamera(NMFCameraUpdate(scrollTo: NMGLatLng(lat: point.lat, lng: point.lng), zoomTo: zoom))
        case .fit(let b):
            let bounds = NMGLatLngBounds(southWest: NMGLatLng(lat: b.south, lng: b.west), northEast: NMGLatLng(lat: b.north, lng: b.east))
            map.moveCamera(NMFCameraUpdate(fit: bounds, padding: DesignTokens.Space.lg * 2))
        }
    }

    final class Coordinator {
        var drawnIds: [Int]?
        var markers: [NMFMarker] = []
        var onSelect: (Int) -> Void = { _ in }
    }
}
