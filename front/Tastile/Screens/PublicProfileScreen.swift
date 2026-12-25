import SwiftUI
import TastileCore

/// `○○님의 맛집`: 먹 등급 캐릭터, 칭호, 받은 좋아요, 공개 리스트.
struct PublicProfileScreen: View {
    let likes: PublicLikesModel
    let onOpenList: (Int) -> Void

    @State private var model: PublicProfileModel

    init(model: PublicProfileModel, likes: PublicLikesModel, onOpenList: @escaping (Int) -> Void) {
        _model = State(initialValue: model)
        self.likes = likes
        self.onOpenList = onOpenList
    }

    var body: some View {
        ScrollView {
            LazyVStack(spacing: DesignTokens.Space.sm) {
                if let profile = model.profile {
                    hero(profile)
                    ForEach(profile.lists) { card in
                        PublicListCardRow(card: card, likeCount: likes.pendingCount(card.folderId) ?? card.likeCount) {
                            onOpenList(card.folderId)
                        }
                    }
                } else if model.state == .notFound {
                    EmptyState(emoji: "🔒", text: "아직 공개한 리스트가 없어요", id: "profilePublic.notFound") { EmptyView() }
                } else if model.state == .failed {
                    EmptyState(emoji: "🥲", text: "불러오지 못했어요", id: "profilePublic.failed") {
                        Button("다시 시도") { Task { await model.load() } }
                            .buttonStyle(.secondaryAction)
                    }
                } else {
                    ProgressView().padding(DesignTokens.Space.lg)
                }
            }
            .padding(DesignTokens.Space.md)
        }
        .refreshable { await model.load() }
        // 리스트에서 좋아요를 누르고 돌아오면 다시 받는다
        .task { await model.load() }
        .background(DesignTokens.background.ignoresSafeArea())
        .navigationTitle("맛집 프로필")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
    }

    private func hero(_ profile: PublicProfile) -> some View {
        let language = AppLanguage.device
        let level = profile.tasteLevel
        return HeroView(emoji: level.emoji, floating: false) {
            Text(profile.title).font(.rounded(.title2)).foregroundStyle(DesignTokens.onSurface)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("profilePublic.title")
            Text("Lv.\(level.number) \(level.name(language))")
                .font(.rounded(.subheadline)).foregroundStyle(DesignTokens.onSurfaceVariant)
            if !profile.popularBadges.isEmpty || !profile.tasteTitles.isEmpty {
                FlowLayout {
                    ForEach(profile.popularBadges, id: \.self) { TitlePill(text: $0) }
                    ForEach(profile.tasteTitles, id: \.self) { TitlePill(text: $0.name(language)) }
                }
                .fixedSize(horizontal: false, vertical: true)
            }
            Text("받은 좋아요 ♥ \(profile.likeCount)")
                .font(.rounded(.footnote)).foregroundStyle(DesignTokens.warmOrange)
                .accessibilityIdentifier("profilePublic.likes")
        }
        .clipShape(RoundedRectangle(cornerRadius: DesignTokens.Radius.sheet))
    }
}
