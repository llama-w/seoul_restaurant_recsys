import Testing
import Foundation
@testable import TastileCore

/// 즐겨찾기 (spec/features/place-bookmarks.md "화면"): 즉시 표시 → 실패 시 복구, 연속 누름은 마지막 상태, 로그아웃하면 비움.
@MainActor
struct BookmarkModelTests {
    func place(_ id: Int) -> PlaceSummary {
        PlaceSummary(id: id, name: "가게\(id)", category: "KOREAN", lat: 37.5, lng: 127, reviewCount: 0, ratingAvg: nil)
    }

    @MainActor final class Rig {
        let api = FakeAPI()
        let store: FakeTokenStore
        let session: SessionModel
        let model: BookmarkModel
        var changedSignals = 0
        init(token: String? = "t") {
            store = FakeTokenStore(access: token, refresh: token == nil ? nil : "r", email: token == nil ? nil : "a@b.com")
            session = SessionModel(api: api, tokens: store)
            var model: BookmarkModel!
            model = BookmarkModel(api: api, session: session, onChanged: {})
            self.model = model
            model.onChanged = { [unowned self] in self.changedSignals += 1 }
        }
    }

    @Test func loadFillsSavedListInServerOrder() async {
        let rig = Rig()
        rig.api.bookmarksResult = .success([place(3), place(1)])
        await rig.model.load()
        #expect(rig.model.items.map(\.id) == [3, 1])
        #expect(rig.model.isSaved(1))
        #expect(!rig.model.isSaved(2))
        #expect(rig.api.bookmarkListTokens == ["t"])
    }

    @Test func tapShowsSavedImmediatelyThenSaves() async {
        let rig = Rig()
        let gate = Gate()
        rig.api.bookmarkHandler = { _, _ in await gate.wait() }
        let task = Task { await rig.model.toggle(place(7)) }
        await waitUntil { rig.api.bookmarkCalls.count == 1 }
        #expect(rig.model.isSaved(7)) // 서버 응답 전에 이미 채워져 있다
        #expect(rig.model.items.map(\.id) == [7])
        await gate.open()
        #expect(await task.value == .done)
        #expect(rig.api.bookmarkCalls.map(\.saved) == [true])
        #expect(rig.api.bookmarkCalls[0].placeId == 7)
        #expect(rig.api.bookmarkCalls[0].token == "t")
        #expect(rig.model.message == nil)
        #expect(rig.changedSignals == 1)
    }

    @Test func failedSaveRestoresAndShowsMessage() async {
        let rig = Rig()
        rig.api.bookmarkHandler = { _, _ in throw APIError.upstream(message: "HTTP 500") }
        #expect(await rig.model.toggle(place(7)) == nil)
        #expect(!rig.model.isSaved(7))
        #expect(rig.model.items.isEmpty)
        #expect(rig.model.message == "저장하지 못했어요")
        #expect(rig.changedSignals == 0)
    }

    @Test func failedRemoveRestoresAtSamePosition() async {
        let rig = Rig()
        rig.api.bookmarksResult = .success([place(3), place(2), place(1)])
        await rig.model.load()
        rig.api.bookmarkHandler = { _, _ in throw APIError.network("offline") }
        #expect(await rig.model.toggle(place(2)) == nil)
        #expect(rig.model.isSaved(2))
        #expect(rig.model.items.map(\.id) == [3, 2, 1])
        #expect(rig.model.message == "저장하지 못했어요")
    }

    @Test func removeTakesItOutOfTheListAtOnce() async {
        let rig = Rig()
        rig.api.bookmarksResult = .success([place(3), place(2)])
        await rig.model.load()
        #expect(await rig.model.toggle(place(3)) == .done)
        #expect(rig.model.items.map(\.id) == [2])
        #expect(rig.api.bookmarkCalls.map(\.saved) == [false])
    }

    @Test func savedAgainMovesToTheTop() async {
        let rig = Rig()
        rig.api.bookmarksResult = .success([place(3), place(2)])
        await rig.model.load()
        _ = await rig.model.toggle(place(2))
        _ = await rig.model.toggle(place(2))
        #expect(rig.model.items.map(\.id) == [2, 3])
    }

    @Test func rapidTapsEndInTheLastState() async {
        let rig = Rig()
        let gate = Gate()
        rig.api.bookmarkHandler = { _, _ in await gate.wait() }
        // 저장 → 해제 → 저장: 첫 요청이 끝나기 전에 두 번 더 누른다
        let first = Task { await rig.model.toggle(place(7)) }
        await waitUntil { rig.api.bookmarkCalls.count == 1 }
        #expect(await rig.model.toggle(place(7)) == .done)
        #expect(!rig.model.isSaved(7))
        #expect(await rig.model.toggle(place(7)) == .done)
        #expect(rig.model.isSaved(7))
        await gate.open()
        _ = await first.value
        // 첫 요청(저장)이 끝났을 때 원하는 상태도 저장이라 더 보내지 않는다
        #expect(rig.api.bookmarkCalls.map(\.saved) == [true])
        #expect(rig.model.isSaved(7))
    }

    @Test func rapidTapsSendTheLastStateWhenItDiffers() async {
        let rig = Rig()
        let gate = Gate()
        rig.api.bookmarkHandler = { _, saved in if saved { await gate.wait() } }
        let first = Task { await rig.model.toggle(place(7)) }
        await waitUntil { rig.api.bookmarkCalls.count == 1 }
        _ = await rig.model.toggle(place(7)) // 해제를 원한다
        await gate.open()
        _ = await first.value
        #expect(rig.api.bookmarkCalls.map(\.saved) == [true, false])
        #expect(!rig.model.isSaved(7))
        #expect(rig.model.items.isEmpty)
    }

    @Test func notLoggedInAsksForLoginWithoutCalling() async {
        let rig = Rig(token: nil)
        #expect(await rig.model.toggle(place(7)) == .loginRequired)
        #expect(!rig.model.isSaved(7))
        #expect(rig.api.bookmarkCalls.isEmpty)
    }

    @Test func expiredLoginRestoresAndAsksForLogin() async {
        let rig = Rig()
        rig.api.bookmarkHandler = { _, _ in throw APIError.authExpired }
        #expect(await rig.model.toggle(place(7)) == .loginRequired)
        #expect(!rig.model.isSaved(7))
    }

    @Test func logoutClears() async {
        let rig = Rig()
        rig.api.bookmarksResult = .success([place(3)])
        await rig.model.load()
        rig.session.logout()
        await rig.model.load()
        #expect(rig.model.items.isEmpty)
        #expect(!rig.model.isSaved(3))
        #expect(rig.api.bookmarkListTokens == ["t"]) // 로그아웃 상태에서는 부르지 않는다
    }

    @Test func requestFinishingAfterLogoutDoesNotRefill() async {
        let rig = Rig()
        let gate = Gate()
        rig.api.bookmarkHandler = { _, _ in await gate.wait() }
        let task = Task { await rig.model.toggle(place(7)) }
        await waitUntil { rig.api.bookmarkCalls.count == 1 }
        rig.session.logout()
        await rig.model.load()
        await gate.open()
        _ = await task.value
        #expect(!rig.model.isSaved(7))
        #expect(rig.model.items.isEmpty)
    }

    @Test func failedLoadKeepsListAndShowsFailure() async {
        let rig = Rig()
        rig.api.bookmarksResult = .success([place(3)])
        await rig.model.load()
        rig.api.bookmarksResult = .failure(.network("offline"))
        await rig.model.load()
        #expect(rig.model.items.map(\.id) == [3])
        #expect(rig.model.loadFailed)
    }
}
