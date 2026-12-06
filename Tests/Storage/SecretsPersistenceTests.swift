import XCTest

/// Data-safety tests for where and how secrets are stored. Every test uses its own in-memory
/// storage and its own defaults suite; nothing here can reach the user's real data.
final class SecretsPersistenceTests: XCTestCase {
    private var defaults: UserDefaults!
    private var suite: String!
    private var storage: InMemorySecretsStorage!

    override func setUp() {
        super.setUp()
        (defaults, suite) = makeIsolatedDefaults()
        storage = InMemorySecretsStorage()
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suite)
        super.tearDown()
    }

    private func makeStore() -> SecretsStore {
        SecretsStore(storage: storage, legacyDefaults: defaults)
    }

    private func legacyBlob(_ secrets: [String: String]) -> Data {
        try! JSONEncoder().encode(secrets)
    }

    // MARK: - Where secrets go

    func testSecretIsWrittenToSecureStorage() throws {
        try makeStore().setSecret("JBSWY3DPEHPK3PXP", for: "a")
        XCTAssertEqual(storage.decoded(), ["a": "JBSWY3DPEHPK3PXP"])
    }

    func testSecretIsNeverWrittenToUserDefaults() throws {
        let store = makeStore()
        try store.setSecret("JBSWY3DPEHPK3PXP", for: "a")
        try store.setSecret("GEZDGNBVGY3TQOJQ", for: "b")
        try store.deleteSecret(for: "b")

        XCTAssertNil(defaults.object(forKey: SecretsStore.legacyDefaultsKey))
        let everything = "\(defaults.persistentDomain(forName: suite) ?? [:])"
        XCTAssertFalse(everything.contains("JBSWY3DPEHPK3PXP"))
        XCTAssertFalse(everything.contains("GEZDGNBVGY3TQOJQ"))
    }

    func testSecretsSurviveRestart() throws {
        try makeStore().setSecret("JBSWY3DPEHPK3PXP", for: "a")
        try makeStore().setSecret("GEZDGNBVGY3TQOJQ", for: "b")

        let restarted = makeStore()
        XCTAssertEqual(restarted.getSecret(for: "a"), "JBSWY3DPEHPK3PXP")
        XCTAssertEqual(restarted.getSecret(for: "b"), "GEZDGNBVGY3TQOJQ")
    }

    func testDeleteSurvivesRestart() throws {
        let store = makeStore()
        try store.setSecret("JBSWY3DPEHPK3PXP", for: "a")
        try store.deleteSecret(for: "a")
        XCTAssertNil(makeStore().getSecret(for: "a"))
    }

    // MARK: - Migration from plaintext UserDefaults

    func testLegacyPlaintextIsMigratedThenRemoved() throws {
        let legacy = ["a": "JBSWY3DPEHPK3PXP", "b": "GEZDGNBVGY3TQOJQ"]
        defaults.set(legacyBlob(legacy), forKey: SecretsStore.legacyDefaultsKey)

        let store = makeStore()
        try store.load()

        XCTAssertEqual(storage.decoded(), legacy)
        XCTAssertNil(defaults.object(forKey: SecretsStore.legacyDefaultsKey))
        XCTAssertEqual(store.getSecret(for: "a"), "JBSWY3DPEHPK3PXP")
        XCTAssertEqual(makeStore().getSecret(for: "b"), "GEZDGNBVGY3TQOJQ")
    }

    func testMigrationWriteFailureKeepsPlaintextCopy() {
        let legacy = ["a": "JBSWY3DPEHPK3PXP"]
        defaults.set(legacyBlob(legacy), forKey: SecretsStore.legacyDefaultsKey)
        storage.failWrites = true

        XCTAssertThrowsError(try makeStore().load())
        XCTAssertEqual(defaults.data(forKey: SecretsStore.legacyDefaultsKey), legacyBlob(legacy))
    }

    func testMigrationBadReadBackKeepsPlaintextCopy() {
        let legacy = ["a": "JBSWY3DPEHPK3PXP"]
        defaults.set(legacyBlob(legacy), forKey: SecretsStore.legacyDefaultsKey)
        storage.mismatchAfterWrite = true

        XCTAssertThrowsError(try makeStore().load())
        XCTAssertEqual(defaults.data(forKey: SecretsStore.legacyDefaultsKey), legacyBlob(legacy))
    }

    func testExistingSecureBlobWinsOverLegacy() throws {
        try makeStore().setSecret("JBSWY3DPEHPK3PXP", for: "a")
        defaults.set(legacyBlob(["x": "OLDOLDOLD"]), forKey: SecretsStore.legacyDefaultsKey)

        let store = makeStore()
        XCTAssertEqual(store.getSecret(for: "a"), "JBSWY3DPEHPK3PXP")
        XCTAssertNil(store.getSecret(for: "x"))
    }

    // MARK: - Failure safety: never lose existing data

    func testCorruptBlobIsNeverOverwritten() {
        let corrupt = Data("not json".utf8)
        storage = InMemorySecretsStorage(initial: corrupt)
        let store = makeStore()

        XCTAssertThrowsError(try store.load())
        XCTAssertThrowsError(try store.setSecret("JBSWY3DPEHPK3PXP", for: "a"))
        XCTAssertThrowsError(try store.deleteSecret(for: "a"))
        XCTAssertEqual(storage.currentBlob, corrupt)
        XCTAssertEqual(storage.writeCount, 0)
    }

    func testUnreadableStorageBlocksWrites() {
        storage.failReads = true
        let store = makeStore()
        XCTAssertThrowsError(try store.setSecret("JBSWY3DPEHPK3PXP", for: "a"))
        XCTAssertEqual(storage.writeCount, 0)
        XCTAssertNil(store.getSecret(for: "a"))
    }

    func testFailedWriteLeavesPreviousStateIntact() throws {
        let store = makeStore()
        try store.setSecret("JBSWY3DPEHPK3PXP", for: "a")
        storage.failWrites = true

        XCTAssertThrowsError(try store.setSecret("GEZDGNBVGY3TQOJQ", for: "b"))
        XCTAssertThrowsError(try store.deleteSecret(for: "a"))
        XCTAssertNil(store.getSecret(for: "b"))
        XCTAssertEqual(store.getSecret(for: "a"), "JBSWY3DPEHPK3PXP")
        XCTAssertEqual(storage.decoded(), ["a": "JBSWY3DPEHPK3PXP"])
    }

    // MARK: - Accounts + secrets together

    @MainActor
    func testAccountsAndSecretsSurviveRestart() throws {
        let secrets = makeStore()
        let store = AccountStore(secretsStore: secrets)
        try store.addAccountManually(issuer: "Örnek Şirket", accountName: "kişi@example.com", secret: "JBSWY3DPEHPK3PXP")
        try store.addAccountManually(issuer: "Second", accountName: "two", secret: "GEZDGNBVGY3TQOJQ")

        let restarted = AccountStore(secretsStore: makeStore())
        XCTAssertEqual(restarted.accounts, store.accounts)
        let pairs = Set(restarted.getAllAccountsWithSecrets().map { "\($0.account.issuer)|\($0.secret)" })
        XCTAssertEqual(pairs, ["Örnek Şirket|JBSWY3DPEHPK3PXP", "Second|GEZDGNBVGY3TQOJQ"])
    }

    @MainActor
    func testAccountIsNotAddedWhenSecretCannotBeStored() {
        let store = AccountStore(secretsStore: makeStore())
        storage.failWrites = true

        XCTAssertThrowsError(try store.addAccountManually(issuer: "X", accountName: "y", secret: "JBSWY3DPEHPK3PXP"))
        XCTAssertTrue(store.accounts.isEmpty)
        XCTAssertTrue(AccountStore(secretsStore: makeStore()).accounts.isEmpty)
    }

    // MARK: - Real Keychain round trip (separate test service, unique key, cleaned up)

    func testRealKeychainRoundTripAcrossInstances() throws {
        let keychain = KeychainService(service: "com.baranfuad.authenticator.tests")
        let key = "roundtrip.\(UUID().uuidString)"
        defer { try? keychain.delete(forKey: key) }

        let first = SecretsStore(storage: KeychainSecretsStorage(keychain: keychain, key: key), legacyDefaults: nil)
        try first.setSecret("JBSWY3DPEHPK3PXP", for: "a")

        let second = SecretsStore(storage: KeychainSecretsStorage(keychain: keychain, key: key), legacyDefaults: nil)
        XCTAssertEqual(second.getSecret(for: "a"), "JBSWY3DPEHPK3PXP")
    }
}

