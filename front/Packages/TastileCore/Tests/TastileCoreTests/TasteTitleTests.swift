import Testing
@testable import TastileCore

/// 스타일 칭호 (spec/features/front-meok-levels-hero.md)
struct TasteTitleTests {
    private func review(_ tags: [String] = [], category: String = "ETC") -> MyReviewItem {
        MyReviewItem(reviewId: 1, rating: 4, tags: tags, createdAt: "",
                     place: PlaceSummary(id: 1, name: "가게", category: category, lat: 37.5, lng: 127,
                                         reviewCount: 0, ratingAvg: nil))
    }

    /// 업종 칭호가 끼지 않게 업종을 돌려 가며 만든다
    private func reviews(_ tags: [[String]]) -> [MyReviewItem] {
        let categories = ["KOREAN", "CHINESE", "JAPANESE", "WESTERN", "SNACK", "CHICKEN"]
        return tags.enumerated().map { review($0.element, category: categories[$0.offset % categories.count]) }
    }

    private func tagged(_ tag: String, _ count: Int, of total: Int) -> [MyReviewItem] {
        reviews((0..<total).map { $0 < count ? [tag] : [] })
    }

    @Test func fourReviewsHaveNoTitle() {
        let all = Array(repeating: review(["SOLO"], category: "CAFE"), count: 4)
        #expect(TasteTitle.titles(reviews: all).isEmpty)
    }

    @Test func fiveReviewsAreEnough() {
        #expect(TasteTitle.titles(reviews: tagged("SOLO", 3, of: 5)) == [.soloGourmet])
    }

    @Test func halfOfTheReviewsEarnsTheTitle() {
        #expect(TasteTitle.titles(reviews: tagged("SOLO", 3, of: 6)) == [.soloGourmet])
        #expect(TasteTitle.titles(reviews: tagged("SOLO", 2, of: 6)).isEmpty)
    }

    @Test(arguments: [("GROUP", TasteTitle.partyCaptain), ("VALUE", .bargainHunter), ("WAITING", .queueMaster)])
    func eachTagHasItsTitle(tag: String, title: TasteTitle) {
        #expect(TasteTitle.titles(reviews: tagged(tag, 5, of: 5)) == [title])
    }

    @Test func cleanAndUnknownTagsHaveNoTitle() {
        #expect(TasteTitle.titles(reviews: tagged("CLEAN", 5, of: 5)).isEmpty)
        #expect(TasteTitle.titles(reviews: tagged("NEW_ONE", 5, of: 5)).isEmpty)
    }

    @Test func higherRatioComesFirst() {
        let list = reviews([["SOLO", "VALUE"], ["SOLO", "VALUE"], ["SOLO", "VALUE"], ["SOLO"], [], []])
        #expect(TasteTitle.titles(reviews: list) == [.soloGourmet, .bargainHunter])
        let reversed = reviews([["VALUE", "SOLO"], ["VALUE", "SOLO"], ["VALUE", "SOLO"], ["VALUE"], [], []])
        #expect(TasteTitle.titles(reviews: reversed) == [.bargainHunter, .soloGourmet])
    }

    @Test func sameRatioFollowsTableOrder() {
        let list = reviews(Array(repeating: ["WAITING", "VALUE", "GROUP"], count: 5))
        #expect(TasteTitle.titles(reviews: list) == [.partyCaptain, .bargainHunter, .queueMaster])
    }

    @Test func categoryTitleIsLastEvenWithAHigherRatio() {
        let list = (0..<6).map { review($0 < 3 ? ["SOLO"] : [], category: "CAFE") }
        #expect(TasteTitle.titles(reviews: list) == [.soloGourmet, .lover(category: "CAFE")])
    }

    @Test func onlyTwoTitlesAreShown() {
        let list = Array(repeating: review(["SOLO", "VALUE"], category: "CAFE"), count: 5)
        #expect(TasteTitle.titles(reviews: list).count == 3)
        #expect(TasteTitle.shown(reviews: list) == [.soloGourmet, .bargainHunter])
    }

    @Test func halfInOneCategoryEarnsLover() {
        let list = (0..<6).map { review(category: $0 < 3 ? "JAPANESE" : ["KOREAN", "CHINESE", "CAFE"][$0 - 3]) }
        #expect(TasteTitle.titles(reviews: list) == [.lover(category: "JAPANESE")])
    }

    @Test func textsMatchTheSpecTable() {
        let titles: [TasteTitle] = [.soloGourmet, .partyCaptain, .bargainHunter, .queueMaster,
                                    .lover(category: "CAFE"), .lover(category: "JAPANESE")]
        #expect(titles.map { $0.name(.korean) } == ["🍜 고독한 미식가", "👨‍👩‍👧 회식 대장", "💰 가성비 헌터",
                                                   "⏳ 웨이팅 장인", "☕ 카페 러버", "🍣 일식 러버"])
        #expect(titles.map { $0.name(.english) } == ["🍜 Solo Gourmet", "👨‍👩‍👧 Party Captain", "💰 Bargain Hunter",
                                                    "⏳ Queue Master", "☕ Cafe Lover", "🍣 Japanese Lover"])
        #expect(titles.map(\.code) == ["SOLO", "GROUP", "VALUE", "WAITING", "CAFE", "JAPANESE"])
        #expect(TasteTitle.soloGourmet.earnedText(.korean) == "🍜 고독한 미식가 칭호를 얻었어요!")
        #expect(TasteTitle.soloGourmet.earnedText(.english) == "You earned 🍜 Solo Gourmet!")
    }

    @Test func newTitlesAreTheOnesNotHeldBefore() {
        #expect(TasteTitle.newTitles(before: [.soloGourmet], after: [.bargainHunter, .soloGourmet]) == [.bargainHunter])
        #expect(TasteTitle.newTitles(before: [.lover(category: "CAFE")], after: [.lover(category: "PUB")])
                == [.lover(category: "PUB")])
        #expect(TasteTitle.newTitles(before: [.soloGourmet], after: []).isEmpty)
    }
}
