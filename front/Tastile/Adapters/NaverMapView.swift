import NMapsMap
import SwiftUI
import TastileCore
import UIKit

/// 네이버 지도 어댑터. 카메라 이동 끝을 `onIdle`로 넘기고, 점은 `items`를 그리기만 한다 (다른 어댑터를 부르지 않는다).
/// 추천 가게는 번호 없는 작은 점이고, 화면에서 겹치면 SDK 클러스터러가 숫자 동그라미로 합친다 (front-map-dots.md).
/// 고른 가게는 클러스터러 밖의 큰 점으로 그려 합쳐지지 않는다.
struct NaverMapView: UIViewRepresentable {
    static let seoulCityHall = Coordinate(lat: 37.5665, lng: 126.9780)
    static let startZoom: Double = 15

    /// 합칠 점 (고른 가게는 빼고)
    let items: [PlaceSummary]
    /// 고른 가게 (따로 크게)
    let selected: PlaceSummary?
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
    /// 숫자 동그라미를 눌렀을 때 (합쳐진 가게 id, 지금 줌, 지도 최대 줌) → 할 일
    let onClusterTap: ([Int], Double, Double) -> MapModel.ClusterTapAction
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
        c.onClusterTap = onClusterTap
        c.onUserMove = onUserMove
        let followed = c.follow(cameraRequest, on: map)
        c.showMyLocation(myLocation, on: map)
        if map.contentInset.bottom != bottomInset {
            map.contentInset = UIEdgeInsets(top: 0, left: 0, bottom: bottomInset, right: 0)
        }
        c.sync(items: items, selected: selected, on: map)
        c.adjust(to: selected, followed: followed, coveredTop: coveredTop, coveredBottom: coveredBottom, on: map)
    }

    static func dismantleUIView(_ map: NMFMapView, coordinator: Coordinator) {
        map.removeCameraDelegate(delegate: coordinator)
    }

    final class Coordinator: NSObject, NMFMapViewCameraDelegate, NMCClusterMarkerUpdater, NMCLeafMarkerUpdater {
        /// 고른 핀을 보이게 하는 카메라 이동의 `reason` (SDK 값 0, -1, -2, -3과 겹치지 않게)
        static let selectionReason: Int32 = 100
        /// 검색 결과·내 위치로 옮기는 이동의 `reason` (멈추면 추천을 한 번 부른다)
        static let requestReason: Int32 = 101
        private static let margin: CGFloat = 24
        /// 두 점의 화면 거리가 이보다 가까우면 합친다 (pt). 점의 누르는 영역(PinImage.touchSize)과 같다
        private static let clusterDistance: Double = Double(PinImage.touchSize)

        var onIdle: ((Bounds, Bool) -> Void)?
        var onSelect: ((Int) -> Void)?
        var onClusterTap: (([Int], Double, Double) -> MapModel.ClusterTapAction)?
        var onUserMove: (() -> Void)?
        private var lastRequestId: Int?
        /// 지금 옮기는 중인 카메라 요청 (멈추거나 다른 이동이 끊으면 nil)
        private var movingRequestId: Int?
        private weak var map: NMFMapView?
        private var clusterer: NMCClusterer<PlaceKey>?
        private var keys: [Int: PlaceKey] = [:]
        private let selectedMarker = NMFMarker()
        /// 지금 그려진 고른 핀의 가게 id (바뀔 때만 이미지를 다시 만든다)
        private var selectedPinKey: Int?
        /// 마지막 카메라 이동이 선택 때문인지 (사용자 제스처 등 다른 이동이 오면 거짓)
        private var movingForSelection = false
        /// 같은 선택·같은 가림 높이에 대해 한 번만 옮긴다
        private var lastFocus: (id: Int, top: CGFloat, bottom: CGFloat)?

        func attach(to map: NMFMapView) {
            self.map = map
            map.addCameraDelegate(delegate: self)
            let builder = NMCComplexBuilder<PlaceKey>()
            builder.thresholdStrategy = NMCDefaultThresholdStrategy(threshold: Self.clusterDistance)
            builder.distanceStrategy = NMCDefaultDistanceStrategy()
            builder.positioningStrategy = NMCDefaultPositioningStrategy()
            builder.tagMergeStrategy = PlaceIdsMerge()
            builder.markerManager = NMCDefaultMarkerManager()
            builder.clusterMarkerUpdater = self
            builder.leafMarkerUpdater = self
            builder.maxScreenDistance = Self.clusterDistance
            // 지도 최대 줌까지 합친다: 같은 건물의 가게는 최대 줌에서도 숫자 동그라미로 남아 눌러서 목록을 본다
            builder.maxClusteringZoom = Int(map.maxZoomLevel)
            builder.maxIndexingZoom = Int(map.maxZoomLevel)
            let clusterer = builder.build()
            clusterer.mapView = map
            self.clusterer = clusterer
            selectedMarker.zIndex = 300
            selectedMarker.isForceShowIcon = true
            selectedMarker.touchHandler = { _ in true }
        }

        func mapView(_ mapView: NMFMapView, cameraWillChangeByReason reason: Int, animated: Bool) {
            movingForSelection = reason == Int(Self.selectionReason)
            if reason == NMFMapChangedByGesture { onUserMove?() }
        }

        /// 새 카메라 요청이면 그 위치·줌으로 옮긴다 (멈춘 뒤 `onIdle`이 한 번 불린다).
        @discardableResult
        func follow(_ request: MapModel.CameraRequest?, on map: NMFMapView) -> Bool {
            guard let request, request.id != lastRequestId else { return false }
            lastRequestId = request.id
            let update = NMFCameraUpdate(
                scrollTo: NMGLatLng(lat: request.center.lat, lng: request.center.lng), zoomTo: request.zoom)
            update.animation = .easeOut
            update.animationDuration = DesignTokens.Motion.sheet
            update.reason = Self.requestReason
            movingRequestId = request.id
            map.moveCamera(update) { [weak self] _ in
                // 앞선 요청의 끝이 새 요청의 표시를 지우지 않게
                if self?.movingRequestId == request.id { self?.movingRequestId = nil }
            }
            return true
        }

        /// 고른 핀이 가려지면 옮긴다. 요청한 곳으로 옮기는 동안(시트가 접히며 가림 높이가 바뀌어도)은 옮기지 않는다:
        /// 옮기는 중인 위치로 계산한 보정이 그 이동을 끊는다
        func adjust(to item: PlaceSummary?, followed: Bool, coveredTop: CGFloat, coveredBottom: CGFloat, on map: NMFMapView) {
            if followed || movingRequestId != nil {
                markVisible(item, coveredTop: coveredTop, coveredBottom: coveredBottom)
            } else {
                keepVisible(item, coveredTop: coveredTop, coveredBottom: coveredBottom, on: map)
            }
        }

        /// 지금 고른 핀은 카메라 요청이 화면 가운데로 데려온다: 따로 옮기지 않는다
        func markVisible(_ item: PlaceSummary?, coveredTop: CGFloat, coveredBottom: CGFloat) {
            lastFocus = item.map { ($0.id, coveredTop, coveredBottom) }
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

        /// 바뀐 가게만 클러스터러에 넣고 뺀다. 고른 가게는 클러스터러 밖의 큰 점 하나로 그린다.
        func sync(items: [PlaceSummary], selected: PlaceSummary?, on map: NMFMapView) {
            if let clusterer {
                let ids = Set(items.map(\.id))
                let gone = keys.filter { !ids.contains($0.key) }
                if !gone.isEmpty {
                    clusterer.removeAll(Array(gone.values))
                    gone.keys.forEach { keys[$0] = nil }
                }
                var added: [PlaceKey: NSObject] = [:]
                for item in items where keys[item.id] == nil {
                    let key = PlaceKey(id: item.id, position: NMGLatLng(lat: item.lat, lng: item.lng))
                    keys[item.id] = key
                    added[key] = [NSNumber(value: item.id)] as NSArray
                }
                if !added.isEmpty { clusterer.addAll(added) }
            }
            guard let selected else {
                selectedPinKey = nil
                selectedMarker.mapView = nil
                return
            }
            selectedMarker.position = NMGLatLng(lat: selected.lat, lng: selected.lng)
            if selectedPinKey != selected.id {
                selectedPinKey = selected.id
                let pin = PinImage.selected(emoji: CategoryLabel.emoji(for: selected.category), name: selected.name)
                selectedMarker.iconImage = NMFOverlayImage(image: pin.image, reuseIdentifier: "pin-selected-\(selected.id)")
                selectedMarker.anchor = pin.anchor
            }
            if selectedMarker.mapView == nil { selectedMarker.mapView = map }
        }

        func updateLeafMarker(_ info: NMCLeafMarkerInfo, _ marker: NMFMarker) {
            marker.iconImage = NMFOverlayImage(image: PinImage.dot(), reuseIdentifier: "pin-dot")
            marker.anchor = CGPoint(x: 0.5, y: 0.5)
            marker.captionText = ""
            marker.zIndex = 100
            let id = (info.key as? PlaceKey)?.id
            marker.touchHandler = { [weak self] _ in
                if let id { self?.onSelect?(id) }
                return true
            }
        }

        func updateClusterMarker(_ info: NMCClusterMarkerInfo, _ marker: NMFMarker) {
            let count = info.size
            marker.iconImage = NMFOverlayImage(image: PinImage.cluster(count: count), reuseIdentifier: "pin-cluster-\(count)")
            marker.anchor = CGPoint(x: 0.5, y: 0.5)
            marker.captionText = ""
            marker.zIndex = 200
            let ids = ((info.tag as? NSArray) as? [NSNumber])?.map(\.intValue) ?? []
            let position = info.position
            marker.touchHandler = { [weak self] _ in
                self?.tapCluster(ids: ids, at: position)
                return true
            }
        }

        private func tapCluster(ids: [Int], at position: NMGLatLng) {
            guard let map, let action = onClusterTap?(ids, map.zoomLevel, map.maxZoomLevel) else { return }
            guard case .zoom(let zoom) = action else { return }
            let update = NMFCameraUpdate(scrollTo: position, zoomTo: zoom)
            update.animation = .easeOut
            update.animationDuration = DesignTokens.Motion.sheet
            map.moveCamera(update)
        }
    }
}

