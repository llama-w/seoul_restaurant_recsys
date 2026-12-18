import SwiftUI
import UIKit

/// 아래 탭 막대: 고른 탭의 아이콘과 글씨는 주황, 뒤 알약은 복숭아.
enum TabBarStyle {
    static func apply() {
        let appearance = UITabBarAppearance()
        appearance.configureWithDefaultBackground()
        appearance.backgroundColor = UIColor(DesignTokens.surfaceLowest)
        appearance.selectionIndicatorImage = pillImage()
        let orange = UIColor(DesignTokens.warmOrange)
        let normal = UIColor(DesignTokens.onSurfaceVariant)
        for item in [appearance.stackedLayoutAppearance, appearance.inlineLayoutAppearance, appearance.compactInlineLayoutAppearance] {
            item.selected.iconColor = orange
            item.selected.titleTextAttributes = [.foregroundColor: orange]
            item.normal.iconColor = normal
            item.normal.titleTextAttributes = [.foregroundColor: normal]
        }
        UITabBar.appearance().standardAppearance = appearance
        UITabBar.appearance().scrollEdgeAppearance = appearance
    }

    /// 복숭아 알약: 늘려 써도 끝이 둥글게 가운데를 늘리는 이미지
    private static func pillImage() -> UIImage {
        let height = DesignTokens.Size.categoryPill + DesignTokens.Space.md
        let width = height * 2
        let size = CGSize(width: width, height: height)
        let image = UIGraphicsImageRenderer(size: size).image { _ in
            UIColor(DesignTokens.primaryContainerSoft).setFill()
            UIBezierPath(roundedRect: CGRect(origin: .zero, size: size), cornerRadius: height / 2).fill()
        }
        return image.resizableImage(withCapInsets: UIEdgeInsets(top: 0, left: height / 2, bottom: 0, right: height / 2),
                                    resizingMode: .stretch)
    }
}
