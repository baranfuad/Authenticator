import XCTest

final class QRScannerServiceTests: XCTestCase {
    var qrService: QRScannerService!

    override func setUp() {
        super.setUp()
        qrService = QRScannerService.shared
    }

    override func tearDown() {
        qrService = nil
        super.tearDown()
    }

    func testParsedAccount_Initialization() {
        let account = ParsedAccount(
            issuer: "Google",
            accountName: "user@gmail.com",
            secret: "MZXW6YTBMF2H",
            algorithm: "SHA1",
            digits: 6,
            period: 30
        )

        XCTAssertEqual(account.issuer, "Google")
        XCTAssertEqual(account.accountName, "user@gmail.com")
        XCTAssertEqual(account.secret, "MZXW6YTBMF2H")
        XCTAssertEqual(account.algorithm, "SHA1")
        XCTAssertEqual(account.digits, 6)
        XCTAssertEqual(account.period, 30)
    }

    func testParsedAccount_Modification() {
        var account = ParsedAccount(
            issuer: "Google",
            accountName: "user@gmail.com",
            secret: "MZXW6YTBMF2H",
            algorithm: "SHA1",
            digits: 6,
            period: 30
        )

        account.issuer = "GitHub"
        account.digits = 8
        account.period = 60

        XCTAssertEqual(account.issuer, "GitHub")
        XCTAssertEqual(account.digits, 8)
        XCTAssertEqual(account.period, 60)
    }

    func testParsedAccount_DefaultValues() {
        let account = ParsedAccount(
            issuer: "",
            accountName: "user@test.com",
            secret: "TEST123",
            algorithm: "SHA1",
            digits: 6,
            period: 30
        )

        XCTAssertEqual(account.issuer, "")
        XCTAssertEqual(account.accountName, "user@test.com")
        XCTAssertEqual(account.secret, "TEST123")
    }

    func testParseOTPAuthURL_StandardFormat() {
        let urlString = "otpauth://totp/Google:user@gmail.com?secret=MZXW6YTBMF2H&issuer=Google"
        
        let account = QRScannerService.parseOTPAuthURL(urlString)
        
        XCTAssertNotNil(account)
        XCTAssertEqual(account?.issuer, "Google")
        XCTAssertEqual(account?.accountName, "Google:user@gmail.com")
        XCTAssertEqual(account?.secret, "MZXW6YTBMF2H")
    }

    func testParseOTPAuthURL_IssuerOnly() {
        let urlString = "otpauth://totp/Test:user@test.com?secret=JBSWY3DPEHPK3PXP&issuer=Test&algorithm=SHA256&digits=8&period=60"
        
        let account = QRScannerService.parseOTPAuthURL(urlString)
        
        XCTAssertNotNil(account)
        XCTAssertEqual(account?.issuer, "Test")
        XCTAssertEqual(account?.accountName, "Test:user@test.com")
        XCTAssertEqual(account?.secret, "JBSWY3DPEHPK3PXP")
        XCTAssertEqual(account?.algorithm, "SHA256")
        XCTAssertEqual(account?.digits, 8)
        XCTAssertEqual(account?.period, 60)
    }

    func testParseOTPAuthURL_MissingSecret_ReturnsNil() {
        let urlString = "otpauth://totp/Test:user@test.com?issuer=Test"
        
        let account = QRScannerService.parseOTPAuthURL(urlString)
        
        XCTAssertNil(account)
    }

    func testParseOTPAuthURL_LabelNoIssuer() {
        let urlString = "otpauth://totp/MyService:myuser@email.com?secret=MZXW6YTBMF2H"
        
        let account = QRScannerService.parseOTPAuthURL(urlString)
        
        XCTAssertNotNil(account)
        XCTAssertEqual(account?.issuer, "")
        XCTAssertEqual(account?.accountName, "MyService:myuser@email.com")
    }

    func testParseOTPAuthURL_InvalidScheme_ReturnsNil() {
        let urlString = "http://totp/Test?secret=MZXW6YTBMF2H"
        
        let account = QRScannerService.parseOTPAuthURL(urlString)
        
        XCTAssertNil(account)
    }

    func testParseOTPAuthURL_InvalidHost_ReturnsNil() {
        let urlString = "otpauth://hotp/Test?secret=MZXW6YTBMF2H"
        
        let account = QRScannerService.parseOTPAuthURL(urlString)
        
        XCTAssertNil(account)
    }

    func testParseGoogleMigration_EmptyData_ReturnsNil() {
        let result = QRScannerService.parseGoogleMigration("otpauth-migration://offline")
        
        XCTAssertNil(result)
    }

    func testParseGoogleMigration_NonMigrationURL_ReturnsNil() {
        let urlString = "otpauth://totp/Test?secret=MZXW6YTBMF2H"
        
        let result = QRScannerService.parseGoogleMigration(urlString)
        
        XCTAssertNil(result)
    }
}