import SwiftUI
import TastileCore

/// 즐겨찾기 탭 (place-bookmarks.md "화면"): 최근 저장 순, 누르면 상세, 하트를 다시 누르면 해제.
struct BookmarksScreen: View {
    enum Route: Hashable {
        case detail(PlaceSummary)
        case review(PlaceSummary)
    }

    let bookmarks: BookmarkModel
    let session: SessionModel
    let map: MapModel
    let naver: NaverAuth
    let api: TastileAPI
    let onLogin: () -> Void

    @State private var path: [Route] = []

    var body: some View {
        NavigationStack(path: $path) {
            content
                .navigationTitle("즐겨찾기")
                .background(DesignTokens.background.ignoresSafeArea())
                .navigationDestination(for: Route.self) { route in
                    switch route {
                    case .detail(let place):
                        PlaceDetailScreen(place: place, api: api, showsMap: naver.showsMap, bookmarks: bookmarks, onLogin: onLogin) {
                            if session.isLoggedIn { path.append(.review(place)) } else { onLogin() }
                        }
                    case .review(let place):
                        ReviewWriteScreen(model: ReviewModel(place: place, api: api, session: session,
                                                             onReviewed: { [map] in map.reviewed() })) { outcome in
                            switch outcome {
                            case .reviewed: path = []
                            case .loginRequired: onLogin()
                            }
                        }
                    }
                }
        }
        // 탭을 열 때마다 서버 목록으로 맞춘다
        .task { await bookmarks.load() }
    }

    @ViewBuilder
    private var content: some View {
        if !session.isLoggedIn {
            empty(text: "로그인하고 마음에 드는 가게를 저장해 보세요") {
                Button("로그인", action: onLogin)
                    .buttonStyle(.borderedProminent).tint(DesignTokens.warmOrange)
                    .accessibilityIdentifier("bookmarks.login")
            }
        } else if bookmarks.items.isEmpty {
            if bookmarks.loadFailed {
                empty(text: "즐겨찾기를 불러오지 못했어요") {
                    Button("다시 시도") { Task { await bookmarks.load() } }.tint(DesignTokens.primary)
                }
            } else {
                empty(text: "마음에 드는 가게를 저장해 보세요") { EmptyView() }
            }
        } else {
            List(bookmarks.items) { place in
                HStack(spacing: DesignTokens.Space.sm) {
                    Button { path.append(.detail(place)) } label: { BookmarkRow(place: place) }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("bookmarks.row.\(place.id)")
                    BookmarkButton(place: place, bookmarks: bookmarks, onLogin: onLogin)
                }
                .listRowBackground(DesignTokens.surfaceLowest)
            }
            .listStyle(.plain)
            .refreshable { await bookmarks.load() }
        }
    }

    private func empty<Action: View>(text: String, @ViewBuilder action: () -> Action) -> some View {
        VStack(spacing: DesignTokens.Space.md) {
            Image(systemName: "heart").font(.largeTitle).foregroundStyle(DesignTokens.onSurfaceVariant)
                .accessibilityHidden(true)
            Text(text).font(.body).foregroundStyle(DesignTokens.onSurfaceVariant)
                .multilineTextAlignment(.center)
                .accessibilityIdentifier("bookmarks.empty")
            action()
        }
        .padding(DesignTokens.Space.lg)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct BookmarkRow: View {
    let place: PlaceSummary

    var body: some View {
        VStack(alignment: .leading, spacing: DesignTokens.Space.xs) {
            Text(place.name).font(.body.weight(.semibold)).foregroundStyle(DesignTokens.onSurface).lineLimit(1)
            HStack(spacing: 6) {
                Text(CategoryLabel.label(for: place.category))
                if place.ratingAvg != nil {
                    Image(systemName: "star.fill").foregroundStyle(DesignTokens.starAmber).imageScale(.small)
                    Text(RatingFormat.ratingText(place.ratingAvg))
                    Text(RatingFormat.reviewCountText(place.reviewCount))
                } else {
                    Text(RatingFormat.ratingText(nil))
                }
            }
            .font(.footnote).foregroundStyle(DesignTokens.onSurfaceVariant)
            if let address = place.roadAddress {
                Text(address).font(.footnote).foregroundStyle(DesignTokens.onSurfaceVariant).lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, DesignTokens.Space.xs)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}
