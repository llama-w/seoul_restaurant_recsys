import Testing
import Foundation
@testable import TastileCore

@MainActor
struct ReviewModelTests {
    let place = PlaceSummary(id: 913, name: "을지다락", category: "WESTERN", lat: 37.56, lng: 126.99,
                             reviewCount: 3, ratingAvg: 4.0, rank: 1)

    @MainActor final class Rig {
        let api = FakeAPI()
        let store: FakeTokenStore
        let session: SessionModel
        let model: ReviewModel
        var reviewedSignals = 0
        init(place: PlaceSummary, token: String? = "t") {
            store = FakeTokenStore(access: token, refresh: token == nil ? nil : "r", email: token == nil ? nil : "a@b.com")
            session = SessionModel(api: api, tokens: store)
            var model: ReviewModel!
            model = ReviewModel(place: place, api: api, session: session, onReviewed: {})
            self.model = model
            model.onReviewed = { [unowned self] in self.reviewedSignals += 1 }
        }
    }

    @Test func threeStarsArePickedOnOpenAndCanBeSentRightAway() async {
        let rig = Rig(place: place)
        #expect(rig.model.rating == 3)
        #expect(rig.model.canSubmit)
        #expect(await rig.model.submit() == .reviewed)
        #expect(rig.api.reviewCalls.map(\.1.rating) == [3])
    }

    // ---- 5점 = 나의 소울 음식점 (spec/features/front-map-dots.md "별점 기본 3점")

    @Test func fiveStarsAskFirstAndDoNotSendYet() async {
        let rig = Rig(place: place)
        rig.model.rating = 5
        #expect(await rig.model.submit() == nil)
        #expect(rig.model.asksFiveStars)
        #expect(rig.api.reviewCalls.isEmpty)
        #expect(rig.reviewedSignals == 0)
    }

    @Test func pickingAgainKeepsTheStarsAndTheText() async {
        let rig = Rig(place: place)
        rig.model.rating = 5
        rig.model.content = "인생 맛집"
        _ = await rig.model.submit()
        rig.model.keepEditing()
        #expect(!rig.model.asksFiveStars)
        #expect(rig.model.rating == 5)
        #expect(rig.model.content == "인생 맛집")
        #expect(rig.api.reviewCalls.isEmpty)
    }

    @Test func confirmingFiveStarsSendsOnce() async {
        let rig = Rig(place: place)
        rig.model.rating = 5
        _ = await rig.model.submit()
        async let first = rig.model.confirmFiveStars()
        async let second = rig.model.confirmFiveStars()
        let outcomes = await [first, second]
        #expect(outcomes.contains(.reviewed))
        #expect(rig.api.reviewCalls.count == 1)
        #expect(rig.api.reviewCalls[0].1.rating == 5)
        #expect(rig.reviewedSignals == 1)
        #expect(!rig.model.asksFiveStars)
    }

    @Test func confirmWithoutAskingSendsNothing() async {
        let rig = Rig(place: place)
        rig.model.rating = 5
        #expect(await rig.model.confirmFiveStars() == nil)
        #expect(rig.api.reviewCalls.isEmpty)
    }

    @Test func oneToFourStarsDoNotAsk() async {
        for rating in 1...4 {
            let rig = Rig(place: place)
            rig.model.rating = rating
            #expect(await rig.model.submit() == .reviewed)
            #expect(!rig.model.asksFiveStars)
            #expect(rig.api.reviewCalls.count == 1)
        }
    }

    @Test func fiveStarQuestionTexts() {
        #expect(ReviewModel.fiveStarTitle == "나의 소울 음식점인가요?")
        #expect(ReviewModel.fiveStarMessage == "5점은 정말 아끼는 곳에만 남겨 주세요")
        #expect(ReviewModel.fiveStarConfirm == "네, 소울 음식점이에요")
        #expect(ReviewModel.fiveStarCancel == "다시 고를게요")
    }

    @Test func createdSendsOneRefreshSignal() async {
        let rig = Rig(place: place)
        rig.model.rating = 5
        rig.model.content = "  맛있어요  "
        _ = await rig.model.submit()
        let outcome = await rig.model.confirmFiveStars()
        #expect(outcome == .reviewed)
        #expect(rig.reviewedSignals == 1)
        #expect(rig.api.reviewCalls.count == 1)
        #expect(rig.api.reviewCalls[0].0 == 913)
        #expect(rig.api.reviewCalls[0].1.rating == 5)
        #expect(rig.api.reviewCalls[0].1.content == "맛있어요")
        #expect(rig.api.reviewCalls[0].2 == "t")
        #expect(rig.model.message == nil)
    }

