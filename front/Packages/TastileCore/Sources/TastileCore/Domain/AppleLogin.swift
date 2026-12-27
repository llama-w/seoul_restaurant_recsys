import CryptoKit
import Foundation

/// 어떻게 로그인했는지. 내 정보 표시와 계정 삭제(Apple은 다시 인증)에 쓴다 (auth-apple-login.md)
public enum LoginMethod: String, Sendable, Equatable {
    case email, kakao, apple

    /// 저장된 값이 있으면 그것을, 없으면 예전 "카카오 여부" 값을 쓴다 (앱 업데이트 전 저장값 이전)
    public static func resolve(stored: String?, legacyKakao: Bool) -> LoginMethod {
        if let stored, let method = LoginMethod(rawValue: stored) { return method }
        if stored == nil, legacyKakao { return .kakao }
        return .email
    }
}

/// Apple 로그인 창이 돌려준 값. `identityToken`은 로그인에, `authorizationCode`는 계정 삭제(토큰 취소)에 쓴다
public struct AppleCredential: Sendable, Equatable {
    public let identityToken: String
    public let authorizationCode: String

    public init(identityToken: String, authorizationCode: String) {
        self.identityToken = identityToken
        self.authorizationCode = authorizationCode
    }
}

/// 로그인마다 새 nonce. Apple에는 해시를, 서버에는 원문을 보낸다
public enum AppleNonce {
    public static func make() -> String {
        var bytes = [UInt8](repeating: 0, count: 32)
        for i in bytes.indices { bytes[i] = UInt8.random(in: .min ... .max) }
        return Data(bytes).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    public static func sha256Hex(_ text: String) -> String {
        SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
    }
}

/// 계정 삭제 결과. 취소는 조용히, 실패는 `SessionModel.deletionFailedMessage`
public enum AccountDeletionResult: Sendable, Equatable {
    case deleted, cancelled, failed
}
