import SwiftUI
import TastileCore

/// 맛집 리스트 탭 윗부분 (front-list-first.md 2-1~2-3): 검색창, 동네 칩, 추천 가로 줄.
/// 아래의 공개 리스트는 `PublicListsScreen`이 이어 그린다.
struct ListsTopSection: View {
    let recommend: RecommendModel
    let bookmarks: BookmarkModel
    let onSearch: () -> Void
    let onPickArea: () -> Void
    let onLogin: () -> Void
    let onOpenPlace: (PlaceSummary) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: DesignTokens.Space.md) {
            searchBar
            Button(action: onPickArea) {
                Text(recommend.area.chipLabel)
                    .font(.rounded(.subheadline, weight: .semibold))
                    .foregroundStyle(DesignTokens.onSurface)
                    .padding(.horizontal, DesignTokens.Space.md)
                    .frame(minHeight: DesignTokens.Size.categoryPill)
                    .background(DesignTokens.surfaceLowest, in: Capsule())
                    .softShadow()
            }
            .buttonStyle(.pressable)
            .accessibilityIdentifier("lists.area")
            header
            row
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var searchBar: some View {
        Button(action: onSearch) {
            HStack(spacing: DesignTokens.Space.sm) {
                Image(systemName: "magnifyingglass")
                Text("주소, 역, 가게 검색").lineLimit(1)
                Spacer(minLength: 0)
            }
            .font(.subheadline).foregroundStyle(DesignTokens.onSurfaceVariant)
            .padding(.horizontal, DesignTokens.Space.md)
            .frame(height: DesignTokens.Size.searchRow)
            .background(DesignTokens.surfaceLowest, in: RoundedRectangle(cornerRadius: DesignTokens.Radius.control))
            .softShadow()
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("주소, 역, 가게 검색")
        .accessibilityIdentifier("lists.search")
    }

    private var header: some View {
        HStack {
            Text(recommend.title)
                .font(.rounded(.headline)).foregroundStyle(DesignTokens.onSurface)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("lists.recommend.title")
            Spacer(minLength: DesignTokens.Space.sm)
            HStack(spacing: 2) {
                sortButton("취향", .taste)
                sortButton("인기", .popular)
            }
            .padding(2)
            .background(DesignTokens.surfaceLow, in: Capsule())
        }
    }

    private func sortButton(_ title: String, _ sort: RecommendModel.Sort) -> some View {
        let active = recommend.sort == sort
        return Button {
            if !recommend.setSort(sort) { onLogin() }
        } label: {
            Text(title)
                .font(.rounded(.footnote))
                .foregroundStyle(active ? Color.white : DesignTokens.onSurfaceVariant)
                .padding(.horizontal, 12).frame(minHeight: 32)
                .background(active ? DesignTokens.warmOrange : Color.clear, in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(active ? .isSelected : [])
        .accessibilityIdentifier("lists.sort.\(sort == .taste ? "taste" : "popular")")
    }

    @ViewBuilder
    private var row: some View {
        switch recommend.state {
        case .loading:
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: DesignTokens.Space.sm) {
                    ForEach(0..<3, id: \.self) { _ in
                        RoundedRectangle(cornerRadius: DesignTokens.Radius.panel)
                            .fill(DesignTokens.surfaceLow)
                            .frame(width: DesignTokens.Size.recommendCard, height: DesignTokens.Size.recommendCardHeight)
                    }
                }
            }
            .scrollDisabled(true)
            .accessibilityLabel("추천을 불러오는 중")
        case .failed:
            HStack(spacing: DesignTokens.Space.sm) {
                ErrorText(message: RecommendModel.failedMessage)
                Button("다시 시도") { recommend.retry() }
                    .buttonStyle(.secondaryAction)
                    .accessibilityIdentifier("lists.recommend.retry")
            }
        case .empty:
            Text(RecommendModel.emptyMessage)
                .font(.footnote).foregroundStyle(DesignTokens.onSurfaceVariant)
                .accessibilityIdentifier("lists.recommend.empty")
        case .loaded(let places):
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: DesignTokens.Space.sm) {
                    ForEach(places) { place in
                        RecommendCard(place: place, bookmarks: bookmarks, onLogin: onLogin) { onOpenPlace(place) }
                    }
                }
                .padding(.vertical, DesignTokens.Space.xs)
            }
        }
    }
}

/// 추천 카드: 업종 그림 문자, 이름, `★ 4.8 (342)`, 하트. 누르면 가게 상세
private struct RecommendCard: View {
    let place: PlaceSummary
    let bookmarks: BookmarkModel
    let onLogin: () -> Void
    let onOpen: () -> Void

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Button(action: onOpen) {
                VStack(alignment: .leading, spacing: DesignTokens.Space.xs) {
                    CategoryTileView(category: place.category,
                                     width: DesignTokens.Size.recommendCard - DesignTokens.Space.sm * 2,
                                     height: DesignTokens.Size.recommendTile)
                    Text(place.name)
                        .font(.rounded(.subheadline, weight: .semibold)).foregroundStyle(DesignTokens.onSurface)
                        .lineLimit(2).multilineTextAlignment(.leading)
                    Spacer(minLength: 0)
                    Text(rating).font(.footnote).foregroundStyle(DesignTokens.onSurfaceVariant)
                }
                .padding(DesignTokens.Space.sm)
                .frame(width: DesignTokens.Size.recommendCard, height: DesignTokens.Size.recommendCardHeight, alignment: .topLeading)
                .whiteCard(radius: DesignTokens.Radius.panel)
                .contentShape(Rectangle())
            }
            .buttonStyle(.pressable)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isButton)
            .accessibilityIdentifier("lists.recommend.\(place.id)")
            BookmarkButton(place: place, bookmarks: bookmarks, onLogin: onLogin)
        }
    }

    private var rating: String {
        place.reviewCount > 0
            ? "★ \(RatingFormat.ratingText(place.ratingAvg)) \(RatingFormat.reviewCountText(place.reviewCount))"
            : RatingFormat.noReviewYetText
    }
}

/// 동네 고르기 시트: `서울 전체`와 25개 구 (front-list-first.md 2-2)
struct AreaPickerSheet: View {
    let selected: RecommendArea
    let onPick: (RecommendArea) -> Void

    var body: some View {
        NavigationStack {
            List([SeoulDistricts.all] + SeoulDistricts.districts, id: \.title) { area in
                Button { onPick(area) } label: {
                    HStack {
                        Text(area.title).foregroundStyle(DesignTokens.onSurface)
                        Spacer()
                        if area.title == selected.title {
                            Image(systemName: "checkmark").foregroundStyle(DesignTokens.warmOrange)
                        }
                    }
                }
                .accessibilityAddTraits(area.title == selected.title ? .isSelected : [])
                .accessibilityIdentifier("area.\(area.title)")
            }
            .navigationTitle("동네 고르기")
            .navigationBarTitleDisplayMode(.inline)
        }
        .presentationDetents([.medium, .large])
    }
}
