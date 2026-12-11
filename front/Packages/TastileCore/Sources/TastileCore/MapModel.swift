import Foundation
import Observation

/// 지도 홈 상태. 카메라가 멈추면 300ms 디바운스 후 추천을 부르고, 새 이동이 오면 이전 요청을 취소한다.
@MainActor @Observable
public final class MapModel {
    public enum Chip: Equatable, Sendable { case personalized, popular }

    public private(set) var items: [PlaceSummary] = []
    public private(set) var strategy: Strategy?
    /// 5xx·연결 실패 배너 ("추천을 불러오지 못했어요"). 직전 결과는 지우지 않는다.
    public private(set) var loadFailed = false
    public private(set) var selectedPlaceId: Int?
    /// 고른 업종 코드 (nil = 전체). 앱을 다시 켜면 전체.
    public private(set) var selectedCategory: String?
    /// 리뷰 등록 뒤 지도에 잠깐 보일 문구 ("리뷰를 남겼어요")
    public private(set) var toast: String?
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

    public init(api: TastileAPI, session: SessionModel, clock: Clock = SystemClock(),
                debounce: Duration = .milliseconds(300)) {
        self.api = api
        self.session = session
        self.clock = clock
        self.debounce = debounce
    }

    public var activeChip: Chip? {
        switch strategy {
        case .als?: .personalized
        case .popularity?: .popular
        default: nil
        }
    }

    public var sheetTitle: String {
        guard let code = loadedCategory else {
            switch strategy {
            case .als?: return "내 취향 서울 맛집 20"
            case .popularity?: return "인기 서울 맛집 20"
            default: return "서울 맛집"
            }
        }
        let name = CategoryLabel.label(for: code)
        switch strategy {
        case .als?: return "내 취향 \(name) 맛집 \(items.count)"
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
        task?.cancel()
        task = Task { await self.load(target) }
    }

    public func retry() { reload() }

    /// 로그인·로그아웃·토큰 변경 뒤: 마지막 요청과 토큰이 다르면 마지막 경계로 바로 다시 부른다.
    public func reloadIfSessionChanged() {
        guard lastBounds != nil, session.accessToken != requestedToken else { return }
        reload()
    }

    public func select(placeId: Int?) { selectedPlaceId = placeId }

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

    /// 401 GATEWAY_INVALID_TOKEN이면 로그아웃하고 토큰 없이 한 번 다시 부른다 (화면이 비지 않게).
    private func fetch(_ bounds: Bounds, category: String?) async throws -> RecommendResult {
        let token = session.accessToken
        requestedToken = token
        do {
            return try await api.recommend(bounds: bounds, category: category, token: token)
        } catch APIError.authExpired {
            guard !Task.isCancelled else { throw CancellationError() }
            requestedToken = nil
            session.expire()
            return try await api.recommend(bounds: bounds, category: category, token: nil)
        }
    }
}
