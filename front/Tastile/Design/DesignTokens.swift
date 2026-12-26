import SwiftUI
import TastileCore

/// tastile_design_system.md의 값 (T8에서 나머지 토큰·테스트를 보강). 화면 코드에 hex·숫자를 직접 쓰지 않는다.
enum DesignTokens {
    static let warmOrangeHex: UInt32 = 0xD9480F
    static let starAmberHex: UInt32 = 0xE67700
    static let primaryHex: UInt32 = 0xA93200
    static let onSurfaceHex: UInt32 = 0x261814

    static let warmOrange = Color(hex: warmOrangeHex)
    static let starAmber = Color(hex: starAmberHex)
    static let primary = Color(hex: primaryHex)
    static let onSurface = Color(hex: onSurfaceHex)
    static let onSurfaceVariant = Color(hex: 0x5A4139)
    static let background = Color(hex: 0xFFF8F6)
    static let surfaceLowest = Color(hex: 0xFFFFFF)
    static let surfaceLow = Color(hex: 0xFFF1ED)
    /// 복숭아 (primary-container 옅은 값): 업종 그림 문자 원, 고른 카드 바탕
    static let primaryContainerSoft = Color(hex: 0xFFEDE8)
    static let surfaceContainer = Color(hex: 0xFFE9E3)
    static let outlineVariant = Color(hex: 0xE3BFB4)
    /// 내 기록 주인공 영역의 세로 그라데이션: 연한 민트 → 크림
    static let heroTop = Color(hex: 0xDDF3EA)
    static let heroBottom = background
    static let error = Color(hex: 0xBA1A1A)
    static let errorContainer = Color(hex: 0xFFDAD6)
    /// 카카오 디자인 가이드: 노란 배경, 85% 검정 글자 (규정이라 그대로 쓴다)
    static let kakaoYellow = Color(hex: 0xFEE500)
    static let kakaoLabel = Color.black.opacity(0.85)

    /// 업종 색 타일의 배경과 글자색 (front-trip-look.md 2절). 앱은 밝은 화면으로 고정한다(Info.plist UIUserInterfaceStyle)
    static func tile(_ tone: TileTone) -> (bg: Color, fg: Color) {
        switch tone {
        case .coral: (Color(hex: 0xFAECE7), Color(hex: 0x993C1D))
        case .red: (Color(hex: 0xFCEBEB), Color(hex: 0xA32D2D))
        case .teal: (Color(hex: 0xE1F5EE), Color(hex: 0x0F6E56))
        case .purple: (Color(hex: 0xEEEDFE), Color(hex: 0x534AB7))
        case .pink: (Color(hex: 0xFBEAF0), Color(hex: 0x993556))
        case .amber: (Color(hex: 0xFAEEDA), Color(hex: 0x854F0B))
        case .brown: (Color(hex: 0xF2E8E1), Color(hex: 0x6B4A35))
        case .navy: (Color(hex: 0xE4E8F4), Color(hex: 0x2C3E6B))
        case .green: (Color(hex: 0xEAF3DE), Color(hex: 0x3B6D11))
        case .gray: (Color(hex: 0xEFEFEF), Color(hex: 0x5E5E5E))
        }
    }

    /// 서울 정복판 구 색: 0번 회색, 1~2번 연한 청록, 3번 이상 진한 청록
    static func conquest(_ level: ConquestLevel) -> Color {
        switch level {
        case .none: Color(hex: 0xEDE6E3)
        case .light: Color(hex: 0x9FE1CB)
        case .strong: Color(hex: 0x1D9E75)
        }
    }


    enum Space {
        static let xs: CGFloat = 4
        static let sm: CGFloat = 8
        static let md: CGFloat = 16
        static let lg: CGFloat = 24
    }

    enum Radius {
        static let chip: CGFloat = 999
        static let sheet: CGFloat = 24
        static let card: CGFloat = 12
        /// 상세·리뷰 쓰기의 카드 (rounded.lg)
        static let panel: CGFloat = 16
        /// 검색·정렬 카드
        static let control: CGFloat = 16
        /// 주 버튼·보조 버튼
        static let button: CGFloat = 16
    }

