import Foundation
import Observation

/// 내 리뷰 목록 응답 한 건 (`GET /places/reviews/mine`). `createdAt`은 ISO-8601 문자열 그대로 둔다.
public struct MyReviewItem: Sendable, Decodable, Equatable {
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

    public var placeName: String { place.name }
    public var categoryLabel: String { CategoryLabel.label(for: place.category) }

    public init(_ item: MyReviewItem) {
        id = item.reviewId
        place = item.place
        rating = item.rating
        caption = Self.caption(for: item.rating)
        let chosen = Set(item.tags.compactMap(ReviewTag.init(rawValue:)))
        tagNames = ReviewTag.ordered(chosen).map(\.label)
        dateText = Self.dateText(item.createdAt)
    }

    private static func caption(for rating: Int) -> String {
        let full = ReviewModel.caption(for: rating)
        return full.components(separatedBy: " · ").last ?? full
    }

    private static func dateText(_ iso: String) -> String {
        let plain = ISO8601DateFormatter()
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        guard let date = plain.date(from: iso) ?? fractional.date(from: iso) else { return "" }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "Asia/Seoul")
        f.dateFormat = "yyyy.MM.dd"
        return f.string(from: date)
    }
}

/// 내 리뷰 목록과 먹 등급의 리뷰 수, 칭호. 열 때마다 `load`. 실패하면 직전 카드를 두고 `failed`.
@MainActor @Observable
public final class MyReviewsModel {
    public enum State: Equatable, Sendable { case loading, loaded, empty, failed }
    public enum Celebration: Hashable, Sendable { case level(TasteLevel), title(TasteTitle) }

    public static let emptyText = "첫 리뷰를 남기면 새싹이 돋아요"
    public static let emptyAction = "지도에서 찾아보기"
    public static let failureText = "불러오지 못했어요"
    public static let retryText = "다시 시도"

    public private(set) var cards: [MyReviewCard] = []
    public private(set) var state: State = .loading
    /// 방금 리뷰로 얻은 것 (축하 카드 하나에 하나씩, 앞에서부터)
    private var celebrations: [Celebration] = []
    private var items: [MyReviewItem] = []
    /// 이 로그인에서 화면에 한 번이라도 보인 칭호 (다시 보여도 축하하지 않는다)
    private var seenTitles: Set<TasteTitle> = []
    /// `cards`를 받아 온 로그인 상태
    private var loadedRevision: Int?

    /// 지금 로그인 상태에서 한 번이라도 받아 왔을 때만 (모르면 nil: 씨앗으로 보이거나 잘못 축하하지 않게)
    public var reviewCount: Int? { loadedRevision == session.revision ? cards.count : nil }

    /// 버튼에 쓰는 리뷰 수. 모르면 `-` (0으로 보이지 않게)
    public var reviewCountText: String { reviewCount.map(String.init) ?? "-" }

    /// 지금 보이는 칭호
    public var titles: [TasteTitle] { reviewCount == nil ? [] : TasteTitle.shown(reviews: items) }

    public var celebration: Celebration? { celebrations.first }

    private let api: TastileAPI
    private let session: SessionModel

    public init(api: TastileAPI, session: SessionModel) {
        self.api = api
        self.session = session
    }

    public func load() async {
        guard session.isLoggedIn else {
            cards = []
            items = []
            state = .empty
            celebrations = []
            return
        }
        let revision = session.revision
        do {
            let items = try await session.authorized { token in
                guard let token else { throw APIError.loginRequired }
                return try await self.api.myReviews(token: token, placeId: nil, cursor: nil).items
            }
            guard revision == session.revision else { return }
            if loadedRevision != revision { seenTitles = [] }
            self.items = items
            seenTitles.formUnion(TasteTitle.shown(reviews: items))
            cards = items.map(MyReviewCard.init)
            loadedRevision = revision
            state = cards.isEmpty ? .empty : .loaded
        } catch {
            guard revision == session.revision else { return }
            state = .failed
        }
    }

    /// 리뷰 등록 뒤: 목록을 다시 받아 등급이 올랐는지, 화면에 처음 보이게 된 칭호가 있는지 본다. 승급을 먼저 축하한다.
    /// 이전 개수와 칭호는 호출하는 순간 잡는다 (화면이 다시 보이며 부르는 `load`가 먼저 끝날 수 있다).
    @discardableResult
    public func reviewed() -> Task<Void, Never> {
        let before = reviewCount
        let titlesBefore = Array(seenTitles)
        return Task {
            await load()
            guard let before, let after = reviewCount else { return }
            var earned: [Celebration] = []
            if TasteLevel.didLevelUp(before: before, after: after) {
                earned.append(.level(TasteLevel.level(reviewCount: after)))
            }
            earned += TasteTitle.newTitles(before: titlesBefore, after: TasteTitle.shown(reviews: items))
                .map(Celebration.title)
            if !earned.isEmpty { celebrations = earned }
        }
    }

    public func dismissCelebration() {
        if !celebrations.isEmpty { celebrations.removeFirst() }
    }
}
