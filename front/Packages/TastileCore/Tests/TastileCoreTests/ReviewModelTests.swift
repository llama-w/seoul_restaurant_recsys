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

    @Test func submitIsDisabledUntilARatingIsChosen() {
        let rig = Rig(place: place)
        #expect(rig.model.rating == nil)
        #expect(!rig.model.canSubmit)
        rig.model.rating = 4
        #expect(rig.model.canSubmit)
    }

    @Test func createdSendsOneRefreshSignal() async {
        let rig = Rig(place: place)
        rig.model.rating = 5
        rig.model.content = "  맛있어요  "
        let outcome = await rig.model.submit()
        #expect(outcome == .reviewed)
        #expect(rig.reviewedSignals == 1)
        #expect(rig.api.reviewCalls.count == 1)
        #expect(rig.api.reviewCalls[0].0 == 913)
        #expect(rig.api.reviewCalls[0].1 == ReviewDraft(rating: 5, content: "맛있어요"))
        #expect(rig.api.reviewCalls[0].2 == "t")
        #expect(rig.model.message == nil)
    }

    @Test func duplicateShowsMessageWithoutSignal() async {
        let rig = Rig(place: place)
        rig.api.reviewResult = .failure(.client(errorCode: "PLACE_REVIEW_DUPLICATE", message: "x"))
        rig.model.rating = 4
        let outcome = await rig.model.submit()
        #expect(outcome == nil)
        #expect(rig.model.message == "이미 리뷰를 남긴 곳이에요")
        #expect(rig.reviewedSignals == 0)
    }

    @Test func otherErrorCodesMapToFixedMessages() async {
        let cases: [(APIError, String)] = [
            (.client(errorCode: "PLACE_RESTAURANT_NOT_FOUND", message: "x"), "문을 닫았거나 없는 가게예요"),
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

    @Test func ratingCaptionFollowsTheDesign() {
        #expect(ReviewModel.caption(for: nil) == "별을 눌러 평점을 골라 주세요")
        #expect(ReviewModel.caption(for: 1) == "1점 · 아쉬웠어요")
        #expect(ReviewModel.caption(for: 2) == "2점 · 조금 부족해요")
        #expect(ReviewModel.caption(for: 3) == "3점 · 괜찮았어요")
        #expect(ReviewModel.caption(for: 4) == "4점 · 맛있어요!")
        #expect(ReviewModel.caption(for: 5) == "5점 · 최고예요!")
    }

    @Test func secondSubmitWhileSendingIsIgnored() async {
        let rig = Rig(place: place)
        rig.model.rating = 5
        async let first = rig.model.submit()
        async let second = rig.model.submit()
        _ = await (first, second)
        #expect(rig.api.reviewCalls.count == 1)
    }
}
