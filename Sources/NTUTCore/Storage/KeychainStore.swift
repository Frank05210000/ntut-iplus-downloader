import Foundation
import Security

public struct StoredCredentials: Equatable, Sendable {
    public let account: String
    public let password: String

    public init(account: String, password: String) {
        self.account = account
        self.password = password
    }
}

public enum KeychainError: Error, LocalizedError {
    case unexpectedStatus(OSStatus)
    case encodingError

    public var errorDescription: String? {
        switch self {
        case .unexpectedStatus(let status):
            return "Keychain 存取失敗（狀態碼：\(status)）"
        case .encodingError:
            return "Keychain 資料編碼失敗"
        }
    }
}

public final class KeychainStore: @unchecked Sendable {
    public static let shared = KeychainStore()

    private let service: String
    private let accountKey = "ntut_last_account"

    public init(service: String = "tw.edu.ntut.iplus-downloader") {
        self.service = service
    }

    public func save(account: String, password: String) throws {
        guard let passwordData = password.data(using: .utf8) else {
            throw KeychainError.encodingError
        }

        let deleteQuery: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(deleteQuery as CFDictionary)

        let addQuery: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecValueData as String: passwordData,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlock
        ]

        let status = SecItemAdd(addQuery as CFDictionary, nil)
        guard status == errSecSuccess else {
            throw KeychainError.unexpectedStatus(status)
        }

        UserDefaults.standard.set(account, forKey: accountKey)
    }

    public func load() -> StoredCredentials? {
        if let account = UserDefaults.standard.string(forKey: accountKey), !account.isEmpty {
            let query: [String: Any] = [
                kSecClass as String: kSecClassGenericPassword,
                kSecAttrService as String: service,
                kSecAttrAccount as String: account,
                kSecReturnData as String: true,
                kSecMatchLimit as String: kSecMatchLimitOne
            ]
            var item: CFTypeRef?
            let status = SecItemCopyMatching(query as CFDictionary, &item)
            if status == errSecSuccess,
               let data = item as? Data,
               let password = String(data: data, encoding: .utf8) {
                return StoredCredentials(account: account, password: password)
            }
        }

        // Fallback: query directly by service so CLI/app share the same Keychain entry
        let fallbackQuery: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecReturnAttributes as String: true,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: CFTypeRef?
        let status = SecItemCopyMatching(fallbackQuery as CFDictionary, &result)
        guard status == errSecSuccess,
              let dict = result as? [String: Any],
              let account = dict[kSecAttrAccount as String] as? String,
              let data = dict[kSecValueData as String] as? Data,
              let password = String(data: data, encoding: .utf8) else {
            return nil
        }

        return StoredCredentials(account: account, password: password)
    }

    public func clear() {
        if let account = UserDefaults.standard.string(forKey: accountKey), !account.isEmpty {
            let deleteQuery: [String: Any] = [
                kSecClass as String: kSecClassGenericPassword,
                kSecAttrService as String: service,
                kSecAttrAccount as String: account
            ]
            SecItemDelete(deleteQuery as CFDictionary)
        }
        UserDefaults.standard.removeObject(forKey: accountKey)
    }
}
