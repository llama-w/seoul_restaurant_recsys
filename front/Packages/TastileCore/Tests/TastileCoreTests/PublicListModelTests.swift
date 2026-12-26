import Foundation
import Testing
@testable import TastileCore

/// 둘러보기·상세·좋아요·신고·프로필의 화면 상태 (place-public-lists.md "앱").
@MainActor
struct PublicListModelTests {
    private let api = FakeAPI()

    private func session(token: String? = "t") -> SessionModel {
        SessionModel(api: api, tokens: FakeTokenStore(access: token), webAuth: FakeWebAuth(.failure(WebAuthCancelled())))
    }

    private nonisolated static func card(_ id: Int, likes: Int = 0) -> PublicListCard {
        PublicListCard(folderId: id, name: "l\(id)", emoji: "📁", owner: ListOwner(userId: 7, nickname: "판다"),
                       placeCount: 1, likeCount: likes, categories: [])
    }

    private nonisolated static func page(_ ids: [Int], next: String? = nil) -> PublicListPage {
        PublicListPage(items: ids.map { card($0) }, nextCursor: next)
    }

    private nonisolated static func detail(likes: Int = 4, liked: Bool = false, mine: Bool = false) -> PublicListDetail {
        PublicListDetail(folderId: 3, name: "부산", emoji: "🧳", owner: ListOwner(userId: 7, nickname: "판다"),
                         likeCount: likes, liked: liked, mine: mine, places: [])
    }

    // MARK: 둘러보기

    @Test func firstAppearanceLoadsPopularAndAGuestCanBrowse() async {
        api.listPageHandler = { _, _ in Self.page([1, 2]) }
        let lists = PublicListsModel(api: api)
        #expect(lists.state == .loading)
        await lists.appear()
        await lists.appear() // 다시 보여도 바뀐 것이 없으면 그대로
        #expect(lists.state == .loaded)
        #expect(lists.cards.map(\.folderId) == [1, 2])
        #expect(api.listPageCalls.map(\.sort) == [.popular])
    }

    /// 맛집 리스트 탭이 보이는 채로 공개 폴더를 바꾸면(추천 카드 하트) 화면이 이 값을 보고 다시 받는다
    @Test func markStaleBumpsChangeCountAndTheNextAppearReloads() async {
        api.listPageHandler = { _, _ in Self.page([1]) }
        let lists = PublicListsModel(api: api)
        await lists.appear()
        #expect(lists.changeCount == 0)
        lists.markStale()
        #expect(lists.changeCount == 1)
        await lists.appear()
        #expect(api.listPageCalls.count == 2)
    }

    @Test func nextPageIsAppendedWithoutDuplicates() async {
        api.listPageHandler = { _, cursor in
            cursor == nil ? Self.page([1, 2], next: "c1") : Self.page([2, 3])
        }
        let lists = PublicListsModel(api: api)
        await lists.appear()
        await lists.loadMore()
        #expect(lists.cards.map(\.folderId) == [1, 2, 3])
        await lists.loadMore() // 다음 쪽이 없다
        #expect(api.listPageCalls.map(\.cursor) == [nil, "c1"])
    }

    @Test func aPageOfOnlyDuplicatesContinuesToTheNextOne() async {
        api.listPageHandler = { _, cursor in
            switch cursor {
            case nil: Self.page([1], next: "c1")
            case "c1": Self.page([1], next: "c2")
            default: Self.page([2])
            }
        }
        let lists = PublicListsModel(api: api)
        await lists.appear()
        await lists.loadMore()
        #expect(lists.cards.map(\.folderId) == [1, 2])
    }

    @Test func failedNextPageKeepsCardsAndCanBeRetried() async {
        api.listPageHandler = { _, cursor in
            if cursor != nil { throw APIError.network("x") }
            return Self.page([1], next: "c1")
        }
        let lists = PublicListsModel(api: api)
        await lists.appear()
        await lists.loadMore()
        #expect(lists.moreFailed)
        #expect(lists.cards.count == 1)
        api.listPageHandler = { _, _ in Self.page([2]) }
        await lists.loadMore()
        #expect(!lists.moreFailed)
        #expect(lists.cards.map(\.folderId) == [1, 2])
    }

    @Test func failureAndEmptyAreDifferentStatesAndAFailedListReloadsOnReturn() async {
        api.listPageHandler = { _, _ in throw APIError.upstream(message: "x") }
        let lists = PublicListsModel(api: api)
        await lists.appear()
        #expect(lists.state == .failed)
        api.listPageHandler = { _, _ in Self.page([]) }
        await lists.appear()
        #expect(lists.state == .empty)
    }

    @Test func aFailedRefreshKeepsTheCards() async {
        api.listPageHandler = { _, _ in Self.page([1]) }
        let lists = PublicListsModel(api: api)
        await lists.appear()
        api.listPageHandler = { _, _ in throw APIError.network("x") }
        await lists.load()
        #expect(lists.state == .loaded)
        #expect(lists.cards.count == 1)
    }

