import Testing
import Foundation
@testable import TastileCore

struct GeoTests {
    @Test func bboxStringOrdersWestSouthEastNorth() {
        let b = Bounds(west: 126.97, south: 37.56, east: 126.99, north: 37.57)
        #expect(bboxString(b) == "126.97,37.56,126.99,37.57")
    }

    @Test func bboxStringRoundsToSixDecimals() {
        let b = Bounds(west: 126.97000049, south: 37.5600001, east: 126.9912345678, north: 37.57)
        #expect(bboxString(b) == "126.97,37.56,126.991235,37.57")
    }

    @Test func bboxStringDropsTrailingZeroForWholeNumbers() {
        let b = Bounds(west: 126, south: 37, east: 127, north: 38)
        #expect(bboxString(b) == "126,37,127,38")
    }

    @Test func isUsableBoundsRejectsDegenerateAndNaN() {
        #expect(isUsableBounds(Bounds(west: 126.97, south: 37.56, east: 126.99, north: 37.57)))
        #expect(!isUsableBounds(Bounds(west: 126.97, south: 37.56, east: 126.99, north: 37.56)))
        #expect(!isUsableBounds(Bounds(west: 126.97, south: 37.56, east: 126.97, north: 37.57)))
        #expect(!isUsableBounds(Bounds(west: .nan, south: 37.56, east: 126.99, north: 37.57)))
        #expect(!isUsableBounds(Bounds(west: 126.99, south: 37.56, east: 126.97, north: 37.57)))
    }

    @Test func boundsAroundSeoulCityHall() {
        let center = Coordinate(lat: 37.5665, lng: 126.9780)
        let b = boundsAround(center: center, zoom: 15, width: 390, height: 844)
        #expect(b.west < b.east)
        #expect(b.south < b.north)
        #expect(abs((b.west + b.east) / 2 - center.lng) < 1e-6)
        // 메르카토르라 위도는 산술 평균이 아니라 화면 가운데 y를 위도로 되돌린 값이 중심이다 (스펙: 1e-6도 이내)
        let mid = mercatorMidLat(south: b.south, north: b.north)
        #expect(abs(mid - center.lat) < 1e-6)
        #expect(isUsableBounds(b))
    }
}

/// 남·북 위도의 메르카토르 y 평균을 위도로 되돌린다 (화면 세로 가운데의 위도).
private func mercatorMidLat(south: Double, north: Double) -> Double {
    func y(_ lat: Double) -> Double { let r = lat * .pi / 180; return log(tan(r) + 1 / cos(r)) }
    let m = (y(south) + y(north)) / 2
    return atan(sinh(m)) * 180 / .pi
}
