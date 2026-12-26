import Testing
@testable import TastileCore

/// 서울 25개 구 경계 (spec/features/front-trip-look.md 3-2)
struct SeoulBoundariesTests {
    @Test func loadsTwentyFiveNamedLikeSeoulDistricts() {
        let shapes = SeoulBoundaries.load()
        #expect(shapes.count == 25)
        #expect(Set(shapes.map(\.name)) == Set(SeoulDistricts.districts.map(\.title)))
    }

    @Test func everyDistrictHasAtLeastOneRing() {
        for shape in SeoulBoundaries.load() {
            #expect(!shape.rings.isEmpty, "\(shape.name)")
            #expect(shape.rings.allSatisfy { $0.count >= 3 }, "\(shape.name)")
        }
    }

    @Test func projectionFitsTheFrame() {
        let projected = SeoulBoundaries.project(SeoulBoundaries.load(), width: 300, height: 240)
        #expect(projected.count == 25)
        let points = projected.values.flatMap { $0.flatMap { $0 } }
        #expect(points.allSatisfy { (0...300).contains($0.x) && (0...240).contains($0.y) })
        // 비율을 지켜 한쪽 변에 맞닿는다
        let xs = points.map(\.x), ys = points.map(\.y)
        #expect(abs((xs.max()! - xs.min()!) - 300) < 0.5 || abs((ys.max()! - ys.min()!) - 240) < 0.5)
    }

    @Test func northIsUp() {
        let shapes = SeoulBoundaries.load()
        let projected = SeoulBoundaries.project(shapes, width: 300, height: 240)
        let meanY = { (name: String) in projected[name]!.flatMap { $0 }.map(\.y).reduce(0, +) / Double(projected[name]!.flatMap { $0 }.count) }
        #expect(meanY("도봉구") < meanY("서초구"))
    }
}
