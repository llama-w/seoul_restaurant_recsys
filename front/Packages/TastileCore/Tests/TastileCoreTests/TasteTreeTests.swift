import Testing
@testable import TastileCore

/// 취향 나무 (spec/features/front-my-records.md "3. 취향 나무")
struct TasteTreeTests {
    @Test(arguments: [(-1, TasteTree.Stage.seed), (0, .seed), (1, .sprout), (2, .sprout), (3, .leaf), (9, .leaf),
                      (10, .tree), (29, .tree), (30, .forest), (100, .forest)])
    func stageBoundaries(count: Int, expected: TasteTree.Stage) {
        #expect(TasteTree.stage(reviewCount: count) == expected)
    }

    @Test func stageTexts() {
        let all = TasteTree.Stage.allCases
        #expect(all.map(\.emoji) == ["🌰", "🌱", "🌿", "🌳", "🌲"])
        #expect(all.map(\.title) == ["씨앗", "새싹", "잎", "나무", "숲"])
        #expect(all.map(\.line) == ["첫 리뷰를 남겨 보세요", "취향을 알아 가는 중이에요", "추천이 맞춰지기 시작했어요",
                                    "내 입맛을 잘 알아요", "맛집 고수예요"])
    }

    @Test func progressToNextStage() throws {
        let progress = try #require(TasteTree.progress(reviewCount: 5))
        #expect(progress.next == .tree)
        #expect(progress.remaining == 5)
        #expect(progress.fraction == Double(5 - 3) / Double(10 - 3))
    }

    @Test func progressFromSeed() throws {
        let progress = try #require(TasteTree.progress(reviewCount: 0))
        #expect(progress.next == .sprout)
        #expect(progress.remaining == 1)
        #expect(progress.fraction == 0)
    }

    @Test(arguments: [30, 31, 100])
    func forestHasNoNextStage(count: Int) {
        #expect(TasteTree.progress(reviewCount: count) == nil)
    }

    @Test(arguments: [(2, 3, true), (3, 4, false), (0, 1, true), (5, 5, false), (10, 9, false)])
    func levelUp(before: Int, after: Int, expected: Bool) {
        #expect(TasteTree.didLevelUp(before: before, after: after) == expected)
    }
}
