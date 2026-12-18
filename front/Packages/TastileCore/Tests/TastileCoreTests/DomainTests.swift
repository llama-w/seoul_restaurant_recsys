import Testing
import Foundation
@testable import TastileCore

struct DomainTests {
    @Test func categoryLabels() {
        let expected: [(String, String)] = [
            ("KOREAN", "한식"), ("CHINESE", "중식"), ("JAPANESE", "일식"), ("WESTERN", "양식"),
            ("SNACK", "분식"), ("CHICKEN", "치킨"), ("FASTFOOD", "패스트푸드"), ("CAFE", "카페/디저트"),
            ("PUB", "주점"), ("ASIAN", "아시안"), ("ETC", "기타"),
        ]
        for (code, label) in expected { #expect(CategoryLabel.label(for: code) == label) }
        #expect(CategoryLabel.label(for: "SPACE_FOOD") == "기타")
    }

    @Test func ratingText() {
        #expect(RatingFormat.ratingText(4.35) == "4.4")
        #expect(RatingFormat.ratingText(4.0) == "4.0")
        #expect(RatingFormat.ratingText(nil) == "리뷰 없음")
    }

    @Test func reviewCountText() {
        #expect(RatingFormat.reviewCountText(1284) == "(1,284)")
        #expect(RatingFormat.reviewCountText(0) == "(0)")
    }

    @Test func ratingMustBeOneToFive() throws {
        for bad in [0, 6] { #expect(throws: ReviewDraftError.invalidRating) { try ReviewDraft.validate(rating: bad, content: nil) } }
        #expect(throws: ReviewDraftError.invalidRating) { try ReviewDraft.validate(rating: nil, content: nil) }
        #expect(try ReviewDraft.validate(rating: 1, content: nil).rating == 1)
        #expect(try ReviewDraft.validate(rating: 5, content: nil).rating == 5)
    }

    @Test func contentIsTrimmedAndBlankBecomesNil() throws {
        #expect(try ReviewDraft.validate(rating: 3, content: "  맛있어요  ").content == "맛있어요")
        #expect(try ReviewDraft.validate(rating: 3, content: "   ").content == nil)
        #expect(try ReviewDraft.validate(rating: 3, content: "").content == nil)
        #expect(try ReviewDraft.validate(rating: 3, content: nil).content == nil)
    }

    @Test func contentLimitIsThousandCodePoints() throws {
        let ok = String(repeating: "가", count: 1000)
        #expect(try ReviewDraft.validate(rating: 3, content: ok).content == ok)
        #expect(throws: ReviewDraftError.contentTooLong) {
            try ReviewDraft.validate(rating: 3, content: String(repeating: "가", count: 1001))
        }
        let emoji = String(repeating: "👍", count: 1000)
        #expect(try ReviewDraft.validate(rating: 3, content: emoji).content == emoji)
    }

    @Test func codePointCountTrimsFirst() {
        #expect(ReviewDraft.codePointCount("  가나 ") == 2)
        #expect(ReviewDraft.codePointCount("👍") == 1)
    }

    /// 상세 화면의 `리뷰 N개` (천 단위 쉼표)
    @Test func reviewCountLabel() {
        #expect(RatingFormat.reviewCountLabel(342) == "리뷰 342개")
        #expect(RatingFormat.reviewCountLabel(1284) == "리뷰 1,284개")
        #expect(RatingFormat.reviewCountLabel(0) == "리뷰 0개")
    }

    /// 상세 화면 별 5개: 0.5 단위로 내림 (4.8 -> 별 4개 반, 시안과 같음)
    @Test func starFills() {
        typealias F = RatingFormat.StarFill
        #expect(RatingFormat.stars(4.8) == [F.full, .full, .full, .full, .half])
        #expect(RatingFormat.stars(4.0) == [F.full, .full, .full, .full, .empty])
        #expect(RatingFormat.stars(4.35) == [F.full, .full, .full, .full, .empty])
        #expect(RatingFormat.stars(0.5) == [F.half, .empty, .empty, .empty, .empty])
        #expect(RatingFormat.stars(5.0) == [F.full, .full, .full, .full, .full])
        #expect(RatingFormat.stars(nil) == [F.empty, .empty, .empty, .empty, .empty])
    }
}

struct CategoryEmojiTests {
    @Test func emojiTableMatchesTheSpecAndUnknownIsETC() {
        let expected: [(String, String)] = [
            ("KOREAN", "🍚"), ("CHINESE", "🥟"), ("JAPANESE", "🍣"), ("WESTERN", "🍝"), ("SNACK", "🍢"),
            ("CHICKEN", "🍗"), ("FASTFOOD", "🍔"), ("CAFE", "☕"), ("PUB", "🍺"), ("ASIAN", "🍜"), ("ETC", "🍴"),
        ]
        for (code, emoji) in expected { #expect(CategoryLabel.emoji(for: code) == emoji) }
        #expect(CategoryLabel.emoji(for: "UNKNOWN") == "🍴")
        #expect(CategoryLabel.allEmoji == "🍽")
    }
}

struct PinLabelTests {
    @Test func bubbleNameKeepsTenCharactersThenEllipsis() {
        #expect(PinLabel.bubbleName("을지다락") == "을지다락")
        #expect(PinLabel.bubbleName("열글자열글자열글자열") == "열글자열글자열글자열")
        #expect(PinLabel.bubbleName("열한글자열한글자열한글") == "열한글자열한글자열한…")
    }
}

struct CardRatingTextTests {
    @Test func noReviewCardTextSaysNoReviewYet() {
        #expect(RatingFormat.noReviewYetText == "아직 리뷰 없음")
    }
}
