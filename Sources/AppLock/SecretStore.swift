import Foundation
import Security

/// Where App Lock keeps its secrets: the PIN credential and the lockout state.
///
/// The default is ``KeychainSecretStore``. Use ``InMemorySecretStore`` in
/// tests, previews and demos.
public protocol SecretStore: Sendable {
    /// The data stored for `key`, or `nil` when there is none.
    func data(forKey key: String) throws -> Data?
    /// Stores `data` for `key`, replacing what was there.
    func set(_ data: Data, forKey key: String) throws
    /// Removes the data for `key`. Removing a missing key is not an error.
    func removeData(forKey key: String) throws
}

/// A Keychain error with its `OSStatus`.
public struct KeychainError: Error, Sendable, Hashable, CustomStringConvertible {
    public let status: OSStatus

    public init(status: OSStatus) {
        self.status = status
    }

    public var description: String {
        let message = SecCopyErrorMessageString(status, nil) as String? ?? "Unknown error"
        return "Keychain error \(status): \(message)"
    }
}

/// Stores secrets as generic passwords in the Keychain, readable only while
/// the device is unlocked and never synced or restored to another device
/// (`kSecAttrAccessibleWhenUnlockedThisDeviceOnly`).
public struct KeychainSecretStore: SecretStore {
    /// The Keychain service. Defaults to `<bundle id>.AppLock`.
    public let service: String
    /// A Keychain access group to share the PIN with extensions, or `nil`.
    public let accessGroup: String?

    public init(service: String? = nil, accessGroup: String? = nil) {
        self.service = service ?? ((Bundle.main.bundleIdentifier ?? "AppLock") + ".AppLock")
        self.accessGroup = accessGroup
    }

    public func data(forKey key: String) throws -> Data? {
        var query = baseQuery(for: key)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne

        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        switch status {
        case errSecSuccess:
            return result as? Data
        case errSecItemNotFound:
            return nil
        default:
            throw KeychainError(status: status)
        }
    }

    public func set(_ data: Data, forKey key: String) throws {
        let query = baseQuery(for: key)
        let attributes: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
        ]

        let status = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        if status == errSecItemNotFound {
            let item = query.merging(attributes) { _, new in new }
            let addStatus = SecItemAdd(item as CFDictionary, nil)
            guard addStatus == errSecSuccess else { throw KeychainError(status: addStatus) }
        } else if status != errSecSuccess {
            throw KeychainError(status: status)
        }
    }

    public func removeData(forKey key: String) throws {
        let status = SecItemDelete(baseQuery(for: key) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw KeychainError(status: status)
        }
    }

    private func baseQuery(for key: String) -> [String: Any] {
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key,
            kSecUseDataProtectionKeychain as String: true,
        ]
        if let accessGroup {
            query[kSecAttrAccessGroup as String] = accessGroup
        }
        return query
    }
}

/// Keeps secrets in memory only. For tests, previews and demos.
public final class InMemorySecretStore: SecretStore, @unchecked Sendable {
    private let lock = NSLock()
    private var storage: [String: Data]

    public init(_ storage: [String: Data] = [:]) {
        self.storage = storage
    }

    public func data(forKey key: String) throws -> Data? {
        lock.withLock { storage[key] }
    }

    public func set(_ data: Data, forKey key: String) throws {
        lock.withLock { storage[key] = data }
    }

    public func removeData(forKey key: String) throws {
        lock.withLock { _ = storage.removeValue(forKey: key) }
    }

    /// Every key that currently has data.
    public var keys: Set<String> {
        lock.withLock { Set(storage.keys) }
    }
}

/// Reads and writes App Lock's records in a ``SecretStore``.
public struct PINVault: Sendable {
    public static let credentialKey = "AppLock.pin"
    public static let lockoutKey = "AppLock.lockout"

    public let store: any SecretStore

    public init(store: any SecretStore) {
        self.store = store
    }

    /// The saved PIN credential, or `nil` when no PIN is set or it cannot be read.
    public func credential() -> PINCredential? {
        guard let data = try? store.data(forKey: Self.credentialKey) else { return nil }
        return try? JSONDecoder().decode(PINCredential.self, from: data)
    }

    public func saveCredential(_ credential: PINCredential) throws {
        try store.set(JSONEncoder().encode(credential), forKey: Self.credentialKey)
    }

    public func removeCredential() throws {
        try store.removeData(forKey: Self.credentialKey)
    }

    /// The saved lockout state, or a fresh one.
    public func lockoutState() -> LockoutState {
        guard let data = try? store.data(forKey: Self.lockoutKey),
              let state = try? JSONDecoder().decode(LockoutState.self, from: data)
        else { return LockoutState() }
        return state
    }

    public func saveLockout(_ state: LockoutState) throws {
        try store.set(JSONEncoder().encode(state), forKey: Self.lockoutKey)
    }
}
