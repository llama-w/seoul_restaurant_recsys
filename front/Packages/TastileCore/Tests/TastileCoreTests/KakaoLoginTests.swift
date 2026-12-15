import Foundation
import Testing
@testable import TastileCore

struct KakaoLoginTests {
    // CHALLENGE 는 openssl 로 따로 계산한 값 (auth 테스트와 같은 쌍):
    // printf %s "$VERIFIER" | openssl dgst -sha256 -binary | openssl base64 -A | tr '+/' '-_' | tr -d '='
    static let verifier = "tastile-test-verifier-0123456789abcdefghijklmnop"
    static let challenge = "kmPBDSf5l1yOz_gaRq8V_4MVWg2lAkuLw6JFrjkZtEk"
    let base = URL(string: "http://localhost:9000")!

    @Test func challengeIsBase64URLSHA256WithoutPadding() {
        #expect(PKCE.challenge(for: Self.verifier) == Self.challenge)
    }

    @Test func verifierIs43URLSafeCharactersAndRandom() {
        let allowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_")
        let verifiers = (0..<50).map { _ in PKCE.makeVerifier() }
        for v in verifiers {
            #expect(v.count == 43)
            #expect(v.unicodeScalars.allSatisfy { allowed.contains($0) })
            #expect(PKCE.challenge(for: v).count == 43)
        }
        #expect(Set(verifiers).count == 50)
    }

    @Test func startURLUsesAPIBaseAndChallenge() {
        let url = KakaoLogin.startURL(base: base, challenge: Self.challenge)
        #expect(url.absoluteString == "http://localhost:9000/api/v1/auth/kakao/start?challenge=\(Self.challenge)")
        #expect(KakaoLogin.callbackScheme == "tastile")
    }

    @Test(arguments: [
        ("tastile://auth/kakao?code=abc-_123", KakaoCallback.code("abc-_123")),
        ("tastile://auth/kakao?error=AUTH_KAKAO_CANCELLED", .cancelled),
        ("tastile://auth/kakao?error=AUTH_KAKAO_FAILED", .failed),
        ("tastile://auth/kakao?error=SOMETHING_NEW", .failed),
        ("tastile://auth/kakao?code=", .failed),
        ("tastile://auth/kakao", .failed),
        ("tastile://auth/other?code=abc", .failed),
        ("https://auth/kakao?code=abc", .failed),
        ("tastile://evil/kakao?code=abc", .failed),
    ])
    func parsesCallbackURL(raw: String, expected: KakaoCallback) {
        #expect(KakaoLogin.parseCallback(URL(string: raw)!) == expected)
    }

    @MainActor @Test func failureMessageFollowsSpec() {
        #expect(KakaoLogin.failureMessage == "카카오 로그인에 실패했어요. 다시 시도해 주세요")
        #expect(SessionModel.kakaoAccountName == "카카오 계정으로 로그인됨")
    }

    @Test func tokenRequestPostsCodeAndVerifier() throws {
        let r = Requests.kakaoToken(base: base, code: "c1", verifier: "v1")
        #expect(r.httpMethod == "POST")
        #expect(r.url?.absoluteString == "http://localhost:9000/api/v1/auth/kakao/token")
        #expect(r.value(forHTTPHeaderField: "Content-Type") == "application/json")
        let data = try #require(r.httpBody)
        let body = try #require(JSONSerialization.jsonObject(with: data) as? [String: String])
        #expect(body == ["code": "c1", "verifier": "v1"])
    }
}
