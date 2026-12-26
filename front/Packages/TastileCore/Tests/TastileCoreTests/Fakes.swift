import Foundation
@testable import TastileCore

final class FakeTokenStore: TokenStore, @unchecked Sendable {
    private let lock = NSLock()
    private var access: String?
    private var refresh: String?
    private var mail: String?
    private var method: LoginMethod

    init(access: String? = nil, refresh: String? = nil, email: String? = nil, kakao: Bool = false, method: LoginMethod? = nil) {
        self.access = access
        self.refresh = refresh
        self.mail = email
        self.method = method ?? (kakao ? .kakao : .email)
    }

    func accessToken() -> String? { lock.withLock { access } }
    func refreshToken() -> String? { lock.withLock { refresh } }
    func email() -> String? { lock.withLock { mail } }
    func loginMethod() -> LoginMethod { lock.withLock { method } }
    func isKakao() -> Bool { loginMethod() == .kakao }
    func save(access: String, refresh: String?, email: String?, method: LoginMethod) {
        lock.withLock { self.access = access; self.refresh = refresh; self.mail = email; self.method = method }
    }
    func clear() { lock.withLock { access = nil; refresh = nil; mail = nil; method = .email } }
}

/// Apple 로그인 창 대역: 받은 nonce 해시를 기록하고, 정해 둔 자격(nil = 취소)이나 오류를 돌려준다.
@MainActor
final class FakeAppleProvider: AppleCredentialProvider {
    var result: Result<AppleCredential?, Error>
    private(set) var nonceHashes: [String] = []

    init(_ result: Result<AppleCredential?, Error>) { self.result = result }

    func signIn(nonceHash: String) async throws -> AppleCredential? {
        nonceHashes.append(nonceHash)
        return try result.get()
    }
}

/// 호출을 기록하고, 결과는 테스트가 정한다.
final class FakeAPI: TastileAPI, @unchecked Sendable {
    private let lock = NSLock()
    var loginResult: Result<TokenPair, APIError> = .success(TokenPair(accessToken: "a", refreshToken: "r"))
    var signupResult: Result<Void, APIError> = .success(())
    var kakaoTokenResult: Result<TokenPair, APIError> = .success(TokenPair(accessToken: "ka", refreshToken: "kr"))
    private(set) var kakaoTokenCalls: [(code: String, verifier: String)] = []
    var appleTokenResult: Result<TokenPair, APIError> = .success(TokenPair(accessToken: "aa", refreshToken: "ar"))
    private(set) var appleTokenCalls: [(identityToken: String, nonce: String)] = []
    var deleteMeResult: Result<Void, APIError> = .success(())
    private(set) var deleteMeCalls: [(code: String?, token: String)] = []
    var reviewResult: Result<Void, APIError> = .success(())
    var recommendHandler: (@Sendable (Bounds, String?) async throws -> RecommendResult)?
    private(set) var recommendCalls: [(Bounds, String?)] = []
    /// recommendCalls 와 같은 순서로 보낸 업종 코드 (nil = 전체)
    private(set) var recommendCategories: [String?] = []
    private(set) var loginCalls: [(String, String)] = []
    private(set) var signupCalls: [(String, String)] = []
    private(set) var reviewCalls: [(Int, ReviewDraft, String)] = []
    var searchHandler: (@Sendable (String) async throws -> [SearchItem])?
    private(set) var searchCalls: [String] = []

    func recommend(bounds: Bounds, category: String?, token: String?) async throws -> RecommendResult {
        lock.withLock { recommendCalls.append((bounds, token)); recommendCategories.append(category) }
        if let h = recommendHandler { return try await h(bounds, token) }
        return RecommendResult(strategy: .popularity, items: [])
    }

    func search(query: String) async throws -> [SearchItem] {
        lock.withLock { searchCalls.append(query) }
        if let h = searchHandler { return try await h(query) }
        return []
    }

    func login(email: String, password: String) async throws -> TokenPair {
        lock.withLock { loginCalls.append((email, password)) }
        return try loginResult.get()
    }

