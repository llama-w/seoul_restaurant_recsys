import SwiftUI
import UIKit
import XCTest
@testable import Tastile

final class DesignTokensTests: XCTestCase {
    private func rgb(_ color: Color) -> [Int] {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        UIColor(color).getRed(&r, green: &g, blue: &b, alpha: &a)
        return [r, g, b].map { Int(($0 * 255).rounded()) }
    }

    func testBrandColorsMatchDesignSystem() {
        XCTAssertEqual(rgb(DesignTokens.warmOrange), [0xD9, 0x48, 0x0F])
        XCTAssertEqual(rgb(DesignTokens.starAmber), [0xE6, 0x77, 0x00])
        XCTAssertEqual(rgb(DesignTokens.primary), [0xA9, 0x32, 0x00])
        XCTAssertEqual(rgb(DesignTokens.onSurface), [0x26, 0x18, 0x14])
    }

    func testRedesignTokens() {
        XCTAssertEqual(rgb(DesignTokens.primaryContainerSoft), [0xFF, 0xED, 0xE8])
        XCTAssertEqual(DesignTokens.Radius.control, 16)
        XCTAssertEqual(DesignTokens.Shadow.radius, 12)
        XCTAssertEqual(DesignTokens.Shadow.y, 4)
    }
}
