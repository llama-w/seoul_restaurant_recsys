import SwiftUI

/// 흰 카드: 모서리 12, 부드러운 그림자
extension View {
    func whiteCard(radius: CGFloat = DesignTokens.Radius.card) -> some View {
        background(DesignTokens.surfaceLowest, in: RoundedRectangle(cornerRadius: radius)).softShadow()
    }
}

/// 주 버튼: 주황 채움, 흰 글씨, 높이 52, 모서리 16, 누르는 반응. 못 누르면 옅은 테두리색.
struct PrimaryButtonStyle: ButtonStyle {
    var enabled = true

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.rounded(.body))
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, minHeight: DesignTokens.Size.button)
            .background(enabled ? DesignTokens.warmOrange : DesignTokens.outlineVariant,
                        in: RoundedRectangle(cornerRadius: DesignTokens.Radius.button))
            .modifier(PressScale(isPressed: configuration.isPressed))
    }
}

/// 보조 버튼: 복숭아 바탕, 주황 글씨, 주 버튼과 같은 크기
struct SecondaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.rounded(.body))
            .foregroundStyle(DesignTokens.warmOrange)
            .frame(maxWidth: .infinity, minHeight: DesignTokens.Size.button)
            .background(DesignTokens.primaryContainerSoft, in: RoundedRectangle(cornerRadius: DesignTokens.Radius.button))
            .modifier(PressScale(isPressed: configuration.isPressed))
    }
}

/// 카카오 버튼: 카카오 노란색 그대로, 모양은 주 버튼과 같다
struct KakaoButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.rounded(.body))
            .foregroundStyle(DesignTokens.kakaoLabel)
            .frame(maxWidth: .infinity, minHeight: DesignTokens.Size.button)
            .background(DesignTokens.kakaoYellow, in: RoundedRectangle(cornerRadius: DesignTokens.Radius.button))
            .modifier(PressScale(isPressed: configuration.isPressed))
    }
}

extension ButtonStyle where Self == PrimaryButtonStyle {
    static var primaryAction: PrimaryButtonStyle { PrimaryButtonStyle() }
    static func primaryAction(enabled: Bool) -> PrimaryButtonStyle { PrimaryButtonStyle(enabled: enabled) }
}

extension ButtonStyle where Self == SecondaryButtonStyle {
    static var secondaryAction: SecondaryButtonStyle { SecondaryButtonStyle() }
}

/// 누르는 동안 0.96배 (동작 줄이기가 켜져 있으면 하지 않는다)
private struct PressScale: ViewModifier {
    let isPressed: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .scaleEffect(isPressed && !reduceMotion ? DesignTokens.Size.pressedScale : 1)
            .animation(reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 0.5), value: isPressed)
    }
}

/// 선택형 알약: 업종 알약과 같다. 고르면 주황 채움. 그림 문자는 화면 읽기에서 읽지 않는다.
struct SelectablePill: View {
    let emoji: String?
    let title: String
    let selected: Bool

    var body: some View {
        HStack(spacing: DesignTokens.Space.xs) {
            if let emoji { Text(emoji).accessibilityHidden(true) }
            Text(title).lineLimit(1).minimumScaleFactor(0.8)
        }
        .font(.rounded(.footnote, weight: selected ? .bold : .semibold))
        .foregroundStyle(selected ? Color.white : DesignTokens.onSurface)
        .padding(.horizontal, DesignTokens.Space.md)
        .frame(minHeight: DesignTokens.Size.selectablePill)
        .background(selected ? DesignTokens.warmOrange : DesignTokens.surfaceLowest, in: Capsule())
        .softShadow()
        .contentShape(Capsule())
    }
}

/// 업종 그림 문자를 복숭아 원에 담는다
struct EmojiBadge: View {
    let emoji: String

    var body: some View {
        Text(emoji)
            .font(.title3)
            .frame(width: DesignTokens.Size.emojiBadge, height: DesignTokens.Size.emojiBadge)
            .background(DesignTokens.primaryContainerSoft, in: Circle())
            .accessibilityHidden(true)
    }
}

/// 빈 상태: 큰 그림 문자 + 문구 + (있으면) 버튼
struct EmptyState<Action: View>: View {
    let emoji: String
    let text: String
    let id: String
    @ViewBuilder let action: () -> Action

    var body: some View {
        VStack(spacing: DesignTokens.Space.md) {
            Text(emoji).font(.system(size: DesignTokens.Size.bigEmoji)).accessibilityHidden(true)
            Text(text).font(.rounded(.body, weight: .semibold)).foregroundStyle(DesignTokens.onSurfaceVariant)
                .multilineTextAlignment(.center)
                .accessibilityIdentifier(id)
            action()
        }
        .padding(DesignTokens.Space.lg)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// 줄이 모자라면 다음 줄로 넘기는 배치 (알약 묶음)
struct FlowLayout: Layout {
    var spacing: CGFloat = DesignTokens.Space.sm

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
