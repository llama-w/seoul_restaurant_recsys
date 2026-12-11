import Testing
import Foundation
@testable import TastileCore

/// 위치 포트 대역: 권한 답과 위치를 테스트가 정한다. `location == nil`이면 위치가 오지 않는다(시간 초과 확인용).
@MainActor
final class FakeLocation: LocationProvider {
    var authorization: LocationAuthorization
    var grantOnRequest: Bool
    var location: Coordinate?
    private(set) var authRequests = 0
    private(set) var locationRequests = 0
    private var pending: [CheckedContinuation<Coordinate?, Never>] = []

    init(authorization: LocationAuthorization = .notDetermined, grantOnRequest: Bool = true, location: Coordinate? = nil) {
        self.authorization = authorization
        self.grantOnRequest = grantOnRequest
        self.location = location
    }

    func requestAuthorization() async -> Bool {
        authRequests += 1
        if authorization == .notDetermined { authorization = grantOnRequest ? .allowed : .denied }
        return authorization == .allowed
    }

    func currentLocation() async -> Coordinate? {
        locationRequests += 1
        if let location { return location }
        return await withCheckedContinuation { pending.append($0) }
    }

    /// 기다리던 요청에 늦게 위치를 준다
    func deliver(_ c: Coordinate) {
        let waiting = pending
        pending = []
        waiting.forEach { $0.resume(returning: c) }
    }
}

@MainActor
struct LocationModelTests {
    let gangnam = Coordinate(lat: 37.4979, lng: 127.0276)
    let tokyo = Coordinate(lat: 35.6812, lng: 139.7671)
    let suwon = Coordinate(lat: 37.2660, lng: 127.0001)
    let bupyeong = Coordinate(lat: 37.4895, lng: 126.7245)
    let busan = Coordinate(lat: 35.1796, lng: 129.0756)

    @MainActor struct Rig {
        let api = FakeAPI()
        let clock = ManualClock()
        let map: MapModel
        let provider: FakeLocation
        let model: LocationModel
        init(_ provider: FakeLocation) {
            self.provider = provider
            map = MapModel(api: api, session: SessionModel(api: api, tokens: FakeTokenStore()), clock: clock)
            model = LocationModel(map: map, provider: provider, clock: clock)
        }
    }

    @Test func capitalAreaRange() {
        #expect(isInCapitalArea(Coordinate(lat: 37.5665, lng: 126.9780)))
        #expect(isInCapitalArea(suwon))
        #expect(isInCapitalArea(bupyeong))
        #expect(isInCapitalArea(Coordinate(lat: 36.89, lng: 125.9)))
        #expect(isInCapitalArea(Coordinate(lat: 38.23, lng: 127.81)))
        #expect(!isInCapitalArea(Coordinate(lat: 37.97, lng: 124.71))) // 백령도
        #expect(!isInCapitalArea(Coordinate(lat: 38.24, lng: 127.0)))
        #expect(!isInCapitalArea(Coordinate(lat: 37.5, lng: 127.82)))
        #expect(!isInCapitalArea(busan))
        #expect(!isInCapitalArea(tokyo))
    }

    @Test(arguments: [(37.2660, 127.0001), (37.4895, 126.7245)])
    func allowedInSuwonOrBupyeongStartsAtMyLocation(lat: Double, lng: Double) async {
        let here = Coordinate(lat: lat, lng: lng)
        let rig = Rig(FakeLocation(location: here))
        await rig.model.start()
        #expect(rig.map.cameraRequest?.center == here)
        #expect(rig.model.notice == nil)
    }

    @Test func busanStaysAtCityHallWithNotice() async {
        let rig = Rig(FakeLocation(location: busan))
        await rig.model.start()
        #expect(rig.map.cameraRequest == nil)
        #expect(rig.model.notice == "지금은 서울·경기·인천만 볼 수 있어요")
    }

