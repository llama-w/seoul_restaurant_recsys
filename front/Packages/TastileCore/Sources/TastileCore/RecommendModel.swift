import Foundation
import Observation

/// 맛집 리스트 탭의 추천 줄 (front-list-first.md 2-2, 2-3). 고른 동네 범위로 추천 20곳을 부른다.
@MainActor
@Observable
public final class RecommendModel {
    public enum Sort: Equatable, Sendable { case taste, popular }
    public enum State: Equatable, Sendable { case loading, loaded([PlaceSummary]), empty, failed }

    public static let emptyMessage = "이 동네에는 아직 추천할 곳이 없어요"
    public static let failedMessage = "추천을 불러오지 못했어요"

    public private(set) var area: RecommendArea
    public private(set) var sort: Sort
    public private(set) var state: State = .loading

    private let api: TastileAPI
    private let session: SessionModel
    private let store: AreaStore
    private var task: Task<Void, Never>?
    private var stale = false
    /// 한 번이라도 불렀는지. 부르기 전에는 세션이 바뀌어도 다시 부르지 않는다
    private var hasRequested = false
    /// 마지막 요청의 로그인 상태 토큰 (인기는 nil). 세션이 바뀌었는지 본다
    private var requestedSessionToken: String?

    public init(api: TastileAPI, session: SessionModel, store: AreaStore) {
        self.api = api
        self.session = session
        self.store = store
        area = Self.restore(store.load())
        sort = session.isLoggedIn ? .taste : .popular
    }

    /// 저장된 값이 표의 구, `서울 전체`, 검색으로 고른 `근처`일 때만 쓴다
    private static func restore(_ saved: RecommendArea?) -> RecommendArea {
        guard let saved else { return SeoulDistricts.all }
        if let known = SeoulDistricts.named(saved.title) { return known }
        if saved.title.hasSuffix(" 근처"), saved.west < saved.east, saved.south < saved.north { return saved }
        return SeoulDistricts.all
    }

    public var title: String { sort == .taste ? "내 취향 맛집" : "인기 맛집" }

    public func choose(_ area: RecommendArea) {
        self.area = area
        store.save(area)
        load()
    }

    /// 검색 결과로 동네를 고른다. 가게 결과는 화면이 상세로 열므로 여기서는 무시한다
    public func choose(_ item: SearchItem) {
        switch item.type {
        case .area, .station, .address:
            choose(SeoulDistricts.near(title: item.title, center: item.coordinate))
        case .place, .unknown:
            return
        }
    }

    /// 비로그인의 `취향`은 부르지 않고 false (화면이 로그인을 연다)
    public func setSort(_ sort: Sort) -> Bool {
        if sort == .taste, !session.isLoggedIn { return false }
        self.sort = sort
        load()
        return true
    }

    public func load() {
        hasRequested = true
        stale = false
        requestedSessionToken = session.accessToken
        task?.cancel()
        let bounds = area.bounds
        let sort = sort
        task = Task { await self.fetch(bounds, sort: sort) }
    }

    public func retry() { load() }
    public func markStale() { stale = true }

    public func reloadIfStale() {
        guard stale else { return }
        load()
    }

    /// 로그인·로그아웃 뒤: 로그인이면 `취향`, 아니면 `인기`로 돌리고 다시 부른다
    public func reloadIfSessionChanged() {
        guard hasRequested, session.accessToken != requestedSessionToken else { return }
        sort = session.isLoggedIn ? .taste : .popular
        load()
    }

    private func fetch(_ bounds: Bounds, sort: Sort) async {
        state = .loading
        do {
            let result = try await request(bounds, sort: sort)
            guard !Task.isCancelled else { return }
            state = result.items.isEmpty ? .empty : .loaded(result.items)
        } catch {
            guard !Task.isCancelled, !(error is CancellationError) else { return }
            state = .failed
        }
    }

    private func request(_ bounds: Bounds, sort: Sort) async throws -> RecommendResult {
        guard sort == .taste else { return try await api.recommend(bounds: bounds, category: nil, token: nil) }
        do {
            return try await session.authorized { token in
                try await api.recommend(bounds: bounds, category: nil, token: token)
            }
        } catch APIError.authExpired {
            guard !Task.isCancelled else { throw CancellationError() }
            return try await api.recommend(bounds: bounds, category: nil, token: nil)
        }
    }
}
