import Testing
import Foundation
@testable import TastileCore

/// 내 리뷰 목록 (spec/features/place-my-reviews.md): 응답 해석 → 카드 값, 빈 상태, 실패와 다시 시도.
@MainActor
struct MyReviewsTests {
    let base = URL(string: "http://localhost:9000")!

    static let json = """
    {"code":200,"result":{"items":[
      {"id":12,"rating":4,"content":"국물 진함","tags":["VALUE","SOLO","NEW_ONE"],"visitedOn":"2026-12-18","createdAt":"2026-12-18T10:20:30Z",
       "place":{"id":913,"name":"을지로 국수집","category":"KOREAN","lat":37.5,"lng":127.0,"reviewCount":3,"ratingAvg":4.2,"roadAddress":null}},
      {"id":11,"rating":1,"content":null,"tags":[],"visitedOn":"2026-12-17","createdAt":"2026-12-17T15:30:00Z",
       "place":{"id":7,"name":"카페","category":"CAFE","lat":37.5,"lng":127.0,"reviewCount":0,"ratingAvg":null,"roadAddress":"서울 어딘가"}}
    ],"nextCursor":"abc"}}
    """

    func item(rating: Int = 4, tags: [String] = [], createdAt: String = "2026-12-18T10:20:30Z") -> MyReviewItem {
        MyReviewItem(reviewId: 1, rating: rating, tags: tags, createdAt: createdAt,
                     place: PlaceSummary(id: 1, name: "가게", category: "KOREAN", lat: 37.5, lng: 127, reviewCount: 0, ratingAvg: nil))
    }

    @Test func requestIsAuthorizedGetToMine() {
        let r = Requests.myReviews(base: base, token: "t", placeId: nil, cursor: nil)
        #expect(r.httpMethod == "GET")
        #expect(r.url?.absoluteString == "http://localhost:9000/api/v1/places/reviews/mine")
        #expect(r.value(forHTTPHeaderField: "Authorization") == "Bearer t")
    }

