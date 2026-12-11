import Foundation

/// 음식 버튼 고르기 (user-onboarding.md). 최대 3개, 다시 누르면 취소, 3개를 고르면 나머지는 흐려진다.
/// `blocked`는 고를 수 없는 음식 (싫은 음식을 고를 때 최애로 고른 음식).
public struct FoodPicker: Equatable, Sendable {
    public static let maxSelection = 3

    public private(set) var selected: [String]
    public var blocked: Set<String>

    public init(selected: [String] = [], blocked: Set<String> = []) {
        self.selected = selected
        self.blocked = blocked
    }

    public func isSelected(_ code: String) -> Bool { selected.contains(code) }

    /// 흐린 버튼: 고르지 않았고 이미 3개를 골랐거나 고를 수 없는 음식
    public func isDisabled(_ code: String) -> Bool {
        !isSelected(code) && (selected.count >= Self.maxSelection || blocked.contains(code))
    }

    public mutating func toggle(_ code: String) {
        if let index = selected.firstIndex(of: code) {
            selected.remove(at: index)
        } else if !isDisabled(code) {
            selected.append(code)
        }
    }
}
