/// 업종 색 타일의 색 (spec/features/front-trip-look.md 2절). 실제 색 값은 앱의 DesignTokens 가 정한다
public enum TileTone: String, Sendable, CaseIterable {
    case coral, red, teal, purple, pink, amber, brown, navy, green, gray
}

/// 업종 색 타일: 옅은 배경색 위의 큰 이모지 하나
public struct CategoryTile: Equatable, Sendable {
    public let code: String
    public let emoji: String
    public let tone: TileTone

    public init(code: String, emoji: String, tone: TileTone) {
        self.code = code
        self.emoji = emoji
        self.tone = tone
    }

    private static let tones: [String: TileTone] = [
        "KOREAN": .coral, "CHINESE": .red, "JAPANESE": .teal, "WESTERN": .purple, "SNACK": .pink,
        "CHICKEN": .amber, "FASTFOOD": .amber, "CAFE": .brown, "PUB": .navy, "ASIAN": .green, "ETC": .gray,
    ]

    /// 업종 코드나 음식 취향 코드(`SUSHI` 등)를 받는다. 모르는 코드는 `ETC`
    public static func of(_ category: String) -> CategoryTile {
        let code = CategoryLabel.category(of: category)
        return CategoryTile(code: code, emoji: CategoryLabel.emoji(for: code), tone: tones[code] ?? .gray)
    }

    /// 업종이 없는 리스트의 그림: 회색 🍴 한 칸
    public static let empty = of("ETC")

    /// 공개 리스트 2×2 그림의 네 칸. 앞 칸부터 업종을 채우고 남는 칸은 nil(회색). 업종이 없으면 빈 배열
    public static func grid(_ categories: [String]) -> [CategoryTile?] {
        guard !categories.isEmpty else { return [] }
        return (0..<4).map { $0 < categories.count ? of(categories[$0]) : nil }
    }
}
