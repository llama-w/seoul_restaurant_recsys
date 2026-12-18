public enum PinLabel {
    public static let maxBubbleCharacters = 10

    /// 고른 점 아래 이름 말풍선: 최대 10자, 넘으면 10자 뒤 `…`.
    public static func bubbleName(_ name: String) -> String {
        name.count <= maxBubbleCharacters ? name : String(name.prefix(maxBubbleCharacters)) + "…"
    }
}
