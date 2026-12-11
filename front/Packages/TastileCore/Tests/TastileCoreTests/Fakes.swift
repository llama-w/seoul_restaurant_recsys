import Foundation
@testable import TastileCore

final class FakeTokenStore: TokenStore, @unchecked Sendable {
    private let lock = NSLock()
    private var access: String?
    private var refresh: String?
    private var mail: String?
    private var kakao = false

    init(access: String? = nil, refresh: String? = nil, email: String? = nil, kakao: Bool = false) {
        self.access = access
        self.refresh = refresh
        self.mail = email
        self.kakao = kakao
    }

    func accessToken() -> String? { lock.withLock { access } }
    func refreshToken() -> String? { lock.withLock { refresh } }
    func email() -> String? { lock.withLock { mail } }
    func isKakao() -> Bool { lock.withLock { kakao } }
    func save(access: String, refresh: String?, email: String?, kakao: Bool) {
        lock.withLock { self.access = access; self.refresh = refresh; self.mail = email; self.kakao = kakao }
    }
    func clear() { lock.withLock { access = nil; refresh = nil; mail = nil; kakao = false } }
}

/// 호출을 기록하고, 결과는 테스트가 정한다.
final class FakeAPI: TastileAPI, @unchecked Sendable {
    private let lock = NSLock()
    var loginResult: Result<TokenPair, APIError> = .success(TokenPair(accessToken: "a", refreshToken: "r"))
    var signupResult: Result<Void, APIError> = .success(())
    var kakaoTokenResult: Result<TokenPair, APIError> = .success(TokenPair(accessToken: "ka", refreshToken: "kr"))
    private(set) var kakaoTokenCalls: [(code: String, verifier: String)] = []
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
        try reviewResult.get()
    }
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
