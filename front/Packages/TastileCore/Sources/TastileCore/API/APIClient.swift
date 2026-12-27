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

    public func appleToken(identityToken: String, nonce: String) async throws -> TokenPair {
        let data = try await send(Requests.appleToken(base: baseURL, identityToken: identityToken, nonce: nonce))
        return try decode(TokenPair.self, data)
    }

    public func deleteMe(appleAuthorizationCode: String?, token: String) async throws {
        _ = try await send(Requests.deleteMe(base: baseURL, appleAuthorizationCode: appleAuthorizationCode, token: token))
    }

    public func createReview(placeId: Int, draft: ReviewDraft, token: String) async throws {
        _ = try await send(Requests.createReview(base: baseURL, placeId: placeId, draft: draft, token: token))
    }

    public func reviewTags(placeId: Int) async throws -> [ReviewTagCount] {
        try decode(ReviewTagCounts.self, try await send(Requests.reviewTags(base: baseURL, placeId: placeId))).items
    }

    public func menus(placeId: Int) async throws -> PlaceMenus {
        try decode(PlaceDetail.self, try await send(Requests.place(base: baseURL, placeId: placeId))).menus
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

    public func myReviews(token: String, placeId: Int?, cursor: String?) async throws -> MyReviewPage {
        try decode(MyReviewPage.self, try await send(Requests.myReviews(base: baseURL, token: token, placeId: placeId, cursor: cursor)))
    }

    public func myVisitedPlaces(token: String) async throws -> [VisitedPlace] {
        try decode(VisitedPlaceList.self, try await send(Requests.myVisitedPlaces(base: baseURL, token: token))).items
    }

    public func updateReview(reviewId: Int, patch: DiaryPatch, token: String) async throws {
        _ = try await send(Requests.updateReview(base: baseURL, reviewId: reviewId, patch: patch, token: token))
    }

    public func deleteReview(reviewId: Int, token: String) async throws {
        _ = try await send(Requests.deleteReview(base: baseURL, reviewId: reviewId, token: token))
    }

    public func setBookmark(placeId: Int, saved: Bool, token: String) async throws {
        _ = try await send(Requests.setBookmark(base: baseURL, placeId: placeId, saved: saved, token: token))
    }

    public func bookmarkFolders(token: String) async throws -> [BookmarkFolder] {
        try decode(BookmarkFolderList.self, try await send(Requests.bookmarkFolders(base: baseURL, token: token))).items
    }

    public func createBookmarkFolder(name: String, emoji: String, visibility: FolderVisibility,
                                     token: String) async throws -> BookmarkFolder {
        let request = Requests.createBookmarkFolder(base: baseURL, name: name, emoji: emoji, visibility: visibility, token: token)
        return try decode(BookmarkFolder.self, try await send(request))
    }

    public func updateBookmarkFolder(id: Int, name: String, emoji: String, visibility: FolderVisibility,
                                     token: String) async throws {
        _ = try await send(Requests.updateBookmarkFolder(base: baseURL, id: id, name: name, emoji: emoji,
                                                         visibility: visibility, token: token))
    }

    public func deleteBookmarkFolder(id: Int, token: String) async throws {
        _ = try await send(Requests.deleteBookmarkFolder(base: baseURL, id: id, token: token))
    }

    public func bookmarkFolderPlaces(folderId: Int, token: String) async throws -> [PlaceSummary] {
        let request = Requests.bookmarkFolderPlaces(base: baseURL, folderId: folderId, token: token)
        return try decode(PlaceList.self, try await send(request)).items
    }

    public func setFolderPlace(folderId: Int, placeId: Int, included: Bool, token: String) async throws {
        _ = try await send(Requests.setFolderPlace(base: baseURL, folderId: folderId, placeId: placeId,
                                                   included: included, token: token))
    }

    public func bookmarkFolderIds(placeId: Int, token: String) async throws -> [Int] {
        let request = Requests.bookmarkFolderIds(base: baseURL, placeId: placeId, token: token)
        return try decode(BookmarkFolderIds.self, try await send(request)).folderIds
    }

    public func publicLists(sort: PublicListSort, cursor: String?) async throws -> PublicListPage {
        let request = Requests.publicLists(base: baseURL, sort: sort, cursor: cursor)
        return try decode(PublicListPage.self, try await send(request))
    }

    public func publicList(folderId: Int, token: String?) async throws -> PublicListDetail {
        let request = Requests.publicList(base: baseURL, folderId: folderId, token: token)
        return try decode(PublicListDetail.self, try await send(request))
    }

    public func setListLike(folderId: Int, liked: Bool, token: String) async throws -> ListLikeState {
        let request = Requests.setListLike(base: baseURL, folderId: folderId, liked: liked, token: token)
        return try decode(ListLikeState.self, try await send(request))
    }

    public func reportList(folderId: Int, token: String) async throws {
        _ = try await send(Requests.reportList(base: baseURL, folderId: folderId, token: token))
    }

    public func publicProfile(userId: Int) async throws -> PublicProfile {
        try decode(PublicProfile.self, try await send(Requests.publicProfile(base: baseURL, userId: userId)))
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