    @Test func writingTwiceForTheSamePlaceSucceeds() async {
        let rig = Rig(place: place)
        #expect(await rig.model.submit() == .reviewed)
        let again = ReviewModel(place: place, api: rig.api, session: rig.session, onReviewed: {})
        #expect(await again.submit() == .reviewed)
        #expect(rig.api.reviewCalls.count == 2)
    }

    @Test func otherErrorCodesMapToFixedMessages() async {
        let cases: [(APIError, String)] = [
            (.client(errorCode: "PLACE_RESTAURANT_NOT_FOUND", message: "x"), "문을 닫았거나 없는 가게예요"),
            (.client(errorCode: "PLACE_REVIEW_NOT_FOUND", message: "x"), "지워졌거나 없는 일기예요"),
            (.client(errorCode: "PLACE_INVALID_REVIEW", message: "x"), "평점과 내용을 확인해 주세요"),
            (.upstream(message: "HTTP 500"), "잠시 후 다시 시도해 주세요"),
            (.network("offline"), "잠시 후 다시 시도해 주세요"),
        ]
        for (error, text) in cases {
            let rig = Rig(place: place)
            rig.api.reviewResult = .failure(error)
            rig.model.rating = 3
            #expect(await rig.model.submit() == nil)
            #expect(rig.model.message == text)
            #expect(rig.reviewedSignals == 0)
        }
    }

    @Test func placeAuthRequiredGoesToLogin() async {
        let rig = Rig(place: place)
        rig.api.reviewResult = .failure(.loginRequired)
        rig.model.rating = 3
        #expect(await rig.model.submit() == .loginRequired)
        #expect(rig.reviewedSignals == 0)
    }

    @Test func expiredTokenLogsOutAndGoesToLogin() async {
        let rig = Rig(place: place)
        rig.api.reviewResult = .failure(.authExpired)
        rig.model.rating = 3
        #expect(await rig.model.submit() == .loginRequired)
        #expect(rig.store.accessToken() == nil)
        #expect(!rig.session.isLoggedIn)
        #expect(rig.session.reloginRequired)
        #expect(rig.reviewedSignals == 0)
    }

    @Test func expiredTokenIsRefreshedAndTheReviewIsSentOnceMore() async {
        let rig = Rig(place: place, token: "old")
        rig.api.refreshHandler = { _ in TokenPair(accessToken: "new", refreshToken: "r2") }
        rig.api.reviewHandler = { token in if token == "old" { throw APIError.authExpired } }
        rig.model.rating = 4
        #expect(await rig.model.submit() == .reviewed)
        #expect(rig.api.reviewCalls.map(\.2) == ["old", "new"])
        #expect(rig.reviewedSignals == 1)
        #expect(rig.session.isLoggedIn)
    }

    @Test func loggedOutGoesToLoginWithoutCallingTheServer() async {
        let rig = Rig(place: place, token: nil)
        rig.model.rating = 3
        #expect(await rig.model.submit() == .loginRequired)
        #expect(rig.api.reviewCalls.isEmpty)
    }

    @Test func tooLongContentIsRejectedBeforeSending() async {
        let rig = Rig(place: place)
        rig.model.rating = 3
        rig.model.content = String(repeating: "가", count: 1001)
        #expect(!rig.model.canSubmit)
        #expect(await rig.model.submit() == nil)
        #expect(rig.model.message == "평점과 내용을 확인해 주세요")
        #expect(rig.api.reviewCalls.isEmpty)
    }

    @Test func countTextUsesTrimmedCodePoints() {
        let rig = Rig(place: place)
        #expect(rig.model.countText == "0 / 1000")
        rig.model.content = "  맛있어요👍 "
        #expect(rig.model.countText == "5 / 1000")
        #expect(!rig.model.isOverLimit)
        rig.model.content = String(repeating: "👍", count: 1001)
        #expect(rig.model.isOverLimit)
    }

