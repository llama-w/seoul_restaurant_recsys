import CoreLocation
import TastileCore

/// 위치 포트의 CoreLocation 어댑터 (앱 사용 중에만, 한 번씩 요청). 좌표는 저장하지 않는다.
@MainActor
final class CoreLocationProvider: NSObject, LocationProvider {
    private let manager = CLLocationManager()
    private var authWaiters: [CheckedContinuation<Bool, Never>] = []
    private var locationWaiters: [CheckedContinuation<Coordinate?, Never>] = []

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
    }

    var authorization: LocationAuthorization { Self.map(manager.authorizationStatus) }

    func requestAuthorization() async -> Bool {
        switch authorization {
        case .allowed: return true
        case .denied: return false
        case .notDetermined:
            return await withCheckedContinuation { cont in
                authWaiters.append(cont)
                if authWaiters.count == 1 { manager.requestWhenInUseAuthorization() }
            }
        }
    }

    func currentLocation() async -> Coordinate? {
        await withCheckedContinuation { cont in
            locationWaiters.append(cont)
            if locationWaiters.count == 1 { manager.requestLocation() }
        }
    }

    nonisolated private static func map(_ status: CLAuthorizationStatus) -> LocationAuthorization {
        switch status {
        case .authorizedWhenInUse, .authorizedAlways: .allowed
        case .denied, .restricted: .denied
        default: .notDetermined
        }
    }

    private func authorizationChanged(_ status: LocationAuthorization) {
        guard status != .notDetermined else { return }
        let waiters = authWaiters
        authWaiters = []
        waiters.forEach { $0.resume(returning: status == .allowed) }
    }

    private func finishLocation(_ coordinate: Coordinate?) {
        let waiters = locationWaiters
        locationWaiters = []
        waiters.forEach { $0.resume(returning: coordinate) }
    }
}

extension CoreLocationProvider: CLLocationManagerDelegate {
    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = Self.map(manager.authorizationStatus)
        Task { @MainActor in self.authorizationChanged(status) }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        let c = locations.last.map { Coordinate(lat: $0.coordinate.latitude, lng: $0.coordinate.longitude) }
        Task { @MainActor in self.finishLocation(c) }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        Task { @MainActor in self.finishLocation(nil) }
    }
}
