public enum CategoryLabel {
    /// 지도 업종 줄의 순서 (place `category` 표의 11개 코드)
    public static let codes = [
        "KOREAN", "CHINESE", "JAPANESE", "WESTERN", "SNACK", "CHICKEN",
        "FASTFOOD", "CAFE", "PUB", "ASIAN", "ETC",
    ]

    private static let labels: [String: String] = [
        "KOREAN": "한식", "CHINESE": "중식", "JAPANESE": "일식", "WESTERN": "양식",
        "SNACK": "분식", "CHICKEN": "치킨", "FASTFOOD": "패스트푸드", "CAFE": "카페/디저트",
        "PUB": "주점", "ASIAN": "아시안", "ETC": "기타",
    ]

    private static let emojis: [String: String] = [
        "KOREAN": "🍚", "CHINESE": "🥟", "JAPANESE": "🍣", "WESTERN": "🍝",
        "SNACK": "🍢", "CHICKEN": "🍗", "FASTFOOD": "🍔", "CAFE": "☕",
        "PUB": "🍺", "ASIAN": "🍜", "ETC": "🍴",
    ]

    /// `전체` 알약의 그림 문자
    public static let allEmoji = "🍽"

    /// 업종 그림 문자. 모르는 코드는 `기타`의 🍴.
    public static func emoji(for code: String) -> String { emojis[code] ?? "🍴" }

    /// 모르는 코드는 `기타`.
    public static func label(for code: String) -> String { labels[code] ?? "기타" }

    /// 업종 결과가 0개일 때 시트 문구. 받침이 있으면 `이`, 없으면 `가`.
    public static func emptyMessage(for code: String) -> String {
        let name = label(for: code)
        return "이 지역에는 \(name)\(hasFinalConsonant(name) ? "이" : "가") 없어요 🥲"
    }

    private static func hasFinalConsonant(_ word: String) -> Bool {
        guard let scalar = word.unicodeScalars.last, (0xAC00...0xD7A3).contains(scalar.value) else { return false }
        return (scalar.value - 0xAC00) % 28 != 0
    }
}
