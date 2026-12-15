import Foundation
import Security
import TastileCore

/// 토큰은 Keychain(`kSecClassGenericPassword`, 첫 잠금 해제 후·이 기기만), 표시용 이메일·카카오 여부는 UserDefaults.
final class KeychainTokenStore: TokenStore, @unchecked Sendable {
    private static let accessAccount = "accessToken"
    private static let refreshAccount = "refreshToken"
    private static let emailKey = "tastile.session.email"
    private static let kakaoKey = "tastile.session.kakao"

    private let service: String
    private let defaults: UserDefaults

    init(service: String = "com.llamaw.tastile.session", defaults: UserDefaults = .standard) {
        self.service = service
        self.defaults = defaults
    }

    func accessToken() -> String? { read(Self.accessAccount) }
    func refreshToken() -> String? { read(Self.refreshAccount) }
    func email() -> String? { defaults.string(forKey: Self.emailKey) }
    func isKakao() -> Bool { defaults.bool(forKey: Self.kakaoKey) }

    func save(access: String, refresh: String?, email: String?, kakao: Bool) {
        write(Self.accessAccount, access)
        if let refresh { write(Self.refreshAccount, refresh) } else { delete(Self.refreshAccount) }
        if let email { defaults.set(email, forKey: Self.emailKey) } else { defaults.removeObject(forKey: Self.emailKey) }
        if kakao { defaults.set(true, forKey: Self.kakaoKey) } else { defaults.removeObject(forKey: Self.kakaoKey) }
    }

    func clear() {
        delete(Self.accessAccount)
        delete(Self.refreshAccount)
        defaults.removeObject(forKey: Self.emailKey)
        defaults.removeObject(forKey: Self.kakaoKey)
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
