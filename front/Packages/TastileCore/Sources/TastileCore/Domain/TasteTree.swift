/// 취향 나무: 리뷰 수(가게당 하나)로 단계를 정한다 (front-my-records.md "3. 취향 나무").
public enum TasteTree {
    public enum Stage: Int, CaseIterable, Comparable, Sendable {
        case seed, sprout, leaf, tree, forest

        public var minReviews: Int {
            switch self {
            case .seed: 0
            case .sprout: 1
            case .leaf: 3
            case .tree: 10
            case .forest: 30
            }
        }

        public var emoji: String {
            switch self {
            case .seed: "🌰"
            case .sprout: "🌱"
            case .leaf: "🌿"
            case .tree: "🌳"
            case .forest: "🌲"
            }
        }

        public var title: String {
            switch self {
            case .seed: "씨앗"
            case .sprout: "새싹"
            case .leaf: "잎"
            case .tree: "나무"
            case .forest: "숲"
            }
        }

        public var line: String {
            switch self {
            case .seed: "첫 리뷰를 남겨 보세요"
            case .sprout: "취향을 알아 가는 중이에요"
            case .leaf: "추천이 맞춰지기 시작했어요"
            case .tree: "내 입맛을 잘 알아요"
            case .forest: "맛집 고수예요"
            }
        }

        public static func < (lhs: Stage, rhs: Stage) -> Bool { lhs.rawValue < rhs.rawValue }
    }

    public struct Progress: Equatable, Sendable {
        public let next: Stage
        /// 다음 단계까지 남은 리뷰 수
        public let remaining: Int
        /// 지금 단계 시작에서 다음 단계까지의 비율 (0..<1)
        public let fraction: Double
    }

    public static func stage(reviewCount: Int) -> Stage {
        Stage.allCases.last { reviewCount >= $0.minReviews } ?? .seed
    }

    /// 최고 단계면 nil
    public static func progress(reviewCount: Int) -> Progress? {
        let current = stage(reviewCount: reviewCount)
        guard let next = Stage(rawValue: current.rawValue + 1) else { return nil }
        let count = max(reviewCount, 0)
        return Progress(next: next, remaining: next.minReviews - count,
                        fraction: Double(count - current.minReviews) / Double(next.minReviews - current.minReviews))
    }

    public static func didLevelUp(before: Int, after: Int) -> Bool {
        stage(reviewCount: after) > stage(reviewCount: before)
    }
}
