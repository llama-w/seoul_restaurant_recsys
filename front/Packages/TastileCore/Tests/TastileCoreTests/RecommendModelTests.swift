import Testing
import Foundation
@testable import TastileCore

@MainActor
struct RecommendModelTests {
    func place(_ id: Int) -> PlaceSummary {
        PlaceSummary(id: id, name: "가게\(id)", category: "KOREAN", lat: 37.5, lng: 127, reviewCount: 3, ratingAvg: 4.0, rank: 1)
    }
    var mapo: RecommendArea { SeoulDistricts.named("마포구")! }
    var gangnam: RecommendArea { SeoulDistricts.named("강남구")! }

    @MainActor struct Rig {
        let api = FakeAPI()
        let tokens: FakeTokenStore
        let areas: FakeAreaStore
        let session: SessionModel
        let model: RecommendModel
        init(token: String? = nil, saved: RecommendArea? = nil) {
            tokens = FakeTokenStore(access: token, refresh: token == nil ? nil : "r", email: token == nil ? nil : "a@b.com")
            areas = FakeAreaStore(saved)
            session = SessionModel(api: api, tokens: tokens)
            model = RecommendModel(api: api, session: session, store: areas)
        }
    }

    @Test func startsWithSeoulWhenNothingIsSaved() {
        #expect(Rig().model.area == SeoulDistricts.all)
    }

    @Test func startsWithTheSavedDistrict() {
        #expect(Rig(saved: mapo).model.area.title == "마포구")
    }

    @Test func startsWithASavedNearbyArea() {
        let near = SeoulDistricts.near(title: "강남역", center: Coordinate(lat: 37.5, lng: 127.0))
        #expect(Rig(saved: near).model.area == near)
    }

    @Test func brokenSavedAreaFallsBackToSeoul() {
        let broken = RecommendArea(title: "부산진구", west: 129, south: 35, east: 129.1, north: 35.1)
        #expect(Rig(saved: broken).model.area == SeoulDistricts.all)
    }

    @Test func choosingMapoSavesAndCallsWithItsBounds() async {
        let rig = Rig()
        rig.model.choose(mapo)
        await waitUntil { rig.api.recommendCalls.count == 1 }
        #expect(rig.api.recommendCalls[0].0 == mapo.bounds)
        #expect(rig.api.recommendCategories[0] == nil)
        #expect(rig.areas.load() == mapo)
        #expect(rig.model.area.chipLabel == "📍 마포구 ▾")
    }

    @Test func choosingAnAreaResultMakesANearbyArea() async {
        let rig = Rig()
        rig.model.choose(SearchItem(type: .area, title: "강남역", subtitle: nil, lat: 37.55, lng: 126.92, place: nil))
        #expect(rig.model.area.title == "강남역 근처")
        #expect(rig.model.area.chipLabel == "📍 강남역 근처 ▾")
        await waitUntil { rig.api.recommendCalls.count == 1 }
        #expect(rig.api.recommendCalls[0].0 == rig.model.area.bounds)
    }

    @Test func stationAndAddressResultsAlsoMakeNearbyAreas() {
        let rig = Rig()
        rig.model.choose(SearchItem(type: .station, title: "홍대입구역", subtitle: nil, lat: 37.55, lng: 126.92, place: nil))
        #expect(rig.model.area.title == "홍대입구역 근처")
        rig.model.choose(SearchItem(type: .address, title: "강남대로 396", subtitle: nil, lat: 37.49, lng: 127.02, place: nil))
        #expect(rig.model.area.title == "강남대로 396 근처")
    }

    @Test func choosingAPlaceResultDoesNothing() async {
        let rig = Rig()
        rig.model.choose(SearchItem(type: .place, title: "비진도", subtitle: nil, lat: 37.5, lng: 127, place: place(1)))
        try? await Task.sleep(for: .milliseconds(30))
        #expect(rig.api.recommendCalls.isEmpty)
        #expect(rig.model.area == SeoulDistricts.all)
    }

    @Test func guestTasteAsksForLoginAndDoesNotCall() async {
        let rig = Rig()
        #expect(rig.model.sort == .popular)
        #expect(rig.model.setSort(.taste) == false)
        try? await Task.sleep(for: .milliseconds(30))
        #expect(rig.api.recommendCalls.isEmpty)
        #expect(rig.model.sort == .popular)
    }

