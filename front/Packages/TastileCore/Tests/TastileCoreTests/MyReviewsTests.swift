import Testing
import Foundation
@testable import TastileCore

/// 내 리뷰 목록 (spec/features/place-my-reviews.md): 응답 해석 → 카드 값, 빈 상태, 실패와 다시 시도.
@MainActor
struct MyReviewsTests {
    let base = URL(string: "http://localhost:9000")!

    static let json = """
    {"code":200,"result":{"items":[
      {"id":12,"rating":4,"content":"국물 진함","tags":["VALUE","SOLO","NEW_ONE"],"visitedOn":"2026-12-18","visibility":"PRIVATE","createdAt":"2026-12-18T10:20:30Z",
       "place":{"id":913,"name":"을지로 국수집","category":"KOREAN","lat":37.5,"lng":127.0,"reviewCount":3,"ratingAvg":4.2,"roadAddress":null}},
      {"id":11,"rating":1,"content":null,"tags":[],"visitedOn":"2026-12-17","visibility":"PUBLIC","createdAt":"2026-12-17T15:30:00Z",
       "place":{"id":7,"name":"카페","category":"CAFE","lat":37.5,"lng":127.0,"reviewCount":0,"ratingAvg":null,"roadAddress":"서울 어딘가"}}
    ],"nextCursor":"abc"}}
    """

    func item(rating: Int = 4, tags: [String] = [], createdAt: String = "2026-12-18T10:20:30Z") -> MyReviewItem {
        MyReviewItem(reviewId: 1, rating: rating, tags: tags, createdAt: createdAt,
                     place: PlaceSummary(id: 1, name: "가게", category: "KOREAN", lat: 37.5, lng: 127, reviewCount: 0, ratingAvg: nil))
    }

    @Test func requestIsAuthorizedGetToMine() {
        let r = Requests.myReviews(base: base, token: "t")
        #expect(r.httpMethod == "GET")
        #expect(r.url?.absoluteString == "http://localhost:9000/api/v1/places/reviews/mine")
        #expect(r.value(forHTTPHeaderField: "Authorization") == "Bearer t")
    }

    @Test func decodesItemsWithPlace() throws {
        let items = try decodeEnvelope(MyReviewList.self, from: Data(Self.json.utf8)).items
        #expect(items.map(\.reviewId) == [12, 11])
        #expect(items[0].place.name == "을지로 국수집")
        #expect(items[0].tags == ["VALUE", "SOLO", "NEW_ONE"])
        #expect(items[1].place.ratingAvg == nil)
        #expect(items.map(\.content) == ["국물 진함", nil])
        #expect(items.map(\.visitedOn) == ["2026-12-18", "2026-12-17"])
        #expect(items.map(\.visibility) == ["PRIVATE", "PUBLIC"])
    }

    @Test func cardShowsStarCaptionWithoutScoreAndKnownTagsInButtonOrder() {
        let card = MyReviewCard(item(rating: 4, tags: ["VALUE", "SOLO", "NEW_ONE"]))
        #expect(card.rating == 4)
        #expect(card.caption == "또 가고 싶어요")
        #expect(card.tagNames == ["혼밥하기 좋아요", "가성비 좋아요"]) // 모르는 코드는 건너뛴다
        #expect(card.categoryLabel == "한식")
        #expect(card.placeName == "가게")
        #expect(MyReviewCard(item(rating: 1)).caption == "두 번은 안 갈 듯")
        #expect(MyReviewCard(item(rating: 5)).caption == "나의 소울 음식점")
        #expect(MyReviewCard(item(rating: 4)).tagNames.isEmpty)
    }

    @Test func dateIsKoreanTimeYyyyMmDd() {
        #expect(MyReviewCard(item(createdAt: "2026-12-18T10:20:30Z")).dateText == "2026.12.18")
        // UTC 12/17 15:30 = 한국 12/18 00:30
        #expect(MyReviewCard(item(createdAt: "2026-12-17T15:30:00Z")).dateText == "2026.12.18")
        #expect(MyReviewCard(item(createdAt: "2026-12-17T14:59:59.500Z")).dateText == "2026.12.17")
        #expect(MyReviewCard(item(createdAt: "2026-12-18T09:10:45.799835Z")).dateText == "2026.12.18") // 서버는 마이크로초까지 준다
        #expect(MyReviewCard(item(createdAt: "broken")).dateText == "")
    }

