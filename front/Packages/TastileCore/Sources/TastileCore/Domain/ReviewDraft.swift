import Foundation

public enum ReviewDraftError: Error, Equatable, Sendable {
    case invalidRating
    case contentTooLong
}

/// 서버 규칙(place-review-create)과 같은 클라이언트 검증.
public struct ReviewDraft: Equatable, Sendable {
    public static let maxContentLength = 1000

    public let rating: Int
    public let content: String?
    /// 고른 선택 버튼 (화면 순서, 없으면 빈 목록)
    public let tags: [ReviewTag]

    init(rating: Int, content: String?, tags: [ReviewTag] = []) {
        self.rating = rating
        self.content = content
        self.tags = tags
    }

    /// 앞뒤 공백 제거 후 유니코드 코드 포인트 수 (이모지 1개 = 1자).
    public static func codePointCount(_ text: String) -> Int {
        text.trimmingCharacters(in: .whitespacesAndNewlines).unicodeScalars.count
    }

    public static func validate(rating: Int?, content: String?, tags: Set<ReviewTag> = []) throws -> ReviewDraft {
        guard let rating, (1...5).contains(rating) else { throw ReviewDraftError.invalidRating }
        let ordered = ReviewTag.ordered(tags)
        let trimmed = content?.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let trimmed, !trimmed.isEmpty else { return ReviewDraft(rating: rating, content: nil, tags: ordered) }
        guard trimmed.unicodeScalars.count <= maxContentLength else { throw ReviewDraftError.contentTooLong }
        return ReviewDraft(rating: rating, content: trimmed, tags: ordered)
    }
}
