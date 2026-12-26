import Foundation

public nonisolated struct MailAccountCredentials: Codable, Sendable {
    public let account: MailAccount
    public let password: String

    public init(account: MailAccount, password: String) {
        self.account = account
        self.password = password
    }
}

public nonisolated struct MailAccountSyncState: Codable, Equatable, Sendable {
    public var uidValidity: UInt32
    public var lastUID: UInt32

    public init(uidValidity: UInt32, lastUID: UInt32) {
        self.uidValidity = uidValidity
        self.lastUID = lastUID
    }
}

/// Persists IMAP accounts and passwords in synchronizable Keychain items keyed by account ID,
/// so devices receiving synced `mail://` feed URLs over CloudKit also have their credentials.
public nonisolated struct MailAccountStore: Sendable {

    public static let shared = MailAccountStore(service: "com.tsubuzaki.SakuraRSS.MailAccounts")

    public let service: String
    private let indexAccount = "__account_index__"

    public init(service: String) {
        self.service = service
    }

    public func allAccounts() -> [MailAccount] {
        let ids = accountIDs()
        return ids.compactMap { loadCredentials(forAccountID: $0)?.account }
    }

    public func save(_ credentials: MailAccountCredentials) {
        guard let data = try? JSONEncoder().encode(credentials) else { return }
        writeKeychainData(data, accountKey: credentials.account.id)
        var ids = accountIDs()
        if !ids.contains(credentials.account.id) {
            ids.append(credentials.account.id)
            saveAccountIDs(ids)
        }
    }

    public func loadCredentials(forAccountID accountID: String) -> MailAccountCredentials? {
        guard let data = readKeychainData(accountKey: accountID) else { return nil }
        return try? JSONDecoder().decode(MailAccountCredentials.self, from: data)
    }

    public func removeAccount(id accountID: String) {
        deleteKeychainData(accountKey: accountID)
        var ids = accountIDs()
        ids.removeAll { $0 == accountID }
        saveAccountIDs(ids)
        clearSyncState(forAccountID: accountID)
    }

    // MARK: - Incremental Sync State

    public func syncState(for target: MailFeedTarget) -> MailAccountSyncState? {
        syncStates(forAccountID: target.accountID)[target.feedURL]
    }

    public func saveSyncState(_ state: MailAccountSyncState, for target: MailFeedTarget) {
        var states = syncStates(forAccountID: target.accountID)
        states[target.feedURL] = state
        guard let data = try? JSONEncoder().encode(states) else { return }
        UserDefaults.standard.set(data, forKey: syncStateKey(forAccountID: target.accountID))
    }

    private func syncStates(forAccountID accountID: String) -> [String: MailAccountSyncState] {
        guard let data = UserDefaults.standard.data(forKey: syncStateKey(forAccountID: accountID)) else {
            return [:]
        }
        return (try? JSONDecoder().decode([String: MailAccountSyncState].self, from: data)) ?? [:]
    }

    public func clearSyncState(forAccountID accountID: String) {
        UserDefaults.standard.removeObject(forKey: syncStateKey(forAccountID: accountID))
    }

    private func syncStateKey(forAccountID accountID: String) -> String {
        "Mail.SyncState.\(accountID)"
    }

    // MARK: - Account Index

    private func accountIDs() -> [String] {
        if let data = readKeychainData(accountKey: indexAccount),
           let decoded = try? JSONDecoder().decode([String].self, from: data) {
            return decoded
        }
        return UserDefaults.standard.stringArray(forKey: "Mail.AccountIDs") ?? []
    }

    private func saveAccountIDs(_ ids: [String]) {
        UserDefaults.standard.set(ids, forKey: "Mail.AccountIDs")
        if let data = try? JSONEncoder().encode(ids) {
            writeKeychainData(data, accountKey: indexAccount)
        }
    }

    // MARK: - Synchronizable Keychain Access

    private func writeKeychainData(_ data: Data, accountKey: String) {
        let baseQuery: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: accountKey
        ]
        #if canImport(Darwin)
        var syncQuery = baseQuery
        syncQuery[kSecAttrSynchronizable as String] = kCFBooleanTrue as Any
        let status = upsertKeychain(query: syncQuery, data: data)
        if status == errSecSuccess { return }
        #endif
        _ = upsertKeychain(query: baseQuery, data: data)
    }

    private func upsertKeychain(query: [String: Any], data: Data) -> OSStatus {
        let updateAttributes: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlock
        ]
        let updateStatus = KeychainAccess.perform(query) { adjusted in
            SecItemUpdate(adjusted as CFDictionary, updateAttributes as CFDictionary)
        }
        if updateStatus == errSecItemNotFound {
            var addQuery = query
            for (key, value) in updateAttributes {
                addQuery[key] = value
            }
            return KeychainAccess.perform(addQuery) { adjusted in
                SecItemAdd(adjusted as CFDictionary, nil)
            }
        }
        return updateStatus
    }

    private func readKeychainData(accountKey: String) -> Data? {
        #if canImport(Darwin)
        let syncQuery: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: accountKey,
            kSecAttrSynchronizable as String: kSecAttrSynchronizableAny,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var syncResult: AnyObject?
        let syncStatus = KeychainAccess.perform(syncQuery) { adjusted in
            SecItemCopyMatching(adjusted as CFDictionary, &syncResult)
        }
        if syncStatus == errSecSuccess, let data = syncResult as? Data {
            return data
        }
        #endif

        let localQuery: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: accountKey,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var localResult: AnyObject?
        let localStatus = KeychainAccess.perform(localQuery) { adjusted in
            SecItemCopyMatching(adjusted as CFDictionary, &localResult)
        }
        guard localStatus == errSecSuccess, let data = localResult as? Data else {
            return nil
        }
        return data
    }

    private func deleteKeychainData(accountKey: String) {
        let baseQuery: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: accountKey
        ]
        #if canImport(Darwin)
        var syncQuery = baseQuery
        syncQuery[kSecAttrSynchronizable as String] = kSecAttrSynchronizableAny
        _ = KeychainAccess.perform(syncQuery) { adjusted in
            SecItemDelete(adjusted as CFDictionary)
        }
        #endif
        _ = KeychainAccess.perform(baseQuery) { adjusted in
            SecItemDelete(adjusted as CFDictionary)
        }
    }
}