    @MainActor final class Rig {
        let api = FakeAPI()
        let session: SessionModel
        let model: MyReviewsModel
        init(token: String? = "t") {
            let store = FakeTokenStore(access: token, refresh: token == nil ? nil : "r", email: nil)
            session = SessionModel(api: api, tokens: store)
            model = MyReviewsModel(api: api, session: session)
        }
    }

    @Test func loadFillsCardsInServerOrder() async {
        let rig = Rig()
        rig.api.myReviewsResult = .success([item(), item(rating: 2)])
        await rig.model.load()
        #expect(rig.model.state == .loaded)
        #expect(rig.model.cards.map(\.rating) == [4, 2])
        #expect(rig.api.myReviewsTokens == ["t"])
    }

    @Test func emptyListShowsEmptyState() async {
        let rig = Rig()
        await rig.model.load()
        #expect(rig.model.state == .empty)
        #expect(MyReviewsModel.emptyText == "첫 리뷰를 남기면 새싹이 돋아요")
        #expect(MyReviewsModel.emptyAction == "지도에서 찾아보기")
    }

    @Test func failureShowsMessageAndRetryRecovers() async {
        let rig = Rig()
        rig.api.myReviewsResult = .failure(.upstream(message: "HTTP 500"))
        await rig.model.load()
        #expect(rig.model.state == .failed)
        #expect(MyReviewsModel.failureText == "불러오지 못했어요")
        #expect(MyReviewsModel.retryText == "다시 시도")
        rig.api.myReviewsResult = .success([item()])
        await rig.model.load()
        #expect(rig.model.state == .loaded)
        #expect(rig.model.cards.count == 1)
    }

    @Test func loggedOutClearsCardsWithoutCalling() async {
        let rig = Rig(token: nil)
        await rig.model.load()
        #expect(rig.model.cards.isEmpty)
        #expect(rig.api.myReviewsTokens.isEmpty)
    }

    @Test func failureKeepsPreviousCards() async {
        let rig = Rig()
        rig.api.myReviewsResult = .success([item()])
        await rig.model.load()
        rig.api.myReviewsResult = .failure(.network("x"))
        await rig.model.load()
        #expect(rig.model.state == .failed)
        #expect(rig.model.cards.count == 1)
    }

    // MARK: 먹 등급과 칭호 (front-meok-levels-hero.md)

    private func items(_ count: Int, tags: [String] = []) -> [MyReviewItem] {
        Array(repeating: item(tags: tags), count: count)
    }

    @Test func reviewCountIsUnknownUntilLoaded() async {
        let rig = Rig()
        #expect(rig.model.reviewCount == nil)
        #expect(rig.model.reviewCountText == "-")
        rig.api.myReviewsResult = .failure(.network("x"))
        await rig.model.load()
        #expect(rig.model.reviewCount == nil)
        #expect(rig.model.reviewCountText == "-")
        rig.api.myReviewsResult = .success(items(2))
        await rig.model.load()
        #expect(rig.model.reviewCount == 2)
        #expect(rig.model.reviewCountText == "2")
    }

    @Test func reviewCountAndTitlesFromAnotherLoginAreUnknown() async {
        let rig = Rig()
        rig.api.myReviewsResult = .success(items(5, tags: ["SOLO"]))
        await rig.model.load()
        #expect(rig.model.titles == [.soloGourmet, .lover(category: "KOREAN")])
        rig.session.pasteDevToken("other")
        #expect(rig.model.reviewCount == nil)
        #expect(rig.model.titles.isEmpty)
    }

    @Test func reviewThatRaisesTheLevelCelebratesIt() async {
        let rig = Rig()
        rig.api.myReviewsResult = .success(items(2))
        await rig.model.load()
        rig.api.myReviewsResult = .success(items(3))
        await rig.model.reviewed().value
        #expect(rig.model.celebration == .level(.foodie))
        #expect(rig.model.cards.count == 3)
        rig.model.dismissCelebration()
        #expect(rig.model.celebration == nil)
    }

