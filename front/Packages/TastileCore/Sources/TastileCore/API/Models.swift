import Foundation

/// 서버 응답 봉투 `{"code":200,"result":{...}}`.
struct Envelope<T: Decodable>: Decodable {
    let result: T
}

public func decodeEnvelope<T: Decodable>(_ type: T.Type, from data: Data) throws -> T {
    try JSONDecoder().decode(Envelope<T>.self, from: data).result
}

/// 추천 전략. 모르는 값은 실패가 아니라 `.unknown` (v1 안의 값 추가에 깨지지 않는다).
public enum Strategy: Equatable, Sendable, Decodable {
    case als
    case popularity
    /// 인기순 바탕에 최애 음식을 섞었다 (user-onboarding.md). 화면에는 "내 취향 추천"
    case preference
    case unknown(String)

    public init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        switch raw {
        case "als": self = .als
        case "popularity": self = .popularity
        case "preference": self = .preference
        default: self = .unknown(raw)
        }
    }
}

public struct PlaceSummary: Hashable, Sendable, Decodable, Identifiable {
    public let id: Int
    public let name: String
    public let category: String
    public let lat: Double
    public let lng: Double
    public let reviewCount: Int
    public let ratingAvg: Double?
    /// 도로명 주소 (2026-12-11 추가). 없거나 옛 응답이면 nil
    public let roadAddress: String?
    /// 응답 순서대로 1부터 (서버 필드가 아니라 `RecommendResult`가 붙인다)
    public var rank: Int

    /// 추천 목록에서 온 가게인지 (검색 결과로 연 가게는 순위가 없다: 0)
    public var hasRank: Bool { rank > 0 }

    enum CodingKeys: String, CodingKey { case id, name, category, lat, lng, reviewCount, ratingAvg, roadAddress }

    public init(id: Int, name: String, category: String, lat: Double, lng: Double,
                reviewCount: Int, ratingAvg: Double?, roadAddress: String? = nil, rank: Int = 0) {
        self.id = id
        self.name = name
        self.category = category
        self.lat = lat
        self.lng = lng
        self.reviewCount = reviewCount
        self.ratingAvg = ratingAvg
        self.roadAddress = roadAddress
        self.rank = rank
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            id: try c.decode(Int.self, forKey: .id),
            name: try c.decode(String.self, forKey: .name),
            category: try c.decode(String.self, forKey: .category),
            lat: try c.decode(Double.self, forKey: .lat),
            lng: try c.decode(Double.self, forKey: .lng),
            reviewCount: try c.decodeIfPresent(Int.self, forKey: .reviewCount) ?? 0,
            ratingAvg: try c.decodeIfPresent(Double.self, forKey: .ratingAvg),
            roadAddress: try c.decodeIfPresent(String.self, forKey: .roadAddress)
        )
    }
}

public struct RecommendResult: Equatable, Sendable, Decodable {
    public let strategy: Strategy
    public let items: [PlaceSummary]

    public init(strategy: Strategy, items: [PlaceSummary]) {
        self.strategy = strategy
        self.items = items
    }

    enum CodingKeys: String, CodingKey { case strategy, items }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let raw = try c.decode([PlaceSummary].self, forKey: .items)
        var ranked: [PlaceSummary] = []
        for (i, var item) in raw.enumerated() {
            item.rank = i + 1
            ranked.append(item)
        }
        self.init(strategy: try c.decode(Strategy.self, forKey: .strategy), items: ranked)
    }
}

/// 순위 없는 가게 목록 `{"items":[...]}` (즐겨찾기). `rank`는 0
public struct PlaceList: Equatable, Sendable, Decodable {
    public let items: [PlaceSummary]
}

public func decodeRecommend(_ data: Data) throws -> RecommendResult {
    try decodeEnvelope(RecommendResult.self, from: data)
}

public struct TokenPair: Equatable, Sendable, Decodable {
    public let accessToken: String
    public let refreshToken: String

    public init(accessToken: String, refreshToken: String) {
        self.accessToken = accessToken
        self.refreshToken = refreshToken
    }
}

public enum FolderVisibility: String, Sendable, Decodable {
    case `private` = "PRIVATE"
    case `public` = "PUBLIC"
}

/// 즐겨찾기 폴더 (place-bookmark-folders.md). `categories`는 최근에 넣은 영업 중 가게 3곳까지의 업종 코드
public struct BookmarkFolder: Hashable, Sendable, Decodable, Identifiable {
    public let id: Int
    public let name: String
    public let emoji: String
    public let visibility: FolderVisibility
    public let placeCount: Int
    public let categories: [String]

    public init(id: Int, name: String, emoji: String, visibility: FolderVisibility, placeCount: Int, categories: [String]) {
        self.id = id
        self.name = name
        self.emoji = emoji
        self.visibility = visibility
        self.placeCount = placeCount
        self.categories = categories
    }
}

/// `GET /api/v1/places/bookmark-folders`
public struct BookmarkFolderList: Equatable, Sendable, Decodable {
    public let items: [BookmarkFolder]
}

/// `GET /api/v1/places/{placeId}/bookmark-folders`
public struct BookmarkFolderIds: Equatable, Sendable, Decodable {
    public let folderIds: [Int]
}

/// `GET/PATCH /api/v1/auth/me` (user-onboarding.md). 닉네임은 본인의 내 정보에만 보인다.
public struct UserProfile: Equatable, Sendable, Decodable {
    public let id: Int
    public let nickname: String

    public init(id: Int, nickname: String) {
        self.id = id
        self.nickname = nickname
    }
}

public struct FoodType: Equatable, Hashable, Sendable, Decodable {
    public let code: String
    public let name: String

    public init(code: String, name: String) {
        self.code = code
        self.name = name
    }
}

public struct FoodTypeGroup: Equatable, Sendable, Decodable {
    public let name: String
    public let items: [FoodType]

    public init(name: String, items: [FoodType]) {
        self.name = name
        self.items = items
    }
}

/// `GET /api/v1/places/food-types`. `featured`는 처음 보여 줄 음식 코드 (보여 줄 순서).
public struct FoodTypes: Equatable, Sendable, Decodable {
    public let featured: [String]
    public let groups: [FoodTypeGroup]

    public init(featured: [String], groups: [FoodTypeGroup]) {
        self.featured = featured
        self.groups = groups
    }

    public var all: [FoodType] { groups.flatMap(\.items) }

    /// 처음 보여 줄 음식 (`featured` 순서, 목록에 없는 코드는 건너뛴다)
    public var featuredTypes: [FoodType] {
        let byCode = Dictionary(all.map { ($0.code, $0) }, uniquingKeysWith: { first, _ in first })
        return featured.compactMap { byCode[$0] }
    }
}

/// `GET/PUT /api/v1/places/preferences`
public struct FoodPreferences: Equatable, Sendable, Decodable {
    public let onboarded: Bool
    public let likes: [String]
    public let dislikes: [String]

    public init(onboarded: Bool, likes: [String], dislikes: [String]) {
        self.onboarded = onboarded
        self.likes = likes
        self.dislikes = dislikes
    }
}
