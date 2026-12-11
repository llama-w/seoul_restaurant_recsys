import Foundation
import Observation

public enum LocationAuthorization: Equatable, Sendable { case notDetermined, allowed, denied }

/// 위치 포트 (앱에서는 CoreLocation, 앱 사용 중에만). 좌표는 저장하지 않는다.
@MainActor
public protocol LocationProvider: AnyObject {
    var authorization: LocationAuthorization { get }
    /// 정해지지 않았으면 권한을 묻고 답을 기다린다. 허용이면 참.
    func requestAuthorization() async -> Bool
    /// 현재 위치 한 번. 실패하면 nil.
    func currentLocation() async -> Coordinate?
}

/// 데이터가 있는 수도권(서울·경기·인천) 범위: 위도 36.89~38.23, 경도 125.9~127.81 (경계 포함). 백령·연평 등 먼 섬은 밖이다.
public func isInCapitalArea(_ c: Coordinate) -> Bool {
    (36.89...38.23).contains(c.lat) && (125.9...127.81).contains(c.lng)
}

/// 시작 위치와 내 위치 버튼. 지도는 서울시청에서 시작하고, 조건이 맞을 때만 내 위치로 옮긴다.
@MainActor @Observable
public final class LocationModel {
    public static let zoom: Double = 15
    public static let outsideAreaNotice = "지금은 서울·경기·인천만 볼 수 있어요"

    /// 수도권 밖일 때 한 번 보여 줄 문구
    public private(set) var notice: String?
    /// 권한이 거부된 채로 버튼을 눌렀을 때 설정으로 가는 안내
    public private(set) var showsSettingsPrompt = false

    private let map: MapModel
    private let provider: LocationProvider
    private let clock: Clock
    private let timeout: Duration
    private var started = false

    public init(map: MapModel, provider: LocationProvider, clock: Clock = SystemClock(), timeout: Duration = .seconds(5)) {
        self.map = map
        self.provider = provider
        self.clock = clock
        self.timeout = timeout
    }

    /// 앱을 켤 때 한 번: 권한을 묻고, 허용이면 [timeout] 안에 받은 수도권 안 위치로 옮긴다.
    /// 거부·시간 초과·수도권 밖이면 그대로(시청), 수도권 밖이면 안내. 기다리는 동안 사용자가 움직였으면 끼어들지 않는다.
    public func start() async {
        guard !started else { return }
        started = true
        guard await provider.requestAuthorization() else { return }
        guard let here = await locate(), !map.hasUserMoved else { return }
        apply(here)
    }

    /// 내 위치 버튼: 거부면 설정 안내, 아니면 (필요하면 권한을 묻고) 현재 위치로 옮긴다.
    public func locateMe() async {
        if provider.authorization == .denied {
            showsSettingsPrompt = true
            return
        }
        guard await provider.requestAuthorization(), let here = await locate() else { return }
        apply(here)
    }

    public func dismissNotice() { notice = nil }

    public func dismissSettingsPrompt() { showsSettingsPrompt = false }

    private func apply(_ here: Coordinate) {
        guard isInCapitalArea(here) else {
            notice = Self.outsideAreaNotice
            return
        }
        map.showMyLocation(here)
        map.moveTo(here, zoom: Self.zoom, byUser: false)
    }

    /// 위치와 시간 초과 중 먼저 오는 것. 시간 초과면 nil이고 늦게 온 위치는 버린다.
    private func locate() async -> Coordinate? {
        let race = Race()
        return await withCheckedContinuation { (cont: CheckedContinuation<Coordinate?, Never>) in
            race.cont = cont
            let timer = Task { [clock, timeout] in
                do { try await clock.sleep(for: timeout) } catch { return }
                race.finish(nil)
            }
            race.timer = timer
            Task { race.finish(await self.provider.currentLocation()) }
        }
    }

    @MainActor
    private final class Race {
        var cont: CheckedContinuation<Coordinate?, Never>?
        var timer: Task<Void, Never>?

        func finish(_ value: Coordinate?) {
            guard let c = cont else { return }
            cont = nil
            timer?.cancel()
            c.resume(returning: value)
        }
    }
}