/// 클러스터러가 쓰는 가게 키. 같은 좌표의 가게도 id 가 다르면 따로 센다.
final class PlaceKey: NSObject, NMCClusteringKey {
    let id: Int
    let position: NMGLatLng

    init(id: Int, position: NMGLatLng) {
        self.id = id
        self.position = position
    }

    override func isEqual(_ object: Any?) -> Bool { (object as? PlaceKey)?.id == id }
    override var hash: Int { id.hashValue }
    func copy(with zone: NSZone? = nil) -> Any { self }
}

/// 숫자 동그라미의 태그 = 합쳐진 가게 id 목록 (최대 줌에서 눌러 목록을 좁힐 때 쓴다)
final class PlaceIdsMerge: NSObject, NMCTagMergeStrategy {
    func mergeTag(_ cluster: NMCCluster) -> NSObject? {
        cluster.children.flatMap { ($0.tag as? NSArray)?.compactMap { $0 as? NSNumber } ?? [] } as NSArray
    }
}

/// 번호 없는 지도 점 (front-map-dots.md). 보이는 점보다 누르는 영역(투명 여백)이 넓다.
enum PinImage {
    /// 점 하나를 누르는 영역 (pt)
    static let touchSize: CGFloat = 32
    private static let dotSize: CGFloat = 14