    @Test func allowedInSeoulStartsAtMyLocationZoom15WithDot() async {
        let rig = Rig(FakeLocation(location: gangnam))
        await rig.model.start()
        #expect(rig.provider.authRequests == 1)
        #expect(rig.map.cameraRequest?.center == gangnam)
        #expect(rig.map.cameraRequest?.zoom == 15)
        #expect(rig.map.myLocation == gangnam)
        #expect(rig.model.notice == nil)
    }

    @Test func deniedStaysAtCityHallWithoutNotice() async {
        let rig = Rig(FakeLocation(grantOnRequest: false, location: gangnam))
        await rig.model.start()
        #expect(rig.map.cameraRequest == nil)
        #expect(rig.provider.locationRequests == 0)
        #expect(rig.model.notice == nil)
    }

    @Test func noLocationWithinFiveSecondsStaysAtCityHall() async {
        let rig = Rig(FakeLocation(authorization: .allowed))
        let started = Task { await rig.model.start() }
        await waitUntil { rig.clock.pendingSleepers == 1 }
        rig.clock.advance(by: .milliseconds(4999))
        try? await Task.sleep(for: .milliseconds(20))
        #expect(rig.clock.pendingSleepers == 1)
        rig.clock.advance(by: .milliseconds(1))
        await started.value
        rig.provider.deliver(gangnam) // 늦게 와도 옮기지 않는다
        try? await Task.sleep(for: .milliseconds(20))
        #expect(rig.map.cameraRequest == nil)
        #expect(rig.model.notice == nil)
    }

    @Test func locationBeforeTimeoutCancelsTheTimer() async {
        let rig = Rig(FakeLocation(authorization: .allowed))
        let started = Task { await rig.model.start() }
        await waitUntil { rig.clock.pendingSleepers == 1 && rig.provider.locationRequests == 1 }
        rig.provider.deliver(gangnam)
        await started.value
        #expect(rig.map.cameraRequest?.center == gangnam)
        await waitUntil { rig.clock.pendingSleepers == 0 }
        #expect(rig.clock.pendingSleepers == 0)
    }

    @Test func outsideSeoulStaysAtCityHallAndShowsNoticeOnce() async {
        let rig = Rig(FakeLocation(location: tokyo))
        await rig.model.start()
        #expect(rig.map.cameraRequest == nil)
        #expect(rig.map.myLocation == nil)
        #expect(rig.model.notice == "지금은 서울·경기·인천만 볼 수 있어요")
        rig.model.dismissNotice()
        await rig.model.start() // 두 번째 start 는 아무것도 하지 않는다
        #expect(rig.model.notice == nil)
        #expect(rig.provider.authRequests == 1)
    }

    @Test func userMovedWhileWaitingIsNotInterrupted() async {
        let rig = Rig(FakeLocation(authorization: .allowed))
        let started = Task { await rig.model.start() }
        await waitUntil { rig.provider.locationRequests == 1 }
        rig.map.userMovedMap()
        rig.provider.deliver(gangnam)
        await started.value
        #expect(rig.map.cameraRequest == nil)
    }

    @Test func searchMoveWhileWaitingIsNotInterrupted() async {
        let rig = Rig(FakeLocation(authorization: .allowed))
        let started = Task { await rig.model.start() }
        await waitUntil { rig.provider.locationRequests == 1 }
        let station = Coordinate(lat: 37.5572, lng: 126.9245)
        rig.map.moveTo(station, zoom: 15, byUser: true)
        rig.provider.deliver(gangnam)
        await started.value
        #expect(rig.map.cameraRequest?.center == station)
    }

    @Test func buttonWhenDeniedAsksToOpenSettings() async {
        let rig = Rig(FakeLocation(authorization: .denied, location: gangnam))
        await rig.model.locateMe()
        #expect(rig.model.showsSettingsPrompt)
        #expect(rig.map.cameraRequest == nil)
        rig.model.dismissSettingsPrompt()
        #expect(!rig.model.showsSettingsPrompt)
    }

