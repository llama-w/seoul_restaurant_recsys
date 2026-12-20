import Testing
@testable import TastileCore

/// 먹 등급 (spec/features/front-meok-levels-hero.md)
struct TasteLevelTests {
    @Test(arguments: [(-1, TasteLevel.baby), (0, .baby), (1, .snacker), (2, .snacker), (3, .foodie), (9, .foodie),
                      (10, .boss), (29, .boss), (30, .god), (100, .god)])
    func levelBoundaries(count: Int, expected: TasteLevel) {
        #expect(TasteLevel.level(reviewCount: count) == expected)
    }

    @Test func textsMatchTheSpecTable() {
        let all = TasteLevel.allCases
        #expect(all.map(\.number) == [1, 2, 3, 4, 5])
        #expect(all.map(\.emoji) == ["🍼", "🍙", "🔥", "😋", "👑"])
        #expect(all.map { $0.name(.korean) } == ["먹린이", "먹새내기", "먹고수", "맛잘알", "먹신"])
        #expect(all.map { $0.name(.english) } == ["Food Baby", "Snacker", "Foodie", "Food Boss", "Food God"])
        #expect(all.map { $0.line(.korean) } == ["아직 젖병 물고 있어요", "맛집 입문 완료", "슬슬 감이 와요",
                                                "이 사람 맛 좀 아네", "내가 바로 먹신"])
        #expect(all.map { $0.line(.english) } == ["Still on the bottle", "Officially snacking", "Getting the hang of it",
                                                 "Knows the good stuff", "Bow to the Food God"])
    }

    @Test func levelUpTextPicksTheKoreanParticle() {
        #expect(TasteLevel.snacker.levelUpText(.korean) == "🍙 먹새내기로 승급했어요!")
        #expect(TasteLevel.foodie.levelUpText(.korean) == "🔥 먹고수로 승급했어요!")
        #expect(TasteLevel.boss.levelUpText(.korean) == "😋 맛잘알로 승급했어요!")
        #expect(TasteLevel.god.levelUpText(.korean) == "👑 먹신으로 승급했어요!")
        #expect(TasteLevel.foodie.levelUpText(.english) == "You're now a Foodie! 🔥")
    }

    @Test(arguments: [(["ko-KR"], AppLanguage.korean), (["ko"], .korean), (["en-US", "ko-KR"], .english),
                      (["ja-JP"], .english), ([], .english)])
    func languageFollowsTheFirstPreferredLanguage(preferred: [String], expected: AppLanguage) {
        #expect(AppLanguage(preferred: preferred) == expected)
    }

    @Test func progressToNextLevel() throws {
        let progress = try #require(TasteLevel.progress(reviewCount: 5))
        #expect(progress.next == .boss)
        #expect(progress.remaining == 5)
        #expect(progress.fraction == Double(5 - 3) / Double(10 - 3))
        let first = try #require(TasteLevel.progress(reviewCount: 0))
        #expect(first.next == .snacker)
        #expect(first.remaining == 1)
        #expect(first.fraction == 0)
    }

    @Test(arguments: [30, 31, 100])
    func topLevelHasNoNext(count: Int) {
        #expect(TasteLevel.progress(reviewCount: count) == nil)
    }

    @Test(arguments: [(2, 3, true), (3, 4, false), (0, 1, true), (5, 5, false), (10, 9, false)])
    func levelUp(before: Int, after: Int, expected: Bool) {
        #expect(TasteLevel.didLevelUp(before: before, after: after) == expected)
    }

    @Test(arguments: [(false, false, true), (true, false, false), (false, true, false), (true, true, false)])
    func heroFloatsOnlyWhenMotionIsAllowed(reduceMotion: Bool, disabled: Bool, expected: Bool) {
        #expect(TasteLevel.heroFloats(reduceMotion: reduceMotion, disabled: disabled) == expected)
    }
}
