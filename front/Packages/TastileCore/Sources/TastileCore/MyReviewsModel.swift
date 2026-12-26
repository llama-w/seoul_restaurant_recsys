import Foundation
import Observation

/// 내 리뷰 목록 응답 한 건 (`GET /places/reviews/mine`). `createdAt`은 ISO-8601 문자열 그대로 둔다.
public struct MyReviewItem: Sendable, Decodable, Hashable {
    /// 응답 필드 이름은 `id`다
    public let reviewId: Int
    public let rating: Int
    public let content: String?
    public let tags: [String]
    public let visitedOn: String?
    public let createdAt: String
    public let place: PlaceSummary

    private enum CodingKeys: String, CodingKey {
        case reviewId = "id"
        case rating, content, tags, visitedOn, createdAt, place
    }

    public init(reviewId: Int, rating: Int, tags: [String], createdAt: String, place: PlaceSummary,
                content: String? = nil, visitedOn: String? = nil) {
        self.reviewId = reviewId
        self.rating = rating
        self.content = content
        self.tags = tags
        self.visitedOn = visitedOn
        self.createdAt = createdAt
        self.place = place
    }
}

/// 내 일기 한 쪽. 다음 쪽이 없으면 `nextCursor`가 nil
public struct MyReviewPage: Sendable, Decodable, Equatable {
    public let items: [MyReviewItem]
    /// 다음 쪽 커서
    public let nextCursor: String?

    public init(items: [MyReviewItem], nextCursor: String?) {
        self.items = items
        self.nextCursor = nextCursor
    }
}

/// 카드가 그릴 값 (place-my-reviews.md "동작").
public struct MyReviewCard: Equatable, Identifiable, Sendable {
    public let id: Int
    public let place: PlaceSummary
    public let rating: Int
    /// 별 캡션 (`또 가고 싶어요`). 점수는 뺀다
    public let caption: String
    /// 고른 선택 버튼 이름 (버튼 순서, 모르는 코드는 뺀다)
    public let tagNames: [String]
    /// `2026.12.18` (한국 시간). 해석하지 못하면 빈 문자열
    public let dateText: String
    /// 한 줄 평가 (없으면 nil)
    public let content: String?

    public var placeName: String { place.name }
    public var categoryLabel: String { CategoryLabel.label(for: place.category) }

    public init(_ item: MyReviewItem) {
        id = item.reviewId
        place = item.place
        rating = item.rating
        caption = Self.shortCaption(item.rating)
        content = item.content
        let chosen = Set(item.tags.compactMap(ReviewTag.init(rawValue:)))
        tagNames = ReviewTag.ordered(chosen).map(\.label)
        dateText = item.visitedOn.map(DiaryRules.dateText) ?? Self.dateText(item.createdAt)
    }

    /// `또 가고 싶어요`처럼 점수를 뺀 설명
    public static func shortCaption(_ rating: Int) -> String {
        let full = ReviewModel.caption(for: rating)
        return full.components(separatedBy: " · ").last ?? full
    }

    /// 간 날짜가 없는 옛 응답: 쓴 시각을 서울 날짜로
    private static func dateText(_ iso: String) -> String {
        let plain = ISO8601DateFormatter()
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        guard let date = plain.date(from: iso) ?? fractional.date(from: iso) else { return "" }
        return DiaryRules.dateText(DiaryRules.dayString(date))
    }
}

/// 내 리뷰 목록과 먹 등급의 리뷰 수, 칭호. 열 때마다 `load`. 실패하면 직전 카드를 두고 `failed`.
@MainActor @Observable
public final class MyReviewsModel {
    public enum State: Equatable, Sendable { case loading, loaded, empty, failed }
    public enum Celebration: Hashable, Sendable { case level(TasteLevel), title(TasteTitle) }

    public static let emptyText = "첫 일기를 써 보세요"
    public static let emptyAction = "가게 찾아 일기 쓰기"
    public static let failureText = "불러오지 못했어요"
    public static let retryText = "다시 시도"

    /// 일기 목록 (간 날짜 최근순, 불러온 쪽까지). 다른 로그인의 것은 보이지 않는다
    public var cards: [MyReviewCard] { isCurrent ? loadedCards : [] }
    public var sections: [DiarySection] { isCurrent ? loadedSections : [] }
    /// 다녀온 가게 (지도 점, 가게 수, 칭호)
    public var visited: [VisitedPlace] { isCurrent ? loadedVisited : [] }
    private var loadedCards: [MyReviewCard] = []
    private var loadedSections: [DiarySection] = []
    private var loadedVisited: [VisitedPlace] = []
    public private(set) var state: State = .loading
    public private(set) var isLoadingMore = false

    private var celebrations: [Celebration] = []
    private var items: [MyReviewItem] = []
    private var nextCursor: String?
    private var seenTitles: Set<TasteTitle> = []
    private var loadedRevision: Int?
    /// 불러오기 세대: 다시 불러오면 바뀌고, 늦게 온 다음 쪽은 버린다
    private var generation = 0

    private var isCurrent: Bool { loadedRevision == session.revision }