/// Tests specific to keeping account metadata and secrets together in one Keychain vault.
final class VaultTests: XCTestCase {
    private var defaults: UserDefaults!
    private var suite: String!
    private var storage: InMemorySecretsStorage!

    override func setUp() {
        super.setUp()
        (defaults, suite) = makeIsolatedDefaults()
        storage = InMemorySecretsStorage()
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suite)
        super.tearDown()
    }

    private func makeSecrets() -> SecretsStore { SecretsStore(storage: storage, legacyDefaults: defaults) }

    @MainActor
    func testAccountsSurviveLossOfAllPreferences() throws {
        let store = AccountStore(secretsStore: makeSecrets())
        try store.addAccountManually(issuer: "Bank", accountName: "me", secret: "JBSWY3DPEHPK3PXP")

        // The incident: the preferences domain disappears entirely.
        defaults.removePersistentDomain(forName: suite)

        let restarted = AccountStore(secretsStore: makeSecrets())
        XCTAssertEqual(restarted.accounts.map(\.issuer), ["Bank"])
        XCTAssertEqual(restarted.getAllAccountsWithSecrets().first?.secret, "JBSWY3DPEHPK3PXP")
    }

    @MainActor
    func testNothingIsStoredInPreferences() throws {
        let store = AccountStore(secretsStore: makeSecrets())
        try store.addAccountManually(issuer: "UniqueIssuerXYZ", accountName: "me", secret: "JBSWY3DPEHPK3PXP")
        let everything = "\(defaults.persistentDomain(forName: suite) ?? [:])"
        XCTAssertFalse(everything.contains("UniqueIssuerXYZ"))
        XCTAssertFalse(everything.contains("JBSWY3DPEHPK3PXP"))
        XCTAssertEqual(storage.vault()?.accounts.map(\.issuer), ["UniqueIssuerXYZ"])
    }

    @MainActor
    func testLegacyAccountsAndSecretsMigrateTogether() throws {
        let a = Account(issuer: "Old", accountName: "one")
        let b = Account(issuer: "Öld Şirket", accountName: "two")
        defaults.set(try JSONEncoder().encode([a, b]), forKey: SecretsStore.legacyAccountsKey)
        defaults.set(try JSONEncoder().encode([a.id.uuidString: "JBSWY3DPEHPK3PXP", b.id.uuidString: "GEZDGNBVGY3TQOJQ"]),
                     forKey: SecretsStore.legacyDefaultsKey)

        let store = AccountStore(secretsStore: makeSecrets())

        XCTAssertNil(store.loadError)
        XCTAssertEqual(Set(store.accounts.map(\.id)), [a.id, b.id])
        XCTAssertEqual(store.getSecret(for: b.id), "GEZDGNBVGY3TQOJQ")
        XCTAssertNil(defaults.object(forKey: SecretsStore.legacyAccountsKey))
        XCTAssertNil(defaults.object(forKey: SecretsStore.legacyDefaultsKey))
        XCTAssertEqual(storage.vault()?.accounts.count, 2)
    }

    @MainActor
    func testUnreadableLegacyAccountsAreKept() {
        let junk = Data("junk".utf8)
        defaults.set(junk, forKey: SecretsStore.legacyAccountsKey)
        let store = AccountStore(secretsStore: makeSecrets())
        XCTAssertNotNil(store.loadError)
        XCTAssertEqual(defaults.data(forKey: SecretsStore.legacyAccountsKey), junk)
        XCTAssertEqual(storage.writeCount, 0)
    }

    @MainActor
    func testAddIsAtomic_SecretAndMetadataInOneWrite() throws {
        let store = AccountStore(secretsStore: makeSecrets())
        let before = storage.writeCount
        try store.addAccountManually(issuer: "A", accountName: "a", secret: "JBSWY3DPEHPK3PXP")
        XCTAssertEqual(storage.writeCount, before + 1)

        try store.deleteAccount(try XCTUnwrap(store.accounts.first))
        XCTAssertEqual(storage.writeCount, before + 2)
    }

    @MainActor
    func testFailedWriteLeavesNoOrphans() throws {
        let store = AccountStore(secretsStore: makeSecrets())
        try store.addAccountManually(issuer: "A", accountName: "a", secret: "JBSWY3DPEHPK3PXP")
        storage.failAfterWrites = storage.writeCount + 1   // the next single write succeeds, later ones fail

        _ = try? store.addAccountManually(issuer: "B", accountName: "b", secret: "GEZDGNBVGY3TQOJQ")
        let vault = try XCTUnwrap(storage.vault())
        XCTAssertEqual(Set(vault.secrets.keys), Set(vault.accounts.map(\.id.uuidString)), "secret without account or vice versa")
    }

    @MainActor
    func testUnreadableVaultShowsErrorAndRetryRecovers() throws {
        // Write a valid vault, then make it unreadable (e.g. Keychain access denied).
        try AccountStore(secretsStore: makeSecrets()).addAccountManually(issuer: "Bank", accountName: "me", secret: "JBSWY3DPEHPK3PXP")
        let good = storage.currentBlob
        storage.failReads = true

        let store = AccountStore(secretsStore: makeSecrets())
        XCTAssertNotNil(store.loadError)
        XCTAssertTrue(store.accounts.isEmpty)
        XCTAssertThrowsError(try store.addAccountManually(issuer: "X", accountName: "y", secret: "GEZDGNBVGY3TQOJQ"))
        XCTAssertEqual(storage.currentBlob, good, "nothing written while unreadable")

        storage.failReads = false   // user allows access
        store.reload()
        XCTAssertNil(store.loadError)
        XCTAssertEqual(store.accounts.map(\.issuer), ["Bank"])
    }

    @MainActor
    func testCorruptVaultShowsErrorAndIsNeverOverwritten() {
        let corrupt = Data("not json".utf8)
        storage = InMemorySecretsStorage(initial: corrupt)
        let store = AccountStore(secretsStore: makeSecrets())
        XCTAssertNotNil(store.loadError)
        XCTAssertThrowsError(try store.addAccountManually(issuer: "X", accountName: "y", secret: "JBSWY3DPEHPK3PXP"))
        XCTAssertEqual(storage.currentBlob, corrupt)
        XCTAssertEqual(storage.writeCount, 0)
    }
}
