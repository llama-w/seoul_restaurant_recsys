import Foundation
import Observation

/// 지도 홈 상태. 카메라가 멈추면 300ms 디바운스 후 추천을 부르고, 새 이동이 오면 이전 요청을 취소한다.
@MainActor @Observable
public final class MapModel {
    public enum Chip: Equatable, Sendable { case personalized, popular }

    /// 앱이 지도에 요청한 카메라 이동 (검색 결과, 내 위치). 같은 곳이라도 `id`가 바뀌면 다시 옮긴다.
    public struct CameraRequest: Equatable, Sendable {
        public let id: Int
        public let center: Coordinate
        public let zoom: Double
    }

    public private(set) var items: [PlaceSummary] = []
    public private(set) var strategy: Strategy?
    /// 5xx·연결 실패 배너 ("추천을 불러오지 못했어요"). 직전 결과는 지우지 않는다.
    public private(set) var loadFailed = false
    public private(set) var selectedPlaceId: Int?
    /// 고른 업종 코드 (nil = 전체). 앱을 다시 켜면 전체.
    public private(set) var selectedCategory: String?
    /// 리뷰 등록 뒤 지도에 잠깐 보일 문구 ("리뷰를 남겼어요")
    public private(set) var toast: String?
    /// 지도 어댑터가 따라 옮길 마지막 카메라 요청. 옮긴 뒤 멈추면 `cameraIdle`로 추천을 한 번 부른다.
    public private(set) var cameraRequest: CameraRequest?
    /// 파란 점으로 보일 내 위치 (저장하거나 서버로 보내지 않는다)
    public private(set) var myLocation: Coordinate?
    /// 사용자가 지도를 직접 움직였거나 검색 결과로 옮겼는지 (시작 위치가 끼어들지 않게)
    public private(set) var hasUserMoved = false
    /// 지금 보이는 결과를 부를 때 쓴 업종 (제목·빈 문구는 이 값을 따른다)
    private var loadedCategory: String?

    private let api: TastileAPI
    private let session: SessionModel
    private let clock: Clock
    private let debounce: Duration
    private var task: Task<Void, Never>?
    private var lastBounds: Bounds?
    /// 마지막으로 보낸 추천 요청의 토큰 (만료 분기면 nil). 세션이 바뀌었는지 판단한다.
    private var requestedToken: String?
    /// 즐겨찾기가 바뀌어 지도로 돌아오면 다시 불러야 한다
    private var stale = false

    public init(api: TastileAPI, session: SessionModel, clock: Clock = SystemClock(),
                debounce: Duration = .milliseconds(300)) {
        self.api = api
        self.session = session
        self.clock = clock
        self.debounce = debounce
    }

    public var activeChip: Chip? {
        switch strategy {
        case .als?, .preference?: .personalized
        case .popularity?: .popular
        default: nil
        }
    }

    public var sheetTitle: String {
        guard let code = loadedCategory else {
            switch strategy {
            case .als?, .preference?: return "내 취향 맛집 20"
            case .popularity?: return "인기 맛집 20"
            default: return "맛집"
            }
        }
        let name = CategoryLabel.label(for: code)
        switch strategy {
        case .als?, .preference?: return "내 취향 \(name) 맛집 \(items.count)"
        case .popularity?: return "인기 \(name) 맛집 \(items.count)"
        default: return "\(name) 맛집 \(items.count)"
        }
    }

    /// 업종을 골랐는데 결과가 0개일 때 시트 문구 (그 밖에는 nil)
    public var emptyMessage: String? {
        guard let code = loadedCategory, strategy != nil, items.isEmpty else { return nil }
        return CategoryLabel.emptyMessage(for: code)
    }

    /// 업종 줄을 눌렀을 때. 고른 업종을 다시 누르면 전체. 디바운스 없이 바로 다시 부른다.
    public func selectCategory(_ code: String?) {
        selectedCategory = code == selectedCategory ? nil : code
        reload()
    }