    static func dot() -> UIImage {
        circle(canvas: touchSize, diameter: dotSize, border: 2)
    }

    /// 상세 미리보기의 단순한 큰 점 (지도 홈의 고른 핀과 다르다)
    static func selected() -> UIImage {
        circle(canvas: 40, diameter: 30, border: 4)
    }

    /// 고른 가게: 주황 말풍선 핀(안에 업종 그림 문자)과 그 아래 이름 말풍선. 핀 끝이 가게 좌표다.
    static func selected(emoji: String, name: String) -> (image: UIImage, anchor: CGPoint) {
        let pinDiameter: CGFloat = 40, tail: CGFloat = 8, gap: CGFloat = 4, border: CGFloat = 2
        let bubbleFont = UIFont.systemFont(ofSize: 13, weight: .bold)
        let label = PinLabel.bubbleName(name) as NSString
        let attrs: [NSAttributedString.Key: Any] = [.font: bubbleFont, .foregroundColor: UIColor(DesignTokens.onSurface)]
        let textSize = label.size(withAttributes: attrs)
        let bubble = CGSize(width: ceil(textSize.width) + 20, height: 24)
        let width = max(pinDiameter + 4, bubble.width + 4)
        let pinHeight = pinDiameter + tail
        let height = pinHeight + gap + bubble.height + 4
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: width, height: height))
        let image = renderer.image { ctx in
            let cg = ctx.cgContext
            let cx = width / 2
            let circle = CGRect(x: cx - pinDiameter / 2, y: 2, width: pinDiameter, height: pinDiameter)
            let path = UIBezierPath(ovalIn: circle)
            path.move(to: CGPoint(x: cx - 7, y: circle.maxY - 3))
            path.addLine(to: CGPoint(x: cx, y: pinHeight))
            path.addLine(to: CGPoint(x: cx + 7, y: circle.maxY - 3))
            path.close()
            cg.setShadow(offset: CGSize(width: 0, height: 1), blur: 3, color: UIColor.black.withAlphaComponent(0.3).cgColor)
            UIColor(DesignTokens.warmOrange).setFill()
            path.fill()
            cg.setShadow(offset: .zero, blur: 0)
            UIColor.white.setStroke()
            path.lineWidth = border
            path.stroke()
            let emojiAttrs: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: 20)]
            let es = (emoji as NSString).size(withAttributes: emojiAttrs)
            (emoji as NSString).draw(at: CGPoint(x: cx - es.width / 2, y: circle.midY - es.height / 2), withAttributes: emojiAttrs)
            let bubbleRect = CGRect(x: cx - bubble.width / 2, y: pinHeight + gap, width: bubble.width, height: bubble.height)
            cg.setShadow(offset: CGSize(width: 0, height: 1), blur: 3, color: UIColor.black.withAlphaComponent(0.25).cgColor)
            UIColor.white.setFill()
            UIBezierPath(roundedRect: bubbleRect, cornerRadius: bubble.height / 2).fill()
            cg.setShadow(offset: .zero, blur: 0)
            label.draw(at: CGPoint(x: bubbleRect.midX - textSize.width / 2, y: bubbleRect.midY - textSize.height / 2), withAttributes: attrs)
        }
        return (image, CGPoint(x: 0.5, y: pinHeight / height))
    }

    /// 합쳐진 점: 합쳐진 추천 가게 수
    static func cluster(count: Int) -> UIImage {
        let diameter: CGFloat = count < 10 ? 30 : 36
        return circle(canvas: max(diameter, touchSize) + 4, diameter: diameter, border: 2, text: "\(count)")
    }

    /// 일기장 지도 점: 색은 최근 별점 (front-visit-diary.md 2-2)
    static func diaryDot(_ color: Color) -> UIImage {
        circle(canvas: touchSize, diameter: 18, border: 2, fill: UIColor(color))
    }

    private static func circle(canvas: CGFloat, diameter: CGFloat, border: CGFloat, text: String? = nil,
                               fill: UIColor = UIColor(DesignTokens.warmOrange)) -> UIImage {
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: canvas, height: canvas))
        return renderer.image { ctx in
            let inset = (canvas - diameter) / 2
            let rect = CGRect(x: inset, y: inset, width: diameter, height: diameter).insetBy(dx: border / 2, dy: border / 2)
            ctx.cgContext.setShadow(offset: CGSize(width: 0, height: 1), blur: 2, color: UIColor.black.withAlphaComponent(0.25).cgColor)
            fill.setFill()
            ctx.cgContext.fillEllipse(in: rect)
            ctx.cgContext.setShadow(offset: .zero, blur: 0)
            UIColor.white.setStroke()
            ctx.cgContext.setLineWidth(border)
            ctx.cgContext.strokeEllipse(in: rect)
            guard let text else { return }
            let attrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.monospacedDigitSystemFont(ofSize: 13, weight: .bold),
                .foregroundColor: UIColor.white,
            ]
            let ts = (text as NSString).size(withAttributes: attrs)
            (text as NSString).draw(at: CGPoint(x: (canvas - ts.width) / 2, y: (canvas - ts.height) / 2), withAttributes: attrs)
        }
    }
}
