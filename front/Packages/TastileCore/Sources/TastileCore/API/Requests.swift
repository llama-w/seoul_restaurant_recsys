import Foundation

/// 요청 만들기 (순수). 네트워크는 `APIClient`가 한다.
public enum Requests {
    public static func recommend(base: URL, bounds: Bounds, limit: Int = 20, category: String? = nil,
                                 token: String?) -> URLRequest {
        // bbox의 쉼표는 그대로 둔다 (퍼센트 인코딩하지 않는다). 업종 코드는 영문 대문자라 인코딩이 필요 없다
        var url = "\(base.absoluteString)/api/v1/places/recommend?bbox=\(bboxString(bounds))&limit=\(limit)"
        if let category { url += "&category=\(category)" }
        var r = URLRequest(url: URL(string: url)!)
        r.httpMethod = "GET"
        authorize(&r, token)
        return r
    }

    /// 검색어는 퍼센트 인코딩한다. `+`도 인코딩한다 (서버가 공백으로 읽지 않게).
    public static func search(base: URL, query: String) -> URLRequest {
        var c = URLComponents(string: base.absoluteString + "/api/v1/places/search")!
        c.queryItems = [URLQueryItem(name: "q", value: query)]
        c.percentEncodedQuery = c.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        var r = URLRequest(url: c.url!)
        r.httpMethod = "GET"
        return r
    }

    public static func createReview(base: URL, placeId: Int, draft: ReviewDraft, token: String) -> URLRequest {
        struct Body: Encodable { let rating: Int; let content: String?; let tags: [String]; let visitedOn: String? }
        let body = Body(rating: draft.rating, content: draft.content, tags: draft.tags.map(\.rawValue), visitedOn: draft.visitedOn)
        var r = post(base, "/api/v1/places/\(placeId)/reviews", body)
        authorize(&r, token)
        return r
    }

    /// 가게의 선택 버튼 개수 (로그인 불필요)
    public static func reviewTags(base: URL, placeId: Int) -> URLRequest {
        var r = URLRequest(url: URL(string: base.absoluteString + "/api/v1/places/\(placeId)/review-tags")!)
        r.httpMethod = "GET"
        return r
    }

    /// 가게 상세와 메뉴 (로그인 불필요)
    public static func place(base: URL, placeId: Int) -> URLRequest {
        var r = URLRequest(url: URL(string: base.absoluteString + "/api/v1/places/\(placeId)")!)
        r.httpMethod = "GET"
        return r
    }

    public static func login(base: URL, email: String, password: String) -> URLRequest {
        post(base, "/api/v1/auth/login", Credentials(email: email, password: password))
    }

    public static func signup(base: URL, email: String, password: String) -> URLRequest {
        post(base, "/api/v1/auth/signup", Credentials(email: email, password: password))
    }

    public static func kakaoToken(base: URL, code: String, verifier: String) -> URLRequest {
        post(base, "/api/v1/auth/kakao/token", KakaoCode(code: code, verifier: verifier))
    }

    public static func appleToken(base: URL, identityToken: String, nonce: String) -> URLRequest {
        post(base, "/api/v1/auth/apple/token", AppleToken(identityToken: identityToken, nonce: nonce))
    }

    /// Apple 유저만 본문 `{"appleAuthorizationCode"}`, 그 밖에는 본문 없음
    public static func deleteMe(base: URL, appleAuthorizationCode: String?, token: String) -> URLRequest {
        var r: URLRequest
        if let code = appleAuthorizationCode {
            r = post(base, "/api/v1/auth/me", AppleDeleteBody(appleAuthorizationCode: code))
        } else {
            r = URLRequest(url: URL(string: base.absoluteString + "/api/v1/auth/me")!)
        }
        r.httpMethod = "DELETE"
        authorize(&r, token)
        return r
    }

    public static func refresh(base: URL, refreshToken: String) -> URLRequest {
        post(base, "/api/v1/auth/refresh", RefreshBody(refreshToken: refreshToken))
    }

