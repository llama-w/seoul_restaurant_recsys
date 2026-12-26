import Testing
import Foundation
@testable import TastileCore

/// 일기 요청 (front-visit-diary.md 6절, Task 3)
struct DiaryRequestTests {
    let base = URL(string: "http://localhost:9000")!
    func jsonBody(_ r: URLRequest) throws -> [String: Any] {
        let data = try #require(r.httpBody)
        return try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    @Test func createReviewBodyHasVisitedOnAndNoVisibility() throws {
        let draft = try ReviewDraft.validate(rating: 4, content: "좋다", visitedOn: "2026-12-20")
        let json = try jsonBody(Requests.createReview(base: base, placeId: 3, draft: draft, token: "t"))
        #expect(json["visitedOn"] as? String == "2026-12-20")
        #expect(json["visibility"] == nil)
    }

    @Test func myReviewsWithPlaceAndCursorAddsQuery() {
        let r = Requests.myReviews(base: base, token: "t", placeId: 7, cursor: "c1")
        #expect(r.httpMethod == "GET")
        #expect(r.url?.absoluteString == "http://localhost:9000/api/v1/places/reviews/mine?placeId=7&cursor=c1")
        #expect(r.value(forHTTPHeaderField: "Authorization") == "Bearer t")
    }

    @Test func myReviewsWithoutArgumentsHasNoQuery() {
        let r = Requests.myReviews(base: base, token: "t", placeId: nil, cursor: nil)
        #expect(r.url?.absoluteString == "http://localhost:9000/api/v1/places/reviews/mine")
    }

    @Test func myVisitedPlacesPath() {
        let r = Requests.myVisitedPlaces(base: base, token: "t")
        #expect(r.httpMethod == "GET")
        #expect(r.url?.path == "/api/v1/places/reviews/mine/places")
        #expect(r.value(forHTTPHeaderField: "Authorization") == "Bearer t")
    }

    @Test func updateReviewSendsOnlyChangedFields() throws {
        let r = Requests.updateReview(base: base, reviewId: 42, patch: DiaryPatch(rating: 2, visitedOn: "2026-12-01"), token: "t")
        #expect(r.httpMethod == "PATCH")
        #expect(r.url?.path == "/api/v1/places/reviews/42")
        #expect(r.value(forHTTPHeaderField: "Content-Type") == "application/json")
        let json = try jsonBody(r)
        #expect(Set(json.keys) == ["rating", "visitedOn"])
        #expect(json["rating"] as? Int == 2)
    }

    @Test func updateReviewClearingContentSendsNull() throws {
        let r = Requests.updateReview(base: base, reviewId: 1, patch: DiaryPatch(content: .some(nil)), token: "t")
        let json = try jsonBody(r)
        #expect(Set(json.keys) == ["content"])
        #expect(json["content"] is NSNull)
    }

    @Test func updateReviewTagsUseCodes() throws {
        let r = Requests.updateReview(base: base, reviewId: 1, patch: DiaryPatch(tags: [.value]), token: "t")
        let json = try jsonBody(r)
        #expect(json["tags"] as? [String] == [ReviewTag.value.rawValue])
    }

    @Test func deleteReviewIsDelete() {
        let r = Requests.deleteReview(base: base, reviewId: 9, token: "t")
        #expect(r.httpMethod == "DELETE")
        #expect(r.url?.path == "/api/v1/places/reviews/9")
        #expect(r.value(forHTTPHeaderField: "Authorization") == "Bearer t")
    }

    @Test func decodesVisitedPlaces() throws {
        let json = """
        {"result":{"items":[{"place":{"id":1,"name":"을지로 국수","category":"KOREAN","lat":37.56,"lng":126.97,
          "reviewCount":3,"ratingAvg":4.5,"roadAddress":"서울 중구"},"visitCount":2,
          "latest":{"id":11,"visitedOn":"2026-12-24","rating":5,"content":null,"tags":["BIG_PORTION"]}}]}}
        """
        let items = try decodeEnvelope(VisitedPlaceList.self, from: Data(json.utf8)).items
        #expect(items.count == 1)
        #expect(items[0].visitCount == 2)
        #expect(items[0].latest == LatestDiary(id: 11, visitedOn: "2026-12-24", rating: 5, content: nil, tags: ["BIG_PORTION"]))
        #expect(items[0].place.id == 1)
    }

    @Test func decodesMyReviewPageWithCursor() throws {
        let json = """
        {"result":{"items":[{"id":5,"rating":3,"content":"보통","tags":[],"visitedOn":"2026-12-20",
          "createdAt":"2026-12-20T03:00:00Z","place":{"id":1,"name":"a","category":"KOREAN","lat":37.5,"lng":127.0,
          "reviewCount":1,"ratingAvg":3.0}}],"nextCursor":"abc"}}
        """
        let page = try decodeEnvelope(MyReviewPage.self, from: Data(json.utf8))
        #expect(page.nextCursor == "abc")
        #expect(page.items.first?.reviewId == 5)
        #expect(page.items.first?.visitedOn == "2026-12-20")
    }
}
