import Foundation
@testable import TastileCore

final class FakeTokenStore: TokenStore, @unchecked Sendable {
    private let lock = NSLock()
    private var access: String?
    private var refresh: String?
    private var mail: String?

    init(access: String? = nil, refresh: String? = nil, email: String? = nil) {
        self.access = access
        self.refresh = refresh
        self.mail = email
    }

    func accessToken() -> String? { lock.withLock { access } }
    func refreshToken() -> String? { lock.withLock { refresh } }
    func email() -> String? { lock.withLock { mail } }
    func save(access: String, refresh: String?, email: String?) {
        lock.withLock { self.access = access; self.refresh = refresh; self.mail = email }
    }
    func clear() { lock.withLock { access = nil; refresh = nil; mail = nil } }
}

/// 호출을 기록하고, 결과는 테스트가 정한다.
final class FakeAPI: TastileAPI, @unchecked Sendable {
    private let lock = NSLock()
    var loginResult: Result<TokenPair, APIError> = .success(TokenPair(accessToken: "a", refreshToken: "r"))
    var signupResult: Result<Void, APIError> = .success(())
    var reviewResult: Result<Void, APIError> = .success(())
    private(set) var loginCalls: [(String, String)] = []
    private(set) var signupCalls: [(String, String)] = []
    private(set) var reviewCalls: [(Int, ReviewDraft, String)] = []

    func recommend(bounds: Bounds, token: String?) async throws -> RecommendResult {
        RecommendResult(strategy: .popularity, items: [])
    }

    func login(email: String, password: String) async throws -> TokenPair {
        lock.withLock { loginCalls.append((email, password)) }
        return try loginResult.get()
    }

    func signup(email: String, password: String) async throws {
        lock.withLock { signupCalls.append((email, password)) }
        try signupResult.get()
    }

    func createReview(placeId: Int, draft: ReviewDraft, token: String) async throws {
        lock.withLock { reviewCalls.append((placeId, draft, token)) }
        try reviewResult.get()
    }
}
