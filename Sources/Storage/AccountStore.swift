import Foundation
import CryptoKit

@MainActor
final class AccountStore: ObservableObject {
    /// In a test process SecretsStore.shared points at a separate test Keychain service.
    static let shared = AccountStore(secretsStore: .shared)

    @Published private(set) var accounts: [Account] = []
    /// Set when the vault could not be read. Nothing is written while this is set.
    @Published private(set) var loadError: String?

    let secretsStore: SecretsStore

    init(secretsStore: SecretsStore) {
        self.secretsStore = secretsStore
        reload()
    }

    /// (Re)reads the vault from secure storage. Safe to call any time; never writes.
    func reload() {
        secretsStore.clearCache()
        do {
            apply(try secretsStore.snapshot())
            loadError = nil
        } catch {
            accounts = []
            loadError = error.localizedDescription
            Logger.shared.log("Accounts unavailable: \(error.localizedDescription)", level: .error)
        }
    }

    private func apply(_ vault: Vault) {
        accounts = vault.accounts.sorted { $0.createdAt > $1.createdAt }
    }

    /// Metadata and secret go into the vault in a single write: both are saved, or neither is.
    private func insert(_ account: Account, secret: String) throws {
        apply(try secretsStore.update { vault in
            vault.secrets[account.id.uuidString] = secret
            vault.accounts.append(account)
        })
    }

    private func checkDuplicates(_ upperSecret: String) throws {
        let duplicates = secretsStore.getDuplicateAccountNames(for: upperSecret, accounts: accounts)
        if !duplicates.isEmpty {
            Logger.shared.log("Duplicate accounts found: \(duplicates.count)", level: .warning)
            throw AccountError.alreadyExists(duplicates: duplicates)
        }
    }

    func addAccount(_ parsed: ParsedAccount, secret: String) throws {
        let upperSecret = secret.uppercased()
        try checkDuplicates(upperSecret)
        let account = Account.fromParsedAccount(parsed)
        try insert(account, secret: upperSecret)
        Logger.shared.log("Account added: \(account.issuer)", level: .info)
    }

    func addAccountManually(issuer: String, accountName: String, secret: String) throws {
        let upperSecret = secret.uppercased()
        try checkDuplicates(upperSecret)
        let account = Account(issuer: issuer, accountName: accountName)
        try insert(account, secret: upperSecret)
        Logger.shared.log("Account added manually: \(issuer)", level: .info)
    }

    func getSecret(for accountId: UUID) -> String? {
        secretsStore.getSecret(for: accountId.uuidString)
    }

    func deleteAccount(_ account: Account) throws {
        apply(try secretsStore.update { vault in
            vault.secrets.removeValue(forKey: account.id.uuidString)
            vault.accounts.removeAll { $0.id == account.id }
        })
        Logger.shared.log("Account deleted: \(account.issuer)", level: .info)
    }

    func updateAccount(_ updatedAccount: Account) throws {
        apply(try secretsStore.update { vault in
            if let index = vault.accounts.firstIndex(where: { $0.id == updatedAccount.id }) {
                vault.accounts[index] = updatedAccount
            }
        })
    }

    func deleteAccount(at indexSet: IndexSet) throws {
        let victims = indexSet.map { accounts[$0] }
        for account in victims {
            try deleteAccount(account)
        }
    }

    func getAllAccountsWithSecrets() -> [AccountWithSecret] {
        accounts.compactMap { account in
            guard let secret = getSecret(for: account.id) else { return nil }
            return AccountWithSecret(account: account, secret: secret)
        }
    }
}
