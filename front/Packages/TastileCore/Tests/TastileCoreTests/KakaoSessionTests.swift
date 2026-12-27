import Foundation
import Testing
@testable import TastileCore

@MainActor
struct KakaoSessionTests {
    static let success = URL(string: "tastile://auth/kakao?code=login-code-1")!

    private func make(_ result: Result<URL, Error> = .success(success), api: FakeAPI = FakeAPI(), store: FakeTokenStore = FakeTokenStore())
        -> (SessionModel, FakeWebAuth, FakeAPI, FakeTokenStore) {
        let web = FakeWebAuth(result)
        return (SessionModel(api: api, tokens: store, webAuth: web), web, api, store)
    }

    @Test func successExchangesCodeWithTheSameVerifierAndLogsIn() async throws {
        let (session, web, api, store) = make()
        let before = session.revision

        let ok = await session.loginWithKakao()

        #expect(ok)
        let call = try #require(web.calls.first)
        #expect(call.scheme == "tastile")
        let challenge = try #require(URLComponents(url: call.url, resolvingAgainstBaseURL: false)?
            .queryItems?.first { $0.name == "challenge" }?.value)
        #expect(call.url.absoluteString.hasPrefix("http://gw.test/api/v1/auth/kakao/start?"))
        let exchanged = try #require(api.kakaoTokenCalls.first)
        #expect(exchanged.code == "login-code-1")
        #expect(PKCE.challenge(for: exchanged.verifier) == challenge)
        #expect(store.accessToken() == "ka" && store.refreshToken() == "kr")
        #expect(store.email() == nil && store.loginMethod() == .kakao)
        #expect(session.isLoggedIn)
        #expect(session.displayName == "카카오 계정으로 로그인됨")
        #expect(session.message == nil)
        #expect(session.revision == before + 1) // 지도가 추천을 다시 부른다
    }

    @Test func eachLoginUsesANewVerifier() async {
        let (session, _, api, _) = make()
        await session.loginWithKakao()
        await session.loginWithKakao()
        #expect(api.kakaoTokenCalls.count == 2)
        #expect(api.kakaoTokenCalls[0].verifier != api.kakaoTokenCalls[1].verifier)
    }

    @Test func userClosingTheWindowIsSilent() async {
        let (session, _, api, store) = make(.failure(WebAuthCancelled()))
        let ok = await session.loginWithKakao()
        #expect(!ok)
        #expect(session.message == nil)
        #expect(!session.isLoggedIn && store.accessToken() == nil)
        #expect(api.kakaoTokenCalls.isEmpty)
    }

    @Test func kakaoConsentCancelIsSilent() async {
        let (session, _, api, _) = make(.success(URL(string: "tastile://auth/kakao?error=AUTH_KAKAO_CANCELLED")!))
        #expect(!(await session.loginWithKakao()))
        #expect(session.message == nil)
        #expect(api.kakaoTokenCalls.isEmpty)
    }

    @Test(arguments: ["tastile://auth/kakao?error=AUTH_KAKAO_FAILED", "tastile://auth/kakao"])
    func failedCallbackShowsMessage(raw: String) async {
        let (session, _, api, _) = make(.success(URL(string: raw)!))
        #expect(!(await session.loginWithKakao()))
        #expect(session.message == "카카오 로그인에 실패했어요. 다시 시도해 주세요")
        #expect(api.kakaoTokenCalls.isEmpty)
        #expect(!session.isLoggedIn)
    }

    @Test func windowErrorShowsMessage() async {
        let (session, _, _, _) = make(.failure(URLError(.notConnectedToInternet)))
        #expect(!(await session.loginWithKakao()))
        #expect(session.message == KakaoLogin.failureMessage)
    }

    @Test(arguments: [
        APIError.client(errorCode: "AUTH_KAKAO_INVALID_CODE", message: "x"),
        APIError.network("offline"),
    ])
    func tokenExchangeFailureShowsMessage(error: APIError) async {
        let api = FakeAPI()
        api.kakaoTokenResult = .failure(error)
        let (session, _, _, store) = make(api: api)
        #expect(!(await session.loginWithKakao()))
        #expect(session.message == KakaoLogin.failureMessage)
        #expect(store.accessToken() == nil && !session.isLoggedIn)
    }

    @Test func withoutWebAuthShowsMessage() async {
        let session = SessionModel(api: FakeAPI(), tokens: FakeTokenStore())
        #expect(!(await session.loginWithKakao()))
        #expect(session.message == KakaoLogin.failureMessage)
    }

    @Test func restoresKakaoAccountNameFromStore() {
        let session = SessionModel(api: FakeAPI(), tokens: FakeTokenStore(access: "a", refresh: "r", kakao: true))
        #expect(session.isKakao)
        #expect(session.displayName == "카카오 계정으로 로그인됨")
    }

    @Test func logoutThenEmailLoginShowsEmailAgain() async {
        let (session, _, _, store) = make()
        await session.loginWithKakao()
        session.logout()
        #expect(!store.isKakao() && !session.isKakao)
        await session.login(email: "a@b.com", password: "pw123456")
        #expect(!store.isKakao())
        #expect(session.displayName == "a@b.com")
    }
}
