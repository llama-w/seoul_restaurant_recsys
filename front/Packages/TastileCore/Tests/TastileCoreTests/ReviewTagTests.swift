import Testing
import Foundation
@testable import TastileCore

/// 리뷰 선택 버튼 (spec/features/place-review-tags.md)
@MainActor
struct ReviewTagTests {
    let base = URL(string: "http://localhost:9000")!
    let place = PlaceSummary(id: 913, name: "을지다락", category: "WESTERN", lat: 37.56, lng: 126.99,
                             reviewCount: 3, ratingAvg: 4.0, rank: 1)

    private func model(_ api: FakeAPI = FakeAPI()) -> ReviewModel {
        let store = FakeTokenStore(access: "t", refresh: "r", email: "a@b.com")
        return ReviewModel(place: place, api: api, session: SessionModel(api: api, tokens: store), onReviewed: {})
    }

    // ---- 버튼

    @Test func fiveButtonsInSpecOrderWithLabels() {
        #expect(ReviewTag.allCases.map(\.rawValue) == ["SOLO", "GROUP", "VALUE", "WAITING", "CLEAN"])
        #expect(ReviewTag.allCases.map(\.label) == ["혼밥하기 좋아요", "여럿이 가기 좋아요", "가성비 좋아요", "웨이팅 있어요", "매장이 깨끗해요"])
        #expect(ReviewModel.tagsTitle == "해당하는 것만 골라 주세요 (선택)")
    }

    // ---- 리뷰 쓰기

    @Test func nothingIsPickedOnOpen() {
        #expect(model().tags.isEmpty)
    }

    @Test func tappingPicksAndTappingAgainUnpicks() {
        let m = model()
        m.toggle(.solo)
        m.toggle(.clean)
        #expect(m.tags == [.solo, .clean])
        m.toggle(.solo)
        #expect(m.tags == [.clean])
    }

    @Test func allFiveCanBePicked() {
        let m = model()
        ReviewTag.allCases.forEach { m.toggle($0) }
        #expect(m.tags == Set(ReviewTag.allCases))
    }

    @Test func sendsPickedTagsInButtonOrder() async {
        let api = FakeAPI()
        let m = model(api)
        m.toggle(.clean)
        m.toggle(.solo)
        #expect(await m.submit() == .reviewed)
        #expect(api.reviewCalls.map(\.1) == [ReviewDraft(rating: 3, content: nil, tags: [.solo, .clean])])
    }

    @Test func sendsEmptyTagsWhenNothingPicked() async {
        let api = FakeAPI()
        #expect(await model(api).submit() == .reviewed)
        #expect(api.reviewCalls.map(\.1.tags) == [[]])
    }

    @Test func requestBodyCarriesTagCodes() throws {
        let picked = try ReviewDraft.validate(rating: 4, content: nil, tags: [.value, .solo])
        let none = try ReviewDraft.validate(rating: 4, content: nil)
        func tags(_ d: ReviewDraft) throws -> [String]? {
            let r = Requests.createReview(base: base, placeId: 1, draft: d, token: "t")
            let json = try JSONSerialization.jsonObject(with: r.httpBody ?? Data()) as? [String: Any]
            return json?["tags"] as? [String]
        }
        #expect(try tags(picked) == ["SOLO", "VALUE"])
        #expect(try tags(none) == [])
    }

    // ---- 가게 상세

    @Test func reviewTagsRequestIsGetWithoutLogin() {
        let r = Requests.reviewTags(base: base, placeId: 913)
        #expect(r.httpMethod == "GET")
        #expect(r.url?.absoluteString == "http://localhost:9000/api/v1/places/913/review-tags")
        #expect(r.value(forHTTPHeaderField: "Authorization") == nil)
    }

    @Test func decodesCountsAndSkipsUnknownCodes() throws {
        let list = try decodeEnvelope(ReviewTagCounts.self, from: Data("""
        {"code":200,"result":{"items":[{"tag":"SOLO","count":8},{"tag":"NEW_ONE","count":5},{"tag":"CLEAN","count":1}]}}
        """.utf8))
        #expect(list.items == [ReviewTagCount(tag: .solo, count: 8), ReviewTagCount(tag: .clean, count: 1)])
    }

    @Test func linesAreMostFirstWithoutZeros() {
        let lines = ReviewTagCount.lines([
            ReviewTagCount(tag: .clean, count: 1),
            ReviewTagCount(tag: .waiting, count: 0),
            ReviewTagCount(tag: .solo, count: 8),
            ReviewTagCount(tag: .value, count: 1),
        ])
        #expect(lines == ["혼밥하기 좋아요 8명", "가성비 좋아요 1명", "매장이 깨끗해요 1명"])
    }

    @Test func detailLoadsLinesForThePlace() async {
        let api = FakeAPI()
        api.reviewTagsResult = .success([ReviewTagCount(tag: .solo, count: 1), ReviewTagCount(tag: .value, count: 1)])
        #expect(await ReviewTagCount.load(api: api, placeId: 913) == ["혼밥하기 좋아요 1명", "가성비 좋아요 1명"])
        #expect(api.reviewTagsCalls == [913])
    }

    @Test func detailDrawsNothingWhenAllZeroOrLoadFails() async {
        let api = FakeAPI()
        api.reviewTagsResult = .success([ReviewTagCount(tag: .solo, count: 0)])
        #expect(await ReviewTagCount.load(api: api, placeId: 1).isEmpty)
        api.reviewTagsResult = .failure(.network("x"))
        #expect(await ReviewTagCount.load(api: api, placeId: 1).isEmpty)
    }

    @Test func detailLoadsCountsMostFirstWithoutZeros() async {
        let api = FakeAPI()
        api.reviewTagsResult = .success([
            ReviewTagCount(tag: .clean, count: 1), ReviewTagCount(tag: .waiting, count: 0), ReviewTagCount(tag: .solo, count: 3),
        ])
        #expect(await ReviewTagCount.loadCounts(api: api, placeId: 913)
                == [ReviewTagCount(tag: .solo, count: 3), ReviewTagCount(tag: .clean, count: 1)])
        api.reviewTagsResult = .failure(.network("x"))
        #expect(await ReviewTagCount.loadCounts(api: api, placeId: 913).isEmpty)
    }
}