    @Test func changingTheSortReloadsAndDropsTheLateAnswerOfTheOldSort() async {
        let gate = ManualClock()
        api.listPageHandler = { sort, _ in
            if sort == .popular {
                try await gate.sleep(for: .seconds(1))
                return Self.page([1])
            }
            return Self.page([2])
        }
        let lists = PublicListsModel(api: api)
        let slow = Task { await lists.appear() }
        await waitUntil { gate.pendingSleepers == 1 }
        await lists.select(.recent)
        gate.advance(by: .seconds(1))
        await slow.value
        #expect(lists.sort == .recent)
        #expect(lists.cards.map(\.folderId) == [2])
    }

    @Test func aStaleListIsReloadedWhenItAppearsAgain() async {
        api.listPageHandler = { _, _ in Self.page([1]) }
        let lists = PublicListsModel(api: api)
        await lists.appear()
        lists.markStale()
        api.listPageHandler = { _, _ in Self.page([9]) }
        await lists.appear()
        #expect(lists.cards.map(\.folderId) == [9])
    }

    @Test func changingAFolderTellsTheBrowseList() async {
        var changes = 0
        let folders = FolderModel(api: api, session: session(), onPlaceSaved: {}, onChanged: { changes += 1 })
        _ = await folders.create(name: "a", emoji: "📁", visibility: .public)
        _ = await folders.update(id: 1, name: "a", emoji: "📁", visibility: .private)
        _ = await folders.delete(id: 1)
        folders.pick(PlaceSummary(id: 9, name: "국수", category: "KOREAN", lat: 37.5, lng: 127, reviewCount: 0, ratingAvg: nil))
        await folders.toggle(folderId: 1)
        #expect(changes == 4)
        api.folderError = .upstream(message: "x")
        _ = await folders.delete(id: 1)
        #expect(changes == 4)
    }

    // MARK: 좋아요

    private func likes(token: String? = "t") -> PublicLikesModel {
        PublicLikesModel(api: api, session: session(token: token))
    }

    private func loaded(_ likes: PublicLikesModel, count: Int = 4, liked: Bool = false) {
        likes.received(folderId: 3, liked: liked, likeCount: count, since: likes.version(3))
    }

    @Test func aGuestIsSentToLoginAndNothingChanges() async {
        let model = likes(token: nil)
        loaded(model)
        #expect(await model.toggle(folderId: 3) == .loginRequired)
        #expect(model.state(3) == ListLikeState(folderId: 3, liked: false, likeCount: 4))
        #expect(api.listLikeCalls.isEmpty)
    }

    @Test func likeShowsAtOnceThenTakesTheServerCount() async {
        let gate = ManualClock()
        api.listLikeHandler = { id, liked in
            try await gate.sleep(for: .seconds(1))
            return ListLikeState(folderId: id, liked: liked, likeCount: 11)
        }
        let model = likes()
        var counts: [Int] = []
        model.onChanged = { _, count in counts.append(count) }
        loaded(model)
        let task = Task { await model.toggle(folderId: 3) }
        await waitUntil { gate.pendingSleepers == 1 }
        #expect(model.state(3) == ListLikeState(folderId: 3, liked: true, likeCount: 5))
        #expect(model.pendingCount(3) == 5)
        gate.advance(by: .seconds(1))
        #expect(await task.value == .done)
        #expect(model.state(3)?.likeCount == 11)
        #expect(model.pendingCount(3) == nil)
        #expect(counts == [11])
    }

    @Test func aFailedLikeGoesBackWithAMessage() async {
        api.listLikeHandler = { _, _ in throw APIError.upstream(message: "x") }
        let model = likes()
        loaded(model)
        _ = await model.toggle(folderId: 3)
        #expect(model.state(3) == ListLikeState(folderId: 3, liked: false, likeCount: 4))
        #expect(model.message == PublicLikesModel.failureMessage)
    }

    @Test func tappingWhileSendingEndsWithTheLastTapOnTheServer() async {
        let gate = ManualClock()
        api.listLikeHandler = { id, liked in
            try await gate.sleep(for: .seconds(1))
            return ListLikeState(folderId: id, liked: liked, likeCount: liked ? 5 : 4)
        }
        let model = likes()
        loaded(model)
        let first = Task { await model.toggle(folderId: 3) }
        await waitUntil { gate.pendingSleepers == 1 }
        _ = await model.toggle(folderId: 3) // 취소
        _ = await model.toggle(folderId: 3) // 다시 좋아요
        _ = await model.toggle(folderId: 3) // 취소
        #expect(model.state(3) == ListLikeState(folderId: 3, liked: false, likeCount: 4))
        #expect(api.listLikeCalls.count == 1) // 한 번에 하나만 보낸다
        gate.advance(by: .seconds(1))
        await waitUntil { gate.pendingSleepers == 1 }
        gate.advance(by: .seconds(1))
        _ = await first.value
        #expect(api.listLikeCalls.map(\.liked) == [true, false])
        #expect(model.state(3) == ListLikeState(folderId: 3, liked: false, likeCount: 4))
    }

