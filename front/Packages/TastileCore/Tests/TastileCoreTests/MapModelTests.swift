import Testing
import Foundation
@testable import TastileCore

@MainActor
struct MapModelTests {
    let b1 = Bounds(west: 126.97, south: 37.56, east: 126.99, north: 37.57)
    let b2 = Bounds(west: 126.98, south: 37.57, east: 127.00, north: 37.58)
    let b3 = Bounds(west: 126.99, south: 37.58, east: 127.01, north: 37.59)

    func place(_ id: Int) -> PlaceSummary {
        PlaceSummary(id: id, name: "가게\(id)", category: "KOREAN", lat: 37.5, lng: 127, reviewCount: 3, ratingAvg: 4.0, rank: 1)
    }

    @MainActor struct Rig {
        let api = FakeAPI()
        let store: FakeTokenStore
        let clock = ManualClock()
        let session: SessionModel
        let model: MapModel
        init(token: String? = nil) {
            store = FakeTokenStore(access: token, refresh: token == nil ? nil : "r", email: token == nil ? nil : "a@b.com")
            session = SessionModel(api: api, tokens: store)
            model = MapModel(api: api, session: session, clock: clock)
        }
    }

    @Test func debouncesBurstsIntoOneCallWithLastBounds() async {
        let rig = Rig()
        rig.model.cameraIdle(bounds: b1)
        await waitUntil { rig.clock.pendingSleepers == 1 }
        rig.clock.advance(by: .milliseconds(100))
        rig.model.cameraIdle(bounds: b2)
        await waitUntil { rig.clock.pendingSleepers == 1 }
        rig.clock.advance(by: .milliseconds(100))
        rig.model.cameraIdle(bounds: b3)
        await waitUntil { rig.clock.pendingSleepers == 1 }
        rig.clock.advance(by: .milliseconds(300))
        await waitUntil { rig.api.recommendCalls.count >= 1 }
        try? await Task.sleep(for: .milliseconds(30))
        #expect(rig.api.recommendCalls.count == 1)
        #expect(rig.api.recommendCalls[0].0 == b3)
    }

    @Test func unusableBoundsMakeNoCall() async {
        let rig = Rig()
        rig.model.cameraIdle(bounds: Bounds(west: 126.97, south: 37.56, east: 126.99, north: 37.56))
        try? await Task.sleep(for: .milliseconds(30))
        #expect(rig.clock.pendingSleepers == 0)
        rig.clock.advance(by: .seconds(1))
        try? await Task.sleep(for: .milliseconds(30))
        #expect(rig.api.recommendCalls.isEmpty)
    }

    /// 첫 요청 안에서 취소가 관찰되는지와, 늦게 온 첫 응답이 무시되는지 본다.
    final class Gate: @unchecked Sendable {
        private let lock = NSLock()
        private var cont: CheckedContinuation<Void, Never>?
        private(set) var firstCancelled = false
        func wait() async {
            await withTaskCancellationHandler {
                await withCheckedContinuation { c in lock.withLock { cont = c } }
            } onCancel: { lock.withLock { firstCancelled = true } }
        }
        func open() { lock.withLock { let c = cont; cont = nil; return c }?.resume() }
    }

    @Test func newMoveCancelsInFlightRequestAndIgnoresItsLateResult() async {
        let rig = Rig()
        let gate = Gate()
        let calls = NSLock()
        nonisolated(unsafe) var n = 0
        rig.api.recommendHandler = { _, _ in
            let i = calls.withLock { n += 1; return n }
            if i == 1 {
                await gate.wait()
                return RecommendResult(strategy: .popularity, items: [PlaceSummary(id: 1, name: "첫째", category: "CAFE", lat: 0, lng: 0, reviewCount: 0, ratingAvg: nil, rank: 1)])
            }
            return RecommendResult(strategy: .als, items: [PlaceSummary(id: 2, name: "둘째", category: "CAFE", lat: 0, lng: 0, reviewCount: 0, ratingAvg: nil, rank: 1)])
        }
        rig.model.cameraIdle(bounds: b1)
        await waitUntil { rig.clock.pendingSleepers == 1 }
        rig.clock.advance(by: .milliseconds(300))
        await waitUntil { rig.api.recommendCalls.count == 1 }

        rig.model.cameraIdle(bounds: b2)
        await waitUntil { rig.clock.pendingSleepers == 1 }
        rig.clock.advance(by: .milliseconds(300))
        await waitUntil { rig.model.items.map(\.id) == [2] }
        #expect(gate.firstCancelled)

        gate.open()
        try? await Task.sleep(for: .milliseconds(50))
        #expect(rig.model.items.map(\.id) == [2])
        #expect(rig.model.strategy == .als)
    }

    @Test func authExpiredLogsOutAndRetriesOnceWithoutToken() async {
        let rig = Rig(token: "tok")
        rig.api.recommendHandler = { _, token in
            if token != nil { throw APIError.authExpired }
            return RecommendResult(strategy: .popularity, items: [PlaceSummary(id: 5, name: "x", category: "ETC", lat: 0, lng: 0, reviewCount: 0, ratingAvg: nil, rank: 1)])
        }
        rig.model.cameraIdle(bounds: b1)
        await waitUntil { rig.clock.pendingSleepers == 1 }
        rig.clock.advance(by: .milliseconds(300))
        await waitUntil { rig.model.items.count == 1 }
        #expect(rig.store.accessToken() == nil)
        #expect(!rig.session.isLoggedIn)
        #expect(rig.session.reloginRequired)
        #expect(rig.api.recommendCalls.count == 2)
        #expect(rig.api.recommendCalls[1].1 == nil)
        #expect(rig.model.strategy == .popularity)
        #expect(!rig.model.loadFailed)
    }

