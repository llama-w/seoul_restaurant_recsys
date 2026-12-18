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
    /// `지도에서 찾아보기`: 지도 탭으로 옮긴다
    let onShowMap: () -> Void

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
            EmptyState(emoji: "💛", text: "로그인하고 마음에 드는 가게를 저장해 보세요", id: "bookmarks.empty") {
                Button("로그인", action: onLogin)
                    .buttonStyle(.primaryAction)
                    .padding(.horizontal, DesignTokens.Space.lg)
                    .accessibilityIdentifier("bookmarks.login")
            }
        } else if bookmarks.items.isEmpty {
            if bookmarks.loadFailed {
                EmptyState(emoji: "💛", text: "즐겨찾기를 불러오지 못했어요", id: "bookmarks.empty") {
                    Button("다시 시도") { Task { await bookmarks.load() } }
                        .buttonStyle(.secondaryAction)
                        .padding(.horizontal, DesignTokens.Space.lg)
                }
            } else {
                EmptyState(emoji: "💛", text: "아직 즐겨찾기가 없어요", id: "bookmarks.empty") {
                    Button("지도에서 찾아보기", action: onShowMap)
                        .buttonStyle(.secondaryAction)
                        .padding(.horizontal, DesignTokens.Space.lg)
                        .accessibilityIdentifier("bookmarks.showMap")
                }
            }
        } else {
            ScrollView {
                LazyVStack(spacing: DesignTokens.Space.sm) {
                    ForEach(bookmarks.items) { place in card(place) }
                }
                .padding(DesignTokens.Space.md)
            }
            .refreshable { await bookmarks.load() }
        }
    }

    /// 지도 시트의 가게 카드와 같은 모양
    private func card(_ place: PlaceSummary) -> some View {
        HStack(spacing: 0) {
            Button { path.append(.detail(place)) } label: { PlaceRow(item: place) }
                .buttonStyle(.pressable)
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isButton)
                .accessibilityIdentifier("bookmarks.row.\(place.id)")
            BookmarkButton(place: place, bookmarks: bookmarks, onLogin: onLogin)
                .padding(.trailing, DesignTokens.Space.sm)
        }
        .whiteCard()
    }
}
