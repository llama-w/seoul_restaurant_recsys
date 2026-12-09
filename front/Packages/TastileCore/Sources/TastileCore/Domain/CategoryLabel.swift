public enum CategoryLabel {
    private static let labels: [String: String] = [
        "KOREAN": "한식", "CHINESE": "중식", "JAPANESE": "일식", "WESTERN": "양식",
        "SNACK": "분식", "CHICKEN": "치킨", "FASTFOOD": "패스트푸드", "CAFE": "카페/디저트",
        "PUB": "주점", "ASIAN": "아시안", "ETC": "기타",
    ]

    /// 모르는 코드는 `기타`.
    public static func label(for code: String) -> String { labels[code] ?? "기타" }
}
