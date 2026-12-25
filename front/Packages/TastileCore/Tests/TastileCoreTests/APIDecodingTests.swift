import Testing
import Foundation
@testable import TastileCore

struct APIDecodingTests {
    private func item(_ id: Int, extra: String = "", rating: String = "4.35", count: Int = 12) -> String {
        """
        {"id":\(id),"name":"가게\(id)","category":"KOREAN","lat":37.56,"lng":126.97,"reviewCount":\(count),"ratingAvg":\(rating)\(extra)}
        """
    }

    private func body(strategy: String, items: [String]) -> Data {
        Data("""
        {"code":200,"result":{"strategy":"\(strategy)","items":[\(items.joined(separator: ","))]}}
        """.utf8)
    }

    @Test func decodesAlsWithRanks() throws {
        let r = try decodeRecommend(body(strategy: "als", items: [item(10), item(20), item(30)]))
        #expect(r.strategy == .als)
        #expect(r.items.map(\.rank) == [1, 2, 3])
        #expect(r.items.map(\.id) == [10, 20, 30])
        #expect(r.items[0].name == "가게10")
    }

    @Test func decodesBookmarkListWithoutRanks() throws {
        let list = try decodeEnvelope(PlaceList.self, from: Data("""
        {"code":200,"result":{"items":[\(item(5)),\(item(2))]}}
        """.utf8))
        #expect(list.items.map(\.id) == [5, 2])
        #expect(list.items.allSatisfy { !$0.hasRank })
    }

    @Test func decodesPreference() throws {
        let r = try decodeRecommend(body(strategy: "preference", items: [item(1)]))
        #expect(r.strategy == .preference)
    }

    @Test func decodesFoodTypesPreferencesAndProfile() throws {
        let types = try decodeEnvelope(FoodTypes.self, from: Data("""
        {"code":200,"result":{"featured":["SUSHI","NOPE"],"groups":[{"name":"일식","items":[{"code":"SUSHI","name":"초밥/사시미"}]}]}}
        """.utf8))
        #expect(types.featuredTypes == [FoodType(code: "SUSHI", name: "초밥/사시미")])
        #expect(types.groups.first?.name == "일식")
        let prefs = try decodeEnvelope(FoodPreferences.self, from: Data("""
        {"code":200,"result":{"onboarded":false,"likes":[],"dislikes":["CAFE"]}}
        """.utf8))
        #expect(prefs == FoodPreferences(onboarded: false, likes: [], dislikes: ["CAFE"]))
        let me = try decodeEnvelope(UserProfile.self, from: Data(#"{"code":200,"result":{"id":3,"nickname":"졸린 판다 3"}}"#.utf8))
        #expect(me == UserProfile(id: 3, nickname: "졸린 판다 3"))
    }

    @Test func decodesPopularity() throws {
        let r = try decodeRecommend(body(strategy: "popularity", items: [item(1)]))
        #expect(r.strategy == .popularity)
    }

    @Test func unknownStrategyIsNotAFailure() throws {
        let r = try decodeRecommend(body(strategy: "hybrid", items: [item(1)]))
        #expect(r.strategy == .unknown("hybrid"))
    }

    @Test func unknownItemFieldsAreIgnored() throws {
        let r = try decodeRecommend(body(strategy: "als", items: [item(1, extra: ",\"distance\":12")]))
        #expect(r.items.count == 1)
    }

    @Test func nullRatingDecodes() throws {
        let r = try decodeRecommend(body(strategy: "popularity", items: [item(1, rating: "null", count: 0)]))
        #expect(r.items[0].ratingAvg == nil)
        #expect(r.items[0].reviewCount == 0)
        #expect(RatingFormat.ratingText(r.items[0].ratingAvg) == "평점 없음")
    }

    @Test func decodesTokenPair() throws {
        let data = Data("""
        {"code":200,"result":{"accessToken":"a","refreshToken":"r","tokenType":"Bearer","expiresIn":900}}
        """.utf8)
        let t = try decodeEnvelope(TokenPair.self, from: data)
        #expect(t == TokenPair(accessToken: "a", refreshToken: "r"))
    }

    /// (2026-12-11) 주소가 있으면 문자열, null이면 nil, 필드가 없는 옛 응답도 디코딩한다
    @Test func roadAddressIsOptional() throws {
        let r = try decodeRecommend(body(strategy: "popularity", items: [
            item(1, extra: ",\"roadAddress\":\"서울특별시 중구 세종대로 110\""),
            item(2, extra: ",\"roadAddress\":null"),
            item(3),
        ]))
        #expect(r.items.map(\.roadAddress) == ["서울특별시 중구 세종대로 110", nil, nil])
    }
}
