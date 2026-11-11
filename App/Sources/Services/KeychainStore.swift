import Foundation
import Security

/// Schlanke Hülle um den Schlüsselbund (generische Passwörter). Geheimnisse landen nirgends sonst.
struct KeychainStore: Sendable {
    enum Key: String, Sendable {
        case claudeAPIKey = "claude-api-key"
        case wordpressCredentials = "wordpress-credentials"
    }

    struct KeychainError: LocalizedError {
        let status: OSStatus
        var errorDescription: String? {
            "Der Schlüsselbund wollte gerade nicht (Fehler \(status))."
        }
    }

    let service = "de.kopfnotiz.kopfstimme"

    private func baseQuery(_ key: Key) -> [String: Any] {
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key.rawValue
        ]
        #if os(macOS)
        query[kSecUseDataProtectionKeychain as String] = true
        #endif
        return query
    }

    func data(for key: Key) -> Data? {
        var query = baseQuery(key)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        query[kSecAttrSynchronizable as String] = kSecAttrSynchronizableAny
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess else { return nil }
        return result as? Data
    }

    func string(for key: Key) -> String? {
        data(for: key).flatMap { String(data: $0, encoding: .utf8) }
    }

    /// Speichert den Wert – bevorzugt über den iCloud-Schlüsselbund, sonst nur lokal.
    func set(_ data: Data, for key: Key) throws {
        delete(key)
        var query = baseQuery(key)
        query[kSecValueData as String] = data
        query[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        query[kSecAttrSynchronizable as String] = true
        var status = SecItemAdd(query as CFDictionary, nil)
        if status != errSecSuccess {
            // z. B. fehlendes Entitlement oder kein iCloud-Schlüsselbund → lokal speichern
            query[kSecAttrSynchronizable as String] = false
            status = SecItemAdd(query as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw KeychainError(status: status) }
    }

    func set(_ string: String, for key: Key) throws {
        try set(Data(string.utf8), for: key)
    }

    func delete(_ key: Key) {
        var query = baseQuery(key)
        query[kSecAttrSynchronizable as String] = kSecAttrSynchronizableAny
        SecItemDelete(query as CFDictionary)
    }
}
