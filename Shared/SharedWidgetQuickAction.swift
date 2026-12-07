import Foundation
import Security

/// One-shot launch hint from the Home Screen widget → main app.
enum SharedWidgetQuickAction: String, Codable {
    case voice
    case text
}

/// Persists a pending widget quick-action via the same Keychain Sharing channel
/// as `SharedWidgetSnapshot` (Personal Team–safe; no App Groups).
enum SharedWidgetQuickActionStore {
    private static let service = "com.jdemchenko.AppForCheckMoney.widgetQuickAction"
    private static let account = "pending"
    private static let defaultsKey = "widget.quickAction.pending"
    private static let infoKey = "CheckMoneyKeychainAccessGroup"

    static func save(_ action: SharedWidgetQuickAction) {
        let data = Data(action.rawValue.utf8)
        UserDefaults.standard.set(data, forKey: defaultsKey)
        keychainWrite(data)
    }

    /// Returns and clears the pending action (if any).
    static func consume() -> SharedWidgetQuickAction? {
        let data = keychainRead() ?? UserDefaults.standard.data(forKey: defaultsKey)
        UserDefaults.standard.removeObject(forKey: defaultsKey)
        keychainDelete()
        guard let data,
              let raw = String(data: data, encoding: .utf8),
              let action = SharedWidgetQuickAction(rawValue: raw)
        else { return nil }
        return action
    }

    // MARK: - Keychain

    private static func keychainWrite(_ data: Data) {
        var query: [String: Any] = baseQuery()
        SecItemDelete(query as CFDictionary)
        var add = query
        add[kSecValueData as String] = data
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(add as CFDictionary, nil)
    }

    private static func keychainRead() -> Data? {
        var query = baseQuery()
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        guard status == errSecSuccess, let data = item as? Data else { return nil }
        return data
    }

    private static func keychainDelete() {
        SecItemDelete(baseQuery() as CFDictionary)
    }

    private static func baseQuery() -> [String: Any] {
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        if let group = sharedAccessGroup() {
            query[kSecAttrAccessGroup as String] = group
        }
        return query
    }

    private static func sharedAccessGroup() -> String? {
        if let injected = Bundle.main.object(forInfoDictionaryKey: infoKey) as? String {
            let trimmed = injected.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty, !trimmed.contains("$(") {
                return trimmed
            }
        }
        return nil
    }
}
