import Foundation
import Observation

/// 지도 홈 상태. 카메라가 멈추면 300ms 디바운스 후 추천을 부르고, 새 이동이 오면 이전 요청을 취소한다.
@MainActor @Observable
public final class MapModel {
    public enum Chip: Equatable, Sendable { case personalized, popular }

    /// 숫자 동그라미(합쳐진 점)를 눌렀을 때 할 일 (front-map-dots.md)
    public enum ClusterTapAction: Equatable, Sendable {
        /// 그 자리로 이 줌까지 확대한다
        case zoom(to: Double)
        /// 최대 줌에서도 합쳐져 있다: 목록을 그 가게들로 좁혔다
        case showList
    }

    /// 숫자 동그라미를 누르면 확대하는 단계
    public static let clusterZoomStep: Double = 2
    /// 즐겨찾기 가게로 옮길 때의 줌
    public static let focusZoom: Double = 16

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
    /// 첫 응답(또는 실패)이 왔는지. 오기 전에는 시트가 불러오는 중 자리표시를 보여 준다.
    private var hasResponded = false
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
    /// 최대 줌의 숫자 동그라미로 좁힌 목록 (nil = 전체). 지도를 움직이거나 새 결과가 오면 풀린다
    private var narrowedIds: Set<Int>?
    /// 즐겨찾기에서 고른 가게: 추천 결과에 없어도 목록 맨 앞에 남긴다. 다른 것을 고르거나 지도를 움직이면 잊는다
    private var focused: PlaceSummary?
    /// `focus(on:)` 횟수. 지도 화면이 바뀐 것을 보고 상세를 닫고 시트를 접는다
    public private(set) var focusCount = 0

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

    /// 시트 목록. 숫자 동그라미로 좁혔으면 그 가게들만 (순서는 추천 순서 그대로)
    public var listItems: [PlaceSummary] {
        guard let narrowedIds else { return items }
        return items.filter { narrowedIds.contains($0.id) }
    }

    public var isListNarrowed: Bool { narrowedIds != nil }

    /// 클러스터러가 합칠 점. 고른 가게는 빼서 따로 크게 그린다 (합쳐지지 않고 항상 보인다)
    public var clusteredItems: [PlaceSummary] { items.filter { $0.id != selectedPlaceId } }

    public var selectedItem: PlaceSummary? { items.first { $0.id == selectedPlaceId } }

    /// 비로그인이 `내 취향 추천`을 누르면 로그인 화면을 띄운다 (로그인하면 세션 변경으로 다시 부른다)
    public var tasteChipNeedsLogin: Bool { !session.isLoggedIn }

    /// 숫자 동그라미를 눌렀을 때: 최대 줌보다 낮으면 2단계 확대, 이미 최대 줌이면 목록을 그 가게들로 좁힌다.
    public func clusterTapped(ids: [Int], zoom: Double, maxZoom: Double) -> ClusterTapAction {
        if zoom < maxZoom - 0.01 { return .zoom(to: min(zoom + Self.clusterZoomStep, maxZoom)) }
        narrowedIds = Set(ids)
        return .showList
    }

    /// 정렬 토글에서 켜진 칸. 비로그인은 늘 `인기`, 로그인은 지금 보이는 추천 종류 (응답 전에는 `취향`).
    public var activeSort: Chip {
        guard session.isLoggedIn else { return .popular }
        return activeChip ?? .personalized
    }

    public var isLoading: Bool { !hasResponded }

    /// 시트 바로 위 알림 알약. 재로그인이 불러오기 실패보다 먼저다.
    public enum Alert: Equatable, Sendable { case relogin, loadFailed }

    public var alert: Alert? {
        if session.reloginRequired { return .relogin }
        return loadFailed ? .loadFailed : nil
    }

    public var activeChip: Chip? {
        switch strategy {
        case .als?, .preference?: .personalized
        case .popularity?: .popular
        default: nil
        }
    }

    public var sheetTitle: String {
        if isListNarrowed { return "이 자리 가게 \(listItems.count)" } // 숫자 동그라미로 좁힌 동안
        switch strategy {
        case .als?, .preference?: return "내 취향 맛집 \(items.count)"
        case .popularity?: return "인기 맛집 \(items.count)"
        default: return "맛집"
        }
    }

    /// 시트 부제. 숫자 동그라미로 좁힌 동안은 없다.
    public var sheetSubtitle: String? {
        if isListNarrowed { return nil }
        guard let code = loadedCategory else { return "이 지도 안" }
        return "이 지도 안 · \(CategoryLabel.label(for: code))"
    }

    /// 업종을 골랐는데 결과가 0개일 때 시트 문구 (그 밖에는 nil)
    public var emptyMessage: String? {
        guard let code = loadedCategory, strategy != nil, items.isEmpty else { return nil }
        return CategoryLabel.emptyMessage(for: code)
    }

    /// 빈 상태의 `전체 보기` 버튼을 보일지 (업종을 골랐을 때만)
    public var canShowAllCategories: Bool { emptyMessage != nil && loadedCategory != nil }

    /// `전체 보기`: 업종을 전체로 돌리고 바로 다시 부른다.
    public func showAllCategories() {
        focused = nil
        selectedCategory = nil
        reload()
    }

    /// 업종 줄을 눌렀을 때. 고른 업종을 다시 누르면 전체. 디바운스 없이 바로 다시 부른다.
    public func selectCategory(_ code: String?) {
        focused = nil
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

    public func select(placeId: Int?) {
        if placeId != focused?.id { focused = nil }
        selectedPlaceId = placeId
    }

    /// 즐겨찾기 가게를 지도에서 고른다: 그 좌표로 옮기고 핀과 목록 카드를 고른 상태로 둔다.
    /// 업종 필터가 그 가게를 가리면 `전체`로 푼다.
    public func focus(on place: PlaceSummary) {
        focused = place
        focusCount += 1
        narrowedIds = nil
        items = withFocused(items)
        selectedPlaceId = place.id
        moveTo(Coordinate(lat: place.lat, lng: place.lng), zoom: Self.focusZoom, byUser: true)
        if let category = selectedCategory, category != place.category {
            selectedCategory = nil
            reload()
        }
    }

    private func withFocused(_ results: [PlaceSummary]) -> [PlaceSummary] {
        guard let focused else { return results }
        let shown = results.first { $0.id == focused.id } ?? focused
        return [shown] + results.filter { $0.id != focused.id }
    }

    /// 지도를 `center`, `zoom`으로 옮겨 달라고 요청한다. 여기서는 부르지 않고, 옮긴 뒤 멈춘 `cameraIdle`이 한 번 부른다.
    /// `byUser`: 검색 결과처럼 사용자가 고른 이동이면 참 (시작 위치가 이후에 끼어들지 않는다).
    public func moveTo(_ center: Coordinate, zoom: Double, byUser: Bool) {
        if byUser { hasUserMoved = true }
        cameraRequest = CameraRequest(id: (cameraRequest?.id ?? 0) + 1, center: center, zoom: zoom)
    }

    /// 사용자가 손으로 지도를 움직이기 시작했을 때 (지도 어댑터가 알린다)
    public func userMovedMap() {
        hasUserMoved = true
        narrowedIds = nil
        focused = nil
    }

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
            items = withFocused(result.items)
            narrowedIds = nil
            strategy = result.strategy
            loadFailed = false
            hasResponded = true
            if let id = selectedPlaceId, !items.contains(where: { $0.id == id }) { selectedPlaceId = nil }
        } catch is CancellationError {
            return
        } catch {
            guard !Task.isCancelled else { return }
            loadFailed = true
            hasResponded = true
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
