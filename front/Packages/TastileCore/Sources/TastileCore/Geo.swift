import Foundation

/// 지도 경계 (웹 lib.js의 {west, south, east, north}).
public struct Bounds: Equatable, Sendable {
    public var west: Double
    public var south: Double
    public var east: Double
    public var north: Double

    public init(west: Double, south: Double, east: Double, north: Double) {
        self.west = west
        self.south = south
        self.east = east
        self.north = north
    }
}

public struct Coordinate: Equatable, Sendable {
    public var lat: Double
    public var lng: Double

    public init(lat: Double, lng: Double) {
        self.lat = lat
        self.lng = lng
    }
}

private func round6(_ v: Double) -> String {
    let r = (v * 1_000_000).rounded() / 1_000_000
    let s = String(r)
    return s.hasSuffix(".0") ? String(s.dropLast(2)) : s
}

/// 경계 -> "minLng,minLat,maxLng,maxLat" (소수 최대 6자리).
public func bboxString(_ b: Bounds) -> String {
    [b.west, b.south, b.east, b.north].map(round6).joined(separator: ",")
}

/// 네 값이 모두 유한하고 서<동, 남<북일 때만 참. 지도 크기가 0이면 남==북이 되어 bbox 400이 난다.
public func isUsableBounds(_ b: Bounds) -> Bool {
    [b.west, b.south, b.east, b.north].allSatisfy(\.isFinite) && b.west < b.east && b.south < b.north
}

private let tilePx = 256.0

private func lngToX(_ lng: Double, _ z: Double) -> Double { (lng + 180) / 360 * pow(2, z) }

private func latToY(_ lat: Double, _ z: Double) -> Double {
    let r = lat * .pi / 180
    return (1 - log(tan(r) + 1 / cos(r)) / .pi) / 2 * pow(2, z)
}

private func yToLat(_ y: Double, _ z: Double) -> Double {
    let n = Double.pi - 2 * .pi * y / pow(2, z)
    return 180 / .pi * atan(sinh(n))
}

/// 지도 없이(키 없음) 쓸 화면 경계: 중심, 줌, 화면 크기(pt) -> 경계.
public func boundsAround(center: Coordinate, zoom: Double, width: Double, height: Double) -> Bounds {
    let cx = lngToX(center.lng, zoom)
    let cy = latToY(center.lat, zoom)
    let dx = width / 2 / tilePx
    let dy = height / 2 / tilePx
    let n = pow(2, zoom)
    return Bounds(
        west: (cx - dx) / n * 360 - 180,
        south: yToLat(cy + dy, zoom),
        east: (cx + dx) / n * 360 - 180,
        north: yToLat(cy - dy, zoom)
    )
}
