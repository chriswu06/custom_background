import Foundation
import os
import Security

public protocol RefreshTokenStore: Sendable {
    func load() throws -> String?
    func save(_ token: String) throws
    func delete() throws
}

public struct KeychainError: Error, Equatable {
    public let status: OSStatus

    public init(status: OSStatus) {
        self.status = status
    }
}

/// Stores the refresh token as a generic password in the user's login keychain.
public struct KeychainRefreshTokenStore: RefreshTokenStore {
    public let service: String
    public let account: String

    public init(service: String = "local.underlay.google-oauth", account: String = "refresh-token") {
        self.service = service
        self.account = account
    }

    private var baseQuery: [CFString: Any] {
        [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: service,
            kSecAttrAccount: account,
        ]
    }

    public func load() throws -> String? {
        var query = baseQuery
        query[kSecReturnData] = true
        query[kSecMatchLimit] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess else { throw KeychainError(status: status) }
        guard let data = result as? Data else { throw KeychainError(status: errSecDecode) }
        return String(decoding: data, as: UTF8.self)
    }

    public func save(_ token: String) throws {
        let data = Data(token.utf8)
        let status = SecItemUpdate(baseQuery as CFDictionary, [kSecValueData: data] as CFDictionary)
        if status == errSecSuccess { return }
        guard status == errSecItemNotFound else { throw KeychainError(status: status) }
        var item = baseQuery
        item[kSecValueData] = data
        item[kSecAttrAccessible] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        let addStatus = SecItemAdd(item as CFDictionary, nil)
        guard addStatus == errSecSuccess else { throw KeychainError(status: addStatus) }
    }

    public func delete() throws {
        let status = SecItemDelete(baseQuery as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw KeychainError(status: status) }
    }
}

/// Keeps the refresh token in memory only, for the demo mode and tests.
public final class InMemoryRefreshTokenStore: RefreshTokenStore {
    private let token: OSAllocatedUnfairLock<String?>

    public init(token: String? = nil) {
        self.token = OSAllocatedUnfairLock(initialState: token)
    }

    public func load() throws -> String? { token.withLock { $0 } }

    public func save(_ token: String) throws { self.token.withLock { $0 = token } }

    public func delete() throws { token.withLock { $0 = nil } }
}
