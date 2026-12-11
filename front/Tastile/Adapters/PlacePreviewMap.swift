import NMapsMap
import SwiftUI
import TastileCore

/// 상세의 위치 미리보기: 그 음식점 핀 1개, 조작 끔.
struct PlacePreviewMap: UIViewRepresentable {
    static let zoom: Double = 16

    let place: PlaceSummary

    func makeUIView(context: Context) -> NMFMapView {
        let map = NMFMapView()
        map.isScrollGestureEnabled = false
        map.isZoomGestureEnabled = false
        map.isRotateGestureEnabled = false
        map.isTiltGestureEnabled = false
        map.isStopGestureEnabled = false
        let position = NMGLatLng(lat: place.lat, lng: place.lng)
        map.moveCamera(NMFCameraUpdate(scrollTo: position, zoomTo: Self.zoom))
        let marker = NMFMarker(position: position)
        marker.iconImage = NMFOverlayImage(image: PinImage.make(rank: place.rank, selected: true),
                                           reuseIdentifier: "pin-\(place.rank)-true")
        marker.mapView = map
        return map
    }

    func updateUIView(_ map: NMFMapView, context: Context) {}
}
