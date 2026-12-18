import SwiftUI
import TastileCore

/// 하단 시트: 접힘(제목 + 1~2개) / 펼침. 핀 선택 → 그 항목으로 스크롤·강조, 항목 탭 → 핀 강조 + 상세.
struct PlaceSheet: View {
    let model: MapModel
    let bookmarks: BookmarkModel
    @Binding var expanded: Bool
    let height: CGFloat
    let onOpen: (PlaceSummary) -> Void
    /// 비로그인이 하트를 누르면
    let onLogin: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            Capsule().fill(DesignTokens.outlineVariant).frame(width: 40, height: 4).padding(.top, DesignTokens.Space.sm)
            VStack(alignment: .leading, spacing: 2) {
                Text(model.sheetTitle)
                    .font(.rounded(.title3)).foregroundStyle(DesignTokens.onSurface)
                if let subtitle = model.sheetSubtitle {
                    Text(subtitle).font(.footnote).foregroundStyle(DesignTokens.onSurfaceVariant)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, DesignTokens.Space.md).padding(.vertical, DesignTokens.Space.sm)
            .accessibilityElement(children: .combine)
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: DesignTokens.Space.sm) {
                        if model.isLoading && model.items.isEmpty {
                            loading
                        } else if let message = model.emptyMessage {
                            empty(message)
                        }
                        ForEach(model.listItems) { item in
                            card(item).id(item.id)
                        }
                    }
                    .padding(.horizontal, DesignTokens.Space.md).padding(.bottom, DesignTokens.Space.md)
                }
                .scrollDisabled(!expanded)
                .onChange(of: model.selectedPlaceId) { _, id in
                    guard let id else { return }
                    withAnimation(.easeOut(duration: DesignTokens.Motion.sheet)) { proxy.scrollTo(id, anchor: .center) }
                }
            }
        }
        .frame(height: height)
        .frame(maxWidth: .infinity)
        .background(DesignTokens.background, in: UnevenRoundedRectangle(
            topLeadingRadius: DesignTokens.Radius.sheet, topTrailingRadius: DesignTokens.Radius.sheet))
        .shadow(color: DesignTokens.Shadow.color, radius: 16, y: -4)
        .gesture(DragGesture(minimumDistance: 12).onEnded { value in
            withAnimation(.easeOut(duration: DesignTokens.Motion.sheet)) {
                if value.translation.height < -20 { expanded = true }
                if value.translation.height > 20 { expanded = false }
            }
        })
        .animation(.easeOut(duration: DesignTokens.Motion.sheet), value: expanded)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("map.sheet")
    }

    /// 가게 카드: 흰 카드 한 줄. 고른 카드는 주황 테두리와 옅은 복숭아 바탕이다. 하트는 줄과 따로 읽히는 버튼이다.
    private func card(_ item: PlaceSummary) -> some View {
        let isSelected = item.id == model.selectedPlaceId
        let shape = RoundedRectangle(cornerRadius: DesignTokens.Radius.card)
        return HStack(spacing: 0) {
            Button { onOpen(item) } label: { PlaceRow(item: item) }
                .buttonStyle(.pressable)
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isButton)
                .accessibilityIdentifier("place.row.\(item.rank)")
            BookmarkButton(place: item, bookmarks: bookmarks, onLogin: onLogin)
                .padding(.trailing, DesignTokens.Space.sm)
        }
        .background(isSelected ? DesignTokens.primaryContainerSoft : DesignTokens.surfaceLowest, in: shape)
        .overlay(shape.stroke(isSelected ? DesignTokens.warmOrange : Color.clear, lineWidth: DesignTokens.Size.selectedBorder))
    }

    /// 빈 상태: 큰 🍽와 빈 문구. 업종을 골랐으면 `전체 보기`로 업종을 푼다.
    private func empty(_ message: String) -> some View {
        VStack(spacing: DesignTokens.Space.sm) {
            Text(CategoryLabel.allEmoji).font(.system(size: 48)).accessibilityHidden(true)
            Text(message).font(.body).foregroundStyle(DesignTokens.onSurfaceVariant)
            if model.canShowAllCategories {
                Button { model.showAllCategories() } label: {
                    Text("전체 보기").font(.rounded(.subheadline)).foregroundStyle(.white)
                        .padding(.horizontal, DesignTokens.Space.md).frame(height: 36)
                        .background(DesignTokens.warmOrange, in: Capsule())
                }
                .buttonStyle(.pressable)
                .accessibilityIdentifier("map.showAll")
            }
        }
        .frame(maxWidth: .infinity).padding(.vertical, DesignTokens.Space.lg)
        .accessibilityIdentifier("map.empty")
    }

    /// 처음 불러오는 동안: 안내 문구와 회색 자리표시 카드 3개 (움직이는 효과 없음)
    private var loading: some View {
        VStack(spacing: DesignTokens.Space.sm) {
            Text("🔍 맛집 찾는 중…").font(.rounded(.subheadline, weight: .semibold)).foregroundStyle(DesignTokens.onSurfaceVariant)
                .frame(maxWidth: .infinity, alignment: .leading)
            ForEach(0..<3, id: \.self) { _ in
                RoundedRectangle(cornerRadius: DesignTokens.Radius.card)
                    .fill(DesignTokens.surfaceContainer)
                    .frame(height: DesignTokens.Size.emojiBadge + DesignTokens.Space.md * 2)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("map.loading")
    }
}

private struct PlaceRow: View {
    let item: PlaceSummary

    var body: some View {
        HStack(spacing: DesignTokens.Space.md) {
            Text(CategoryLabel.emoji(for: item.category))
                .font(.title3)
                .frame(width: DesignTokens.Size.emojiBadge, height: DesignTokens.Size.emojiBadge)
                .background(DesignTokens.primaryContainerSoft, in: Circle())
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: DesignTokens.Space.xs) {
                Text(item.name).font(.rounded(.body)).foregroundStyle(DesignTokens.onSurface).lineLimit(1)
                HStack(spacing: 6) {
                    Text(CategoryLabel.label(for: item.category))
                    if item.ratingAvg != nil {
                        Text("·")
                        Image(systemName: "star.fill").foregroundStyle(DesignTokens.starAmber).imageScale(.small)
                        Text(RatingFormat.ratingText(item.ratingAvg))
                        Text(RatingFormat.reviewCountText(item.reviewCount))
                    } else {
                        Text("·")
                        Text(RatingFormat.noReviewYetText)
                    }
                }
                .font(.footnote).foregroundStyle(DesignTokens.onSurfaceVariant)
            }
            Spacer(minLength: 0)
        }
        .padding(.leading, DesignTokens.Space.md).padding(.vertical, DesignTokens.Space.sm + 2)
        .contentShape(Rectangle())
    }
}
