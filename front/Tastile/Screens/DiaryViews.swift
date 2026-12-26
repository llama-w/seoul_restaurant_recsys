import SwiftUI
import TastileCore

/// 일기장 `일기` 칸 (front-visit-diary.md 2-1): 간 날짜 최근순, 달마다 머리글, 끝에 닿으면 다음 20편.
/// 스크롤과 당겨서 새로고침은 감싸는 화면이 맡는다.
struct DiaryList: View {
    let model: MyReviewsModel
    let onOpen: (MyReviewItem) -> Void
    let onShowMap: () -> Void

    var body: some View {
        content
            .frame(maxWidth: .infinity)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("reviews.list")
    }

    @ViewBuilder
    private var content: some View {
        switch model.state {
        case .loading:
            ProgressView().padding(DesignTokens.Space.lg).accessibilityIdentifier("reviews.loading")
        case .empty:
            EmptyState(emoji: "📔", text: MyReviewsModel.emptyText, id: "reviews.empty") {
                Button(MyReviewsModel.emptyAction, action: onShowMap)
                    .buttonStyle(.secondaryAction)
                    .padding(.horizontal, DesignTokens.Space.lg)
                    .accessibilityIdentifier("reviews.showMap")
            }
        case .failed where model.cards.isEmpty:
            EmptyState(emoji: CategoryLabel.allEmoji, text: MyReviewsModel.failureText, id: "reviews.failed") {
                Button(MyReviewsModel.retryText) { Task { await model.load() } }
                    .buttonStyle(.secondaryAction)
                    .padding(.horizontal, DesignTokens.Space.lg)
                    .accessibilityIdentifier("reviews.retry")
            }
        case .loaded, .failed:
            LazyVStack(alignment: .leading, spacing: DesignTokens.Space.sm) {
                ForEach(model.sections) { section in
                    Text(section.title)
                        .font(.rounded(.subheadline)).foregroundStyle(DesignTokens.onSurfaceVariant)
                        .padding(.top, DesignTokens.Space.sm)
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityIdentifier("reviews.month.\(section.title)")
                    ForEach(section.items, id: \.reviewId) { item in
                        Button { onOpen(item) } label: { DiaryCard(card: MyReviewCard(item)) }
                            .buttonStyle(.pressable)
                            .accessibilityIdentifier("reviews.card.\(item.reviewId)")
                            .onAppear { if item == section.items.last, section == model.sections.last { loadMore() } }
                    }
                }
                if model.isLoadingMore { ProgressView().frame(maxWidth: .infinity) }
            }
        }
    }

    private func loadMore() {
        guard model.hasMore else { return }
        Task { await model.loadMore() }
    }
}

/// 일기 카드: 날짜, 업종 그림, 가게 이름, 별점, 한 줄 평가(2줄까지), 고른 버튼
struct DiaryCard: View {
    let card: MyReviewCard

    var body: some View {
        HStack(alignment: .top, spacing: DesignTokens.Space.md) {
            Text(CategoryLabel.emoji(for: card.place.category))
                .font(.title3)
                .frame(width: DesignTokens.Size.emojiBadge, height: DesignTokens.Size.emojiBadge)
                .background(DesignTokens.primaryContainerSoft, in: Circle())
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: DesignTokens.Space.xs) {
                HStack(alignment: .firstTextBaseline) {
                    Text(card.placeName).font(.rounded(.body)).foregroundStyle(DesignTokens.onSurface).lineLimit(1)
                    Spacer(minLength: DesignTokens.Space.sm)
                    Text(card.dateText).font(.footnote).foregroundStyle(DesignTokens.onSurfaceVariant)
                        .accessibilityIdentifier("reviews.date.\(card.id)")
                }
                DiaryStars(rating: card.rating, caption: card.caption)
                if let text = card.content, !text.isEmpty {
                    Text(text).font(.subheadline).foregroundStyle(DesignTokens.onSurface).lineLimit(2)
                        .multilineTextAlignment(.leading)
                }
            }
        }
        .padding(DesignTokens.Space.md)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(DesignTokens.surfaceLowest, in: RoundedRectangle(cornerRadius: DesignTokens.Radius.card))
        .softShadow()
        .contentShape(Rectangle())
    }
}

