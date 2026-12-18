import Foundation

public enum RatingFormat {
    public enum StarFill: Equatable, Sendable { case full, half, empty }

    /// 별 5개 채움. 0.5 단위로 내린다 (4.8 -> 별 4개 반). 평점이 없으면 모두 빈 별.
    public static func stars(_ avg: Double?) -> [StarFill] {
        let halves = Int(((avg ?? 0) * 2).rounded(.down))
        return (0..<5).map { i in
            halves >= (i + 1) * 2 ? .full : halves == i * 2 + 1 ? .half : .empty
        }
    }
    /// 소수 1자리 반올림(4.35 -> 4.4). 평점이 없으면 `리뷰 없음`.
    /// 지도 시트 가게 카드: 리뷰가 없을 때 (`한식 · 아직 리뷰 없음`)
    public static let noReviewYetText = "아직 리뷰 없음"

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
