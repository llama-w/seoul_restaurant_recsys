import SwiftUI
import TastileCore

/// 내 기록 탭 (front-my-records.md): 취향 나무 + 즐겨찾기 / 내 리뷰. 로그인 전에는 안내 카드 하나.
struct RecordsScreen: View {
    enum Route: Hashable {
        case detail(PlaceSummary)
        case review(PlaceSummary)
    }

    private enum Segment { case bookmarks, reviews }

    let bookmarks: BookmarkModel
    let myReviews: MyReviewsModel
    let session: SessionModel
    let naver: NaverAuth
    let api: TastileAPI
    let onLogin: () -> Void
    let onProfile: () -> Void
    let onReviewed: () -> Void
    /// `지도에서 찾아보기`: 지도 탭으로 옮긴다
    let onShowMap: () -> Void

    @State private var path: [Route] = []
    @State private var segment: Segment = .bookmarks

    var body: some View {
        NavigationStack(path: $path) {
            Group {
                if session.isLoggedIn {
                    ScrollView {
                        VStack(spacing: DesignTokens.Space.md) {
                            header
                            records
                        }
                        .padding(DesignTokens.Space.md)
                    }
                    .refreshable { await load() }
                } else {
                    // 안내 카드 하나는 제목 아래 남는 자리의 가운데에 둔다
                    VStack(spacing: DesignTokens.Space.md) {
                        header
                        Spacer(minLength: 0)
                        guestCard
                        Spacer(minLength: 0)
                    }
                    .padding(DesignTokens.Space.md)
                }
            }
            .background(DesignTokens.background.ignoresSafeArea())
            // 큰 제목은 프로필 동그라미와 한 줄에 직접 그린다. 제목은 상세의 뒤로 버튼에 쓰인다
            .navigationTitle("내 기록")
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: Route.self) { route in
                switch route {
                case .detail(let place):
                    PlaceDetailScreen(place: place, api: api, showsMap: naver.showsMap, bookmarks: bookmarks, onLogin: onLogin) {
                        if session.isLoggedIn { path.append(.review(place)) } else { onLogin() }
                    }
                case .review(let place):
                    ReviewWriteScreen(model: ReviewModel(place: place, api: api, session: session,
                                                         onReviewed: onReviewed)) { outcome in
                        switch outcome {
                        case .reviewed: path = []
                        case .loginRequired: onLogin()
                        }
                    }
                }
            }
        }
        // 탭을 열 때마다·로그인 상태가 바뀔 때 서버 목록으로 맞춘다
        .task(id: session.revision) { await load() }
    }

    private func load() async {
        async let saved: Void = bookmarks.load()
        async let reviews: Void = myReviews.load()
        _ = await (saved, reviews)
    }

    private var header: some View {
        HStack {
            Text("내 기록").font(.rounded(.largeTitle)).foregroundStyle(DesignTokens.onSurface)
                .accessibilityAddTraits(.isHeader)
            Spacer()
            Button(action: onProfile) {
                Text("🙂")
                    .frame(width: DesignTokens.Size.profileButton, height: DesignTokens.Size.profileButton)
                    .background(DesignTokens.primaryContainerSoft, in: Circle())
                    .contentShape(Circle())
            }
            .buttonStyle(.pressable)
            .accessibilityLabel("프로필")
            .accessibilityIdentifier("records.profile")
        }
    }

    @ViewBuilder
    private var records: some View {
        if let count = myReviews.reviewCount { TasteTreeCard(reviewCount: count) }
        HStack(spacing: DesignTokens.Space.sm) {
            segmentButton(.bookmarks, emoji: "💛", title: "즐겨찾기 \(bookmarks.items.count)", id: "records.segment.bookmarks")
            segmentButton(.reviews, emoji: "✍️", title: "내 리뷰 \(myReviews.cards.count)", id: "records.segment.reviews")
        }
        switch segment {
        case .bookmarks: bookmarkList
        case .reviews: MyReviewsList(model: myReviews, onOpen: { path.append(.detail($0)) }, onShowMap: onShowMap)
        }
    }

    private func segmentButton(_ value: Segment, emoji: String, title: String, id: String) -> some View {
        let selected = segment == value
        return Button { segment = value } label: {
            SelectablePill(emoji: emoji, title: title, selected: selected)
        }
        .buttonStyle(.pressable)
        .accessibilityIdentifier(id)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    @ViewBuilder
    private var bookmarkList: some View {
        if !bookmarks.items.isEmpty {
            LazyVStack(spacing: DesignTokens.Space.sm) {
                ForEach(bookmarks.items) { place in card(place) }
            }
        } else if bookmarks.loadFailed {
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

    /// 로그인 전: 탭이 무엇을 하는지 보여 주고 로그인 화면으로 보낸다
    private var guestCard: some View {
        VStack(spacing: DesignTokens.Space.md) {
            Text(TasteTree.Stage.sprout.emoji).font(.system(size: DesignTokens.Size.heroEmoji)).accessibilityHidden(true)
            Text("리뷰를 남기면 취향 나무가 자라요")
                .font(.rounded(.title3)).foregroundStyle(DesignTokens.onSurface)
                .accessibilityIdentifier("records.guest")
            Text("즐겨찾기와 내 리뷰를 여기서 모아 볼 수 있어요")
                .font(.subheadline).foregroundStyle(DesignTokens.onSurfaceVariant)
            Button("카카오로 시작하기", action: onLogin)
                .buttonStyle(KakaoButtonStyle())
                .accessibilityIdentifier("records.kakao")
            Button("이메일로 로그인", action: onLogin)
                .buttonStyle(.secondaryAction)
                .accessibilityIdentifier("records.email")
        }
        .multilineTextAlignment(.center)
        .padding(DesignTokens.Space.lg)
        .frame(maxWidth: .infinity)
        .whiteCard(radius: DesignTokens.Radius.panel)
    }
}
