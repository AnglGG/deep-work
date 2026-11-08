import Foundation
import Security

public protocol TaskSecretStore: AnyObject {
    func read(service: String, account: String) throws -> String?
    /// nil deletes the secret.
    func write(_ value: String?, service: String, account: String) throws
}

/// Origin tokens, one generic password per origin, written and read by Deep Work itself.
public struct TaskCredentials {
    public static let todoistService = "Deep Work · Todoist"
    public static func notionService(_ workspace: String) -> String { "Deep Work · Notion \(workspace)" }
    static let account = "token"
    let store: TaskSecretStore

    public init(store: TaskSecretStore = KeychainTaskSecrets()) { self.store = store }

    public func todoistToken() throws -> String? { try store.read(service: Self.todoistService, account: Self.account) }
    public func setTodoistToken(_ token: String?) throws { try store.write(token, service: Self.todoistService, account: Self.account) }
    public func notionToken(workspace: String) throws -> String? { try store.read(service: Self.notionService(workspace), account: Self.account) }
    public func setNotionToken(_ token: String?, workspace: String) throws {
        try store.write(token, service: Self.notionService(workspace), account: Self.account)
    }
}

public struct KeychainError: Error, Equatable { public let status: OSStatus }

/// macOS Keychain generic passwords. Items created by Deep Work are readable by it without a prompt.
public final class KeychainTaskSecrets: TaskSecretStore {
    public init() {}

    public func read(service: String, account: String) throws -> String? {
        var query = Self.query(service, account)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = result as? Data else { throw KeychainError(status: status) }
        return String(decoding: data, as: UTF8.self)
    }

    public func write(_ value: String?, service: String, account: String) throws {
        let query = Self.query(service, account)
        guard let value else {
            let status = SecItemDelete(query as CFDictionary)
            guard status == errSecSuccess || status == errSecItemNotFound else { throw KeychainError(status: status) }
            return
        }
        let data = Data(value.utf8)
        var status = SecItemUpdate(query as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if status == errSecItemNotFound {
            var item = query
            item[kSecValueData as String] = data
            item[kSecAttrLabel as String] = service
            status = SecItemAdd(item as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw KeychainError(status: status) }
    }

    static func query(_ service: String, _ account: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: account]
    }
}
