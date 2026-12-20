import SwiftUI
import TastileCore

/// 온보딩 한 화면 (user-onboarding.md): 좋아하는 음식 0~3개, `시작하기`와 `건너뛰기`. 글을 입력하는 칸은 없다.
struct OnboardingScreen: View {
    let model: OnboardingModel

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: DesignTokens.Space.lg) {
                    VStack(alignment: .leading, spacing: DesignTokens.Space.xs) {
                        Text("좋아하는 음식을 골라 주세요 😋").font(.rounded(.title2)).foregroundStyle(DesignTokens.onSurface)
                            .accessibilityIdentifier("onboarding.title")
                        Text("3개까지 고를 수 있어요. 고른 음식이 추천 위쪽에 나와요")
                            .font(.subheadline).foregroundStyle(DesignTokens.onSurfaceVariant)
                    }
                    FoodButtonGroups(groups: model.visibleGroups, picker: model.picker, idPrefix: "food") { model.toggle($0) }
                    if !model.showsAll {
                        Button("더 보기") { withAnimation { model.showAll() } }
                            .buttonStyle(.secondaryAction)
                            .accessibilityIdentifier("onboarding.more")
                    }
                }
                .padding(DesignTokens.Space.lg)
            }
            bottomBar
        }
        .background(DesignTokens.background.ignoresSafeArea())
    }

    private var bottomBar: some View {
        VStack(spacing: DesignTokens.Space.sm) {
            if let message = model.message {
                Text(message).font(.footnote).foregroundStyle(DesignTokens.error)
            }
            Button("시작하기") { Task { await model.start() } }
                .buttonStyle(.primaryAction)
                .accessibilityIdentifier("onboarding.start")
            Button("건너뛰기") { Task { await model.skip() } }
                .font(.rounded(.footnote, weight: .semibold)).foregroundStyle(DesignTokens.onSurfaceVariant)
                .accessibilityIdentifier("onboarding.skip")
        }
        .disabled(model.isSaving)
        .padding(DesignTokens.Space.lg)
        .background(DesignTokens.background)
    }
}
