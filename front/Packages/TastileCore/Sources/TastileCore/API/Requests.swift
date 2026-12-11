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
        struct Body: Encodable { let rating: Int; let content: String? }
        var r = post(base, "/api/v1/places/\(placeId)/reviews", Body(rating: draft.rating, content: draft.content))
        authorize(&r, token)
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

    private struct Credentials: Encodable { let email: String; let password: String }
    private struct KakaoCode: Encodable { let code: String; let verifier: String }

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