    nonisolated func kakaoStartURL(challenge: String) -> URL {
        KakaoLogin.startURL(base: URL(string: "http://gw.test")!, challenge: challenge)
    }

    func appleToken(identityToken: String, nonce: String) async throws -> TokenPair {
        lock.withLock { appleTokenCalls.append((identityToken, nonce)) }
        return try appleTokenResult.get()
    }

    func deleteMe(appleAuthorizationCode: String?, token: String) async throws {
        lock.withLock { deleteMeCalls.append((appleAuthorizationCode, token)) }
        try deleteMeResult.get()
    }

    func kakaoToken(code: String, verifier: String) async throws -> TokenPair {
        lock.withLock { kakaoTokenCalls.append((code, verifier)) }
        return try kakaoTokenResult.get()
    }

    func signup(email: String, password: String) async throws {
        lock.withLock { signupCalls.append((email, password)) }
        try signupResult.get()
    }

    func createReview(placeId: Int, draft: ReviewDraft, token: String) async throws {
        lock.withLock { reviewCalls.append((placeId, draft, token)) }
        if let h = reviewHandler { return try await h(token) }
        try reviewResult.get()
    }

    // MARK: 갱신·내 정보·취향 (user-onboarding.md)

    var reviewHandler: (@Sendable (String) async throws -> Void)?
    /// 기본은 401 (갱신하지 못함): 갱신을 다루지 않는 기존 테스트가 예전처럼 로그아웃 분기를 탄다
    var refreshHandler: (@Sendable (String) async throws -> TokenPair)? = { _ in
        throw APIError.client(errorCode: "AUTH_INVALID_REFRESH_TOKEN", message: "x")
    }
    private(set) var refreshCalls: [String] = []
    var meResult: Result<UserProfile, APIError> = .success(UserProfile(id: 1, nickname: "배고픈 고양이 27"))
    private(set) var meTokens: [String] = []
    var updateNicknameResult: Result<UserProfile, APIError>?
    private(set) var nicknameCalls: [(String, String)] = []
    var foodTypesResult: Result<FoodTypes, APIError> = .success(FakeAPI.sampleFoodTypes)
    private(set) var foodTypesCalls = 0
    var preferencesResult: Result<FoodPreferences, APIError> = .success(FoodPreferences(onboarded: true, likes: [], dislikes: []))
    private(set) var preferencesTokens: [String] = []
    var savePreferencesResult: Result<Void, APIError> = .success(())
    private(set) var savedPreferences: [(likes: [String], dislikes: [String], token: String)] = []

    func refresh(refreshToken: String) async throws -> TokenPair {
        lock.withLock { refreshCalls.append(refreshToken) }
        guard let h = refreshHandler else { return TokenPair(accessToken: "a2", refreshToken: "r2") }
        return try await h(refreshToken)
    }

    func me(token: String) async throws -> UserProfile {
        lock.withLock { meTokens.append(token) }
        return try meResult.get()
    }

    func updateNickname(_ nickname: String, token: String) async throws -> UserProfile {
        lock.withLock { nicknameCalls.append((nickname, token)) }
        if let r = updateNicknameResult { return try r.get() }
        return UserProfile(id: 1, nickname: nickname.trimmingCharacters(in: .whitespaces))
    }

    func foodTypes() async throws -> FoodTypes {
        lock.withLock { foodTypesCalls += 1 }
        return try foodTypesResult.get()
    }

    func preferences(token: String) async throws -> FoodPreferences {
        lock.withLock { preferencesTokens.append(token) }
        return try preferencesResult.get()
    }

    func savePreferences(likes: [String], dislikes: [String], token: String) async throws -> FoodPreferences {
        lock.withLock { savedPreferences.append((likes, dislikes, token)) }
        try savePreferencesResult.get()
        return FoodPreferences(onboarded: true, likes: likes, dislikes: dislikes)
    }

    // MARK: 즐겨찾기 (place-bookmarks.md)

