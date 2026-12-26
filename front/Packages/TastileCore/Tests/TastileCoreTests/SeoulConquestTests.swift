import Testing
@testable import TastileCore

/// 서울 정복 판 (spec/features/front-trip-look.md 3절)
struct SeoulConquestTests {
    func visited(_ id: Int, _ address: String?, count: Int, on day: String = "2026-12-20") -> VisitedPlace {
        VisitedPlace(place: PlaceSummary(id: id, name: "가게\(id)", category: "KOREAN", lat: 37.5, lng: 127,
                                         reviewCount: 1, ratingAvg: 4, roadAddress: address),
                     visitCount: count, latest: LatestDiary(id: id, visitedOn: day, rating: 4, content: nil, tags: []))
    }

    @Test func districtFromRoadAddress() {
        #expect(SeoulConquest.district(of: "서울특별시 마포구 와우산로 1") == "마포구")
        #expect(SeoulConquest.district(of: "서울 중구 을지로 3") == "중구")
        #expect(SeoulConquest.district(of: "경기 성남시 분당구 판교역로 1") == nil)
        #expect(SeoulConquest.district(of: "인천광역시 중구 신포로 1") == nil)
        #expect(SeoulConquest.district(of: "서울특별시") == nil)
        #expect(SeoulConquest.district(of: nil) == nil)
    }

    @Test func boardSumsVisitsByDistrict() {
        let board = SeoulConquest.board([
            visited(1, "서울 마포구 a", count: 2), visited(2, "서울 마포구 b", count: 1),
            visited(3, "서울 중구 c", count: 1), visited(4, nil, count: 5),
        ])
        #expect(board.visits == ["마포구": 3, "중구": 1])
        #expect(board.conquered == 2)
        #expect(board.level("마포구") == .strong)
        #expect(board.level("중구") == .light)
        #expect(board.level("강남구") == .none)
    }

    @Test func twoVisitsIsLightAndThreeIsStrong() {
        let board = SeoulConquest.board([visited(1, "서울 중구 a", count: 2), visited(2, "서울 종로구 b", count: 3)])
        #expect(board.level("중구") == .light)
        #expect(board.level("종로구") == .strong)
    }

    @Test func placesInDistrictAreNewestFirst() {
        let board = SeoulConquest.board([
            visited(1, "서울 마포구 a", count: 1, on: "2026-12-20"),
            visited(2, "서울 마포구 b", count: 1, on: "2026-12-24"),
            visited(3, "서울 마포구 c", count: 1, on: "2026-12-24"),
            visited(4, "서울 중구 d", count: 1, on: "2026-12-25"),
        ])
        #expect(board.places(in: "마포구").map(\.place.id) == [3, 2, 1])
        #expect(board.places(in: "강남구").isEmpty)
    }
}
