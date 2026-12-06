import XCTest

/// Volume, concurrency and repeated-restart tests. Seeded, so any failure is reproducible.
final class StorageStressTests: XCTestCase {
    private var defaults: UserDefaults!
    private var suite: String!

    override func setUp() {
        super.setUp()
        (defaults, suite) = makeIsolatedDefaults()
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suite)
        super.tearDown()
    }

    @MainActor
    func testThousandAccountsSurviveRestart() throws {
        let storage = InMemorySecretsStorage()
        let store = AccountStore(secretsStore: SecretsStore(storage: storage, legacyDefaults: defaults))
        var rng = SeededGenerator(seed: 42)
        var expected: [String: String] = [:]
        for i in 0..<1000 {
            let secret = testBase32(randomSecretData(20, using: &rng))
            try store.addAccountManually(issuer: "Issuer\(i)", accountName: "user\(i)", secret: secret)
            expected["user\(i)"] = secret
        }

        let restarted = AccountStore(secretsStore: SecretsStore(storage: storage, legacyDefaults: defaults))
        let loaded = Dictionary(uniqueKeysWithValues: restarted.getAllAccountsWithSecrets().map { ($0.account.accountName, $0.secret) })
        XCTAssertEqual(restarted.accounts.count, 1000)
        XCTAssertEqual(loaded, expected)
    }

    func testConcurrentWritesLoseNothing() throws {
        let storage = InMemorySecretsStorage()
        let store = SecretsStore(storage: storage, legacyDefaults: nil)
        let threads = 8, perThread = 150

        DispatchQueue.concurrentPerform(iterations: threads) { t in
            for i in 0..<perThread {
                try? store.setSecret("SECRET\(t)X\(i)", for: "\(t)-\(i)")
                if i % 5 == 0 { try? store.deleteSecret(for: "\(t)-\(i)") }
                _ = store.getSecret(for: "\(t)-\(i)")
            }
        }

        var expected: [String: String] = [:]
        for t in 0..<threads { for i in 0..<perThread where i % 5 != 0 { expected["\(t)-\(i)"] = "SECRET\(t)X\(i)" } }
        XCTAssertEqual(storage.decoded(), expected)
        XCTAssertEqual(SecretsStore(storage: storage, legacyDefaults: nil).getSecret(for: "7-149"), "SECRET7X149")
    }

    /// Random add/delete with a restart after every step, checked against a simple model.
    @MainActor
    func testRandomOperationsWithRestartsMatchModel() throws {
        let storage = InMemorySecretsStorage()
        var rng = SeededGenerator(seed: 7)
        var model: [String: String] = [:]   // accountName -> secret

        for step in 0..<300 {
            let store = AccountStore(secretsStore: SecretsStore(storage: storage, legacyDefaults: defaults))
            XCTAssertEqual(Set(store.accounts.map(\.accountName)), Set(model.keys), "step \(step)")

            if model.isEmpty || Bool.random(using: &rng) || Bool.random(using: &rng) {
                let name = "acct\(step)"
                let secret = testBase32(randomSecretData(20, using: &rng))
                try store.addAccountManually(issuer: "I", accountName: name, secret: secret)
                model[name] = secret
            } else {
                let victim = model.keys.sorted()[Int.random(in: 0..<model.count, using: &rng)]
                let account = try XCTUnwrap(store.accounts.first { $0.accountName == victim })
                try store.deleteAccount(account)
                model.removeValue(forKey: victim)
            }
        }

        let final = AccountStore(secretsStore: SecretsStore(storage: storage, legacyDefaults: defaults))
        let loaded = Dictionary(uniqueKeysWithValues: final.getAllAccountsWithSecrets().map { ($0.account.accountName, $0.secret) })
        XCTAssertEqual(loaded, model)
        XCTAssertEqual(storage.decoded()?.count, model.count, "no orphaned secrets")
    }
}
