import Foundation
import Observation

/// 로그인 상태. 토큰은 `TokenStore`(앱에서는 Keychain)에만 둔다.
/// 액세스 토큰이 만료되면 `authorized`가 리프레시 토큰으로 한 번만 갱신한다 (user-onboarding.md, front-ios-mvp Q6 대체).
@MainActor @Observable
public final class SessionModel {
    public static let pastedTokenName = "붙여넣은 토큰"
    public static let kakaoAccountName = "카카오 계정으로 로그인됨"

    public private(set) var isLoggedIn: Bool
    public private(set) var displayName: String?
    /// 카카오로 로그인했으면 true (내 정보는 이메일 대신 `kakaoAccountName`)
    public private(set) var isKakao = false
    /// 토큰 만료로 로그아웃된 뒤 "다시 로그인해 주세요" 배너
    public private(set) var reloginRequired = false
    /// 입력 칸 아래에 보일 고정 한국어 문구
    public private(set) var message: String?
    /// 토큰이 바뀔 때마다(로그인·붙여넣기·로그아웃·만료) 오른다. 지도는 이 값이 바뀌면 다시 불러온다.
    public private(set) var revision = 0

    private let api: TastileAPI
    private let tokens: TokenStore
    private let webAuth: WebAuthenticator?
    /// 진행 중인 갱신 (동시 요청이 여럿이어도 하나만). 끝나면 nil
    private var refreshTask: Task<Result<String, Error>, Never>?

    public init(api: TastileAPI, tokens: TokenStore, webAuth: WebAuthenticator? = nil) {
        self.api = api
        self.tokens = tokens
        self.webAuth = webAuth
        self.isLoggedIn = tokens.accessToken() != nil
        self.displayName = nil
        refreshDisplayName()
    }

    /// 요청에 붙일 액세스 토큰 (없으면 비로그인)
    public var accessToken: String? { tokens.accessToken() }

    /// 로그인·가입 버튼 활성 조건: 이메일(앞뒤 공백 제외)과 비밀번호가 비어 있지 않다.
    public static func canSubmit(email: String, password: String) -> Bool {
        !email.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !password.isEmpty
    }

