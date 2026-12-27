import Foundation
import Observation

/// 로그인 상태. 토큰은 `TokenStore`(앱에서는 Keychain)에만 둔다.
/// 액세스 토큰이 만료되면 `authorized`가 리프레시 토큰으로 한 번만 갱신한다 (user-onboarding.md, front-ios-mvp Q6 대체).
@MainActor @Observable
public final class SessionModel {
    public static let pastedTokenName = "붙여넣은 토큰"
    public static let kakaoAccountName = "카카오 계정으로 로그인됨"
    public static let appleAccountName = "Apple 계정으로 로그인됨"
    public static let appleFailureMessage = "Apple 로그인에 실패했어요. 다시 시도해 주세요"
    public static let deletedNotice = "계정을 삭제했어요"
    public static let deletionFailedMessage = "계정을 삭제하지 못했어요. 다시 시도해 주세요"

    public private(set) var isLoggedIn: Bool
    public private(set) var displayName: String?
    /// 어떻게 로그인했는지 (로그아웃이면 `.email`)
    public private(set) var loginMethod: LoginMethod = .email
    /// 카카오로 로그인했으면 true (내 정보는 이메일 대신 `kakaoAccountName`)
    public var isKakao: Bool { isLoggedIn && loginMethod == .kakao }
    /// 토큰 만료로 로그아웃된 뒤 "다시 로그인해 주세요" 배너
    public private(set) var reloginRequired = false
    /// 계정을 지운 뒤 맛집 리스트 탭에 한 번 띄울 문구 (`deletedNotice`)
    public private(set) var notice: String?
    /// 입력 칸 아래에 보일 고정 한국어 문구
    public private(set) var message: String?
    /// 토큰이 바뀔 때마다(로그인·붙여넣기·로그아웃·만료) 오른다. 지도는 이 값이 바뀌면 다시 불러온다.
    public private(set) var revision = 0

    private let api: TastileAPI
    private let tokens: TokenStore
    private let webAuth: WebAuthenticator?
    private let apple: AppleCredentialProvider?
    /// 진행 중인 갱신 (동시 요청이 여럿이어도 하나만). 끝나면 nil
    private var refreshTask: Task<Result<String, Error>, Never>?

    public init(api: TastileAPI, tokens: TokenStore, webAuth: WebAuthenticator? = nil, apple: AppleCredentialProvider? = nil) {
        self.api = api
        self.tokens = tokens
        self.webAuth = webAuth
        self.apple = apple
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
            loggedIn(pair, method: .kakao)
            return true
        } catch {
            message = KakaoLogin.failureMessage
            return false
        }
    }

    /// Apple 로그인: 새 nonce → Apple 창(해시) → 서버(원문). 창을 닫으면 조용히 false
    @discardableResult
    public func loginWithApple() async -> Bool {
        message = nil
        let nonce = AppleNonce.make()
        let credential: AppleCredential
        do {
            guard let apple else { throw APIError.network("Apple 로그인 창 없음") }
            guard let got = try await apple.signIn(nonceHash: AppleNonce.sha256Hex(nonce)) else { return false }
            credential = got
        } catch {
            message = Self.appleFailureMessage
            return false
        }
        do {
            loggedIn(try await api.appleToken(identityToken: credential.identityToken, nonce: nonce), method: .apple)
            return true
        } catch {
            message = Self.appleFailureMessage
            return false
        }
    }

    /// 계정 삭제. Apple 유저는 Apple 창을 다시 띄워 받은 code를 함께 보낸다 (Apple 토큰 취소).
    /// 성공하면 로그아웃, 실패하면 토큰을 그대로 둔다
    public func deleteAccount() async -> AccountDeletionResult {
        var code: String?
        if loginMethod == .apple {
            do {
                guard let apple else { return .failed }
                guard let credential = try await apple.signIn(nonceHash: AppleNonce.sha256Hex(AppleNonce.make())) else { return .cancelled }
                code = credential.authorizationCode
            } catch {
                return .failed
            }
        }
        do {
            try await authorized { token in
                guard let token else { throw APIError.authExpired }
                try await self.api.deleteMe(appleAuthorizationCode: code, token: token)
            }
        } catch {
            return .failed
        }
        logout()
        notice = Self.deletedNotice
        return .deleted
    }

    private func loggedIn(_ pair: TokenPair, method: LoginMethod) {
        tokens.save(access: pair.accessToken, refresh: pair.refreshToken, email: nil, method: method)
        reloginRequired = false
        isLoggedIn = true
        refreshDisplayName()
        revision += 1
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
        loginMethod = .email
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
            tokens.save(access: pair.accessToken, refresh: pair.refreshToken, email: tokens.email(), method: tokens.loginMethod())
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

    public func clearNotice() { notice = nil }

    private func refreshDisplayName() {
        loginMethod = isLoggedIn ? tokens.loginMethod() : .email
        switch (isLoggedIn, loginMethod) {
        case (false, _): displayName = nil
        case (true, .kakao): displayName = Self.kakaoAccountName
        case (true, .apple): displayName = Self.appleAccountName
        case (true, .email): displayName = tokens.email() ?? Self.pastedTokenName
        }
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
