import SwiftUI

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
    static let surfaceContainer = Color(hex: 0xFFE9E3)
    static let outlineVariant = Color(hex: 0xE3BFB4)
    static let error = Color(hex: 0xBA1A1A)
    static let errorContainer = Color(hex: 0xFFDAD6)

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
    }

    enum Motion {
        static let fast: Double = 0.12
        static let sheet: Double = 0.26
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
