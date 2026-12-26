import Foundation

/// 다녀온 가게 하나와 그 가게의 가장 최근 일기 (front-visit-diary.md 6절)
public struct VisitedPlace: Sendable, Decodable, Equatable, Identifiable {
    public let place: PlaceSummary
    public let visitCount: Int
    public let latest: LatestDiary

    public var id: Int { place.id }

    public init(place: PlaceSummary, visitCount: Int, latest: LatestDiary) {
        self.place = place
        self.visitCount = visitCount
        self.latest = latest
    }
}

/// 가게마다 가장 최근 일기 (간 날짜 최근, 같으면 나중에 쓴 것)
public struct LatestDiary: Sendable, Decodable, Equatable {
    public let id: Int
    public let visitedOn: String
    public let rating: Int
    public let content: String?
    public let tags: [String]

    public init(id: Int, visitedOn: String, rating: Int, content: String?, tags: [String]) {
        self.id = id
        self.visitedOn = visitedOn
        self.rating = rating
        self.content = content
        self.tags = tags
    }
}

struct VisitedPlaceList: Decodable {
    let items: [VisitedPlace]
}

/// 일기 고치기 본문. nil인 필드는 보내지 않는다. `content`만 `.some(nil)`이면 `"content": null`(지우기)로 보낸다.
public struct DiaryPatch: Equatable, Sendable, Encodable {
    public var rating: Int?
    public var content: String??
    public var tags: [ReviewTag]?
    public var visitedOn: String?

    public init(rating: Int? = nil, content: String?? = nil, tags: [ReviewTag]? = nil, visitedOn: String? = nil) {
        self.rating = rating
        self.content = content
        self.tags = tags
        self.visitedOn = visitedOn
    }

    public var isEmpty: Bool { rating == nil && content == nil && tags == nil && visitedOn == nil }

    private enum CodingKeys: String, CodingKey { case rating, content, tags, visitedOn }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encodeIfPresent(rating, forKey: .rating)
        if let content {
            if let text = content { try c.encode(text, forKey: .content) } else { try c.encodeNil(forKey: .content) }
        }
        try c.encodeIfPresent(tags?.map(\.rawValue), forKey: .tags)
        try c.encodeIfPresent(visitedOn, forKey: .visitedOn)
    }
}
