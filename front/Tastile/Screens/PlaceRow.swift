import SwiftUI
import TastileCore

/// 가게 카드의 한 줄 (즐겨찾기, 리스트)
struct PlaceRow: View {
    let item: PlaceSummary

    var body: some View {
        HStack(spacing: DesignTokens.Space.md) {
            EmojiBadge(emoji: CategoryLabel.emoji(for: item.category))
            VStack(alignment: .leading, spacing: DesignTokens.Space.xs) {
                Text(item.name).font(.rounded(.body)).foregroundStyle(DesignTokens.onSurface).lineLimit(1)
                HStack(spacing: 6) {
                    Text(CategoryLabel.label(for: item.category))
                    if item.ratingAvg != nil {
                        Text("·")
                        Image(systemName: "star.fill").foregroundStyle(DesignTokens.starAmber).imageScale(.small)
                        Text(RatingFormat.ratingText(item.ratingAvg))
                        Text(RatingFormat.reviewCountText(item.reviewCount))
                    } else {
                        Text("·")
                        Text(RatingFormat.noReviewYetText)
                    }
                }
                .font(.footnote).foregroundStyle(DesignTokens.onSurfaceVariant)
            }
            Spacer(minLength: 0)
        }
        .padding(.leading, DesignTokens.Space.md).padding(.vertical, DesignTokens.Space.sm + 2)
        .contentShape(Rectangle())
    }
}
