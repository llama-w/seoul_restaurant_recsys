import Foundation

public enum RatingFormat {
    /// 소수 1자리 반올림(4.35 -> 4.4). 평점이 없으면 `리뷰 없음`.
    public static func ratingText(_ avg: Double?) -> String {
        guard let avg else { return "리뷰 없음" }
        return String(format: "%.1f", (avg * 10).rounded() / 10)
    }

    /// 천 단위 쉼표: 1284 -> `(1,284)`.
    public static func reviewCountText(_ count: Int) -> String {
        "(\(grouped(count)))"
    }

    /// 상세 화면: 1284 -> `리뷰 1,284개`.
    public static func reviewCountLabel(_ count: Int) -> String {
        "리뷰 \(grouped(count))개"
    }

    private static func grouped(_ count: Int) -> String {
        let f = NumberFormatter()
        f.numberStyle = .decimal
        f.locale = Locale(identifier: "en_US")
        return f.string(from: NSNumber(value: count)) ?? String(count)
    }
}
