import SwiftUI
import TastileCore

/// `맛집 리스트` 탭 (front-list-first.md 2, place-public-lists.md "앱"): 검색·동네·추천 줄 → 공개 리스트.
/// 가게 상세와 일기 쓰기도 이 탭 안에서 연다. 로그인 없이 본다.
struct PublicListsScreen: View {
    enum Route: Hashable {
        case list(Int)
        case profile(Int)
        case detail(PlaceSummary)
        case review(PlaceSummary)
        case placeDiaries(PlaceSummary)
        case diary(MyReviewItem)
        case edit(MyReviewItem)
    }

    static let emptyText = "첫 맛집 리스트를 공개해 보세요"

    let lists: PublicListsModel
    let likes: PublicLikesModel
    let recommend: RecommendModel
    let session: SessionModel
    let api: TastileAPI
    let bookmarks: BookmarkModel
    let myReviews: MyReviewsModel
    let onLogin: () -> Void
    let onReviewed: () -> Void
    let onShowFolders: () -> Void

    @State private var path: [Route] = []
    /// 검색 화면 (열 때마다 새 모델: 지난 검색어를 남기지 않는다)
    @State private var search: SearchModel?
    @State private var pickingArea = false

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                LazyVStack(spacing: DesignTokens.Space.sm) {
                    ListsTopSection(recommend: recommend, bookmarks: bookmarks,
                                    onSearch: { search = SearchModel(api: api) }, onPickArea: { pickingArea = true },
                                    onLogin: onLogin, onOpenPlace: { path.append(.detail($0)) })
                        .padding(.bottom, DesignTokens.Space.md)
                    header
                    content
                }
                .padding(DesignTokens.Space.md)
            }
            .refreshable {
                recommend.load()
                await lists.load()
            }
            // 처음 열 때와 폴더를 바꾼 뒤 돌아올 때
            .task { await lists.appear() }
            // 이 탭이 보이는 채로 공개 폴더가 바뀌면(추천 카드 하트) 바로 다시 받는다
            .onChange(of: lists.changeCount) { Task { await lists.appear() } }
            // 처음이면 부르고, 일기·즐겨찾기를 바꿨거나 로그인 상태가 바뀌었으면 다시 부른다
            .onAppear(perform: refreshRecommend)
            .onChange(of: session.revision) { refreshRecommend() }
            // 상태 막대 뒤로 카드가 비치지 않게
            .overlay(alignment: .top) {
                DesignTokens.background.ignoresSafeArea(edges: .top).frame(height: 0)
            }
            .background(DesignTokens.background.ignoresSafeArea())
            .navigationTitle("맛집 리스트")
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: Route.self) { route in
                switch route {
                case .list(let folderId):
                    PublicListScreen(
                        model: PublicListDetailModel(folderId: folderId, api: api, session: session, likes: likes),
                        likes: likes, session: session, onLogin: onLogin, onSelectPlace: { path.append(.detail($0)) },
                        onOpenProfile: { path.append(.profile($0)) }, onOutdated: { lists.markStale() })
                case .profile(let userId):
                    PublicProfileScreen(model: PublicProfileModel(userId: userId, api: api), likes: likes) {
                        path.append(.list($0))
                    }
                case .detail(let place):
                    PlaceDetailScreen(place: place, api: api, bookmarks: bookmarks, onLogin: onLogin,
                                      onWriteReview: { writeReview(place) },
                                      myDiaryCount: myReviews.visitCount(placeId: place.id),
                                      onMyDiaries: { path.append(.placeDiaries(place)) })
                case .review(let place):
                    write(ReviewModel(place: place, api: api, session: session, onReviewed: { onReviewed() }))
                case .placeDiaries(let place):
                    PlaceDiariesScreen(place: place, model: myReviews, onOpen: { path.append(.diary($0)) },
                                       onWrite: { writeReview(place) })
                case .diary(let item):
                    DiaryDetailScreen(item: item, model: myReviews, onOpenPlace: { path.append(.detail($0)) },
                                      onEdit: { path.append(.edit($0)) }, onDeleted: { path.removeLast() })
                case .edit(let item):
                    write(ReviewModel(place: item.place, api: api, session: session, editing: item,
                                      onReviewed: { onReviewed() }))
                }
            }
        }
        .fullScreenCover(isPresented: Binding(get: { search != nil }, set: { if !$0 { search = nil } })) {
            if let search {
                SearchScreen(model: search, onSelect: open, onClose: { self.search = nil })
            }
        }
        .sheet(isPresented: $pickingArea) {
            AreaPickerSheet(selected: recommend.area) { area in
                pickingArea = false
                recommend.choose(area)
            }
        }
        // 로그아웃하면 내 것만 보이는 화면(일기)을 닫는다
        .onChange(of: session.isLoggedIn) { _, loggedIn in if !loggedIn { path = [] } }
    }

    private func refreshRecommend() {
        if recommend.state == .loading { recommend.load() } else {
            recommend.reloadIfSessionChanged()
            recommend.reloadIfStale()
        }
    }

    /// 검색 결과: 가게면 상세, 지역·역·주소면 그 근처가 추천 동네가 된다
    private func open(_ item: SearchItem) {
        search = nil
        if let place = item.place { path.append(.detail(place)) } else { recommend.choose(item) }
    }

    /// 비로그인이면 로그인 화면으로 (로그인하면 이 상세로 돌아온다)
    private func writeReview(_ place: PlaceSummary) {
        if session.isLoggedIn { path.append(.review(place)) } else { onLogin() }
    }

    private func write(_ model: ReviewModel) -> some View {
        ReviewWriteScreen(model: model) { outcome in
            switch outcome {
            case .reviewed: path = []
            case .loginRequired: onLogin()
            }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: DesignTokens.Space.sm) {
            Text("맛집 리스트 🍽").font(.rounded(.title2)).foregroundStyle(DesignTokens.onSurface)
                .accessibilityAddTraits(.isHeader)
            Text("다른 사람의 맛집을 구경해요").font(.footnote).foregroundStyle(DesignTokens.onSurfaceVariant)
            HStack(spacing: DesignTokens.Space.sm) {
                ForEach(PublicListSort.allCases, id: \.self) { sort in
                    let selected = lists.sort == sort
                    Button { Task { await lists.select(sort) } } label: {
                        SelectablePill(emoji: sort == .popular ? "🔥" : "✨", title: sort.label, selected: selected)
                    }
                    .buttonStyle(.pressable)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                    .accessibilityIdentifier("lists.sort.\(sort.rawValue)")
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private var content: some View {
        switch lists.state {
        case .loading:
            ProgressView().padding(DesignTokens.Space.lg)
        case .failed:
            EmptyState(emoji: "🥲", text: "맛집 리스트를 불러오지 못했어요", id: "lists.failed") {
                Button("다시 시도") { Task { await lists.load() } }
                    .buttonStyle(.secondaryAction)
            }
        case .empty:
            EmptyState(emoji: "🗺️", text: Self.emptyText, id: "lists.empty") {
                Button("내 리스트로 가기", action: onShowFolders)
                    .buttonStyle(.primaryAction)
                    .accessibilityIdentifier("lists.showFolders")
            }
        case .loaded:
            ForEach(lists.cards) { card in
                PublicListCardRow(card: card, likeCount: likes.pendingCount(card.folderId) ?? card.likeCount) {
                    path.append(.list(card.folderId))
                }
            }
            more
        }
    }

    /// 목록 끝이 보이면 다음 쪽을 받는다
    @ViewBuilder
    private var more: some View {
        if lists.moreFailed {
            Button("더 불러오지 못했어요. 다시 시도") { Task { await lists.loadMore() } }
                .buttonStyle(.secondaryAction)
        } else if lists.hasMore {
            ProgressView().padding(DesignTokens.Space.md)
                .task(id: lists.cards.count) { await lists.loadMore() }
        }
    }
}

/// 리스트 카드: 그림, 이름, 만든 사람, `맛집 N곳`, `♥ N` (둘러보기, 프로필)
struct PublicListCardRow: View {
    let card: PublicListCard
    let likeCount: Int
    let onOpen: () -> Void

    var body: some View {
        Button(action: onOpen) {
            HStack(alignment: .top, spacing: DesignTokens.Space.md) {
                CategoryGridArt(categories: card.categories, fallbackEmoji: card.emoji)
                VStack(alignment: .leading, spacing: DesignTokens.Space.xs) {
                    Text(card.name).font(.rounded(.headline)).foregroundStyle(DesignTokens.onSurface)
                    Text(card.owner.nickname).font(.footnote).foregroundStyle(DesignTokens.onSurfaceVariant)
                    FlowLayout {
                        Text("맛집 \(card.placeCount)곳").foregroundStyle(DesignTokens.onSurfaceVariant)
                        Text("♥ \(likeCount)").foregroundStyle(DesignTokens.warmOrange)
                            .accessibilityLabel("좋아요 \(likeCount)")
                        Text(card.categories.map(CategoryLabel.emoji(for:)).joined()).accessibilityHidden(true)
                    }
                    .font(.rounded(.footnote, weight: .semibold))
                }
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(DesignTokens.Space.md)
            .whiteCard(radius: DesignTokens.Radius.panel)
            .contentShape(Rectangle())
        }
        .buttonStyle(.pressable)
        .accessibilityIdentifier("lists.card.\(card.folderId)")
    }
}

/// 리스트 그림: 폴더에서 고른 그림 문자를 민트→크림 타일에 담는다
struct ListArt: View {
    let emoji: String

    var body: some View {
        Text(emoji)
            .font(.system(size: DesignTokens.Size.bigEmoji))
            .frame(width: DesignTokens.Size.listArt, height: DesignTokens.Size.listArt)
            .background(LinearGradient(colors: [DesignTokens.heroTop, DesignTokens.primaryContainerSoft],
                                       startPoint: .top, endPoint: .bottom),
                        in: RoundedRectangle(cornerRadius: DesignTokens.Radius.card))
            .accessibilityHidden(true)
    }
}
