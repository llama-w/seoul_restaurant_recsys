import Foundation
import Testing
@testable import TastileCore

/// 로그인 자동 유지 (user-onboarding.md "로그인 자동 유지"): 401 GATEWAY_INVALID_TOKEN 이면 갱신을 한 번만 하고 다시 보낸다.
@MainActor
struct TokenRefreshTests {
    /// "old" 토큰은 만료, 갱신 뒤 "new" 토큰은 통한다
    @MainActor final class Rig {
        let api = FakeAPI()
        let store: FakeTokenStore
        let session: SessionModel
        init(refresh: String? = "r1", email: String? = "a@b.com", kakao: Bool = false) {
            store = FakeTokenStore(access: "old", refresh: refresh, email: email, kakao: kakao)
            session = SessionModel(api: api, tokens: store)
            api.refreshHandler = { _ in TokenPair(accessToken: "new", refreshToken: "r2") }
        }
    }

    /// 토큰이 "old" 면 만료, 그 밖에는 토큰을 그대로 돌려준다
    static func call(_ token: String?) async throws -> String {
        if token == "old" { throw APIError.authExpired }
        return token ?? "anonymous"
    }

    @Test func expiredTokenIsRefreshedAndTheOriginalRequestSucceeds() async throws {
        let rig = Rig()
        var sent: [String?] = []

        let result = try await rig.session.authorized { token in sent.append(token); return try await Self.call(token) }

        #expect(result == "new")
        #expect(sent == ["old", "new"])
        #expect(rig.api.refreshCalls == ["r1"])
        #expect(rig.store.accessToken() == "new" && rig.store.refreshToken() == "r2")
        #expect(rig.session.isLoggedIn && !rig.session.reloginRequired)
    }

    @Test func refreshKeepsEmailAndKakaoAndDoesNotBumpRevision() async throws {
        let rig = Rig(email: nil, kakao: true)
        let revision = rig.session.revision

        _ = try await rig.session.authorized { try await Self.call($0) }

        #expect(rig.store.isKakao())
        #expect(rig.session.displayName == SessionModel.kakaoAccountName)
        #expect(rig.session.revision == revision)
    }

    @Test func threeConcurrentRequestsRefreshOnlyOnce() async throws {
        let rig = Rig()
        let gate = Gate()
        rig.api.refreshHandler = { _ in
            await gate.wait() // 세 요청이 모두 401 을 받을 때까지 갱신을 붙잡아 둔다
            return TokenPair(accessToken: "new", refreshToken: "r2")
        }

        async let a = rig.session.authorized { try await Self.call($0) }
        async let b = rig.session.authorized { try await Self.call($0) }
        async let c = rig.session.authorized { try await Self.call($0) }
        await waitUntil { rig.api.refreshCalls.count == 1 }
        try? await Task.sleep(for: .milliseconds(20))
        await gate.open()
        let results = try await [a, b, c]

        #expect(results == ["new", "new", "new"])
        #expect(rig.api.refreshCalls == ["r1"])
    }

    @Test func requestThat401sAfterAnotherRefreshFinishedReusesTheNewToken() async throws {
        let rig = Rig()
        let slow = Gate()
        var slowSent: [String?] = []
        // 갱신 전에 "old" 로 보낸 느린 요청: 다른 요청의 갱신이 끝난 뒤에야 401 을 받는다
        let late = Task {
            try await rig.session.authorized { token in
                slowSent.append(token)
                if token == "old" { await slow.wait() }
                return try await Self.call(token)
            }
        }
        await waitUntil { slowSent.count == 1 }
        _ = try await rig.session.authorized { try await Self.call($0) }
        await slow.open()

        #expect(try await late.value == "new")
        #expect(slowSent == ["old", "new"])
        #expect(rig.api.refreshCalls == ["r1"])
    }

    @Test func refresh401LogsOutWithReloginBanner() async {
        let rig = Rig()
        rig.api.refreshHandler = { _ in throw APIError.client(errorCode: "AUTH_INVALID_REFRESH_TOKEN", message: "x") }

        await #expect(throws: APIError.authExpired) {
            try await rig.session.authorized { try await Self.call($0) }
        }

        #expect(!rig.session.isLoggedIn)
        #expect(rig.session.reloginRequired)
        #expect(rig.store.accessToken() == nil && rig.store.refreshToken() == nil)
    }

    @Test(arguments: [APIError.network("offline"), APIError.upstream(message: "502")])
    func refreshNetworkOr5xxErrorKeepsTokens(error: APIError) async {
        let rig = Rig()
        rig.api.refreshHandler = { _ in throw error }

        await #expect(throws: error) {
            try await rig.session.authorized { try await Self.call($0) }
        }

        #expect(rig.session.isLoggedIn && !rig.session.reloginRequired)
        #expect(rig.store.accessToken() == "old" && rig.store.refreshToken() == "r1")
    }

    @Test func logoutDuringRefreshDiscardsTheRefreshedTokens() async {
        let rig = Rig()
        let gate = Gate()
        rig.api.refreshHandler = { _ in
            await gate.wait()
            return TokenPair(accessToken: "new", refreshToken: "r2")
        }

        let request = Task { try await rig.session.authorized { try await Self.call($0) } }
        await waitUntil { rig.api.refreshCalls.count == 1 }
        rig.session.logout()
        await gate.open()
        let result = await request.result

        #expect(throws: CancellationError.self) { try result.get() }
        #expect(!rig.session.isLoggedIn)
        #expect(rig.store.accessToken() == nil && rig.store.refreshToken() == nil)
    }

    @Test func retriedRequestThatIs401AgainIsNotRepeated() async {
        let rig = Rig()
        var calls = 0

        await #expect(throws: APIError.authExpired) {
            try await rig.session.authorized { _ in calls += 1; throw APIError.authExpired }
        }

        #expect(calls == 2)
        #expect(rig.api.refreshCalls.count == 1)
        #expect(!rig.session.isLoggedIn)
    }

    @Test func pastedTokenWithoutRefreshTokenLogsOutAsBefore() async {
        let rig = Rig(refresh: nil, email: nil)

        await #expect(throws: APIError.authExpired) {
            try await rig.session.authorized { try await Self.call($0) }
        }

        #expect(rig.api.refreshCalls.isEmpty)
        #expect(!rig.session.isLoggedIn && rig.session.reloginRequired)
    }

    @Test func otherErrorsAreNotRefreshed() async {
        let rig = Rig()

        await #expect(throws: APIError.network("x")) {
            try await rig.session.authorized { _ in throw APIError.network("x") }
        }

        #expect(rig.api.refreshCalls.isEmpty)
    }
}

/// 열릴 때까지 기다리게 하는 문 (갱신을 잠시 붙잡아 두는 데 쓴다).
actor Gate {
    private var isOpen = false
    private var waiters: [CheckedContinuation<Void, Never>] = []

    func wait() async {
        if isOpen { return }
        await withCheckedContinuation { waiters.append($0) }
    }

    func open() {
        isOpen = true
        waiters.forEach { $0.resume() }
        waiters.removeAll()
    }
}