    public static func me(base: URL, token: String) -> URLRequest {
        var r = URLRequest(url: URL(string: base.absoluteString + "/api/v1/auth/me")!)
        r.httpMethod = "GET"
        authorize(&r, token)
        return r
    }

    public static func updateNickname(base: URL, nickname: String, token: String) -> URLRequest {
        var r = post(base, "/api/v1/auth/me", NicknameBody(nickname: nickname))
        r.httpMethod = "PATCH"
        authorize(&r, token)
        return r
    }

    public static func foodTypes(base: URL) -> URLRequest {
        var r = URLRequest(url: URL(string: base.absoluteString + "/api/v1/places/food-types")!)
        r.httpMethod = "GET"
        return r
    }

    public static func preferences(base: URL, token: String) -> URLRequest {
        var r = URLRequest(url: URL(string: base.absoluteString + "/api/v1/places/preferences")!)
        r.httpMethod = "GET"
        authorize(&r, token)
        return r
    }

    public static func savePreferences(base: URL, likes: [String], dislikes: [String], token: String) -> URLRequest {
        var r = post(base, "/api/v1/places/preferences", PreferencesBody(likes: likes, dislikes: dislikes))
        r.httpMethod = "PUT"
        authorize(&r, token)
        return r
    }

    public static func bookmarks(base: URL, token: String) -> URLRequest {
        var r = URLRequest(url: URL(string: base.absoluteString + "/api/v1/places/bookmarks")!)
        r.httpMethod = "GET"
        authorize(&r, token)
        return r
    }

    /// 내 일기 한 쪽. `placeId`가 있으면 그 가게의 일기만 (front-visit-diary.md 6절)
    public static func myReviews(base: URL, token: String, placeId: Int?, cursor: String?) -> URLRequest {
        var c = URLComponents(string: base.absoluteString + "/api/v1/places/reviews/mine")!
        var query: [URLQueryItem] = []
        if let placeId { query.append(URLQueryItem(name: "placeId", value: String(placeId))) }
        if let cursor { query.append(URLQueryItem(name: "cursor", value: cursor)) }
        if !query.isEmpty { c.queryItems = query }
        var r = URLRequest(url: c.url!)
        r.httpMethod = "GET"
        authorize(&r, token)
        return r
    }

    /// 다녀온 가게 전부와 가게마다 최근 일기 1편
    public static func myVisitedPlaces(base: URL, token: String) -> URLRequest {
        bare(base, "/api/v1/places/reviews/mine/places", "GET", token)
    }

    /// 바뀐 필드만 보낸다
    public static func updateReview(base: URL, reviewId: Int, patch: DiaryPatch, token: String) -> URLRequest {
        var r = post(base, "/api/v1/places/reviews/\(reviewId)", patch)
        r.httpMethod = "PATCH"
        authorize(&r, token)
        return r
    }

    public static func deleteReview(base: URL, reviewId: Int, token: String) -> URLRequest {
        bare(base, "/api/v1/places/reviews/\(reviewId)", "DELETE", token)
    }

    /// 본문 없음. 저장은 PUT, 해제는 DELETE
    public static func setBookmark(base: URL, placeId: Int, saved: Bool, token: String) -> URLRequest {
        var r = URLRequest(url: URL(string: base.absoluteString + "/api/v1/places/\(placeId)/bookmark")!)
        r.httpMethod = saved ? "PUT" : "DELETE"
        authorize(&r, token)
        return r
    }

    private static let folders = "/api/v1/places/bookmark-folders"

    public static func bookmarkFolders(base: URL, token: String) -> URLRequest {
        bare(base, folders, "GET", token)
    }

    public static func createBookmarkFolder(base: URL, name: String, emoji: String, visibility: FolderVisibility,
                                            token: String) -> URLRequest {
        var r = post(base, folders, FolderBody(name: name, emoji: emoji, visibility: visibility.rawValue))
        authorize(&r, token)
        return r
    }

