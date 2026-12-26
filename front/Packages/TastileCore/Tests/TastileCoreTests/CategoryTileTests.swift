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

    /// 공개 리스트 2×2: 카드의 업종(최근 3곳까지)을 앞 칸부터, 남는 칸은 회색(nil). 업종이 없으면 칸이 없다
    @Test func listGridFillsFourCellsInOrder() {
        let cells = CategoryTile.grid(["SUSHI", "KOREAN"])
        #expect(cells.count == 4)
        #expect(cells[0]?.code == "JAPANESE")
        #expect(cells[1]?.code == "KOREAN")
        #expect(cells[2] == nil && cells[3] == nil)
        #expect(CategoryTile.grid([]).isEmpty)
        #expect(CategoryTile.grid(["KOREAN", "CAFE", "PUB", "ASIAN", "ETC"]).count == 4)
    }

    /// 업종이 없는 리스트는 회색 🍴 한 칸
    @Test func emptyListArtIsAGrayFork() {
        #expect(CategoryTile.empty.emoji == "🍴")
        #expect(CategoryTile.empty.tone == .gray)
    }
}
