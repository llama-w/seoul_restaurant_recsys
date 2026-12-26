import Testing
import Foundation
@testable import TastileCore

struct SeoulDistrictsTests {
    @Test func districtsAreTwentyFiveAndInsideAll() {
        let all = SeoulDistricts.all
        #expect(SeoulDistricts.districts.count == 25)
        #expect(Set(SeoulDistricts.districts.map(\.title)).count == 25)
        for d in SeoulDistricts.districts {
            #expect(d.west >= all.west && d.east <= all.east && d.south >= all.south && d.north <= all.north)
        }
    }

    @Test func districtsAreInKoreanOrder() {
        let titles = SeoulDistricts.districts.map(\.title)
        #expect(titles == titles.sorted())
        #expect(titles.first == "강남구")
        #expect(titles.last == "중랑구")
    }

    @Test func allIsNamedSeoulAndHasThatChipLabel() {
        #expect(SeoulDistricts.all.title == "서울 전체")
        #expect(SeoulDistricts.all.chipLabel == "📍 서울 전체 ▾")
    }

    @Test func namedFindsMapoAndRejectsUnknown() {
        #expect(SeoulDistricts.named("마포구")?.west == 126.8885)
        #expect(SeoulDistricts.named("부산진구") == nil)
        #expect(SeoulDistricts.named("서울 전체") == SeoulDistricts.all)
    }

    @Test func nearMakesATwoKilometreBox() {
        let a = SeoulDistricts.near(title: "강남역", center: Coordinate(lat: 37.55, lng: 126.92))
        #expect(a.title == "강남역 근처")
        #expect(abs(a.south - 37.541) < 1e-9)
        #expect(abs(a.north - 37.559) < 1e-9)
        #expect(abs(a.west - 126.9087) < 1e-9)
        #expect(abs(a.east - 126.9313) < 1e-9)
        #expect(a.bounds == Bounds(west: a.west, south: a.south, east: a.east, north: a.north))
    }
}