    public static func updateBookmarkFolder(base: URL, id: Int, name: String, emoji: String, visibility: FolderVisibility,
                                            token: String) -> URLRequest {
        var r = createBookmarkFolder(base: base, name: name, emoji: emoji, visibility: visibility, token: token)
        r.url = URL(string: base.absoluteString + "\(folders)/\(id)")
        r.httpMethod = "PATCH"
        return r
    }

    public static func deleteBookmarkFolder(base: URL, id: Int, token: String) -> URLRequest {
        bare(base, "\(folders)/\(id)", "DELETE", token)
    }

    public static func bookmarkFolderPlaces(base: URL, folderId: Int, token: String) -> URLRequest {
        bare(base, "\(folders)/\(folderId)/places", "GET", token)
    }

    public static func setFolderPlace(base: URL, folderId: Int, placeId: Int, included: Bool, token: String) -> URLRequest {
        bare(base, "\(folders)/\(folderId)/places/\(placeId)", included ? "PUT" : "DELETE", token)
    }

    public static func bookmarkFolderIds(base: URL, placeId: Int, token: String) -> URLRequest {
        bare(base, "/api/v1/places/\(placeId)/bookmark-folders", "GET", token)
    }

    private static let publicListsPath = "/api/v1/places/public-lists"

    public static func publicLists(base: URL, sort: PublicListSort, cursor: String?) -> URLRequest {
        var c = URLComponents(string: base.absoluteString + publicListsPath)!
        c.queryItems = [URLQueryItem(name: "sort", value: sort.rawValue)]
            + (cursor.map { [URLQueryItem(name: "cursor", value: $0)] } ?? [])
        return URLRequest(url: c.url!)
    }

    public static func publicList(base: URL, folderId: Int, token: String?) -> URLRequest {
        var r = URLRequest(url: URL(string: base.absoluteString + "\(publicListsPath)/\(folderId)")!)
        authorize(&r, token)
        return r
    }

    public static func setListLike(base: URL, folderId: Int, liked: Bool, token: String) -> URLRequest {
        bare(base, "\(publicListsPath)/\(folderId)/like", liked ? "PUT" : "DELETE", token)
    }

    public static func reportList(base: URL, folderId: Int, token: String) -> URLRequest {
        bare(base, "\(publicListsPath)/\(folderId)/report", "POST", token)
    }

    public static func publicProfile(base: URL, userId: Int) -> URLRequest {
        URLRequest(url: URL(string: base.absoluteString + "/api/v1/places/profiles/\(userId)")!)
    }

    /// 본문 없는 인증 요청
    private static func bare(_ base: URL, _ path: String, _ method: String, _ token: String) -> URLRequest {
        var r = URLRequest(url: URL(string: base.absoluteString + path)!)
        r.httpMethod = method
        authorize(&r, token)
        return r
    }

    private struct FolderBody: Encodable { let name: String; let emoji: String; let visibility: String }
    private struct RefreshBody: Encodable { let refreshToken: String }
    private struct NicknameBody: Encodable { let nickname: String }
    private struct PreferencesBody: Encodable { let likes: [String]; let dislikes: [String] }
    private struct Credentials: Encodable { let email: String; let password: String }
    private struct KakaoCode: Encodable { let code: String; let verifier: String }
    private struct AppleToken: Encodable { let identityToken: String; let nonce: String }
    private struct AppleDeleteBody: Encodable { let appleAuthorizationCode: String }

    private static func post<B: Encodable>(_ base: URL, _ path: String, _ body: B) -> URLRequest {
        var r = URLRequest(url: URL(string: base.absoluteString + path)!)
        r.httpMethod = "POST"
        r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        r.httpBody = try? JSONEncoder().encode(body)
        return r
    }

    private static func authorize(_ r: inout URLRequest, _ token: String?) {
        if let token { r.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
    }
}
