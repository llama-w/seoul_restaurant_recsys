import Testing
@testable import TastileCore

/// 업종 색 타일 (spec/features/front-trip-look.md 2절)
struct CategoryTileTests {
    @Test func koreanSushiAndUnknown() {
        #expect(CategoryTile.of("KOREAN") == CategoryTile(code: "KOREAN", emoji: "🍚", tone: .coral))
        #expect(CategoryTile.of("SUSHI") == CategoryTile(code: "JAPANESE", emoji: "🍣", tone: .teal))
        #expect(CategoryTile.of("UNKNOWN") == CategoryTile(code: "ETC", emoji: "🍴", tone: .gray))
    }

    @Test func everyCategoryCodeHasTheSpecTone() {
        let expected: [String: TileTone] = [
            "KOREAN": .coral, "CHINESE": .red, "JAPANESE": .teal, "WESTERN": .purple, "SNACK": .pink,
            "CHICKEN": .amber, "FASTFOOD": .amber, "CAFE": .brown, "PUB": .navy, "ASIAN": .green, "ETC": .gray,
        ]
        #expect(Set(CategoryLabel.codes) == Set(expected.keys))
        for code in CategoryLabel.codes {
            #expect(CategoryTile.of(code).tone == expected[code], "\(code)")
            #expect(CategoryTile.of(code).emoji == CategoryLabel.emoji(for: code))
        }
    }
}