    @Test func upstreamErrorKeepsPreviousItemsAndRaisesBanner() async {
        let rig = Rig()
        rig.api.recommendHandler = { _, _ in RecommendResult(strategy: .popularity, items: [PlaceSummary(id: 9, name: "y", category: "ETC", lat: 0, lng: 0, reviewCount: 0, ratingAvg: nil, rank: 1)]) }
        rig.model.cameraIdle(bounds: b1)
        await waitUntil { rig.clock.pendingSleepers == 1 }
        rig.clock.advance(by: .milliseconds(300))
        await waitUntil { rig.model.items.count == 1 }

        rig.api.recommendHandler = { _, _ in throw APIError.upstream(message: "HTTP 502") }
        rig.model.cameraIdle(bounds: b2)
        await waitUntil { rig.clock.pendingSleepers == 1 }
        rig.clock.advance(by: .milliseconds(300))
        await waitUntil { rig.model.loadFailed }
        #expect(rig.model.items.map(\.id) == [9])

        // 다시 시도: 디바운스 없이 마지막 경계로 즉시 호출, 성공하면 배너가 꺼진다
        rig.api.recommendHandler = { _, _ in RecommendResult(strategy: .als, items: []) }
        rig.model.retry()
        await waitUntil { !rig.model.loadFailed }
        #expect(rig.api.recommendCalls.last?.0 == b2)
        #expect(rig.model.strategy == .als)
    }

    @Test func titleAndChipFollowStrategy() async {
        let rig = Rig()
        #expect(rig.model.sheetTitle == "서울 맛집")
        #expect(rig.model.activeChip == nil)
        rig.api.recommendHandler = { _, _ in RecommendResult(strategy: .als, items: []) }
        rig.model.reload(bounds: b1)
        await waitUntil { rig.model.strategy == .als }
        #expect(rig.model.sheetTitle == "내 취향 서울 맛집 20")
        #expect(rig.model.activeChip == .personalized)
        rig.api.recommendHandler = { _, _ in RecommendResult(strategy: .popularity, items: []) }
        rig.model.reload(bounds: b1)
        await waitUntil { rig.model.strategy == .popularity }
        #expect(rig.model.sheetTitle == "인기 서울 맛집 20")
        #expect(rig.model.activeChip == .popular)
        rig.api.recommendHandler = { _, _ in RecommendResult(strategy: .unknown("hybrid"), items: []) }
        rig.model.reload(bounds: b1)
        await waitUntil { rig.model.strategy == .unknown("hybrid") }
        #expect(rig.model.activeChip == nil)
    }

    @Test func selectionIsKeptForKnownIdsOnly() {
        let rig = Rig()
        rig.model.select(placeId: 3)
        #expect(rig.model.selectedPlaceId == 3)
        rig.model.select(placeId: nil)
        #expect(rig.model.selectedPlaceId == nil)
    }

    // T6: 로그인·로그아웃·토큰 변경 뒤 지도는 새 상태로 다시 불러온다
    @Test func sessionChangeReloadsWithNewTokenImmediately() async {
        let rig = Rig()
        rig.model.reload(bounds: b1)
        await waitUntil { rig.api.recommendCalls.count == 1 }
        #expect(rig.api.recommendCalls[0].1 == nil)

        _ = await rig.session.login(email: "a@b.com", password: "pw123456")
        rig.model.reloadIfSessionChanged()
        await waitUntil { rig.api.recommendCalls.count == 2 }
        #expect(rig.api.recommendCalls[1].0 == b1)
        #expect(rig.api.recommendCalls[1].1 == "a")

        rig.session.pasteDevToken("dev")
        rig.model.reloadIfSessionChanged()
        await waitUntil { rig.api.recommendCalls.count == 3 }
        #expect(rig.api.recommendCalls[2].1 == "dev")

        rig.session.logout()
        rig.model.reloadIfSessionChanged()
        await waitUntil { rig.api.recommendCalls.count == 4 }
        #expect(rig.api.recommendCalls[3].1 == nil)
    }

    @Test func sameSessionDoesNotReload() async {
        let rig = Rig(token: "tok")
        rig.model.reload(bounds: b1)
        await waitUntil { rig.api.recommendCalls.count == 1 }
        rig.model.reloadIfSessionChanged()
        try? await Task.sleep(for: .milliseconds(30))
        #expect(rig.api.recommendCalls.count == 1)
    }

    @Test func noBoundsYetMeansNoReloadOnSessionChange() async {
        let rig = Rig()
        rig.session.pasteDevToken("dev")
        rig.model.reloadIfSessionChanged()
        try? await Task.sleep(for: .milliseconds(30))
        #expect(rig.api.recommendCalls.isEmpty)
    }

    /// 만료 분기가 이미 토큰 없이 다시 불렀으므로, 세션 변경 신호가 와도 한 번 더 부르지 않는다.
    @Test func expiryFallbackIsNotFollowedByAnotherReload() async {
        let rig = Rig(token: "tok")
        rig.api.recommendHandler = { _, token in
            if token != nil { throw APIError.authExpired }
            return RecommendResult(strategy: .popularity, items: [])
        }
        rig.model.reload(bounds: b1)
        await waitUntil { rig.model.strategy == .popularity }
        rig.model.reloadIfSessionChanged()
        try? await Task.sleep(for: .milliseconds(30))
        #expect(rig.api.recommendCalls.count == 2)
    }
}
