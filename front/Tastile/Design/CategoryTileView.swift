import SwiftUI
import TastileCore

/// 업종 색 타일: 옅은 업종 색 위의 큰 그림 문자 (front-trip-look.md 2절). 읽기 프로그램은 업종 이름을 읽는다
struct CategoryTileView: View {
    let category: String
    var width: CGFloat = DesignTokens.Size.rowTile
    var height: CGFloat = DesignTokens.Size.rowTile

    var body: some View {
        let tile = CategoryTile.of(category)
        Text(tile.emoji)
            .font(.system(size: min(width, height) * 0.5))
            .frame(width: width, height: height)
            .background(DesignTokens.tile(tile.tone).bg, in: RoundedRectangle(cornerRadius: DesignTokens.Radius.card))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(CategoryLabel.label(for: tile.code))
            .accessibilityIdentifier("tile.\(tile.code)")
    }
}

/// 공개 리스트 그림: 담긴 업종 앞 4개를 2×2 작은 타일로. 업종이 없으면 리스트 그림 문자 한 칸
struct CategoryGridArt: View {
    let categories: [String]
    let fallbackEmoji: String
    var size: CGFloat = DesignTokens.Size.listArt

    var body: some View {
        let gap: CGFloat = 3
        let cell = (size - gap) / 2
        Group {
            if categories.isEmpty {
                Text(fallbackEmoji)
                    .font(.system(size: size * 0.5))
                    .frame(width: size, height: size)
                    .background(DesignTokens.tile(.gray).bg, in: RoundedRectangle(cornerRadius: DesignTokens.Radius.card))
            } else {
                VStack(spacing: gap) {
                    ForEach(0..<2, id: \.self) { row in
                        HStack(spacing: gap) {
                            ForEach(0..<2, id: \.self) { col in
                                let i = row * 2 + col
                                if i < categories.count {
                                    let tile = CategoryTile.of(categories[i])
                                    Text(tile.emoji).font(.system(size: cell * 0.55))
                                        .frame(width: cell, height: cell)
                                        .background(DesignTokens.tile(tile.tone).bg, in: RoundedRectangle(cornerRadius: 6))
                                } else {
                                    RoundedRectangle(cornerRadius: 6).fill(DesignTokens.tile(.gray).bg).frame(width: cell, height: cell)
                                }
                            }
                        }
                    }
                }
            }
        }
        .accessibilityHidden(true)
    }
}
