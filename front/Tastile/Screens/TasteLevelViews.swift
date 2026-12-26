import SwiftUI
import TastileCore

extension AppLanguage {
    /// 기기의 선호 언어
    static var device: AppLanguage { AppLanguage(preferred: Locale.preferredLanguages) }
}

/// 내 기록의 주인공 영역 (front-meok-levels-hero.md "화면"): 민트→크림 배경에 큰 그림, 둘레에 떠다니는 음식.
/// 진짜 캐릭터 그림이 생기면 `character`만 바꾼다.
struct HeroView<Caption: View>: View {
    let emoji: String
    /// 둘레의 음식 그림이 떠다니는지 (내 기록만)
    var floating = true
    @ViewBuilder let caption: () -> Caption

    var body: some View {
        VStack(spacing: DesignTokens.Space.sm) {
            Spacer(minLength: DesignTokens.Space.lg)
            character
            caption()
        }
        .multilineTextAlignment(.center)
        .padding(.horizontal, DesignTokens.Space.md)
        .padding(.bottom, DesignTokens.Space.md)
        .frame(maxWidth: .infinity, minHeight: DesignTokens.Size.hero)
        .background { FloatingSnacks(enabled: floating) }
        .background(LinearGradient(colors: [DesignTokens.heroTop, DesignTokens.heroBottom],
                                   startPoint: .top, endPoint: .bottom))
    }

    private var character: some View {
        Text(emoji)
            .font(.system(size: DesignTokens.Size.heroCharacter))
            .background(alignment: .bottom) {
                Ellipse()
                    .fill(DesignTokens.onSurface.opacity(DesignTokens.Hero.shadowOpacity))
                    .frame(width: DesignTokens.Size.heroShadow.width, height: DesignTokens.Size.heroShadow.height)
                    .offset(y: DesignTokens.Space.sm)
            }
            .accessibilityHidden(true)
    }
}

/// 둘레의 작은 음식 그림. 저마다 다른 박자로 위아래로 떠다닌다
private struct FloatingSnacks: View {
    let enabled: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var floats: Bool {
        enabled && TasteLevel.heroFloats(reduceMotion: reduceMotion,
                              disabled: UserDefaults.standard.bool(forKey: "DisableHeroAnimation"))
    }

    var body: some View {
        GeometryReader { geo in
            ForEach(DesignTokens.Hero.snacks, id: \.emoji) { snack in
                Group {
                    if floats {
                        text(snack.emoji).phaseAnimator([-1.0, 1.0]) { content, direction in
                            content.offset(y: DesignTokens.Size.heroFloat * direction)
                        } animation: { _ in .easeInOut(duration: snack.halfPeriod) }
                    } else {
                        text(snack.emoji)
                    }
                }
                .position(x: geo.size.width * snack.x, y: geo.size.height * snack.y)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func text(_ emoji: String) -> some View {
        Text(emoji).font(.system(size: DesignTokens.Size.heroSnack))
    }
}

/// 칭호 알약
struct TitlePill: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.rounded(.footnote, weight: .semibold)).foregroundStyle(DesignTokens.primary)
            .padding(.horizontal, DesignTokens.Space.md).padding(.vertical, DesignTokens.Space.xs)
            .background(DesignTokens.surfaceLowest, in: Capsule())
            .softShadow()
    }
}

/// 레벨 카드: `Lv.N`, 등급과 다녀온 가게 수, 다음 등급까지 진행 막대 (front-visit-diary.md 5절)
struct LevelCard: View {
    let placeCount: Int

    var body: some View {
        let language = AppLanguage.device
        let level = TasteLevel.level(reviewCount: placeCount)
        VStack(alignment: .leading, spacing: DesignTokens.Space.sm) {
            HStack(spacing: DesignTokens.Space.sm) {
                Text("Lv.\(level.number)")
                    .font(.rounded(.footnote)).foregroundStyle(.white)
                    .padding(.horizontal, DesignTokens.Space.sm).padding(.vertical, DesignTokens.Space.xs)
                    .background(DesignTokens.warmOrange, in: Capsule())
                Text("\(level.name(language)) · \(placeCount)곳")
                    .font(.rounded(.headline)).foregroundStyle(DesignTokens.onSurface)
            }
            if let progress = TasteLevel.progress(reviewCount: placeCount) {
                bar(progress.fraction)
                Text("\(progress.next.name(language))까지 \(progress.remaining)곳")
                    .font(.caption).foregroundStyle(DesignTokens.onSurfaceVariant)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            } else {
                bar(1)
                Text("최고 등급이에요 👑")
                    .font(.caption).foregroundStyle(DesignTokens.primary)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
        }
        .padding(DesignTokens.Space.md)
        .frame(maxWidth: .infinity, alignment: .leading)
        .whiteCard(radius: DesignTokens.Radius.panel)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("records.tree")
    }

    private func bar(_ fraction: Double) -> some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(DesignTokens.surfaceContainer)
                Capsule().fill(DesignTokens.warmOrange).frame(width: geo.size.width * fraction)
            }
        }
        .frame(height: DesignTokens.Size.progressBar)
        .accessibilityHidden(true)
    }
}

/// 승급했거나 칭호를 얻었을 때 가운데 카드. 2초 뒤 또는 누르면 닫힌다.
struct CelebrationCard: View {
    let celebration: MyReviewsModel.Celebration
    let onClose: () -> Void

    private var text: String {
        switch celebration {
        case .level(let level): level.levelUpText(.device)
        case .title(let title): title.earnedText(.device)
        }
    }

    var body: some View {
        Button(action: onClose) {
            Text(text)
                .font(.rounded(.title3)).foregroundStyle(DesignTokens.onSurface)
                .multilineTextAlignment(.center)
                .padding(DesignTokens.Space.lg)
                .whiteCard(radius: DesignTokens.Radius.sheet)
                .padding(DesignTokens.Space.lg)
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
