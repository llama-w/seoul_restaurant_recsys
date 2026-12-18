import Foundation

/// 리뷰 선택 버튼 (place-review-tags.md). 별점은 음식, 버튼은 그 밖의 것. 선언 순서가 화면의 버튼 순서다.
public enum ReviewTag: String, CaseIterable, Sendable, Hashable {
    case solo = "SOLO"
    case group = "GROUP"
    case value = "VALUE"
    case waiting = "WAITING"
    case clean = "CLEAN"

    public var label: String {
        switch self {
        case .solo: "혼밥하기 좋아요"
        case .group: "여럿이 가기 좋아요"
        case .value: "가성비 좋아요"
        case .waiting: "웨이팅 있어요"
        case .clean: "매장이 깨끗해요"
        }
    }

    /// 선택 버튼 이름 앞 그림 문자
    public var emoji: String {
        switch self {
        case .solo: "🧍"
        case .group: "👨‍👩‍👧"
        case .value: "💰"
        case .waiting: "⏳"
        case .clean: "✨"
        }
    }

    /// 모르는 코드는 없음
    public static func emoji(forCode code: String) -> String? { ReviewTag(rawValue: code)?.emoji }

    /// 고른 버튼을 화면 순서대로
    static func ordered(_ tags: Set<ReviewTag>) -> [ReviewTag] { allCases.filter(tags.contains) }
}

/// 가게 상세의 버튼별 개수 (`GET /places/{id}/review-tags`)
public struct ReviewTagCount: Equatable, Sendable {
    public let tag: ReviewTag
    public let count: Int

    public init(tag: ReviewTag, count: Int) {
        self.tag = tag
        self.count = count
    }

    /// `혼밥하기 좋아요 8명`. 많은 순(같으면 버튼 순서), 0명은 뺀다
    public static func lines(_ counts: [ReviewTagCount]) -> [String] {
        mostFirst(counts).map { "\($0.tag.label) \($0.count)명" }
    }

    /// 많은 순(같으면 버튼 순서), 0명은 뺀다
    public static func mostFirst(_ counts: [ReviewTagCount]) -> [ReviewTagCount] {
        counts.filter { $0.count > 0 }
            .sorted { ($0.count, rank($1.tag)) > ($1.count, rank($0.tag)) }
    }

    /// 상세가 그릴 알약. 불러오지 못하면 빈 목록 (영역을 그리지 않는다)
    public static func loadCounts(api: TastileAPI, placeId: Int) async -> [ReviewTagCount] {
        guard let counts = try? await api.reviewTags(placeId: placeId) else { return [] }
        return mostFirst(counts)
    }

    /// 상세가 그릴 줄. 불러오지 못하면 빈 목록 (영역을 그리지 않는다)
    public static func load(api: TastileAPI, placeId: Int) async -> [String] {
        guard let counts = try? await api.reviewTags(placeId: placeId) else { return [] }
        return lines(counts)
    }

    private static func rank(_ tag: ReviewTag) -> Int { ReviewTag.allCases.firstIndex(of: tag) ?? 0 }
}

/// `{"items":[{"tag":"SOLO","count":8}]}`. 모르는 코드는 건너뛴다 (버튼이 늘어도 깨지지 않게)
public struct ReviewTagCounts: Sendable, Decodable {
    public let items: [ReviewTagCount]

    private struct Item: Decodable { let tag: String; let count: Int }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        items = try c.decode([Item].self, forKey: .items).compactMap { item in
            ReviewTag(rawValue: item.tag).map { ReviewTagCount(tag: $0, count: item.count) }
        }
    }

    private enum CodingKeys: String, CodingKey { case items }
}
