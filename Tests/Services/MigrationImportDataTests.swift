import XCTest

/// End-to-end data tests for Google Authenticator migration QR payloads, built from fake accounts
/// with the real protobuf layout: payload -> parse -> store -> restart -> exact TOTP codes.
final class MigrationImportDataTests: XCTestCase {
    private let scanner = QRScannerService.shared
    private let totp = TOTPService.shared

    private func fakeAccounts(count: Int, seed: UInt64) -> [FakeOtp] {
        var rng = SeededGenerator(seed: seed)
        let lengths = [10, 15, 20, 32, 40]   // secret sizes seen in real exports
        return (0..<count).map { i in
            FakeOtp(secret: randomSecretData(lengths[i % lengths.count], using: &rng),
                    name: i % 3 == 0 ? "kullanıcı\(i)@örnek.com" : "user\(i)@example.com",
                    issuer: i % 4 == 0 ? "Şirket \(i)" : "Issuer\(i)")
        }
    }

    func testParsePreservesEveryField() throws {
        let fakes = fakeAccounts(count: 10, seed: 1)
        let parsed = try scanner.parseMigrationURL(makeMigrationURL(fakes))

        XCTAssertEqual(parsed.count, fakes.count)
        for (p, f) in zip(parsed, fakes) {
            XCTAssertEqual(p.secret, testBase32(f.secret))
            XCTAssertEqual(p.accountName, f.name)
            XCTAssertEqual(p.issuer, f.issuer)
            XCTAssertEqual(p.algorithm, "SHA1")
            XCTAssertEqual(p.digits, 6)
            XCTAssertEqual(p.period, 30)
        }
    }

    func testStaticImageParserMatchesURLParser() throws {
        let url = makeMigrationURL(fakeAccounts(count: 7, seed: 2))
        let viaURL = try scanner.parseMigrationURL(url)
        let viaImagePath = try XCTUnwrap(QRScannerService.parseGoogleMigration(url))
        XCTAssertEqual(viaURL.map(\.secret), viaImagePath.map(\.secret))
        XCTAssertEqual(viaURL.map(\.accountName), viaImagePath.map(\.accountName))
        XCTAssertEqual(viaURL.map(\.issuer), viaImagePath.map(\.issuer))
    }

    func testFourBatchExportImportsAllAccounts() throws {
        // Same shape as a real 37-account export: batches of 10, 10, 10, 7.
        let all = fakeAccounts(count: 37, seed: 3)
        let batches = [all[0..<10], all[10..<20], all[20..<30], all[30..<37]]
        var parsed: [ParsedAccount] = []
        for (i, batch) in batches.enumerated() {
            parsed += try scanner.parseMigrationURL(makeMigrationURL(Array(batch), batchSize: 4, batchIndex: i))
        }
        XCTAssertEqual(parsed.count, 37)
        XCTAssertEqual(parsed.map(\.secret), all.map { testBase32($0.secret) })
    }

    @MainActor
    func testImportedAccountsGiveExactCodesAfterRestart() throws {
        let (defaults, suite) = makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        let storage = InMemorySecretsStorage()

        let fakes = fakeAccounts(count: 12, seed: 4)
        let store = AccountStore(secretsStore: SecretsStore(storage: storage, legacyDefaults: defaults))
        for p in try scanner.parseMigrationURL(makeMigrationURL(fakes)) {
            try store.addAccount(p, secret: p.secret)
        }

        let restarted = AccountStore(secretsStore: SecretsStore(storage: storage, legacyDefaults: defaults))
        let when = Date(timeIntervalSince1970: 1_700_000_000)
        for f in fakes {
            let match = try XCTUnwrap(restarted.getAllAccountsWithSecrets().first { $0.account.accountName == f.name })
            XCTAssertEqual(match.account.issuer, f.issuer)
            // Code from the stored secret == code from the original raw key bytes.
            XCTAssertEqual(totp.generateCode(secret: match.secret, at: when),
                           totp.generateCode(secret: testBase32(f.secret), at: when))
        }
    }
}
