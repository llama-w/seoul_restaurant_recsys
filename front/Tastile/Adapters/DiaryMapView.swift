import NMapsMap
import SwiftUI
import TastileCore

/// 일기장 지도 (front-visit-diary.md 2-2): 다녀온 가게마다 점 하나. 점 색은 최근 별점, 점을 누르면 `onSelect`.
/// 기기 위치는 쓰지 않는다. 처음 카메라는 `DiaryRules.camera`이고, 점이 바뀔 때만 다시 맞춘다.
/// 지도 크기가 0일 때 범위 맞추기를 하면 엉뚱한 곳을 보여 준다. 그래서 크기가 생긴 뒤에 맞춘다.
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
        let map = SizedMapView()
        let coordinator = context.coordinator
        map.onLayout = { [weak coordinator] view in coordinator?.applyPendingCamera(view) }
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
            context.coordinator.pendingCamera = DiaryRules.camera(for: places)
            context.coordinator.applyPendingCamera(map)
        }
        for (marker, visited) in zip(coordinator.markers, places) {
            marker.zIndex = visited.id == selectedId ? 1 : 0
        }
    }

    final class Coordinator {
        var drawnIds: [Int]?
        var markers: [NMFMarker] = []
        var onSelect: (Int) -> Void = { _ in }
        /// 아직 지도에 옮기지 못한 카메라 (지도 크기가 0이면 기다린다)
        var pendingCamera: DiaryCamera?

        func applyPendingCamera(_ map: NMFMapView) {
            guard let camera = pendingCamera, map.bounds.width > 0, map.bounds.height > 0 else { return }
            pendingCamera = nil
            switch camera {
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
    }

    /// 크기가 정해질 때마다 알려 주는 지도
    final class SizedMapView: NMFMapView {
        var onLayout: ((NMFMapView) -> Void)?

        override func layoutSubviews() {
            super.layoutSubviews()
            onLayout?(self)
        }
    }
}
