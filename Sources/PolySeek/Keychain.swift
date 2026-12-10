import Foundation
import Security

/// Gemmer Soulseek-login i macOS' nøglering.
enum Keychain {
    private static let service = "dk.polyseek.soulseek"

    static func save(username: String, password: String) {
        UserDefaults.standard.set(username, forKey: "soulseekUser")
        let base: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                   kSecAttrService as String: service]
        SecItemDelete(base as CFDictionary)
        var add = base
        add[kSecAttrAccount as String] = username
        add[kSecValueData as String] = Data(password.utf8)
        SecItemAdd(add as CFDictionary, nil)
    }

    static func load() -> (username: String, password: String)? {
        guard let user = UserDefaults.standard.string(forKey: "soulseekUser"), !user.isEmpty else { return nil }
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                kSecAttrService as String: service,
                                kSecReturnData as String: true,
                                kSecMatchLimit as String: kSecMatchLimitOne]
        var out: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess,
              let data = out as? Data, let pw = String(data: data, encoding: .utf8) else { return nil }
        return (user, pw)
    }
}
