import Foundation

enum SecretsStoreError: Error, LocalizedError {
    case encodingFailed
    case decodingFailed
    case notFound
    case storageUnavailable(String)

    var errorDescription: String? {
        switch self {
        case .encodingFailed: return "Failed to encode account data"
        case .decodingFailed: return "Stored account data could not be read"
        case .notFound: return "Secret not found"
        case .storageUnavailable(let reason): return "Secure storage unavailable: \(reason)"
        }
    }
}

/// Where the vault blob physically lives. Production = Keychain; tests = in-memory.
protocol SecretsStorage: Sendable {
    /// Returns nil when nothing has been stored yet. Throws when storage cannot be read.
    func read() throws -> Data?
    func write(_ data: Data) throws
}

/// One Keychain item holding the whole vault. One item means macOS asks for access once.
struct KeychainSecretsStorage: SecretsStorage {
    let keychain: KeychainService
    let key: String

    func read() throws -> Data? {
        do {
            return try keychain.load(forKey: key)
        } catch KeychainError.itemNotFound {
            return nil
        }
    }

    func write(_ data: Data) throws {
        try keychain.save(data: data, forKey: key)
    }
}

/// Everything the app persists about accounts: metadata AND secrets, in one encrypted Keychain item.
/// Keeping both together means losing a preferences file can no longer orphan or hide accounts.
struct Vault: Codable, Equatable {
    var version: Int = 1
    var accounts: [Account] = []
    var secrets: [String: String] = [:]   // account uuid -> base32 secret
}

final class SecretsStore: @unchecked Sendable {
    /// Keychain service/key of the live app. Never touched from a test process.
    static let productionService = "com.baranfuad.authenticator"
    static let productionKey = "com.baranfuad.authenticator.vault.v1"
    /// UserDefaults keys used by builds that stored data in plaintext preferences.
    /// Read once, migrated into the vault, then removed.
    static let legacyDefaultsKey = "com.baranfuad.authenticator.secrets"
    static let legacyAccountsKey = "com.baranfuad.authenticator.accounts"

    static let isRunningTests = NSClassFromString("XCTestCase") != nil

    /// In a test process the shared store is redirected to a separate Keychain service and a
    /// throwaway defaults suite, so no test can ever read or write the user's real accounts.
    static let shared: SecretsStore = {
        if isRunningTests {
            return SecretsStore(
                storage: KeychainSecretsStorage(keychain: KeychainService(service: "com.baranfuad.authenticator.tests"),
                                                key: productionKey),
                legacyDefaults: UserDefaults(suiteName: "com.baranfuad.authenticator.tests")
            )
        }
        return SecretsStore(
            storage: KeychainSecretsStorage(keychain: KeychainService(service: productionService), key: productionKey),
            legacyDefaults: .standard
        )
    }()

    let storage: SecretsStorage
    private let legacyDefaults: UserDefaults?
    private let lock = NSLock()
    private var cached = Vault()
    private var isLoaded = false

    init(storage: SecretsStorage, legacyDefaults: UserDefaults?) {
        self.storage = storage
        self.legacyDefaults = legacyDefaults
    }

    // MARK: - Loading (caller holds the lock)

    private func loadLocked() throws {
        guard !isLoaded else { return }

        if let data = try storage.read() {
            guard let vault = try? JSONDecoder().decode(Vault.self, from: data) else {
                // Never overwrite a blob we cannot read: that would destroy the user's accounts.
                throw SecretsStoreError.decodingFailed
            }
            cached = vault
            isLoaded = true
            Logger.shared.log("Vault loaded: \(vault.accounts.count) accounts", level: .debug)
            return
        }

        cached = try migrateLegacyLocked() ?? Vault()
        isLoaded = true
    }

