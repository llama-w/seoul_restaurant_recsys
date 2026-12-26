import Foundation

/// 백엔드 호출 포트. 실패는 `APIError`로 던진다.
public protocol TastileAPI: Sendable {
    /// `category`는 업종 코드 1개 (nil = 전체)
    func recommend(bounds: Bounds, category: String?, token: String?) async throws -> RecommendResult
    /// 주소·역·가게 검색 (로그인 불필요). `query`는 정규화된 2~50자
    func search(query: String) async throws -> [SearchItem]
    func login(email: String, password: String) async throws -> TokenPair
    func signup(email: String, password: String) async throws
    /// 카카오 로그인 창에서 열 주소 (API 기준 주소 + start)
    nonisolated func kakaoStartURL(challenge: String) -> URL
    func kakaoToken(code: String, verifier: String) async throws -> TokenPair
    /// Apple identityToken 과 해시 전 nonce 원문으로 로그인
    func appleToken(identityToken: String, nonce: String) async throws -> TokenPair
    /// 회원 탈퇴. Apple 유저는 방금 받은 `appleAuthorizationCode`를 넣는다 (그 밖에는 nil = 본문 없음)
    func deleteMe(appleAuthorizationCode: String?, token: String) async throws
    func createReview(placeId: Int, draft: ReviewDraft, token: String) async throws
    /// 가게의 선택 버튼 개수 (로그인 불필요, 많은 순)
    func reviewTags(placeId: Int) async throws -> [ReviewTagCount]
    /// 가게 메뉴 (로그인 불필요). 없으면 빈 목록
    func menus(placeId: Int) async throws -> PlaceMenus
    /// 리프레시 토큰으로 새 토큰 쌍 (rotation: 같은 리프레시 토큰은 한 번만 쓸 수 있다)
    func refresh(refreshToken: String) async throws -> TokenPair
    func me(token: String) async throws -> UserProfile
    func updateNickname(_ nickname: String, token: String) async throws -> UserProfile
    /// 음식 버튼 목록 (로그인 불필요)
    func foodTypes() async throws -> FoodTypes
    func preferences(token: String) async throws -> FoodPreferences
    /// 전체 교체. 저장하면 온보딩을 마친 것이다
    func savePreferences(likes: [String], dislikes: [String], token: String) async throws -> FoodPreferences
    /// 내 즐겨찾기 (최근 저장 순, 문 닫은 가게는 빠진다)
    func bookmarks(token: String) async throws -> [PlaceSummary]
    /// 내 일기 한 쪽 (간 날짜 최근순 20편). `placeId`가 있으면 그 가게만
    func myReviews(token: String, placeId: Int?, cursor: String?) async throws -> MyReviewPage
    /// 다녀온 가게 전부 (가게마다 최근 일기 1편과 방문 수, 최근 1000곳까지)
    func myVisitedPlaces(token: String) async throws -> [VisitedPlace]
    /// 내 일기 고치기 (바뀐 필드만)
    func updateReview(reviewId: Int, patch: DiaryPatch, token: String) async throws
    func deleteReview(reviewId: Int, token: String) async throws
    /// `saved`면 저장(PUT), 아니면 해제(DELETE). 둘 다 이미 그 상태여도 성공
    func setBookmark(placeId: Int, saved: Bool, token: String) async throws
    /// 내 폴더 (최근 수정 순)
    func bookmarkFolders(token: String) async throws -> [BookmarkFolder]
    func createBookmarkFolder(name: String, emoji: String, visibility: FolderVisibility, token: String) async throws -> BookmarkFolder
    func updateBookmarkFolder(id: Int, name: String, emoji: String, visibility: FolderVisibility, token: String) async throws
    /// 폴더를 지워도 가게 저장(하트)은 남는다
    func deleteBookmarkFolder(id: Int, token: String) async throws
    func bookmarkFolderPlaces(folderId: Int, token: String) async throws -> [PlaceSummary]
    /// `included`면 넣기(PUT, 저장도 된다), 아니면 빼기(DELETE)
    func setFolderPlace(folderId: Int, placeId: Int, included: Bool, token: String) async throws
    /// 이 가게가 들어 있는 내 폴더 id
    func bookmarkFolderIds(placeId: Int, token: String) async throws -> [Int]
    /// 공개 리스트 20개씩 (로그인 불필요). `cursor`는 앞 응답의 `nextCursor`
    func publicLists(sort: PublicListSort, cursor: String?) async throws -> PublicListPage
    /// 토큰이 있으면 `liked`·`mine`이 채워진다
    func publicList(folderId: Int, token: String?) async throws -> PublicListDetail
    /// `liked`면 좋아요(PUT), 아니면 취소(DELETE). 둘 다 이미 그 상태여도 성공
    func setListLike(folderId: Int, liked: Bool, token: String) async throws -> ListLikeState
    func reportList(folderId: Int, token: String) async throws
    func publicProfile(userId: Int) async throws -> PublicProfile
}

/// 토큰 저장소 포트 (앱에서는 Keychain). `email`은 내 정보 표시용 (개발 토큰·카카오·Apple이면 nil).
public protocol TokenStore: Sendable {
    func accessToken() -> String?
    func refreshToken() -> String?
    func email() -> String?
    /// 어떻게 로그인했는지 (내 정보 문구, 계정 삭제 때 Apple 재인증)
    func loginMethod() -> LoginMethod
    func save(access: String, refresh: String?, email: String?, method: LoginMethod)
    func clear()
}

extension TokenStore {
    public func save(access: String, refresh: String?, email: String?) {
        save(access: access, refresh: refresh, email: email, method: .email)
    }
}

/// Apple 로그인 창 포트 (앱에서는 AuthenticationServices). 사용자가 닫으면 nil.
public protocol AppleCredentialProvider {
    @MainActor func signIn(nonceHash: String) async throws -> AppleCredential?
}

/// 로그인 창 포트 (앱에서는 ASWebAuthenticationSession). 콜백 주소를 돌려주고, 사용자가 닫으면 `WebAuthCancelled`.
public protocol WebAuthenticator {
    @MainActor func authenticate(url: URL, callbackScheme: String) async throws -> URL
}

public struct WebAuthCancelled: Error, Equatable {
    public init() {}
}

/// 디바운스용 시계 포트. 테스트는 수동 시계로 300ms 대기 없이 돈다. 취소되면 `CancellationError`.
public protocol Clock: Sendable {
    func sleep(for duration: Duration) async throws
}

public struct SystemClock: Clock {
    public init() {}
    public func sleep(for duration: Duration) async throws { try await Task.sleep(for: duration) }
}

/// 고른 추천 동네를 기억한다 (front-list-first.md 2-2). 앱은 UserDefaults로 만든다.
public protocol AreaStore: Sendable {
    func load() -> RecommendArea?
    func save(_ area: RecommendArea)
}
