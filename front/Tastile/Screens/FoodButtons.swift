import SwiftUI
import TastileCore

/// 음식 버튼 묶음 (온보딩, 음식 취향 바꾸기): 선택형 알약. 고른 버튼은 주황, 흐린 버튼은 누를 수 없다.
struct FoodButtonGroups: View {
    let groups: [FoodTypeGroup]
    let picker: FoodPicker
    /// 접근성 식별자 앞부분 (예: "food" → "food.SUSHI")
    let idPrefix: String
    let onTap: (String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: DesignTokens.Space.md) {
            ForEach(groups, id: \.name) { group in
                if !group.name.isEmpty {
                    Text(group.name).font(.rounded(.subheadline)).foregroundStyle(DesignTokens.onSurfaceVariant)
                }
                FlowLayout {
                    ForEach(group.items, id: \.code) { item in button(item) }
                }
            }
        }
    }

    private func button(_ item: FoodType) -> some View {
        let selected = picker.isSelected(item.code)
        let disabled = picker.isDisabled(item.code)
        return Button { onTap(item.code) } label: {
            SelectablePill(emoji: CategoryLabel.emoji(forFood: item.code), title: item.name, selected: selected)
        }
        .buttonStyle(.pressable)
        .disabled(disabled)
        .opacity(disabled ? 0.35 : 1)
        .accessibilityIdentifier("\(idPrefix).\(item.code)")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
