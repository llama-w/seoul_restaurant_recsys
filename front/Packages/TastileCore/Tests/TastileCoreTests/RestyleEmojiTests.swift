import Testing
@testable import TastileCore

/// 화면 꾸밈용 그림 문자 표 (spec/features/front-restyle-screens.md "리뷰 쓰기")
struct RestyleEmojiTests {
    @Test func ratingFaces() {
        #expect((1...5).map { ReviewModel.emoji(for: $0) } == ["😣", "😕", "🙂", "😋", "🥰"])
    }

    @Test func unknownRatingHasNoEmoji() {
        #expect(ReviewModel.emoji(for: nil) == nil)
        #expect(ReviewModel.emoji(for: 0) == nil)
        #expect(ReviewModel.emoji(for: 6) == nil)
    }

    @Test func tagEmojis() {
        #expect(ReviewTag.allCases.map(\.emoji) == ["🧍", "👨‍👩‍👧", "💰", "⏳", "✨"])
    }

    @Test func unknownTagCodeHasNoEmoji() {
        #expect(ReviewTag.emoji(forCode: "CLEAN") == "✨")
        #expect(ReviewTag.emoji(forCode: "NOPE") == nil)
    }
}
