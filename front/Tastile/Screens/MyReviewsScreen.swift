import SwiftUI
import TastileCore

/// 내가 남긴 리뷰 (place-my-reviews.md): 최근 순 카드, 누르면 가게 상세. 리뷰가 없으면 빈 상태와 `지도에서 찾아보기`.
struct MyReviewsScreen: View {
    let model: MyReviewsModel
    let onOpen: (PlaceSummary) -> Void
    let onShowMap: () -> Void

    var body: some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(DesignTokens.background.ignoresSafeArea())
            .navigationTitle("내가 남긴 리뷰")
            .navigationBarTitleDisplayMode(.inline)
            .task { await model.load() }
            .accessibilityIdentifier("reviews.list")
    }

    @ViewBuilder
    private var content: some View {
        switch model.state {
        case .loading:
            ProgressView().accessibilityIdentifier("reviews.loading")
        case .empty:
            message(MyReviewsModel.emptyText, id: "reviews.empty") {
                Button(action: onShowMap) {
                    Text(MyReviewsModel.emptyAction).font(.rounded(.subheadline)).foregroundStyle(.white)
                        .padding(.horizontal, DesignTokens.Space.md).frame(height: 36)
                        .background(DesignTokens.warmOrange, in: Capsule())
                }
                .buttonStyle(.pressable)
                .accessibilityIdentifier("reviews.showMap")
            }
        case .failed where model.cards.isEmpty:
            message(MyReviewsModel.failureText, id: "reviews.failed") {
                Button(MyReviewsModel.retryText) { Task { await model.load() } }
                    .tint(DesignTokens.primary).accessibilityIdentifier("reviews.retry")
            }
        case .loaded, .failed:
            ScrollView {
                LazyVStack(spacing: DesignTokens.Space.sm) {
                    ForEach(model.cards) { card in
                        Button { onOpen(card.place) } label: { MyReviewCardView(card: card) }
                            .buttonStyle(.pressable)
                            .accessibilityIdentifier("reviews.card.\(card.id)")
                    }
                }
                .padding(DesignTokens.Space.md)
            }
            .refreshable { await model.load() }
        }
    }

    private func message<Action: View>(_ text: String, id: String, @ViewBuilder action: () -> Action) -> some View {
        VStack(spacing: DesignTokens.Space.sm) {
            Text(CategoryLabel.allEmoji).font(.system(size: 36)).accessibilityHidden(true)
            Text(text).font(.body).foregroundStyle(DesignTokens.onSurfaceVariant)
                .accessibilityIdentifier(id)
            action()
        }
        .padding(DesignTokens.Space.lg)
    }
}

private struct MyReviewCardView: View {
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
                Text(card.categoryLabel).font(.footnote).foregroundStyle(DesignTokens.onSurfaceVariant)
                HStack(spacing: DesignTokens.Space.xs) {
                    ForEach(0..<5, id: \.self) { i in
                        Image(systemName: i < card.rating ? "star.fill" : "star")
                            .imageScale(.small)
                            .foregroundStyle(i < card.rating ? DesignTokens.starAmber : DesignTokens.outlineVariant)
                    }
                    Text(card.caption).font(.footnote).foregroundStyle(DesignTokens.onSurfaceVariant)
                        .padding(.leading, DesignTokens.Space.xs)
                }
                .accessibilityElement(children: .combine)
                .accessibilityLabel("별점 \(card.rating)점, \(card.caption)")
                if !card.tagNames.isEmpty {
                    TagFlow(spacing: DesignTokens.Space.xs) {
                        ForEach(card.tagNames, id: \.self) { name in
                            Text(name).font(.caption).foregroundStyle(DesignTokens.primary)
                                .padding(.horizontal, DesignTokens.Space.sm).padding(.vertical, DesignTokens.Space.xs)
                                .background(DesignTokens.primaryContainerSoft, in: Capsule())
                        }
                    }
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

/// 줄이 모자라면 다음 줄로 넘기는 배치 (선택 버튼 알약)
private struct TagFlow: Layout {
    let spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        arrange(width: proposal.width ?? .infinity, subviews: subviews).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let result = arrange(width: bounds.width, subviews: subviews)
        for (index, origin) in result.origins.enumerated() {
            subviews[index].place(at: CGPoint(x: bounds.minX + origin.x, y: bounds.minY + origin.y), proposal: .unspecified)
        }
    }

    private func arrange(width: CGFloat, subviews: Subviews) -> (size: CGSize, origins: [CGPoint]) {
        var origins: [CGPoint] = []
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0, maxX: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > 0, x + size.width > width { x = 0; y += rowHeight + spacing; rowHeight = 0 }
            origins.append(CGPoint(x: x, y: y))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
            maxX = max(maxX, x - spacing)
        }
        return (CGSize(width: maxX, height: y + rowHeight), origins)
    }
}