    /// 다녀온 가게 수 (먹 등급 기준). 이 로그인으로 불러오기 전에는 nil
    public var placeCount: Int? { isCurrent ? loadedVisited.count : nil }
    public var placeCountText: String { placeCount.map(String.init) ?? "-" }
    /// 일기 수 (가게마다 방문 수의 합)
    public var diaryCount: Int? { isCurrent ? loadedVisited.reduce(0) { $0 + $1.visitCount } : nil }
    public var level: TasteLevel? { placeCount.map { TasteLevel.level(reviewCount: $0) } }
    /// `다녀온 곳 N곳 · 일기 M편`
    public var countLine: String { "다녀온 곳 \(placeCountText)곳 · 일기 \(diaryCount.map(String.init) ?? "-")편" }
    public var titles: [TasteTitle] { isCurrent ? TasteTitle.shown(reviews: titleItems) : [] }
    public var hasMore: Bool { nextCursor != nil }
    /// 그 가게의 내 일기 수 (모르면 0)
    public func visitCount(placeId: Int) -> Int { visited.first { $0.place.id == placeId }?.visitCount ?? 0 }
    public var celebration: Celebration? { celebrations.first }

    /// 칭호는 가게마다 최근 일기 1편으로 센다
    private var titleItems: [MyReviewItem] {
        loadedVisited.map { v in
            MyReviewItem(reviewId: v.latest.id, rating: v.latest.rating, tags: v.latest.tags, createdAt: "",
                         place: v.place, content: v.latest.content, visitedOn: v.latest.visitedOn)
        }
    }

    private let api: TastileAPI
    private let session: SessionModel

    public init(api: TastileAPI, session: SessionModel) {
        self.api = api
        self.session = session
    }

    /// 다녀온 가게와 일기 첫 쪽을 함께 불러온다. 로그아웃이면 비운다
    public func load() async {
        generation += 1
        let mine = generation
        guard session.isLoggedIn else {
            clear()
            state = .empty
            return
        }
        let revision = session.revision
        do {
            let (places, page) = try await session.authorized { token in
                guard let token else { throw APIError.loginRequired }
                async let places = self.api.myVisitedPlaces(token: token)
                async let page = self.api.myReviews(token: token, placeId: nil, cursor: nil)
                return try await (places, page)
            }
            guard revision == session.revision, mine == generation else { return }
            if loadedRevision != revision { seenTitles = [] }
            loadedVisited = places
            setItems(page.items)
            nextCursor = page.nextCursor
            loadedRevision = revision
            seenTitles.formUnion(TasteTitle.shown(reviews: titleItems))
            state = items.isEmpty && loadedVisited.isEmpty ? .empty : .loaded
        } catch {
            guard revision == session.revision, mine == generation else { return }
            if loadedRevision != revision { clear() }
            state = .failed
        }
    }

    /// 다음 쪽을 붙인다. 커서가 없거나 이미 부르는 중이면 아무것도 하지 않는다
    public func loadMore() async {
        guard let cursor = nextCursor, !isLoadingMore, isCurrent else { return }
        let mine = generation
        let revision = session.revision
        isLoadingMore = true
        defer { if mine == generation { isLoadingMore = false } }
        do {
            let page = try await session.authorized { token in
                guard let token else { throw APIError.loginRequired }
                return try await self.api.myReviews(token: token, placeId: nil, cursor: cursor)
            }
            guard mine == generation, revision == session.revision else { return }
            setItems(items + page.items)
            nextCursor = page.nextCursor
        } catch {
            // 다음 쪽 실패는 지금 목록을 그대로 둔다 (끝에서 다시 부른다)
        }
    }

    /// 그 가게의 내 일기 전부. 20편씩 나뉘어 오므로 다음 쪽이 없을 때까지 따라간다 (실패하면 빈 목록)
    public func diaries(placeId: Int) async -> [MyReviewItem] {
        (try? await session.authorized { token in
            guard let token else { throw APIError.loginRequired }
            var items: [MyReviewItem] = []
            var cursor: String?
            repeat {
                let page = try await self.api.myReviews(token: token, placeId: placeId, cursor: cursor)
                items += page.items
                cursor = page.nextCursor
            } while cursor != nil
            return items
        }) ?? []
    }

    /// 일기를 지우고 다시 불러온다. 실패하면 false (목록은 그대로)
    public func delete(reviewId: Int) async -> Bool {
        do {
            try await session.authorized { token in
                guard let token else { throw APIError.loginRequired }
                try await self.api.deleteReview(reviewId: reviewId, token: token)
            }
        } catch {
            return false
        }
        await load()
        return true
    }

    /// 일기를 쓰거나 고친 뒤 다시 불러오고, 가게 수로 승급했거나 새 칭호가 보이면 축하를 쌓는다
    @discardableResult
    public func reviewed() -> Task<Void, Never> {
        let before = placeCount
        let titlesBefore = Array(seenTitles)
        return Task {
            await load()
            guard let before, let after = placeCount else { return }
            var earned: [Celebration] = []
            if TasteLevel.didLevelUp(before: before, after: after) {
                earned.append(.level(TasteLevel.level(reviewCount: after)))
            }
            let shown = TasteTitle.shown(reviews: titleItems)
            earned += TasteTitle.newTitles(before: titlesBefore, after: shown).map(Celebration.title)
            seenTitles.formUnion(shown)
            if !earned.isEmpty { celebrations = earned }
        }
    }

    public func dismissCelebration() {
        if !celebrations.isEmpty { celebrations.removeFirst() }
    }

    private func setItems(_ new: [MyReviewItem]) {
        items = new
        loadedCards = new.map(MyReviewCard.init)
        loadedSections = DiaryRules.monthSections(new)
    }

    private func clear() {
        setItems([])
        loadedVisited = []
        nextCursor = nil
        celebrations = []
        isLoadingMore = false
    }
}