    @Test func loggedInStartsWithTasteAndSendsTheToken() async {
        let rig = Rig(token: "tok")
        #expect(rig.model.sort == .taste)
        #expect(rig.model.title == "내 취향 맛집")
        rig.model.load()
        await waitUntil { rig.api.recommendCalls.count == 1 }
        #expect(rig.api.recommendCalls[0].1 == "tok")
    }

    @Test func popularSendsNoTokenEvenWhenLoggedIn() async {
        let rig = Rig(token: "tok")
        #expect(rig.model.setSort(.popular) == true)
        await waitUntil { rig.api.recommendCalls.count == 1 }
        #expect(rig.api.recommendCalls[0].1 == nil)
        #expect(rig.model.title == "인기 맛집")
    }

    @Test func failureShowsFailedAndRetryUsesTheSameArea() async {
        let rig = Rig(saved: mapo)
        rig.api.recommendHandler = { _, _ in throw APIError.upstream(message: "x") }
        rig.model.load()
        await waitUntil { rig.model.state == .failed }
        #expect(RecommendModel.failedMessage == "추천을 불러오지 못했어요")
        let item = place(1)
        rig.api.recommendHandler = { _, _ in RecommendResult(strategy: .popularity, items: [item]) }
        rig.model.retry()
        await waitUntil { rig.model.state == .loaded([item]) }
        #expect(rig.api.recommendCalls.map(\.0) == [mapo.bounds, mapo.bounds])
    }

    @Test func zeroResultsIsEmpty() async {
        let rig = Rig()
        rig.api.recommendHandler = { _, _ in RecommendResult(strategy: .popularity, items: []) }
        rig.model.load()
        await waitUntil { rig.model.state == .empty }
        #expect(RecommendModel.emptyMessage == "이 동네에는 아직 추천할 곳이 없어요")
    }

    @Test func staleReloadsOnce() async {
        let rig = Rig()
        rig.model.load()
        await waitUntil { rig.api.recommendCalls.count == 1 }
        rig.model.reloadIfStale()
        rig.model.markStale()
        rig.model.reloadIfStale()
        await waitUntil { rig.api.recommendCalls.count == 2 }
        rig.model.reloadIfStale()
        try? await Task.sleep(for: .milliseconds(30))
        #expect(rig.api.recommendCalls.count == 2)
    }

    @Test func sessionChangeReloadsWithTheNewToken() async {
        let rig = Rig()
        rig.model.load()
        await waitUntil { rig.api.recommendCalls.count == 1 }
        rig.model.reloadIfSessionChanged()
        try? await Task.sleep(for: .milliseconds(30))
        #expect(rig.api.recommendCalls.count == 1)
        _ = await rig.session.login(email: "a@b.com", password: "pw123456")
        rig.model.reloadIfSessionChanged()
        await waitUntil { rig.api.recommendCalls.count == 2 }
        #expect(rig.api.recommendCalls[1].1 == "a")
        #expect(rig.model.sort == .taste)
        rig.session.logout()
        rig.model.reloadIfSessionChanged()
        await waitUntil { rig.api.recommendCalls.count == 3 }
        #expect(rig.api.recommendCalls[2].1 == nil)
        #expect(rig.model.sort == .popular)
    }

    @Test func lateResultOfAnOldAreaIsDropped() async {
        let rig = Rig()
        let slow = place(1), fast = place(2)
        let mapoBounds = mapo.bounds
        rig.api.recommendHandler = { bounds, _ in
            if bounds == mapoBounds {
                try? await Task.sleep(for: .milliseconds(80))
                return RecommendResult(strategy: .popularity, items: [slow])
            }
            return RecommendResult(strategy: .popularity, items: [fast])
        }
        rig.model.choose(mapo)
        await waitUntil { rig.api.recommendCalls.count == 1 }
        rig.model.choose(gangnam)
        await waitUntil { rig.model.state == .loaded([fast]) }
        try? await Task.sleep(for: .milliseconds(150))
        #expect(rig.model.state == .loaded([fast]))
    }

    @Test func expiredTokenFallsBackToNoToken() async {
        let rig = Rig(token: "tok")
        let item = place(3)
        rig.api.recommendHandler = { _, token in
            if token != nil { throw APIError.authExpired }
            return RecommendResult(strategy: .popularity, items: [item])
        }
        rig.model.load()
        await waitUntil { rig.model.state == .loaded([item]) }
        #expect(rig.api.recommendCalls.last?.1 == nil)
    }
}
