import Testing
import Foundation
@testable import TastileCore

/// 일기장 순수 규칙 (front-visit-diary.md 2-1, 2-2)
struct DiaryRulesTests {
    func item(_ id: Int, _ day: String) -> MyReviewItem {
        MyReviewItem(reviewId: id, rating: 4, tags: [], createdAt: "\(day)T00:00:00Z",
                     place: PlaceSummary(id: id, name: "a", category: "KOREAN", lat: 37.5, lng: 127, reviewCount: 1, ratingAvg: 4),
                     visitedOn: day)
    }

    func visited(_ id: Int, lat: Double, lng: Double) -> VisitedPlace {
        VisitedPlace(place: PlaceSummary(id: id, name: "a", category: "KOREAN", lat: lat, lng: lng, reviewCount: 1, ratingAvg: 4),
                     visitCount: 1, latest: LatestDiary(id: id, visitedOn: "2026-12-01", rating: 4, content: nil, tags: []))
    }

    @Test func twoInDecemberAndOneInNovemberMakeTwoHeaders() {
        let sections = DiaryRules.monthSections([item(3, "2026-12-20"), item(2, "2026-12-01"), item(1, "2026-11-30")])
        #expect(sections.map(\.title) == ["2026년 12월", "2026년 11월"])
        #expect(sections.map { $0.items.map(\.reviewId) } == [[3, 2], [1]])
    }

    @Test func dateTextShowsMonthDayAndWeekday() {
        #expect(DiaryRules.dateText("2026-12-25") == "12.25 (금)")
        #expect(DiaryRules.dateText("2026-01-04") == "01.04 (일)")
        #expect(DiaryRules.dateText("bad") == "")
    }

    @Test func dotToneFollowsTheRating() {
        #expect(DiaryRules.dotTone(rating: 5) == .primary)
        #expect(DiaryRules.dotTone(rating: 4) == .primary)
        #expect(DiaryRules.dotTone(rating: 3) == .amber)
        #expect(DiaryRules.dotTone(rating: 2) == .muted)
        #expect(DiaryRules.dotTone(rating: 1) == .muted)
    }

    @Test func cameraForZeroOneAndManyPlaces() {
        #expect(DiaryRules.camera(for: []) == .cityHall)
        #expect(DiaryRules.camera(for: [visited(1, lat: 37.5, lng: 127.0)]) == .center(Coordinate(lat: 37.5, lng: 127.0), zoom: 15))
        #expect(DiaryRules.camera(for: [visited(1, lat: 37.5, lng: 127.1), visited(2, lat: 37.6, lng: 126.9)])
                == .fit(Bounds(west: 126.9, south: 37.5, east: 127.1, north: 37.6)))
    }

    @Test func dayStringIsSeoulDate() throws {
        // 2026-12-25 16:00 UTC = 2026-12-26 01:00 서울
        let date = try #require(ISO8601DateFormatter().date(from: "2026-12-25T16:00:00Z"))
        #expect(DiaryRules.dayString(date) == "2026-12-26")
        #expect(DiaryRules.day(from: "2026-12-26").map(DiaryRules.dayString) == "2026-12-26")
    }

    @Test func visitorsLabel() {
        #expect(RatingFormat.visitorsLabel(1284) == "1,284명 다녀감")
        #expect(RatingFormat.noReviewYetText == "아직 다녀간 사람 없음")
    }
}