    @Test func levelUpIsCelebratedBeforeNewTitles() async {
        let rig = Rig()
        rig.api.myReviewsResult = .success(items(9, tags: []))
        await rig.model.load()
        rig.api.myReviewsResult = .success(items(10, tags: ["VALUE"]))
        await rig.model.reviewed().value
        #expect(rig.model.celebration == .level(.boss))
        rig.model.dismissCelebration()
        #expect(rig.model.celebration == .title(.bargainHunter))
        rig.model.dismissCelebration()
        #expect(rig.model.celebration == nil)
    }

    @Test func onlyShownTitlesAreCelebrated() async {
        let rig = Rig()
        rig.api.myReviewsResult = .success(items(4, tags: ["SOLO", "GROUP", "VALUE"]))
        await rig.model.load()
        rig.api.myReviewsResult = .success(items(5, tags: ["SOLO", "GROUP", "VALUE"]))
        await rig.model.reviewed().value
        // 가성비 헌터와 업종 칭호는 조건을 채웠지만 화면에 안 보인다
        #expect(rig.model.titles == [.soloGourmet, .partyCaptain])
        #expect(rig.model.celebration == .title(.soloGourmet))
        rig.model.dismissCelebration()
        #expect(rig.model.celebration == .title(.partyCaptain))
        rig.model.dismissCelebration()
        #expect(rig.model.celebration == nil)
    }

    @Test func aTitleEarnedBeforeButHiddenIsCelebratedWhenItFirstShows() async {
        let rig = Rig()
        rig.api.myReviewsResult = .success(items(3, tags: ["SOLO", "GROUP", "VALUE"]) + items(2, tags: ["SOLO", "GROUP"]))
        await rig.model.load()
        #expect(rig.model.titles == [.soloGourmet, .partyCaptain]) // 가성비 헌터는 채웠지만 숨어 있다
        rig.api.myReviewsResult = .success(items(3, tags: ["SOLO", "GROUP", "VALUE"]) + items(2, tags: ["SOLO"])
                                           + items(1, tags: ["VALUE"]))
        await rig.model.reviewed().value
        #expect(rig.model.titles == [.soloGourmet, .bargainHunter])
        #expect(rig.model.celebration == .title(.bargainHunter))
    }

    @Test func aTitleThatShowsAgainIsNotCelebratedTwice() async {
        let rig = Rig()
        let first = items(5, tags: ["SOLO", "GROUP"])
        rig.api.myReviewsResult = .success(first)
        await rig.model.load()
        let second = first + items(6, tags: ["SOLO", "VALUE"]) // GROUP 은 절반이 안 된다
        rig.api.myReviewsResult = .success(second)
        await rig.model.reviewed().value
        #expect(rig.model.titles == [.soloGourmet, .bargainHunter])
        while rig.model.celebration != nil { rig.model.dismissCelebration() }
        rig.api.myReviewsResult = .success(second + items(4, tags: ["GROUP"])) // GROUP 이 다시 보인다
        await rig.model.reviewed().value
        #expect(rig.model.titles == [.soloGourmet, .partyCaptain])
        #expect(rig.model.celebration == nil)
    }

    @Test func reviewWithinTheSameLevelDoesNotCelebrate() async {
        let rig = Rig()
        rig.api.myReviewsResult = .success(items(3))
        await rig.model.load()
        rig.api.myReviewsResult = .success(items(4))
        await rig.model.reviewed().value
        #expect(rig.model.celebration == nil)
    }

    @Test func unknownPreviousCountDoesNotCelebrate() async {
        let rig = Rig()
        rig.api.myReviewsResult = .success(items(5, tags: ["SOLO"]))
        await rig.model.reviewed().value
        #expect(rig.model.celebration == nil)
        #expect(rig.model.reviewCount == 5)
    }

    @Test func logoutClearsCelebrations() async {
        let rig = Rig()
        await rig.model.load()
        rig.api.myReviewsResult = .success(items(1))
        await rig.model.reviewed().value
        #expect(rig.model.celebration == .level(.snacker))
        rig.session.logout()
        await rig.model.load()
        #expect(rig.model.celebration == nil)
    }
}
