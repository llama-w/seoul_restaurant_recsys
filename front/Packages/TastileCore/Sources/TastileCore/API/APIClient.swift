import Foundation

/// URLSession 기반 `TastileAPI`. 마지막 응답의 `X-Request-Id`를 보관한다 (개발자 영역에서 복사용).
public actor APIClient: TastileAPI {
    private nonisolated let baseURL: URL
    private let session: URLSession
    public private(set) var lastRequestId: String?

    public init(baseURL: URL, session: URLSession = .shared) {
        self.baseURL = baseURL
        self.session = session
    }

    public func recommend(bounds: Bounds, category: String?, token: String?) async throws -> RecommendResult {
        let data = try await send(Requests.recommend(base: baseURL, bounds: bounds, category: category, token: token))
        return try decode(RecommendResult.self, data)
    }

    public func search(query: String) async throws -> [SearchItem] {
        let data = try await send(Requests.search(base: baseURL, query: query))
        return try decode(SearchResult.self, data).items
    }

    public func login(email: String, password: String) async throws -> TokenPair {
        let data = try await send(Requests.login(base: baseURL, email: email, password: password))
        return try decode(TokenPair.self, data)
    }

    public func signup(email: String, password: String) async throws {
        _ = try await send(Requests.signup(base: baseURL, email: email, password: password))
    }

    public nonisolated func kakaoStartURL(challenge: String) -> URL {
        KakaoLogin.startURL(base: baseURL, challenge: challenge)
    }

    public func kakaoToken(code: String, verifier: String) async throws -> TokenPair {
        let data = try await send(Requests.kakaoToken(base: baseURL, code: code, verifier: verifier))
        return try decode(TokenPair.self, data)
    }

    public func createReview(placeId: Int, draft: ReviewDraft, token: String) async throws {
        _ = try await send(Requests.createReview(base: baseURL, placeId: placeId, draft: draft, token: token))
    }

    public func reviewTags(placeId: Int) async throws -> [ReviewTagCount] {
        try decode(ReviewTagCounts.self, try await send(Requests.reviewTags(base: baseURL, placeId: placeId))).items
    }

    public func refresh(refreshToken: String) async throws -> TokenPair {
        let data = try await send(Requests.refresh(base: baseURL, refreshToken: refreshToken))
        return try decode(TokenPair.self, data)
    }

    public func me(token: String) async throws -> UserProfile {
        try decode(UserProfile.self, try await send(Requests.me(base: baseURL, token: token)))
    }

    public func updateNickname(_ nickname: String, token: String) async throws -> UserProfile {
        try decode(UserProfile.self, try await send(Requests.updateNickname(base: baseURL, nickname: nickname, token: token)))
    }

    public func foodTypes() async throws -> FoodTypes {
        try decode(FoodTypes.self, try await send(Requests.foodTypes(base: baseURL)))
    }

    public func preferences(token: String) async throws -> FoodPreferences {
        try decode(FoodPreferences.self, try await send(Requests.preferences(base: baseURL, token: token)))
    }

    public func savePreferences(likes: [String], dislikes: [String], token: String) async throws -> FoodPreferences {
        let request = Requests.savePreferences(base: baseURL, likes: likes, dislikes: dislikes, token: token)
        return try decode(FoodPreferences.self, try await send(request))
    }

    public func bookmarks(token: String) async throws -> [PlaceSummary] {
        try decode(PlaceList.self, try await send(Requests.bookmarks(base: baseURL, token: token))).items
    }

    public func myReviews(token: String) async throws -> [MyReviewItem] {
        try decode(MyReviewList.self, try await send(Requests.myReviews(base: baseURL, token: token))).items
    }

    public func setBookmark(placeId: Int, saved: Bool, token: String) async throws {
        _ = try await send(Requests.setBookmark(base: baseURL, placeId: placeId, saved: saved, token: token))
    }

    private func decode<T: Decodable>(_ type: T.Type, _ data: Data) throws -> T {
        do { return try decodeEnvelope(type, from: data) } catch { throw APIError.network("응답을 해석하지 못했어요") }
    }

    private func send(_ request: URLRequest) async throws -> Data {
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch let error as URLError where error.code == .cancelled {
            throw CancellationError()
        } catch {
            throw APIError.network(error.localizedDescription)
        }
        guard let http = response as? HTTPURLResponse else { throw APIError.network("HTTP 응답이 아니에요") }
        lastRequestId = http.value(forHTTPHeaderField: "X-Request-Id")
        guard (200..<300).contains(http.statusCode) else { throw classifyError(status: http.statusCode, data: data) }
        return data
    }
}