    @Test func decodesItemsWithPlace() throws {
        let items = try decodeEnvelope(MyReviewPage.self, from: Data(Self.json.utf8)).items
        #expect(items.map(\.reviewId) == [12, 11])
        #expect(items[0].place.name == "을지로 국수집")
        #expect(items[0].tags == ["VALUE", "SOLO", "NEW_ONE"])
        #expect(items[1].place.ratingAvg == nil)
        #expect(items.map(\.content) == ["국물 진함", nil])
        #expect(items.map(\.visitedOn) == ["2026-12-18", "2026-12-17"])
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

    @Test func dateWithoutVisitDayFallsBackToKoreanWriteDay() {
        #expect(MyReviewCard(item(createdAt: "2026-12-18T10:20:30Z")).dateText == "12.18 (금)")
        // UTC 12/17 15:30 = 한국 12/18 00:30
        #expect(MyReviewCard(item(createdAt: "2026-12-17T15:30:00Z")).dateText == "12.18 (금)")
        #expect(MyReviewCard(item(createdAt: "2026-12-17T14:59:59.500Z")).dateText == "12.17 (목)")
        #expect(MyReviewCard(item(createdAt: "2026-12-18T09:10:45.799835Z")).dateText == "12.18 (금)") // 서버는 마이크로초까지 준다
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
        #expect(MyReviewsModel.emptyText == "첫 일기를 써 보세요")
        #expect(MyReviewsModel.emptyAction == "가게 찾아 일기 쓰기")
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

    /// 서로 다른 가게 [count]곳 (가게마다 최근 일기 1편, 모두 KOREAN)
    private func visited(_ count: Int, tags: [String] = [], from first: Int = 1) -> [VisitedPlace] {
        (first..<(first + count)).map { id in
            VisitedPlace(place: PlaceSummary(id: id, name: "가게\(id)", category: "KOREAN", lat: 37.5, lng: 127, reviewCount: 1, ratingAvg: 4),
                         visitCount: 1, latest: LatestDiary(id: id * 10, visitedOn: "2026-12-20", rating: 4, content: nil, tags: tags))
        }
    }

    @Test func reviewCountIsUnknownUntilLoaded() async {
        let rig = Rig()
        #expect(rig.model.placeCount == nil)
        #expect(rig.model.placeCountText == "-")
        rig.api.visitedResult = .failure(.network("x"))
        await rig.model.load()
        #expect(rig.model.placeCount == nil)
        #expect(rig.model.placeCountText == "-")
        rig.api.visitedResult = .success(visited(2))
        await rig.model.load()
        #expect(rig.model.placeCount == 2)
        #expect(rig.model.placeCountText == "2")
    }

    @Test func reviewCountAndTitlesFromAnotherLoginAreUnknown() async {
        let rig = Rig()
        rig.api.visitedResult = .success(visited(5, tags: ["SOLO"]))
        await rig.model.load()
        #expect(rig.model.titles == [.soloGourmet, .lover(category: "KOREAN")])
        rig.session.pasteDevToken("other")
        #expect(rig.model.placeCount == nil)
        #expect(rig.model.titles.isEmpty)
    }

    @Test func reviewThatRaisesTheLevelCelebratesIt() async {
        let rig = Rig()
        rig.api.visitedResult = .success(visited(2))
        await rig.model.load()
        rig.api.visitedResult = .success(visited(3))
        await rig.model.reviewed().value
        #expect(rig.model.celebration == .level(.foodie))
        #expect(rig.model.placeCount == 3)
        rig.model.dismissCelebration()
        #expect(rig.model.celebration == nil)
    }

    @Test func levelUpIsCelebratedBeforeNewTitles() async {
        let rig = Rig()
        rig.api.visitedResult = .success(visited(9, tags: []))
        await rig.model.load()
        rig.api.visitedResult = .success(visited(10, tags: ["VALUE"]))
        await rig.model.reviewed().value
        #expect(rig.model.celebration == .level(.boss))
        rig.model.dismissCelebration()
        #expect(rig.model.celebration == .title(.bargainHunter))
        rig.model.dismissCelebration()
        #expect(rig.model.celebration == nil)
    }

    @Test func onlyShownTitlesAreCelebrated() async {
        let rig = Rig()
        rig.api.visitedResult = .success(visited(4, tags: ["SOLO", "GROUP", "VALUE"]))
        await rig.model.load()
        rig.api.visitedResult = .success(visited(5, tags: ["SOLO", "GROUP", "VALUE"]))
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
        rig.api.visitedResult = .success(visited(3, tags: ["SOLO", "GROUP", "VALUE"]) + visited(2, tags: ["SOLO", "GROUP"]))
        await rig.model.load()
        #expect(rig.model.titles == [.soloGourmet, .partyCaptain]) // 가성비 헌터는 채웠지만 숨어 있다
        rig.api.visitedResult = .success(visited(3, tags: ["SOLO", "GROUP", "VALUE"]) + visited(2, tags: ["SOLO"])
                                           + visited(1, tags: ["VALUE"]))
        await rig.model.reviewed().value
        #expect(rig.model.titles == [.soloGourmet, .bargainHunter])
        #expect(rig.model.celebration == .title(.bargainHunter))
    }

    @Test func aTitleThatShowsAgainIsNotCelebratedTwice() async {
        let rig = Rig()
        let first = visited(5, tags: ["SOLO", "GROUP"])
        rig.api.visitedResult = .success(first)
        await rig.model.load()
        let second = first + visited(6, tags: ["SOLO", "VALUE"]) // GROUP 은 절반이 안 된다
        rig.api.visitedResult = .success(second)
        await rig.model.reviewed().value
        #expect(rig.model.titles == [.soloGourmet, .bargainHunter])
        while rig.model.celebration != nil { rig.model.dismissCelebration() }
        rig.api.visitedResult = .success(second + visited(4, tags: ["GROUP"])) // GROUP 이 다시 보인다
        await rig.model.reviewed().value
        #expect(rig.model.titles == [.soloGourmet, .partyCaptain])
        #expect(rig.model.celebration == nil)
    }

    @Test func reviewWithinTheSameLevelDoesNotCelebrate() async {
        let rig = Rig()
        rig.api.visitedResult = .success(visited(3))
        await rig.model.load()
        rig.api.visitedResult = .success(visited(4))
        await rig.model.reviewed().value
        #expect(rig.model.celebration == nil)
    }

    @Test func unknownPreviousCountDoesNotCelebrate() async {
        let rig = Rig()
        rig.api.visitedResult = .success(visited(5, tags: ["SOLO"]))
        await rig.model.reviewed().value
        #expect(rig.model.celebration == nil)
        #expect(rig.model.placeCount == 5)
    }

    @Test func logoutClearsCelebrations() async {
        let rig = Rig()
        await rig.model.load()
        rig.api.visitedResult = .success(visited(1))
        await rig.model.reviewed().value
        #expect(rig.model.celebration == .level(.snacker))
        rig.session.logout()
        await rig.model.load()
        #expect(rig.model.celebration == nil)
    }
}

/// 일기장 (front-visit-diary.md 2, 5절과 계획 Review Focus)
@MainActor
struct DiaryBookTests {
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

    nonisolated static func place(_ id: Int, category: String = "KOREAN") -> PlaceSummary {
        PlaceSummary(id: id, name: "가게\(id)", category: category, lat: 37.5 + Double(id) / 100, lng: 127, reviewCount: 1, ratingAvg: 4)
    }

    nonisolated static func diary(_ id: Int, place: Int, on day: String, rating: Int = 4, tags: [String] = []) -> MyReviewItem {
        MyReviewItem(reviewId: id, rating: rating, tags: tags, createdAt: "\(day)T03:00:00Z", place: Self.place(place), visitedOn: day)
    }

    static func visited(_ place: Int, count: Int, latest id: Int, on day: String = "2026-12-20", rating: Int = 4,
                        tags: [String] = []) -> VisitedPlace {
        VisitedPlace(place: Self.place(place), visitCount: count,
                     latest: LatestDiary(id: id, visitedOn: day, rating: rating, content: nil, tags: tags))
    }

    @Test func twoPlacesWithFiveDiariesIsLevelTwo() async {
        let rig = Rig()
        rig.api.visitedResult = .success([Self.visited(1, count: 3, latest: 3), Self.visited(2, count: 2, latest: 5)])
        await rig.model.load()
        #expect(rig.model.placeCount == 2)
        #expect(rig.model.diaryCount == 5)
        #expect(rig.model.level == TasteLevel.level(reviewCount: 2))
        #expect(rig.model.countLine == "다녀온 곳 2곳 · 일기 5편")
    }

    @Test func aDiaryForTheSamePlaceDoesNotCelebrate() async {
        let rig = Rig()
        rig.api.visitedResult = .success([Self.visited(1, count: 1, latest: 1), Self.visited(2, count: 1, latest: 2)])
        await rig.model.load()
        rig.api.visitedResult = .success([Self.visited(1, count: 2, latest: 3), Self.visited(2, count: 1, latest: 2)])
        await rig.model.reviewed().value
        #expect(rig.model.celebration == nil)
        #expect(rig.model.diaryCount == 3)
    }

    @Test func aNewThirdPlaceCelebratesLevelThree() async {
        let rig = Rig()
        rig.api.visitedResult = .success([Self.visited(1, count: 4, latest: 4), Self.visited(2, count: 1, latest: 5)])
        await rig.model.load()
        rig.api.visitedResult = .success([Self.visited(3, count: 1, latest: 6), Self.visited(1, count: 4, latest: 4),
                                          Self.visited(2, count: 1, latest: 5)])
        await rig.model.reviewed().value
        #expect(rig.model.celebration == .level(.foodie))
    }

    @Test func titlesCountEachPlaceOnceByItsLatestDiary() async {
        let rig = Rig()
        // 혼밥 가게 1곳을 10번 가도 가게는 5곳 중 1곳이라 혼밥 칭호가 없다
        rig.api.visitedResult = .success([Self.visited(1, count: 10, latest: 10, tags: ["SOLO"])]
                                         + (2...5).map { Self.visited($0, count: 1, latest: $0 * 100) })
        await rig.model.load()
        #expect(!rig.model.titles.contains(.soloGourmet))
        #expect(rig.model.titles == [.lover(category: "KOREAN")])
    }

    @Test func loadMoreAppendsTheNextPageAndStopsWithoutCursor() async {
        let rig = Rig()
        rig.api.myReviewPages = [
            nil: MyReviewPage(items: [Self.diary(3, place: 1, on: "2026-12-20")], nextCursor: "c2"),
            "c2": MyReviewPage(items: [Self.diary(2, place: 2, on: "2026-11-02")], nextCursor: nil),
        ]
        await rig.model.load()
        #expect(rig.model.hasMore)
        await rig.model.loadMore()
        #expect(rig.model.cards.map(\.id) == [3, 2])
        #expect(!rig.model.hasMore)
        await rig.model.loadMore()
        #expect(rig.api.myReviewsCalls.map(\.cursor) == [nil, "c2"])
    }

    @Test func sectionsGroupTheJournalByMonth() async {
        let rig = Rig()
        rig.api.myReviewsResult = .success([Self.diary(3, place: 1, on: "2026-12-20"), Self.diary(2, place: 2, on: "2026-12-01"),
                                            Self.diary(1, place: 3, on: "2026-11-30")])
        await rig.model.load()
        #expect(rig.model.sections.map(\.title) == ["2026년 12월", "2026년 11월"])
        #expect(rig.model.sections.map { $0.items.map(\.reviewId) } == [[3, 2], [1]])
    }

    @Test func deletingReloadsTheJournalDotsAndLevel() async {
        let rig = Rig()
        rig.api.visitedResult = .success([Self.visited(1, count: 1, latest: 1)])
        rig.api.myReviewsResult = .success([Self.diary(1, place: 1, on: "2026-12-20")])
        await rig.model.load()
        rig.api.visitedResult = .success([])
        rig.api.myReviewsResult = .success([])
        #expect(await rig.model.delete(reviewId: 1))
        #expect(rig.api.deleteCalls == [1])
        #expect(rig.model.cards.isEmpty)
        #expect(rig.model.visited.isEmpty)
        #expect(rig.model.placeCount == 0)
        #expect(rig.model.state == .empty)
    }

    @Test func deleteFailureKeepsTheDiary() async {
        let rig = Rig()
        rig.api.myReviewsResult = .success([Self.diary(1, place: 1, on: "2026-12-20")])
        await rig.model.load()
        rig.api.deleteResult = .failure(.network("x"))
        #expect(await rig.model.delete(reviewId: 1) == false)
        #expect(rig.model.cards.map(\.id) == [1])
    }

    @Test func noDiariesIsLevelOneAndEmpty() async {
        let rig = Rig()
        await rig.model.load()
        #expect(rig.model.state == .empty)
        #expect(rig.model.level == .baby)
        #expect(DiaryRules.camera(for: rig.model.visited) == .cityHall)
        #expect(MyReviewsModel.emptyText == "첫 일기를 써 보세요")
        #expect(MyReviewsModel.emptyAction == "가게 찾아 일기 쓰기")
    }

    @Test func deletingTheLastDiaryOfAPlaceLowersTheLevelWithoutCelebrating() async {
        let rig = Rig()
        rig.api.visitedResult = .success([Self.visited(1, count: 1, latest: 1), Self.visited(2, count: 1, latest: 2),
                                          Self.visited(3, count: 1, latest: 3)])
        await rig.model.load()
        #expect(rig.model.level == .foodie)
        rig.api.visitedResult = .success([Self.visited(1, count: 1, latest: 1), Self.visited(2, count: 1, latest: 2)])
        _ = await rig.model.delete(reviewId: 3)
        #expect(rig.model.level == .snacker)
        #expect(rig.model.celebration == nil)
    }

    @Test func aLatePageFromAnOlderLoadIsDropped() async {
        let rig = Rig()
        rig.api.myReviewPages = [nil: MyReviewPage(items: [Self.diary(3, place: 1, on: "2026-12-20")], nextCursor: "c2")]
        await rig.model.load()
        let gate = AsyncGate()
        rig.api.myReviewsHandler = { _, cursor in
            if cursor == "c2" {
                await gate.wait()
                return MyReviewPage(items: [Self.diary(2, place: 2, on: "2026-11-02")], nextCursor: nil)
            }
            return MyReviewPage(items: [Self.diary(9, place: 9, on: "2026-12-25")], nextCursor: nil)
        }
        let more = Task { await rig.model.loadMore() }
        await Task.yield()
        await rig.model.load()
        await gate.open()
        await more.value
        #expect(rig.model.cards.map(\.id) == [9])
    }

    @Test func logoutClearsAndAnotherAccountSeesNoOldDots() async {
        let rig = Rig()
        rig.api.visitedResult = .success([Self.visited(1, count: 1, latest: 1)])
        rig.api.myReviewsResult = .success([Self.diary(1, place: 1, on: "2026-12-20")])
        await rig.model.load()
        rig.session.pasteDevToken("other")
        #expect(rig.model.placeCount == nil)
        #expect(rig.model.visited.isEmpty)
        #expect(rig.model.cards.isEmpty)
        rig.session.logout()
        await rig.model.load()
        #expect(rig.model.visited.isEmpty)
        #expect(rig.model.state == .empty)
    }

    @Test func diariesForAPlaceAskWithPlaceId() async {
        let rig = Rig()
        rig.api.myReviewsResult = .success([Self.diary(4, place: 7, on: "2026-12-20"), Self.diary(2, place: 7, on: "2026-10-01")])
        let items = await rig.model.diaries(placeId: 7)
        #expect(items.map(\.reviewId) == [4, 2])
        #expect(rig.api.myReviewsCalls.last?.placeId == 7)
    }

    /// 한 가게 일기가 20편을 넘으면 다음 쪽까지 따라가서 모두 준다
    @Test func diariesForAPlaceFollowTheNextCursor() async {
        let rig = Rig()
        rig.api.myReviewPages[nil] = MyReviewPage(items: [Self.diary(30, place: 7, on: "2026-12-20")], nextCursor: "c2")
        rig.api.myReviewPages["c2"] = MyReviewPage(items: [Self.diary(5, place: 7, on: "2026-01-02")], nextCursor: nil)
        let items = await rig.model.diaries(placeId: 7)
        #expect(items.map(\.reviewId) == [30, 5])
        #expect(rig.api.myReviewsCalls.map(\.cursor) == [nil, "c2"])
        #expect(rig.api.myReviewsCalls.allSatisfy { $0.placeId == 7 })
    }

    @Test func visitCountForAPlace() async {
        let rig = Rig()
        rig.api.visitedResult = .success([Self.visited(7, count: 2, latest: 9)])
        await rig.model.load()
        #expect(rig.model.visitCount(placeId: 7) == 2)
        #expect(rig.model.visitCount(placeId: 8) == 0)
        let routes: Set<MyReviewItem> = [Self.diary(1, place: 1, on: "2026-12-20")]
        #expect(routes.count == 1)
    }

    @Test func cardDateIsTheVisitDay() {
        let card = MyReviewCard(Self.diary(1, place: 1, on: "2026-12-25"))
        #expect(card.dateText == "12.25 (금)")
    }
}

/// 테스트에서 한쪽 응답을 붙잡아 두었다가 푼다
actor AsyncGate {
    private var opened = false
    private var waiters: [CheckedContinuation<Void, Never>] = []
    func wait() async {
        if opened { return }
        await withCheckedContinuation { waiters.append($0) }
    }
    func open() {
        opened = true
        waiters.forEach { $0.resume() }
        waiters = []
    }
}
