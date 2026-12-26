import SwiftUI
import UIKit

/// 화면 큰 제목·가운데 제목을 둥근 굵은 글꼴로 맞춘다.
enum NavBarStyle {
    static func apply() {
        let appearance = UINavigationBarAppearance()
        appearance.configureWithTransparentBackground()
        appearance.largeTitleTextAttributes = [.font: roundedFont(.largeTitle), .foregroundColor: UIColor(DesignTokens.onSurface)]
        appearance.titleTextAttributes = [.font: roundedFont(.headline), .foregroundColor: UIColor(DesignTokens.onSurface)]
        UINavigationBar.appearance().standardAppearance = appearance
        UINavigationBar.appearance().scrollEdgeAppearance = appearance
    }

    private static func roundedFont(_ style: UIFont.TextStyle) -> UIFont {
        let base = UIFont.preferredFont(forTextStyle: style)
        let descriptor = base.fontDescriptor.addingAttributes([.traits: [UIFontDescriptor.TraitKey.weight: UIFont.Weight.bold]])
        let rounded = descriptor.withDesign(.rounded) ?? descriptor
        return UIFont(descriptor: rounded, size: base.pointSize)
    }
}

/// 직접 그린 아래 탭 막대: 고른 탭의 아이콘·글씨는 주황, 뒤 알약은 복숭아, 고르면 아이콘이 한 번 통 튄다.
struct CustomTabBar: View {
    struct Item: Identifiable {
        let id: String
        let title: String
        let icon: String
        let selectedIcon: String
    }

    let items: [Item]
    let selectedID: String
    let onSelect: (String) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// 탭별 통 튀기 횟수. 고른 탭의 값만 올라가므로 그 아이콘만 한 번 튄다.
    @State private var bounceCounts: [String: Int] = [:]

    var body: some View {
        HStack {
            ForEach(items) { item in
                let selected = item.id == selectedID
                Button { onSelect(item.id) } label: {
                    VStack(spacing: DesignTokens.Space.xs) {
                        Image(systemName: selected ? item.selectedIcon : item.icon)
                            .font(.system(size: DesignTokens.Size.tabIcon, weight: .semibold))
                            .symbolEffect(.bounce, value: bounceCounts[item.id, default: 0])
                        Text(item.title).font(.rounded(.caption2)).lineLimit(1).minimumScaleFactor(0.8)
                    }
                    .foregroundStyle(selected ? DesignTokens.warmOrange : DesignTokens.onSurfaceVariant)
                    .frame(maxWidth: .infinity, minHeight: DesignTokens.Size.tabBar)
                    .background(selected ? DesignTokens.primaryContainerSoft : Color.clear, in: Capsule())
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("tab.\(item.id)")
                .accessibilityAddTraits(selected ? .isSelected : [])
                .accessibilityLabel(item.title)
            }
        }
        .padding(.horizontal, DesignTokens.Space.md).padding(.vertical, DesignTokens.Space.xs)
        // 시스템 탭 막대처럼 글꼴을 끝없이 키우지 않는다: 좁은 화면에서도 세 탭이 한 줄에 남는다
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .background(DesignTokens.surfaceLowest.ignoresSafeArea(edges: .bottom))
        .softShadow()
        .onChange(of: selectedID) { _, newID in
            guard !reduceMotion else { return }
            bounceCounts[newID, default: 0] += 1
        }
    }
}
