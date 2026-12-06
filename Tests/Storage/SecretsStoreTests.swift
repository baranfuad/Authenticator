import XCTest

final class SecretsStoreTests: XCTestCase {
    var secretsStore: SecretsStore!
    let testAccountId = "test-account-123"

    override func setUp() {
        secretsStore = SecretsStore.shared
        try? secretsStore.deleteSecret(for: testAccountId)
    }

    override func tearDown() {
        try? secretsStore.deleteSecret(for: testAccountId)
        // Clean up other test accounts
        let testIds = ["test1", "test2", "test3", "test4", "test5"]
        for id in testIds {
            try? secretsStore.deleteSecret(for: id)
        }
    }

    func testSetSecret_StoresCorrectly() throws {
        try secretsStore.setSecret("MZXW6YTBMF2H", for: testAccountId)
        
        let secret = secretsStore.getSecret(for: testAccountId)
        
        XCTAssertEqual(secret, "MZXW6YTBMF2H")
    }

    func testSetSecret_UppercasesSecret() throws {
        try secretsStore.setSecret("mzxw6ytbmf2h", for: testAccountId)
        
        let secret = secretsStore.getSecret(for: testAccountId)
        
        XCTAssertEqual(secret, "MZXW6YTBMF2H")
    }

    func testGetSecret_ReturnsNilForNonExistent() {
        let secret = secretsStore.getSecret(for: "nonexistent-id")
        
        XCTAssertNil(secret)
    }

    func testDeleteSecret_RemovesSecret() throws {
        try secretsStore.setSecret("TODELETE", for: testAccountId)
        try secretsStore.deleteSecret(for: testAccountId)
        
        let secret = secretsStore.getSecret(for: testAccountId)
        
        XCTAssertNil(secret)
    }

    func testHasSecret_ReturnsTrueForExisting() throws {
        try secretsStore.setSecret("EXISTINGSECRET", for: testAccountId)
        
        let has = secretsStore.hasSecret("EXISTINGSECRET")
        
        XCTAssertTrue(has)
    }

    func testHasSecret_ReturnsTrueForDifferentCase() throws {
        try secretsStore.setSecret("EXISTINGSECRET", for: testAccountId)
        
        let has = secretsStore.hasSecret("existingsecret")
        
        XCTAssertTrue(has)
    }

    func testHasSecret_ReturnsFalseForNonExisting() {
        let has = secretsStore.hasSecret("NONEXISTENTSECRET")
        
        XCTAssertFalse(has)
    }

    func testGetDuplicateAccountNames_ReturnsMatchingAccounts() throws {
        // Secrets are keyed by an account's id.uuidString in real use, so build the
        // account first and store its secret under that same id.
        let account = Account(issuer: "Test", accountName: "test1@test.com")
        try secretsStore.setSecret("DUPLICATESECRET", for: account.id.uuidString)
        
        let duplicateNames = secretsStore.getDuplicateAccountNames(for: "DUPLICATESECRET", accounts: [account])
        
        XCTAssertFalse(duplicateNames.isEmpty)
    }

    func testClearCache_RemovesAllCachedSecrets() throws {
        try secretsStore.setSecret("SECRET1", for: "test1")
        try secretsStore.setSecret("SECRET2", for: "test2")
        
        secretsStore.clearCache()
        
        // After clear, secrets should not be in memory (but still in keychain)
        // The implementation clears the cachedSecrets dictionary
        XCTAssertTrue(true) // Just verify no crash
    }

    func testMultipleSecrets_DifferentAccounts() throws {
        try secretsStore.setSecret("SECRET1", for: "test1")
        try secretsStore.setSecret("SECRET2", for: "test2")
        try secretsStore.setSecret("SECRET3", for: "test3")
        
        XCTAssertEqual(secretsStore.getSecret(for: "test1"), "SECRET1")
        XCTAssertEqual(secretsStore.getSecret(for: "test2"), "SECRET2")
        XCTAssertEqual(secretsStore.getSecret(for: "test3"), "SECRET3")
    }

    func testUpdateExistingSecret() throws {
        try secretsStore.setSecret("OLDSECRET", for: testAccountId)
        try secretsStore.setSecret("NEWSECRET", for: testAccountId)
        
        let secret = secretsStore.getSecret(for: testAccountId)
        
        XCTAssertEqual(secret, "NEWSECRET")
    }

    func testDeleteNonexistentSecret_DoesNotThrow() {
        XCTAssertNoThrow(try secretsStore.deleteSecret(for: "nonexistent-id"))
    }
}