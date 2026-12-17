import Foundation
import Security

// 对照 Android ConnectionStore.kt：令牌存 Keychain（等价 Keystore AES-GCM），地址存 UserDefaults
struct ConnectionConfig: Equatable, Sendable {
    var url: String
    var token: String
}

final class ConnectionStore {
    private let defaults = UserDefaults.standard
    private let service = "dev.xiaoyn.privateagent.connection"
    private let account = "private_agent_access_token"
    private let urlKey = "connection.url"

    func load() -> ConnectionConfig {
        ConnectionConfig(url: defaults.string(forKey: urlKey) ?? "", token: readToken() ?? "")
    }

    func save(_ config: ConnectionConfig) {
        defaults.set(config.url, forKey: urlKey)
        writeToken(config.token)
    }

    func clear() {
        defaults.removeObject(forKey: urlKey)
        deleteToken()
    }

    private func readToken() -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        guard status == errSecSuccess, let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    private func writeToken(_ token: String) {
        deleteToken()
        guard let data = token.data(using: .utf8) else { return }
        let attrs: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
        ]
        SecItemAdd(attrs as CFDictionary, nil)
    }

    private func deleteToken() {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        SecItemDelete(query as CFDictionary)
    }
}