/// 별 다섯 개와 짧은 설명
struct DiaryStars: View {
    let rating: Int
    let caption: String

    var body: some View {
        HStack(spacing: DesignTokens.Space.xs) {
            ForEach(0..<5, id: \.self) { i in
                Image(systemName: i < rating ? "star.fill" : "star")
                    .imageScale(.small)
                    .foregroundStyle(i < rating ? DesignTokens.starAmber : DesignTokens.outlineVariant)
            }
            Text(caption).font(.footnote).foregroundStyle(DesignTokens.onSurfaceVariant)
                .padding(.leading, DesignTokens.Space.xs)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("별점 \(rating)점, \(caption)")
    }
}

/// 일기 보기 (2-4): 날짜, 가게, 별점, 한 줄 평가 전체, 태그. 오른쪽 위 메뉴에서 고치기·지우기.
struct DiaryDetailScreen: View {
    let item: MyReviewItem
    let model: MyReviewsModel
    let onOpenPlace: (PlaceSummary) -> Void
    let onEdit: (MyReviewItem) -> Void
    let onDeleted: () -> Void
    @State private var asksDelete = false
    @State private var failed = false

    var body: some View {
        let card = MyReviewCard(item)
        ScrollView {
            VStack(alignment: .leading, spacing: DesignTokens.Space.md) {
                Text(card.dateText).font(.rounded(.headline)).foregroundStyle(DesignTokens.onSurfaceVariant)
                    .accessibilityIdentifier("diary.detail.date")
                Button { onOpenPlace(item.place) } label: {
                    HStack {
                        Text(CategoryLabel.emoji(for: item.place.category))
                        Text(item.place.name).font(.rounded(.title2)).foregroundStyle(DesignTokens.onSurface)
                        Image(systemName: "chevron.right").foregroundStyle(DesignTokens.onSurfaceVariant)
                    }
                }
                .buttonStyle(.pressable)
                .accessibilityIdentifier("diary.detail.place")
                DiaryStars(rating: card.rating, caption: card.caption)
                if let text = item.content, !text.isEmpty {
                    Text(text).font(.body).foregroundStyle(DesignTokens.onSurface)
                        .accessibilityIdentifier("diary.detail.content")
                }
                if !card.tagNames.isEmpty {
                    FlowLayout {
                        ForEach(card.tagNames, id: \.self) { name in
                            Text(name).font(.caption).foregroundStyle(DesignTokens.primary)
                                .padding(.horizontal, DesignTokens.Space.sm).padding(.vertical, DesignTokens.Space.xs)
                                .background(DesignTokens.primaryContainerSoft, in: Capsule())
                        }
                    }
                }
                if failed { ErrorText(message: "지우지 못했어요. 잠시 후 다시 시도해 주세요") }
            }
            .padding(DesignTokens.Space.md)
            .frame(maxWidth: .infinity, alignment: .leading)
            .whiteCard(radius: DesignTokens.Radius.panel)
            .padding(DesignTokens.Space.md)
        }
        .background(DesignTokens.background.ignoresSafeArea())
        .navigationTitle("일기")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button("고치기") { onEdit(item) }.accessibilityIdentifier("diary.edit")
                    Button("지우기", role: .destructive) { asksDelete = true }.accessibilityIdentifier("diary.delete")
                } label: { Image(systemName: "ellipsis.circle") }
                    .accessibilityLabel("일기 메뉴")
                    .accessibilityIdentifier("diary.menu")
            }
        }
        .confirmationDialog("이 일기를 지울까요? 되돌릴 수 없어요", isPresented: $asksDelete, titleVisibility: .visible) {
            Button("지우기", role: .destructive) {
                Task {
                    if await model.delete(reviewId: item.reviewId) { onDeleted() } else { failed = true }
                }
            }
            .accessibilityIdentifier("diary.deleteConfirm")
            Button("취소", role: .cancel) {}
        }
    }
}

