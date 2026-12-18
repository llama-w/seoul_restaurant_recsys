import SwiftUI
import TastileCore

/// 내 정보 > 음식 취향 바꾸기: 좋아하는 음식·싫어하는 음식 각각 0~3개. 최애로 고른 음식은 싫은 음식으로 고를 수 없다.
struct TasteEditScreen: View {
    let model: ProfileModel
    @Environment(\.dismiss) private var dismiss
    @State private var loaded = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: DesignTokens.Space.md) {
                Text("좋아하는 음식을 골라 주세요 😋").font(.rounded(.title3)).foregroundStyle(DesignTokens.onSurface)
                if let types = model.foodTypes, loaded {
                    section("좋아하는 음식", caption: "추천 위쪽에 더 자주 나와요 (리뷰 5개 전까지)") {
                        FoodButtonGroups(groups: types.groups, picker: model.likes, idPrefix: "like") { model.toggleLike($0) }
                    }
                    section("싫어하는 음식", caption: "추천에서 빼요. 검색에는 그대로 나와요") {
                        FoodButtonGroups(groups: types.groups, picker: model.dislikes, idPrefix: "dislike") { model.toggleDislike($0) }
                    }
                } else if model.tasteMessage == nil {
                    ProgressView().frame(maxWidth: .infinity)
                }
                if let message = model.tasteMessage {
                    Text(message).font(.footnote).foregroundStyle(DesignTokens.error)
                }
            }
            .padding(DesignTokens.Space.md)
        }
        .background(DesignTokens.background.ignoresSafeArea())
        .navigationTitle("음식 취향 바꾸기")
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .bottom) {
            Button("저장") { Task { if await model.saveTaste() { dismiss() } } }
                .buttonStyle(.primaryAction(enabled: loaded && !model.isSaving))
                .disabled(!loaded || model.isSaving)
                .accessibilityIdentifier("taste.save")
                .padding(DesignTokens.Space.md)
                .background(DesignTokens.background)
        }
        .task { loaded = await model.loadTaste() }
    }

    private func section<Content: View>(_ title: String, caption: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: DesignTokens.Space.sm) {
            Text(title).font(.rounded(.headline)).foregroundStyle(DesignTokens.onSurface)
            Text(caption).font(.footnote).foregroundStyle(DesignTokens.onSurfaceVariant)
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(DesignTokens.Space.md)
        .whiteCard()
    }
}
