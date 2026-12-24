import Testing
@testable import TastileCore

/// 상태 막대 색: 주인공 영역이 뒤에 있는 동안은 그 자리의 색을 잇고, 다 지나가면 바탕색.
struct HeroBackdropTests {
    @Test func followsHowFarTheHeroHasPassedTheStatusBar() {
        #expect(TasteLevel.heroPassed(offset: 40, height: 300) == 0) // 당겨 내린 상태
        #expect(TasteLevel.heroPassed(offset: 0, height: 300) == 0)
        #expect(TasteLevel.heroPassed(offset: -75, height: 300) == 0.25)
        #expect(TasteLevel.heroPassed(offset: -300, height: 300) == 1)
        #expect(TasteLevel.heroPassed(offset: -900, height: 300) == 1)
    }

    @Test func anUnmeasuredHeroStaysAtTheTopColor() {
        #expect(TasteLevel.heroPassed(offset: -10, height: 0) == 0)
    }
}