/// 가게의 내 일기 (2-5): 그 가게의 내 일기를 간 날짜 최근순으로. 아래에 다시 쓰기 버튼.
struct PlaceDiariesScreen: View {
    let place: PlaceSummary
    let model: MyReviewsModel
    let onOpen: (MyReviewItem) -> Void
    let onWrite: () -> Void
    @State private var items: [MyReviewItem]?

    var body: some View {
        ScrollView {
            LazyVStack(spacing: DesignTokens.Space.sm) {
                if let items {
                    ForEach(items, id: \.reviewId) { item in
                        Button { onOpen(item) } label: { DiaryCard(card: MyReviewCard(item)) }
                            .buttonStyle(.pressable)
                            .accessibilityIdentifier("reviews.card.\(item.reviewId)")
                    }
                } else {
                    ProgressView().padding(DesignTokens.Space.lg)
                }
            }
            .padding(DesignTokens.Space.md)
        }
        .task(id: model.diaryCount) { items = await model.diaries(placeId: place.id) }
        .background(DesignTokens.background.ignoresSafeArea())
        .navigationTitle(place.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .safeAreaInset(edge: .bottom) {
            Button("이 가게 일기 또 쓰기", action: onWrite)
                .buttonStyle(.primaryAction)
                .accessibilityIdentifier("diary.writeAgain")
                .padding(.horizontal, DesignTokens.Space.md).padding(.vertical, DesignTokens.Space.sm)
                .background(DesignTokens.background)
        }
    }
}

/// 일기장 `지도` 칸 (2-2): 다녀온 가게 점과, 점을 누르면 아래 카드
struct DiaryMapPanel: View {
    let model: MyReviewsModel
    let onOpenPlace: (PlaceSummary) -> Void
    @State private var selectedId: Int?

    var body: some View {
        // 고른 가게 카드는 지도 아래쪽에 겹쳐 보인다 (지도 밑에 두면 탭 막대에 가려진다)
        ZStack(alignment: .bottom) {
            DiaryMapView(places: model.visited, selectedId: selectedId) { selectedId = $0 }
                .accessibilityIdentifier("diary.map")
            if let visited = model.visited.first(where: { $0.id == selectedId }) {
                Button { onOpenPlace(visited.place) } label: { card(visited) }
                    .buttonStyle(.pressable)
                    .accessibilityIdentifier("diary.map.card.\(visited.id)")
                    .padding(DesignTokens.Space.sm)
            } else {
                Text(model.visited.isEmpty ? MyReviewsModel.emptyText : "점을 누르면 그날의 일기가 보여요")
                    .font(.footnote).foregroundStyle(DesignTokens.onSurfaceVariant)
                    .padding(.horizontal, DesignTokens.Space.md).padding(.vertical, DesignTokens.Space.xs)
                    .background(DesignTokens.surfaceLowest.opacity(0.9), in: Capsule())
                    .padding(DesignTokens.Space.sm)
            }
        }
        .frame(height: DesignTokens.Size.diaryMap)
        .clipShape(RoundedRectangle(cornerRadius: DesignTokens.Radius.panel))
    }

    private func card(_ visited: VisitedPlace) -> some View {
        VStack(alignment: .leading, spacing: DesignTokens.Space.xs) {
            HStack(alignment: .firstTextBaseline) {
                Text(visited.place.name).font(.rounded(.body)).foregroundStyle(DesignTokens.onSurface).lineLimit(1)
                Spacer()
                Text("\(visited.visitCount)번 방문").font(.footnote).foregroundStyle(DesignTokens.primary)
            }
            Text(DiaryRules.dateText(visited.latest.visitedOn)).font(.footnote).foregroundStyle(DesignTokens.onSurfaceVariant)
            DiaryStars(rating: visited.latest.rating, caption: MyReviewCard.shortCaption(visited.latest.rating))
            if let text = visited.latest.content, !text.isEmpty {
                Text(text).font(.subheadline).foregroundStyle(DesignTokens.onSurface).lineLimit(2)
            }
        }
        .padding(DesignTokens.Space.md)
        .frame(maxWidth: .infinity, alignment: .leading)
        .whiteCard()
    }
}
