import Foundation

/// 백엔드 호출 포트. 실패는 `APIError`로 던진다.
public protocol TastileAPI: Sendable {
    func recommend(bounds: Bounds, token: String?) async throws -> RecommendResult
    func login(email: String, password: String) async throws -> TokenPair
    func signup(email: String, password: String) async throws
    func createReview(placeId: Int, draft: ReviewDraft, token: String) async throws
}

/// 토큰 저장소 포트 (앱에서는 Keychain). `email`은 내 정보 표시용 (개발 토큰이면 nil).
public protocol TokenStore: Sendable {
    func accessToken() -> String?
    func refreshToken() -> String?
    func email() -> String?
    func save(access: String, refresh: String?, email: String?)
    func clear()
}

/// 디바운스용 시계 포트. 테스트는 수동 시계로 300ms 대기 없이 돈다. 취소되면 `CancellationError`.
public protocol Clock: Sendable {
    func sleep(for duration: Duration) async throws
}

public struct SystemClock: Clock {
    public init() {}
    public func sleep(for duration: Duration) async throws { try await Task.sleep(for: duration) }
}