    @discardableResult
    public func login(email rawEmail: String, password: String) async -> Bool {
        message = nil
        let email = rawEmail.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            let pair = try await api.login(email: email, password: password)
            tokens.save(access: pair.accessToken, refresh: pair.refreshToken, email: email)
            reloginRequired = false
            isLoggedIn = true
            refreshDisplayName()
            revision += 1
            return true
        } catch {
            message = Self.message(for: error)
            return false
        }
    }

    /// 가입 201 -> 같은 자격으로 로그인.
    @discardableResult
    public func signUp(email rawEmail: String, password: String) async -> Bool {
        message = nil
        let email = rawEmail.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            try await api.signup(email: email, password: password)
        } catch {
            message = Self.message(for: error)
            return false
        }
        return await login(email: email, password: password)
    }

    /// 카카오 로그인: 로그인 창 → loginCode → verifier 와 함께 토큰 교환.
    /// 창을 닫거나 카카오에서 취소하면 조용히 false, 그 밖의 실패는 `KakaoLogin.failureMessage`.
    @discardableResult
    public func loginWithKakao() async -> Bool {
        message = nil
        let verifier = PKCE.makeVerifier()
        let callback: URL
        do {
            guard let webAuth else { throw APIError.network("로그인 창 없음") }
            let start = api.kakaoStartURL(challenge: PKCE.challenge(for: verifier))
            callback = try await webAuth.authenticate(url: start, callbackScheme: KakaoLogin.callbackScheme)
        } catch is WebAuthCancelled {
            return false
        } catch {
            message = KakaoLogin.failureMessage
            return false
        }
        switch KakaoLogin.parseCallback(callback) {
        case .cancelled:
            return false
        case .failed:
            message = KakaoLogin.failureMessage
            return false
        case .code(let code):
            return await exchangeKakao(code: code, verifier: verifier)
        }
    }

    private func exchangeKakao(code: String, verifier: String) async -> Bool {
        do {
            let pair = try await api.kakaoToken(code: code, verifier: verifier)
            tokens.save(access: pair.accessToken, refresh: pair.refreshToken, email: nil, kakao: true)
            reloginRequired = false
            isLoggedIn = true
            refreshDisplayName()
            revision += 1
            return true
        } catch {
            message = KakaoLogin.failureMessage
            return false
        }
    }

    /// 개발 토큰(디버그 빌드): 액세스 토큰만 저장, 리프레시 없음.
    public func pasteDevToken(_ token: String) {
        let trimmed = token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        tokens.save(access: trimmed, refresh: nil, email: nil)
        reloginRequired = false
        isLoggedIn = true
        refreshDisplayName()
        revision += 1
    }

    public func logout() {
        tokens.clear()
        isLoggedIn = false
        displayName = nil
        isKakao = false
        revision += 1
    }

    /// 아무 요청이 `401 GATEWAY_INVALID_TOKEN`을 받았을 때: 토큰을 지우고 배너를 켠다.
    public func expire() {
        logout()
        reloginRequired = true
    }

    /// 로그인 토큰으로 `call`을 부른다. `401 GATEWAY_INVALID_TOKEN`(`authExpired`)이면 리프레시 토큰으로 한 번만 갱신하고
    /// (동시 요청이 여럿이어도 갱신은 한 번) 새 토큰으로 한 번 다시 보낸다.
    /// - 갱신이 거절되거나(4xx) 리프레시 토큰이 없거나 다시 보낸 요청도 401이면: 로그아웃 + 배너, `authExpired`를 던진다
    /// - 갱신이 네트워크·5xx 오류면: 토큰을 지우지 않고 그 오류를 던진다
    /// - 갱신 중 로그아웃하면: 갱신 결과를 버리고 `CancellationError`
    public func authorized<T>(_ call: (String?) async throws -> T) async throws -> T {
        let token = tokens.accessToken()
        do {
            return try await call(token)
        } catch APIError.authExpired {
            guard let token else { throw APIError.authExpired }
            let fresh = try await freshToken(replacing: token)
            do {
                return try await call(fresh)
            } catch APIError.authExpired {
                if tokens.accessToken() == fresh { expire() }
                throw APIError.authExpired
            }
        }
    }

    private func freshToken(replacing used: String) async throws -> String {
        if let refreshTask { return try await refreshTask.value.get() }
        guard let current = tokens.accessToken() else { throw APIError.authExpired } // 이미 로그아웃됨
        if current != used { return current } // 다른 요청이 이미 갱신했다
        guard let refresh = tokens.refreshToken() else {
            expire()
            throw APIError.authExpired
        }
        let task = Task { await self.performRefresh(refresh, revision: revision) }
        refreshTask = task
        return try await task.value.get()
    }

    private func performRefresh(_ refresh: String, revision started: Int) async -> Result<String, Error> {
        defer { refreshTask = nil }
        do {
            let pair = try await api.refresh(refreshToken: refresh)
            guard revision == started else { return .failure(CancellationError()) }
            tokens.save(access: pair.accessToken, refresh: pair.refreshToken, email: tokens.email(), kakao: tokens.isKakao())
            return .success(pair.accessToken)
        } catch APIError.client {
            guard revision == started else { return .failure(CancellationError()) }
            expire()
            return .failure(APIError.authExpired)
        } catch {
            return .failure(error)
        }
    }

    public func dismissReloginBanner() { reloginRequired = false }

    public func clearMessage() { message = nil }

    private func refreshDisplayName() {
        isKakao = isLoggedIn && tokens.isKakao()
        displayName = !isLoggedIn ? nil : isKakao ? Self.kakaoAccountName : (tokens.email() ?? Self.pastedTokenName)
    }

    private static func message(for error: Error) -> String {
        guard case .client(let code, _)? = error as? APIError else { return "잠시 후 다시 시도해 주세요" }
        switch code {
        case "AUTH_EMAIL_TAKEN": return "이미 가입된 이메일이에요"
        case "AUTH_INVALID_EMAIL": return "이메일 형식을 확인해 주세요"
        case "AUTH_INVALID_PASSWORD": return "비밀번호는 8자 이상 128자 이하로 입력해 주세요"
        case "AUTH_INVALID_CREDENTIALS": return "이메일 또는 비밀번호가 맞지 않아요"
        default: return "잠시 후 다시 시도해 주세요"
        }
    }
}
