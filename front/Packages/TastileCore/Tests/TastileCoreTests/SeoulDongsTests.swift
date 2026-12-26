import Testing
@testable import TastileCore

/// 서울 행정동 경계와 좌표로 동 찾기 (spec/features/front-conquest-dong.md 1·2절)
struct SeoulDongsTests {
    static let dongs = SeoulDongs.load()

    @Test func loadsEverySeoulDongWithTheTwentyFiveGu() {
        let shapes = Self.dongs.shapes
        #expect(shapes.count >= 400)
        #expect(Set(shapes.map(\.gu)) == Set(SeoulDistricts.districts.map(\.title)))
        #expect(shapes.allSatisfy { !$0.rings.isEmpty && $0.rings.allSatisfy { $0.count >= 4 } })
    }

    @Test func locatesYeonnamDong() {
        let dong = Self.dongs.locate(lat: 37.5627, lng: 126.9236)
        #expect(dong?.gu == "마포구")
        #expect(dong?.name == "연남동")
    }

    @Test func outsideSeoulIsNil() {
        #expect(Self.dongs.locate(lat: 35.1796, lng: 129.0756) == nil)
    }

    @Test func aPointInTheSecondRingCounts() {
        func square(_ lat: Double, _ lng: Double) -> [Coordinate] {
            [Coordinate(lat: lat, lng: lng), Coordinate(lat: lat, lng: lng + 1),
             Coordinate(lat: lat + 1, lng: lng + 1), Coordinate(lat: lat + 1, lng: lng)]
        }
        let fake = SeoulDongs([DongShape(gu: "가구", name: "가동", rings: [square(0, 0), square(10, 10)])])
        #expect(fake.locate(lat: 10.5, lng: 10.5)?.name == "가동")
        #expect(fake.locate(lat: 5, lng: 5) == nil)
    }

    @Test func mapoHasSixteenDongs() {
        #expect(Self.dongs.dongs(in: "마포구").count == 16)
    }

    /// 구 판 300×240: 동 경계와 가게 점이 모두 틀 안, 북쪽이 위
    @Test func guFrameFitsDongsAndPlacesNorthUp() throws {
        let rings = Self.dongs.dongs(in: "마포구").flatMap(\.rings)
        let frame = try #require(GeoFrame(rings: rings, width: 300, height: 240))
        for c in rings.flatMap({ $0 }) + [Coordinate(lat: 37.5627, lng: 126.9236)] {
            let p = frame.point(c)
            #expect(p.x >= -0.001 && p.x <= 300.001 && p.y >= -0.001 && p.y <= 240.001)
        }
        let sangam = frame.point(Coordinate(lat: 37.5711, lng: 126.8783))
        let mangwon = frame.point(Coordinate(lat: 37.5530, lng: 126.9011))
        #expect(sangam.y < mangwon.y)
    }
}
