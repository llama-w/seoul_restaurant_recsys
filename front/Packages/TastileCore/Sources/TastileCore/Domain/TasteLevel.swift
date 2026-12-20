/// 먹 등급: 리뷰 수(가게당 하나)로 정한다 (front-meok-levels-hero.md "먹 등급").
public enum TasteLevel: Int, CaseIterable, Comparable, Sendable {
    case baby, snacker, foodie, boss, god

    public struct Progress: Equatable, Sendable {
        public let next: TasteLevel
        /// 다음 등급까지 남은 리뷰 수
        public let remaining: Int
        /// 지금 등급 시작에서 다음 등급까지의 비율 (0..<1)
        public let fraction: Double
    }

    /// 화면의 `Lv.N`
    public var number: Int { rawValue + 1 }

    public var minReviews: Int {
        switch self {
        case .baby: 0
        case .snacker: 1
        case .foodie: 3
        case .boss: 10
        case .god: 30
        }
    }

    public var emoji: String {
        switch self {
        case .baby: "🍼"
        case .snacker: "🍙"
        case .foodie: "🔥"
        case .boss: "😋"
        case .god: "👑"
        }
    }

    public func name(_ language: AppLanguage) -> String {
        let names: (String, String) = switch self {
        case .baby: ("먹린이", "Food Baby")
        case .snacker: ("먹새내기", "Snacker")
        case .foodie: ("먹고수", "Foodie")
        case .boss: ("맛잘알", "Food Boss")
        case .god: ("먹신", "Food God")
        }
        return language == .korean ? names.0 : names.1
    }

    public func line(_ language: AppLanguage) -> String {
        let lines: (String, String) = switch self {
        case .baby: ("아직 젖병 물고 있어요", "Still on the bottle")
        case .snacker: ("맛집 입문 완료", "Officially snacking")
        case .foodie: ("슬슬 감이 와요", "Getting the hang of it")
        case .boss: ("이 사람 맛 좀 아네", "Knows the good stuff")
        case .god: ("내가 바로 먹신", "Bow to the Food God")
        }
        return language == .korean ? lines.0 : lines.1
    }

    /// 승급 축하 문구
    public func levelUpText(_ language: AppLanguage) -> String {
        switch language {
        case .korean: "\(emoji) \(name(.korean))\(directionParticle) 승급했어요!"
        case .english: "You're now a \(name(.english))! \(emoji)"
        }
    }

    /// `로`/`으로`: ㄴ받침으로 끝나는 `먹신`만 `으로` (ㄹ받침과 받침 없는 말은 `로`)
    private var directionParticle: String { self == .god ? "으로" : "로" }

    public static func < (lhs: TasteLevel, rhs: TasteLevel) -> Bool { lhs.rawValue < rhs.rawValue }

    public static func level(reviewCount: Int) -> TasteLevel {
        allCases.last { reviewCount >= $0.minReviews } ?? .baby
    }

    /// 최고 등급이면 nil
    public static func progress(reviewCount: Int) -> Progress? {
        let current = level(reviewCount: reviewCount)
        guard let next = TasteLevel(rawValue: current.rawValue + 1) else { return nil }
        let count = max(reviewCount, 0)
        return Progress(next: next, remaining: next.minReviews - count,
                        fraction: Double(count - current.minReviews) / Double(next.minReviews - current.minReviews))
    }

    public static func didLevelUp(before: Int, after: Int) -> Bool {
        level(reviewCount: after) > level(reviewCount: before)
    }

    /// 주인공 영역이 상태 막대 뒤로 지나간 비율 (0...1). `offset`은 스크롤 화면 안에서 영역 위쪽의 위치
    public static func heroPassed(offset: Double, height: Double) -> Double {
        height > 0 ? min(max(-offset / height, 0), 1) : 0
    }

    /// 주인공 영역의 음식 그림이 떠다니는지. 동작 줄이기나 `-DisableHeroAnimation YES`면 멈춘다
    public static func heroFloats(reduceMotion: Bool, disabled: Bool) -> Bool { !reduceMotion && !disabled }
}