    @Test func buttonWhenAllowedMovesToMyLocationWithDot() async {
        let rig = Rig(FakeLocation(authorization: .allowed, location: gangnam))
        await rig.model.locateMe()
        #expect(rig.map.cameraRequest?.center == gangnam)
        #expect(rig.map.cameraRequest?.zoom == 15)
        #expect(rig.map.myLocation == gangnam)
        #expect(!rig.model.showsSettingsPrompt)
    }

    @Test func buttonMovesEvenAfterUserMoved() async {
        let rig = Rig(FakeLocation(authorization: .allowed, location: gangnam))
        rig.map.userMovedMap()
        await rig.model.locateMe()
        #expect(rig.map.cameraRequest?.center == gangnam)
    }

    @Test func buttonOutsideSeoulShowsNoticeWithoutMoving() async {
        let rig = Rig(FakeLocation(authorization: .allowed, location: tokyo))
        await rig.model.locateMe()
        #expect(rig.map.cameraRequest == nil)
        #expect(rig.model.notice == "지금은 서울·경기·인천만 볼 수 있어요")
    }
}

@MainActor
struct MapMoveTests {
    let b1 = Bounds(west: 127.02, south: 37.49, east: 127.04, north: 37.51)

    @Test func moveToRequestsCameraWithoutCallingAndTheNextIdleCallsOnce() async {
        let api = FakeAPI()
        let clock = ManualClock()
        let map = MapModel(api: api, session: SessionModel(api: api, tokens: FakeTokenStore()), clock: clock)
        map.moveTo(Coordinate(lat: 37.4979, lng: 127.0276), zoom: 15, byUser: true)
        let first = map.cameraRequest
        #expect(first?.zoom == 15)
        try? await Task.sleep(for: .milliseconds(20))
        #expect(api.recommendCalls.isEmpty)

        map.cameraIdle(bounds: b1) // 지도가 옮긴 뒤 멈춤
        await waitUntil { clock.pendingSleepers == 1 }
        clock.advance(by: .milliseconds(300))
        await waitUntil { api.recommendCalls.count == 1 }
        try? await Task.sleep(for: .milliseconds(20))
        #expect(api.recommendCalls.count == 1)
        #expect(api.recommendCalls[0].0 == b1)

        map.moveTo(Coordinate(lat: 37.4979, lng: 127.0276), zoom: 15, byUser: true)
        #expect(map.cameraRequest?.id != first?.id) // 같은 곳을 다시 골라도 새 요청
    }

    @Test func moveKeepsSelectedCategory() async {
        let api = FakeAPI()
        let clock = ManualClock()
        let map = MapModel(api: api, session: SessionModel(api: api, tokens: FakeTokenStore()), clock: clock)
        map.selectCategory("CAFE")
        map.moveTo(Coordinate(lat: 37.5, lng: 127.0), zoom: 17, byUser: true)
        map.cameraIdle(bounds: b1)
        await waitUntil { clock.pendingSleepers == 1 }
        clock.advance(by: .milliseconds(300))
        await waitUntil { api.recommendCategories.count >= 1 }
        #expect(api.recommendCategories.last == "CAFE")
        #expect(map.selectedCategory == "CAFE")
    }

    @Test func userMoveFlagOnlyFromGestureOrUserMove() {
        let api = FakeAPI()
        let map = MapModel(api: api, session: SessionModel(api: api, tokens: FakeTokenStore()))
        #expect(!map.hasUserMoved)
        map.moveTo(Coordinate(lat: 37.5, lng: 127.0), zoom: 15, byUser: false)
        #expect(!map.hasUserMoved)
        map.moveTo(Coordinate(lat: 37.5, lng: 127.0), zoom: 15, byUser: true)
        #expect(map.hasUserMoved)
    }
}
