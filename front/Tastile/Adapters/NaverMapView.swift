import NMapsMap
import SwiftUI
import TastileCore
import UIKit

/// 네이버 지도 어댑터. 카메라 이동 끝을 `onIdle`로 넘기고, 핀은 `items`를 그리기만 한다 (다른 어댑터를 부르지 않는다).
struct NaverMapView: UIViewRepresentable {
    static let seoulCityHall = Coordinate(lat: 37.5665, lng: 126.9780)
    static let startZoom: Double = 15

    /// 처음 카메라 중심. 디버그 빌드에서는 캡처용 실행 인자 `-tastile.start "lat,lng"`로 바꿀 수 있다.
    static var startCenter: Coordinate {
        #if DEBUG
        let parts = UserDefaults.standard.string(forKey: "tastile.start")?.split(separator: ",").compactMap { Double($0) }
        if let parts, parts.count == 2 { return Coordinate(lat: parts[0], lng: parts[1]) }
        #endif
        return seoulCityHall
    }

    let items: [PlaceSummary]
    let selectedId: Int?
    /// 접힌 시트 높이: 지도의 가려지는 아래쪽 영역
    let bottomInset: CGFloat
    let onIdle: (Bounds) -> Void
    let onSelect: (Int) -> Void

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> NMFMapView {
        let map = NMFMapView()
        map.isRotateGestureEnabled = false
        map.isTiltGestureEnabled = false
        let start = Self.startCenter
        map.moveCamera(NMFCameraUpdate(scrollTo: NMGLatLng(lat: start.lat, lng: start.lng), zoomTo: Self.startZoom))
        map.contentInset = UIEdgeInsets(top: 0, left: 0, bottom: bottomInset, right: 0)
        context.coordinator.attach(to: map)
        return map
    }

    func updateUIView(_ map: NMFMapView, context: Context) {
        let c = context.coordinator
        c.onIdle = onIdle
        c.onSelect = onSelect
        if map.contentInset.bottom != bottomInset {
            map.contentInset = UIEdgeInsets(top: 0, left: 0, bottom: bottomInset, right: 0)
        }
        c.sync(items: items, selectedId: selectedId, on: map)
    }

    static func dismantleUIView(_ map: NMFMapView, coordinator: Coordinator) {
        map.removeCameraDelegate(delegate: coordinator)
    }

    final class Coordinator: NSObject, NMFMapViewCameraDelegate {
        var onIdle: ((Bounds) -> Void)?
        var onSelect: ((Int) -> Void)?
        private var markers: [Int: NMFMarker] = [:]
        private var signatures: [Int: String] = [:]

        func attach(to map: NMFMapView) { map.addCameraDelegate(delegate: self) }

        func mapViewCameraIdle(_ mapView: NMFMapView) { reportBounds(mapView) }

        func reportBounds(_ map: NMFMapView) {
            let b = map.contentBounds
            onIdle?(Bounds(west: b.southWestLng, south: b.southWestLat, east: b.northEastLng, north: b.northEastLat))
        }

        func sync(items: [PlaceSummary], selectedId: Int?, on map: NMFMapView) {
            let ids = Set(items.map(\.id))
            for (id, marker) in markers where !ids.contains(id) {
                marker.mapView = nil
                markers[id] = nil
                signatures[id] = nil
            }
            for item in items {
                let selected = item.id == selectedId
                let sig = "\(item.rank)-\(selected)"
                let marker = markers[item.id] ?? makeMarker(item)
                if markers[item.id] == nil { markers[item.id] = marker }
                if signatures[item.id] != sig {
                    signatures[item.id] = sig
                    marker.iconImage = NMFOverlayImage(
                        image: PinImage.make(rank: item.rank, selected: selected), reuseIdentifier: "pin-\(sig)")
                    marker.zIndex = selected ? 100 : 100 - item.rank
                }
                marker.position = NMGLatLng(lat: item.lat, lng: item.lng)
                if marker.mapView == nil { marker.mapView = map }
            }
        }

        private func makeMarker(_ item: PlaceSummary) -> NMFMarker {
            let marker = NMFMarker()
            let id = item.id
            marker.touchHandler = { [weak self] _ in
                self?.onSelect?(id)
                return true
            }
            return marker
        }
    }
}

/// 순위 번호가 적힌 원형 핀 (warm-orange 배경, 흰 숫자, 선택 시 크고 테두리).
enum PinImage {
    static func make(rank: Int, selected: Bool) -> UIImage {
        let size: CGFloat = selected ? 40 : 32
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: size, height: size))
        return renderer.image { ctx in
            let rect = CGRect(x: 0, y: 0, width: size, height: size).insetBy(dx: 2, dy: 2)
            UIColor(DesignTokens.warmOrange).setFill()
            ctx.cgContext.fillEllipse(in: rect)
            UIColor.white.setStroke()
            ctx.cgContext.setLineWidth(selected ? 3 : 2)
            ctx.cgContext.strokeEllipse(in: rect)
            let text = "\(rank)" as NSString
            let attrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.monospacedSystemFont(ofSize: selected ? 16 : 13, weight: .bold),
                .foregroundColor: UIColor.white,
            ]
            let ts = text.size(withAttributes: attrs)
            text.draw(at: CGPoint(x: (size - ts.width) / 2, y: (size - ts.height) / 2), withAttributes: attrs)
        }
    }
}
