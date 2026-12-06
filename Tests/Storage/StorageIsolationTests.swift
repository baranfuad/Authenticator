import XCTest

/// Guarantees the test process can never read or write the live app's data.
final class StorageIsolationTests: XCTestCase {
    func testProductionLocationsAreFixed() {
        XCTAssertEqual(SecretsStore.productionService, "com.baranfuad.authenticator")
        XCTAssertEqual(SecretsStore.productionKey, "com.baranfuad.authenticator.vault.v1")
        XCTAssertEqual(SecretsStore.legacyDefaultsKey, "com.baranfuad.authenticator.secrets")
        XCTAssertEqual(SecretsStore.legacyAccountsKey, "com.baranfuad.authenticator.accounts")
    }

    func testTestProcessIsDetected() {
        XCTAssertTrue(SecretsStore.isRunningTests)
    }

    func testSharedSecretsStoreUsesTestKeychainService() throws {
        let storage = try XCTUnwrap(SecretsStore.shared.storage as? KeychainSecretsStorage)
        XCTAssertNotEqual(storage.keychain.service, SecretsStore.productionService)
        XCTAssertEqual(storage.keychain.service, "com.baranfuad.authenticator.tests")
    }

    func testSharedKeychainServiceUsesTestService() {
        XCTAssertNotEqual(KeychainService.shared.service, SecretsStore.productionService)
    }

    /// Read-only probe (no write), so it stays harmless even when the guard is removed (mutation M19).
    func testLiveKeychainServiceIsBlockedInTests() {
        let live = KeychainService(service: SecretsStore.productionService)
        XCTAssertThrowsError(try live.load(forKey: "isolation-probe")) { error in
            guard case KeychainError.blockedInTests = error else {
                return XCTFail("expected blockedInTests, got \(error)")
            }
        }
    }
}