    @Test func ratingCaptionsAndGuidesFollowTheSpecTable() {
        #expect(ReviewModel.ratingTitle == "음식은 어땠나요?")
        #expect(ReviewModel.ratingHint == "별점에 따라 내 추천이 달라져요")
        #expect(ReviewModel.caption(for: 1) == "1점 · 두 번은 안 갈 듯")
        #expect(ReviewModel.caption(for: 2) == "2점 · 조금 아쉬워요")
        #expect(ReviewModel.caption(for: 3) == "3점 · 보통이에요")
        #expect(ReviewModel.caption(for: 4) == "4점 · 또 가고 싶어요")
        #expect(ReviewModel.caption(for: 5) == "5점 · 나의 소울 음식점")
        #expect(ReviewModel.guide(for: 1) == "이 가게는 추천하지 않고, 비슷한 가게는 덜 보여 드려요")
        #expect(ReviewModel.guide(for: 2) == "비슷한 가게를 덜 보여 드려요")
        #expect(ReviewModel.guide(for: 3) == "추천은 그대로예요. 비슷한 가게를 더 보고 싶다면 4점 이상을 주세요")
        #expect(ReviewModel.guide(for: 4) == "비슷한 가게를 더 보여 드려요")
        #expect(ReviewModel.guide(for: 5) == "비슷한 가게를 더 많이 보여 드려요")
    }

    @Test func secondSubmitWhileSendingIsIgnored() async {
        let rig = Rig(place: place)
        rig.model.rating = 4
        async let first = rig.model.submit()
        async let second = rig.model.submit()
        _ = await (first, second)
        #expect(rig.api.reviewCalls.count == 1)
    }

    // MARK: 일기 (front-visit-diary.md 3절)

    /// 2026-12-25 16:00 UTC = 서울 2026-12-26 01:00
    nonisolated static let now = ISO8601DateFormatter().date(from: "2026-12-25T16:00:00Z")!

    func diaryModel(_ rig: Rig, editing: MyReviewItem? = nil) -> ReviewModel {
        ReviewModel(place: place, api: rig.api, session: rig.session, editing: editing, now: { Self.now }, onReviewed: {})
    }

    var saved: MyReviewItem {
        MyReviewItem(reviewId: 77, rating: 4, tags: ["SOLO"], createdAt: "2026-12-20T03:00:00Z", place: place,
                     content: "국물 진함", visitedOn: "2026-12-20")
    }

    @Test func visitDayStartsTodayInSeoul() {
        let model = diaryModel(Rig(place: place))
        #expect(DiaryRules.dayString(model.visitedOn) == "2026-12-26")
        #expect(model.submitTitle == "일기 저장")
        #expect(ReviewModel.notice == "일기는 나만 봐요. 별점은 이름 없이 가게 평균에 들어가요")
        #expect(ReviewModel.placeholder == "오늘 이 집 어땠나요?")
    }

    @Test func dateRangeIsFrom2000ToToday() {
        let model = diaryModel(Rig(place: place))
        #expect(DiaryRules.dayString(model.dateRange.lowerBound) == "2000-01-01")
        #expect(DiaryRules.dayString(model.dateRange.upperBound) == "2026-12-26")
    }

    @Test func savingSendsTheVisitDay() async {
        let rig = Rig(place: place)
        let model = diaryModel(rig)
        model.visitedOn = DiaryRules.day(from: "2026-12-01")!
        #expect(await model.submit() == .reviewed)
        #expect(rig.api.reviewCalls.map(\.1.visitedOn) == ["2026-12-01"])
    }

    @Test func editingStartsFromTheSavedDiary() {
        let model = diaryModel(Rig(place: place), editing: saved)
        #expect(model.rating == 4)
        #expect(model.content == "국물 진함")
        #expect(model.tags == [.solo])
        #expect(DiaryRules.dayString(model.visitedOn) == "2026-12-20")
        #expect(model.submitTitle == "고친 내용 저장")
    }

    @Test func editingSendsOnlyChangedFields() async {
        let rig = Rig(place: place)
        let model = diaryModel(rig, editing: saved)
        model.rating = 2
        model.content = ""
        #expect(await model.submit() == .reviewed)
        #expect(rig.api.reviewCalls.isEmpty)
        #expect(rig.api.updateCalls.map(\.reviewId) == [77])
        #expect(rig.api.updateCalls.first?.patch == DiaryPatch(rating: 2, content: .some(nil)))
    }

    @Test func movingTheDayEarlierSendsOnlyTheDay() async {
        let rig = Rig(place: place)
        let model = diaryModel(rig, editing: saved)
        model.visitedOn = DiaryRules.day(from: "2026-10-03")!
        #expect(await model.submit() == .reviewed)
        #expect(rig.api.updateCalls.first?.patch == DiaryPatch(visitedOn: "2026-10-03"))
    }

    @Test func editingWithoutChangesSendsNothing() async {
        let rig = Rig(place: place)
        let model = diaryModel(rig, editing: saved)
        #expect(await model.submit() == .reviewed)
        #expect(rig.api.updateCalls.isEmpty)
    }
}