    enum Size {
        static let searchRow: CGFloat = 48
        static let categoryPill: CGFloat = 34
        static let emojiBadge: CGFloat = 40
        static let selectedBorder: CGFloat = 1.5
        static let pressedScale: CGFloat = 0.96
        static let button: CGFloat = 52
        static let bigEmoji: CGFloat = 36
        static let heroEmoji: CGFloat = 56
        static let reviewStar: CGFloat = 56
        static let reviewStarFont: CGFloat = 36
        /// 맛집 리스트 탭 추천 카드 한 변 (front-list-first.md 2-3)
        static let recommendCard: CGFloat = 132
        /// 추천 카드 높이 (위쪽 업종 타일 78pt + 이름 + 별점)
        static let recommendCardHeight: CGFloat = 188
        static let recommendTile: CGFloat = 78
        static let rowTile: CGFloat = 44
        static let conquestMap: CGFloat = 240
        /// 내 기록의 폴더 카드 너비 (글꼴 크기에 따라 함께 커진다)
        static let folderCard: CGFloat = 148
        /// 공개 리스트 카드의 그림 타일
        static let listArt: CGFloat = 64
        static let selectablePill: CGFloat = 44
        static let hairline: CGFloat = 1
        static let editorMin: CGFloat = 120
        static let editorInset: CGFloat = 5
        static let rowInset: CGFloat = 10
        /// 아래 탭 막대 높이 + 위 여백 (하트 저장 실패 문구가 탭 막대 위에 뜨는 자리)
        static let tabBarClearance: CGFloat = 96
        static let tabBar: CGFloat = 56
        static let tabIcon: CGFloat = 22
        /// 내 기록 오른쪽 위 프로필 동그라미
        static let profileButton: CGFloat = 36
        /// 내 기록 주인공 영역
        static let hero: CGFloat = 300
        static let heroCharacter: CGFloat = 140
        static let heroShadow = CGSize(width: 120, height: 16)
        static let heroSnack: CGFloat = 28
        /// 떠다니는 음식 그림이 위아래로 움직이는 폭
        static let heroFloat: CGFloat = 8
        static let progressBar: CGFloat = 10
        /// 내 기록의 반반 버튼
        static let actionCard: CGFloat = 72
        /// 등급 축하 카드가 나타날 때 시작 배율
        static let levelUpScale: CGFloat = 0.8
    }

    /// 부드러운 그림자 하나로 통일 (진한 글씨색 8%, 반지름 12, 아래로 4)
    enum Shadow {
        static let color = onSurface.opacity(0.08)
        static let radius: CGFloat = 12
        static let y: CGFloat = 4
    }

    /// 떠다니는 음식 그림: 주인공 영역 안의 자리(0~1)와 반 주기(초, 왕복은 두 배)
    enum Hero {
        static let snacks: [(emoji: String, x: CGFloat, y: CGFloat, halfPeriod: Double)] = [
            ("💛", 0.14, 0.26, 1.0), ("🍜", 0.86, 0.34, 1.3), ("🍣", 0.11, 0.56, 1.7),
            ("🥟", 0.88, 0.62, 1.1), ("☕", 0.24, 0.72, 1.5), ("🍰", 0.76, 0.16, 2.0),
        ]
        static let shadowOpacity: Double = 0.12
    }

    enum Motion {
        static let fast: Double = 0.12
        static let sheet: Double = 0.26
        /// 등급·칭호 축하 카드가 떠 있는 시간(초)
        static let levelUp: Double = 2
    }
}

extension View {
    func softShadow() -> some View {
        shadow(color: DesignTokens.Shadow.color, radius: DesignTokens.Shadow.radius, y: DesignTokens.Shadow.y)
    }
}

/// 누르는 동안 0.96배로 작아졌다가 스프링으로 돌아온다. "동작 줄이기"가 켜져 있으면 하지 않는다.
struct PressableStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        PressableBody(configuration: configuration)
    }

    private struct PressableBody: View {
        let configuration: ButtonStyleConfiguration
        @Environment(\.accessibilityReduceMotion) private var reduceMotion

        var body: some View {
            configuration.label
                .scaleEffect(configuration.isPressed && !reduceMotion ? DesignTokens.Size.pressedScale : 1)
                .animation(reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 0.5), value: configuration.isPressed)
        }
    }
}

extension ButtonStyle where Self == PressableStyle {
    static var pressable: PressableStyle { PressableStyle() }
}

extension Font {
    /// 시스템 글꼴의 둥근 모양 (제목, 정렬 토글, 업종 알약, 가게 이름)
    static func rounded(_ style: Font.TextStyle, weight: Font.Weight = .bold) -> Font {
        .system(style, design: .rounded, weight: weight)
    }
}

extension Color {
    init(hex: UInt32) {
        self.init(
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255
        )
    }
}
