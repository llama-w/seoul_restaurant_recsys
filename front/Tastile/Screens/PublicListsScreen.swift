import SwiftUI
import TastileCore

/// `맛집 리스트` 탭 (place-public-lists.md "앱"): 둘러보기 → 리스트 → 프로필. 로그인 없이 본다.
struct PublicListsScreen: View {
    enum Route: Hashable {
        case list(Int)
        case profile(Int)
    }

    static let emptyText = "첫 맛집 리스트를 공개해 보세요"

    let lists: PublicListsModel
    let likes: PublicLikesModel
    let session: SessionModel
    let api: TastileAPI
    let onLogin: () -> Void
    /// 리스트의 가게를 눌렀을 때: 지도 탭에서 그 가게를 고른다
    let onSelectPlace: (PlaceSummary) -> Void
    let onShowFolders: () -> Void

    @State private var path: [Route] = []

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                LazyVStack(spacing: DesignTokens.Space.sm) {
                    header
                    content
                }
                .padding(DesignTokens.Space.md)
            }
            .refreshable { await lists.load() }
            // 처음 열 때와 폴더를 바꾼 뒤 돌아올 때
            .task { await lists.appear() }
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
                        likes: likes, session: session, onLogin: onLogin, onSelectPlace: onSelectPlace,
                        onOpenProfile: { path.append(.profile($0)) }, onOutdated: { lists.markStale() })
                case .profile(let userId):
                    PublicProfileScreen(model: PublicProfileModel(userId: userId, api: api), likes: likes) {
                        path.append(.list($0))
                    }
                }
            }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: DesignTokens.Space.sm) {
            Text("맛집 리스트 🍽").font(.rounded(.largeTitle)).foregroundStyle(DesignTokens.onSurface)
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
                ListArt(emoji: card.emoji)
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
