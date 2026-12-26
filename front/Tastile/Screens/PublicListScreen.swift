import SwiftUI
import TastileCore

/// 공개 리스트 화면: 가게 카드(누르면 지도), 좋아요, 공유, `…`(신고). 내 리스트면 좋아요는 수만 보인다.
struct PublicListScreen: View {
    let likes: PublicLikesModel
    let session: SessionModel
    let onLogin: () -> Void
    let onSelectPlace: (PlaceSummary) -> Void
    let onOpenProfile: (Int) -> Void
    /// 둘러보기 목록이 낡았다 (신고했거나 볼 수 없게 됐다)
    let onOutdated: () -> Void

    @State private var model: PublicListDetailModel
    @State private var confirmsReport = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// 좋아요를 켤 때마다 올라가 한 번 튄다
    @State private var bounce = 0

    init(model: PublicListDetailModel, likes: PublicLikesModel, session: SessionModel, onLogin: @escaping () -> Void,
         onSelectPlace: @escaping (PlaceSummary) -> Void, onOpenProfile: @escaping (Int) -> Void,
         onOutdated: @escaping () -> Void) {
        _model = State(initialValue: model)
        self.likes = likes
        self.session = session
        self.onLogin = onLogin
        self.onSelectPlace = onSelectPlace
        self.onOpenProfile = onOpenProfile
        self.onOutdated = onOutdated
    }

    var body: some View {
        ScrollView {
            LazyVStack(spacing: DesignTokens.Space.sm) {
                if let detail = model.detail {
                    content(detail)
                } else if model.state == .notFound {
                    EmptyState(emoji: "🔒", text: "지금은 볼 수 없는 리스트예요", id: "publicList.notFound") { EmptyView() }
                } else if model.state == .failed {
                    EmptyState(emoji: "🥲", text: "리스트를 불러오지 못했어요", id: "publicList.failed") {
                        Button("다시 시도") { Task { await model.load() } }
                            .buttonStyle(.secondaryAction)
                    }
                } else {
                    ProgressView().padding(DesignTokens.Space.lg)
                }
            }
            .padding(DesignTokens.Space.md)
        }
        .refreshable { await load() }
        .task(id: session.revision) { await load() }
        .onDisappear { likes.dismissMessage() }
        .background(DesignTokens.background.ignoresSafeArea())
        .navigationTitle("리스트")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                if let detail = model.detail {
                    ShareLink(item: ShareText.folder(name: detail.name, emoji: detail.emoji, places: detail.places)) {
                        Image(systemName: "square.and.arrow.up")
                    }
                    .accessibilityLabel("공유")
                    .accessibilityIdentifier("publicList.share")
                    if !detail.mine {
                        Menu {
                            Button("신고하기", role: .destructive, action: askReport)
                        } label: {
                            Image(systemName: "ellipsis.circle")
                        }
                        .accessibilityLabel("더 보기")
                        .accessibilityIdentifier("publicList.menu")
                    }
                }
            }
        }
        .confirmationDialog("이 리스트를 신고할까요?", isPresented: $confirmsReport, titleVisibility: .visible) {
            Button("신고", role: .destructive) {
                Task { if await model.report() == .loginRequired { onLogin() } }
            }
        }
    }

    private func load() async {
        model.onReported = { onOutdated() }
        await model.load()
        if model.state == .notFound { onOutdated() }
    }

    private func askReport() {
        if session.isLoggedIn { confirmsReport = true } else { onLogin() }
    }

    @ViewBuilder
    private func content(_ detail: PublicListDetail) -> some View {
        header(detail)
        if let message = likes.message { ErrorText(message: message) }
        if let notice = model.notice {
            Text(notice).font(.footnote.weight(.semibold)).foregroundStyle(DesignTokens.primary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityIdentifier("publicList.notice")
        }
        if detail.places.isEmpty {
            EmptyState(emoji: "🍽", text: "지금 영업 중인 가게가 없어요", id: "publicList.empty") { EmptyView() }
        }
        ForEach(detail.places) { place in card(place) }
    }

    private func header(_ detail: PublicListDetail) -> some View {
        VStack(spacing: DesignTokens.Space.sm) {
            ListArt(emoji: detail.emoji)
            Text(detail.name).font(.rounded(.title2)).foregroundStyle(DesignTokens.onSurface)
                .accessibilityAddTraits(.isHeader)
            Button { onOpenProfile(detail.owner.userId) } label: {
                Text("\(detail.owner.nickname) ›")
                    .font(.rounded(.subheadline, weight: .semibold)).foregroundStyle(DesignTokens.primary)
                    .frame(minHeight: DesignTokens.Size.selectablePill)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.pressable)
            .accessibilityLabel("\(detail.owner.nickname)님의 맛집 보기")
            .accessibilityIdentifier("publicList.owner")
            likeArea(detail)
        }
        .multilineTextAlignment(.center)
        .padding(DesignTokens.Space.md)
        .frame(maxWidth: .infinity)
        .whiteCard(radius: DesignTokens.Radius.panel)
    }

    @ViewBuilder
    private func likeArea(_ detail: PublicListDetail) -> some View {
        let state = likes.state(detail.folderId)
        let liked = state?.liked ?? detail.liked
        let count = state?.likeCount ?? detail.likeCount
        if detail.mine {
            Text("내 리스트 · ♥ \(count)")
                .font(.rounded(.body)).foregroundStyle(DesignTokens.onSurfaceVariant)
                .accessibilityIdentifier("publicList.likeCount")
        } else {
            Button {
                Task { if await likes.toggle(folderId: detail.folderId) == .loginRequired { onLogin() } }
            } label: {
                HStack(spacing: DesignTokens.Space.sm) {
                    Image(systemName: liked ? "heart.fill" : "heart").symbolEffect(.bounce, value: bounce)
                    Text("좋아요 \(count)")
                }
                .font(.rounded(.body))
                .foregroundStyle(liked ? Color.white : DesignTokens.warmOrange)
                .padding(.horizontal, DesignTokens.Space.lg).padding(.vertical, DesignTokens.Space.sm)
                .frame(minHeight: DesignTokens.Size.selectablePill)
                .background(liked ? DesignTokens.warmOrange : DesignTokens.primaryContainerSoft, in: Capsule())
                .contentShape(Capsule())
            }
            .buttonStyle(.pressable)
            .onChange(of: liked) { _, isLiked in
                if isLiked && !reduceMotion { bounce += 1 }
            }
            .accessibilityAddTraits(liked ? .isSelected : [])
            .accessibilityIdentifier("publicList.like")
        }
    }

    private func card(_ place: PlaceSummary) -> some View {
        HStack(spacing: 0) {
            Button { onSelectPlace(place) } label: { PlaceRow(item: place) }
                .buttonStyle(.pressable)
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isButton)
                .accessibilityIdentifier("publicList.place.\(place.id)")
            PlaceMenu(place: place).padding(.trailing, DesignTokens.Space.sm)
        }
        .whiteCard()
    }
}
