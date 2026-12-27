import Foundation
import Testing
@testable import TastileCore

/// spec/features/auth-apple-login.md 인수 조건 14, 15 (Core)
@MainActor
struct AppleLoginTests {
    private func make(_ result: Result<AppleCredential?, Error> = .success(AppleCredential(identityToken: "id-token", authorizationCode: "code-1")),
                      api: FakeAPI = FakeAPI(), store: FakeTokenStore = FakeTokenStore())
        -> (SessionModel, FakeAppleProvider, FakeAPI, FakeTokenStore) {
        let apple = FakeAppleProvider(result)
        return (SessionModel(api: api, tokens: store, apple: apple), apple, api, store)
    }

    @Test func sendsTheRawNonceToTheServerAndItsHashToApple() async throws {
        let (session, apple, api, store) = make()
        let before = session.revision

        let ok = await session.loginWithApple()

        #expect(ok)
        let sent = try #require(api.appleTokenCalls.first)
        #expect(sent.identityToken == "id-token")
        #expect(apple.nonceHashes == [AppleNonce.sha256Hex(sent.nonce)])
        #expect(sent.nonce != apple.nonceHashes[0])
        #expect(store.accessToken() == "aa" && store.refreshToken() == "ar")
        #expect(store.loginMethod() == .apple && store.email() == nil)
        #expect(session.isLoggedIn && session.loginMethod == .apple)
        #expect(session.displayName == "Apple 계정으로 로그인됨")
        #expect(session.message == nil)
        #expect(session.revision == before + 1)
    }

    @Test func eachLoginUsesANewNonce() async {
        let (session, _, api, _) = make()
        await session.loginWithApple()
        await session.loginWithApple()
        #expect(api.appleTokenCalls.count == 2)
        #expect(api.appleTokenCalls[0].nonce != api.appleTokenCalls[1].nonce)
    }

    @Test func cancellingTheAppleSheetIsSilent() async {
        let (session, _, api, store) = make(.success(nil))
        #expect(!(await session.loginWithApple()))
        #expect(api.appleTokenCalls.isEmpty)
        #expect(session.message == nil && !session.isLoggedIn && store.accessToken() == nil)
    }

    @Test func appleSheetErrorShowsTheFailureMessage() async {
        let (session, _, api, _) = make(.failure(APIError.network("x")))
        #expect(!(await session.loginWithApple()))
        #expect(api.appleTokenCalls.isEmpty)
        #expect(session.message == "Apple 로그인에 실패했어요. 다시 시도해 주세요")
    }

    @Test func serverRejectionShowsTheFailureMessage() async {
        let api = FakeAPI()
        api.appleTokenResult = .failure(.client(errorCode: "AUTH_APPLE_INVALID_TOKEN", message: ""))
        let (session, _, _, store) = make(api: api)
        #expect(!(await session.loginWithApple()))
        #expect(session.message == "Apple 로그인에 실패했어요. 다시 시도해 주세요")
        #expect(store.accessToken() == nil)
    }

    @Test func sha256HexMatchesTheKnownVector() {
        #expect(AppleNonce.sha256Hex("abc") == "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
    }

    @Test func nonceIsLongAndUrlSafe() {
        let a = AppleNonce.make(), b = AppleNonce.make()
        #expect(a != b && a.count >= 43)
        #expect(a.allSatisfy { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" })
    }

    @Test func storedMethodWinsAndTheOldKakaoFlagStillMeansKakao() {
        #expect(LoginMethod.resolve(stored: "apple", legacyKakao: false) == .apple)
        #expect(LoginMethod.resolve(stored: nil, legacyKakao: true) == .kakao)
        #expect(LoginMethod.resolve(stored: nil, legacyKakao: false) == .email)
        #expect(LoginMethod.resolve(stored: "junk", legacyKakao: false) == .email)
    }

    @Test func requestBodiesMatchTheContract() throws {
        let base = URL(string: "http://gw.test")!
        let login = Requests.appleToken(base: base, identityToken: "t", nonce: "n")
        #expect(login.httpMethod == "POST" && login.url?.path == "/api/v1/auth/apple/token")
        let body = try JSONSerialization.jsonObject(with: try #require(login.httpBody)) as? [String: String]
        #expect(body == ["identityToken": "t", "nonce": "n"])

        let plain = Requests.deleteMe(base: base, appleAuthorizationCode: nil, token: "tok")
        #expect(plain.httpMethod == "DELETE" && plain.url?.path == "/api/v1/auth/me" && plain.httpBody == nil)
        #expect(plain.value(forHTTPHeaderField: "Authorization") == "Bearer tok")
        let apple = Requests.deleteMe(base: base, appleAuthorizationCode: "c", token: "tok")
        let appleBody = try JSONSerialization.jsonObject(with: try #require(apple.httpBody)) as? [String: String]
        #expect(appleBody == ["appleAuthorizationCode": "c"])
        #expect(apple.value(forHTTPHeaderField: "Content-Type") == "application/json")
    }
}
