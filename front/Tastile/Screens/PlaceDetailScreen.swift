import SwiftUI
import TastileCore

/// 식당 상세: 목록에서 넘긴 값 + 메뉴(place-menus.md) + 방문자가 고른 버튼 개수(place-review-tags.md) + 내 일기 수. 사진·항목별 평점은 데이터가 없어 그리지 않는다.
struct PlaceDetailScreen: View {
    let place: PlaceSummary
    let api: any TastileAPI
    let bookmarks: BookmarkModel
    /// 비로그인이 하트를 누르면 (로그인하면 이 상세로 돌아온다)
    let onLogin: () -> Void
    let onWriteReview: () -> Void
    /// 이 가게의 내 일기 수. 0이면 `내 일기 N편` 줄을 그리지 않는다
    var myDiaryCount: Int = 0
    var onMyDiaries: (() -> Void)?
    /// 많은 순, 0명 제외. 비었으면 영역을 그리지 않는다
    @State private var tagCounts: [ReviewTagCount] = []
    /// 비었으면 카드를 그리지 않는다
    @State private var menus = PlaceMenus.none
    @State private var showsAllMenus = false
    @Environment(\.openURL) private var openURL

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: DesignTokens.Space.md) {
                summaryCard
                if !menus.isEmpty { menuCard }
                if !tagCounts.isEmpty { tags }
                location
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
            VStack(spacing: DesignTokens.Space.sm) {
                if myDiaryCount > 0, let onMyDiaries {
                    Button(action: onMyDiaries) {
                        HStack {
                            Text("내 일기 \(myDiaryCount)편")
                            Image(systemName: "chevron.right")
                        }
                        .font(.rounded(.subheadline)).foregroundStyle(DesignTokens.primary)
                    }
                    .buttonStyle(.pressable)
                    .accessibilityIdentifier("detail.myDiaries")
                }
                Button(action: onWriteReview) { Text("일기 쓰기 ✍️") }
                    .buttonStyle(.primaryAction)
                    .accessibilityIdentifier("detail.writeReview")
            }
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
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            BookmarkButton(place: place, bookmarks: bookmarks, onLogin: onLogin)
        }
        .padding(DesignTokens.Space.md)
        .whiteCard(radius: DesignTokens.Radius.panel)
    }

    /// `한식 · ★ 4.8 · 342명 다녀감`. 다녀간 사람이 없으면 `한식 · 아직 다녀간 사람 없음`
    private var rating: some View {
        HStack(spacing: 6) {
            Text(CategoryLabel.label(for: place.category))
            Text("·")
            if place.ratingAvg != nil {
                Image(systemName: "star.fill").foregroundStyle(DesignTokens.starAmber).imageScale(.small)
                Text(RatingFormat.ratingText(place.ratingAvg))
                Text("·")
                Text(RatingFormat.visitorsLabel(place.reviewCount))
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

    /// 지도 미리보기 대신 주소와 네이버 지도 열기 (front-list-first.md 4). 앱이 없으면 웹으로 연다
    private var location: some View {
        VStack(alignment: .leading, spacing: DesignTokens.Space.sm) {
            if let address = place.roadAddress {
                Label(address, systemImage: "mappin.and.ellipse")
                    .font(.subheadline).foregroundStyle(DesignTokens.onSurface)
                    .accessibilityIdentifier("detail.address")
            }
            Button("네이버 지도에서 보기", action: openNaverMap)
                .buttonStyle(.secondaryAction)
                .accessibilityIdentifier("detail.openMap")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(DesignTokens.Space.md)
        .whiteCard(radius: DesignTokens.Radius.panel)
    }

    private func openNaverMap() {
        let app = NaverMapLink.app(name: place.name, lat: place.lat, lng: place.lng)
        if UIApplication.shared.canOpenURL(app) { openURL(app) } else { openURL(NaverMapLink.web(name: place.name)) }
    }
}