    var bookmarksResult: Result<[PlaceSummary], APIError> = .success([])
    private(set) var bookmarkListTokens: [String] = []
    /// (placeId, saved) 를 받는다. 없으면 성공
    var bookmarkHandler: (@Sendable (Int, Bool) async throws -> Void)?
    private(set) var bookmarkCalls: [(placeId: Int, saved: Bool, token: String)] = []

    func bookmarks(token: String) async throws -> [PlaceSummary] {
        lock.withLock { bookmarkListTokens.append(token) }
        return try bookmarksResult.get()
    }

    func setBookmark(placeId: Int, saved: Bool, token: String) async throws {
        lock.withLock { bookmarkCalls.append((placeId, saved, token)) }
        try await bookmarkHandler?(placeId, saved)
    }

    // MARK: 내 리뷰 목록 (place-my-reviews.md)

    var myReviewsResult: Result<[MyReviewItem], APIError> = .success([])
    private(set) var myReviewsTokens: [String] = []
    /// 쪽마다 따로 돌려줄 때 (cursor → 결과). 없으면 `myReviewsResult`를 한 쪽으로 준다
    var myReviewPages: [String?: MyReviewPage] = [:]
    /// (placeId, cursor) 호출 기록
    private(set) var myReviewsCalls: [(placeId: Int?, cursor: String?)] = []
    var myReviewsHandler: (@Sendable (Int?, String?) async throws -> MyReviewPage)?

    func myReviews(token: String, placeId: Int?, cursor: String?) async throws -> MyReviewPage {
        lock.withLock {
            myReviewsTokens.append(token)
            myReviewsCalls.append((placeId, cursor))
        }
        if let h = myReviewsHandler { return try await h(placeId, cursor) }
        if let page = lock.withLock({ myReviewPages[cursor] }) { return page }
        return MyReviewPage(items: try myReviewsResult.get(), nextCursor: nil)
    }

    var visitedResult: Result<[VisitedPlace], APIError> = .success([])
    private(set) var visitedCalls = 0
    var visitedHandler: (@Sendable () async throws -> [VisitedPlace])?

    func myVisitedPlaces(token: String) async throws -> [VisitedPlace] {
        lock.withLock { visitedCalls += 1 }
        if let h = visitedHandler { return try await h() }
        return try visitedResult.get()
    }

    private(set) var updateCalls: [(reviewId: Int, patch: DiaryPatch)] = []
    var updateResult: Result<Void, APIError> = .success(())

    func updateReview(reviewId: Int, patch: DiaryPatch, token: String) async throws {
        lock.withLock { updateCalls.append((reviewId, patch)) }
        try updateResult.get()
    }

    private(set) var deleteCalls: [Int] = []
    var deleteResult: Result<Void, APIError> = .success(())

    func deleteReview(reviewId: Int, token: String) async throws {
        lock.withLock { deleteCalls.append(reviewId) }
        try deleteResult.get()
    }

    // MARK: 리뷰 선택 버튼 (place-review-tags.md)

    var reviewTagsResult: Result<[ReviewTagCount], APIError> = .success([])
    private(set) var reviewTagsCalls: [Int] = []

    func reviewTags(placeId: Int) async throws -> [ReviewTagCount] {
        lock.withLock { reviewTagsCalls.append(placeId) }
        return try reviewTagsResult.get()
    }

    // MARK: 메뉴 (place-menus.md)

    var menusResult: Result<PlaceMenus, APIError> = .success(.none)
    private(set) var menusCalls: [Int] = []

    func menus(placeId: Int) async throws -> PlaceMenus {
        lock.withLock { menusCalls.append(placeId) }
        return try menusResult.get()
    }

    // MARK: 즐겨찾기 폴더 (place-bookmark-folders.md)

