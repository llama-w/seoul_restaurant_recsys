/// 리뷰 내용으로 붙는 스타일 칭호 (front-meok-levels-hero.md "스타일 칭호").
public enum TasteTitle: Hashable, Sendable {
    case soloGourmet, partyCaptain, bargainHunter, queueMaster
    /// 한 업종이 절반 이상
    case lover(category: String)

    public static let minReviews = 5
    /// 화면에 보이는 최대 개수
    public static let maxShown = 2

    /// 표 순서 (비율이 같으면 이 순서)
    private static let tagTitles: [(ReviewTag, TasteTitle)] = [
        (.solo, .soloGourmet), (.group, .partyCaptain), (.value, .bargainHunter), (.waiting, .queueMaster),
    ]

    /// 화면 식별자(`records.title.<code>`)에 쓴다: 태그 칭호는 태그 코드, 업종 칭호는 업종 코드
    public var code: String {
        switch self {
        case .soloGourmet: ReviewTag.solo.rawValue
        case .partyCaptain: ReviewTag.group.rawValue
        case .bargainHunter: ReviewTag.value.rawValue
        case .queueMaster: ReviewTag.waiting.rawValue
        case .lover(let category): category
        }
    }

    /// `code`의 반대 (프로필 응답). 모르는 코드는 nil
    public init?(code: String) {
        if let title = Self.tagTitles.first(where: { $0.0.rawValue == code })?.1 {
            self = title
        } else if CategoryLabel.codes.contains(code) {
            self = .lover(category: code)
        } else {
            return nil
        }
    }

    /// `🍜 고독한 미식가`
    public func name(_ language: AppLanguage) -> String {
        let korean = language == .korean
        return switch self {
        case .soloGourmet: korean ? "🍜 고독한 미식가" : "🍜 Solo Gourmet"
        case .partyCaptain: korean ? "👨‍👩‍👧 회식 대장" : "👨‍👩‍👧 Party Captain"
        case .bargainHunter: korean ? "💰 가성비 헌터" : "💰 Bargain Hunter"
        case .queueMaster: korean ? "⏳ 웨이팅 장인" : "⏳ Queue Master"
        case .lover(let category):
            "\(CategoryLabel.emoji(for: category)) "
                + (korean ? "\(Self.shortKorean(category)) 러버" : "\(Self.english(category)) Lover")
        }
    }

    public func earnedText(_ language: AppLanguage) -> String {
        switch language {
        case .korean: "\(name(.korean)) 칭호를 얻었어요!"
        case .english: "You earned \(name(.english))!"
        }
    }

    /// 조건을 채운 칭호 전부. 비율이 높은 것 먼저, 같으면 표 순서, 업종 칭호는 마지막
    public static func titles(reviews: [MyReviewItem]) -> [TasteTitle] {
        guard reviews.count >= minReviews else { return [] }
        let isHalf = { (count: Int) in count * 2 >= reviews.count }
        var earned: [(title: TasteTitle, order: Int, count: Int)] = []
        for (order, pair) in tagTitles.enumerated() {
            let count = reviews.filter { $0.tags.contains(pair.0.rawValue) }.count
            if isHalf(count) { earned.append((pair.1, order, count)) }
        }
        earned.sort { $0.count != $1.count ? $0.count > $1.count : $0.order < $1.order }
        var result = earned.map { $0.title }
        var counts: [String: Int] = [:]
        for review in reviews { counts[review.place.category, default: 0] += 1 }
        // 두 업종이 똑같이 절반이면 지도 업종 줄의 순서가 앞인 것
        var top: String?
        for code in CategoryLabel.codes where isHalf(counts[code, default: 0]) {
            if let current = top, counts[current, default: 0] >= counts[code, default: 0] { continue }
            top = code
        }
        if let top { result.append(.lover(category: top)) }
        return result
    }

    /// 화면에 보이는 칭호
    public static func shown(reviews: [MyReviewItem]) -> [TasteTitle] {
        Array(titles(reviews: reviews).prefix(maxShown))
    }

    /// 리뷰 등록 전에는 없던 칭호 (`after`의 순서)
    public static func newTitles(before: [TasteTitle], after: [TasteTitle]) -> [TasteTitle] {
        after.filter { !before.contains($0) }
    }

    /// `카페/디저트`는 칭호에서 `카페`
    private static func shortKorean(_ category: String) -> String {
        String(CategoryLabel.label(for: category).prefix { $0 != "/" })
    }

    private static func english(_ category: String) -> String {
        let names = [
            "KOREAN": "Korean Food", "CHINESE": "Chinese Food", "JAPANESE": "Japanese", "WESTERN": "Western Food",
            "SNACK": "Snack", "CHICKEN": "Chicken", "FASTFOOD": "Fast Food", "CAFE": "Cafe", "PUB": "Pub",
            "ASIAN": "Asian Food",
        ]
        return names[category] ?? "Food"
    }
}