    /// 카메라 이동이 끝났을 때. 쓸 수 없는 경계면 아무것도 하지 않는다.
    /// `movedForSelection`: 고른 핀이 시트에 가리지 않게 앱이 옮긴 이동이면 참. 경계만 기억하고 다시 부르지 않는다
    /// (고른 항목이 결과에서 사라지지 않게).
    public func cameraIdle(bounds: Bounds, movedForSelection: Bool = false) {
        guard isUsableBounds(bounds) else { return }
        lastBounds = bounds
        if movedForSelection { return }
        task?.cancel()
        task = Task { [clock, debounce] in
            do { try await clock.sleep(for: debounce) } catch { return }
            await self.load(bounds)
        }
    }

    /// 디바운스 없이 바로 부른다 (리뷰 등록 뒤, 로그아웃 뒤, 처음 진입).
    public func reload(bounds: Bounds? = nil) {
        guard let target = bounds ?? lastBounds, isUsableBounds(target) else { return }
        lastBounds = target
        stale = false
        task?.cancel()
        task = Task { await self.load(target) }
    }

    public func retry() { reload() }

    /// 로그인·로그아웃·토큰 변경 뒤: 마지막 요청과 토큰이 다르면 마지막 경계로 바로 다시 부른다.
    public func reloadIfSessionChanged() {
        guard lastBounds != nil, session.accessToken != requestedToken else { return }
        reload()
    }

    /// 즐겨찾기를 바꿨을 때 (place-bookmarks.md): 지금 부르지 않고, 지도로 돌아오면(`reloadIfStale`) 한 번 부른다.
    public func markStale() { stale = true }

    /// 지도가 다시 보일 때: 즐겨찾기가 바뀌었으면 마지막 경계로 바로 다시 부른다.
    public func reloadIfStale() {
        guard stale else { return }
        reload()
    }

    public func select(placeId: Int?) { selectedPlaceId = placeId }

    /// 지도를 `center`, `zoom`으로 옮겨 달라고 요청한다. 여기서는 부르지 않고, 옮긴 뒤 멈춘 `cameraIdle`이 한 번 부른다.
    /// `byUser`: 검색 결과처럼 사용자가 고른 이동이면 참 (시작 위치가 이후에 끼어들지 않는다).
    public func moveTo(_ center: Coordinate, zoom: Double, byUser: Bool) {
        if byUser { hasUserMoved = true }
        cameraRequest = CameraRequest(id: (cameraRequest?.id ?? 0) + 1, center: center, zoom: zoom)
    }

    /// 사용자가 손으로 지도를 움직이기 시작했을 때 (지도 어댑터가 알린다)
    public func userMovedMap() { hasUserMoved = true }

    public func showMyLocation(_ coordinate: Coordinate) { myLocation = coordinate }

    /// 리뷰를 등록했을 때: 토스트를 켜고 바로 다시 부른다 (worker fold-in이 비동기라 바로 als가 아닐 수 있다).
    public func reviewed() {
        toast = "리뷰를 남겼어요"
        reload()
    }

    public func dismissToast() { toast = nil }

    private func load(_ bounds: Bounds) async {
        do {
            let category = selectedCategory
            let result = try await fetch(bounds, category: category)
            guard !Task.isCancelled else { return }
            loadedCategory = category
            items = result.items
            strategy = result.strategy
            loadFailed = false
            if let id = selectedPlaceId, !result.items.contains(where: { $0.id == id }) { selectedPlaceId = nil }
        } catch is CancellationError {
            return
        } catch {
            guard !Task.isCancelled else { return }
            loadFailed = true
        }
    }

    /// 401 GATEWAY_INVALID_TOKEN이면 세션이 한 번 갱신해 다시 보낸다. 갱신하지 못해 로그아웃됐으면
    /// 토큰 없이 한 번 다시 부른다 (화면이 비지 않게).
    private func fetch(_ bounds: Bounds, category: String?) async throws -> RecommendResult {
        do {
            return try await session.authorized { token in
                requestedToken = token
                return try await api.recommend(bounds: bounds, category: category, token: token)
            }
        } catch APIError.authExpired {
            guard !Task.isCancelled else { throw CancellationError() }
            requestedToken = nil
            return try await api.recommend(bounds: bounds, category: category, token: nil)
        }
    }
}
