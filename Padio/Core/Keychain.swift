import Foundation
import Security

/// Minimal Keychain wrapper for secrets (API keys, passwords, tokens).
enum Keychain {
    private static let service = "app.padio.secrets"

    static func get(_ key: String) -> String? {
        var query = base(key)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &out) == errSecSuccess, let data = out as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func set(_ value: String, for key: String) {
        if value.isEmpty { SecItemDelete(base(key) as CFDictionary); return }
        let data = Data(value.utf8)
        if SecItemUpdate(base(key) as CFDictionary, [kSecValueData as String: data] as CFDictionary) == errSecItemNotFound {
            var add = base(key)
            add[kSecValueData as String] = data
            add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
            SecItemAdd(add as CFDictionary, nil)
        }
    }

    /// Reads a secret from the Keychain, moving it over from UserDefaults the first time.
    static func migrated(_ key: String) -> String {
        if let v = get(key) { return v }
        let defaults = UserDefaults.standard
        if let old = defaults.string(forKey: key), !old.isEmpty {
            set(old, for: key)
            defaults.removeObject(forKey: key)
            return old
        }
        return ""
    }

    private static func base(_ key: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: key]
    }
}