    @Test func anOlderServerAnswerDoesNotOverwriteANewerLike() async {
        let model = likes()
        loaded(model)
        let before = model.version(3)
        _ = await model.toggle(folderId: 3)
        model.received(folderId: 3, liked: false, likeCount: 4, since: before)
        #expect(model.state(3)?.liked == true)
    }

    @Test func anotherLoginForgetsTheLikes() async {
        let session = session()
        let model = PublicLikesModel(api: api, session: session)
        model.received(folderId: 3, liked: true, likeCount: 5, since: 0)
        session.logout()
        #expect(model.state(3) == nil)
    }

    @Test func aPendingLikeOfTheOldLoginDoesNotBlockTheNewLogin() async {
        let gate = ManualClock()
        api.listLikeHandler = { id, liked in
            try await gate.sleep(for: .seconds(1))
            return ListLikeState(folderId: id, liked: liked, likeCount: 5)
        }
        let session = session()
        let model = PublicLikesModel(api: api, session: session)
        loaded(model)
        let old = Task { await model.toggle(folderId: 3) }
        await waitUntil { gate.pendingSleepers == 1 }
        session.logout()
        session.pasteDevToken("other")
        let before = model.version(3) // 새 로그인이 상세 조회를 보낸 뒤 앞 요청이 끝난다
        loaded(model)
        #expect(model.state(3) == ListLikeState(folderId: 3, liked: false, likeCount: 4))
        gate.advance(by: .seconds(1))
        _ = await old.value
        model.received(folderId: 3, liked: false, likeCount: 6, since: before)
        #expect(model.state(3)?.likeCount == 6)
        api.listLikeHandler = { id, liked in ListLikeState(folderId: id, liked: liked, likeCount: 7) }
        #expect(await model.toggle(folderId: 3) == .done)
        #expect(model.state(3) == ListLikeState(folderId: 3, liked: true, likeCount: 7))
    }

    // MARK: 상세와 신고

    private func detailModel(token: String? = "t") -> (PublicListDetailModel, PublicLikesModel, SessionModel) {
        let session = session(token: token)
        let likes = PublicLikesModel(api: api, session: session)
        return (PublicListDetailModel(folderId: 3, api: api, session: session, likes: likes), likes, session)
    }

    @Test func detailLoadsForGuestsAndFillsTheLikeState() async {
        api.listDetailHandler = { _, _ in Self.detail(likes: 4) }
        let (model, likes, _) = detailModel(token: nil)
        await model.load()
        #expect(model.state == .loaded)
        #expect(model.detail?.name == "부산")
        #expect(likes.state(3)?.likeCount == 4)
        #expect(api.listDetailTokens == [nil])
    }

    @Test func aMissingListAndAFailureAreDifferent() async {
        api.listDetailHandler = { _, _ in throw APIError.client(errorCode: "PLACE_LIST_NOT_FOUND", message: "x") }
        let (model, _, _) = detailModel()
        await model.load()
        #expect(model.state == .notFound)
        api.listDetailHandler = { _, _ in throw APIError.network("x") }
        await model.load()
        #expect(model.state == .failed)
    }

    @Test func anExpiredTokenWithoutRefreshLeavesTheScreenToReload() async {
        api.listDetailHandler = { _, token in
            if token != nil { throw APIError.authExpired }
            return Self.detail()
        }
        let (model, _, session) = detailModel()
        await model.load()
        #expect(!session.isLoggedIn)
        await model.load() // 화면이 `revision` 변화를 보고 다시 부른다
        #expect(model.state == .loaded)
    }

    @Test func reportNeedsLoginAndTellsTheResult() async {
        let (guest, _, _) = detailModel(token: nil)
        #expect(await guest.report() == .loginRequired)
        #expect(api.reportCalls.isEmpty)

        let (model, _, _) = detailModel()
        var reported = 0
        model.onReported = { reported += 1 }
        #expect(await model.report() == .done)
        #expect(model.notice == PublicListDetailModel.reportedMessage)
        #expect(api.reportCalls == [3])
        #expect(reported == 1)

        api.reportError = .upstream(message: "x")
        #expect(await model.report() == nil)
        #expect(model.notice == PublicListDetailModel.reportFailureMessage)
    }

    // MARK: 프로필

    @Test func profileLoadsOrSaysThereIsNothing() async {
        api.profileResult = .success(PublicProfile(userId: 7, nickname: "맛집러", level: 1, styleTitles: [],
                                                   popularTitles: [], likeCount: 0, lists: [Self.card(1)]))
        let model = PublicProfileModel(userId: 7, api: api)
        await model.load()
        #expect(model.state == .loaded)
        #expect(model.profile?.title == "맛집러님의 맛집")
        api.profileResult = .failure(.client(errorCode: "PLACE_PROFILE_NOT_FOUND", message: "x"))
        await model.load()
        #expect(model.state == .notFound)
        #expect(model.profile == nil)
    }
}
