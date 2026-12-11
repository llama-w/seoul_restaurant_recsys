import SwiftUI
import TastileCore

/// 식당 상세: 목록에서 넘긴 값만 그린다 (상세 API 없음). 메뉴·사진·항목별 평점은 데이터가 없어 그리지 않는다.
struct PlaceDetailScreen: View {
    let place: PlaceSummary
    let showsMap: Bool
    let bookmarks: BookmarkModel
    /// 비로그인이 하트를 누르면 (로그인하면 이 상세로 돌아온다)
    let onLogin: () -> Void
    let onWriteReview: () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: DesignTokens.Space.lg) {
                summaryCard
                if showsMap { preview }
            }
            .padding(DesignTokens.Space.md)
        }
        .background(DesignTokens.background.ignoresSafeArea())
        .navigationTitle("식당 상세")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var summaryCard: some View {
        VStack(alignment: .leading, spacing: DesignTokens.Space.md) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: DesignTokens.Space.sm) {
                    Text(CategoryLabel.label(for: place.category))
                        .font(.caption.weight(.semibold)).foregroundStyle(DesignTokens.primary)
                        .padding(.horizontal, DesignTokens.Space.sm).padding(.vertical, DesignTokens.Space.xs)
                        .background(DesignTokens.surfaceContainer, in: Capsule())
                    Text(place.name)
                        .font(.title2.weight(.bold)).foregroundStyle(DesignTokens.onSurface)
                        .accessibilityIdentifier("detail.name")
                }
                Spacer()
                if place.hasRank { RankBadge(rank: place.rank) }
                BookmarkButton(place: place, bookmarks: bookmarks, onLogin: onLogin)
            }
            rating
            if let address = place.roadAddress {
                Divider().overlay(DesignTokens.outlineVariant)
                Label(address, systemImage: "mappin.and.ellipse")
                    .font(.subheadline).foregroundStyle(DesignTokens.onSurfaceVariant)
                    .accessibilityIdentifier("detail.address")
            }
            Button(action: onWriteReview) {
                Label("리뷰 쓰기", systemImage: "square.and.pencil")
                    .font(.body.weight(.semibold)).foregroundStyle(.white)
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .background(DesignTokens.primary, in: RoundedRectangle(cornerRadius: DesignTokens.Radius.card))
            }
            .accessibilityIdentifier("detail.writeReview")
        }
        .padding(DesignTokens.Space.md)
        .background(DesignTokens.surfaceLowest, in: RoundedRectangle(cornerRadius: DesignTokens.Radius.panel))
        .overlay(RoundedRectangle(cornerRadius: DesignTokens.Radius.panel).stroke(DesignTokens.outlineVariant))
    }

    @ViewBuilder
    private var rating: some View {
        if place.ratingAvg != nil {
            HStack(spacing: DesignTokens.Space.sm) {
                HStack(spacing: 2) {
                    ForEach(Array(RatingFormat.stars(place.ratingAvg).enumerated()), id: \.offset) { _, fill in
                        Image(systemName: Self.symbol(fill)).foregroundStyle(DesignTokens.starAmber)
                    }
                }
                .accessibilityHidden(true)
                Text(RatingFormat.ratingText(place.ratingAvg))
                    .font(.headline).foregroundStyle(DesignTokens.onSurface)
                Text(RatingFormat.reviewCountLabel(place.reviewCount))
                    .font(.subheadline).foregroundStyle(DesignTokens.onSurfaceVariant)
            }
        } else {
            Text(RatingFormat.ratingText(nil)).font(.subheadline).foregroundStyle(DesignTokens.onSurfaceVariant)
        }
    }

    private var preview: some View {
        VStack(alignment: .leading, spacing: DesignTokens.Space.sm) {
            Text("위치 미리보기").font(.headline).foregroundStyle(DesignTokens.onSurface)
            PlacePreviewMap(place: place)
                .frame(height: 160)
                .clipShape(RoundedRectangle(cornerRadius: DesignTokens.Radius.card))
                .accessibilityIdentifier("detail.preview")
        }
    }

    private static func symbol(_ fill: RatingFormat.StarFill) -> String {
        switch fill {
        case .full: "star.fill"
        case .half: "star.leadinghalf.filled"
        case .empty: "star"
        }
    }
}

/// 순위 배지 (warm-orange 원, 흰 숫자)
struct RankBadge: View {
    let rank: Int

    var body: some View {
        Text("\(rank)")
            .font(.system(.footnote, design: .monospaced).weight(.bold)).foregroundStyle(.white)
            .frame(width: 32, height: 32).background(DesignTokens.warmOrange, in: Circle())
            .accessibilityLabel("\(rank)위")
    }
}
