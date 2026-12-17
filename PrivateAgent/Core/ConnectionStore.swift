import Foundation
import Security

// 对照 Android ConnectionStore.kt：令牌存 Keychain（等价 Keystore AES-GCM），地址存 UserDefaults
struct ConnectionConfig: Equatable, Sendable {
    var url: String
    var token: String
}

protocol ConnectionStorage {
    func load() -> ConnectionConfig
    func save(_ config: ConnectionConfig) throws
    func clear() throws
}

final class ConnectionStore: ConnectionStorage {
    private let defaults = UserDefaults.standard
    private let service = "dev.xiaoyn.privateagent.connection"
    private let account = "private_agent_access_token"
    private let urlKey = "connection.url"

    private var key: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
    }

    func load() -> ConnectionConfig {
        let url = defaults.string(forKey: urlKey) ?? ""
        let token = url.isEmpty ? "" : readToken(for: url) ?? ""
        return ConnectionConfig(url: url, token: token)
    }

    func save(_ config: ConnectionConfig) throws {
        let values: [String: Any] = [
            kSecValueData as String: Data(config.token.utf8),
            kSecAttrGeneric as String: Data(config.url.utf8),
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
        ]
        var status = SecItemUpdate(key as CFDictionary, values as CFDictionary)
        if status == errSecItemNotFound {
            let item = key.merging(values) { _, new in new }
            status = SecItemAdd(item as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw ApiError("无法保存设备令牌，请解锁设备后重试") }
        defaults.set(config.url, forKey: urlKey)
    }

    func clear() throws {
        let status = SecItemDelete(key as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw ApiError("无法清除设备令牌，请解锁设备后重试")
        }
        defaults.removeObject(forKey: urlKey)
    }

    private func readToken(for url: String) -> String? {
        var query = key
        query[kSecReturnData as String] = true
        query[kSecReturnAttributes as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        guard status == errSecSuccess, let result = item as? [String: Any],
              let data = result[kSecValueData as String] as? Data else { return nil }
        // Entries created before endpoint binding have no generic attribute.
        if let endpoint = result[kSecAttrGeneric as String] as? Data, endpoint != Data(url.utf8) { return nil }
        return String(data: data, encoding: .utf8)
    }
}