    /// Moves plaintext data from UserDefaults into the vault. The plaintext copies are removed
    /// only after the vault has been written AND read back identical.
    private func migrateLegacyLocked() throws -> Vault? {
        guard let defaults = legacyDefaults else { return nil }
        let legacySecrets = defaults.data(forKey: Self.legacyDefaultsKey)
        let legacyAccounts = defaults.data(forKey: Self.legacyAccountsKey)
        guard legacySecrets != nil || legacyAccounts != nil else { return nil }

        var vault = Vault()
        if let legacySecrets {
            guard let secrets = try? JSONDecoder().decode([String: String].self, from: legacySecrets) else {
                Logger.shared.log("Legacy secrets unreadable; left in place", level: .error)
                throw SecretsStoreError.decodingFailed
            }
            vault.secrets = secrets
        }
        if let legacyAccounts {
            guard let accounts = try? JSONDecoder().decode([Account].self, from: legacyAccounts) else {
                Logger.shared.log("Legacy accounts unreadable; left in place", level: .error)
                throw SecretsStoreError.decodingFailed
            }
            vault.accounts = accounts
        }

        try storage.write(try encode(vault))
        guard let readBack = try storage.read(),
              (try? JSONDecoder().decode(Vault.self, from: readBack)) == vault else {
            throw SecretsStoreError.storageUnavailable("migration verification failed")
        }
        defaults.removeObject(forKey: Self.legacyDefaultsKey)
        defaults.removeObject(forKey: Self.legacyAccountsKey)
        Logger.shared.log("Migrated \(vault.accounts.count) accounts / \(vault.secrets.count) secrets from UserDefaults to Keychain", level: .info)
        return vault
    }

    private func encode(_ vault: Vault) throws -> Data {
        guard let data = try? JSONEncoder().encode(vault) else { throw SecretsStoreError.encodingFailed }
        return data
    }

    /// Writes the changed vault; the in-memory copy changes only if the write succeeded.
    private func commitLocked(_ newVault: Vault) throws {
        try storage.write(try encode(newVault))
        cached = newVault
    }

    // MARK: - Vault API

    /// Loads the vault now so a storage problem surfaces at launch instead of as missing accounts.
    func load() throws {
        lock.lock(); defer { lock.unlock() }
        try loadLocked()
    }

    /// Current vault contents. Throws when the vault cannot be read (nothing is ever written then).
    func snapshot() throws -> Vault {
        lock.lock(); defer { lock.unlock() }
        try loadLocked()
        return cached
    }

    /// Applies `change` to a copy of the vault and writes it in ONE Keychain write, so an account's
    /// metadata and its secret are always saved (or not saved) together.
    @discardableResult
    func update(_ change: (inout Vault) throws -> Void) throws -> Vault {
        lock.lock(); defer { lock.unlock() }
        try loadLocked()
        var updated = cached
        try change(&updated)
        try commitLocked(updated)
        return updated
    }

    // MARK: - Secret helpers

    func getSecret(for accountId: String) -> String? {
        lock.lock(); defer { lock.unlock() }
        do { try loadLocked() } catch {
            Logger.shared.log("Vault unavailable: \(error.localizedDescription)", level: .error)
            return nil
        }
        return cached.secrets[accountId]
    }

    func setSecret(_ secret: String, for accountId: String) throws {
        guard !accountId.isEmpty, !secret.isEmpty else {
            throw SecretsStoreError.encodingFailed
        }
        try update { $0.secrets[accountId] = secret.uppercased() }
    }

    func deleteSecret(for accountId: String) throws {
        lock.lock(); defer { lock.unlock() }
        try loadLocked()
        guard cached.secrets[accountId] != nil else { return }
        var updated = cached
        updated.secrets.removeValue(forKey: accountId)
        try commitLocked(updated)
    }

    func hasSecret(_ secret: String) -> Bool {
        guard !secret.isEmpty else { return false }
        lock.lock(); defer { lock.unlock() }
        guard (try? loadLocked()) != nil else { return false }
        let upperSecret = secret.uppercased()
        return cached.secrets.values.contains(where: { $0.uppercased() == upperSecret })
    }

    func getDuplicateAccountNames(for secret: String, accounts: [Account]) -> [String] {
        guard !secret.isEmpty else { return [] }
        lock.lock(); defer { lock.unlock() }
        guard (try? loadLocked()) != nil else { return [] }

        let upperSecret = secret.uppercased()
        var duplicates: [String] = []
        for (id, storedSecret) in cached.secrets where storedSecret.uppercased() == upperSecret {
            if let account = accounts.first(where: { $0.id.uuidString == id }) {
                duplicates.append("\(account.issuer): \(account.accountName)")
            }
        }
        return duplicates
    }

    func clearCache() {
        lock.lock(); defer { lock.unlock() }
        cached = Vault()
        isLoaded = false
    }
}
