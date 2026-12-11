import Testing
import Foundation
@testable import TastileCore

struct RequestTests {
    let base = URL(string: "http://localhost:9000")!
    func jsonBody(_ r: URLRequest) throws -> [String: Any] {
        let data = try #require(r.httpBody)
        return try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    let bounds = Bounds(west: 126.97, south: 37.56, east: 126.99, north: 37.57)

    @Test func recommendWithoutTokenHasNoAuthorization() {
        let r = Requests.recommend(base: base, bounds: bounds, token: nil)
        #expect(r.httpMethod == "GET")
        #expect(r.url?.absoluteString == "http://localhost:9000/api/v1/places/recommend?bbox=126.97,37.56,126.99,37.57&limit=20")
        #expect(r.value(forHTTPHeaderField: "Authorization") == nil)
    }

    @Test func recommendWithCategoryAddsQueryParameter() {
        let r = Requests.recommend(base: base, bounds: bounds, category: "JAPANESE", token: nil)
        #expect(r.url?.absoluteString == "http://localhost:9000/api/v1/places/recommend?bbox=126.97,37.56,126.99,37.57&limit=20&category=JAPANESE")
    }

    @Test func recommendWithTokenSendsBearer() {
        let r = Requests.recommend(base: base, bounds: bounds, token: "t")
        #expect(r.value(forHTTPHeaderField: "Authorization") == "Bearer t")
    }

    @Test func reviewRequestBody() throws {
        let draft = try ReviewDraft.validate(rating: 5, content: nil)
        let r = Requests.createReview(base: base, placeId: 913, draft: draft, token: "t")
        #expect(r.httpMethod == "POST")
        #expect(r.url?.absoluteString == "http://localhost:9000/api/v1/places/913/reviews")
        #expect(r.value(forHTTPHeaderField: "Content-Type") == "application/json")
        #expect(r.value(forHTTPHeaderField: "Authorization") == "Bearer t")
        let json = try jsonBody(r)
        #expect(json["rating"] as? Int == 5)
        #expect(json["content"] == nil || json["content"] is NSNull)
    }

    @Test func reviewRequestBodyWithContent() throws {
        let draft = try ReviewDraft.validate(rating: 4, content: " 맛있어요 ")
        let r = Requests.createReview(base: base, placeId: 1, draft: draft, token: "t")
        let json = try jsonBody(r)
        #expect(json["content"] as? String == "맛있어요")
    }

    @Test func loginAndSignupBodies() throws {
        let login = Requests.login(base: base, email: "a@b.com", password: "pw123456")
        #expect(login.url?.path == "/api/v1/auth/login")
        #expect(login.httpMethod == "POST")
        let json = try jsonBody(login)
        #expect(json as? [String: String] == ["email": "a@b.com", "password": "pw123456"])
        #expect(Requests.signup(base: base, email: "a@b.com", password: "pw123456").url?.path == "/api/v1/auth/signup")
    }

    // MARK: 갱신·내 정보·취향 (user-onboarding.md)

    @Test func refreshPostsRefreshTokenWithoutAuthorization() throws {
        let r = Requests.refresh(base: base, refreshToken: "rt")
        #expect(r.httpMethod == "POST")
        #expect(r.url?.absoluteString == "http://localhost:9000/api/v1/auth/refresh")
        #expect(r.value(forHTTPHeaderField: "Authorization") == nil)
        #expect(try jsonBody(r)["refreshToken"] as? String == "rt")
    }

    @Test func meAndNicknameUseBearer() throws {
        let get = Requests.me(base: base, token: "t")
        #expect(get.httpMethod == "GET")
        #expect(get.url?.absoluteString == "http://localhost:9000/api/v1/auth/me")
        #expect(get.value(forHTTPHeaderField: "Authorization") == "Bearer t")
        let patch = Requests.updateNickname(base: base, nickname: "새 닉네임", token: "t")
        #expect(patch.httpMethod == "PATCH")
        #expect(patch.url?.absoluteString == "http://localhost:9000/api/v1/auth/me")
        #expect(patch.value(forHTTPHeaderField: "Authorization") == "Bearer t")
        #expect(try jsonBody(patch)["nickname"] as? String == "새 닉네임")
    }

    @Test func foodTypesNeedNoToken() {
        let r = Requests.foodTypes(base: base)
        #expect(r.httpMethod == "GET")
        #expect(r.url?.absoluteString == "http://localhost:9000/api/v1/places/food-types")
        #expect(r.value(forHTTPHeaderField: "Authorization") == nil)
    }

    @Test func preferencesGetAndPut() throws {
        let get = Requests.preferences(base: base, token: "t")
        #expect(get.httpMethod == "GET")
        #expect(get.url?.absoluteString == "http://localhost:9000/api/v1/places/preferences")
        #expect(get.value(forHTTPHeaderField: "Authorization") == "Bearer t")
        let put = Requests.savePreferences(base: base, likes: ["SUSHI"], dislikes: [], token: "t")
        #expect(put.httpMethod == "PUT")
        #expect(put.value(forHTTPHeaderField: "Authorization") == "Bearer t")
        let json = try jsonBody(put)
        #expect(json["likes"] as? [String] == ["SUSHI"])
        #expect(json["dislikes"] as? [String] == [])
    }

    // MARK: 즐겨찾기 (place-bookmarks.md)

    @Test func bookmarkRequests() {
        let save = Requests.setBookmark(base: base, placeId: 913, saved: true, token: "t")
        #expect(save.httpMethod == "PUT")
        #expect(save.url?.absoluteString == "http://localhost:9000/api/v1/places/913/bookmark")
        #expect(save.value(forHTTPHeaderField: "Authorization") == "Bearer t")
        let remove = Requests.setBookmark(base: base, placeId: 913, saved: false, token: "t")
        #expect(remove.httpMethod == "DELETE")
        #expect(remove.url?.absoluteString == "http://localhost:9000/api/v1/places/913/bookmark")
        let list = Requests.bookmarks(base: base, token: "t")
        #expect(list.httpMethod == "GET")
        #expect(list.url?.absoluteString == "http://localhost:9000/api/v1/places/bookmarks")
        #expect(list.value(forHTTPHeaderField: "Authorization") == "Bearer t")
    }
}
