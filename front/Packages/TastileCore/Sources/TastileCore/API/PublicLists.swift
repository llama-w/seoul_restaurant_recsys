/// 공개 맛집 리스트 응답 (contracts/openapi/place-public-lists.yml).
public enum PublicListSort: String, CaseIterable, Sendable {
    case popular, recent

    public var label: String {
        switch self {
        case .popular: "인기"
        case .recent: "최신"
        }
    }
}

public struct ListOwner: Hashable, Sendable, Decodable {
    public let userId: Int
    public let nickname: String

    public init(userId: Int, nickname: String) {
        self.userId = userId
        self.nickname = nickname
    }
}

public struct PublicListCard: Hashable, Sendable, Decodable, Identifiable {
    public let folderId: Int
    public let name: String
    public let emoji: String
    public let owner: ListOwner
    public let placeCount: Int
    public var likeCount: Int
    public let categories: [String]
    public var id: Int { folderId }

    public init(folderId: Int, name: String, emoji: String, owner: ListOwner, placeCount: Int, likeCount: Int,
                categories: [String]) {
        self.folderId = folderId
        self.name = name
        self.emoji = emoji
        self.owner = owner
        self.placeCount = placeCount
        self.likeCount = likeCount
        self.categories = categories
    }
}

public struct PublicListPage: Equatable, Sendable, Decodable {
    public let items: [PublicListCard]
    public let nextCursor: String?

    public init(items: [PublicListCard], nextCursor: String?) {
        self.items = items
        self.nextCursor = nextCursor
    }
}

public struct PublicListDetail: Equatable, Sendable, Decodable {
    public let folderId: Int
    public let name: String
    public let emoji: String
    public let owner: ListOwner
    public let likeCount: Int
    public let liked: Bool
    public let mine: Bool
    public let places: [PlaceSummary]

    public init(folderId: Int, name: String, emoji: String, owner: ListOwner, likeCount: Int, liked: Bool, mine: Bool,
                places: [PlaceSummary]) {
        self.folderId = folderId
        self.name = name
        self.emoji = emoji
        self.owner = owner
        self.likeCount = likeCount
        self.liked = liked
        self.mine = mine
        self.places = places
    }
}

/// 좋아요 상태 (PUT·DELETE 응답과 화면이 보이는 값)
public struct ListLikeState: Equatable, Sendable, Decodable {
    public let folderId: Int
    public let liked: Bool
    public let likeCount: Int

    public init(folderId: Int, liked: Bool, likeCount: Int) {
        self.folderId = folderId
        self.liked = liked
        self.likeCount = likeCount
    }
}

public struct PublicProfile: Equatable, Sendable, Decodable {
    public let userId: Int
    public let nickname: String
    public let level: Int
    public let styleTitles: [String]
    public let popularTitles: [String]
    public let likeCount: Int
    public var lists: [PublicListCard]

    public init(userId: Int, nickname: String, level: Int, styleTitles: [String], popularTitles: [String],
                likeCount: Int, lists: [PublicListCard]) {
        self.userId = userId
        self.nickname = nickname
        self.level = level
        self.styleTitles = styleTitles
        self.popularTitles = popularTitles
        self.likeCount = likeCount
        self.lists = lists
    }

    public var title: String { "\(nickname)님의 맛집" }

    /// `Lv.N` → 먹 등급 (범위 밖은 가장 가까운 등급)
    public var tasteLevel: TasteLevel {
        TasteLevel(rawValue: min(max(level, 1), TasteLevel.allCases.count) - 1) ?? .baby
    }

    /// 모르는 코드는 뺀다
    public var tasteTitles: [TasteTitle] { styleTitles.compactMap(TasteTitle.init(code:)) }

    public var popularBadges: [String] {
        popularTitles.compactMap {
            switch $0 {
            case "EVERYONES_GOURMET": "⭐ 모두의 미식가"
            case "WEEKLY_TOP": "🏆 이번 주 TOP 10"
            default: nil
            }
        }
    }
}
