import NMapsMap
import SwiftUI
import TastileCore
import UIKit

/// 네이버 지도 어댑터. 카메라 이동 끝을 `onIdle`로 넘기고, 핀은 `items`를 그리기만 한다 (다른 어댑터를 부르지 않는다).
struct NaverMapView: UIViewRepresentable {
    static let seoulCityHall = Coordinate(lat: 37.5665, lng: 126.9780)
    static let startZoom: Double = 15

    let items: [PlaceSummary]
    let selectedId: Int?
    /// 접힌 시트 높이: 지도의 가려지는 아래쪽 영역 (추천 bbox에서 뺀다)
    let bottomInset: CGFloat
    /// 지금 가려진 위(칩)·아래(시트, 펼치면 커진다) 높이. 고른 핀이 이 사이에 보이게 카메라를 옮긴다
    let coveredTop: CGFloat
    let coveredBottom: CGFloat
    /// 앱이 요청한 카메라 이동 (검색 결과, 내 위치). `id`가 바뀔 때만 옮긴다
    let cameraRequest: MapModel.CameraRequest?
    /// 파란 점 (nil 이면 숨김)
    let myLocation: Coordinate?
    /// (보이는 경계, 고른 핀을 보이게 하려고 앱이 옮긴 이동인지)
    let onIdle: (Bounds, Bool) -> Void
    let onSelect: (Int) -> Void
    /// 사용자가 손으로 지도를 움직이기 시작했을 때
    let onUserMove: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> NMFMapView {
        let map = NMFMapView()
        map.isRotateGestureEnabled = false
        map.isTiltGestureEnabled = false
        let start = Self.seoulCityHall
        map.moveCamera(NMFCameraUpdate(scrollTo: NMGLatLng(lat: start.lat, lng: start.lng), zoomTo: Self.startZoom))
        map.contentInset = UIEdgeInsets(top: 0, left: 0, bottom: bottomInset, right: 0)
        context.coordinator.attach(to: map)
        return map
    }

    func updateUIView(_ map: NMFMapView, context: Context) {
        let c = context.coordinator
        c.onIdle = onIdle
        c.onSelect = onSelect
        c.onUserMove = onUserMove
        c.follow(cameraRequest, on: map)
        c.showMyLocation(myLocation, on: map)
        if map.contentInset.bottom != bottomInset {
            map.contentInset = UIEdgeInsets(top: 0, left: 0, bottom: bottomInset, right: 0)
        }
        c.sync(items: items, selectedId: selectedId, on: map)
        c.keepVisible(items.first { $0.id == selectedId }, coveredTop: coveredTop, coveredBottom: coveredBottom, on: map)
    }

    static func dismantleUIView(_ map: NMFMapView, coordinator: Coordinator) {
        map.removeCameraDelegate(delegate: coordinator)
    }

    final class Coordinator: NSObject, NMFMapViewCameraDelegate {
        /// 고른 핀을 보이게 하는 카메라 이동의 `reason` (SDK 값 0, -1, -2, -3과 겹치지 않게)
        static let selectionReason: Int32 = 100
        /// 검색 결과·내 위치로 옮기는 이동의 `reason` (멈추면 추천을 한 번 부른다)
        static let requestReason: Int32 = 101
        private static let margin: CGFloat = 24

        var onIdle: ((Bounds, Bool) -> Void)?
        var onSelect: ((Int) -> Void)?
        var onUserMove: (() -> Void)?
        private var lastRequestId: Int?
        private var markers: [Int: NMFMarker] = [:]
        private var signatures: [Int: String] = [:]
        /// 마지막 카메라 이동이 선택 때문인지 (사용자 제스처 등 다른 이동이 오면 거짓)
        private var movingForSelection = false
        /// 같은 선택·같은 가림 높이에 대해 한 번만 옮긴다
        private var lastFocus: (id: Int, top: CGFloat, bottom: CGFloat)?

        func attach(to map: NMFMapView) { map.addCameraDelegate(delegate: self) }

        func mapView(_ mapView: NMFMapView, cameraWillChangeByReason reason: Int, animated: Bool) {
            movingForSelection = reason == Int(Self.selectionReason)
            if reason == NMFMapChangedByGesture { onUserMove?() }
        }

        /// 새 카메라 요청이면 그 위치·줌으로 옮긴다 (멈춘 뒤 `onIdle`이 한 번 불린다).
        func follow(_ request: MapModel.CameraRequest?, on map: NMFMapView) {
            guard let request, request.id != lastRequestId else { return }
            lastRequestId = request.id
            let update = NMFCameraUpdate(
                scrollTo: NMGLatLng(lat: request.center.lat, lng: request.center.lng), zoomTo: request.zoom)
            update.animation = .easeOut
            update.animationDuration = DesignTokens.Motion.sheet
            update.reason = Self.requestReason
            map.moveCamera(update)
        }

        func showMyLocation(_ location: Coordinate?, on map: NMFMapView) {
            let overlay = map.locationOverlay
            guard let location else {
                overlay.hidden = true
                return
            }
            overlay.location = NMGLatLng(lat: location.lat, lng: location.lng)
            overlay.hidden = false
        }

        func mapViewCameraIdle(_ mapView: NMFMapView) {
            let b = mapView.contentBounds
            let bounds = Bounds(west: b.southWestLng, south: b.southWestLat, east: b.northEastLng, north: b.northEastLat)
            let forSelection = movingForSelection
            movingForSelection = false
            onIdle?(bounds, forSelection)
        }

        /// 고른 핀이 위 칩과 아래 시트 사이에 없으면 그 가운데로 카메라를 옮긴다.
        func keepVisible(_ item: PlaceSummary?, coveredTop: CGFloat, coveredBottom: CGFloat, on map: NMFMapView) {
            guard let item else { lastFocus = nil; return }
            if let f = lastFocus, f.id == item.id, f.top == coveredTop, f.bottom == coveredBottom { return }
            lastFocus = (item.id, coveredTop, coveredBottom)
            let size = map.bounds.size
            let top = coveredTop + Self.margin
            let bottom = size.height - coveredBottom - Self.margin
            guard size.width > 0, bottom > top else { return }
            let p = map.projection.point(from: NMGLatLng(lat: item.lat, lng: item.lng))
            if (top...bottom).contains(p.y) && (Self.margin...(size.width - Self.margin)).contains(p.x) { return }
            // scrollBy 는 지도 내용을 delta 만큼 옮긴다 (핀을 목표 지점으로: 목표 - 현재)
            let update = NMFCameraUpdate(scrollBy: CGPoint(x: size.width / 2 - p.x, y: (top + bottom) / 2 - p.y))
            update.animation = .easeOut
            update.animationDuration = DesignTokens.Motion.sheet
            update.reason = Self.selectionReason
            map.moveCamera(update)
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
            guard rank > 0 else { return } // 순위 없는 가게(검색 결과)는 숫자 없이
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
