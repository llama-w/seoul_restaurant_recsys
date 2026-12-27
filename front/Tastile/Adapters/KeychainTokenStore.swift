import Foundation
import Security
import TastileCore

/// 토큰은 Keychain(`kSecClassGenericPassword`, 첫 잠금 해제 후·이 기기만), 표시용 이메일·로그인 방식은 UserDefaults.
final class KeychainTokenStore: TokenStore, @unchecked Sendable {
    private static let accessAccount = "accessToken"
    private static let refreshAccount = "refreshToken"
    private static let emailKey = "tastile.session.email"
    /// 예전 저장값 (카카오 여부). 읽기만 하고 `methodKey`로 옮긴다
    private static let kakaoKey = "tastile.session.kakao"
    private static let methodKey = "tastile.session.method"

    private let service: String
    private let defaults: UserDefaults

    init(service: String = "com.llamaw.tastile.session", defaults: UserDefaults = .standard) {
        self.service = service
        self.defaults = defaults
    }

    func accessToken() -> String? { read(Self.accessAccount) }
    func refreshToken() -> String? { read(Self.refreshAccount) }
    func email() -> String? { defaults.string(forKey: Self.emailKey) }
    func loginMethod() -> LoginMethod {
        LoginMethod.resolve(stored: defaults.string(forKey: Self.methodKey), legacyKakao: defaults.bool(forKey: Self.kakaoKey))
    }

    func save(access: String, refresh: String?, email: String?, method: LoginMethod) {
        write(Self.accessAccount, access)
        if let refresh { write(Self.refreshAccount, refresh) } else { delete(Self.refreshAccount) }
        if let email { defaults.set(email, forKey: Self.emailKey) } else { defaults.removeObject(forKey: Self.emailKey) }
        defaults.set(method.rawValue, forKey: Self.methodKey)
        defaults.removeObject(forKey: Self.kakaoKey)
    }

    func clear() {
        delete(Self.accessAccount)
        delete(Self.refreshAccount)
        defaults.removeObject(forKey: Self.emailKey)
        defaults.removeObject(forKey: Self.kakaoKey)
        defaults.removeObject(forKey: Self.methodKey)
    }

    private func query(_ account: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: account]
    }

    private func read(_ account: String) -> String? {
        var q = query(account)
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &result) == errSecSuccess, let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    private func write(_ account: String, _ value: String) {
        delete(account)
        var q = query(account)
        q[kSecValueData as String] = Data(value.utf8)
        q[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(q as CFDictionary, nil)
    }

    private func delete(_ account: String) {
        SecItemDelete(query(account) as CFDictionary)
    }
}
