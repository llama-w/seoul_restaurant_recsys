import Testing
@testable import TastileCore

/// 버전 줄을 7번 누르면 `개발자` 영역이 나타난다 (spec/features/front-restyle-screens.md "내 정보")
struct DeveloperUnlockTests {
    @Test func hiddenByDefault() {
        #expect(!DeveloperUnlock().isUnlocked)
    }

    @Test func sixTapsStayHidden() {
        var unlock = DeveloperUnlock()
        for _ in 0..<6 { unlock.tap() }
        #expect(!unlock.isUnlocked)
    }

    @Test func seventhTapUnlocks() {
        var unlock = DeveloperUnlock()
        for _ in 0..<7 { unlock.tap() }
        #expect(unlock.isUnlocked)
    }

    @Test func startsUnlockedWhenForced() {
        #expect(DeveloperUnlock(forced: true).isUnlocked)
    }
}
