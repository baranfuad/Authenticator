import XCTest
import AppKit

/// Import behaviour as the user sees it: image files with migration QR codes, duplicates,
/// summaries, and what ends up in the log. Uses the shared stores, which in a test process
/// point at the separate test Keychain service (see StorageIsolationTests).
@MainActor
final class ImportFlowTests: XCTestCase {
    private let service = QRExportService.shared

    override func setUp() async throws {
        AccountStore.shared.reload()
        for account in AccountStore.shared.accounts { try? AccountStore.shared.deleteAccount(account) }
    }

    override func tearDown() async throws {
        for account in AccountStore.shared.accounts { try? AccountStore.shared.deleteAccount(account) }
    }

    private func fakes(_ count: Int, seed: UInt64) -> [FakeOtp] {
        var rng = SeededGenerator(seed: seed)
        return (0..<count).map { FakeOtp(secret: randomSecretData(20, using: &rng), name: "u\($0)-\(seed)@example.com", issuer: "Issuer\($0)") }
    }

    private func writeQRImage(_ url: String) throws -> URL {
        let image = try XCTUnwrap(service.generateQRImage(from: url, size: 600))
        let rep = try XCTUnwrap(NSBitmapImageRep(data: try XCTUnwrap(image.tiffRepresentation)))
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("qr-\(UUID().uuidString).png")
        try XCTUnwrap(rep.representation(using: .png, properties: [:])).write(to: file)
        addTeardownBlock { try? FileManager.default.removeItem(at: file) }
        return file
    }

    func testDuplicatesAreSkippedAndImportContinues() throws {
        let first = fakes(5, seed: 10)
        XCTAssertEqual(try service.importFromURL(makeMigrationURL(first)), ImportSummary(added: 5, duplicates: 0, failed: 0))

        // Same 5 again plus 3 new ones, duplicates FIRST: the new ones must still be added.
        let mixed = first + fakes(3, seed: 11)
        XCTAssertEqual(try service.importFromURL(makeMigrationURL(mixed)), ImportSummary(added: 3, duplicates: 5, failed: 0))
        XCTAssertEqual(AccountStore.shared.accounts.count, 8)
    }

    func testImageImportReadsEveryAccount() async throws {
        let accounts = fakes(10, seed: 20)
        let file = try writeQRImage(makeMigrationURL(accounts, batchSize: 1, batchIndex: 0))

        let parsed = try await service.accountsInImage(url: file)
        XCTAssertEqual(parsed.map(\.secret), accounts.map { testBase32($0.secret) })

        var summary = ImportSummary()
        for account in parsed { service.importAccount(account, into: &summary) }
        XCTAssertEqual(summary, ImportSummary(added: 10, duplicates: 0, failed: 0))
        XCTAssertEqual(summary.text, "10 added, 0 already existed, 0 failed")
    }

    func testLogsContainNoSecretsPayloadOrAccountNames() async throws {
        // Start from an empty test log folder so leftovers from earlier runs cannot affect the result.
        Logger.shared.flush()
        for file in (try? FileManager.default.contentsOfDirectory(at: Logger.shared.logDirectory, includingPropertiesForKeys: nil)) ?? [] {
            try? FileManager.default.removeItem(at: file)
        }
        let accounts = fakes(4, seed: 30)
        let url = makeMigrationURL(accounts)
        let file = try writeQRImage(url)
        for account in try await service.accountsInImage(url: file) {
            var summary = ImportSummary()
            service.importAccount(account, into: &summary)
        }
        Logger.shared.flush()

        let logs = try FileManager.default.contentsOfDirectory(at: Logger.shared.logDirectory, includingPropertiesForKeys: nil)
            .compactMap { try? String(contentsOf: $0, encoding: .utf8) }
            .joined()
        let dataParam = try XCTUnwrap(URLComponents(string: url)?.queryItems?.first { $0.name == "data" }?.value)
        XCTAssertFalse(logs.contains(String(dataParam.prefix(12))), "migration payload (contains secrets) written to log")
        for account in accounts {
            XCTAssertFalse(logs.contains(testBase32(account.secret)), "secret written to log")
            XCTAssertFalse(logs.contains(account.name), "account name / email written to log")
        }
    }

    func testTestLogsAreNotWrittenToTheAppLogFolder() {
        XCTAssertTrue(Logger.shared.logDirectory.path.hasPrefix(FileManager.default.temporaryDirectory.path))
    }
}
