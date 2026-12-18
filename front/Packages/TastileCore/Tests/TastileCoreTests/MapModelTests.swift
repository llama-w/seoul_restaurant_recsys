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
        #expect(rig.model.sheetTitle == "맛집")
        #expect(rig.model.activeChip == nil)
        let twenty = (1...20).map { Self.place($0, "KOREAN") }
        rig.api.recommendHandler = { _, _ in RecommendResult(strategy: .als, items: twenty) }
        rig.model.reload(bounds: b1)
        await waitUntil { rig.model.strategy == .als }
        #expect(rig.model.sheetTitle == "내 취향 맛집 20")
        #expect(rig.model.activeChip == .personalized)
        rig.api.recommendHandler = { _, _ in RecommendResult(strategy: .popularity, items: twenty) }
        rig.model.reload(bounds: b1)
        await waitUntil { rig.model.strategy == .popularity }
        #expect(rig.model.sheetTitle == "인기 맛집 20")
        #expect(rig.model.activeChip == .popular)
        rig.api.recommendHandler = { _, _ in RecommendResult(strategy: .unknown("hybrid"), items: []) }
        rig.model.reload(bounds: b1)
        await waitUntil { rig.model.strategy == .unknown("hybrid") }
        #expect(rig.model.activeChip == nil)
    }

    @Test func preferenceStrategyIsShownAsMyTaste() async {
        let rig = Rig()
        rig.api.recommendHandler = { _, _ in RecommendResult(strategy: .preference, items: [Self.place(1, "KOREAN")]) }
        rig.model.reload(bounds: b1)
        await waitUntil { rig.model.strategy == .preference }
        #expect(rig.model.sheetTitle == "내 취향 맛집 1")
        #expect(rig.model.activeChip == .personalized)
    }

    @Test func expiredTokenIsRefreshedAndTheMapStaysLoggedIn() async {
        let rig = Rig(token: "tok")
        rig.api.refreshHandler = { _ in TokenPair(accessToken: "tok2", refreshToken: "r2") }
        rig.api.recommendHandler = { _, token in
            if token == "tok" { throw APIError.authExpired }
            return RecommendResult(strategy: .als, items: [])
        }
        rig.model.reload(bounds: b1)
        await waitUntil { rig.model.strategy == .als }
        #expect(rig.api.recommendCalls.map(\.1) == ["tok", "tok2"])
        #expect(rig.session.isLoggedIn && !rig.session.reloginRequired)
        // 갱신은 세션이 바뀐 것이 아니다: 다시 부르지 않는다
        rig.model.reloadIfSessionChanged()
        try? await Task.sleep(for: .milliseconds(30))
        #expect(rig.api.recommendCalls.count == 2)
    }

    @Test func refreshNetworkErrorShowsBannerAndKeepsTokens() async {
        let rig = Rig(token: "tok")
        rig.api.refreshHandler = { _ in throw APIError.network("offline") }
        rig.api.recommendHandler = { _, token in
            if token == "tok" { throw APIError.authExpired }
            return RecommendResult(strategy: .als, items: [])
        }
        rig.model.reload(bounds: b1)
        await waitUntil { rig.model.loadFailed }
        #expect(rig.store.accessToken() == "tok")
        #expect(rig.session.isLoggedIn && !rig.session.reloginRequired)
        #expect(rig.api.recommendCalls.count == 1)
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

    // MARK: 업종 선택 (place-category-recommend.md)

    nonisolated static func place(_ id: Int, _ category: String) -> PlaceSummary {
        PlaceSummary(id: id, name: "가게\(id)", category: category, lat: 37.5, lng: 127, reviewCount: 3, ratingAvg: 4.0, rank: 1)
    }

    @Test func categoryListIsAllPlusElevenCodes() {
        #expect(CategoryLabel.codes.count == 11)
        #expect(CategoryLabel.codes.first == "KOREAN")
        #expect(Set(CategoryLabel.codes).count == 11)
        let rig = Rig()
        #expect(rig.model.selectedCategory == nil)
    }

    @Test func selectingCategoryCallsOnceImmediatelyWithCategoryAndCancelsPrevious() async {
        let rig = Rig()
        let gate = Gate()
        let calls = NSLock()
        nonisolated(unsafe) var n = 0
        rig.api.recommendHandler = { _, _ in
            let i = calls.withLock { n += 1; return n }
            if i == 1 {
                await gate.wait()
                return RecommendResult(strategy: .popularity, items: [Self.place(1, "KOREAN")])
            }
            return RecommendResult(strategy: .popularity, items: [Self.place(2, "JAPANESE")])
        }
        rig.model.reload(bounds: b1)
        await waitUntil { rig.api.recommendCalls.count == 1 }

        rig.model.selectCategory("JAPANESE")
        // 디바운스 없이 바로: 시계를 진행하지 않아도 호출된다
        await waitUntil { rig.model.items.map(\.id) == [2] }
        #expect(rig.clock.pendingSleepers == 0)
        #expect(gate.firstCancelled)
        #expect(rig.api.recommendCalls.count == 2)
        #expect(rig.api.recommendCalls[1].0 == b1)
        #expect(rig.api.recommendCategories == [nil, "JAPANESE"])
        #expect(rig.model.selectedCategory == "JAPANESE")
        gate.open()
        try? await Task.sleep(for: .milliseconds(30))
        #expect(rig.model.items.map(\.id) == [2])
    }

    @Test func selectionIsKeptAfterCameraMove() async {
        let rig = Rig()
        rig.model.reload(bounds: b1)
        rig.model.selectCategory("CHINESE")
        await waitUntil { rig.api.recommendCalls.count >= 1 && rig.api.recommendCategories.last == "CHINESE" }
        rig.model.cameraIdle(bounds: b2)
        await waitUntil { rig.clock.pendingSleepers == 1 }
        rig.clock.advance(by: .milliseconds(300))
        await waitUntil { rig.api.recommendCalls.last?.0 == b2 }
        #expect(rig.api.recommendCategories.last == "CHINESE")
        #expect(rig.model.selectedCategory == "CHINESE")
    }

    @Test func tappingSelectedCategoryAgainGoesBackToAll() async {
        let rig = Rig()
        rig.model.reload(bounds: b1)
        await waitUntil { rig.api.recommendCalls.count == 1 }
        rig.model.selectCategory("KOREAN")
        await waitUntil { rig.api.recommendCalls.count == 2 }
        rig.model.selectCategory("KOREAN")
        await waitUntil { rig.api.recommendCalls.count == 3 }
        #expect(rig.model.selectedCategory == nil)
        #expect(rig.api.recommendCategories == [nil, "KOREAN", nil])
    }

    @Test func selectingAllExplicitlyClearsCategory() async {
        let rig = Rig()
        rig.model.reload(bounds: b1)
        rig.model.selectCategory("KOREAN")
        await waitUntil { rig.api.recommendCategories.last == "KOREAN" }
        rig.model.selectCategory(nil)
        await waitUntil { rig.api.recommendCategories.count >= 2 && rig.api.recommendCategories.last == nil }
        #expect(rig.model.selectedCategory == nil)
    }

    @Test func authExpiredFallbackKeepsCategory() async {
        let rig = Rig(token: "tok")
        rig.api.recommendHandler = { _, token in
            if token != nil { throw APIError.authExpired }
            return RecommendResult(strategy: .popularity, items: [Self.place(5, "JAPANESE")])
        }
        rig.model.selectCategory("JAPANESE") // 경계가 아직 없으니 부르지 않는다
        #expect(rig.api.recommendCalls.isEmpty)
        rig.model.reload(bounds: b1)
        await waitUntil { rig.model.items.count == 1 }
        #expect(rig.api.recommendCalls.map(\.1) == ["tok", nil])
        #expect(rig.api.recommendCategories == ["JAPANESE", "JAPANESE"])
        #expect(rig.model.selectedCategory == "JAPANESE")
    }

    @Test func titleShowsCategoryAndActualCount() async {
        let rig = Rig()
        rig.api.recommendHandler = { _, _ in RecommendResult(strategy: .als, items: (1...12).map { Self.place($0, "KOREAN") }) }
        rig.model.reload(bounds: b1)
        rig.model.selectCategory("KOREAN")
        await waitUntil { rig.api.recommendCategories.last == "KOREAN" && rig.model.items.count == 12 }
        try? await Task.sleep(for: .milliseconds(20))
        #expect(rig.model.sheetTitle == "내 취향 맛집 12")
        #expect(rig.model.sheetSubtitle == "이 지도 안 · 한식")
        rig.api.recommendHandler = { _, _ in RecommendResult(strategy: .popularity, items: [Self.place(1, "CAFE")]) }
        rig.model.selectCategory("CAFE")
        await waitUntil { rig.model.strategy == .popularity }
        #expect(rig.model.sheetTitle == "인기 맛집 1")
        #expect(rig.model.sheetSubtitle == "이 지도 안 · 카페/디저트")
        #expect(rig.model.emptyMessage == nil)
    }

    @Test func emptyResultShowsEmptyMessageAndClearsPins() async {
        let rig = Rig()
        rig.api.recommendHandler = { _, _ in RecommendResult(strategy: .als, items: [Self.place(1, "KOREAN")]) }
        rig.model.reload(bounds: b1)
        await waitUntil { rig.model.items.count == 1 }
        #expect(rig.model.emptyMessage == nil)
        rig.api.recommendHandler = { _, _ in RecommendResult(strategy: .als, items: []) }
        rig.model.selectCategory("KOREAN")
        await waitUntil { rig.model.items.isEmpty }
        #expect(rig.model.emptyMessage == "이 지역에는 한식이 없어요 🥲")
        rig.model.selectCategory("FASTFOOD")
        await waitUntil { rig.model.emptyMessage == "이 지역에는 패스트푸드가 없어요 🥲" }
        #expect(rig.model.items.isEmpty)
    }

    @Test func emptyMessageParticleFollowsFinalConsonant() {
        #expect(CategoryLabel.emptyMessage(for: "KOREAN") == "이 지역에는 한식이 없어요 🥲")
        #expect(CategoryLabel.emptyMessage(for: "CHICKEN") == "이 지역에는 치킨이 없어요 🥲")
        #expect(CategoryLabel.emptyMessage(for: "CAFE") == "이 지역에는 카페/디저트가 없어요 🥲")
        #expect(CategoryLabel.emptyMessage(for: "ETC") == "이 지역에는 기타가 없어요 🥲")
    }

    /// (2026-12-11) 고른 핀을 보이게 하려고 앱이 옮긴 카메라는 추천을 다시 부르지 않는다. 그 뒤 사용자 이동은 부른다
    @Test func cameraMovedForSelectionDoesNotReload() async {
        let rig = Rig()
        rig.model.cameraIdle(bounds: b1, movedForSelection: true)
        try? await Task.sleep(for: .milliseconds(30))
        rig.clock.advance(by: .seconds(1))
        try? await Task.sleep(for: .milliseconds(30))
        #expect(rig.api.recommendCalls.isEmpty)

        rig.model.cameraIdle(bounds: b2)
        await waitUntil { rig.clock.pendingSleepers == 1 }
        rig.clock.advance(by: .milliseconds(300))
        await waitUntil { rig.api.recommendCalls.count >= 1 }
        #expect(rig.api.recommendCalls.count == 1)
        #expect(rig.api.recommendCalls[0].0 == b2)
    }

    /// 선택 이동 뒤 바로 부르는 경우(리뷰 등록 뒤 등)는 옮겨진 화면 경계를 쓴다
    @Test func cameraMovedForSelectionUpdatesBoundsForLaterReload() async {
        let rig = Rig()
        rig.model.reload(bounds: b1)
        await waitUntil { rig.api.recommendCalls.count == 1 }
        rig.model.cameraIdle(bounds: b2, movedForSelection: true)
        rig.model.reload()
        await waitUntil { rig.api.recommendCalls.count == 2 }
        #expect(rig.api.recommendCalls[1].0 == b2)
    }

    /// 리뷰 등록 뒤: 토스트를 켜고 디바운스 없이 1번 다시 부른다
    @Test func reviewedShowsToastAndReloadsOnce() async {
        let rig = Rig()
        rig.model.reload(bounds: b1)
        await waitUntil { rig.api.recommendCalls.count == 1 }
        rig.model.reviewed()
        #expect(rig.model.toast == "리뷰를 남겼어요")
        await waitUntil { rig.api.recommendCalls.count == 2 }
        try? await Task.sleep(for: .milliseconds(30))
        #expect(rig.api.recommendCalls.count == 2)
        rig.model.dismissToast()
        #expect(rig.model.toast == nil)
    }

    // MARK: 즐겨찾기를 바꾼 뒤 지도로 돌아오면 다시 부른다 (place-bookmarks.md)

    @Test func staleMapReloadsOnceWhenShownAgain() async {
        let rig = Rig(token: "tok")
        rig.model.reload(bounds: b1)
        await waitUntil { rig.api.recommendCalls.count == 1 }
        rig.model.reloadIfStale()
        try? await Task.sleep(for: .milliseconds(30))
        #expect(rig.api.recommendCalls.count == 1) // 바뀐 것이 없으면 부르지 않는다

        rig.model.markStale()
        rig.model.reloadIfStale()
        await waitUntil { rig.api.recommendCalls.count == 2 }
        #expect(rig.api.recommendCalls[1].0 == b1)
        rig.model.reloadIfStale()
        try? await Task.sleep(for: .milliseconds(30))
        #expect(rig.api.recommendCalls.count == 2)
    }

    // ---- 지도 점 (spec/features/front-map-dots.md)

    func at(_ id: Int, lat: Double = 37.5, lng: Double = 127) -> PlaceSummary {
        PlaceSummary(id: id, name: "가게\(id)", category: "KOREAN", lat: lat, lng: lng, reviewCount: 0, ratingAvg: nil, rank: id)
    }

    func loaded(_ items: [PlaceSummary]) async -> Rig {
        let rig = Rig()
        rig.api.recommendHandler = { _, _ in RecommendResult(strategy: .popularity, items: items) }
        rig.model.reload(bounds: b1)
        await waitUntil { rig.model.items.count == items.count }
        return rig
    }

    @Test func selectedPlaceIsDrawnOutsideTheClusters() async {
        let rig = await loaded([at(1), at(2), at(3)])
        #expect(rig.model.clusteredItems.map(\.id) == [1, 2, 3])
        #expect(rig.model.selectedItem == nil)
        rig.model.select(placeId: 2)
        #expect(rig.model.clusteredItems.map(\.id) == [1, 3])
        #expect(rig.model.selectedItem?.id == 2)
    }

    @Test func tappingAClusterBelowMaxZoomZoomsInTwoLevels() async {
        let rig = await loaded([at(1), at(2)])
        #expect(rig.model.clusterTapped(ids: [1, 2], zoom: 15, maxZoom: 21) == .zoom(to: 17))
        #expect(rig.model.clusterTapped(ids: [1, 2], zoom: 20, maxZoom: 21) == .zoom(to: 21))
        #expect(rig.model.listItems.map(\.id) == [1, 2])
        #expect(!rig.model.isListNarrowed)
    }

    @Test func tappingAClusterAtMaxZoomNarrowsTheListToItsPlacesInRankOrder() async {
        let rig = await loaded([at(1), at(2), at(3), at(4)])
        #expect(rig.model.clusterTapped(ids: [4, 2], zoom: 21, maxZoom: 21) == .showList)
        #expect(rig.model.listItems.map(\.id) == [2, 4])
        #expect(rig.model.isListNarrowed)
        // 지도 점과 고른 가게는 그대로다
        #expect(rig.model.clusteredItems.map(\.id) == [1, 2, 3, 4])
    }

    @Test func narrowedListTitleCountsOnlyThePlacesThere() async {
        let rig = await loaded([at(1), at(2), at(3), at(4)])
        let whole = rig.model.sheetTitle
        _ = rig.model.clusterTapped(ids: [4, 2], zoom: 21, maxZoom: 21)
        #expect(rig.model.sheetTitle == "이 자리 가게 2")
        #expect(rig.model.sheetSubtitle == nil)
        rig.model.userMovedMap()
        #expect(rig.model.sheetTitle == whole)
    }

    @Test func movingTheMapBringsTheWholeListBack() async {
        let rig = await loaded([at(1), at(2), at(3)])
        _ = rig.model.clusterTapped(ids: [1, 2], zoom: 21, maxZoom: 21)
        rig.model.userMovedMap()
        #expect(rig.model.listItems.map(\.id) == [1, 2, 3])
        #expect(!rig.model.isListNarrowed)
    }

    @Test func newResultsBringTheWholeListBack() async {
        let rig = await loaded([at(1), at(2), at(3)])
        _ = rig.model.clusterTapped(ids: [1, 2], zoom: 21, maxZoom: 21)
        let next = [at(7), at(8)]
        rig.api.recommendHandler = { _, _ in RecommendResult(strategy: .popularity, items: next) }
        rig.model.reload()
        await waitUntil { rig.model.items.first?.id == 7 }
        #expect(rig.model.listItems.map(\.id) == [7, 8])
    }

    @Test func tasteChipOpensLoginOnlyForGuests() {
        #expect(Rig().model.tasteChipNeedsLogin)
        #expect(!Rig(token: "t").model.tasteChipNeedsLogin)
    }

    @Test func afterLoggingInFromTheTasteChipTheMapReloadsWithTheToken() async {
        let rig = Rig()
        rig.api.recommendHandler = { _, token in RecommendResult(strategy: token == nil ? .popularity : .preference, items: []) }
        rig.model.reload(bounds: b1)
        await waitUntil { rig.model.strategy == .popularity }
        #expect(rig.model.tasteChipNeedsLogin)
        rig.api.loginResult = .success(TokenPair(accessToken: "new", refreshToken: "r"))
        _ = await rig.session.login(email: "a@b.com", password: "pass1234word")
        rig.model.reloadIfSessionChanged()
        await waitUntil { rig.model.strategy == .preference }
        #expect(rig.api.recommendCalls.last?.1 == "new")
        #expect(rig.api.recommendCalls.last?.0 == b1)
    }

    // MARK: 지도 홈 다시 만들기 (front-map-home-redesign.md)

    @Test func subtitleIsThisMapAndAppendsTheCategory() async {
        let rig = Rig()
        rig.api.recommendHandler = { _, _ in RecommendResult(strategy: .popularity, items: [Self.place(1, "KOREAN")]) }
        rig.model.reload(bounds: b1)
        await waitUntil { rig.model.items.count == 1 }
        #expect(rig.model.sheetSubtitle == "이 지도 안")
        rig.model.selectCategory("KOREAN")
        await waitUntil { rig.api.recommendCategories.last == "KOREAN" }
        try? await Task.sleep(for: .milliseconds(20))
        #expect(rig.model.sheetSubtitle == "이 지도 안 · 한식")
    }

    @Test func emptyStateOffersShowAllOnlyWithACategoryAndShowAllReloads() async {
        let rig = Rig()
        rig.api.recommendHandler = { _, _ in RecommendResult(strategy: .popularity, items: []) }
        rig.model.reload(bounds: b1)
        await waitUntil { rig.model.strategy == .popularity }
        #expect(!rig.model.canShowAllCategories)
        rig.model.selectCategory("KOREAN")
        await waitUntil { rig.model.emptyMessage != nil }
        #expect(rig.model.canShowAllCategories)
        let calls = rig.api.recommendCalls.count
        rig.model.showAllCategories()
        #expect(rig.model.selectedCategory == nil)
        await waitUntil { rig.api.recommendCalls.count > calls }
        #expect(rig.api.recommendCategories.last == .some(nil))
        await waitUntil { !rig.model.canShowAllCategories }
    }

    @Test func isLoadingUntilTheFirstResponseEvenIfItFails() async {
        let rig = Rig()
        #expect(rig.model.isLoading)
        rig.api.recommendHandler = { _, _ in throw APIError.upstream(message: "HTTP 502") }
        rig.model.reload(bounds: b1)
        await waitUntil { rig.model.loadFailed }
        #expect(!rig.model.isLoading)

        let ok = Rig()
        ok.api.recommendHandler = { _, _ in RecommendResult(strategy: .popularity, items: []) }
        ok.model.reload(bounds: b1)
        await waitUntil { ok.model.strategy != nil }
        #expect(!ok.model.isLoading)
    }

    @Test func reloginAlertComesBeforeLoadFailedAlert() async {
        let rig = Rig(token: "tok")
        #expect(rig.model.alert == nil)
        rig.api.recommendHandler = { _, _ in throw APIError.upstream(message: "HTTP 502") }
        rig.model.reload(bounds: b1)
        await waitUntil { rig.model.loadFailed }
        #expect(rig.model.alert == .loadFailed)
        rig.session.expire()
        #expect(rig.model.alert == .relogin)
    }

    @Test func guestSortIsAlwaysPopularAndTasteNeedsLogin() async {
        let guest = Rig()
        #expect(guest.model.activeSort == .popular)
        #expect(guest.model.tasteChipNeedsLogin)
        let member = Rig(token: "t")
        #expect(member.model.activeSort == .personalized)
        member.api.recommendHandler = { _, _ in RecommendResult(strategy: .popularity, items: []) }
        member.model.reload(bounds: b1)
        await waitUntil { member.model.strategy == .popularity }
        #expect(member.model.activeSort == .popular)
    }
}