    var foldersResult: Result<[BookmarkFolder], APIError> = .success([])
    private(set) var folderListCalls = 0
    /// 만들기·고치기·지우기·넣기·빼기가 던질 오류
    var folderError: APIError?
    /// 넣기·빼기만 실패시킨다
    var setFolderPlaceError: APIError?
    private(set) var createdFolders: [(name: String, emoji: String, visibility: FolderVisibility)] = []
    private(set) var folderUpdates: [(id: Int, name: String, emoji: String, visibility: FolderVisibility)] = []
    private(set) var deletedFolders: [Int] = []
    var folderPlacesResult: Result<[PlaceSummary], APIError> = .success([])
    private(set) var folderPlaceCalls: [(folderId: Int, placeId: Int, included: Bool)] = []
    var folderIdsResult: Result<[Int], APIError> = .success([])

    func bookmarkFolders(token: String) async throws -> [BookmarkFolder] {
        lock.withLock { folderListCalls += 1 }
        return try foldersResult.get()
    }

    func createBookmarkFolder(name: String, emoji: String, visibility: FolderVisibility, token: String) async throws -> BookmarkFolder {
        lock.withLock { createdFolders.append((name, emoji, visibility)) }
        if let folderError { throw folderError }
        return BookmarkFolder(id: 100, name: name, emoji: emoji, visibility: visibility, placeCount: 0, categories: [])
    }

    func updateBookmarkFolder(id: Int, name: String, emoji: String, visibility: FolderVisibility, token: String) async throws {
        lock.withLock { folderUpdates.append((id, name, emoji, visibility)) }
        if let folderError { throw folderError }
    }

    func deleteBookmarkFolder(id: Int, token: String) async throws {
        lock.withLock { deletedFolders.append(id) }
        if let folderError { throw folderError }
    }

    func bookmarkFolderPlaces(folderId: Int, token: String) async throws -> [PlaceSummary] {
        try folderPlacesResult.get()
    }

    func setFolderPlace(folderId: Int, placeId: Int, included: Bool, token: String) async throws {
        lock.withLock { folderPlaceCalls.append((folderId, placeId, included)) }
        if let setFolderPlaceError { throw setFolderPlaceError }
        if let folderError { throw folderError }
    }

    /// 있으면 `folderIdsResult` 대신 쓴다 (늦게 오는 응답)
    var folderIdsHandler: (@Sendable () async throws -> [Int])?

    func bookmarkFolderIds(placeId: Int, token: String) async throws -> [Int] {
        if let h = folderIdsHandler { return try await h() }
        return try folderIdsResult.get()
    }

    // MARK: 공개 맛집 리스트 (place-public-lists.md)

    var listPageHandler: (@Sendable (PublicListSort, String?) async throws -> PublicListPage)?
    private(set) var listPageCalls: [(sort: PublicListSort, cursor: String?)] = []
    var listDetailHandler: (@Sendable (Int, String?) async throws -> PublicListDetail)?
    private(set) var listDetailTokens: [String?] = []
    var listLikeHandler: (@Sendable (Int, Bool) async throws -> ListLikeState)?
    private(set) var listLikeCalls: [(folderId: Int, liked: Bool, token: String)] = []
    var reportError: APIError?
    private(set) var reportCalls: [Int] = []
    var profileResult: Result<PublicProfile, APIError> = .failure(.network("x"))

    func publicLists(sort: PublicListSort, cursor: String?) async throws -> PublicListPage {
        lock.withLock { listPageCalls.append((sort, cursor)) }
        return try await listPageHandler?(sort, cursor) ?? PublicListPage(items: [], nextCursor: nil)
    }

    func publicList(folderId: Int, token: String?) async throws -> PublicListDetail {
        lock.withLock { listDetailTokens.append(token) }
        guard let h = listDetailHandler else { throw APIError.network("x") }
        return try await h(folderId, token)
    }

    func setListLike(folderId: Int, liked: Bool, token: String) async throws -> ListLikeState {
        lock.withLock { listLikeCalls.append((folderId, liked, token)) }
        return try await listLikeHandler?(folderId, liked)
            ?? ListLikeState(folderId: folderId, liked: liked, likeCount: liked ? 1 : 0)
    }

    func reportList(folderId: Int, token: String) async throws {
        lock.withLock { reportCalls.append(folderId) }
        if let reportError { throw reportError }
    }

