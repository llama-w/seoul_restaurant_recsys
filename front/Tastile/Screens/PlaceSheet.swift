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
            Text(model.sheetTitle)
                .font(.title3.weight(.bold)).foregroundStyle(DesignTokens.onSurface)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, DesignTokens.Space.md).padding(.vertical, DesignTokens.Space.sm)
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 0) {
                        if let message = model.emptyMessage {
                            Text(message)
                                .font(.body).foregroundStyle(DesignTokens.onSurfaceVariant)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, DesignTokens.Space.md).padding(.vertical, DesignTokens.Space.lg)
                        }
                        ForEach(model.items) { item in
                            // 하트는 줄과 따로 읽히는 버튼이다 (줄 전체를 하나로 묶지 않는다)
                            HStack(spacing: 0) {
                                PlaceRow(item: item)
                                    .onTapGesture { onOpen(item) }
                                    .accessibilityElement(children: .combine)
                                    .accessibilityAddTraits(.isButton)
                                    .accessibilityIdentifier("place.row.\(item.rank)")
                                BookmarkButton(place: item, bookmarks: bookmarks, onLogin: onLogin)
                                    .padding(.trailing, DesignTokens.Space.sm)
                            }
                            .background(item.id == model.selectedPlaceId ? DesignTokens.surfaceContainer : Color.clear)
                            .id(item.id)
                        }
                    }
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
        .background(DesignTokens.surfaceLowest, in: UnevenRoundedRectangle(
            topLeadingRadius: DesignTokens.Radius.sheet, topTrailingRadius: DesignTokens.Radius.sheet))
        .shadow(color: DesignTokens.onSurface.opacity(0.10), radius: 16, y: -4)
        .gesture(DragGesture(minimumDistance: 12).onEnded { value in
            withAnimation(.easeOut(duration: DesignTokens.Motion.sheet)) {
                if value.translation.height < -20 { expanded = true }
                if value.translation.height > 20 { expanded = false }
            }
        })
        .animation(.easeOut(duration: DesignTokens.Motion.sheet), value: expanded)
    }
}

private struct PlaceRow: View {
    let item: PlaceSummary

    var body: some View {
        HStack(spacing: DesignTokens.Space.md) {
            Text("\(item.rank)")
                .font(.system(.footnote, design: .monospaced).weight(.bold)).foregroundStyle(.white)
                .frame(width: 28, height: 28).background(DesignTokens.warmOrange, in: Circle())
            VStack(alignment: .leading, spacing: DesignTokens.Space.xs) {
                Text(item.name).font(.body.weight(.semibold)).foregroundStyle(DesignTokens.onSurface).lineLimit(1)
                HStack(spacing: 6) {
                    Text(CategoryLabel.label(for: item.category))
                    if item.ratingAvg != nil {
                        Image(systemName: "star.fill").foregroundStyle(DesignTokens.starAmber).imageScale(.small)
                        Text(RatingFormat.ratingText(item.ratingAvg))
                        Text(RatingFormat.reviewCountText(item.reviewCount))
                    } else {
                        Text(RatingFormat.ratingText(nil))
                    }
                }
                .font(.footnote).foregroundStyle(DesignTokens.onSurfaceVariant)
            }
            Spacer()
        }
        .padding(.leading, DesignTokens.Space.md).padding(.vertical, DesignTokens.Space.sm + 2)
        .contentShape(Rectangle())
    }
}
