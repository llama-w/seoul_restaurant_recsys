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
}
