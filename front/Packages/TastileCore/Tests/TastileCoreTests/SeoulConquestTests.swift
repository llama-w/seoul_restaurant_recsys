import Testing
@testable import TastileCore

/// 서울 정복 판: 가게 좌표로 동을 찾고, 구는 그 동의 구 (front-conquest-dong.md 2절)
struct SeoulConquestTests {
    static let dongs = SeoulDongs.load()
    static let yeonnam = (37.5627, 126.9236), mangwon1 = (37.5530, 126.9011), sajik = (37.5739, 126.9699)
    static let busan = (35.1796, 129.0756)

    func visited(_ id: Int, _ at: (Double, Double), count: Int, on day: String = "2026-12-20") -> VisitedPlace {
        VisitedPlace(place: PlaceSummary(id: id, name: "가게\(id)", category: "KOREAN", lat: at.0, lng: at.1,
                                         reviewCount: 1, ratingAvg: 4, roadAddress: nil),
                     visitCount: count, latest: LatestDiary(id: id, visitedOn: day, rating: 4, content: nil, tags: []))
    }

    func board(_ visited: [VisitedPlace]) -> ConquestBoard { SeoulConquest.board(visited, dongs: Self.dongs) }

    @Test func guAndDongTotalsComeFromCoordinates() {
        let b = board([visited(1, Self.yeonnam, count: 2), visited(2, Self.yeonnam, count: 1),
                       visited(3, Self.mangwon1, count: 1)])
        #expect(b.visits == ["마포구": 4])
        #expect(b.level("마포구") == .strong)
        #expect(b.conquered == 1)
        #expect(b.dongVisits(in: "마포구") == ["연남동": 3, "망원1동": 1])
        #expect(b.dongLevel("연남동", in: "마포구") == .strong)
        #expect(b.dongLevel("망원1동", in: "마포구") == .light)
        #expect(b.dongLevel("서교동", in: "마포구") == .none)
        #expect(b.conqueredDongs(in: "마포구") == 2)
    }

    @Test func placesOutsideSeoulAreNotCounted() {
        let b = board([visited(1, Self.busan, count: 5), visited(2, Self.sajik, count: 1)])
        #expect(b.visits == ["종로구": 1])
        #expect(b.places(in: "종로구").map(\.id) == [2])
    }

    @Test func twoVisitsIsLightAndThreeIsStrong() {
        let b = board([visited(1, Self.sajik, count: 2), visited(2, Self.mangwon1, count: 3)])
        #expect(b.level("종로구") == .light)
        #expect(b.level("마포구") == .strong)
        #expect(b.level("강남구") == .none)
    }

    @Test func placesInADongAreNewestFirst() {
        let b = board([visited(1, Self.yeonnam, count: 1, on: "2026-12-01"),
                       visited(2, Self.yeonnam, count: 1, on: "2026-12-20"),
                       visited(3, Self.yeonnam, count: 1, on: "2026-12-20"),
                       visited(4, Self.mangwon1, count: 1, on: "2026-12-25")])
        #expect(b.places(inDong: "연남동", gu: "마포구").map(\.id) == [3, 2, 1])
        #expect(b.places(in: "마포구").map(\.id) == [4, 3, 2, 1])
    }
}
