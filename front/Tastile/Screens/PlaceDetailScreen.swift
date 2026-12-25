import SwiftUI
import TastileCore

/// 식당 상세: 목록에서 넘긴 값 + 메뉴(place-menus.md) + 리뷰 선택 버튼 개수(place-review-tags.md). 사진·항목별 평점은 데이터가 없어 그리지 않는다.
struct PlaceDetailScreen: View {
    let place: PlaceSummary
    let api: any TastileAPI
    let showsMap: Bool
    let bookmarks: BookmarkModel
    /// 비로그인이 하트를 누르면 (로그인하면 이 상세로 돌아온다)
    let onLogin: () -> Void
    let onWriteReview: () -> Void
    /// 많은 순, 0명 제외. 비었으면 영역을 그리지 않는다
    @State private var tagCounts: [ReviewTagCount] = []
    /// 비었으면 카드를 그리지 않는다
    @State private var menus = PlaceMenus.none
    @State private var showsAllMenus = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: DesignTokens.Space.md) {
                summaryCard
                if !menus.isEmpty { menuCard }
                if !tagCounts.isEmpty { tags }
                if showsMap { preview }
            }
            .padding(DesignTokens.Space.md)
        }
        .task(id: place.id) { tagCounts = await ReviewTagCount.loadCounts(api: api, placeId: place.id) }
        .task(id: place.id) {
            showsAllMenus = false
            menus = await PlaceMenus.load(api: api, placeId: place.id)
        }
        .background(DesignTokens.background.ignoresSafeArea())
        .navigationTitle("식당 상세")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                ShareLink(item: ShareText.place(place)) { Image(systemName: "square.and.arrow.up") }
                    .accessibilityLabel("공유")
                    .accessibilityIdentifier("detail.share")
            }
        }
        .safeAreaInset(edge: .bottom) {
            Button(action: onWriteReview) { Text("평점 남기기 ✍️") }
                .buttonStyle(.primaryAction)
                .accessibilityIdentifier("detail.writeReview")
                .padding(.horizontal, DesignTokens.Space.md).padding(.vertical, DesignTokens.Space.sm)
                .background(DesignTokens.background)
        }
    }

    /// 맨 위 카드: 업종 그림 원, 가게 이름, `업종 · ★ 4.8 (342)`, 주소. 하트는 오른쪽 위.
    private var summaryCard: some View {
        HStack(alignment: .top, spacing: DesignTokens.Space.md) {
            EmojiBadge(emoji: CategoryLabel.emoji(for: place.category))
            VStack(alignment: .leading, spacing: DesignTokens.Space.xs) {
                Text(place.name)
                    .font(.rounded(.title2)).foregroundStyle(DesignTokens.onSurface)
                    .accessibilityIdentifier("detail.name")
                rating
                if let address = place.roadAddress {
                    Label(address, systemImage: "mappin.and.ellipse")
                        .font(.subheadline).foregroundStyle(DesignTokens.onSurfaceVariant)
                        .accessibilityIdentifier("detail.address")
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            BookmarkButton(place: place, bookmarks: bookmarks, onLogin: onLogin)
        }
        .padding(DesignTokens.Space.md)
        .whiteCard(radius: DesignTokens.Radius.panel)
    }

    /// `한식 · ★ 4.8 (342)`. 리뷰가 없으면 `한식 · 아직 리뷰 없음`
    private var rating: some View {
        HStack(spacing: 6) {
            Text(CategoryLabel.label(for: place.category))
            Text("·")
            if place.ratingAvg != nil {
                Image(systemName: "star.fill").foregroundStyle(DesignTokens.starAmber).imageScale(.small)
                Text(RatingFormat.ratingText(place.ratingAvg))
                Text(RatingFormat.reviewCountText(place.reviewCount))
            } else {
                Text(RatingFormat.noReviewYetText)
            }
        }
        .font(.subheadline).foregroundStyle(DesignTokens.onSurfaceVariant)
        .accessibilityElement(children: .combine)
    }

    /// 메뉴 이름만. 가격은 오래된 자료라 보여 주지 않는다
    private var menuCard: some View {
        VStack(alignment: .leading, spacing: DesignTokens.Space.sm) {
            Text("메뉴").font(.rounded(.headline)).foregroundStyle(DesignTokens.onSurface)
            VStack(alignment: .leading, spacing: DesignTokens.Space.sm) {
                // 같은 가게 안에서 이름은 겹치지 않는다
                ForEach(menus.visible(expanded: showsAllMenus), id: \.self) { name in
                    Text(name).font(.subheadline).foregroundStyle(DesignTokens.onSurface)
                        .accessibilityIdentifier("detail.menu.item")
                }
            }
            if let more = menus.moreLabel(expanded: showsAllMenus) {
                Button(more) { showsAllMenus = true }
                    .font(.rounded(.footnote, weight: .semibold)).foregroundStyle(DesignTokens.warmOrange)
                    .buttonStyle(.pressable)
                    .accessibilityIdentifier("detail.menu.more")
            }
            Text(menus.footnote)
                .font(.caption).foregroundStyle(DesignTokens.onSurfaceVariant)
                .accessibilityIdentifier("detail.menu.footnote")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(DesignTokens.Space.md)
        .whiteCard(radius: DesignTokens.Radius.panel)
    }

    private var tags: some View {
        VStack(alignment: .leading, spacing: DesignTokens.Space.sm) {
            Text("방문자들이 고른 것").font(.rounded(.headline)).foregroundStyle(DesignTokens.onSurface)
            FlowLayout {
                ForEach(tagCounts, id: \.tag) { line in
                    HStack(spacing: DesignTokens.Space.xs) {
                        Text(line.tag.label)
                        Text("\(line.count)").fontWeight(.bold)
                    }
                    .font(.rounded(.footnote, weight: .semibold)).foregroundStyle(DesignTokens.warmOrange)
                    .padding(.horizontal, DesignTokens.Space.md).frame(height: DesignTokens.Size.categoryPill)
                    .background(DesignTokens.primaryContainerSoft, in: Capsule())
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(DesignTokens.Space.md)
        .whiteCard(radius: DesignTokens.Radius.panel)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("detail.tags")
    }

    private var preview: some View {
        PlacePreviewMap(place: place)
            .frame(height: DesignTokens.Size.mapPreview)
            .clipShape(RoundedRectangle(cornerRadius: DesignTokens.Radius.panel))
            .softShadow()
            .accessibilityIdentifier("detail.preview")
    }
}
