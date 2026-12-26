import Foundation
import TastileCore

/// 고른 추천 동네를 UserDefaults에 JSON으로 둔다 (front-list-first.md 2-2)
struct UserDefaultsAreaStore: AreaStore {
    private static let key = "recommendArea"

    func load() -> RecommendArea? {
        guard let data = UserDefaults.standard.data(forKey: Self.key) else { return nil }
        return try? JSONDecoder().decode(RecommendArea.self, from: data)
    }

    func save(_ area: RecommendArea) {
        guard let data = try? JSONEncoder().encode(area) else { return }
        UserDefaults.standard.set(data, forKey: Self.key)
    }
}
