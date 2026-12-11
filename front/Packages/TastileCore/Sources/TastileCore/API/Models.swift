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
    case unknown(String)

    public init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        switch raw {
        case "als": self = .als
        case "popularity": self = .popularity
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
