import CryptoKit
import Foundation

/// PKCE (spec/features/auth-kakao-login.md): 로그인마다 새 verifier, challenge = BASE64URL(SHA256(verifier)).
public enum PKCE {
    /// 32바이트 난수의 base64url (43자). SystemRandomNumberGenerator 는 암호학적으로 안전하다.
    public static func makeVerifier() -> String {
        var generator = SystemRandomNumberGenerator()
        let bytes = (0..<32).map { _ in UInt8.random(in: .min ... .max, using: &generator) }
        return base64URL(Data(bytes))
    }

    public static func challenge(for verifier: String) -> String {
        base64URL(Data(SHA256.hash(data: Data(verifier.utf8))))
    }

    private static func base64URL(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}

/// auth 가 로그인 창을 닫으며 돌려준 `tastile://auth/kakao?...` 의 뜻.
public enum KakaoCallback: Equatable, Sendable {
    case code(String)
    case cancelled
    case failed
}

public enum KakaoLogin {
    public static let callbackScheme = "tastile"
    public static let failureMessage = "카카오 로그인에 실패했어요. 다시 시도해 주세요"

    public static func startURL(base: URL, challenge: String) -> URL {
        var components = URLComponents(string: base.absoluteString + "/api/v1/auth/kakao/start")!
        components.queryItems = [URLQueryItem(name: "challenge", value: challenge)]
        return components.url!
    }

    /// 다른 주소이거나 code·error 가 없으면 실패로 본다.
    public static func parseCallback(_ url: URL) -> KakaoCallback {
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              components.scheme == callbackScheme, components.host == "auth", components.path == "/kakao"
        else { return .failed }
        let items = components.queryItems ?? []
        if let code = items.first(where: { $0.name == "code" })?.value, !code.isEmpty { return .code(code) }
        if items.first(where: { $0.name == "error" })?.value == "AUTH_KAKAO_CANCELLED" { return .cancelled }
        return .failed
    }
}