    func publicProfile(userId: Int) async throws -> PublicProfile {
        try profileResult.get()
    }

    /// 종류 2개, 음식 5개, 먼저 보일 3개
    static let sampleFoodTypes = FoodTypes(
        featured: ["PORK", "SUSHI", "CAFE"],
        groups: [
            FoodTypeGroup(name: "한식", items: [FoodType(code: "PORK", name: "돼지고기"), FoodType(code: "STEW", name: "국/찌개")]),
            FoodTypeGroup(name: "일식·카페", items: [FoodType(code: "SUSHI", name: "초밥/사시미"),
                                                    FoodType(code: "CAFE", name: "카페"),
                                                    FoodType(code: "BAKERY", name: "빵/도넛")]),
        ]
    )
}

/// 수동 시계: `advance`로 시간을 진행시키면 기한이 지난 sleep이 깬다.
final class ManualClock: Clock, @unchecked Sendable {
    private struct Waiter { let id: Int; let deadline: Duration; let cont: CheckedContinuation<Void, Error> }
    private let lock = NSLock()
    private var now: Duration = .zero
    private var nextId = 0
    private var waiters: [Waiter] = []

    var pendingSleepers: Int { lock.withLock { waiters.count } }

    func sleep(for duration: Duration) async throws {
        let id = lock.withLock { () -> Int in nextId += 1; return nextId }
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
                let cancelled = lock.withLock { () -> Bool in
                    if Task.isCancelled { return true }
                    waiters.append(Waiter(id: id, deadline: now + duration, cont: cont))
                    return false
                }
                if cancelled { cont.resume(throwing: CancellationError()) }
            }
        } onCancel: {
            let w = lock.withLock { () -> Waiter? in
                guard let i = waiters.firstIndex(where: { $0.id == id }) else { return nil }
                return waiters.remove(at: i)
            }
            w?.cont.resume(throwing: CancellationError())
        }
    }

    func advance(by d: Duration) {
        let due = lock.withLock { () -> [Waiter] in
            now += d
            let due = waiters.filter { $0.deadline <= now }
            waiters.removeAll { $0.deadline <= now }
            return due
        }
        for w in due { w.cont.resume() }
    }
}

/// 조건이 참이 될 때까지 양보하며 기다린다 (시간 제한 있음).
@MainActor
func waitUntil(_ condition: () -> Bool) async {
    for _ in 0..<2000 {
        if condition() { return }
        try? await Task.sleep(for: .milliseconds(1))
    }
}

/// 로그인 창 대역: 받은 주소를 기록하고, 정해 둔 콜백 주소(또는 오류)를 돌려준다.
@MainActor
final class FakeWebAuth: WebAuthenticator {
    var result: Result<URL, Error>
    private(set) var calls: [(url: URL, scheme: String)] = []

    init(_ result: Result<URL, Error>) { self.result = result }

    func authenticate(url: URL, callbackScheme: String) async throws -> URL {
        calls.append((url, callbackScheme))
        return try result.get()
    }
}

final class FakeAreaStore: AreaStore, @unchecked Sendable {
    private let lock = NSLock()
    private var saved: RecommendArea?
    init(_ area: RecommendArea? = nil) { saved = area }
    func load() -> RecommendArea? { lock.withLock { saved } }
    func save(_ area: RecommendArea) { lock.withLock { saved = area } }
}

/// 첫 요청을 붙잡아 두고 취소를 관찰한다 (늦은 응답을 버리는지 볼 때)
final class CancelGate: @unchecked Sendable {
    private let lock = NSLock()
    private var cont: CheckedContinuation<Void, Never>?
    private(set) var firstCancelled = false
    func wait() async {
        await withTaskCancellationHandler {
            await withCheckedContinuation { c in lock.withLock { cont = c } }
        } onCancel: { lock.withLock { firstCancelled = true } }
    }
    func open() { lock.withLock { let c = cont; cont = nil; return c }?.resume() }
}
