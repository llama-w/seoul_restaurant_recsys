import SwiftUI
import TastileCore

/// 취향 나무 카드 (front-my-records.md "3. 취향 나무")
struct TasteTreeCard: View {
    let reviewCount: Int

    var body: some View {
        let stage = TasteTree.stage(reviewCount: reviewCount)
        HStack(spacing: DesignTokens.Space.md) {
            Text(stage.emoji).font(.system(size: DesignTokens.Size.bigEmoji))
                .frame(width: DesignTokens.Size.treeBadge, height: DesignTokens.Size.treeBadge)
                .background(DesignTokens.primaryContainerSoft, in: Circle())
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: DesignTokens.Space.xs) {
                Text("\(stage.emoji) \(stage.title) · 리뷰 \(reviewCount)개")
                    .font(.rounded(.headline)).foregroundStyle(DesignTokens.onSurface)
                Text(stage.line).font(.footnote).foregroundStyle(DesignTokens.onSurfaceVariant)
                if let progress = TasteTree.progress(reviewCount: reviewCount) {
                    ProgressView(value: progress.fraction).tint(DesignTokens.warmOrange)
                        .accessibilityHidden(true)
                    Text("\(progress.next.title)까지 리뷰 \(progress.remaining)개")
                        .font(.caption).foregroundStyle(DesignTokens.onSurfaceVariant)
                } else {
                    Text("최고 단계예요 🎉").font(.caption).foregroundStyle(DesignTokens.primary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(DesignTokens.Space.md)
        .whiteCard(radius: DesignTokens.Radius.panel)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("records.tree")
    }
}

/// 단계가 올랐을 때 가운데 카드. 2초 뒤 또는 누르면 닫힌다.
struct LevelUpCard: View {
    let stage: TasteTree.Stage
    let onClose: () -> Void

    var body: some View {
        Button(action: onClose) {
            VStack(spacing: DesignTokens.Space.sm) {
                Text("\(stage.emoji) 한 단계 자랐어요!").font(.rounded(.title3)).foregroundStyle(DesignTokens.onSurface)
                Text(stage.title).font(.rounded(.title2)).foregroundStyle(DesignTokens.warmOrange)
            }
            .padding(DesignTokens.Space.lg)
            .whiteCard(radius: DesignTokens.Radius.sheet)
        }
        .buttonStyle(.pressable)
        .accessibilityIdentifier("records.levelUp")
        .task {
            do {
                try await Task.sleep(for: .seconds(DesignTokens.Motion.levelUp))
                onClose()
            } catch {}
        }
    }
}
