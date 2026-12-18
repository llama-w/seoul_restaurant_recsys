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

/// 음식 취향 알약에 붙이는 업종 그림 문자
struct FoodEmojiTests {
    @Test func foodCodesUseTheirCategoryEmoji() {
        #expect(CategoryLabel.emoji(forFood: "SUSHI") == "🍣")
        #expect(CategoryLabel.emoji(forFood: "STEW") == "🍚")
        #expect(CategoryLabel.emoji(forFood: "MALATANG") == "🥟")
        #expect(CategoryLabel.emoji(forFood: "PIZZA") == "🍝")
        #expect(CategoryLabel.emoji(forFood: "BUNSIK") == "🍢")
        #expect(CategoryLabel.emoji(forFood: "BURGER") == "🍔")
        #expect(CategoryLabel.emoji(forFood: "CHICKEN") == "🍗")
        #expect(CategoryLabel.emoji(forFood: "BAKERY") == "☕")
        #expect(CategoryLabel.emoji(forFood: "BEER") == "🍺")
        #expect(CategoryLabel.emoji(forFood: "VIETNAMESE") == "🍜")
    }

    @Test func unknownFoodFallsBackToEtc() {
        #expect(CategoryLabel.emoji(forFood: "NOPE") == "🍴")
    }
}
