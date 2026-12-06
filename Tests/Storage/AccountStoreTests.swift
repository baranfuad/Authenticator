import XCTest

@MainActor
final class AccountStoreTests: XCTestCase {
    var accountStore: AccountStore!
    var testAccounts: [Account] = []

    override func setUp() async throws {
        accountStore = AccountStore.shared

        // Shared singletons persist across tests; fully reset account + secret state
        // so tests can't pollute each other (order-dependent duplicate failures).
        for account in accountStore.accounts {
            try? accountStore.deleteAccount(account)
        }
        SecretsStore.shared.clearCache()
    }

    override func tearDown() async throws {
        for account in accountStore.accounts {
            try? accountStore.deleteAccount(account)
        }
        SecretsStore.shared.clearCache()
    }

    func testAddAccount_ValidParsedAccount() throws {
        let parsed = ParsedAccount(
            issuer: "TestService",
            accountName: "test@example.com",
            secret: "MZXW6YTBMF2H",
            algorithm: "SHA1",
            digits: 6,
            period: 30
        )
        
        try accountStore.addAccount(parsed, secret: "MZXW6YTBMF2H")
        
        let accounts = accountStore.getAllAccountsWithSecrets()
        let found = accounts.first { $0.account.issuer == "TestService" }
        
        XCTAssertNotNil(found)
        XCTAssertEqual(found?.secret, "MZXW6YTBMF2H")
    }

    func testAddAccountManually_ValidInput() throws {
        try accountStore.addAccountManually(
            issuer: "TestManual",
            accountName: "manual@test.com",
            secret: "JBSWY3DPEHPK3PXP"
        )
        
        let accounts = accountStore.getAllAccountsWithSecrets()
        let found = accounts.first { $0.account.issuer == "TestManual" }
        
        XCTAssertNotNil(found)
    }

    func testAddAccount_DuplicateSecret_ThrowsError() throws {
        let parsed = ParsedAccount(
            issuer: "TestDuplicate1",
            accountName: "test1@test.com",
            secret: "DUPLICATE123",
            algorithm: "SHA1",
            digits: 6,
            period: 30
        )
        
        try accountStore.addAccount(parsed, secret: "DUPLICATE123")
        
        let duplicate = ParsedAccount(
            issuer: "TestDuplicate2",
            accountName: "test2@test.com",
            secret: "DUPLICATE123",
            algorithm: "SHA1",
            digits: 6,
            period: 30
        )
        
        XCTAssertThrowsError(try accountStore.addAccount(duplicate, secret: "DUPLICATE123")) { error in
            guard let accountError = error as? AccountError else {
                XCTFail("Expected AccountError")
                return
            }
            if case .alreadyExists = accountError {
                // Expected
            } else {
                XCTFail("Expected alreadyExists error")
            }
        }
    }

    func testAddAccountManually_DuplicateSecret_ThrowsError() throws {
        try accountStore.addAccountManually(
            issuer: "TestDup1",
            accountName: "dup1@test.com",
            secret: "SAMECRET123"
        )
        
        XCTAssertThrowsError(try accountStore.addAccountManually(
            issuer: "TestDup2",
            accountName: "dup2@test.com",
            secret: "SAMECRET123"
        ))
    }

    func testGetSecret_ReturnsCorrectSecret() throws {
        let parsed = ParsedAccount(
            issuer: "TestGetSecret",
            accountName: "secret@test.com",
            secret: "GETSECRET123",
            algorithm: "SHA1",
            digits: 6,
            period: 30
        )
        
        try accountStore.addAccount(parsed, secret: "GETSECRET123")
        
        let accounts = accountStore.getAllAccountsWithSecrets()
        guard let account = accounts.first(where: { $0.account.issuer == "TestGetSecret" }) else {
            XCTFail("Account not found")
            return
        }
        
        let secret = accountStore.getSecret(for: account.account.id)
        XCTAssertEqual(secret, "GETSECRET123")
    }

    func testDeleteAccount_RemovesAccount() throws {
        let parsed = ParsedAccount(
            issuer: "TestDelete",
            accountName: "delete@test.com",
            secret: "DELETEME123",
            algorithm: "SHA1",
            digits: 6,
            period: 30
        )
        
        try accountStore.addAccount(parsed, secret: "DELETEME123")
        
        let accountsBefore = accountStore.accounts
        guard let accountToDelete = accountsBefore.first(where: { $0.issuer == "TestDelete" }) else {
            XCTFail("Account not found")
            return
        }
        
        try accountStore.deleteAccount(accountToDelete)
        
        let accountsAfter = accountStore.getAllAccountsWithSecrets()
        let found = accountsAfter.first { $0.account.issuer == "TestDelete" }
        XCTAssertNil(found)
    }

    func testUpdateAccount_ModifiesAccount() throws {
        let parsed = ParsedAccount(
            issuer: "TestUpdate",
            accountName: "update@test.com",
            secret: "UPDATE123",
            algorithm: "SHA1",
            digits: 6,
            period: 30
        )
        
        try accountStore.addAccount(parsed, secret: "UPDATE123")
        
        var updatedAccount = accountStore.accounts.first { $0.issuer == "TestUpdate" }!
        updatedAccount.issuer = "UpdatedIssuer"
        updatedAccount.accountName = "updated@test.com"
        
        try accountStore.updateAccount(updatedAccount)
        
        let accounts = accountStore.accounts
        let found = accounts.first { $0.id == updatedAccount.id }
        
        XCTAssertEqual(found?.issuer, "UpdatedIssuer")
        XCTAssertEqual(found?.accountName, "updated@test.com")
    }

    func testGetAllAccountsWithSecrets_ReturnsAllAccounts() throws {
        let beforeCount = accountStore.getAllAccountsWithSecrets().count
        
        let parsed = ParsedAccount(
            issuer: "TestAll",
            accountName: "all@test.com",
            secret: "ALLSECRET123",
            algorithm: "SHA1",
            digits: 6,
            period: 30
        )
        
        try accountStore.addAccount(parsed, secret: "ALLSECRET123")
        
        let afterCount = accountStore.getAllAccountsWithSecrets().count
        
        XCTAssertEqual(afterCount, beforeCount + 1)
    }

    func testAccountError_AlreadyExists_WithDuplicates() {
        let error = AccountError.alreadyExists(duplicates: ["Google: user@gmail.com", "Twitter: @user"])
        
        XCTAssertNotNil(error.errorDescription)
        XCTAssertTrue(error.errorDescription!.contains("Google: user@gmail.com"))
    }

    func testAccountError_InvalidSecret() {
        let error = AccountError.invalidSecret
        
        XCTAssertEqual(error.errorDescription, "Invalid secret key")
    }
}